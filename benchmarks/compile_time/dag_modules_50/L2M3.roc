import L1M3
import L1M4
import L1M0
import L0M1
L2M3 :: [].{
	Tag := [High(U64), Low(U64)]

	Metric := {
		score : U64,
		tag : Tag,
	}

	compute : U64 -> Metric
	compute = |x| {
		m0 = L1M3.compute(x.plus_wrap(4))
		s0 = L1M3.extract(m0)
		m1 = L1M4.compute(x.plus_wrap(17))
		s1 = L1M4.extract(m1)
		m2 = L1M0.compute(x.plus_wrap(30))
		s2 = L1M0.extract(m2)
		m3 = L0M1.compute(x.plus_wrap(43))
		s3 = L0M1.extract(m3)
		val = (s0.plus_wrap(s1).plus_wrap(s2).plus_wrap(s3)).times_wrap(20).plus_wrap(x)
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
