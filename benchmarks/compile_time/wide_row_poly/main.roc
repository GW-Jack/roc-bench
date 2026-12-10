app [run!] { pf: platform "../../platform/main.roc" }

WideEvent : [
	T0(U64),
	T1({ a : U64, b : I64 }),
	T2(U64),
	T3({ a : U64, b : I64 }),
	T4(U64),
	T5({ a : U64, b : I64 }),
	T6(U64),
	T7({ a : U64, b : I64 }),
	T8(U64),
	T9({ a : U64, b : I64 }),
	T10(U64),
	T11({ a : U64, b : I64 }),
	T12(U64),
	T13({ a : U64, b : I64 }),
	T14(U64),
	T15({ a : U64, b : I64 }),
	T16(U64),
	T17({ a : U64, b : I64 }),
	T18(U64),
	T19({ a : U64, b : I64 }),
	T20(U64),
	T21({ a : U64, b : I64 }),
	T22(U64),
	T23({ a : U64, b : I64 }),
	T24(U64),
	T25({ a : U64, b : I64 }),
	T26(U64),
	T27({ a : U64, b : I64 }),
	T28(U64),
	T29({ a : U64, b : I64 }),
	T30(U64),
	T31({ a : U64, b : I64 }),
	T32(U64),
	T33({ a : U64, b : I64 }),
	T34(U64),
	T35({ a : U64, b : I64 }),
	T36(U64),
	T37({ a : U64, b : I64 }),
	T38(U64),
	T39({ a : U64, b : I64 }),
	T40(U64),
	T41({ a : U64, b : I64 }),
	T42(U64),
	T43({ a : U64, b : I64 }),
	T44(U64),
	T45({ a : U64, b : I64 }),
	T46(U64),
	T47({ a : U64, b : I64 }),
]

make_event : U64, U64 -> WideEvent
make_event = |k, v| match k % 48 {
	0 => T0(v + 0)
	1 => T1({ a: v + 1, b: (v.to_i64_wrap()) - 1 })
	2 => T2(v + 2)
	3 => T3({ a: v + 3, b: (v.to_i64_wrap()) - 3 })
	4 => T4(v + 4)
	5 => T5({ a: v + 5, b: (v.to_i64_wrap()) - 5 })
	6 => T6(v + 6)
	7 => T7({ a: v + 7, b: (v.to_i64_wrap()) - 7 })
	8 => T8(v + 8)
	9 => T9({ a: v + 9, b: (v.to_i64_wrap()) - 9 })
	10 => T10(v + 10)
	11 => T11({ a: v + 11, b: (v.to_i64_wrap()) - 11 })
	12 => T12(v + 12)
	13 => T13({ a: v + 13, b: (v.to_i64_wrap()) - 13 })
	14 => T14(v + 14)
	15 => T15({ a: v + 15, b: (v.to_i64_wrap()) - 15 })
	16 => T16(v + 16)
	17 => T17({ a: v + 17, b: (v.to_i64_wrap()) - 17 })
	18 => T18(v + 18)
	19 => T19({ a: v + 19, b: (v.to_i64_wrap()) - 19 })
	20 => T20(v + 20)
	21 => T21({ a: v + 21, b: (v.to_i64_wrap()) - 21 })
	22 => T22(v + 22)
	23 => T23({ a: v + 23, b: (v.to_i64_wrap()) - 23 })
	24 => T24(v + 24)
	25 => T25({ a: v + 25, b: (v.to_i64_wrap()) - 25 })
	26 => T26(v + 26)
	27 => T27({ a: v + 27, b: (v.to_i64_wrap()) - 27 })
	28 => T28(v + 28)
	29 => T29({ a: v + 29, b: (v.to_i64_wrap()) - 29 })
	30 => T30(v + 30)
	31 => T31({ a: v + 31, b: (v.to_i64_wrap()) - 31 })
	32 => T32(v + 32)
	33 => T33({ a: v + 33, b: (v.to_i64_wrap()) - 33 })
	34 => T34(v + 34)
	35 => T35({ a: v + 35, b: (v.to_i64_wrap()) - 35 })
	36 => T36(v + 36)
	37 => T37({ a: v + 37, b: (v.to_i64_wrap()) - 37 })
	38 => T38(v + 38)
	39 => T39({ a: v + 39, b: (v.to_i64_wrap()) - 39 })
	40 => T40(v + 40)
	41 => T41({ a: v + 41, b: (v.to_i64_wrap()) - 41 })
	42 => T42(v + 42)
	43 => T43({ a: v + 43, b: (v.to_i64_wrap()) - 43 })
	44 => T44(v + 44)
	45 => T45({ a: v + 45, b: (v.to_i64_wrap()) - 45 })
	46 => T46(v + 46)
	47 => T47({ a: v + 47, b: (v.to_i64_wrap()) - 47 })
	_ => T0(v)
}

