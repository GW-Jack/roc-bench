import Bits

# PPU main phases
p_oam_even : U8
p_oam_even = 0
p_oam_odd : U8
p_oam_odd = 1
p_oam_77 : U8
p_oam_77 = 2
p_oam_done : U8
p_oam_done = 3
p_oam_after_on : U8
p_oam_after_on = 4
p_oam_after_on_78 : U8
p_oam_after_on_78 = 5
p_oam_after_on_79 : U8
p_oam_after_on_79 = 6
p_pix_dummy_lx0 : U8
p_pix_dummy_lx0 = 7
p_pix_discard_lx0 : U8
p_pix_discard_lx0 = 8
p_pix_discard_wx0 : U8
p_pix_discard_wx0 = 9
p_pix_lx0 : U8
p_pix_lx0 = 10
p_pix_lx8 : U8
p_pix_lx8 = 11
p_hblank : U8
p_hblank = 12
p_hblank_452 : U8
p_hblank_452 = 13
p_hblank_453 : U8
p_hblank_453 = 14
p_hblank_454 : U8
p_hblank_454 = 15
p_hblank_455 : U8
p_hblank_455 = 16
p_hblank_last : U8
p_hblank_last = 17
p_hblank_last_453 : U8
p_hblank_last_453 = 18
p_hblank_last_454 : U8
p_hblank_last_454 = 19
p_hblank_last_455 : U8
p_hblank_last_455 = 20
p_hblank_first_on : U8
p_hblank_first_on = 21
p_vblank : U8
p_vblank = 22
p_vblank_453 : U8
p_vblank_453 = 23
p_vblank_454 : U8
p_vblank_454 = 24
p_vblank_455 : U8
p_vblank_455 = 25
p_vblank_last : U8
p_vblank_last = 26
p_vblank_last_2 : U8
p_vblank_last_2 = 27
p_vblank_last_3 : U8
p_vblank_last_3 = 28
p_vblank_last_4 : U8
p_vblank_last_4 = 29
p_vblank_last_7 : U8
p_vblank_last_7 = 30
p_vblank_last_453 : U8
p_vblank_last_453 = 31
p_vblank_last_454 : U8
p_vblank_last_454 = 32
p_vblank_last_455 : U8
p_vblank_last_455 = 33

# Pixel Fetcher states
f_bgwin_tile_0 : U8
f_bgwin_tile_0 = 0
f_bg_tile_1 : U8
f_bg_tile_1 = 1
f_bg_low_0 : U8
f_bg_low_0 = 2
f_bg_low_1 : U8
f_bg_low_1 = 3
f_bg_high_0 : U8
f_bg_high_0 = 4
f_bg_high_1 : U8
f_bg_high_1 = 5
f_win_tile_1 : U8
f_win_tile_1 = 6
f_win_low_0 : U8
f_win_low_0 = 7
f_win_low_1 : U8
f_win_low_1 = 8
f_win_high_0 : U8
f_win_high_0 = 9
f_win_high_1 : U8
f_win_high_1 = 10
f_obj_tile_0 : U8
f_obj_tile_0 = 11
f_obj_tile_1 : U8
f_obj_tile_1 = 12
f_obj_low_0 : U8
f_obj_low_0 = 13
f_obj_low_1 : U8
f_obj_low_1 = 14
f_obj_high_0 : U8
f_obj_high_0 = 15
f_obj_high_1 : U8
f_obj_high_1 = 16
f_idle : U8
f_idle = 17
f_win_activating : U8
f_win_activating = 18

