app [run!] { pf: platform "../../platform/main.roc" }

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0.0
	}

set_f64 : List(F64), U64, F64 -> List(F64)
set_f64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

fft_transform : U64, List(F64), List(F64), F64 -> { re : List(F64), im : List(F64) }
fft_transform = |n, re_in, im_in, dir| {
	var $re = re_in
	var $im = im_in

	# Bit-reversal permutation
	var $j = 0.U64
	var $i = 1.U64
	while $i < n {
		var $bit = n // 2
		while $j >= $bit {
			$j = $j - $bit
			$bit = $bit // 2
		}
		$j = $j + $bit
		if $i < $j {
			tr = get_f64($re, $i)
			ti = get_f64($im, $i)
			$re = set_f64($re, $i, get_f64($re, $j))
			$im = set_f64($im, $i, get_f64($im, $j))
			$re = set_f64($re, $j, tr)
			$im = set_f64($im, $j, ti)
		}
		$i = $i + 1
	}

	# Cooley-Tukey iterative butterfly stages
	var $len = 2.U64
	while $len <= n {
		half = $len // 2
		ang = dir * 2.0 * F64.pi / $len.to_f64()
		wlen_re = F64.cos(ang)
		wlen_im = F64.sin(ang)

		var $start = 0.U64
		while $start < n {
			var $wre = 1.0
			var $wim = 0.0
			var $k = 0.U64
			while $k < half {
				idx_u = $start + $k
				idx_v = idx_u + half
				ure = get_f64($re, idx_u)
				uim = get_f64($im, idx_u)
				vre0 = get_f64($re, idx_v)
				vim0 = get_f64($im, idx_v)
				vre = vre0 * $wre - vim0 * $wim
				vim = vre0 * $wim + vim0 * $wre

				$re = set_f64($re, idx_u, ure + vre)
				$im = set_f64($im, idx_u, uim + vim)
				$re = set_f64($re, idx_v, ure - vre)
				$im = set_f64($im, idx_v, uim - vim)

				next_wre = $wre * wlen_re - $wim * wlen_im
				next_wim = $wre * wlen_im + $wim * wlen_re
				$wre = next_wre
				$wim = next_wim
				$k = $k + 1
			}
			$start = $start + $len
		}
		$len = $len * 2
	}

	{ re: $re, im: $im }
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 65536.U64
	reps = 10.U64 + extra
	inv_n = 1.0 / n.to_f64()

	var $re = List.with_capacity(n)
	var $im = List.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		r = (($i * 7 + extra) % 101).to_f64() * 0.01 - 0.5
		m = (($i * 13 + 3) % 97).to_f64() * 0.01 - 0.5
		$re = List.append($re, r)
		$im = List.append($im, m)
		$i = $i + 1
	}

	var $energy = 0.0
	var $rep = 0.U64
	while $rep < reps {
		fwd = fft_transform(n, $re, $im, -1.0)
		$re = fwd.re
		$im = fwd.im

		# Sample spectral energy across bins
		var $s = 0.U64
		while $s < n {
			xr = get_f64($re, $s)
			xi = get_f64($im, $s)
			$energy = $energy + (xr * xr + xi * xi) * inv_n
			$s = $s + 64
		}

		inv = fft_transform(n, $re, $im, 1.0)
		$re = inv.re
		$im = inv.im

		var $k = 0.U64
		while $k < n {
			$re = set_f64($re, $k, get_f64($re, $k) * inv_n)
			$im = set_f64($im, $k, get_f64($im, $k) * inv_n)
			$k = $k + 1
		}
		$rep = $rep + 1
	}

	"fft_radix2=${$energy.to_str()}"
}
