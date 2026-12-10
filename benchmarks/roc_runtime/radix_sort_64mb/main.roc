app [run!] { pf: platform "../../platform/main.roc" }

## Beyond-cache 8-bit LSD radix sort over 4,000,000 U64 keys (~64 MB live working set:
## 32 MB source + 32 MB destination ping-pong buffers).
## Stresses DRAM/SLC memory bandwidth, TLB misses, and large-buffer List.set / List.get.

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

radix_pass : List(U64), List(U64), U8 -> List(U64)
radix_pass = |src, dst_in, shift| {
	n = List.len(src)
	var $counts = List.repeat(0.U64, 256)
	var $i = 0.U64
	while $i < n {
		v = List.get(src, $i) ?? 0
		b = (v.shr_wrap(shift)).bitwise_and(255)
		c = List.get($counts, b) ?? 0
		$counts = List.set($counts, b, c + 1) ?? $counts
		$i = $i + 1
	}

	# Exclusive prefix sum over 256 buckets
	var $off = List.with_capacity(256)
	var $sum = 0.U64
	var $b = 0.U64
	while $b < 256 {
		$off = List.append($off, $sum)
		$sum = $sum + (List.get($counts, $b) ?? 0)
		$b = $b + 1
	}

	var $dst = dst_in
	var $j = 0.U64
	while $j < n {
		v = List.get(src, $j) ?? 0
		bucket = (v.shr_wrap(shift)).bitwise_and(255)
		pos = List.get($off, bucket) ?? 0
		$off = List.set($off, bucket, pos + 1) ?? $off
		$dst = List.set($dst, pos, v) ?? $dst
		$j = $j + 1
	}
	$dst
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 4000000.U64 + extra * 100000

	var $a = List.with_capacity(n)
	var $rng = 0xfeedfacecafebeef.U64.plus_wrap(extra * 10007)
	var $i = 0.U64
	while $i < n {
		$rng = lcg_next($rng)
		# 32-bit range spread across 4 passes (0, 8, 16, 24)
		$a = List.append($a, $rng.shr_wrap(32))
		$i = $i + 1
	}

	var $b = List.repeat(0.U64, n)
	# 4 passes of 8-bit LSD radix sort (ping-ponging 32 MB + 32 MB = 64 MB live)
	$b = radix_pass($a, $b, 0)
	$a = radix_pass($b, $a, 8)
	$b = radix_pass($a, $b, 16)
	$a = radix_pass($b, $a, 24)

	# Verify sorted order and compute sampled checksum
	var $sorted_ok = 1.U64
	var $prev = 0.U64
	var $chk = 0.U64
	var $k = 0.U64
	while $k < n {
		v = List.get($a, $k) ?? 0
		if $k > 0 and v < $prev {
			$sorted_ok = 0
		}
		$prev = v
		if ($k.bitwise_and(1023)) == 0 {
			$chk = $chk.times_wrap(131).plus_wrap(v)
		}
		$k = $k + 1
	}

	first = List.get($a, 0) ?? 0
	last = List.get($a, n - 1) ?? 0
	"radix_sort_64mb=${n.to_str()}:${$sorted_ok.to_str()}:${first.to_str()}:${last.to_str()}:${$chk.to_str()}"
}
