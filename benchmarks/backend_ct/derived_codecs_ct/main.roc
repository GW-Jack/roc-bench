app [run!] { pf: platform "../../platform/main.roc" }

Sub0 : { code_0 : Str, qty_0 : U64, ok_0 : Bool }

Model0 : {
	id_0 : U64,
	label_0 : Str,
	active_0 : Bool,
	metric_0_0 : I64,
	metric_0_1 : I64,
	metric_0_2 : I64,
	items_0 : List(Sub0),
}

roundtrip_0 : U64 -> U64
roundtrip_0 = |seed| {
	m : Model0
	m = {
		id_0: seed + 0,
		label_0: "m0_${seed.to_str()}",
		active_0: (seed + 0) % 2 == 0,
		metric_0_0: (seed.to_i64_wrap()) * 2 - 0,
		metric_0_1: (seed.to_i64_wrap()) * 3 - 0,
		metric_0_2: (seed.to_i64_wrap()) * 4 - 0,
		items_0: [
			{ code_0: "a0", qty_0: seed + 1, ok_0: Bool.True },
			{ code_0: "b0", qty_0: seed + 2, ok_0: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model0, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_0) + m2.id_0
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub1 : { code_1 : Str, qty_1 : U64, ok_1 : Bool }

Model1 : {
	id_1 : U64,
	label_1 : Str,
	active_1 : Bool,
	metric_1_0 : I64,
	metric_1_1 : I64,
	metric_1_2 : I64,
	metric_1_3 : I64,
	items_1 : List(Sub1),
}

roundtrip_1 : U64 -> U64
roundtrip_1 = |seed| {
	m : Model1
	m = {
		id_1: seed + 1,
		label_1: "m1_${seed.to_str()}",
		active_1: (seed + 1) % 2 == 0,
		metric_1_0: (seed.to_i64_wrap()) * 2 - 1,
		metric_1_1: (seed.to_i64_wrap()) * 3 - 1,
		metric_1_2: (seed.to_i64_wrap()) * 4 - 1,
		metric_1_3: (seed.to_i64_wrap()) * 5 - 1,
		items_1: [
			{ code_1: "a1", qty_1: seed + 1, ok_1: Bool.True },
			{ code_1: "b1", qty_1: seed + 2, ok_1: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model1, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_1) + m2.id_1
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub2 : { code_2 : Str, qty_2 : U64, ok_2 : Bool }

Model2 : {
	id_2 : U64,
	label_2 : Str,
	active_2 : Bool,
	metric_2_0 : I64,
	metric_2_1 : I64,
	metric_2_2 : I64,
	metric_2_3 : I64,
	metric_2_4 : I64,
	items_2 : List(Sub2),
}

roundtrip_2 : U64 -> U64
roundtrip_2 = |seed| {
	m : Model2
	m = {
		id_2: seed + 2,
		label_2: "m2_${seed.to_str()}",
		active_2: (seed + 2) % 2 == 0,
		metric_2_0: (seed.to_i64_wrap()) * 2 - 2,
		metric_2_1: (seed.to_i64_wrap()) * 3 - 2,
		metric_2_2: (seed.to_i64_wrap()) * 4 - 2,
		metric_2_3: (seed.to_i64_wrap()) * 5 - 2,
		metric_2_4: (seed.to_i64_wrap()) * 6 - 2,
		items_2: [
			{ code_2: "a2", qty_2: seed + 1, ok_2: Bool.True },
			{ code_2: "b2", qty_2: seed + 2, ok_2: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model2, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_2) + m2.id_2
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub3 : { code_3 : Str, qty_3 : U64, ok_3 : Bool }

Model3 : {
	id_3 : U64,
	label_3 : Str,
	active_3 : Bool,
	metric_3_0 : I64,
	metric_3_1 : I64,
	metric_3_2 : I64,
	items_3 : List(Sub3),
}

roundtrip_3 : U64 -> U64
roundtrip_3 = |seed| {
	m : Model3
	m = {
		id_3: seed + 3,
		label_3: "m3_${seed.to_str()}",
		active_3: (seed + 3) % 2 == 0,
		metric_3_0: (seed.to_i64_wrap()) * 2 - 3,
		metric_3_1: (seed.to_i64_wrap()) * 3 - 3,
		metric_3_2: (seed.to_i64_wrap()) * 4 - 3,
		items_3: [
			{ code_3: "a3", qty_3: seed + 1, ok_3: Bool.True },
			{ code_3: "b3", qty_3: seed + 2, ok_3: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model3, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_3) + m2.id_3
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub4 : { code_4 : Str, qty_4 : U64, ok_4 : Bool }

Model4 : {
	id_4 : U64,
	label_4 : Str,
	active_4 : Bool,
	metric_4_0 : I64,
	metric_4_1 : I64,
	metric_4_2 : I64,
	metric_4_3 : I64,
	items_4 : List(Sub4),
}

roundtrip_4 : U64 -> U64
roundtrip_4 = |seed| {
	m : Model4
	m = {
		id_4: seed + 4,
		label_4: "m4_${seed.to_str()}",
		active_4: (seed + 4) % 2 == 0,
		metric_4_0: (seed.to_i64_wrap()) * 2 - 4,
		metric_4_1: (seed.to_i64_wrap()) * 3 - 4,
		metric_4_2: (seed.to_i64_wrap()) * 4 - 4,
		metric_4_3: (seed.to_i64_wrap()) * 5 - 4,
		items_4: [
			{ code_4: "a4", qty_4: seed + 1, ok_4: Bool.True },
			{ code_4: "b4", qty_4: seed + 2, ok_4: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model4, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_4) + m2.id_4
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub5 : { code_5 : Str, qty_5 : U64, ok_5 : Bool }

Model5 : {
	id_5 : U64,
	label_5 : Str,
	active_5 : Bool,
	metric_5_0 : I64,
	metric_5_1 : I64,
	metric_5_2 : I64,
	metric_5_3 : I64,
	metric_5_4 : I64,
	items_5 : List(Sub5),
}

roundtrip_5 : U64 -> U64
roundtrip_5 = |seed| {
	m : Model5
	m = {
		id_5: seed + 5,
		label_5: "m5_${seed.to_str()}",
		active_5: (seed + 5) % 2 == 0,
		metric_5_0: (seed.to_i64_wrap()) * 2 - 5,
		metric_5_1: (seed.to_i64_wrap()) * 3 - 5,
		metric_5_2: (seed.to_i64_wrap()) * 4 - 5,
		metric_5_3: (seed.to_i64_wrap()) * 5 - 5,
		metric_5_4: (seed.to_i64_wrap()) * 6 - 5,
		items_5: [
			{ code_5: "a5", qty_5: seed + 1, ok_5: Bool.True },
			{ code_5: "b5", qty_5: seed + 2, ok_5: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model5, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_5) + m2.id_5
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub6 : { code_6 : Str, qty_6 : U64, ok_6 : Bool }

Model6 : {
	id_6 : U64,
	label_6 : Str,
	active_6 : Bool,
	metric_6_0 : I64,
	metric_6_1 : I64,
	metric_6_2 : I64,
	items_6 : List(Sub6),
}

roundtrip_6 : U64 -> U64
roundtrip_6 = |seed| {
	m : Model6
	m = {
		id_6: seed + 6,
		label_6: "m6_${seed.to_str()}",
		active_6: (seed + 6) % 2 == 0,
		metric_6_0: (seed.to_i64_wrap()) * 2 - 6,
		metric_6_1: (seed.to_i64_wrap()) * 3 - 6,
		metric_6_2: (seed.to_i64_wrap()) * 4 - 6,
		items_6: [
			{ code_6: "a6", qty_6: seed + 1, ok_6: Bool.True },
			{ code_6: "b6", qty_6: seed + 2, ok_6: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model6, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_6) + m2.id_6
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub7 : { code_7 : Str, qty_7 : U64, ok_7 : Bool }

Model7 : {
	id_7 : U64,
	label_7 : Str,
	active_7 : Bool,
	metric_7_0 : I64,
	metric_7_1 : I64,
	metric_7_2 : I64,
	metric_7_3 : I64,
	items_7 : List(Sub7),
}

roundtrip_7 : U64 -> U64
roundtrip_7 = |seed| {
	m : Model7
	m = {
		id_7: seed + 7,
		label_7: "m7_${seed.to_str()}",
		active_7: (seed + 7) % 2 == 0,
		metric_7_0: (seed.to_i64_wrap()) * 2 - 7,
		metric_7_1: (seed.to_i64_wrap()) * 3 - 7,
		metric_7_2: (seed.to_i64_wrap()) * 4 - 7,
		metric_7_3: (seed.to_i64_wrap()) * 5 - 7,
		items_7: [
			{ code_7: "a7", qty_7: seed + 1, ok_7: Bool.True },
			{ code_7: "b7", qty_7: seed + 2, ok_7: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model7, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_7) + m2.id_7
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub8 : { code_8 : Str, qty_8 : U64, ok_8 : Bool }

Model8 : {
	id_8 : U64,
	label_8 : Str,
	active_8 : Bool,
	metric_8_0 : I64,
	metric_8_1 : I64,
	metric_8_2 : I64,
	metric_8_3 : I64,
	metric_8_4 : I64,
	items_8 : List(Sub8),
}

roundtrip_8 : U64 -> U64
roundtrip_8 = |seed| {
	m : Model8
	m = {
		id_8: seed + 8,
		label_8: "m8_${seed.to_str()}",
		active_8: (seed + 8) % 2 == 0,
		metric_8_0: (seed.to_i64_wrap()) * 2 - 8,
		metric_8_1: (seed.to_i64_wrap()) * 3 - 8,
		metric_8_2: (seed.to_i64_wrap()) * 4 - 8,
		metric_8_3: (seed.to_i64_wrap()) * 5 - 8,
		metric_8_4: (seed.to_i64_wrap()) * 6 - 8,
		items_8: [
			{ code_8: "a8", qty_8: seed + 1, ok_8: Bool.True },
			{ code_8: "b8", qty_8: seed + 2, ok_8: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model8, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_8) + m2.id_8
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub9 : { code_9 : Str, qty_9 : U64, ok_9 : Bool }

Model9 : {
	id_9 : U64,
	label_9 : Str,
	active_9 : Bool,
	metric_9_0 : I64,
	metric_9_1 : I64,
	metric_9_2 : I64,
	items_9 : List(Sub9),
}

roundtrip_9 : U64 -> U64
roundtrip_9 = |seed| {
	m : Model9
	m = {
		id_9: seed + 9,
		label_9: "m9_${seed.to_str()}",
		active_9: (seed + 9) % 2 == 0,
		metric_9_0: (seed.to_i64_wrap()) * 2 - 9,
		metric_9_1: (seed.to_i64_wrap()) * 3 - 9,
		metric_9_2: (seed.to_i64_wrap()) * 4 - 9,
		items_9: [
			{ code_9: "a9", qty_9: seed + 1, ok_9: Bool.True },
			{ code_9: "b9", qty_9: seed + 2, ok_9: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model9, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_9) + m2.id_9
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub10 : { code_10 : Str, qty_10 : U64, ok_10 : Bool }

Model10 : {
	id_10 : U64,
	label_10 : Str,
	active_10 : Bool,
	metric_10_0 : I64,
	metric_10_1 : I64,
	metric_10_2 : I64,
	metric_10_3 : I64,
	items_10 : List(Sub10),
}

roundtrip_10 : U64 -> U64
roundtrip_10 = |seed| {
	m : Model10
	m = {
		id_10: seed + 10,
		label_10: "m10_${seed.to_str()}",
		active_10: (seed + 10) % 2 == 0,
		metric_10_0: (seed.to_i64_wrap()) * 2 - 10,
		metric_10_1: (seed.to_i64_wrap()) * 3 - 10,
		metric_10_2: (seed.to_i64_wrap()) * 4 - 10,
		metric_10_3: (seed.to_i64_wrap()) * 5 - 10,
		items_10: [
			{ code_10: "a10", qty_10: seed + 1, ok_10: Bool.True },
			{ code_10: "b10", qty_10: seed + 2, ok_10: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model10, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_10) + m2.id_10
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

Sub11 : { code_11 : Str, qty_11 : U64, ok_11 : Bool }

Model11 : {
	id_11 : U64,
	label_11 : Str,
	active_11 : Bool,
	metric_11_0 : I64,
	metric_11_1 : I64,
	metric_11_2 : I64,
	metric_11_3 : I64,
	metric_11_4 : I64,
	items_11 : List(Sub11),
}

roundtrip_11 : U64 -> U64
roundtrip_11 = |seed| {
	m : Model11
	m = {
		id_11: seed + 11,
		label_11: "m11_${seed.to_str()}",
		active_11: (seed + 11) % 2 == 0,
		metric_11_0: (seed.to_i64_wrap()) * 2 - 11,
		metric_11_1: (seed.to_i64_wrap()) * 3 - 11,
		metric_11_2: (seed.to_i64_wrap()) * 4 - 11,
		metric_11_3: (seed.to_i64_wrap()) * 5 - 11,
		metric_11_4: (seed.to_i64_wrap()) * 6 - 11,
		items_11: [
			{ code_11: "a11", qty_11: seed + 1, ok_11: Bool.True },
			{ code_11: "b11", qty_11: seed + 2, ok_11: Bool.False },
		],
	}
	js = Json.to_str(m)
	ins = Str.inspect(m)
	parsed : Try(Model11, [InvalidJson(Str)])
	parsed = Json.parse(js)
	ok_len = match parsed {
		Ok(m2) => List.len(m2.items_11) + m2.id_11
		Err(_) => 0
	}
	Str.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}

run! : Str => Str
run! = |input| {
	seed = Str.count_utf8_bytes(input) + 5
	var $total = 0.U64
	$total = $total.plus_wrap(roundtrip_0(seed + 0))
	$total = $total.plus_wrap(roundtrip_1(seed + 1))
	$total = $total.plus_wrap(roundtrip_2(seed + 2))
	$total = $total.plus_wrap(roundtrip_3(seed + 3))
	$total = $total.plus_wrap(roundtrip_4(seed + 4))
	$total = $total.plus_wrap(roundtrip_5(seed + 5))
	$total = $total.plus_wrap(roundtrip_6(seed + 6))
	$total = $total.plus_wrap(roundtrip_7(seed + 7))
	$total = $total.plus_wrap(roundtrip_8(seed + 8))
	$total = $total.plus_wrap(roundtrip_9(seed + 9))
	$total = $total.plus_wrap(roundtrip_10(seed + 10))
	$total = $total.plus_wrap(roundtrip_11(seed + 11))
	"derived_codecs_ct=12=${$total.to_str()}"
}
