Bitstream :: [].{
	Writer : {
		bytes : List(U8),
		acc : U64,
		bits : U8,
	}

	Reader : {
		bytes : List(U8),
		pos : U64,
		acc : U64,
		bits : U8,
	}

	writer_new : U64 -> Writer
	writer_new = |cap| { bytes: List.with_capacity(cap), acc: 0, bits: 0 }

	write_bits : Writer, U64, U8 -> Writer
	write_bits = |w, val, nbits| {
		mask = if nbits >= 64 { 0xFFFFFFFFFFFFFFFF.U64 } else { (1.U64).shl_wrap(nbits) - 1 }
		var $acc = (w.acc.shl_wrap(nbits)).bitwise_or(val.bitwise_and(mask))
		var $bits = w.bits + nbits
		var $bytes = w.bytes
		while $bits >= 8 {
			$bits = $bits - 8
			byte = ($acc.shr_wrap($bits)).bitwise_and(0xFF).to_u8_wrap()
			$bytes = List.append($bytes, byte)
		}
		rem_mask = if $bits == 0 { 0.U64 } else { (1.U64).shl_wrap($bits) - 1 }
		{ bytes: $bytes, acc: $acc.bitwise_and(rem_mask), bits: $bits }
	}

	writer_finish : Writer -> List(U8)
	writer_finish = |w| {
		if w.bits > 0 {
			pad = (w.acc.shl_wrap(8 - w.bits)).bitwise_and(0xFF).to_u8_wrap()
			List.append(w.bytes, pad)
		} else {
			w.bytes
		}
	}

	reader_new : List(U8) -> Reader
	reader_new = |bytes| { bytes, pos: 0, acc: 0, bits: 0 }

	read_bits : Reader, U8 -> (U64, Reader)
	read_bits = |r, nbits| {
		var $acc = r.acc
		var $bits = r.bits
		var $pos = r.pos
		n = List.len(r.bytes)
		while $bits < nbits {
			b = if $pos < n { (List.get(r.bytes, $pos) ?? 0).to_u64() } else { 0.U64 }
			$pos = $pos + 1
			$acc = ($acc.shl_wrap(8)).bitwise_or(b)
			$bits = $bits + 8
		}
		$bits = $bits - nbits
		mask = if nbits >= 64 { 0xFFFFFFFFFFFFFFFF.U64 } else { (1.U64).shl_wrap(nbits) - 1 }
		val = ($acc.shr_wrap($bits)).bitwise_and(mask)
		rem_mask = if $bits == 0 { 0.U64 } else { (1.U64).shl_wrap($bits) - 1 }
		(val, { bytes: r.bytes, pos: $pos, acc: $acc.bitwise_and(rem_mask), bits: $bits })
	}
}
