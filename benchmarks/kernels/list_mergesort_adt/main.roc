app [run!] { pf: platform "../../platform/main.roc" }

IntList := [Nil, Cons(I64, IntList)]

map_list : IntList -> IntList
map_list = |xs|
	match xs {
		IntList.Nil => IntList.Nil
		IntList.Cons(h, t) => IntList.Cons(h.times_wrap(3).plus_wrap(1), map_list(t))
	}

filter_list : IntList -> IntList
filter_list = |xs|
	match xs {
		IntList.Nil => IntList.Nil
		IntList.Cons(h, t) =>
			if h % 5 != 0 {
				IntList.Cons(h, filter_list(t))
			} else {
				filter_list(t)
			}
	}

split_list : IntList -> { a : IntList, b : IntList }
split_list = |xs| {
	var $cur = xs
	var $a = IntList.Nil
	var $b = IntList.Nil
	var $to_a = True
	while True {
		match $cur {
			IntList.Nil => { break }
			IntList.Cons(h, t) => {
				if $to_a {
					$a = IntList.Cons(h, $a)
				} else {
					$b = IntList.Cons(h, $b)
				}
				$to_a = !$to_a
				$cur = t
			}
		}
	}
	{ a: $a, b: $b }
}

merge_sorted : IntList, IntList -> IntList
merge_sorted = |xs, ys|
	match xs {
		IntList.Nil => ys
		IntList.Cons(x, xt) =>
			match ys {
				IntList.Nil => xs
				IntList.Cons(y, yt) =>
					if x <= y {
						IntList.Cons(x, merge_sorted(xt, ys))
					} else {
						IntList.Cons(y, merge_sorted(xs, yt))
					}
			}
	}

mergesort : IntList -> IntList
mergesort = |xs|
	match xs {
		IntList.Nil => IntList.Nil
		IntList.Cons(_, IntList.Nil) => xs
		_ => {
			s = split_list(xs)
			merge_sorted(mergesort(s.a), mergesort(s.b))
		}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	rounds = 30.U64 + extra
	chunk = 4096.U64

	var $state = 0x1020304050607081.U64.plus_wrap(extra * 6151)
	var $total_kept = 0.U64
	var $sorted_rounds = 0.U64
	var $chk = 0.U64

	var $r = 0.U64
	while $r < rounds {
		var $lst = IntList.Nil
		var $i = 0.U64
		while $i < chunk {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			v = ((($state.shr_wrap(20)) % 100000).to_i64_wrap()) - 50000
			$lst = IntList.Cons(v, $lst)
			$i = $i + 1
		}

		mapped = map_list($lst)
		filtered = filter_list(mapped)
		sorted = mergesort(filtered)

		# Verify non-decreasing order and fold checksum
		var $cur = sorted
		var $prev = -999999999.I64
		var $ok = True
		while True {
			match $cur {
				IntList.Nil => { break }
				IntList.Cons(h, t) => {
					if h < $prev {
						$ok = False
					}
					$prev = h
					$total_kept = $total_kept + 1
					$chk = $chk.times_wrap(131).plus_wrap(h.to_u64_wrap())
					$cur = t
				}
			}
		}
		if $ok {
			$sorted_rounds = $sorted_rounds + 1
		}
		$r = $r + 1
	}

	"list_mergesort_adt=${rounds.to_str()}:${$total_kept.to_str()}:${$sorted_rounds.to_str()}:${$chk.to_str()}"
}
