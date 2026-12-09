app [run!] { pf: platform "../../platform/main.roc" }

Regex := [
	Lit(U8),
	Class(U8, U8, U8),
	Any,
	Seq(Regex, Regex),
	Alt(Regex, Regex),
	Star(Regex),
	Plus(Regex),
]

State := [
	Match,
	Char(U8, U64),
	Set3(U8, U8, U8, U64),
	Wild(U64),
	Split(U64, U64),
]

get_state : List(State), U64 -> State
get_state = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => State.Match
	}

set_state : List(State), U64, State -> List(State)
set_state = |xs, i, v|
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

compile_re : Regex, List(State), U64 -> { states : List(State), start : U64 }
compile_re = |re, st_in, next_id|
	match re {
		Regex.Lit(c) => {
			id = List.len(st_in)
			{ states: List.append(st_in, State.Char(c, next_id)), start: id }
		}
		Regex.Class(a, b, c) => {
			id = List.len(st_in)
			{ states: List.append(st_in, State.Set3(a, b, c, next_id)), start: id }
		}
		Regex.Any => {
			id = List.len(st_in)
			{ states: List.append(st_in, State.Wild(next_id)), start: id }
		}
		Regex.Seq(a, b) => {
			rb = compile_re(b, st_in, next_id)
			compile_re(a, rb.states, rb.start)
		}
		Regex.Alt(a, b) => {
			ra = compile_re(a, st_in, next_id)
			rb = compile_re(b, ra.states, next_id)
			id = List.len(rb.states)
			{ states: List.append(rb.states, State.Split(ra.start, rb.start)), start: id }
		}
		Regex.Star(a) => {
			split_id = List.len(st_in)
			st1 = List.append(st_in, State.Split(next_id, next_id))
			ra = compile_re(a, st1, split_id)
			st2 = set_state(ra.states, split_id, State.Split(ra.start, next_id))
			{ states: st2, start: split_id }
		}
		Regex.Plus(a) => {
			split_id = List.len(st_in)
			st1 = List.append(st_in, State.Split(next_id, next_id))
			ra = compile_re(a, st1, split_id)
			st2 = set_state(ra.states, split_id, State.Split(ra.start, next_id))
			{ states: st2, start: ra.start }
		}
	}

build_nfa : Regex -> { states : List(State), start : U64 }
build_nfa = |re| {
	st0 = List.append(List.with_capacity(64), State.Match)
	compile_re(re, st0, 0)
}

eps_closure : List(State), U64 -> U64
eps_closure = |states, mask_in| {
	var $mask = mask_in
	var $changed = True
	while $changed {
		$changed = False
		var $pending = $mask
		while $pending != 0 {
			bit = $pending.bitwise_and(($pending - 1).bitwise_not())
			$pending = $pending.bitwise_xor(bit)
			idx = bit.count_trailing_zero_bits().to_u64()
			match get_state(states, idx) {
				State.Split(a, b) => {
					add = (1.U64.shl_wrap(a.to_u8_wrap())).bitwise_or(1.U64.shl_wrap(b.to_u8_wrap()))
					next_mask = $mask.bitwise_or(add)
					if next_mask != $mask {
						$mask = next_mask
						$changed = True
					}
				}
				_ => {}
			}
		}
	}
	$mask
}

nfa_search : List(State), U64, List(U8), U64, U64 -> Bool
nfa_search = |states, start_mask, buf, offset, len| {
	var $cur = start_mask
	var $i = 0.U64
	var $found = False
	while $i < len and !$found {
		ch = get_u8(buf, offset + $i)
		var $next = 0.U64
		var $pending = $cur
		while $pending != 0 {
			bit = $pending.bitwise_and(($pending - 1).bitwise_not())
			$pending = $pending.bitwise_xor(bit)
			idx = bit.count_trailing_zero_bits().to_u64()
			match get_state(states, idx) {
				State.Char(c, out) =>
					if ch == c {
						$next = $next.bitwise_or(1.U64.shl_wrap(out.to_u8_wrap()))
					}
				State.Set3(a, b, c, out) =>
					if ch == a or ch == b or ch == c {
						$next = $next.bitwise_or(1.U64.shl_wrap(out.to_u8_wrap()))
					}
				State.Wild(out) => {
					$next = $next.bitwise_or(1.U64.shl_wrap(out.to_u8_wrap()))
				}
				_ => {}
			}
		}
		$cur = eps_closure(states, $next).bitwise_or(start_mask)
		if $cur.bitwise_and(1) != 0 {
			$found = True
		}
		$i = $i + 1
	}
	$found
}