score_event_0 : WideEvent -> U64
score_event_0 = |ev| match ev {
	T0(x) => x.times_wrap(3).plus_wrap(0)
	T1(r) => r.a.times_wrap(4).plus_wrap(r.b.to_u64_wrap())
	T2(x) => x.times_wrap(5).plus_wrap(2)
	T3(r) => r.a.times_wrap(6).plus_wrap(r.b.to_u64_wrap())
	T4(x) => x.times_wrap(7).plus_wrap(4)
	T5(r) => r.a.times_wrap(8).plus_wrap(r.b.to_u64_wrap())
	T6(x) => x.times_wrap(9).plus_wrap(6)
	T7(r) => r.a.times_wrap(10).plus_wrap(r.b.to_u64_wrap())
	T8(x) => x.times_wrap(11).plus_wrap(8)
	T9(r) => r.a.times_wrap(12).plus_wrap(r.b.to_u64_wrap())
	T10(x) => x.times_wrap(13).plus_wrap(10)
	T11(r) => r.a.times_wrap(14).plus_wrap(r.b.to_u64_wrap())
	T12(x) => x.times_wrap(15).plus_wrap(12)
	T13(r) => r.a.times_wrap(16).plus_wrap(r.b.to_u64_wrap())
	T14(x) => x.times_wrap(17).plus_wrap(14)
	T15(r) => r.a.times_wrap(18).plus_wrap(r.b.to_u64_wrap())
	T16(x) => x.times_wrap(19).plus_wrap(16)
	T17(r) => r.a.times_wrap(20).plus_wrap(r.b.to_u64_wrap())
	T18(x) => x.times_wrap(21).plus_wrap(18)
	T19(r) => r.a.times_wrap(22).plus_wrap(r.b.to_u64_wrap())
	T20(x) => x.times_wrap(23).plus_wrap(20)
	T21(r) => r.a.times_wrap(24).plus_wrap(r.b.to_u64_wrap())
	T22(x) => x.times_wrap(25).plus_wrap(22)
	T23(r) => r.a.times_wrap(26).plus_wrap(r.b.to_u64_wrap())
	T24(x) => x.times_wrap(27).plus_wrap(24)
	T25(r) => r.a.times_wrap(28).plus_wrap(r.b.to_u64_wrap())
	T26(x) => x.times_wrap(29).plus_wrap(26)
	T27(r) => r.a.times_wrap(30).plus_wrap(r.b.to_u64_wrap())
	T28(x) => x.times_wrap(31).plus_wrap(28)
	T29(r) => r.a.times_wrap(32).plus_wrap(r.b.to_u64_wrap())
	T30(x) => x.times_wrap(33).plus_wrap(30)
	T31(r) => r.a.times_wrap(34).plus_wrap(r.b.to_u64_wrap())
	T32(x) => x.times_wrap(35).plus_wrap(32)
	T33(r) => r.a.times_wrap(36).plus_wrap(r.b.to_u64_wrap())
	T34(x) => x.times_wrap(37).plus_wrap(34)
	T35(r) => r.a.times_wrap(38).plus_wrap(r.b.to_u64_wrap())
	T36(x) => x.times_wrap(39).plus_wrap(36)
	T37(r) => r.a.times_wrap(40).plus_wrap(r.b.to_u64_wrap())
	T38(x) => x.times_wrap(41).plus_wrap(38)
	T39(r) => r.a.times_wrap(42).plus_wrap(r.b.to_u64_wrap())
	T40(x) => x.times_wrap(43).plus_wrap(40)
	T41(r) => r.a.times_wrap(44).plus_wrap(r.b.to_u64_wrap())
	T42(x) => x.times_wrap(45).plus_wrap(42)
	T43(r) => r.a.times_wrap(46).plus_wrap(r.b.to_u64_wrap())
	T44(x) => x.times_wrap(47).plus_wrap(44)
	T45(r) => r.a.times_wrap(48).plus_wrap(r.b.to_u64_wrap())
	T46(x) => x.times_wrap(49).plus_wrap(46)
	T47(r) => r.a.times_wrap(50).plus_wrap(r.b.to_u64_wrap())
}

