app [run!] { pf: platform "../../platform/main.roc" }

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 0.0 }

set_f64 : List(F64), U64, F64 -> List(F64)
set_f64 = |xs, i, v| match List.set(xs, i, v) { Ok(n) => n, Err(_) => xs }

eval_a : U64, U64 -> F64
eval_a = |i, j| {
	ij = i + j
	denom = (ij * (ij + 1)) // 2 + i + 1
	1.0 / denom.to_f64()
}

eval_a_times_u : U64, List(F64), List(F64) -> List(F64)
eval_a_times_u = |n, u, out_init| {
	var $out = out_init
	var $i = 0.U64
	while $i < n {
		var $sum = 0.0
		var $j = 0.U64
		while $j < n {
			$sum = $sum + eval_a($i, $j) * get_f64(u, $j)
			$j = $j + 1
		}
		$out = set_f64($out, $i, $sum)
		$i = $i + 1
	}
	$out
}

eval_at_times_u : U64, List(F64), List(F64) -> List(F64)
eval_at_times_u = |n, u, out_init| {
	var $out = out_init
	var $i = 0.U64
	while $i < n {
		var $sum = 0.0
		var $j = 0.U64
		while $j < n {
			$sum = $sum + eval_a($j, $i) * get_f64(u, $j)
			$j = $j + 1
		}
		$out = set_f64($out, $i, $sum)
		$i = $i + 1
	}
	$out
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 1500.U64 + extra * 10
	var $u = List.repeat(1.0, n)
	var $v = List.repeat(0.0, n)
	var $tmp = List.repeat(0.0, n)

	var $iter = 0.U64
	while $iter < 10 {
		$tmp = eval_a_times_u(n, $u, $tmp)
		$v = eval_at_times_u(n, $tmp, $v)
		$tmp = eval_a_times_u(n, $v, $tmp)
		$u = eval_at_times_u(n, $tmp, $u)
		$iter = $iter + 1
	}

	var $vbv = 0.0
	var $vv = 0.0
	var $i = 0.U64
	while $i < n {
		ui = get_f64($u, $i)
		vi = get_f64($v, $i)
		$vbv = $vbv + ui * vi
		$vv = $vv + vi * vi
		$i = $i + 1
	}
	norm = F64.sqrt($vbv / $vv)
	scaled = norm * 1000000000.0
	"spectral=${scaled.to_str()}"
}
