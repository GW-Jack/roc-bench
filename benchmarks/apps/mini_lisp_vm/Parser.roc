import Lexer

Parser :: [].{
	Op := [Add, Sub, Mul, Div, Mod, Lt, Le, Eq, Ne]

	Expr := [
		Lit(I64),
		Var(Str),
		Bin(Op, Expr, Expr),
		Set(Str, Expr),
		If(Expr, Expr, Expr),
		While(Expr, Expr),
		Begin(List(Expr)),
		Call(Str, List(Expr)),
	]

	FnDef : {
		name : Str,
		params : List(Str),
		body : Expr,
	}

	Program : {
		fns : List(FnDef),
		main_expr : Expr,
	}

	op_from_str : Str -> Try(Op, [NotOp])
	op_from_str = |s| {
		if s == "+" {
			Ok(Op.Add)
		} else if s == "-" {
			Ok(Op.Sub)
		} else if s == "*" {
			Ok(Op.Mul)
		} else if s == "/" {
			Ok(Op.Div)
		} else if s == "%" {
			Ok(Op.Mod)
		} else if s == "<" {
			Ok(Op.Lt)
		} else if s == "<=" {
			Ok(Op.Le)
		} else if s == "==" {
			Ok(Op.Eq)
		} else if s == "!=" {
			Ok(Op.Ne)
		} else {
			Err(NotOp)
		}
	}

	parse_expr : List(Lexer.Token), U64 -> (Expr, U64)
	parse_expr = |toks, pos| {
		match List.get(toks, pos) {
			Ok(Int(v)) => (Expr.Lit(v), pos + 1)
			Ok(Sym(name)) => (Expr.Var(name), pos + 1)
			Ok(LParen) => parse_list_expr(toks, pos + 1)
			_ => (Expr.Lit(0), pos + 1)
		}
	}

	parse_list_expr : List(Lexer.Token), U64 -> (Expr, U64)
	parse_list_expr = |toks, pos| {
		head = match List.get(toks, pos) {
			Ok(Sym(s)) => s
			_ => ""
		}
		p1 = pos + 1
		if head == "set" {
			vname = match List.get(toks, p1) {
				Ok(Sym(s)) => s
				_ => ""
			}
			(val, p2) = parse_expr(toks, p1 + 1)
			(Expr.Set(vname, val), p2 + 1)
		} else if head == "if" {
			(cond, p2) = parse_expr(toks, p1)
			(th, p3) = parse_expr(toks, p2)
			(el, p4) = parse_expr(toks, p3)
			(Expr.If(cond, th, el), p4 + 1)
		} else if head == "while" {
			(cond, p2) = parse_expr(toks, p1)
			(body, p3) = parse_expr(toks, p2)
			(Expr.While(cond, body), p3 + 1)
		} else if head == "begin" {
			var $items = List.with_capacity(8)
			var $cur = p1
			n = List.len(toks)
			var $done = Bool.False
			while !$done and $cur < n {
				match List.get(toks, $cur) {
					Ok(RParen) => {
						$cur = $cur + 1
						$done = Bool.True
					}
					_ => {
						(e, nxt) = parse_expr(toks, $cur)
						$items = List.append($items, e)
						$cur = nxt
					}
				}
			}
			(Expr.Begin($items), $cur)
		} else {
			match op_from_str(head) {
				Ok(op) => {
					(lhs, p2) = parse_expr(toks, p1)
					(rhs, p3) = parse_expr(toks, p2)
					(Expr.Bin(op, lhs, rhs), p3 + 1)
				}
				Err(_) => {
					var $args = List.with_capacity(4)
					var $cur = p1
					n = List.len(toks)
					var $done = Bool.False
					while !$done and $cur < n {
						match List.get(toks, $cur) {
							Ok(RParen) => {
								$cur = $cur + 1
								$done = Bool.True
							}
							_ => {
								(e, nxt) = parse_expr(toks, $cur)
								$args = List.append($args, e)
								$cur = nxt
							}
						}
					}
					(Expr.Call(head, $args), $cur)
				}
			}
		}
	}

	parse_program : List(Lexer.Token) -> Program
	parse_program = |toks| {
		n = List.len(toks)
		var $pos = 0.U64
		var $fns = List.with_capacity(8)
		var $main_expr = Expr.Lit(0)

		while $pos < n {
			is_fn = match List.get(toks, $pos) {
				Ok(LParen) => match List.get(toks, $pos + 1) {
					Ok(Sym(s)) => s == "fn"
					_ => Bool.False
				}
				_ => Bool.False
			}
			if is_fn {
				fname = match List.get(toks, $pos + 2) {
					Ok(Sym(s)) => s
					_ => ""
				}
				# Parse parameter list `(p0 p1 ...)`
				var $p = $pos + 4
				var $params = List.with_capacity(4)
				var $pdone = Bool.False
				while !$pdone and $p < n {
					match List.get(toks, $p) {
						Ok(RParen) => {
							$p = $p + 1
							$pdone = Bool.True
						}
						Ok(Sym(pn)) => {
							$params = List.append($params, pn)
							$p = $p + 1
						}
						_ => {
							$p = $p + 1
						}
					}
				}
				(body, after_body) = parse_expr(toks, $p)
				$fns = List.append($fns, { name: fname, params: $params, body })
				$pos = after_body + 1
			} else {
				(e, nxt) = parse_expr(toks, $pos)
				$main_expr = e
				$pos = nxt
			}
		}

		{ fns: $fns, main_expr: $main_expr }
	}
}
