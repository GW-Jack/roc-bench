app [run!] { pf: platform "../../platform/main.roc" }

import Lexer
import Parser
import Compiler
import Vm

## Full multi-module mini-Lisp scripting language (Lexer -> Parser -> Compiler -> Stack VM).
## Whole-program benchmark inspired by llvm-test-suite/MultiSource/Applications/lua.

prog_fib_gcd : U64 -> Str
prog_fib_gcd = |n| "(fn gcd (a b) (begin (while (!= b 0) (begin (set t (% a b)) (set a b) (set b t))) a)) (fn fib (k) (begin (set a 0) (set b 1) (set i 0) (while (< i k) (begin (set c (+ a b)) (set a b) (set b c) (set i (+ i 1)))) a)) (begin (set acc 0) (set i 1) (while (<= i ${n.to_str()}) (begin (set acc (+ acc (gcd (fib (+ 10 (% i 18))) (+ 37 (* i 13))))) (set i (+ i 1)))) acc)"

prog_primes : U64 -> Str
prog_primes = |limit| "(fn is_prime (n) (if (< n 2) 0 (begin (set d 2) (set ok 1) (while (<= (* d d) n) (begin (if (== (% n d) 0) (begin (set ok 0) (set d n)) (set d (+ d 1))))) ok))) (begin (set cnt 0) (set sum 0) (set k 2) (while (<= k ${limit.to_str()}) (begin (if (is_prime k) (begin (set cnt (+ cnt 1)) (set sum (+ sum k))) 0) (set k (+ k 1)))) (+ (* cnt 1000) (% sum 997)))"

prog_rec_trib : U64 -> Str
prog_rec_trib = |n| "(fn trib (k) (if (< k 2) k (if (== k 2) 1 (+ (+ (trib (- k 1)) (trib (- k 2))) (trib (- k 3)))))) (trib ${n.to_str()})"

prog_collatz : U64 -> Str
prog_collatz = |n| "(fn csteps (x) (begin (set s 0) (while (!= x 1) (begin (if (== (% x 2) 0) (set x (/ x 2)) (set x (+ (* x 3) 1))) (set s (+ s 1)))) s)) (begin (set tot 0) (set i 1) (while (<= i ${n.to_str()}) (begin (set tot (+ tot (csteps i))) (set i (+ i 1)))) tot)"

run_source : Str -> (I64, U64)
run_source = |src| {
	toks = Lexer.tokenize(src)
	prog = Parser.parse_program(toks)
	bc = Compiler.compile_program(prog)
	Vm.execute(bc)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	reps = 45.U64 + extra * 2

	var $res_acc = 0.I64
	var $steps_acc = 0.U64
	var $r = 0.U64
	while $r < reps {
		(r1, s1) = run_source(prog_fib_gcd(35 + ($r % 7)))
		(r2, s2) = run_source(prog_primes(180 + ($r % 11) * 5))
		(r3, s3) = run_source(prog_rec_trib(12 + ($r % 2)))
		(r4, s4) = run_source(prog_collatz(95 + ($r % 9)))
		$res_acc = $res_acc.plus_wrap(r1).plus_wrap(r2).plus_wrap(r3).plus_wrap(r4)
		$steps_acc = $steps_acc + s1 + s2 + s3 + s4
		$r = $r + 1
	}

	"mini_lisp_vm=${reps.to_str()}:${$res_acc.to_str()}:${$steps_acc.to_str()}"
}
