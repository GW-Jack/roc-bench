app [run!] { pf: platform "../../platform/main.roc" }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_u8 : List(U8), U64, U8 -> List(U8)
set_u8 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

abs_i32 : I32 -> I32
abs_i32 = |x| if x < 0.I32 { 0.I32 - x } else { x }

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	w = 1024.U64
	h = 1024.U64 + extra * 16
	total = w * h

	# Synthesize grayscale image with concentric rings + noise
	var $img = List.with_capacity(total)
	var $state = 0x12345678abcdef01.U64.plus_wrap(extra * 7919)
	var $y = 0.U64
	while $y < h {
		dy = ($y.to_i32_wrap()) - 512.I32
		var $x = 0.U64
		while $x < w {
			dx = ($x.to_i32_wrap()) - 512.I32
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			noise = (($state.shr_wrap(24)).bitwise_and(31)).to_i32_wrap()
			ring = ((dx * dx + dy * dy) // 1024.I32) % 220.I32
			px = (ring + noise).to_u64_wrap().bitwise_and(255).to_u8_wrap()
			$img = List.append($img, px)
			$x = $x + 1
		}
		$y = $y + 1
	}

	# Pass 1: 3x3 Gaussian blur ([1 2 1; 2 4 2; 1 2 1] / 16) in I32
	var $blur = List.repeat(0.U8, total)
	var $by = 1.U64
	while $by < h - 1 {
		row = $by * w
		up = row - w
		dn = row + w
		var $bx = 1.U64
		while $bx < w - 1 {
			acc = get_u8($img, up + $bx - 1).to_u64().to_i32_wrap()
				+ 2.I32 * get_u8($img, up + $bx).to_u64().to_i32_wrap()
				+ get_u8($img, up + $bx + 1).to_u64().to_i32_wrap()
				+ 2.I32 * get_u8($img, row + $bx - 1).to_u64().to_i32_wrap()
				+ 4.I32 * get_u8($img, row + $bx).to_u64().to_i32_wrap()
				+ 2.I32 * get_u8($img, row + $bx + 1).to_u64().to_i32_wrap()
				+ get_u8($img, dn + $bx - 1).to_u64().to_i32_wrap()
				+ 2.I32 * get_u8($img, dn + $bx).to_u64().to_i32_wrap()
				+ get_u8($img, dn + $bx + 1).to_u64().to_i32_wrap()
			$blur = set_u8($blur, row + $bx, (acc // 16.I32).to_u64_wrap().to_u8_wrap())
			$bx = $bx + 1
		}
		$by = $by + 1
	}

	# Pass 2: 3x3 Sobel edge detector (|gx| + |gy| clamped to 255)
	var $strong = 0.U64
	var $chk = 0.U64
	var $sy = 1.U64
	while $sy < h - 1 {
		row = $sy * w
		up = row - w
		dn = row + w
		var $sx = 1.U64
		while $sx < w - 1 {
			tl = get_u8($blur, up + $sx - 1).to_u64().to_i32_wrap()
			tc = get_u8($blur, up + $sx).to_u64().to_i32_wrap()
			tr = get_u8($blur, up + $sx + 1).to_u64().to_i32_wrap()
			ml = get_u8($blur, row + $sx - 1).to_u64().to_i32_wrap()
			mr = get_u8($blur, row + $sx + 1).to_u64().to_i32_wrap()
			bl = get_u8($blur, dn + $sx - 1).to_u64().to_i32_wrap()
			bc = get_u8($blur, dn + $sx).to_u64().to_i32_wrap()
			br = get_u8($blur, dn + $sx + 1).to_u64().to_i32_wrap()

			gx = (tr + 2.I32 * mr + br) - (tl + 2.I32 * ml + bl)
			gy = (bl + 2.I32 * bc + br) - (tl + 2.I32 * tc + tr)
			mag0 = abs_i32(gx) + abs_i32(gy)
			mag = if mag0 > 255.I32 { 255.U64 } else { mag0.to_u64_wrap() }
			if mag >= 128 {
				$strong = $strong + 1
			}
			$chk = $chk.times_wrap(131).plus_wrap(mag)
			$sx = $sx + 1
		}
		$sy = $sy + 1
	}

	"sobel_blur_u8=${h.to_str()}:${$strong.to_str()}:${$chk.to_str()}"
}