score_event_1 : WideEvent -> U64
score_event_1 = |ev| match ev {
	T0(x) => x.times_wrap(8).plus_wrap(1)
	T1(r) => r.a.times_wrap(9).plus_wrap(r.b.to_u64_wrap())
	T2(x) => x.times_wrap(10).plus_wrap(3)
	T3(r) => r.a.times_wrap(11).plus_wrap(r.b.to_u64_wrap())
	T4(x) => x.times_wrap(12).plus_wrap(5)
	T5(r) => r.a.times_wrap(13).plus_wrap(r.b.to_u64_wrap())
	T6(x) => x.times_wrap(14).plus_wrap(7)
	T7(r) => r.a.times_wrap(15).plus_wrap(r.b.to_u64_wrap())
	T8(x) => x.times_wrap(16).plus_wrap(9)
	T9(r) => r.a.times_wrap(17).plus_wrap(r.b.to_u64_wrap())
	T10(x) => x.times_wrap(18).plus_wrap(11)
	T11(r) => r.a.times_wrap(19).plus_wrap(r.b.to_u64_wrap())
	T12(x) => x.times_wrap(20).plus_wrap(13)
	T13(r) => r.a.times_wrap(21).plus_wrap(r.b.to_u64_wrap())
	T14(x) => x.times_wrap(22).plus_wrap(15)
	T15(r) => r.a.times_wrap(23).plus_wrap(r.b.to_u64_wrap())
	T16(x) => x.times_wrap(24).plus_wrap(17)
	T17(r) => r.a.times_wrap(25).plus_wrap(r.b.to_u64_wrap())
	T18(x) => x.times_wrap(26).plus_wrap(19)
	T19(r) => r.a.times_wrap(27).plus_wrap(r.b.to_u64_wrap())
	T20(x) => x.times_wrap(28).plus_wrap(21)
	T21(r) => r.a.times_wrap(29).plus_wrap(r.b.to_u64_wrap())
	T22(x) => x.times_wrap(30).plus_wrap(23)
	T23(r) => r.a.times_wrap(31).plus_wrap(r.b.to_u64_wrap())
	T24(x) => x.times_wrap(32).plus_wrap(25)
	T25(r) => r.a.times_wrap(33).plus_wrap(r.b.to_u64_wrap())
	T26(x) => x.times_wrap(34).plus_wrap(27)
	T27(r) => r.a.times_wrap(35).plus_wrap(r.b.to_u64_wrap())
	T28(x) => x.times_wrap(36).plus_wrap(29)
	T29(r) => r.a.times_wrap(37).plus_wrap(r.b.to_u64_wrap())
	T30(x) => x.times_wrap(38).plus_wrap(31)
	T31(r) => r.a.times_wrap(39).plus_wrap(r.b.to_u64_wrap())
	T32(x) => x.times_wrap(40).plus_wrap(33)
	T33(r) => r.a.times_wrap(41).plus_wrap(r.b.to_u64_wrap())
	T34(x) => x.times_wrap(42).plus_wrap(35)
	T35(r) => r.a.times_wrap(43).plus_wrap(r.b.to_u64_wrap())
	T36(x) => x.times_wrap(44).plus_wrap(37)
	T37(r) => r.a.times_wrap(45).plus_wrap(r.b.to_u64_wrap())
	T38(x) => x.times_wrap(46).plus_wrap(39)
	T39(r) => r.a.times_wrap(47).plus_wrap(r.b.to_u64_wrap())
	T40(x) => x.times_wrap(48).plus_wrap(41)
	T41(r) => r.a.times_wrap(49).plus_wrap(r.b.to_u64_wrap())
	T42(x) => x.times_wrap(50).plus_wrap(43)
	T43(r) => r.a.times_wrap(51).plus_wrap(r.b.to_u64_wrap())
	T44(x) => x.times_wrap(52).plus_wrap(45)
	T45(r) => r.a.times_wrap(53).plus_wrap(r.b.to_u64_wrap())
	T46(x) => x.times_wrap(54).plus_wrap(47)
	T47(r) => r.a.times_wrap(55).plus_wrap(r.b.to_u64_wrap())
}

score_event_2 : WideEvent -> U64
score_event_2 = |ev| match ev {
	T0(x) => x.times_wrap(13).plus_wrap(2)
	T1(r) => r.a.times_wrap(14).plus_wrap(r.b.to_u64_wrap())
	T2(x) => x.times_wrap(15).plus_wrap(4)
	T3(r) => r.a.times_wrap(16).plus_wrap(r.b.to_u64_wrap())
	T4(x) => x.times_wrap(17).plus_wrap(6)
	T5(r) => r.a.times_wrap(18).plus_wrap(r.b.to_u64_wrap())
	T6(x) => x.times_wrap(19).plus_wrap(8)
	T7(r) => r.a.times_wrap(20).plus_wrap(r.b.to_u64_wrap())
	T8(x) => x.times_wrap(21).plus_wrap(10)
	T9(r) => r.a.times_wrap(22).plus_wrap(r.b.to_u64_wrap())
	T10(x) => x.times_wrap(23).plus_wrap(12)
	T11(r) => r.a.times_wrap(24).plus_wrap(r.b.to_u64_wrap())
	T12(x) => x.times_wrap(25).plus_wrap(14)
	T13(r) => r.a.times_wrap(26).plus_wrap(r.b.to_u64_wrap())
	T14(x) => x.times_wrap(27).plus_wrap(16)
	T15(r) => r.a.times_wrap(28).plus_wrap(r.b.to_u64_wrap())
	T16(x) => x.times_wrap(29).plus_wrap(18)
	T17(r) => r.a.times_wrap(30).plus_wrap(r.b.to_u64_wrap())
	T18(x) => x.times_wrap(31).plus_wrap(20)
	T19(r) => r.a.times_wrap(32).plus_wrap(r.b.to_u64_wrap())
	T20(x) => x.times_wrap(33).plus_wrap(22)
	T21(r) => r.a.times_wrap(34).plus_wrap(r.b.to_u64_wrap())
	T22(x) => x.times_wrap(35).plus_wrap(24)
	T23(r) => r.a.times_wrap(36).plus_wrap(r.b.to_u64_wrap())
	T24(x) => x.times_wrap(37).plus_wrap(26)
	T25(r) => r.a.times_wrap(38).plus_wrap(r.b.to_u64_wrap())
	T26(x) => x.times_wrap(39).plus_wrap(28)
	T27(r) => r.a.times_wrap(40).plus_wrap(r.b.to_u64_wrap())
	T28(x) => x.times_wrap(41).plus_wrap(30)
	T29(r) => r.a.times_wrap(42).plus_wrap(r.b.to_u64_wrap())
	T30(x) => x.times_wrap(43).plus_wrap(32)
	T31(r) => r.a.times_wrap(44).plus_wrap(r.b.to_u64_wrap())
	T32(x) => x.times_wrap(45).plus_wrap(34)
	T33(r) => r.a.times_wrap(46).plus_wrap(r.b.to_u64_wrap())
	T34(x) => x.times_wrap(47).plus_wrap(36)
	T35(r) => r.a.times_wrap(48).plus_wrap(r.b.to_u64_wrap())
	T36(x) => x.times_wrap(49).plus_wrap(38)
	T37(r) => r.a.times_wrap(50).plus_wrap(r.b.to_u64_wrap())
	T38(x) => x.times_wrap(51).plus_wrap(40)
	T39(r) => r.a.times_wrap(52).plus_wrap(r.b.to_u64_wrap())
	T40(x) => x.times_wrap(53).plus_wrap(42)
	T41(r) => r.a.times_wrap(54).plus_wrap(r.b.to_u64_wrap())
	T42(x) => x.times_wrap(55).plus_wrap(44)
	T43(r) => r.a.times_wrap(56).plus_wrap(r.b.to_u64_wrap())
	T44(x) => x.times_wrap(57).plus_wrap(46)
	T45(r) => r.a.times_wrap(58).plus_wrap(r.b.to_u64_wrap())
	T46(x) => x.times_wrap(59).plus_wrap(48)
	T47(r) => r.a.times_wrap(60).plus_wrap(r.b.to_u64_wrap())
}

