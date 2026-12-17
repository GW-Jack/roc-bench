app [run!] { pf: platform "../../platform/main.roc" }

## Irregular combinatorial optimization + spatial quadtree walk:
##   1. Kernighan-Lin min-cut graph bi-partitioning (inspired by llvm-test-suite Ptrdist/ks)
##   2. Recursive quadtree construction & perimeter walk (inspired by Olden/perimeter)

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i| List.get(xs, i) ?? 0

get_i64 : List(I64), U64 -> I64
get_i64 = |xs, i| List.get(xs, i) ?? 0

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i| List.get(xs, i) ?? 0

# --- Stage 1: Kernighan-Lin Graph Bi-Partitioning ---
run_kl : U64, U64 -> (U64, U64)
run_kl = |nv, extra| {
	# Build symmetric adjacency matrix (nv x nv U8) with sparse irregular + community edges
	var $adj = List.repeat(0.U8, nv * nv)
	var $rng = 0x736f6d6570736575.U64.plus_wrap(extra * 4093)
	var $u = 0.U64
	while $u < nv {
		# 6 random edges per vertex (biased within 4 communities so KL finds real cut improvements)
		var $e = 0.U64
		while $e < 6 {
			$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			same_comm = (($rng.shr_wrap(16)) % 10) < 7
			comm_base = ($u // 64) * 64
			v = if same_comm {
				comm_base + (($rng.shr_wrap(24)) % 64)
			} else {
				($rng.shr_wrap(24)) % nv
			}
			if v != $u {
				$adj = List.set($adj, $u * nv + v, 1) ?? $adj
				$adj = List.set($adj, v * nv + $u, 1) ?? $adj
			}
			$e = $e + 1
		}
		$u = $u + 1
	}

	# Build CSR adjacency lists for fast irregular neighbor walks
	var $row_ptr = List.with_capacity(nv + 1)
	var $col_idx = List.with_capacity(nv * 14)
	$row_ptr = List.append($row_ptr, 0)
	var $r = 0.U64
	while $r < nv {
		var $c = 0.U64
		while $c < nv {
			if get_u8($adj, $r * nv + $c) != 0 {
				$col_idx = List.append($col_idx, $c)
			}
			$c = $c + 1
		}
		$row_ptr = List.append($row_ptr, List.len($col_idx))
		$r = $r + 1
	}

	# Initial balanced interleaved partition: side[v] = v % 2 (high initial cut)
	var $side = List.with_capacity(nv)
	var $iv = 0.U64
	while $iv < nv {
		$side = List.append($side, ($iv % 2).to_u8_wrap())
		$iv = $iv + 1
	}

	half = nv // 2
	passes = 30.U64 + (extra % 4) * 2
	var $total_swaps = 0.U64

	var $pass = 0.U64
	while $pass < passes {
		# Compute initial D-values: D[v] = external_edges(v) - internal_edges(v)
		var $dval = List.repeat(0.I64, nv)
		var $v = 0.U64
		while $v < nv {
			sv = get_u8($side, $v)
			s_beg = get_u64($row_ptr, $v)
			s_end = get_u64($row_ptr, $v + 1)
			var $ext = 0.I64
			var $inl = 0.I64
			var $ei = s_beg
			while $ei < s_end {
				nb = get_u64($col_idx, $ei)
				if get_u8($side, nb) == sv {
					$inl = $inl + 1
				} else {
					$ext = $ext + 1
				}
				$ei = $ei + 1
			}
			$dval = List.set($dval, $v, $ext - $inl) ?? $dval
			$v = $v + 1
		}

		var $locked = List.repeat(0.U8, nv)
		var $swap_a = List.with_capacity(half)
		var $swap_b = List.with_capacity(half)
		var $gains = List.with_capacity(half)

		var $step = 0.U64
		while $step < half {
			# Pick unlocked vertex with max D in side 0 and side 1, then refine pair accounting for edge(a,b)
			var $best_a = 0.U64
			var $best_b = 0.U64
			var $best_gain = -1000000.I64
			var $a = 0.U64
			while $a < nv {
				if get_u8($side, $a) == 0 and get_u8($locked, $a) == 0 {
					da = get_i64($dval, $a)
					arow = $a * nv
					var $b = 0.U64
					while $b < nv {
						if get_u8($side, $b) == 1 and get_u8($locked, $b) == 0 {
							edge_ab = (get_u8($adj, arow + $b)).to_i64()
							g = da + get_i64($dval, $b) - 2 * edge_ab
							if g > $best_gain {
								$best_gain = g
								$best_a = $a
								$best_b = $b
							}
						}
						$b = $b + 1
					}
				}
				$a = $a + 1
			}

			$locked = List.set($locked, $best_a, 1) ?? $locked
			$locked = List.set($locked, $best_b, 1) ?? $locked
			$swap_a = List.append($swap_a, $best_a)
			$swap_b = List.append($swap_b, $best_b)
			$gains = List.append($gains, $best_gain)

			# Update D-values of unlocked neighbors of best_a and best_b
			abeg = get_u64($row_ptr, $best_a)
			aend = get_u64($row_ptr, $best_a + 1)
			var $ai = abeg
			while $ai < aend {
				nb = get_u64($col_idx, $ai)
				if get_u8($locked, nb) == 0 {
					delta = if get_u8($side, nb) == 0 { 2.I64 } else { -2.I64 }
					$dval = List.set($dval, nb, get_i64($dval, nb) + delta) ?? $dval
				}
				$ai = $ai + 1
			}
			bbeg = get_u64($row_ptr, $best_b)
			bend = get_u64($row_ptr, $best_b + 1)
			var $bi = bbeg
			while $bi < bend {
				nb = get_u64($col_idx, $bi)
				if get_u8($locked, nb) == 0 {
					delta = if get_u8($side, nb) == 1 { 2.I64 } else { -2.I64 }
					$dval = List.set($dval, nb, get_i64($dval, nb) + delta) ?? $dval
				}
				$bi = $bi + 1
			}
			$step = $step + 1
		}

		# Find best prefix sum of gains
		var $pref = 0.I64
		var $max_pref = 0.I64
		var $best_k = 0.U64
		var $k = 0.U64
		while $k < half {
			$pref = $pref + get_i64($gains, $k)
			if $pref > $max_pref {
				$max_pref = $pref
				$best_k = $k + 1
			}
			$k = $k + 1
		}

		var $apply = 0.U64
		while $apply < $best_k {
			sa = get_u64($swap_a, $apply)
			sb = get_u64($swap_b, $apply)
			$side = List.set($side, sa, 1) ?? $side
			$side = List.set($side, sb, 0) ?? $side
			$apply = $apply + 1
		}
		$total_swaps = $total_swaps + $best_k
		$pass = $pass + 1
	}

	# Final cut size
	var $cut = 0.U64
	var $cv = 0.U64
	while $cv < nv {
		sv = get_u8($side, $cv)
		sb = get_u64($row_ptr, $cv)
		se = get_u64($row_ptr, $cv + 1)
		var $ei = sb
		while $ei < se {
			nb = get_u64($col_idx, $ei)
			if nb > $cv and get_u8($side, nb) != sv {
				$cut = $cut + 1
			}
			$ei = $ei + 1
		}
		$cv = $cv + 1
	}
	($cut, $total_swaps)
}

# --- Stage 2: Spatial Quadtree Perimeter Walk (Olden/perimeter) ---
QTree := [
	Black,
	White,
	Grey(QTree, QTree, QTree, QTree),
]

build_qtree : U64, U64, U64, U64 -> QTree
build_qtree = |level, x, y, seed| {
	if level == 0 {
		h = (x.times_wrap(73856093)).bitwise_xor(y.times_wrap(19349663)).bitwise_xor(seed)
		if (h % 3) == 0 { QTree.Black } else { QTree.White }
	} else {
		# Deterministically make some subtrees uniform to create an irregular spatial tree
		h = ((x + level).times_wrap(2654435761)).bitwise_xor(y.times_wrap(2246822519)).bitwise_xor(seed)
		if level <= 3 and (h % 7) == 0 {
			QTree.Black
		} else if level <= 3 and (h % 7) == 1 {
			QTree.White
		} else {
			half = (1.U64).shl_wrap((level - 1).to_u8_wrap())
			QTree.Grey(
				build_qtree(level - 1, x, y, seed),
				build_qtree(level - 1, x + half, y, seed),
				build_qtree(level - 1, x, y + half, seed),
				build_qtree(level - 1, x + half, y + half, seed),
			)
		}
	}
}

# Compute (black_area, boundary_score) via recursive spatial tree walk
walk_qtree : QTree, U64 -> (U64, U64)
walk_qtree = |qt, size| {
	match qt {
		Black => (size * size, size * 4)
		White => (0, 0)
		Grey(nw, ne, sw, se) => {
			half = size // 2
			(a0, p0) = walk_qtree(nw, half)
			(a1, p1) = walk_qtree(ne, half)
			(a2, p2) = walk_qtree(sw, half)
			(a3, p3) = walk_qtree(se, half)
			(a0 + a1 + a2 + a3, p0 + p1 + p2 + p3)
		}
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	(cut, swaps) = run_kl(192, extra)

	var $area_sum = 0.U64
	var $perim_sum = 0.U64
	qt_trees = 90.U64 + extra * 4
	var $t = 0.U64
	while $t < qt_trees {
		qt = build_qtree(6, 0, 0, 0x12345678.U64.plus_wrap($t.times_wrap(1000003)).plus_wrap(extra * 31))
		(ar, pr) = walk_qtree(qt, 64)
		$area_sum = $area_sum + ar
		$perim_sum = $perim_sum + pr
		$t = $t + 1
	}

	"kl_graph_part=${cut.to_str()}:${swaps.to_str()}:${$area_sum.to_str()}:${$perim_sum.to_str()}"
}
