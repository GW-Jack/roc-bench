app [run!] { pf: platform "../../platform/main.roc" }

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	size = 1600.U64 + extra * 16
	inv_size = 2.0 / size.to_f64()

	var $chk = 0.U64
	var $bytes = 0.U64
	var $y = 0.U64
	while $y < size {
		ci = $y.to_f64() * inv_size - 1.0
		var $byte_acc = 0.U64
		var $bit_num = 0.U64
		var $x = 0.U64
		while $x < size {
			cr = $x.to_f64() * inv_size - 1.5
			var $zr = 0.0
			var $zi = 0.0
			var $tr = 0.0
			var $ti = 0.0
			var $iter = 0.U64
			while $iter < 50 and ($tr + $ti) <= 4.0 {
				$zi = 2.0 * $zr * $zi + ci
				$zr = $tr - $ti + cr
				$tr = $zr * $zr
				$ti = $zi * $zi
				$iter = $iter + 1
			}
			$byte_acc = $byte_acc * 2
			if ($tr + $ti) <= 4.0 {
				$byte_acc = $byte_acc + 1
			}
			$bit_num = $bit_num + 1
			if $bit_num == 8 {
				$chk = $chk.times_wrap(131).plus_wrap($byte_acc)
				$bytes = $bytes + 1
				$byte_acc = 0
				$bit_num = 0
			}
			$x = $x + 1
		}
		if $bit_num > 0 {
			shift = (8 - $bit_num).to_u8_wrap()
			$byte_acc = $byte_acc.shl_wrap(shift)
			$chk = $chk.times_wrap(131).plus_wrap($byte_acc)
			$bytes = $bytes + 1
		}
		$y = $y + 1
	}
	"mandelbrot=${size.to_str()}:${$bytes.to_str()}:${$chk.to_str()}"
}
