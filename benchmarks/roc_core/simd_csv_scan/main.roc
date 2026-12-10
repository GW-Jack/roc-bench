app [run!] { pf: platform "../../platform_alloc/main.roc" }

## Explicit U8x16 SIMD structural CSV/log byte scanner:
##   - 16-byte vector loads (`U8x16.load`)
##   - Parallel lane compares + bitmask extraction (`eq_lanes`, `bitwise_or`, `to_bitmask`)
##   - Nibble LUT classification (`table_lookup`, `sum_lanes`)
##   - Branchless ASCII lowercase->uppercase (`gte_lanes`, `lte_lanes`, `bit_select`)
##   - Rolling template SAD (`sums_of_abs_diffs`)

build_buffer : U64 -> List(U8)
build_buffer = |n_bytes| {
	alphabet = Str.to_utf8("0123456789abcdef,:\"\n xyz_+-*/=;|")
	var $buf = List.with_capacity(n_bytes)
	var $rng = 0x9e3779b97f4a7c15.U64
	var $i = 0.U64
	while $i < n_bytes {
		$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		idx = $rng.shr_wrap(59)
		b = List.get(alphabet, idx) ?? 48.U8
		$buf = List.append($buf, b)
		$i = $i + 1
	}
	$buf
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_blocks = 131072.U64 + extra * 1024
	n_bytes = n_blocks * 16
	buf = build_buffer(n_bytes)

	v_comma = U8x16.splat(44.U8) # ','
	v_nl = U8x16.splat(10.U8) # '\n'
	v_quote = U8x16.splat(34.U8) # '"'
	v_colon = U8x16.splat(58.U8) # ':'
	v_0f = U8x16.splat(0x0F.U8)
	v_a = U8x16.splat(97.U8) # 'a'
	v_z = U8x16.splat(122.U8) # 'z'
	v_32 = U8x16.splat(32.U8)
	lut = U8x16.from_list([3, 7, 1, 11, 5, 13, 2, 17, 4, 19, 6, 23, 8, 29, 9, 31]) ?? U8x16.default()
	v_ref = U8x16.from_list([65, 66, 67, 68, 69, 70, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57]) ?? U8x16.default()

	var $commas = 0.U64
	var $newlines = 0.U64
	var $quotes = 0.U64
	var $struct_hash = 0.U64
	var $cls_sum = 0.U64
	var $sad_sum = 0.U64

	var $rep = 0.U64
	while $rep < 6 {
		var $blk = 0.U64
		while $blk < n_blocks {
			v = U8x16.load(buf, $blk * 16) ?? U8x16.default()

			m_comma = v.eq_lanes(v_comma)
			m_nl = v.eq_lanes(v_nl)
			m_quote = v.eq_lanes(v_quote)
			m_colon = v.eq_lanes(v_colon)

			bm_comma = m_comma.to_bitmask()
			bm_nl = m_nl.to_bitmask()
			bm_quote = m_quote.to_bitmask()
			bm_struct = m_comma.bitwise_or(m_nl).bitwise_or(m_quote).bitwise_or(m_colon).to_bitmask()

			$commas = $commas + bm_comma.count_one_bits().to_u64()
			$newlines = $newlines + bm_nl.count_one_bits().to_u64()
			$quotes = $quotes + bm_quote.count_one_bits().to_u64()
			$struct_hash = $struct_hash.bitwise_xor(bm_struct.to_u64().times_wrap($blk + 1).plus_wrap(bm_comma.to_u64().shl_wrap(17)))

			lo_nib = v.bitwise_and(v_0f)
			cls = lut.table_lookup(lo_nib)
			$cls_sum = $cls_sum + cls.sum_lanes().to_u64()

			is_lower = v.gte_lanes(v_a).bitwise_and(v.lte_lanes(v_z))
			upper = is_lower.bit_select(v.minus_wrap(v_32), v)
			sad = upper.sums_of_abs_diffs(v_ref)
			$sad_sum = $sad_sum + sad.get_lane(0) + sad.get_lane(1)

			$blk = $blk + 1
		}
		$rep = $rep + 1
	}

	"simd_csv_scan=${$commas.to_str()}:${$newlines.to_str()}:${$quotes.to_str()}:${$struct_hash.to_str()}:${$cls_sum.to_str()}:${$sad_sum.to_str()}"
}
