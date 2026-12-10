import Bits

Apu := {
	enabled : Bool,
	apu_clock : U8,
	prev_div_edge_bit : Bool,
	div_apu : U8,
	div_apu_bit_selector : U8,
	# Delayed write (flushed at next even T-cycle)
	pending_addr : U16,
	pending_val : U8,
	# Registers NR10..NR51
	nr10_pace : U8,
	nr10_dir : Bool,
	nr10_step : U8,
	nr11_duty : U8,
	nr11_init_len : U8,
	nr12_init_vol : U8,
	nr12_dir : Bool,
	nr12_pace : U8,
	nr13_per_lo : U8,
	nr14_trig : Bool,
	nr14_len_en : Bool,
	nr14_per_hi : U8,
	nr21_duty : U8,
	nr21_init_len : U8,
	nr22_init_vol : U8,
	nr22_dir : Bool,
	nr22_pace : U8,
	nr23_per_lo : U8,
	nr24_trig : Bool,
	nr24_len_en : Bool,
	nr24_per_hi : U8,
	nr30_dac : Bool,
	nr31_init_len : U8,
	nr32_vol : U8,
	nr33_per_lo : U8,
	nr34_trig : Bool,
	nr34_len_en : Bool,
	nr34_per_hi : U8,
	nr41_init_len : U8,
	nr42_init_vol : U8,
	nr42_dir : Bool,
	nr42_pace : U8,
	nr43_shift : U8,
	nr43_width : Bool,
	nr43_div : U8,
	nr44_trig : Bool,
	nr44_len_en : Bool,
	nr50 : U8,
	nr51 : U8,
	wave_ram : List(U8),
	# Channel active flags (NR52 bits 0..3)
	ch1_on : Bool,
	ch2_on : Bool,
	ch3_on : Bool,
	ch4_on : Bool,
	# Channel 1 state
	ch1_dac : Bool,
	ch1_vol : U8,
	ch1_len : U16,
	ch1_trig_delay : U8,
	ch1_out : Bool,
	ch1_just_sampled : Bool,
	ch1_tick_edge : Bool,
	ch1_wave_pos : U8,
	ch1_wave_timer : U16,
	ch1_wave_duty : U8,
	ch1_env_dir : Bool,
	ch1_env_cnt : U8,
	ch1_env_reloaded : Bool,
	ch1_env_pending : Bool,
	ch1_sw_pace_cnt : U8,
	ch1_sw_period : U16,
	ch1_sw_inc : U16,
	ch1_sw_restart_cnt : U8,
	ch1_sw_rel_cnt : U8,
	ch1_sw_rel_reloaded : Bool,
	ch1_sw_rel_reload : Bool,
	ch1_sw_rec_target : U8,
	ch1_sw_rec_trig_cnt : U8,
	ch1_sw_rec_cnt : U8,
	ch1_sw_rec_instant : Bool,
	ch1_sw_rec_inc : U16,
	ch1_sw_rec_from_trig : Bool,
	# Channel 2 state
	ch2_dac : Bool,
	ch2_vol : U8,
	ch2_len : U16,
	ch2_trig_delay : U8,
	ch2_out : Bool,
	ch2_just_sampled : Bool,
	ch2_tick_edge : Bool,
	ch2_wave_pos : U8,
	ch2_wave_timer : U16,
	ch2_wave_duty : U8,
	ch2_env_dir : Bool,
	ch2_env_cnt : U8,
	ch2_env_reloaded : Bool,
	ch2_env_pending : Bool,
	# Channel 3 state
	ch3_len : U16,
	ch3_sample : U8,
	ch3_trig_delay : U8,
	ch3_out : U8,
	ch3_just_sampled : Bool,
	ch3_pos_byte : U8,
	ch3_pos_low : Bool,
	ch3_wave_timer : U16,
	# Channel 4 state
	ch4_dac : Bool,
	ch4_vol : U8,
	ch4_len : U16,
	ch4_trig_delay : U8,
	ch4_env_dir : Bool,
	ch4_env_cnt : U8,
	ch4_env_reloaded : Bool,
	ch4_env_pending : Bool,
	ch4_lfsr : U16,
	ch4_div_cnt : U8,
	ch4_shift_cnt : U16,
	ch4_div : U8,
	ch4_shift : U8,
	ch4_width : Bool,
	# Audio output sampling (44100 Hz) + DC-blocking HPF
	sample_accum : U32,
	hpf_left : F64,
	hpf_right : F64,
	samples : List(I16),
	generate_audio : Bool,
}.{
	new : Bool, Bool -> Apu
	new = |is_cgb, generate_audio| {
		init_wave : List(U8)
		init_wave = if is_cgb {
			[
				0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF,
				0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF,
			]
		} else {
			List.repeat(0x00.U8, 16)
		}
		Apu.{
			enabled: True,
			apu_clock: 1,
			prev_div_edge_bit: is_cgb,
			div_apu: if is_cgb { 1 } else { 18 },
			div_apu_bit_selector: 4,
			pending_addr: 0,
			pending_val: 0,
			nr10_pace: 0,
			nr10_dir: False,
			nr10_step: 0,
			nr11_duty: 2,
			nr11_init_len: 0,
			nr12_init_vol: 15,
			nr12_dir: False,
			nr12_pace: 3,
			nr13_per_lo: 0xC1,
			nr14_trig: True,
			nr14_len_en: False,
			nr14_per_hi: 7,
			nr21_duty: 0,
			nr21_init_len: 0,
			nr22_init_vol: 0,
			nr22_dir: False,
			nr22_pace: 0,
			nr23_per_lo: 0,
			nr24_trig: False,
			nr24_len_en: False,
			nr24_per_hi: 0,
			nr30_dac: False,
			nr31_init_len: 0,
			nr32_vol: 0,
			nr33_per_lo: 0,
			nr34_trig: False,
			nr34_len_en: False,
			nr34_per_hi: 0,
			nr41_init_len: 0,
			nr42_init_vol: 0,
			nr42_dir: False,
			nr42_pace: 0,
			nr43_shift: 0,
			nr43_width: False,
			nr43_div: 0,
			nr44_trig: False,
			nr44_len_en: False,
			nr50: 0x77,
			nr51: 0xF3,
			wave_ram: init_wave,
			ch1_on: True,
			ch2_on: False,
			ch3_on: False,
			ch4_on: False,
			ch1_dac: True,
			ch1_vol: 0,
			ch1_len: 64,
			ch1_trig_delay: 0,
			ch1_out: False,
			ch1_just_sampled: False,
			ch1_tick_edge: True,
			ch1_wave_pos: 2,
			ch1_wave_timer: 2041,
			ch1_wave_duty: 2,
			ch1_env_dir: False,
			ch1_env_cnt: 1,
			ch1_env_reloaded: False,
			ch1_env_pending: False,
			ch1_sw_pace_cnt: 0x5D,
			ch1_sw_period: 0,
			ch1_sw_inc: 0,
			ch1_sw_restart_cnt: 0,
			ch1_sw_rel_cnt: 0,
			ch1_sw_rel_reloaded: False,
			ch1_sw_rel_reload: False,
			ch1_sw_rec_target: 0,
			ch1_sw_rec_trig_cnt: 0,
			ch1_sw_rec_cnt: 0,
			ch1_sw_rec_instant: False,
			ch1_sw_rec_inc: 0,
			ch1_sw_rec_from_trig: True,
			ch2_dac: False,
			ch2_vol: 0,
			ch2_len: 0,
			ch2_trig_delay: 0,
			ch2_out: False,
			ch2_just_sampled: False,
			ch2_tick_edge: True,
			ch2_wave_pos: 0,
			ch2_wave_timer: 0,
			ch2_wave_duty: 0,
			ch2_env_dir: False,
			ch2_env_cnt: 0,
			ch2_env_reloaded: False,
			ch2_env_pending: False,
			ch3_len: 0,
			ch3_sample: 0,
			ch3_trig_delay: 0,
			ch3_out: 0,
			ch3_just_sampled: False,
			ch3_pos_byte: 0,
			ch3_pos_low: False,
			ch3_wave_timer: 0,
			ch4_dac: False,
			ch4_vol: 0,
			ch4_len: 0,
			ch4_trig_delay: 0,
			ch4_env_dir: False,
			ch4_env_cnt: 0,
			ch4_env_reloaded: False,
			ch4_env_pending: False,
			ch4_lfsr: 0,
			ch4_div_cnt: 0,
			ch4_shift_cnt: 0,
			ch4_div: 0,
			ch4_shift: 0,
			ch4_width: False,
			sample_accum: 0,
			hpf_left: 0.0,
			hpf_right: 0.0,
			samples: List.with_capacity(2048),
			generate_audio,
		}
	}

	read_reg : Apu, U16, Bool -> U8
	read_reg = |apu, addr, is_cgb| match addr {
		0xFF10 => {
			dir : U8
			dir = if apu.nr10_dir { 0x08 } else { 0x00 }
			(0x80.U8).bitwise_or(apu.nr10_pace.shl_wrap(4)).bitwise_or(dir).bitwise_or(apu.nr10_step)
		}
		0xFF11 => (0x3F.U8).bitwise_or(apu.nr11_duty.shl_wrap(6))
		0xFF12 => {
			dir : U8
			dir = if apu.nr12_dir { 0x08 } else { 0x00 }
			apu.nr12_init_vol.shl_wrap(4).bitwise_or(dir).bitwise_or(apu.nr12_pace)
		}
		0xFF13 => 0xFF
		0xFF14 => (0xBF.U8).bitwise_or(if apu.nr14_len_en { 0x40 } else { 0x00 })
		0xFF15 => 0xFF
		0xFF16 => (0x3F.U8).bitwise_or(apu.nr21_duty.shl_wrap(6))
		0xFF17 => {
			dir : U8
			dir = if apu.nr22_dir { 0x08 } else { 0x00 }
			apu.nr22_init_vol.shl_wrap(4).bitwise_or(dir).bitwise_or(apu.nr22_pace)
		}
		0xFF18 => 0xFF
		0xFF19 => (0xBF.U8).bitwise_or(if apu.nr24_len_en { 0x40 } else { 0x00 })
		0xFF1A => (0x7F.U8).bitwise_or(if apu.nr30_dac { 0x80 } else { 0x00 })
		0xFF1B => 0xFF
		0xFF1C => (0x9F.U8).bitwise_or(apu.nr32_vol.shl_wrap(5))
		0xFF1D => 0xFF
		0xFF1E => (0xBF.U8).bitwise_or(if apu.nr34_len_en { 0x40 } else { 0x00 })
		0xFF1F => 0xFF
		0xFF20 => 0xFF
		0xFF21 => {
			dir : U8
			dir = if apu.nr42_dir { 0x08 } else { 0x00 }
			apu.nr42_init_vol.shl_wrap(4).bitwise_or(dir).bitwise_or(apu.nr42_pace)
		}
		0xFF22 => {
			w : U8
			w = if apu.nr43_width { 0x08 } else { 0x00 }
			apu.nr43_shift.shl_wrap(4).bitwise_or(w).bitwise_or(apu.nr43_div)
		}
		0xFF23 => (0xBF.U8).bitwise_or(if apu.nr44_len_en { 0x40 } else { 0x00 })
		0xFF24 => apu.nr50
		0xFF25 => apu.nr51
		0xFF26 => {
			b7 : U8
			b7 = if apu.enabled { 0x80 } else { 0x00 }
			b3 : U8
			b3 = if apu.ch4_on { 0x08 } else { 0x00 }
			b2 : U8
			b2 = if apu.ch3_on { 0x04 } else { 0x00 }
			b1 : U8
			b1 = if apu.ch2_on { 0x02 } else { 0x00 }
			b0 : U8
			b0 = if apu.ch1_on { 0x01 } else { 0x00 }
			(0x70.U8).bitwise_or(b7).bitwise_or(b3).bitwise_or(b2).bitwise_or(b1).bitwise_or(b0)
		}
		_ => {
			if addr >= 0xFF30 and addr <= 0xFF3F {
				if !apu.ch3_on {
					Bits.get_u8(apu.wave_ram, addr.minus_wrap(0xFF30).to_u64())
				} else if is_cgb or apu.ch3_just_sampled {
					Bits.get_u8(apu.wave_ram, apu.ch3_pos_byte.to_u64())
				} else {
					0xFF
				}
			} else {
				0xFF
			}
		}
	}

	## Queue register or wave RAM write (flushed at next even T-cycle)
	write_reg : Apu, U16, U8 -> Apu
	write_reg = |apu, addr, val| { ..apu, pending_addr: addr, pending_val: val }

	read_pcm12 : Apu -> U8
	read_pcm12 = |apu| {
		c1 = ch1_digital_out(apu)
		c2 = ch2_digital_out(apu)
		c2.shl_wrap(4).bitwise_or(c1)
	}

	read_pcm34 : Apu -> U8
	read_pcm34 = |apu| {
		c3 = ch3_digital_out(apu)
		c4 = ch4_digital_out(apu)
		c4.shl_wrap(4).bitwise_or(c3)
	}

	## Even T-cycle (T0 and T2): flush pending write, tick CH1/CH2/CH4, advance apu_clock, sample audio
	tick_even : Apu, Bool, Bool, U16 -> Apu
	tick_even = |apu, is_cgb, double_speed, pc| {
		if !apu.enabled and apu.pending_addr == 0 and !apu.generate_audio {
			return apu
		}
		var $a = if apu.pending_addr != 0 {
			a1 = apply_write(apu, apu.pending_addr, apu.pending_val, is_cgb, double_speed, pc)
			{ ..a1, pending_addr: 0 }
		} else {
			apu
		}

		if $a.enabled {
			if !$a.ch1_on and !$a.ch2_on and !$a.ch4_on {
				$a = {
					..$a,
					ch1_just_sampled: False,
					ch2_just_sampled: False,
					ch1_tick_edge: !$a.ch1_tick_edge,
					ch2_tick_edge: !$a.ch2_tick_edge,
					apu_clock: $a.apu_clock.plus_wrap(1).bitwise_and(3),
				}
			} else {
				$a = tick_ch1($a)
				$a = tick_ch2($a)
				$a = tick_ch4($a)
				$a = { ..$a, apu_clock: $a.apu_clock.plus_wrap(1).bitwise_and(3) }
			}
		}

		if $a.generate_audio {
			tick_sampler($a)
		} else {
			$a
		}
	}

	## Odd T-cycle (T1 and T3): tick sweep recalc/reload, env update, DIV-APU, CH3, sample audio
	tick_odd : Apu, U8, Bool, Bool, Bool -> Apu
	tick_odd = |apu, div_reg, is_cgb, double_speed, block_timers| {
		if !apu.enabled and !apu.generate_audio {
			return apu
		}
		var $a = apu
		if $a.enabled {
			$a = tick_period_sweep_recalc($a, is_cgb)
			$a = tick_period_sweep_reload($a)
			$a = handle_env_updates($a)
			$a = tick_div_apu($a, div_reg, is_cgb, double_speed, block_timers)
			$a = tick_ch3($a, is_cgb)
		}

		if $a.generate_audio {
			tick_sampler($a)
		} else {
			$a
		}
	}

	## Combined single-speed M-cycle APU tick (T0 + T1 + T2 + T3) with fast paths for off, silent, and active CH1-CH3!
	tick_m_ss : Apu, U8, U8, Bool, U16 -> Apu
	tick_m_ss = |apu, div0, div1, is_cgb, pc| {
		if !apu.enabled and apu.pending_addr == 0 and !apu.generate_audio {
			return apu
		}
		if apu.enabled and apu.pending_addr == 0 and !apu.generate_audio and !apu.ch4_on {
			b0 = div0.shr_zf_wrap(4).bitwise_and(1) != 0
			b1 = div1.shr_zf_wrap(4).bitwise_and(1) != 0
			if b0 == apu.prev_div_edge_bit and b1 == apu.prev_div_edge_bit and apu.div_apu_bit_selector == 4 {
				no_pend = !apu.ch1_sw_rec_instant and apu.ch1_sw_restart_cnt == 0 and apu.ch1_sw_rel_cnt == 0 and apu.ch1_sw_rec_cnt == 0 and apu.ch1_sw_rec_trig_cnt >= apu.ch1_sw_rec_target and !apu.ch1_env_pending and !apu.ch2_env_pending and !apu.ch4_env_pending
				if no_pend {
					# Fast path A: all 4 channels off
					if !apu.ch1_on and !apu.ch2_on and !apu.ch3_on and !apu.ch1_just_sampled and !apu.ch2_just_sampled and !apu.ch3_just_sampled {
						return { ..apu, apu_clock: apu.apu_clock.bitwise_xor(2) }
					}
					# Fast path B: CH1/CH2/CH3 active (e.g. post-boot CH1 chime!) with timers not wrapping this M-cycle!
					# Over 4 T-cycles (2 even + 2 odd): CH1/CH2 tick_edge flips twice (1 timer increment each), CH3 ticks twice (+2).
					c1_ok = !apu.ch1_on or (apu.ch1_trig_delay == 0 and apu.ch1_wave_timer < 2047)
					c2_ok = !apu.ch2_on or (apu.ch2_trig_delay == 0 and apu.ch2_wave_timer < 2047)
					c3_ok = !apu.ch3_on or (apu.ch3_trig_delay == 0 and apu.ch3_wave_timer < 2046)
					if c1_ok and c2_ok and c3_ok {
						return {
							..apu,
							apu_clock: apu.apu_clock.bitwise_xor(2),
							ch1_wave_timer: if apu.ch1_on { apu.ch1_wave_timer.plus_wrap(1) } else { apu.ch1_wave_timer },
							ch1_wave_duty: if apu.ch1_on { apu.nr11_duty } else { apu.ch1_wave_duty },
							ch1_just_sampled: False,
							ch2_wave_timer: if apu.ch2_on { apu.ch2_wave_timer.plus_wrap(1) } else { apu.ch2_wave_timer },
							ch2_wave_duty: if apu.ch2_on { apu.nr21_duty } else { apu.ch2_wave_duty },
							ch2_just_sampled: False,
							ch3_wave_timer: if apu.ch3_on { apu.ch3_wave_timer.plus_wrap(2) } else { apu.ch3_wave_timer },
							ch3_just_sampled: if is_cgb { apu.ch3_just_sampled } else { False },
						}
					}
				}
			}
		}
		a0 = Apu.tick_even(apu, is_cgb, False, pc)
		a1 = Apu.tick_odd(a0, div0, is_cgb, False, False)
		a2 = Apu.tick_even(a1, is_cgb, False, pc)
		Apu.tick_odd(a2, div1, is_cgb, False, False)
	}

	## Combined double-speed M-cycle APU tick (T0 + T1) with fast path for silent/off APU!
	tick_m_ds : Apu, U8, Bool, U16 -> Apu
	tick_m_ds = |apu, div1, is_cgb, pc| {
		if !apu.enabled and apu.pending_addr == 0 and !apu.generate_audio {
			return apu
		}
		a0 = Apu.tick_even(apu, is_cgb, True, pc)
		Apu.tick_odd(a0, div1, is_cgb, True, False)
	}
}

