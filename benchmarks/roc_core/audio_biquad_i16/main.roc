app [run!] { pf: platform "../../platform/main.roc" }

## Narrow signed/unsigned integer DSP + quantized inference kernel.
## Exercises I16 (PCM fixed-point biquad/FIR audio filter), I8 (quantized
## 512x512 GEMV dot-products), and U16 (frame packing & CRC-16/CCITT checksum).

clamp_i16 : I32 -> I16
clamp_i16 = |v| {
	if v > 32767 {
		32767.I16
	} else if v < -32768 {
		-32768.I16
	} else {
		v.to_i16_wrap()
	}
}

# Stage 1: Fixed-point Q14 IIR biquad filter on List(I16) PCM samples
run_biquad_i16 : U64, U64 -> (I64, U16)
run_biquad_i16 = |samples, seed| {
	var $s = seed
	var $pcm = List.with_capacity(samples)
	var $i = 0.U64
	while $i < samples {
		$s = $s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		sample = (($s.shr_wrap(32) % 40001).to_i32_wrap()) - 20000
		$pcm = List.append($pcm, sample.to_i16_wrap())
		$i = $i + 1
	}

	# Fixed-point Q14 low-pass biquad coefficients (div by 16384 via arithmetic shift)
	b0 = 2048.I32
	b1 = 4096.I32
	b2 = 2048.I32
	a1 = -9830.I32
	a2 = 1638.I32

	var $x1 = 0.I32
	var $x2 = 0.I32
	var $y1 = 0.I32
	var $y2 = 0.I32
	var $energy = 0.I64
	var $crc = 0xFFFF.U16

	var $j = 0.U64
	while $j < samples {
		x0 = (List.get($pcm, $j) ?? 0.I16).to_i32()
		acc = b0 * x0 + b1 * $x1 + b2 * $x2 - a1 * $y1 - a2 * $y2
		y0_raw = acc.shr_wrap(14)
		out_sample = clamp_i16(y0_raw)
		y0 = out_sample.to_i32()
		$x2 = $x1
		$x1 = x0
		$y2 = $y1
		$y1 = y0

		$energy = $energy + (y0.to_i64())
		# U16 mixing checksum
		u = out_sample.to_u16_wrap()
		$crc = $crc.times_wrap(33.U16).bitwise_xor(u).plus_wrap(17.U16)
		$j = $j + 1
	}
	($energy, $crc)
}

# Stage 2: Quantized I8 matrix-vector multiply (rows x cols, repeated iters)
run_qgemv_i8 : U64, U64, U64 -> I64
run_qgemv_i8 = |dim, iters, seed| {
	total = dim * dim
	var $s = seed
	var $weights = List.with_capacity(total)
	var $i = 0.U64
	while $i < total {
		$s = $s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		w = (($s.shr_wrap(40) % 255).to_i32_wrap()) - 127
		$weights = List.append($weights, w.to_i8_wrap())
		$i = $i + 1
	}

	var $act = List.with_capacity(dim)
	var $k = 0.U64
	while $k < dim {
		$s = $s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		a = (($s.shr_wrap(40) % 255).to_i32_wrap()) - 127
		$act = List.append($act, a.to_i8_wrap())
		$k = $k + 1
	}

	var $acc_all = 0.I64
	var $it = 0.U64
	while $it < iters {
		var $next_act = List.with_capacity(dim)
		var $r = 0.U64
		while $r < dim {
			base = $r * dim
			var $dot = 0.I32
			var $c = 0.U64
			while $c < dim {
				wv = (List.get($weights, base + $c) ?? 0.I8).to_i32()
				av = (List.get($act, $c) ?? 0.I8).to_i32()
				$dot = $dot + wv * av
				$c = $c + 1
			}
			$acc_all = $acc_all + $dot.to_i64()
			q = ($dot.shr_wrap(9))
			qc = if q > 127 { 127.I8 } else if q < -127 { -127.I8 } else { q.to_i8_wrap() }
			$next_act = List.append($next_act, qc)
			$r = $r + 1
		}
		$act = $next_act
		$it = $it + 1
	}
	$acc_all
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	samples = 1572864.U64 + extra * 32768
	dim = 384.U64
	iters = 432.U64 + extra * 16

	(energy, crc) = run_biquad_i16(samples, 0x1122334455667789.U64.plus_wrap(extra * 101))
	qsum = run_qgemv_i8(dim, iters, 0x9988776655443321.U64.plus_wrap(extra * 211))

	"audio_biquad_i16=${samples.to_str()}:${iters.to_str()}:${energy.to_str()}:${crc.to_str()}:${qsum.to_str()}"
}
