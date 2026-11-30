import json
import pathlib
import struct
import subprocess
import sys
import tempfile
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
TAYLOR = ROOT / "build" / "taylor"
FIELDS = ["step", "ip", "sp", "regs", "s", "c", "v", "mode", "fault", "exitStatus"]


def value(x):
    if isinstance(x, dict):
        if "#bigint" in x:
            return int(x["#bigint"])
        if "#set" in x:
            return [value(i) for i in x["#set"]]
        if "#map" in x:
            return {value(k): value(v) for k, v in x["#map"]}
        return {k: value(v) for k, v in x.items()}
    if isinstance(x, list):
        return [value(i) for i in x]
    return x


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


def replay(trace_path, workdir):
    states = [value(s["machine"]) for s in json.loads(pathlib.Path(trace_path).read_text())["states"]]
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


TRACES_PER_QUINT_RUN = 250


def generate(traces, directory):
    for batch in range(0, traces, TRACES_PER_QUINT_RUN):
        count = min(TRACES_PER_QUINT_RUN, traces - batch)
        out = directory / f"t_{batch:05d}_{{seq}}.itf.json"
        subprocess.run(
            ["quint", "run", str(ROOT / "spec" / "taylor.qnt"), "--max-samples", str(count), "--n-traces", str(count),
             "--max-steps", "32", "--out-itf", str(out)],
            check=True, stdout=subprocess.DEVNULL)
    return sorted(directory.glob("t_*.itf.json"))


def main():
    traces = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    with tempfile.TemporaryDirectory() as tmp:
        files = generate(traces, pathlib.Path(tmp))
        failures = 0
        for path in files:
            problem = replay(path, tmp)
            if problem:
                failures += 1
                print(f"{path.name}: {problem}")
        print(f"{len(files) - failures}/{len(files)} model traces replayed identically")
        sys.exit(1 if failures or not files else 0)


if __name__ == "__main__":
    main()
