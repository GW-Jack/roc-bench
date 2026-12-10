import Bits
import Cart
import Joypad
import Serial
import Timers
import Dma
import Apu
import Ppu

State := {
	# Hardware model
	is_cgb : Bool,
	cgb_mode : Bool, # True for CGB-enhanced games on CGB; False for DMG or DMG-compat on CGB
	# CPU registers
	a : U8,
	f : U8,
	b : U8,
	c : U8,
	d : U8,
	e : U8,
	h : U8,
	l : U8,
	sp : U16,
	pc : U16,
	ir : U8, # Pipelined instruction register (already-fetched opcode; 0x00 at boot = initial fetch of 0x0100!)
	ime : Bool,
	ime_delay : U8, # 2 -> 1 -> enable IME
	halted : Bool,
	halt_bug : Bool,
	stopped : Bool,
	# Interrupts
	ie : U8,
	if_reg : U8,
	irq_raised_t : U8, # T-cycle (0..3) of last M-cycle when a pending IRQ was newly raised, or 0xFF
	# CGB banking & speed switch & undocumented registers
	vbk : U8, # VRAM bank (0 or 1)
	svbk : U8, # WRAM bank (1..7, 0 maps to 1)
	key1 : U8, # bit 7 = double speed, bit 0 = armed
	double_speed : Bool,
	ss_exit_cnt : U32,
	ss_enter_cnt : U8,
	ss_timers_block : U8,
	ss_irq_block : U8,
	ss_dma_block : Bool,
	ss_dma_block_cnt : U8,
	ss_ppu_block : Bool,
	rp : U8, # FF56 IR port
	ff72 : U8,
	ff73 : U8,
	ff74 : U8,
	ff75 : U8,
	# Memories (flat unique Lists mutated in-place!)
	vram : List(U8), # 16384 bytes (2 x 8KB banks)
	wram : List(U8), # 32768 bytes (8 x 4KB banks)
	oam : List(U8), # 160 bytes
	hram : List(U8), # 127 bytes
	# Subsystems
	cart : Cart,
	joypad : Joypad,
	serial : Serial,
	timers : Timers,
	dma : Dma,
	apu : Apu,
	ppu : Ppu,
	# Cycle counter (base 4MHz T-cycles)
	total_t_cycles : U64,
}.{
	new : List(U8), Bool, Bool, Bool -> State
	new = |rom, is_cgb, capture_serial, generate_audio| {
		cart = Cart.from_rom(rom)
		cgb_flag = Cart.cgb_flag(cart)
		cgb_mode = is_cgb and (cgb_flag.bitwise_and(0x80) != 0)

		# Post-boot register state matching DMG-ABC & CGB-E
		(a, f, b, c, d, e, h, l, init_div) = if is_cgb {
			div_cgb = compute_initial_cgb_div16(rom, cgb_mode)
			if cgb_mode {
				(0x11.U8, 0x80.U8, 0x00.U8, 0x00.U8, 0xFF.U8, 0x56.U8, 0x00.U8, 0x0D.U8, div_cgb)
			} else {
				cksum = if is_nintendo_licensed(rom) { header_title_checksum(rom) } else { 0x00.U8 }
				(hl_hi, hl_lo) = if cksum == 0x43 or cksum == 0x58 { (0x99.U8, 0x1A.U8) } else { (0x00.U8, 0x7C.U8) }
				(0x11.U8, 0x80.U8, cksum, 0x00.U8, 0x00.U8, 0x08.U8, hl_hi, hl_lo, div_cgb)
			}
		} else {
			# DMG-ABC post-boot state (exact mooneye boot_regs-dmgABC + boot_div-dmgABCmgb)
			(0x01.U8, 0xB0.U8, 0x00.U8, 0x13.U8, 0x00.U8, 0xD8.U8, 0x01.U8, 0x4D.U8, 0xABCC.U16)
		}

		init_vram = init_boot_vram(rom, is_cgb, cgb_mode)

		State.{
			is_cgb,
			cgb_mode,
			a,
			f,
			b,
			c,
			d,
			e,
			h,
			l,
			sp: 0xFFFE,
			pc: 0x0100,
			ir: 0x00,
			ime: False,
			ime_delay: 0,
			halted: False,
			halt_bug: False,
			stopped: False,
			ie: 0x00,
			if_reg: 0xE1,
			irq_raised_t: 0xFF,
			vbk: 0,
			svbk: 1,
			key1: 0x7E,
			double_speed: False,
			ss_exit_cnt: 0,
			ss_enter_cnt: 0,
			ss_timers_block: 0,
			ss_irq_block: 0,
			ss_dma_block: False,
			ss_dma_block_cnt: 0,
			ss_ppu_block: False,
			rp: 0x3E,
			ff72: 0x00,
			ff73: 0x00,
			ff74: 0x00,
			ff75: 0x8F,
			vram: init_vram,
			wram: List.repeat(0x00.U8, 32768),
			oam: List.repeat(0x00.U8, 160),
			hram: List.repeat(0x00.U8, 127),
			cart,
			joypad: Joypad.new(),
			serial: Serial.new(capture_serial, init_div),
			timers: Timers.new(init_div),
			dma: Dma.new(is_cgb),
			apu: Apu.new(is_cgb, generate_audio),
			ppu: Ppu.new(is_cgb, cgb_mode),
			total_t_cycles: 0,
		}
	}

	bc : State -> U16
	bc = |s| Bits.make_u16(s.b, s.c)

	de : State -> U16
	de = |s| Bits.make_u16(s.d, s.e)

	hl : State -> U16
	hl = |s| Bits.make_u16(s.h, s.l)

	af : State -> U16
	af = |s| Bits.make_u16(s.a, s.f.bitwise_and(0xF0))

	set_bc : State, U16 -> State
	set_bc = |s, v| { ..s, b: Bits.hi_byte(v), c: Bits.lo_byte(v) }

	set_de : State, U16 -> State
	set_de = |s, v| { ..s, d: Bits.hi_byte(v), e: Bits.lo_byte(v) }

	set_hl : State, U16 -> State
	set_hl = |s, v| { ..s, h: Bits.hi_byte(v), l: Bits.lo_byte(v) }

	set_af : State, U16 -> State
	set_af = |s, v| { ..s, a: Bits.hi_byte(v), f: Bits.lo_byte(v).bitwise_and(0xF0) }

	flag_z : State -> Bool
	flag_z = |s| s.f.bitwise_and(0x80) != 0

	flag_n : State -> Bool
	flag_n = |s| s.f.bitwise_and(0x40) != 0

	flag_h : State -> Bool
	flag_h = |s| s.f.bitwise_and(0x20) != 0

	flag_c : State -> Bool
	flag_c = |s| s.f.bitwise_and(0x10) != 0

	raise_irq : State, U8 -> State
	raise_irq = |s, bit| { ..s, if_reg: s.if_reg.bitwise_or((1.U8).shl_wrap(bit)) }

	pending_irqs : State -> U8
	pending_irqs = |s| s.ie.bitwise_and(s.if_reg).bitwise_and(0x1F)
}

