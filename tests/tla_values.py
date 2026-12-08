import re

TOKEN = re.compile(r'\s*(<<|>>|\|->|:>|@@|-?\d+|"(?:[^"\\]|\\.)*"|TRUE|FALSE|[A-Za-z_][A-Za-z_0-9]*|[\[\]{}(),])')


def tokens(text):
    out, pos = [], 0
    text = text.rstrip()
    while pos < len(text):
        m = TOKEN.match(text, pos)
        if not m:
            raise ValueError(f"cannot read TLA+ value at {text[pos:pos + 40]!r}")
        out.append(m.group(1))
        pos = m.end()
    return out


def parse(text):
    toks = tokens(text)
    value, rest = _value(toks, 0)
    if rest != len(toks):
        raise ValueError(f"trailing input in TLA+ value: {toks[rest:rest + 5]}")
    return value


def _items(toks, i, close, item):
    out = []
    if toks[i] == close:
        return out, i + 1
    while True:
        v, i = item(toks, i)
        out.append(v)
        if toks[i] == close:
            return out, i + 1
        if toks[i] != ",":
            raise ValueError(f"expected , or {close}, got {toks[i]}")
        i += 1


def _field(toks, i):
    name = toks[i]
    if toks[i + 1] != "|->":
        raise ValueError(f"expected |-> after {name}")
    v, i = _value(toks, i + 2)
    return (name, v), i


def _value(toks, i):
    t = toks[i]
    if t == "<<":
        return _items(toks, i + 1, ">>", _value)
    if t == "{":
        return _items(toks, i + 1, "}", _value)
    if t == "[":
        fields, i = _items(toks, i + 1, "]", _field)
        return dict(fields), i
    if t == "(":
        out = {}
        while True:
            k, i = _value(toks, i + 1)
            if toks[i] != ":>":
                raise ValueError("expected :> in a function")
            v, i = _value(toks, i + 1)
            out[k] = v
            if toks[i] == ")":
                return out, i + 1
            if toks[i] != "@@":
                raise ValueError("expected @@ in a function")
    if t == "TRUE" or t == "FALSE":
        return t == "TRUE", i + 1
    if t.startswith('"'):
        return t[1:-1], i + 1
    return int(t), i + 1


def from_trits(trits):
    return sum(t * 3 ** i for i, t in enumerate(trits))


def to_trits(value):
    out = []
    while value:
        digit = (value + 1) % 3 - 1
        out.append(digit)
        value = (value - digit) // 3
    return out


def big(value):
    if abs(value) < 2 ** 30:
        return f"Big({value})"
    return "<<" + ", ".join(str(t) for t in to_trits(value)) + ">>"
