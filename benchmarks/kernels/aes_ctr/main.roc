app [run!] { pf: platform "../../platform/main.roc" }

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_u64 : List(U64), U64, U64 -> List(U64)
set_u64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

xtime : U64 -> U64
xtime = |x| {
	s = x.shl_wrap(1)
	if s.bitwise_and(256) != 0 {
		s.bitwise_xor(283).bitwise_and(255)
	} else {
		s.bitwise_and(255)
	}
}

gf_mul : U64, U64 -> U64
gf_mul = |a_in, b_in| {
	var $a = a_in
	var $b = b_in
	var $p = 0.U64
	var $i = 0.U64
	while $i < 8 {
		if $b.bitwise_and(1) != 0 {
			$p = $p.bitwise_xor($a)
		}
		$a = xtime($a)
		$b = $b.shr_wrap(1)
		$i = $i + 1
	}
	$p
}

gf_inv : U64 -> U64
gf_inv = |a|
	if a == 0 {
		0
	} else {
		var $res = 1.U64
		var $base = a
		var $exp = 254.U64
		while $exp > 0 {
			if $exp.bitwise_and(1) != 0 {
				$res = gf_mul($res, $base)
			}
			$base = gf_mul($base, $base)
			$exp = $exp.shr_wrap(1)
		}
		$res
	}

rotl8 : U64, U8 -> U64
rotl8 = |x, shift|
	(x.shl_wrap(shift).bitwise_or(x.shr_wrap(8 - shift))).bitwise_and(255)

build_sbox : () -> List(U64)
build_sbox = || {
	var $sb = List.with_capacity(256)
	var $i = 0.U64
	while $i < 256 {
		b = gf_inv($i)
		s = b
			.bitwise_xor(rotl8(b, 1))
			.bitwise_xor(rotl8(b, 2))
			.bitwise_xor(rotl8(b, 3))
			.bitwise_xor(rotl8(b, 4))
			.bitwise_xor(0x63)
		$sb = List.append($sb, s)
		$i = $i + 1
	}
	$sb
}

sub_word : List(U64), U64 -> U64
sub_word = |sbox, w| {
	b0 = get_u64(sbox, w.shr_wrap(24).bitwise_and(255))
	b1 = get_u64(sbox, w.shr_wrap(16).bitwise_and(255))
	b2 = get_u64(sbox, w.shr_wrap(8).bitwise_and(255))
	b3 = get_u64(sbox, w.bitwise_and(255))
	b0.shl_wrap(24).bitwise_or(b1.shl_wrap(16)).bitwise_or(b2.shl_wrap(8)).bitwise_or(b3)
}

rot_word : U64 -> U64
rot_word = |w|
	((w.shl_wrap(8)).bitwise_or(w.shr_wrap(24))).bitwise_and(0xffffffff)

expand_key : List(U64), U64, U64, U64, U64 -> List(U64)
expand_key = |sbox, k0, k1, k2, k3| {
	var $rk = List.repeat(0.U64, 44)
	$rk = set_u64($rk, 0, k0)
	$rk = set_u64($rk, 1, k1)
	$rk = set_u64($rk, 2, k2)
	$rk = set_u64($rk, 3, k3)
	var $rcon = 1.U64
	var $i = 4.U64
	while $i < 44 {
		var $tmp = get_u64($rk, $i - 1)
		if $i % 4 == 0 {
			$tmp = sub_word(sbox, rot_word($tmp)).bitwise_xor($rcon.shl_wrap(24))
			$rcon = xtime($rcon)
		}
		$rk = set_u64($rk, $i, get_u64($rk, $i - 4).bitwise_xor($tmp))
		$i = $i + 1
	}
	$rk
}

mix_col : U64, U64, U64, U64 -> U64
mix_col = |a0, a1, a2, a3| {
	t = a0.bitwise_xor(a1).bitwise_xor(a2).bitwise_xor(a3)
	r0 = a0.bitwise_xor(t).bitwise_xor(xtime(a0.bitwise_xor(a1)))
	r1 = a1.bitwise_xor(t).bitwise_xor(xtime(a1.bitwise_xor(a2)))
	r2 = a2.bitwise_xor(t).bitwise_xor(xtime(a2.bitwise_xor(a3)))
	r3 = a3.bitwise_xor(t).bitwise_xor(xtime(a3.bitwise_xor(a0)))
	r0.shl_wrap(24).bitwise_or(r1.shl_wrap(16)).bitwise_or(r2.shl_wrap(8)).bitwise_or(r3)
}

