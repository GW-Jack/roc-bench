import Bitstream

Entropy :: [].{
	# Bit-width (category) of |v| in [0..11]
	bit_cat : I32 -> U8
	bit_cat = |v| {
		a = if v < 0 { 0 - v } else { v }
		if a == 0 {
			0
		} else {
			var $c = 0.U8
			var $t = a
			while $t > 0 {
				$t = $t.shr_wrap(1)
				$c = $c + 1
			}
			$c
		}
	}

	write_signed : Bitstream.Writer, I32 -> Bitstream.Writer
	write_signed = |w, v| {
		cat = bit_cat(v)
		w1 = Bitstream.write_bits(w, cat.to_u64(), 4)
		if cat == 0 {
			w1
		} else {
			mag = if v < 0 {
				((1.I32).shl_wrap(cat) - 1) + v
			} else {
				v
			}
			Bitstream.write_bits(w1, mag.to_u64_wrap(), cat)
		}
	}

	read_signed : Bitstream.Reader -> (I32, Bitstream.Reader)
	read_signed = |r| {
		(cat_u, r1) = Bitstream.read_bits(r, 4)
		cat = cat_u.to_u8_wrap()
		if cat == 0 {
			(0, r1)
		} else {
			(bits, r2) = Bitstream.read_bits(r1, cat)
			half = (1.U64).shl_wrap(cat - 1)
			val = if bits < half {
				(bits.to_i32_wrap()) - ((1.I32).shl_wrap(cat) - 1)
			} else {
				bits.to_i32_wrap()
			}
			(val, r2)
		}
	}

	# Encode one 64-coeff zigzag block (DC diff + AC run-length + EOB)
	encode_block : Bitstream.Writer, List(I32), I32 -> (Bitstream.Writer, I32)
	encode_block = |w0, zz, prev_dc| {
		dc = List.get(zz, 0) ?? 0
		diff = dc - prev_dc
		var $w = write_signed(w0, diff)

		var $k = 1.U64
		var $zero_run = 0.U64
		while $k < 64 {
			v = List.get(zz, $k) ?? 0
			if v == 0 {
				$zero_run = $zero_run + 1
			} else {
				while $zero_run >= 16 {
					# ZRL symbol: (run=15, cat=0)
					$w = Bitstream.write_bits($w, 15, 4)
					$w = Bitstream.write_bits($w, 0, 4)
					$zero_run = $zero_run - 16
				}
				cat = bit_cat(v)
				$w = Bitstream.write_bits($w, $zero_run, 4)
				$w = Bitstream.write_bits($w, cat.to_u64(), 4)
				mag = if v < 0 { ((1.I32).shl_wrap(cat) - 1) + v } else { v }
				$w = Bitstream.write_bits($w, mag.to_u64_wrap(), cat)
				$zero_run = 0
			}
			$k = $k + 1
		}
		if $zero_run > 0 {
			# EOB symbol: (run=0, cat=0)
			$w = Bitstream.write_bits($w, 0, 8)
		}
		($w, dc)
	}

	decode_block : Bitstream.Reader, I32 -> (List(I32), I32, Bitstream.Reader)
	decode_block = |r0, prev_dc| {
		(diff, r1) = read_signed(r0)
		dc = prev_dc + diff
		var $zz = List.repeat(0.I32, 64)
		$zz = List.set($zz, 0, dc) ?? $zz

		var $r = r1
		var $k = 1.U64
		var $done = Bool.False
		while !$done and $k < 64 {
			(run_u, r2) = Bitstream.read_bits($r, 4)
			(cat_u, r3) = Bitstream.read_bits(r2, 4)
			$r = r3
			if run_u == 0 and cat_u == 0 {
				$done = Bool.True
			} else if run_u == 15 and cat_u == 0 {
				$k = $k + 16
			} else {
				$k = $k + run_u
				cat = cat_u.to_u8_wrap()
				(bits, r4) = Bitstream.read_bits($r, cat)
				$r = r4
				half = (1.U64).shl_wrap(cat - 1)
				val = if bits < half {
					(bits.to_i32_wrap()) - ((1.I32).shl_wrap(cat) - 1)
				} else {
					bits.to_i32_wrap()
				}
				if $k < 64 {
					$zz = List.set($zz, $k, val) ?? $zz
				}
				$k = $k + 1
			}
		}
		($zz, dc, $r)
	}
}
