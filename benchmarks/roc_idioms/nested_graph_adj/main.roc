app [run!] { pf: platform "../../platform/main.roc" }

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

get_adj : List(List(U64)), U64 -> List(U64)
get_adj = |g, i|
	match List.get(g, i) {
		Ok(v) => v
		Err(_) => []
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	v = 30000.U64 + extra * 1000

	# Build genuine nested List(List(U64)) adjacency lists (elements_refcounted = true)
	var $graph = List.with_capacity(v)
	var $state = 0x5566778899aabbcd.U64.plus_wrap(extra * 7919)
	var $u = 0.U64
	while $u < v {
		deg = 4 + (($u * 7 + 3) % 9)
		var $nbrs = List.with_capacity(deg)
		var $d = 0.U64
		while $d < deg {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			dst = ($state.shr_wrap(20)) % v
			$nbrs = List.append($nbrs, dst)
			$d = $d + 1
		}
		$graph = List.append($graph, $nbrs)
		$u = $u + 1
	}

	# Filter each adjacency list using List.keep_if -> new nested List(List(U64))
	var $filtered = List.with_capacity(v)
	var $kept_edges = 0.U64
	var $fu = 0.U64
	while $fu < v {
		u_cur = $fu
		kept = List.keep_if(get_adj($graph, u_cur), |w| ((u_cur + w) % 3) != 0)
		$kept_edges = $kept_edges + List.len(kept)
		$filtered = List.append($filtered, kept)
		$fu = $fu + 1
	}

	# 8 rounds of integer neighbor score propagation over List(List(U64))
	var $scores = List.with_capacity(v)
	var $si = 0.U64
	while $si < v {
		$scores = List.append($scores, ($si % 97) + 1)
		$si = $si + 1
	}

	var $round = 0.U64
	while $round < 8 {
		var $next = List.with_capacity(v)
		var $ru = 0.U64
		while $ru < v {
			nbrs = get_adj($filtered, $ru)
			deg = List.len(nbrs)
			var $acc = get_u64($scores, $ru)
			var $k = 0.U64
			while $k < deg {
				$acc = $acc + get_u64($scores, get_u64(nbrs, $k))
				$k = $k + 1
			}
			$next = List.append($next, ($acc // (deg + 1)) + (($ru + $round) % 5))
			$ru = $ru + 1
		}
		$scores = $next
		$round = $round + 1
	}

	var $sum = 0.U64
	var $chk = 0.U64
	var $i = 0.U64
	while $i < v {
		sc = get_u64($scores, $i)
		$sum = $sum + sc
		$chk = $chk.times_wrap(131).plus_wrap(sc)
		$i = $i + 1
	}

	"nested_graph_adj=${v.to_str()}:${$kept_edges.to_str()}:${$sum.to_str()}:${$chk.to_str()}"
}