aes_encrypt_block : List(U64), List(U64), U64, U64, U64, U64 -> { w0 : U64, w1 : U64, w2 : U64, w3 : U64 }
aes_encrypt_block = |sbox, rk, in0, in1, in2, in3| {
	var $w0 = in0.bitwise_xor(get_u64(rk, 0))
	var $w1 = in1.bitwise_xor(get_u64(rk, 1))
	var $w2 = in2.bitwise_xor(get_u64(rk, 2))
	var $w3 = in3.bitwise_xor(get_u64(rk, 3))

	var $r = 1.U64
	while $r <= 9 {
		# SubBytes + ShiftRows + MixColumns combined per column
		c0 = mix_col(
			get_u64(sbox, $w0.shr_wrap(24).bitwise_and(255)),
			get_u64(sbox, $w1.shr_wrap(16).bitwise_and(255)),
			get_u64(sbox, $w2.shr_wrap(8).bitwise_and(255)),
			get_u64(sbox, $w3.bitwise_and(255)),
		)
		c1 = mix_col(
			get_u64(sbox, $w1.shr_wrap(24).bitwise_and(255)),
			get_u64(sbox, $w2.shr_wrap(16).bitwise_and(255)),
			get_u64(sbox, $w3.shr_wrap(8).bitwise_and(255)),
			get_u64(sbox, $w0.bitwise_and(255)),
		)
		c2 = mix_col(
			get_u64(sbox, $w2.shr_wrap(24).bitwise_and(255)),
			get_u64(sbox, $w3.shr_wrap(16).bitwise_and(255)),
			get_u64(sbox, $w0.shr_wrap(8).bitwise_and(255)),
			get_u64(sbox, $w1.bitwise_and(255)),
		)
		c3 = mix_col(
			get_u64(sbox, $w3.shr_wrap(24).bitwise_and(255)),
			get_u64(sbox, $w0.shr_wrap(16).bitwise_and(255)),
			get_u64(sbox, $w1.shr_wrap(8).bitwise_and(255)),
			get_u64(sbox, $w2.bitwise_and(255)),
		)
		rk_off = $r * 4
		$w0 = c0.bitwise_xor(get_u64(rk, rk_off))
		$w1 = c1.bitwise_xor(get_u64(rk, rk_off + 1))
		$w2 = c2.bitwise_xor(get_u64(rk, rk_off + 2))
		$w3 = c3.bitwise_xor(get_u64(rk, rk_off + 3))
		$r = $r + 1
	}

	# Final round (no MixColumns)
	f0 = get_u64(sbox, $w0.shr_wrap(24).bitwise_and(255)).shl_wrap(24)
		.bitwise_or(get_u64(sbox, $w1.shr_wrap(16).bitwise_and(255)).shl_wrap(16))
		.bitwise_or(get_u64(sbox, $w2.shr_wrap(8).bitwise_and(255)).shl_wrap(8))
		.bitwise_or(get_u64(sbox, $w3.bitwise_and(255)))
		.bitwise_xor(get_u64(rk, 40))
	f1 = get_u64(sbox, $w1.shr_wrap(24).bitwise_and(255)).shl_wrap(24)
		.bitwise_or(get_u64(sbox, $w2.shr_wrap(16).bitwise_and(255)).shl_wrap(16))
		.bitwise_or(get_u64(sbox, $w3.shr_wrap(8).bitwise_and(255)).shl_wrap(8))
		.bitwise_or(get_u64(sbox, $w0.bitwise_and(255)))
		.bitwise_xor(get_u64(rk, 41))
	f2 = get_u64(sbox, $w2.shr_wrap(24).bitwise_and(255)).shl_wrap(24)
		.bitwise_or(get_u64(sbox, $w3.shr_wrap(16).bitwise_and(255)).shl_wrap(16))
		.bitwise_or(get_u64(sbox, $w0.shr_wrap(8).bitwise_and(255)).shl_wrap(8))
		.bitwise_or(get_u64(sbox, $w1.bitwise_and(255)))
		.bitwise_xor(get_u64(rk, 42))
	f3 = get_u64(sbox, $w3.shr_wrap(24).bitwise_and(255)).shl_wrap(24)
		.bitwise_or(get_u64(sbox, $w0.shr_wrap(16).bitwise_and(255)).shl_wrap(16))
		.bitwise_or(get_u64(sbox, $w1.shr_wrap(8).bitwise_and(255)).shl_wrap(8))
		.bitwise_or(get_u64(sbox, $w2.bitwise_and(255)))
		.bitwise_xor(get_u64(rk, 43))

	{ w0: f0, w1: f1, w2: f2, w3: f3 }
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	blocks = 400000.U64 + extra * 5000

	sbox = build_sbox()
	rk = expand_key(sbox, 0x2b7e1516, 0x28aed2a6, 0xabf71588, 0x09cf4f3c)

	var $chk = 0.U64
	var $matched = 0.U64
	var $b = 0.U64
	while $b < blocks {
		p0 = ($b.times_wrap(2654435761)).bitwise_and(0xffffffff)
		p1 = (($b + 1).times_wrap(2246822519)).bitwise_and(0xffffffff)
		p2 = (($b + 2).times_wrap(3266489917)).bitwise_and(0xffffffff)
		p3 = (($b + 3).times_wrap(668265263)).bitwise_and(0xffffffff)

		ks = aes_encrypt_block(sbox, rk, 0xf0f1f2f3, 0xf4f5f6f7, 0xf8f9fafb, $b.bitwise_and(0xffffffff))
		c0 = p0.bitwise_xor(ks.w0)
		c1 = p1.bitwise_xor(ks.w1)
		c2 = p2.bitwise_xor(ks.w2)
		c3 = p3.bitwise_xor(ks.w3)

		$chk = $chk.times_wrap(131).plus_wrap(c0)
		$chk = $chk.times_wrap(131).plus_wrap(c1)
		$chk = $chk.times_wrap(131).plus_wrap(c2)
		$chk = $chk.times_wrap(131).plus_wrap(c3)

		# Verify CTR decrypt on every 16th block
		if ($b.bitwise_and(15)) == 0 {
			ks2 = aes_encrypt_block(sbox, rk, 0xf0f1f2f3, 0xf4f5f6f7, 0xf8f9fafb, $b.bitwise_and(0xffffffff))
			if c0.bitwise_xor(ks2.w0) == p0 and c1.bitwise_xor(ks2.w1) == p1 and c2.bitwise_xor(ks2.w2) == p2 and c3.bitwise_xor(ks2.w3) == p3 {
				$matched = $matched + 1
			}
		}
		$b = $b + 1
	}

	"aes_ctr=${blocks.to_str()}:${$matched.to_str()}:${$chk.to_str()}"
}
