app [run!] { pf: platform "../../platform/main.roc" }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_u8 : List(U8), U64, U8 -> List(U8)
set_u8 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	# Multiple of 3 for clean RFC-4648 block encode/decode
	n = 1500000.U64 + extra * 30000

	# Build RFC 4648 alphabet & inverse decode table
	enc_tbl = Str.to_utf8("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
	var $dec_tbl = List.repeat(0.U8, 256)
	var $ti = 0.U64
	while $ti < 64 {
		c = get_u8(enc_tbl, $ti).to_u64()
		$dec_tbl = set_u8($dec_tbl, c, $ti.to_u8_wrap())
		$ti = $ti + 1
	}

	# Generate deterministic payload
	var $src = List.with_capacity(n)
	var $state = 0xdeadbeefcafebabe.U64.plus_wrap(extra * 7919)
	var $i = 0.U64
	while $i < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		$src = List.append($src, ($state.shr_wrap(24)).to_u8_wrap())
		$i = $i + 1
	}

	# Encode 3 bytes -> 4 base64 chars
	enc_len = (n // 3) * 4
	var $enc = List.with_capacity(enc_len)
	var $p = 0.U64
	while $p < n {
		b0 = get_u8($src, $p).to_u64()
		b1 = get_u8($src, $p + 1).to_u64()
		b2 = get_u8($src, $p + 2).to_u64()
		v = b0.shl_wrap(16).bitwise_or(b1.shl_wrap(8)).bitwise_or(b2)
		$enc = List.append($enc, get_u8(enc_tbl, v.shr_wrap(18).bitwise_and(63)))
		$enc = List.append($enc, get_u8(enc_tbl, v.shr_wrap(12).bitwise_and(63)))
		$enc = List.append($enc, get_u8(enc_tbl, v.shr_wrap(6).bitwise_and(63)))
		$enc = List.append($enc, get_u8(enc_tbl, v.bitwise_and(63)))
		$p = $p + 3
	}

	# Decode 4 base64 chars -> 3 bytes
	var $dec = List.with_capacity(n)
	var $q = 0.U64
	while $q < enc_len {
		c0 = get_u8($dec_tbl, get_u8($enc, $q).to_u64()).to_u64()
		c1 = get_u8($dec_tbl, get_u8($enc, $q + 1).to_u64()).to_u64()
		c2 = get_u8($dec_tbl, get_u8($enc, $q + 2).to_u64()).to_u64()
		c3 = get_u8($dec_tbl, get_u8($enc, $q + 3).to_u64()).to_u64()
		v = c0.shl_wrap(18).bitwise_or(c1.shl_wrap(12)).bitwise_or(c2.shl_wrap(6)).bitwise_or(c3)
		$dec = List.append($dec, v.shr_wrap(16).to_u8_wrap())
		$dec = List.append($dec, v.shr_wrap(8).to_u8_wrap())
		$dec = List.append($dec, v.to_u8_wrap())
		$q = $q + 4
	}

	var $matched = 0.U64
	var $chk = 0.U64
	var $vi = 0.U64
	while $vi < n {
		db = get_u8($dec, $vi)
		if db == get_u8($src, $vi) {
			$matched = $matched + 1
		}
		$chk = $chk.times_wrap(131).plus_wrap(db.to_u64())
		$vi = $vi + 1
	}

	"base64_codec=${n.to_str()}:${enc_len.to_str()}:${$matched.to_str()}:${$chk.to_str()}"
}
