import Bits
import Joypad
import Timers
import Ppu
import State
import Bus

Cpu :: [].{
	## Execute one CPU step (either 1 HALT/speed-switch step, 1 interrupt dispatch, or 1 full instruction).
	step : State -> State
	step = |s| {
		# Handle CGB Speed Switch stall (2 base T-cycles per tick)
		if s.ss_exit_cnt > 0 {
			if s.halted and s.ss_irq_block == 0 and State.pending_irqs(s) != 0 {
				# Early wake from speed switch due to pending interrupt!
				s_wake = { ..s, halted: False, ss_exit_cnt: 0, ss_dma_block: False, ss_dma_block_cnt: 0 }
				if s_wake.ime {
					return dispatch_interrupt(s_wake, 0)
				}
				return s_wake
			}
			return Bus.tick_speed_switch_half(s)
		}

		# Handle CGB HBlank HDMA burst if pending
		var $cur = handle_pending_hdma(s)

		# Handle STOP mode (DMG halts PPU; CGB keeps ticking PPU + RTC!)
		if $cur.stopped {
			if $cur.is_cgb {
				return Bus.tick_cgb_stopped($cur)
			} else {
				return { ..$cur, total_t_cycles: $cur.total_t_cycles.plus_wrap(4) }
			}
		}

		pending = State.pending_irqs($cur)

		# If halted, wake on any pending interrupt regardless of IME
		if $cur.halted {
			if pending != 0 {
				$cur = { ..$cur, halted: False }
				# Exact HALT wake extra M-cycles (R - 1 from DocBoy INTERRUPTS_TIMINGS table!)
				extra_m : U8
				extra_m = if $cur.is_cgb {
					if $cur.double_speed {
						if pending.bitwise_and(0x01) != 0 {
							1 # VBlank DS halted: R=2 -> 1 extra M-cycle
						} else if $cur.irq_raised_t == 1 or $cur.irq_raised_t == 3 or $cur.irq_raised_t == 0xFF {
							2 # STAT/Timer/Serial DS halted on odd T: R=3 -> 2 extra M-cycles
						} else {
							1
						}
					} else {
						if $cur.irq_raised_t == 3 or ($cur.irq_raised_t == 0xFF and pending.bitwise_and(0x0C) != 0) {
							2 # CGB SS halted on T3: R=3 -> 2 extra M-cycles (blargg/interrupt_time 0D!)
						} else {
							1 # CGB SS halted on T0/T1/T2: R=2 -> 1 extra M-cycle
						}
					}
				} else {
					# DMG halted: T0 -> R=1 (0 extra), T1/T2/T3(VB/STAT) -> R=2 (1 extra), T3(Timer/Serial) -> R=3 (2 extra)
					if $cur.irq_raised_t == 0 {
						0
					} else if $cur.irq_raised_t == 3 and pending.bitwise_and(0x0C) != 0 {
						2
					} else if $cur.irq_raised_t != 0xFF {
						1
					} else {
						0
					}
				}
				if $cur.ime {
					return dispatch_interrupt($cur, extra_m)
				} else if extra_m > 0 {
					var $em = extra_m
					while $em > 0 {
						$cur = Bus.m_internal($cur)
						$em = $em.minus_wrap(1)
					}
				}
			} else {
				return Bus.halt_step($cur)
			}
		}

		# Check IME & pending interrupt BEFORE executing next pipelined instruction:
		# Hardware IRQ on final T-cycle (T3 in SS, T1/T3 in DS) has R=2 -> execute 1 more instruction first (e.g. DI cancels it!).
		if $cur.ime and pending != 0 {
			defer_irq = if $cur.double_speed {
				$cur.irq_raised_t == 1 or $cur.irq_raised_t == 3
			} else {
				$cur.irq_raised_t == 3
			}
			if !defer_irq {
				return dispatch_interrupt($cur, 0)
			}
		}

		# Execute already-fetched pipelined opcode `ir`, then fetch next opcode into `ir`!
		op = $cur.ir
		if op == 0x10 {
			return exec_stop($cur)
		}
		s1 = exec_opcode($cur, op)
		(s2, next_op) = fetch_opcode(s1)
		# Advance delayed EI at end of instruction (2 -> 1 -> enable IME)
		if s2.ime_delay == 2 {
			{ ..s2, ir: next_op, ime_delay: 1 }
		} else if s2.ime_delay == 1 {
			{ ..s2, ir: next_op, ime: True, ime_delay: 0 }
		} else {
			{ ..s2, ir: next_op }
		}
	}
}

