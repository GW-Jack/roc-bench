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
	n = 560.U64 + extra * 8
	total = n * n
	nf = n.to_f64()

	var $a = List.with_capacity(total)
	var $i = 0.U64
	while $i < n {
		var $j = 0.U64
		while $j < n {
			v = if $i == $j {
				nf + 2.0
			} else {
				1.0 / (1.0 + (($i + $j) % 23).to_f64())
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
			j_row = $j * n
			var $s = get_f64($a, r_row + $j)
			var $k = 0.U64
			while $k < $j {
				$s = $s - get_f64($a, r_row + $k) * get_f64($a, j_row + $k)
				$k = $k + 1
			}
			$a = set_f64($a, r_row + $j, $s / get_f64($a, j_row + $j))
			$j = $j + 1
		}
		var $diag = get_f64($a, r_row + $r)
		var $k2 = 0.U64
		while $k2 < $r {
			v = get_f64($a, r_row + $k2)
			$diag = $diag - v * v
			$k2 = $k2 + 1
		}
		$a = set_f64($a, r_row + $r, F64.sqrt($diag))
		$r = $r + 1
	}

	var $sum = 0.0
	var $ii = 0.U64
	while $ii < n {
		row = $ii * n
		var $jj = 0.U64
		while $jj <= $ii {
			w = ((($ii + $jj) % 13) + 1).to_f64()
			$sum = $sum + get_f64($a, row + $jj) * w
			$jj = $jj + 1
		}
		$ii = $ii + 1
	}

	"cholesky=${$sum.to_str()}"
}
