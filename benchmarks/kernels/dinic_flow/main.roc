app [run!] { pf: platform "../../platform/main.roc" }

get_i64 : List(I64), U64 -> I64
get_i64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => -1
	}

set_i64 : List(I64), U64, I64 -> List(I64)
set_i64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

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

Net : {
	head : List(I64),
	to : List(U64),
	cap : List(I64),
	nxt : List(I64),
}

add_edge : Net, U64, U64, I64 -> Net
add_edge = |net, u, v, c| {
	e1 = List.len(net.to).to_i64_wrap()
	hu = get_i64(net.head, u)
	head1 = set_i64(net.head, u, e1)
	to1 = List.append(net.to, v)
	cap1 = List.append(net.cap, c)
	nxt1 = List.append(net.nxt, hu)

	e2 = List.len(to1).to_i64_wrap()
	hv = get_i64(head1, v)
	head2 = set_i64(head1, v, e2)
	to2 = List.append(to1, u)
	cap2 = List.append(cap1, 0)
	nxt2 = List.append(nxt1, hv)

	{ head: head2, to: to2, cap: cap2, nxt: nxt2 }
}

dfs_push : U64, U64, I64, List(U64), List(I64), List(I64), List(I64), List(I64) -> { pushed : I64, cap : List(I64), ptr : List(I64) }
dfs_push = |u, sink, flow, to, nxt, level, cap_in, ptr_in| {
	if u == sink or flow == 0 {
		{ pushed: flow, cap: cap_in, ptr: ptr_in }
	} else {
		var $cap = cap_in
		var $ptr = ptr_in
		var $e = get_i64($ptr, u)
		var $res = 0.I64
		while $e >= 0 {
			$ptr = set_i64($ptr, u, $e)
			eu = $e.to_u64_wrap()
			v = get_u64(to, eu)
			c = get_i64($cap, eu)
			if c > 0 and get_i64(level, v) == get_i64(level, u) + 1 {
				lim = if flow < c { flow } else { c }
				sub = dfs_push(v, sink, lim, to, nxt, level, $cap, $ptr)
				$cap = sub.cap
				$ptr = sub.ptr
				if sub.pushed > 0 {
					$cap = set_i64($cap, eu, c - sub.pushed)
					rev = eu.bitwise_xor(1)
					$cap = set_i64($cap, rev, get_i64($cap, rev) + sub.pushed)
					$res = sub.pushed
					break
				}
			}
			$e = get_i64(nxt, eu)
			$ptr = set_i64($ptr, u, $e)
		}
		{ pushed: $res, cap: $cap, ptr: $ptr }
	}
}

solve_dinic : U64, U64, U64, Net -> I64
solve_dinic = |v_cnt, src, sink, net| {
	var $cap = net.cap
	var $total = 0.I64
	var $q = List.repeat(0.U64, v_cnt)

	while True {
		# BFS to build level graph
		var $level = List.repeat(-1.I64, v_cnt)
		$level = set_i64($level, src, 0)
		$q = set_u64($q, 0, src)
		var $qh = 0.U64
		var $qt = 1.U64

		while $qh < $qt {
			u = get_u64($q, $qh)
			$qh = $qh + 1
			lu = get_i64($level, u)
			var $e = get_i64(net.head, u)
			while $e >= 0 {
				eu = $e.to_u64_wrap()
				if get_i64($cap, eu) > 0 {
					w = get_u64(net.to, eu)
					if get_i64($level, w) < 0 {
						$level = set_i64($level, w, lu + 1)
						$q = set_u64($q, $qt, w)
						$qt = $qt + 1
					}
				}
				$e = get_i64(net.nxt, eu)
			}
		}

		if get_i64($level, sink) < 0 {
			break
		}

		var $ptr = net.head
		while True {
			step = dfs_push(src, sink, 1000000000.I64, net.to, net.nxt, $level, $cap, $ptr)
			$cap = step.cap
			$ptr = step.ptr
			if step.pushed == 0 {
				break
			}
			$total = $total + step.pushed
		}
	}

	$total
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	reps = 20.U64 + extra
	layers = 14.U64
	width = 24.U64
	v_cnt = 2 + layers * width
	sink = v_cnt - 1

	var $state = 0xabcdef0123456789.U64.plus_wrap(extra * 7919)
	var $total_flow = 0.I64
	var $chk = 0.U64

	var $r = 0.U64
	while $r < reps {
		var $net = {
			head: List.repeat(-1.I64, v_cnt),
			to: List.with_capacity(v_cnt * 10),
			cap: List.with_capacity(v_cnt * 10),
			nxt: List.with_capacity(v_cnt * 10),
		}

		# Source -> layer 0
		var $j0 = 0.U64
		while $j0 < width {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			c = ((($state.shr_wrap(24)) % 80) + 20).to_i64_wrap()
			$net = add_edge($net, 0, 1 + $j0, c)
			$j0 = $j0 + 1
		}

		# Between layers + intra-layer cross edges
		var $l = 0.U64
		while $l < layers - 1 {
			var $i = 0.U64
			while $i < width {
				u = 1 + $l * width + $i
				var $k = 0.U64
				while $k < 3 {
					$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
					j = ($i + (($state.shr_wrap(24)) % 5)) % width
					c = ((($state.shr_wrap(16)) % 50) + 5).to_i64_wrap()
					$net = add_edge($net, u, 1 + ($l + 1) * width + j, c)
					$k = $k + 1
				}
				# Lateral edge
				$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
				c_lat = ((($state.shr_wrap(24)) % 30) + 1).to_i64_wrap()
				$net = add_edge($net, u, 1 + $l * width + (($i + 1) % width), c_lat)
				$i = $i + 1
			}
			$l = $l + 1
		}

		# Last layer -> sink
		var $jl = 0.U64
		while $jl < width {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			c = ((($state.shr_wrap(24)) % 80) + 20).to_i64_wrap()
			$net = add_edge($net, 1 + (layers - 1) * width + $jl, sink, c)
			$jl = $jl + 1
		}

		f = solve_dinic(v_cnt, 0, sink, $net)
		$total_flow = $total_flow + f
		$chk = $chk.times_wrap(131).plus_wrap(f.to_u64_wrap())
		$r = $r + 1
	}

	"dinic_flow=${reps.to_str()}:${$total_flow.to_str()}:${$chk.to_str()}"
}
