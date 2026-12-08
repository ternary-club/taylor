---- MODULE taylor ----
EXTENDS Integers, Sequences, FiniteSets, TLC, trits

posmod(x, m) == ((x % m) + m) % m

intDigit(x, i) == Digit(Big(x), i)

tmin(a, b) == IF a < b THEN a ELSE b
tmax(a, b) == IF a > b THEN a ELSE b
tnmin(a, b) == -tmin(a, b)
tnmax(a, b) == -tmax(a, b)
txor(a, b) == -(a * b)
tsum(a, b) == LowTrit(a + b)
tcons(a, b) == IF a = b THEN a ELSE 0
tany(a, b) == IF a + b > 0 THEN 1 ELSE IF a + b < 0 THEN -1 ELSE 0
tisf(a) == IF a = -1 THEN 1 ELSE -1
tisu(a) == IF a = 0 THEN 1 ELSE -1
tist(a) == IF a = 1 THEN 1 ELSE -1
tcld(a) == tmin(a, 0)
tclu(a) == tmax(a, 0)

tritwise2(F(_, _), x, y, n) == Trim([i \in 1..n |-> F(Digit(x, i - 1), Digit(y, i - 1))])

tritwise1(F(_), x, n) == Trim([i \in 1..n |-> F(Digit(x, i - 1))])

TRYTE == 9
WORD == 27
TRIPLE == 81

viewTrits(view) ==
  IF view = 1 THEN 9 ELSE IF view = 2 THEN 18 ELSE IF view = 3 THEN 27 ELSE IF view = 4 THEN 81 ELSE 0

viewTrytes(view) == viewTrits(view) \div TRYTE

ILLEGAL == 1
BADTRIT == 2
MEMORY == 3
DIVZERO == 4
STACK == 5
VERSION == 6
BUDGET == 7

E_EOF == -1
E_DENIED == -2
E_UNKNOWN == -3
E_BADARG == -4
E_IO == -5

decodeReg(f) ==
  LET row == intDigit(f, 0) + 3 * intDigit(f, 1)
      view == intDigit(f, 2) + 3 * intDigit(f, 3)
      legal == IF view = 0 THEN row = 0
               ELSE IF view = 4 THEN row \in {-4, -1, 2}
               ELSE view >= 1 /\ view <= 3
  IN [ok |-> legal, row |-> row + 4, view |-> view]

decode(w) ==
  [op |-> Val(Wrap(w, 4)),
   a |-> Val(Wrap(High(w, 4), 4)),
   b |-> Val(Wrap(High(w, 8), 4)),
   long |-> Digit(w, 12),
   short |-> High(w, 13)]

encode(op, a, b, long, short) == Trim(Padded(Big(op), 4) \o Padded(Big(a), 4) \o Padded(Big(b), 4) \o <<long>> \o Big(short))

regField(row, view) == (row - 4) + 9 * view

fromWords(w0, w1, w2) == Joined(<<w0, w1, w2>>, WORD)

fromTrytes(trytes) == Joined([i \in DOMAIN trytes |-> Big(trytes[i])], TRYTE)

digitTryte(x, i) == Val(Wrap(High(x, TRYTE * i), TRYTE))

readReg(m, r) ==
  IF r.view = 4 THEN fromWords(m.regs[r.row], m.regs[r.row + 1], m.regs[r.row + 2])
  ELSE IF r.view = 0 THEN Zero
  ELSE Wrap(m.regs[r.row], viewTrits(r.view))

writeReg(m, r, x) ==
  IF r.view = 4 THEN
    LET t == Wrap(x, TRIPLE)
    IN [m EXCEPT !.regs = [@ EXCEPT ![r.row] = Wrap(t, WORD),
                                    ![r.row + 1] = Wrap(High(t, WORD), WORD),
                                    ![r.row + 2] = High(t, 2 * WORD)]]
  ELSE
    LET n == viewTrits(r.view)
    IN [m EXCEPT !.regs[r.row] = Trim(Padded(Wrap(x, n), n) \o High(@, n))]

