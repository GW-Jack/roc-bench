app [run!] { pf: platform "../../platform/main.roc" }

## Tag/permission set-algebra query engine.
## Exercises Set.from_list, Set.union, Set.intersection, Set.difference,
## Set.keep_if, Set.iter, and Dict.keys / Dict.values / Dict.to_list.

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

build_tag_set : U64, U64 -> (Set(U64), U64)
build_tag_set = |seed0, count| {
	var $s = seed0
	var $items = List.with_capacity(count)
	var $i = 0.U64
	while $i < count {
		$s = lcg_next($s)
		$items = List.append($items, ($s.shr_wrap(20)) % 512)
		$i = $i + 1
	}
	(Set.from_list($items), $s)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_groups = 64.U64
	n_queries = 900.U64 + extra * 30

	# Build a Dict(U64, Set(U64)) mapping group id -> tag set
	var $rng = 0x9e3779b97f4a7c15.U64.plus_wrap(extra * 1009)
	var $groups = Dict.with_capacity(n_groups * 2)
	var $g = 0.U64
	while $g < n_groups {
		(tset, nrng) = build_tag_set($rng, 96 + ($g % 32))
		$rng = nrng
		$groups = Dict.insert($groups, $g, tset)
		$g = $g + 1
	}

	# Exercise Dict.keys, Dict.values, Dict.to_list
	keys_sum = List.fold(Dict.keys($groups), 0.U64, |acc, k| acc + k)
	vals_len_sum = List.fold(Dict.values($groups), 0.U64, |acc, s| acc + Set.len(s))
	pairs_count = List.len(Dict.to_list($groups))

	var $union_sum = 0.U64
	var $inter_sum = 0.U64
	var $diff_sum = 0.U64
	var $elem_sum = 0.U64

	var $q = 0.U64
	while $q < n_queries {
		$rng = lcg_next($rng)
		ga = ($rng.shr_wrap(16)) % n_groups
		gb = ($rng.shr_wrap(24)) % n_groups
		gc = ($rng.shr_wrap(32)) % n_groups

		sa = Dict.get($groups, ga) ?? Set.empty()
		sb = Dict.get($groups, gb) ?? Set.empty()
		sc = Dict.get($groups, gc) ?? Set.empty()

		u = Set.union(sa, sb)
		inter = Set.intersection(u, sc)
		diff = Set.difference(sa, sc)
		even_inter = Set.keep_if(inter, |x| (x % 2) == 0)

		$union_sum = $union_sum + Set.len(u)
		$inter_sum = $inter_sum + Set.len(even_inter)
		$diff_sum = $diff_sum + Set.len(diff)
		$elem_sum = $elem_sum + even_inter.iter().fold(0.U64, |acc, x| acc + x)
		$q = $q + 1
	}

	"set_algebra=${n_queries.to_str()}:${keys_sum.to_str()}:${vals_len_sum.to_str()}:${pairs_count.to_str()}:${$union_sum.to_str()}:${$inter_sum.to_str()}:${$diff_sum.to_str()}:${$elem_sum.to_str()}"
}
