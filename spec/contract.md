# TAYLOR v1 machine contract

This is the canonical behavioral contract of the TAYLOR v1 virtual ternary processor. Every runtime
(the native and WebAssembly builds, the TERROR images, Trisect and the HDL core) and every producer of
programs (TERRYC, TRUMAN) conforms to it.

| Part | File | Role |
|---|---|---|
| ISA definition | `isa.json` | Machine-readable source of truth: encodings, formats, truth tables, faults, host calls, calling convention. Generators read it. |
| Formal model | `taylor.tla` | Executable TLA+ model of the machine. Defines the meaning of every instruction. Values are balanced trit sequences (`trits.tla`). |
| Random programs | `random_programs.tla` | Runs random well-formed programs on the model, with its invariants and reachability witnesses (`witnesses/`). |
| Model tests | `taylor_test.tla` | Contract scenarios, exhaustive truth-table checks against `isa.json`, and a negative control (`taylor_test_mutated_table.cfg`). |
| Generated tables | `isa_tables.tla` | Produced from `isa.json` by `gen_isa_tables.py`. Never edited by hand. |

When this prose and the model disagree, the model wins and the prose is fixed in the same change.

## Trits and values

- A trit is `-1`, `0` or `+1`. All signed values are balanced ternary.
- Trilean false, unknown and true are the trits `-`, `0` and `+`.
- Units, in trits: trybble 3, tryte 9, word 27, triple 81.
- An `n`-trit value lies in `[-(3^n - 1)/2, (3^n - 1)/2]`. Wrapping to `n` trits is the balanced residue
  modulo `3^n`.
- Interchange encoding is binary-coded ternary (BCT): `-` is `00`, `0` is `01`, `+` is `10`. The pattern
  `11` is invalid. Reading it as architectural state is the `BADTRIT` fault.
- Trit order is least significant first everywhere: within a tryte, within a word, and trytes within a
  word (little-endian).

## Registers

- Nine general rows `a` to `i`, one word each, all zero at start.
- Each row has views: `1x` (low tryte), `2x` (low two trytes), `3x` (the word). `9a`, `9b` and `9c` are
  triples spanning rows a to c, d to f and g to i, least significant row first.
- Reading a view yields the balanced value of its trits. Writing a view replaces only its trits; the
  rest of the row is unchanged. Values written are wrapped to the view's width.
- `ip` (instruction pointer) starts at the entry point. `sp` (stack pointer) starts at the top of
  memory.
- Status: sign trit `s`, carry trit `c`, overflow trit `v`, all zero at start.

## Memory

- Tryte-addressed, addresses `0` to `size - 1`, with a host-chosen size (default 3 metri,
  14,348,907 trytes). A multi-tryte value at address `A` occupies `A`, `A+1`, ... little-endian.
- Unloaded memory reads as zero.
- Any fetch, load, store, push or pop outside memory raises `MEMORY` (except the stack cases below).

## Instruction format

An instruction is one word (3 trytes), optionally followed by one immediate word.

| Trits | Field | Meaning |
|---|---|---|
| 0 to 3 | opcode | Balanced value, `-40` to `40`. `0` and unassigned values are `ILLEGAL`. |
| 4 to 7 | a | Register operand, or the condition for `BRT`. |
| 8 to 11 | b | Register operand, or "none" for a memory base. |
| 12 | long | `0`: the immediate is the short field. `+`: the immediate is the next word, and the short field must be zero. `-` is `ILLEGAL`. |
| 13 to 26 | short | 14-trit balanced immediate. |

A register field holds the row in its first two trits (`a` is `-4`, through `i` is `+4`) and the view in its
last two (`0` none, `1` tryte, `2` double, `3` word, `4` triple). A triple view needs row a, d or g. "None"
needs row `0`. Fields an instruction doesn't use must be zero. Any violation is `ILLEGAL`. Formats and
opcodes are listed in `isa.json`.

`next` is the address after the instruction and its immediate word. Branch targets are `next + offset`.

## Semantics

- Data-processing instructions convert the source to the destination width first by wrapping. The
  result is wrapped to the destination width.
- `s` is set to the sign of every value an instruction writes to a register.
- `LDI`, `MOV`, `MUL`, `DIV`, `MOD`, `SHL`, `SHR` and the instructions listed next set `v` to the sign of
  the discarded high part `(exact - wrapped) / 3^n`, where `exact` is the value before wrapping to the
  destination width. `ADD`, `ADC`, `SUB`, `SBC`, `NEG`, `INC`, `DEC` and `ADDI` also set `c` to that
  discarded part, which is always a single trit for them. The first group clears `c`.
- `LD`, `POP`, `SYS` and the tritwise instructions clear `c` and `v`.
- `CMP` and `CMPI` set `s` to the sign of the exact difference of the operands at their own widths. They
  clear `c` and `v` and write no register.
- `DIV` truncates toward zero. `MOD` has the sign of the dividend. A zero divisor is `DIVZERO`.
- `SHL k` multiplies by `3^k`. `SHR k` drops the low `k` trits, which rounds to nearest. `k` must be in
  `0` to `81`.
- Tritwise instructions apply their truth table (in `isa.json`) to each trit pair at the destination
  width. `NEG` is also tritwise NOT. `MIN`, `MAX`, `NMIN`, `NMAX` and `XOR` are the Kleene connectives.
  `SUM`, `CONS` and `ANY` are Jones's sum, consensus and accept-anything. `ISF`, `ISU` and `IST` are
  decoders, and `CLD` and `CLU` are clamps.
- `BRT` branches when `s` equals (polarity `+`) or differs from (polarity `-`) the condition trit. That
  covers all six relations after a compare. `JMPN`, `JMPZ` and `JMPP` are assembler aliases for it.
