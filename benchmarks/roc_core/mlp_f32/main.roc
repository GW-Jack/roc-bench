app [run!] { pf: platform "../../platform/main.roc" }

get_f32 : List(F32), U64 -> F32
get_f32 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0.0.F32
	}

set_f32 : List(F32), U64, F32 -> List(F32)
set_f32 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

init_weights : U64, U64 -> { w : List(F32), state : U64 }
init_weights = |count, s0| {
	var $w = List.with_capacity(count)
	var $s = s0
	var $i = 0.U64
	while $i < count {
		$s = $s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		r = (($s.shr_wrap(24)).bitwise_and(1023)).to_f32() / 1024.0.F32 - 0.5.F32
		$w = List.append($w, r * 0.25.F32)
		$i = $i + 1
	}
	{ w: $w, state: $s }
}

linear_relu : List(F32), List(F32), List(F32), List(F32), U64, U64, Bool -> List(F32)
linear_relu = |x, w, b, out_in, in_d, out_d, relu| {
	var $out = out_in
	var $o = 0.U64
	while $o < out_d {
		row = $o * in_d
		var $acc = get_f32(b, $o)
		var $k = 0.U64
		while $k < in_d {
			$acc = $acc + get_f32(w, row + $k) * get_f32(x, $k)
			$k = $k + 1
		}
		v = if relu and $acc < 0.0.F32 { 0.0.F32 } else { $acc }
		$out = set_f32($out, $o, v)
		$o = $o + 1
	}
	$out
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	batch = 4096.U64 + extra * 128
	d0 = 64.U64
	d1 = 128.U64
	d2 = 64.U64
	d3 = 16.U64

	r1 = init_weights(d1 * d0, 0x1122334455667789.U64)
	rb1 = init_weights(d1, r1.state)
	r2 = init_weights(d2 * d1, rb1.state)
	rb2 = init_weights(d2, r2.state)
	r3 = init_weights(d3 * d2, rb2.state)
	rb3 = init_weights(d3, r3.state)

	var $x = List.repeat(0.0.F32, d0)
	var $h1 = List.repeat(0.0.F32, d1)
	var $h2 = List.repeat(0.0.F32, d2)
	var $y = List.repeat(0.0.F32, d3)

	var $state = rb3.state.plus_wrap(extra * 7919)
	var $sum = 0.0.F32
	var $b = 0.U64
	while $b < batch {
		var $i = 0.U64
		while $i < d0 {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			v = (($state.shr_wrap(24)).bitwise_and(255)).to_f32() / 128.0.F32 - 1.0.F32
			$x = set_f32($x, $i, v)
			$i = $i + 1
		}
		$h1 = linear_relu($x, r1.w, rb1.w, $h1, d0, d1, True)
		$h2 = linear_relu($h1, r2.w, rb2.w, $h2, d1, d2, True)
		$y = linear_relu($h2, r3.w, rb3.w, $y, d2, d3, False)

		var $o = 0.U64
		while $o < d3 {
			$sum = $sum + get_f32($y, $o) * (($o + 1).to_f32())
			$o = $o + 1
		}
		$b = $b + 1
	}

	"mlp_f32=${$sum.to_str()}"
}
