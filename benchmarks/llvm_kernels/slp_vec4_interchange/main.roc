app [run!] { pf: platform "../../platform/main.roc" }

## Two-stage SIMD/loop-nest probe inspired by llvm-test-suite SLPVectorization & LoopInterchange:
##   1. 4-wide F32 Vec4 affine + quaternion-like transform batch (SLP vectorization)
##   2. 256x256 column-major inner loop nest over row-major matrix (LoopInterchange / cache blocking)

Vec4 : { x : F32, y : F32, z : F32, w : F32 }

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

transform_vec4 : Vec4, Vec4, Vec4 -> Vec4
transform_vec4 = |v, s, t| {
	x1 = v.x * s.x + t.x
	y1 = v.y * s.y + t.y
	z1 = v.z * s.z + t.z
	w1 = v.w * s.w + t.w
	# Second 4-wide horizontal/elementwise step
	{
		x: x1 * 0.95.F32 - y1 * 0.05.F32 + 0.01.F32,
		y: y1 * 0.95.F32 + z1 * 0.05.F32 - 0.01.F32,
		z: z1 * 0.95.F32 - w1 * 0.05.F32 + 0.02.F32,
		w: w1 * 0.95.F32 + x1 * 0.05.F32 - 0.02.F32,
	}
}

run_slp_stage : U64, U64 -> F64
run_slp_stage = |n, extra| {
	var $vecs = List.with_capacity(n)
	var $rng = 0xabcdef1234567895.U64.plus_wrap(extra * 1009)
	var $i = 0.U64
	while $i < n {
		$rng = lcg_next($rng)
		vx = ((($rng.shr_wrap(24)) % 1001).to_f32() - 500.0.F32) * 0.002.F32
		$rng = lcg_next($rng)
		vy = ((($rng.shr_wrap(24)) % 1001).to_f32() - 500.0.F32) * 0.002.F32
		$rng = lcg_next($rng)
		vz = ((($rng.shr_wrap(24)) % 1001).to_f32() - 500.0.F32) * 0.002.F32
		$rng = lcg_next($rng)
		vw = ((($rng.shr_wrap(24)) % 1001).to_f32() - 500.0.F32) * 0.002.F32
		$vecs = List.append($vecs, { x: vx, y: vy, z: vz, w: vw })
		$i = $i + 1
	}

	s : Vec4
	s = { x: 1.01.F32, y: 0.99.F32, z: 1.02.F32, w: 0.98.F32 }
	t : Vec4
	t = { x: 0.005.F32, y: -0.003.F32, z: 0.004.F32, w: -0.002.F32 }

	var $pass = 0.U64
	while $pass < 12 {
		var $j = 0.U64
		while $j < n {
			v = List.get($vecs, $j) ?? { x: 0.0.F32, y: 0.0.F32, z: 0.0.F32, w: 0.0.F32 }
			$vecs = List.set($vecs, $j, transform_vec4(v, s, t)) ?? $vecs
			$j = $j + 1
		}
		$pass = $pass + 1
	}

	var $sum = 0.0.F64
	var $k = 0.U64
	while $k < n {
		v = List.get($vecs, $k) ?? { x: 0.0.F32, y: 0.0.F32, z: 0.0.F32, w: 0.0.F32 }
		$sum = $sum + v.x.to_f64() + v.y.to_f64() + v.z.to_f64() + v.w.to_f64()
		$k = $k + 1
	}
	$sum
}

run_interchange_stage : U64, U64 -> F64
run_interchange_stage = |dim, reps| {
	total = dim * dim
	var $a = List.with_capacity(total)
	var $b = List.with_capacity(total)
	var $i = 0.U64
	while $i < total {
		$a = List.append($a, (($i % 197).to_f64()) * 0.01)
		$b = List.append($b, ((($i * 7) % 199).to_f64()) * 0.01)
		$i = $i + 1
	}

	# Deliberately column-major inner loop (`$row` inner, `$col` outer) — classic LoopInterchange target
	var $r = 0.U64
	while $r < reps {
		var $col = 0.U64
		while $col < dim {
			var $row = 0.U64
			while $row < dim {
				idx = $row * dim + $col
				av = List.get($a, idx) ?? 0.0
				bv = List.get($b, idx) ?? 0.0
				$a = List.set($a, idx, av * 0.995 + bv * 0.005) ?? $a
				$row = $row + 1
			}
			$col = $col + 1
		}
		$r = $r + 1
	}

	var $sum = 0.0.F64
	var $k = 0.U64
	while $k < total {
		$sum = $sum + (List.get($a, $k) ?? 0.0)
		$k = $k + 1
	}
	$sum
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_vecs = 65536.U64 + extra * 2048
	dim = 256.U64
	reps = 24.U64 + extra

	s1 = run_slp_stage(n_vecs, extra)
	s2 = run_interchange_stage(dim, reps)
	combined = s1 + s2 * 0.01
	"slp_vec4_interchange:${n_vecs.to_str()}:${reps.to_str()}=${combined.to_str()}"
}