handle_pending_hdma : State -> State
handle_pending_hdma = |s| {
	if !s.dma.hdma_pending_hblank or !s.dma.hdma_active {
		return s
	}
	var $cur = { ..s, dma: { ..s.dma, hdma_pending_hblank: False } }
	var $src = $cur.dma.hdma_src
	var $dst = $cur.dma.hdma_dst
	bank_off : U64
	bank_off = if $cur.vbk == 1 { 0x2000 } else { 0 }
	# Transfer 16 bytes (takes 8 M-cycles in single speed, 16 M-cycles in double speed)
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
	rem = $cur.dma.hdma_remaining
	dst_ovf = $dst == 0x0000
	done = rem == 0 or dst_ovf
	next_rem = if done and !dst_ovf { 0xFF.U8 } else { rem.minus_wrap(1) }
	next_dst = if dst_ovf { 0x8000.U16 } else { $dst }
	{
		..$cur,
		dma: {
			..$cur.dma,
			hdma_src: $src,
			hdma_dst: next_dst,
			hdma_active: !done,
			hdma_remaining: next_rem,
		},
	}
}

fetch_opcode : State -> (State, U8)
fetch_opcode = |s| {
	(s1, op) = Bus.m_read(s, s.pc)
	if s1.halt_bug {
		# HALT bug: PC fails to increment on this fetch!
		({ ..s1, halt_bug: False }, op)
	} else {
		({ ..s1, pc: s1.pc.plus_wrap(1) }, op)
	}
}

read_pc : State -> (State, U8)
read_pc = |s| {
	(s1, v) = Bus.m_read(s, s.pc)
	({ ..s1, pc: s1.pc.plus_wrap(1) }, v)
}

read_pc_u16 : State -> (State, U16)
read_pc_u16 = |s| {
	(s1, lo) = read_pc(s)
	(s2, hi) = read_pc(s1)
	(s2, Bits.make_u16(hi, lo))
}

dispatch_interrupt : State, U8 -> State
dispatch_interrupt = |s, extra_m_cycles| {
	# Exact SM83 5-M-cycle ISR (matching DocBoy isr[0..4]):
	#   isr_m0: cancel prefetched ir (--pc)
	#   isr_m1: internal IDU (--sp)
	#   isr_m2: push PC high byte
	#   isr_m3: select highest IRQ after upper push (mooneye ie_push!), push PC low byte, jump to vec
	#   isr_m4: fetch ISR opcode 0 into `ir`!
	var $s0 = s
	var $ec = extra_m_cycles
	while $ec > 0 {
		$s0 = Bus.m_internal($s0)
		$ec = $ec.minus_wrap(1)
	}
	# isr_m0: decrement PC back to the cancelled instruction
	pc_prev = $s0.pc.minus_wrap(1)
	s1 = Bus.m_internal_idu({ ..$s0, pc: pc_prev }, $s0.pc)
	# isr_m1: internal SP decrement
	s2 = Bus.m_internal_idu(s1, s1.sp)
	# isr_m2: push high byte of PC (note: can overwrite 0xFFFF IE register!)
	sp1 = s2.sp.minus_wrap(1)
	s3 = Bus.m_write({ ..s2, sp: sp1 }, sp1, Bits.hi_byte(s2.pc))
	# Select highest-priority interrupt AFTER upper push (passes mooneye ie_push!)
	pend = State.pending_irqs(s3)
	(vec, mask_clear) = highest_irq_vector(pend)
	# isr_m3: push low byte of PC
	sp2 = s3.sp.minus_wrap(1)
	s4 = Bus.m_write({ ..s3, sp: sp2 }, sp2, Bits.lo_byte(s3.pc))
	# Jump to vector, clear IF bit, disable IME, then isr_m4 fetches ISR opcode 0 into `ir`!
	s5 = {
		..s4,
		pc: vec,
		ime: False,
		if_reg: s4.if_reg.bitwise_and(mask_clear.bitwise_not()),
	}
	(s6, isr_op) = fetch_opcode(s5)
	{ ..s6, ir: isr_op }
}

