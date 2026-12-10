app [run!] { pf: platform "../../platform/main.roc" }

SExpr := [
	Num(I64),
	Add(SExpr, SExpr),
	Sub(SExpr, SExpr),
	Mul(SExpr, SExpr),
	Min(SExpr, SExpr),
	Max(SExpr, SExpr),
	Neg(SExpr),
	Abs(SExpr),
]

ParseErr : [UnexpectedEof, ExpectedLParen, ExpectedRParen, BadOp, BadNum]

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

skip_ws : List(U8) -> List(U8)
skip_ws = |bs| {
	n = List.len(bs)
	var $i = 0.U64
	while $i < n and get_u8(bs, $i) == 32 {
		$i = $i + 1
	}
	if $i == 0 {
		bs
	} else {
		List.sublist(bs, { start: $i, len: n - $i })
	}
}

parse_num : List(U8) -> Try({ val : I64, rest : List(U8) }, ParseErr)
parse_num = |bs| {
	n = List.len(bs)
	if n == 0 {
		Err(UnexpectedEof)
	} else {
		var $i = 0.U64
		var $neg = False
		if get_u8(bs, 0) == 45 {
			$neg = True
			$i = 1
		}
		start_digits = $i
		var $acc = 0.I64
		while $i < n {
			c = get_u8(bs, $i)
			if c >= 48 and c <= 57 {
				$acc = $acc * 10 + (c.to_u64() - 48).to_i64_wrap()
				$i = $i + 1
			} else {
				break
			}
		}
		if $i == start_digits {
			Err(BadNum)
		} else {
			v = if $neg { 0 - $acc } else { $acc }
			Ok({ val: v, rest: List.sublist(bs, { start: $i, len: n - $i }) })
		}
	}
}

expect_rparen : List(U8) -> Try(List(U8), ParseErr)
expect_rparen = |bs0| {
	bs = skip_ws(bs0)
	n = List.len(bs)
	if n == 0 {
		Err(UnexpectedEof)
	} else if get_u8(bs, 0) == 41 {
		Ok(List.sublist(bs, { start: 1, len: n - 1 }))
	} else {
		Err(ExpectedRParen)
	}
}

parse_expr : List(U8) -> Try({ expr : SExpr, rest : List(U8) }, ParseErr)
parse_expr = |bs0| {
	bs = skip_ws(bs0)
	n = List.len(bs)
	if n == 0 {
		Err(UnexpectedEof)
	} else if get_u8(bs, 0) == 40 {
		after_lp = skip_ws(List.sublist(bs, { start: 1, len: n - 1 }))
		an = List.len(after_lp)
		if an == 0 {
			Err(UnexpectedEof)
		} else {
			op = get_u8(after_lp, 0)
			tail = List.sublist(after_lp, { start: 1, len: an - 1 })
			if op == 126 {
				# '~' unary neg
				a = parse_expr(tail)?
				r = expect_rparen(a.rest)?
				Ok({ expr: SExpr.Neg(a.expr), rest: r })
			} else if op == 97 {
				# 'a' unary abs
				a = parse_expr(tail)?
				r = expect_rparen(a.rest)?
				Ok({ expr: SExpr.Abs(a.expr), rest: r })
			} else if op == 43 or op == 45 or op == 42 or op == 109 or op == 77 {
				a = parse_expr(tail)?
				b = parse_expr(a.rest)?
				r = expect_rparen(b.rest)?
				node = if op == 43 {
					SExpr.Add(a.expr, b.expr)
				} else if op == 45 {
					SExpr.Sub(a.expr, b.expr)
				} else if op == 42 {
					SExpr.Mul(a.expr, b.expr)
				} else if op == 109 {
					SExpr.Min(a.expr, b.expr)
				} else {
					SExpr.Max(a.expr, b.expr)
				}
				Ok({ expr: node, rest: r })
			} else {
				Err(BadOp)
			}
		}
	} else {
		num = parse_num(bs)?
		Ok({ expr: SExpr.Num(num.val), rest: num.rest })
	}
}

eval_sexpr : SExpr -> I64
eval_sexpr = |e|
	match e {
		SExpr.Num(v) => v
		SExpr.Add(a, b) => eval_sexpr(a).plus_wrap(eval_sexpr(b))
		SExpr.Sub(a, b) => eval_sexpr(a).minus_wrap(eval_sexpr(b))
		SExpr.Mul(a, b) => eval_sexpr(a).times_wrap(eval_sexpr(b))
		SExpr.Min(a, b) => {
			va = eval_sexpr(a)
			vb = eval_sexpr(b)
			if va < vb { va } else { vb }
		}
		SExpr.Max(a, b) => {
			va = eval_sexpr(a)
			vb = eval_sexpr(b)
			if va > vb { va } else { vb }
		}
		SExpr.Neg(a) => 0.I64.minus_wrap(eval_sexpr(a))
		SExpr.Abs(a) => {
			va = eval_sexpr(a)
			if va < 0 { 0.I64.minus_wrap(va) } else { va }
		}
	}

gen_sexpr_str : U64, U64 -> { s : Str, state : U64 }
gen_sexpr_str = |depth, s0| {
	s1 = s0.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
	r = (s1.shr_wrap(24)) % 100
	if depth == 0 or r < 30 {
		v = (((s1.shr_wrap(16)) % 41).to_i64_wrap()) - 20
		{ s: v.to_str(), state: s1 }
	} else {
		k = r % 7
		if k == 0 {
			a = gen_sexpr_str(depth - 1, s1)
			{ s: Str.concat("(~ ", Str.concat(a.s, ")")), state: a.state }
		} else if k == 1 {
			a = gen_sexpr_str(depth - 1, s1)
			{ s: Str.concat("(a ", Str.concat(a.s, ")")), state: a.state }
		} else {
			op = if k == 2 { "(+ " } else if k == 3 { "(- " } else if k == 4 { "(* " } else if k == 5 { "(m " } else { "(M " }
			a = gen_sexpr_str(depth - 1, s1)
			b = gen_sexpr_str(depth - 1, a.state)
			{ s: Str.concat(op, Str.concat(a.s, Str.concat(" ", Str.concat(b.s, ")")))), state: b.state }
		}
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 36000.U64 + extra * 1000

	var $state = 0xabcdef1234567891.U64.plus_wrap(extra * 7919)
	var $ok_cnt = 0.U64
	var $chk = 0.U64

	var $i = 0.U64
	while $i < n {
		g = gen_sexpr_str(5, $state)
		$state = g.state
		match parse_expr(Str.to_utf8(g.s)) {
			Ok(parsed) => {
				$ok_cnt = $ok_cnt + 1
				v = eval_sexpr(parsed.expr)
				$chk = $chk.times_wrap(131).plus_wrap(v.to_u64_wrap())
			}
			Err(_) => {}
		}
		$i = $i + 1
	}

	"sexpr_parser=${n.to_str()}:${$ok_cnt.to_str()}:${$chk.to_str()}"
}
