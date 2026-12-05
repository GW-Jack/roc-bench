app [run!] { pf: platform "../../platform/main.roc" }
collatz_steps : U64 -> U64
collatz_steps = |start| {
	var $n = start
	var $steps = 0.U64
	while $n > 1 {
		if $n % 2 == 0 { $n = $n // 2 } else { $n = 3 * $n + 1 }
		$steps = $steps + 1
	}
	$steps
}
run! : Str => Str
run! = |input| {
	limit = 400000.U64 + Str.count_utf8_bytes(input)
	var $total = 0.U64
	var $i = 1.U64
	while $i <= limit {
		$total = $total + collatz_steps($i)
		$i = $i + 1
	}
	"collatz=${$total.to_str()}"
}
