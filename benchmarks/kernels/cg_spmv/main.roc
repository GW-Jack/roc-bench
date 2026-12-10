app [run!] { pf: platform "../../platform/main.roc" }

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

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	g = 160.U64 + extra * 2
	m = g * g
	iters = 120.U64

	# Build 2D 5-point Poisson Laplacian in CSR format
	var $row_ptr = List.with_capacity(m + 1)
	var $col_idx = List.with_capacity(m * 5)
	var $vals = List.with_capacity(m * 5)
	$row_ptr = List.append($row_ptr, 0.U64)

	var $r = 0.U64
	while $r < g {
		var $c = 0.U64
		while $c < g {
			idx = $r * g + $c
			if $r > 0 {
				$col_idx = List.append($col_idx, idx - g)
				$vals = List.append($vals, -1.0)
			}
			if $c > 0 {
				$col_idx = List.append($col_idx, idx - 1)
				$vals = List.append($vals, -1.0)
			}
			$col_idx = List.append($col_idx, idx)
			$vals = List.append($vals, 4.05)
			if $c + 1 < g {
				$col_idx = List.append($col_idx, idx + 1)
				$vals = List.append($vals, -1.0)
			}
			if $r + 1 < g {
				$col_idx = List.append($col_idx, idx + g)
				$vals = List.append($vals, -1.0)
			}
			$row_ptr = List.append($row_ptr, List.len($col_idx))
			$c = $c + 1
		}
		$r = $r + 1
	}

	var $x = List.repeat(0.0, m)
	var $res = List.with_capacity(m)
	var $p = List.with_capacity(m)
	var $ap = List.repeat(0.0, m)
	var $rz = 0.0
	var $i = 0.U64
	while $i < m {
		bi = 1.0 + (($i % 17).to_f64()) * 0.05
		$res = List.append($res, bi)
		$p = List.append($p, bi)
		$rz = $rz + bi * bi
		$i = $i + 1
	}

	var $it = 0.U64
	while $it < iters {
		# SpMV: ap = A * p, and compute p . ap
		var $pap = 0.0
		var $row = 0.U64
		while $row < m {
			s = get_u64($row_ptr, $row)
			e = get_u64($row_ptr, $row + 1)
			var $acc = 0.0
			var $k = s
			while $k < e {
				$acc = $acc + get_f64($vals, $k) * get_f64($p, get_u64($col_idx, $k))
				$k = $k + 1
			}
			$ap = set_f64($ap, $row, $acc)
			$pap = $pap + get_f64($p, $row) * $acc
			$row = $row + 1
		}

		alpha = $rz / $pap
		var $rz_new = 0.0
		var $j = 0.U64
		while $j < m {
			nx = get_f64($x, $j) + alpha * get_f64($p, $j)
			nr = get_f64($res, $j) - alpha * get_f64($ap, $j)
			$x = set_f64($x, $j, nx)
			$res = set_f64($res, $j, nr)
			$rz_new = $rz_new + nr * nr
			$j = $j + 1
		}

		beta = $rz_new / $rz
		$rz = $rz_new
		var $j2 = 0.U64
		while $j2 < m {
			$p = set_f64($p, $j2, get_f64($res, $j2) + beta * get_f64($p, $j2))
			$j2 = $j2 + 1
		}
		$it = $it + 1
	}

	var $sum = 0.0
	var $idx = 0.U64
	while $idx < m {
		$sum = $sum + get_f64($x, $idx) * (($idx % 13) + 1).to_f64()
		$idx = $idx + 1
	}

	"cg_spmv=${$sum.to_str()}"
}
