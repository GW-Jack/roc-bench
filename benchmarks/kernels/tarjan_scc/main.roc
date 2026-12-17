app [run!] { pf: platform "../../platform/main.roc" }

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_u64 : List(U64), U64, U64 -> List(U64)
set_u64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_u8 : List(U8), U64, U8 -> List(U8)
set_u8 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	v = 320000.U64 + extra * 4000
	deg = 4.U64

	# Build deterministic directed graph: 4 out-edges per vertex (CSR flat array)
	var $edges = List.with_capacity(v * deg)
	var $state = 0x3141592653589791.U64.plus_wrap(extra * 7919)
	var $u = 0.U64
	while $u < v {
		var $d = 0.U64
		while $d < deg {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			r = ($state.shr_wrap(24)) % 100
			dst = if r < 70 {
				# Local neighborhood edge to form rich SCC structure
				off = (($state.shr_wrap(16)) % 33)
				($u + v + off - 16) % v
			} else {
				($state.shr_wrap(16)) % v
			}
			$edges = List.append($edges, dst)
			$d = $d + 1
		}
		$u = $u + 1
	}

	# Iterative Tarjan's SCC
	var $disc = List.repeat(0.U64, v)
	var $low = List.repeat(0.U64, v)
	var $on_stk = List.repeat(0.U8, v)
	var $tar_stk = List.repeat(0.U64, v)
	var $tar_top = 0.U64

	var $dfs_u = List.repeat(0.U64, v + 1)
	var $dfs_ei = List.repeat(0.U64, v + 1)
	var $dfs_top = 0.U64

	var $timer = 0.U64
	var $num_sccs = 0.U64
	var $max_scc = 0.U64
	var $sum_sq = 0.U64

	var $start = 0.U64
	while $start < v {
		if get_u64($disc, $start) == 0 {
			$timer = $timer + 1
			$disc = set_u64($disc, $start, $timer)
			$low = set_u64($low, $start, $timer)
			$tar_stk = set_u64($tar_stk, $tar_top, $start)
			$tar_top = $tar_top + 1
			$on_stk = set_u8($on_stk, $start, 1)

			$dfs_u = set_u64($dfs_u, 0, $start)
			$dfs_ei = set_u64($dfs_ei, 0, 0)
			$dfs_top = 1

			while $dfs_top > 0 {
				cur = get_u64($dfs_u, $dfs_top - 1)
				ei = get_u64($dfs_ei, $dfs_top - 1)
				if ei < deg {
					$dfs_ei = set_u64($dfs_ei, $dfs_top - 1, ei + 1)
					nxt = get_u64($edges, cur * deg + ei)
					dn = get_u64($disc, nxt)
					if dn == 0 {
						$timer = $timer + 1
						$disc = set_u64($disc, nxt, $timer)
						$low = set_u64($low, nxt, $timer)
						$tar_stk = set_u64($tar_stk, $tar_top, nxt)
						$tar_top = $tar_top + 1
						$on_stk = set_u8($on_stk, nxt, 1)

						$dfs_u = set_u64($dfs_u, $dfs_top, nxt)
						$dfs_ei = set_u64($dfs_ei, $dfs_top, 0)
						$dfs_top = $dfs_top + 1
					} else if get_u8($on_stk, nxt) != 0 {
						lc = get_u64($low, cur)
						if dn < lc {
							$low = set_u64($low, cur, dn)
						}
					}
				} else {
					$dfs_top = $dfs_top - 1
					lc = get_u64($low, cur)
					if $dfs_top > 0 {
						par = get_u64($dfs_u, $dfs_top - 1)
						lp = get_u64($low, par)
						if lc < lp {
							$low = set_u64($low, par, lc)
						}
					}
					if lc == get_u64($disc, cur) {
						var $sz = 0.U64
						while True {
							$tar_top = $tar_top - 1
							w = get_u64($tar_stk, $tar_top)
							$on_stk = set_u8($on_stk, w, 0)
							$sz = $sz + 1
							if w == cur {
								break
							}
						}
						$num_sccs = $num_sccs + 1
						if $sz > $max_scc {
							$max_scc = $sz
						}
						$sum_sq = $sum_sq.plus_wrap($sz.times_wrap($sz))
					}
				}
			}
		}
		$start = $start + 1
	}

	"tarjan_scc=${v.to_str()}:${$num_sccs.to_str()}:${$max_scc.to_str()}:${$sum_sq.to_str()}"
}
