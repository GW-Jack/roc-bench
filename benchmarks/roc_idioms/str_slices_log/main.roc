app [run!] { pf: platform "../../platform/main.roc" }

parse_u64_ascii : Str -> U64
parse_u64_ascii = |s| {
	bytes = Str.to_utf8(s)
	n = List.len(bytes)
	var $acc = 0.U64
	var $i = 0.U64
	while $i < n {
		b = match List.get(bytes, $i) { Ok(v) => v, Err(_) => 48 }
		if b >= 48 and b <= 57 {
			$acc = $acc * 10 + (b.to_u64() - 48)
		}
		$i = $i + 1
	}
	$acc
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	lines = 40000.U64 + extra * 1000

	# Build a multi-megabyte HTTP access log string
	var $log = Str.with_capacity(lines * 56)
	var $state = 0x2233445566778899.U64.plus_wrap(extra * 7919)
	var $i = 0.U64
	while $i < lines {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		m = ($state.shr_wrap(24)) % 3
		p = ($state.shr_wrap(16)) % 4
		st = ($state.shr_wrap(8)) % 4
		sz = (($state.shr_wrap(32)) % 4096) + 64

		method = if m == 0 { "GET " } else if m == 1 { "POST " } else { "PUT " }
		path = if p == 0 {
			"/Api//V1/Users/Profile/Settings "
		} else if p == 1 {
			"/API//V2/Orders/Checkout/Confirm "
		} else if p == 2 {
			"/Api/V1/Search//Items/Catalog "
		} else {
			"/Health/Check "
		}
		code = if st == 0 { "200 " } else if st == 1 { "201 " } else if st == 2 { "404 " } else { "500 " }

		$log = Str.concat($log, " ")
		$log = Str.concat($log, method)
		$log = Str.concat($log, path)
		$log = Str.concat($log, code)
		$log = Str.concat($log, sz.to_str())
		$log = Str.concat($log, " \n")
		$i = $i + 1
	}

	# Zero-copy seamless Str slicing via Str.split_first + Str transforms
	var $rest = $log
	var $parsed = 0.U64
	var $ok_2xx = 0.U64
	var $api_hits = 0.U64
	var $total_bytes = 0.U64
	var $chk = 0.U64

	while !Str.is_empty($rest) {
		split_line = match Str.split_first($rest, "\n") {
			Ok(parts) => parts
			Err(_) => { before: $rest, after: "" }
		}
		$rest = split_line.after
		line = Str.trim(split_line.before)
		if !Str.is_empty(line) {
			match Str.split_first(line, " ") {
				Ok(p1) => {
					method = p1.before
					match Str.split_first(p1.after, " ") {
						Ok(p2) => {
							raw_path = p2.before
							match Str.split_first(p2.after, " ") {
								Ok(p3) => {
									code = parse_u64_ascii(p3.before)
									sz = parse_u64_ascii(p3.after)
									norm = Str.replace_each(Str.with_ascii_lowercased(raw_path), "//", "/")
									if Str.starts_with(norm, "/api/") {
										$api_hits = $api_hits + 1
									}
									if code >= 200 and code < 300 {
										$ok_2xx = $ok_2xx + 1
									}
									m_wt = if Str.starts_with(method, "GET") { 1.U64 } else if Str.starts_with(method, "POST") { 2.U64 } else { 3.U64 }
									$total_bytes = $total_bytes + sz
									$chk = $chk.times_wrap(131).plus_wrap(Str.count_utf8_bytes(norm) * m_wt + code)
									$parsed = $parsed + 1
								}
								Err(_) => {}
							}
						}
						Err(_) => {}
					}
				}
				Err(_) => {}
			}
		}
	}

	"str_slices_log=${$parsed.to_str()}:${$ok_2xx.to_str()}:${$api_hits.to_str()}:${$total_bytes.to_str()}:${$chk.to_str()}"
}
