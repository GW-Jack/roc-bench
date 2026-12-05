app [run!] { pf: platform "../../platform/main.roc" }
build_list : U64 -> List(U64)
build_list = |n| {
	var $xs = List.with_capacity(n)
	var $state = 123456789.U64
	var $i = 0.U64
	while $i < n {
		$state = ($state * 1103515245 + 12345) % 2147483648
		$xs = List.append($xs, $state)
		$i = $i + 1
	}
	$xs
}
run! : Str => Str
run! = |input| {
	n = 2000000.U64 + Str.count_utf8_bytes(input)
	xs = build_list(n)
	sorted = List.sort_with(xs, |a, b| a.order_relative_to(b))
	first = match List.first(sorted) { Ok(v) => v, Err(_) => 0 }
	last = match List.last(sorted) { Ok(v) => v, Err(_) => 0 }
	len = List.len(sorted)
	var $chk = 0.U64
	var $i = 0.U64
	while $i < len {
		v = match List.get(sorted, $i) { Ok(x) => x, Err(_) => 0 }
		$chk = $chk.plus_wrap(v.times_wrap($i + 1))
		$i = $i + 1
	}
	"sort=${len.to_str()}:${first.to_str()}:${last.to_str()}:${$chk.to_str()}"
}
