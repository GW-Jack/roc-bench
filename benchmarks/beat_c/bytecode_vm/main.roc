app [run!] { pf: platform "../../platform/main.roc" }
get_i64 : List(I64), U64 -> I64
get_i64 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 0 }
set_i64 : List(I64), U64, I64 -> List(I64)
set_i64 = |xs, i, v| match List.set(xs, i, v) { Ok(n) => n, Err(_) => xs }
run_vm : List(I64), I64 -> I64
run_vm = |code, n_arg| {
	var $stack = List.repeat(0.I64, 64)
	var $locals = List.repeat(0.I64, 8)
	$locals = set_i64($locals, 0, n_arg)
	var $sp = 0.U64
	var $pc = 0.U64
	var $running = True
	while $running {
		op = get_i64(code, $pc)
		$pc = $pc + 1
		match op {
			0 => { $running = False }
			1 => {
				imm = get_i64(code, $pc)
				$pc = $pc + 1
				$stack = set_i64($stack, $sp, imm)
				$sp = $sp + 1
			}
			2 => {
				slot = get_i64(code, $pc).to_u64_wrap()
				$pc = $pc + 1
				$stack = set_i64($stack, $sp, get_i64($locals, slot))
				$sp = $sp + 1
			}
			3 => {
				slot = get_i64(code, $pc).to_u64_wrap()
				$pc = $pc + 1
				$sp = $sp - 1
				$locals = set_i64($locals, slot, get_i64($stack, $sp))
			}
			4 => {
				b = get_i64($stack, $sp - 1)
				a = get_i64($stack, $sp - 2)
				$sp = $sp - 1
				$stack = set_i64($stack, $sp - 1, a + b)
			}
			5 => {
				b = get_i64($stack, $sp - 1)
				a = get_i64($stack, $sp - 2)
				$sp = $sp - 1
				$stack = set_i64($stack, $sp - 1, a - b)
			}
			6 => {
				b = get_i64($stack, $sp - 1)
				a = get_i64($stack, $sp - 2)
				$sp = $sp - 1
				$stack = set_i64($stack, $sp - 1, a * b)
			}
			7 => {
				b = get_i64($stack, $sp - 1)
				a = get_i64($stack, $sp - 2)
				$sp = $sp - 1
				$stack = set_i64($stack, $sp - 1, a % b)
			}
			8 => {
				b = get_i64($stack, $sp - 1)
				a = get_i64($stack, $sp - 2)
				$sp = $sp - 1
				$stack = set_i64($stack, $sp - 1, if a < b { 1 } else { 0 })
			}
			9 => {
				b = get_i64($stack, $sp - 1)
				a = get_i64($stack, $sp - 2)
				$sp = $sp - 1
				$stack = set_i64($stack, $sp - 1, if a == b { 1 } else { 0 })
			}
			10 => { $pc = get_i64(code, $pc).to_u64_wrap() }
			11 => {
				target = get_i64(code, $pc).to_u64_wrap()
				$pc = $pc + 1
				$sp = $sp - 1
				if get_i64($stack, $sp) == 0 { $pc = target }
			}
			12 => {
				v = get_i64($stack, $sp - 1)
				$stack = set_i64($stack, $sp, v)
				$sp = $sp + 1
			}
			13 => { $sp = $sp - 1 }
			_ => { $running = False }
		}
	}
	if $sp > 0 { get_i64($stack, $sp - 1) } else { 0 }
}
run! : Str => Str
run! = |input| {
	prog = [
		1, 1, 3, 1,
		1, 0, 3, 2,
		2, 0, 2, 1, 8,
		11, 17,
		10, 44,
		2, 1, 12, 6,
		2, 1, 1, 3, 6, 4,
		1, 997, 7,
		2, 2, 4, 3, 2,
		2, 1, 1, 1, 4, 3, 1,
		10, 8,
		2, 2, 0,
	]
	n_iters = 2000000.I64 + Str.count_utf8_bytes(input).to_i64_wrap()
	res = run_vm(prog, n_iters)
	"vm=${res.to_str()}"
}
