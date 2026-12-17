app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	vt: ".upstream/core/main.roc",
}

import vt.Terminal

build_stream : U64 -> List(U8)
build_stream = |lines| {
	esc = "\u(001b)"
	var $s = Str.with_capacity(lines * 96)
	$s = Str.concat($s, "${esc}]0;termigan-bench-${lines.to_str()}\u(0007)")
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

hash_bytes : List(U8), U64 -> U64
hash_bytes = |bs, init| {
	var $h = init
	for b in bs {
		$h = ($h.bitwise_xor(b.to_u64())).times_wrap(1099511628211)
	}
	$h
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	stream = build_stream(1200 + extra * 50)

	var $term = Terminal.init({ cols: 120, rows: 40, scrollback_cap: 500 })
	$term = $term.write(stream)

	sb = $term.scrollback_len()
	ev = $term.evicted_count().to_u64()
	screen = $term.extract_text({ start_row: 0, start_col: 0, end_row: 39, end_col: 119 })
	title = $term.title_bytes()
	chk = hash_bytes(title, hash_bytes(screen, 1469598103934665603))
	"termigan=${sb.to_str()}:${ev.to_str()}:${List.len(screen).to_str()}:${chk.to_str()}"
}
