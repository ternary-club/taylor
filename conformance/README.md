# Conformance corpus

Each `NAME.try` program has a `NAME.json` expectation written from the TAYLOR v1 contract, not recorded
from an implementation. Every runtime runs the assembled programs and must produce exactly these
observations.

Expectation keys:

- `stop`: `{"exit": status}` or `{"fault": "NAME"}`.
- `registers`: register name to value. A string value is a TERRY literal (for example `"0bN01"`).
- `status`: expected `s`, `c` or `v` trits.
- `events`: host-call events as `[service, 3a, 3b, 3c, result, error]`, in order.
- `stdout`: the rendered output text.
- `input`: values fed to `READ_CHAR` and `READ_INT`, in order. Default: none.
- `memory`: memory size in trytes. Default: 6561.
- `budget`: instruction budget. Default: 100000.
