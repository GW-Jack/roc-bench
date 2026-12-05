Serial := {
	sb : U8,
	sc : U8,
	transferring : Bool,
	bits_shifted : U8,
	prev_div_bit : Bool,
	toggle : Bool,
	out_bytes : List(U8),
	capture_output : Bool,
}.{
	new : Bool, U16 -> Serial
	new = |capture, init_div16| Serial.{
		sb: 0x00,
		sc: 0x7E,
		transferring: False,
		bits_shifted: 0,
		prev_div_bit: init_div16.shr_zf_wrap(7).bitwise_and(1) != 0,
		toggle: False,
		out_bytes: [],
		capture_output: capture,
	}

	read_sc : Serial, Bool -> U8
	read_sc = |ser, is_cgb| {
		mask = if is_cgb { 0x7C.U8 } else { 0x7E.U8 }
		ser.sc.bitwise_or(mask)
	}

	write_sb : Serial, U8 -> Serial
	write_sb = |ser, val| { ..ser, sb: val }

	write_sc : Serial, U8, Bool, U16 -> Serial
	write_sc = |ser, val, is_cgb, div16| {
		mask = if is_cgb { 0x83.U8 } else { 0x81.U8 }
		new_sc = val.bitwise_and(mask)
		fast = is_cgb and new_sc.bitwise_and(0x02) != 0
		div_bit_idx : U8
		div_bit_idx = if fast { 2 } else { 7 }
		cur_div_bit = div16.shr_zf_wrap(div_bit_idx).bitwise_and(1) != 0
		start = new_sc.bitwise_and(0x81) == 0x81
		if start {
			new_out = if ser.capture_output { ser.out_bytes.append(ser.sb) } else { ser.out_bytes }
			{
				..ser,
				sc: new_sc,
				transferring: True,
				bits_shifted: 0,
				prev_div_bit: cur_div_bit,
				toggle: False,
				out_bytes: new_out,
			}
		} else {
			{
				..ser,
				sc: new_sc,
				transferring: False,
				bits_shifted: 0,
				prev_div_bit: cur_div_bit,
				toggle: False,
			}
		}
	}

	## Tick serial at T3 using current DIV16 (falling edge of DIV16[7], or DIV16[2] in CGB fast mode).
	## A bit shifts every 2 falling edges (512 T-cycles/bit in normal mode).
	tick_m : Serial, Bool, U16 -> (Serial, Bool)
	tick_m = |ser, is_cgb, div16| {
		if !ser.transferring {
			return (ser, False)
		}
		fast = is_cgb and ser.sc.bitwise_and(0x02) != 0
		div_bit_idx : U8
		div_bit_idx = if fast { 2 } else { 7 }
		cur_div_bit = div16.shr_zf_wrap(div_bit_idx).bitwise_and(1) != 0

		if ser.prev_div_bit and !cur_div_bit {
			next_toggle = !ser.toggle
			if !next_toggle {
				# Shift 1 bit (disconnected peer pulls in 1)
				new_sb = ser.sb.shl_wrap(1).bitwise_or(1)
				next_bits = ser.bits_shifted.plus_wrap(1)
				if next_bits >= 8 {
					return (
						{
							..ser,
							sb: new_sb,
							sc: ser.sc.bitwise_and(0x7F),
							transferring: False,
							bits_shifted: 0,
							prev_div_bit: cur_div_bit,
							toggle: False,
						},
						True,
					)
				} else {
					return (
						{
							..ser,
							sb: new_sb,
							bits_shifted: next_bits,
							prev_div_bit: cur_div_bit,
							toggle: next_toggle,
						},
						False,
					)
				}
			} else {
				return ({ ..ser, prev_div_bit: cur_div_bit, toggle: next_toggle }, False)
			}
		}

		({ ..ser, prev_div_bit: cur_div_bit }, False)
	}
}
