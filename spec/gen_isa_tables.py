import json
import pathlib

here = pathlib.Path(__file__).parent
isa = json.loads((here / "isa.json").read_text())


def tuple_of(items):
    return "<<" + ", ".join(items) + ">>"


dyadic, monadic = [], []
for ins in isa["instructions"]:
    table = ins.get("truthTable")
    if table is None:
        continue
    if ins["format"] == "RR":
        rows = tuple_of(tuple_of(str(v) for v in row) for row in table)
        dyadic.append(tuple_of([str(ins["opcode"]), rows]))
    else:
        monadic.append(tuple_of([str(ins["opcode"]), tuple_of(str(v) for v in table)]))
lines = [
    "---- MODULE isa_tables ----",
    "EXTENDS Integers",
    "dyadicTables == " + tuple_of(dyadic),
    "monadicTables == " + tuple_of(monadic),
    "====",
]
(here / "isa_tables.tla").write_text("\n".join(lines) + "\n")
