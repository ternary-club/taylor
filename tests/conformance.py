import json
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
CORPUS = ROOT / "conformance"
TAYLOR = os.environ.get("TAYLOR", str(ROOT / "build" / "taylor"))
TERRYC = os.environ.get("TERRYC", str(ROOT.parent / "terryc" / "build" / "terryc"))
FAULTS = ["NONE", "ILLEGAL", "BADTRIT", "MEMORY", "DIVZERO", "STACK", "VERSION", "BUDGET"]
HEPT = "0123456789ABCDEFGHKMNPRTVXZ"


def literal(v):
    if isinstance(v, int):
        return v
    if v.startswith("0b"):
        return sum({"N": -1, "0": 0, "1": 1}[c] * 3 ** i for i, c in enumerate(reversed(v[2:])))
    if v.startswith("0t"):
        return int(v[2:], 3)
    if v.startswith("0h"):
        return sum(HEPT.index(c.upper()) * 27 ** i for i, c in enumerate(reversed(v[2:])))
    return int(v)


def wrap(x, n):
    h = (3 ** n - 1) // 2
    return (x + h) % 3 ** n - h


def register(regs, name):
    width, row = name[0], ord(name[1]) - ord("a")
    if width == "9":
        r = row * 3
        return regs[r] + regs[r + 1] * 3 ** 27 + regs[r + 2] * 3 ** 54
    return wrap(regs[row], 9 * int(width))


def check(name, workdir):
    expect = json.loads((CORPUS / f"{name}.json").read_text())
    program = pathlib.Path(workdir) / f"{name}.ter"
    built = subprocess.run([TERRYC, str(CORPUS / f"{name}.try"), "-o", str(program)], capture_output=True, text=True)
    if built.returncode != 0:
        return f"does not assemble: {built.stderr.strip()}"
    events = pathlib.Path(workdir) / "events.jsonl"
    dump = pathlib.Path(workdir) / "dump.jsonl"
    events.unlink(missing_ok=True)
    args = [TAYLOR, "run", str(program), "--memory", str(expect.get("memory", 6561)), "--budget",
            str(expect.get("budget", 100000)), "--events", str(events), "--dump", str(dump),
            "--input-values", ",".join(str(v) for v in expect.get("input", []))]
    run = subprocess.run(args, capture_output=True)
    final = json.loads(dump.read_text().splitlines()[0])
    stop = expect["stop"]
    if "fault" in stop:
        if final["mode"] != "fault" or FAULTS[final["fault"]] != stop["fault"]:
            return f"expected fault {stop['fault']}, got {final['mode']} {FAULTS[final['fault']]}"
    elif final["mode"] != "exit" or final["exitStatus"] != stop["exit"]:
        return f"expected exit {stop['exit']}, got {final['mode']} {FAULTS[final['fault']]} status {final['exitStatus']}"
    for reg, want in expect.get("registers", {}).items():
        got = register(final["regs"], reg)
        if got != literal(want):
            return f"{reg} is {got}, expected {literal(want)}"
    for trit, want in expect.get("status", {}).items():
        if final[trit] != want:
            return f"status {trit} is {final[trit]}, expected {want}"
    if "events" in expect:
        got = [json.loads(l) for l in events.read_text().splitlines()] if events.exists() else []
        got = [[e["service"], e["a"], e["b"], e["c"], e["result"], e["error"]] for e in got]
        if got != expect["events"]:
            return f"events {got} differ from {expect['events']}"
    if "stdout" in expect and run.stdout.decode() != expect["stdout"]:
        return f"stdout {run.stdout.decode()!r} differs from {expect['stdout']!r}"
    return None


def main():
    names = sorted(p.stem for p in CORPUS.glob("*.try"))
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name in names:
            problem = check(name, tmp)
            if problem:
                failures += 1
                print(f"FAIL {name}: {problem}")
    print(f"{len(names) - failures}/{len(names)} conformance programs pass")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
