app [run!] {
	pf: platform "../../platform/main.roc",
	rom: "../bench_rom/main.roc",
}

import rom.BenchRom
import core/State
import core/Core

## Headless RocBoy (DMG) benchmark driver — zero SDL2 dependency, deterministic
## 32 KiB synthetic ROM exercising SM83 CPU, PPU scanlines, OAM sprites, Timer, and APU.
run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	rom = BenchRom.build(extra.to_u8_wrap())
	frames = 60.U64 + extra
	var $gb = State.new(rom, False, False, True)
	var $f = 0.U64
	while $f < frames {
		$gb = Core.step_frame($gb)
		$f = $f + 1
	}

	# FNV-1a checksum over the final 160x144 framebuffer + CPU registers + cycles
	var $h = 1469598103934665603.U64
	fb = $gb.ppu.fb
	n = List.len(fb)
	var $i = 0.U64
	while $i < n {
		px = List.get(fb, $i) ?? 0
		$h = $h.bitwise_xor(px.to_u64()).times_wrap(1099511628211)
		$i = $i + 1
	}
	$h = $h.bitwise_xor($gb.pc.to_u64()).times_wrap(1099511628211)
	$h = $h.bitwise_xor($gb.a.to_u64()).times_wrap(1099511628211)
	"rocboy=${frames.to_str()}:${$gb.total_t_cycles.to_str()}:${$h.to_str()}"
}
