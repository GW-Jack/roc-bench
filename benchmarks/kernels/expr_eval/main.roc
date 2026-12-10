app [run!] { pf: platform "../../platform/main.roc" }

Expr := [
	Num(I64),
	Var(U64),
	Add(Expr, Expr),
	Sub(Expr, Expr),
	Mul(Expr, Expr),
	IfPos(Expr, Expr, Expr),
]

next_rng : U64 -> U64
next_rng = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

gen_expr : U64, U64 -> { expr : Expr, state : U64 }
gen_expr = |depth, s0| {
	s1 = next_rng(s0)
	r = (s1.shr_wrap(24)) % 100
	if depth == 0 or r < 30 {
		s2 = next_rng(s1)
		if (s2.shr_wrap(24)) % 3 == 0 {
			{ expr: Expr.Var((s2.shr_wrap(16)) % 4), state: s2 }
		} else {
			v = (((s2.shr_wrap(16)) % 11).to_i64_wrap()) - 3
			{ expr: Expr.Num(v), state: s2 }
		}
	} else {
		kind = r % 4
		if kind == 0 {
			a = gen_expr(depth - 1, s1)
			b = gen_expr(depth - 1, a.state)
			{ expr: Expr.Add(a.expr, b.expr), state: b.state }
		} else if kind == 1 {
			a = gen_expr(depth - 1, s1)
			b = gen_expr(depth - 1, a.state)
			{ expr: Expr.Sub(a.expr, b.expr), state: b.state }
		} else if kind == 2 {
			a = gen_expr(depth - 1, s1)
			b = gen_expr(depth - 1, a.state)
			{ expr: Expr.Mul(a.expr, b.expr), state: b.state }
		} else {
			c = gen_expr(depth - 1, s1)
			t = gen_expr(depth - 1, c.state)
			f = gen_expr(depth - 1, t.state)
			{ expr: Expr.IfPos(c.expr, t.expr, f.expr), state: f.state }
		}
	}
}

simplify : Expr -> Expr
simplify = |e|
	match e {
		Expr.Num(n) => Expr.Num(n)
		Expr.Var(v) => Expr.Var(v)
		Expr.Add(l, r) => {
			sl = simplify(l)
			sr = simplify(r)
			match sl {
				Expr.Num(a) =>
					if a == 0 {
						sr
					} else {
						match sr {
							Expr.Num(b) => Expr.Num(a.plus_wrap(b))
							_ => Expr.Add(sl, sr)
						}
					}
				_ =>
					match sr {
						Expr.Num(0) => sl
						_ => Expr.Add(sl, sr)
					}
			}
		}
		Expr.Sub(l, r) => {
			sl = simplify(l)
			sr = simplify(r)
			match sr {
				Expr.Num(b) =>
					if b == 0 {
						sl
					} else {
						match sl {
							Expr.Num(a) => Expr.Num(a.minus_wrap(b))
							_ => Expr.Sub(sl, sr)
						}
					}
				_ => Expr.Sub(sl, sr)
			}
		}
		Expr.Mul(l, r) => {
			sl = simplify(l)
			sr = simplify(r)
			match sl {
				Expr.Num(0) => Expr.Num(0)
				Expr.Num(1) => sr
				Expr.Num(a) =>
					match sr {
						Expr.Num(b) => Expr.Num(a.times_wrap(b))
						_ => Expr.Mul(sl, sr)
					}
				_ =>
					match sr {
						Expr.Num(0) => Expr.Num(0)
						Expr.Num(1) => sl
						_ => Expr.Mul(sl, sr)
					}
			}
		}
		Expr.IfPos(c, t, f) => {
			sc = simplify(c)
			match sc {
				Expr.Num(n) => if n > 0 { simplify(t) } else { simplify(f) }
				_ => Expr.IfPos(sc, simplify(t), simplify(f))
			}
		}
	}

count_nodes : Expr -> U64
count_nodes = |e|
	match e {
		Expr.Num(_) => 1
		Expr.Var(_) => 1
		Expr.Add(l, r) => 1 + count_nodes(l) + count_nodes(r)
		Expr.Sub(l, r) => 1 + count_nodes(l) + count_nodes(r)
		Expr.Mul(l, r) => 1 + count_nodes(l) + count_nodes(r)
		Expr.IfPos(c, t, f) => 1 + count_nodes(c) + count_nodes(t) + count_nodes(f)
	}

eval_expr : Expr, I64, I64, I64, I64 -> I64
eval_expr = |e, v0, v1, v2, v3|
	match e {
		Expr.Num(n) => n
		Expr.Var(idx) => if idx == 0 { v0 } else if idx == 1 { v1 } else if idx == 2 { v2 } else { v3 }
		Expr.Add(l, r) => eval_expr(l, v0, v1, v2, v3).plus_wrap(eval_expr(r, v0, v1, v2, v3))
		Expr.Sub(l, r) => eval_expr(l, v0, v1, v2, v3).minus_wrap(eval_expr(r, v0, v1, v2, v3))
		Expr.Mul(l, r) => eval_expr(l, v0, v1, v2, v3).times_wrap(eval_expr(r, v0, v1, v2, v3))
		Expr.IfPos(c, t, f) =>
			if eval_expr(c, v0, v1, v2, v3) > 0 {
				eval_expr(t, v0, v1, v2, v3)
			} else {
				eval_expr(f, v0, v1, v2, v3)
			}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	trees = 18000.U64 + extra * 500

	var $state = 0xfeedfacecafebeef.U64.plus_wrap(extra * 7919)
	var $nodes_after = 0.U64
	var $matched = 0.U64
	var $chk = 0.U64

	var $i = 0.U64
	while $i < trees {
		g = gen_expr(6, $state)
		$state = g.state
		v0 = (($i % 7).to_i64_wrap()) - 3
		v1 = ((($i * 3 + 1) % 9).to_i64_wrap()) - 4
		v2 = ((($i * 5 + 2) % 11).to_i64_wrap()) - 5
		v3 = ((($i * 7 + 3) % 13).to_i64_wrap()) - 6

		r_orig = eval_expr(g.expr, v0, v1, v2, v3)
		simp = simplify(g.expr)
		r_simp = eval_expr(simp, v0, v1, v2, v3)
		if r_orig == r_simp {
			$matched = $matched + 1
		}
		$nodes_after = $nodes_after + count_nodes(simp)
		$chk = $chk.times_wrap(131).plus_wrap(r_simp.to_u64_wrap())
		$i = $i + 1
	}

	"expr_eval=${trees.to_str()}:${$nodes_after.to_str()}:${$matched.to_str()}:${$chk.to_str()}"
}
