app [run!] { pf: platform "../../platform/main.roc" }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

get_i64 : List(I64), U64 -> I64
get_i64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_i64 : List(I64), U64, I64 -> List(I64)
set_i64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

min3 : I64, I64, I64 -> I64
min3 = |a, b, c| {
	ab = if a < b { a } else { b }
	if ab < c { ab } else { c }
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	pairs = 500.U64 + extra * 15
	seq_len = 240.U64

	var $prev = List.repeat(0.I64, seq_len + 1)
	var $curr = List.repeat(0.I64, seq_len + 1)
	var $s1 = List.repeat(0.U8, seq_len)
	var $s2 = List.repeat(0.U8, seq_len)

	var $state = 0x77771111aaaa5555.U64.plus_wrap(extra * 8887)
	var $total_dist = 0.I64
	var $chk = 0.U64

	var $p = 0.U64
	while $p < pairs {
		# Generate two related sequences (approx 20% mutations + indels)
		var $i = 0.U64
		while $i < seq_len {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			b1 = (($state.shr_wrap(24)) % 8).to_u8_wrap()
			$s1 = match List.set($s1, $i, b1) { Ok(n) => n, Err(_) => $s1 }
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			mut = ($state.shr_wrap(24)) % 10
			b2 = if mut < 7 { b1 } else { (($state.shr_wrap(16)) % 8).to_u8_wrap() }
			$s2 = match List.set($s2, $i, b2) { Ok(n) => n, Err(_) => $s2 }
			$i = $i + 1
		}

		# Wagner-Fischer edit distance (2-row rolling DP)
		var $j0 = 0.U64
		while $j0 <= seq_len {
			$prev = set_i64($prev, $j0, $j0.to_i64_wrap())
			$j0 = $j0 + 1
		}

		var $r = 1.U64
		while $r <= seq_len {
			c1 = get_u8($s1, $r - 1)
			$curr = set_i64($curr, 0, $r.to_i64_wrap())
			var $c = 1.U64
			while $c <= seq_len {
				cost = if c1 == get_u8($s2, $c - 1) { 0.I64 } else { 1.I64 }
				del_c = get_i64($prev, $c) + 1
				ins_c = get_i64($curr, $c - 1) + 1
				sub_c = get_i64($prev, $c - 1) + cost
				$curr = set_i64($curr, $c, min3(del_c, ins_c, sub_c))
				$c = $c + 1
			}
			tmp = $prev
			$prev = $curr
			$curr = tmp
			$r = $r + 1
		}

		dist = get_i64($prev, seq_len)
		$total_dist = $total_dist + dist
		$chk = $chk.times_wrap(131).plus_wrap(dist.to_u64_wrap())
		$p = $p + 1
	}

	"levenshtein_dp=${pairs.to_str()}:${$total_dist.to_str()}:${$chk.to_str()}"
}
