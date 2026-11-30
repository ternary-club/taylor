module taylor {

  pure def pow3(n: int): int = 3^n

  pure def posmod(x: int, m: int): int = ((x % m) + m) % m

  pure def half(n: int): int = (pow3(n) - 1) / 2

  pure def inRange(x: int, n: int): bool = -half(n) <= x and x <= half(n)

  pure def wrap(x: int, n: int): int = {
    val r = posmod(x + half(n), pow3(n))
    r - half(n)
  }

  pure def sign(x: int): int = if (x > 0) 1 else if (x < 0) -1 else 0

  pure def digit(x: int, i: int): int = wrap((x - wrap(x, i)) / pow3(i), 1)

  pure def fromDigits(ds: List[int]): int =
    ds.indices().fold(0, (acc, i) => acc + ds[i] * pow3(i))

  pure def tritwise2(f: (int, int) => int, x: int, y: int, n: int): int =
    0.to(n - 1).fold(0, (acc, i) => acc + f(digit(x, i), digit(y, i)) * pow3(i))

  pure def tritwise1(f: int => int, x: int, n: int): int =
    0.to(n - 1).fold(0, (acc, i) => acc + f(digit(x, i)) * pow3(i))

  pure def tmin(a: int, b: int): int = if (a < b) a else b
  pure def tmax(a: int, b: int): int = if (a > b) a else b
  pure def tnmin(a: int, b: int): int = -tmin(a, b)
  pure def tnmax(a: int, b: int): int = -tmax(a, b)
  pure def txor(a: int, b: int): int = -(a * b)
  pure def tsum(a: int, b: int): int = wrap(a + b, 1)
  pure def tcons(a: int, b: int): int = if (a == b) a else 0
  pure def tany(a: int, b: int): int = sign(a + b)
  pure def tisf(a: int): int = if (a == -1) 1 else -1
  pure def tisu(a: int): int = if (a == 0) 1 else -1
  pure def tist(a: int): int = if (a == 1) 1 else -1
  pure def tcld(a: int): int = tmin(a, 0)
  pure def tclu(a: int): int = tmax(a, 0)


  pure val TRYTE = 9
  pure val WORD = 27
  pure val TRIPLE = 81


  pure def viewTrits(view: int): int =
    if (view == 1) 9 else if (view == 2) 18 else if (view == 3) 27 else if (view == 4) 81 else 0

  pure def viewTrytes(view: int): int = viewTrits(view) / TRYTE


  pure val ILLEGAL = 1
  pure val BADTRIT = 2
  pure val MEMORY = 3
  pure val DIVZERO = 4
  pure val STACK = 5
  pure val VERSION = 6
  pure val BUDGET = 7


  pure val E_EOF = -1
  pure val E_DENIED = -2
  pure val E_UNKNOWN = -3
  pure val E_BADARG = -4
  pure val E_IO = -5

  type Event = { service: int, a: int, b: int, c: int, result: int, error: int }

  type Machine = {
    regs: List[int],
    ip: int,
    sp: int,
    s: int,
    c: int,
    v: int,
    mem: int -> int,
    bad: Set[int],
    files: bool,
    size: int,
    limit: int,
    mode: str,
    fault: int,
    exitStatus: int,
    steps: int,
    budget: int,
    input: List[int],
    events: List[Event]
  }


  type Reg = { ok: bool, row: int, view: int }

  pure def decodeReg(f: int): Reg = {
    val row = digit(f, 0) + 3 * digit(f, 1)
    val view = digit(f, 2) + 3 * digit(f, 3)
    val legal =
      if (view == 0) row == 0
      else if (view == 4) row == -4 or row == -1 or row == 2
      else view >= 1 and view <= 3
    { ok: legal, row: row + 4, view: view }
  }

  type Instr = {
    op: int, a: int, b: int, long: int, short: int
  }

  pure def decode(w: int): Instr = {
    op: digit(w, 0) + 3 * digit(w, 1) + 9 * digit(w, 2) + 27 * digit(w, 3),
    a: digit(w, 4) + 3 * digit(w, 5) + 9 * digit(w, 6) + 27 * digit(w, 7),
    b: digit(w, 8) + 3 * digit(w, 9) + 9 * digit(w, 10) + 27 * digit(w, 11),
    long: digit(w, 12),
    short: (w - wrap(w, 13)) / pow3(13)
  }

  pure def encode(op: int, a: int, b: int, long: int, short: int): int =
    op + pow3(4) * a + pow3(8) * b + pow3(12) * long + pow3(13) * short

  pure def regField(row: int, view: int): int = (row - 4) + 9 * view


  pure def readReg(m: Machine, r: Reg): int =
    if (r.view == 4)
      m.regs[r.row] + m.regs[r.row + 1] * pow3(WORD) + m.regs[r.row + 2] * pow3(2 * WORD)
    else if (r.view == 0) 0
    else wrap(m.regs[r.row], viewTrits(r.view))

  pure def writeReg(m: Machine, r: Reg, x: int): Machine =
    if (r.view == 4) {
      val t = wrap(x, TRIPLE)
      val w0 = wrap(t, WORD)
      val rest = (t - w0) / pow3(WORD)
      val w1 = wrap(rest, WORD)
      val w2 = (rest - w1) / pow3(WORD)
      m.with("regs", m.regs.replaceAt(r.row, w0).replaceAt(r.row + 1, w1).replaceAt(r.row + 2, w2))
    } else {
      val n = viewTrits(r.view)
      val old = m.regs[r.row]
      m.with("regs", m.regs.replaceAt(r.row, old - wrap(old, n) + wrap(x, n)))
    }


  pure def inMemory(m: Machine, addr: int, n: int): bool = addr >= 0 and addr + n <= m.size

  pure def badIn(m: Machine, addr: int, n: int): bool = 0.to(n - 1).exists(i => m.bad.contains(addr + i))

  pure def cell(m: Machine, addr: int): int = if (m.mem.keys().contains(addr)) m.mem.get(addr) else 0

  pure def readMem(m: Machine, addr: int, n: int): int =
    0.to(n - 1).fold(0, (acc, i) => acc + cell(m, addr + i) * pow3(TRYTE * i))

  pure def writeMem(m: Machine, addr: int, n: int, x: int): Machine =
    0.to(n - 1).fold(m, (acc, i) => {
      val t = digitTryte(x, i)
      acc.with("mem", acc.mem.put(addr + i, t)).with("bad", acc.bad.exclude(Set(addr + i)))
    })

  pure def digitTryte(x: int, i: int): int = wrap((x - wrap(x, TRYTE * i)) / pow3(TRYTE * i), TRYTE)


  pure def faulted(m: Machine, code: int): Machine = m.with("mode", "fault").with("fault", code)

  pure def setS(m: Machine, x: int): Machine = m.with("s", sign(x)).with("c", 0).with("v", 0)

  pure def setArith(m: Machine, exact: int, n: int, carryIsTrit: bool): Machine = {
    val written = wrap(exact, n)
    val k = (exact - written) / pow3(n)
    m.with("s", sign(written)).with("c", if (carryIsTrit) k else 0).with("v", sign(k))
  }

  pure def advance(m: Machine, nextIp: int): Machine = m.with("ip", nextIp).with("steps", m.steps + 1)


  pure def tritOp(op: int, x: int, y: int, n: int): int =
    if (op == 31) tritwise2(tmin, x, y, n)
    else if (op == 32) tritwise2(tmax, x, y, n)
    else if (op == 33) tritwise2(tnmin, x, y, n)
    else if (op == 34) tritwise2(tnmax, x, y, n)
    else if (op == 35) tritwise2(txor, x, y, n)
    else if (op == 36) tritwise2(tsum, x, y, n)
    else if (op == 37) tritwise2(tcons, x, y, n)
    else tritwise2(tany, x, y, n)

  pure def monoOp(op: int, x: int, n: int): int =
    if (op == 39) tritwise1(tisf, x, n)
    else if (op == 40) tritwise1(tisu, x, n)
    else if (op == -1) tritwise1(tist, x, n)
    else if (op == -2) tritwise1(tcld, x, n)
    else tritwise1(tclu, x, n)

  pure val FORMAT_N = Set(1, 2, 6)
  pure val FORMAT_R = Set(7, 14, 15, 23, 24, 25, 39, 40, -1, -2, -3)
  pure val FORMAT_RR = Set(13, 16, 17, 18, 19, 20, 21, 22, 27, 31, 32, 33, 34, 35, 36, 37, 38)
  pure val FORMAT_RI = Set(12, 26, 28)
  pure val FORMAT_RS = Set(29, 30)
  pure val FORMAT_M = Set(10, 11)
  pure val FORMAT_J = Set(4, 5)
  pure val FORMAT_BT = Set(8)
  pure val FORMAT_B3 = Set(9)
  pure val FORMAT_S = Set(3)

  pure def usesImm(op: int): bool =
    FORMAT_RI.contains(op) or FORMAT_RS.contains(op) or FORMAT_M.contains(op) or FORMAT_J.contains(op)
      or FORMAT_BT.contains(op) or FORMAT_B3.contains(op) or FORMAT_S.contains(op)

  pure def wellFormed(i: Instr): bool = {
    val ra = decodeReg(i.a)
    val rb = decodeReg(i.b)
    val immOk =
      if (FORMAT_B3.contains(i.op)) i.long == 1 and i.short == 0
      else if (usesImm(i.op)) i.long == 0 or (i.long == 1 and i.short == 0)
      else i.long == 0 and i.short == 0
    val aOk =
      if (FORMAT_R.contains(i.op) or FORMAT_RR.contains(i.op) or FORMAT_RI.contains(i.op) or FORMAT_RS.contains(i.op) or FORMAT_M.contains(i.op))
        ra.ok and ra.view != 0
      else if (FORMAT_BT.contains(i.op))
        digit(i.a, 1) != 0 and digit(i.a, 2) == 0 and digit(i.a, 3) == 0
      else i.a == 0
    val bOk =
      if (FORMAT_RR.contains(i.op)) rb.ok and rb.view != 0
      else if (FORMAT_M.contains(i.op)) rb.ok
      else i.b == 0
    val jrOk = if (i.op == 7) ra.view == 3 else true
    immOk and aOk and bOk and jrOk
  }

  pure def known(op: int): bool =
    FORMAT_N.contains(op) or FORMAT_R.contains(op) or FORMAT_RR.contains(op) or FORMAT_RI.contains(op)
      or FORMAT_RS.contains(op) or FORMAT_M.contains(op) or FORMAT_J.contains(op) or FORMAT_BT.contains(op)
      or FORMAT_B3.contains(op) or FORMAT_S.contains(op)

  pure def argsReadInvalidTryte(m: Machine, service: int, a: int, b: int, c: int): bool =
    m.files and (
      (service == 5 and b >= 0 and inMemory(m, a, b) and badIn(m, a, b))
      or (service == 7 and c >= 0 and inMemory(m, b, c) and badIn(m, b, c)))

  pure def fileError(m: Machine, service: int, a: int, b: int, c: int): int =
    if (not(m.files)) E_DENIED
    else if (service == 5)
      if (b < 0 or not(inMemory(m, a, b))) E_BADARG
      else if (0.to(b - 1).exists(i => cell(m, a + i) <= 0)) E_BADARG
      else E_IO
    else E_BADARG

  pure def hostCall(m: Machine, service: int, nextIp: int): Machine =
    if (argsReadInvalidTryte(m, service, m.regs[0], m.regs[1], m.regs[2])) faulted(m, BADTRIT)
    else serve(m, service, nextIp)

  pure def serve(m: Machine, service: int, nextIp: int): Machine = {
    val a = m.regs[0]
    val b = m.regs[1]
    val c = m.regs[2]
    val outcome =
      if (service == 0) { result: 0, error: 0, input: m.input }
      else if (service == 1) { result: 0, error: if (b >= 0 and b <= 2) 0 else E_BADARG, input: m.input }
      else if (service == 2) { result: 0, error: if (a >= 0 and a <= 1114111 and not(a >= 55296 and a <= 57343)) 0 else E_BADARG, input: m.input }
      else if (service == 3 or service == 4)
        if (m.input.length() == 0) { result: 0, error: E_EOF, input: m.input }
        else { result: wrap(m.input[0], WORD), error: 0, input: m.input.slice(1, m.input.length()) }
      else if (service >= 5 and service <= 8) { result: 0, error: fileError(m, service, a, b, c), input: m.input }
      else if (service == 9) { result: m.steps, error: 0, input: m.input }
      else { result: 0, error: E_UNKNOWN, input: m.input }
    val ev = { service: service, a: a, b: b, c: c, result: outcome.result, error: outcome.error }
    val logged = m.with("events", m.events.append(ev)).with("input", outcome.input)
    if (service == 0)
      logged.with("mode", "exit").with("exitStatus", a).with("steps", m.steps + 1)
    else
      logged
        .with("regs", m.regs.replaceAt(0, outcome.result).replaceAt(1, outcome.error))
        .with("s", sign(outcome.error)).with("c", 0).with("v", 0)
        .advance(nextIp)
  }

  pure def push(m: Machine, n: int, x: int): Machine =
    if (m.sp - n < m.limit) faulted(m, STACK)
    else writeMem(m.with("sp", m.sp - n), m.sp - n, n, x)

  pure def execute(m: Machine): Machine = {
    if (not(inMemory(m, m.ip, 3))) faulted(m, MEMORY)
    else if (badIn(m, m.ip, 3)) faulted(m, BADTRIT)
    else {
      val i = decode(readMem(m, m.ip, 3))
      if (not(known(i.op)) or not(wellFormed(i))) faulted(m, ILLEGAL)
      else {
        val hasLong = usesImm(i.op) and i.long == 1
        if (hasLong and not(inMemory(m, m.ip + 3, 3))) faulted(m, MEMORY)
        else if (hasLong and badIn(m, m.ip + 3, 3)) faulted(m, BADTRIT)
        else {
          val imm = if (hasLong) readMem(m, m.ip + 3, 3) else i.short
          val nextIp = m.ip + (if (hasLong) 6 else 3)
          val ra = decodeReg(i.a)
          val rb = decodeReg(i.b)
          val n = viewTrits(ra.view)
          val x = readReg(m, ra)
          val y = readReg(m, rb)
          val yn = wrap(y, n)
          val immn = wrap(imm, n)
          val op = i.op
          if (op == 1) m.advance(nextIp)
          else if (op == 2) m.with("mode", "exit").with("exitStatus", 0).with("steps", m.steps + 1)
          else if (op == 3) hostCall(m, imm, nextIp)
          else if (op == 4) m.advance(nextIp + imm)
          else if (op == 5) {
            val p = push(m, 3, nextIp)
            if (p.mode == "fault") p else p.advance(nextIp + imm)
          }
          else if (op == 6) {
            if (m.sp + 3 > m.size) faulted(m, STACK)
            else if (badIn(m, m.sp, 3)) faulted(m, BADTRIT)
            else m.with("sp", m.sp + 3).advance(readMem(m, m.sp, 3))
          }
          else if (op == 7) m.advance(x)
          else if (op == 8) {
            val cond = digit(i.a, 0)
            val pol = digit(i.a, 1)
            val taken = if (pol == 1) m.s == cond else m.s != cond
            m.advance(if (taken) nextIp + imm else nextIp)
          }
          else if (op == 9) {
            val off = if (m.s == -1) digitTryte(imm, 0) else if (m.s == 0) digitTryte(imm, 1) else digitTryte(imm, 2)
            m.advance(nextIp + off)
          }
          else if (op == 10 or op == 11) {
            val addr = y + imm
            val k = viewTrytes(ra.view)
            if (not(inMemory(m, addr, k))) faulted(m, MEMORY)
            else if (op == 10)
              if (badIn(m, addr, k)) faulted(m, BADTRIT)
              else {
                val val0 = readMem(m, addr, k)
                writeReg(m, ra, val0).setS(val0).advance(nextIp)
              }
            else writeMem(m, addr, k, x).advance(nextIp)
          }
          else if (op == 12) writeReg(m, ra, imm).setArith(imm, n, false).advance(nextIp)
          else if (op == 13) writeReg(m, ra, y).setArith(y, n, false).advance(nextIp)
          else if (op == 14) {
            val p = push(m, viewTrytes(ra.view), x)
            if (p.mode == "fault") p else p.advance(nextIp)
          }
          else if (op == 15) {
            val k = viewTrytes(ra.view)
            if (m.sp + k > m.size) faulted(m, STACK)
            else if (badIn(m, m.sp, k)) faulted(m, BADTRIT)
            else {
              val val0 = readMem(m, m.sp, k)
              writeReg(m.with("sp", m.sp + k), ra, val0).setS(val0).advance(nextIp)
            }
          }
          else if (op == 16) writeReg(m, ra, x + yn).setArith(x + yn, n, true).advance(nextIp)
          else if (op == 17) writeReg(m, ra, x + yn + m.c).setArith(x + yn + m.c, n, true).advance(nextIp)
          else if (op == 18) writeReg(m, ra, x - yn).setArith(x - yn, n, true).advance(nextIp)
          else if (op == 19) writeReg(m, ra, x - yn + m.c).setArith(x - yn + m.c, n, true).advance(nextIp)
          else if (op == 20) writeReg(m, ra, x * yn).setArith(x * yn, n, false).advance(nextIp)
          else if (op == 21 or op == 22) {
            if (yn == 0) faulted(m, DIVZERO)
            else {
              val q = sign(x) * sign(yn) * (abs(x) / abs(yn))
              val r = if (op == 21) q else x - q * yn
              writeReg(m, ra, r).setArith(r, n, false).advance(nextIp)
            }
          }
          else if (op == 23) writeReg(m, ra, -x).setArith(-x, n, true).advance(nextIp)
          else if (op == 24) writeReg(m, ra, x + 1).setArith(x + 1, n, true).advance(nextIp)
          else if (op == 25) writeReg(m, ra, x - 1).setArith(x - 1, n, true).advance(nextIp)
          else if (op == 26) writeReg(m, ra, x + immn).setArith(x + immn, n, true).advance(nextIp)
          else if (op == 27) m.setS(x - y).advance(nextIp)
          else if (op == 28) m.setS(x - imm).advance(nextIp)
          else if (op == 29) {
            if (imm < 0 or imm > TRIPLE) faulted(m, ILLEGAL)
            else writeReg(m, ra, x * pow3(imm)).setArith(x * pow3(imm), n, false).advance(nextIp)
          }
          else if (op == 30) {
            if (imm < 0 or imm > TRIPLE) faulted(m, ILLEGAL)
            else {
              val r = (x - wrap(x, imm)) / pow3(imm)
              writeReg(m, ra, r).setArith(r, n, false).advance(nextIp)
            }
          }
          else if (op >= 31 and op <= 38) {
            val r = tritOp(op, x, yn, n)
            writeReg(m, ra, r).setS(r).advance(nextIp)
          }
          else {
            val r = monoOp(op, x, n)
            writeReg(m, ra, r).setS(r).advance(nextIp)
          }
        }
      }
    }
  }

  pure def abs(x: int): int = if (x < 0) -x else x

  pure def stepMachine(m: Machine): Machine =
    if (m.mode != "run") m
    else if (m.steps >= m.budget) faulted(m, BUDGET)
    else execute(m)

  pure def load(program: List[int], memSize: int, budget: int, input: List[int]): Machine = {
    val image = program.indices().fold(Map(), (acc, i) =>
      0.to(2).fold(acc, (a2, t) => a2.put(3 * i + t, digitTryte(program[i], t))))
    {
      regs: [0, 0, 0, 0, 0, 0, 0, 0, 0],
      ip: 0,
      sp: memSize,
      s: 0,
      c: 0,
      v: 0,
      mem: image,
      bad: Set(),
      files: false,
      size: memSize,
      limit: 3 * program.length(),
      mode: "run",
      fault: 0,
      exitStatus: 0,
      steps: 0,
      budget: budget,
      input: input,
      events: []
    }
  }


  pure def wellTyped(m: Machine): bool = and {
    m.regs.length() == 9,
    m.regs.indices().forall(i => inRange(m.regs[i], WORD)),
    m.mem.keys().forall(k => inRange(m.mem.get(k), TRYTE)),
    m.limit <= m.sp and m.sp <= m.size,
    Set(-1, 0, 1).contains(m.s),
    Set(-1, 0, 1).contains(m.c),
    Set(-1, 0, 1).contains(m.v),
    m.steps <= m.budget,
    Set("run", "exit", "fault").contains(m.mode),
    m.mode == "fault" iff m.fault != 0,
  }


  pure val SIZE = 81

  var machine: Machine
  var previous: Machine

  pure val opcodes = (-3).to(40).exclude(Set(0, 9))
  pure val validRegs = 0.to(8).map(r => 1.to(3).map(v => regField(r, v))).flatten()
    .union(Set(regField(0, 4), regField(3, 4), regField(6, 4)))
  pure val conditions = Set(-1, 0, 1).map(c => Set(1, -1).map(p => c + 3 * p)).flatten()

  pure def build(op: int, a: int, b: int, cond: int, imm: int): int =
    if (FORMAT_N.contains(op)) encode(op, 0, 0, 0, 0)
    else if (FORMAT_R.contains(op)) encode(op, if (op == 7) regField(digit(a, 0) + 3 * digit(a, 1) + 4, 3) else a, 0, 0, 0)
    else if (FORMAT_RR.contains(op)) encode(op, a, b, 0, 0)
    else if (FORMAT_RI.contains(op) or FORMAT_RS.contains(op)) encode(op, a, 0, 0, imm)
    else if (FORMAT_M.contains(op)) encode(op, a, b, 0, imm)
    else if (FORMAT_BT.contains(op)) encode(op, cond, 0, 0, imm)
    else if (FORMAT_S.contains(op)) encode(op, 0, 0, 0, posmod(imm, 11))
    else encode(op, 0, 0, 0, imm)

  pure val SLOT_COUNT = 6

  action init = {
    nondet ops = 0.to(SLOT_COUNT - 1).setOfMaps(opcodes).oneOf()
    nondet as = 0.to(SLOT_COUNT - 1).setOfMaps(validRegs).oneOf()
    nondet bs = 0.to(SLOT_COUNT - 1).setOfMaps(validRegs.union(Set(0))).oneOf()
    nondet cs = 0.to(SLOT_COUNT - 1).setOfMaps(conditions).oneOf()
    nondet imms = 0.to(SLOT_COUNT - 1).setOfMaps((-9).to(9)).oneOf()
    nondet seed = (-30).to(30).oneOf()
    nondet garbage = (-1).to(1).oneOf()
    nondet poison = 0.to(199).oneOf()
    val body = 0.to(SLOT_COUNT - 1).fold([encode(12, regField(0, 3), 0, 0, seed)], (acc, i) =>
      acc.append(build(ops.get(i), as.get(i), bs.get(i), cs.get(i), 3 * imms.get(i))))
    val program = body.append(if (garbage == 1) encode(0, 0, 0, 0, 0) else encode(2, 0, 0, 0, 0))
    val loaded = load(program, SIZE, 30, [65, 7625597484990, -7])
    val m0 = if (poison < loaded.limit) loaded.with("bad", Set(poison)) else loaded
    all { machine' = m0, previous' = m0 }
  }

  action step = all {
    previous' = machine,
    machine' = stepMachine(machine),
  }

  val invWellTyped = wellTyped(machine)

  val invStoppedIsAbsorbing = previous.mode != "run" implies machine == previous

  val invFaultLeavesRegisters = (previous.mode == "run" and machine.mode == "fault") implies
    (machine.regs == previous.regs and machine.ip == previous.ip and machine.sp == previous.sp)

  val invariants = and { invWellTyped, invStoppedIsAbsorbing, invFaultLeavesRegisters }


  val witnessNoExit = machine.mode != "exit"
  val witnessNoIllegal = machine.fault != ILLEGAL
  val witnessNoDivZero = machine.fault != DIVZERO
  val witnessNoStack = machine.fault != STACK
  val witnessNoMemory = machine.fault != MEMORY
  val witnessNoBudget = machine.fault != BUDGET
  val witnessNoBadTrit = machine.fault != BADTRIT
  val witnessNoHostEvent = machine.events.length() == 0
}
