app [run!] { pf: platform "../../platform/main.roc" }

## 3D spatial cell-list Lennard-Jones molecular dynamics proxy app
## (inspired by llvm-test-suite/MultiSource/Benchmarks/DOE-ProxyApps-C/CoMD).
## Exercises irregular 27-cell neighbor-list gather/scatter indirection,
## periodic boundary wrapping, and velocity-Verlet time integration.

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i| List.get(xs, i) ?? 0.0

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i| List.get(xs, i) ?? 0

wrap_delta : F64, F64 -> F64
wrap_delta = |d, box_l| {
	half = box_l * 0.5
	if d > half {
		d - box_l
	} else if d < (0.0 - half) {
		d + box_l
	} else {
		d
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	nc = 6.U64 # 6x6x6 = 216 spatial cells
	n_cells = nc * nc * nc
	per_cell = 8.U64
	n_atoms = n_cells * per_cell # 1728 atoms
	box_l = 12.0.F64
	cell_l = box_l / nc.to_f64()
	rcut2 = 4.0.F64 # cutoff^2 = 2.0^2
	dt = 0.002.F64
	steps = 12.U64 + extra

	# Initialize 3D perturbed FCC-like lattice inside each cell
	var $rx = List.with_capacity(n_atoms)
	var $ry = List.with_capacity(n_atoms)
	var $rz = List.with_capacity(n_atoms)
	var $vx = List.with_capacity(n_atoms)
	var $vy = List.with_capacity(n_atoms)
	var $vz = List.with_capacity(n_atoms)

	var $rng = 0x243f6a8885a308d5.U64.plus_wrap(extra * 4099)
	var $cz = 0.U64
	while $cz < nc {
		var $cy = 0.U64
		while $cy < nc {
			var $cx = 0.U64
			while $cx < nc {
				var $p = 0.U64
				while $p < per_cell {
					$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
					jx = ((($rng.shr_wrap(24)) % 101).to_f64() - 50.0) * 0.002
					$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
					jy = ((($rng.shr_wrap(24)) % 101).to_f64() - 50.0) * 0.002
					$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
					jz = ((($rng.shr_wrap(24)) % 101).to_f64() - 50.0) * 0.002

					sx = (($p.bitwise_and(1)).to_f64() + 0.25) * (cell_l * 0.5)
					sy = ((($p.shr_wrap(1)).bitwise_and(1)).to_f64() + 0.25) * (cell_l * 0.5)
					sz = ((($p.shr_wrap(2)).bitwise_and(1)).to_f64() + 0.25) * (cell_l * 0.5)

					$rx = List.append($rx, $cx.to_f64() * cell_l + sx + jx)
					$ry = List.append($ry, $cy.to_f64() * cell_l + sy + jy)
					$rz = List.append($rz, $cz.to_f64() * cell_l + sz + jz)
					$vx = List.append($vx, jx * 2.0)
					$vy = List.append($vy, jy * 2.0)
					$vz = List.append($vz, jz * 2.0)
					$p = $p + 1
				}
				$cx = $cx + 1
			}
			$cy = $cy + 1
		}
		$cz = $cz + 1
	}

	# Precompute 27 neighbor cell indices per cell (indirection table)
	var $nbr_cells = List.with_capacity(n_cells * 27)
	var $c0 = 0.U64
	while $c0 < n_cells {
		cx = $c0 % nc
		cy = ($c0 // nc) % nc
		cz = $c0 // (nc * nc)
		var $dz = 0.U64
		while $dz < 3 {
			var $dy = 0.U64
			while $dy < 3 {
				var $dx = 0.U64
				while $dx < 3 {
					nx = (cx + nc - 1 + $dx) % nc
					ny = (cy + nc - 1 + $dy) % nc
					nz = (cz + nc - 1 + $dz) % nc
					$nbr_cells = List.append($nbr_cells, (nz * nc + ny) * nc + nx)
					$dx = $dx + 1
				}
				$dy = $dy + 1
			}
			$dz = $dz + 1
		}
		$c0 = $c0 + 1
	}

	var $fx = List.repeat(0.0.F64, n_atoms)
	var $fy = List.repeat(0.0.F64, n_atoms)
	var $fz = List.repeat(0.0.F64, n_atoms)
	var $pot_total = 0.0.F64
	var $kin_total = 0.0.F64

	var $st = 0.U64
	while $st < steps {
		# Build cell -> atom linked lists (head[cell], next[atom]) for irregular indirection
		var $head = List.repeat(n_atoms, n_cells)
		var $next = List.repeat(n_atoms, n_atoms)
		var $a = 0.U64
		while $a < n_atoms {
			ax = get_f64($rx, $a)
			ay = get_f64($ry, $a)
			az = get_f64($rz, $a)
			ix0 = (ax / cell_l).to_u64_wrap()
			iy0 = (ay / cell_l).to_u64_wrap()
			iz0 = (az / cell_l).to_u64_wrap()
			ix = if ix0 >= nc { nc - 1 } else { ix0 }
			iy = if iy0 >= nc { nc - 1 } else { iy0 }
			iz = if iz0 >= nc { nc - 1 } else { iz0 }
			cid = (iz * nc + iy) * nc + ix
			old_h = get_u64($head, cid)
			$next = List.set($next, $a, old_h) ?? $next
			$head = List.set($head, cid, $a) ?? $head
			$fx = List.set($fx, $a, 0.0) ?? $fx
			$fy = List.set($fy, $a, 0.0) ?? $fy
			$fz = List.set($fz, $a, 0.0) ?? $fz
			$a = $a + 1
		}

		# Compute Lennard-Jones forces via 27-neighbor cell traversal
		var $pot = 0.0.F64
		var $c = 0.U64
		while $c < n_cells {
			var $i_atom = get_u64($head, $c)
			while $i_atom < n_atoms {
				xi = get_f64($rx, $i_atom)
				yi = get_f64($ry, $i_atom)
				zi = get_f64($rz, $i_atom)
				var $fxi = 0.0.F64
				var $fyi = 0.0.F64
				var $fzi = 0.0.F64

				nbase = $c * 27
				var $ni = 0.U64
				while $ni < 27 {
					ncid = get_u64($nbr_cells, nbase + $ni)
					var $j_atom = get_u64($head, ncid)
					while $j_atom < n_atoms {
						if $j_atom != $i_atom {
							dx = wrap_delta(xi - get_f64($rx, $j_atom), box_l)
							dy = wrap_delta(yi - get_f64($ry, $j_atom), box_l)
							dz = wrap_delta(zi - get_f64($rz, $j_atom), box_l)
							r2 = dx * dx + dy * dy + dz * dz
							if r2 < rcut2 and r2 > 0.09 {
								inv_r2 = 1.0 / r2
								inv_r6 = inv_r2 * inv_r2 * inv_r2
								fmag = 24.0 * inv_r2 * inv_r6 * (2.0 * inv_r6 - 1.0)
								$fxi = $fxi + fmag * dx
								$fyi = $fyi + fmag * dy
								$fzi = $fzi + fmag * dz
								$pot = $pot + 2.0 * inv_r6 * (inv_r6 - 1.0)
							}
						}
						$j_atom = get_u64($next, $j_atom)
					}
					$ni = $ni + 1
				}

				$fx = List.set($fx, $i_atom, $fxi) ?? $fx
				$fy = List.set($fy, $i_atom, $fyi) ?? $fy
				$fz = List.set($fz, $i_atom, $fzi) ?? $fz
				$i_atom = get_u64($next, $i_atom)
			}
			$c = $c + 1
		}

		# Integrate velocities & positions with periodic wrapping
		var $kin = 0.0.F64
		var $u = 0.U64
		while $u < n_atoms {
			nvx = get_f64($vx, $u) + get_f64($fx, $u) * dt
			nvy = get_f64($vy, $u) + get_f64($fy, $u) * dt
			nvz = get_f64($vz, $u) + get_f64($fz, $u) * dt
			$vx = List.set($vx, $u, nvx) ?? $vx
			$vy = List.set($vy, $u, nvy) ?? $vy
			$vz = List.set($vz, $u, nvz) ?? $vz

			nrx0 = get_f64($rx, $u) + nvx * dt
			nry0 = get_f64($ry, $u) + nvy * dt
			nrz0 = get_f64($rz, $u) + nvz * dt
			nrx = if nrx0 < 0.0 { nrx0 + box_l } else if nrx0 >= box_l { nrx0 - box_l } else { nrx0 }
			nry = if nry0 < 0.0 { nry0 + box_l } else if nry0 >= box_l { nry0 - box_l } else { nry0 }
			nrz = if nrz0 < 0.0 { nrz0 + box_l } else if nrz0 >= box_l { nrz0 - box_l } else { nrz0 }
			$rx = List.set($rx, $u, nrx) ?? $rx
			$ry = List.set($ry, $u, nry) ?? $ry
			$rz = List.set($rz, $u, nrz) ?? $rz

			$kin = $kin + 0.5 * (nvx * nvx + nvy * nvy + nvz * nvz)
			$u = $u + 1
		}

		$pot_total = $pot_total + $pot
		$kin_total = $kin_total + $kin
		$st = $st + 1
	}

	combined = ($pot_total + $kin_total) / steps.to_f64()
	"comd_neighbors:${n_atoms.to_str()}:${steps.to_str()}=${combined.to_str()}"
}