inMemory(m, addr, n) == addr >= 0 /\ addr <= m.size - n

badIn(m, addr, n) == \E i \in 0..(n - 1) : (addr + i) \in m.bad

cell(m, addr) == IF addr \in DOMAIN m.mem THEN m.mem[addr] ELSE 0

readMem(m, addr, n) == fromTrytes([i \in 1..n |-> cell(m, addr + i - 1)])

writeMem(m, addr, n, x) ==
  [m EXCEPT !.mem = [a \in DOMAIN @ \cup (addr..(addr + n - 1)) |->
                       IF a >= addr /\ a < addr + n THEN digitTryte(x, a - addr) ELSE @[a]],
            !.bad = @ \ (addr..(addr + n - 1))]

faulted(m, code) == [m EXCEPT !.mode = "fault", !.fault = code]

setS(m, x) == [m EXCEPT !.s = Sign(x), !.c = 0, !.v = 0]

setArith(m, exact, n, carryIsTrit) ==
  LET written == Wrap(exact, n)
      k == High(exact, n)
  IN [m EXCEPT !.s = Sign(written), !.c = IF carryIsTrit THEN Val(k) ELSE 0, !.v = Sign(k)]

advance(m, nextIp) == [m EXCEPT !.ip = nextIp, !.steps = @ + 1]

tritOp(op, x, y, n) ==
  CASE op = 31 -> tritwise2(tmin, x, y, n)
    [] op = 32 -> tritwise2(tmax, x, y, n)
    [] op = 33 -> tritwise2(tnmin, x, y, n)
    [] op = 34 -> tritwise2(tnmax, x, y, n)
    [] op = 35 -> tritwise2(txor, x, y, n)
    [] op = 36 -> tritwise2(tsum, x, y, n)
    [] op = 37 -> tritwise2(tcons, x, y, n)
    [] OTHER -> tritwise2(tany, x, y, n)

monoOp(op, x, n) ==
  CASE op = 39 -> tritwise1(tisf, x, n)
    [] op = 40 -> tritwise1(tisu, x, n)
    [] op = -1 -> tritwise1(tist, x, n)
    [] op = -2 -> tritwise1(tcld, x, n)
    [] OTHER -> tritwise1(tclu, x, n)

FORMAT_N == {1, 2, 6}
FORMAT_R == {7, 14, 15, 23, 24, 25, 39, 40, -1, -2, -3}
FORMAT_RR == {13, 16, 17, 18, 19, 20, 21, 22, 27, 31, 32, 33, 34, 35, 36, 37, 38}
FORMAT_RI == {12, 26, 28}
FORMAT_RS == {29, 30}
FORMAT_M == {10, 11}
FORMAT_J == {4, 5}
FORMAT_BT == {8}
FORMAT_B3 == {9}
FORMAT_S == {3}

usesImm(op) == op \in FORMAT_RI \cup FORMAT_RS \cup FORMAT_M \cup FORMAT_J \cup FORMAT_BT \cup FORMAT_B3 \cup FORMAT_S

wellFormed(i) ==
  LET ra == decodeReg(i.a)
      rb == decodeReg(i.b)
      immOk == IF i.op \in FORMAT_B3 THEN i.long = 1 /\ i.short = Zero
               ELSE IF usesImm(i.op) THEN i.long = 0 \/ (i.long = 1 /\ i.short = Zero)
               ELSE i.long = 0 /\ i.short = Zero
      aOk == IF i.op \in FORMAT_R \cup FORMAT_RR \cup FORMAT_RI \cup FORMAT_RS \cup FORMAT_M THEN ra.ok /\ ra.view # 0
             ELSE IF i.op \in FORMAT_BT THEN intDigit(i.a, 1) # 0 /\ intDigit(i.a, 2) = 0 /\ intDigit(i.a, 3) = 0
             ELSE i.a = 0
      bOk == IF i.op \in FORMAT_RR THEN rb.ok /\ rb.view # 0
             ELSE IF i.op \in FORMAT_M THEN rb.ok
             ELSE i.b = 0
      jrOk == IF i.op = 7 THEN ra.view = 3 ELSE TRUE
  IN immOk /\ aOk /\ bOk /\ jrOk

