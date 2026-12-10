import L0M1
import L0M2
import L0M3
L1M1 :: [].{
	Tag := [High(U64), Low(U64)]

	Metric := {
		score : U64,
		tag : Tag,
	}

	compute : U64 -> Metric
	compute = |x| {
		m0 = L0M1.compute(x.plus_wrap(2))
		s0 = L0M1.extract(m0)
		m1 = L0M2.compute(x.plus_wrap(15))
		s1 = L0M2.extract(m1)
		m2 = L0M3.compute(x.plus_wrap(28))
		s2 = L0M3.extract(m2)
		val = (s0.plus_wrap(s1).plus_wrap(s2)).times_wrap(11).plus_wrap(x)
		Metric.({ score: val, tag: if val % 3 == 0 { Tag.High(val) } else { Tag.Low(val % 101) } })
	}

	extract : Metric -> U64
	extract = |Metric.(m)| match m.tag {
		High(v) => m.score.plus_wrap(v)
		Low(v) => m.score.bitwise_xor(v.times_wrap(31))
	}

	combine_list : List(U64) -> U64
	combine_list = |xs| {
		var $acc = 0.U64
		var $i = 0.U64
		n = List.len(xs)
		while $i < n {
			v = List.get(xs, $i) ?? 0
			$acc = $acc.plus_wrap(extract(compute(v)))
			$i = $i + 1
		}
		$acc
	}
}