exec_stop : State -> State
exec_stop = |s| {
	# STOP: Pandocs 8-case behavior table + DocBoy stop_m0 pipelined fetch!
	joypad_pressed = (Joypad.read_p1(s.joypad).bitwise_and(0x0F)) != 0x0F
	pending_irq = State.pending_irqs(s) != 0
	dis_color_t0 = Ppu.lcd_enabled(s.ppu) and s.ppu.mode != 3
	# Advance delayed EI if active
	s_ime = if s.ime_delay == 2 {
		{ ..s, ime_delay: 1 }
	} else if s.ime_delay == 1 {
		{ ..s, ime: True, ime_delay: 0 }
	} else {
		s
	}
	# STOP's M0 fetches (pc++)! If pending_irq -> execute it; else -> ir=0x00 (NOP fetches byte after padding!)
	(s1, next_b) = read_pc(s_ime)
	next_ir = if pending_irq { next_b } else { 0x00.U8 }
	if joypad_pressed {
		if !pending_irq {
			{ ..s1, halted: True, ir: next_ir }
		} else {
			{ ..s1, ir: next_ir }
		}
	} else if s1.cgb_mode and s1.key1.bitwise_and(0x01) != 0 {
		# CGB Speed Switch (read_pc above already consumed STOP's M0: 2 half-ticks in SS, 1 half-tick in DS)
		if !s1.double_speed {
			{
				..s1,
				ir: next_ir,
				halted: True,
				double_speed: True,
				key1: 0x80,
				ss_enter_cnt: 0,
				ss_exit_cnt: 32770,
				ss_irq_block: 1,
				ss_timers_block: 2,
				ss_dma_block: False,
				ss_dma_block_cnt: 1,
				ss_ppu_block: False,
			}
		} else {
			{
				..s1,
				ir: next_ir,
				halted: True,
				key1: s1.key1.bitwise_and(0xFE),
				ss_enter_cnt: 1,
				ss_exit_cnt: 65537,
				ss_irq_block: 0,
				ss_timers_block: 1,
				ss_dma_block: True,
				ss_dma_block_cnt: 0,
				ss_ppu_block: True,
			}
		}
	} else {
		# Enter STOP mode: DMG blanks LCD to white; CGB disables color resolver (black) unless in Mode 3
		if !s1.is_cgb {
			fb2 = List.repeat(0xFFFFFFFF.U32, 23040)
			{ ..s1, ir: next_ir, stopped: True, timers: Timers.write_div(s1.timers), ppu: { ..s1.ppu, fb: fb2 } }
		} else {
			{ ..s1, ir: next_ir, stopped: True, timers: Timers.write_div(s1.timers), ppu: { ..s1.ppu, color_resolver_disabled: dis_color_t0 } }
		}
	}
}

highest_irq_vector : U8 -> (U16, U8)
highest_irq_vector = |pend| {
	if pend.bitwise_and(0x01) != 0 {
		(0x0040, 0x01)
	} else if pend.bitwise_and(0x02) != 0 {
		(0x0048, 0x02)
	} else if pend.bitwise_and(0x04) != 0 {
		(0x0050, 0x04)
	} else if pend.bitwise_and(0x08) != 0 {
		(0x0058, 0x08)
	} else if pend.bitwise_and(0x10) != 0 {
		(0x0060, 0x10)
	} else {
		(0x0000, 0x00)
	}
}

make_flags : Bool, Bool, Bool, Bool -> U8
make_flags = |z, n, h, c| {
	bz : U8
	bz = if z { 0x80 } else { 0 }
	bn : U8
	bn = if n { 0x40 } else { 0 }
	bh : U8
	bh = if h { 0x20 } else { 0 }
	bc : U8
	bc = if c { 0x10 } else { 0 }
	bz.bitwise_or(bn).bitwise_or(bh).bitwise_or(bc)
}

get_r8 : State, U8 -> (State, U8)
get_r8 = |s, idx| match idx {
	0 => (s, s.b)
	1 => (s, s.c)
	2 => (s, s.d)
	3 => (s, s.e)
	4 => (s, s.h)
	5 => (s, s.l)
	6 => Bus.m_read(s, State.hl(s))
	_ => (s, s.a)
}

set_r8 : State, U8, U8 -> State
set_r8 = |s, idx, val| match idx {
	0 => { ..s, b: val }
	1 => { ..s, c: val }
	2 => { ..s, d: val }
	3 => { ..s, e: val }
	4 => { ..s, h: val }
	5 => { ..s, l: val }
	6 => Bus.m_write(s, State.hl(s), val)
	_ => { ..s, a: val }
}

alu_add : State, U8, U8 -> State
alu_add = |s, val, carry_in| {
	a16 = s.a.to_u16()
	v16 = val.to_u16()
	c16 = carry_in.to_u16()
	sum = a16.plus_wrap(v16).plus_wrap(c16)
	res = sum.to_u8_wrap()
	h = s.a.bitwise_and(0x0F).plus_wrap(val.bitwise_and(0x0F)).plus_wrap(carry_in) > 0x0F
	c = sum > 0xFF
	{ ..s, a: res, f: make_flags(res == 0, False, h, c) }
}

alu_sub : State, U8, U8 -> State
alu_sub = |s, val, carry_in| {
	a16 = s.a.to_u16()
	v16 = val.to_u16().plus_wrap(carry_in.to_u16())
	res = a16.minus_wrap(v16).to_u8_wrap()
	h = s.a.bitwise_and(0x0F).to_u16() < val.bitwise_and(0x0F).to_u16().plus_wrap(carry_in.to_u16())
	c = a16 < v16
	{ ..s, a: res, f: make_flags(res == 0, True, h, c) }
}

