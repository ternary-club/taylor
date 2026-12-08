---- MODULE trits ----
EXTENDS Integers, Sequences, SequencesExt

Zero == <<>>

IsValue(t) == /\ \A i \in DOMAIN t : t[i] \in {-1, 0, 1}
              /\ (t = <<>> \/ t[Len(t)] # 0)

RECURSIVE Trim(_)
Trim(t) == IF t # <<>> /\ t[Len(t)] = 0 THEN Trim(SubSeq(t, 1, Len(t) - 1)) ELSE t

LowTrit(x) == ((x + 1) % 3) - 1

RECURSIVE Big(_)
Big(x) == IF x = 0 THEN <<>> ELSE <<LowTrit(x)>> \o Big((x - LowTrit(x)) \div 3)

RECURSIVE Val(_)
Val(t) == IF t = <<>> THEN 0 ELSE t[1] + 3 * Val(Tail(t))

CLAMP_TRITS == 19

Clamped(t) == IF Len(t) <= CLAMP_TRITS THEN Val(t) ELSE t[Len(t)] * 3^CLAMP_TRITS

Digit(t, i) == IF i < Len(t) THEN t[i + 1] ELSE 0

Sign(t) == IF t = <<>> THEN 0 ELSE t[Len(t)]

Neg(t) == [i \in DOMAIN t |-> -t[i]]

Abs(t) == IF Sign(t) < 0 THEN Neg(t) ELSE t

Wrap(t, n) == Trim(SubSeq(t, 1, IF n < Len(t) THEN n ELSE Len(t)))

High(t, n) == IF n < Len(t) THEN SubSeq(t, n + 1, Len(t)) ELSE <<>>

Zeros(n) == [i \in 1..n |-> 0]

Padded(t, n) == t \o Zeros(n - Len(t))

Shifted(t, n) == IF t = <<>> THEN <<>> ELSE Zeros(n) \o t

Joined(parts, width) == Trim(FoldLeft(LAMBDA acc, p : acc \o Padded(p, width), <<>>, parts))

RECURSIVE AddWithCarry(_, _, _, _)
AddWithCarry(a, b, carry, i) ==
  IF i >= Len(a) /\ i >= Len(b) THEN IF carry = 0 THEN <<>> ELSE <<carry>>
  ELSE LET sum == Digit(a, i) + Digit(b, i) + carry
       IN <<LowTrit(sum)>> \o AddWithCarry(a, b, (sum - LowTrit(sum)) \div 3, i + 1)

Add(a, b) == Trim(AddWithCarry(a, b, 0, 0))

Sub(a, b) == Add(a, Neg(b))

Cmp(a, b) == Sign(Sub(a, b))

TimesTrit(t, d) == IF d = 0 THEN <<>> ELSE IF d = 1 THEN t ELSE Neg(t)

RECURSIVE Mul(_, _)
Mul(a, b) == IF b = <<>> THEN <<>> ELSE Add(TimesTrit(a, b[1]), Shifted(Mul(a, Tail(b)), 1))

RECURSIVE LongDivision(_, _, _, _, _)
LongDivision(a, b, i, q, r) ==
  IF i = 0 THEN q
  ELSE LET partial == Add(Shifted(r, 1), <<a[i]>>)
           d == IF Sign(partial) < 0 THEN -1
                ELSE IF Cmp(partial, b) < 0 THEN 0
                ELSE IF Cmp(partial, Add(b, b)) < 0 THEN 1
                ELSE 2
       IN LongDivision(a, b, i - 1, Add(Shifted(q, 1), Big(d)), Sub(partial, Mul(b, Big(d))))

Quotient(a, b) ==
  LET q == LongDivision(Abs(a), Abs(b), Len(a), <<>>, <<>>)
  IN IF Sign(a) * Sign(b) < 0 THEN Neg(q) ELSE q

Remainder(a, b) == Sub(a, Mul(Quotient(a, b), b))
====
