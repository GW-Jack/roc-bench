Timers := {
	div16 : U16,
	tima : U8,
	tma : U8,
	tac_enable : Bool,
	tac_clock : U8,
	# 0 = None, 1 = Reload (just reloaded this M-cycle), 2 = Pending (overflowed, will reload next M-cycle)
	tima_state : U8,
	last_and_result : Bool,
}.{
	new : U16 -> Timers
	new = |init_div16| {
		t = Timers.{
			div16: init_div16,
			tima: 0,
			tma: 0,
			tac_enable: False,
			tac_clock: 0,
			tima_state: 0,
			last_and_result: False,
		}
		t
	}

	read_div : Timers -> U8
	read_div = |t| t.div16.shr_zf_wrap(8).to_u8_wrap()

	read_tac : Timers -> U8
	read_tac = |t| {
		en : U8
		en = if t.tac_enable { 0x04 } else { 0x00 }
		(0xF8.U8).bitwise_or(en).bitwise_or(t.tac_clock.bitwise_and(0x03))
	}

	## Write DIV (resets internal 16-bit counter to 0; can cause falling-edge TIMA increment!)
	write_div : Timers -> Timers
	write_div = |t| set_div(t, 0)

	write_tima : Timers, U8 -> Timers
	write_tima = |t, val| {
		# Writing TIMA during Reload cycle (tima_state == 1) is ignored!
		if t.tima_state == 1 {
			t
		} else {
			# Writing TIMA during Pending cycle (tima_state == 2) cancels the reload & IRQ!
			{ ..t, tima: val, tima_state: 0 }
		}
	}

	write_tma : Timers, U8 -> Timers
	write_tma = |t, val| {
		# Writing TMA during Reload cycle (tima_state == 1) also writes TIMA!
		if t.tima_state == 1 {
			{ ..t, tma: val, tima: val }
		} else {
			{ ..t, tma: val }
		}
	}

	write_tac : Timers, U8 -> Timers
	write_tac = |t, val| {
		updated = {
			..t,
			tac_enable: val.bitwise_and(0x04) != 0,
			tac_clock: val.bitwise_and(0x03),
		}
		check_falling_edge(updated)
	}

	## Tick timers by 1 M-cycle (4 T-cycles, happens at T3 after CPU read/write).
	## Returns (updated Timers, timer_irq_raised, div_apu_falling_edge).
	tick_m : Timers, Bool -> (Timers, Bool, Bool)
	tick_m = |t, double_speed| {
		# Step 1: handle pending TIMA reload from previous M-cycle
		var $cur = t
		var $irq = False
		if $cur.tima_state == 2 {
			$cur = { ..$cur, tima: $cur.tma, tima_state: 1 }
			$irq = True
		} else if $cur.tima_state == 1 {
			$cur = { ..$cur, tima_state: 0 }
		}

		# Step 2: advance DIV16 by 4, checking falling edges for TIMA and APU DIV-APU bit
		# DIV-APU clocks on falling edge of bit 12 (normal speed) or bit 13 (double speed)
		apu_bit : U8
		apu_bit = if double_speed { 13 } else { 12 }
		old_apu = $cur.div16.shr_zf_wrap(apu_bit).bitwise_and(1) != 0
		next_div = $cur.div16.plus_wrap(4)
		new_apu = next_div.shr_zf_wrap(apu_bit).bitwise_and(1) != 0
		apu_edge = old_apu and !new_apu

		$cur = set_div($cur, next_div)
		($cur, $irq, apu_edge)
	}
}

tac_div_bit : U8 -> U8
tac_div_bit = |clk| match clk {
	0 => 9 # 4096 Hz (1024 T-cycles)
	1 => 3 # 262144 Hz (16 T-cycles)
	2 => 5 # 65536 Hz (64 T-cycles)
	_ => 7 # 16384 Hz (256 T-cycles)
}

set_div : Timers, U16 -> Timers
set_div = |t, new_div| check_falling_edge({ ..t, div16: new_div })

check_falling_edge : Timers -> Timers
check_falling_edge = |t| {
	bit = tac_div_bit(t.tac_clock)
	div_bit = t.div16.shr_zf_wrap(bit).bitwise_and(1) != 0
	and_res = div_bit and t.tac_enable
	if t.last_and_result and !and_res {
		next_tima = t.tima.plus_wrap(1)
		next_state = if next_tima == 0 { 2.U8 } else { t.tima_state }
		{ ..t, tima: next_tima, tima_state: next_state, last_and_result: and_res }
	} else {
		{ ..t, last_and_result: and_res }
	}
}

expect {
	var $t = Timers.new(0)
	$t = Timers.write_tac($t, 0x05) # enable, 262144 Hz (bit 3 -> every 4 M-cycles)
	var $irq_count = 0.U32
	var $i = 0.U32
	while $i < 4 {
		(nt, irq, _) = Timers.tick_m($t, False)
		$t = nt
		if irq { $irq_count = $irq_count.plus_wrap(1) }
		$i = $i.plus_wrap(1)
	}
	$t.tima == 1 and $irq_count == 0
}
