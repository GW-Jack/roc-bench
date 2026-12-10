Bits :: [].{
	get_u8 : List(U8), U64 -> U8
	get_u8 = |list, idx| match list.get(idx) {
		Ok(v) => v
		Err(_) => 0xFF
	}

	set_u8 : List(U8), U64, U8 -> List(U8)
	set_u8 = |list, idx, val| match list.set(idx, val) {
		Ok(l) => l
		Err(_) => crash "set_u8 out of bounds"
	}

	get_u32 : List(U32), U64 -> U32
	get_u32 = |list, idx| match list.get(idx) {
		Ok(v) => v
		Err(_) => 0
	}

	set_u32 : List(U32), U64, U32 -> List(U32)
	set_u32 = |list, idx, val| match list.set(idx, val) {
		Ok(l) => l
		Err(_) => crash "set_u32 out of bounds"
	}

	get_u64 : List(U64), U64 -> U64
	get_u64 = |list, idx| match list.get(idx) {
		Ok(v) => v
		Err(_) => 0
	}

	make_u16 : U8, U8 -> U16
	make_u16 = |hi, lo| hi.to_u16().shl_wrap(8).bitwise_or(lo.to_u16())

	hi_byte : U16 -> U8
	hi_byte = |v| v.shr_zf_wrap(8).to_u8_wrap()

	lo_byte : U16 -> U8
	lo_byte = |v| v.to_u8_wrap()

	test_bit_u8 : U8, U8 -> Bool
	test_bit_u8 = |v, bit| v.shr_zf_wrap(bit).bitwise_and(1) != 0

	test_bit_u16 : U16, U8 -> Bool
	test_bit_u16 = |v, bit| v.shr_zf_wrap(bit).bitwise_and(1) != 0

	set_bit_u8 : U8, U8 -> U8
	set_bit_u8 = |v, bit| v.bitwise_or((1.U8).shl_wrap(bit))

	clear_bit_u8 : U8, U8 -> U8
	clear_bit_u8 = |v, bit| v.bitwise_and((1.U8).shl_wrap(bit).bitwise_not())

	add_signed_u16 : U16, U8 -> U16
	add_signed_u16 = |base, offset| {
		signed = offset.to_i8_wrap().to_i16().to_u16_wrap()
		base.plus_wrap(signed)
	}

	## Precomputed CGB 15-bit BGR555 -> ARGB8888 lookup table (32768 entries, built at compile time!)
	cgb_color_lut : List(U32)
	cgb_color_lut = {
		var $tbl = List.with_capacity(32768)
		var $i = 0.U32
		while $i < 32768 {
			r5 = $i.bitwise_and(0x1F)
			g5 = $i.shr_zf_wrap(5).bitwise_and(0x1F)
			b5 = $i.shr_zf_wrap(10).bitwise_and(0x1F)
			# Standard exact 5-bit to 8-bit expansion: (c << 3) | (c >> 2)
			r8 = r5.shl_wrap(3).bitwise_or(r5.shr_zf_wrap(2))
			g8 = g5.shl_wrap(3).bitwise_or(g5.shr_zf_wrap(2))
			b8 = b5.shl_wrap(3).bitwise_or(b5.shr_zf_wrap(2))
			argb = (0xFF000000.U32).bitwise_or(r8.shl_wrap(16)).bitwise_or(g8.shl_wrap(8)).bitwise_or(b8)
			$tbl = $tbl.append(argb)
			$i = $i.plus_wrap(1)
		}
		$tbl
	}

	## DMG classic grayscale palette (matches GBEmulatorShootout / DocBoy default)
	dmg_palette : List(U32)
	dmg_palette = [
		0xFFFFFFFF, # Shade 0: White
		0xFFAAAAAA, # Shade 1: Light gray
		0xFF555555, # Shade 2: Dark gray
		0xFF000000, # Shade 3: Black
	]

	## Lookup table reversing the 8 bits of a byte (for horizontal tile flip, built at compile time!)
	reverse_byte_lut : List(U8)
	reverse_byte_lut = {
		var $tbl = List.with_capacity(256)
		var $i = 0.U32
		while $i < 256 {
			b = $i.to_u8_wrap()
			var $r = 0.U8
			var $bit = 0.U8
			while $bit < 8 {
				if b.shr_zf_wrap($bit).bitwise_and(1) != 0 {
					$r = $r.bitwise_or((1.U8).shl_wrap(7.U8.minus_wrap($bit)))
				}
				$bit = $bit.plus_wrap(1)
			}
			$tbl = $tbl.append($r)
			$i = $i.plus_wrap(1)
		}
		$tbl
	}

	## Compile-time LUT spreading 8 bits of a byte into 8 bytes of a U64 (MSB -> byte 0, LSB -> byte 7)
	bit_spread_lut : List(U64)
	bit_spread_lut = {
		var $tbl = List.with_capacity(256)
		var $i = 0.U32
		while $i < 256 {
			b = $i.to_u8_wrap()
			var $p = 0.U64
			var $k = 0.U8
			while $k < 8 {
				bit = 7.U8.minus_wrap($k)
				if b.shr_zf_wrap(bit).bitwise_and(1) != 0 {
					$p = $p.bitwise_or((1.U64).shl_wrap($k.shl_wrap(3)))
				}
				$k = $k.plus_wrap(1)
			}
			$tbl = $tbl.append($p)
			$i = $i.plus_wrap(1)
		}
		$tbl
	}
}

expect Bits.make_u16(0x12, 0x34) == 0x1234
expect Bits.hi_byte(0xABCD) == 0xAB
expect Bits.lo_byte(0xABCD) == 0xCD
expect Bits.add_signed_u16(0x0100, 0xFE) == 0x00FE
expect Bits.add_signed_u16(0x0100, 0x05) == 0x0105
expect Bits.get_u8(Bits.reverse_byte_lut, 0b10110000) == 0b00001101
expect Bits.get_u64(Bits.bit_spread_lut, 0b10000001) == 0x0100000000000001
