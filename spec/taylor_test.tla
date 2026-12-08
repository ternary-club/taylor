---- MODULE taylor_test ----
EXTENDS taylor, isa_tables

half(n) == (3^n - 1) \div 2
wrapInt(x, n) == ((x + half(n)) % 3^n) - half(n)
signInt(x) == IF x > 0 THEN 1 ELSE IF x < 0 THEN -1 ELSE 0
absInt(x) == IF x < 0 THEN -x ELSE x

rf(row, view) == regField(row, view)

ldi(row, view, v) ==
  IF Len(Big(v)) <= 14 THEN <<encode(12, rf(row, view), 0, 0, v)>>
  ELSE <<encode(12, rf(row, view), 0, 1, 0), Big(v)>>

rr(op, ra, rb) == <<encode(op, ra, rb, 0, 0)>>

HALT_W == <<encode(2, 0, 0, 0, 0)>>

exec(program, input) == runFor(load(program, 243, 400, input), 410)

tryteOf(m, row) == Val(Wrap(m.regs[row], TRYTE))

ARITHMETIC_RANGE == -40..40

tritArithmeticMatchesIntegers ==
  \A a, b \in ARITHMETIC_RANGE :
    /\ Add(Big(a), Big(b)) = Big(a + b)
    /\ Sub(Big(a), Big(b)) = Big(a - b)
    /\ Mul(Big(a), Big(b)) = Big(a * b)
    /\ Cmp(Big(a), Big(b)) = signInt(a - b)
    /\ b # 0 =>
         LET q == signInt(a) * signInt(b) * (absInt(a) \div absInt(b))
         IN Quotient(Big(a), Big(b)) = Big(q) /\ Remainder(Big(a), Big(b)) = Big(a - q * b)

EDGES == {-9841, -9840, -4921, -1, 0, 1, 4920, 9840, 9841}

addCase(a, b) ==
  LET m == exec(ldi(0, 1, a) \o ldi(1, 1, b) \o rr(16, rf(0, 1), rf(1, 1)) \o HALT_W, <<>>)
      exact == a + b
  IN /\ m.mode = "exit"
     /\ tryteOf(m, 0) = wrapInt(exact, TRYTE)
     /\ m.c = (exact - wrapInt(exact, TRYTE)) \div 3^TRYTE
     /\ m.s = signInt(wrapInt(exact, TRYTE))

subCase(a, b) ==
  LET m == exec(ldi(0, 1, a) \o ldi(1, 1, b) \o rr(18, rf(0, 1), rf(1, 1)) \o HALT_W, <<>>)
  IN tryteOf(m, 0) = wrapInt(a - b, TRYTE) /\ m.c = (a - b - wrapInt(a - b, TRYTE)) \div 3^TRYTE

mulCase(a, b) ==
  LET m == exec(ldi(0, 1, a) \o ldi(1, 1, b) \o rr(20, rf(0, 1), rf(1, 1)) \o HALT_W, <<>>)
  IN tryteOf(m, 0) = wrapInt(a * b, TRYTE) /\ m.v = signInt((a * b - wrapInt(a * b, TRYTE)) \div 3^TRYTE)

addIsModularArithmetic == \A a, b \in EDGES : addCase(a, b)
subIsModularArithmetic == \A a, b \in EDGES : subCase(a, b)
mulIsModularArithmetic == \A a, b \in EDGES : mulCase(a, b)

divmod(a, b) ==
  LET q == exec(ldi(0, 3, a) \o ldi(1, 3, b) \o rr(21, rf(0, 3), rf(1, 3)) \o HALT_W, <<>>)
      r == exec(ldi(0, 3, a) \o ldi(1, 3, b) \o rr(22, rf(0, 3), rf(1, 3)) \o HALT_W, <<>>)
  IN <<Val(q.regs[0]), Val(r.regs[0])>>

divTruncatesTowardZero ==
  /\ divmod(7, 2) = <<3, 1>>
  /\ divmod(-7, 2) = <<-3, -1>>
  /\ divmod(7, -2) = <<-3, 1>>
  /\ divmod(-7, -2) = <<3, -1>>

shifted(v) == Val(exec(ldi(0, 3, v) \o <<encode(30, rf(0, 3), 0, 0, 1)>> \o HALT_W, <<>>).regs[0])

shrRoundsToNearest == shifted(4) = 1 /\ shifted(5) = 2 /\ shifted(-5) = -2

X9 == Val(<<-1, -1, -1, 0, 0, 0, 1, 1, 1>>)
Y9 == Val(<<-1, 0, 1, -1, 0, 1, -1, 0, 1>>)
X3 == Val(<<-1, 0, 1>>)

