app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	gba: ".upstream/src/main.roc",
}

import gba.Machine
import gba.Cpu
import gba.ARM7TDMI
import gba.SRAM

## Headless birbGBA (Game Boy Advance) benchmark driver — fetches zhenweigc/birbGBA
## on demand at pinned commit 495be408 and runs a self-contained synthetic ARM7TDMI +
## Thumb + DMA3 + Mode 3 PPU + Timer0 + PSG Sound ROM across full GBA frames.

write_le32 : List(U8), U64, U32 -> List(U8)
write_le32 = |buf, off, w| {
	b0 = w.bitwise_and(0xFF).to_u8_wrap()
	b1 = w.shr_wrap(8).bitwise_and(0xFF).to_u8_wrap()
	b2 = w.shr_wrap(16).bitwise_and(0xFF).to_u8_wrap()
	b3 = w.shr_wrap(24).bitwise_and(0xFF).to_u8_wrap()
	var $out = List.set(buf, off, b0) ?? buf
	$out = List.set($out, off + 1, b1) ?? $out
	$out = List.set($out, off + 2, b2) ?? $out
	List.set($out, off + 3, b3) ?? $out
}

write_le16 : List(U8), U64, U16 -> List(U8)
write_le16 = |buf, off, h| {
	b0 = h.bitwise_and(0xFF).to_u8_wrap()
	b1 = h.shr_wrap(8).bitwise_and(0xFF).to_u8_wrap()
	var $out = List.set(buf, off, b0) ?? buf
	List.set($out, off + 1, b1) ?? $out
}

build_bios : () -> List(U8)
build_bios = || {
	var $bios = List.repeat(0.U8, 0x4000)
	# 0x0000: MOV R0, #0x08000000
	$bios = write_le32($bios, 0x00, 0xE3A00302)
	# 0x0004: BX R0 (jump to Game Pak ROM at 0x08000000 in ARM mode)
	$bios = write_le32($bios, 0x04, 0xE12FFF10)
	# 0x0018: IRQ vector -> SUBS PC, LR, #4
	$bios = write_le32($bios, 0x18, 0xE25EF004)
	$bios
}

