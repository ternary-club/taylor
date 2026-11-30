# TAYLOR

**The ternary virtual processor.** Part of [Ternary Club](https://ternary.cdias.dev).

TAYLOR (TernArY virtuaL prOcessoR) runs programs written for a balanced-ternary machine on an
ordinary binary computer. It is for students, teachers and anyone curious about what computing looks
like when every digit has three states instead of two.

## Features

**Machine**
- Balanced ternary throughout: trits, 9-trit trytes, 27-trit words and 81-trit triples.
- Nine general registers you can address one tryte, two trytes, a word or a triple at a time.
- 43 instructions, including Kleene three-valued logic, consensus and accept-anything operators,
  and a native three-way branch.
- Precise, named faults instead of silent corruption.

**Running programs**
- Runs `.ter` programs with configurable memory, instruction budget and host access.
- Step traces, final-state dumps and a disassembler for learning and debugging.
- Console input and output, and file access when you allow it, optionally confined to one directory.

**Specified and verified**
- A complete machine contract with an executable formal model.
- Every build is checked against thousands of model-generated programs and a shared conformance
  corpus.

## Parts

| Part | What it is |
|---|---|
| `spec/` | The v1 machine contract, ISA definition and formal model |
| `core/` | The ternary core library shared by every Ternary Club tool |
| `cli/` | The `taylor` command |
| `conformance/` | Programs and expected results every runtime must reproduce |

## Status

v1 in development on the `v1` branch.

Building, testing and contributing: see [AGENTS.md](AGENTS.md).
