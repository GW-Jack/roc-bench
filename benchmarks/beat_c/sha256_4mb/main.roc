app [run!] { pf: platform "../../platform/main.roc" }
rotr : U32, U8 -> U32
rotr = |x, n| x.shr_zf_wrap(n).bitwise_or(x.shl_wrap(32 - n))
get_u32 : List(U32), U64 -> U32
get_u32 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 0 }
set_u32 : List(U32), U64, U32 -> List(U32)
set_u32 = |xs, i, v| match List.set(xs, i, v) { Ok(n) => n, Err(_) => xs }
run! : Str => Str
run! = |input| {
	k_tbl : List(U32)
	k_tbl = [
		0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
		0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
		0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
		0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
		0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
		0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
		0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
		0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
	]
	var $h0 = 0x6a09e667.U32
	var $h1 = 0xbb67ae85.U32
	var $h2 = 0x3c6ef372.U32
	var $h3 = 0xa54ff53a.U32
	var $h4 = 0x510e527f.U32
	var $h5 = 0x9b05688c.U32
	var $h6 = 0x1f83d9ab.U32
	var $h7 = 0x5be0cd19.U32
	var $w = List.repeat(0.U32, 64)
	blocks = 65536.U64 + Str.count_utf8_bytes(input)
	var $blk = 0.U64
	while $blk < blocks {
		var $i = 0.U64
		while $i < 16 {
			word = ($blk.to_u32_wrap().times_wrap(2654435761)).plus_wrap($i.to_u32_wrap().times_wrap(40503))
			$w = set_u32($w, $i, word)
			$i = $i + 1
		}
		while $i < 64 {
			w15 = get_u32($w, $i - 15)
			s0 = rotr(w15, 7).bitwise_xor(rotr(w15, 18)).bitwise_xor(w15.shr_zf_wrap(3))
			w2 = get_u32($w, $i - 2)
			s1 = rotr(w2, 17).bitwise_xor(rotr(w2, 19)).bitwise_xor(w2.shr_zf_wrap(10))
			val = get_u32($w, $i - 16).plus_wrap(s0).plus_wrap(get_u32($w, $i - 7)).plus_wrap(s1)
			$w = set_u32($w, $i, val)
			$i = $i + 1
		}
		var $a = $h0
		var $b = $h1
		var $c = $h2
		var $d = $h3
		var $e = $h4
		var $f = $h5
		var $g = $h6
		var $h = $h7
		var $r = 0.U64
		while $r < 64 {
			s1 = rotr($e, 6).bitwise_xor(rotr($e, 11)).bitwise_xor(rotr($e, 25))
			not_e = $e.bitwise_xor(0xffffffff)
			ch = $e.bitwise_and($f).bitwise_xor(not_e.bitwise_and($g))
			temp1 = $h.plus_wrap(s1).plus_wrap(ch).plus_wrap(get_u32(k_tbl, $r)).plus_wrap(get_u32($w, $r))
			s0 = rotr($a, 2).bitwise_xor(rotr($a, 13)).bitwise_xor(rotr($a, 22))
			maj = $a.bitwise_and($b).bitwise_xor($a.bitwise_and($c)).bitwise_xor($b.bitwise_and($c))
			temp2 = s0.plus_wrap(maj)
			$h = $g
			$g = $f
			$f = $e
			$e = $d.plus_wrap(temp1)
			$d = $c
			$c = $b
			$b = $a
			$a = temp1.plus_wrap(temp2)
			$r = $r + 1
		}
		$h0 = $h0.plus_wrap($a)
		$h1 = $h1.plus_wrap($b)
		$h2 = $h2.plus_wrap($c)
		$h3 = $h3.plus_wrap($d)
		$h4 = $h4.plus_wrap($e)
		$h5 = $h5.plus_wrap($f)
		$h6 = $h6.plus_wrap($g)
		$h7 = $h7.plus_wrap($h)
		$blk = $blk + 1
	}
	"sha256=${$h0.to_str()}:${$h7.to_str()}"
}
