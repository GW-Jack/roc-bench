app [run!] { pf: platform "../../platform/main.roc" }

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

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 384.U64 + extra * 8
	total = n * n

	var $dist = List.with_capacity(total)
	var $i = 0.U64
	while $i < n {
		var $j = 0.U64
		while $j < n {
			v = if $i == $j {
				0.I64
			} else if ($i + $j) % 13 == 0 or ($i + $j) % 7 == 0 or ($i + $j) % 11 == 0 {
				999.I64
			} else {
				(($i * $j) % 7 + 1).to_i64_wrap()
			}
			$dist = List.append($dist, v)
			$j = $j + 1
		}
		$i = $i + 1
	}

	var $k = 0.U64
	while $k < n {
		k_row = $k * n
		var $ii = 0.U64
		while $ii < n {
			i_row = $ii * n
			dik = get_i64($dist, i_row + $k)
			var $jj = 0.U64
			while $jj < n {
				cand = dik + get_i64($dist, k_row + $jj)
				cur = get_i64($dist, i_row + $jj)
				if cand < cur {
					$dist = set_i64($dist, i_row + $jj, cand)
				}
				$jj = $jj + 1
			}
			$ii = $ii + 1
		}
		$k = $k + 1
	}

	var $sum = 0.I64
	var $chk = 0.U64
	var $idx = 0.U64
	while $idx < total {
		v = get_i64($dist, $idx)
		$sum = $sum + v
		$chk = $chk.times_wrap(131).plus_wrap(v.to_u64_wrap())
		$idx = $idx + 1
	}

	"floyd_warshall=${n.to_str()}:${$sum.to_str()}:${$chk.to_str()}"
}