Ppu := {
	# I/O registers
	lcdc : U8,
	stat : U8, # bits 3..6 interrupt enables
	scy : U8,
	scx : U8,
	ly : U8,
	lyc : U8,
	bgp : U8,
	obp0 : U8,
	obp1 : U8,
	wy : U8,
	wx : U8,
	# CGB palette registers
	bcps : U8,
	ocps : U8,
	bg_cram : List(U8),
	obj_cram : List(U8),
	# Previous-dot register latches (DMG 1-dot pipeline quirks!)
	last_lcdc : U8,
	last_bgp : U8,
	last_wx : U8,
	last_ly : U8,
	last_lyc : U8,
	# Bus locks visible to CPU (exact dot timing for lcdon_timing / lcdon_write_timing!)
	oam_locked : Bool,
	vram_locked : Bool,
	# Main state machine
	phase : U8,
	mode : U8, # 0=HBlank, 1=VBlank, 2=OAM, 3=Transfer
	dots : U16, # dot within scanline (0..455)
	lyc_eq : Bool,
	enable_lyc_eq : Bool,
	stat_irq_line : Bool,
	pending_stat_irq : Bool,
	is_glitched_line_0 : Bool,
	glitched_hblank_delay : U8,
	vblank_last_stat_glitch : Bool,
	# DMG 1-dot STAT write bug pipeline
	pending_stat_write : Bool,
	pending_stat_val : U8,
	# Reported STAT mode (updated by tick_stat)
	stat_mode : U8,
	# OAM Scan state
	oam_scan_idx : U8,
	oam_count : U8,
	oam_served_mask : U16,
	oam_latched_y : U8,
	oam_latched_x : U8,
	oam_entries : List(U32), # preallocated len 10: (oam_idx << 16) | (y << 8) | x
	# Pixel Transfer & FIFO state (packed U64 registers -> zero heap allocations!)
	lx : U8, # 0..168 (0..7 = offscreen/left border, 8..167 = visible pixels 0..159)
	scx_to_discard : U8,
	scx_discarded : U8,
	bg_fifo : U64, # 8 bytes: each byte = (prio << 5) | (pal << 2) | cid
	bg_fifo_len : U8,
	obj_fifo_cid : U64, # 8 bytes: color index 0..3
	obj_fifo_attr : U64, # 8 bytes: OAM attribute byte
	obj_fifo_oam : U64, # 8 bytes: OAM index 0..39
	obj_fifo_x : U64, # 8 bytes: sprite X coord
	obj_fifo_len : U8,
	# Fetcher state
	fetch_state : U8,
	push_enabled : Bool,
	pending_bg_fill : Bool,
	fetching_sprite : Bool,
	# BG/Win fetcher data
	bwf_lx : U8,
	bwf_tile_num : U8,
	bwf_tile_attr : U8,
	bwf_scy : U8,
	psf_low : U8,
	psf_high : U8,
	cached_has_data : Bool,
	cached_low : U8,
	cached_high : U8,
	cached_attr : U8,
	# Window state
	w_active_for_frame : Bool,
	w_activating : Bool,
	w_active : Bool,
	w_just_activated : Bool,
	w_wly : U8,
	w_tile_x : U8,
	# Sprite fetcher data
	of_oam_idx : U8,
	of_y : U8,
	of_x : U8,
	of_tile_num : U8,
	of_attr : U8,
	of_low : U8,
	of_high : U8,
	# Frame output
	color_resolver_disabled : Bool,
	frame_ready : Bool,
	fb : List(U32),
}.{
	new : Bool, Bool -> Ppu
	new = |is_cgb, cgb_mode| {
		# Post-boot state matching DMG-ABC (LY=0, dot 403 of line 153, dots%4==3, STAT=0x85)
		# and CGB (CGB game: LY=0x90 dot 163; DMG-compat: LY=0x94 dot 351, both dots%4==3!)
		init_phase = if is_cgb { p_vblank } else { p_vblank_last_7 }
		init_dots : U16
		init_dots = if is_cgb {
			if cgb_mode { 163 } else { 351 }
		} else {
			395
		}
		init_ly : U8
		init_ly = if is_cgb {
			if cgb_mode { 0x90 } else { 0x94 }
		} else {
			0x00
		}
		init_lyc_eq = !is_cgb

		# Initialize CGB CRAM: default DMG-compat palettes when running a DMG game on CGB!
		var $bg_cram = List.repeat(0xFF.U8, 64)
		var $obj_cram = List.repeat(0xFF.U8, 64)
		if is_cgb and !cgb_mode {
			# Default CGB boot ROM DMG-compat palette (index 0: dark green BG, red/orange OBJ)
			def_bg = [0xFF.U8, 0x7F, 0xEF, 0x1B, 0x80, 0x61, 0x00, 0x00]
			def_obj = [0xFF.U8, 0x7F, 0x1F, 0x42, 0xF2, 0x1C, 0x00, 0x00]
			var $pi = 0.U64
			while $pi < 8 {
				$bg_cram = Bits.set_u8($bg_cram, $pi, Bits.get_u8(def_bg, $pi))
				ov = Bits.get_u8(def_obj, $pi)
				$obj_cram = Bits.set_u8($obj_cram, $pi, ov)
				$obj_cram = Bits.set_u8($obj_cram, $pi.plus_wrap(8), ov)
				$pi = $pi.plus_wrap(1)
			}
		}

		Ppu.{
			lcdc: 0x91,
			stat: 0x00,
			scy: 0x00,
			scx: 0x00,
			ly: init_ly,
			lyc: 0x00,
			bgp: 0xFC,
			obp0: 0xFF,
			obp1: 0xFF,
			wy: 0x00,
			wx: 0x00,
			bcps: 0xC8,
			ocps: 0xD0,
			bg_cram: $bg_cram,
			obj_cram: $obj_cram,
			last_lcdc: 0x91,
			last_bgp: 0xFC,
			last_wx: 0x00,
			last_ly: init_ly,
			last_lyc: 0x00,
			oam_locked: False,
			vram_locked: False,
			phase: init_phase,
			mode: 1,
			dots: init_dots,
			lyc_eq: init_lyc_eq,
			enable_lyc_eq: True,
			stat_irq_line: False,
			pending_stat_irq: False,
			is_glitched_line_0: False,
			glitched_hblank_delay: 0,
			vblank_last_stat_glitch: False,
			pending_stat_write: False,
			pending_stat_val: 0,
			stat_mode: 1,
			oam_scan_idx: 0,
			oam_count: 0,
			oam_served_mask: 0,
			oam_latched_y: 0,
			oam_latched_x: 0,
			oam_entries: List.repeat(0.U32, 10),
			lx: 0,
			scx_to_discard: 0,
			scx_discarded: 0,
			bg_fifo: 0,
			bg_fifo_len: 0,
			obj_fifo_cid: 0,
			obj_fifo_attr: 0,
			obj_fifo_oam: 0,
			obj_fifo_x: 0,
			obj_fifo_len: 0,
			fetch_state: f_bgwin_tile_0,
			push_enabled: False,
			pending_bg_fill: False,
			fetching_sprite: False,
			bwf_lx: 0,
			bwf_tile_num: 0,
			bwf_tile_attr: 0,
			bwf_scy: 0,
			psf_low: 0,
			psf_high: 0,
			cached_has_data: False,
			cached_low: 0,
			cached_high: 0,
			cached_attr: 0,
			w_active_for_frame: False,
			w_activating: False,
			w_active: False,
			w_just_activated: False,
			w_wly: 0xFF,
			w_tile_x: 0,
			of_oam_idx: 0,
			of_y: 0,
			of_x: 0,
			of_tile_num: 0,
			of_attr: 0,
			of_low: 0,
			of_high: 0,
			color_resolver_disabled: False,
			frame_ready: False,
			fb: List.repeat(0xFFFFFFFF.U32, 23040),
		}
	}

	lcd_enabled : Ppu -> Bool
	lcd_enabled = |p| p.lcdc.bitwise_and(0x80) != 0

	read_stat : Ppu -> U8
	read_stat = |p| {
		lyc_bit : U8
		lyc_bit = if p.lyc_eq { 0x04 } else { 0x00 }
		if !Ppu.lcd_enabled(p) {
			(0x80.U8).bitwise_or(p.stat.bitwise_and(0x78)).bitwise_or(lyc_bit)
		} else {
			(0x80.U8).bitwise_or(p.stat.bitwise_and(0x78)).bitwise_or(lyc_bit).bitwise_or(p.stat_mode.bitwise_and(0x03))
		}
	}

	write_lcdc : Ppu, U8, Bool -> Ppu
	write_lcdc = |p, val, is_cgb| {
		was_on = Ppu.lcd_enabled(p)
		now_on = val.bitwise_and(0x80) != 0
		if was_on and !now_on {
			# Turn LCD OFF
			{
				..p,
				lcdc: val,
				dots: 0,
				ly: 0,
				last_ly: 0,
				mode: 2,
				stat_mode: 0,
				phase: p_oam_after_on,
				is_glitched_line_0: True,
				glitched_hblank_delay: 0,
				vblank_last_stat_glitch: False,
				enable_lyc_eq: True,
				oam_locked: False,
				vram_locked: False,
				oam_count: 0,
				oam_scan_idx: 0,
				oam_served_mask: 0,
				w_active_for_frame: False,
				w_wly: 0xFF,
			}
		} else if !was_on and now_on {
			# Turn LCD ON: check LYC == 0 immediately (no IRQ on enable unless enabled)
			eq = 0 == p.lyc
			{
				..p,
				lcdc: val,
				last_lcdc: val,
				last_lyc: p.lyc,
				lyc_eq: eq,
				dots: 0,
				ly: 0,
				last_ly: 0,
				mode: 2,
				stat_mode: 0,
				phase: p_oam_after_on,
				is_glitched_line_0: True,
				glitched_hblank_delay: 0,
				vblank_last_stat_glitch: False,
				enable_lyc_eq: True,
				oam_locked: False,
				vram_locked: False,
				w_active_for_frame: False,
				w_wly: 0xFF,
			}
		} else {
			_ = is_cgb
			{ ..p, lcdc: val }
		}
	}

	write_stat : Ppu, U8, Bool -> (Ppu, Bool)
	write_stat = |p, val, is_cgb| {
		if is_cgb {
			({ ..p, stat: val.bitwise_and(0x78) }, False)
		} else {
			# On DMG, STAT write takes effect 1 dot later; for 1 dot it acts as if 0xFF was written!
			({ ..p, stat: 0x78, pending_stat_write: True, pending_stat_val: val.bitwise_and(0x78) }, False)
		}
	}

	write_lyc : Ppu, U8 -> Ppu
	write_lyc = |p, val| { ..p, lyc: val }

	## Step PPU by `count` T-cycles (dots).
	## Returns (updated Ppu, vblank_irq, stat_irq, entered_hblank, earliest_irq_offset).
	tick_dots : Ppu, List(U8), List(U8), U16, Bool, Bool, Bool, U16 -> (Ppu, Bool, Bool, Bool, U8)
	tick_dots = |p, vram, oam, count, is_cgb, cgb_mode, dma_active, dma_info| {
		# Fast path 1: LCD completely off and no pending DMG STAT write
		if !Ppu.lcd_enabled(p) and !p.pending_stat_write {
			return (p, False, False, False, 0xFF)
		}

		# Fast path 2: Idle HBlank / VBlank, Mode 2 OAM Scan, or Mode 3 Pixel Transfer batch!
		if !p.pending_stat_write and !p.pending_stat_irq {
			regs_stable = p.last_ly == p.ly and p.last_lyc == p.lyc and p.last_lcdc == p.lcdc and p.last_bgp == p.bgp and p.last_wx == p.wx
			wy_stable = p.w_active_for_frame or p.lcdc.bitwise_and(0x20) == 0 or p.ly != p.wy
			if regs_stable and wy_stable {
				eq = compute_lyc_eq(p, is_cgb)
				lyc_irq = (p.stat.bitwise_and(0x40) != 0) and eq
				hb_irq = (p.stat.bitwise_and(0x08) != 0) and (p.mode == 0)
				vb_irq_st = if is_cgb {
					(p.stat.bitwise_and(0x10) != 0) and (p.mode == 1)
				} else {
					(p.stat.bitwise_and(0x30) != 0) and (p.mode == 1)
				}
				line = lyc_irq or hb_irq or vb_irq_st
				if eq == p.lyc_eq and line == p.stat_irq_line and p.stat_mode == p.mode {
					# 2a. Idle HBlank / VBlank (~48% of frame)
					if (p.phase == p_hblank or p.phase == p_hblank_last or p.phase == p_vblank or p.phase == p_vblank_last_7) and p.dots.plus_wrap(count) < 452 {
						return ({ ..p, dots: p.dots.plus_wrap(count) }, False, False, False, 0xFF)
					}
					# 2b. Mode 3 Pixel Transfer scalar fast loop (both BG & Window, zero intermediate Ppu copies!)
					if p.phase == p_pix_lx8 and !p.w_activating and !p.w_just_activated and !p.fetching_sprite and p.lx.to_u16().plus_wrap(count) < 168 {
						wx16 = p.wx.to_u16()
						lx16 = p.lx.to_u16()
						wx_safe = !p.w_active_for_frame or (wx16.plus_wrap(1) < lx16) or (wx16 >= lx16.plus_wrap(count))
						fetch_ok = if p.w_active {
							p.lcdc.bitwise_and(0x20) != 0 and (p.fetch_state == 0 or (p.fetch_state >= 6 and p.fetch_state <= 10) or p.fetch_state == f_idle)
						} else {
							p.fetch_state <= 5 or p.fetch_state == f_idle
						}
						if wx_safe and fetch_ok and !has_sprite_in_range(p, count) {
							return (fast_mode3_dots(p, vram, count, is_cgb, cgb_mode), False, False, False, 0xFF)
						}
					}
					# 2c. Mode 2 OAM Scan scalar fast loop (~16% of frame, zero intermediate Ppu copies!)
					if (p.phase == p_oam_even or p.phase == p_oam_odd) and !dma_active and !p.is_glitched_line_0 and !p.vblank_last_stat_glitch and p.dots.plus_wrap(count) < 75 {
						return (fast_oam_scan_dots(p, oam, count), False, False, False, 0xFF)
					}
				}
			}
		}

		var $cur = p
		var $vb_irq = False
		var $st_irq = False
		var $hblank_enter = False
		var $irq_off = 0xFF.U8
		var $idx = 0.U8

		while $idx.to_u16() < count {
			if Ppu.lcd_enabled($cur) {
				# 1. Advance current PPU phase by 1 dot
				($cur, vb, hb) = step_phase($cur, vram, oam, is_cgb, cgb_mode, dma_active, dma_info)
				if vb {
					$vb_irq = True
					if $irq_off == 0xFF { $irq_off = $idx }
				}
				if hb { $hblank_enter = True }

				# 2. Check window WY condition EVERY dot while LCD is enabled
				if !$cur.w_active_for_frame and $cur.lcdc.bitwise_and(0x20) != 0 and $cur.ly == $cur.wy {
					$cur = { ..$cur, w_active_for_frame: True }
				}

				# 3. Update LYC==LY and check STAT interrupt AFTER phase update!
				($cur, sirq) = check_stat_dot($cur, is_cgb)
				if sirq {
					$st_irq = True
					if $irq_off == 0xFF { $irq_off = $idx }
				}

				# 4. Latch previous-dot register values (skip record copy if unchanged!)
				if $cur.last_lcdc != $cur.lcdc or $cur.last_bgp != $cur.bgp or $cur.last_wx != $cur.wx or $cur.last_ly != $cur.ly or $cur.last_lyc != $cur.lyc {
					$cur = {
						..$cur,
						last_lcdc: $cur.lcdc,
						last_bgp: $cur.bgp,
						last_wx: $cur.wx,
						last_ly: $cur.ly,
						last_lyc: $cur.lyc,
					}
				}
			}

			# 5. Apply pending DMG STAT write (1 dot after write_stat)
			if $cur.pending_stat_write {
				$cur = { ..$cur, stat: $cur.pending_stat_val, pending_stat_write: False }
			}

			# 6. Update reported STAT mode (only copy if changed!)
			force_hb = $cur.mode == 2 and ($cur.is_glitched_line_0 or dma_active or (!is_cgb and $cur.vblank_last_stat_glitch))
			sm = if force_hb { 0.U8 } else { $cur.mode }
			if sm != $cur.stat_mode {
				$cur = { ..$cur, stat_mode: sm }
			}

			$idx = $idx.plus_wrap(1)
		}

		($cur, $vb_irq, $st_irq, $hblank_enter, $irq_off)
	}
}

# ---- STAT IRQ Helpers ----

compute_lyc_eq : Ppu, Bool -> Bool
compute_lyc_eq = |p, is_cgb| {
	if is_cgb {
		if p.enable_lyc_eq { p.last_lyc == p.last_ly } else { p.lyc_eq }
	} else {
		p.enable_lyc_eq and (p.last_lyc == p.last_ly)
	}
}

