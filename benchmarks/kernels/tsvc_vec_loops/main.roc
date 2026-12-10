app [run!] { pf: platform "../../platform/main.roc" }

## Canonical auto-vectorization probe suite inspired by llvm-test-suite TSVC & LoopVectorization.
## Exercises 8 distinct loop-vectorization patterns on F64 lists:
##   s000 (unit-stride add), s111 (stride-2), s121 (loop-carried dep), s161 (branch/mask),
##   s271 (masked FMA), s311 (sum reduction), s315 (max+argmax), saxpy+dot.

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i| List.get(xs, i) ?? 0.0

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 32768.U64
	reps = 50.U64 + extra * 2

	var $a = List.with_capacity(n)
	var $b = List.with_capacity(n)
	var $c = List.with_capacity(n)
	var $d = List.with_capacity(n)

	var $rng = 0x123456789abcdef1.U64.plus_wrap(extra * 4093)
	var $i = 0.U64
	while $i < n {
		$rng = lcg_next($rng)
		va = ((($rng.shr_wrap(24)) % 2001).to_f64() - 1000.0) * 0.001
		$rng = lcg_next($rng)
		vb = ((($rng.shr_wrap(24)) % 2001).to_f64() - 1000.0) * 0.001
		$rng = lcg_next($rng)
		vc = ((($rng.shr_wrap(24)) % 2001).to_f64() - 1000.0) * 0.001
		$rng = lcg_next($rng)
		vd = ((($rng.shr_wrap(24)) % 2001).to_f64() - 1000.0) * 0.001
		$a = List.append($a, va)
		$b = List.append($b, vb)
		$c = List.append($c, vc)
		$d = List.append($d, vd)
		$i = $i + 1
	}

	var $red_sum = 0.0.F64
	var $argmax_sum = 0.U64
	var $r = 0.U64
	while $r < reps {
		# s000: unit-stride vector add (a[i] = b[i] + c[i] * 0.5)
		var $k = 0.U64
		while $k < n {
			$a = List.set($a, $k, get_f64($b, $k) + get_f64($c, $k) * 0.5) ?? $a
			$k = $k + 1
		}

		# s111: stride-2 vector update
		var $k2 = 1.U64
		while $k2 < n {
			$a = List.set($a, $k2, get_f64($a, $k2 - 1) + get_f64($b, $k2) * 0.25) ?? $a
			$k2 = $k2 + 2
		}

		# s271: masked FMA (if b[i] > 0 { a[i] += b[i] * c[i] })
		var $k3 = 0.U64
		while $k3 < n {
			bv = get_f64($b, $k3)
			if bv > 0.0 {
				$a = List.set($a, $k3, get_f64($a, $k3) + bv * get_f64($c, $k3)) ?? $a
			}
			$k3 = $k3 + 1
		}

		# s161: branchy two-way update
		var $k4 = 0.U64
		while $k4 + 1 < n {
			if get_f64($b, $k4) < 0.0 {
				$c = List.set($c, $k4 + 1, get_f64($a, $k4) + get_f64($d, $k4) * 0.125) ?? $c
			} else {
				$a = List.set($a, $k4, get_f64($c, $k4) + get_f64($d, $k4) * 0.125) ?? $a
			}
			$k4 = $k4 + 1
		}

		# s121: loop-carried scalar forward dependence (a[i] = a[i+1] + b[i] * 0.0625)
		var $k5 = 0.U64
		while $k5 + 1 < n {
			$a = List.set($a, $k5, get_f64($a, $k5 + 1) + get_f64($b, $k5) * 0.0625) ?? $a
			$k5 = $k5 + 1
		}

		# s311 + dot + s315: sum reduction, dot-product, and max + argmax
		var $s = 0.0.F64
		var $dot = 0.0.F64
		var $best_v = get_f64($a, 0)
		var $best_i = 0.U64
		var $k6 = 0.U64
		while $k6 < n {
			av = get_f64($a, $k6)
			$s = $s + av
			$dot = $dot + av * get_f64($d, $k6)
			if av > $best_v {
				$best_v = av
				$best_i = $k6
			}
			$k6 = $k6 + 1
		}
		$red_sum = $red_sum + ($s + $dot) * 0.001 + $best_v
		$argmax_sum = $argmax_sum + $best_i
		$r = $r + 1
	}

	"tsvc_vec_loops:${reps.to_str()}:${$argmax_sum.to_str()}=${$red_sum.to_str()}"
}
