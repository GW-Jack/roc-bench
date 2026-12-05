app [run!] { pf: platform "../../platform/main.roc" }
is_safe : List(I64) -> Bool
is_safe = |nums| {
	len = List.len(nums)
	if len < 2 { return True }
	var $inc = True
	var $dec = True
	var $i = 1.U64
	while $i < len {
		a = match List.get(nums, $i - 1) { Ok(v) => v, Err(_) => 0 }
		b = match List.get(nums, $i) { Ok(v) => v, Err(_) => 0 }
		diff = b - a
		if diff < 1 or diff > 3 { $inc = False }
		if diff > -1 or diff < -3 { $dec = False }
		$i = $i + 1
	}
	$inc or $dec
}
parse_line : Str -> List(I64)
parse_line = |line| {
	parts = Str.split_on(line, " ")
	var $out = List.with_capacity(List.len(parts))
	for p in parts {
		match I64.from_str(p) {
			Ok(n) => { $out = List.append($out, n) }
			Err(_) => {}
		}
	}
	$out
}
sample_input = "7 6 4 2 1\n1 2 7 8 9\n9 7 6 2 1\n1 3 2 4 5\n8 6 4 4 1\n1 3 6 7 9\n10 12 15 17 20\n50 48 45 44 41"
run! : Str => Str
run! = |input| {
	reps = 120000.U64 + Str.count_utf8_bytes(input)
	var $safe_count = 0.U64
	var $rep = 0.U64
	while $rep < reps {
		for line in Str.split_on(sample_input, "\n") {
			if is_safe(parse_line(line)) { $safe_count = $safe_count + 1 }
		}
		$rep = $rep + 1
	}
	"safe=${$safe_count.to_str()}"
}
