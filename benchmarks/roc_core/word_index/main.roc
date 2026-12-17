app [run!] { pf: platform "../../platform/main.roc" }

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

get_str : List(Str), U64 -> Str
get_str = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => ""
	}

# Mix of short SSO strings (<= 23 bytes) and long heap strings (> 23 bytes)
make_word : U64 -> Str
make_word = |id|
	if id % 2 == 0 {
		Str.concat("tok-", id.to_str())
	} else {
		Str.concat("distributed-benchmark-corpus-identifier-", id.to_str())
	}

intersect_sorted : List(U64), List(U64) -> { hits : U64, sum : U64 }
intersect_sorted = |a, b| {
	na = List.len(a)
	nb = List.len(b)
	var $i = 0.U64
	var $j = 0.U64
	var $hits = 0.U64
	var $sum = 0.U64
	while $i < na and $j < nb {
		va = get_u64(a, $i)
		vb = get_u64(b, $j)
		if va == vb {
			$hits = $hits + 1
			$sum = $sum.plus_wrap(va)
			$i = $i + 1
			$j = $j + 1
		} else if va < vb {
			$i = $i + 1
		} else {
			$j = $j + 1
		}
	}
	{ hits: $hits, sum: $sum }
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	docs = 12500.U64 + extra * 400
	vocab_sz = 600.U64
	tokens_per_doc = 36.U64

	# Prebuild vocabulary (300 small strings + 300 heap strings)
	var $vocab = List.with_capacity(vocab_sz)
	var $vi = 0.U64
	while $vi < vocab_sz {
		$vocab = List.append($vocab, make_word($vi))
		$vi = $vi + 1
	}

	# Build inverted index Dict(Str, List(U64))
	var $index = Dict.with_capacity(vocab_sz)
	var $uniq = 0.U64
	var $state = 0x76543210fedcba99.U64.plus_wrap(extra * 7919)
	var $doc = 0.U64
	while $doc < docs {
		var $t = 0.U64
		while $t < tokens_per_doc {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			wid = ($state.shr_wrap(24)) % vocab_sz
			w = get_str($vocab, wid)
			postings = match Dict.get($index, w) {
				Ok(lst) => {
					l = List.len(lst)
					if l > 0 and get_u64(lst, l - 1) == $doc {
						lst
					} else {
						List.append(lst, $doc)
					}
				}
				Err(_) => {
					$uniq = $uniq + 1
					List.append(List.with_capacity(8), $doc)
				}
			}
			$index = Dict.insert($index, w, postings)
			$t = $t + 1
		}
		$doc = $doc + 1
	}

	# Run 300 two-term posting-list intersection queries
	var $total_hits = 0.U64
	var $chk = 0.U64
	var $q = 0.U64
	while $q < 300 {
		w1 = get_str($vocab, ($q * 7 + 3) % vocab_sz)
		w2 = get_str($vocab, ($q * 13 + 11) % vocab_sz)
		p1 = match Dict.get($index, w1) { Ok(v) => v, Err(_) => [] }
		p2 = match Dict.get($index, w2) { Ok(v) => v, Err(_) => [] }
		res = intersect_sorted(p1, p2)
		$total_hits = $total_hits + res.hits
		$chk = $chk.times_wrap(131).plus_wrap(res.sum)
		$q = $q + 1
	}

	"word_index=${docs.to_str()}:${$uniq.to_str()}:${$total_hits.to_str()}:${$chk.to_str()}"
}