alu_cp : State, U8 -> State
alu_cp = |s, val| {
	res = s.a.minus_wrap(val)
	h = s.a.bitwise_and(0x0F) < val.bitwise_and(0x0F)
	c = s.a < val
	{ ..s, f: make_flags(res == 0, True, h, c) }
}

alu_and : State, U8 -> State
alu_and = |s, val| {
	res = s.a.bitwise_and(val)
	{ ..s, a: res, f: make_flags(res == 0, False, True, False) }
}

alu_xor : State, U8 -> State
alu_xor = |s, val| {
	res = s.a.bitwise_xor(val)
	{ ..s, a: res, f: make_flags(res == 0, False, False, False) }
}

alu_or : State, U8 -> State
alu_or = |s, val| {
	res = s.a.bitwise_or(val)
	{ ..s, a: res, f: make_flags(res == 0, False, False, False) }
}

alu_inc : U8, U8 -> (U8, U8)
alu_inc = |val, old_f| {
	res = val.plus_wrap(1)
	h = val.bitwise_and(0x0F) == 0x0F
	c = old_f.bitwise_and(0x10) != 0
	(res, make_flags(res == 0, False, h, c))
}

alu_dec : U8, U8 -> (U8, U8)
alu_dec = |val, old_f| {
	res = val.minus_wrap(1)
	h = val.bitwise_and(0x0F) == 0x00
	c = old_f.bitwise_and(0x10) != 0
	(res, make_flags(res == 0, True, h, c))
}

alu_add_hl : State, U16 -> State
alu_add_hl = |s, val| {
	hl = State.hl(s)
	sum32 = hl.to_u32().plus_wrap(val.to_u32())
	h = hl.bitwise_and(0x0FFF).plus_wrap(val.bitwise_and(0x0FFF)) > 0x0FFF
	c = sum32 > 0xFFFF
	z = State.flag_z(s)
	s1 = State.set_hl(s, sum32.to_u16_wrap())
	Bus.m_internal({ ..s1, f: make_flags(z, False, h, c) })
}

alu_daa : State -> State
alu_daa = |s| {
	var $a = s.a
	var $c = State.flag_c(s)
	n = State.flag_n(s)
	h = State.flag_h(s)
	if !n {
		if $c or $a > 0x99 {
			$a = $a.plus_wrap(0x60)
			$c = True
		}
		if h or $a.bitwise_and(0x0F) > 0x09 {
			$a = $a.plus_wrap(0x06)
		}
	} else {
		if $c {
			$a = $a.minus_wrap(0x60)
		}
		if h {
			$a = $a.minus_wrap(0x06)
		}
	}
	{ ..s, a: $a, f: make_flags($a == 0, n, False, $c) }
}

push_u16 : State, U16 -> State
push_u16 = |s, val| {
	s1 = Bus.m_internal_idu(s, s.sp)
	sp1 = s1.sp.minus_wrap(1)
	s2 = Bus.m_write({ ..s1, sp: sp1 }, sp1, Bits.hi_byte(val))
	sp2 = s2.sp.minus_wrap(1)
	Bus.m_write({ ..s2, sp: sp2 }, sp2, Bits.lo_byte(val))
}

pop_u16 : State -> (State, U16)
pop_u16 = |s| {
	(s1, lo) = Bus.m_read_incdec(s, s.sp)
	sp1 = s1.sp.plus_wrap(1)
	(s2, hi) = Bus.m_read_incdec({ ..s1, sp: sp1 }, sp1)
	sp2 = s2.sp.plus_wrap(1)
	({ ..s2, sp: sp2 }, Bits.make_u16(hi, lo))
}

cond_met : State, U8 -> Bool
cond_met = |s, cc| match cc {
	0 => !State.flag_z(s) # NZ
	1 => State.flag_z(s) # Z
	2 => !State.flag_c(s) # NC
	_ => State.flag_c(s) # C
}

exec_jr : State, Bool -> State
exec_jr = |s, take| {
	(s1, off) = read_pc(s)
	if take {
		target = Bits.add_signed_u16(s1.pc, off)
		Bus.m_internal({ ..s1, pc: target })
	} else {
		s1
	}
}

exec_jp : State, Bool -> State
exec_jp = |s, take| {
	(s1, addr) = read_pc_u16(s)
	if take {
		Bus.m_internal({ ..s1, pc: addr })
	} else {
		s1
	}
}

exec_call : State, Bool -> State
exec_call = |s, take| {
	(s1, addr) = read_pc_u16(s)
	if take {
		s2 = push_u16(s1, s1.pc)
		{ ..s2, pc: addr }
	} else {
		s1
	}
}