## Square wave duty pattern bitmasks (bit `pos` for pos 0..7)
square_wave_sample : U8, U8 -> Bool
square_wave_sample = |duty, pos| {
	mask : U8
	mask = match duty {
		0 => 0x80 # {0,0,0,0,0,0,0,1} 12.5%
		1 => 0x81 # {1,0,0,0,0,0,0,1} 25.0%
		2 => 0xE1 # {1,0,0,0,0,1,1,1} 50.0%
		_ => 0x7E # {0,1,1,1,1,1,1,0} 75.0%
	}
	mask.shr_zf_wrap(pos).bitwise_and(1) != 0
}

## Compile-time LUT for NRx2 zombie-mode volume glitch (512 entries)
nrx2_glitch_lut : List(U8)
nrx2_glitch_lut = {
	inc_table = [
		1.U8, 1, 1, 1, 0, 1, 0, 1, 1, 0, 1, 0, 1, 0, 1, 0,
		0, 0, 1, 1, 15, 0, 0, 1, 0, 15, 1, 0, 0, 15, 1, 0,
	]
	var $tbl = List.with_capacity(512)
	var $idx = 0.U64
	while $idx < 512 {
		key = $idx.shr_zf_wrap(4)
		cur_vol = $idx.bitwise_and(0x0F).to_u8_wrap()
		prev_vol_nz = key.shr_zf_wrap(4).bitwise_and(1) != 0
		prev_dir = key.shr_zf_wrap(1).bitwise_and(1) != 0
		new_dir = key.bitwise_and(1) != 0
		negate = if prev_vol_nz { prev_dir != new_dir } else { !new_dir }
		inc = Bits.get_u8(inc_table, key)
		base = if negate { cur_vol.bitwise_not() } else { cur_vol }
		$tbl = $tbl.append(base.plus_wrap(inc).bitwise_and(0x0F))
		$idx = $idx.plus_wrap(1)
	}
	$tbl
}

