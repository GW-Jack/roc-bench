app [run!] { pf: platform "../../platform/main.roc" }

## HTTP header + UTF-16LE payload scanner.
## Exercises Str.caseless_ascii_equals, Str.drop_prefix_caseless_ascii,
## Str.contains, Str.split_last, and Str.from_utf16_le.

make_utf16le_payload : U64 -> List(U8)
make_utf16le_payload = |idx| {
	# Build a 24-code-unit UTF-16LE message mixing ASCII + Latin-1 (U+00E9 'é') + CJK (U+65E5 '日')
	var $out = List.with_capacity(52)
	# "msg-" in UTF-16LE
	$out = List.append($out, 0x6D)
	$out = List.append($out, 0x00)
	$out = List.append($out, 0x73)
	$out = List.append($out, 0x00)
	$out = List.append($out, 0x67)
	$out = List.append($out, 0x00)
	$out = List.append($out, 0x2D)
	$out = List.append($out, 0x00)
	# 16 rotating chars (ASCII letters + 'é' + '日')
	var $k = 0.U64
	while $k < 16 {
		sel = (idx + $k) % 5
		if sel == 0 {
			# U+00E9 ('é') -> E9 00
			$out = List.append($out, 0xE9)
			$out = List.append($out, 0x00)
		} else if sel == 1 {
			# U+65E5 ('日') -> E5 65
			$out = List.append($out, 0xE5)
			$out = List.append($out, 0x65)
		} else {
			ch = (97 + ((idx + $k * 3) % 26)).to_u8_wrap()
			$out = List.append($out, ch)
			$out = List.append($out, 0x00)
		}
		$k = $k + 1
	}
	$out
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	iters = 108000.U64 + extra * 3600

	headers = [
		"Content-Type: application/json; charset=utf-8",
		"CACHE-CONTROL: no-cache, max-age=0, must-revalidate",
		"x-forwarded-for: 10.0.0.1, 192.168.1.42, 172.16.0.9",
		"Authorization: Bearer tok_9876543210abcdef",
		"content-type: text/html; charset=utf-8",
		"Cache-Control: public, max-age=3600",
		"X-Request-Id: req/us-east/prod/00042",
		"Accept-Encoding: gzip, deflate, br",
	]
	n_hdrs = List.len(headers)

	var $ct_matches = 0.U64
	var $json_hits = 0.U64
	var $cc_stripped = 0.U64
	var $last_seg_bytes = 0.U64
	var $utf16_bytes = 0.U64
	var $hash = 1469598103934665603.U64

	var $i = 0.U64
	while $i < iters {
		h = List.get(headers, $i % n_hdrs) ?? ""
		match Str.split_first(h, ":") {
			Ok(parts) => {
				if Str.caseless_ascii_equals(parts.before, "content-type") {
					$ct_matches = $ct_matches + 1
					if Str.contains(parts.after, "json") {
						$json_hits = $json_hits + 1
					}
				}
			}
			Err(_) => {}
		}

		match Str.drop_prefix_caseless_ascii(h, "cache-control:") {
			Ok(rest) => {
				$cc_stripped = $cc_stripped + 1
				if Str.contains(rest, "max-age") {
					$json_hits = $json_hits + 1
				}
			}
			Err(_) => {}
		}

		match Str.split_last(h, "/") {
			Ok(sp) => {
				$last_seg_bytes = $last_seg_bytes + Str.count_utf8_bytes(sp.after)
			}
			Err(_) => {}
		}

		if ($i % 3) == 0 {
			u16_bytes = make_utf16le_payload($i)
			match Str.from_utf16_le(u16_bytes) {
				Ok(decoded) => {
					blen = Str.count_utf8_bytes(decoded)
					$utf16_bytes = $utf16_bytes + blen
					if ($i % 96) == 0 {
						bs = Str.to_utf8(decoded)
						var $j = 0.U64
						while $j < List.len(bs) {
							b = List.get(bs, $j) ?? 0
							$hash = $hash.bitwise_xor(b.to_u64()).times_wrap(1099511628211)
							$j = $j + 1
						}
					}
				}
				Err(_) => {}
			}
		}

		$i = $i + 1
	}

	"http_header_scan=${iters.to_str()}:${$ct_matches.to_str()}:${$json_hits.to_str()}:${$cc_stripped.to_str()}:${$last_seg_bytes.to_str()}:${$utf16_bytes.to_str()}:${$hash.to_str()}"
}