exec_ret_cc : State, Bool -> State
exec_ret_cc = |s, take| {
	s1 = Bus.m_internal(s)
	if take {
		(s2, addr) = pop_u16(s1)
		Bus.m_internal({ ..s2, pc: addr })
	} else {
		s1
	}
}

exec_rst : State, U16 -> State
exec_rst = |s, vec| {
	s1 = push_u16(s, s.pc)
	{ ..s1, pc: vec }
}

exec_opcode : State, U8 -> State
exec_opcode = |s, op| {
	# Fast block dispatch for 0x40..0x7F (LD r, r' and HALT) and 0x80..0xBF (ALU A, r)
	if op >= 0x40 and op <= 0x7F {
		if op == 0x76 {
			# HALT
			if !s.ime and State.pending_irqs(s) != 0 {
				return { ..s, halt_bug: True }
			}
			return { ..s, halted: True }
		}
		dst = op.shr_zf_wrap(3).bitwise_and(0x07)
		src = op.bitwise_and(0x07)
		(s1, val) = get_r8(s, src)
		return set_r8(s1, dst, val)
	}

	if op >= 0x80 and op <= 0xBF {
		src = op.bitwise_and(0x07)
		(s1, val) = get_r8(s, src)
		alu_op = op.shr_zf_wrap(3).bitwise_and(0x07)
		return match alu_op {
			0 => alu_add(s1, val, 0)
			1 => alu_add(s1, val, if State.flag_c(s1) { 1 } else { 0 })
			2 => alu_sub(s1, val, 0)
			3 => alu_sub(s1, val, if State.flag_c(s1) { 1 } else { 0 })
			4 => alu_and(s1, val)
			5 => alu_xor(s1, val)
			6 => alu_or(s1, val)
			_ => alu_cp(s1, val)
		}
	}

	match op {
		0x00 => s # NOP
		0x01 => {
			(s1, v) = read_pc_u16(s)
			State.set_bc(s1, v)
		}
		0x02 => Bus.m_write(s, State.bc(s), s.a)
		0x03 => {
			v = State.bc(s)
			Bus.m_internal_idu(State.set_bc(s, v.plus_wrap(1)), v)
		}
		0x04 => {
			(r, nf) = alu_inc(s.b, s.f)
			{ ..s, b: r, f: nf }
		}
		0x05 => {
			(r, nf) = alu_dec(s.b, s.f)
			{ ..s, b: r, f: nf }
		}
		0x06 => {
			(s1, v) = read_pc(s)
			{ ..s1, b: v }
		}
		0x07 => {
			# RLCA
			c = s.a.shr_zf_wrap(7).bitwise_and(1)
			res = s.a.shl_wrap(1).bitwise_or(c)
			{ ..s, a: res, f: make_flags(False, False, False, c != 0) }
		}
		0x08 => {
			# LD (nn), SP
			(s1, addr) = read_pc_u16(s)
			s2 = Bus.m_write(s1, addr, Bits.lo_byte(s1.sp))
			Bus.m_write(s2, addr.plus_wrap(1), Bits.hi_byte(s2.sp))
		}
		0x09 => alu_add_hl(s, State.bc(s))
		0x0A => {
			(s1, v) = Bus.m_read(s, State.bc(s))
			{ ..s1, a: v }
		}
		0x0B => {
			v = State.bc(s)
			Bus.m_internal_idu(State.set_bc(s, v.minus_wrap(1)), v)
		}
		0x0C => {
			(r, nf) = alu_inc(s.c, s.f)
			{ ..s, c: r, f: nf }
		}
		0x0D => {
			(r, nf) = alu_dec(s.c, s.f)
			{ ..s, c: r, f: nf }
		}
		0x0E => {
			(s1, v) = read_pc(s)
			{ ..s1, c: v }
		}
		0x0F => {
			# RRCA
			c = s.a.bitwise_and(1)
			res = s.a.shr_zf_wrap(1).bitwise_or(c.shl_wrap(7))
			{ ..s, a: res, f: make_flags(False, False, False, c != 0) }
		}
		0x10 => s # Handled directly by exec_stop in Cpu.step
		0x11 => {
			(s1, v) = read_pc_u16(s)
			State.set_de(s1, v)
		}
		0x12 => Bus.m_write(s, State.de(s), s.a)
		0x13 => {
			v = State.de(s)
			Bus.m_internal_idu(State.set_de(s, v.plus_wrap(1)), v)
		}
		0x14 => {
			(r, nf) = alu_inc(s.d, s.f)
			{ ..s, d: r, f: nf }
		}
		0x15 => {
			(r, nf) = alu_dec(s.d, s.f)
			{ ..s, d: r, f: nf }
		}
		0x16 => {
			(s1, v) = read_pc(s)
			{ ..s1, d: v }
		}
		0x17 => {
			# RLA
			old_c : U8
			old_c = if State.flag_c(s) { 1 } else { 0 }
			new_c = s.a.shr_zf_wrap(7).bitwise_and(1) != 0
			res = s.a.shl_wrap(1).bitwise_or(old_c)
			{ ..s, a: res, f: make_flags(False, False, False, new_c) }
		}
		0x18 => exec_jr(s, True)
		0x19 => alu_add_hl(s, State.de(s))
		0x1A => {
			(s1, v) = Bus.m_read(s, State.de(s))
			{ ..s1, a: v }
		}
		0x1B => {
			v = State.de(s)
			Bus.m_internal_idu(State.set_de(s, v.minus_wrap(1)), v)
		}
		0x1C => {
			(r, nf) = alu_inc(s.e, s.f)
			{ ..s, e: r, f: nf }
		}
		0x1D => {
			(r, nf) = alu_dec(s.e, s.f)
			{ ..s, e: r, f: nf }
		}
		0x1E => {
			(s1, v) = read_pc(s)
			{ ..s1, e: v }
		}
		0x1F => {
			# RRA
			old_c : U8
			old_c = if State.flag_c(s) { 0x80 } else { 0 }
			new_c = s.a.bitwise_and(1) != 0
			res = s.a.shr_zf_wrap(1).bitwise_or(old_c)
			{ ..s, a: res, f: make_flags(False, False, False, new_c) }
		}
		0x20 => exec_jr(s, cond_met(s, 0))
		0x21 => {
			(s1, v) = read_pc_u16(s)
			State.set_hl(s1, v)
		}
		0x22 => {
			# LD (HL+), A
			hl = State.hl(s)
			s1 = State.set_hl(s, hl.plus_wrap(1))
			Bus.m_write(s1, hl, s1.a)
		}
		0x23 => {
			v = State.hl(s)
			Bus.m_internal_idu(State.set_hl(s, v.plus_wrap(1)), v)
		}
		0x24 => {
			(r, nf) = alu_inc(s.h, s.f)
			{ ..s, h: r, f: nf }
		}
		0x25 => {
			(r, nf) = alu_dec(s.h, s.f)
			{ ..s, h: r, f: nf }
		}
		0x26 => {
			(s1, v) = read_pc(s)
			{ ..s1, h: v }
		}
		0x27 => alu_daa(s)
		0x28 => exec_jr(s, cond_met(s, 1))
		0x29 => alu_add_hl(s, State.hl(s))
		0x2A => {
			# LD A, (HL+)
			hl = State.hl(s)
			(s1, v) = Bus.m_read_incdec(s, hl)
			State.set_hl({ ..s1, a: v }, hl.plus_wrap(1))
		}
		0x2B => {
			v = State.hl(s)
			Bus.m_internal_idu(State.set_hl(s, v.minus_wrap(1)), v)
		}
		0x2C => {
			(r, nf) = alu_inc(s.l, s.f)
			{ ..s, l: r, f: nf }
		}
		0x2D => {
			(r, nf) = alu_dec(s.l, s.f)
			{ ..s, l: r, f: nf }
		}
		0x2E => {
			(s1, v) = read_pc(s)
			{ ..s1, l: v }
		}
		0x2F => {
			# CPL
			{ ..s, a: s.a.bitwise_not(), f: make_flags(State.flag_z(s), True, True, State.flag_c(s)) }
		}
		0x30 => exec_jr(s, cond_met(s, 2))
		0x31 => {
			(s1, v) = read_pc_u16(s)
			{ ..s1, sp: v }
		}
		0x32 => {
			# LD (HL-), A
			hl = State.hl(s)
			s1 = State.set_hl(s, hl.minus_wrap(1))
			Bus.m_write(s1, hl, s1.a)
		}
		0x33 => Bus.m_internal_idu({ ..s, sp: s.sp.plus_wrap(1) }, s.sp)
		0x34 => {
			# INC (HL)
			hl = State.hl(s)
			(s1, v) = Bus.m_read(s, hl)
			(r, nf) = alu_inc(v, s1.f)
			Bus.m_write({ ..s1, f: nf }, hl, r)
		}
		0x35 => {
			# DEC (HL)
			hl = State.hl(s)
			(s1, v) = Bus.m_read(s, hl)
			(r, nf) = alu_dec(v, s1.f)
			Bus.m_write({ ..s1, f: nf }, hl, r)
		}
		0x36 => {
			# LD (HL), n
			(s1, v) = read_pc(s)
			Bus.m_write(s1, State.hl(s1), v)
		}
		0x37 => {
			# SCF
			{ ..s, f: make_flags(State.flag_z(s), False, False, True) }
		}
		0x38 => exec_jr(s, cond_met(s, 3))
		0x39 => alu_add_hl(s, s.sp)
		0x3A => {
			# LD A, (HL-)
			hl = State.hl(s)
			(s1, v) = Bus.m_read_incdec(s, hl)
			State.set_hl({ ..s1, a: v }, hl.minus_wrap(1))
		}
		0x3B => Bus.m_internal_idu({ ..s, sp: s.sp.minus_wrap(1) }, s.sp)
		0x3C => {
			(r, nf) = alu_inc(s.a, s.f)
			{ ..s, a: r, f: nf }
		}
		0x3D => {
			(r, nf) = alu_dec(s.a, s.f)
			{ ..s, a: r, f: nf }
		}
		0x3E => {
			(s1, v) = read_pc(s)
			{ ..s1, a: v }
		}
		0x3F => {
			# CCF
			{ ..s, f: make_flags(State.flag_z(s), False, False, !State.flag_c(s)) }
		}
		0xC0 => exec_ret_cc(s, cond_met(s, 0))
		0xC1 => {
			(s1, v) = pop_u16(s)
			State.set_bc(s1, v)
		}
		0xC2 => exec_jp(s, cond_met(s, 0))
		0xC3 => exec_jp(s, True)
		0xC4 => exec_call(s, cond_met(s, 0))
		0xC5 => push_u16(s, State.bc(s))
		0xC6 => {
			(s1, v) = read_pc(s)
			alu_add(s1, v, 0)
		}
		0xC7 => exec_rst(s, 0x00)
		0xC8 => exec_ret_cc(s, cond_met(s, 1))
		0xC9 => {
			(s1, addr) = pop_u16(s)
			Bus.m_internal({ ..s1, pc: addr })
		}
		0xCA => exec_jp(s, cond_met(s, 1))
		0xCB => {
			(s1, cb_op) = read_pc(s)
			exec_cb(s1, cb_op)
		}
		0xCC => exec_call(s, cond_met(s, 1))
		0xCD => exec_call(s, True)
		0xCE => {
			(s1, v) = read_pc(s)
			alu_add(s1, v, if State.flag_c(s1) { 1 } else { 0 })
		}
		0xCF => exec_rst(s, 0x08)
		0xD0 => exec_ret_cc(s, cond_met(s, 2))
		0xD1 => {
			(s1, v) = pop_u16(s)
			State.set_de(s1, v)
		}
		0xD2 => exec_jp(s, cond_met(s, 2))
		0xD4 => exec_call(s, cond_met(s, 2))
		0xD5 => push_u16(s, State.de(s))
		0xD6 => {
			(s1, v) = read_pc(s)
			alu_sub(s1, v, 0)
		}
		0xD7 => exec_rst(s, 0x10)
		0xD8 => exec_ret_cc(s, cond_met(s, 3))
		0xD9 => {
			# RETI
			(s1, addr) = pop_u16(s)
			Bus.m_internal({ ..s1, pc: addr, ime: True, ime_delay: 0 })
		}
		0xDA => exec_jp(s, cond_met(s, 3))
		0xDC => exec_call(s, cond_met(s, 3))
		0xDE => {
			(s1, v) = read_pc(s)
			alu_sub(s1, v, if State.flag_c(s1) { 1 } else { 0 })
		}
		0xDF => exec_rst(s, 0x18)
		0xE0 => {
			# LDH (n), A
			(s1, off) = read_pc(s)
			Bus.m_write(s1, Bits.make_u16(0xFF, off), s1.a)
		}
		0xE1 => {
			(s1, v) = pop_u16(s)
			State.set_hl(s1, v)
		}
		0xE2 => Bus.m_write(s, Bits.make_u16(0xFF, s.c), s.a)
		0xE5 => push_u16(s, State.hl(s))
		0xE6 => {
			(s1, v) = read_pc(s)
			alu_and(s1, v)
		}
		0xE7 => exec_rst(s, 0x20)
		0xE8 => {
			# ADD SP, e8 (4 M-cycles total: op, e8, internal, internal)
			(s1, off) = read_pc(s)
			s2 = Bus.m_internal(s1)
			sp_lo = Bits.lo_byte(s2.sp)
			h = sp_lo.bitwise_and(0x0F).plus_wrap(off.bitwise_and(0x0F)) > 0x0F
			c = sp_lo.to_u16().plus_wrap(off.to_u16()) > 0xFF
			new_sp = Bits.add_signed_u16(s2.sp, off)
			Bus.m_internal({ ..s2, sp: new_sp, f: make_flags(False, False, h, c) })
		}
		0xE9 => { ..s, pc: State.hl(s) } # JP (HL) - 1 M-cycle!
		0xEA => {
			# LD (nn), A
			(s1, addr) = read_pc_u16(s)
			Bus.m_write(s1, addr, s1.a)
		}
		0xEE => {
			(s1, v) = read_pc(s)
			alu_xor(s1, v)
		}
		0xEF => exec_rst(s, 0x28)
		0xF0 => {
			# LDH A, (n)
			(s1, off) = read_pc(s)
			(s2, v) = Bus.m_read(s1, Bits.make_u16(0xFF, off))
			{ ..s2, a: v }
		}
		0xF1 => {
			(s1, v) = pop_u16(s)
			State.set_af(s1, v)
		}
		0xF2 => {
			(s1, v) = Bus.m_read(s, Bits.make_u16(0xFF, s.c))
			{ ..s1, a: v }
		}
		0xF3 => { ..s, ime: False, ime_delay: 0 } # DI
		0xF5 => push_u16(s, State.af(s))
		0xF6 => {
			(s1, v) = read_pc(s)
			alu_or(s1, v)
		}
		0xF7 => exec_rst(s, 0x30)
		0xF8 => {
			# LD HL, SP+e8 (3 M-cycles total: op, e8, internal)
			(s1, off) = read_pc(s)
			sp_lo = Bits.lo_byte(s1.sp)
			h = sp_lo.bitwise_and(0x0F).plus_wrap(off.bitwise_and(0x0F)) > 0x0F
			c = sp_lo.to_u16().plus_wrap(off.to_u16()) > 0xFF
			res = Bits.add_signed_u16(s1.sp, off)
			s2 = State.set_hl(s1, res)
			Bus.m_internal({ ..s2, f: make_flags(False, False, h, c) })
		}
		0xF9 => Bus.m_internal({ ..s, sp: State.hl(s) }) # LD SP, HL
		0xFA => {
			# LD A, (nn)
			(s1, addr) = read_pc_u16(s)
			(s2, v) = Bus.m_read(s1, addr)
			{ ..s2, a: v }
		}
		0xFB => {
			# EI: enables IME after next instruction (2 -> 1 at end of EI -> True at end of next instr)
			if !s.ime and s.ime_delay == 0 {
				{ ..s, ime_delay: 2 }
			} else {
				s
			}
		}
		0xFE => {
			(s1, v) = read_pc(s)
			alu_cp(s1, v)
		}
		0xFF => exec_rst(s, 0x38)
		_ => s # Illegal opcodes freeze real hardware; no-op here
	}
}