lit_seq : List(U8) -> Regex
lit_seq = |bytes| {
	n = List.len(bytes)
	var $acc = Regex.Lit(get_u8(bytes, n - 1))
	var $i = n - 1
	while $i > 0 {
		$i = $i - 1
		$acc = Regex.Seq(Regex.Lit(get_u8(bytes, $i)), $acc)
	}
	$acc
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	records = 50000.U64 + extra * 1000
	rec_len = 48.U64
	total_bytes = records * rec_len

	# Generate deterministic DNA corpus ('a', 'c', 'g', 't')
	var $buf = List.with_capacity(total_bytes)
	var $state = 0x243f6a8885a308d3.U64.plus_wrap(extra * 8191)
	var $bi = 0.U64
	while $bi < total_bytes {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		b = ($state.shr_wrap(30)).bitwise_and(3)
		ch = if b == 0 { 97.U8 } else if b == 1 { 99.U8 } else if b == 2 { 103.U8 } else { 116.U8 }
		$buf = List.append($buf, ch)
		$bi = $bi + 1
	}

	# Compile 4 DNA regex patterns into Thompson NFAs
	# p1: agggta|taccct
	p1 = build_nfa(Regex.Alt(lit_seq([97, 103, 103, 103, 116, 97]), lit_seq([116, 97, 99, 99, 99, 116])))
	# p2: [cgt]gggta|taccc[acg]
	p2 = build_nfa(Regex.Alt(
		Regex.Seq(Regex.Class(99, 103, 116), lit_seq([103, 103, 103, 116, 97])),
		Regex.Seq(lit_seq([116, 97, 99, 99, 99]), Regex.Class(97, 99, 103)),
	))
	# p3: a[ct]+g[ag]*tt
	p3 = build_nfa(Regex.Seq(
		Regex.Lit(97),
		Regex.Seq(
			Regex.Plus(Regex.Class(99, 116, 116)),
			Regex.Seq(
				Regex.Lit(103),
				Regex.Seq(
					Regex.Star(Regex.Class(97, 103, 103)),
					lit_seq([116, 116]),
				),
			),
		),
	))
	# p4: gg..tt(a|c)g
	p4 = build_nfa(Regex.Seq(
		lit_seq([103, 103]),
		Regex.Seq(
			Regex.Any,
			Regex.Seq(
				Regex.Any,
				Regex.Seq(
					lit_seq([116, 116]),
					Regex.Seq(Regex.Alt(Regex.Lit(97), Regex.Lit(99)), Regex.Lit(103)),
				),
			),
		),
	))

	s1 = eps_closure(p1.states, 1.U64.shl_wrap(p1.start.to_u8_wrap()))
	s2 = eps_closure(p2.states, 1.U64.shl_wrap(p2.start.to_u8_wrap()))
	s3 = eps_closure(p3.states, 1.U64.shl_wrap(p3.start.to_u8_wrap()))
	s4 = eps_closure(p4.states, 1.U64.shl_wrap(p4.start.to_u8_wrap()))

	var $matches = 0.U64
	var $chk = 0.U64
	var $r = 0.U64
	while $r < records {
		off = $r * rec_len
		var $bits = 0.U64
		if nfa_search(p1.states, s1, $buf, off, rec_len) {
			$matches = $matches + 1
			$bits = $bits.bitwise_or(1)
		}
		if nfa_search(p2.states, s2, $buf, off, rec_len) {
			$matches = $matches + 1
			$bits = $bits.bitwise_or(2)
		}
		if nfa_search(p3.states, s3, $buf, off, rec_len) {
			$matches = $matches + 1
			$bits = $bits.bitwise_or(4)
		}
		if nfa_search(p4.states, s4, $buf, off, rec_len) {
			$matches = $matches + 1
			$bits = $bits.bitwise_or(8)
		}
		$chk = $chk.times_wrap(131).plus_wrap($bits)
		$r = $r + 1
	}

	"regex_nfa=${records.to_str()}:${$matches.to_str()}:${$chk.to_str()}"
}
