app [run!] { pf: platform "../../platform/main.roc" }

mul_mod : U64, U64, U64 -> U64
mul_mod = |a, b, m|
	((a.to_u128() * b.to_u128()) % m.to_u128()).to_u64_wrap()

pow_mod : U64, U64, U64 -> U64
pow_mod = |base_in, exp_in, mod| {
	var $res = 1.U64
	var $b = base_in % mod
	var $e = exp_in
	while $e > 0 {
		if $e.bitwise_and(1) != 0 {
			$res = mul_mod($res, $b, mod)
		}
		$b = mul_mod($b, $b, mod)
		$e = $e.shr_wrap(1)
	}
	$res
}

check_witness : U64, U64, U64, U64 -> Bool
check_witness = |n, d, s, a| {
	if a % n == 0 {
		True
	} else {
		var $x = pow_mod(a, d, n)
		if $x == 1 or $x == n - 1 {
			True
		} else {
			var $ok = False
			var $r = 1.U64
			while $r < s and !$ok {
				$x = mul_mod($x, $x, n)
				if $x == n - 1 {
					$ok = True
				}
				$r = $r + 1
			}
			$ok
		}
	}
}

# Deterministic Miller-Rabin for all 64-bit unsigned integers using 7 bases
is_prime_u64 : U64 -> Bool
is_prime_u64 = |n| {
	if n < 2 {
		False
	} else if n == 2 or n == 3 or n == 5 or n == 7 {
		True
	} else if n % 2 == 0 or n % 3 == 0 or n % 5 == 0 {
		False
	} else {
		var $d = n - 1
		var $s = 0.U64
		while $d.bitwise_and(1) == 0 {
			$d = $d.shr_wrap(1)
			$s = $s + 1
		}
		if !check_witness(n, $d, $s, 2) {
			False
		} else if !check_witness(n, $d, $s, 325) {
			False
		} else if !check_witness(n, $d, $s, 9375) {
			False
		} else if !check_witness(n, $d, $s, 28178) {
			False
		} else if !check_witness(n, $d, $s, 450775) {
			False
		} else if !check_witness(n, $d, $s, 9780504) {
			False
		} else {
			check_witness(n, $d, $s, 1795265022)
		}
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	count = 60000.U64 + extra * 2000
	base = 1000000000000000003.U64 + extra * 2

	var $primes = 0.U64
	var $chk = 0.U64
	var $i = 0.U64
	while $i < count {
		cand = base + $i * 2
		if is_prime_u64(cand) {
			$primes = $primes + 1
			$chk = $chk.times_wrap(131).plus_wrap(cand)
		}
		$i = $i + 1
	}

	"miller_rabin_u128=${count.to_str()}:${$primes.to_str()}:${$chk.to_str()}"
}
