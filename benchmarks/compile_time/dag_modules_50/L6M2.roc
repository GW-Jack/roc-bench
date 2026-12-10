import L5M2
import L5M3
import L5M4
import L4M0
L6M2 :: [].{
	Tag := [High(U64), Low(U64)]

	Metric := {
		score : U64,
		tag : Tag,
	}

	compute : U64 -> Metric
	compute = |x| {
		m0 = L5M2.compute(x.plus_wrap(3))
		s0 = L5M2.extract(m0)
		m1 = L5M3.compute(x.plus_wrap(16))
		s1 = L5M3.extract(m1)
		m2 = L5M4.compute(x.plus_wrap(29))
		s2 = L5M4.extract(m2)
		m3 = L4M0.compute(x.plus_wrap(42))
		s3 = L4M0.extract(m3)
		val = (s0.plus_wrap(s1).plus_wrap(s2).plus_wrap(s3)).times_wrap(47).plus_wrap(x)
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