lookup_nrx2_glitch : Bool, Bool, Bool, Bool, Bool, U8 -> U8
lookup_nrx2_glitch = |prev_vol_nz, prev_sw_nz, new_sw_nz, prev_dir, new_dir, cur_vol| {
	k4 : U64
	k4 = if prev_vol_nz { 256 } else { 0 }
	k3 : U64
	k3 = if prev_sw_nz { 128 } else { 0 }
	k2 : U64
	k2 = if new_sw_nz { 64 } else { 0 }
	k1 : U64
	k1 = if prev_dir { 32 } else { 0 }
	k0 : U64
	k0 = if new_dir { 16 } else { 0 }
	idx = k4.bitwise_or(k3).bitwise_or(k2).bitwise_or(k1).bitwise_or(k0).bitwise_or(cur_vol.bitwise_and(0x0F).to_u64())
	Bits.get_u8(nrx2_glitch_lut, idx)
}

ch1_digital_out : Apu -> U8
ch1_digital_out = |apu| {
	if apu.ch1_on and apu.ch1_out { apu.ch1_vol } else { 0 }
}

ch2_digital_out : Apu -> U8
ch2_digital_out = |apu| {
	if apu.ch2_on and apu.ch2_out { apu.ch2_vol } else { 0 }
}

ch3_digital_out : Apu -> U8
ch3_digital_out = |apu| {
	if apu.ch3_on {
		match apu.nr32_vol {
			1 => apu.ch3_out
			2 => apu.ch3_out.shr_zf_wrap(1)
			3 => apu.ch3_out.shr_zf_wrap(2)
			_ => 0
		}
	} else {
		0
	}
}

ch4_digital_out : Apu -> U8
ch4_digital_out = |apu| {
	if apu.ch4_on and apu.ch4_lfsr.bitwise_and(1) != 0 { apu.ch4_vol } else { 0 }
}

ch1_period : Apu -> U16
ch1_period = |apu| apu.nr14_per_hi.to_u16().shl_wrap(8).bitwise_or(apu.nr13_per_lo.to_u16())

ch2_period : Apu -> U16
ch2_period = |apu| apu.nr24_per_hi.to_u16().shl_wrap(8).bitwise_or(apu.nr23_per_lo.to_u16())

ch3_period : Apu -> U16
ch3_period = |apu| apu.nr34_per_hi.to_u16().shl_wrap(8).bitwise_or(apu.nr33_per_lo.to_u16())

compute_sweep_signed_inc : Apu -> U16
compute_sweep_signed_inc = |apu| {
	if apu.nr10_dir {
		apu.ch1_sw_inc.bitwise_xor(0x07FF)
	} else {
		apu.ch1_sw_inc
	}
}

compute_next_sweep_period : Apu, U16, Bool -> U16
compute_next_sweep_period = |apu, signed_inc, comp_bit| {
	cb : U16
	cb = if comp_bit { 1 } else { 0 }
	apu.ch1_sw_period.plus_wrap(signed_inc).plus_wrap(cb)
}

tick_ch1 : Apu -> Apu
tick_ch1 = |apu| {
	next_edge = !apu.ch1_tick_edge
	if apu.ch1_on and next_edge {
		if apu.ch1_trig_delay == 0 {
			nt = apu.ch1_wave_timer.plus_wrap(1)
			if nt == 2048 {
				npos = apu.ch1_wave_pos.plus_wrap(1).bitwise_and(7)
				nout = square_wave_sample(apu.ch1_wave_duty, npos)
				{
					..apu,
					ch1_just_sampled: True,
					ch1_tick_edge: next_edge,
					ch1_wave_pos: npos,
					ch1_out: nout,
					ch1_wave_timer: ch1_period(apu),
					ch1_wave_duty: apu.nr11_duty,
				}
			} else {
				{
					..apu,
					ch1_just_sampled: False,
					ch1_tick_edge: next_edge,
					ch1_wave_timer: nt,
					ch1_wave_duty: apu.nr11_duty,
				}
			}
		} else {
			{
				..apu,
				ch1_just_sampled: False,
				ch1_tick_edge: next_edge,
				ch1_trig_delay: apu.ch1_trig_delay.minus_wrap(1),
				ch1_wave_duty: apu.nr11_duty,
			}
		}
	} else {
		{ ..apu, ch1_just_sampled: False, ch1_tick_edge: next_edge }
	}
}

tick_ch2 : Apu -> Apu
tick_ch2 = |apu| {
	next_edge = !apu.ch2_tick_edge
	if apu.ch2_on and next_edge {
		if apu.ch2_trig_delay == 0 {
			nt = apu.ch2_wave_timer.plus_wrap(1)
			if nt == 2048 {
				npos = apu.ch2_wave_pos.plus_wrap(1).bitwise_and(7)
				nout = square_wave_sample(apu.ch2_wave_duty, npos)
				{
					..apu,
					ch2_just_sampled: True,
					ch2_tick_edge: next_edge,
					ch2_wave_pos: npos,
					ch2_out: nout,
					ch2_wave_timer: ch2_period(apu),
					ch2_wave_duty: apu.nr21_duty,
				}
			} else {
				{
					..apu,
					ch2_just_sampled: False,
					ch2_tick_edge: next_edge,
					ch2_wave_timer: nt,
					ch2_wave_duty: apu.nr21_duty,
				}
			}
		} else {
			{
				..apu,
				ch2_just_sampled: False,
				ch2_tick_edge: next_edge,
				ch2_trig_delay: apu.ch2_trig_delay.minus_wrap(1),
				ch2_wave_duty: apu.nr21_duty,
			}
		}
	} else {
		{ ..apu, ch2_just_sampled: False, ch2_tick_edge: next_edge }
	}
}

tick_ch3 : Apu, Bool -> Apu
tick_ch3 = |apu, is_cgb| {
	if !apu.ch3_on {
		if is_cgb or !apu.ch3_just_sampled {
			return apu
		} else {
			return { ..apu, ch3_just_sampled: False }
		}
	}
	var $a = if is_cgb or !apu.ch3_just_sampled { apu } else { { ..apu, ch3_just_sampled: False } }
	if $a.ch3_trig_delay == 0 {
		nt = $a.ch3_wave_timer.plus_wrap(1)
		if nt == 2048 {
			(nbyte, nlow) = if $a.ch3_pos_low {
				($a.ch3_pos_byte.plus_wrap(1).bitwise_and(15), False)
			} else {
				($a.ch3_pos_byte, True)
			}
			sample = Bits.get_u8($a.wave_ram, nbyte.to_u64())
			dout = if nlow { sample.bitwise_and(0x0F) } else { sample.shr_zf_wrap(4) }
			$a = {
				..$a,
				ch3_pos_byte: nbyte,
				ch3_pos_low: nlow,
				ch3_sample: sample,
				ch3_out: dout,
				ch3_wave_timer: ch3_period($a),
				ch3_just_sampled: if is_cgb { $a.ch3_just_sampled } else { True },
			}
		} else {
			$a = { ..$a, ch3_wave_timer: nt }
		}
	} else {
		$a = { ..$a, ch3_trig_delay: $a.ch3_trig_delay.minus_wrap(1) }
	}
	$a
}

