app [run!] { pf: platform "../../platform/main.roc" }
get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 0.0 }
run! : Str => Str
run! = |input| {
	n = 256.U64 + Str.count_utf8_bytes(input)
	nn = n * n
	var $a = List.with_capacity(nn)
	var $b = List.with_capacity(nn)
	var $idx = 0.U64
	while $idx < nn {
		a_val = (($idx * 3 + 1) % 97).to_f64() * 0.01
		b_val = (($idx * 5 + 7) % 89).to_f64() * 0.01
		$a = List.append($a, a_val)
		$b = List.append($b, b_val)
		$idx = $idx + 1
	}
	var $bt = List.repeat(0.0, nn)
	var $r = 0.U64
	while $r < n {
		var $c = 0.U64
		while $c < n {
			v = get_f64($b, $r * n + $c)
			$bt = match List.set($bt, $c * n + $r, v) { Ok(nx) => nx, Err(_) => $bt }
			$c = $c + 1
		}
		$r = $r + 1
	}
	var $checksum = 0.0
	var $rep = 0.U64
	while $rep < 8 {
		var $i = 0.U64
		while $i < n {
			row_a = $i * n
			var $j = 0.U64
			while $j < n {
				row_b = $j * n
				var $acc = 0.0
				var $k = 0.U64
				while $k < n {
					$acc = $acc + get_f64($a, row_a + $k) * get_f64($bt, row_b + $k)
					$k = $k + 1
				}
				$checksum = $checksum + $acc
				$j = $j + 1
			}
			$i = $i + 1
		}
		$rep = $rep + 1
	}
	"matmul=${$checksum.to_str()}"
}
