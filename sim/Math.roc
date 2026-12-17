Math :: [].{
	is_finite : F64 -> Bool
	is_finite = |x| x == x and x > -1.0e300 and x < 1.0e300

	ln : F64 -> F64
	ln = |x| {
		if !(x > 0.0) {
			-1.0e30
		} else {
			bits = x.to_bits()
			exp_bits = bits.shr_zf_wrap(52).bitwise_and(0x7ff)
			if exp_bits == 0x7ff {
				700.0
			} else {
				# Normalize subnormals (exp_bits == 0) by scaling by 2^52
				(norm_bits, exp_adj) = if exp_bits == 0 {
					scaled = x * 4503599627370496.0
					(scaled.to_bits(), -52.I64)
				} else {
					(bits, 0.I64)
				}
				n_exp_bits = norm_bits.shr_zf_wrap(52).bitwise_and(0x7ff)
				e_i64 = n_exp_bits.to_i64_wrap() - 1023 + exp_adj
				mant_bits = norm_bits.bitwise_and(0x000f_ffff_ffff_ffff).bitwise_or(0x3ff0_0000_0000_0000)
				m = F64.from_bits(mant_bits)
				t = (m - 1.0) / (m + 1.0)
				t2 = t * t
				var $term = t
				var $sum = t
				for k in 1.U64..<10 {
					$term = $term * t2
					denom = (2 * k + 1).to_f64()
					$sum = $sum + $term / denom
				}
				ln2 = 0.693147180559945309417
				2.0 * $sum + e_i64.to_f64() * ln2
			}
		}
	}

	exp : F64 -> F64
	exp = |x| {
		clamped = if x > 500.0 {
			500.0
		} else if x < -500.0 {
			-500.0
		} else {
			x
		}
		F64.e.pow(clamped)
	}

	get_f64 : List(F64), U64 -> F64
	get_f64 = |xs, idx| {
		match xs.get(idx) {
			Ok(v) => v
			Err(_) => 0.0
		}
	}

	set_f64 : List(F64), U64, F64 -> List(F64)
	set_f64 = |xs, idx, val| {
		match xs.set(idx, val) {
			Ok(updated) => updated
			Err(_) => xs
		}
	}

	add_at : List(F64), U64, F64 -> List(F64)
	add_at = |xs, idx, delta| {
		cur = get_f64(xs, idx)
		set_f64(xs, idx, cur + delta)
	}

	zeros : U64 -> List(F64)
	zeros = |n| {
		var $out = List.with_capacity(n)
		for _ in 0.U64..<n {
			$out = $out.append(0.0)
		}
		$out
	}

	dot : List(F64), U64, List(F64), U64, U64 -> F64
	dot = |a, a_off, b, b_off, n| {
		var $sum = 0.0
		for i in 0.U64..<n {
			$sum = $sum + get_f64(a, a_off + i) * get_f64(b, b_off + i)
		}
		$sum
	}

	## Cholesky factorization L (lower triangular, n x n row-major) of SPD matrix A.
	cholesky : List(F64), U64 -> List(F64)
	cholesky = |a, n| {
		var $l = zeros(n * n)
		for i in 0.U64..<n {
			for j in 0.U64..=i {
				var $sum = 0.0
				for k in 0.U64..<j {
					$sum = $sum + get_f64($l, i * n + k) * get_f64($l, j * n + k)
				}
				if i == j {
					diag = get_f64(a, i * n + i) - $sum
					safe_diag = if !(diag > 1.0e-10) { 1.0e-10 } else { diag }
					$l = set_f64($l, i * n + j, safe_diag.sqrt())
				} else {
					ljj = get_f64($l, j * n + j)
					raw_val = (get_f64(a, i * n + j) - $sum) / ljj
					val = if is_finite(raw_val) { raw_val } else { 0.0 }
					$l = set_f64($l, i * n + j, val)
				}
			}
		}
		$l
	}

	## Solve L * L^T * x = b given lower-triangular Cholesky factor L.
	cholesky_solve : List(F64), List(F64), U64 -> List(F64)
	cholesky_solve = |l, b, n| {
		var $y = zeros(n)
		for i in 0.U64..<n {
			var $sum = 0.0
			for k in 0.U64..<i {
				$sum = $sum + get_f64(l, i * n + k) * get_f64($y, k)
			}
			lii = get_f64(l, i * n + i)
			$y = set_f64($y, i, (get_f64(b, i) - $sum) / lii)
		}

		var $x = zeros(n)
		for rev in 0.U64..<n {
			i = n - 1 - rev
			var $sum = 0.0
			for k in (i + 1)..<n {
				$sum = $sum + get_f64(l, k * n + i) * get_f64($x, k)
			}
			lii = get_f64(l, i * n + i)
			$x = set_f64($x, i, (get_f64($y, i) - $sum) / lii)
		}
		$x
	}

	## Invert SPD matrix A given its Cholesky factor L: returns A^{-1} (n x n row-major).
	cholesky_invert : List(F64), U64 -> List(F64)
	cholesky_invert = |l, n| {
		var $inv = zeros(n * n)
		for col in 0.U64..<n {
			var $e = zeros(n)
			$e = set_f64($e, col, 1.0)
			x = cholesky_solve(l, $e, n)
			for row in 0.U64..<n {
				$inv = set_f64($inv, row * n + col, get_f64(x, row))
			}
		}
		$inv
	}

	## Euclidean projection onto the probability simplex { w >= 0, sum(w) = 1 }.
	## Uses Duchi et al. (2008) algorithm (O(n^2) insertion sort for small n = d).
	project_simplex : List(F64) -> List(F64)
	project_simplex = |v| {
		n = v.len()
		if n == 0 {
			[]
		} else {
			# Copy and sort descending
			var $u = v
			for i in 1.U64..<n {
				key = get_f64($u, i)
				var $j = i
				while $j > 0 {
					prev = get_f64($u, $j - 1)
					if prev < key {
						$u = set_f64($u, $j, prev)
						$j = $j - 1
					} else {
						break
					}
				}
				$u = set_f64($u, $j, key)
			}

			var $cssv = 0.0
			var $rho = 0.U64
			var $theta = 0.0
			for j in 0.U64..<n {
				uj = get_f64($u, j)
				$cssv = $cssv + uj
				t = ($cssv - 1.0) / (j + 1).to_f64()
				if uj > t {
					$rho = j
					$theta = t
				}
			}
			_ = $rho

			var $out = List.with_capacity(n)
			for i in 0.U64..<n {
				val = get_f64(v, i) - $theta
				$out = $out.append(if val > 0.0 { val } else { 0.0 })
			}
			$out
		}
	}

	## Format F64 with fixed 3 decimal places for clean terminal tables.
	fmt3 : F64 -> Str
	fmt3 = |x| {
		neg = x < 0.0
		ax = x.abs()
		scaled = (ax * 1000.0 + 0.5)
		whole_i = match scaled.floor_to_i64_try() {
			Ok(v) => v
			Err(_) => 0
		}
		int_part = whole_i // 1000
		frac_part = whole_i - int_part * 1000
		frac_str = if frac_part < 10 {
			"00${frac_part.to_str()}"
		} else if frac_part < 100 {
			"0${frac_part.to_str()}"
		} else {
			frac_part.to_str()
		}
		sign = if neg and whole_i > 0 { "-" } else { "" }
		"${sign}${int_part.to_str()}.${frac_str}"
	}

	## Format F64 as percentage with 1 decimal place (e.g. +4.2% or -1.5%).
	fmt_pct : F64 -> Str
	fmt_pct = |x| {
		# Convert log-ratio x = ln(cand / base) to exact percentage change (exp(x) - 1) * 100
		pct = (exp(x) - 1.0) * 100.0
		neg = pct < 0.0
		ap = pct.abs()
		scaled = ap * 10.0 + 0.5
		whole_i = match scaled.floor_to_i64_try() {
			Ok(v) => v
			Err(_) => 0
		}
		int_part = whole_i // 10
		frac_part = whole_i - int_part * 10
		sign = if neg and whole_i > 0 {
			"-"
		} else if whole_i > 0 {
			"+"
		} else {
			" "
		}
		"${sign}${int_part.to_str()}.${frac_part.to_str()}%"
	}
}
