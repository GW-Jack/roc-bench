app [run!] { pf: platform "../../platform/main.roc" }

## 3D geometric multigrid V-cycle Poisson solver (inspired by llvm-test-suite NPB-serial/MG).
## Grid hierarchy: 33x33x33 -> 17x17x17 -> 9x9x9 -> 5x5x5.
## Exercises 3D 7-point weighted Jacobi smoother, residual computation, 2h restriction,
## coarse solve, and trilinear prolongation.

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i| List.get(xs, i) ?? 0.0

idx3 : U64, U64, U64, U64 -> U64
idx3 = |n, z, y, x| (z * n + y) * n + x

# Weighted 3D Jacobi smoother: u_new = (1-w)*u + (w/6)*(6-neighbors + h^2 * rhs)
smooth_3d : List(F64), List(F64), U64, F64, U64 -> List(F64)
smooth_3d = |u0, rhs, n, h2, iters| {
	total = n * n * n
	w = 0.6666666666666666.F64
	inv6 = 0.16666666666666666.F64
	var $u = u0
	var $it = 0.U64
	while $it < iters {
		var $un = List.repeat(0.0.F64, total)
		var $z = 1.U64
		while $z + 1 < n {
			var $y = 1.U64
			while $y + 1 < n {
				row = ($z * n + $y) * n
				var $x = 1.U64
				while $x + 1 < n {
					c = row + $x
					nb = get_f64($u, c - 1) + get_f64($u, c + 1)
						+ get_f64($u, c - n) + get_f64($u, c + n)
						+ get_f64($u, c - n * n) + get_f64($u, c + n * n)
					jac = (nb + h2 * get_f64(rhs, c)) * inv6
					val = (1.0 - w) * get_f64($u, c) + w * jac
					$un = List.set($un, c, val) ?? $un
					$x = $x + 1
				}
				$y = $y + 1
			}
			$z = $z + 1
		}
		$u = $un
		$it = $it + 1
	}
	$u
}

# Residual r = rhs - A*u = rhs - (6*u - sum_neighbors) / h^2
residual_3d : List(F64), List(F64), U64, F64 -> List(F64)
residual_3d = |u, rhs, n, inv_h2| {
	total = n * n * n
	var $r = List.repeat(0.0.F64, total)
	var $z = 1.U64
	while $z + 1 < n {
		var $y = 1.U64
		while $y + 1 < n {
			row = ($z * n + $y) * n
			var $x = 1.U64
			while $x + 1 < n {
				c = row + $x
				nb = get_f64(u, c - 1) + get_f64(u, c + 1)
					+ get_f64(u, c - n) + get_f64(u, c + n)
					+ get_f64(u, c - n * n) + get_f64(u, c + n * n)
				au = (6.0 * get_f64(u, c) - nb) * inv_h2
				$r = List.set($r, c, get_f64(rhs, c) - au) ?? $r
				$x = $x + 1
			}
			$y = $y + 1
		}
		$z = $z + 1
	}
	$r
}

# 7-point half-weighting restriction: fine n -> coarse nc = (n + 1) // 2
restrict_3d : List(F64), U64 -> List(F64)
restrict_3d = |fine, n| {
	nc = (n + 1) // 2
	var $coarse = List.repeat(0.0.F64, nc * nc * nc)
	var $cz = 1.U64
	while $cz + 1 < nc {
		fz = $cz * 2
		var $cy = 1.U64
		while $cy + 1 < nc {
			fy = $cy * 2
			var $cx = 1.U64
			while $cx + 1 < nc {
				fx = $cx * 2
				fc = idx3(n, fz, fy, fx)
				nb = get_f64(fine, fc - 1) + get_f64(fine, fc + 1)
					+ get_f64(fine, fc - n) + get_f64(fine, fc + n)
					+ get_f64(fine, fc - n * n) + get_f64(fine, fc + n * n)
				val = 0.5 * get_f64(fine, fc) + (nb / 12.0)
				$coarse = List.set($coarse, idx3(nc, $cz, $cy, $cx), val) ?? $coarse
				$cx = $cx + 1
			}
			$cy = $cy + 1
		}
		$cz = $cz + 1
	}
	$coarse
}

