import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from conformance import CORPUS, FAULTS, TERRYC, literal  # noqa: E402
from tla_values import big  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
STEP_LIMIT = 4000


def words_of(ter):
    import struct
    entry, count = struct.unpack_from("<qI", ter, 8)
    offset = 20 + 32 * count
    for i in range(count):
        kind, address, trytes, size = struct.unpack_from("<B7xqQQ", ter, 20 + 32 * i)
        if kind == 1:
            payload = ter[offset:offset + size]
            trits = [((payload[j // 4] >> (2 * (j % 4))) & 3) - 1 for j in range(trytes * 9)]
            values = [sum(trits[t * 9 + k] * 3 ** k for k in range(9)) for t in range(trytes)]
            values += [0] * (-len(values) % 3)
            return [values[w] + values[w + 1] * 3 ** 9 + values[w + 2] * 3 ** 18 for w in range(0, len(values), 3)]
        offset += size
    return []


def reg_expr(name):
    width, row = name[0], ord(name[1]) - ord("a")
    if width == "9":
        r = row * 3
        return f"fromWords(m.regs[{r}], m.regs[{r + 1}], m.regs[{r + 2}])"
    return f"Wrap(m.regs[{row}], {9 * int(width)})"


def event(e):
    service, a, b, c, result, error = e
    return (f"[service |-> {big(service)}, a |-> {big(a)}, b |-> {big(b)}, c |-> {big(c)}, "
            f"result |-> {big(result)}, error |-> {error}]")


def fixture(name, words, expect):
    stop = expect["stop"]
    checks = []
    if "fault" in stop:
        checks.append(f'm.mode = "fault" /\\ m.fault = {FAULTS.index(stop["fault"])}')
    else:
        checks.append(f'm.mode = "exit" /\\ m.exitStatus = {big(stop["exit"])}')
    for reg, want in expect.get("registers", {}).items():
        checks.append(f"{reg_expr(reg)} = {big(literal(want))}")
    for trit, want in expect.get("status", {}).items():
        checks.append(f"m.{trit} = {want}")
    if "events" in expect:
        checks.append("m.events = <<" + ", ".join(event(e) for e in expect["events"]) + ">>")
    budget = min(expect.get("budget", 100000), STEP_LIMIT + 1)
    program = ", ".join(big(w) for w in words)
    inputs = ", ".join(big(v) for v in expect.get("input", []))
    size = expect.get("memory", 6561)
    start = f'f = "{name}" -> load(<<{program}>>, {size}, {budget}, <<{inputs}>>)'
    expected = f'f = "{name}" -> ' + " /\\ ".join(f"({c})" for c in checks)
    return start, expected


def module(fixtures):
    names = ", ".join(f'"{name}"' for name in fixtures)
    starts = "\n    [] ".join(start for start, _ in fixtures.values())
    expects = "\n    [] ".join(expected for _, expected in fixtures.values())
    return f"""---- MODULE fixtures ----
EXTENDS taylor

fixtureNames == {{{names}}}

start(f) ==
  CASE {starts}

expected(f, m) ==
  CASE {expects}

VARIABLES fixture, machine

Init == fixture \\in fixtureNames /\\ machine = start(fixture)

Next == machine.mode = "run" /\\ machine' = stepMachine(machine) /\\ UNCHANGED fixture

stoppedAsExpected == machine.mode # "run" => expected(fixture, machine)
====
"""


def main():
    with tempfile.TemporaryDirectory() as tmp:
        fixtures = {}
        for src in sorted(CORPUS.glob("*.try")):
            out = pathlib.Path(tmp) / f"{src.stem}.ter"
            subprocess.run([TERRYC, str(src), "-o", str(out)], check=True)
            expect = json.loads((CORPUS / f"{src.stem}.json").read_text())
            if expect.get("budget", 100000) > STEP_LIMIT and "BUDGET" in json.dumps(expect["stop"]):
                continue
            fixtures[src.stem] = fixture(src.stem, words_of(out.read_bytes()), expect)
        for name in ("trits.tla", "taylor.tla"):
            shutil.copy(ROOT / "spec" / name, tmp)
        spec = pathlib.Path(tmp) / "fixtures.tla"
        spec.write_text(module(fixtures))
        (pathlib.Path(tmp) / "fixtures.cfg").write_text(
            "INIT Init\nNEXT Next\nINVARIANT stoppedAsExpected\nCHECK_DEADLOCK FALSE\n")
        result = subprocess.run(["everystate", str(spec)],
                                capture_output=True, text=True)
        print(result.stdout[-3000:], result.stderr[-3000:])
        print(f"{len(fixtures)} fixtures checked on the model")
        sys.exit(result.returncode)


if __name__ == "__main__":
    main()
