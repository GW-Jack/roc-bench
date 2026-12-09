app [run!] { pf: platform "../../platform/main.roc" }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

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

hash3 : U8, U8, U8 -> U64
hash3 = |b0, b1, b2| {
	v0 = b0.to_u64().shl_wrap(8)
	v1 = b1.to_u64().shl_wrap(4)
	v2 = b2.to_u64()
	(v0.bitwise_xor(v1).bitwise_xor(v2)).bitwise_and(4095)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 2000000.U64 + extra * 10000

	# Generate structured compressible corpus (repeated phrases + pseudo-random noise)
	var $src = List.with_capacity(n)
	var $state = 0x517cc1b727220a95.U64.plus_wrap(extra * 4099)
	var $i = 0.U64
	while $i < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		r = ($state.shr_wrap(24)).bitwise_and(255)
		if r < 140 and $i >= 32 {
			# Copy a short phrase from recent history
			back = 16 + (($state.shr_wrap(16)) % 240)
			start = if $i > back { $i - back } else { 0 }
			plen = 6 + (($state.shr_wrap(8)) % 12)
			var $k = 0.U64
			while $k < plen and $i < n {
				$src = List.append($src, get_u8($src, start + $k))
				$i = $i + 1
				$k = $k + 1
			}
		} else {
			ch = (97 + (r % 26)).to_u8_wrap()
			$src = List.append($src, ch)
			$i = $i + 1
		}
	}

	# LZ77 single-slot hash encoder (window 4096, min_match 4, max_match 34)
	var $head = List.repeat(0.U64, 4096)
	var $enc = List.with_capacity(n)
	var $pos = 0.U64
	while $pos < n {
		var $mlen = 0.U64
		var $mdist = 0.U64
		if $pos + 4 <= n {
			h = hash3(get_u8($src, $pos), get_u8($src, $pos + 1), get_u8($src, $pos + 2))
			prev = get_u64($head, h)
			$head = set_u64($head, h, $pos + 1)
			if prev > 0 {
				cand = prev - 1
				dist = $pos - cand
				if dist >= 1 and dist <= 4095 {
					var $lim = n - $pos
					if $lim > 34 {
						$lim = 34
					}
					var $m = 0.U64
					while $m < $lim and get_u8($src, cand + $m) == get_u8($src, $pos + $m) {
						$m = $m + 1
					}
					if $m >= 4 {
						$mlen = $m
						$mdist = dist
					}
				}
			}
		}

		if $mlen >= 4 {
			$enc = List.append($enc, $mlen.to_u8_wrap())
			$enc = List.append($enc, ($mdist.shr_wrap(8)).to_u8_wrap())
			$enc = List.append($enc, ($mdist.bitwise_and(255)).to_u8_wrap())
			# Index interior positions for better compression
			var $s = 1.U64
			while $s < $mlen and $pos + $s + 3 <= n {
				h2 = hash3(get_u8($src, $pos + $s), get_u8($src, $pos + $s + 1), get_u8($src, $pos + $s + 2))
				$head = set_u64($head, h2, $pos + $s + 1)
				$s = $s + 1
			}
			$pos = $pos + $mlen
		} else {
			$enc = List.append($enc, 0.U8)
			$enc = List.append($enc, get_u8($src, $pos))
			$pos = $pos + 1
		}
	}

	# LZ77 decoder
	enc_len = List.len($enc)
	var $dec = List.with_capacity(n)
	var $ep = 0.U64
	while $ep < enc_len {
		tag = get_u8($enc, $ep).to_u64()
		if tag == 0 {
			$dec = List.append($dec, get_u8($enc, $ep + 1))
			$ep = $ep + 2
		} else {
			hi = get_u8($enc, $ep + 1).to_u64()
			lo = get_u8($enc, $ep + 2).to_u64()
			dist = hi.shl_wrap(8).bitwise_or(lo)
			base = List.len($dec) - dist
			var $c = 0.U64
			while $c < tag {
				$dec = List.append($dec, get_u8($dec, base + $c))
				$c = $c + 1
			}
			$ep = $ep + 3
		}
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

	"lz77_codec=${n.to_str()}:${enc_len.to_str()}:${$matched.to_str()}:${$chk.to_str()}"
}