build_rom : U64 -> List(U8)
build_rom = |extra| {
	var $rom = List.repeat(0.U8, 0x1000 + extra * 4)
	arm_prog : List(U32)
	arm_prog = [
		0xE3A00301, # 0x00: MOV R0, #0x04000000 (IO base)
		0xE3A01B01, # 0x04: MOV R1, #0x0400
		0xE3811003, # 0x08: ORR R1, R1, #0x03 (Mode 3 + BG2)
		0xE1C010B0, # 0x0C: STRH R1, [R0, #0] (DISPCNT)
		0xE3A01080, # 0x10: MOV R1, #0x80
		0xE1C018B4, # 0x14: STRH R1, [R0, #0x84] (SOUNDCNT_X enable)
		0xE2802C01, # 0x18: ADD R2, R0, #0x100 (TM0CNT)
		0xE1C210B2, # 0x1C: STRH R1, [R2, #2] (TM0CNT_H enable)
		0xE3A02402, # 0x20: MOV R2, #0x02000000 (EWRAM)
		0xE3A03406, # 0x24: MOV R3, #0x06000000 (VRAM)
		0xE3A0D403, # 0x28: MOV SP, #0x03000000 (IWRAM)
		0xE28DDC7F, # 0x2C: ADD SP, SP, #0x7F00
		0xE3A04001, # 0x30: MOV R4, #1 (frame counter)
		0xE3A0B302, # 0x34: MOV R11, #0x08000000
		0xE28BBC01, # 0x38: ADD R11, R11, #0x100
		0xE38BB001, # 0x3C: ORR R11, R11, #1 (Thumb mixer @ 0x08000100)
		# frame_loop (0x40): read KEYINPUT + TM0CNT_L, mix pixels in EWRAM via Thumb
		0xE2801C01, # 0x40: ADD R1, R0, #0x100
		0xE1D153B0, # 0x44: LDRH R5, [R1, #0x30] (KEYINPUT)
		0xE1D110B0, # 0x48: LDRH R1, [R1, #0x00] (TM0CNT_L)
		0xE0255001, # 0x4C: EOR R5, R5, R1
		0xE0855284, # 0x50: ADD R5, R5, R4, LSL #5
		0xE3A06000, # 0x54: MOV R6, #0
		0xE3A07E78, # 0x58: MOV R7, #1920 (16 scanlines of 240 pixels = 7680 bytes)
		0xE1A08002, # 0x5C: MOV R8, R2 (EWRAM dst)
		0xE1A09005, # 0x60: MOV R9, R5 (rolling state)
		# pixel_loop (0x64): call Thumb mixer, pack 2 BGR555 pixels, store word
		0xE1A01009, # 0x64: MOV R1, R9
		0xE1A0E00F, # 0x68: MOV LR, PC (0x70)
		0xE12FFF1B, # 0x6C: BX R11 (enter Thumb)
		0xE1A09001, # 0x70: MOV R9, R1
		0xE029A186, # 0x74: EOR R10, R9, R6, LSL #3
		0xE18AA809, # 0x78: ORR R10, R10, R9, LSL #16
		0xE488A004, # 0x7C: STR R10, [R8], #4
		0xE2866001, # 0x80: ADD R6, R6, #1
		0xE1560007, # 0x84: CMP R6, R7
		0x1AFFFFF5, # 0x88: BNE pixel_loop
		# DMA3 blit 10 bands of 7680 bytes (76800 bytes = full 240x160 VRAM)
		0xE3A06000, # 0x8C: MOV R6, #0
		0xE1A08003, # 0x90: MOV R8, R3 (VRAM base)
		0xE3A0A484, # 0x94: MOV R10, #0x84000000 (DMA Enable | 32-bit)
		0xE38AAE78, # 0x98: ORR R10, R10, #0x0780 (1920 words)
		# dma_loop (0x9C)
		0xE58020D4, # 0x9C: STR R2, [R0, #0xD4] (DMA3SAD)
		0xE58080D8, # 0xA0: STR R8, [R0, #0xD8] (DMA3DAD)
		0xE580A0DC, # 0xA4: STR R10, [R0, #0xDC] (DMA3CNT trigger)
		0xE2888C1E, # 0xA8: ADD R8, R8, #0x1E00 (+7680 bytes)
		0xE2866001, # 0xAC: ADD R6, R6, #1
		0xE356000A, # 0xB0: CMP R6, #10
		0x1AFFFFF8, # 0xB4: BNE dma_loop
		0xE50D9100, # 0xB8: STR R9, [SP, #-0x100] (write IWRAM)
		0xE2844001, # 0xBC: ADD R4, R4, #1
		0xEAFFFFDE, # 0xC0: B frame_loop
	]

	var $i = 0.U64
	while $i < List.len(arm_prog) {
		w = List.get(arm_prog, $i) ?? 0
		$rom = write_le32($rom, $i * 4, w)
		$i = $i + 1
	}

	# Thumb subroutine at 0x08000100: mix R1 with R6, return to ARM via BX LR
	thumb_prog : List(U16)
	thumb_prog = [
		0x0049, # LSL R1, R1, #1
		0x310D, # ADD R1, #13
		0x4071, # EOR R1, R6
		0x1989, # ADD R1, R1, R6
		0x4770, # BX LR
	]
	var $t = 0.U64
	while $t < List.len(thumb_prog) {
		h = List.get(thumb_prog, $t) ?? 0
		$rom = write_le16($rom, 0x100 + $t * 2, h)
		$t = $t + 1
	}
	$rom
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	bios = build_bios()
	rom = build_rom(extra)
	var $m = match Machine.init(bios, rom, SRAM(SRAM.init())) {
		Ok(machine) => machine
		Err(_) => crash "birbGBA Machine.init failed"
	}

	# Perturb GBA key input from runtime args so framebuffer + CPU state depend on input
	key_mask = (extra.bitwise_and(0x3FF)).to_u16_wrap()
	$m = Machine.set_pressed($m, key_mask)

	# 1 GBA frame = 280,896 cycles (228 scanlines * 1232 cycles); 20 frames ≈ 200ms compute
	frames = 20.U64 + extra
	target_cycles = frames * 280896
	res = match Machine.run_until($m, target_cycles, 50000000) {
		Ok(r) => r
		Err(_) => crash "birbGBA Machine.run_until failed"
	}
	done = res.machine

	# FNV-1a checksum over all 240x160 BGR555 framebuffer pixels + CPU PC + cycle count
	var $h = 1469598103934665603.U64
	fb = Machine.get_framebuffer(done)
	var $nonzero = 0.U64
	for px in fb {
		if px != 0 {
			$nonzero = $nonzero + 1
		}
		$h = $h.bitwise_xor(px.to_u64()).times_wrap(1099511628211)
	}
	pc = ARM7TDMI.getPC(Cpu.get_core(Machine.get_cpu(done)))
	cyc = Machine.get_time(done)
	$h = $h.bitwise_xor(pc.to_u64()).times_wrap(1099511628211)
	$h = $h.bitwise_xor(cyc).times_wrap(1099511628211)
	"birbgba=${frames.to_str()}:${$nonzero.to_str()}:${pc.to_str()}:${cyc.to_str()}:${$h.to_str()}"
}
