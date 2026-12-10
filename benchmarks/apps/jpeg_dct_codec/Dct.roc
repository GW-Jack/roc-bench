Dct :: [].{
	# Integer 8x8 separable DCT-II & IDCT-II using Q10 cosine matrix (bit-exact across Roc & C)
	# C[u][x] = round(1024 * alpha(u) * cos((2x+1)*u*pi/16)), alpha(0)=sqrt(1/8), alpha(u>0)=sqrt(1/4)
	cos_tbl : List(I32)
	cos_tbl = [
		362, 362, 362, 362, 362, 362, 362, 362,
		502, 426, 284, 100, -100, -284, -426, -502,
		473, 196, -196, -473, -473, -196, 196, 473,
		426, -100, -502, -284, 284, 502, 100, -426,
		362, -362, -362, 362, 362, -362, -362, 362,
		284, -502, 100, 426, -426, -100, 502, -284,
		196, -473, 473, -196, -196, 473, -473, 196,
		100, -284, 426, -502, 502, -426, 284, -100,
	]

	# Standard JPEG luminance quantization table
	quant_tbl : List(I32)
	quant_tbl = [
		16, 11, 10, 16, 24, 40, 51, 61,
		12, 12, 14, 19, 26, 58, 60, 55,
		14, 13, 16, 24, 40, 57, 69, 56,
		14, 17, 22, 29, 51, 87, 80, 62,
		18, 22, 37, 56, 68, 109, 103, 77,
		24, 35, 55, 64, 81, 104, 113, 92,
		49, 64, 78, 87, 103, 121, 120, 101,
		72, 92, 95, 98, 112, 100, 103, 99,
	]

	zigzag_tbl : List(U64)
	zigzag_tbl = [
		0, 1, 8, 16, 9, 2, 3, 10,
		17, 24, 32, 25, 18, 11, 4, 5,
		12, 19, 26, 33, 40, 48, 41, 34,
		27, 20, 13, 6, 7, 14, 21, 28,
		35, 42, 49, 56, 57, 50, 43, 36,
		29, 22, 15, 23, 30, 37, 44, 51,
		58, 59, 52, 45, 38, 31, 39, 46,
		53, 60, 61, 54, 47, 55, 62, 63,
	]

	fdct_quant_zigzag : List(I32) -> List(I32)
	fdct_quant_zigzag = |block| {
		# Row pass: tmp[r*8 + u] = sum_x block[r*8 + x] * C[u*8 + x] >> 10
		var $tmp = List.repeat(0.I32, 64)
		var $r = 0.U64
		while $r < 8 {
			var $u = 0.U64
			while $u < 8 {
				var $s = 0.I32
				var $x = 0.U64
				while $x < 8 {
					b = List.get(block, $r * 8 + $x) ?? 0
					c = List.get(cos_tbl, $u * 8 + $x) ?? 0
					$s = $s + b * c
					$x = $x + 1
				}
				$tmp = List.set($tmp, $r * 8 + $u, $s // 1024) ?? $tmp
				$u = $u + 1
			}
			$r = $r + 1
		}

		# Column pass + quantization: freq[v*8 + u] = (sum_y tmp[y*8 + u] * C[v*8 + y]) // (1024 * Q[v*8 + u])
		var $freq = List.repeat(0.I32, 64)
		var $v = 0.U64
		while $v < 8 {
			var $u = 0.U64
			while $u < 8 {
				var $s = 0.I32
				var $y = 0.U64
				while $y < 8 {
					t = List.get($tmp, $y * 8 + $u) ?? 0
					c = List.get(cos_tbl, $v * 8 + $y) ?? 0
					$s = $s + t * c
					$y = $y + 1
				}
				q = List.get(quant_tbl, $v * 8 + $u) ?? 16
				coeff = ($s // 1024) // q
				$freq = List.set($freq, $v * 8 + $u, coeff) ?? $freq
				$u = $u + 1
			}
			$v = $v + 1
		}

		# Zigzag reorder
		var $zz = List.with_capacity(64)
		var $k = 0.U64
		while $k < 64 {
			idx = List.get(zigzag_tbl, $k) ?? 0
			$zz = List.append($zz, List.get($freq, idx) ?? 0)
			$k = $k + 1
		}
		$zz
	}

	dequant_idct : List(I32) -> List(I32)
	dequant_idct = |zz| {
		var $freq = List.repeat(0.I32, 64)
		var $k = 0.U64
		while $k < 64 {
			idx = List.get(zigzag_tbl, $k) ?? 0
			q = List.get(quant_tbl, idx) ?? 16
			c = List.get(zz, $k) ?? 0
			$freq = List.set($freq, idx, c * q) ?? $freq
			$k = $k + 1
		}

		# Inverse column pass
		var $tmp = List.repeat(0.I32, 64)
		var $y = 0.U64
		while $y < 8 {
			var $u = 0.U64
			while $u < 8 {
				var $s = 0.I32
				var $v = 0.U64
				while $v < 8 {
					f = List.get($freq, $v * 8 + $u) ?? 0
					c = List.get(cos_tbl, $v * 8 + $y) ?? 0
					$s = $s + f * c
					$v = $v + 1
				}
				$tmp = List.set($tmp, $y * 8 + $u, $s // 1024) ?? $tmp
				$u = $u + 1
			}
			$y = $y + 1
		}

		# Inverse row pass + clamp to [-128, 127]
		var $out = List.repeat(0.I32, 64)
		var $r = 0.U64
		while $r < 8 {
			var $x = 0.U64
			while $x < 8 {
				var $s = 0.I32
				var $u = 0.U64
				while $u < 8 {
					t = List.get($tmp, $r * 8 + $u) ?? 0
					c = List.get(cos_tbl, $u * 8 + $x) ?? 0
					$s = $s + t * c
					$u = $u + 1
				}
				px0 = $s // 1024
				px = if px0 > 127 { 127 } else if px0 < -128 { -128 } else { px0 }
				$out = List.set($out, $r * 8 + $x, px) ?? $out
				$x = $x + 1
			}
			$r = $r + 1
		}
		$out
	}
}
