import Parser

Compiler :: [].{
	# Flat integer-encoded bytecode opcodes for compact fast VM dispatch
	# 0=Push(v), 1=Load(slot), 2=Store(slot), 3=Add, 4=Sub, 5=Mul, 6=Div, 7=Mod,
	# 8=Lt, 9=Le, 10=Eq, 11=Ne, 12=Jump(ip), 13=JumpIfZero(ip), 14=Call(fn_id, argc), 15=Ret, 16=Pop
	Instr : { op : U8, arg0 : I64, arg1 : U64 }

	CompiledFn : {
		entry_ip : U64,
		n_params : U64,
		n_locals : U64,
	}

	Bytecode : {
		code : List(Instr),
		fns : List(CompiledFn),
		main_entry : U64,
		main_locals : U64,
	}

	Env : {
		locals : Dict(Str, U64),
		next_slot : U64,
		fn_ids : Dict(Str, U64),
	}

	ensure_local : Env, Str -> (Env, U64)
	ensure_local = |env, name| {
		match Dict.get(env.locals, name) {
			Ok(slot) => (env, slot)
			Err(_) => {
				slot = env.next_slot
				(
					{
						locals: Dict.insert(env.locals, name, slot),
						next_slot: slot + 1,
						fn_ids: env.fn_ids,
					},
					slot,
				)
			}
		}
	}

	op_code : Parser.Op -> U8
	op_code = |op| match op {
		Add => 3
		Sub => 4
		Mul => 5
		Div => 6
		Mod => 7
		Lt => 8
		Le => 9
		Eq => 10
		Ne => 11
	}

	compile_expr : List(Instr), Env, Parser.Expr -> (List(Instr), Env)
	compile_expr = |code0, env0, expr| {
		match expr {
			Lit(v) => (List.append(code0, { op: 0, arg0: v, arg1: 0 }), env0)
			Var(name) => {
				(env1, slot) = ensure_local(env0, name)
				(List.append(code0, { op: 1, arg0: slot.to_i64_wrap(), arg1: 0 }), env1)
			}
			Bin(op, lhs, rhs) => {
				(c1, e1) = compile_expr(code0, env0, lhs)
				(c2, e2) = compile_expr(c1, e1, rhs)
				(List.append(c2, { op: op_code(op), arg0: 0, arg1: 0 }), e2)
			}
			Set(name, val) => {
				(c1, e1) = compile_expr(code0, env0, val)
				(e2, slot) = ensure_local(e1, name)
				(List.append(c1, { op: 2, arg0: slot.to_i64_wrap(), arg1: 0 }), e2)
			}
			If(cond, th, el) => {
				(c1, e1) = compile_expr(code0, env0, cond)
				jz_idx = List.len(c1)
				c2 = List.append(c1, { op: 13, arg0: 0, arg1: 0 })
				(c3, e2) = compile_expr(c2, e1, th)
				jmp_idx = List.len(c3)
				c4 = List.append(c3, { op: 12, arg0: 0, arg1: 0 })
				else_ip = List.len(c4)
				(c5, e3) = compile_expr(c4, e2, el)
				end_ip = List.len(c5)
				c6 = List.set(c5, jz_idx, { op: 13, arg0: else_ip.to_i64_wrap(), arg1: 0 }) ?? c5
				c7 = List.set(c6, jmp_idx, { op: 12, arg0: end_ip.to_i64_wrap(), arg1: 0 }) ?? c6
				(c7, e3)
			}
			While(cond, body) => {
				loop_ip = List.len(code0)
				(c1, e1) = compile_expr(code0, env0, cond)
				jz_idx = List.len(c1)
				c2 = List.append(c1, { op: 13, arg0: 0, arg1: 0 })
				(c3, e2) = compile_expr(c2, e1, body)
				c4 = List.append(c3, { op: 16, arg0: 0, arg1: 0 })
				c5 = List.append(c4, { op: 12, arg0: loop_ip.to_i64_wrap(), arg1: 0 })
				after_ip = List.len(c5)
				c6 = List.set(c5, jz_idx, { op: 13, arg0: after_ip.to_i64_wrap(), arg1: 0 }) ?? c5
				# While evaluates to 0
				(List.append(c6, { op: 0, arg0: 0, arg1: 0 }), e2)
			}
			Begin(items) => {
				n = List.len(items)
				if n == 0 {
					(List.append(code0, { op: 0, arg0: 0, arg1: 0 }), env0)
				} else {
					var $c = code0
					var $e = env0
					var $i = 0.U64
					while $i < n {
						item = List.get(items, $i) ?? Parser.Expr.Lit(0)
						(c_next, e_next) = compile_expr($c, $e, item)
						$c = if $i + 1 < n {
							List.append(c_next, { op: 16, arg0: 0, arg1: 0 })
						} else {
							c_next
						}
						$e = e_next
						$i = $i + 1
					}
					($c, $e)
				}
			}
			Call(name, args) => {
				var $c = code0
				var $e = env0
				argc = List.len(args)
				var $i = 0.U64
				while $i < argc {
					arg = List.get(args, $i) ?? Parser.Expr.Lit(0)
					(c_next, e_next) = compile_expr($c, $e, arg)
					$c = c_next
					$e = e_next
					$i = $i + 1
				}
				fn_id = Dict.get($e.fn_ids, name) ?? 0
				(List.append($c, { op: 14, arg0: fn_id.to_i64_wrap(), arg1: argc }), $e)
			}
		}
	}

	compile_program : Parser.Program -> Bytecode
	compile_program = |prog| {
		n_fns = List.len(prog.fns)
		var $fn_ids = Dict.with_capacity(n_fns * 2 + 4)
		var $f = 0.U64
		while $f < n_fns {
			match List.get(prog.fns, $f) {
				Ok(fd) => { $fn_ids = Dict.insert($fn_ids, fd.name, $f) }
				Err(_) => {}
			}
			$f = $f + 1
		}

		var $code = List.with_capacity(256)
		var $compiled_fns = List.with_capacity(n_fns)
		var $fi = 0.U64
		while $fi < n_fns {
			match List.get(prog.fns, $fi) {
				Ok(fd) => {
					entry_ip = List.len($code)
					var $locals = Dict.with_capacity(16)
					n_params = List.len(fd.params)
					var $pi = 0.U64
					while $pi < n_params {
						pn = List.get(fd.params, $pi) ?? ""
						$locals = Dict.insert($locals, pn, $pi)
						$pi = $pi + 1
					}
					env0 : Env
					env0 = { locals: $locals, next_slot: n_params, fn_ids: $fn_ids }
					(c1, env1) = compile_expr($code, env0, fd.body)
					$code = List.append(c1, { op: 15, arg0: 0, arg1: 0 })
					$compiled_fns = List.append($compiled_fns, {
						entry_ip,
						n_params,
						n_locals: env1.next_slot,
					})
				}
				Err(_) => {}
			}
			$fi = $fi + 1
		}

		main_entry = List.len($code)
		main_env0 : Env
		main_env0 = { locals: Dict.with_capacity(16), next_slot: 0, fn_ids: $fn_ids }
		(c_main, main_env1) = compile_expr($code, main_env0, prog.main_expr)
		final_code = List.append(c_main, { op: 15, arg0: 0, arg1: 0 })

		{
			code: final_code,
			fns: $compiled_fns,
			main_entry,
			main_locals: main_env1.next_slot,
		}
	}
}
