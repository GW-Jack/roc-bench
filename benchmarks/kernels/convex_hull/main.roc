app [run!] { pf: platform "../../platform/main.roc" }

Pt : { x : I64, y : I64 }

get_pt : List(Pt), U64 -> Pt
get_pt = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => { x: 0, y: 0 }
	}

set_pt : List(Pt), U64, Pt -> List(Pt)
set_pt = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

cross : Pt, Pt, Pt -> I64
cross = |o, a, b| (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)

dist2 : Pt, Pt -> I64
dist2 = |a, b| {
	dx = a.x - b.x
	dy = a.y - b.y
	dx * dx + dy * dy
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 250000.U64 + extra * 5000
	r2 = 10000000000.I64

	var $pts = List.with_capacity(n)
	var $state = 0x3141592653589793.U64.plus_wrap(extra * 7919)
	while List.len($pts) < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		x = ((($state.shr_wrap(20)) % 200001).to_i64_wrap()) - 100000
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		y = ((($state.shr_wrap(20)) % 200001).to_i64_wrap()) - 100000
		if x * x + y * y <= r2 {
			$pts = List.append($pts, { x, y })
		}
	}

	sorted = List.sort_with($pts, |a, b|
		match a.x.order_relative_to(b.x) {
			Same => a.y.order_relative_to(b.y)
			other => other
		}
	)

	# Andrew's monotone chain using preallocated stack list + top index
	var $hull = List.repeat({ x: 0.I64, y: 0.I64 }, n + 2)
	var $k = 0.U64

	# Lower hull
	var $i = 0.U64
	while $i < n {
		p = get_pt(sorted, $i)
		while $k >= 2 and cross(get_pt($hull, $k - 2), get_pt($hull, $k - 1), p) <= 0 {
			$k = $k - 1
		}
		$hull = set_pt($hull, $k, p)
		$k = $k + 1
		$i = $i + 1
	}

	# Upper hull
	t = $k + 1
	var $j = n - 1
	while $j > 0 {
		$j = $j - 1
		p = get_pt(sorted, $j)
		while $k >= t and cross(get_pt($hull, $k - 2), get_pt($hull, $k - 1), p) <= 0 {
			$k = $k - 1
		}
		$hull = set_pt($hull, $k, p)
		$k = $k + 1
	}
	h_len = if $k > 1 { $k - 1 } else { $k }

	# Twice signed area + exact diameter squared
	var $area2 = 0.I64
	var $max_d2 = 0.I64
	var $a = 0.U64
	while $a < h_len {
		pa = get_pt($hull, $a)
		pb = get_pt($hull, ($a + 1) % h_len)
		$area2 = $area2 + pa.x * pb.y - pa.y * pb.x
		var $b = $a + 1
		while $b < h_len {
			d = dist2(pa, get_pt($hull, $b))
			if d > $max_d2 {
				$max_d2 = d
			}
			$b = $b + 1
		}
		$a = $a + 1
	}

	"convex_hull=${n.to_str()}:${h_len.to_str()}:${$area2.to_str()}:${$max_d2.to_str()}"
}
