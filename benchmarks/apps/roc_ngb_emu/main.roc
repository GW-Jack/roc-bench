app [run!] {
	pf: platform "../../platform/main.roc",
	rom: "../bench_rom/main.roc",
	ngb: ".upstream/package/main.roc",
}

import rom.BenchRom
import ngb.GameBoy

## Headless roc-ngb-emu (DMG) benchmark driver — fetches ricardo-valero/roc-ngb-emu
## on demand at pinned commit 5ac1901f and runs the exact same 32 KiB BenchRom.roc.
run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	rom = BenchRom.build(extra.to_u8_wrap())
	frames = 30.U64 + extra
	var $gb = GameBoy.init(rom)
	var $f = 0.U64
	while $f < frames {
		$gb = $gb.run_frame(GameBoy.no_input({}))
		$f = $f + 1
	}

	# FNV-1a checksum over the final 160x144 RGB555 framebuffer + WRAM state
	var $h = 1469598103934665603.U64
	fb = $gb.framebuffer()
	n = List.len(fb)
	var $i = 0.U64
	while $i < n {
		px = List.get(fb, $i) ?? 0
		$h = $h.bitwise_xor(px.to_u64()).times_wrap(1099511628211)
		$i = $i + 1
	}
	w0 = $gb.peek(0xC000)
	w1 = $gb.peek(0xC001)
	$h = $h.bitwise_xor(w0.to_u64()).times_wrap(1099511628211)
	$h = $h.bitwise_xor(w1.to_u64()).times_wrap(1099511628211)
	"roc_ngb_emu=${frames.to_str()}:${w0.to_str()}:${$h.to_str()}"
}
