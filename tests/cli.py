import json
import os
import pathlib
import struct
import subprocess
import sys
import tempfile
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from model_replay import ter_bytes  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
TAYLOR = os.environ.get("TAYLOR", str(ROOT / "build" / "taylor"))
EXIT_USAGE = 120
EXIT_LOAD = 121
EXIT_BADTRIT = 102


def encode(op, a=0, b=0, long=0, short=0):
    return op + 3 ** 4 * a + 3 ** 8 * b + 3 ** 12 * long + 3 ** 13 * short


def reg(row, view=3):
    return (row - 4) + 9 * view


def ldi(row, value):
    return [encode(12, reg(row), short=value)]


def sys_call(service):
    return [encode(3, short=service)]


HALT = [encode(2)]


def trytes_of(words):
    out = []
    for w in words:
        for _ in range(3):
            t = ((w + 9841) % 19683) - 9841
            out.append(t)
            w = (w - t) // 19683
    return out


def program(words, data_at=None, data=()):
    image = trytes_of(words)
    if data_at is not None:
        image += [0] * (data_at - len(image))
        image += list(data)
    return image


def run(workdir, image, *args, stdin=b""):
    path = pathlib.Path(workdir) / "p.ter"
    path.write_bytes(ter_bytes(image, 0))
    dump = pathlib.Path(workdir) / "dump.jsonl"
    events = pathlib.Path(workdir) / "events.jsonl"
    dump.unlink(missing_ok=True)
    events.unlink(missing_ok=True)
    done = subprocess.run([TAYLOR, "run", str(path), "--memory", "729", "--dump", str(dump), "--events", str(events),
                           *args], input=stdin, capture_output=True, cwd=workdir)
    final = json.loads(dump.read_text().splitlines()[0]) if dump.exists() else None
    evs = [json.loads(line) for line in events.read_text().splitlines()] if events.exists() else []
    return done, final, evs


def empty_input_values_are_rejected(tmp):
    done, _, _ = run(tmp, program(sys_call(4) + HALT), "--input-values", ",,,,,,,,,,,,,,,,,,,,,,,,")
    return None if done.returncode == EXIT_USAGE else f"exit {done.returncode}: {done.stderr.decode()}"


def many_input_values_are_read_in_order(tmp):
    values = list(range(-30, 31))
    words = []
    for _ in values:
        words += sys_call(4)
    done, final, evs = run(tmp, program(words + HALT), "--input-values", ",".join(map(str, values)))
    got = [e["result"] for e in evs]
    return None if got == values else f"read {got}"


def long_decimal_input_wraps_to_a_word(tmp):
    done, final, evs = run(tmp, program(sys_call(4) + HALT), stdin=b"99999999999999999999\n")
    want = -3630006116550
    if final is None or final["regs"][0] != want or [e["result"] for e in evs] != [want]:
        return f"exit {done.returncode}, regs {final and final['regs'][0]}, events {evs}: {done.stderr.decode()}"
    return None


def path_trytes(text):
    return [ord(c) for c in text]


def open_with_invalid_tryte_faults(tmp):
    path = path_trytes("ab")
    image = program(ldi(0, 60) + ldi(1, 2) + ldi(2, 0) + sys_call(5) + HALT, 60, path)
    image[61] = None
    done, final, evs = run(tmp, image, "--allow-files")
    if done.returncode != EXIT_BADTRIT or evs or final["ip"] != 9 or final["regs"][1] != 2:
        return f"exit {done.returncode}, events {evs}, final {final}"
    return None


def write_with_invalid_tryte_faults(tmp):
    image = program(ldi(0, 0) + ldi(1, 60) + ldi(2, 3) + sys_call(7) + HALT, 60, [65, 66, 67])
    image[62] = None
    done, final, evs = run(tmp, image, "--allow-files")
    if done.returncode != EXIT_BADTRIT or evs or final["ip"] != 9:
        return f"exit {done.returncode}, events {evs}, final {final}"
    return None


def denied_open_reads_nothing(tmp):
    image = program(ldi(0, 60) + ldi(1, 2) + ldi(2, 0) + sys_call(5) + HALT, 60, path_trytes("ab"))
    image[61] = None
    done, final, evs = run(tmp, image)
    if done.returncode != 0 or [e["error"] for e in evs] != [-2]:
        return f"exit {done.returncode}, events {evs}"
    return None


def file_root_confines_paths(tmp):
    root = pathlib.Path(tmp) / "root"
    root.mkdir(exist_ok=True)
    victim = pathlib.Path(tmp) / "victim.txt"
    victim.write_text("keep")
    results = []
    for path in ["../victim.txt", "/etc/hosts", "a/../../victim.txt"]:
        trytes = path_trytes(path)
        image = program(ldi(0, 60) + ldi(1, len(trytes)) + ldi(2, 1) + sys_call(5) + HALT, 60, trytes)
        done, final, evs = run(tmp, image, "--allow-files", "--file-root", str(root))
        results.append([e["error"] for e in evs])
    if victim.read_text() != "keep" or results != [[-4], [-4], [-4]]:
        return f"errors {results}, victim {victim.read_text()!r}"
    trytes = path_trytes("out.txt")
    image = program(ldi(0, 60) + ldi(1, len(trytes)) + ldi(2, 1) + sys_call(5) + HALT, 60, trytes)
    done, final, evs = run(tmp, image, "--allow-files", "--file-root", str(root))
    if [e["error"] for e in evs] != [0] or not (root / "out.txt").exists():
        return f"open inside the root: events {evs}"
    return None


def oversized_tryte_count_is_rejected(tmp):
    trytes = (2 ** 64 + 11) // 9
    header = b"TERN" + bytes([1, 0, 1, 0]) + struct.pack("<qI", 0, 1)
    segment = struct.pack("<B7xqQQ", 1, 0, trytes, 3)
    body = header + segment + bytes([0x55, 0x55, 0x55])
    path = pathlib.Path(tmp) / "huge.ter"
    path.write_bytes(body + struct.pack("<I", zlib.crc32(body)))
    done = subprocess.run([TAYLOR, "run", str(path)], capture_output=True)
    err = done.stderr.decode()
    return None if done.returncode == EXIT_LOAD and "truncated" in err else f"exit {done.returncode}: {err}"


CASES = [
    empty_input_values_are_rejected,
    many_input_values_are_read_in_order,
    long_decimal_input_wraps_to_a_word,
    open_with_invalid_tryte_faults,
    write_with_invalid_tryte_faults,
    denied_open_reads_nothing,
    file_root_confines_paths,
    oversized_tryte_count_is_rejected,
]


def main():
    failures = 0
    for case in CASES:
        with tempfile.TemporaryDirectory() as tmp:
            problem = case(tmp)
        if problem:
            failures += 1
            print(f"FAIL {case.__name__}: {problem}")
    print(f"{len(CASES) - failures}/{len(CASES)} CLI cases pass")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
