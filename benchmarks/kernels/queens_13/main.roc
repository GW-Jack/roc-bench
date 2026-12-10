app [run!] { pf: platform "../../platform/main.roc" }

solve : U64, U64, U64, U64, U64, U64, U64 -> U64
solve = |row, n, cols, d1, d2, mask, forbid| {
	if row == n {
		1.U64
	} else {
		used = cols.bitwise_or(d1).bitwise_or(d2)
		var $avail = mask.bitwise_and(used.bitwise_not())
		if row == 0 {
			forbid_bit = 1.U64.shl_wrap(forbid.to_u8_wrap())
			$avail = $avail.bitwise_and(forbid_bit.bitwise_not())
		}
		var $total = 0.U64
		while $avail != 0 {
			bit = $avail.bitwise_and(($avail - 1).bitwise_not())
			$avail = $avail.bitwise_xor(bit)
			$total = $total + solve(
				row + 1,
				n,
				cols.bitwise_or(bit),
				(d1.bitwise_or(bit)).shl_wrap(1),
				(d2.bitwise_or(bit)).shr_wrap(1),
				mask,
				forbid,
			)
		}
		$total
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 13.U64
	mask = 1.U64.shl_wrap(n.to_u8_wrap()) - 1
	reps = 20.U64 + extra

	var $total_sols = 0.U64
	var $chk = 0.U64
	var $rep = 0.U64
	while $rep < reps {
		forbid = $rep % n
		sols = solve(0, n, 0, 0, 0, mask, forbid)
		$total_sols = $total_sols + sols
		$chk = $chk.times_wrap(131).plus_wrap(sols)
		$rep = $rep + 1
	}

	"queens_13=${reps.to_str()}:${$total_sols.to_str()}:${$chk.to_str()}"
}
