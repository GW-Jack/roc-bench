app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	deflate: ".upstream/package/main.roc",
}

import deflate.Deflate

build_payload : U64 -> List(U8)
build_payload = |records| {
	var $s = Str.with_capacity(records * 96)
	var $i = 0.U64
	while $i < records {
		$s = Str.concat($s, "{\"ts\":1796918640,\"svc\":\"checkout-api\",\"region\":\"us-east-1\",\"id\":")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, ",\"ms\":")
		$s = Str.concat($s, (($i * 37 + 11) % 500).to_str())
		$s = Str.concat($s, ",\"ok\":true}\n")
		$i = $i + 1
	}
	Str.to_utf8($s)
}

fnv_bytes : List(U8) -> U64
fnv_bytes = |bs| {
	var $h = 1469598103934665603.U64
	for b in bs {
		$h = ($h.bitwise_xor(b.to_u64())).times_wrap(1099511628211)
	}
	$h
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	payload = build_payload(1800 + extra * 50)
	orig_len = List.len(payload)

	c1 = Deflate.compress(payload, 1)
	c6 = Deflate.compress(payload, 6)

	d1 = match Deflate.decompress(c1) {
		Ok(out) => out
		Err(_) => crash "Deflate.decompress(c1) failed"
	}
	if d1 != payload {
		crash "Deflate level 1 roundtrip mismatch"
	}
	d6 = match Deflate.decompress(c6) {
		Ok(out) => out
		Err(_) => crash "Deflate.decompress(c6) failed"
	}
	if d6 != payload {
		crash "Deflate level 6 roundtrip mismatch"
	}

	chk = fnv_bytes(c1).bitwise_xor(fnv_bytes(c6)).bitwise_xor(fnv_bytes(d6))
	"roc_deflate=${orig_len.to_str()}:${List.len(c1).to_str()}:${List.len(c6).to_str()}:${chk.to_str()}"
}
