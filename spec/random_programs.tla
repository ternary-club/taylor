---- MODULE random_programs ----
EXTENDS taylor

SIZE == 81
BUDGET_STEPS == 30
SLOT_COUNT == 6
FIELDS_PER_SLOT == 5
DRAW_COUNT == SLOT_COUNT * FIELDS_PER_SLOT + 3
INPUT == <<Big(65), Add(Shifted(Big(1), WORD), Big(3)), Big(-7)>>

opcodes == (-3..40) \ {0, 9}
validRegs == {regField(r, v) : r \in 0..8, v \in 1..3} \cup {regField(0, 4), regField(3, 4), regField(6, 4)}
conditions == {c + 3 * p : c \in {-1, 0, 1}, p \in {1, -1}}

drawChoices(k) ==
  IF k < SLOT_COUNT * FIELDS_PER_SLOT THEN
    CASE k % FIELDS_PER_SLOT = 0 -> opcodes
      [] k % FIELDS_PER_SLOT = 1 -> validRegs
      [] k % FIELDS_PER_SLOT = 2 -> validRegs \cup {0}
      [] k % FIELDS_PER_SLOT = 3 -> conditions
      [] OTHER -> -9..9
  ELSE CASE k = SLOT_COUNT * FIELDS_PER_SLOT -> -30..30
         [] k = SLOT_COUNT * FIELDS_PER_SLOT + 1 -> 0..199
         [] OTHER -> -1..1

build(op, a, b, cond, imm) ==
  IF op \in FORMAT_N THEN encode(op, 0, 0, 0, 0)
  ELSE IF op \in FORMAT_R THEN encode(op, IF op = 7 THEN regField(intDigit(a, 0) + 3 * intDigit(a, 1) + 4, 3) ELSE a, 0, 0, 0)
  ELSE IF op \in FORMAT_RR THEN encode(op, a, b, 0, 0)
  ELSE IF op \in FORMAT_RI \cup FORMAT_RS THEN encode(op, a, 0, 0, imm)
  ELSE IF op \in FORMAT_M THEN encode(op, a, b, 0, imm)
  ELSE IF op \in FORMAT_BT THEN encode(op, cond, 0, 0, imm)
  ELSE IF op \in FORMAT_S THEN encode(op, 0, 0, 0, posmod(imm, 11))
  ELSE encode(op, 0, 0, 0, imm)

slotWord(d, i) ==
  LET base == i * FIELDS_PER_SLOT
  IN build(d[base + 1], d[base + 2], d[base + 3], d[base + 4], 3 * d[base + 5])

generated(d) ==
  LET seed == d[SLOT_COUNT * FIELDS_PER_SLOT + 1]
      poison == d[SLOT_COUNT * FIELDS_PER_SLOT + 2]
      garbage == d[SLOT_COUNT * FIELDS_PER_SLOT + 3]
      body == <<encode(12, regField(0, 3), 0, 0, seed)>> \o [i \in 1..SLOT_COUNT |-> slotWord(d, i - 1)]
      program == Append(body, IF garbage = 1 THEN encode(0, 0, 0, 0, 0) ELSE encode(2, 0, 0, 0, 0))
      loaded == load(program, SIZE, BUDGET_STEPS, INPUT)
  IN IF poison < loaded.limit THEN [loaded EXCEPT !.bad = {poison}] ELSE loaded

unloaded == load(<<>>, SIZE, BUDGET_STEPS, INPUT)

VARIABLES draws, machine, previous

Init == draws = <<>> /\ machine = unloaded /\ previous = unloaded

Draw ==
  /\ Len(draws) < DRAW_COUNT
  /\ \E choice \in drawChoices(Len(draws)) :
       LET drawn == Append(draws, choice)
           next == IF Len(drawn) = DRAW_COUNT THEN generated(drawn) ELSE machine
       IN /\ draws' = drawn
          /\ machine' = next
          /\ previous' = next

Step ==
  /\ Len(draws) = DRAW_COUNT
  /\ previous' = machine
  /\ machine' = stepMachine(machine)
  /\ UNCHANGED draws

Next == Draw \/ Step

invWellTyped == wellTyped(machine)

invStoppedIsAbsorbing == previous.mode # "run" => machine = previous

invFaultLeavesRegisters ==
  (previous.mode = "run" /\ machine.mode = "fault") =>
    machine.regs = previous.regs /\ machine.ip = previous.ip /\ machine.sp = previous.sp

witnessNoExit == machine.mode # "exit"
witnessNoIllegal == machine.fault # ILLEGAL
witnessNoDivZero == machine.fault # DIVZERO
witnessNoStack == machine.fault # STACK
witnessNoMemory == machine.fault # MEMORY
witnessNoBudget == machine.fault # BUDGET
witnessNoBadTrit == machine.fault # BADTRIT
witnessNoHostEvent == machine.events = <<>>

witnessNoStop == Len(draws) < DRAW_COUNT \/ machine.mode = "run"
====
