app [run!] { pf: platform "../../platform/main.roc" }

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0.0
	}

set_f64 : List(F64), U64, F64 -> List(F64)
set_f64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 400.U64 + extra * 8
	total = n * n
	nf = n.to_f64()

	var $a = List.with_capacity(total)
	var $i = 0.U64
	while $i < n {
		var $j = 0.U64
		while $j < n {
			v = if $i == $j {
				nf + 1.0
			} else {
				1.0 / (1.0 + (($i + $j) % 29).to_f64())
			}
			$a = List.append($a, v)
			$j = $j + 1
		}
		$i = $i + 1
	}

	var $r = 0.U64
	while $r < n {
		r_row = $r * n
		var $j = 0.U64
		while $j < $r {
			var $s = get_f64($a, r_row + $j)
			var $k = 0.U64
			while $k < $j {
				$s = $s - get_f64($a, r_row + $k) * get_f64($a, $k * n + $j)
				$k = $k + 1
			}
			$a = set_f64($a, r_row + $j, $s / get_f64($a, $j * n + $j))
			$j = $j + 1
		}

		var $j2 = $r
		while $j2 < n {
			var $s2 = get_f64($a, r_row + $j2)
			var $k2 = 0.U64
			while $k2 < $r {
				$s2 = $s2 - get_f64($a, r_row + $k2) * get_f64($a, $k2 * n + $j2)
				$k2 = $k2 + 1
			}
			$a = set_f64($a, r_row + $j2, $s2)
			$j2 = $j2 + 1
		}
		$r = $r + 1
	}

	var $sum = 0.0
	var $idx = 0.U64
	while $idx < total {
		$sum = $sum + get_f64($a, $idx) * (($idx % 13) + 1).to_f64()
		$idx = $idx + 1
	}

	"lu_decomp=${$sum.to_str()}"
}