step_lfsr : U16, Bool -> U16
step_lfsr = |lfsr, width| {
	b0 = lfsr.bitwise_and(1)
	b1 = lfsr.shr_zf_wrap(1).bitwise_and(1)
	xnor_bit = b0.bitwise_xor(b1).bitwise_xor(1)
	v1 = if xnor_bit != 0 {
		lfsr.bitwise_or(0x8000)
	} else {
		lfsr.bitwise_and(0x7FFF)
	}
	v2 = if width {
		if xnor_bit != 0 {
			v1.bitwise_or(0x0080)
		} else {
			v1.bitwise_and(0xFF7F)
		}
	} else {
		v1
	}
	v2.shr_zf_wrap(1)
}

test_shift_bit : U16, U8 -> Bool
test_shift_bit = |counter, shift| {
	if shift >= 16 {
		False
	} else {
		counter.shr_zf_wrap(shift).bitwise_and(1) != 0
	}
}

tick_ch4 : Apu -> Apu
tick_ch4 = |apu| {
	if !apu.ch4_on {
		return apu
	}
	var $a = apu
	if $a.ch4_trig_delay == 0 {
		if $a.apu_clock == 2 or ($a.apu_clock == 0 and $a.ch4_div == 0) {
			ndiv_cnt = $a.ch4_div_cnt.minus_wrap(1).bitwise_and(0x0F)
			if ndiv_cnt == 0 {
				prev_bit = test_shift_bit($a.ch4_shift_cnt, $a.ch4_shift)
				nshift_cnt = $a.ch4_shift_cnt.plus_wrap(1).bitwise_and(0x3FFF)
				new_bit = test_shift_bit(nshift_cnt, $a.ch4_shift)
				nlfsr = if !prev_bit and new_bit {
					step_lfsr($a.ch4_lfsr, $a.ch4_width)
				} else {
					$a.ch4_lfsr
				}
				reload_div_cnt : U8
				reload_div_cnt = if $a.nr43_div > 0 { $a.nr43_div } else { 1 }
				$a = {
					..$a,
					ch4_div_cnt: reload_div_cnt,
					ch4_shift_cnt: nshift_cnt,
					ch4_lfsr: nlfsr,
					ch4_div: $a.nr43_div,
					ch4_shift: $a.nr43_shift,
					ch4_width: $a.nr43_width,
				}
			} else {
				$a = {
					..$a,
					ch4_div_cnt: ndiv_cnt,
					ch4_shift: $a.nr43_shift,
					ch4_width: $a.nr43_width,
				}
			}
		} else {
			$a = { ..$a, ch4_shift: $a.nr43_shift, ch4_width: $a.nr43_width }
		}
	} else {
		ndelay = if $a.apu_clock == 0 or $a.apu_clock == 2 {
			$a.ch4_trig_delay.minus_wrap(1)
		} else {
			$a.ch4_trig_delay
		}
		$a = {
			..$a,
			ch4_trig_delay: ndelay,
			ch4_shift: $a.nr43_shift,
			ch4_width: $a.nr43_width,
		}
	}
	$a
}

tick_div_apu : Apu, U8, Bool, Bool, Bool -> Apu
tick_div_apu = |apu, div_reg, is_cgb, double_speed, block_timers| {
	bit_sel : U8
	bit_sel = if is_cgb {
		if !block_timers {
			if double_speed { 5 } else { 4 }
		} else {
			apu.div_apu_bit_selector
		}
	} else {
		4
	}
	div_edge_bit = div_reg.shr_zf_wrap(bit_sel).bitwise_and(1) != 0
	if div_edge_bit == apu.prev_div_edge_bit and bit_sel == apu.div_apu_bit_selector {
		return apu
	}
	var $a = if bit_sel == apu.div_apu_bit_selector { apu } else { { ..apu, div_apu_bit_selector: bit_sel } }

	if $a.prev_div_edge_bit and !div_edge_bit {
		ndiv_apu = $a.div_apu.plus_wrap(1)
		$a = { ..$a, div_apu: ndiv_apu }
		if ndiv_apu.bitwise_and(1) == 0 {
			# Length timers (256 Hz)
			$a = tick_all_lengths($a)
			if ndiv_apu.bitwise_and(3) == 0 {
				# CH1 period sweep (128 Hz)
				$a = tick_period_sweep($a)
				if ndiv_apu.bitwise_and(7) == 0 {
					# Volume envelopes (64 Hz)
					$a = tick_all_envelopes($a)
				}
			}
		}
		$a = tick_all_env_reloaded($a)
	} else if !$a.prev_div_edge_bit and div_edge_bit {
		$a = tick_all_env_reload($a)
	}

	{ ..$a, prev_div_edge_bit: div_edge_bit }
}

tick_all_lengths : Apu -> Apu
tick_all_lengths = |apu| {
	(c1_len, c1_on) = if apu.nr14_len_en and apu.ch1_len > 0 {
		nl = apu.ch1_len.minus_wrap(1)
		(nl, if nl == 0 { False } else { apu.ch1_on })
	} else {
		(apu.ch1_len, apu.ch1_on)
	}
	(c2_len, c2_on) = if apu.nr24_len_en and apu.ch2_len > 0 {
		nl = apu.ch2_len.minus_wrap(1)
		(nl, if nl == 0 { False } else { apu.ch2_on })
	} else {
		(apu.ch2_len, apu.ch2_on)
	}
	(c3_len, c3_on) = if apu.nr34_len_en and apu.ch3_len > 0 {
		nl = apu.ch3_len.minus_wrap(1)
		(nl, if nl == 0 { False } else { apu.ch3_on })
	} else {
		(apu.ch3_len, apu.ch3_on)
	}
	(c4_len, c4_on) = if apu.nr44_len_en and apu.ch4_len > 0 {
		nl = apu.ch4_len.minus_wrap(1)
		(nl, if nl == 0 { False } else { apu.ch4_on })
	} else {
		(apu.ch4_len, apu.ch4_on)
	}
	{
		..apu,
		ch1_len: c1_len, ch1_on: c1_on,
		ch2_len: c2_len, ch2_on: c2_on,
		ch3_len: c3_len, ch3_on: c3_on,
		ch4_len: c4_len, ch4_on: c4_on,
	}
}

tick_all_envelopes : Apu -> Apu
tick_all_envelopes = |apu| {
	c1_cnt = if apu.ch1_on and !apu.ch1_env_reloaded { apu.ch1_env_cnt.minus_wrap(1).bitwise_and(7) } else { apu.ch1_env_cnt }
	c2_cnt = if apu.ch2_on and !apu.ch2_env_reloaded { apu.ch2_env_cnt.minus_wrap(1).bitwise_and(7) } else { apu.ch2_env_cnt }
	c4_cnt = if apu.ch4_on and !apu.ch4_env_reloaded { apu.ch4_env_cnt.minus_wrap(1).bitwise_and(7) } else { apu.ch4_env_cnt }
	{ ..apu, ch1_env_cnt: c1_cnt, ch2_env_cnt: c2_cnt, ch4_env_cnt: c4_cnt }
}

tick_all_env_reloaded : Apu -> Apu
tick_all_env_reloaded = |apu| {
	(c1_r, c1_p) = if apu.ch1_env_reloaded { (False, True) } else { (False, apu.ch1_env_pending) }
	(c2_r, c2_p) = if apu.ch2_env_reloaded { (False, True) } else { (False, apu.ch2_env_pending) }
	(c4_r, c4_p) = if apu.ch4_env_reloaded { (False, True) } else { (False, apu.ch4_env_pending) }
	{
		..apu,
		ch1_env_reloaded: c1_r, ch1_env_pending: c1_p,
		ch2_env_reloaded: c2_r, ch2_env_pending: c2_p,
		ch4_env_reloaded: c4_r, ch4_env_pending: c4_p,
	}
}

tick_all_env_reload : Apu -> Apu
tick_all_env_reload = |apu| {
	(c1_c, c1_r) = if apu.ch1_env_cnt == 0 {
		(apu.nr12_pace, apu.nr12_pace != 0)
	} else {
		(apu.ch1_env_cnt, apu.ch1_env_reloaded)
	}
	(c2_c, c2_r) = if apu.ch2_env_cnt == 0 {
		(apu.nr22_pace, apu.nr22_pace != 0)
	} else {
		(apu.ch2_env_cnt, apu.ch2_env_reloaded)
	}
	(c4_c, c4_r) = if apu.ch4_env_cnt == 0 {
		(apu.nr42_pace, apu.nr42_pace != 0)
	} else {
		(apu.ch4_env_cnt, apu.ch4_env_reloaded)
	}
	{
		..apu,
		ch1_env_cnt: c1_c, ch1_env_reloaded: c1_r,
		ch2_env_cnt: c2_c, ch2_env_reloaded: c2_r,
		ch4_env_cnt: c4_c, ch4_env_reloaded: c4_r,
	}
}

