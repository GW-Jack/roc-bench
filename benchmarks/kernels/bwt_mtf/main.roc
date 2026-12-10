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

cmp_rot : List(U8), U64, U64, U64 -> [Before, Same, After]
cmp_rot = |blk, m, a, b| {
	if a == b {
		Same
	} else {
		var $k = 0.U64
		var $res = Same
		while $k < m {
			ca = get_u8(blk, (a + $k) % m)
			cb = get_u8(blk, (b + $k) % m)
			if ca < cb {
				$res = Before
				break
			} else if ca > cb {
				$res = After
				break
			}
			$k = $k + 1
		}
		if $res == Same {
			a.order_relative_to(b)
		} else {
			$res
		}
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	blocks = 80.U64 + extra * 2
	m = 1024.U64

	var $state = 0x9988776655443321.U64.plus_wrap(extra * 4099)
	var $matched = 0.U64
	var $mtf_zeros = 0.U64
	var $chk = 0.U64

	var $b = 0.U64
	while $b < blocks {
		# Generate structured compressible 1024-byte block over 16-symbol alphabet
		var $blk = List.with_capacity(m)
		var $i = 0.U64
		while $i < m {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			r = ($state.shr_wrap(24)).bitwise_and(255)
			if r < 150 and $i >= 16 {
				back = 4 + (($state.shr_wrap(16)) % 12)
				$blk = List.append($blk, get_u8($blk, $i - back))
			} else {
				$blk = List.append($blk, (r % 16).to_u8_wrap())
			}
			$i = $i + 1
		}

		# Build rotation indices and sort
		var $rots = List.with_capacity(m)
		var $ri = 0.U64
		while $ri < m {
			$rots = List.append($rots, $ri)
			$ri = $ri + 1
		}
		sorted = List.sort_with($rots, |a, b| cmp_rot($blk, m, a, b))

		# Extract BWT last column + primary index
		var $last_col = List.with_capacity(m)
		var $primary = 0.U64
		var $si = 0.U64
		while $si < m {
			idx = get_u64(sorted, $si)
			if idx == 0 {
				$primary = $si
			}
			prev_pos = if idx == 0 { m - 1 } else { idx - 1 }
			$last_col = List.append($last_col, get_u8($blk, prev_pos))
			$si = $si + 1
		}

		# Move-To-Front encode
		var $alpha = List.with_capacity(16)
		var $ai = 0.U64
		while $ai < 16 {
			$alpha = List.append($alpha, $ai.to_u8_wrap())
			$ai = $ai + 1
		}
		var $mtf = List.with_capacity(m)
		var $mi = 0.U64
		while $mi < m {
			sym = get_u8($last_col, $mi)
			var $pos = 0.U64
			while $pos < 16 and get_u8($alpha, $pos) != sym {
				$pos = $pos + 1
			}
			if $pos == 0 {
				$mtf_zeros = $mtf_zeros + 1
			}
			$mtf = List.append($mtf, $pos.to_u8_wrap())
			var $sh = $pos
			while $sh > 0 {
				$alpha = set_u8($alpha, $sh, get_u8($alpha, $sh - 1))
				$sh = $sh - 1
			}
			$alpha = set_u8($alpha, 0, sym)
			$mi = $mi + 1
		}

		# Inverse Move-To-Front
		var $alpha2 = List.with_capacity(16)
		var $ai2 = 0.U64
		while $ai2 < 16 {
			$alpha2 = List.append($alpha2, $ai2.to_u8_wrap())
			$ai2 = $ai2 + 1
		}
		var $lcol2 = List.with_capacity(m)
		var $di = 0.U64
		while $di < m {
			pos = get_u8($mtf, $di).to_u64()
			sym = get_u8($alpha2, pos)
			$lcol2 = List.append($lcol2, sym)
			var $sh = pos
			while $sh > 0 {
				$alpha2 = set_u8($alpha2, $sh, get_u8($alpha2, $sh - 1))
				$sh = $sh - 1
			}
			$alpha2 = set_u8($alpha2, 0, sym)
			$di = $di + 1
		}

		# Inverse BWT via LF-mapping
		var $counts = List.repeat(0.U64, 16)
		var $ranks = List.with_capacity(m)
		var $li = 0.U64
		while $li < m {
			sym = get_u8($lcol2, $li).to_u64()
			c = get_u64($counts, sym)
			$ranks = List.append($ranks, c)
			$counts = set_u64($counts, sym, c + 1)
			$li = $li + 1
		}
		var $starts = List.repeat(0.U64, 16)
		var $tot = 0.U64
		var $ci = 0.U64
		while $ci < 16 {
			$starts = set_u64($starts, $ci, $tot)
			$tot = $tot + get_u64($counts, $ci)
			$ci = $ci + 1
		}

		var $dec = List.repeat(0.U8, m)
		var $row = $primary
		var $k = m
		while $k > 0 {
			$k = $k - 1
			sym = get_u8($lcol2, $row)
			$dec = set_u8($dec, $k, sym)
			$row = get_u64($starts, sym.to_u64()) + get_u64($ranks, $row)
		}

		var $vi = 0.U64
		while $vi < m {
			db = get_u8($dec, $vi)
			if db == get_u8($blk, $vi) {
				$matched = $matched + 1
			}
			$chk = $chk.times_wrap(131).plus_wrap(db.to_u64())
			$vi = $vi + 1
		}

		$b = $b + 1
	}

	"bwt_mtf=${blocks.to_str()}:${$matched.to_str()}:${$mtf_zeros.to_str()}:${$chk.to_str()}"
}