- `BR3` always takes a long immediate holding three 9-trit offsets, for `s = -`, `0` and `+`.
- Instructions that write no register and aren't compares leave the status unchanged.

## Stack and subroutines

- The stack grows down from the top of memory. Its limit is the end of the highest loaded segment.
- `PUSH` and `POP` move as many trytes as the operand's view (1, 2, 3 or 9). A push below the limit or a
  pop above the top of memory is `STACK`.
- `JSR` pushes `next` as a word and jumps. `RET` pops a word and jumps to it. `JR` jumps to the value of a
  word view.

## Faults and stopping

- Fault codes are listed in `isa.json`. Faults are precise: the faulting instruction changes no register,
  memory, `ip` or `sp`.
- A stopped machine (exit or fault) never changes again.
- The host sets an instruction budget. Starting a step after the budget is spent raises `BUDGET`.
- `HALT` stops with exit status `0`. Host call `EXIT` stops with the status in `3a`.

## Host calls

`SYS n` calls service `n` (the immediate). Arguments are in `3a`, `3b` and `3c`. On success `3b` is `0`
and `3a` holds the result (`0` if the service has none). On failure `3a` is `0` and `3b` holds a
negative error code. `s` follows `3b`. Services and error codes are listed in `isa.json`. A host may deny
services (files, typically) with error `-2`. Denial is never a fault.

`READ_CHAR` and `READ_INT` results are wrapped to a word like every register write. `READ_INT` reads an
optional sign and decimal digits, so a number wider than a word arrives as its balanced residue modulo
`3^27`.

File services check their arguments in this order: a denied service returns `-2` and reads nothing; a
negative length or a range outside memory returns `-4`; then the machine reads the range (the path of
`OPEN`, the buffer of `WRITE`), and an invalid tryte in it is the `BADTRIT` fault; then a path tryte that
isn't a positive code point, or a `WRITE` byte outside `0` to `255`, returns `-4`; only then does the host
act. A `SYS` that faults produces no event.

Characters are Unicode scalar values. Files move one byte per tryte (values `0` to `255`).

**Conformance observation.** Every `SYS` produces one event `(service, 3a, 3b, 3c, result, error)`, in
order. A run's observable result is its event list, how it stopped (exit status or fault code) and its
final registers, status and chosen memory ranges. Text output is a rendering of the events. Rendering
is specified next and implemented once, in the shared core.

**Rendering.** `WRITE_INT` format `0` is decimal, with `-` for negatives. Format `1` is the balanced trits
of the word, most significant first, using `-`, `0` and `+`, with leading zeros dropped (zero renders as
`0`). Format `2` is the 27-trit word as nine heptavintimal digits of the biased trit pattern, using Jones's
alphabet `0123456789ABCDEFGHKMNPRTVXZ` (`D` is a zero trybble). `WRITE_CHAR` writes the code point as
UTF-8.

## Calling convention

Arguments go in `3a` to `3d` and the result in `3a`. Rows `e` and `f` are callee-saved. Rows `g`, `h` and
`i` are assembler scratch (so `9c` is the triple scratch register) and are caller-saved. `sp` is preserved across calls. The status
is not.

## `.ter` file format, version 1

All header integers are little-endian binary. Everything after the header is BCT.

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | magic `TERN` (ASCII) |
| 4 | 1 | format major (1) |
| 5 | 1 | format minor (0) |
| 6 | 1 | ISA major (1) |
| 7 | 1 | ISA minor (0) |
| 8 | 8 | entry point (signed 64-bit tryte address) |
| 16 | 4 | segment count |
| 20 | ... | segment table, then payloads, then a CRC-32 (IEEE) of every preceding byte |

Each segment entry has 32 bytes: kind (1 byte: `1` load, `2` symbols, `3` source map), 7 reserved zero
bytes, load address (signed 64-bit tryte address), length in trytes (unsigned 64-bit) and payload
length in bytes (unsigned 64-bit). Payloads follow the table in order.

A load payload is the trit stream of its trytes, least significant trit first, packed four trits per
byte from the low bits up. The last byte is padded with `01` (zero trits). Symbol and source-map payloads
are UTF-8 JSON defined by TERRYC's contract, and runtimes ignore them.

A runtime rejects a bad magic or a bad CRC as a load error, and a newer major version with the
`VERSION` fault. It ignores unknown segment kinds. `11` in a load payload loads as an invalid tryte,
which faults only when read.

## Checking

The model is checked with [everystate](https://github.com/mattzcarey/everystate) 0.4.6:

```sh
npm install -g everystate@0.4.6
sh spec/check.sh
```

`check.sh` asserts each exit status: `taylor_test.tla` passes (0) and its mutated truth table fails (12);
`random_programs.tla` checks `invWellTyped`, `invStoppedIsAbsorbing` and `invFaultLeavesRegisters` over
20,000 random programs (`-simulate num=20000 -seed 1 -depth 66`); and every `witnesses/witnessNo...cfg`
must be violated (12) within the same sample, which shows that exits, every fault, host events and stopping
are reachable, so the invariants don't pass vacuously. The program space cannot be enumerated (six
instruction slots, each drawn from every opcode, register field, condition and immediate), so the check
is a seeded random simulation: the program is drawn one field per step (33 steps), then executed for up
to 32 steps. The model uses a small memory (81 or 243 trytes) and a model host that feeds a fixed input
list and either denies file services (random runs) or allows them over an empty file system, where
`OPEN` fails with `-5` and every handle is unknown (`-4`). Random runs start with one invalid tryte
somewhere in the program image in some runs. Those are its bounds.

`stepMachine` in `taylor.tla` is one instruction of the native `taylor run`; `tests/model_replay.py`
replays everystate's simulated traces on it step by step and `tests/model_fixtures.py` runs the
conformance corpus on the model.