known(op) ==
  op \in FORMAT_N \cup FORMAT_R \cup FORMAT_RR \cup FORMAT_RI \cup FORMAT_RS \cup FORMAT_M \cup FORMAT_J
         \cup FORMAT_BT \cup FORMAT_B3 \cup FORMAT_S

argsInMemory(m, a, b) == Sign(b) >= 0 /\ inMemory(m, Clamped(a), Clamped(b))

argsReadInvalidTryte(m, service, a, b, c) ==
  /\ m.files
  /\ \/ service = 5 /\ argsInMemory(m, a, b) /\ badIn(m, Clamped(a), Clamped(b))
     \/ service = 7 /\ argsInMemory(m, b, c) /\ badIn(m, Clamped(b), Clamped(c))

fileError(m, service, a, b, c) ==
  IF ~m.files THEN E_DENIED
  ELSE IF service = 5 THEN
    IF ~argsInMemory(m, a, b) THEN E_BADARG
    ELSE IF \E i \in 0..(Clamped(b) - 1) : cell(m, Clamped(a) + i) <= 0 THEN E_BADARG
    ELSE E_IO
  ELSE E_BADARG

serve(m, imm, nextIp) ==
  LET a == m.regs[0]
      b == m.regs[1]
      c == m.regs[2]
      service == Clamped(imm)
      outcome ==
        CASE service = 0 -> [result |-> Zero, error |-> 0, input |-> m.input]
          [] service = 1 -> [result |-> Zero, error |-> IF Clamped(b) \in 0..2 THEN 0 ELSE E_BADARG, input |-> m.input]
          [] service = 2 -> [result |-> Zero,
                             error |-> IF Clamped(a) \in 0..1114111 /\ Clamped(a) \notin 55296..57343 THEN 0 ELSE E_BADARG,
                             input |-> m.input]
          [] service \in {3, 4} ->
               IF m.input = <<>> THEN [result |-> Zero, error |-> E_EOF, input |-> m.input]
               ELSE [result |-> Wrap(Head(m.input), WORD), error |-> 0, input |-> Tail(m.input)]
          [] service \in 5..8 -> [result |-> Zero, error |-> fileError(m, service, a, b, c), input |-> m.input]
          [] service = 9 -> [result |-> Big(m.steps), error |-> 0, input |-> m.input]
          [] OTHER -> [result |-> Zero, error |-> E_UNKNOWN, input |-> m.input]
      ev == [service |-> imm, a |-> a, b |-> b, c |-> c, result |-> outcome.result, error |-> outcome.error]
      logged == [m EXCEPT !.events = Append(@, ev), !.input = outcome.input]
  IN IF service = 0 THEN [logged EXCEPT !.mode = "exit", !.exitStatus = a, !.steps = m.steps + 1]
     ELSE advance([logged EXCEPT !.regs = [@ EXCEPT ![0] = outcome.result, ![1] = Big(outcome.error)],
                                 !.s = Sign(Big(outcome.error)), !.c = 0, !.v = 0], nextIp)

hostCall(m, imm, nextIp) ==
  IF argsReadInvalidTryte(m, Clamped(imm), m.regs[0], m.regs[1], m.regs[2]) THEN faulted(m, BADTRIT)
  ELSE serve(m, imm, nextIp)

push(m, n, x) ==
  IF m.sp - n < m.limit THEN faulted(m, STACK)
  ELSE writeMem([m EXCEPT !.sp = m.sp - n], m.sp - n, n, x)

pop(m, k) == readMem(m, m.sp, k)

