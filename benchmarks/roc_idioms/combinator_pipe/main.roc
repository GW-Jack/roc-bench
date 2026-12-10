app [run!] { pf: platform "../../platform/main.roc" }

make_affine : I64, I64 -> (I64 -> I64)
make_affine = |a, b| |x| x.times_wrap(a).plus_wrap(b)

make_clamp : I64, I64 -> (I64 -> I64)
make_clamp = |lo, hi| |x| if x < lo { lo } else if x > hi { hi } else { x }

make_xor_mix : I64, I64 -> (I64 -> I64)
make_xor_mix = |mask, shift| |x| {
	u = x.to_u64_wrap()
	m = mask.to_u64_wrap()
	s = (shift.to_u64_wrap() % 16).to_u8_wrap()
	u.bitwise_xor(u.shr_wrap(s)).bitwise_xor(m).to_i64_wrap()
}

make_piecewise : I64, I64, I64 -> (I64 -> I64)
make_piecewise = |thresh, gain, bias| |x|
	if x >= thresh {
		x.times_wrap(gain).plus_wrap(bias)
	} else {
		x.plus_wrap(bias)
	}

get_fn : List(I64 -> I64), U64 -> (I64 -> I64)
get_fn = |fns, i|
	match List.get(fns, i) {
		Ok(f) => f
		Err(_) => |x| x
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 2000000.U64 + extra * 50000

	# Heterogeneous runtime list of capturing closures (erased callables!)
	var $stages = List.with_capacity(12)
	var $k = 0.U64
	while $k < 12 {
		ki = $k.to_i64_wrap()
		f : I64 -> I64
		f = if $k % 4 == 0 {
			make_affine(ki + 3, ki * 17 - 5)
		} else if $k % 4 == 1 {
			make_clamp(-50000 - ki * 1000, 50000 + ki * 1000)
		} else if $k % 4 == 2 {
			make_xor_mix(0x5a5a + ki * 131, ki + 3)
		} else {
			make_piecewise(ki * 200 - 500, 2, ki * 11 + 7)
		}
		$stages = List.append($stages, f)
		$k = $k + 1
	}

	num_stages = List.len($stages)
	var $sum = 0.I64
	var $chk = 0.U64
	var $i = 0.U64
	while $i < n {
		var $v = ($i.to_i64_wrap() * 13 - 200000)
		var $s = 0.U64
		while $s < num_stages {
			stage = get_fn($stages, $s)
			$v = stage($v)
			$s = $s + 1
		}
		$sum = $sum.plus_wrap($v)
		$chk = $chk.times_wrap(131).plus_wrap($v.to_u64_wrap())
		$i = $i + 1
	}

	"combinator_pipe=${n.to_str()}:${$sum.to_str()}:${$chk.to_str()}"
}
