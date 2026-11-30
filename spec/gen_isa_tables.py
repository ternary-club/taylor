import json
import pathlib

here = pathlib.Path(__file__).parent
isa = json.loads((here / "isa.json").read_text())
lines = ["module isa_tables {"]
dyadic, monadic = [], []
for ins in isa["instructions"]:
    table = ins.get("truthTable")
    if table is None:
        continue
    if ins["format"] == "RR":
        rows = ", ".join("[" + ", ".join(str(v) for v in row) + "]" for row in table)
        dyadic.append(f"({ins['opcode']}, [{rows}])")
    else:
        monadic.append(f"({ins['opcode']}, [{', '.join(str(v) for v in table)}])")
lines.append("  pure val dyadicTables: List[(int, List[List[int]])] = [" + ", ".join(dyadic) + "]")
lines.append("  pure val monadicTables: List[(int, List[int])] = [" + ", ".join(monadic) + "]")
ops = {i["mnemonic"]: i["opcode"] for i in isa["instructions"]}
lines.append("  pure val opcodeOf: str -> int = Map(" + ", ".join(f'"{m}" -> {o}' for m, o in ops.items()) + ")")
lines.append("}")
(here / "isa_tables.qnt").write_text("\n".join(lines) + "\n")
