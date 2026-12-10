app [run!] { pf: platform "../../platform/main.roc" }

## Wide-record functional updates (`{ ..state, ... }` on a 16-field record) +
## saturating & checked overflow arithmetic (I32.plus_saturated, minus_saturated,
## times_saturated, I64.plus_try, times_try).

RigState : {
	tick : U64,
	rng : U64,
	ch0 : I32,
	ch1 : I32,
	ch2 : I32,
	ch3 : I32,
	gain0 : I32,
	gain1 : I32,
	bias : I32,
	peak : I32,
	clip_hi : U64,
	clip_lo : U64,
	ovf_count : U64,
	energy : I64,
	mode : U64,
	checksum : U64,
}

step_rig : RigState -> RigState
step_rig = |st| {
	s1 = st.rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
	raw0 = (((s1.shr_wrap(16)) % 100001).to_i32_wrap()) - 50000
	raw1 = (((s1.shr_wrap(28)) % 100001).to_i32_wrap()) - 50000
	sel = (s1.shr_wrap(48)) % 4

	# Saturating I32 DSP mixing
	scaled0 = raw0.times_saturated(st.gain0)
	scaled1 = raw1.times_saturated(st.gain1)
	mixed = scaled0.plus_saturated(scaled1).minus_saturated(st.bias)

	n_clip_hi = if mixed == 2147483647.I32 { st.clip_hi + 1 } else { st.clip_hi }
	n_clip_lo = if mixed == -2147483648.I32 { st.clip_lo + 1 } else { st.clip_lo }
	n_peak = if mixed > st.peak { mixed } else { st.peak }

	# Checked I64 accumulation (plus_try / times_try -> exercises overflow_fusion)
	m64 = mixed.to_i64()
	(n_energy, n_ovf) = match m64.times_try(1000000000.I64) {
		Ok(prod) => match st.energy.plus_try(prod) {
			Ok(e2) => (e2, st.ovf_count)
			Err(_) => (st.energy // 2, st.ovf_count + 1)
		}
		Err(_) => (st.energy // 2, st.ovf_count + 1)
	}

	# Wide record updates (`{ ..st, ... }`) updating subsets of the 16 fields per branch
	base = {
		..st,
		tick: st.tick + 1,
		rng: s1,
		peak: n_peak,
		clip_hi: n_clip_hi,
		clip_lo: n_clip_lo,
		ovf_count: n_ovf,
		energy: n_energy,
		checksum: st.checksum.times_wrap(131).plus_wrap(mixed.to_u64_wrap()),
	}

	if sel == 0 {
		{ ..base, ch0: mixed, gain0: st.gain0.plus_saturated(17.I32), mode: 0 }
	} else if sel == 1 {
		{ ..base, ch1: mixed, gain1: st.gain1.minus_saturated(13.I32), mode: 1 }
	} else if sel == 2 {
		{ ..base, ch2: st.ch0.plus_saturated(mixed), bias: st.bias.plus_saturated(97.I32), mode: 2 }
	} else {
		{ ..base, ch3: st.ch1.minus_saturated(mixed), gain0: 12000.I32, gain1: -11000.I32, mode: 3 }
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	steps = 1200000.U64 + extra * 40000

	init_st : RigState
	init_st = {
		tick: 0,
		rng: 0x0fedcba987654321.U64.plus_wrap(extra * 65521),
		ch0: 0,
		ch1: 0,
		ch2: 0,
		ch3: 0,
		gain0: 45000,
		gain1: -42000,
		bias: 1000,
		peak: -2147483648,
		clip_hi: 0,
		clip_lo: 0,
		ovf_count: 0,
		energy: 0,
		mode: 0,
		checksum: 1469598103934665603,
	}
	var $st = init_st

	var $i = 0.U64
	while $i < steps {
		$st = step_rig($st)
		$i = $i + 1
	}

	"saturated_record_sim=${$st.tick.to_str()}:${$st.clip_hi.to_str()}:${$st.clip_lo.to_str()}:${$st.ovf_count.to_str()}:${$st.energy.to_str()}:${$st.checksum.to_str()}"
}