exec_cb : State, U8 -> State
exec_cb = |s, op| {
	reg = op.bitwise_and(0x07)
	(s1, val) = get_r8(s, reg)
	group = op.shr_zf_wrap(6)
	sub = op.shr_zf_wrap(3).bitwise_and(0x07)

	match group {
		0 => {
			# Shifts & rotates
			(res, c) = match sub {
				0 => {
					# RLC
					bit7 = val.shr_zf_wrap(7).bitwise_and(1)
					(val.shl_wrap(1).bitwise_or(bit7), bit7 != 0)
				}
				1 => {
					# RRC
					bit0 = val.bitwise_and(1)
					(val.shr_zf_wrap(1).bitwise_or(bit0.shl_wrap(7)), bit0 != 0)
				}
				2 => {
					# RL
					old_c : U8
					old_c = if State.flag_c(s1) { 1 } else { 0 }
					(val.shl_wrap(1).bitwise_or(old_c), val.shr_zf_wrap(7).bitwise_and(1) != 0)
				}
				3 => {
					# RR
					old_c : U8
					old_c = if State.flag_c(s1) { 0x80 } else { 0 }
					(val.shr_zf_wrap(1).bitwise_or(old_c), val.bitwise_and(1) != 0)
				}
				4 => {
					# SLA
					(val.shl_wrap(1), val.shr_zf_wrap(7).bitwise_and(1) != 0)
				}
				5 => {
					# SRA (arithmetic right shift preserves bit 7)
					(val.shr_zf_wrap(1).bitwise_or(val.bitwise_and(0x80)), val.bitwise_and(1) != 0)
				}
				6 => {
					# SWAP
					(val.shl_wrap(4).bitwise_or(val.shr_zf_wrap(4)), False)
				}
				_ => {
					# SRL
					(val.shr_zf_wrap(1), val.bitwise_and(1) != 0)
				}
			}
			s2 = { ..s1, f: make_flags(res == 0, False, False, c) }
			set_r8(s2, reg, res)
		}
		1 => {
			# BIT b, r (NOTE: does NOT write back to (HL)!)
			is_zero = val.shr_zf_wrap(sub).bitwise_and(1) == 0
			{ ..s1, f: make_flags(is_zero, False, True, State.flag_c(s1)) }
		}
		2 => {
			# RES b, r
			res = Bits.clear_bit_u8(val, sub)
			set_r8(s1, reg, res)
		}
		_ => {
			# SET b, r
			res = Bits.set_bit_u8(val, sub)
			set_r8(s1, reg, res)
		}
	}
}