check_stat_dot : Ppu, Bool -> (Ppu, Bool)
check_stat_dot = |p, is_cgb| {
	eq = compute_lyc_eq(p, is_cgb)
	if p.pending_stat_irq {
		({ ..p, pending_stat_irq: False, lyc_eq: eq }, True)
	} else {
		lyc_irq = (p.stat.bitwise_and(0x40) != 0) and eq
		hb_irq = (p.stat.bitwise_and(0x08) != 0) and (p.mode == 0)
		vb_irq = if is_cgb {
			(p.stat.bitwise_and(0x10) != 0) and (p.mode == 1)
		} else {
			# On DMG, VBlank STAT IRQ fires if EITHER VBlank (bit 4) OR OAM (bit 5) STAT bit is set!
			(p.stat.bitwise_and(0x30) != 0) and (p.mode == 1)
		}
		line = lyc_irq or hb_irq or vb_irq
		rising = !p.stat_irq_line and line
		if !rising and line == p.stat_irq_line and eq == p.lyc_eq {
			(p, False)
		} else {
			({ ..p, stat_irq_line: line, pending_stat_irq: rising, lyc_eq: eq }, False)
		}
	}
}

trigger_oam_stat_irq : Ppu, Bool -> Ppu
trigger_oam_stat_irq = |p, do_not_clear| {
	lyc_eq_cur = (p.stat.bitwise_and(0x40) != 0) and (p.last_lyc == p.last_ly)
	lyc_eq_next = (p.stat.bitwise_and(0x40) != 0) and (p.last_lyc == p.last_ly.plus_wrap(1))
	oam_en = p.stat.bitwise_and(0x20) != 0
	irq = oam_en or lyc_eq_cur
	pend = (!p.stat_irq_line and irq) or p.pending_stat_irq
	if do_not_clear {
		{ ..p, pending_stat_irq: pend }
	} else if lyc_eq_next {
		{ ..p, pending_stat_irq: pend, stat_irq_line: irq }
	} else {
		{ ..p, pending_stat_irq: pend }
	}
}

# ---- Main Phase Dispatch ----

