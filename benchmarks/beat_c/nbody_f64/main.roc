app [run!] { pf: platform "../../platform/main.roc" }
set_f64 : List(F64), U64, F64 -> List(F64)
set_f64 = |xs, i, v| match List.set(xs, i, v) { Ok(n) => n, Err(_) => xs }
get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 0.0 }
run! : Str => Str
run! = |input| {
	n_extra = Str.count_utf8_bytes(input)
	pi = 3.141592653589793
	solar_mass = 4.0 * pi * pi
	days_per_year = 365.24
	var $x = [0.0, 4.84143144246472090, 8.34336671824457987, 12.8943695621391310, 15.3796971148509165]
	var $y = [0.0, -1.16032004402742839, 4.12479856412430479, -15.1111514016986312, -25.9193146099879641]
	var $z = [0.0, -0.103622044471123109, -0.403523417114321381, -0.223307578892655734, 0.179258772950371181]
	var $vx = [0.0, 1.66007664274403694e-3 * days_per_year, -2.76742510726862411e-3 * days_per_year, 2.96460137564761618e-3 * days_per_year, 2.68067772490389322e-3 * days_per_year]
	var $vy = [0.0, 7.69901118419740425e-3 * days_per_year, 4.99852801234917238e-3 * days_per_year, 2.37847173959480950e-3 * days_per_year, 1.62824170038242295e-3 * days_per_year]
	var $vz = [0.0, -6.90460016972063023e-5 * days_per_year, 2.30417297573763929e-5 * days_per_year, -2.96589568540237556e-5 * days_per_year, -9.51592254519715870e-5 * days_per_year]
	mass = [solar_mass, 9.54791938424326609e-4 * solar_mass, 2.85885980666130812e-4 * solar_mass, 4.36624404335156298e-5 * solar_mass, 5.15138902046611451e-5 * solar_mass]
	var $px = 0.0
	var $py = 0.0
	var $pz = 0.0
	var $k = 0.U64
	while $k < 5 {
		m = get_f64(mass, $k)
		$px = $px + get_f64($vx, $k) * m
		$py = $py + get_f64($vy, $k) * m
		$pz = $pz + get_f64($vz, $k) * m
		$k = $k + 1
	}
	$vx = set_f64($vx, 0, -$px / solar_mass)
	$vy = set_f64($vy, 0, -$py / solar_mass)
	$vz = set_f64($vz, 0, -$pz / solar_mass)
	dt = 0.01
	steps = 1000000.U64 + n_extra
	var $step = 0.U64
	while $step < steps {
		var $i = 0.U64
		while $i < 5 {
			xi = get_f64($x, $i)
			yi = get_f64($y, $i)
			zi = get_f64($z, $i)
			mi = get_f64(mass, $i)
			var $vxi = get_f64($vx, $i)
			var $vyi = get_f64($vy, $i)
			var $vzi = get_f64($vz, $i)
			var $j = $i + 1
			while $j < 5 {
				dx = xi - get_f64($x, $j)
				dy = yi - get_f64($y, $j)
				dz = zi - get_f64($z, $j)
				d2 = dx * dx + dy * dy + dz * dz
				dist = F64.sqrt(d2)
				mag = dt / (d2 * dist)
				mj = get_f64(mass, $j)
				$vxi = $vxi - dx * mj * mag
				$vyi = $vyi - dy * mj * mag
				$vzi = $vzi - dz * mj * mag
				$vx = set_f64($vx, $j, get_f64($vx, $j) + dx * mi * mag)
				$vy = set_f64($vy, $j, get_f64($vy, $j) + dy * mi * mag)
				$vz = set_f64($vz, $j, get_f64($vz, $j) + dz * mi * mag)
				$j = $j + 1
			}
			$vx = set_f64($vx, $i, $vxi)
			$vy = set_f64($vy, $i, $vyi)
			$vz = set_f64($vz, $i, $vzi)
			$i = $i + 1
		}
		var $u = 0.U64
		while $u < 5 {
			$x = set_f64($x, $u, get_f64($x, $u) + dt * get_f64($vx, $u))
			$y = set_f64($y, $u, get_f64($y, $u) + dt * get_f64($vy, $u))
			$z = set_f64($z, $u, get_f64($z, $u) + dt * get_f64($vz, $u))
			$u = $u + 1
		}
		$step = $step + 1
	}
	var $e = 0.0
	var $a = 0.U64
	while $a < 5 {
		vxa = get_f64($vx, $a)
		vya = get_f64($vy, $a)
		vza = get_f64($vz, $a)
		ma = get_f64(mass, $a)
		$e = $e + 0.5 * ma * (vxa * vxa + vya * vya + vza * vza)
		var $b = $a + 1
		while $b < 5 {
			dx = get_f64($x, $a) - get_f64($x, $b)
			dy = get_f64($y, $a) - get_f64($y, $b)
			dz = get_f64($z, $a) - get_f64($z, $b)
			$e = $e - (ma * get_f64(mass, $b)) / F64.sqrt(dx * dx + dy * dy + dz * dz)
			$b = $b + 1
		}
		$a = $a + 1
	}
	scaled = ($e * 1000000.0)
	"nbody=${scaled.to_str()}"
}
