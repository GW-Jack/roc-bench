app [run!] { pf: platform "../../platform/main.roc" }

Vec3 : { x : F64, y : F64, z : F64 }

Sphere : { cx : F64, cy : F64, cz : F64, r : F64, refl : F64, col : F64 }

get_sphere : List(Sphere), U64 -> Sphere
get_sphere = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => { cx: 0.0, cy: 0.0, cz: 0.0, r: 1.0, refl: 0.0, col: 0.0 }
	}

vdot : Vec3, Vec3 -> F64
vdot = |a, b| a.x * b.x + a.y * b.y + a.z * b.z

vnorm : Vec3 -> Vec3
vnorm = |v| {
	inv = 1.0 / F64.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
	{ x: v.x * inv, y: v.y * inv, z: v.z * inv }
}

intersect_scene : List(Sphere), U64, Vec3, Vec3 -> { hit : Bool, t : F64, nx : F64, ny : F64, nz : F64, refl : F64, col : F64 }
intersect_scene = |spheres, count, ro, rd| {
	var $best_t = 1e9
	var $hit = False
	var $nx = 0.0
	var $ny = 1.0
	var $nz = 0.0
	var $refl = 0.0
	var $col = 0.0

	# Ground plane at y = -1.5
	if rd.y < -1e-6 {
		tp = (-1.5 - ro.y) / rd.y
		if tp > 1e-4 and tp < $best_t {
			$best_t = tp
			$hit = True
			$nx = 0.0
			$ny = 1.0
			$nz = 0.0
			$refl = 0.35
			px = ro.x + rd.x * tp
			pz = ro.z + rd.z * tp
			$col = 0.5 + 0.3 * F64.sin(px * 1.5) * F64.cos(pz * 1.5)
		}
	}

	var $i = 0.U64
	while $i < count {
		sp = get_sphere(spheres, $i)
		ocx = ro.x - sp.cx
		ocy = ro.y - sp.cy
		ocz = ro.z - sp.cz
		b = ocx * rd.x + ocy * rd.y + ocz * rd.z
		c = ocx * ocx + ocy * ocy + ocz * ocz - sp.r * sp.r
		disc = b * b - c
		if disc > 0.0 {
			sd = F64.sqrt(disc)
			t0 = -b - sd
			t1 = -b + sd
			t = if t0 > 1e-4 { t0 } else { t1 }
			if t > 1e-4 and t < $best_t {
				$best_t = t
				$hit = True
				inv_r = 1.0 / sp.r
				$nx = (ro.x + rd.x * t - sp.cx) * inv_r
				$ny = (ro.y + rd.y * t - sp.cy) * inv_r
				$nz = (ro.z + rd.z * t - sp.cz) * inv_r
				$refl = sp.refl
				$col = sp.col
			}
		}
		$i = $i + 1
	}

	{ hit: $hit, t: $best_t, nx: $nx, ny: $ny, nz: $nz, refl: $refl, col: $col }
}

in_shadow : List(Sphere), U64, Vec3, Vec3 -> Bool
in_shadow = |spheres, count, ro, rd| {
	var $i = 0.U64
	var $blocked = False
	while $i < count and !$blocked {
		sp = get_sphere(spheres, $i)
		ocx = ro.x - sp.cx
		ocy = ro.y - sp.cy
		ocz = ro.z - sp.cz
		b = ocx * rd.x + ocy * rd.y + ocz * rd.z
		c = ocx * ocx + ocy * ocy + ocz * ocz - sp.r * sp.r
		disc = b * b - c
		if disc > 0.0 {
			sd = F64.sqrt(disc)
			if (-b - sd) > 1e-4 or (-b + sd) > 1e-4 {
				$blocked = True
			}
		}
		$i = $i + 1
	}
	$blocked
}

trace : List(Sphere), U64, Vec3, Vec3, Vec3, U64 -> F64
trace = |spheres, count, light_dir, ro, rd, depth| {
	h = intersect_scene(spheres, count, ro, rd)
	if !h.hit {
		0.15 + 0.35 * (if rd.y > 0.0 { rd.y } else { 0.0 })
	} else {
		px = ro.x + rd.x * h.t + h.nx * 1e-4
		py = ro.y + rd.y * h.t + h.ny * 1e-4
		pz = ro.z + rd.z * h.t + h.nz * 1e-4
		p = { x: px, y: py, z: pz }
		n = { x: h.nx, y: h.ny, z: h.nz }

		ndotl = vdot(n, light_dir)
		diff = if ndotl > 0.0 and !in_shadow(spheres, count, p, light_dir) { ndotl } else { 0.0 }
		local_val = h.col * (0.15 + 0.85 * diff)

		if depth > 0 and h.refl > 0.0 {
			dn = vdot(rd, n)
			rr = vnorm({ x: rd.x - 2.0 * dn * n.x, y: rd.y - 2.0 * dn * n.y, z: rd.z - 2.0 * dn * n.z })
			ref_val = trace(spheres, count, light_dir, p, rr, depth - 1)
			local_val * (1.0 - h.refl) + ref_val * h.refl
		} else {
			local_val
		}
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	w = 320.U64
	h = 240.U64 + extra * 4
	count = 32.U64

	var $spheres = List.with_capacity(count)
	var $i = 0.U64
	while $i < count {
		fi = $i.to_f64()
		ang = fi * 0.61803398875 * 2.0 * F64.pi
		rad = 1.2 + (fi / count.to_f64()) * 4.5
		cx = F64.cos(ang) * rad
		cy = -0.8 + (($i % 5).to_f64()) * 0.55
		cz = 5.5 + F64.sin(ang) * rad
		r = 0.35 + (($i % 4).to_f64()) * 0.12
		refl = if $i % 3 == 0 { 0.55 } else { 0.2 }
		col = 0.35 + (($i % 7).to_f64()) * 0.09
		$spheres = List.append($spheres, { cx, cy, cz, r, refl, col })
		$i = $i + 1
	}

	light_dir = vnorm({ x: 0.55, y: 0.78, z: -0.32 })
	cam = { x: 0.0, y: 0.6, z: -2.2 }
	aspect = w.to_f64() / h.to_f64()

	var $sum = 0.0
	var $y = 0.U64
	while $y < h {
		ndc_y = 1.0 - 2.0 * ($y.to_f64() + 0.5) / h.to_f64()
		var $x = 0.U64
		while $x < w {
			ndc_x = (2.0 * ($x.to_f64() + 0.5) / w.to_f64() - 1.0) * aspect
			rd = vnorm({ x: ndc_x, y: ndc_y, z: 1.6 })
			$sum = $sum + trace($spheres, count, light_dir, cam, rd, 3)
			$x = $x + 1
		}
		$y = $y + 1
	}

	"ray_sphere=${$sum.to_str()}"
}
