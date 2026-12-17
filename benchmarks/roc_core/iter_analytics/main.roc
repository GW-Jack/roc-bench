app [run!] { pf: platform "../../platform/main.roc" }

## Lazy Iter analytics pipeline exercising List.iter, Iter.map, Iter.keep_if,
## Iter.with_index, Iter.drop_first, Iter.take_first, Iter.step_by, Iter.fold,
## and Dict.iter without allocating intermediate Lists between query stages.

Sample : { ts : U64, group : U64, value : I64, ok : Bool }

build_samples : U64, U64 -> List(Sample)
build_samples = |n, seed| {
	var $s = seed
	var $out = List.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		$s = $s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		group = ($s.shr_wrap(16)) % 64
		value = (($s.shr_wrap(24) % 4001).to_i64_wrap()) - 2000
		ok = (($s.shr_wrap(40)) % 5) != 0
		$out = List.append($out, { ts: $i, group, value, ok })
		$i = $i + 1
	}
	$out
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 600000.U64 + extra * 20000
	samples = build_samples(n, 0x27d4eb2f165667b1.U64.plus_wrap(extra * 997))

	# Query 1: Lazy fused pipeline over List.iter -> keep_if -> map -> with_index -> step_by -> take_first -> fold
	q1 = samples
		.iter()
		.keep_if(|s| s.ok and s.value > -1200)
		.map(|s| s.value * 3 + (s.group.to_i64_wrap()) * 5)
		.with_index()
		.drop_first(10)
		.step_by(2)
		.take_first(35000)
		.fold(0.I64, |acc, (idx, v)| acc.plus_wrap(v).plus_wrap((idx % 13).to_i64_wrap()))

	# Query 2: Group-by sum into Dict using List.iter().fold(...)
	grouped = samples
		.iter()
		.keep_if(|s| s.ok)
		.fold(Dict.with_capacity(128), |d, s| {
			prev = Dict.get(d, s.group) ?? 0.I64
			Dict.insert(d, s.group, prev + s.value)
		})

	# Query 3: Iterate Dict lazily via Dict.iter -> keep_if -> map -> fold
	q3 = grouped
		.iter()
		.keep_if(|(_, total)| total != 0)
		.map(|(g, total)| total.times_wrap((g + 1).to_i64_wrap()))
		.fold(0.I64, |acc, v| acc.plus_wrap(v))

	"iter_analytics=${n.to_str()}:${q1.to_str()}:${Dict.len(grouped).to_str()}:${q3.to_str()}"
}
