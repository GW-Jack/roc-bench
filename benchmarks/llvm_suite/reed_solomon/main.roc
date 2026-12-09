app [run!] { pf: platform "../../platform/main.roc" }

get_u64 : List(U64), U64 -> U64
get_u64 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

set_u64 : List(U64), U64, U64 -> List(U64)
set_u64 = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

gf_mul : List(U64), List(U64), U64, U64 -> U64
gf_mul = |gf_exp, gf_log, a, b|
	if a == 0 or b == 0 {
		0
	} else {
		get_u64(gf_exp, get_u64(gf_log, a) + get_u64(gf_log, b))
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	blocks = 5000.U64 + extra * 100
	data_len = 223.U64
	nsym = 32.U64
	cw_len = data_len + nsym

	# Build GF(2^8) exp/log tables for primitive polynomial 0x11d
	var $gf_exp = List.repeat(0.U64, 512)
	var $gf_log = List.repeat(0.U64, 256)
	var $x = 1.U64
	var $i = 0.U64
	while $i < 255 {
		$gf_exp = set_u64($gf_exp, $i, $x)
		$gf_exp = set_u64($gf_exp, $i + 255, $x)
		$gf_log = set_u64($gf_log, $x, $i)
		$x = $x.shl_wrap(1)
		if $x.bitwise_and(256) != 0 {
			$x = $x.bitwise_xor(285)
		}
		$i = $i + 1
	}
	$gf_exp = set_u64($gf_exp, 510, get_u64($gf_exp, 0))
	$gf_exp = set_u64($gf_exp, 511, get_u64($gf_exp, 1))

	# Build RS(255, 223) generator polynomial of degree 32: prod_{r=0..31} (x - alpha^r)
	# gen[0] is leading coeff (1), gen[nsym] is constant term
	var $gen = List.repeat(0.U64, nsym + 1)
	$gen = set_u64($gen, 0, 1)
	var $deg = 0.U64
	while $deg < nsym {
		root = get_u64($gf_exp, $deg)
		var $k = $deg + 1
		while $k > 0 {
			prev = get_u64($gen, $k - 1)
			cur = get_u64($gen, $k)
			$gen = set_u64($gen, $k, cur.bitwise_xor(gf_mul($gf_exp, $gf_log, prev, root)))
			$k = $k - 1
		}
		$deg = $deg + 1
	}

	var $cw = List.repeat(0.U64, cw_len)
	var $parity = List.repeat(0.U64, nsym)
	var $state = 0x123456789abcdef1.U64.plus_wrap(extra * 65537)
	var $chk = 0.U64
	var $bad_syndromes = 0.U64

	var $b = 0.U64
	while $b < blocks {
		# Reset parity
		var $p = 0.U64
		while $p < nsym {
			$parity = set_u64($parity, $p, 0)
			$p = $p + 1
		}

		# Generate message bytes and update LFSR parity register
		var $m = 0.U64
		while $m < data_len {
			$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
			byte = ($state.shr_wrap(24)).bitwise_and(255)
			$cw = set_u64($cw, $m, byte)
			fb = byte.bitwise_xor(get_u64($parity, 0))
			if fb != 0 {
				var $j = 0.U64
				while $j < nsym - 1 {
					next_p = get_u64($parity, $j + 1)
					term = gf_mul($gf_exp, $gf_log, fb, get_u64($gen, $j + 1))
					$parity = set_u64($parity, $j, next_p.bitwise_xor(term))
					$j = $j + 1
				}
				$parity = set_u64($parity, nsym - 1, gf_mul($gf_exp, $gf_log, fb, get_u64($gen, nsym)))
			} else {
				var $j = 0.U64
				while $j < nsym - 1 {
					$parity = set_u64($parity, $j, get_u64($parity, $j + 1))
					$j = $j + 1
				}
				$parity = set_u64($parity, nsym - 1, 0)
			}
			$m = $m + 1
		}

		# Copy parity into codeword tail and hash
		var $t = 0.U64
		while $t < nsym {
			pv = get_u64($parity, $t)
			$cw = set_u64($cw, data_len + $t, pv)
			$chk = $chk.times_wrap(131).plus_wrap(pv)
			$t = $t + 1
		}

		# Verify all 32 syndromes via Horner evaluation
		var $s = 0.U64
		while $s < nsym {
			alpha = get_u64($gf_exp, $s)
			var $acc = 0.U64
			var $idx = 0.U64
			while $idx < cw_len {
				$acc = gf_mul($gf_exp, $gf_log, $acc, alpha).bitwise_xor(get_u64($cw, $idx))
				$idx = $idx + 1
			}
			if $acc != 0 {
				$bad_syndromes = $bad_syndromes + 1
			}
			$s = $s + 1
		}

		$b = $b + 1
	}

	"reed_solomon=${blocks.to_str()}:${$bad_syndromes.to_str()}:${$chk.to_str()}"
}