handle_env_updates : Apu -> Apu
handle_env_updates = |apu| {
	if !apu.ch1_env_pending and !apu.ch2_env_pending and !apu.ch4_env_pending {
		return apu
	}
	c1_vol = if apu.ch1_env_pending {
		if apu.nr12_dir {
			if apu.ch1_vol < 15 { apu.ch1_vol.plus_wrap(1) } else { 15 }
		} else {
			if apu.ch1_vol > 0 { apu.ch1_vol.minus_wrap(1) } else { 0 }
		}
	} else {
		apu.ch1_vol
	}
	c2_vol = if apu.ch2_env_pending {
		if apu.nr22_dir {
			if apu.ch2_vol < 15 { apu.ch2_vol.plus_wrap(1) } else { 15 }
		} else {
			if apu.ch2_vol > 0 { apu.ch2_vol.minus_wrap(1) } else { 0 }
		}
	} else {
		apu.ch2_vol
	}
	c4_vol = if apu.ch4_env_pending {
		if apu.nr42_dir {
			if apu.ch4_vol < 15 { apu.ch4_vol.plus_wrap(1) } else { 15 }
		} else {
			if apu.ch4_vol > 0 { apu.ch4_vol.minus_wrap(1) } else { 0 }
		}
	} else {
		apu.ch4_vol
	}
	{
		..apu,
		ch1_vol: c1_vol, ch1_env_pending: False,
		ch2_vol: c2_vol, ch2_env_pending: False,
		ch4_vol: c4_vol, ch4_env_pending: False,
	}
}

# --- CH1 Period Sweep ---

tick_period_sweep : Apu -> Apu
tick_period_sweep = |apu| {
	if apu.ch1_on {
		nc = apu.ch1_sw_pace_cnt.minus_wrap(1)
		a1 = { ..apu, ch1_sw_pace_cnt: nc }
		if nc.bitwise_and(7) == 0 {
			period_sweep_done(a1)
		} else {
			a1
		}
	} else {
		apu
	}
}

tick_period_sweep_reload : Apu -> Apu
tick_period_sweep_reload = |apu| {
	if apu.ch1_sw_restart_cnt == 0 and apu.ch1_sw_rel_cnt == 0 {
		return apu
	}
	var $a = if apu.ch1_sw_restart_cnt > 0 {
		{ ..apu, ch1_sw_restart_cnt: apu.ch1_sw_restart_cnt.minus_wrap(1) }
	} else {
		apu
	}
	if $a.ch1_sw_rel_cnt > 0 {
		nc = $a.ch1_sw_rel_cnt.minus_wrap(1)
		$a = { ..$a, ch1_sw_rel_cnt: nc }
		if nc == 0 {
			$a = period_sweep_reload_done($a)
		}
	}
	$a
}

tick_period_sweep_recalc : Apu, Bool -> Apu
tick_period_sweep_recalc = |apu, is_cgb| {
	if apu.ch1_sw_rec_instant {
		period_sweep_recalc_done({ ..apu, ch1_sw_rec_instant: False }, is_cgb)
	} else if apu.apu_clock.bitwise_and(1) != 0 {
		if apu.ch1_sw_rec_trig_cnt < apu.ch1_sw_rec_target {
			{ ..apu, ch1_sw_rec_trig_cnt: apu.ch1_sw_rec_trig_cnt.plus_wrap(1) }
		} else if apu.ch1_sw_rec_cnt > 0 and apu.nr10_step != 0 {
			nc = apu.ch1_sw_rec_cnt.minus_wrap(1)
			a1 = { ..apu, ch1_sw_rec_cnt: nc }
			if nc == 0 {
				period_sweep_recalc_done(a1, is_cgb)
			} else {
				a1
			}
		} else {
			apu
		}
	} else {
		apu
	}
}

period_sweep_done : Apu -> Apu
period_sweep_done = |apu| {
	var $a = apu
	if $a.ch1_sw_rec_cnt != 0 {
		nper = if $a.ch1_sw_restart_cnt > 2 { ch1_period($a) } else { $a.ch1_sw_period }
		$a = { ..$a, ch1_sw_period: nper, ch1_sw_inc: 0 }
	}
	if $a.nr10_pace != 0 {
		if $a.nr10_step != 0 {
			per = compute_next_sweep_period($a, compute_sweep_signed_inc($a), $a.nr10_dir)
			$a = {
				..$a,
				nr14_per_hi: per.shr_zf_wrap(8).bitwise_and(7).to_u8_wrap(),
				nr13_per_lo: per.bitwise_and(0xFF).to_u8_wrap(),
				ch1_sw_rel_reloaded: True,
			}
		}
		$a = { ..$a, ch1_sw_rel_reload: True, ch1_sw_rel_cnt: 2 }
	}
	$a
}

period_sweep_reload_done : Apu -> Apu
period_sweep_reload_done = |apu| {
	var $a = apu
	if $a.nr10_step != 0 {
		if $a.ch1_sw_rel_reload {
			per = compute_next_sweep_period($a, compute_sweep_signed_inc($a), $a.nr10_dir)
			$a = {
				..$a,
				nr14_per_hi: per.shr_zf_wrap(8).bitwise_and(7).to_u8_wrap(),
				nr13_per_lo: per.bitwise_and(0xFF).to_u8_wrap(),
			}
		}
		if $a.ch1_sw_restart_cnt == 0 {
			$a = { ..$a, ch1_sw_rec_cnt: $a.nr10_step }
		}
	} else if $a.ch1_sw_restart_cnt == 0 {
		$a = { ..$a, ch1_sw_rec_instant: True }
	}
	ninc = ch1_period($a).shr_zf_wrap($a.nr10_step)
	npace : U8
	npace = if $a.nr10_pace != 0 { $a.nr10_pace } else { 8 }
	{ ..$a, ch1_sw_inc: ninc, ch1_sw_pace_cnt: npace }
}

period_sweep_recalc_done : Apu, Bool -> Apu
period_sweep_recalc_done = |apu, is_cgb| {
	per_now = ch1_period(apu)
	a1 = { ..apu, ch1_sw_period: per_now }
	sinc = compute_sweep_signed_inc(a1)
	a2 = { ..a1, ch1_sw_rec_inc: sinc }
	ch1_on2 = if !a2.nr10_dir {
		comp_bit = if is_cgb { a2.nr10_dir } else { !a2.ch1_sw_rec_from_trig }
		next_per = compute_next_sweep_period(a2, sinc, comp_bit)
		if next_per >= 2048 { False } else { a2.ch1_on }
	} else {
		a2.ch1_on
	}
	{ ..a2, ch1_on: ch1_on2, ch1_sw_rec_from_trig: False }
}

# --- Register writes (flushed at even T-cycle) ---

apply_write : Apu, U16, U8, Bool, Bool, U16 -> Apu
apply_write = |apu, addr, val, is_cgb, double_speed, pc| {
	if addr >= 0xFF30 and addr <= 0xFF3F {
		return update_wave_ram(apu, addr, val, is_cgb)
	}
	match addr {
		0xFF10 => update_nr10(apu, val, is_cgb)
		0xFF11 => update_nr11(apu, val, is_cgb)
		0xFF12 => update_nr12(apu, val)
		0xFF13 => update_nr13(apu, val)
		0xFF14 => update_nr14(apu, val)
		0xFF16 => update_nr21(apu, val, is_cgb)
		0xFF17 => update_nr22(apu, val)
		0xFF18 => update_nr23(apu, val)
		0xFF19 => update_nr24(apu, val)
		0xFF1A => update_nr30(apu, val, pc)
		0xFF1B => update_nr31(apu, val, is_cgb)
		0xFF1C => if apu.enabled { { ..apu, nr32_vol: val.shr_zf_wrap(5).bitwise_and(3) } } else { apu }
		0xFF1D => if apu.enabled { { ..apu, nr33_per_lo: val } } else { apu }
		0xFF1E => update_nr34(apu, val, is_cgb)
		0xFF20 => update_nr41(apu, val, is_cgb)
		0xFF21 => update_nr42(apu, val)
		0xFF22 => update_nr43(apu, val)
		0xFF23 => update_nr44(apu, val)
		0xFF24 => if apu.enabled { { ..apu, nr50: val } } else { apu }
		0xFF25 => if apu.enabled { { ..apu, nr51: val } } else { apu }
		0xFF26 => update_nr52(apu, val, is_cgb, double_speed)
		_ => apu
	}
}

