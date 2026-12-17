app [run!] { pf: platform "../../platform/main.roc" }

Huff := [Leaf(U64, U64), Branch(U64, Huff, Huff)]

huff_weight : Huff -> U64
huff_weight = |h|
	match h {
		Huff.Leaf(w, _) => w
		Huff.Branch(w, _, _) => w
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

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

get_huff : List(Huff), U64 -> Huff
get_huff = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => Huff.Leaf(0, 0)
	}

build_codes : Huff, U64, U64, { codes : List(U64), lens : List(U64) } -> { codes : List(U64), lens : List(U64) }
build_codes = |node, bits, depth, acc|
	match node {
		Huff.Leaf(_, sym) => {
			d = if depth == 0 { 1.U64 } else { depth }
			{
				codes: set_u64(acc.codes, sym, bits),
				lens: set_u64(acc.lens, sym, d),
			}
		}
		Huff.Branch(_, left, right) => {
			acc1 = build_codes(left, bits.shl_wrap(1), depth + 1, acc)
			build_codes(right, bits.shl_wrap(1).bitwise_or(1), depth + 1, acc1)
		}
	}

decode_sym : Huff, List(U8), U64, U8 -> { sym : U64, byte_idx : U64, bit_pos : U8 }
decode_sym = |node, encoded, byte_idx, bit_pos|
	match node {
		Huff.Leaf(_, sym) => { sym, byte_idx, bit_pos }
		Huff.Branch(_, left, right) => {
			b = get_u8(encoded, byte_idx).to_u64()
			shift = (7.U8 - bit_pos)
			bit = (b.shr_wrap(shift)).bitwise_and(1)
			next_byte_idx = if bit_pos == 7 { byte_idx + 1 } else { byte_idx }
			next_bit_pos = if bit_pos == 7 { 0.U8 } else { bit_pos + 1 }
			if bit == 0 {
				decode_sym(left, encoded, next_byte_idx, next_bit_pos)
			} else {
				decode_sym(right, encoded, next_byte_idx, next_bit_pos)
			}
		}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 1500000.U64 + extra * 20000

	var $src = List.with_capacity(n)
	var $freqs = List.repeat(0.U64, 256)
	var $state = 0x9e3779b97f4a7c15.U64.plus_wrap(extra * 131071)
	var $i = 0.U64
	while $i < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		r = ($state.shr_wrap(24)).bitwise_and(255)
		sym = (r * r).shr_wrap(8)
		$src = List.append($src, sym.to_u8_wrap())
		$freqs = set_u64($freqs, sym, get_u64($freqs, sym) + 1)
		$i = $i + 1
	}

	# Build Huffman tree from non-zero frequency symbols
	var $nodes = List.with_capacity(256)
	var $s = 0.U64
	while $s < 256 {
		f = get_u64($freqs, $s)
		if f > 0 {
			$nodes = List.append($nodes, Huff.Leaf(f, $s))
		}
		$s = $s + 1
	}

	while List.len($nodes) > 1 {
		cur_len = List.len($nodes)
		var $m1 = 0.U64
		var $w1 = huff_weight(get_huff($nodes, 0))
		var $k = 1.U64
		while $k < cur_len {
			wk = huff_weight(get_huff($nodes, $k))
			if wk < $w1 {
				$w1 = wk
				$m1 = $k
			}
			$k = $k + 1
		}

		var $m2 = if $m1 == 0 { 1.U64 } else { 0.U64 }
		var $w2 = huff_weight(get_huff($nodes, $m2))
		var $k2 = 0.U64
		while $k2 < cur_len {
			if $k2 != $m1 {
				wk = huff_weight(get_huff($nodes, $k2))
				if wk < $w2 {
					$w2 = wk
					$m2 = $k2
				}
			}
			$k2 = $k2 + 1
		}

		n1 = get_huff($nodes, $m1)
		n2 = get_huff($nodes, $m2)
		merged = Huff.Branch($w1 + $w2, n1, n2)

		var $next = List.with_capacity(cur_len - 1)
		var $j = 0.U64
		while $j < cur_len {
			if $j != $m1 and $j != $m2 {
				$next = List.append($next, get_huff($nodes, $j))
			}
			$j = $j + 1
		}
		$next = List.append($next, merged)
		$nodes = $next
	}

	root = get_huff($nodes, 0)
	tbl = build_codes(root, 0, 0, { codes: List.repeat(0.U64, 256), lens: List.repeat(0.U64, 256) })

	# Bit-packed encode
	var $encoded = List.with_capacity(n)
	var $bit_buf = 0.U64
	var $bit_cnt = 0.U64
	var $ei = 0.U64
	while $ei < n {
		sym = get_u8($src, $ei).to_u64()
		code = get_u64(tbl.codes, sym)
		clen = get_u64(tbl.lens, sym)
		$bit_buf = ($bit_buf.shl_wrap(clen.to_u8_wrap())).bitwise_or(code)
		$bit_cnt = $bit_cnt + clen
		while $bit_cnt >= 8 {
			$bit_cnt = $bit_cnt - 8
			out_b = ($bit_buf.shr_wrap($bit_cnt.to_u8_wrap())).bitwise_and(255)
			$encoded = List.append($encoded, out_b.to_u8_wrap())
		}
		$ei = $ei + 1
	}
	if $bit_cnt > 0 {
		pad = (8 - $bit_cnt).to_u8_wrap()
		out_b = ($bit_buf.shl_wrap(pad)).bitwise_and(255)
		$encoded = List.append($encoded, out_b.to_u8_wrap())
	}

	# Bit-by-bit tree decode + verify roundtrip
	var $byte_idx = 0.U64
	var $bit_pos = 0.U8
	var $matched = 0.U64
	var $chk = 0.U64
	var $di = 0.U64
	while $di < n {
		step = decode_sym(root, $encoded, $byte_idx, $bit_pos)
		$byte_idx = step.byte_idx
		$bit_pos = step.bit_pos
		if step.sym == get_u8($src, $di).to_u64() {
			$matched = $matched + 1
		}
		$chk = $chk.times_wrap(131).plus_wrap(step.sym)
		$di = $di + 1
	}

	enc_len = List.len($encoded)
	"huffman_codec=${n.to_str()}:${enc_len.to_str()}:${$matched.to_str()}:${$chk.to_str()}"
}
