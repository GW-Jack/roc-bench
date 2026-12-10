app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	vt: ".upstream/core/main.roc",
}

import vt.Terminal

build_stream : U64 -> List(U8)
build_stream = |lines| {
	esc = "\u(001b)"
	var $s = Str.with_capacity(lines * 96)
	$s = Str.concat($s, "${esc}]0;termigan-bench\u(0007)")
	var $i = 0.U64
	while $i < lines {
		c = (($i * 19) % 216) + 16
		$s = Str.concat($s, "${esc}[1;38;5;")
		$s = Str.concat($s, c.to_str())
		$s = Str.concat($s, "m[")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, "]${esc}[0m INFO worker=arm64 latency=")
		$s = Str.concat($s, (($i * 31) % 999).to_str())
		$s = Str.concat($s, "us ${esc}[38;2;120;200;255mstatus=OK${esc}[0m\r\n")
		if ($i % 25) == 0 {
			$s = Str.concat($s, "${esc}[2;1H${esc}[K--- frame checkpoint ---")
			$s = Str.concat($s, "${esc}[40;1H\r\n")
		}
		$i = $i + 1
	}
	Str.to_utf8($s)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	stream = build_stream(1200 + extra * 50)

	var $term = Terminal.init({ cols: 120, rows: 40, scrollback_cap: 500 })
	$term = $term.write(stream)

	sb = $term.scrollback_len()
	ev = $term.evicted_count().to_u64()
	gl = $term.grid_len()
	"termigan=${sb.to_str()}:${ev.to_str()}:${gl.to_str()}"
}
