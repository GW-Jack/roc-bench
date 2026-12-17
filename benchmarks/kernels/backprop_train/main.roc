app [run!] { pf: platform "../../platform/main.roc" }

## Full 2-layer neural network training (forward pass + backward gradient propagation +
## SGD with momentum weight updates), inspired by llvm-test-suite Rodinia/backprop.
## Uses smooth algebraic softsign activation y = x / (1 + |x|), dy/dx = 1 / (1 + |x|)^2.

get_f32 : List(F32), U64 -> F32
get_f32 = |xs, i| List.get(xs, i) ?? 0.0.F32

softsign : F32 -> F32
softsign = |x| {
	ax = if x < 0.0.F32 { 0.0.F32 - x } else { x }
	x / (1.0.F32 + ax)
}

softsign_grad_from_pre : F32 -> F32
softsign_grad_from_pre = |x| {
	ax = if x < 0.0.F32 { 0.0.F32 - x } else { x }
	d = 1.0.F32 + ax
	1.0.F32 / (d * d)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	d_in = 64.U64
	d_hid = 64.U64
	d_out = 16.U64
	n_samples = 64.U64
	epochs = 100.U64 + extra * 4

	lr = 0.015.F32
	mom = 0.85.F32

	# Deterministic initialization of weights, momentum buffers, inputs, and targets
	var $rng = 0x9e3779b97f4a7c15.U64.plus_wrap(extra * 65521)
	var $w1 = List.with_capacity(d_in * d_hid)
	var $v1 = List.repeat(0.0.F32, d_in * d_hid)
	var $i = 0.U64
	while $i < d_in * d_hid {
		$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		$w1 = List.append($w1, ((($rng.shr_wrap(24)) % 2001).to_f32() - 1000.0.F32) * 0.0004.F32)
		$i = $i + 1
	}

	var $w2 = List.with_capacity(d_hid * d_out)
	var $v2 = List.repeat(0.0.F32, d_hid * d_out)
	var $j = 0.U64
	while $j < d_hid * d_out {
		$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		$w2 = List.append($w2, ((($rng.shr_wrap(24)) % 2001).to_f32() - 1000.0.F32) * 0.0004.F32)
		$j = $j + 1
	}

	var $xs = List.with_capacity(n_samples * d_in)
	var $ys = List.with_capacity(n_samples * d_out)
	var $s = 0.U64
	while $s < n_samples {
		var $k = 0.U64
		while $k < d_in {
			$rng = $rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			$xs = List.append($xs, ((($rng.shr_wrap(24)) % 2001).to_f32() - 1000.0.F32) * 0.001.F32)
			$k = $k + 1
		}
		var $o = 0.U64
		while $o < d_out {
			target = if ($s % d_out) == $o { 0.8.F32 } else { -0.2.F32 }
			$ys = List.append($ys, target)
			$o = $o + 1
		}
		$s = $s + 1
	}

	var $pre1 = List.repeat(0.0.F32, d_hid)
	var $act1 = List.repeat(0.0.F32, d_hid)
	var $out_err = List.repeat(0.0.F32, d_out)
	var $hid_err = List.repeat(0.0.F32, d_hid)
	var $loss_sum = 0.0.F64

	var $ep = 0.U64
	while $ep < epochs {
		var $ep_loss = 0.0.F64
		var $si = 0.U64
		while $si < n_samples {
			xbase = $si * d_in
			ybase = $si * d_out

			# Forward layer 1: pre1[h] = sum_k x[k] * w1[h*d_in + k]
			var $h = 0.U64
			while $h < d_hid {
				wrow = $h * d_in
				var $acc = 0.0.F32
				var $k = 0.U64
				while $k < d_in {
					$acc = $acc + get_f32($xs, xbase + $k) * get_f32($w1, wrow + $k)
					$k = $k + 1
				}
				$pre1 = List.set($pre1, $h, $acc) ?? $pre1
				$act1 = List.set($act1, $h, softsign($acc)) ?? $act1
				$h = $h + 1
			}

			# Forward layer 2 + output error
			var $o = 0.U64
			while $o < d_out {
				wrow = $o * d_hid
				var $acc = 0.0.F32
				var $hh = 0.U64
				while $hh < d_hid {
					$acc = $acc + get_f32($act1, $hh) * get_f32($w2, wrow + $hh)
					$hh = $hh + 1
				}
				pred = softsign($acc)
				diff = pred - get_f32($ys, ybase + $o)
				$ep_loss = $ep_loss + (diff * diff).to_f64()
				$out_err = List.set($out_err, $o, diff * softsign_grad_from_pre($acc)) ?? $out_err
				$o = $o + 1
			}

			# Backward to hidden layer
			var $bh = 0.U64
			while $bh < d_hid {
				var $g = 0.0.F32
				var $bo = 0.U64
				while $bo < d_out {
					$g = $g + get_f32($out_err, $bo) * get_f32($w2, $bo * d_hid + $bh)
					$bo = $bo + 1
				}
				$hid_err = List.set($hid_err, $bh, $g * softsign_grad_from_pre(get_f32($pre1, $bh))) ?? $hid_err
				$bh = $bh + 1
			}

			# SGD + momentum update for w2
			var $u2o = 0.U64
			while $u2o < d_out {
				eo = get_f32($out_err, $u2o)
				wrow = $u2o * d_hid
				var $u2h = 0.U64
				while $u2h < d_hid {
					idx = wrow + $u2h
					vel = mom * get_f32($v2, idx) - lr * eo * get_f32($act1, $u2h)
					$v2 = List.set($v2, idx, vel) ?? $v2
					$w2 = List.set($w2, idx, get_f32($w2, idx) + vel) ?? $w2
					$u2h = $u2h + 1
				}
				$u2o = $u2o + 1
			}

			# SGD + momentum update for w1
			var $u1h = 0.U64
			while $u1h < d_hid {
				eh = get_f32($hid_err, $u1h)
				wrow = $u1h * d_in
				var $u1k = 0.U64
				while $u1k < d_in {
					idx = wrow + $u1k
					vel = mom * get_f32($v1, idx) - lr * eh * get_f32($xs, xbase + $u1k)
					$v1 = List.set($v1, idx, vel) ?? $v1
					$w1 = List.set($w1, idx, get_f32($w1, idx) + vel) ?? $w1
					$u1k = $u1k + 1
				}
				$u1h = $u1h + 1
			}

			$si = $si + 1
		}
		$loss_sum = $loss_sum + $ep_loss / n_samples.to_f64()
		$ep = $ep + 1
	}

	"backprop_train:${epochs.to_str()}:${n_samples.to_str()}=${$loss_sum.to_str()}"
}