score_event_3 : WideEvent -> U64
score_event_3 = |ev| match ev {
	T0(x) => x.times_wrap(18).plus_wrap(3)
	T1(r) => r.a.times_wrap(19).plus_wrap(r.b.to_u64_wrap())
	T2(x) => x.times_wrap(20).plus_wrap(5)
	T3(r) => r.a.times_wrap(21).plus_wrap(r.b.to_u64_wrap())
	T4(x) => x.times_wrap(22).plus_wrap(7)
	T5(r) => r.a.times_wrap(23).plus_wrap(r.b.to_u64_wrap())
	T6(x) => x.times_wrap(24).plus_wrap(9)
	T7(r) => r.a.times_wrap(25).plus_wrap(r.b.to_u64_wrap())
	T8(x) => x.times_wrap(26).plus_wrap(11)
	T9(r) => r.a.times_wrap(27).plus_wrap(r.b.to_u64_wrap())
	T10(x) => x.times_wrap(28).plus_wrap(13)
	T11(r) => r.a.times_wrap(29).plus_wrap(r.b.to_u64_wrap())
	T12(x) => x.times_wrap(30).plus_wrap(15)
	T13(r) => r.a.times_wrap(31).plus_wrap(r.b.to_u64_wrap())
	T14(x) => x.times_wrap(32).plus_wrap(17)
	T15(r) => r.a.times_wrap(33).plus_wrap(r.b.to_u64_wrap())
	T16(x) => x.times_wrap(34).plus_wrap(19)
	T17(r) => r.a.times_wrap(35).plus_wrap(r.b.to_u64_wrap())
	T18(x) => x.times_wrap(36).plus_wrap(21)
	T19(r) => r.a.times_wrap(37).plus_wrap(r.b.to_u64_wrap())
	T20(x) => x.times_wrap(38).plus_wrap(23)
	T21(r) => r.a.times_wrap(39).plus_wrap(r.b.to_u64_wrap())
	T22(x) => x.times_wrap(40).plus_wrap(25)
	T23(r) => r.a.times_wrap(41).plus_wrap(r.b.to_u64_wrap())
	T24(x) => x.times_wrap(42).plus_wrap(27)
	T25(r) => r.a.times_wrap(43).plus_wrap(r.b.to_u64_wrap())
	T26(x) => x.times_wrap(44).plus_wrap(29)
	T27(r) => r.a.times_wrap(45).plus_wrap(r.b.to_u64_wrap())
	T28(x) => x.times_wrap(46).plus_wrap(31)
	T29(r) => r.a.times_wrap(47).plus_wrap(r.b.to_u64_wrap())
	T30(x) => x.times_wrap(48).plus_wrap(33)
	T31(r) => r.a.times_wrap(49).plus_wrap(r.b.to_u64_wrap())
	T32(x) => x.times_wrap(50).plus_wrap(35)
	T33(r) => r.a.times_wrap(51).plus_wrap(r.b.to_u64_wrap())
	T34(x) => x.times_wrap(52).plus_wrap(37)
	T35(r) => r.a.times_wrap(53).plus_wrap(r.b.to_u64_wrap())
	T36(x) => x.times_wrap(54).plus_wrap(39)
	T37(r) => r.a.times_wrap(55).plus_wrap(r.b.to_u64_wrap())
	T38(x) => x.times_wrap(56).plus_wrap(41)
	T39(r) => r.a.times_wrap(57).plus_wrap(r.b.to_u64_wrap())
	T40(x) => x.times_wrap(58).plus_wrap(43)
	T41(r) => r.a.times_wrap(59).plus_wrap(r.b.to_u64_wrap())
	T42(x) => x.times_wrap(60).plus_wrap(45)
	T43(r) => r.a.times_wrap(61).plus_wrap(r.b.to_u64_wrap())
	T44(x) => x.times_wrap(62).plus_wrap(47)
	T45(r) => r.a.times_wrap(63).plus_wrap(r.b.to_u64_wrap())
	T46(x) => x.times_wrap(64).plus_wrap(49)
	T47(r) => r.a.times_wrap(65).plus_wrap(r.b.to_u64_wrap())
}

