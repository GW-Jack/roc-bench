app [run!] { pf: platform "../../platform/main.roc" }

## Idiomatic functional List ETL pipeline (no while loops in the core transforms).
## Exercises List.map (in-place reuse via listMapCanReuse), List.keep_if,
## List.concat, List.join, List.reverse, List.drop_at, List.swap, and List.fold.

Event : { id : U64, sensor : U64, reading : I64, flags : U64 }

gen_batch : U64, U64 -> List(Event)
gen_batch = |seed, n| {
	var $s = seed
	var $out = List.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		$s = $s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		sensor = ($s.shr_wrap(16)) % 32
		reading = (($s.shr_wrap(24) % 2001).to_i64_wrap()) - 1000
		flags = ($s.shr_wrap(40)) % 16
		$out = List.append($out, { id: $i, sensor, reading, flags })
		$i = $i + 1
	}
	$out
}

# Pure functional transform pipeline over two batches
run_pipeline : List(Event), List(Event), U64 -> (U64, I64)
run_pipeline = |batch_a, batch_b, round| {
	# 1. Calibrate in-place via List.map (unique ownership -> listMapCanReuse)
	cal_a = List.map(batch_a, |e| {
		id: e.id,
		sensor: e.sensor,
		reading: (e.reading * 3 + (e.sensor.to_i64_wrap()) * 7) // 2,
		flags: e.flags,
	})
	cal_b = List.map(batch_b, |e| {
		id: e.id + 10000,
		sensor: e.sensor,
		reading: (e.reading * 5 - (e.sensor.to_i64_wrap()) * 3) // 2,
		flags: e.flags,
	})

	# 2. Filter out invalid readings (flags == 0 or reading < -600)
	valid_a = List.keep_if(cal_a, |e| e.flags != 0 and e.reading >= -600)
	valid_b = List.keep_if(cal_b, |e| e.flags != 0 and e.reading >= -600)

	# 3. Reverse B, combine via List.join + List.concat, drop boundary elements, swap pair
	rev_b = List.rev(valid_b)
	joined = List.join([valid_a, rev_b])
	tail_tag = [{ id: round, sensor: 99, reading: (round.to_i64_wrap()) * 11, flags: 1 }]
	merged0 = List.concat(joined, tail_tag)
	merged1 = if List.len(merged0) > 10 {
		List.drop_at(merged0, 3)
	} else {
		merged0
	}
	len1 = List.len(merged1)
	merged2 = if len1 > 4 {
		List.swap(merged1, 1, len1 - 2) ?? merged1
	} else {
		merged1
	}

	# 4. Second List.map + List.fold aggregation
	scored = List.map(merged2, |e| e.reading * ((e.flags % 5 + 1).to_i64_wrap()) + (e.id % 17).to_i64_wrap())
	total = List.fold(scored, 0.I64, |acc, v| acc + v)
	(List.len(scored), total)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	rounds = 900.U64 + extra * 30
	batch_size = 2048.U64

	var $count_sum = 0.U64
	var $score_sum = 0.I64
	var $r = 0.U64
	while $r < rounds {
		seed_a = 0x1020304050607081.U64.plus_wrap($r.times_wrap(1000003)).plus_wrap(extra * 97)
		seed_b = 0x9080706050403021.U64.plus_wrap($r.times_wrap(2000003)).plus_wrap(extra * 193)
		ba = gen_batch(seed_a, batch_size)
		bb = gen_batch(seed_b, batch_size)
		(cnt, sc) = run_pipeline(ba, bb, $r)
		$count_sum = $count_sum + cnt
		$score_sum = $score_sum + sc
		$r = $r + 1
	}

	"etl_list_pipeline=${rounds.to_str()}:${$count_sum.to_str()}:${$score_sum.to_str()}"
}
