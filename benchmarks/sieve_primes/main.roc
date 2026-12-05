app [main!] { pf: platform "../../../roc/test/fx/platform/main.roc" }

import pf.Stdout

sieve_count : U64 -> U64
sieve_count = |limit| {
	var $is_prime = List.with_capacity(limit + 1)
	for _ in 0.U64..=limit {
		$is_prime = $is_prime.append(1.U8)
	}
	$is_prime = match $is_prime.set(0, 0) {
		Ok(u) => u
		Err(_) => $is_prime
	}
	$is_prime = match $is_prime.set(1, 0) {
		Ok(u) => u
		Err(_) => $is_prime
	}

	var $p = 2.U64
	while $p * $p <= limit {
		flag = match $is_prime.get($p) {
			Ok(v) => v
			Err(_) => 0
		}
		if flag == 1 {
			var $m = $p * $p
			while $m <= limit {
				$is_prime = match $is_prime.set($m, 0) {
					Ok(u) => u
					Err(_) => $is_prime
				}
				$m = $m + $p
			}
		}
		$p = $p + 1
	}

	var $sum = 0.U64
	for i in 2.U64..=limit {
		flag = match $is_prime.get(i) {
			Ok(v) => v
			Err(_) => 0
		}
		if flag == 1 {
			$sum = $sum + i
		}
	}
	$sum
}

main! = || {
	var $acc = 0.U64
	for _ in 0.U64..<20 {
		$acc = $acc + sieve_count(100_000)
	}
	Stdout.line!($acc.to_str())
}
