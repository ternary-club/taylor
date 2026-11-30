module taylor_test {
  import taylor.* from "./taylor"
  import isa_tables.* from "./isa_tables"

  pure def rf(row: int, view: int): int = regField(row, view)

  pure def ldi(row: int, view: int, v: int): List[int] =
    if (inRange(v, 14)) [encode(12, rf(row, view), 0, 0, v)]
    else [encode(12, rf(row, view), 0, 1, 0), v]

  pure def rr(op: int, ra: int, rb: int): List[int] = [encode(op, ra, rb, 0, 0)]

  pure val HALT_W = [encode(2, 0, 0, 0, 0)]

  pure def runFor(m: Machine, n: int): Machine = 1.to(n).fold(m, (acc, i) => stepMachine(acc))

  pure def exec(program: List[int], input: List[int]): Machine = runFor(load(program, 243, 400, input), 410)

  pure def tryteOf(m: Machine, row: int): int = wrap(m.regs[row], TRYTE)


  pure val EDGES = Set(-9841, -9840, -4921, -1, 0, 1, 4920, 9840, 9841)

  pure def addCase(a: int, b: int): bool = {
    val m = exec(ldi(0, 1, a).concat(ldi(1, 1, b)).concat(rr(16, rf(0, 1), rf(1, 1))).concat(HALT_W), [])
    val exact = a + b
    and {
      m.mode == "exit",
      tryteOf(m, 0) == wrap(exact, TRYTE),
      m.c == (exact - wrap(exact, TRYTE)) / pow3(TRYTE),
      m.s == sign(wrap(exact, TRYTE)),
    }
  }

  pure def subCase(a: int, b: int): bool = {
    val m = exec(ldi(0, 1, a).concat(ldi(1, 1, b)).concat(rr(18, rf(0, 1), rf(1, 1))).concat(HALT_W), [])
    tryteOf(m, 0) == wrap(a - b, TRYTE) and m.c == (a - b - wrap(a - b, TRYTE)) / pow3(TRYTE)
  }

  pure def mulCase(a: int, b: int): bool = {
    val m = exec(ldi(0, 1, a).concat(ldi(1, 1, b)).concat(rr(20, rf(0, 1), rf(1, 1))).concat(HALT_W), [])
    tryteOf(m, 0) == wrap(a * b, TRYTE) and m.v == sign((a * b - wrap(a * b, TRYTE)) / pow3(TRYTE))
  }

  run addIsModularArithmeticTest = assert(EDGES.forall(a => EDGES.forall(b => addCase(a, b))))
  run subIsModularArithmeticTest = assert(EDGES.forall(a => EDGES.forall(b => subCase(a, b))))
  run mulIsModularArithmeticTest = assert(EDGES.forall(a => EDGES.forall(b => mulCase(a, b))))

  pure def divmod(a: int, b: int): (int, int) = {
    val q = exec(ldi(0, 3, a).concat(ldi(1, 3, b)).concat(rr(21, rf(0, 3), rf(1, 3))).concat(HALT_W), [])
    val r = exec(ldi(0, 3, a).concat(ldi(1, 3, b)).concat(rr(22, rf(0, 3), rf(1, 3))).concat(HALT_W), [])
    (q.regs[0], r.regs[0])
  }

  run divTruncatesTowardZeroTest = assert(and {
    divmod(7, 2) == (3, 1),
    divmod(-7, 2) == (-3, -1),
    divmod(7, -2) == (-3, 1),
    divmod(-7, -2) == (3, -1),
  })

  run shrRoundsToNearestTest = assert(and {
    exec(ldi(0, 3, 4).concat([encode(30, rf(0, 3), 0, 0, 1)]).concat(HALT_W), []).regs[0] == 1,
    exec(ldi(0, 3, 5).concat([encode(30, rf(0, 3), 0, 0, 1)]).concat(HALT_W), []).regs[0] == 2,
    exec(ldi(0, 3, -5).concat([encode(30, rf(0, 3), 0, 0, 1)]).concat(HALT_W), []).regs[0] == -2,
  })


  pure val X9 = fromDigits([-1, -1, -1, 0, 0, 0, 1, 1, 1])
  pure val Y9 = fromDigits([-1, 0, 1, -1, 0, 1, -1, 0, 1])
  pure val X3 = fromDigits([-1, 0, 1])

  pure def dyadicHolds(op: int, table: List[List[int]]): bool = {
    val m = exec(ldi(0, 1, X9).concat(ldi(1, 1, Y9)).concat(rr(op, rf(0, 1), rf(1, 1))).concat(HALT_W), [])
    0.to(2).forall(i => 0.to(2).forall(j => digit(m.regs[0], 3 * i + j) == table[i][j]))
  }

  pure def monadicHolds(op: int, table: List[int]): bool = {
    val m = exec(ldi(0, 1, X3).concat([encode(op, rf(0, 1), 0, 0, 0)]).concat(HALT_W), [])
    0.to(2).forall(i => digit(m.regs[0], i) == table[i])
  }

  pure def allDyadicHold(tables: List[(int, List[List[int]])]): bool =
    tables.indices().forall(k => dyadicHolds(tables[k]._1, tables[k]._2))

  run dyadicTruthTablesTest = assert(allDyadicHold(dyadicTables))

  run monadicTruthTablesTest = assert(monadicTables.indices().forall(k => monadicHolds(monadicTables[k]._1, monadicTables[k]._2)))

  run negIsTritwiseNotTest = assert(digit(exec(ldi(0, 1, X3).concat([encode(23, rf(0, 1), 0, 0, 0)]).concat(HALT_W), []).regs[0], 0) == 1)


  pure val mutatedTables = dyadicTables.replaceAt(4, (dyadicTables[4]._1, [[1, 0, 1], [0, 0, 0], [1, 0, -1]]))

  run harnessDetectsMutatedTableTest = assert(not(allDyadicHold(mutatedTables)))


  pure def branchTaken(a: int, b: int, cond: int, pol: int): bool = {
    val prog = ldi(0, 3, a).concat(ldi(1, 3, b)).concat(rr(27, rf(0, 3), rf(1, 3)))
      .concat([encode(8, cond + 3 * pol, 0, 0, 3)]).concat(ldi(2, 3, 1)).concat(HALT_W)
    exec(prog, []).regs[2] == 0
  }

  pure def relation(a: int, b: int, rel: str): bool =
    if (rel == "<") a < b else if (rel == "=") a == b else if (rel == ">") a > b
    else if (rel == ">=") a >= b else if (rel == "<=") a <= b else a != b

  pure val RELATIONS = [("<", -1, 1), ("=", 0, 1), (">", 1, 1), (">=", -1, -1), ("<=", 1, -1), ("!=", 0, -1)]

  run sixRelationsTest = assert(Set((1, 2), (2, 2), (3, 2), (-9, 4)).forall(p =>
    RELATIONS.indices().forall(k =>
      branchTaken(p._1, p._2, RELATIONS[k]._2, RELATIONS[k]._3) == relation(p._1, p._2, RELATIONS[k]._1))))

  pure def threeWay(v: int): int = {
    val offsets = 0 + 6 * pow3(9) + 12 * pow3(18)
    val prog = ldi(0, 3, v).concat([encode(9, 0, 0, 1, 0), offsets])
      .concat(ldi(2, 3, 1)).concat(HALT_W).concat(ldi(2, 3, 2)).concat(HALT_W).concat(ldi(2, 3, 3)).concat(HALT_W)
    exec(prog, []).regs[2]
  }

  run threeWayBranchTest = assert(threeWay(-5) == 1 and threeWay(0) == 2 and threeWay(5) == 3)


  run subroutineCallAndReturnTest = {
    val prog = ldi(0, 3, 41).concat([encode(5, 0, 0, 0, 3)]).concat(HALT_W)
      .concat([encode(24, rf(0, 3), 0, 0, 0), encode(6, 0, 0, 0, 0)])
    val m = exec(prog, [])
    assert(m.mode == "exit" and m.regs[0] == 42 and m.sp == 243)
  }

  run popOnEmptyStackFaultsTest = assert(exec([encode(15, rf(0, 3), 0, 0, 0)], []).fault == STACK)

  run pushPastLimitFaultsTest = {
    val prog = [encode(14, rf(0, 4), 0, 0, 0), encode(4, 0, 0, 0, -6)]
    assert(exec(prog, []).fault == STACK)
  }


  run zeroWordIsIllegalTest = assert(exec([0], []).fault == ILLEGAL)
  run nonCanonicalFieldIsIllegalTest = assert(exec([encode(1, 1, 0, 0, 0)], []).fault == ILLEGAL)
  run divideByZeroFaultsTest = assert(exec(ldi(0, 3, 5).concat(rr(21, rf(0, 3), rf(1, 3))), []).fault == DIVZERO)
  run loadOutsideMemoryFaultsTest = assert(exec([encode(10, rf(0, 3), 0, 1, 0), 100000], []).fault == MEMORY)
  run runningOffMemoryFaultsTest = assert(exec([encode(4, 0, 0, 0, 300)], []).fault == MEMORY)
  run infiniteLoopExhaustsBudgetTest = assert(exec([encode(4, 0, 0, 0, -3)], []).fault == BUDGET)

  run doubleOneFaultsTest = {
    val m0 = load([encode(10, rf(0, 1), 0, 0, 60)].concat(HALT_W), 243, 10, [])
    val m = runFor(m0.with("bad", Set(60)), 5)
    assert(m.fault == BADTRIT)
  }

  run faultIsAbsorbingTest = {
    val m = exec([0], [])
    assert(stepMachine(m) == m)
  }


  run writeIntEmitsEventTest = {
    val m = exec(ldi(0, 3, -12).concat(ldi(1, 3, 1)).concat([encode(3, 0, 0, 0, 1)]).concat(HALT_W), [])
    assert(m.events == [{ service: 1, a: -12, b: 1, c: 0, result: 0, error: 0 }] and m.exitStatus == 0)
  }

  run readCharThenEndOfInputTest = {
    val m = exec([encode(3, 0, 0, 0, 3), encode(3, 0, 0, 0, 3)].concat(HALT_W), [65])
    assert(and {
      m.events[0].result == 65, m.events[0].error == 0,
      m.events[1].error == E_EOF, m.regs[1] == E_EOF, m.s == -1,
    })
  }

  run filesDeniedByModelHostTest = assert(exec([encode(3, 0, 0, 0, 5)].concat(HALT_W), []).regs[1] == E_DENIED)
  run readIntWrapsToAWordTest = {
    val m = exec([encode(3, 0, 0, 0, 4), encode(3, 0, 0, 0, 3)].concat(HALT_W), [7625597484990, -7625597484990])
    assert(m.regs[0] == -3 and m.events[0].result == 3 and m.events[1].result == -3)
  }

  pure def withFiles(program: List[int], data: List[int], bad: Set[int]): Machine = {
    val m0 = load(program, 243, 400, [])
    val m1 = data.indices().fold(m0, (acc, i) => acc.with("mem", acc.mem.put(60 + i, data[i])))
    runFor(m1.with("files", true).with("bad", bad), 410)
  }

  pure def callWith(a: int, b: int, c: int, service: int): List[int] =
    ldi(0, 3, a).concat(ldi(1, 3, b)).concat(ldi(2, 3, c)).concat([encode(3, 0, 0, 0, service)]).concat(HALT_W)

  run openReadingAnInvalidTryteFaultsTest = {
    val m = withFiles(callWith(60, 2, 0, 5), [97, 98], Set(61))
    assert(m.fault == BADTRIT and m.events == [] and m.ip == 9 and m.regs[1] == 2)
  }

  run writeReadingAnInvalidTryteFaultsTest = {
    val m = withFiles(callWith(0, 60, 3, 7), [65, 66, 67], Set(62))
    assert(m.fault == BADTRIT and m.events == [] and m.ip == 9)
  }

  run deniedOpenReadsNothingTest = {
    val m0 = load(callWith(60, 2, 0, 5), 243, 400, [])
    val m = runFor(m0.with("bad", Set(61)), 410)
    assert(m.mode == "exit" and m.events[0].error == E_DENIED)
  }

  run openArgumentsAreCheckedBeforeTheHostTest = assert(and {
    withFiles(callWith(240, 9, 0, 5), [], Set()).events[0].error == E_BADARG,
    withFiles(callWith(60, 2, 0, 5), [97, 0], Set()).events[0].error == E_BADARG,
    withFiles(callWith(60, 2, 0, 5), [97, 98], Set()).events[0].error == E_IO,
    withFiles(callWith(0, 60, 2, 7), [65, 256], Set()).events[0].error == E_BADARG,
    withFiles(callWith(0, 60, -1, 6), [], Set()).events[0].error == E_BADARG,
  })

  run unknownServiceIsAnErrorTest = assert(exec([encode(3, 0, 0, 0, 77)].concat(HALT_W), []).regs[1] == E_UNKNOWN)

  run exitCarriesStatusTest = {
    val m = exec(ldi(0, 3, 3).concat([encode(3, 0, 0, 0, 0)]), [])
    assert(m.mode == "exit" and m.exitStatus == 3 and m.events.length() == 1)
  }


  run narrowWriteKeepsUpperTritsTest = {
    val m = exec(ldi(0, 3, 100000).concat(ldi(0, 1, 0)).concat(HALT_W), [])
    assert(m.regs[0] == 100000 - wrap(100000, TRYTE))
  }

  run tripleViewSpansThreeRowsTest = {
    val m = exec(ldi(0, 3, 1).concat(ldi(1, 3, 2)).concat(ldi(2, 3, 3))
      .concat([encode(24, rf(0, 4), 0, 0, 0)]).concat(HALT_W), [])
    assert(m.regs[0] == 2 and m.regs[1] == 2 and m.regs[2] == 3)
  }
}
