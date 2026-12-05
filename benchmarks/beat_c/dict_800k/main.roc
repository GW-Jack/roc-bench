app [run!] { pf: platform "../../platform/main.roc" }
run! : Str => Str
run! = |input| {
	n = 800000.U64 + Str.count_utf8_bytes(input)
	var $d = Dict.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		$d = Dict.insert($d, $i, $i * 3 + 7)
		$i = $i + 1
	}
	var $sum = 0.U64
	var $j = 0.U64
	while $j < n {
		val = match Dict.get($d, $j) { Ok(v) => v, Err(_) => 0 }
		$sum = $sum + val
		$j = $j + 1
	}
	"dict=${$sum.to_str()}"
}
