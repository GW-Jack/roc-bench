app [run!] { pf: platform "../../platform/main.roc" }
run! : Str => Str
run! = |input| {
	limit = 2000000.U64 + Str.count_utf8_bytes(input)
	var $grand = 0.U64
	var $rep = 0.U64
	while $rep < 8 {
		var $is_prime = List.repeat(1.U8, limit + 1)
		var $p = 2.U64
		while $p * $p <= limit {
			flag = match List.get($is_prime, $p) { Ok(v) => v, Err(_) => 0 }
			if flag == 1 {
				var $m = $p * $p
				while $m <= limit {
					$is_prime = match List.set($is_prime, $m, 0.U8) { Ok(nx) => nx, Err(_) => $is_prime }
					$m = $m + $p
				}
			}
			$p = $p + 1
		}
		var $count = 0.U64
		var $i = 2.U64
		while $i <= limit {
			v = match List.get($is_prime, $i) { Ok(b) => b, Err(_) => 0 }
			if v == 1 { $count = $count + 1 }
			$i = $i + 1
		}
		$grand = $grand + $count
		$rep = $rep + 1
	}
	"sieve=${$grand.to_str()}"
}
