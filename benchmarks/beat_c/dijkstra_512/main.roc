app [run!] { pf: platform "../../platform/main.roc" }
HeapEntry : { dist : U64, node : U64 }
get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 0 }
set_u64 : List(U64), U64, U64 -> List(U64)
set_u64 = |xs, i, v| match List.set(xs, i, v) { Ok(n) => n, Err(_) => xs }
get_entry : List(HeapEntry), U64 -> HeapEntry
get_entry = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => { dist: 0, node: 0 } }
set_entry : List(HeapEntry), U64, HeapEntry -> List(HeapEntry)
set_entry = |xs, i, v| match List.set(xs, i, v) { Ok(n) => n, Err(_) => xs }
dijkstra : U64, U64, List(U64), List(U64), U64 -> U64
dijkstra = |n, deg, adj_to, adj_w, src| {
	inf = 1000000000000.U64
	var $dist = List.repeat(inf, n)
	$dist = set_u64($dist, src, 0)
	var $heap = List.repeat({ dist: 0.U64, node: 0.U64 }, n * deg + 4)
	$heap = set_entry($heap, 0, { dist: 0, node: src })
	var $hsize = 1.U64
	while $hsize > 0 {
		top = get_entry($heap, 0)
		$hsize = $hsize - 1
		if $hsize > 0 {
			last = get_entry($heap, $hsize)
			$heap = set_entry($heap, 0, last)
			var $pos = 0.U64
			while True {
				l = $pos * 2 + 1
				if l >= $hsize { break }
				r = l + 1
				smallest = if r < $hsize and get_entry($heap, r).dist < get_entry($heap, l).dist { r } else { l }
				cur = get_entry($heap, $pos)
				child = get_entry($heap, smallest)
				if child.dist < cur.dist {
					$heap = set_entry($heap, $pos, child)
					$heap = set_entry($heap, smallest, cur)
					$pos = smallest
				} else {
					break
				}
			}
		}
		u = top.node
		du = top.dist
		if du <= get_u64($dist, u) {
			base = u * deg
			var $e = 0.U64
			while $e < deg {
				v = get_u64(adj_to, base + $e)
				nd = du + get_u64(adj_w, base + $e)
				if nd < get_u64($dist, v) {
					$dist = set_u64($dist, v, nd)
					var $p = $hsize
					$heap = set_entry($heap, $p, { dist: nd, node: v })
					$hsize = $hsize + 1
					while $p > 0 {
						par = ($p - 1) // 2
						pe = get_entry($heap, par)
						ce = get_entry($heap, $p)
						if ce.dist < pe.dist {
							$heap = set_entry($heap, par, ce)
							$heap = set_entry($heap, $p, pe)
							$p = par
						} else {
							break
						}
					}
				}
				$e = $e + 1
			}
		}
	}
	var $sum = 0.U64
	var $i = 0.U64
	while $i < n {
		d = get_u64($dist, $i)
		if d < inf { $sum = $sum + d }
		$i = $i + 1
	}
	$sum
}
run! : Str => Str
run! = |input| {
	n = 512.U64
	deg = 8.U64
	var $adj_to = List.with_capacity(n * deg)
	var $adj_w = List.with_capacity(n * deg)
	var $state = 987654321.U64 + Str.count_utf8_bytes(input)
	var $i = 0.U64
	while $i < n * deg {
		$state = ($state * 1103515245 + 12345) % 2147483648
		to = $state % n
		$state = ($state * 1103515245 + 12345) % 2147483648
		w = ($state % 100) + 1
		$adj_to = List.append($adj_to, to)
		$adj_w = List.append($adj_w, w)
		$i = $i + 1
	}
	var $total = 0.U64
	var $s = 0.U64
	while $s < 3000 {
		$total = $total + dijkstra(n, deg, $adj_to, $adj_w, ($s * 13) % n)
		$s = $s + 1
	}
	"dijkstra=${$total.to_str()}"
}
