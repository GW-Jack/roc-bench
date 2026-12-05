app [run!] { pf: platform "../../platform/main.roc" }
run! : Str => Str
run! = |input| {
	iters = 400000.U64 + Str.count_utf8_bytes(input)
	var $balance = 10000.00.Dec
	var $fees = 0.00.Dec
	var $tax = 0.00.Dec
	rate = 1.000125.Dec
	fee_rate = 0.00025.Dec
	tax_rate = 0.15.Dec
	threshold = 50000.00.Dec
	deposit = 12.345.Dec
	var $i = 0.U64
	while $i < iters {
		grown = $balance * rate + deposit
		fee = grown * fee_rate
		net = grown - fee
		$fees = $fees + fee
		if net > threshold {
			excess = net - threshold
			t = excess * tax_rate
			$tax = $tax + t
			$balance = threshold + (excess - t) / 2.0.Dec
		} else {
			$balance = net
		}
		$i = $i + 1
	}
	total = $balance + $fees + $tax
	"dec=${total.to_str()}"
}
