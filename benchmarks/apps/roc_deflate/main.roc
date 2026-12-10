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

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	payload = build_payload(1800 + extra * 50)
	orig_len = List.len(payload)

	c1 = Deflate.compress(payload, 1)
	c6 = Deflate.compress(payload, 6)

	d1_len = match Deflate.decompress(c1) {
		Ok(out) => List.len(out)
		Err(_) => 0
	}
	d6_len = match Deflate.decompress(c6) {
		Ok(out) => List.len(out)
		Err(_) => 0
	}

	"roc_deflate=${orig_len.to_str()}:${List.len(c1).to_str()}:${List.len(c6).to_str()}:${d1_len.to_str()}:${d6_len.to_str()}"
}
