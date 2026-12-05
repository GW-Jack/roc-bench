import Bits
import Cart
import Joypad
import Serial
import Timers
import Dma
import Apu
import Ppu
import State

Bus :: [].{
	## Raw bus read (no cycle advance, no OAM DMA bus block) - used by OAM DMA and HDMA
	raw_read : State, U16 -> U8
	raw_read = |s, addr| {
		if addr < 0x8000 {
			Cart.read_rom(s.cart, addr)
		} else if addr < 0xA000 {
			bank_off : U64
			bank_off = if s.is_cgb and s.vbk == 1 { 0x2000 } else { 0 }
			Bits.get_u8(s.vram, bank_off.plus_wrap(addr.minus_wrap(0x8000).to_u64()))
		} else if addr < 0xC000 {
			Cart.read_ram(s.cart, addr)
		} else if addr < 0xD000 {
			Bits.get_u8(s.wram, addr.minus_wrap(0xC000).to_u64())
		} else if addr < 0xE000 {
			bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
			Bits.get_u8(s.wram, bank.shl_wrap(12).plus_wrap(addr.minus_wrap(0xD000).to_u64()))
		} else if addr < 0xF000 {
			Bits.get_u8(s.wram, addr.minus_wrap(0xE000).to_u64())
		} else {
			bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
			Bits.get_u8(s.wram, bank.shl_wrap(12).plus_wrap(addr.minus_wrap(0xF000).to_u64()))
		}
	}

	## CPU bus read (no cycle advance)
	read_now : State, U16 -> U8
	read_now = |s, addr| {
		if addr < 0x8000 {
			if (if s.is_cgb { Dma.src_is_ext_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				raw_dma_current_byte(s)
			} else {
				Cart.read_rom(s.cart, addr)
			}
		} else if addr < 0xA000 {
			if Ppu.lcd_enabled(s.ppu) and s.ppu.vram_locked {
				0xFF
			} else if Dma.src_is_vram(s.dma) {
				raw_dma_current_byte(s)
			} else {
				bank_off : U64
				bank_off = if s.is_cgb and s.vbk == 1 { 0x2000 } else { 0 }
				Bits.get_u8(s.vram, bank_off.plus_wrap(addr.minus_wrap(0x8000).to_u64()))
			}
		} else if addr < 0xC000 {
			if (if s.is_cgb { Dma.src_is_ext_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				raw_dma_current_byte(s)
			} else {
				Cart.read_ram(s.cart, addr)
			}
		} else if addr < 0xE000 {
			if (if s.is_cgb { Dma.src_is_wram_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				raw_dma_current_byte(s)
			} else if addr < 0xD000 {
				Bits.get_u8(s.wram, addr.minus_wrap(0xC000).to_u64())
			} else {
				bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
				Bits.get_u8(s.wram, bank.shl_wrap(12).plus_wrap(addr.minus_wrap(0xD000).to_u64()))
			}
		} else if addr < 0xFE00 {
			# Echo RAM (E000..FDFF -> C000..DDFF)
			if (if s.is_cgb { Dma.src_is_wram_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				raw_dma_current_byte(s)
			} else if addr < 0xF000 {
				Bits.get_u8(s.wram, addr.minus_wrap(0xE000).to_u64())
			} else {
				bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
				Bits.get_u8(s.wram, bank.shl_wrap(12).plus_wrap(addr.minus_wrap(0xF000).to_u64()))
			}
		} else if addr < 0xFEA0 {
			# OAM
			if Dma.blocks_oam(s.dma) or (Ppu.lcd_enabled(s.ppu) and s.ppu.oam_locked) {
				0xFF
			} else {
				Bits.get_u8(s.oam, addr.minus_wrap(0xFE00).to_u64())
			}
		} else if addr < 0xFF00 {
			# Prohibited / unusable area FEA0..FEFF
			if Dma.blocks_oam(s.dma) or (Ppu.lcd_enabled(s.ppu) and s.ppu.oam_locked) {
				0xFF
			} else if s.is_cgb {
				nibble = addr.bitwise_and(0xF0).to_u8_wrap()
				nibble.bitwise_or(nibble.shr_zf_wrap(4))
			} else {
				0x00
			}
		} else if addr < 0xFF80 {
			read_io(s, addr)
		} else if addr < 0xFFFF {
			Bits.get_u8(s.hram, addr.minus_wrap(0xFF80).to_u64())
		} else {
			s.ie
		}
	}

	## CPU bus write (no cycle advance)
	write_now : State, U16, U8 -> State
	write_now = |s, addr, val| {
		if addr < 0x8000 {
			if (if s.is_cgb { Dma.src_is_ext_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				s
			} else {
				{ ..s, cart: Cart.write_rom(s.cart, addr, val) }
			}
		} else if addr < 0xA000 {
			if Ppu.lcd_enabled(s.ppu) and s.ppu.vram_locked {
				s
			} else if Dma.src_is_vram(s.dma) {
				s
			} else {
				bank_off : U64
				bank_off = if s.is_cgb and s.vbk == 1 { 0x2000 } else { 0 }
				idx = bank_off.plus_wrap(addr.minus_wrap(0x8000).to_u64())
				{ ..s, vram: Bits.set_u8(s.vram, idx, val) }
			}
		} else if addr < 0xC000 {
			if (if s.is_cgb { Dma.src_is_ext_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				s
			} else {
				{ ..s, cart: Cart.write_ram(s.cart, addr, val) }
			}
		} else if addr < 0xE000 {
			if (if s.is_cgb { Dma.src_is_wram_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				s
			} else if addr < 0xD000 {
				idx = addr.minus_wrap(0xC000).to_u64()
				{ ..s, wram: Bits.set_u8(s.wram, idx, val) }
			} else {
				bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
				idx = bank.shl_wrap(12).plus_wrap(addr.minus_wrap(0xD000).to_u64())
				{ ..s, wram: Bits.set_u8(s.wram, idx, val) }
			}
		} else if addr < 0xFE00 {
			if (if s.is_cgb { Dma.src_is_wram_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				s
			} else if addr < 0xF000 {
				idx = addr.minus_wrap(0xE000).to_u64()
				{ ..s, wram: Bits.set_u8(s.wram, idx, val) }
			} else {
				bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
				idx = bank.shl_wrap(12).plus_wrap(addr.minus_wrap(0xF000).to_u64())
				{ ..s, wram: Bits.set_u8(s.wram, idx, val) }
			}
		} else if addr < 0xFEA0 {
			if Dma.blocks_oam(s.dma) or (Ppu.lcd_enabled(s.ppu) and s.ppu.oam_locked) {
				s
			} else {
				idx = addr.minus_wrap(0xFE00).to_u64()
				{ ..s, oam: Bits.set_u8(s.oam, idx, val) }
			}
		} else if addr < 0xFF00 {
			s
		} else if addr < 0xFF80 {
			write_io(s, addr, val)
		} else if addr < 0xFFFF {
			idx = addr.minus_wrap(0xFF80).to_u64()
			{ ..s, hram: Bits.set_u8(s.hram, idx, val) }
		} else {
			{ ..s, ie: val }
		}
	}

	## M-cycle accurate CPU read: fast-path for ROM/WRAM/HRAM (1 State update), exact T0..T2->read->T3 for IO/VRAM/OAM
	m_read : State, U16 -> (State, U8)
	m_read = |s, addr| {
		# Single fast-path call site to tick_full_m_cycle (keeps code compact and I-cache hot!)
		(fast_ok, fast_val) = if addr < 0x8000 {
			if !(if s.is_cgb { Dma.src_is_ext_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				(True, Cart.read_rom(s.cart, addr))
			} else {
				(False, 0.U8)
			}
		} else if addr >= 0xC000 and addr < 0xFE00 {
			if !(if s.is_cgb { Dma.src_is_wram_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				(True, read_wram_fast(s, addr))
			} else {
				(False, 0.U8)
			}
		} else if addr >= 0xFF80 and addr < 0xFFFF {
			(True, Bits.get_u8(s.hram, addr.minus_wrap(0xFF80).to_u64()))
		} else {
			(False, 0.U8)
		}
		if fast_ok {
			return (tick_full_m_cycle(s), fast_val)
		}

		s_oam = if !s.is_cgb and addr >= 0xFE00 and addr <= 0xFEFF { oam_corrupt_read(s) } else { s }
		m_read_slow(s_oam, addr)
	}

	## M-cycle accurate CPU read with simultaneous IDU inc/dec (LD A,(HL+/-), POP, RET) -> DMG OAM read+incdec bug!
	m_read_incdec : State, U16 -> (State, U8)
	m_read_incdec = |s, addr| {
		if !s.is_cgb and addr >= 0xFE00 and addr <= 0xFEFF {
			m_read_slow(oam_corrupt_read_incdec(s), addr)
		} else {
			Bus.m_read(s, addr)
		}
	}

	## M-cycle accurate CPU write: fast-path for WRAM/HRAM, exact T0->write->T1..T3 for IO/VRAM/OAM/Cart
	m_write : State, U16, U8 -> State
	m_write = |s, addr, val| {
		if addr >= 0xFF80 and addr < 0xFFFF {
			idx = addr.minus_wrap(0xFF80).to_u64()
			return tick_full_m_cycle({ ..s, hram: Bits.set_u8(s.hram, idx, val) })
		} else if addr >= 0xC000 and addr < 0xFE00 {
			if !(if s.is_cgb { Dma.src_is_wram_cgb(s.dma) } else { Dma.src_is_ext(s.dma) }) {
				return tick_full_m_cycle(write_wram_fast(s, addr, val))
			}
		}

		s_oam = if !s.is_cgb and addr >= 0xFE00 and addr <= 0xFEFF { oam_corrupt_write(s) } else { s }
		s0 = if s_oam.irq_raised_t == 0xFF { s_oam } else { { ..s_oam, irq_raised_t: 0xFF } }
		if s0.double_speed {
			s1 = Bus.write_now(s0, addr, val)
			a0 = Apu.tick_even(s1.apu, s1.is_cgb, True, s1.pc)
			tick_end_m_cycle({ ..s1, apu: a0 }, True, 2, 0)
		} else {
			a0 = Apu.tick_even(s0.apu, s0.is_cgb, False, s0.pc)
			s1 = tick_ppu_dots({ ..s0, apu: a0 }, 1, 0)
			s2 = Bus.write_now(s1, addr, val)
			div1 = Timers.read_div(s2.timers)
			a1 = Apu.tick_odd(s2.apu, div1, s2.is_cgb, False, False)
			a2 = Apu.tick_even(a1, s2.is_cgb, False, s2.pc)
			tick_end_m_cycle({ ..s2, apu: a2 }, False, 3, 1)
		}
	}

	## M-cycle accurate internal CPU cycle with IDU inc/dec address (triggers DMG OAM write corruption if FE00..FEFF!)
	m_internal_idu : State, U16 -> State
	m_internal_idu = |s, addr| {
		s_oam = if !s.is_cgb and addr >= 0xFE00 and addr <= 0xFEFF { oam_corrupt_write(s) } else { s }
		tick_full_m_cycle(s_oam)
	}

	## Fast-forward multiple M-cycles while CPU is HALTed with no pending IRQs/DMA/Timers/Audio events!
	halt_step : State -> State
	halt_step = |s| {
		# Only batch in single-speed when no DMA/Serial/Timer/SpeedSwitch activity can trigger!
		can_batch = !s.double_speed and !s.dma.active and !s.dma.restarting and !s.serial.transferring and s.ss_dma_block_cnt == 0 and !s.timers.tac_enable and s.timers.tima_state == 0 and !s.timers.last_and_result and !s.apu.generate_audio and s.apu.pending_addr == 0
		if can_batch {
			apu_ok = if !s.apu.enabled {
				True
			} else {
				!s.apu.ch2_on and !s.apu.ch3_on and !s.apu.ch4_on and (!s.apu.ch1_on or (s.apu.ch1_trig_delay == 0 and s.apu.ch1_wave_timer < 2040)) and !s.apu.ch1_just_sampled and !s.apu.ch2_just_sampled and !s.apu.ch3_just_sampled and !s.apu.ch1_sw_rec_instant and s.apu.ch1_sw_restart_cnt == 0 and s.apu.ch1_sw_rel_cnt == 0 and s.apu.ch1_sw_rec_cnt == 0 and s.apu.ch1_sw_rec_trig_cnt >= s.apu.ch1_sw_rec_target and !s.apu.ch1_env_pending and !s.apu.ch2_env_pending and !s.apu.ch4_env_pending and s.apu.div_apu_bit_selector == 4
			}
			if apu_ok {
				# Compute max safe T-cycles (multiple of 4) before next PPU phase edge or DIV-APU edge
				var $max_t = 0.U16
				if !Ppu.lcd_enabled(s.ppu) and !s.ppu.pending_stat_write {
					$max_t = 256
				} else if !s.ppu.pending_stat_write and !s.ppu.pending_stat_irq and s.ppu.stat_mode == s.ppu.mode and s.ppu.last_ly == s.ppu.ly and s.ppu.last_lyc == s.ppu.lyc and s.ppu.last_lcdc == s.ppu.lcdc and s.ppu.last_bgp == s.ppu.bgp and s.ppu.last_wx == s.ppu.wx {
					if (s.ppu.phase == 12 or s.ppu.phase == 17 or s.ppu.phase == 22 or s.ppu.phase == 30) and s.ppu.dots < 448 {
						# Idle HBlank / VBlank: jump straight to dot 448..451!
						rem = (451.U16).minus_wrap(s.ppu.dots)
						$max_t = rem.bitwise_and(0xFFFC)
					} else if (s.ppu.phase == 0 or s.ppu.phase == 1) and s.ppu.dots < 71 {
						# Mode 2 OAM scan: jump straight to dot 71..74!
						rem = (74.U16).minus_wrap(s.ppu.dots)
						$max_t = rem.bitwise_and(0xFFFC)
					} else if s.ppu.phase == 11 and !s.ppu.fetching_sprite and !s.ppu.w_activating and !s.ppu.w_just_activated and s.ppu.lx < 160 {
						# Mode 3: advance in up to 64-dot chunks (no IRQ possible while lx < 168!)
						rem = (164.U16).minus_wrap(s.ppu.lx.to_u16())
						c1 = if rem > 64 { 64.U16 } else { rem }
						$max_t = c1.bitwise_and(0xFFFC)
					}
				}
				# Cap before DIV-APU bit-12 edge (0x1000) if APU is enabled
				if $max_t >= 8 and s.apu.enabled {
					cur_div_bit = s.timers.div16.shr_zf_wrap(12).bitwise_and(1) != 0
					if cur_div_bit != s.apu.prev_div_edge_bit {
						$max_t = 0
					} else {
						low12 = s.timers.div16.bitwise_and(0x0FFF)
						rem_div = (0x0FFF.U16).minus_wrap(low12).bitwise_and(0xFFFC)
						if rem_div < $max_t {
							$max_t = rem_div
						}
						if s.apu.ch1_on {
							rem_c1 = (2047.U16).minus_wrap(s.apu.ch1_wave_timer).shl_wrap(2)
							if rem_c1 < $max_t {
								$max_t = rem_c1
							}
						}
					}
				}
				if $max_t >= 8 {
					(ppu2, vb_irq, stat_irq, entered_hblank, irq_off) = Ppu.tick_dots(s.ppu, s.vram, s.oam, $max_t, s.is_cgb, s.cgb_mode, False, 0xFFFF)
					timers2 = { ..s.timers, div16: s.timers.div16.plus_wrap($max_t) }
					# Each 4 T-cycles flips apu_clock ^= 2 and increments ch1_wave_timer by +1 if ch1_on!
					apu2 = if s.apu.enabled {
						nclk = if $max_t.bitwise_and(4) != 0 { s.apu.apu_clock.bitwise_xor(2) } else { s.apu.apu_clock }
						if s.apu.ch1_on {
							{ ..s.apu, apu_clock: nclk, ch1_wave_timer: s.apu.ch1_wave_timer.plus_wrap($max_t.shr_zf_wrap(2)), ch1_wave_duty: s.apu.nr11_duty }
						} else if $max_t.bitwise_and(4) != 0 {
							{ ..s.apu, apu_clock: nclk }
						} else {
							s.apu
						}
					} else {
						s.apu
					}
					cart2 = if s.cart.has_rtc { Cart.tick_rtc(s.cart, $max_t.to_u32()) } else { s.cart }
					s_next = {
						..s,
						irq_raised_t: 0xFF,
						timers: timers2,
						ppu: ppu2,
						apu: apu2,
						cart: cart2,
						total_t_cycles: s.total_t_cycles.plus_wrap($max_t.to_u64()),
					}
					if vb_irq or stat_irq or entered_hblank {
						return handle_m_cycle_events(s_next, vb_irq, stat_irq, False, False, entered_hblank, irq_off.bitwise_and(3))
					}
					return s_next
				}
			}
		}
		tick_full_m_cycle(s)
	}

	## M-cycle accurate internal CPU cycle (no bus access)
	m_internal : State -> State
	m_internal = |s| tick_full_m_cycle(s)

	## Advance 4 base T-cycles while CGB is in STOP mode (PPU + RTC continue running!)
	tick_cgb_stopped : State -> State
	tick_cgb_stopped = |s| {
		s1 = tick_ppu_dots(s, 4, 0)
		{ ..s1, cart: Cart.tick_rtc(s1.cart, 4) }
	}

	## Advance 2 base T-cycles (even + odd T-cycle) during CGB speed switch!
	tick_speed_switch_half : State -> State
	tick_speed_switch_half = |s| {
		var $cur = s
		# Even T-cycle: PPU (unless blocked 1 dot on DS->SS) + APU even
		if !$cur.ss_ppu_block {
			$cur = tick_ppu_dots($cur, 1, 0)
		} else {
			$cur = { ..$cur, total_t_cycles: $cur.total_t_cycles.plus_wrap(1) }
		}
		a0 = Apu.tick_even($cur.apu, $cur.is_cgb, $cur.double_speed, $cur.pc)
		$cur = { ..$cur, apu: a0 }

		# Odd T-cycle: SpeedSwitchController tick
		if $cur.ss_enter_cnt > 0 {
			ne = $cur.ss_enter_cnt.minus_wrap(1)
			$cur = { ..$cur, ss_enter_cnt: ne }
			if ne == 0 {
				nds = !$cur.double_speed
				$cur = { ..$cur, double_speed: nds, key1: if nds { 0x80 } else { 0x00 } }
			}
		}

		if $cur.ss_exit_cnt > 0 {
			if $cur.halted {
				nx = $cur.ss_exit_cnt.minus_wrap(1)
				$cur = { ..$cur, ss_exit_cnt: nx }
				if nx == 0 {
					$cur = { ..$cur, halted: False, ss_dma_block_cnt: 2 }
				}
			} else {
				$cur = { ..$cur, ss_exit_cnt: 0, ss_dma_block: False, ss_dma_block_cnt: 0 }
			}
		}

		if $cur.ss_dma_block_cnt > 0 {
			nd = $cur.ss_dma_block_cnt.minus_wrap(1)
			$cur = { ..$cur, ss_dma_block_cnt: nd }
			if nd == 0 {
				$cur = { ..$cur, ss_dma_block: !$cur.ss_dma_block }
			}
		}

		if $cur.ss_irq_block > 0 {
			ni = $cur.ss_irq_block.minus_wrap(1)
			ni2 = if ni == 1 and State.pending_irqs($cur) != 0 { 0.U8 } else { ni }
			$cur = { ..$cur, ss_irq_block: ni2 }
		}

		if $cur.ss_timers_block > 0 {
			nt = $cur.ss_timers_block.minus_wrap(1)
			$cur = { ..$cur, ss_timers_block: nt }
			if nt == 0 {
				low4 = $cur.timers.div16.bitwise_and(0x0F)
				(t_tmp, tirq1, _) = Timers.tick_m({ ..$cur.timers, div16: low4 }, $cur.double_speed)
				t_zero = Timers.write_div(t_tmp)
				$cur = { ..$cur, timers: t_zero }
				if tirq1 {
					$cur = State.raise_irq($cur, 2)
				}
			}
		}

		$cur = { ..$cur, ss_ppu_block: False }

		# Odd T-cycle subsystems: Timers & Serial
		is_t3 = $cur.total_t_cycles.bitwise_and(3) == 3
		tick_sys = $cur.double_speed or is_t3
		if tick_sys {
			if $cur.ss_timers_block == 0 {
				(t2, tirq, _) = Timers.tick_m($cur.timers, $cur.double_speed)
				$cur = { ..$cur, timers: t2 }
				if tirq { $cur = State.raise_irq($cur, 2) }
			}
			(ser2, sirq) = Serial.tick_m($cur.serial, $cur.is_cgb, $cur.timers.div16)
			$cur = { ..$cur, serial: ser2 }
			if sirq { $cur = State.raise_irq($cur, 3) }
		}

		# PPU dot 2 of this half-cycle
		$cur = tick_ppu_dots($cur, 1, 0)

		# OAM DMA (unless blocked)
		if tick_sys and !$cur.ss_dma_block {
			$cur = tick_oam_dma($cur)
		}

		# APU odd + RTC
		div_now = Timers.read_div($cur.timers)
		a1 = Apu.tick_odd($cur.apu, div_now, $cur.is_cgb, $cur.double_speed, $cur.ss_timers_block > 0)
		cart2 = Cart.tick_rtc($cur.cart, 2)
		{ ..$cur, apu: a1, cart: cart2 }
	}
}

raw_dma_current_byte : State -> U8
raw_dma_current_byte = |s| {
	dma_addr = Bits.make_u16(s.dma.src_hi, s.dma.cursor)
	Bus.raw_read(s, dma_addr)
}

## DMG OAM corruption bug helpers (blargg/oam_bug)
oam_read_w : List(U8), U64 -> U16
oam_read_w = |oam, off| Bits.make_u16(Bits.get_u8(oam, off), Bits.get_u8(oam, off.plus_wrap(1)))

oam_write_w : List(U8), U64, U16 -> List(U8)
oam_write_w = |oam, off, w| {
	o1 = Bits.set_u8(oam, off, Bits.hi_byte(w))
	Bits.set_u8(o1, off.plus_wrap(1), Bits.lo_byte(w))
}

oam_write_row : List(U8), U64, U16, U16, U16, U16 -> List(U8)
oam_write_row = |oam, off, w0, w1, w2, w3| {
	o1 = oam_write_w(oam, off, w0)
	o2 = oam_write_w(o1, off.plus_wrap(2), w1)
	o3 = oam_write_w(o2, off.plus_wrap(4), w2)
	oam_write_w(o3, off.plus_wrap(6), w3)
}

oam_bug_row : State -> U64
oam_bug_row = |s| {
	if s.is_cgb or s.dma.active or !Ppu.lcd_enabled(s.ppu) or s.ppu.mode != 2 or s.ppu.is_glitched_line_0 {
		return 0
	}
	# During Mode 2 (OAM scan), PPU reads 2 sprites (8 bytes = 1 row) every 4 dots.
	# At T0 of Mode 2 M-cycles (dots = 455, 3, 7, ..., 71), active OAM rows are 1..19.
	if s.ppu.dots >= 454 {
		1
	} else if s.ppu.dots < 72 {
		s.ppu.dots.plus_wrap(5).shr_zf_wrap(2).to_u64()
	} else {
		0
	}
}

oam_corrupt_write : State -> State
oam_corrupt_write = |s| {
	row = oam_bug_row(s)
	if row == 0 or row >= 20 {
		return s
	}
	base = row.shl_wrap(3)
	prev = base.minus_wrap(8)
	q0 = oam_read_w(s.oam, prev)
	q1 = oam_read_w(s.oam, prev.plus_wrap(2))
	q2 = oam_read_w(s.oam, prev.plus_wrap(4))
	q3 = oam_read_w(s.oam, prev.plus_wrap(6))
	r0 = oam_read_w(s.oam, base)
	f = r0.bitwise_and(q0.bitwise_or(q2)).bitwise_or(q0.bitwise_and(q2))
	{ ..s, oam: oam_write_row(s.oam, base, f, q1, q2, q3) }
}

oam_corrupt_read : State -> State
oam_corrupt_read = |s| {
	row = oam_bug_row(s)
	if row == 0 or row >= 20 {
		return s
	}
	base = row.shl_wrap(3)
	prev = base.minus_wrap(8)
	q0 = oam_read_w(s.oam, prev)
	q1 = oam_read_w(s.oam, prev.plus_wrap(2))
	q2 = oam_read_w(s.oam, prev.plus_wrap(4))
	q3 = oam_read_w(s.oam, prev.plus_wrap(6))
	r0 = oam_read_w(s.oam, base)
	f = q0.bitwise_or(q2.bitwise_and(r0))
	o1 = oam_write_w(s.oam, prev, f)
	{ ..s, oam: oam_write_row(o1, base, f, q1, q2, q3) }
}

oam_corrupt_read_incdec : State -> State
oam_corrupt_read_incdec = |s| {
	row = oam_bug_row(s)
	if row == 0 or row >= 20 {
		return s
	}
	base = row.shl_wrap(3)
	prev = base.minus_wrap(8)
	var $oam = s.oam
	if row >= 4 and row < 19 {
		p_off = base.minus_wrap(16)
		p0 = oam_read_w($oam, p_off)
		q0 = oam_read_w($oam, prev)
		q1 = oam_read_w($oam, prev.plus_wrap(2))
		q2 = oam_read_w($oam, prev.plus_wrap(4))
		q3 = oam_read_w($oam, prev.plus_wrap(6))
		r0 = oam_read_w($oam, base)
		f = q0.bitwise_and(p0.bitwise_or(q2).bitwise_or(r0)).bitwise_or(p0.bitwise_and(q2).bitwise_and(r0))
		$oam = oam_write_row($oam, p_off, f, q1, q2, q3)
		$oam = oam_write_w($oam, prev, f)
		$oam = oam_write_row($oam, base, f, q1, q2, q3)
	}
	# Followed by standard read corruption
	q0 = oam_read_w($oam, prev)
	q1 = oam_read_w($oam, prev.plus_wrap(2))
	q2 = oam_read_w($oam, prev.plus_wrap(4))
	q3 = oam_read_w($oam, prev.plus_wrap(6))
	r0 = oam_read_w($oam, base)
	f2 = q0.bitwise_or(q2.bitwise_and(r0))
	$oam = oam_write_w($oam, prev, f2)
	$oam = oam_write_row($oam, base, f2, q1, q2, q3)
	{ ..s, oam: $oam }
}

record_irq_t : State, U8 -> State
record_irq_t = |s, t| {
	if t < s.irq_raised_t {
		{ ..s, irq_raised_t: t }
	} else {
		s
	}
}

tick_ppu_dots : State, U16, U8 -> State
tick_ppu_dots = |s, dots, base_t| {
	dma_info = if s.dma.active { Bits.make_u16(s.dma.cursor, raw_dma_current_byte(s)) } else { 0xFFFF }
	(ppu2, vb_irq, stat_irq, entered_hblank, irq_off) = Ppu.tick_dots(s.ppu, s.vram, s.oam, dots, s.is_cgb, s.cgb_mode, s.dma.active, dma_info)
	var $cur = { ..s, ppu: ppu2, total_t_cycles: s.total_t_cycles.plus_wrap(dots.to_u64()) }
	if vb_irq {
		$cur = State.raise_irq($cur, 0)
		if $cur.ie.bitwise_and(0x01) != 0 { $cur = record_irq_t($cur, base_t.plus_wrap(irq_off)) }
	}
	if stat_irq {
		$cur = State.raise_irq($cur, 1)
		if $cur.ie.bitwise_and(0x02) != 0 { $cur = record_irq_t($cur, base_t.plus_wrap(irq_off)) }
	}
	if entered_hblank and !$cur.halted and $cur.dma.hdma_active and $cur.dma.hdma_hblank_mode {
		$cur = { ..$cur, dma: { ..$cur.dma, hdma_pending_hblank: True } }
	}
	$cur
}

m_read_slow : State, U16 -> (State, U8)
m_read_slow = |s_oam, addr| {
	s0 = if s_oam.irq_raised_t == 0xFF { s_oam } else { { ..s_oam, irq_raised_t: 0xFF } }
	if s0.double_speed {
		a0 = Apu.tick_even(s0.apu, s0.is_cgb, True, s0.pc)
		s1 = tick_ppu_dots({ ..s0, apu: a0 }, 1, 0)
		val = Bus.read_now(s1, addr)
		s2 = tick_end_m_cycle(s1, True, 1, 1)
		(s2, val)
	} else {
		div0 = Timers.read_div(s0.timers)
		a0 = Apu.tick_even(s0.apu, s0.is_cgb, False, s0.pc)
		a1 = Apu.tick_odd(a0, div0, s0.is_cgb, False, False)
		a2 = Apu.tick_even(a1, s0.is_cgb, False, s0.pc)
		s1 = tick_ppu_dots({ ..s0, apu: a2 }, 3, 0)
		val = Bus.read_now(s1, addr)
		s2 = tick_end_m_cycle(s1, False, 1, 3)
		(s2, val)
	}
}

read_wram_fast : State, U16 -> U8
read_wram_fast = |s, addr| {
	off = addr.bitwise_and(0x0FFF).to_u64()
	if addr.bitwise_and(0x1000) == 0 {
		Bits.get_u8(s.wram, off)
	} else {
		bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
		Bits.get_u8(s.wram, bank.shl_wrap(12).plus_wrap(off))
	}
}

write_wram_fast : State, U16, U8 -> State
write_wram_fast = |s, addr, val| {
	off = addr.bitwise_and(0x0FFF).to_u64()
	idx = if addr.bitwise_and(0x1000) == 0 {
		off
	} else {
		bank = if s.is_cgb { s.svbk.to_u64() } else { 1 }
		bank.shl_wrap(12).plus_wrap(off)
	}
	{ ..s, wram: Bits.set_u8(s.wram, idx, val) }
}

## Advance all subsystems by 1 complete M-cycle in ONE State update (used by m_internal and ROM/WRAM/HRAM fast paths!)
tick_full_m_cycle : State -> State
tick_full_m_cycle = |s| {
	ds = s.double_speed
	# Handle post-speed-switch DMA unblock countdown if active
	var $dma_blk = s.ss_dma_block
	var $dma_blk_cnt = s.ss_dma_block_cnt
	if $dma_blk_cnt > 0 {
		step_n : U8
		step_n = if ds { 1 } else { 2 }
		if $dma_blk_cnt <= step_n {
			$dma_blk_cnt = 0
			$dma_blk = !$dma_blk
		} else {
			$dma_blk_cnt = $dma_blk_cnt.minus_wrap(step_n)
		}
	}

	div0 = Timers.read_div(s.timers)
	(timers2, timer_irq, _) = Timers.tick_m(s.timers, ds)
	(serial2, serial_irq) = if s.serial.transferring {
		Serial.tick_m(s.serial, s.is_cgb, timers2.div16)
	} else {
		(s.serial, False)
	}
	ppu_dots : U16
	ppu_dots = if ds { 2 } else { 4 }
	dma_info = if s.dma.active { Bits.make_u16(s.dma.cursor, raw_dma_current_byte(s)) } else { 0xFFFF }
	(ppu2, vb_irq, stat_irq, entered_hblank, irq_off) = Ppu.tick_dots(s.ppu, s.vram, s.oam, ppu_dots, s.is_cgb, s.cgb_mode, s.dma.active, dma_info)
	div1 = Timers.read_div(timers2)
	apu2 = if ds {
		Apu.tick_m_ds(s.apu, div1, s.is_cgb, s.pc)
	} else {
		Apu.tick_m_ss(s.apu, div0, div1, s.is_cgb, s.pc)
	}
	cart2 = if s.cart.has_rtc {
		Cart.tick_rtc(s.cart, ppu_dots.to_u32())
	} else {
		s.cart
	}

	s_next = {
		..s,
		irq_raised_t: 0xFF,
		timers: timers2,
		serial: serial2,
		ppu: ppu2,
		apu: apu2,
		cart: cart2,
		ss_dma_block: $dma_blk,
		ss_dma_block_cnt: $dma_blk_cnt,
		total_t_cycles: s.total_t_cycles.plus_wrap(ppu_dots.to_u64()),
	}

	if vb_irq or stat_irq or timer_irq or serial_irq or entered_hblank or (!$dma_blk and (s.dma.active or s.dma.restarting)) {
		handle_m_cycle_events(s_next, vb_irq, stat_irq, timer_irq, serial_irq, entered_hblank, irq_off)
	} else {
		s_next
	}
}

handle_m_cycle_events : State, Bool, Bool, Bool, Bool, Bool, U8 -> State
handle_m_cycle_events = |s, vb_irq, stat_irq, timer_irq, serial_irq, entered_hblank, irq_off| {
	var $cur = s
	if vb_irq {
		$cur = State.raise_irq($cur, 0)
		if $cur.ie.bitwise_and(0x01) != 0 { $cur = record_irq_t($cur, irq_off) }
	}
	if stat_irq {
		$cur = State.raise_irq($cur, 1)
		if $cur.ie.bitwise_and(0x02) != 0 { $cur = record_irq_t($cur, irq_off) }
	}
	if timer_irq {
		$cur = State.raise_irq($cur, 2)
		if $cur.ie.bitwise_and(0x04) != 0 { $cur = record_irq_t($cur, 3) }
	}
	if serial_irq {
		$cur = State.raise_irq($cur, 3)
		if $cur.ie.bitwise_and(0x08) != 0 { $cur = record_irq_t($cur, 3) }
	}
	if entered_hblank and !$cur.halted and $cur.dma.hdma_active and $cur.dma.hdma_hblank_mode {
		$cur = { ..$cur, dma: { ..$cur.dma, hdma_pending_hblank: True } }
	}
	if !$cur.ss_dma_block and ($cur.dma.active or $cur.dma.restarting) {
		$cur = tick_oam_dma($cur)
	}
	$cur
}

tick_end_m_cycle : State, Bool, U16, U8 -> State
tick_end_m_cycle = |s, ds, ppu_dots, base_t| {
	# Handle post-speed-switch DMA unblock countdown if active
	var $dma_blk = s.ss_dma_block
	var $dma_blk_cnt = s.ss_dma_block_cnt
	if $dma_blk_cnt > 0 {
		step_n : U8
		step_n = if ds { 1 } else { 2 }
		if $dma_blk_cnt <= step_n {
			$dma_blk_cnt = 0
			$dma_blk = !$dma_blk
		} else {
			$dma_blk_cnt = $dma_blk_cnt.minus_wrap(step_n)
		}
	}

	# 1. Timers tick at T3
	(timers2, timer_irq, _div_apu_edge) = Timers.tick_m(s.timers, ds)
	# 2. Serial tick at T3 (skip if not transferring)
	(serial2, serial_irq) = if s.serial.transferring {
		Serial.tick_m(s.serial, s.is_cgb, timers2.div16)
	} else {
		(s.serial, False)
	}
	# 3. PPU remaining dots of this M-cycle
	dma_info = if s.dma.active { Bits.make_u16(s.dma.cursor, raw_dma_current_byte(s)) } else { 0xFFFF }
	(ppu2, vb_irq, stat_irq, entered_hblank, irq_off) = Ppu.tick_dots(s.ppu, s.vram, s.oam, ppu_dots, s.is_cgb, s.cgb_mode, s.dma.active, dma_info)
	# 4. APU odd T-cycle tick
	t_inc : U32
	t_inc = if ds { 2 } else { 4 }
	div_after = Timers.read_div(timers2)
	apu2 = Apu.tick_odd(s.apu, div_after, s.is_cgb, ds, False)
	# 5. RTC tick (uses base 4MHz T-cycles; skip if cart has no RTC)
	cart2 = if s.cart.has_rtc { Cart.tick_rtc(s.cart, t_inc) } else { s.cart }

	var $cur = {
		..s,
		timers: timers2,
		serial: serial2,
		ppu: ppu2,
		apu: apu2,
		cart: cart2,
		ss_dma_block: $dma_blk,
		ss_dma_block_cnt: $dma_blk_cnt,
		total_t_cycles: s.total_t_cycles.plus_wrap(ppu_dots.to_u64()),
	}

	if vb_irq {
		$cur = State.raise_irq($cur, 0)
		if $cur.ie.bitwise_and(0x01) != 0 { $cur = record_irq_t($cur, base_t.plus_wrap(irq_off)) }
	}
	if stat_irq {
		$cur = State.raise_irq($cur, 1)
		if $cur.ie.bitwise_and(0x02) != 0 { $cur = record_irq_t($cur, base_t.plus_wrap(irq_off)) }
	}
	if timer_irq {
		$cur = State.raise_irq($cur, 2)
		if $cur.ie.bitwise_and(0x04) != 0 { $cur = record_irq_t($cur, 3) }
	}
	if serial_irq {
		$cur = State.raise_irq($cur, 3)
		if $cur.ie.bitwise_and(0x08) != 0 { $cur = record_irq_t($cur, 3) }
	}
	if entered_hblank and !$cur.halted and $cur.dma.hdma_active and $cur.dma.hdma_hblank_mode {
		$cur = { ..$cur, dma: { ..$cur.dma, hdma_pending_hblank: True } }
	}

	# 6. OAM DMA tick (1 byte per M-cycle unless blocked by speed switch)
	if !$cur.ss_dma_block and ($cur.dma.active or $cur.dma.restarting) {
		$cur = tick_oam_dma($cur)
	}
	$cur
}

tick_oam_dma : State -> State
tick_oam_dma = |s| {
	var $cur = s
	if $cur.dma.active {
		src_addr = Bits.make_u16($cur.dma.src_hi, $cur.dma.cursor)
		byte = Bus.raw_read($cur, src_addr)
		oam2 = Bits.set_u8($cur.oam, $cur.dma.cursor.to_u64(), byte)
		next_cursor = $cur.dma.cursor.plus_wrap(1)
		still_active = next_cursor < 160
		$cur = {
			..$cur,
			oam: oam2,
			dma: { ..$cur.dma, cursor: next_cursor, active: still_active },
		}
	}
	if $cur.dma.restarting {
		next_delay = $cur.dma.delay.minus_wrap(1)
		if next_delay == 0 {
			$cur = {
				..$cur,
				dma: {
					..$cur.dma,
					restarting: False,
					delay: 0,
					active: True,
					src_hi: $cur.dma.pending_src,
					cursor: 0,
				},
			}
		} else {
			$cur = { ..$cur, dma: { ..$cur.dma, delay: next_delay } }
		}
	}
	$cur
}

read_io : State, U16 -> U8
read_io = |s, addr| match addr {
	0xFF00 => Joypad.read_p1(s.joypad)
	0xFF01 => s.serial.sb
	0xFF02 => Serial.read_sc(s.serial, s.is_cgb)
	0xFF04 => Timers.read_div(s.timers)
	0xFF05 => s.timers.tima
	0xFF06 => s.timers.tma
	0xFF07 => Timers.read_tac(s.timers)
	0xFF0F => s.if_reg.bitwise_or(0xE0)
	0xFF40 => s.ppu.lcdc
	0xFF41 => Ppu.read_stat(s.ppu)
	0xFF42 => s.ppu.scy
	0xFF43 => s.ppu.scx
	0xFF44 => s.ppu.ly
	0xFF45 => s.ppu.lyc
	0xFF46 => s.dma.reg
	0xFF47 => s.ppu.bgp
	0xFF48 => s.ppu.obp0
	0xFF49 => s.ppu.obp1
	0xFF4A => s.ppu.wy
	0xFF4B => s.ppu.wx
	0xFF4D => {
		if s.cgb_mode {
			ds_bit : U8
			ds_bit = if s.double_speed { 0x80 } else { 0x00 }
			(0x7E.U8).bitwise_or(ds_bit).bitwise_or(s.key1.bitwise_and(0x01))
		} else {
			0xFF
		}
	}
	0xFF4F => if s.cgb_mode { s.vbk.bitwise_or(0xFE) } else { 0xFF }
	0xFF55 => {
		if s.cgb_mode {
			flag : U8
			flag = if s.dma.hdma_active { 0x00 } else { 0x80 }
			flag.bitwise_or(s.dma.hdma_remaining.bitwise_and(0x7F))
		} else {
			0xFF
		}
	}
	0xFF56 => if s.cgb_mode { s.rp.bitwise_or(0x3E) } else { 0xFF }
	0xFF68 => if s.is_cgb { s.ppu.bcps.bitwise_or(0x40) } else { 0xFF }
	0xFF69 => {
		if s.is_cgb {
			if Ppu.lcd_enabled(s.ppu) and s.ppu.mode == 3 {
				0xFF
			} else {
				Bits.get_u8(s.ppu.bg_cram, s.ppu.bcps.bitwise_and(0x3F).to_u64())
			}
		} else {
			0xFF
		}
	}
	0xFF6A => if s.is_cgb { s.ppu.ocps.bitwise_or(0x40) } else { 0xFF }
	0xFF6B => {
		if s.is_cgb {
			if Ppu.lcd_enabled(s.ppu) and s.ppu.mode == 3 {
				0xFF
			} else {
				Bits.get_u8(s.ppu.obj_cram, s.ppu.ocps.bitwise_and(0x3F).to_u64())
			}
		} else {
			0xFF
		}
	}
	0xFF70 => if s.cgb_mode { s.svbk.bitwise_or(0xF8) } else { 0xFF }
	0xFF72 => if s.is_cgb { s.ff72 } else { 0xFF }
	0xFF73 => if s.is_cgb { s.ff73 } else { 0xFF }
	0xFF74 => if s.cgb_mode { s.ff74 } else { 0xFF }
	0xFF75 => if s.is_cgb { s.ff75.bitwise_or(0x8F) } else { 0xFF }
	0xFF76 => if s.is_cgb { Apu.read_pcm12(s.apu) } else { 0xFF }
	0xFF77 => if s.is_cgb { Apu.read_pcm34(s.apu) } else { 0xFF }
	_ => {
		if addr >= 0xFF10 and addr <= 0xFF3F {
			Apu.read_reg(s.apu, addr, s.is_cgb)
		} else {
			0xFF
		}
	}
}

write_io : State, U16, U8 -> State
write_io = |s, addr, val| match addr {
	0xFF00 => {
		(jp2, irq) = Joypad.write_p1(s.joypad, val)
		s1 = { ..s, joypad: jp2 }
		if irq { State.raise_irq(s1, 4) } else { s1 }
	}
	0xFF01 => { ..s, serial: Serial.write_sb(s.serial, val) }
	0xFF02 => { ..s, serial: Serial.write_sc(s.serial, val, s.is_cgb, s.timers.div16) }
	0xFF04 => { ..s, timers: Timers.write_div(s.timers) }
	0xFF05 => { ..s, timers: Timers.write_tima(s.timers, val) }
	0xFF06 => { ..s, timers: Timers.write_tma(s.timers, val) }
	0xFF07 => { ..s, timers: Timers.write_tac(s.timers, val) }
	0xFF0F => { ..s, if_reg: val.bitwise_or(0xE0) }
	0xFF40 => {
		was_on = Ppu.lcd_enabled(s.ppu)
		prev_mode = s.ppu.stat_mode
		ppu2 = Ppu.write_lcdc(s.ppu, val, s.is_cgb)
		now_off = !Ppu.lcd_enabled(ppu2)
		# Turning LCD off transitions STAT mode from non-0 to 0, triggering 1 HBlank HDMA chunk!
		trigger_hdma = was_on and now_off and prev_mode != 0 and !s.halted and s.dma.hdma_active and s.dma.hdma_hblank_mode
		if trigger_hdma {
			{ ..s, ppu: ppu2, dma: { ..s.dma, hdma_pending_hblank: True } }
		} else {
			{ ..s, ppu: ppu2 }
		}
	}
	0xFF41 => {
		(ppu2, irq) = Ppu.write_stat(s.ppu, val, s.is_cgb)
		s1 = { ..s, ppu: ppu2 }
		if irq { State.raise_irq(s1, 1) } else { s1 }
	}
	0xFF42 => { ..s, ppu: { ..s.ppu, scy: val } }
	0xFF43 => { ..s, ppu: { ..s.ppu, scx: val } }
	0xFF45 => { ..s, ppu: Ppu.write_lyc(s.ppu, val) }
	0xFF46 => { ..s, dma: Dma.start_oam_dma(s.dma, val) }
	0xFF47 => { ..s, ppu: { ..s.ppu, bgp: val } }
	0xFF48 => { ..s, ppu: { ..s.ppu, obp0: val } }
	0xFF49 => { ..s, ppu: { ..s.ppu, obp1: val } }
	0xFF4A => { ..s, ppu: { ..s.ppu, wy: val } }
	0xFF4B => { ..s, ppu: { ..s.ppu, wx: val } }
	0xFF4D => if s.cgb_mode { { ..s, key1: s.key1.bitwise_and(0xFE).bitwise_or(val.bitwise_and(0x01)) } } else { s }
	0xFF4F => if s.cgb_mode { { ..s, vbk: val.bitwise_and(0x01) } } else { s }
	0xFF51 => {
		if s.cgb_mode {
			new_src = s.dma.hdma_src.bitwise_and(0x00F0).bitwise_or(val.to_u16().shl_wrap(8))
			{ ..s, dma: { ..s.dma, hdma_src: new_src } }
		} else {
			s
		}
	}
	0xFF52 => {
		if s.cgb_mode {
			new_src = s.dma.hdma_src.bitwise_and(0xFF00).bitwise_or(val.bitwise_and(0xF0).to_u16())
			{ ..s, dma: { ..s.dma, hdma_src: new_src } }
		} else {
			s
		}
	}
	0xFF53 => {
		if s.cgb_mode {
			new_dst = (0x8000.U16).bitwise_or(s.dma.hdma_dst.bitwise_and(0x00F0)).bitwise_or(val.to_u16().shl_wrap(8))
			{ ..s, dma: { ..s.dma, hdma_dst: new_dst } }
		} else {
			s
		}
	}
	0xFF54 => {
		if s.cgb_mode {
			new_dst = (0x8000.U16).bitwise_or(s.dma.hdma_dst.bitwise_and(0xFF00)).bitwise_or(val.bitwise_and(0xF0).to_u16())
			{ ..s, dma: { ..s.dma, hdma_dst: new_dst } }
		} else {
			s
		}
	}
	0xFF55 => {
		if s.cgb_mode {
			start_hdma(s, val)
		} else {
			s
		}
	}
	0xFF56 => if s.cgb_mode { { ..s, rp: val.bitwise_and(0xC1) } } else { s }
	0xFF68 => if s.is_cgb { { ..s, ppu: { ..s.ppu, bcps: val.bitwise_and(0xBF) } } } else { s }
	0xFF69 => {
		if s.is_cgb {
			idx = s.ppu.bcps.bitwise_and(0x3F)
			auto_inc = s.ppu.bcps.bitwise_and(0x80) != 0
			next_bcps = if auto_inc {
				s.ppu.bcps.bitwise_and(0x80).bitwise_or(idx.plus_wrap(1).bitwise_and(0x3F))
			} else {
				s.ppu.bcps
			}
			new_cram = if Ppu.lcd_enabled(s.ppu) and s.ppu.mode == 3 {
				s.ppu.bg_cram
			} else {
				Bits.set_u8(s.ppu.bg_cram, idx.to_u64(), val)
			}
			{ ..s, ppu: { ..s.ppu, bcps: next_bcps, bg_cram: new_cram } }
		} else {
			s
		}
	}
	0xFF6A => if s.is_cgb { { ..s, ppu: { ..s.ppu, ocps: val.bitwise_and(0xBF) } } } else { s }
	0xFF6B => {
		if s.is_cgb {
			idx = s.ppu.ocps.bitwise_and(0x3F)
			auto_inc = s.ppu.ocps.bitwise_and(0x80) != 0
			next_ocps = if auto_inc {
				s.ppu.ocps.bitwise_and(0x80).bitwise_or(idx.plus_wrap(1).bitwise_and(0x3F))
			} else {
				s.ppu.ocps
			}
			new_cram = if Ppu.lcd_enabled(s.ppu) and s.ppu.mode == 3 {
				s.ppu.obj_cram
			} else {
				Bits.set_u8(s.ppu.obj_cram, idx.to_u64(), val)
			}
			{ ..s, ppu: { ..s.ppu, ocps: next_ocps, obj_cram: new_cram } }
		} else {
			s
		}
	}
	0xFF70 => {
		if s.cgb_mode {
			b = val.bitwise_and(0x07)
			{ ..s, svbk: if b == 0 { 1 } else { b } }
		} else {
			s
		}
	}
	0xFF72 => if s.is_cgb { { ..s, ff72: val } } else { s }
	0xFF73 => if s.is_cgb { { ..s, ff73: val } } else { s }
	0xFF74 => if s.cgb_mode { { ..s, ff74: val } } else { s }
	0xFF75 => if s.is_cgb { { ..s, ff75: val.bitwise_and(0x70) } } else { s }
	_ => {
		if addr >= 0xFF10 and addr <= 0xFF3F {
			{ ..s, apu: Apu.write_reg(s.apu, addr, val) }
		} else {
			s
		}
	}
}

start_hdma : State, U8 -> State
start_hdma = |s, val| {
	is_hblank = val.bitwise_and(0x80) != 0
	blocks = val.bitwise_and(0x7F)
	if s.dma.hdma_active and s.dma.hdma_hblank_mode {
		if !is_hblank {
			# Terminate active HBlank DMA (HDMA5 reads 0x80 | remaining_chunks!)
			return { ..s, dma: { ..s.dma, hdma_active: False, hdma_remaining: blocks, hdma_pending_hblank: False } }
		} else {
			# Writing bit7=1 while already active updates remaining block count
			return { ..s, dma: { ..s.dma, hdma_remaining: blocks } }
		}
	}
	if !is_hblank {
		# GDMA: transfer (blocks + 1) * 16 bytes, consuming 8 M-cycles (SS) or 16 M-cycles (DS) per 16-byte block!
		var $cur = s
		var $src = s.dma.hdma_src
		var $dst = s.dma.hdma_dst
		var $rem_blocks = blocks
		var $done = False
		bank_off : U64
		bank_off = if $cur.vbk == 1 { 0x2000 } else { 0 }
		while !$done {
			var $i = 0.U8
			while $i < 16 {
				valid_src = $src < 0x8000 or ($src >= 0xA000 and $src <= 0xDFFF)
				b = if valid_src { Bus.raw_read($cur, $src) } else { 0xFF }
				vidx = bank_off.plus_wrap($dst.bitwise_and(0x1FFF).to_u64())
				$cur = { ..$cur, vram: Bits.set_u8($cur.vram, vidx, b) }
				$src = $src.plus_wrap(1)
				$dst = $dst.plus_wrap(1)
				if $i.bitwise_and(1) == 1 {
					$cur = Bus.m_internal($cur)
					if $cur.double_speed {
						$cur = Bus.m_internal($cur)
					}
				}
				$i = $i.plus_wrap(1)
			}
			if $dst == 0x0000 {
				# Destination overflow past 0xFFFF aborts transfer & resets dst to 0x8000
				$dst = 0x8000
				$rem_blocks = $rem_blocks.minus_wrap(1)
				$done = True
			} else if $rem_blocks == 0 {
				$rem_blocks = 0xFF
				$done = True
			} else {
				$rem_blocks = $rem_blocks.minus_wrap(1)
			}
		}
		{ ..$cur, dma: { ..$cur.dma, hdma_src: $src, hdma_dst: $dst, hdma_active: False, hdma_remaining: $rem_blocks } }
	} else {
		# HBlank DMA: starts immediately if STAT mode is currently 0 (HBlank or LCD off)
		already_hblank = !Ppu.lcd_enabled(s.ppu) or s.ppu.stat_mode == 0
		{
			..s,
			dma: {
				..s.dma,
				hdma_active: True,
				hdma_hblank_mode: True,
				hdma_remaining: blocks,
				hdma_pending_hblank: already_hblank,
			},
		}
	}
}
