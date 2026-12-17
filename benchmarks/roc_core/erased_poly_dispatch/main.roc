app [run!] { pf: platform "../../platform_alloc/main.roc" }

## Exercises three compiler subsystems:
##   1. Static-dispatch polymorphism via `where [a.step : ..., a.score : ...]` across 4 nominal types
##   2. Owned erased-closure pipelines capturing heap values (`List(I64 -> I64)`) & alias chains (`erased_owner`)
##   3. Fused string-append producer (`str_append` LIR pass)

Counter := { v : I64, bias : I64 }.{
	new : I64, I64 -> Counter
	new = |v, bias| { v, bias }

	step : Counter, U64 -> Counter
	step = |{ v, bias }, k| {
		nv = v.plus_wrap((k % 97).to_i64_wrap()).plus_wrap(bias)
		{ v: nv, bias: bias.bitwise_xor((k % 13).to_i64_wrap()) }
	}

	score : Counter -> I64
	score = |{ v, bias }| v.bitwise_xor(bias.times_wrap(3))
}

Decay := { energy : I64, floor_v : I64 }.{
	new : I64, I64 -> Decay
	new = |energy, floor_v| { energy, floor_v }

	step : Decay, U64 -> Decay
	step = |{ energy, floor_v }, k| {
		impulse = ((k.times_wrap(17) % 101).to_i64_wrap()) - 40
		decayed = energy - (energy // 8) + impulse
		clamped = if decayed < floor_v { floor_v } else { decayed }
		{ energy: clamped, floor_v }
	}

	score : Decay -> I64
	score = |{ energy, floor_v }| energy.plus_wrap(floor_v)
}

XorMix := { s0 : U64, s1 : U64 }.{
	new : U64, U64 -> XorMix
	new = |s0, s1| { s0, s1 }

	step : XorMix, U64 -> XorMix
	step = |{ s0, s1 }, k| {
		t = s0.bitwise_xor(s0.shl_wrap(13)).plus_wrap(k)
		ns0 = s1
		ns1 = s1.bitwise_xor(s1.shr_wrap(7)).bitwise_xor(t).plus_wrap(0x9e3779b97f4a7c15)
		{ s0: ns0, s1: ns1 }
	}

	score : XorMix -> I64
	score = |{ s0, s1 }| (s0.bitwise_xor(s1) % 1000000007).to_i64_wrap()
}

Rolling := { sum : I64, prev : I64, weight : I64 }.{
	new : I64, I64, I64 -> Rolling
	new = |sum, prev, weight| { sum, prev, weight }

	step : Rolling, U64 -> Rolling
	step = |{ sum, prev, weight }, k| {
		x = ((k % 53).to_i64_wrap()) * weight
		nsum = sum.plus_wrap(x).minus_wrap(prev // 2)
		{ sum: nsum, prev: x, weight }
	}

	score : Rolling -> I64
	score = |{ sum, prev, weight }| sum.plus_wrap(prev).plus_wrap(weight)
}

run_model : a, U64, U64 -> (a, I64) where [a.step : a, U64 -> a, a.score : a -> I64]
run_model = |init_state, n_steps, offset| {
	var $st = init_state
	var $acc = 0.I64
	var $i = 0.U64
	while $i < n_steps {
		$st = $st.step($i + offset)
		$acc = $acc.plus_wrap($st.score())
		$i = $i + 1
	}
	($st, $acc)
}

# Build heterogeneous erased closures capturing heap Lists so erased-callable ownership & reuse fire
make_stage : U64 -> (I64 -> I64)
make_stage = |kind| {
	k = kind % 4
	if k == 0 {
		tbl = [3.I64, 7, 11, 13, 17, 19, 23, 29]
		|x| {
			idx = (x.to_u64_wrap()) % 8
			w = List.get(tbl, idx) ?? 1
			x.plus_wrap(w).bitwise_xor(kind.to_i64_wrap())
		}
	} else if k == 1 {
		bias = (kind * 5 + 3).to_i64_wrap()
		|x| (x.times_wrap(3)).plus_wrap(bias)
	} else if k == 2 {
		tbl = [5.I64, -3, 9, -7, 13, -11, 17, -15]
		|x| {
			idx = ((x.to_u64_wrap()).shr_wrap(2)) % 8
			w = List.get(tbl, idx) ?? 0
			x.minus_wrap(w).plus_wrap(x // 16)
		}
	} else {
		mask = (kind.times_wrap(0x517cc1b7) % 1021).to_i64_wrap()
		|x| x.bitwise_xor(mask).plus_wrap(11)
	}
}

apply_erased_chain : List(I64 -> I64), I64 -> I64
apply_erased_chain = |stages, x0| {
	n = List.len(stages)
	var $x = x0
	var $i = 0.U64
	while $i < n {
		match List.get(stages, $i) {
			Ok(f0) => {
				f1 = f0
				$x = f1($x)
			}
			Err(_) => {}
		}
		$i = $i + 1
	}
	$x
}

# Non-inlined recursive Str producer consumed directly as RHS of Str.concat (triggers str_append)
fmt_node : U64, I64, U64 -> Str
fmt_node = |id, val, depth| {
	if depth == 0 {
		Str.concat(id.to_str(), Str.concat(":", (val % 1000).to_str()))
	} else {
		child = fmt_node(id + 1, val.plus_wrap(19), depth - 1)
		Str.concat(child, Str.concat("/", (id % 31).to_str()))
	}
}

append_node : Str, U64, I64 -> Str
append_node = |acc, id, val| {
	"${acc}${fmt_node(id, val, 2)};"
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	poly_steps = 400000.U64 + extra * 10000

	(_, s_ctr) = run_model(Counter.new(11, 5), poly_steps, extra)
	(_, s_dec) = run_model(Decay.new(100, -50), poly_steps, extra + 1)
	(_, s_xor) = run_model(XorMix.new(0x123456789abcdef1 + extra, 0xfedcba9876543217), poly_steps, extra + 2)
	(_, s_rol) = run_model(Rolling.new(0, 0, 7), poly_steps, extra + 3)

	# Build 16 erased closures and run 25,000 items through the pipeline
	var $stages = List.with_capacity(16)
	var $k = 0.U64
	while $k < 16 {
		$stages = List.append($stages, make_stage($k + extra))
		$k = $k + 1
	}

	erased_iters = 125000.U64 + extra * 2500
	var $erased_acc = (s_ctr.plus_wrap(s_dec)).bitwise_xor(s_xor.plus_wrap(s_rol))
	var $j = 0.U64
	while $j < erased_iters {
		$erased_acc = apply_erased_chain($stages, $erased_acc.plus_wrap($j.to_i64_wrap()))
		$j = $j + 1
	}

	# Build log via non-inlined Str producer fused into accumulator (str_append)
	log_iters = 30000.U64 + extra * 500
	var $log = Str.with_capacity(524288)
	var $m = 0.U64
	while $m < log_iters {
		$log = append_node($log, $m, $erased_acc.plus_wrap($m.to_i64_wrap()))
		$m = $m + 1
	}

	log_len = Str.count_utf8_bytes($log)
	poly_sum = s_ctr.plus_wrap(s_dec).plus_wrap(s_xor).plus_wrap(s_rol)
	"erased_poly_dispatch=${poly_sum.to_str()}:${$erased_acc.to_str()}:${log_len.to_str()}"
}
