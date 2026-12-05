import Math

Rng := { state : U64 }.{
	from_seed : U64 -> Rng
	from_seed = |seed| { state: seed }

	next_u64 : Rng -> (U64, Rng)
	next_u64 = |rng| {
		s = rng.state.plus_wrap(0x9e3779b97f4a7c15)
		z1 = s.bitwise_xor(s.shr_zf_wrap(30)).times_wrap(0xbf58476d1ce4e5b9)
		z2 = z1.bitwise_xor(z1.shr_zf_wrap(27)).times_wrap(0x94d049bb133111eb)
		out = z2.bitwise_xor(z2.shr_zf_wrap(31))
		(out, { state: s })
	}

	## Uniform float in (1e-12, 1.0)
	next_f64 : Rng -> (F64, Rng)
	next_f64 = |rng| {
		(u, r1) = next_u64(rng)
		mant = u.shr_zf_wrap(11).to_f64()
		val = (mant + 0.5) / 9007199254740992.0
		(val, r1)
	}

	next_index : Rng, U64 -> (U64, Rng)
	next_index = |rng, bound| {
		(u, r1) = next_u64(rng)
		if bound == 0 {
			(0, r1)
		} else {
			(u % bound, r1)
		}
	}

	## Standard normal N(0, 1) via Box-Muller transform.
	next_normal : Rng -> (F64, Rng)
	next_normal = |rng| {
		(u1, r1) = next_f64(rng)
		(u2, r2) = next_f64(r1)
		radius = (-2.0 * Math.ln(u1)).sqrt()
		angle = F64.tau * u2
		(radius * angle.cos(), r2)
	}

	## Exact Student-t with nu = 4 degrees of freedom: Z0 / sqrt((Z1^2 + Z2^2 + Z3^2 + Z4^2) / 4).
	next_student_t4 : Rng -> (F64, Rng)
	next_student_t4 = |rng| {
		(z0, r1) = next_normal(rng)
		(z1, r2) = next_normal(r1)
		(z2, r3) = next_normal(r2)
		(z3, r4) = next_normal(r3)
		(z4, r5) = next_normal(r4)
		chi2_over_4 = (z1 * z1 + z2 * z2 + z3 * z3 + z4 * z4) / 4.0
		denom = if chi2_over_4 > 1.0e-8 { chi2_over_4.sqrt() } else { 1.0e-4 }
		(z0 / denom, r5)
	}
}