header_title_checksum : List(U8) -> U8
header_title_checksum = |rom| {
	var $sum = 0.U8
	var $i = 0x0134.U64
	while $i <= 0x0143 {
		$sum = $sum.plus_wrap(Bits.get_u8(rom, $i))
		$i = $i.plus_wrap(1)
	}
	$sum
}

is_nintendo_licensed : List(U8) -> Bool
is_nintendo_licensed = |rom| {
	old_lic = Bits.get_u8(rom, 0x014B)
	if old_lic == 0x01 {
		True
	} else if old_lic == 0x33 {
		Bits.get_u8(rom, 0x0144) == 0x30 and Bits.get_u8(rom, 0x0145) == 0x31
	} else {
		False
	}
}

## Exact post-CGB-boot-ROM DIV16 prediction based on cartridge header (passes mooneye boot_div-cgbABCDE!)
compute_initial_cgb_div16 : List(U8), Bool -> U16
compute_initial_cgb_div16 = |rom, cgb_mode| {
	old_lic = Bits.get_u8(rom, 0x014B)
	n0 = Bits.get_u8(rom, 0x0144) == 0x30
	n1 = Bits.get_u8(rom, 0x0145) == 0x31

	if cgb_mode {
		if old_lic == 0x01 {
			0x2FA8
		} else if old_lic == 0x33 {
			if n0 {
				if n1 { 0x2FC8 } else { 0x1EC0 }
			} else {
				0x1E9C
			}
		} else {
			0x1EA0
		}
	} else {
		base_div : U16
		base_div = if old_lic == 0x01 {
			0x0000
		} else if old_lic == 0x33 {
			if n0 {
				if n1 { 0x0020 } else { 0x269C }
			} else {
				0x2678
			}
		} else {
			0x267C
		}
		if base_div > 0x0100 {
			return base_div
		}
		cksum = header_title_checksum(rom)
		fourth = Bits.get_u8(rom, 0x0137)
		cksum_div : U16
		cksum_div = match cksum {
			0x00 => 0x28D4
			0x01 => 0x388C
			0x0C => 0x3634
			0x0D => if fourth == 0x52 { 0x3EC4 } else if fourth == 0x45 { 0x35E8 } else { 0x381C }
			0x10 => 0x34CC
			0x14 => 0x2E44
			0x15 => 0x3144
			0x16 => 0x2D94
			0x17 => 0x347C
			0x18 => if fourth == 0x4B { 0x3BD4 } else if fourth == 0x49 { 0x3728 } else { 0x375C }
			0x19 => 0x29A4
			0x1D => 0x2954
			0x27 => if fourth == 0x42 { 0x3AF4 } else if fourth == 0x4E { 0x3C10 } else { 0x36FC }
			0x28 => if fourth == 0x46 { 0x33EC } else if fourth == 0x41 { 0x3A88 } else { 0x363C }
			0x29 => 0x376C
			0x34 => 0x2AE4
			0x35 => 0x30F4
			0x36 => 0x2D4C
			0x39 => 0x2DF4
			0x3C => 0x2AD4
			0x3D => 0x27D4
			0x3E => 0x328C
			0x3F => 0x34A4
			0x43 => 0x34B4
			0x46 => if fourth == 0x45 { 0x333C } else if fourth == 0x52 { 0x3BE0 } else { 0x360C }
			0x49 => 0x34DC
			0x4B => 0x2D14
			0x4E => 0x356C
			0x52 => 0x385C
			0x58 => 0x356C
			0x59 => 0x2F8C
			0x5C => 0x2F6C
			0x5D => 0x397C
			0x61 => if fourth == 0x45 { 0x374C } else if fourth == 0x41 { 0x3C40 } else { 0x372C }
			0x66 => if fourth == 0x45 { 0x33FC } else if fourth == 0x4C { 0x3758 } else { 0x378C }
			0x67 => 0x38D4
			0x68 => 0x364C
			0x69 => 0x336C
			0x6A => if fourth == 0x4B { 0x3C34 } else if fourth == 0x49 { 0x34A8 } else { 0x37BC }
			0x6B => 0x39DC
			0x6D => 0x39AC
			0x6F => 0x3394
			0x70 => 0x314C
			0x71 => 0x3664
			0x75 => 0x31B4
			0x86 => 0x363C
			0x88 => 0x2C24
			0x8B => 0x368C
			0x8C => 0x29A4
			0x90 => 0x2D44
			0x92 => 0x2EE4
			0x95 => 0x347C
			0x97 => 0x2D04
			0x99 => 0x3214
			0x9A => 0x3104
			0x9C => 0x3484
			0x9D => 0x387C
			0xA2 => 0x35EC
			0xA5 => if fourth == 0x41 { 0x3A5C } else if fourth == 0x52 { 0x34F8 } else { 0x366C }
			0xA8 => 0x306C
			0xAA => 0x2FF4
			0xB3 => if fourth == 0x42 { 0x39D4 } else if fourth == 0x55 { 0x3228 } else if fourth == 0x52 { 0x3CFC } else { 0x3638 }
			0xB7 => 0x36C4
			0xBD => 0x3224
			0xBF => if fourth == 0x20 { 0x357C } else if fourth == 0x43 { 0x3B80 } else { 0x37EC }
			0xC6 => if fourth == 0x41 { 0x3994 } else if fourth == 0x20 { 0x3668 } else { 0x369C }
			0xC9 => 0x2FEC
			0xCE => 0x356C
			0xD1 => 0x2D5C
			0xD3 => if fourth == 0x52 { 0x372C } else if fourth == 0x49 { 0x3CC0 } else { 0x36CC }
			0xDB => 0x2CC4
			0xE0 => 0x382C
			0xE8 => 0x36B4
			0xF0 => 0x353C
			0xF2 => 0x312C
			0xF4 => if fourth == 0x2D { 0x3EC4 } else if fourth == 0x20 { 0x3518 } else { 0x384C }
			0xF6 => 0x355C
			0xF7 => 0x358C
			0xFF => 0x3154
			_ => 0x3784
		}
		base_div.plus_wrap(cksum_div)
	}
}

