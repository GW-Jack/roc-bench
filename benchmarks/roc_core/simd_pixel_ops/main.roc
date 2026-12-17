app [run!] { pf: platform "../../platform_alloc/main.roc" }

## Explicit multi-width SIMD image + block-hash benchmark:
##   - U8x16.sums_of_abs_diffs (block SAD motion estimation)
##   - U8x16 -> U16x8 widen, saturated sharpen/blend, narrow_to_u8x16_saturated, U8x16.store
##   - I16x8.dot_pairs -> I32x4 horizontal dot-product filter
##   - U32x4 + U64x2 vectorized block hash reduction

gen_frame : U64, U64 -> List(U8)
gen_frame = |n_bytes, seed| {
	var $buf = List.with_capacity(n_bytes)
	var $rng = seed
	var $i = 0.U64
	while $i < n_bytes {
		$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		$buf = List.append($buf, $rng.shr_wrap(56).to_u8_wrap())
		$i = $i + 1
	}
	$buf
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_blocks = 16384.U64 # 512x512 = 262,144 bytes = 16,384 * 16
	n_bytes = n_blocks * 16
	reps = 80.U64 + extra * 2

	frame_a = gen_frame(n_bytes, 0x123456789abcdef0.U64.bitwise_xor(extra))
	frame_b = gen_frame(n_bytes, 0xfedcba9876543211.U64.plus_wrap(extra))
	var $out = List.repeat(0.U8, n_bytes)

	v_w3 = U16x8.splat(3.U16)
	v_i16_weights = I16x8.from_list([3, -1, 5, -2, 3, -1, 5, -2]) ?? I16x8.default()
	v_mul32 = U32x4.from_list([0x9e3779b1, 0x85ebca77, 0xc2b2ae3d, 0x27d4eb2f]) ?? U32x4.default()
	v_add64 = U64x2.from_list([0x9e3779b97f4a7c15, 0xbf58476d1ce4e5b9]) ?? U64x2.default()

	var $sad_total = 0.U64
	var $dot_total = 0.I64
	var $h32 = U32x4.splat(0x13579bdf.U32)
	var $h64 = U64x2.splat(0x2468ace013579bdf.U64)

	var $r = 0.U64
	while $r < reps {
		var $blk = 0.U64
		while $blk < n_blocks {
			off = $blk * 16
			a = U8x16.load(frame_a, off) ?? U8x16.default()
			b = U8x16.load(frame_b, off) ?? U8x16.default()

			# 1. SAD motion estimation
			sad = a.sums_of_abs_diffs(b)
			$sad_total = $sad_total + sad.get_lane(0) + sad.get_lane(1)

			# 2. Widen U8x16 -> U16x8, saturated sharpen (3*a + b - avg) >> 1, narrow saturated -> store
			a_lo = a.to_u16x8_lo()
			a_hi = a.to_u16x8_hi()
			b_lo = b.to_u16x8_lo()
			b_hi = b.to_u16x8_hi()
			avg = a.avg_rounded(b)
			avg_lo = avg.to_u16x8_lo()
			avg_hi = avg.to_u16x8_hi()

			out_lo = a_lo.times_wrap(v_w3).plus_saturated(b_lo).minus_saturated(avg_lo).shr_wrap(2)
			out_hi = a_hi.times_wrap(v_w3).plus_saturated(b_hi).minus_saturated(avg_hi).shr_wrap(2)
			packed = out_lo.narrow_to_u8x16_saturated(out_hi)
			$out = packed.store($out, off) ?? $out

			# 3. Signed I16x8.dot_pairs -> I32x4 horizontal reduction
			i_lo = out_lo.to_i16x8_bits()
			dots = i_lo.dot_pairs(v_i16_weights)
			$dot_total = $dot_total.plus_wrap(dots.sum_lanes())

			# 4. U32x4 + U64x2 vectorized hash mix
			u32v = packed.to_u32x4_bits()
			$h32 = $h32.bitwise_xor(u32v).times_wrap(v_mul32).plus_wrap(u32v.shr_wrap(11))
			u64v = $h32.to_u64x2_bits()
			$h64 = $h64.plus_wrap(u64v).bitwise_xor(u64v.shr_wrap(19)).plus_wrap(v_add64)

			$blk = $blk + 1
		}
		$r = $r + 1
	}

	out_sum = {
		var $s = 0.U64
		var $blk = 0.U64
		while $blk < n_blocks {
			v = U8x16.load($out, $blk * 16) ?? U8x16.default()
			$s = $s + v.sum_lanes().to_u64()
			$blk = $blk + 1
		}
		$s
	}

	digest = $h64.sum_lanes_wrap().bitwise_xor($h32.sum_lanes())
	"simd_pixel_ops=${$sad_total.to_str()}:${$dot_total.to_str()}:${out_sum.to_str()}:${digest.to_str()}"
}