dyadicHolds(op, table) ==
  LET m == exec(ldi(0, 1, X9) \o ldi(1, 1, Y9) \o rr(op, rf(0, 1), rf(1, 1)) \o HALT_W, <<>>)
  IN \A i, j \in 0..2 : Digit(m.regs[0], 3 * i + j) = table[i + 1][j + 1]

monadicHolds(op, table) ==
  LET m == exec(ldi(0, 1, X3) \o <<encode(op, rf(0, 1), 0, 0, 0)>> \o HALT_W, <<>>)
  IN \A i \in 0..2 : Digit(m.regs[0], i) = table[i + 1]

tablesUnderTest == dyadicTables

mutatedTables == [dyadicTables EXCEPT ![5] = <<dyadicTables[5][1], <<<<1, 0, 1>>, <<0, 0, 0>>, <<1, 0, -1>>>>>>]

dyadicTruthTables == \A k \in DOMAIN tablesUnderTest : dyadicHolds(tablesUnderTest[k][1], tablesUnderTest[k][2])

monadicTruthTables == \A k \in DOMAIN monadicTables : monadicHolds(monadicTables[k][1], monadicTables[k][2])

negIsTritwiseNot == Digit(exec(ldi(0, 1, X3) \o <<encode(23, rf(0, 1), 0, 0, 0)>> \o HALT_W, <<>>).regs[0], 0) = 1

branchTaken(a, b, cond, pol) ==
  LET prog == ldi(0, 3, a) \o ldi(1, 3, b) \o rr(27, rf(0, 3), rf(1, 3))
                \o <<encode(8, cond + 3 * pol, 0, 0, 3)>> \o ldi(2, 3, 1) \o HALT_W
  IN exec(prog, <<>>).regs[2] = Zero

relation(a, b, rel) ==
  CASE rel = "<" -> a < b
    [] rel = "=" -> a = b
    [] rel = ">" -> a > b
    [] rel = ">=" -> a >= b
    [] rel = "<=" -> a <= b
    [] OTHER -> a # b

RELATIONS == <<<<"<", -1, 1>>, <<"=", 0, 1>>, <<">", 1, 1>>, <<">=", -1, -1>>, <<"<=", 1, -1>>, <<"!=", 0, -1>>>>

sixRelations ==
  \A p \in {<<1, 2>>, <<2, 2>>, <<3, 2>>, <<-9, 4>>} :
    \A k \in DOMAIN RELATIONS :
      branchTaken(p[1], p[2], RELATIONS[k][2], RELATIONS[k][3]) = relation(p[1], p[2], RELATIONS[k][1])

threeWay(v) ==
  LET prog == ldi(0, 3, v) \o <<encode(9, 0, 0, 1, 0), fromTrytes(<<0, 6, 12>>)>>
                \o ldi(2, 3, 1) \o HALT_W \o ldi(2, 3, 2) \o HALT_W \o ldi(2, 3, 3) \o HALT_W
  IN Val(exec(prog, <<>>).regs[2])

threeWayBranch == threeWay(-5) = 1 /\ threeWay(0) = 2 /\ threeWay(5) = 3

subroutineCallAndReturn ==
  LET prog == ldi(0, 3, 41) \o <<encode(5, 0, 0, 0, 3)>> \o HALT_W \o <<encode(24, rf(0, 3), 0, 0, 0), encode(6, 0, 0, 0, 0)>>
      m == exec(prog, <<>>)
  IN m.mode = "exit" /\ Val(m.regs[0]) = 42 /\ m.sp = 243

popOnEmptyStackFaults == exec(<<encode(15, rf(0, 3), 0, 0, 0)>>, <<>>).fault = STACK

pushPastLimitFaults == exec(<<encode(14, rf(0, 4), 0, 0, 0), encode(4, 0, 0, 0, -6)>>, <<>>).fault = STACK

zeroWordIsIllegal == exec(<<Zero>>, <<>>).fault = ILLEGAL
nonCanonicalFieldIsIllegal == exec(<<encode(1, 1, 0, 0, 0)>>, <<>>).fault = ILLEGAL
divideByZeroFaults == exec(ldi(0, 3, 5) \o rr(21, rf(0, 3), rf(1, 3)), <<>>).fault = DIVZERO
loadOutsideMemoryFaults == exec(<<encode(10, rf(0, 3), 0, 1, 0), Big(100000)>>, <<>>).fault = MEMORY
runningOffMemoryFaults == exec(<<encode(4, 0, 0, 0, 300)>>, <<>>).fault = MEMORY
infiniteLoopExhaustsBudget == exec(<<encode(4, 0, 0, 0, -3)>>, <<>>).fault = BUDGET

doubleOneFaults ==
  LET m0 == load(<<encode(10, rf(0, 1), 0, 0, 60)>> \o HALT_W, 243, 10, <<>>)
  IN runFor([m0 EXCEPT !.bad = {60}], 5).fault = BADTRIT