update_nr10 : Apu, U8, Bool -> Apu
update_nr10 = |apu, val, is_cgb| {
	if !apu.enabled {
		return apu
	}
	prev_dir = apu.nr10_dir
	prev_step = apu.nr10_step
	new_pace = val.shr_zf_wrap(4).bitwise_and(7)
	new_dir = val.bitwise_and(0x08) != 0
	new_step = val.bitwise_and(7)

	var $a = { ..apu, nr10_pace: new_pace, nr10_dir: new_dir, nr10_step: new_step }

	if $a.ch1_on and !new_dir {
		comp_bit = if is_cgb { prev_dir } else { True }
		per = compute_next_sweep_period($a, $a.ch1_sw_rec_inc, comp_bit)
		if per >= 2048 {
			$a = { ..$a, ch1_on: False }
		}
	}

	if $a.ch1_on {
		if $a.ch1_sw_rec_target != 0 and $a.ch1_sw_rec_trig_cnt < 2 {
			if new_step == 0 {
				$a = { ..$a, ch1_sw_rec_cnt: 0, ch1_sw_rec_trig_cnt: 0, ch1_sw_rec_target: 0 }
			} else {
				$a = { ..$a, ch1_sw_rec_cnt: new_step }
			}
		} else {
			tick_sw = if is_cgb {
				($a.apu_clock.bitwise_and(1) != 0) and (($a.ch1_sw_rec_cnt != 0 and prev_step == 0 and new_step != 0) or $a.ch1_sw_rec_cnt == 1)
			} else {
				$a.ch1_sw_rec_cnt != 0 and prev_step == 0 and new_step != 0
			}
			if tick_sw {
				nc = $a.ch1_sw_rec_cnt.minus_wrap(1)
				$a = { ..$a, ch1_sw_rec_cnt: nc }
				if nc == 0 {
					$a = period_sweep_recalc_done($a, is_cgb)
				}
			}
		}

		if $a.ch1_sw_pace_cnt.bitwise_and(7) == 0 {
			$a = period_sweep_done($a)
		}
	}
	$a
}

update_nr11 : Apu, U8, Bool -> Apu
update_nr11 = |apu, val, is_cgb| {
	init_len = val.bitwise_and(0x3F)
	nduty = if apu.enabled { val.shr_zf_wrap(6).bitwise_and(3) } else { apu.nr11_duty }
	ninit = if is_cgb {
		if apu.enabled { init_len } else { apu.nr11_init_len }
	} else {
		init_len
	}
	nlen = if is_cgb and !apu.enabled { apu.ch1_len } else { (64.U16).minus_wrap(ninit.to_u16()) }
	{ ..apu, nr11_duty: nduty, nr11_init_len: ninit, ch1_len: nlen }
}

update_nr12 : Apu, U8 -> Apu
update_nr12 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	prev_vol_nz = apu.nr12_init_vol != 0
	prev_dir = apu.nr12_dir
	prev_pace_nz = apu.nr12_pace != 0

	new_vol = val.shr_zf_wrap(4).bitwise_and(0x0F)
	new_dir = val.bitwise_and(0x08) != 0
	new_pace = val.bitwise_and(7)
	dac = new_vol != 0 or new_dir

	var $a = {
		..apu,
		nr12_init_vol: new_vol,
		nr12_dir: new_dir,
		nr12_pace: new_pace,
		ch1_dac: dac,
	}
	if $a.ch1_on {
		glitched_vol = lookup_nrx2_glitch(prev_vol_nz, prev_pace_nz, new_pace != 0, prev_dir, new_dir, $a.ch1_vol)
		$a = { ..$a, ch1_vol: glitched_vol }
		if !dac {
			if $a.ch1_wave_timer == 2047 {
				npos = $a.ch1_wave_pos.plus_wrap(1).bitwise_and(7)
				$a = { ..$a, ch1_wave_pos: npos, ch1_out: square_wave_sample($a.ch1_wave_duty, npos) }
			}
			$a = { ..$a, ch1_on: False }
		}
	}
	$a
}

update_nr13 : Apu, U8 -> Apu
update_nr13 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	v = if apu.ch1_sw_rel_cnt == 2 and apu.ch1_sw_rel_reloaded { apu.nr13_per_lo } else { val }
	a1 = { ..apu, nr13_per_lo: v, ch1_sw_rel_reload: False }
	if a1.ch1_just_sampled {
		{ ..a1, ch1_wave_timer: ch1_period(a1) }
	} else {
		a1
	}
}

update_nr14 : Apu, U8 -> Apu
update_nr14 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	var $a = apu
	v = if $a.ch1_sw_rel_cnt == 2 and $a.ch1_sw_rel_reloaded {
		npos = $a.ch1_wave_pos.plus_wrap(1).bitwise_and(7)
		$a = { ..$a, ch1_wave_pos: npos, ch1_out: square_wave_sample($a.ch1_wave_duty, npos) }
		val.bitwise_and(0xF8).bitwise_or($a.nr14_per_hi)
	} else {
		val
	}

	prev_len_en = $a.nr14_len_en
	trig = v.bitwise_and(0x80) != 0
	len_en = v.bitwise_and(0x40) != 0
	per_hi = v.bitwise_and(7)

	$a = { ..$a, nr14_trig: trig, nr14_len_en: len_en, nr14_per_hi: per_hi }

	# Extra length clocking on rising edge of length_enable when div_apu is even
	if !prev_len_en and len_en and $a.div_apu.bitwise_and(1) == 0 {
		if $a.ch1_len > 0 {
			nl = $a.ch1_len.minus_wrap(1)
			$a = { ..$a, ch1_len: nl, ch1_on: if nl == 0 { False } else { $a.ch1_on } }
		}
	}

	if trig {
		if !$a.ch1_on {
			$a = { ..$a, ch1_trig_delay: 3 }
		} else {
			td : U8
			td = if $a.ch1_trig_delay != 0 { 3 } else { 2 }
			$a = { ..$a, ch1_trig_delay: td }
			if $a.ch1_wave_timer == 2047 {
				npos = $a.ch1_wave_pos.plus_wrap(1).bitwise_and(7)
				$a = { ..$a, ch1_wave_pos: npos, ch1_out: square_wave_sample($a.ch1_wave_duty, npos) }
			}
		}

		nlen = if $a.ch1_len == 0 {
			if len_en and $a.div_apu.bitwise_and(1) == 0 { 63.U16 } else { 64.U16 }
		} else {
			$a.ch1_len
		}

		npace : U8
		npace = if $a.nr10_pace != 0 { $a.nr10_pace } else { 8 }
		nrestart = if $a.ch1_sw_rec_trig_cnt == $a.ch1_sw_rec_target { 5 } else { $a.ch1_sw_restart_cnt }

		$a = {
			..$a,
			ch1_on: if $a.ch1_dac { True } else { $a.ch1_on },
			ch1_vol: $a.nr12_init_vol,
			ch1_wave_timer: ch1_period($a),
			ch1_env_dir: $a.nr12_dir,
			ch1_env_cnt: $a.nr12_pace,
			ch1_env_reloaded: False,
			ch1_env_pending: False,
			ch1_len: nlen,
			ch1_sw_pace_cnt: npace,
			ch1_sw_period: 0,
			ch1_sw_inc: 0,
			ch1_sw_rec_inc: 0,
			ch1_sw_rec_from_trig: True,
			ch1_sw_restart_cnt: nrestart,
		}

		if $a.nr10_step != 0 {
			ninc = ch1_period($a).shr_zf_wrap($a.nr10_step)
			if $a.ch1_sw_rec_target != 0 and $a.ch1_sw_rec_trig_cnt < 2 {
				$a = { ..$a, ch1_sw_inc: ninc, ch1_sw_rec_cnt: $a.nr10_step }
			} else {
				e1 : U8
				e1 = if $a.ch1_sw_rec_cnt < 2 { 1 } else { 0 }
				e2 : U8
				e2 = if $a.ch1_sw_rec_trig_cnt == 2 and $a.ch1_sw_rec_cnt == $a.nr10_step { 1 } else { 0 }
				ntarget = (2.U8).plus_wrap(e1).plus_wrap(e2)
				$a = {
					..$a,
					ch1_sw_inc: ninc,
					ch1_sw_rec_target: ntarget,
					ch1_sw_rec_trig_cnt: 0,
					ch1_sw_rec_cnt: $a.nr10_step,
				}
			}
		}
	} else {
		if $a.ch1_just_sampled {
			$a = { ..$a, ch1_wave_timer: ch1_period($a) }
		}
		if $a.ch1_sw_rel_cnt != 0 and $a.ch1_sw_rel_reloaded {
			$a = { ..$a, ch1_sw_inc: ch1_period($a).shr_zf_wrap($a.nr10_step) }
		}
	}

	{ ..$a, ch1_sw_rel_reload: False }
}

update_nr21 : Apu, U8, Bool -> Apu
update_nr21 = |apu, val, is_cgb| {
	init_len = val.bitwise_and(0x3F)
	nduty = if apu.enabled { val.shr_zf_wrap(6).bitwise_and(3) } else { apu.nr21_duty }
	ninit = if is_cgb {
		if apu.enabled { init_len } else { apu.nr21_init_len }
	} else {
		init_len
	}
	nlen = if is_cgb and !apu.enabled { apu.ch2_len } else { (64.U16).minus_wrap(ninit.to_u16()) }
	{ ..apu, nr21_duty: nduty, nr21_init_len: ninit, ch2_len: nlen }
}

update_nr22 : Apu, U8 -> Apu
update_nr22 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	prev_vol_nz = apu.nr22_init_vol != 0
	prev_dir = apu.nr22_dir
	prev_pace_nz = apu.nr22_pace != 0

	new_vol = val.shr_zf_wrap(4).bitwise_and(0x0F)
	new_dir = val.bitwise_and(0x08) != 0
	new_pace = val.bitwise_and(7)
	dac = new_vol != 0 or new_dir

	var $a = {
		..apu,
		nr22_init_vol: new_vol,
		nr22_dir: new_dir,
		nr22_pace: new_pace,
		ch2_dac: dac,
	}
	if $a.ch2_on {
		glitched_vol = lookup_nrx2_glitch(prev_vol_nz, prev_pace_nz, new_pace != 0, prev_dir, new_dir, $a.ch2_vol)
		$a = { ..$a, ch2_vol: glitched_vol }
		if !dac {
			if $a.ch2_wave_timer == 2047 {
				npos = $a.ch2_wave_pos.plus_wrap(1).bitwise_and(7)
				$a = { ..$a, ch2_wave_pos: npos, ch2_out: square_wave_sample($a.ch2_wave_duty, npos) }
			}
			$a = { ..$a, ch2_on: False }
		}
	}
	$a
}