expand_nibble : U8 -> U8
expand_nibble = |n| {
	b3 = if n.bitwise_and(0x08) != 0 { 0xC0.U8 } else { 0 }
	b2 = if n.bitwise_and(0x04) != 0 { 0x30.U8 } else { 0 }
	b1 = if n.bitwise_and(0x02) != 0 { 0x0C.U8 } else { 0 }
	b0 = if n.bitwise_and(0x01) != 0 { 0x03.U8 } else { 0 }
	b3.bitwise_or(b2).bitwise_or(b1).bitwise_or(b0)
}

## Initialize VRAM with the post-boot-ROM Nintendo logo, (R) symbol (tile 0x19 at 0x8190),
## and tilemap (0x9904..0x992F) left behind by the DMG boot ROM!
init_boot_vram : List(U8), Bool, Bool -> List(U8)
init_boot_vram = |rom, is_cgb, _cgb_mode| {
	var $vram = List.repeat(0x00.U8, 16384)
	if is_cgb {
		return $vram
	}
	# Expand 48-byte Nintendo logo from cartridge header 0x0104..0x0133 to VRAM 0x0010..0x018F
	var $dst = 0x0010.U64
	var $i = 0.U64
	while $i < 48 {
		b = Bits.get_u8(rom, (0x0104.U64).plus_wrap($i))
		hi = expand_nibble(b.shr_zf_wrap(4))
		lo = expand_nibble(b.bitwise_and(0x0F))
		$vram = Bits.set_u8($vram, $dst, hi)
		$vram = Bits.set_u8($vram, $dst.plus_wrap(2), hi)
		$vram = Bits.set_u8($vram, $dst.plus_wrap(4), lo)
		$vram = Bits.set_u8($vram, $dst.plus_wrap(6), lo)
		$dst = $dst.plus_wrap(8)
		$i = $i.plus_wrap(1)
	}
	# (R) trademark tile 0x19 at VRAM 0x0190..0x019F (used by Mealybug Tearoom tests!)
	r_tile = [0x3C.U8, 0x42, 0xB9, 0xA5, 0xB9, 0xA5, 0x42, 0x3C]
	var $j = 0.U64
	while $j < 8 {
		$vram = Bits.set_u8($vram, (0x0190.U64).plus_wrap($j.shl_wrap(1)), Bits.get_u8(r_tile, $j))
		$j = $j.plus_wrap(1)
	}
	# Tilemap at 0x9904..0x9910 and 0x9924..0x992F
	var $k = 0.U64
	while $k < 12 {
		$vram = Bits.set_u8($vram, (0x1904.U64).plus_wrap($k), $k.to_u8_wrap().plus_wrap(1))
		$vram = Bits.set_u8($vram, (0x1924.U64).plus_wrap($k), $k.to_u8_wrap().plus_wrap(13))
		$k = $k.plus_wrap(1)
	}
	$vram = Bits.set_u8($vram, 0x1910, 0x19)
	$vram
}