faultIsAbsorbing == LET m == exec(<<Zero>>, <<>>) IN stepMachine(m) = m

writeIntEmitsEvent ==
  LET m == exec(ldi(0, 3, -12) \o ldi(1, 3, 1) \o <<encode(3, 0, 0, 0, 1)>> \o HALT_W, <<>>)
  IN /\ m.events = <<[service |-> Big(1), a |-> Big(-12), b |-> Big(1), c |-> Zero, result |-> Zero, error |-> 0]>>
     /\ m.exitStatus = Zero

readCharThenEndOfInput ==
  LET m == exec(<<encode(3, 0, 0, 0, 3), encode(3, 0, 0, 0, 3)>> \o HALT_W, <<Big(65)>>)
  IN /\ m.events[1].result = Big(65)
     /\ m.events[1].error = 0
     /\ m.events[2].error = E_EOF
     /\ m.regs[1] = Big(E_EOF)
     /\ m.s = -1

filesDeniedByModelHost == exec(<<encode(3, 0, 0, 0, 5)>> \o HALT_W, <<>>).regs[1] = Big(E_DENIED)

ONE_PAST_WORD == Add(Shifted(Big(1), WORD), Big(3))

readIntWrapsToAWord ==
  LET m == exec(<<encode(3, 0, 0, 0, 4), encode(3, 0, 0, 0, 3)>> \o HALT_W, <<ONE_PAST_WORD, Neg(ONE_PAST_WORD)>>)
  IN m.regs[0] = Big(-3) /\ m.events[1].result = Big(3) /\ m.events[2].result = Big(-3)

withFiles(program, data, bad) ==
  LET m0 == load(program, 243, 400, <<>>)
      dataAt == 60..(59 + Len(data))
      m1 == [m0 EXCEPT !.mem = [a \in DOMAIN @ \cup dataAt |-> IF a \in dataAt THEN data[a - 59] ELSE @[a]]]
  IN runFor([m1 EXCEPT !.files = TRUE, !.bad = bad], 410)

callWith(a, b, c, service) ==
  ldi(0, 3, a) \o ldi(1, 3, b) \o ldi(2, 3, c) \o <<encode(3, 0, 0, 0, service)>> \o HALT_W

openReadingAnInvalidTryteFaults ==
  LET m == withFiles(callWith(60, 2, 0, 5), <<97, 98>>, {61})
  IN m.fault = BADTRIT /\ m.events = <<>> /\ m.ip = Big(9) /\ m.regs[1] = Big(2)

writeReadingAnInvalidTryteFaults ==
  LET m == withFiles(callWith(0, 60, 3, 7), <<65, 66, 67>>, {62})
  IN m.fault = BADTRIT /\ m.events = <<>> /\ m.ip = Big(9)

deniedOpenReadsNothing ==
  LET m0 == load(callWith(60, 2, 0, 5), 243, 400, <<>>)
      m == runFor([m0 EXCEPT !.bad = {61}], 410)
  IN m.mode = "exit" /\ m.events[1].error = E_DENIED

openArgumentsAreCheckedBeforeTheHost ==
  /\ withFiles(callWith(240, 9, 0, 5), <<>>, {}).events[1].error = E_BADARG
  /\ withFiles(callWith(60, 2, 0, 5), <<97, 0>>, {}).events[1].error = E_BADARG
  /\ withFiles(callWith(60, 2, 0, 5), <<97, 98>>, {}).events[1].error = E_IO
  /\ withFiles(callWith(0, 60, 2, 7), <<65, 256>>, {}).events[1].error = E_BADARG
  /\ withFiles(callWith(0, 60, -1, 6), <<>>, {}).events[1].error = E_BADARG

unknownServiceIsAnError == exec(<<encode(3, 0, 0, 0, 77)>> \o HALT_W, <<>>).regs[1] = Big(E_UNKNOWN)

exitCarriesStatus ==
  LET m == exec(ldi(0, 3, 3) \o <<encode(3, 0, 0, 0, 0)>>, <<>>)
  IN m.mode = "exit" /\ m.exitStatus = Big(3) /\ Len(m.events) = 1

narrowWriteKeepsUpperTrits ==
  Val(exec(ldi(0, 3, 100000) \o ldi(0, 1, 0) \o HALT_W, <<>>).regs[0]) = 100000 - wrapInt(100000, TRYTE)

tripleViewSpansThreeRows ==
  LET m == exec(ldi(0, 3, 1) \o ldi(1, 3, 2) \o ldi(2, 3, 3) \o <<encode(24, rf(0, 4), 0, 0, 0)>> \o HALT_W, <<>>)
  IN m.regs[0] = Big(2) /\ m.regs[1] = Big(2) /\ m.regs[2] = Big(3)

VARIABLE checked

Init == checked = TRUE

Next == UNCHANGED checked
====
