app [main!] { pf: platform "../../../roc/test/fx/platform/main.roc" }

import pf.Stdout

main! = || {
	# 3-body leapfrog orbital integration (F64 heavy loop, deterministic integer checksum)
	var $x0 = 0.0.F64
	var $y0 = 0.0.F64
	var $vx0 = 0.0.F64
	var $vy0 = 0.0.F64

	var $x1 = 1.0.F64
	var $y1 = 0.0.F64
	var $vx1 = 0.0.F64
	var $vy1 = 0.95.F64

	var $x2 = -1.5.F64
	var $y2 = 0.3.F64
	var $vx2 = 0.1.F64
	var $vy2 = -0.75.F64

	dt = 0.001.F64
	m0 = 1.0.F64
	m1 = 0.01.F64
	m2 = 0.02.F64
	eps = 1.0e-4.F64

	for _ in 0.U64..<200_000 {
		dx01 = $x1 - $x0
		dy01 = $y1 - $y0
		r01 = (dx01 * dx01 + dy01 * dy01 + eps).sqrt()
		mag01 = dt / (r01 * r01 * r01)
		$vx0 = $vx0 + dx01 * m1 * mag01
		$vy0 = $vy0 + dy01 * m1 * mag01
		$vx1 = $vx1 - dx01 * m0 * mag01
		$vy1 = $vy1 - dy01 * m0 * mag01

		dx02 = $x2 - $x0
		dy02 = $y2 - $y0
		r02 = (dx02 * dx02 + dy02 * dy02 + eps).sqrt()
		mag02 = dt / (r02 * r02 * r02)
		$vx0 = $vx0 + dx02 * m2 * mag02
		$vy0 = $vy0 + dy02 * m2 * mag02
		$vx2 = $vx2 - dx02 * m0 * mag02
		$vy2 = $vy2 - dy02 * m0 * mag02

		dx12 = $x2 - $x1
		dy12 = $y2 - $y1
		r12 = (dx12 * dx12 + dy12 * dy12 + eps).sqrt()
		mag12 = dt / (r12 * r12 * r12)
		$vx1 = $vx1 + dx12 * m2 * mag12
		$vy1 = $vy1 + dy12 * m2 * mag12
		$vx2 = $vx2 - dx12 * m1 * mag12
		$vy2 = $vy2 - dy12 * m1 * mag12

		$x0 = $x0 + dt * $vx0
		$y0 = $y0 + dt * $vy0
		$x1 = $x1 + dt * $vx1
		$y1 = $y1 + dt * $vy1
		$x2 = $x2 + dt * $vx2
		$y2 = $y2 + dt * $vy2
	}

	checksum_f = (($x0 + $y0 + $x1 + $y1 + $x2 + $y2) * 10000.0)
	checksum = match checksum_f.round_to_i64_try() {
		Ok(v) => v
		Err(_) => 0
	}
	Stdout.line!(checksum.to_str())
}
