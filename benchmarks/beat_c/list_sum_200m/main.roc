app [run!] { pf: platform "../../platform/main.roc" }
run! : Str => Str
run! = |input| {
	n = 200000.U64 + Str.count_utf8_bytes(input)
	var $xs = List.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		$xs = List.append($xs, ($i * 7 + 3) % 1024)
		$i = $i + 1
	}
	var $total = 0.U64
	var $rep = 0.U64
	while $rep < 1000 {
		var $j = 0.U64
		len = List.len($xs)
		while $j < len {
			v = match List.get($xs, $j) { Ok(x) => x, Err(_) => 0 }
			$total = $total + v
			$j = $j + 1
		}
		$rep = $rep + 1
	}
	"list_sum=${$total.to_str()}"
}
