app [run!] { pf: platform "../../platform/main.roc" }

Pair(a, b) : { first : a, second : b }

swap_pair : Pair(a, b) -> Pair(b, a)
swap_pair = |p| { first: p.second, second: p.first }

map_both : List(a), (a -> b), (b -> U64) -> U64
map_both = |xs, f, score| {
	var $acc = 0.U64
	var $i = 0.U64
	n = List.len(xs)
	while $i < n {
		match List.get(xs, $i) {
			Ok(x) => { $acc = $acc.plus_wrap(score(f(x))) }
			Err(_) => {}
		}
		$i = $i + 1
	}
	$acc
}

fold_pair_list : List(Pair(a, b)), U64, (U64, a, b -> U64) -> U64
fold_pair_list = |xs, init, step| {
	var $acc = init
	var $i = 0.U64
	n = List.len(xs)
	while $i < n {
		match List.get(xs, $i) {
			Ok(p) => {
				sw = swap_pair(p)
				$acc = step($acc, sw.second, sw.first)
			}
			Err(_) => {}
		}
		$i = $i + 1
	}
	$acc
}

pipe3 : a, (a -> b), (b -> c), (c -> d) -> d
pipe3 = |x, f, g, h| h(g(f(x)))

Rec0 : { f0_0 : U64, f0_1 : U64, f0_2 : U64 }
Tag0 := [Val0(Rec0), Empty0(U64)]
run_inst_0 : U64 -> U64
run_inst_0 = |seed| {
	r0 : Rec0
	r0 = { f0_0: seed + 0, f0_1: seed + 5, f0_2: seed + 10 }
	r1 : Rec0
	r1 = { f0_0: (seed + 1) + 0, f0_1: (seed + 1) + 5, f0_2: (seed + 1) + 10 }
	score_rec = |r| r.f0_0.plus_wrap(r.f0_1).plus_wrap(r.f0_2)
	score_tag = |t| match t { Val0(r) => score_rec(r).plus_wrap(1), Empty0(v) => v }
	a = map_both([r0, r1], |r| Tag0.Val0(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag0.Empty0(seed + 0) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag0.Val0(r), score_tag, |v| v.plus_wrap(b))
}

Rec1 : { f1_0 : U64, f1_1 : U64, f1_2 : U64, f1_3 : U64 }
Tag1 := [Val1(Rec1), Empty1(U64)]
run_inst_1 : U64 -> U64
run_inst_1 = |seed| {
	r0 : Rec1
	r0 = { f1_0: seed + 1, f1_1: seed + 6, f1_2: seed + 11, f1_3: seed + 16 }
	r1 : Rec1
	r1 = { f1_0: (seed + 1) + 1, f1_1: (seed + 1) + 6, f1_2: (seed + 1) + 11, f1_3: (seed + 1) + 16 }
	score_rec = |r| r.f1_0.plus_wrap(r.f1_1).plus_wrap(r.f1_2).plus_wrap(r.f1_3)
	score_tag = |t| match t { Val1(r) => score_rec(r).plus_wrap(2), Empty1(v) => v }
	a = map_both([r0, r1], |r| Tag1.Val1(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag1.Empty1(seed + 1) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag1.Val1(r), score_tag, |v| v.plus_wrap(b))
}

Rec2 : { f2_0 : U64, f2_1 : U64, f2_2 : U64, f2_3 : U64, f2_4 : U64 }
Tag2 := [Val2(Rec2), Empty2(U64)]
run_inst_2 : U64 -> U64
run_inst_2 = |seed| {
	r0 : Rec2
	r0 = { f2_0: seed + 2, f2_1: seed + 7, f2_2: seed + 12, f2_3: seed + 17, f2_4: seed + 22 }
	r1 : Rec2
	r1 = { f2_0: (seed + 1) + 2, f2_1: (seed + 1) + 7, f2_2: (seed + 1) + 12, f2_3: (seed + 1) + 17, f2_4: (seed + 1) + 22 }
	score_rec = |r| r.f2_0.plus_wrap(r.f2_1).plus_wrap(r.f2_2).plus_wrap(r.f2_3).plus_wrap(r.f2_4)
	score_tag = |t| match t { Val2(r) => score_rec(r).plus_wrap(3), Empty2(v) => v }
	a = map_both([r0, r1], |r| Tag2.Val2(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag2.Empty2(seed + 2) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag2.Val2(r), score_tag, |v| v.plus_wrap(b))
}

Rec3 : { f3_0 : U64, f3_1 : U64, f3_2 : U64, f3_3 : U64, f3_4 : U64, f3_5 : U64 }
Tag3 := [Val3(Rec3), Empty3(U64)]
run_inst_3 : U64 -> U64
run_inst_3 = |seed| {
	r0 : Rec3
	r0 = { f3_0: seed + 3, f3_1: seed + 8, f3_2: seed + 13, f3_3: seed + 18, f3_4: seed + 23, f3_5: seed + 28 }
	r1 : Rec3
	r1 = { f3_0: (seed + 1) + 3, f3_1: (seed + 1) + 8, f3_2: (seed + 1) + 13, f3_3: (seed + 1) + 18, f3_4: (seed + 1) + 23, f3_5: (seed + 1) + 28 }
	score_rec = |r| r.f3_0.plus_wrap(r.f3_1).plus_wrap(r.f3_2).plus_wrap(r.f3_3).plus_wrap(r.f3_4).plus_wrap(r.f3_5)
	score_tag = |t| match t { Val3(r) => score_rec(r).plus_wrap(4), Empty3(v) => v }
	a = map_both([r0, r1], |r| Tag3.Val3(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag3.Empty3(seed + 3) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag3.Val3(r), score_tag, |v| v.plus_wrap(b))
}

Rec4 : { f4_0 : U64, f4_1 : U64, f4_2 : U64 }
Tag4 := [Val4(Rec4), Empty4(U64)]
run_inst_4 : U64 -> U64
run_inst_4 = |seed| {
	r0 : Rec4
	r0 = { f4_0: seed + 4, f4_1: seed + 9, f4_2: seed + 14 }
	r1 : Rec4
	r1 = { f4_0: (seed + 1) + 4, f4_1: (seed + 1) + 9, f4_2: (seed + 1) + 14 }
	score_rec = |r| r.f4_0.plus_wrap(r.f4_1).plus_wrap(r.f4_2)
	score_tag = |t| match t { Val4(r) => score_rec(r).plus_wrap(5), Empty4(v) => v }
	a = map_both([r0, r1], |r| Tag4.Val4(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag4.Empty4(seed + 4) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag4.Val4(r), score_tag, |v| v.plus_wrap(b))
}

Rec5 : { f5_0 : U64, f5_1 : U64, f5_2 : U64, f5_3 : U64 }
Tag5 := [Val5(Rec5), Empty5(U64)]
run_inst_5 : U64 -> U64
run_inst_5 = |seed| {
	r0 : Rec5
	r0 = { f5_0: seed + 5, f5_1: seed + 10, f5_2: seed + 15, f5_3: seed + 20 }
	r1 : Rec5
	r1 = { f5_0: (seed + 1) + 5, f5_1: (seed + 1) + 10, f5_2: (seed + 1) + 15, f5_3: (seed + 1) + 20 }
	score_rec = |r| r.f5_0.plus_wrap(r.f5_1).plus_wrap(r.f5_2).plus_wrap(r.f5_3)
	score_tag = |t| match t { Val5(r) => score_rec(r).plus_wrap(6), Empty5(v) => v }
	a = map_both([r0, r1], |r| Tag5.Val5(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag5.Empty5(seed + 5) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag5.Val5(r), score_tag, |v| v.plus_wrap(b))
}

Rec6 : { f6_0 : U64, f6_1 : U64, f6_2 : U64, f6_3 : U64, f6_4 : U64 }
Tag6 := [Val6(Rec6), Empty6(U64)]
run_inst_6 : U64 -> U64
run_inst_6 = |seed| {
	r0 : Rec6
	r0 = { f6_0: seed + 6, f6_1: seed + 11, f6_2: seed + 16, f6_3: seed + 21, f6_4: seed + 26 }
	r1 : Rec6
	r1 = { f6_0: (seed + 1) + 6, f6_1: (seed + 1) + 11, f6_2: (seed + 1) + 16, f6_3: (seed + 1) + 21, f6_4: (seed + 1) + 26 }
	score_rec = |r| r.f6_0.plus_wrap(r.f6_1).plus_wrap(r.f6_2).plus_wrap(r.f6_3).plus_wrap(r.f6_4)
	score_tag = |t| match t { Val6(r) => score_rec(r).plus_wrap(7), Empty6(v) => v }
	a = map_both([r0, r1], |r| Tag6.Val6(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag6.Empty6(seed + 6) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag6.Val6(r), score_tag, |v| v.plus_wrap(b))
}

Rec7 : { f7_0 : U64, f7_1 : U64, f7_2 : U64, f7_3 : U64, f7_4 : U64, f7_5 : U64 }
Tag7 := [Val7(Rec7), Empty7(U64)]
run_inst_7 : U64 -> U64
run_inst_7 = |seed| {
	r0 : Rec7
	r0 = { f7_0: seed + 7, f7_1: seed + 12, f7_2: seed + 17, f7_3: seed + 22, f7_4: seed + 27, f7_5: seed + 32 }
	r1 : Rec7
	r1 = { f7_0: (seed + 1) + 7, f7_1: (seed + 1) + 12, f7_2: (seed + 1) + 17, f7_3: (seed + 1) + 22, f7_4: (seed + 1) + 27, f7_5: (seed + 1) + 32 }
	score_rec = |r| r.f7_0.plus_wrap(r.f7_1).plus_wrap(r.f7_2).plus_wrap(r.f7_3).plus_wrap(r.f7_4).plus_wrap(r.f7_5)
	score_tag = |t| match t { Val7(r) => score_rec(r).plus_wrap(8), Empty7(v) => v }
	a = map_both([r0, r1], |r| Tag7.Val7(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag7.Empty7(seed + 7) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag7.Val7(r), score_tag, |v| v.plus_wrap(b))
}

Rec8 : { f8_0 : U64, f8_1 : U64, f8_2 : U64 }
Tag8 := [Val8(Rec8), Empty8(U64)]
run_inst_8 : U64 -> U64
run_inst_8 = |seed| {
	r0 : Rec8
	r0 = { f8_0: seed + 8, f8_1: seed + 13, f8_2: seed + 18 }
	r1 : Rec8
	r1 = { f8_0: (seed + 1) + 8, f8_1: (seed + 1) + 13, f8_2: (seed + 1) + 18 }
	score_rec = |r| r.f8_0.plus_wrap(r.f8_1).plus_wrap(r.f8_2)
	score_tag = |t| match t { Val8(r) => score_rec(r).plus_wrap(9), Empty8(v) => v }
	a = map_both([r0, r1], |r| Tag8.Val8(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag8.Empty8(seed + 8) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag8.Val8(r), score_tag, |v| v.plus_wrap(b))
}

Rec9 : { f9_0 : U64, f9_1 : U64, f9_2 : U64, f9_3 : U64 }
Tag9 := [Val9(Rec9), Empty9(U64)]
run_inst_9 : U64 -> U64
run_inst_9 = |seed| {
	r0 : Rec9
	r0 = { f9_0: seed + 9, f9_1: seed + 14, f9_2: seed + 19, f9_3: seed + 24 }
	r1 : Rec9
	r1 = { f9_0: (seed + 1) + 9, f9_1: (seed + 1) + 14, f9_2: (seed + 1) + 19, f9_3: (seed + 1) + 24 }
	score_rec = |r| r.f9_0.plus_wrap(r.f9_1).plus_wrap(r.f9_2).plus_wrap(r.f9_3)
	score_tag = |t| match t { Val9(r) => score_rec(r).plus_wrap(10), Empty9(v) => v }
	a = map_both([r0, r1], |r| Tag9.Val9(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag9.Empty9(seed + 9) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag9.Val9(r), score_tag, |v| v.plus_wrap(b))
}

Rec10 : { f10_0 : U64, f10_1 : U64, f10_2 : U64, f10_3 : U64, f10_4 : U64 }
Tag10 := [Val10(Rec10), Empty10(U64)]
run_inst_10 : U64 -> U64
run_inst_10 = |seed| {
	r0 : Rec10
	r0 = { f10_0: seed + 10, f10_1: seed + 15, f10_2: seed + 20, f10_3: seed + 25, f10_4: seed + 30 }
	r1 : Rec10
	r1 = { f10_0: (seed + 1) + 10, f10_1: (seed + 1) + 15, f10_2: (seed + 1) + 20, f10_3: (seed + 1) + 25, f10_4: (seed + 1) + 30 }
	score_rec = |r| r.f10_0.plus_wrap(r.f10_1).plus_wrap(r.f10_2).plus_wrap(r.f10_3).plus_wrap(r.f10_4)
	score_tag = |t| match t { Val10(r) => score_rec(r).plus_wrap(11), Empty10(v) => v }
	a = map_both([r0, r1], |r| Tag10.Val10(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag10.Empty10(seed + 10) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag10.Val10(r), score_tag, |v| v.plus_wrap(b))
}

Rec11 : { f11_0 : U64, f11_1 : U64, f11_2 : U64, f11_3 : U64, f11_4 : U64, f11_5 : U64 }
Tag11 := [Val11(Rec11), Empty11(U64)]
run_inst_11 : U64 -> U64
run_inst_11 = |seed| {
	r0 : Rec11
	r0 = { f11_0: seed + 11, f11_1: seed + 16, f11_2: seed + 21, f11_3: seed + 26, f11_4: seed + 31, f11_5: seed + 36 }
	r1 : Rec11
	r1 = { f11_0: (seed + 1) + 11, f11_1: (seed + 1) + 16, f11_2: (seed + 1) + 21, f11_3: (seed + 1) + 26, f11_4: (seed + 1) + 31, f11_5: (seed + 1) + 36 }
	score_rec = |r| r.f11_0.plus_wrap(r.f11_1).plus_wrap(r.f11_2).plus_wrap(r.f11_3).plus_wrap(r.f11_4).plus_wrap(r.f11_5)
	score_tag = |t| match t { Val11(r) => score_rec(r).plus_wrap(12), Empty11(v) => v }
	a = map_both([r0, r1], |r| Tag11.Val11(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag11.Empty11(seed + 11) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag11.Val11(r), score_tag, |v| v.plus_wrap(b))
}

Rec12 : { f12_0 : U64, f12_1 : U64, f12_2 : U64 }
Tag12 := [Val12(Rec12), Empty12(U64)]
run_inst_12 : U64 -> U64
run_inst_12 = |seed| {
	r0 : Rec12
	r0 = { f12_0: seed + 12, f12_1: seed + 17, f12_2: seed + 22 }
	r1 : Rec12
	r1 = { f12_0: (seed + 1) + 12, f12_1: (seed + 1) + 17, f12_2: (seed + 1) + 22 }
	score_rec = |r| r.f12_0.plus_wrap(r.f12_1).plus_wrap(r.f12_2)
	score_tag = |t| match t { Val12(r) => score_rec(r).plus_wrap(13), Empty12(v) => v }
	a = map_both([r0, r1], |r| Tag12.Val12(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag12.Empty12(seed + 12) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag12.Val12(r), score_tag, |v| v.plus_wrap(b))
}

Rec13 : { f13_0 : U64, f13_1 : U64, f13_2 : U64, f13_3 : U64 }
Tag13 := [Val13(Rec13), Empty13(U64)]
run_inst_13 : U64 -> U64
run_inst_13 = |seed| {
	r0 : Rec13
	r0 = { f13_0: seed + 13, f13_1: seed + 18, f13_2: seed + 23, f13_3: seed + 28 }
	r1 : Rec13
	r1 = { f13_0: (seed + 1) + 13, f13_1: (seed + 1) + 18, f13_2: (seed + 1) + 23, f13_3: (seed + 1) + 28 }
	score_rec = |r| r.f13_0.plus_wrap(r.f13_1).plus_wrap(r.f13_2).plus_wrap(r.f13_3)
	score_tag = |t| match t { Val13(r) => score_rec(r).plus_wrap(14), Empty13(v) => v }
	a = map_both([r0, r1], |r| Tag13.Val13(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag13.Empty13(seed + 13) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag13.Val13(r), score_tag, |v| v.plus_wrap(b))
}

Rec14 : { f14_0 : U64, f14_1 : U64, f14_2 : U64, f14_3 : U64, f14_4 : U64 }
Tag14 := [Val14(Rec14), Empty14(U64)]
run_inst_14 : U64 -> U64
run_inst_14 = |seed| {
	r0 : Rec14
	r0 = { f14_0: seed + 14, f14_1: seed + 19, f14_2: seed + 24, f14_3: seed + 29, f14_4: seed + 34 }
	r1 : Rec14
	r1 = { f14_0: (seed + 1) + 14, f14_1: (seed + 1) + 19, f14_2: (seed + 1) + 24, f14_3: (seed + 1) + 29, f14_4: (seed + 1) + 34 }
	score_rec = |r| r.f14_0.plus_wrap(r.f14_1).plus_wrap(r.f14_2).plus_wrap(r.f14_3).plus_wrap(r.f14_4)
	score_tag = |t| match t { Val14(r) => score_rec(r).plus_wrap(15), Empty14(v) => v }
	a = map_both([r0, r1], |r| Tag14.Val14(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag14.Empty14(seed + 14) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag14.Val14(r), score_tag, |v| v.plus_wrap(b))
}

Rec15 : { f15_0 : U64, f15_1 : U64, f15_2 : U64, f15_3 : U64, f15_4 : U64, f15_5 : U64 }
Tag15 := [Val15(Rec15), Empty15(U64)]
run_inst_15 : U64 -> U64
run_inst_15 = |seed| {
	r0 : Rec15
	r0 = { f15_0: seed + 15, f15_1: seed + 20, f15_2: seed + 25, f15_3: seed + 30, f15_4: seed + 35, f15_5: seed + 40 }
	r1 : Rec15
	r1 = { f15_0: (seed + 1) + 15, f15_1: (seed + 1) + 20, f15_2: (seed + 1) + 25, f15_3: (seed + 1) + 30, f15_4: (seed + 1) + 35, f15_5: (seed + 1) + 40 }
	score_rec = |r| r.f15_0.plus_wrap(r.f15_1).plus_wrap(r.f15_2).plus_wrap(r.f15_3).plus_wrap(r.f15_4).plus_wrap(r.f15_5)
	score_tag = |t| match t { Val15(r) => score_rec(r).plus_wrap(16), Empty15(v) => v }
	a = map_both([r0, r1], |r| Tag15.Val15(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag15.Empty15(seed + 15) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag15.Val15(r), score_tag, |v| v.plus_wrap(b))
}

Rec16 : { f16_0 : U64, f16_1 : U64, f16_2 : U64 }
Tag16 := [Val16(Rec16), Empty16(U64)]
run_inst_16 : U64 -> U64
run_inst_16 = |seed| {
	r0 : Rec16
	r0 = { f16_0: seed + 16, f16_1: seed + 21, f16_2: seed + 26 }
	r1 : Rec16
	r1 = { f16_0: (seed + 1) + 16, f16_1: (seed + 1) + 21, f16_2: (seed + 1) + 26 }
	score_rec = |r| r.f16_0.plus_wrap(r.f16_1).plus_wrap(r.f16_2)
	score_tag = |t| match t { Val16(r) => score_rec(r).plus_wrap(17), Empty16(v) => v }
	a = map_both([r0, r1], |r| Tag16.Val16(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag16.Empty16(seed + 16) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag16.Val16(r), score_tag, |v| v.plus_wrap(b))
}

Rec17 : { f17_0 : U64, f17_1 : U64, f17_2 : U64, f17_3 : U64 }
Tag17 := [Val17(Rec17), Empty17(U64)]
run_inst_17 : U64 -> U64
run_inst_17 = |seed| {
	r0 : Rec17
	r0 = { f17_0: seed + 17, f17_1: seed + 22, f17_2: seed + 27, f17_3: seed + 32 }
	r1 : Rec17
	r1 = { f17_0: (seed + 1) + 17, f17_1: (seed + 1) + 22, f17_2: (seed + 1) + 27, f17_3: (seed + 1) + 32 }
	score_rec = |r| r.f17_0.plus_wrap(r.f17_1).plus_wrap(r.f17_2).plus_wrap(r.f17_3)
	score_tag = |t| match t { Val17(r) => score_rec(r).plus_wrap(18), Empty17(v) => v }
	a = map_both([r0, r1], |r| Tag17.Val17(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag17.Empty17(seed + 17) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag17.Val17(r), score_tag, |v| v.plus_wrap(b))
}

Rec18 : { f18_0 : U64, f18_1 : U64, f18_2 : U64, f18_3 : U64, f18_4 : U64 }
Tag18 := [Val18(Rec18), Empty18(U64)]
run_inst_18 : U64 -> U64
run_inst_18 = |seed| {
	r0 : Rec18
	r0 = { f18_0: seed + 18, f18_1: seed + 23, f18_2: seed + 28, f18_3: seed + 33, f18_4: seed + 38 }
	r1 : Rec18
	r1 = { f18_0: (seed + 1) + 18, f18_1: (seed + 1) + 23, f18_2: (seed + 1) + 28, f18_3: (seed + 1) + 33, f18_4: (seed + 1) + 38 }
	score_rec = |r| r.f18_0.plus_wrap(r.f18_1).plus_wrap(r.f18_2).plus_wrap(r.f18_3).plus_wrap(r.f18_4)
	score_tag = |t| match t { Val18(r) => score_rec(r).plus_wrap(19), Empty18(v) => v }
	a = map_both([r0, r1], |r| Tag18.Val18(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag18.Empty18(seed + 18) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag18.Val18(r), score_tag, |v| v.plus_wrap(b))
}

Rec19 : { f19_0 : U64, f19_1 : U64, f19_2 : U64, f19_3 : U64, f19_4 : U64, f19_5 : U64 }
Tag19 := [Val19(Rec19), Empty19(U64)]
run_inst_19 : U64 -> U64
run_inst_19 = |seed| {
	r0 : Rec19
	r0 = { f19_0: seed + 19, f19_1: seed + 24, f19_2: seed + 29, f19_3: seed + 34, f19_4: seed + 39, f19_5: seed + 44 }
	r1 : Rec19
	r1 = { f19_0: (seed + 1) + 19, f19_1: (seed + 1) + 24, f19_2: (seed + 1) + 29, f19_3: (seed + 1) + 34, f19_4: (seed + 1) + 39, f19_5: (seed + 1) + 44 }
	score_rec = |r| r.f19_0.plus_wrap(r.f19_1).plus_wrap(r.f19_2).plus_wrap(r.f19_3).plus_wrap(r.f19_4).plus_wrap(r.f19_5)
	score_tag = |t| match t { Val19(r) => score_rec(r).plus_wrap(20), Empty19(v) => v }
	a = map_both([r0, r1], |r| Tag19.Val19(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag19.Empty19(seed + 19) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag19.Val19(r), score_tag, |v| v.plus_wrap(b))
}

Rec20 : { f20_0 : U64, f20_1 : U64, f20_2 : U64 }
Tag20 := [Val20(Rec20), Empty20(U64)]
run_inst_20 : U64 -> U64
run_inst_20 = |seed| {
	r0 : Rec20
	r0 = { f20_0: seed + 20, f20_1: seed + 25, f20_2: seed + 30 }
	r1 : Rec20
	r1 = { f20_0: (seed + 1) + 20, f20_1: (seed + 1) + 25, f20_2: (seed + 1) + 30 }
	score_rec = |r| r.f20_0.plus_wrap(r.f20_1).plus_wrap(r.f20_2)
	score_tag = |t| match t { Val20(r) => score_rec(r).plus_wrap(21), Empty20(v) => v }
	a = map_both([r0, r1], |r| Tag20.Val20(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag20.Empty20(seed + 20) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag20.Val20(r), score_tag, |v| v.plus_wrap(b))
}

Rec21 : { f21_0 : U64, f21_1 : U64, f21_2 : U64, f21_3 : U64 }
Tag21 := [Val21(Rec21), Empty21(U64)]
run_inst_21 : U64 -> U64
run_inst_21 = |seed| {
	r0 : Rec21
	r0 = { f21_0: seed + 21, f21_1: seed + 26, f21_2: seed + 31, f21_3: seed + 36 }
	r1 : Rec21
	r1 = { f21_0: (seed + 1) + 21, f21_1: (seed + 1) + 26, f21_2: (seed + 1) + 31, f21_3: (seed + 1) + 36 }
	score_rec = |r| r.f21_0.plus_wrap(r.f21_1).plus_wrap(r.f21_2).plus_wrap(r.f21_3)
	score_tag = |t| match t { Val21(r) => score_rec(r).plus_wrap(22), Empty21(v) => v }
	a = map_both([r0, r1], |r| Tag21.Val21(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag21.Empty21(seed + 21) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag21.Val21(r), score_tag, |v| v.plus_wrap(b))
}

Rec22 : { f22_0 : U64, f22_1 : U64, f22_2 : U64, f22_3 : U64, f22_4 : U64 }
Tag22 := [Val22(Rec22), Empty22(U64)]
run_inst_22 : U64 -> U64
run_inst_22 = |seed| {
	r0 : Rec22
	r0 = { f22_0: seed + 22, f22_1: seed + 27, f22_2: seed + 32, f22_3: seed + 37, f22_4: seed + 42 }
	r1 : Rec22
	r1 = { f22_0: (seed + 1) + 22, f22_1: (seed + 1) + 27, f22_2: (seed + 1) + 32, f22_3: (seed + 1) + 37, f22_4: (seed + 1) + 42 }
	score_rec = |r| r.f22_0.plus_wrap(r.f22_1).plus_wrap(r.f22_2).plus_wrap(r.f22_3).plus_wrap(r.f22_4)
	score_tag = |t| match t { Val22(r) => score_rec(r).plus_wrap(23), Empty22(v) => v }
	a = map_both([r0, r1], |r| Tag22.Val22(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag22.Empty22(seed + 22) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag22.Val22(r), score_tag, |v| v.plus_wrap(b))
}

Rec23 : { f23_0 : U64, f23_1 : U64, f23_2 : U64, f23_3 : U64, f23_4 : U64, f23_5 : U64 }
Tag23 := [Val23(Rec23), Empty23(U64)]
run_inst_23 : U64 -> U64
run_inst_23 = |seed| {
	r0 : Rec23
	r0 = { f23_0: seed + 23, f23_1: seed + 28, f23_2: seed + 33, f23_3: seed + 38, f23_4: seed + 43, f23_5: seed + 48 }
	r1 : Rec23
	r1 = { f23_0: (seed + 1) + 23, f23_1: (seed + 1) + 28, f23_2: (seed + 1) + 33, f23_3: (seed + 1) + 38, f23_4: (seed + 1) + 43, f23_5: (seed + 1) + 48 }
	score_rec = |r| r.f23_0.plus_wrap(r.f23_1).plus_wrap(r.f23_2).plus_wrap(r.f23_3).plus_wrap(r.f23_4).plus_wrap(r.f23_5)
	score_tag = |t| match t { Val23(r) => score_rec(r).plus_wrap(24), Empty23(v) => v }
	a = map_both([r0, r1], |r| Tag23.Val23(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag23.Empty23(seed + 23) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag23.Val23(r), score_tag, |v| v.plus_wrap(b))
}

Rec24 : { f24_0 : U64, f24_1 : U64, f24_2 : U64 }
Tag24 := [Val24(Rec24), Empty24(U64)]
run_inst_24 : U64 -> U64
run_inst_24 = |seed| {
	r0 : Rec24
	r0 = { f24_0: seed + 24, f24_1: seed + 29, f24_2: seed + 34 }
	r1 : Rec24
	r1 = { f24_0: (seed + 1) + 24, f24_1: (seed + 1) + 29, f24_2: (seed + 1) + 34 }
	score_rec = |r| r.f24_0.plus_wrap(r.f24_1).plus_wrap(r.f24_2)
	score_tag = |t| match t { Val24(r) => score_rec(r).plus_wrap(25), Empty24(v) => v }
	a = map_both([r0, r1], |r| Tag24.Val24(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag24.Empty24(seed + 24) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag24.Val24(r), score_tag, |v| v.plus_wrap(b))
}

Rec25 : { f25_0 : U64, f25_1 : U64, f25_2 : U64, f25_3 : U64 }
Tag25 := [Val25(Rec25), Empty25(U64)]
run_inst_25 : U64 -> U64
run_inst_25 = |seed| {
	r0 : Rec25
	r0 = { f25_0: seed + 25, f25_1: seed + 30, f25_2: seed + 35, f25_3: seed + 40 }
	r1 : Rec25
	r1 = { f25_0: (seed + 1) + 25, f25_1: (seed + 1) + 30, f25_2: (seed + 1) + 35, f25_3: (seed + 1) + 40 }
	score_rec = |r| r.f25_0.plus_wrap(r.f25_1).plus_wrap(r.f25_2).plus_wrap(r.f25_3)
	score_tag = |t| match t { Val25(r) => score_rec(r).plus_wrap(26), Empty25(v) => v }
	a = map_both([r0, r1], |r| Tag25.Val25(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag25.Empty25(seed + 25) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag25.Val25(r), score_tag, |v| v.plus_wrap(b))
}

Rec26 : { f26_0 : U64, f26_1 : U64, f26_2 : U64, f26_3 : U64, f26_4 : U64 }
Tag26 := [Val26(Rec26), Empty26(U64)]
run_inst_26 : U64 -> U64
run_inst_26 = |seed| {
	r0 : Rec26
	r0 = { f26_0: seed + 26, f26_1: seed + 31, f26_2: seed + 36, f26_3: seed + 41, f26_4: seed + 46 }
	r1 : Rec26
	r1 = { f26_0: (seed + 1) + 26, f26_1: (seed + 1) + 31, f26_2: (seed + 1) + 36, f26_3: (seed + 1) + 41, f26_4: (seed + 1) + 46 }
	score_rec = |r| r.f26_0.plus_wrap(r.f26_1).plus_wrap(r.f26_2).plus_wrap(r.f26_3).plus_wrap(r.f26_4)
	score_tag = |t| match t { Val26(r) => score_rec(r).plus_wrap(27), Empty26(v) => v }
	a = map_both([r0, r1], |r| Tag26.Val26(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag26.Empty26(seed + 26) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag26.Val26(r), score_tag, |v| v.plus_wrap(b))
}

Rec27 : { f27_0 : U64, f27_1 : U64, f27_2 : U64, f27_3 : U64, f27_4 : U64, f27_5 : U64 }
Tag27 := [Val27(Rec27), Empty27(U64)]
run_inst_27 : U64 -> U64
run_inst_27 = |seed| {
	r0 : Rec27
	r0 = { f27_0: seed + 27, f27_1: seed + 32, f27_2: seed + 37, f27_3: seed + 42, f27_4: seed + 47, f27_5: seed + 52 }
	r1 : Rec27
	r1 = { f27_0: (seed + 1) + 27, f27_1: (seed + 1) + 32, f27_2: (seed + 1) + 37, f27_3: (seed + 1) + 42, f27_4: (seed + 1) + 47, f27_5: (seed + 1) + 52 }
	score_rec = |r| r.f27_0.plus_wrap(r.f27_1).plus_wrap(r.f27_2).plus_wrap(r.f27_3).plus_wrap(r.f27_4).plus_wrap(r.f27_5)
	score_tag = |t| match t { Val27(r) => score_rec(r).plus_wrap(28), Empty27(v) => v }
	a = map_both([r0, r1], |r| Tag27.Val27(r), score_tag)
	b = fold_pair_list([{ first: r0, second: Tag27.Empty27(seed + 27) }], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))
	pipe3(r0, |r| Tag27.Val27(r), score_tag, |v| v.plus_wrap(b))
}

run! : Str => Str
run! = |input| {
	seed = Str.count_utf8_bytes(input) + 11
	var $total = 0.U64
	$total = $total.plus_wrap(run_inst_0(seed + 0))
	$total = $total.plus_wrap(run_inst_1(seed + 1))
	$total = $total.plus_wrap(run_inst_2(seed + 2))
	$total = $total.plus_wrap(run_inst_3(seed + 3))
	$total = $total.plus_wrap(run_inst_4(seed + 4))
	$total = $total.plus_wrap(run_inst_5(seed + 5))
	$total = $total.plus_wrap(run_inst_6(seed + 6))
	$total = $total.plus_wrap(run_inst_7(seed + 7))
	$total = $total.plus_wrap(run_inst_8(seed + 8))
	$total = $total.plus_wrap(run_inst_9(seed + 9))
	$total = $total.plus_wrap(run_inst_10(seed + 10))
	$total = $total.plus_wrap(run_inst_11(seed + 11))
	$total = $total.plus_wrap(run_inst_12(seed + 12))
	$total = $total.plus_wrap(run_inst_13(seed + 13))
	$total = $total.plus_wrap(run_inst_14(seed + 14))
	$total = $total.plus_wrap(run_inst_15(seed + 15))
	$total = $total.plus_wrap(run_inst_16(seed + 16))
	$total = $total.plus_wrap(run_inst_17(seed + 17))
	$total = $total.plus_wrap(run_inst_18(seed + 18))
	$total = $total.plus_wrap(run_inst_19(seed + 19))
	$total = $total.plus_wrap(run_inst_20(seed + 20))
	$total = $total.plus_wrap(run_inst_21(seed + 21))
	$total = $total.plus_wrap(run_inst_22(seed + 22))
	$total = $total.plus_wrap(run_inst_23(seed + 23))
	$total = $total.plus_wrap(run_inst_24(seed + 24))
	$total = $total.plus_wrap(run_inst_25(seed + 25))
	$total = $total.plus_wrap(run_inst_26(seed + 26))
	$total = $total.plus_wrap(run_inst_27(seed + 27))
	"mono_fanout=28=${$total.to_str()}"
}
