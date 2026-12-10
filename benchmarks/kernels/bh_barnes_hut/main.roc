app [run!] { pf: platform "../../platform/main.roc" }

Quad := [
	Empty,
	Leaf(F64, F64, F64),
	Internal(F64, F64, F64, Quad, Quad, Quad, Quad),
]

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0.0
	}

set_f64 : List(F64), U64, F64 -> List(F64)
set_f64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

insert_body : Quad, F64, F64, F64, F64, F64, F64, U64 -> Quad
insert_body = |q, bx, by, size, px, py, pm, depth|
	match q {
		Quad.Empty => Quad.Leaf(px, py, pm)
		Quad.Leaf(lx, ly, lm) =>
			if depth >= 16 {
				tot = lm + pm
				Quad.Leaf((lx * lm + px * pm) / tot, (ly * lm + py * pm) / tot, tot)
			} else {
				empty_int = Quad.Internal(0.0, 0.0, 0.0, Quad.Empty, Quad.Empty, Quad.Empty, Quad.Empty)
				q1 = insert_body(empty_int, bx, by, size, lx, ly, lm, depth)
				insert_body(q1, bx, by, size, px, py, pm, depth)
			}
		Quad.Internal(cx, cy, m, q0, q1, q2, q3) => {
			new_m = m + pm
			new_cx = (cx * m + px * pm) / new_m
			new_cy = (cy * m + py * pm) / new_m
			half = size * 0.5
			mx = bx + half
			my = by + half
			if px < mx {
				if py < my {
					Quad.Internal(new_cx, new_cy, new_m, insert_body(q0, bx, by, half, px, py, pm, depth + 1), q1, q2, q3)
				} else {
					Quad.Internal(new_cx, new_cy, new_m, q0, q1, insert_body(q2, bx, my, half, px, py, pm, depth + 1), q3)
				}
			} else {
				if py < my {
					Quad.Internal(new_cx, new_cy, new_m, q0, insert_body(q1, mx, by, half, px, py, pm, depth + 1), q2, q3)
				} else {
					Quad.Internal(new_cx, new_cy, new_m, q0, q1, q2, insert_body(q3, mx, my, half, px, py, pm, depth + 1))
				}
			}
		}
	}

calc_force : Quad, F64, F64, F64, F64, F64 -> { fx : F64, fy : F64 }
calc_force = |q, size, px, py, eps2, theta2|
	match q {
		Quad.Empty => { fx: 0.0, fy: 0.0 }
		Quad.Leaf(lx, ly, lm) => {
			dx = lx - px
			dy = ly - py
			d2 = dx * dx + dy * dy + eps2
			inv = lm / (d2 * F64.sqrt(d2))
			{ fx: dx * inv, fy: dy * inv }
		}
		Quad.Internal(cx, cy, m, q0, q1, q2, q3) => {
			dx = cx - px
			dy = cy - py
			d2 = dx * dx + dy * dy + eps2
			if size * size < theta2 * d2 {
				inv = m / (d2 * F64.sqrt(d2))
				{ fx: dx * inv, fy: dy * inv }
			} else {
				half = size * 0.5
				f0 = calc_force(q0, half, px, py, eps2, theta2)
				f1 = calc_force(q1, half, px, py, eps2, theta2)
				f2 = calc_force(q2, half, px, py, eps2, theta2)
				f3 = calc_force(q3, half, px, py, eps2, theta2)
				{ fx: f0.fx + f1.fx + f2.fx + f3.fx, fy: f0.fy + f1.fy + f2.fy + f3.fy }
			}
		}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 4000.U64 + extra * 100
	steps = 10.U64
	dt = 0.0005
	eps2 = 0.0025
	theta2 = 0.25

	var $px = List.with_capacity(n)
	var $py = List.with_capacity(n)
	var $vx = List.with_capacity(n)
	var $vy = List.with_capacity(n)
	var $pm = List.with_capacity(n)

	var $state = 0xabcdef1234567891.U64.plus_wrap(extra * 4999)
	var $i = 0.U64
	while $i < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		rx = (($state.shr_wrap(24)).bitwise_and(65535)).to_f64() / 65536.0
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		ry = (($state.shr_wrap(24)).bitwise_and(65535)).to_f64() / 65536.0
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		rm = (($state.shr_wrap(24)).bitwise_and(65535)).to_f64() / 65536.0
		$px = List.append($px, -0.8 + rx * 1.6)
		$py = List.append($py, -0.8 + ry * 1.6)
		$vx = List.append($vx, 0.0)
		$vy = List.append($vy, 0.0)
		$pm = List.append($pm, 0.5 + rm)
		$i = $i + 1
	}

	var $s = 0.U64
	while $s < steps {
		var $tree = Quad.Empty
		var $j = 0.U64
		while $j < n {
			$tree = insert_body($tree, -2.0, -2.0, 4.0, get_f64($px, $j), get_f64($py, $j), get_f64($pm, $j), 0)
			$j = $j + 1
		}

		var $k = 0.U64
		while $k < n {
			x = get_f64($px, $k)
			y = get_f64($py, $k)
			f = calc_force($tree, 4.0, x, y, eps2, theta2)
			nvx = get_f64($vx, $k) + f.fx * dt
			nvy = get_f64($vy, $k) + f.fy * dt
			$vx = set_f64($vx, $k, nvx)
			$vy = set_f64($vy, $k, nvy)
			$px = set_f64($px, $k, x + nvx * dt)
			$py = set_f64($py, $k, y + nvy * dt)
			$k = $k + 1
		}
		$s = $s + 1
	}

	var $sum = 0.0
	var $idx = 0.U64
	while $idx < n {
		$sum = $sum + get_f64($px, $idx) * 1.3 + get_f64($py, $idx) * 0.7 + get_f64($vx, $idx) * get_f64($vx, $idx) + get_f64($vy, $idx) * get_f64($vy, $idx)
		$idx = $idx + 1
	}

	"bh_barnes_hut=${$sum.to_str()}"
}
