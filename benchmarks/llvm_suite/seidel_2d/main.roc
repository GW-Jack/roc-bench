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
	n = 480.U64 + extra * 8
	tsteps = 60.U64
	total = n * n
	nf = n.to_f64()
	inv9 = 1.0 / 9.0

	var $a = List.with_capacity(total)
	var $i = 0.U64
	while $i < n {
		var $j = 0.U64
		while $j < n {
			$a = List.append($a, ($i * ($j + 2) + 2).to_f64() / nf)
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
				v = (
					get_f64($a, up + $c - 1)
					+ get_f64($a, up + $c)
					+ get_f64($a, up + $c + 1)
					+ get_f64($a, row + $c - 1)
					+ get_f64($a, row + $c)
					+ get_f64($a, row + $c + 1)
					+ get_f64($a, dn + $c - 1)
					+ get_f64($a, dn + $c)
					+ get_f64($a, dn + $c + 1)
				) * inv9
				$a = set_f64($a, row + $c, v)
				$c = $c + 1
			}
			$r = $r + 1
		}
		$t = $t + 1
	}

	var $sum = 0.0
	var $idx = 0.U64
	while $idx < total {
		$sum = $sum + get_f64($a, $idx) * (($idx % 19) + 1).to_f64()
		$idx = $idx + 1
	}

	"seidel_2d=${$sum.to_str()}"
}