remap_event = |ev| match ev {
	T0(x) => T2(x + 1)
	T2(x) => T4(x + 1)
	T4(x) => T6(x + 1)
	T6(x) => T8(x + 1)
	T8(x) => T10(x + 1)
	T10(x) => T12(x + 1)
	T12(x) => T14(x + 1)
	T14(x) => T16(x + 1)
	T16(x) => T18(x + 1)
	T18(x) => T20(x + 1)
	T20(x) => T22(x + 1)
	T22(x) => T24(x + 1)
	T24(x) => T26(x + 1)
	T26(x) => T28(x + 1)
	T28(x) => T30(x + 1)
	T30(x) => T32(x + 1)
	T32(x) => T34(x + 1)
	T34(x) => T36(x + 1)
	T36(x) => T38(x + 1)
	T38(x) => T40(x + 1)
	T40(x) => T42(x + 1)
	T42(x) => T44(x + 1)
	T44(x) => T46(x + 1)
	T46(x) => T0(x + 1)
	other => other
}

read_core = |r| r.id.plus_wrap(r.weight).plus_wrap(r.prio).plus_wrap(r.code)
read_meta = |r| r.epoch.plus_wrap(r.shard).plus_wrap(r.version)
read_metrics = |r| r.m0.plus_wrap(r.m1).plus_wrap(r.m2).plus_wrap(r.m3)
bump_core = |r, d| { ..r, id: r.id + d, weight: r.weight.plus_wrap(d * 3) }
bump_meta = |r, d| { ..r, epoch: r.epoch + d, version: r.version + 1 }

