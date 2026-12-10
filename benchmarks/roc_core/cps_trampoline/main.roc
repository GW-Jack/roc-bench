app [run!] { pf: platform "../../platform/main.roc" }

## Erased-callable tail-call state machine (250k+ deep indirect tail calls).
## Exercises Roc's tail_drive pass (deferred erased tail calls running in O(1) stack)
## and erased_callable dispatch over capturing closures stored in a runtime List.

Dispatch := [Table(List((Dispatch, U64, I64, U64 -> I64)))]

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

make_add_state : I64, U64 -> (Dispatch, U64, I64, U64 -> I64)
make_add_state = |bias, shift| {
	|disp, rem, acc, rng| {
		if rem == 0 {
			acc
		} else {
			nrng = lcg_next(rng)
			delta = ((nrng.shr_wrap(shift.to_u8_wrap()) % 97).to_i64_wrap()) - 48 + bias
			nacc = acc.plus_wrap(delta)
			next_idx = (nrng.shr_wrap(20)) % 4
			match disp {
				Table(fns) => match List.get(fns, next_idx) {
					Ok(f) => f(disp, rem - 1, nacc, nrng)
					Err(_) => nacc
				}
			}
		}
	}
}

make_mul_state : I64, I64 -> (Dispatch, U64, I64, U64 -> I64)
make_mul_state = |mult, add_const| {
	|disp, rem, acc, rng| {
		if rem == 0 {
			acc
		} else {
			nrng = lcg_next(rng)
			step = ((nrng.shr_wrap(28) % 19).to_i64_wrap()) - 9
			nacc = acc.times_wrap(mult).plus_wrap(step).plus_wrap(add_const)
			next_idx = (nrng.shr_wrap(20)) % 4
			match disp {
				Table(fns) => match List.get(fns, next_idx) {
					Ok(f) => f(disp, rem - 1, nacc, nrng)
					Err(_) => nacc
				}
			}
		}
	}
}

make_xor_state : I64, U64 -> (Dispatch, U64, I64, U64 -> I64)
make_xor_state = |mask, rot| {
	|disp, rem, acc, rng| {
		if rem == 0 {
			acc
		} else {
			nrng = lcg_next(rng)
			mix = ((nrng.shr_wrap(rot.to_u8_wrap()) % 1021).to_i64_wrap()).bitwise_xor(mask)
			nacc = acc.bitwise_xor(mix).plus_wrap(13)
			next_idx = (nrng.shr_wrap(20)) % 4
			match disp {
				Table(fns) => match List.get(fns, next_idx) {
					Ok(f) => f(disp, rem - 1, nacc, nrng)
					Err(_) => nacc
				}
			}
		}
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	steps = 1500000.U64 + extra * 50000

	s0 = make_add_state(7, 16)
	s1 = make_mul_state(3, -11)
	s2 = make_xor_state(0x5a5a, 24)
	s3 = make_add_state(-5, 32)
	disp = Dispatch.Table([s0, s1, s2, s3])

	seed = 0x0123456789abcdef.U64.plus_wrap(extra * 31337)
	result = s0(disp, steps, 42.I64, seed)
	"cps_trampoline=${steps.to_str()}:${result.to_str()}"
}
