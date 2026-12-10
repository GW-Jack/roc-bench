import L2M1
import L2M2
import L2M3
import L1M4
L3M1 :: [].{
	Tag := [High(U64), Low(U64)]

	Metric := {
		score : U64,
		tag : Tag,
	}

	compute : U64 -> Metric
	compute = |x| {
		m0 = L2M1.compute(x.plus_wrap(2))
		s0 = L2M1.extract(m0)
		m1 = L2M2.compute(x.plus_wrap(15))
		s1 = L2M2.extract(m1)
		m2 = L2M3.compute(x.plus_wrap(28))
		s2 = L2M3.extract(m2)
		m3 = L1M4.compute(x.plus_wrap(41))
		s3 = L1M4.extract(m3)
		val = (s0.plus_wrap(s1).plus_wrap(s2).plus_wrap(s3)).times_wrap(25).plus_wrap(x)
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
