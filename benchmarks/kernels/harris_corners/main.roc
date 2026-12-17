app [run!] { pf: platform "../../platform/main.roc" }

## Multi-stage Harris corner detector (inspired by llvm-test-suite MicroBenchmarks/harris).
## Pipeline: Synthetic checkerboard+shapes image -> Sobel Ix/Iy -> structure tensor
## (Ixx, Iyy, Ixy) -> 3x3 box/Gaussian blur -> R = det - 0.04*trace^2 -> 3x3 NMS.

get_f32 : List(F32), U64 -> F32
get_f32 = |xs, i| List.get(xs, i) ?? 0.0.F32

box_blur_3x3 : List(F32), U64, U64 -> List(F32)
box_blur_3x3 = |src, w, h| {
	total = w * h
	var $dst = List.repeat(0.0.F32, total)
	inv9 = 0.11111111.F32
	var $y = 1.U64
	while $y + 1 < h {
		row_up = ($y - 1) * w
		row_m = $y * w
		row_dn = ($y + 1) * w
		var $x = 1.U64
		while $x + 1 < w {
			s = get_f32(src, row_up + $x - 1) + get_f32(src, row_up + $x) + get_f32(src, row_up + $x + 1)
				+ get_f32(src, row_m + $x - 1) + get_f32(src, row_m + $x) + get_f32(src, row_m + $x + 1)
				+ get_f32(src, row_dn + $x - 1) + get_f32(src, row_dn + $x) + get_f32(src, row_dn + $x + 1)
			$dst = List.set($dst, row_m + $x, s * inv9) ?? $dst
			$x = $x + 1
		}
		$y = $y + 1
	}
	$dst
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	w = 384.U64
	h = 1536.U64 + extra * 32
	total = w * h

	# Build synthetic grayscale F32 image with sharp corners (checkerboards + rotated squares)
	var $img = List.with_capacity(total)
	var $y = 0.U64
	while $y < h {
		var $x = 0.U64
		while $x < w {
			c1 = (($x // 24) + ($y // 24)) % 2
			c2 = ((($x + $y) // 32) + (($x + 4096 - $y) // 32)) % 2
			val = (if c1 == 0 { 0.2.F32 } else { 0.8.F32 }) + (if c2 == 0 { 0.0.F32 } else { 0.15.F32 })
			$img = List.append($img, val)
			$x = $x + 1
		}
		$y = $y + 1
	}

	# Stage 1 & 2: Sobel Ix, Iy -> structure tensor Ixx, Iyy, Ixy
	var $ixx = List.repeat(0.0.F32, total)
	var $iyy = List.repeat(0.0.F32, total)
	var $ixy = List.repeat(0.0.F32, total)

	var $sy = 1.U64
	while $sy + 1 < h {
		ru = ($sy - 1) * w
		rm = $sy * w
		rd = ($sy + 1) * w
		var $sx = 1.U64
		while $sx + 1 < w {
			tl = get_f32($img, ru + $sx - 1)
			tc = get_f32($img, ru + $sx)
			tr = get_f32($img, ru + $sx + 1)
			ml = get_f32($img, rm + $sx - 1)
			mr = get_f32($img, rm + $sx + 1)
			bl = get_f32($img, rd + $sx - 1)
			bc = get_f32($img, rd + $sx)
			br = get_f32($img, rd + $sx + 1)

			gx = (tr + 2.0.F32 * mr + br) - (tl + 2.0.F32 * ml + bl)
			gy = (bl + 2.0.F32 * bc + br) - (tl + 2.0.F32 * tc + tr)
			idx = rm + $sx
			$ixx = List.set($ixx, idx, gx * gx) ?? $ixx
			$iyy = List.set($iyy, idx, gy * gy) ?? $iyy
			$ixy = List.set($ixy, idx, gx * gy) ?? $ixy
			$sx = $sx + 1
		}
		$sy = $sy + 1
	}

	# Stage 3: Smooth structure tensor components
	sxx = box_blur_3x3($ixx, w, h)
	syy = box_blur_3x3($iyy, w, h)
	sxy = box_blur_3x3($ixy, w, h)

	# Stage 4: Harris corner response R = det(M) - 0.04 * trace(M)^2
	var $resp = List.repeat(0.0.F32, total)
	var $ry = 2.U64
	while $ry + 2 < h {
		rm = $ry * w
		var $rx = 2.U64
		while $rx + 2 < w {
			idx = rm + $rx
			a = get_f32(sxx, idx)
			b = get_f32(syy, idx)
			c = get_f32(sxy, idx)
			det = a * b - c * c
			tr = a + b
			rval = det - 0.04.F32 * tr * tr
			$resp = List.set($resp, idx, rval) ?? $resp
			$rx = $rx + 1
		}
		$ry = $ry + 1
	}

	# Stage 5: 3x3 non-maximum suppression + corner response sum
	thresh = 0.05.F32
	var $corners = 0.U64
	var $resp_sum = 0.0.F64
	var $ny = 3.U64
	while $ny + 3 < h {
		ru = ($ny - 1) * w
		rm = $ny * w
		rd = ($ny + 1) * w
		var $nx = 3.U64
		while $nx + 3 < w {
			v = get_f32($resp, rm + $nx)
			if v > thresh {
				is_max = v >= get_f32($resp, ru + $nx - 1)
					and v >= get_f32($resp, ru + $nx)
					and v >= get_f32($resp, ru + $nx + 1)
					and v >= get_f32($resp, rm + $nx - 1)
					and v > get_f32($resp, rm + $nx + 1)
					and v > get_f32($resp, rd + $nx - 1)
					and v > get_f32($resp, rd + $nx)
					and v > get_f32($resp, rd + $nx + 1)
				if is_max {
					$corners = $corners + 1
					$resp_sum = $resp_sum + v.to_f64()
				}
			}
			$nx = $nx + 1
		}
		$ny = $ny + 1
	}

	"harris_corners:${w.to_str()}x${h.to_str()}:${$corners.to_str()}=${$resp_sum.to_str()}"
}
