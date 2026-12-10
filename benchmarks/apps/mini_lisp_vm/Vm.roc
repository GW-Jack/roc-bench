import Compiler

Vm :: [].{
	Frame : { ret_ip : U64, base : U64 }

	execute : Compiler.Bytecode -> (I64, U64)
	execute = |bc| {
		code = bc.code
		fns = bc.fns
		var $stack = List.repeat(0.I64, 4096)
		var $sp = bc.main_locals
		var $base = 0.U64
		var $ip = bc.main_entry
		var $frames = List.with_capacity(256)
		var $steps = 0.U64
		var $done = Bool.False

		while !$done {
			ins = List.get(code, $ip) ?? { op: 15, arg0: 0, arg1: 0 }
			$ip = $ip + 1
			$steps = $steps + 1
			op = ins.op

			if op == 0 {
				# Push
				$stack = List.set($stack, $sp, ins.arg0) ?? $stack
				$sp = $sp + 1
			} else if op == 1 {
				# Load local
				slot = $base + ins.arg0.to_u64_wrap()
				v = List.get($stack, slot) ?? 0
				$stack = List.set($stack, $sp, v) ?? $stack
				$sp = $sp + 1
			} else if op == 2 {
				# Store local (leaves value on stack)
				slot = $base + ins.arg0.to_u64_wrap()
				v = List.get($stack, $sp - 1) ?? 0
				$stack = List.set($stack, slot, v) ?? $stack
			} else if op >= 3 and op <= 11 {
				# Binary arithmetic / comparison
				rhs = List.get($stack, $sp - 1) ?? 0
				lhs = List.get($stack, $sp - 2) ?? 0
				res = if op == 3 {
					lhs.plus_wrap(rhs)
				} else if op == 4 {
					lhs.minus_wrap(rhs)
				} else if op == 5 {
					lhs.times_wrap(rhs)
				} else if op == 6 {
					if rhs == 0 { 0 } else { lhs // rhs }
				} else if op == 7 {
					if rhs == 0 { 0 } else { lhs % rhs }
				} else if op == 8 {
					if lhs < rhs { 1 } else { 0 }
				} else if op == 9 {
					if lhs <= rhs { 1 } else { 0 }
				} else if op == 10 {
					if lhs == rhs { 1 } else { 0 }
				} else {
					if lhs != rhs { 1 } else { 0 }
				}
				$sp = $sp - 1
				$stack = List.set($stack, $sp - 1, res) ?? $stack
			} else if op == 12 {
				# Jump
				$ip = ins.arg0.to_u64_wrap()
			} else if op == 13 {
				# JumpIfZero
				$sp = $sp - 1
				cond = List.get($stack, $sp) ?? 0
				if cond == 0 {
					$ip = ins.arg0.to_u64_wrap()
				}
			} else if op == 14 {
				# Call(fn_id, argc)
				fn_id = ins.arg0.to_u64_wrap()
				argc = ins.arg1
				fn_info = List.get(fns, fn_id) ?? { entry_ip: 0, n_params: 0, n_locals: 0 }
				$frames = List.append($frames, { ret_ip: $ip, base: $base })
				new_base = $sp - argc
				$base = new_base
				$sp = new_base + fn_info.n_locals
				$ip = fn_info.entry_ip
			} else if op == 15 {
				# Ret
				ret_val = List.get($stack, $sp - 1) ?? 0
				flen = List.len($frames)
				if flen == 0 {
					$stack = List.set($stack, 0, ret_val) ?? $stack
					$done = Bool.True
				} else {
					fr = List.get($frames, flen - 1) ?? { ret_ip: 0, base: 0 }
					$frames = List.drop_last($frames, 1)
					ret_slot = $base
					$stack = List.set($stack, ret_slot, ret_val) ?? $stack
					$sp = ret_slot + 1
					$base = fr.base
					$ip = fr.ret_ip
				}
			} else {
				# Pop
				$sp = $sp - 1
			}
		}

		(List.get($stack, 0) ?? 0, $steps)
	}
}
