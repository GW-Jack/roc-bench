app [run!] { pf: platform "../../platform/main.roc" }

## Recursive ADT + nested-record Str.inspect serialization benchmark.
## Exercises Roc's generated to_inspect rendering path (and str_append pass).

Expr := [
	Lit(I64),
	Var(Str),
	Add(Expr, Expr),
	Call({ args : List(Expr), name : Str }),
]

build_expr : U64, U64 -> Expr
build_expr = |depth, seed| {
	s1 = seed.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
	if depth == 0 {
		if (s1.shr_wrap(16)) % 2 == 0 {
			Expr.Lit(((s1.shr_wrap(24) % 2001).to_i64_wrap()) - 1000)
		} else {
			Expr.Var("v_${((s1.shr_wrap(24)) % 64).to_str()}")
		}
	} else {
		kind = (s1.shr_wrap(16)) % 3
		if kind == 0 {
			Expr.Add(build_expr(depth - 1, s1), build_expr(depth - 1, s1.bitwise_xor(0x9e3779b97f4a7c15)))
		} else if kind == 1 {
			a0 = build_expr(depth - 1, s1)
			a1 = build_expr(depth - 1, s1.plus_wrap(17))
			Expr.Call({ args: [a0, a1], name: "fn_${((s1.shr_wrap(32)) % 16).to_str()}" })
		} else {
			a0 = build_expr(depth - 1, s1)
			Expr.Call({ args: [a0], name: "op_${((s1.shr_wrap(32)) % 8).to_str()}" })
		}
	}
}

fnv_str : U64, Str -> U64
fnv_str = |h0, s| {
	bytes = Str.to_utf8(s)
	n = List.len(bytes)
	var $h = h0
	var $i = 0.U64
	while $i < n {
		b = List.get(bytes, $i) ?? 0
		$h = $h.bitwise_xor(b.to_u64()).times_wrap(1099511628211)
		$i = $i + 1
	}
	$h
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	trees = 5400.U64 + extra * 180

	var $total_bytes = 0.U64
	var $hash = 1469598103934665603.U64
	var $i = 0.U64
	while $i < trees {
		tree = build_expr(4, 0xabcdef1234567891.U64.plus_wrap($i.times_wrap(1000003)).plus_wrap(extra * 37))
		rendered = Str.inspect(tree)
		$total_bytes = $total_bytes + Str.count_utf8_bytes(rendered)
		if ($i % 16) == 0 {
			$hash = fnv_str($hash, rendered)
		}
		$i = $i + 1
	}

	"inspect_ast=${trees.to_str()}:${$total_bytes.to_str()}:${$hash.to_str()}"
}
