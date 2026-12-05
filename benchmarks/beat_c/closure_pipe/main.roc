app [run!] { pf: platform "../../platform/main.roc" }
Rec : { key : U64, val : I64, tag : U8 }
apply_pipeline : List(Rec), U64, I64, (Rec -> I64) -> I64
apply_pipeline = |xs, stride, bias, weight_fn| {
	filtered = List.keep_if(xs, |r| (r.key % stride) != 0 and r.val > bias)
	mapped = List.map(filtered, |r| weight_fn(r) + bias)
	List.fold(mapped, 0.I64, |acc, v| acc + v)
}
run! : Str => Str
run! = |input| {
	n = 800000.U64 + Str.count_utf8_bytes(input)
	var $xs = List.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		rec : Rec
		rec = { key: $i, val: (($i * 37 + 11) % 1000).to_i64_wrap() - 400, tag: ($i % 5).to_u8_wrap() }
		$xs = List.append($xs, rec)
		$i = $i + 1
	}
	var $total = 0.I64
	var $round = 1.U64
	while $round <= 25 {
		scale = ($round * 3 + 1).to_i64_wrap()
		off = ($round * 17).to_i64_wrap() - 100
		$total = $total + apply_pipeline($xs, ($round % 5) + 2, off, |r| r.val * scale + r.tag.to_i64() * 7)
		$round = $round + 1
	}
	"pipe=${$total.to_str()}"
}