arith(m, ra, exact, n, carryIsTrit, nextIp) == advance(setArith(writeReg(m, ra, exact), exact, n, carryIsTrit), nextIp)

logic(m, ra, r, nextIp) == advance(setS(writeReg(m, ra, r), r), nextIp)

executeDecoded(m, i, ip) ==
  LET hasLong == usesImm(i.op) /\ i.long = 1
      imm == IF hasLong THEN readMem(m, ip + 3, 3) ELSE i.short
      nextIp == Big(ip + (IF hasLong THEN 6 ELSE 3))
      ra == decodeReg(i.a)
      rb == decodeReg(i.b)
      n == viewTrits(ra.view)
      x == readReg(m, ra)
      y == readReg(m, rb)
      yn == Wrap(y, n)
      immn == Wrap(imm, n)
      op == i.op
  IN
  IF hasLong /\ ~inMemory(m, ip + 3, 3) THEN faulted(m, MEMORY)
  ELSE IF hasLong /\ badIn(m, ip + 3, 3) THEN faulted(m, BADTRIT)
  ELSE CASE op = 1 -> advance(m, nextIp)
    [] op = 2 -> [m EXCEPT !.mode = "exit", !.exitStatus = Zero, !.steps = @ + 1]
    [] op = 3 -> hostCall(m, imm, nextIp)
    [] op = 4 -> advance(m, Add(nextIp, imm))
    [] op = 5 -> LET p == push(m, 3, nextIp) IN IF p.mode = "fault" THEN p ELSE advance(p, Add(nextIp, imm))
    [] op = 6 -> IF m.sp + 3 > m.size THEN faulted(m, STACK)
                 ELSE IF badIn(m, m.sp, 3) THEN faulted(m, BADTRIT)
                 ELSE advance([m EXCEPT !.sp = @ + 3], pop(m, 3))
    [] op = 7 -> advance(m, x)
    [] op = 8 -> LET cond == intDigit(i.a, 0)
                     pol == intDigit(i.a, 1)
                     taken == IF pol = 1 THEN m.s = cond ELSE m.s # cond
                 IN advance(m, IF taken THEN Add(nextIp, imm) ELSE nextIp)
    [] op = 9 -> LET off == IF m.s = -1 THEN digitTryte(imm, 0) ELSE IF m.s = 0 THEN digitTryte(imm, 1) ELSE digitTryte(imm, 2)
                 IN advance(m, Add(nextIp, Big(off)))
    [] op \in {10, 11} ->
         LET addr == Clamped(Add(y, imm))
             k == viewTrytes(ra.view)
         IN IF ~inMemory(m, addr, k) THEN faulted(m, MEMORY)
            ELSE IF op = 10 THEN
              IF badIn(m, addr, k) THEN faulted(m, BADTRIT)
              ELSE LET loaded == readMem(m, addr, k) IN advance(setS(writeReg(m, ra, loaded), loaded), nextIp)
            ELSE advance(writeMem(m, addr, k, x), nextIp)
    [] op = 12 -> arith(m, ra, imm, n, FALSE, nextIp)
    [] op = 13 -> arith(m, ra, y, n, FALSE, nextIp)
    [] op = 14 -> LET p == push(m, viewTrytes(ra.view), x) IN IF p.mode = "fault" THEN p ELSE advance(p, nextIp)
    [] op = 15 -> LET k == viewTrytes(ra.view)
                  IN IF m.sp + k > m.size THEN faulted(m, STACK)
                     ELSE IF badIn(m, m.sp, k) THEN faulted(m, BADTRIT)
                     ELSE LET popped == pop(m, k)
                          IN advance(setS(writeReg([m EXCEPT !.sp = @ + k], ra, popped), popped), nextIp)
    [] op = 16 -> arith(m, ra, Add(x, yn), n, TRUE, nextIp)
    [] op = 17 -> arith(m, ra, Add(Add(x, yn), Big(m.c)), n, TRUE, nextIp)
    [] op = 18 -> arith(m, ra, Sub(x, yn), n, TRUE, nextIp)
    [] op = 19 -> arith(m, ra, Add(Sub(x, yn), Big(m.c)), n, TRUE, nextIp)
    [] op = 20 -> arith(m, ra, Mul(x, yn), n, FALSE, nextIp)
    [] op \in {21, 22} -> IF yn = Zero THEN faulted(m, DIVZERO)
                          ELSE arith(m, ra, IF op = 21 THEN Quotient(x, yn) ELSE Remainder(x, yn), n, FALSE, nextIp)
    [] op = 23 -> arith(m, ra, Neg(x), n, TRUE, nextIp)
    [] op = 24 -> arith(m, ra, Add(x, Big(1)), n, TRUE, nextIp)
    [] op = 25 -> arith(m, ra, Sub(x, Big(1)), n, TRUE, nextIp)
    [] op = 26 -> arith(m, ra, Add(x, immn), n, TRUE, nextIp)
    [] op = 27 -> advance(setS(m, Sub(x, y)), nextIp)
    [] op = 28 -> advance(setS(m, Sub(x, imm)), nextIp)
    [] op = 29 -> IF Sign(imm) < 0 \/ Clamped(imm) > TRIPLE THEN faulted(m, ILLEGAL)
                  ELSE arith(m, ra, Shifted(x, Val(imm)), n, FALSE, nextIp)
    [] op = 30 -> IF Sign(imm) < 0 \/ Clamped(imm) > TRIPLE THEN faulted(m, ILLEGAL)
                  ELSE arith(m, ra, High(x, Val(imm)), n, FALSE, nextIp)
    [] op \in 31..38 -> logic(m, ra, tritOp(op, x, yn, n), nextIp)
    [] OTHER -> logic(m, ra, monoOp(op, x, n), nextIp)

