app [run!] { pf: platform "../../platform/main.roc" }

xorshift64 : U64 -> U64
xorshift64 = |s0| {
	s1 = s0.bitwise_xor(s0.shr_wrap(12))
	s2 = s1.bitwise_xor(s1.shl_wrap(25))
	s2.bitwise_xor(s2.shr_wrap(27))
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 12000000.U64 + extra * 250000
	inv = 1.0 / 4294967296.0

	var $s = 0x9e3779b97f4a7c15.U64.plus_wrap(extra * 65537)
	var $hits = 0.U64
	var $acc = 0.0
	var $i = 0.U64
	while $i < n {
		$s = xorshift64($s)
		u0 = ($s.times_wrap(2685821657736338717))
		x = (u0.shr_wrap(32)).to_f64() * inv
		y = (u0.bitwise_and(0xffffffff)).to_f64() * inv
		$s = xorshift64($s)
		u1 = ($s.times_wrap(2685821657736338717))
		z = (u1.shr_wrap(32)).to_f64() * inv
		w = (u1.bitwise_and(0xffffffff)).to_f64() * inv
		r2 = x * x + y * y + z * z + w * w
		if r2 <= 1.0 {
			$hits = $hits + 1
			$acc = $acc + F64.sqrt(1.0 - r2)
		}
		$i = $i + 1
	}

	# 4D unit ball volume = pi^2 / 2; estimate = 32 * hits / n + mean sqrt(1 - r^2)
	est = 32.0 * ($hits.to_f64() / n.to_f64()) + ($acc / n.to_f64())
	"monte_carlo_pi=${est.to_str()}"
}
