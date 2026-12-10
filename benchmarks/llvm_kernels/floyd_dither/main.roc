app [run!] { pf: platform "../../platform/main.roc" }

## Floyd-Steinberg 2D error-diffusion dithering (inspired by llvm-test-suite ImageProcessing/Dither).
## Exercises loop-carried 2D dependencies (7/16, 3/16, 5/16, 1/16 error distribution),
## clamping, and in-place row/image buffer updates over 1024x768 grayscale pixels.

get_i32 : List(I32), U64 -> I32
get_i32 = |xs, i| List.get(xs, i) ?? 0

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	w = 1024.U64
	h = 768.U64 + extra * 16
	total = w * h

	# Build smooth gradient + interference grayscale image in [0..255]
	var $buf = List.with_capacity(total)
	var $y = 0.U64
	while $y < h {
		var $x = 0.U64
		while $x < w {
			px = (($x * 255) // w + ($y * 255) // h + (($x.bitwise_xor($y)) % 64)) // 2
			clamped = if px > 255 { 255.I32 } else { px.to_i32_wrap() }
			$buf = List.append($buf, clamped)
			$x = $x + 1
		}
		$y = $y + 1
	}

	# Floyd-Steinberg error diffusion (quantize to 4 levels: 0, 85, 170, 255)
	var $ones_sum = 0.U64
	var $hash = 1469598103934665603.U64

	var $ry = 0.U64
	while $ry < h {
		rm = $ry * w
		rn = ($ry + 1) * w
		has_next_row = $ry + 1 < h
		var $rx = 0.U64
		while $rx < w {
			idx = rm + $rx
			old_raw = get_i32($buf, idx)
			old_px = if old_raw < 0 { 0.I32 } else if old_raw > 255 { 255.I32 } else { old_raw }
			# Nearest 2-bit palette level in {0, 85, 170, 255}
			level = if old_px < 43 {
				0.I32
			} else if old_px < 128 {
				85.I32
			} else if old_px < 213 {
				170.I32
			} else {
				255.I32
			}
			err = old_px - level
			$buf = List.set($buf, idx, level) ?? $buf

			if $rx + 1 < w {
				$buf = List.set($buf, idx + 1, get_i32($buf, idx + 1) + (err * 7) // 16) ?? $buf
			}
			if has_next_row {
				if $rx > 0 {
					$buf = List.set($buf, rn + $rx - 1, get_i32($buf, rn + $rx - 1) + (err * 3) // 16) ?? $buf
				}
				$buf = List.set($buf, rn + $rx, get_i32($buf, rn + $rx) + (err * 5) // 16) ?? $buf
				if $rx + 1 < w {
					$buf = List.set($buf, rn + $rx + 1, get_i32($buf, rn + $rx + 1) + err // 16) ?? $buf
				}
			}

			lv_u = level.to_u64_wrap()
			$ones_sum = $ones_sum + lv_u
			if ($rx.bitwise_and(31)) == 0 {
				$hash = $hash.bitwise_xor(lv_u).times_wrap(1099511628211)
			}
			$rx = $rx + 1
		}
		$ry = $ry + 1
	}

	"floyd_dither=${w.to_str()}x${h.to_str()}:${$ones_sum.to_str()}:${$hash.to_str()}"
}
