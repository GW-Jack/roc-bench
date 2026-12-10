Lexer :: [].{
	Token := [
		LParen,
		RParen,
		Int(I64),
		Sym(Str),
	]

	is_ws : U8 -> Bool
	is_ws = |b| b == 32 or b == 9 or b == 10 or b == 13

	is_digit : U8 -> Bool
	is_digit = |b| b >= 48 and b <= 57

	is_delim : U8 -> Bool
	is_delim = |b| is_ws(b) or b == 40 or b == 41

	tokenize : Str -> List(Token)
	tokenize = |src| {
		bytes = Str.to_utf8(src)
		n = List.len(bytes)
		var $pos = 0.U64
		var $out = List.with_capacity(n // 2 + 8)

		while $pos < n {
			b = List.get(bytes, $pos) ?? 0
			if is_ws(b) {
				$pos = $pos + 1
			} else if b == 40 {
				$out = List.append($out, Token.LParen)
				$pos = $pos + 1
			} else if b == 41 {
				$out = List.append($out, Token.RParen)
				$pos = $pos + 1
			} else {
				start = $pos
				while $pos < n and !is_delim(List.get(bytes, $pos) ?? 0) {
					$pos = $pos + 1
				}
				len = $pos - start
				first = List.get(bytes, start) ?? 0
				is_neg_num = first == 45 and len > 1 and is_digit(List.get(bytes, start + 1) ?? 0)
				if is_digit(first) or is_neg_num {
					var $val = 0.I64
					var $k = if is_neg_num { start + 1 } else { start }
					while $k < $pos {
						d = ((List.get(bytes, $k) ?? 48) - 48).to_i64()
						$val = $val * 10 + d
						$k = $k + 1
					}
					signed = if is_neg_num { 0 - $val } else { $val }
					$out = List.append($out, Token.Int(signed))
				} else {
					slice = List.sublist(bytes, { start, len })
					sym = Str.from_utf8(slice) ?? ""
					$out = List.append($out, Token.Sym(sym))
				}
			}
		}
		$out
	}
}