eval_shape_0 : U64 -> U64
eval_shape_0 = |seed| {
	rec0 = { id: seed + 0, weight: seed * 3 + 0, prio: 1, code: 5, epoch: seed + 100, shard: 0, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f0_0: seed + 0, f0_1: seed + 7, f0_2: seed + 14, f0_3: seed + 21, f0_4: seed + 28, f0_5: seed + 35 }
	rec1 = bump_meta(bump_core(rec0, 1), 2)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_1 : U64 -> U64
eval_shape_1 = |seed| {
	rec0 = { id: seed + 1, weight: seed * 3 + 1, prio: 2, code: 16, epoch: seed + 100, shard: 1, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f1_0: seed + 1, f1_1: seed + 8, f1_2: seed + 15, f1_3: seed + 22, f1_4: seed + 29, f1_5: seed + 36, f1_6: seed + 43 }
	rec1 = bump_meta(bump_core(rec0, 2), 3)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_2 : U64 -> U64
eval_shape_2 = |seed| {
	rec0 = { id: seed + 2, weight: seed * 3 + 2, prio: 3, code: 27, epoch: seed + 100, shard: 2, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f2_0: seed + 2, f2_1: seed + 9, f2_2: seed + 16, f2_3: seed + 23, f2_4: seed + 30, f2_5: seed + 37, f2_6: seed + 44, f2_7: seed + 51 }
	rec1 = bump_meta(bump_core(rec0, 3), 4)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_3 : U64 -> U64
eval_shape_3 = |seed| {
	rec0 = { id: seed + 3, weight: seed * 3 + 3, prio: 4, code: 38, epoch: seed + 100, shard: 3, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f3_0: seed + 3, f3_1: seed + 10, f3_2: seed + 17, f3_3: seed + 24, f3_4: seed + 31, f3_5: seed + 38, f3_6: seed + 45, f3_7: seed + 52, f3_8: seed + 59 }
	rec1 = bump_meta(bump_core(rec0, 4), 5)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_4 : U64 -> U64
eval_shape_4 = |seed| {
	rec0 = { id: seed + 4, weight: seed * 3 + 4, prio: 5, code: 49, epoch: seed + 100, shard: 4, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f4_0: seed + 4, f4_1: seed + 11, f4_2: seed + 18, f4_3: seed + 25, f4_4: seed + 32, f4_5: seed + 39, f4_6: seed + 46, f4_7: seed + 53, f4_8: seed + 60, f4_9: seed + 67 }
	rec1 = bump_meta(bump_core(rec0, 5), 6)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_5 : U64 -> U64
eval_shape_5 = |seed| {
	rec0 = { id: seed + 5, weight: seed * 3 + 5, prio: 6, code: 60, epoch: seed + 100, shard: 5, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f5_0: seed + 5, f5_1: seed + 12, f5_2: seed + 19, f5_3: seed + 26, f5_4: seed + 33, f5_5: seed + 40, f5_6: seed + 47, f5_7: seed + 54, f5_8: seed + 61, f5_9: seed + 68, f5_10: seed + 75 }
	rec1 = bump_meta(bump_core(rec0, 6), 7)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_6 : U64 -> U64
eval_shape_6 = |seed| {
	rec0 = { id: seed + 6, weight: seed * 3 + 6, prio: 7, code: 71, epoch: seed + 100, shard: 6, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f6_0: seed + 6, f6_1: seed + 13, f6_2: seed + 20, f6_3: seed + 27, f6_4: seed + 34, f6_5: seed + 41, f6_6: seed + 48, f6_7: seed + 55, f6_8: seed + 62, f6_9: seed + 69, f6_10: seed + 76, f6_11: seed + 83 }
	rec1 = bump_meta(bump_core(rec0, 7), 8)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_7 : U64 -> U64
eval_shape_7 = |seed| {
	rec0 = { id: seed + 7, weight: seed * 3 + 7, prio: 8, code: 82, epoch: seed + 100, shard: 7, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f7_0: seed + 7, f7_1: seed + 14, f7_2: seed + 21, f7_3: seed + 28, f7_4: seed + 35, f7_5: seed + 42, f7_6: seed + 49, f7_7: seed + 56, f7_8: seed + 63, f7_9: seed + 70, f7_10: seed + 77, f7_11: seed + 84, f7_12: seed + 91 }
	rec1 = bump_meta(bump_core(rec0, 8), 9)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_8 : U64 -> U64
eval_shape_8 = |seed| {
	rec0 = { id: seed + 8, weight: seed * 3 + 8, prio: 9, code: 93, epoch: seed + 100, shard: 0, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f8_0: seed + 8, f8_1: seed + 15, f8_2: seed + 22, f8_3: seed + 29, f8_4: seed + 36, f8_5: seed + 43 }
	rec1 = bump_meta(bump_core(rec0, 9), 10)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_9 : U64 -> U64
eval_shape_9 = |seed| {
	rec0 = { id: seed + 9, weight: seed * 3 + 9, prio: 10, code: 104, epoch: seed + 100, shard: 1, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f9_0: seed + 9, f9_1: seed + 16, f9_2: seed + 23, f9_3: seed + 30, f9_4: seed + 37, f9_5: seed + 44, f9_6: seed + 51 }
	rec1 = bump_meta(bump_core(rec0, 10), 11)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_10 : U64 -> U64
eval_shape_10 = |seed| {
	rec0 = { id: seed + 10, weight: seed * 3 + 10, prio: 11, code: 115, epoch: seed + 100, shard: 2, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f10_0: seed + 10, f10_1: seed + 17, f10_2: seed + 24, f10_3: seed + 31, f10_4: seed + 38, f10_5: seed + 45, f10_6: seed + 52, f10_7: seed + 59 }
	rec1 = bump_meta(bump_core(rec0, 11), 12)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_11 : U64 -> U64
eval_shape_11 = |seed| {
	rec0 = { id: seed + 11, weight: seed * 3 + 11, prio: 12, code: 126, epoch: seed + 100, shard: 3, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f11_0: seed + 11, f11_1: seed + 18, f11_2: seed + 25, f11_3: seed + 32, f11_4: seed + 39, f11_5: seed + 46, f11_6: seed + 53, f11_7: seed + 60, f11_8: seed + 67 }
	rec1 = bump_meta(bump_core(rec0, 12), 13)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_12 : U64 -> U64
eval_shape_12 = |seed| {
	rec0 = { id: seed + 12, weight: seed * 3 + 12, prio: 13, code: 137, epoch: seed + 100, shard: 4, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f12_0: seed + 12, f12_1: seed + 19, f12_2: seed + 26, f12_3: seed + 33, f12_4: seed + 40, f12_5: seed + 47, f12_6: seed + 54, f12_7: seed + 61, f12_8: seed + 68, f12_9: seed + 75 }
	rec1 = bump_meta(bump_core(rec0, 13), 14)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_13 : U64 -> U64
eval_shape_13 = |seed| {
	rec0 = { id: seed + 13, weight: seed * 3 + 13, prio: 14, code: 148, epoch: seed + 100, shard: 5, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f13_0: seed + 13, f13_1: seed + 20, f13_2: seed + 27, f13_3: seed + 34, f13_4: seed + 41, f13_5: seed + 48, f13_6: seed + 55, f13_7: seed + 62, f13_8: seed + 69, f13_9: seed + 76, f13_10: seed + 83 }
	rec1 = bump_meta(bump_core(rec0, 14), 15)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_14 : U64 -> U64
eval_shape_14 = |seed| {
	rec0 = { id: seed + 14, weight: seed * 3 + 14, prio: 15, code: 159, epoch: seed + 100, shard: 6, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f14_0: seed + 14, f14_1: seed + 21, f14_2: seed + 28, f14_3: seed + 35, f14_4: seed + 42, f14_5: seed + 49, f14_6: seed + 56, f14_7: seed + 63, f14_8: seed + 70, f14_9: seed + 77, f14_10: seed + 84, f14_11: seed + 91 }
	rec1 = bump_meta(bump_core(rec0, 15), 16)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_15 : U64 -> U64
eval_shape_15 = |seed| {
	rec0 = { id: seed + 15, weight: seed * 3 + 15, prio: 16, code: 170, epoch: seed + 100, shard: 7, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f15_0: seed + 15, f15_1: seed + 22, f15_2: seed + 29, f15_3: seed + 36, f15_4: seed + 43, f15_5: seed + 50, f15_6: seed + 57, f15_7: seed + 64, f15_8: seed + 71, f15_9: seed + 78, f15_10: seed + 85, f15_11: seed + 92, f15_12: seed + 99 }
	rec1 = bump_meta(bump_core(rec0, 16), 17)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_16 : U64 -> U64
eval_shape_16 = |seed| {
	rec0 = { id: seed + 16, weight: seed * 3 + 16, prio: 17, code: 181, epoch: seed + 100, shard: 0, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f16_0: seed + 16, f16_1: seed + 23, f16_2: seed + 30, f16_3: seed + 37, f16_4: seed + 44, f16_5: seed + 51 }
	rec1 = bump_meta(bump_core(rec0, 17), 18)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_17 : U64 -> U64
eval_shape_17 = |seed| {
	rec0 = { id: seed + 17, weight: seed * 3 + 17, prio: 18, code: 192, epoch: seed + 100, shard: 1, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f17_0: seed + 17, f17_1: seed + 24, f17_2: seed + 31, f17_3: seed + 38, f17_4: seed + 45, f17_5: seed + 52, f17_6: seed + 59 }
	rec1 = bump_meta(bump_core(rec0, 18), 19)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_18 : U64 -> U64
eval_shape_18 = |seed| {
	rec0 = { id: seed + 18, weight: seed * 3 + 18, prio: 19, code: 203, epoch: seed + 100, shard: 2, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f18_0: seed + 18, f18_1: seed + 25, f18_2: seed + 32, f18_3: seed + 39, f18_4: seed + 46, f18_5: seed + 53, f18_6: seed + 60, f18_7: seed + 67 }
	rec1 = bump_meta(bump_core(rec0, 19), 20)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_19 : U64 -> U64
eval_shape_19 = |seed| {
	rec0 = { id: seed + 19, weight: seed * 3 + 19, prio: 20, code: 214, epoch: seed + 100, shard: 3, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f19_0: seed + 19, f19_1: seed + 26, f19_2: seed + 33, f19_3: seed + 40, f19_4: seed + 47, f19_5: seed + 54, f19_6: seed + 61, f19_7: seed + 68, f19_8: seed + 75 }
	rec1 = bump_meta(bump_core(rec0, 20), 21)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_20 : U64 -> U64
eval_shape_20 = |seed| {
	rec0 = { id: seed + 20, weight: seed * 3 + 20, prio: 21, code: 225, epoch: seed + 100, shard: 4, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f20_0: seed + 20, f20_1: seed + 27, f20_2: seed + 34, f20_3: seed + 41, f20_4: seed + 48, f20_5: seed + 55, f20_6: seed + 62, f20_7: seed + 69, f20_8: seed + 76, f20_9: seed + 83 }
	rec1 = bump_meta(bump_core(rec0, 21), 22)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_21 : U64 -> U64
eval_shape_21 = |seed| {
	rec0 = { id: seed + 21, weight: seed * 3 + 21, prio: 22, code: 236, epoch: seed + 100, shard: 5, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f21_0: seed + 21, f21_1: seed + 28, f21_2: seed + 35, f21_3: seed + 42, f21_4: seed + 49, f21_5: seed + 56, f21_6: seed + 63, f21_7: seed + 70, f21_8: seed + 77, f21_9: seed + 84, f21_10: seed + 91 }
	rec1 = bump_meta(bump_core(rec0, 22), 23)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_22 : U64 -> U64
eval_shape_22 = |seed| {
	rec0 = { id: seed + 22, weight: seed * 3 + 22, prio: 23, code: 247, epoch: seed + 100, shard: 6, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f22_0: seed + 22, f22_1: seed + 29, f22_2: seed + 36, f22_3: seed + 43, f22_4: seed + 50, f22_5: seed + 57, f22_6: seed + 64, f22_7: seed + 71, f22_8: seed + 78, f22_9: seed + 85, f22_10: seed + 92, f22_11: seed + 99 }
	rec1 = bump_meta(bump_core(rec0, 23), 24)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_23 : U64 -> U64
eval_shape_23 = |seed| {
	rec0 = { id: seed + 23, weight: seed * 3 + 23, prio: 24, code: 258, epoch: seed + 100, shard: 7, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f23_0: seed + 23, f23_1: seed + 30, f23_2: seed + 37, f23_3: seed + 44, f23_4: seed + 51, f23_5: seed + 58, f23_6: seed + 65, f23_7: seed + 72, f23_8: seed + 79, f23_9: seed + 86, f23_10: seed + 93, f23_11: seed + 100, f23_12: seed + 107 }
	rec1 = bump_meta(bump_core(rec0, 24), 25)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_24 : U64 -> U64
eval_shape_24 = |seed| {
	rec0 = { id: seed + 24, weight: seed * 3 + 24, prio: 25, code: 269, epoch: seed + 100, shard: 0, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f24_0: seed + 24, f24_1: seed + 31, f24_2: seed + 38, f24_3: seed + 45, f24_4: seed + 52, f24_5: seed + 59 }
	rec1 = bump_meta(bump_core(rec0, 25), 26)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_25 : U64 -> U64
eval_shape_25 = |seed| {
	rec0 = { id: seed + 25, weight: seed * 3 + 25, prio: 26, code: 280, epoch: seed + 100, shard: 1, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f25_0: seed + 25, f25_1: seed + 32, f25_2: seed + 39, f25_3: seed + 46, f25_4: seed + 53, f25_5: seed + 60, f25_6: seed + 67 }
	rec1 = bump_meta(bump_core(rec0, 26), 27)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_26 : U64 -> U64
eval_shape_26 = |seed| {
	rec0 = { id: seed + 26, weight: seed * 3 + 26, prio: 27, code: 291, epoch: seed + 100, shard: 2, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f26_0: seed + 26, f26_1: seed + 33, f26_2: seed + 40, f26_3: seed + 47, f26_4: seed + 54, f26_5: seed + 61, f26_6: seed + 68, f26_7: seed + 75 }
	rec1 = bump_meta(bump_core(rec0, 27), 28)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_27 : U64 -> U64
eval_shape_27 = |seed| {
	rec0 = { id: seed + 27, weight: seed * 3 + 27, prio: 28, code: 302, epoch: seed + 100, shard: 3, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f27_0: seed + 27, f27_1: seed + 34, f27_2: seed + 41, f27_3: seed + 48, f27_4: seed + 55, f27_5: seed + 62, f27_6: seed + 69, f27_7: seed + 76, f27_8: seed + 83 }
	rec1 = bump_meta(bump_core(rec0, 28), 29)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_28 : U64 -> U64
eval_shape_28 = |seed| {
	rec0 = { id: seed + 28, weight: seed * 3 + 28, prio: 29, code: 313, epoch: seed + 100, shard: 4, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f28_0: seed + 28, f28_1: seed + 35, f28_2: seed + 42, f28_3: seed + 49, f28_4: seed + 56, f28_5: seed + 63, f28_6: seed + 70, f28_7: seed + 77, f28_8: seed + 84, f28_9: seed + 91 }
	rec1 = bump_meta(bump_core(rec0, 29), 30)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_29 : U64 -> U64
eval_shape_29 = |seed| {
	rec0 = { id: seed + 29, weight: seed * 3 + 29, prio: 30, code: 324, epoch: seed + 100, shard: 5, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f29_0: seed + 29, f29_1: seed + 36, f29_2: seed + 43, f29_3: seed + 50, f29_4: seed + 57, f29_5: seed + 64, f29_6: seed + 71, f29_7: seed + 78, f29_8: seed + 85, f29_9: seed + 92, f29_10: seed + 99 }
	rec1 = bump_meta(bump_core(rec0, 30), 31)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_30 : U64 -> U64
eval_shape_30 = |seed| {
	rec0 = { id: seed + 30, weight: seed * 3 + 30, prio: 31, code: 335, epoch: seed + 100, shard: 6, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f30_0: seed + 30, f30_1: seed + 37, f30_2: seed + 44, f30_3: seed + 51, f30_4: seed + 58, f30_5: seed + 65, f30_6: seed + 72, f30_7: seed + 79, f30_8: seed + 86, f30_9: seed + 93, f30_10: seed + 100, f30_11: seed + 107 }
	rec1 = bump_meta(bump_core(rec0, 31), 32)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

eval_shape_31 : U64 -> U64
eval_shape_31 = |seed| {
	rec0 = { id: seed + 31, weight: seed * 3 + 31, prio: 32, code: 346, epoch: seed + 100, shard: 7, version: 1, m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, f31_0: seed + 31, f31_1: seed + 38, f31_2: seed + 45, f31_3: seed + 52, f31_4: seed + 59, f31_5: seed + 66, f31_6: seed + 73, f31_7: seed + 80, f31_8: seed + 87, f31_9: seed + 94, f31_10: seed + 101, f31_11: seed + 108, f31_12: seed + 115 }
	rec1 = bump_meta(bump_core(rec0, 32), 33)
	read_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))
}

run! : Str => Str
run! = |input| {
	seed = Str.count_utf8_bytes(input) + 7
	var $acc = 0.U64
	$acc = $acc.plus_wrap(eval_shape_0(seed + 0))
	$acc = $acc.plus_wrap(eval_shape_1(seed + 1))
	$acc = $acc.plus_wrap(eval_shape_2(seed + 2))
	$acc = $acc.plus_wrap(eval_shape_3(seed + 3))
	$acc = $acc.plus_wrap(eval_shape_4(seed + 4))
	$acc = $acc.plus_wrap(eval_shape_5(seed + 5))
	$acc = $acc.plus_wrap(eval_shape_6(seed + 6))
	$acc = $acc.plus_wrap(eval_shape_7(seed + 7))
	$acc = $acc.plus_wrap(eval_shape_8(seed + 8))
	$acc = $acc.plus_wrap(eval_shape_9(seed + 9))
	$acc = $acc.plus_wrap(eval_shape_10(seed + 10))
	$acc = $acc.plus_wrap(eval_shape_11(seed + 11))
	$acc = $acc.plus_wrap(eval_shape_12(seed + 12))
	$acc = $acc.plus_wrap(eval_shape_13(seed + 13))
	$acc = $acc.plus_wrap(eval_shape_14(seed + 14))
	$acc = $acc.plus_wrap(eval_shape_15(seed + 15))
	$acc = $acc.plus_wrap(eval_shape_16(seed + 16))
	$acc = $acc.plus_wrap(eval_shape_17(seed + 17))
	$acc = $acc.plus_wrap(eval_shape_18(seed + 18))
	$acc = $acc.plus_wrap(eval_shape_19(seed + 19))
	$acc = $acc.plus_wrap(eval_shape_20(seed + 20))
	$acc = $acc.plus_wrap(eval_shape_21(seed + 21))
	$acc = $acc.plus_wrap(eval_shape_22(seed + 22))
	$acc = $acc.plus_wrap(eval_shape_23(seed + 23))
	$acc = $acc.plus_wrap(eval_shape_24(seed + 24))
	$acc = $acc.plus_wrap(eval_shape_25(seed + 25))
	$acc = $acc.plus_wrap(eval_shape_26(seed + 26))
	$acc = $acc.plus_wrap(eval_shape_27(seed + 27))
	$acc = $acc.plus_wrap(eval_shape_28(seed + 28))
	$acc = $acc.plus_wrap(eval_shape_29(seed + 29))
	$acc = $acc.plus_wrap(eval_shape_30(seed + 30))
	$acc = $acc.plus_wrap(eval_shape_31(seed + 31))
	var $i = 0.U64
	while $i < 48 {
		ev = remap_event(make_event($i, seed + $i))
		$acc = $acc.plus_wrap(score_event_0(ev)).plus_wrap(score_event_1(ev)).plus_wrap(score_event_2(ev)).plus_wrap(score_event_3(ev))
		$i = $i + 1
	}
	"wide_row_poly=${$acc.to_str()}"
}
