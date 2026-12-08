import concurrent.futures
import json
import os
import pathlib
import struct
import subprocess
import sys
import tempfile
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from tla_values import from_trits, parse  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
SPEC = ROOT / "spec"
TAYLOR = ROOT / "build" / "taylor"
DRAW_COUNT = 33
DEPTH = 66
FIELDS = ["step", "ip", "sp", "regs", "s", "c", "v", "mode", "fault", "exitStatus"]


def as_map(x):
    return x if isinstance(x, dict) else {i + 1: v for i, v in enumerate(x)}


def machine_of(text):
    m = parse(text)
    regs = as_map(m["regs"])
    return {
        **m,
        "regs": [from_trits(regs[r]) for r in range(9)],
        "ip": from_trits(m["ip"]),
        "exitStatus": from_trits(m["exitStatus"]),
        "mem": as_map(m["mem"]),
        "input": [from_trits(v) for v in m["input"]],
        "events": [{k: from_trits(v) if isinstance(v, list) else v for k, v in e.items()} for e in m["events"]],
    }


def digits(v, n):
    out = []
    for _ in range(n):
        d = ((v + 1) % 3) - 1
        out.append(d)
        v = (v - d) // 3
    return out


def ter_bytes(trytes, entry):
    trits = []
    for t in trytes:
        trits += [3] * 9 if t is None else [d + 1 for d in digits(t, 9)]
    payload = bytearray((len(trits) + 3) // 4)
    for i in range(len(payload)):
        payload[i] = 0x55
    for i, code in enumerate(trits):
        payload[i // 4] = (payload[i // 4] & ~(3 << (2 * (i % 4)))) | (code << (2 * (i % 4)))
    header = b"TERN" + bytes([1, 0, 1, 0]) + struct.pack("<qI", entry, 1)
    segment = struct.pack("<B7xqQQ", 1, 0, len(trytes), len(payload))
    body = header + segment + bytes(payload)
    return body + struct.pack("<I", zlib.crc32(body))


def replay(states, workdir):
    first = states[0]
    image = [None if a in first["bad"] else first["mem"].get(a, 0) for a in range(first["limit"])]
    program = pathlib.Path(workdir) / "program.ter"
    program.write_bytes(ter_bytes(image, first["ip"]))
    events = pathlib.Path(workdir) / "events.jsonl"
    trace = pathlib.Path(workdir) / "trace.jsonl"
    dump = pathlib.Path(workdir) / "dump.jsonl"
    subprocess.run(
        [str(TAYLOR), "run", str(program), "--memory", str(first["size"]), "--budget", str(first["budget"]),
         "--input-values", ",".join(str(v) for v in first["input"]), "--events", str(events), "--trace", str(trace),
         "--dump", str(dump), "--dump-memory", f"0:{first['size']}"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    actual = [json.loads(line) for line in trace.read_text().splitlines()]
    for i, model in enumerate(states):
        got = actual[min(i, len(actual) - 1)]
        for f in FIELDS:
            want = model["steps" if f == "step" else f]
            if got[f] != want:
                return f"step {i}: {f} is {got[f]}, model says {want}"
    final = states[-1]
    dumped = [json.loads(line) for line in dump.read_text().splitlines()][1]["trytes"]
    for a in range(final["size"]):
        want = 99999 if a in final["bad"] else final["mem"].get(a, 0)
        if dumped[a] != want:
            return f"memory {a} is {dumped[a]}, model says {want}"
    got_events = [json.loads(line) for line in events.read_text().splitlines()] if events.exists() else []
    if got_events != final["events"]:
        return f"events {got_events} differ from model {final['events']}"
    return None


def generate(seed):
    result = subprocess.run(
        ["everystate", "-simulate", "num=1", "-seed", str(seed), "-depth", str(DEPTH), "-json",
         "-config", str(SPEC / "witnesses" / "witnessNoStop.cfg"), str(SPEC / "random_programs.tla")],
        capture_output=True, text=True)
    report = json.loads(result.stdout.strip().splitlines()[-1])
    if result.returncode != 12 or report.get("name") != "witnessNoStop":
        raise RuntimeError(f"seed {seed}: expected a stopped program, got {result.returncode} {report}")
    return [machine_of(step["state"]["machine"]) for step in report["trace"]
            if len(parse(step["state"]["draws"])) == DRAW_COUNT]


def check(seed):
    with tempfile.TemporaryDirectory() as tmp:
        return seed, replay(generate(seed), tmp)


def main():
    traces = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    jobs = int(os.environ.get("JOBS", os.cpu_count() or 1))
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        results = list(pool.map(check, range(1, traces + 1)))
    failures = [(seed, problem) for seed, problem in results if problem]
    for seed, problem in failures:
        print(f"seed {seed}: {problem}")
    print(f"{traces - len(failures)}/{traces} model traces replayed identically")
    sys.exit(1 if failures or not traces else 0)


if __name__ == "__main__":
    main()