update_nr23 : Apu, U8 -> Apu
update_nr23 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	a1 = { ..apu, nr23_per_lo: val }
	if a1.ch2_just_sampled {
		{ ..a1, ch2_wave_timer: ch2_period(a1) }
	} else {
		a1
	}
}

update_nr24 : Apu, U8 -> Apu
update_nr24 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	var $a = apu
	prev_len_en = $a.nr24_len_en
	trig = val.bitwise_and(0x80) != 0
	len_en = val.bitwise_and(0x40) != 0
	per_hi = val.bitwise_and(7)

	$a = { ..$a, nr24_trig: trig, nr24_len_en: len_en, nr24_per_hi: per_hi }

	if !prev_len_en and len_en and $a.div_apu.bitwise_and(1) == 0 {
		if $a.ch2_len > 0 {
			nl = $a.ch2_len.minus_wrap(1)
			$a = { ..$a, ch2_len: nl, ch2_on: if nl == 0 { False } else { $a.ch2_on } }
		}
	}

	if trig {
		if !$a.ch2_on {
			$a = { ..$a, ch2_trig_delay: 3 }
		} else {
			td : U8
			td = if $a.ch2_trig_delay != 0 { 3 } else { 2 }
			$a = { ..$a, ch2_trig_delay: td }
			if $a.ch2_wave_timer == 2047 {
				npos = $a.ch2_wave_pos.plus_wrap(1).bitwise_and(7)
				$a = { ..$a, ch2_wave_pos: npos, ch2_out: square_wave_sample($a.ch2_wave_duty, npos) }
			}
		}

		nlen = if $a.ch2_len == 0 {
			if len_en and $a.div_apu.bitwise_and(1) == 0 { 63.U16 } else { 64.U16 }
		} else {
			$a.ch2_len
		}

		$a = {
			..$a,
			ch2_on: if $a.ch2_dac { True } else { $a.ch2_on },
			ch2_vol: $a.nr22_init_vol,
			ch2_wave_timer: ch2_period($a),
			ch2_env_dir: $a.nr22_dir,
			ch2_env_cnt: $a.nr22_pace,
			ch2_env_reloaded: False,
			ch2_env_pending: False,
			ch2_len: nlen,
		}
	} else if $a.ch2_just_sampled {
		$a = { ..$a, ch2_wave_timer: ch2_period($a) }
	}
	$a
}

update_nr30 : Apu, U8, U16 -> Apu
update_nr30 = |apu, val, pc| {
	if !apu.enabled {
		return apu
	}
	dac = val.bitwise_and(0x80) != 0
	if !dac and apu.ch3_on {
		nout = if apu.ch3_wave_timer == 2047 {
			Bits.get_u8(apu.wave_ram, pc.bitwise_and(0x0F).to_u64()).shr_zf_wrap(4)
		} else {
			apu.ch3_sample.shr_zf_wrap(4)
		}
		{ ..apu, nr30_dac: False, ch3_out: nout, ch3_on: False }
	} else {
		{ ..apu, nr30_dac: dac }
	}
}

update_nr31 : Apu, U8, Bool -> Apu
update_nr31 = |apu, val, is_cgb| {
	ninit = if is_cgb {
		if apu.enabled { val } else { apu.nr31_init_len }
	} else {
		val
	}
	nlen = if is_cgb and !apu.enabled { apu.ch3_len } else { (256.U16).minus_wrap(ninit.to_u16()) }
	{ ..apu, nr31_init_len: ninit, ch3_len: nlen }
}

update_nr34 : Apu, U8, Bool -> Apu
update_nr34 = |apu, val, is_cgb| {
	if !apu.enabled {
		return apu
	}
	var $a = apu
	prev_len_en = $a.nr34_len_en
	trig = val.bitwise_and(0x80) != 0
	len_en = val.bitwise_and(0x40) != 0
	per_hi = val.bitwise_and(7)

	$a = { ..$a, nr34_trig: trig, nr34_len_en: len_en, nr34_per_hi: per_hi }

	if !prev_len_en and len_en and $a.div_apu.bitwise_and(1) == 0 {
		if $a.ch3_len > 0 {
			nl = $a.ch3_len.minus_wrap(1)
			$a = { ..$a, ch3_len: nl, ch3_on: if nl == 0 { False } else { $a.ch3_on } }
		}
	}

	if trig {
		$a = { ..$a, ch3_trig_delay: 3 }
		if $a.ch3_on {
			if $a.ch3_wave_timer == 2047 {
				s0 = Bits.get_u8($a.wave_ram, 0)
				$a = { ..$a, ch3_sample: s0 }
				if !is_cgb {
					# DMG wave RAM corruption on retrigger while reading
					next_byte = if $a.ch3_pos_low {
						$a.ch3_pos_byte.plus_wrap(1).bitwise_and(15)
					} else {
						$a.ch3_pos_byte
					}
					if next_byte < 4 {
						b = Bits.get_u8($a.wave_ram, next_byte.to_u64())
						$a = { ..$a, wave_ram: Bits.set_u8($a.wave_ram, 0, b) }
					} else {
						base = next_byte.bitwise_and(0x0C).to_u64()
						b0 = Bits.get_u8($a.wave_ram, base)
						b1 = Bits.get_u8($a.wave_ram, base.plus_wrap(1))
						b2 = Bits.get_u8($a.wave_ram, base.plus_wrap(2))
						b3 = Bits.get_u8($a.wave_ram, base.plus_wrap(3))
						w1 = Bits.set_u8($a.wave_ram, 0, b0)
						w2 = Bits.set_u8(w1, 1, b1)
						w3 = Bits.set_u8(w2, 2, b2)
						w4 = Bits.set_u8(w3, 3, b3)
						$a = { ..$a, wave_ram: w4 }
					}
				}
			}
			$a = { ..$a, ch3_out: $a.ch3_sample.shr_zf_wrap(4) }
		}

		nlen = if $a.ch3_len == 0 {
			if len_en and $a.div_apu.bitwise_and(1) == 0 { 255.U16 } else { 256.U16 }
		} else {
			$a.ch3_len
		}

		$a = {
			..$a,
			ch3_pos_low: False,
			ch3_pos_byte: 0,
			ch3_wave_timer: ch3_period($a),
			ch3_on: if $a.nr30_dac { True } else { $a.ch3_on },
			ch3_len: nlen,
		}
	}
	$a
}

update_nr41 : Apu, U8, Bool -> Apu
update_nr41 = |apu, val, is_cgb| {
	init_len = val.bitwise_and(0x3F)
	ninit = if is_cgb {
		if apu.enabled { init_len } else { apu.nr41_init_len }
	} else {
		init_len
	}
	nlen = if is_cgb and !apu.enabled { apu.ch4_len } else { (64.U16).minus_wrap(ninit.to_u16()) }
	{ ..apu, nr41_init_len: ninit, ch4_len: nlen }
}

update_nr42 : Apu, U8 -> Apu
update_nr42 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	new_vol = val.shr_zf_wrap(4).bitwise_and(0x0F)
	new_dir = val.bitwise_and(0x08) != 0
	new_pace = val.bitwise_and(7)
	dac = new_vol != 0 or new_dir
	{
		..apu,
		nr42_init_vol: new_vol,
		nr42_dir: new_dir,
		nr42_pace: new_pace,
		ch4_dac: dac,
		ch4_on: if !dac { False } else { apu.ch4_on },
	}
}

update_nr43 : Apu, U8 -> Apu
update_nr43 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	nshift = val.shr_zf_wrap(4).bitwise_and(0x0F)
	nwidth = val.bitwise_and(0x08) != 0
	ndiv = val.bitwise_and(7)
	var $a = { ..apu, nr43_shift: nshift, nr43_width: nwidth, nr43_div: ndiv }

	if $a.ch4_on {
		next_sc = if $a.ch4_trig_delay == 0 and ($a.apu_clock == 2 or ($a.apu_clock == 0 and $a.ch4_div == 0)) and $a.ch4_div_cnt == 1 {
			$a.ch4_shift_cnt.plus_wrap(1).bitwise_and(0x3FFF)
		} else {
			$a.ch4_shift_cnt
		}
		# Note: DocBoy uses uint8_t truncation on next_shift_counter here, wait - let's check bit 0..13!
		prev_b = test_shift_bit(next_sc, $a.ch4_shift)
		new_b = test_shift_bit(next_sc, nshift)
		if !prev_b and new_b {
			$a = { ..$a, ch4_lfsr: step_lfsr($a.ch4_lfsr, $a.ch4_width) }
		}
		if ndiv != 0 {
			$a = { ..$a, ch4_div: ndiv }
		}
	}
	$a
}

