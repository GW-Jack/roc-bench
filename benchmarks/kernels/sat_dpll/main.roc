app [run!] { pf: platform "../../platform/main.roc" }

get_i64 : List(I64), U64 -> I64
get_i64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_i64 : List(I64), U64, I64 -> List(I64)
set_i64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

lit_val : List(I64), I64 -> I64
lit_val = |assign, lit|
	if lit > 0 {
		get_i64(assign, lit.to_u64_wrap())
	} else {
		0 - get_i64(assign, (0 - lit).to_u64_wrap())
	}

dpll : List(I64), U64, U64, List(I64) -> { sat : Bool, assign : List(I64) }
dpll = |clauses, nvars, nclauses, assign_in| {
	var $assign = assign_in
	var $conflict = False
	var $progress = True

	# Unit propagation fixed point
	while $progress and !$conflict {
		$progress = False
		var $ci = 0.U64
		while $ci < nclauses and !$conflict {
			base = $ci * 3
			l0 = get_i64(clauses, base)
			l1 = get_i64(clauses, base + 1)
			l2 = get_i64(clauses, base + 2)
			v0 = lit_val($assign, l0)
			v1 = lit_val($assign, l1)
			v2 = lit_val($assign, l2)
			if v0 != 1 and v1 != 1 and v2 != 1 {
				var $undef_cnt = 0.U64
				var $unit_lit = 0.I64
				if v0 == 0 {
					$undef_cnt = $undef_cnt + 1
					$unit_lit = l0
				}
				if v1 == 0 {
					$undef_cnt = $undef_cnt + 1
					$unit_lit = l1
				}
				if v2 == 0 {
					$undef_cnt = $undef_cnt + 1
					$unit_lit = l2
				}
				if $undef_cnt == 0 {
					$conflict = True
				} else if $undef_cnt == 1 {
					if $unit_lit > 0 {
						$assign = set_i64($assign, $unit_lit.to_u64_wrap(), 1)
					} else {
						$assign = set_i64($assign, (0 - $unit_lit).to_u64_wrap(), -1)
					}
					$progress = True
				}
			}
			$ci = $ci + 1
		}
	}

	if $conflict {
		{ sat: False, assign: $assign }
	} else {
		# Find first unassigned variable
		var $pick = 0.U64
		var $v = 1.U64
		while $v <= nvars {
			if get_i64($assign, $v) == 0 {
				$pick = $v
				break
			}
			$v = $v + 1
		}
		if $pick == 0 {
			{ sat: True, assign: $assign }
		} else {
			r_true = dpll(clauses, nvars, nclauses, set_i64($assign, $pick, 1))
			if r_true.sat {
				r_true
			} else {
				dpll(clauses, nvars, nclauses, set_i64($assign, $pick, -1))
			}
		}
	}
}

verify_sat : List(I64), U64, List(I64) -> Bool
verify_sat = |clauses, nclauses, assign| {
	var $ok = True
	var $ci = 0.U64
	while $ci < nclauses and $ok {
		base = $ci * 3
		v0 = lit_val(assign, get_i64(clauses, base))
		v1 = lit_val(assign, get_i64(clauses, base + 1))
		v2 = lit_val(assign, get_i64(clauses, base + 2))
		if v0 != 1 and v1 != 1 and v2 != 1 {
			$ok = False
		}
		$ci = $ci + 1
	}
	$ok
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	instances = 60.U64 + extra * 3
	nvars = 42.U64
	nclauses = 178.U64

	var $state = 0x5555aaaa3333cccc.U64.plus_wrap(extra * 7919)
	var $sat_cnt = 0.U64
	var $verified = 0.U64
	var $chk = 0.U64

	var $inst = 0.U64
	while $inst < instances {
		var $clauses = List.with_capacity(nclauses * 3)
		var $ci = 0.U64
		while $ci < nclauses {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			v0 = (($state.shr_wrap(24)) % nvars) + 1
			s0 = if ($state.shr_wrap(16)).bitwise_and(1) == 0 { 1.I64 } else { -1.I64 }

			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			v1 = (($state.shr_wrap(24)) % nvars) + 1
			s1 = if ($state.shr_wrap(16)).bitwise_and(1) == 0 { 1.I64 } else { -1.I64 }

			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			v2 = (($state.shr_wrap(24)) % nvars) + 1
			s2 = if ($state.shr_wrap(16)).bitwise_and(1) == 0 { 1.I64 } else { -1.I64 }

			$clauses = List.append($clauses, v0.to_i64_wrap() * s0)
			$clauses = List.append($clauses, v1.to_i64_wrap() * s1)
			$clauses = List.append($clauses, v2.to_i64_wrap() * s2)
			$ci = $ci + 1
		}

		res = dpll($clauses, nvars, nclauses, List.repeat(0.I64, nvars + 1))
		if res.sat {
			$sat_cnt = $sat_cnt + 1
			if verify_sat($clauses, nclauses, res.assign) {
				$verified = $verified + 1
			}
			$chk = $chk.times_wrap(131).plus_wrap(1)
		} else {
			$chk = $chk.times_wrap(131).plus_wrap(2)
		}
		$inst = $inst + 1
	}

	"sat_dpll=${instances.to_str()}:${$sat_cnt.to_str()}:${$verified.to_str()}:${$chk.to_str()}"
}