# Trilinear prolongation adding coarse correction e_c onto fine u
prolong_add_3d : List(F64), List(F64), U64 -> List(F64)
prolong_add_3d = |u0, coarse, n| {
	nc = (n + 1) // 2
	var $u = u0
	var $cz = 0.U64
	while $cz + 1 < nc {
		fz = $cz * 2
		var $cy = 0.U64
		while $cy + 1 < nc {
			fy = $cy * 2
			var $cx = 0.U64
			while $cx + 1 < nc {
				fx = $cx * 2
				c000 = get_f64(coarse, idx3(nc, $cz, $cy, $cx))
				c001 = get_f64(coarse, idx3(nc, $cz, $cy, $cx + 1))
				c010 = get_f64(coarse, idx3(nc, $cz, $cy + 1, $cx))
				c011 = get_f64(coarse, idx3(nc, $cz, $cy + 1, $cx + 1))
				c100 = get_f64(coarse, idx3(nc, $cz + 1, $cy, $cx))
				c101 = get_f64(coarse, idx3(nc, $cz + 1, $cy, $cx + 1))
				c110 = get_f64(coarse, idx3(nc, $cz + 1, $cy + 1, $cx))
				c111 = get_f64(coarse, idx3(nc, $cz + 1, $cy + 1, $cx + 1))

				# Update 8 fine sub-points (skip boundary planes 0 and n-1)
				if fz > 0 and fy > 0 and fx > 0 {
					i0 = idx3(n, fz, fy, fx)
					$u = List.set($u, i0, get_f64($u, i0) + c000) ?? $u
				}
				if fz > 0 and fy > 0 and fx + 1 < n - 1 {
					i1 = idx3(n, fz, fy, fx + 1)
					$u = List.set($u, i1, get_f64($u, i1) + 0.5 * (c000 + c001)) ?? $u
				}
				if fz > 0 and fy + 1 < n - 1 and fx > 0 {
					i2 = idx3(n, fz, fy + 1, fx)
					$u = List.set($u, i2, get_f64($u, i2) + 0.5 * (c000 + c010)) ?? $u
				}
				if fz > 0 and fy + 1 < n - 1 and fx + 1 < n - 1 {
					i3 = idx3(n, fz, fy + 1, fx + 1)
					$u = List.set($u, i3, get_f64($u, i3) + 0.25 * (c000 + c001 + c010 + c011)) ?? $u
				}
				if fz + 1 < n - 1 and fy > 0 and fx > 0 {
					i4 = idx3(n, fz + 1, fy, fx)
					$u = List.set($u, i4, get_f64($u, i4) + 0.5 * (c000 + c100)) ?? $u
				}
				if fz + 1 < n - 1 and fy > 0 and fx + 1 < n - 1 {
					i5 = idx3(n, fz + 1, fy, fx + 1)
					$u = List.set($u, i5, get_f64($u, i5) + 0.25 * (c000 + c001 + c100 + c101)) ?? $u
				}
				if fz + 1 < n - 1 and fy + 1 < n - 1 and fx > 0 {
					i6 = idx3(n, fz + 1, fy + 1, fx)
					$u = List.set($u, i6, get_f64($u, i6) + 0.25 * (c000 + c010 + c100 + c110)) ?? $u
				}
				if fz + 1 < n - 1 and fy + 1 < n - 1 and fx + 1 < n - 1 {
					i7 = idx3(n, fz + 1, fy + 1, fx + 1)
					$u = List.set($u, i7, get_f64($u, i7) + 0.125 * (c000 + c001 + c010 + c011 + c100 + c101 + c110 + c111)) ?? $u
				}
				$cx = $cx + 1
			}
			$cy = $cy + 1
		}
		$cz = $cz + 1
	}
	$u
}

vcycle : List(F64), List(F64), U64, F64 -> List(F64)
vcycle = |u0, rhs, n, h| {
	h2 = h * h
	if n <= 5 {
		smooth_3d(u0, rhs, n, h2, 12)
	} else {
		u1 = smooth_3d(u0, rhs, n, h2, 2)
		res = residual_3d(u1, rhs, n, 1.0 / h2)
		rc = restrict_3d(res, n)
		nc = (n + 1) // 2
		ec0 = List.repeat(0.0.F64, nc * nc * nc)
		ec1 = vcycle(ec0, rc, nc, h * 2.0)
		u2 = prolong_add_3d(u1, ec1, n)
		smooth_3d(u2, rhs, n, h2, 2)
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 33.U64
	cycles = 50.U64 + extra * 4
	total = n * n * n
	h = 1.0.F64 / (n - 1).to_f64()

	# Smooth RHS source field f(x,y,z) with positive & negative dipoles
	var $rhs = List.repeat(0.0.F64, total)
	var $z = 1.U64
	while $z + 1 < n {
		zf = $z.to_f64() * h - 0.5
		var $y = 1.U64
		while $y + 1 < n {
			yf = $y.to_f64() * h - 0.5
			var $x = 1.U64
			while $x + 1 < n {
				xf = $x.to_f64() * h - 0.5
				r2 = xf * xf + yf * yf + zf * zf
				src = (1.0 - 4.0 * r2) * (if (($x + $y + $z) % 2) == 0 { 1.0 } else { 0.75 })
				$rhs = List.set($rhs, idx3(n, $z, $y, $x), src) ?? $rhs
				$x = $x + 1
			}
			$y = $y + 1
		}
		$z = $z + 1
	}

	var $u = List.repeat(0.0.F64, total)
	var $c = 0.U64
	while $c < cycles {
		$u = vcycle($u, $rhs, n, h)
		$c = $c + 1
	}

	# Compute L2 norm of final solution & residual
	final_res = residual_3d($u, $rhs, n, 1.0 / (h * h))
	var $u_norm = 0.0.F64
	var $r_norm = 0.0.F64
	var $k = 0.U64
	while $k < total {
		uv = get_f64($u, $k)
		rv = get_f64(final_res, $k)
		$u_norm = $u_norm + uv * uv
		$r_norm = $r_norm + rv * rv
		$k = $k + 1
	}
	metric = F64.sqrt($u_norm) + F64.sqrt($r_norm) * 0.001
	"multigrid_3d:${n.to_str()}:${cycles.to_str()}=${metric.to_str()}"
}
