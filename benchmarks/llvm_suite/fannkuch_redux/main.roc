app [run!] { pf: platform "../../platform/main.roc" }

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 0 }

set_u64 : List(U64), U64, U64 -> List(U64)
set_u64 = |xs, i, v| match List.set(xs, i, v) { Ok(n) => n, Err(_) => xs }

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 10.U64
	limit = 3628800.U64 - extra * 1000

	var $perm = List.with_capacity(n)
	var $perm1 = List.with_capacity(n)
	var $count = List.with_capacity(n)
	var $init_i = 0.U64
	while $init_i < n {
		$perm = List.append($perm, $init_i)
		$perm1 = List.append($perm1, $init_i)
		$count = List.append($count, $init_i + 1)
		$init_i = $init_i + 1
	}

	var $max_flips = 0.U64
	var $checksum = 0.I64
	var $perm_count = 0.U64
	var $r = n

	while $perm_count < limit {
		while $r != 1 {
			$count = set_u64($count, $r - 1, $r)
			$r = $r - 1
		}

		var $ci = 0.U64
		while $ci < n {
			$perm = set_u64($perm, $ci, get_u64($perm1, $ci))
			$ci = $ci + 1
		}

		var $flips = 0.U64
		var $k = get_u64($perm, 0)
		while $k != 0 {
			var $lo = 0.U64
			var $hi = $k
			while $lo < $hi {
				a = get_u64($perm, $lo)
				b = get_u64($perm, $hi)
				$perm = set_u64($perm, $lo, b)
				$perm = set_u64($perm, $hi, a)
				$lo = $lo + 1
				$hi = $hi - 1
			}
			$flips = $flips + 1
			$k = get_u64($perm, 0)
		}

		if $flips > $max_flips {
			$max_flips = $flips
		}
		flips_i = $flips.to_i64_wrap()
		if ($perm_count % 2) == 0 {
			$checksum = $checksum + flips_i
		} else {
			$checksum = $checksum - flips_i
		}
		$perm_count = $perm_count + 1

		# Generate next permutation
		var $done = False
		var $advanced = False
		while !$advanced {
			if $r == n {
				$done = True
				$advanced = True
			} else {
				perm0 = get_u64($perm1, 0)
				var $j = 0.U64
				while $j < $r {
					$perm1 = set_u64($perm1, $j, get_u64($perm1, $j + 1))
					$j = $j + 1
				}
				$perm1 = set_u64($perm1, $r, perm0)
				c = get_u64($count, $r) - 1
				$count = set_u64($count, $r, c)
				if c > 0 {
					$advanced = True
				} else {
					$r = $r + 1
				}
			}
		}
		if $done {
			break
		}
	}

	"fannkuch=${$checksum.to_str()}:${$max_flips.to_str()}"
}
