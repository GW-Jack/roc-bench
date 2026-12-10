app [run!] { pf: platform "../../platform/main.roc" }

## Multilingual UTF-8 validation, lossy decoding, Unicode whitespace trimming,
## splitting, and re-joining. Exercises Roc's SIMD/SWAR UTF-8 validator,
## Str.from_utf8, Str.from_utf8_lossy, Unicode Str.trim, Str.split_on, and Str.join_with.

append_bytes : List(U8), List(U8) -> List(U8)
append_bytes = |dst, src| {
	var $out = dst
	n = List.len(src)
	var $i = 0.U64
	while $i < n {
		$out = List.append($out, List.get(src, $i) ?? 0)
		$i = $i + 1
	}
	$out
}

# Build a raw UTF-8 byte buffer containing valid 1-, 2-, 3-, and 4-byte sequences,
# Unicode whitespace (U+00A0 NBSP, U+3000 ideographic space), and optional invalid byte.
build_record_bytes : U64, Bool -> List(U8)
build_record_bytes = |idx, inject_bad| {
	var $buf = List.with_capacity(96)
	# Leading Unicode whitespace: U+3000 (E3 80 80) + ASCII space + U+00A0 (C2 A0)
	$buf = List.append($buf, 0xE3)
	$buf = List.append($buf, 0x80)
	$buf = List.append($buf, 0x80)
	$buf = List.append($buf, 0x20)
	$buf = List.append($buf, 0xC2)
	$buf = List.append($buf, 0xA0)

	# Field 1: 2-byte Latin/Cyrillic ("café" or "мир")
	if idx % 2 == 0 {
		# "café-" = 63 61 66 C3 A9 2D
		$buf = append_bytes($buf, [0x63, 0x61, 0x66, 0xC3, 0xA9, 0x2D])
	} else {
		# "мир-" = D0 BC D0 B8 D1 80 2D
		$buf = append_bytes($buf, [0xD0, 0xBC, 0xD0, 0xB8, 0xD1, 0x80, 0x2D])
	}

	# Delimiter "|"
	$buf = List.append($buf, 0x7C)

	# Field 2: 3-byte CJK + em-dash ("日本語—")
	if idx % 3 == 0 {
		# "日本" = E6 97 A5 E6 9C AC
		$buf = append_bytes($buf, [0xE6, 0x97, 0xA5, 0xE6, 0x9C, 0xAC])
	} else if idx % 3 == 1 {
		# "東京" = E6 9D B1 E4 BA AC
		$buf = append_bytes($buf, [0xE6, 0x9D, 0xB1, 0xE4, 0xBA, 0xAC])
	} else {
		# "語—" = E8 AA 9E E2 80 94
		$buf = append_bytes($buf, [0xE8, 0xAA, 0x9E, 0xE2, 0x80, 0x94])
	}

	# Delimiter "|"
	$buf = List.append($buf, 0x7C)

	# Field 3: 4-byte emoji (🚀 = F0 9F 9A 80 or 🌊 = F0 9F 8C 8A) + ASCII tag
	if idx % 4 == 0 {
		$buf = append_bytes($buf, [0xF0, 0x9F, 0x9A, 0x80])
	} else {
		$buf = append_bytes($buf, [0xF0, 0x9F, 0x8C, 0x8A])
	}
	# Optional lone invalid continuation byte (0xFF) to exercise Err + from_utf8_lossy
	if inject_bad {
		$buf = List.append($buf, 0xFF)
	}
	# ASCII suffix digits (3 bytes)
	d0 = (48 + (idx % 10)).to_u8_wrap()
	d1 = (48 + ((idx // 10) % 10)).to_u8_wrap()
	d2 = (48 + ((idx // 100) % 10)).to_u8_wrap()
	$buf = List.append($buf, d2)
	$buf = List.append($buf, d1)
	$buf = List.append($buf, d0)

	# Trailing Unicode whitespace: U+00A0 + U+3000 + '\t'
	$buf = append_bytes($buf, [0xC2, 0xA0, 0xE3, 0x80, 0x80, 0x09])
	$buf
}

fnv_bytes : U64, List(U8) -> U64
fnv_bytes = |h0, bytes| {
	var $h = h0
	n = List.len(bytes)
	var $i = 0.U64
	while $i < n {
		b = List.get(bytes, $i) ?? 0
		$h = $h.bitwise_xor(b.to_u64()).times_wrap(1099511628211)
		$i = $i + 1
	}
	$h
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	records = 54000.U64 + extra * 1500

	var $ok_count = 0.U64
	var $lossy_count = 0.U64
	var $total_bytes = 0.U64
	var $hash = 1469598103934665603.U64

	var $i = 0.U64
	while $i < records {
		inject_bad = ($i % 17) == 5
		raw = build_record_bytes($i, inject_bad)
		decoded = match Str.from_utf8(raw) {
			Ok(s) => {
				$ok_count = $ok_count + 1
				s
			}
			Err(_) => {
				$lossy_count = $lossy_count + 1
				Str.from_utf8_lossy(raw)
			}
		}
		trimmed = Str.trim(decoded)
		parts = Str.split_on(trimmed, "|")
		joined = Str.join_with(parts, "::")
		$total_bytes = $total_bytes + Str.count_utf8_bytes(joined)
		if ($i % 64) == 0 {
			$hash = fnv_bytes($hash, Str.to_utf8(joined))
		}
		$i = $i + 1
	}

	"utf8_normalize=${records.to_str()}:${$ok_count.to_str()}:${$lossy_count.to_str()}:${$total_bytes.to_str()}:${$hash.to_str()}"
}
