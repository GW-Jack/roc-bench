app [run!] { pf: platform "../../platform/main.roc" }

State : { x : F64, y : F64, z : F64 }

deriv : State -> State
deriv = |s| {
	sigma = 10.0
	rho = 28.0
	beta = 8.0 / 3.0
	{
		x: sigma * (s.y - s.x),
		y: s.x * (rho - s.z) - s.y,
		z: s.x * s.y - beta * s.z,
	}
}

rk4_step : State, F64 -> State
rk4_step = |s, dt| {
	half = dt * 0.5
	k1 = deriv(s)
	k2 = deriv({ x: s.x + half * k1.x, y: s.y + half * k1.y, z: s.z + half * k1.z })
	k3 = deriv({ x: s.x + half * k2.x, y: s.y + half * k2.y, z: s.z + half * k2.z })
	k4 = deriv({ x: s.x + dt * k3.x, y: s.y + dt * k3.y, z: s.z + dt * k3.z })
	c = dt / 6.0
	{
		x: s.x + c * (k1.x + 2.0 * k2.x + 2.0 * k3.x + k4.x),
		y: s.y + c * (k1.y + 2.0 * k2.y + 2.0 * k3.y + k4.y),
		z: s.z + c * (k1.z + 2.0 * k2.z + 2.0 * k3.z + k4.z),
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	trajs = 4000.U64 + extra * 100
	steps = 500.U64
	dt = 0.002

	var $sum = 0.0
	var $i = 0.U64
	while $i < trajs {
		fi = $i.to_f64() / trajs.to_f64()
		var $s = { x: 1.0 + fi * 2.0, y: 1.0 - fi * 1.5, z: 1.0 + fi * 3.0 }
		var $t = 0.U64
		while $t < steps {
			$s = rk4_step($s, dt)
			$t = $t + 1
		}
		$sum = $sum + $s.x * 0.7 + $s.y * 0.5 + $s.z * 0.3
		$i = $i + 1
	}

	"rk4_ode=${$sum.to_str()}"
}
