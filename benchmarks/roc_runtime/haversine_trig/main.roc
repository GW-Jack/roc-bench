app [run!] { pf: platform "../../platform/main.roc" }

## Batch great-circle Haversine distance + forward azimuth + horizon tangent.
## Exercises Roc's pure-Zig transcendental float_math kernels:
## F64.sin, F64.cos, F64.tan, F64.asin, F64.atan2, F64.sqrt (plus F32.sin/cos).

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

u64_to_unit : U64 -> F64
u64_to_unit = |s| ((s.shr_wrap(11)).to_f64()) / 9007199254740992.0.F64

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 180000.U64 + extra * 10000

	deg_to_rad = 0.017453292519943295.F64
	earth_r = 6371.0088.F64

	var $rng = 0x243f6a8885a308d3.U64.plus_wrap(extra * 1315423911)
	var $total_km = 0.0.F64
	var $bearing_sum = 0.0.F64
	var $tan_sum = 0.0.F64

	var $i = 0.U64
	while $i < n {
		$rng = lcg_next($rng)
		lat1 = (u64_to_unit($rng) * 160.0 - 80.0) * deg_to_rad
		$rng = lcg_next($rng)
		lon1 = (u64_to_unit($rng) * 360.0 - 180.0) * deg_to_rad
		$rng = lcg_next($rng)
		lat2 = (u64_to_unit($rng) * 160.0 - 80.0) * deg_to_rad
		$rng = lcg_next($rng)
		lon2 = (u64_to_unit($rng) * 360.0 - 180.0) * deg_to_rad

		dlat = lat2 - lat1
		dlon = lon2 - lon1
		sdlat = F64.sin(dlat * 0.5)
		sdlon = F64.sin(dlon * 0.5)
		c1 = F64.cos(lat1)
		c2 = F64.cos(lat2)

		a0 = sdlat * sdlat + c1 * c2 * sdlon * sdlon
		a = if a0 > 1.0 { 1.0 } else if a0 < 0.0 { 0.0 } else { a0 }
		dist = 2.0 * earth_r * F64.asin(F64.sqrt(a))
		$total_km = $total_km + dist

		y = F64.sin(dlon) * c2
		x = c1 * F64.sin(lat2) - F64.sin(lat1) * c2 * F64.cos(dlon)
		$bearing_sum = $bearing_sum + F64.atan2({ y, x })

		# Small-angle tangent term (bounded away from pi/2)
		$tan_sum = $tan_sum + F64.tan(dlat * 0.25)

		$i = $i + 1
	}

	avg_km = $total_km / n.to_f64()
	avg_brg = $bearing_sum / n.to_f64()
	avg_tan = $tan_sum / n.to_f64()
	combined = avg_km + avg_brg * 1000.0 + avg_tan * 10000.0
	"haversine_trig:${n.to_str()}=${combined.to_str()}"
}
