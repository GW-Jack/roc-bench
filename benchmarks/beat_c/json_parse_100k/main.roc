app [run!] { pf: platform "../../platform/main.roc" }
get_u8 : List(U8), U64 -> U8
get_u8 = |bs, i| match List.get(bs, i) { Ok(v) => v, Err(_) => 0 }
skip_ws : List(U8), U64, U64 -> U64
skip_ws = |bs, pos0, len| {
	var $p = pos0
	while $p < len {
		c = get_u8(bs, $p)
		if c == 32 or c == 9 or c == 10 or c == 13 {
			$p = $p + 1
		} else {
			break
		}
	}
	$p
}
scan_string : List(U8), U64, U64 -> { next : U64, hash : U64 }
scan_string = |bs, pos0, len| {
	var $p = pos0 + 1
	var $h = 1469598103934665603.U64
	while $p < len {
		c = get_u8(bs, $p)
		if c == 34 {
			$p = $p + 1
			break
		} else if c == 92 {
			$p = $p + 2
			$h = $h.bitwise_xor(92).times_wrap(1099511628211)
		} else {
			$h = $h.bitwise_xor(c.to_u64()).times_wrap(1099511628211)
			$p = $p + 1
		}
	}
	{ next: $p, hash: $h }
}
scan_int : List(U8), U64, U64 -> { next : U64, val : I64 }
scan_int = |bs, pos0, len| {
	var $p = pos0
	var $neg = False
	if $p < len and get_u8(bs, $p) == 45 {
		$neg = True
		$p = $p + 1
	}
	var $acc = 0.I64
	while $p < len {
		c = get_u8(bs, $p)
		if c >= 48 and c <= 57 {
			$acc = $acc * 10 + (c - 48).to_i64()
			$p = $p + 1
		} else {
			break
		}
	}
	{ next: $p, val: if $neg { -$acc } else { $acc } }
}
parse_stream : List(U8) -> U64
parse_stream = |bs| {
	len = List.len(bs)
	var $p = 0.U64
	var $acc = 0.U64
	var $tokens = 0.U64
	while $p < len {
		$p = skip_ws(bs, $p, len)
		if $p >= len { break }
		c = get_u8(bs, $p)
		if c == 34 {
			r = scan_string(bs, $p, len)
			$p = r.next
			$acc = $acc.plus_wrap(r.hash)
			$tokens = $tokens + 1
		} else if c == 45 or (c >= 48 and c <= 57) {
			r = scan_int(bs, $p, len)
			$p = r.next
			$acc = $acc.plus_wrap(r.val.to_u64_wrap())
			$tokens = $tokens + 1
		} else if c == 116 {
			$p = $p + 4
			$acc = $acc.plus_wrap(1)
			$tokens = $tokens + 1
		} else if c == 102 {
			$p = $p + 5
			$tokens = $tokens + 1
		} else if c == 110 {
			$p = $p + 4
			$tokens = $tokens + 1
		} else {
			$p = $p + 1
		}
	}
	$acc.plus_wrap($tokens)
}
run! : Str => Str
run! = |input| {
	base = Str.to_utf8("[{\"id\":1042,\"name\":\"alpha\\\"beta\",\"score\":-98765,\"active\":true,\"tags\":[1,2,300,-42,null]},{\"id\":2084,\"name\":\"gamma_delta\",\"score\":123456,\"active\":false,\"tags\":[10,20,30,40,50]}]")
	n_extra = Str.count_utf8_bytes(input)
	var $buf = List.with_capacity(List.len(base) * 160 + 8)
	var $c = 0.U64
	while $c < 160 + n_extra {
		var $k = 0.U64
		while $k < List.len(base) {
			$buf = List.append($buf, get_u8(base, $k))
			$k = $k + 1
		}
		$c = $c + 1
	}
	var $total = 0.U64
	var $rep = 0.U64
	while $rep < 625 {
		$total = $total.plus_wrap(parse_stream($buf))
		$rep = $rep + 1
	}
	"jparse=${$total.to_str()}"
}
