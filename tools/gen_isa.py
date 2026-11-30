import json
import pathlib

root = pathlib.Path(__file__).resolve().parent.parent
isa = json.loads((root / "spec" / "isa.json").read_text())
formats = list(isa["formats"].keys())

ops = ["#ifndef TERNARY_ISA_OPS_H", "#define TERNARY_ISA_OPS_H", "", "typedef enum {"]
for ins in isa["instructions"]:
    ops.append(f"    TC_OP_{ins['mnemonic']} = {ins['opcode']},")
ops += ["} tc_opcode;", "", "typedef enum {"]
for f in formats:
    ops.append(f"    TC_FMT_{f},")
ops += ["} tc_format;", "", "typedef enum {"]
for f in isa["faults"]:
    ops.append(f"    TC_FAULT_{f['name']} = {f['code']},")
ops += ["} tc_fault;", "", "typedef enum {"]
for h in isa["hostCalls"]:
    ops.append(f"    TC_SYS_{h['name']} = {h['service']},")
ops += ["} tc_service;", "", "#endif", ""]
(root / "core" / "include" / "ternary" / "isa_ops.h").write_text("\n".join(ops))

rows = []
for ins in isa["instructions"]:
    t = ins.get("truthTable")
    if t is None:
        t2, t1, kind = "{{0}}", "{0}", 0
    elif ins["format"] == "RR":
        t2 = "{" + ", ".join("{" + ", ".join(map(str, r)) + "}" for r in t) + "}"
        t1, kind = "{0}", 2
    else:
        t2, t1, kind = "{{0}}", "{" + ", ".join(map(str, t)) + "}", 1
    rows.append(f'    {{{ins["opcode"]}, "{ins["mnemonic"]}", TC_FMT_{ins["format"]}, {kind}, {t2}, {t1}}},')
src = ["#include \"ternary/isa.h\"", "", "const tc_instr_info tc_isa[] = {"] + rows + ["};", "",
       f"const int tc_isa_count = {len(rows)};", ""]
names = [f'    "{f["name"]}",' for f in isa["faults"]]
src += ["const char *const tc_fault_names[] = {", '    "NONE",'] + names + ["};", ""]
services = [f'    "{h["name"]}",' for h in isa["hostCalls"]]
src += ["const char *const tc_service_names[] = {"] + services + ["};", "",
        f"const int tc_service_count = {len(services)};", ""]
(root / "core" / "src" / "isa_table.c").write_text("\n".join(src))
