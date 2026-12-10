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
	n = 512.U64 + extra * 8
	tsteps = 80.U64
	total = n * n
	nf = n.to_f64()

	var $a = List.with_capacity(total)
	var $b = List.with_capacity(total)
	var $i = 0.U64
	while $i < n {
		var $j = 0.U64
		while $j < n {
			$a = List.append($a, ($i * ($j + 2) + 2).to_f64() / nf)
			$b = List.append($b, ($i * ($j + 3) + 3).to_f64() / nf)
			$j = $j + 1
		}
		$i = $i + 1
	}

	var $t = 0.U64
	while $t < tsteps {
		var $r = 1.U64
		while $r < n - 1 {
			row = $r * n
			up = row - n
			dn = row + n
			var $c = 1.U64
			while $c < n - 1 {
				v = 0.2 * (
					get_f64($a, row + $c)
					+ get_f64($a, row + $c - 1)
					+ get_f64($a, row + $c + 1)
					+ get_f64($a, dn + $c)
					+ get_f64($a, up + $c)
				)
				$b = set_f64($b, row + $c, v)
				$c = $c + 1
			}
			$r = $r + 1
		}

		var $r2 = 1.U64
		while $r2 < n - 1 {
			row = $r2 * n
			up = row - n
			dn = row + n
			var $c2 = 1.U64
			while $c2 < n - 1 {
				v = 0.2 * (
					get_f64($b, row + $c2)
					+ get_f64($b, row + $c2 - 1)
					+ get_f64($b, row + $c2 + 1)
					+ get_f64($b, dn + $c2)
					+ get_f64($b, up + $c2)
				)
				$a = set_f64($a, row + $c2, v)
				$c2 = $c2 + 1
			}
			$r2 = $r2 + 1
		}
		$t = $t + 1
	}

	var $sum = 0.0
	var $idx = 0.U64
	while $idx < total {
		w = (($idx % 17) + 1).to_f64()
		$sum = $sum + get_f64($a, $idx) * w
		$idx = $idx + 1
	}

	"jacobi_2d=${$sum.to_str()}"
}