update_nr44 : Apu, U8 -> Apu
update_nr44 = |apu, val| {
	if !apu.enabled {
		return apu
	}
	var $a = apu
	prev_len_en = $a.nr44_len_en
	trig = val.bitwise_and(0x80) != 0
	len_en = val.bitwise_and(0x40) != 0

	$a = { ..$a, nr44_trig: trig, nr44_len_en: len_en }

	if !prev_len_en and len_en and $a.div_apu.bitwise_and(1) == 0 {
		if $a.ch4_len > 0 {
			nl = $a.ch4_len.minus_wrap(1)
			$a = { ..$a, ch4_len: nl, ch4_on: if nl == 0 { False } else { $a.ch4_on } }
		}
	}

	if trig {
		var $reload_div_cnt = if $a.nr43_div > 0 { $a.nr43_div } else { 1.U8 }
		var $sc = $a.ch4_shift_cnt
		var $ntd = 3.U8

		if $a.ch4_on {
			if $a.ch4_trig_delay == 0 and $a.ch4_div_cnt == 1 and ($a.apu_clock == 1 or $a.apu_clock == 2) {
				$sc = $sc.plus_wrap(1).bitwise_and(0x3FFF)
			}
			td = $a.ch4_trig_delay
			if $a.nr43_div == 0 {
				cond0 = (td == 1 and ($a.apu_clock == 1 or $a.apu_clock == 2)) or (td == 0 and ($a.apu_clock == 0 or $a.apu_clock == 3))
				if cond0 {
					$sc = $sc.plus_wrap(1).bitwise_and(0x3FFF)
					$reload_div_cnt = 0
				}
				base : U8
				base = match td {
					0 => 3
					1 => 3
					2 => 2
					_ => 3
				}
				sub : U8
				sub = if td == 0 and ($a.apu_clock == 0 or $a.apu_clock == 3) { 1 } else { 0 }
				$ntd = base.minus_wrap(sub)
			} else if $a.nr43_div == 1 {
				base : U8
				base = match td {
					0 => 3
					1 => 3
					2 => 4
					_ => 3
				}
				sub : U8
				sub = if td == 0 and $sc == 0 { 2 } else { 0 }
				$ntd = base.minus_wrap(sub)
			} else {
				$ntd = match td {
					0 => 3
					1 => 4
					2 => 2
					_ => 3
				}
			}
		} else {
			$ntd = if $a.nr43_div == 1 { 4 } else { 3 }
			$sc = 0
		}

		nlen = if $a.ch4_len == 0 {
			if len_en and $a.div_apu.bitwise_and(1) == 0 { 63.U16 } else { 64.U16 }
		} else {
			$a.ch4_len
		}

		$a = {
			..$a,
			ch4_on: if $a.ch4_dac { True } else { $a.ch4_on },
			ch4_trig_delay: $ntd,
			ch4_shift_cnt: $sc,
			ch4_lfsr: 0,
			ch4_div_cnt: $reload_div_cnt,
			ch4_shift: $a.nr43_shift,
			ch4_div: $a.nr43_div,
			ch4_vol: $a.nr42_init_vol,
			ch4_env_dir: $a.nr42_dir,
			ch4_env_cnt: $a.nr42_pace,
			ch4_env_reloaded: False,
			ch4_env_pending: False,
			ch4_len: nlen,
		}
	}
	$a
}

update_nr52 : Apu, U8, Bool, Bool -> Apu
update_nr52 = |apu, val, is_cgb, double_speed| {
	en = val.bitwise_and(0x80) != 0
	if en == apu.enabled {
		return apu
	}
	if en {
		# Turn ON
		{
			..apu,
			enabled: True,
			prev_div_edge_bit: True,
			div_apu: 0,
			div_apu_bit_selector: if is_cgb and double_speed { 5 } else { 4 },
			apu_clock: 0,
		}
	} else {
		# Turn OFF: clear registers & channel state; DMG preserves length counters, CGB clears them
		{
			..apu,
			enabled: False,
			nr10_pace: 0, nr10_dir: False, nr10_step: 0,
			nr11_duty: 0, nr11_init_len: 0,
			nr12_init_vol: 0, nr12_dir: False, nr12_pace: 0,
			nr13_per_lo: 0,
			nr14_trig: False, nr14_len_en: False, nr14_per_hi: 0,
			nr21_duty: 0, nr21_init_len: 0,
			nr22_init_vol: 0, nr22_dir: False, nr22_pace: 0,
			nr23_per_lo: 0,
			nr24_trig: False, nr24_len_en: False, nr24_per_hi: 0,
			nr30_dac: False, nr31_init_len: 0, nr32_vol: 0, nr33_per_lo: 0,
			nr34_trig: False, nr34_len_en: False, nr34_per_hi: 0,
			nr41_init_len: 0,
			nr42_init_vol: 0, nr42_dir: False, nr42_pace: 0,
			nr43_shift: 0, nr43_width: False, nr43_div: 0,
			nr44_trig: False, nr44_len_en: False,
			nr50: 0, nr51: 0,
			ch1_on: False, ch2_on: False, ch3_on: False, ch4_on: False,
			ch1_dac: False, ch1_out: False, ch1_tick_edge: False, ch1_wave_pos: 0,
			ch1_env_reloaded: False, ch1_env_pending: False,
			ch2_dac: False, ch2_out: False, ch2_tick_edge: False, ch2_wave_pos: 0,
			ch2_env_reloaded: False, ch2_env_pending: False,
			ch3_sample: 0, ch3_out: 0, ch3_pos_byte: 0, ch3_pos_low: False,
			ch4_dac: False, ch4_env_reloaded: False, ch4_env_pending: False,
			ch1_len: if is_cgb { 0 } else { apu.ch1_len },
			ch2_len: if is_cgb { 0 } else { apu.ch2_len },
			ch3_len: if is_cgb { 0 } else { apu.ch3_len },
			ch4_len: if is_cgb { 0 } else { apu.ch4_len },
		}
	}
}

update_wave_ram : Apu, U16, U8, Bool -> Apu
update_wave_ram = |apu, addr, val, is_cgb| {
	if !apu.ch3_on {
		idx = addr.minus_wrap(0xFF30).to_u64()
		{ ..apu, wave_ram: Bits.set_u8(apu.wave_ram, idx, val) }
	} else if is_cgb or apu.ch3_just_sampled {
		{ ..apu, wave_ram: Bits.set_u8(apu.wave_ram, apu.ch3_pos_byte.to_u64(), val) }
	} else {
		apu
	}
}

# --- Audio Mixer & 44.1 kHz Downsampler with DC-Blocking HPF ---

dac_analog : Bool, U8 -> F64
dac_analog = |dac_on, digital| {
	if dac_on {
		1.0 - (digital.to_f64() / 7.5)
	} else {
		0.0
	}
}

clamp_i16 : F64 -> I16
clamp_i16 = |x| {
	if x >= 32767.0 {
		32767
	} else if x <= -32768.0 {
		-32768
	} else {
		x.to_i16_wrap()
	}
}

tick_sampler : Apu -> Apu
tick_sampler = |apu| {
	acc = apu.sample_accum.plus_wrap(44100)
	if acc < 4194304 {
		return { ..apu, sample_accum: acc }
	}
	rem = acc.minus_wrap(4194304)

	a1 = dac_analog(apu.ch1_dac, ch1_digital_out(apu))
	a2 = dac_analog(apu.ch2_dac, ch2_digital_out(apu))
	a3 = dac_analog(apu.nr30_dac, ch3_digital_out(apu))
	a4 = dac_analog(apu.ch4_dac, ch4_digital_out(apu))

	l1 = if apu.nr51.bitwise_and(0x10) != 0 { a1 } else { 0.0 }
	l2 = if apu.nr51.bitwise_and(0x20) != 0 { a2 } else { 0.0 }
	l3 = if apu.nr51.bitwise_and(0x40) != 0 { a3 } else { 0.0 }
	l4 = if apu.nr51.bitwise_and(0x80) != 0 { a4 } else { 0.0 }

	r1 = if apu.nr51.bitwise_and(0x01) != 0 { a1 } else { 0.0 }
	r2 = if apu.nr51.bitwise_and(0x02) != 0 { a2 } else { 0.0 }
	r3 = if apu.nr51.bitwise_and(0x04) != 0 { a3 } else { 0.0 }
	r4 = if apu.nr51.bitwise_and(0x08) != 0 { a4 } else { 0.0 }

	vol_l = apu.nr50.shr_zf_wrap(4).bitwise_and(7).plus_wrap(1).to_f64() / 8.0
	vol_r = apu.nr50.bitwise_and(7).plus_wrap(1).to_f64() / 8.0

	in_l = 0.25 * (l1 + l2 + l3 + l4) * vol_l * 24000.0
	in_r = 0.25 * (r1 + r2 + r3 + r4) * vol_r * 24000.0

	# 1st-order DC-blocking HPF (cutoff ~5 Hz at 44100 Hz)
	alpha = 0.999288
	out_l = alpha * (in_l + apu.hpf_left)
	out_r = alpha * (in_r + apu.hpf_right)
	dl = out_l - in_l
	dr = out_r - in_r

	s1 = apu.samples.append(clamp_i16(out_l))
	s2 = s1.append(clamp_i16(out_r))
	{ ..apu, sample_accum: rem, hpf_left: dl, hpf_right: dr, samples: s2 }
}
