# TAYLOR

TAYLOR is the Ternary Club v1 virtual ternary processor. It owns the machine contract that every other
Ternary Club repository consumes.

## Contract

- `spec/contract.md`: the v1 machine contract in prose, including the `.ter` format.
- `spec/isa.json`: the machine-readable ISA definition. It is the single source of truth: change an
  instruction here, then regenerate (`python3 spec/gen_isa_tables.py`) and update the model.
- `spec/taylor.tla`: the executable TLA+ model, over balanced trit sequences (`spec/trits.tla`).
  `spec/random_programs.tla`: random programs with the invariants and reachability witnesses.
  `spec/taylor_test.tla`: contract scenarios and the negative control.
- Project requirements: `SPEC.md` in the Ternary Club workspace (`~/dev/projects/ternary-club/SPEC.md`).

Intentional behavior changes update `isa.json`, the model, `contract.md` and the conformance fixtures in
the same change.

## Build

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build
python3 tools/gen_isa.py   # after editing spec/isa.json
```

`core/` is the shared ternary library (`ternary` target). TERRYC, TRUMAN, the playground's WebAssembly
build and Trisect consume it.

## Checks

```sh
npm install -g everystate@0.4.6
sh spec/check.sh                     # scenarios, negative control, random programs, witnesses
```

`spec/contract.md` (Checking) lists the bounds. TLA+ integers are 32-bit in everystate, so machine values
are balanced trit sequences; keep every word, triple and immediate in `trits.tla` operators.

Implementation conformance (needs a TERRYC build next to this checkout, or `TERRYC=path`):

```sh
python3 tests/model_replay.py 2000     # random everystate traces replayed on TAYLOR, step by step
python3 tests/conformance.py           # the conformance corpus on TAYLOR
python3 tests/model_fixtures.py        # the same corpus on the TLA+ model
python3 tests/cli.py                   # CLI flags, host input, file access and the .ter loader
```

Conformance expectations in `conformance/*.json` are written from the contract, never recorded from an
implementation. CI runs model checks when `spec/` changes and everything else on every push.

## Branching and releases

`main` is the released line. Changes land through a branch and a pull request, and CI runs on pull
requests and on `main`. A release is a `vX.Y.Z` tag on `main`. Sibling Ternary Club repositories are
consumed at their release tags (currently `v1.0.0`).
Pushing a tag builds the `taylor` binaries for Linux (x86-64, arm64), macOS (arm64) and Windows (x86-64)
and publishes them as a GitHub release.

## Repository rules

The README is the product showcase. Update it and the GitHub description, topics and homepage whenever
a user-facing feature, the stack or the release status changes. No code comments; no em dashes.
