import json
import os
import pathlib
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from conformance import CORPUS, FAULTS, TERRYC, literal  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent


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
        return f"(m.regs[{r}] + m.regs[{r + 1}] * pow3(27) + m.regs[{r + 2}] * pow3(54))"
    return f"wrap(m.regs[{row}], {9 * int(width)})"


def test_for(name, words, expect):
    stop = expect["stop"]
    checks = []
    if "fault" in stop:
        checks.append(f'm.mode == "fault" and m.fault == {FAULTS.index(stop["fault"])}')
    else:
        checks.append(f'm.mode == "exit" and m.exitStatus == {stop["exit"]}')
    for reg, want in expect.get("registers", {}).items():
        checks.append(f"{reg_expr(reg)} == {literal(want)}")
    for trit, want in expect.get("status", {}).items():
        checks.append(f"m.{trit} == {want}")
    if "events" in expect:
        evs = ", ".join("{ service: %d, a: %d, b: %d, c: %d, result: %d, error: %d }" % tuple(e) for e in expect["events"])
        checks.append(f"m.events == [{evs}]")
    budget = expect.get("budget", 100000)
    steps = min(budget, 4000) + 1
    program = ", ".join(str(w) for w in words)
    inputs = ", ".join(str(v) for v in expect.get("input", []))
    size = expect.get("memory", 6561)
    if budget > steps:
        budget = steps
    body = " and ".join(f"({c})" for c in checks)
    return (f"  run {name}Test = {{\n    val m = 1.to({steps}).fold(load([{program}], {size}, {budget}, [{inputs}]),"
            f" (acc, i) => stepMachine(acc))\n    assert({body})\n  }}\n")


def main():
    with tempfile.TemporaryDirectory() as tmp:
        tests = []
        for src in sorted(CORPUS.glob("*.try")):
            out = pathlib.Path(tmp) / f"{src.stem}.ter"
            subprocess.run([TERRYC, str(src), "-o", str(out)], check=True)
            expect = json.loads((CORPUS / f"{src.stem}.json").read_text())
            if expect.get("budget", 100000) > 4000 and "BUDGET" in json.dumps(expect["stop"]):
                continue
            tests.append(test_for(src.stem.replace("_", ""), words_of(out.read_bytes()), expect))
        module = pathlib.Path(tmp) / "fixtures.qnt"
        (pathlib.Path(tmp) / "taylor.qnt").write_text((ROOT / "spec" / "taylor.qnt").read_text())
        module.write_text("module fixtures {\n  import taylor.* from \"./taylor\"\n%s}\n" % "".join(tests))
        result = subprocess.run(["quint", "test", str(module)], capture_output=True, text=True)
        print(result.stdout[-3000:], result.stderr[-3000:])
        sys.exit(result.returncode)


if __name__ == "__main__":
    main()