step_phase : Ppu, List(U8), List(U8), Bool, Bool, Bool, U16 -> (Ppu, Bool, Bool)
step_phase = |p, vram, oam, is_cgb, cgb_mode, dma_active, dma_byte| match p.phase {
	# ---- OAM SCAN ----
	0 => {
		# p_oam_even
		p1 = oam_scan_flush(p, oam, dma_active, dma_byte)
		nd = p1.dots.plus_wrap(1)
		np = if nd == 77 { p_oam_77 } else { p_oam_odd }
		({ ..p1, dots: nd, phase: np }, False, False)
	}
	1 => {
		# p_oam_odd
		p1 = oam_scan_request(p, oam, dma_active, dma_byte)
		oam_lock = if !is_cgb and p1.dots == 75 { False } else { p1.oam_locked }
		({ ..p1, dots: p1.dots.plus_wrap(1), oam_locked: oam_lock, phase: p_oam_even }, False, False)
	}
	2 => {
		# p_oam_77
		({ ..p, dots: 78, oam_locked: True, vram_locked: True, phase: p_oam_done }, False, False)
	}
	3 => {
		# p_oam_done
		nd = p.dots.plus_wrap(1)
		if nd == 79 {
			({ ..p, dots: nd, mode: 3 }, False, False)
		} else {
			(enter_pixel_transfer({ ..p, dots: nd }), False, False)
		}
	}
	4 => {
		# p_oam_after_on (glitched line 0 after LCD turn on: 78 dots with OAM unlocked)
		nd = p.dots.plus_wrap(1)
		if nd == 78 {
			oam_lock = if is_cgb { True } else { False }
			({ ..p, dots: nd, oam_locked: oam_lock, phase: p_oam_after_on_78 }, False, False)
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	5 => {
		# p_oam_after_on_78
		({ ..p, dots: 79, mode: 3, oam_locked: True, vram_locked: True, phase: p_oam_after_on_79 }, False, False)
	}
	6 => {
		# p_oam_after_on_79
		(enter_pixel_transfer({ ..p, dots: 80 }), False, False)
	}

	# ---- PIXEL TRANSFER (MODE 3) ----
	7 => {
		# p_pix_dummy_lx0 (dots 80..82 -> at 83 fill dummy BG tile and sample SCX % 8)
		nd = p.dots.plus_wrap(1)
		if nd == 83 {
			disc = p.scx.bitwise_and(0x07)
			p1 = { ..p, dots: nd, bg_fifo: 0, bg_fifo_len: 8, scx_to_discard: disc, scx_discarded: 0 }
			if disc > 0 {
				p2 = check_window_activation(p1, is_cgb)
				np = if p2.w_activating { p_pix_discard_wx0 } else { p_pix_discard_lx0 }
				({ ..p2, phase: np }, False, False)
			} else {
				({ ..p1, phase: p_pix_lx0 }, False, False)
			}
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	8 => {
		# p_pix_discard_lx0 (discard initial SCX % 8 pixels without incrementing LX)
		var $cur = handle_pending_bg_fill(p, cgb_mode)
		if bg_fifo_can_pop($cur, is_cgb) {
			$cur = pop_bg_only($cur)
			next_d = $cur.scx_discarded.plus_wrap(1)
			$cur = { ..$cur, scx_discarded: next_d }
			if next_d == $cur.scx_to_discard {
				$cur = { ..$cur, phase: p_pix_lx0 }
			}
		}
		$cur = tick_fetcher($cur, vram, oam, is_cgb, cgb_mode, dma_active, dma_byte)
		$cur = handle_fetcher_push($cur, is_cgb, oam, dma_active, dma_byte)
		({ ..$cur, dots: $cur.dots.plus_wrap(1) }, False, False)
	}
	9 => {
		# p_pix_discard_wx0 (WX==0 with SCX%8>0 delays 1 dot)
		p1 = handle_pending_win_activation(p)
		({ ..p1, phase: p_pix_discard_lx0, dots: p1.dots.plus_wrap(1) }, False, False)
	}
	10 => {
		# p_pix_lx0 (LX in 0..7: pop FIFO without outputting to LCD)
		var $cur = if p.w_activating { handle_pending_win_activation(p) } else { p }
		if $cur.pending_bg_fill { $cur = handle_pending_bg_fill($cur, cgb_mode) }
		var $inc_lx = False
		if bg_fifo_can_pop($cur, is_cgb) {
			$cur = pop_bg_and_obj_discard($cur)
			$inc_lx = True
			if $cur.lx.plus_wrap(1) == 8 {
				$cur = { ..$cur, phase: p_pix_lx8 }
			}
			if $cur.w_active_for_frame and !$cur.w_active {
				$cur = check_window_activation($cur, is_cgb)
			}
		}
		if $cur.fetch_state != f_idle {
			$cur = tick_fetcher($cur, vram, oam, is_cgb, cgb_mode, dma_active, dma_byte)
		}
		if $cur.push_enabled and !$cur.fetching_sprite {
			$cur = handle_fetcher_push($cur, is_cgb, oam, dma_active, dma_byte)
		}
		if $inc_lx {
			({ ..$cur, lx: $cur.lx.plus_wrap(1), dots: $cur.dots.plus_wrap(1) }, False, False)
		} else {
			({ ..$cur, dots: $cur.dots.plus_wrap(1) }, False, False)
		}
	}
	11 => {
		# p_pix_lx8 (LX in 8..167: mix BG & OBJ pixels and push to LCD!)
		var $cur = if p.w_activating { handle_pending_win_activation(p) } else { p }
		if $cur.pending_bg_fill { $cur = handle_pending_bg_fill($cur, cgb_mode) }
		var $inc_lx = False
		if bg_fifo_can_pop($cur, is_cgb) {
			$cur = push_lcd_pixel($cur, is_cgb, cgb_mode)
			$inc_lx = True
			if $cur.lx.plus_wrap(1) == 168 {
				$cur = { ..$cur, lx: 168, dots: $cur.dots.plus_wrap(1) }
				(p_hb, entered_hb) = enter_hblank($cur)
				return (p_hb, False, entered_hb)
			}
			if $cur.w_active_for_frame and !$cur.w_active {
				$cur = check_window_activation($cur, is_cgb)
			}
		}
		if $cur.fetch_state != f_idle {
			$cur = tick_fetcher($cur, vram, oam, is_cgb, cgb_mode, dma_active, dma_byte)
		}
		if $cur.push_enabled and !$cur.fetching_sprite {
			$cur = handle_fetcher_push($cur, is_cgb, oam, dma_active, dma_byte)
		}
		if $inc_lx {
			({ ..$cur, lx: $cur.lx.plus_wrap(1), dots: $cur.dots.plus_wrap(1) }, False, False)
		} else {
			({ ..$cur, dots: $cur.dots.plus_wrap(1) }, False, False)
		}
	}

	# ---- HBLANK (MODE 0) ----
	12 => {
		# p_hblank (ly < 143)
		nd = p.dots.plus_wrap(1)
		if nd == 452 {
			oam_lock = if is_cgb { True } else { p.oam_locked }
			({ ..p, dots: nd, oam_locked: oam_lock, phase: p_hblank_452 }, False, False)
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	13 => {
		# p_hblank_452
		p1 = trigger_oam_stat_irq(p, False)
		({ ..p1, dots: 453, phase: p_hblank_453 }, False, False)
	}
	14 => {
		# p_hblank_453
		p1 = reset_oam_scan({ ..p, oam_locked: True, enable_lyc_eq: False, ly: p.ly.plus_wrap(1) })
		p2 = oam_scan_request(p1, oam, dma_active, dma_byte)
		({ ..p2, dots: 454, phase: p_hblank_454 }, False, False)
	}
	15 => {
		# p_hblank_454
		p1 = oam_scan_flush(p, oam, dma_active, dma_byte)
		({ ..p1, enable_lyc_eq: True, mode: 2, dots: 455, phase: p_hblank_455 }, False, False)
	}
	16 => {
		# p_hblank_455
		p1 = oam_scan_request(p, oam, dma_active, dma_byte)
		({ ..p1, dots: 0, phase: p_oam_even }, False, False)
	}
	17 => {
		# p_hblank_last (ly == 143)
		nd = p.dots.plus_wrap(1)
		if nd == 453 {
			p1 = trigger_oam_stat_irq(p, True)
			({ ..p1, dots: nd, phase: p_hblank_last_453 }, False, False)
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	18 => {
		# p_hblank_last_453
		({ ..p, enable_lyc_eq: False, ly: 144, dots: 454, phase: p_hblank_last_454 }, False, False)
	}
	19 => {
		# p_hblank_last_454
		next_mode = if is_cgb { p.mode } else { 1 }
		({ ..p, enable_lyc_eq: True, mode: next_mode, dots: 455, phase: p_hblank_last_455 }, False, False)
	}
	20 => {
		# p_hblank_last_455 -> enter VBlank!
		({ ..p, dots: 0, mode: 1, frame_ready: True, phase: p_vblank }, True, False)
	}
	21 => {
		# p_hblank_first_on (glitched line 0 HBlank delay: release VRAM/OAM at +1, mode=0 at +2)
		nd = p.dots.plus_wrap(1)
		gd = p.glitched_hblank_delay.plus_wrap(1)
		if gd == 1 {
			({ ..p, dots: nd, glitched_hblank_delay: gd, vram_locked: False, oam_locked: False }, False, False)
		} else {
			({ ..p, dots: nd, glitched_hblank_delay: gd, mode: 0, is_glitched_line_0: False, phase: p_hblank }, False, True)
		}
	}

	# ---- VBLANK (MODE 1) ----
	22 => {
		# p_vblank (ly 144..152)
		nd = p.dots.plus_wrap(1)
		if nd == 453 {
			({ ..p, dots: nd, phase: p_vblank_453 }, False, False)
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	23 => {
		# p_vblank_453
		({ ..p, ly: p.ly.plus_wrap(1), enable_lyc_eq: False, dots: 454, phase: p_vblank_454 }, False, False)
	}
	24 => {
		# p_vblank_454
		({ ..p, enable_lyc_eq: True, dots: 455, phase: p_vblank_455 }, False, False)
	}
	25 => {
		# p_vblank_455
		np = if p.ly == 153 { p_vblank_last } else { p_vblank }
		({ ..p, dots: 0, phase: np }, False, False)
	}
	26 => {
		# p_vblank_last (line 153 dots 0..1)
		nd = p.dots.plus_wrap(1)
		if nd == 2 {
			next_ly = if is_cgb { p.ly } else { 0 }
			({ ..p, ly: next_ly, dots: nd, phase: p_vblank_last_2 }, False, False)
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	27 => {
		# p_vblank_last_2
		({ ..p, enable_lyc_eq: False, dots: 3, phase: p_vblank_last_3 }, False, False)
	}
	28 => {
		# p_vblank_last_3
		next_ly = if is_cgb { 0 } else { p.ly }
		({ ..p, ly: next_ly, dots: 4, phase: p_vblank_last_4 }, False, False)
	}
	29 => {
		# p_vblank_last_4 (dots 4..6 -> at 7 re-enable LYC==LY!)
		nd = p.dots.plus_wrap(1)
		if nd == 7 {
			({ ..p, enable_lyc_eq: True, dots: nd, phase: p_vblank_last_7 }, False, False)
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	30 => {
		# p_vblank_last_7 (dots 7..452)
		nd = p.dots.plus_wrap(1)
		if nd == 453 {
			({ ..p, dots: nd, phase: p_vblank_last_453 }, False, False)
		} else {
			({ ..p, dots: nd }, False, False)
		}
	}
	31 => {
		# p_vblank_last_453 (acquire OAM, scan entry 0, DMG STAT glitch -> Mode 0)
		p1 = reset_oam_scan({ ..p, oam_locked: True })
		p2 = oam_scan_request(p1, oam, dma_active, dma_byte)
		glitch = !is_cgb
		next_mode = if !is_cgb { 2 } else { p2.mode }
		({ ..p2, vblank_last_stat_glitch: glitch, mode: next_mode, dots: 454, phase: p_vblank_last_454 }, False, False)
	}
	32 => {
		# p_vblank_last_454
		p1 = oam_scan_flush(p, oam, dma_active, dma_byte)
		({ ..p1, dots: 455, phase: p_vblank_last_455 }, False, False)
	}
	_ => {
		# p_vblank_last_455 -> start new frame at line 0 OAM scan!
		p1 = oam_scan_request(p, oam, dma_active, dma_byte)
		p2 = {
			..p1,
			dots: 0,
			mode: 2,
			vblank_last_stat_glitch: False,
			w_active_for_frame: False,
			w_wly: 0xFF,
			phase: p_oam_even,
		}
		(trigger_oam_stat_irq(p2, False), False, False)
	}
}

# ---- Mode Transitions ----

enter_pixel_transfer : Ppu -> Ppu
enter_pixel_transfer = |p| {
	{
		..p,
		mode: 3,
		oam_locked: True,
		vram_locked: True,
		phase: p_pix_dummy_lx0,
		lx: 0,
		bg_fifo: 0,
		bg_fifo_len: 0,
		obj_fifo_cid: 0,
		obj_fifo_attr: 0,
		obj_fifo_oam: 0,
		obj_fifo_x: 0,
		obj_fifo_len: 0,
		fetch_state: f_bgwin_tile_0,
		push_enabled: False,
		pending_bg_fill: False,
		fetching_sprite: False,
		bwf_lx: 0,
		bwf_tile_num: 0,
		bwf_tile_attr: 0,
		cached_has_data: False,
		w_activating: False,
		w_active: False,
		w_just_activated: False,
		w_tile_x: 0,
	}
}

enter_hblank : Ppu -> (Ppu, Bool)
enter_hblank = |p| {
	if p.is_glitched_line_0 {
		({ ..p, glitched_hblank_delay: 0, phase: p_hblank_first_on }, False)
	} else {
		np = if p.ly == 143 { p_hblank_last } else { p_hblank }
		({ ..p, mode: 0, oam_locked: False, vram_locked: False, phase: np }, True)
	}
}

# ---- OAM Scan Helpers ----

reset_oam_scan : Ppu -> Ppu
reset_oam_scan = |p| { ..p, oam_count: 0, oam_scan_idx: 0, oam_served_mask: 0 }

oam_scan_request : Ppu, List(U8), Bool, U16 -> Ppu
oam_scan_request = |p, oam, dma_active, dma_byte| {
	if dma_active {
		# During OAM DMA, PPU sees the bus conflict byte (or retains last word)
		_ = dma_byte
		p
	} else {
		base = p.oam_scan_idx.to_u64().shl_wrap(2)
		sy = Bits.get_u8(oam, base)
		sx = Bits.get_u8(oam, base.plus_wrap(1))
		{ ..p, oam_latched_y: sy, oam_latched_x: sx }
	}
}

oam_scan_flush : Ppu, List(U8), Bool, U16 -> Ppu
oam_scan_flush = |p, _oam, _dma_active, _dma_byte| {
	idx = p.oam_scan_idx
	next_idx = idx.plus_wrap(1)
	if p.oam_count < 10 {
		obj_h : U16
		obj_h = if p.lcdc.bitwise_and(0x04) != 0 { 16 } else { 8 }
		sy = p.oam_latched_y.to_u16()
		ly16 = p.ly.to_u16().plus_wrap(16)
		if ly16 >= sy and ly16 < sy.plus_wrap(obj_h) {
			sx = p.oam_latched_x
			if sx < 168 {
				packed = idx.to_u32().shl_wrap(16).bitwise_or(p.oam_latched_y.to_u32().shl_wrap(8)).bitwise_or(sx.to_u32())
				entries2 = Bits.set_u32(p.oam_entries, p.oam_count.to_u64(), packed)
				return { ..p, oam_scan_idx: next_idx, oam_count: p.oam_count.plus_wrap(1), oam_entries: entries2 }
			} else {
				# Sprite X >= 168 still consumes one of the 10 OAM slots on scanline!
				packed = idx.to_u32().shl_wrap(16).bitwise_or(p.oam_latched_y.to_u32().shl_wrap(8)).bitwise_or(0xFF.U32)
				entries2 = Bits.set_u32(p.oam_entries, p.oam_count.to_u64(), packed)
				return { ..p, oam_scan_idx: next_idx, oam_count: p.oam_count.plus_wrap(1), oam_entries: entries2 }
			}
		}
	}
	{ ..p, oam_scan_idx: next_idx }
}

# ---- Sprite lookup at current LX ----

find_ready_sprite : Ppu, Bool -> U8
find_ready_sprite = |p, is_cgb| {
	# On DMG, LCDC.1 (OBJ enable) can disable sprite fetches mid-scanline; on CGB, OBJ fetches still happen even if LCDC.1=0? Wait: check LCDC.1!
	obj_en = p.lcdc.bitwise_and(0x02) != 0
	if !obj_en and !is_cgb {
		return 0xFF
	}
	if !obj_en and is_cgb {
		return 0xFF
	}
	if p.oam_count == 0 {
		return 0xFF
	}
	var $i = 0.U8
	while $i < p.oam_count {
		bit = (1.U16).shl_wrap($i)
		if p.oam_served_mask.bitwise_and(bit) == 0 {
			entry = Bits.get_u32(p.oam_entries, $i.to_u64())
			sx = entry.bitwise_and(0xFF).to_u8_wrap()
			if sx == p.lx {
				return $i
			}
		}
		$i = $i.plus_wrap(1)
	}
	0xFF
}

bg_fifo_can_pop : Ppu, Bool -> Bool
bg_fifo_can_pop = |p, is_cgb| {
	if p.bg_fifo_len == 0 or p.fetching_sprite {
		False
	} else {
		find_ready_sprite(p, is_cgb) == 0xFF
	}
}

# ---- FIFO Pop & Pixel Output ----

pop_bg_only : Ppu -> Ppu
pop_bg_only = |p| {
	..p,
	bg_fifo: p.bg_fifo.shr_zf_wrap(8),
	bg_fifo_len: p.bg_fifo_len.minus_wrap(1),
}

pop_bg_and_obj_discard : Ppu -> Ppu
pop_bg_and_obj_discard = |p| {
	if p.obj_fifo_len > 0 {
		{
			..p,
			bg_fifo: p.bg_fifo.shr_zf_wrap(8),
			bg_fifo_len: p.bg_fifo_len.minus_wrap(1),
			obj_fifo_cid: p.obj_fifo_cid.shr_zf_wrap(8),
			obj_fifo_attr: p.obj_fifo_attr.shr_zf_wrap(8),
			obj_fifo_oam: p.obj_fifo_oam.shr_zf_wrap(8),
			obj_fifo_x: p.obj_fifo_x.shr_zf_wrap(8),
			obj_fifo_len: p.obj_fifo_len.minus_wrap(1),
		}
	} else {
		pop_bg_only(p)
	}
}

push_lcd_pixel : Ppu, Bool, Bool -> Ppu
push_lcd_pixel = |p, is_cgb, cgb_mode| {
	bg_px = p.bg_fifo.bitwise_and(0xFF).to_u8_wrap()
	bg_cid = bg_px.bitwise_and(0x03)
	bg_pal = bg_px.shr_zf_wrap(2).bitwise_and(0x07)
	bg_prio = bg_px.shr_zf_wrap(5).bitwise_and(0x01) != 0

	# DMG 1-dot LCDC delay for BG_WIN_ENABLE & OBJ_ENABLE (LX==8 uses current LCDC)
	eff_lcdc = if !is_cgb and p.lx != 8 { p.last_lcdc } else { p.lcdc }
	bg_en = eff_lcdc.bitwise_and(0x01) != 0
	obj_en = eff_lcdc.bitwise_and(0x02) != 0

	var $use_obj = False
	var $obj_cid = 0.U8
	var $obj_attr = 0.U8
	var $next_obj_cid = p.obj_fifo_cid
	var $next_obj_attr = p.obj_fifo_attr
	var $next_obj_oam = p.obj_fifo_oam
	var $next_obj_x = p.obj_fifo_x
	var $next_obj_len = p.obj_fifo_len

	if p.obj_fifo_len > 0 {
		ocid = p.obj_fifo_cid.bitwise_and(0xFF).to_u8_wrap()
		oattr = p.obj_fifo_attr.bitwise_and(0xFF).to_u8_wrap()
		$next_obj_cid = p.obj_fifo_cid.shr_zf_wrap(8)
		$next_obj_attr = p.obj_fifo_attr.shr_zf_wrap(8)
		$next_obj_oam = p.obj_fifo_oam.shr_zf_wrap(8)
		$next_obj_x = p.obj_fifo_x.shr_zf_wrap(8)
		$next_obj_len = p.obj_fifo_len.minus_wrap(1)

		obj_behind = oattr.bitwise_and(0x80) != 0
		show_obj = obj_en and ocid != 0 and (
			!bg_en or bg_cid == 0 or (
				(!cgb_mode or !bg_prio) and !obj_behind
			)
		)
		if show_obj {
			$use_obj = True
			$obj_cid = ocid
			$obj_attr = oattr
		}
	}

	color : U32
	color = if p.color_resolver_disabled {
		0xFF000000
	} else if $use_obj {
		if is_cgb {
			if cgb_mode {
				cgb_palette_color(p.obj_cram, $obj_attr.bitwise_and(0x07), $obj_cid)
			} else {
				is_obp1 = $obj_attr.bitwise_and(0x10) != 0
				obp = if is_obp1 { p.obp1 } else { p.obp0 }
				shade = obp.shr_zf_wrap($obj_cid.shl_wrap(1)).bitwise_and(0x03)
				cgb_palette_color(p.obj_cram, if is_obp1 { 1 } else { 0 }, shade)
			}
		} else {
			obp = if $obj_attr.bitwise_and(0x10) != 0 { p.obp1 } else { p.obp0 }
			dmg_shade_color(obp, $obj_cid)
		}
	} else {
		if is_cgb {
			if cgb_mode {
				cgb_palette_color(p.bg_cram, bg_pal, bg_cid)
			} else {
				shade = if bg_en { p.bgp.shr_zf_wrap(bg_cid.shl_wrap(1)).bitwise_and(0x03) } else { 0 }
				cgb_palette_color(p.bg_cram, 0, shade)
			}
		} else {
			# DMG 1-dot BGP OR glitch (mealybug/m3_bgp_change, daid/ppu_scanline_bgp!)
			bgp_eff = p.bgp.bitwise_or(p.last_bgp)
			if bg_en { dmg_shade_color(bgp_eff, bg_cid) } else { Bits.get_u32(Bits.dmg_palette, 0) }
		}
	}

	screen_x = p.lx.minus_wrap(8).to_u64()
	fb_idx = p.ly.to_u64().times_wrap(160).plus_wrap(screen_x)
	fb2 = Bits.set_u32(p.fb, fb_idx, color)

	{
		..p,
		fb: fb2,
		bg_fifo: p.bg_fifo.shr_zf_wrap(8),
		bg_fifo_len: p.bg_fifo_len.minus_wrap(1),
		obj_fifo_cid: $next_obj_cid,
		obj_fifo_attr: $next_obj_attr,
		obj_fifo_oam: $next_obj_oam,
		obj_fifo_x: $next_obj_x,
		obj_fifo_len: $next_obj_len,
	}
}

# ---- Window Activation ----

check_window_activation : Ppu, Bool -> Ppu
check_window_activation = |p, is_cgb| {
	win_en = p.lcdc.bitwise_and(0x20) != 0
	if p.w_active_for_frame and !p.w_active and win_en {
		matched = if is_cgb {
			p.lx == p.wx
		} else {
			last_win_en = p.last_lcdc.bitwise_and(0x20) != 0
			p.lx == p.last_wx or (p.lx == p.last_wx.plus_wrap(1) and !last_win_en)
		}
		if matched {
			return {
				..p,
				w_activating: True,
				w_wly: p.w_wly.plus_wrap(1),
				push_enabled: False,
				fetch_state: f_idle,
			}
		}
	}
	p
}

handle_pending_win_activation : Ppu -> Ppu
handle_pending_win_activation = |p| {
	if p.w_activating {
		{
			..p,
			bg_fifo: 0,
			bg_fifo_len: 0,
			w_activating: False,
			w_active: True,
			w_just_activated: True,
			w_tile_x: 0,
			fetch_state: f_bgwin_tile_0,
		}
	} else {
		p
	}
}

# ---- BG / Window / Sprite Pixel Fetcher ----

pack_bg_tile_fifo : U8, U8, U8, Bool -> U64
pack_bg_tile_fifo = |lo_in, hi_in, attr, cgb_mode| {
	xflip = cgb_mode and (attr.bitwise_and(0x20) != 0)
	lo = if xflip { Bits.get_u8(Bits.reverse_byte_lut, lo_in.to_u64()) } else { lo_in }
	hi = if xflip { Bits.get_u8(Bits.reverse_byte_lut, hi_in.to_u64()) } else { hi_in }
	# 2 LUT lookups + shift + OR packs all 8 pixel color indices into 8 bytes of U64!
	cids = Bits.get_u64(Bits.bit_spread_lut, lo.to_u64()).bitwise_or(
		Bits.get_u64(Bits.bit_spread_lut, hi.to_u64()).shl_wrap(1),
	)
	if cgb_mode {
		pal = attr.bitwise_and(0x07)
		prio : U8
		prio = if attr.bitwise_and(0x80) != 0 { 0x20 } else { 0 }
		pal_prio = prio.bitwise_or(pal.shl_wrap(2))
		cids.bitwise_or(pal_prio.to_u64().times_wrap(0x0101010101010101))
	} else {
		cids
	}
}

handle_pending_bg_fill : Ppu, Bool -> Ppu
handle_pending_bg_fill = |p, cgb_mode| {
	if p.pending_bg_fill {
		packed = pack_bg_tile_fifo(p.psf_low, p.psf_high, p.bwf_tile_attr, cgb_mode)
		{ ..p, pending_bg_fill: False, bg_fifo: packed, bg_fifo_len: 8 }
	} else {
		p
	}
}

handle_fetcher_push : Ppu, Bool, List(U8), Bool, U16 -> Ppu
handle_fetcher_push = |p, is_cgb, oam, dma_active, dma_info| {
	if !p.push_enabled or p.fetching_sprite {
		return p
	}
	var $cur = p
	can_push = $cur.bg_fifo_len == 0
	if can_push {
		# Window WX == LX glitch pushes 1 extra transparent pixel
		if $cur.w_active_for_frame and $cur.lx == $cur.wx and !$cur.w_just_activated and (!is_cgb or $cur.w_active) {
			return { ..$cur, bg_fifo: 0, bg_fifo_len: 1 }
		}
		$cur = {
			..$cur,
			pending_bg_fill: True,
			push_enabled: False,
			fetch_state: f_bgwin_tile_0,
		}
		if $cur.w_just_activated {
			return { ..$cur, w_just_activated: False }
		}
	}

	slot = find_ready_sprite($cur, is_cgb)
	if slot != 0xFF {
		if !can_push {
			$cur = {
				..$cur,
				cached_has_data: True,
				cached_low: $cur.psf_low,
				cached_high: $cur.psf_high,
				cached_attr: $cur.bwf_tile_attr,
			}
		}
		entry = Bits.get_u32($cur.oam_entries, slot.to_u64())
		oam_idx = entry.shr_zf_wrap(16).bitwise_and(0xFF).to_u8_wrap()
		sy = entry.shr_zf_wrap(8).bitwise_and(0xFF).to_u8_wrap()
		sx = entry.bitwise_and(0xFF).to_u8_wrap()
		mask2 = $cur.oam_served_mask.bitwise_or((1.U16).shl_wrap(slot))
		# First OBJ prefetcher tick overlaps this dot!
		$cur = {
			..$cur,
			fetching_sprite: True,
			oam_served_mask: mask2,
			of_oam_idx: oam_idx,
			of_y: sy,
			of_x: sx,
			fetch_state: f_obj_tile_1,
		}
		# Read tile number + attributes from OAM (DMA bus conflict on T0/T1 reads OAM word at dma_cursor & 0xFE!)
		dma_conflict = dma_active and ($cur.dots.bitwise_and(3) == 3 or $cur.dots.bitwise_and(3) == 0)
		if dma_conflict {
			dma_cur = Bits.hi_byte(dma_info)
			dma_b = Bits.lo_byte(dma_info)
			even = dma_cur.bitwise_and(0xFE).to_u64()
			tn = if dma_cur.bitwise_and(1) == 0 { dma_b } else { Bits.get_u8(oam, even) }
			at = if dma_cur.bitwise_and(1) == 1 { dma_b } else { Bits.get_u8(oam, even.plus_wrap(1)) }
			$cur = { ..$cur, of_tile_num: tn, of_attr: at }
		} else {
			base = oam_idx.to_u64().shl_wrap(2)
			$cur = {
				..$cur,
				of_tile_num: Bits.get_u8(oam, base.plus_wrap(2)),
				of_attr: Bits.get_u8(oam, base.plus_wrap(3)),
			}
		}
	}
	$cur
}

bg_tile_data_addr : Ppu, U8, U8, U8, Bool -> U64
bg_tile_data_addr = |p, tile_num, attr, y_coord, cgb_mode| {
	unsigned = p.lcdc.bitwise_and(0x10) != 0
	base : U64
	base = if unsigned {
		tile_num.to_u64().shl_wrap(4)
	} else {
		signed_id = tile_num.to_i8_wrap().to_i64()
		(0x1000.I64.plus_wrap(signed_id.times_wrap(16))).to_u64_wrap()
	}
	fine_y_raw = y_coord.bitwise_and(0x07)
	fine_y = if cgb_mode and attr.bitwise_and(0x40) != 0 { 7.U8.minus_wrap(fine_y_raw) } else { fine_y_raw }
	bank_off : U64
	bank_off = if cgb_mode and attr.bitwise_and(0x08) != 0 { 0x2000 } else { 0 }
	bank_off.plus_wrap(base).plus_wrap(fine_y.to_u64().shl_wrap(1))
}

obj_tile_data_addr : Ppu, Bool -> U64
obj_tile_data_addr = |p, cgb_mode| {
	tall = p.lcdc.bitwise_and(0x04) != 0
	height_mask : U8
	height_mask = if tall { 0x0F } else { 0x07 }
	tile_num = if tall { p.of_tile_num.bitwise_and(0xFE) } else { p.of_tile_num }
	obj_y = p.of_y.minus_wrap(16)
	row_raw = p.ly.minus_wrap(obj_y).bitwise_and(height_mask)
	row = if p.of_attr.bitwise_and(0x40) != 0 { row_raw.bitwise_xor(height_mask) } else { row_raw }
	bank_off : U64
	bank_off = if cgb_mode and p.of_attr.bitwise_and(0x08) != 0 { 0x2000 } else { 0 }
	bank_off.plus_wrap(tile_num.to_u64().shl_wrap(4)).plus_wrap(row.to_u64().shl_wrap(1))
}

tick_fetcher : Ppu, List(U8), List(U8), Bool, Bool, Bool, U16 -> Ppu
tick_fetcher = |p, vram, oam, is_cgb, cgb_mode, dma_active, dma_info| match p.fetch_state {
	0 => {
		# f_bgwin_tile_0
		win_en = p.lcdc.bitwise_and(0x20) != 0
		if p.w_active and win_en {
			# Window tile fetch
			map_base : U64
			map_base = if p.lcdc.bitwise_and(0x40) != 0 { 0x1C00 } else { 0x1800 }
			tile_y = p.w_wly.shr_zf_wrap(3).to_u64()
			tile_x = p.w_tile_x.bitwise_and(0x1F).to_u64()
			map_idx = map_base.plus_wrap(tile_y.shl_wrap(5)).plus_wrap(tile_x)
			tnum = Bits.get_u8(vram, map_idx)
			tattr = if cgb_mode { Bits.get_u8(vram, map_idx.plus_wrap(0x2000)) } else { 0 }
			{
				..p,
				w_tile_x: p.w_tile_x.plus_wrap(1),
				bwf_tile_num: tnum,
				bwf_tile_attr: tattr,
				fetch_state: f_win_tile_1,
			}
		} else {
			# BG tile fetch (abort window if win_en became 0)
			map_base : U64
			map_base = if p.lcdc.bitwise_and(0x08) != 0 { 0x1C00 } else { 0x1800 }
			px_x = p.bwf_lx.plus_wrap(p.scx)
			px_y = p.ly.plus_wrap(p.scy)
			tile_x = px_x.shr_zf_wrap(3).to_u64()
			tile_y = px_y.shr_zf_wrap(3).to_u64()
			map_idx = map_base.plus_wrap(tile_y.shl_wrap(5)).plus_wrap(tile_x)
			tnum = Bits.get_u8(vram, map_idx)
			tattr = if cgb_mode { Bits.get_u8(vram, map_idx.plus_wrap(0x2000)) } else { 0 }
			{
				..p,
				w_active: False,
				bwf_tile_num: tnum,
				bwf_tile_attr: tattr,
				bwf_scy: p.scy,
				fetch_state: f_bg_tile_1,
			}
		}
	}
	1 => { ..p, fetch_state: f_bg_low_0 }
	2 => {
		# f_bg_low_0
		scy_use = if is_cgb { p.bwf_scy } else { p.scy }
		addr = bg_tile_data_addr(p, p.bwf_tile_num, p.bwf_tile_attr, p.ly.plus_wrap(scy_use), cgb_mode)
		{ ..p, psf_low: Bits.get_u8(vram, addr), fetch_state: f_bg_low_1 }
	}
	3 => { ..p, fetch_state: f_bg_high_0 }
	4 => {
		# f_bg_high_0
		scy_use = if is_cgb { p.bwf_scy } else { p.scy }
		addr = bg_tile_data_addr(p, p.bwf_tile_num, p.bwf_tile_attr, p.ly.plus_wrap(scy_use), cgb_mode)
		{ ..p, psf_high: Bits.get_u8(vram, addr.plus_wrap(1)), fetch_state: f_bg_high_1 }
	}
	5 => {
		# f_bg_high_1 -> ready to push! Advance bwf_lx by 8
		next_bwf_lx = if p.w_just_activated { p.bwf_lx } else { p.bwf_lx.plus_wrap(8) }
		{ ..p, bwf_lx: next_bwf_lx, push_enabled: True, fetch_state: f_idle }
	}
	6 => {
		# f_win_tile_1 (if window disabled mid-fetch, switch to BG!)
		if p.lcdc.bitwise_and(0x20) == 0 {
			{ ..p, w_active: False, fetch_state: f_bg_low_0 }
		} else {
			{ ..p, fetch_state: f_win_low_0 }
		}
	}
	7 => {
		# f_win_low_0
		if p.lcdc.bitwise_and(0x20) == 0 {
			scy_use = if is_cgb { p.bwf_scy } else { p.scy }
			addr = bg_tile_data_addr(p, p.bwf_tile_num, p.bwf_tile_attr, p.ly.plus_wrap(scy_use), cgb_mode)
			{ ..p, w_active: False, psf_low: Bits.get_u8(vram, addr), fetch_state: f_bg_low_1 }
		} else {
			addr = bg_tile_data_addr(p, p.bwf_tile_num, p.bwf_tile_attr, p.w_wly, cgb_mode)
			{ ..p, psf_low: Bits.get_u8(vram, addr), fetch_state: f_win_low_1 }
		}
	}
	8 => {
		# f_win_low_1
		if p.lcdc.bitwise_and(0x20) == 0 {
			{ ..p, w_active: False, fetch_state: f_bg_high_0 }
		} else {
			{ ..p, fetch_state: f_win_high_0 }
		}
	}
	9 => {
		# f_win_high_0
		if p.lcdc.bitwise_and(0x20) == 0 {
			scy_use = if is_cgb { p.bwf_scy } else { p.scy }
			addr = bg_tile_data_addr(p, p.bwf_tile_num, p.bwf_tile_attr, p.ly.plus_wrap(scy_use), cgb_mode)
			{ ..p, w_active: False, psf_high: Bits.get_u8(vram, addr.plus_wrap(1)), fetch_state: f_bg_high_1 }
		} else {
			addr = bg_tile_data_addr(p, p.bwf_tile_num, p.bwf_tile_attr, p.w_wly, cgb_mode)
			{ ..p, psf_high: Bits.get_u8(vram, addr.plus_wrap(1)), fetch_state: f_win_high_1 }
		}
	}
	10 => {
		# f_win_high_1 -> ready to push! Advance bwf_lx unless first window tile
		next_bwf_lx = if p.w_just_activated { p.bwf_lx } else { p.bwf_lx.plus_wrap(8) }
		{ ..p, bwf_lx: next_bwf_lx, push_enabled: True, fetch_state: f_idle }
	}
	11 => {
		# f_obj_tile_0: read tile number + attributes from OAM (DMA conflict on T0/T1 reads word at dma_cursor & 0xFE)
		dma_conflict = dma_active and (p.dots.bitwise_and(3) == 3 or p.dots.bitwise_and(3) == 0)
		if dma_conflict {
			dma_cur = Bits.hi_byte(dma_info)
			dma_b = Bits.lo_byte(dma_info)
			even = dma_cur.bitwise_and(0xFE).to_u64()
			tn = if dma_cur.bitwise_and(1) == 0 { dma_b } else { Bits.get_u8(oam, even) }
			at = if dma_cur.bitwise_and(1) == 1 { dma_b } else { Bits.get_u8(oam, even.plus_wrap(1)) }
			{ ..p, of_tile_num: tn, of_attr: at, fetch_state: f_obj_tile_1 }
		} else {
			base = p.of_oam_idx.to_u64().shl_wrap(2)
			{
				..p,
				of_tile_num: Bits.get_u8(oam, base.plus_wrap(2)),
				of_attr: Bits.get_u8(oam, base.plus_wrap(3)),
				fetch_state: f_obj_tile_1,
			}
		}
	}
	12 => {
		# f_obj_tile_1
		attr = if cgb_mode { p.of_attr } else { p.of_attr.bitwise_and(0xF0) }
		{ ..p, of_attr: attr, fetch_state: f_obj_low_0 }
	}
	13 => { ..p, fetch_state: f_obj_low_1 }
	14 => {
		# f_obj_low_1
		addr = obj_tile_data_addr(p, cgb_mode)
		{ ..p, of_low: Bits.get_u8(vram, addr), fetch_state: f_obj_high_0 }
	}
	15 => { ..p, fetch_state: f_obj_high_1 }
	16 => {
		# f_obj_high_1: read high byte and merge sprite pixels into OBJ FIFO!
		addr = obj_tile_data_addr(p, cgb_mode)
		hi_b = Bits.get_u8(vram, addr.plus_wrap(1))
		p1 = merge_obj_into_fifo({ ..p, of_high: hi_b }, cgb_mode)
		# Check if another sprite is ready at the same LX (back-to-back 6-dot sprite fetch!)
		next_slot = find_ready_sprite(p1, is_cgb)
		if next_slot != 0xFF {
			entry = Bits.get_u32(p1.oam_entries, next_slot.to_u64())
			oam_idx = entry.shr_zf_wrap(16).bitwise_and(0xFF).to_u8_wrap()
			sy = entry.shr_zf_wrap(8).bitwise_and(0xFF).to_u8_wrap()
			sx = entry.bitwise_and(0xFF).to_u8_wrap()
			mask2 = p1.oam_served_mask.bitwise_or((1.U16).shl_wrap(next_slot))
			{
				..p1,
				oam_served_mask: mask2,
				of_oam_idx: oam_idx,
				of_y: sy,
				of_x: sx,
				fetch_state: f_obj_tile_0,
			}
		} else if p1.cached_has_data {
			# Restore cached BG tile if interrupted
			{
				..p1,
				fetching_sprite: False,
				psf_low: p1.cached_low,
				psf_high: p1.cached_high,
				bwf_tile_attr: p1.cached_attr,
				cached_has_data: False,
				push_enabled: True,
				fetch_state: f_idle,
			}
		} else {
			{
				..p1,
				fetching_sprite: False,
				push_enabled: False,
				fetch_state: f_bgwin_tile_0,
			}
		}
	}
	18 => { ..p, fetch_state: f_bgwin_tile_0 } # f_win_activating: 1-dot activation delay
	_ => p # f_idle
}

merge_obj_into_fifo : Ppu, Bool -> Ppu
merge_obj_into_fifo = |p, cgb_mode| {
	xflip = p.of_attr.bitwise_and(0x20) != 0
	lo = if xflip { Bits.get_u8(Bits.reverse_byte_lut, p.of_low.to_u64()) } else { p.of_low }
	hi = if xflip { Bits.get_u8(Bits.reverse_byte_lut, p.of_high.to_u64()) } else { p.of_high }

	var $cid_reg = p.obj_fifo_cid
	var $attr_reg = p.obj_fifo_attr
	var $oam_reg = p.obj_fifo_oam
	var $x_reg = p.obj_fifo_x
	cur_len = p.obj_fifo_len

	var $i = 0.U8
	while $i < 8 {
		bit = 7.U8.minus_wrap($i)
		c0 = lo.shr_zf_wrap(bit).bitwise_and(1)
		c1 = hi.shr_zf_wrap(bit).bitwise_and(1)
		new_cid = c1.shl_wrap(1).bitwise_or(c0)
		shift = $i.shl_wrap(3)
		byte_mask = (0xFF.U64).shl_wrap(shift)

		if $i >= cur_len {
			# Append new slot
			$cid_reg = $cid_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(new_cid.to_u64().shl_wrap(shift))
			$attr_reg = $attr_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(p.of_attr.to_u64().shl_wrap(shift))
			$oam_reg = $oam_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(p.of_oam_idx.to_u64().shl_wrap(shift))
			$x_reg = $x_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(p.of_x.to_u64().shl_wrap(shift))
		} else if new_cid != 0 {
			old_cid = $cid_reg.shr_zf_wrap(shift).bitwise_and(0xFF).to_u8_wrap()
			old_oam = $oam_reg.shr_zf_wrap(shift).bitwise_and(0xFF).to_u8_wrap()
			old_x = $x_reg.shr_zf_wrap(shift).bitwise_and(0xFF).to_u8_wrap()
			overwrite = if old_cid == 0 {
				True
			} else if cgb_mode {
				p.of_oam_idx < old_oam
			} else {
				(p.of_x == old_x) and (p.of_oam_idx < old_oam)
			}
			if overwrite {
				$cid_reg = $cid_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(new_cid.to_u64().shl_wrap(shift))
				$attr_reg = $attr_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(p.of_attr.to_u64().shl_wrap(shift))
				$oam_reg = $oam_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(p.of_oam_idx.to_u64().shl_wrap(shift))
				$x_reg = $x_reg.bitwise_and(byte_mask.bitwise_not()).bitwise_or(p.of_x.to_u64().shl_wrap(shift))
			}
		}
		$i = $i.plus_wrap(1)
	}

	{
		..p,
		obj_fifo_cid: $cid_reg,
		obj_fifo_attr: $attr_reg,
		obj_fifo_oam: $oam_reg,
		obj_fifo_x: $x_reg,
		obj_fifo_len: 8,
	}
}

dmg_shade_color : U8, U8 -> U32
dmg_shade_color = |palette, color_idx| {
	shade = palette.shr_zf_wrap(color_idx.shl_wrap(1)).bitwise_and(0x03)
	(0xFF000000.U32).bitwise_or((3.U32.minus_wrap(shade.to_u32())).times_wrap(0x00555555))
}

cgb_palette_color : List(U8), U8, U8 -> U32
cgb_palette_color = |cram, pal_idx, color_idx| {
	off = pal_idx.to_u64().shl_wrap(3).plus_wrap(color_idx.to_u64().shl_wrap(1))
	lo = Bits.get_u8(cram, off)
	hi = Bits.get_u8(cram, off.plus_wrap(1))
	rgb555 = Bits.make_u16(hi, lo).bitwise_and(0x7FFF)
	Bits.get_u32(Bits.cgb_color_lut, rgb555.to_u64())
}

# ---- Zero-Copy Scalar Batch Fast Paths for Mode 2 & Mode 3 ----

has_sprite_in_range : Ppu, U16 -> Bool
has_sprite_in_range = |p, count| {
	if p.oam_count == 0 or p.lcdc.bitwise_and(0x02) == 0 {
		return False
	}
	lx_end = p.lx.to_u16().plus_wrap(count)
	var $i = 0.U8
	while $i < p.oam_count {
		bit = (1.U16).shl_wrap($i)
		if p.oam_served_mask.bitwise_and(bit) == 0 {
			sx = Bits.get_u32(p.oam_entries, $i.to_u64()).bitwise_and(0xFF).to_u16_wrap()
			if sx >= p.lx.to_u16() and sx < lx_end {
				return True
			}
		}
		$i = $i.plus_wrap(1)
	}
	False
}

fast_oam_scan_dots : Ppu, List(U8), U16 -> Ppu
fast_oam_scan_dots = |p, oam, count| {
	obj_h : U16
	obj_h = if p.lcdc.bitwise_and(0x04) != 0 { 16 } else { 8 }
	ly16 = p.ly.to_u16().plus_wrap(16)
	var $phase = p.phase
	var $dots = p.dots
	var $scan_idx = p.oam_scan_idx
	var $oam_count = p.oam_count
	var $oam_entries = p.oam_entries
	var $lat_y = p.oam_latched_y
	var $lat_x = p.oam_latched_x
	var $k = 0.U16
	while $k < count {
		if $phase == p_oam_even {
			if $oam_count < 10 {
				sy = $lat_y.to_u16()
				if ly16 >= sy and ly16 < sy.plus_wrap(obj_h) {
					sx_pack : U32
					sx_pack = if $lat_x < 168 { $lat_x.to_u32() } else { 0xFF.U32 }
					packed = $scan_idx.to_u32().shl_wrap(16).bitwise_or($lat_y.to_u32().shl_wrap(8)).bitwise_or(sx_pack)
					$oam_entries = Bits.set_u32($oam_entries, $oam_count.to_u64(), packed)
					$oam_count = $oam_count.plus_wrap(1)
				}
			}
			$scan_idx = $scan_idx.plus_wrap(1)
			$phase = p_oam_odd
		} else {
			base = $scan_idx.to_u64().shl_wrap(2)
			$lat_y = Bits.get_u8(oam, base)
			$lat_x = Bits.get_u8(oam, base.plus_wrap(1))
			$phase = p_oam_even
		}
		$dots = $dots.plus_wrap(1)
		$k = $k.plus_wrap(1)
	}
	{
		..p,
		phase: $phase,
		dots: $dots,
		oam_scan_idx: $scan_idx,
		oam_count: $oam_count,
		oam_entries: $oam_entries,
		oam_latched_y: $lat_y,
		oam_latched_x: $lat_x,
	}
}

fast_mode3_dots : Ppu, List(U8), U16, Bool, Bool -> Ppu
fast_mode3_dots = |p, vram, count, is_cgb, cgb_mode| {
	bg_en = p.lcdc.bitwise_and(0x01) != 0
	obj_en = p.lcdc.bitwise_and(0x02) != 0
	unsigned_tiles = p.lcdc.bitwise_and(0x10) != 0
	win_mode = p.w_active
	map_base : U64
	map_base = if win_mode {
		if p.lcdc.bitwise_and(0x40) != 0 { 0x1C00 } else { 0x1800 }
	} else {
		if p.lcdc.bitwise_and(0x08) != 0 { 0x1C00 } else { 0x1800 }
	}
	fb_row_base = p.ly.to_u64().times_wrap(160)
	py_bg_cur = p.ly.plus_wrap(p.scy)
	tile_y_cur = if win_mode {
		p.w_wly.shr_zf_wrap(3).to_u64().shl_wrap(5)
	} else {
		py_bg_cur.shr_zf_wrap(3).to_u64().shl_wrap(5)
	}

	var $fb = p.fb
	var $lx = p.lx
	var $dots = p.dots
	var $bg_fifo = p.bg_fifo
	var $bg_fifo_len = p.bg_fifo_len
	var $obj_cid = p.obj_fifo_cid
	var $obj_attr = p.obj_fifo_attr
	var $obj_oam = p.obj_fifo_oam
	var $obj_x = p.obj_fifo_x
	var $obj_len = p.obj_fifo_len
	var $fetch_state = p.fetch_state
	var $push_enabled = p.push_enabled
	var $pending_bg_fill = p.pending_bg_fill
	var $bwf_lx = p.bwf_lx
	var $w_tile_x = p.w_tile_x
	var $bwf_tile_num = p.bwf_tile_num
	var $bwf_tile_attr = p.bwf_tile_attr
	var $bwf_scy = p.bwf_scy
	var $psf_low = p.psf_low
	var $psf_high = p.psf_high

	var $k = 0.U16
	while $k < count {
		# 1. Pending BG FIFO fill
		if $pending_bg_fill {
			$bg_fifo = pack_bg_tile_fifo($psf_low, $psf_high, $bwf_tile_attr, cgb_mode)
			$bg_fifo_len = 8
			$pending_bg_fill = False
		}

		# 2. Pop BG (+ OBJ) pixel and output to framebuffer
		var $inc_lx = False
		if $bg_fifo_len > 0 {
			bg_px = $bg_fifo.bitwise_and(0xFF).to_u8_wrap()
			$bg_fifo = $bg_fifo.shr_zf_wrap(8)
			$bg_fifo_len = $bg_fifo_len.minus_wrap(1)
			bg_cid = bg_px.bitwise_and(0x03)

			var $use_obj = False
			var $ocid_out = 0.U8
			var $oattr_out = 0.U8
			if $obj_len > 0 {
				ocid = $obj_cid.bitwise_and(0xFF).to_u8_wrap()
				oattr = $obj_attr.bitwise_and(0xFF).to_u8_wrap()
				$obj_cid = $obj_cid.shr_zf_wrap(8)
				$obj_attr = $obj_attr.shr_zf_wrap(8)
				$obj_oam = $obj_oam.shr_zf_wrap(8)
				$obj_x = $obj_x.shr_zf_wrap(8)
				$obj_len = $obj_len.minus_wrap(1)
				if obj_en and ocid != 0 {
					bg_prio = bg_px.shr_zf_wrap(5).bitwise_and(0x01) != 0
					obj_behind = oattr.bitwise_and(0x80) != 0
					if !bg_en or bg_cid == 0 or ((!cgb_mode or !bg_prio) and !obj_behind) {
						$use_obj = True
						$ocid_out = ocid
						$oattr_out = oattr
					}
				}
			}

			color : U32
			color = if p.color_resolver_disabled {
				0xFF000000
			} else if $use_obj {
				if is_cgb {
					if cgb_mode {
						cgb_palette_color(p.obj_cram, $oattr_out.bitwise_and(0x07), $ocid_out)
					} else {
						is_obp1 = $oattr_out.bitwise_and(0x10) != 0
						obp = if is_obp1 { p.obp1 } else { p.obp0 }
						shade = obp.shr_zf_wrap($ocid_out.shl_wrap(1)).bitwise_and(0x03)
						cgb_palette_color(p.obj_cram, if is_obp1 { 1 } else { 0 }, shade)
					}
				} else {
					obp = if $oattr_out.bitwise_and(0x10) != 0 { p.obp1 } else { p.obp0 }
					dmg_shade_color(obp, $ocid_out)
				}
			} else {
				if is_cgb {
					if cgb_mode {
						bg_pal = bg_px.shr_zf_wrap(2).bitwise_and(0x07)
						cgb_palette_color(p.bg_cram, bg_pal, bg_cid)
					} else {
						shade = if bg_en { p.bgp.shr_zf_wrap(bg_cid.shl_wrap(1)).bitwise_and(0x03) } else { 0 }
						cgb_palette_color(p.bg_cram, 0, shade)
					}
				} else {
					if bg_en { dmg_shade_color(p.bgp, bg_cid) } else { 0xFFFFFFFF }
				}
			}

			fb_idx = fb_row_base.plus_wrap($lx.minus_wrap(8).to_u64())
			$fb = Bits.set_u32($fb, fb_idx, color)
			$inc_lx = True
		}

		# 3. Tick BG or Window fetcher (states 0..10 or f_idle)
		if $fetch_state != f_idle {
			match $fetch_state {
				0 => {
					if win_mode {
						tile_x = $w_tile_x.bitwise_and(0x1F).to_u64()
						map_idx = map_base.plus_wrap(tile_y_cur).plus_wrap(tile_x)
						$w_tile_x = $w_tile_x.plus_wrap(1)
						$bwf_tile_num = Bits.get_u8(vram, map_idx)
						$bwf_tile_attr = if cgb_mode { Bits.get_u8(vram, map_idx.plus_wrap(0x2000)) } else { 0 }
						$fetch_state = 6
					} else {
						tile_x = $bwf_lx.plus_wrap(p.scx).shr_zf_wrap(3).to_u64()
						map_idx = map_base.plus_wrap(tile_y_cur).plus_wrap(tile_x)
						$bwf_tile_num = Bits.get_u8(vram, map_idx)
						$bwf_tile_attr = if cgb_mode { Bits.get_u8(vram, map_idx.plus_wrap(0x2000)) } else { 0 }
						$bwf_scy = p.scy
						$fetch_state = 1
					}
				}
				1 => { $fetch_state = 2 }
				2 => {
					y_c = if is_cgb { p.ly.plus_wrap($bwf_scy) } else { py_bg_cur }
					base : U64
					base = if unsigned_tiles {
						$bwf_tile_num.to_u64().shl_wrap(4)
					} else {
						(0x1000.I64.plus_wrap($bwf_tile_num.to_i8_wrap().to_i64().times_wrap(16))).to_u64_wrap()
					}
					fy0 = y_c.bitwise_and(0x07)
					fy = if cgb_mode and $bwf_tile_attr.bitwise_and(0x40) != 0 { 7.U8.minus_wrap(fy0) } else { fy0 }
					bo : U64
					bo = if cgb_mode and $bwf_tile_attr.bitwise_and(0x08) != 0 { 0x2000 } else { 0 }
					$psf_low = Bits.get_u8(vram, bo.plus_wrap(base).plus_wrap(fy.to_u64().shl_wrap(1)))
					$fetch_state = 3
				}
				3 => { $fetch_state = 4 }
				4 => {
					y_c = if is_cgb { p.ly.plus_wrap($bwf_scy) } else { py_bg_cur }
					base : U64
					base = if unsigned_tiles {
						$bwf_tile_num.to_u64().shl_wrap(4)
					} else {
						(0x1000.I64.plus_wrap($bwf_tile_num.to_i8_wrap().to_i64().times_wrap(16))).to_u64_wrap()
					}
					fy0 = y_c.bitwise_and(0x07)
					fy = if cgb_mode and $bwf_tile_attr.bitwise_and(0x40) != 0 { 7.U8.minus_wrap(fy0) } else { fy0 }
					bo : U64
					bo = if cgb_mode and $bwf_tile_attr.bitwise_and(0x08) != 0 { 0x2000 } else { 0 }
					$psf_high = Bits.get_u8(vram, bo.plus_wrap(base).plus_wrap(fy.to_u64().shl_wrap(1)).plus_wrap(1))
					$fetch_state = 5
				}
				5 => {
					$bwf_lx = $bwf_lx.plus_wrap(8)
					$push_enabled = True
					$fetch_state = f_idle
				}
				6 => { $fetch_state = 7 }
				7 => {
					base : U64
					base = if unsigned_tiles {
						$bwf_tile_num.to_u64().shl_wrap(4)
					} else {
						(0x1000.I64.plus_wrap($bwf_tile_num.to_i8_wrap().to_i64().times_wrap(16))).to_u64_wrap()
					}
					fy0 = p.w_wly.bitwise_and(0x07)
					fy = if cgb_mode and $bwf_tile_attr.bitwise_and(0x40) != 0 { 7.U8.minus_wrap(fy0) } else { fy0 }
					bo : U64
					bo = if cgb_mode and $bwf_tile_attr.bitwise_and(0x08) != 0 { 0x2000 } else { 0 }
					$psf_low = Bits.get_u8(vram, bo.plus_wrap(base).plus_wrap(fy.to_u64().shl_wrap(1)))
					$fetch_state = 8
				}
				8 => { $fetch_state = 9 }
				9 => {
					base : U64
					base = if unsigned_tiles {
						$bwf_tile_num.to_u64().shl_wrap(4)
					} else {
						(0x1000.I64.plus_wrap($bwf_tile_num.to_i8_wrap().to_i64().times_wrap(16))).to_u64_wrap()
					}
					fy0 = p.w_wly.bitwise_and(0x07)
					fy = if cgb_mode and $bwf_tile_attr.bitwise_and(0x40) != 0 { 7.U8.minus_wrap(fy0) } else { fy0 }
					bo : U64
					bo = if cgb_mode and $bwf_tile_attr.bitwise_and(0x08) != 0 { 0x2000 } else { 0 }
					$psf_high = Bits.get_u8(vram, bo.plus_wrap(base).plus_wrap(fy.to_u64().shl_wrap(1)).plus_wrap(1))
					$fetch_state = 10
				}
				_ => {
					$bwf_lx = $bwf_lx.plus_wrap(8)
					$push_enabled = True
					$fetch_state = f_idle
				}
			}
		}

		# 4. Fetcher push (no sprites ready in range, WX not in range)
		if $push_enabled and $bg_fifo_len == 0 {
			$pending_bg_fill = True
			$push_enabled = False
			$fetch_state = 0
		}

		if $inc_lx {
			$lx = $lx.plus_wrap(1)
		}
		$dots = $dots.plus_wrap(1)
		$k = $k.plus_wrap(1)
	}

	{
		..p,
		fb: $fb,
		lx: $lx,
		dots: $dots,
		bg_fifo: $bg_fifo,
		bg_fifo_len: $bg_fifo_len,
		obj_fifo_cid: $obj_cid,
		obj_fifo_attr: $obj_attr,
		obj_fifo_oam: $obj_oam,
		obj_fifo_x: $obj_x,
		obj_fifo_len: $obj_len,
		fetch_state: $fetch_state,
		push_enabled: $push_enabled,
		pending_bg_fill: $pending_bg_fill,
		bwf_lx: $bwf_lx,
		w_tile_x: $w_tile_x,
		bwf_tile_num: $bwf_tile_num,
		bwf_tile_attr: $bwf_tile_attr,
		bwf_scy: $bwf_scy,
		psf_low: $psf_low,
		psf_high: $psf_high,
	}
}
