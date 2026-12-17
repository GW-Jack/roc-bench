app [run!] { pf: platform "../../platform/main.roc" }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_u64 : List(U64), U64, U64 -> List(U64)
set_u64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

append_u64_ascii : List(U8), U64 -> List(U8)
append_u64_ascii = |buf_in, val_in| {
	if val_in == 0 {
		List.append(buf_in, 48.U8)
	} else {
		var $v = val_in
		var $rev = List.with_capacity(20)
		while $v > 0 {
			$rev = List.append($rev, (48 + ($v % 10)).to_u8_wrap())
			$v = $v // 10
		}
		var $out = buf_in
		var $k = List.len($rev)
		while $k > 0 {
			$k = $k - 1
			$out = List.append($out, get_u8($rev, $k))
		}
		$out
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	rows = 600000.U64 + extra * 10000

	# Synthesize deterministic CSV byte stream: id,region,cat,qty,price\n
	var $csv = List.with_capacity(rows * 24)
	var $state = 0x55aa55aa12345679.U64.plus_wrap(extra * 3571)
	var $i = 0.U64
	while $i < rows {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		reg = ($state.shr_wrap(24)) % 8
		cat = ($state.shr_wrap(16)) % 8
		qty = (($state.shr_wrap(8)) % 50) + 1
		price = (($state.shr_wrap(32)) % 4000) + 50

		$csv = append_u64_ascii($csv, $i)
		$csv = List.append($csv, 44.U8)
		$csv = append_u64_ascii($csv, reg)
		$csv = List.append($csv, 44.U8)
		$csv = append_u64_ascii($csv, cat)
		$csv = List.append($csv, 44.U8)
		$csv = append_u64_ascii($csv, qty)
		$csv = List.append($csv, 44.U8)
		$csv = append_u64_ascii($csv, price)
		$csv = List.append($csv, 10.U8)
		$i = $i + 1
	}

	# Stream-parse CSV and aggregate revenue per (region, cat) bucket
	len = List.len($csv)
	var $rev = List.repeat(0.U64, 64)
	var $parsed = 0.U64
	var $pos = 0.U64
	while $pos < len {
		# Parse 5 comma/newline-delimited unsigned integers
		var $f0 = 0.U64
		while $pos < len and get_u8($csv, $pos) != 44 {
			$f0 = $f0 * 10 + (get_u8($csv, $pos).to_u64() - 48)
			$pos = $pos + 1
		}
		$pos = $pos + 1

		var $f1 = 0.U64
		while $pos < len and get_u8($csv, $pos) != 44 {
			$f1 = $f1 * 10 + (get_u8($csv, $pos).to_u64() - 48)
			$pos = $pos + 1
		}
		$pos = $pos + 1

		var $f2 = 0.U64
		while $pos < len and get_u8($csv, $pos) != 44 {
			$f2 = $f2 * 10 + (get_u8($csv, $pos).to_u64() - 48)
			$pos = $pos + 1
		}
		$pos = $pos + 1

		var $f3 = 0.U64
		while $pos < len and get_u8($csv, $pos) != 44 {
			$f3 = $f3 * 10 + (get_u8($csv, $pos).to_u64() - 48)
			$pos = $pos + 1
		}
		$pos = $pos + 1

		var $f4 = 0.U64
		while $pos < len and get_u8($csv, $pos) != 10 {
			$f4 = $f4 * 10 + (get_u8($csv, $pos).to_u64() - 48)
			$pos = $pos + 1
		}
		$pos = $pos + 1

		bucket = ($f1 * 8 + $f2).bitwise_and(63)
		$rev = set_u64($rev, bucket, get_u64($rev, bucket) + $f3 * $f4 + ($f0.bitwise_and(7)))
		$parsed = $parsed + 1
	}

	var $total_rev = 0.U64
	var $chk = 0.U64
	var $bi = 0.U64
	while $bi < 64 {
		rv = get_u64($rev, $bi)
		$total_rev = $total_rev + rv
		$chk = $chk.times_wrap(131).plus_wrap(rv)
		$bi = $bi + 1
	}

	"csv_aggregate=${$parsed.to_str()}:${$total_rev.to_str()}:${$chk.to_str()}"
}
