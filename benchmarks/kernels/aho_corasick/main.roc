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

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	text_len = 2500000.U64 + extra * 50000
	alpha = 8.U64
	max_states = 1024.U64

	# Build Trie of 96 deterministic patterns (length 5..9 over alphabet 0..7)
	var $go = List.repeat(0.U64, max_states * alpha)
	var $fail = List.repeat(0.U64, max_states)
	var $out = List.repeat(0.U64, max_states)
	var $num_states = 1.U64

	var $pstate = 0x1122334455667789.U64
	var $p = 0.U64
	while $p < 96 {
		$pstate = $pstate.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		plen = 5 + (($pstate.shr_wrap(24)) % 5)
		var $cur = 0.U64
		var $k = 0.U64
		while $k < plen {
			$pstate = $pstate.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			ch = ($pstate.shr_wrap(24)).bitwise_and(7)
			edge_idx = $cur * alpha + ch
			nxt = get_u64($go, edge_idx)
			if nxt == 0 {
				nid = $num_states
				$num_states = $num_states + 1
				$go = set_u64($go, edge_idx, nid)
				$cur = nid
			} else {
				$cur = nxt
			}
			$k = $k + 1
		}
		$out = set_u64($out, $cur, get_u64($out, $cur) + 1)
		$p = $p + 1
	}

	# BFS failure links + complete DFA transition table
	var $q = List.repeat(0.U64, max_states)
	var $qhead = 0.U64
	var $qtail = 0.U64
	var $c0 = 0.U64
	while $c0 < alpha {
		s = get_u64($go, $c0)
		if s != 0 {
			$fail = set_u64($fail, s, 0)
			$q = set_u64($q, $qtail, s)
			$qtail = $qtail + 1
		}
		$c0 = $c0 + 1
	}

	while $qhead < $qtail {
		u = get_u64($q, $qhead)
		$qhead = $qhead + 1
		fu = get_u64($fail, u)
		var $c = 0.U64
		while $c < alpha {
			v = get_u64($go, u * alpha + $c)
			if v != 0 {
				fv = get_u64($go, fu * alpha + $c)
				$fail = set_u64($fail, v, fv)
				$out = set_u64($out, v, get_u64($out, v) + get_u64($out, fv))
				$q = set_u64($q, $qtail, v)
				$qtail = $qtail + 1
			} else {
				$go = set_u64($go, u * alpha + $c, get_u64($go, fu * alpha + $c))
			}
			$c = $c + 1
		}
	}

	# Generate text corpus over alphabet 0..7
	var $text = List.with_capacity(text_len)
	var $tstate = 0xabcdef9876543211.U64.plus_wrap(extra * 4999)
	var $ti = 0.U64
	while $ti < text_len {
		$tstate = $tstate.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		$text = List.append($text, (($tstate.shr_wrap(24)).bitwise_and(7)).to_u8_wrap())
		$ti = $ti + 1
	}

	# Scan text with completed Aho-Corasick automaton
	var $st = 0.U64
	var $hits = 0.U64
	var $chk = 0.U64
	var $i = 0.U64
	while $i < text_len {
		ch = get_u8($text, $i).to_u64()
		$st = get_u64($go, $st * alpha + ch)
		o = get_u64($out, $st)
		if o != 0 {
			$hits = $hits + o
			$chk = $chk.times_wrap(131).plus_wrap($i.times_wrap(o))
		}
		$i = $i + 1
	}

	"aho_corasick=${text_len.to_str()}:${$num_states.to_str()}:${$hits.to_str()}:${$chk.to_str()}"
}