execute(m) ==
  LET ip == Clamped(m.ip)
  IN IF ~inMemory(m, ip, 3) THEN faulted(m, MEMORY)
     ELSE IF badIn(m, ip, 3) THEN faulted(m, BADTRIT)
     ELSE LET i == decode(readMem(m, ip, 3))
          IN IF ~known(i.op) \/ ~wellFormed(i) THEN faulted(m, ILLEGAL)
             ELSE executeDecoded(m, i, ip)

stepMachine(m) ==
  IF m.mode # "run" THEN m
  ELSE IF m.steps >= m.budget THEN faulted(m, BUDGET)
  ELSE execute(m)

RECURSIVE runFor(_, _)
runFor(m, n) == IF n = 0 \/ m.mode # "run" THEN m ELSE runFor(stepMachine(m), n - 1)

load(program, memSize, budget, input) ==
  [regs |-> [r \in 0..8 |-> Zero],
   ip |-> Zero,
   sp |-> memSize,
   s |-> 0,
   c |-> 0,
   v |-> 0,
   mem |-> [a \in 0..(3 * Len(program) - 1) |-> digitTryte(program[a \div 3 + 1], a % 3)],
   bad |-> {},
   files |-> FALSE,
   size |-> memSize,
   limit |-> 3 * Len(program),
   mode |-> "run",
   fault |-> 0,
   exitStatus |-> Zero,
   steps |-> 0,
   budget |-> budget,
   input |-> input,
   events |-> <<>>]

wellTyped(m) ==
  /\ DOMAIN m.regs = 0..8
  /\ \A r \in 0..8 : IsValue(m.regs[r]) /\ Len(m.regs[r]) <= WORD
  /\ \A k \in DOMAIN m.mem : m.mem[k] \in -9841..9841
  /\ m.limit <= m.sp /\ m.sp <= m.size
  /\ m.s \in {-1, 0, 1}
  /\ m.c \in {-1, 0, 1}
  /\ m.v \in {-1, 0, 1}
  /\ m.steps <= m.budget
  /\ m.mode \in {"run", "exit", "fault"}
  /\ (m.mode = "fault") = (m.fault # 0)
====
