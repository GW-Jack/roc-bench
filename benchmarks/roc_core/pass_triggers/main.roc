app [run!] { pf: platform "../../platform/main.roc" }

## Regression-pinning benchmark exercising three structural LIR passes directly:
##   1. box_reuse    — straight-line Box.unbox -> produce -> Box.box -> ret
##   2. return_slot  — by-memory aggregate call immediately stored via ptr_store
##   3. str_append   — non-inlined Str producer fused into caller Str.concat(acc, call(...))

# 96-byte by-memory aggregate
LedgerState : {
	step : U64,
	a0 : I64,
	a1 : I64,
	a2 : I64,
	a3 : I64,
	a4 : I64,
	a5 : I64,
	a6 : I64,
	a7 : I64,
	b0 : U64,
	b1 : U64,
	rng : U64,
}

# Non-inlined recursive producer returning a 96-byte aggregate (triggers return_slot)
advance_state : LedgerState, U64 -> LedgerState
advance_state = |st, depth| {
	s1 = st.rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
	d0 = ((s1.shr_wrap(16) % 31).to_i64_wrap()) - 15
	d1 = ((s1.shr_wrap(24) % 29).to_i64_wrap()) - 14
	d2 = ((s1.shr_wrap(32) % 23).to_i64_wrap()) - 11
	d3 = ((s1.shr_wrap(40) % 19).to_i64_wrap()) - 9
	next = {
		step: st.step + 1,
		a0: st.a0.plus_wrap(d0).plus_wrap(st.a7 // 8),
		a1: st.a1.plus_wrap(d1).minus_wrap(st.a0 // 16),
		a2: st.a2.plus_wrap(d2).plus_wrap(st.a1 // 16),
		a3: st.a3.plus_wrap(d3).minus_wrap(st.a2 // 16),
		a4: st.a4.plus_wrap(d0 - d1),
		a5: st.a5.plus_wrap(d1 - d2),
		a6: st.a6.plus_wrap(d2 - d3),
		a7: st.a7.plus_wrap(d3 + d0),
		b0: st.b0.plus_wrap(s1.shr_wrap(48)),
		b1: st.b1.bitwise_xor(s1.shr_wrap(20)),
		rng: s1,
	}
	if depth == 0 {
		next
	} else {
		advance_state(next, depth - 1)
	}
}

# Straight-line Box wrapper kept out-of-line by recursive entry / multiple call sites
# Exact shape for box_reuse -> ptr_store -> return_slot
step_boxed : Box(LedgerState), U64 -> Box(LedgerState)
step_boxed = |boxed, depth| {
	st = Box.unbox(boxed)
	updated = advance_state(st, depth)
	Box.box(updated)
}

# Non-inlined recursive Str producer returning Str.concat(left, right) (triggers str_append)
format_trace : U64, I64, U64 -> Str
format_trace = |id, val, depth| {
	if depth == 0 {
		Str.concat(id.to_str(), Str.concat(":", val.to_str()))
	} else {
		left = format_trace(id + 1, val.plus_wrap(7), depth - 1)
		Str.concat(left, Str.concat("/", (id % 97).to_str()))
	}
}

append_trace : Str, U64, I64, U64 -> Str
append_trace = |acc, id, val, depth| {
	part = format_trace(id, val, depth)
	Str.concat(Str.concat(acc, part), ";")
}

run_box_loop : Box(LedgerState), U64, U64 -> (Box(LedgerState), U64)
run_box_loop = |init_box, iters, mode_depth| {
	var $b = init_box
	var $i = 0.U64
	while $i < iters {
		d = ($i % 3) + mode_depth
		$b = step_boxed($b, d)
		$i = $i + 1
	}
	($b, $i)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	box_iters = 780000.U64 + extra * 30000
	str_iters = 48000.U64 + extra * 1500

	init_state : LedgerState
	init_state = {
		step: 0,
		a0: 10,
		a1: -20,
		a2: 30,
		a3: -40,
		a4: 50,
		a5: -60,
		a6: 70,
		a7: -80,
		b0: 1,
		b1: 0x55aa,
		rng: 0x123456789abcdef1.U64.plus_wrap(extra * 4093),
	}

	# Call step_boxed from multiple places to discourage inlining while keeping box_reuse active
	b0 = step_boxed(Box.box(init_state), 1)
	b1 = step_boxed(b0, 0)
	(b_final, ran) = run_box_loop(b1, box_iters, 0)
	st_final = Box.unbox(b_final)

	# Accumulate formatted traces using Str.concat(acc, format_trace(...))
	var $buf = Str.with_capacity(65536)
	var $str_bytes = 0.U64
	var $str_hash = 1469598103934665603.U64
	var $j = 0.U64
	while $j < str_iters {
		$buf = append_trace($buf, $j, st_final.a0.plus_wrap($j.to_i64_wrap()), $j % 3)
		if Str.count_utf8_bytes($buf) >= 32768 {
			$str_bytes = $str_bytes + Str.count_utf8_bytes($buf)
			bytes = Str.to_utf8($buf)
			blen = List.len(bytes)
			var $k = 0.U64
			while $k < blen {
				byte = List.get(bytes, $k) ?? 0
				$str_hash = $str_hash.bitwise_xor(byte.to_u64()).times_wrap(1099511628211)
				$k = $k + 1
			}
			$buf = Str.with_capacity(65536)
		}
		$j = $j + 1
	}
	$str_bytes = $str_bytes + Str.count_utf8_bytes($buf)
	tail_bytes = Str.to_utf8($buf)
	tlen = List.len(tail_bytes)
	var $t = 0.U64
	while $t < tlen {
		byte = List.get(tail_bytes, $t) ?? 0
		$str_hash = $str_hash.bitwise_xor(byte.to_u64()).times_wrap(1099511628211)
		$t = $t + 1
	}

	st_chk = st_final.a0.to_u64_wrap()
		.plus_wrap(st_final.a3.to_u64_wrap().times_wrap(31))
		.plus_wrap(st_final.a7.to_u64_wrap().times_wrap(131))
		.bitwise_xor(st_final.b0)
		.bitwise_xor(st_final.b1)

	"pass_triggers=${ran.to_str()}:${st_final.step.to_str()}:${st_chk.to_str()}:${$str_bytes.to_str()}:${$str_hash.to_str()}"
}
