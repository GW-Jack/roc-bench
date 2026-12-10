app [run!] { pf: platform "../../platform/main.roc" }

## Scientific & financial CSV parsing + formatting benchmark.
## Exercises Roc's decimal_parse.zig (F64.from_str, Dec.from_str) and
## floatToStrBytes / Dec.to_str (F64.to_str, Dec.to_str) in a realistic ETL loop.

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

pad4 : U64 -> Str
pad4 = |v| {
	s = v.to_str()
	n = Str.count_utf8_bytes(s)
	if n == 1 {
		Str.concat("000", s)
	} else if n == 2 {
		Str.concat("00", s)
	} else if n == 3 {
		Str.concat("0", s)
	} else {
		s
	}
}

make_csv_row : U64 -> Str
make_csv_row = |s| {
	neg = (s % 5) == 0
	sign = if neg { "-" } else { "" }
	p_int = (s.shr_wrap(8)) % 5000
	p_frac = (s.shr_wrap(20)) % 10000
	q_int = 1 + ((s.shr_wrap(32)) % 250)
	q_frac = (s.shr_wrap(40)) % 10000
	w_frac = 1000 + ((s.shr_wrap(52)) % 9000)

	c1 = Str.concat(sign, Str.concat(p_int.to_str(), Str.concat(".", pad4(p_frac))))
	c2 = Str.concat(q_int.to_str(), Str.concat(".", pad4(q_frac)))
	c3 = Str.concat("0.", pad4(w_frac))
	Str.concat(c1, Str.concat(",", Str.concat(c2, Str.concat(",", c3))))
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	rows = 80000.U64 + extra * 2500

	var $rng = 0x85ebca6b9e3779b9.U64.plus_wrap(extra * 65537)
	var $f64_acc = 0.0.F64
	var $dec_acc = 0.0.Dec
	var $fmt_count = 0.U64
	var $parsed_ok = 0.U64

	var $i = 0.U64
	while $i < rows {
		$rng = lcg_next($rng)
		line = make_csv_row($rng)

		match Str.split_first(line, ",") {
			Ok(p1) => match Str.split_first(p1.after, ",") {
				Ok(p2) => {
					price = Dec.from_str(p1.before) ?? 0.0.Dec
					qty = F64.from_str(p2.before) ?? 0.0.F64
					weight = F64.from_str(p2.after) ?? 0.0.F64
					$dec_acc = $dec_acc + price
					$f64_acc = $f64_acc + qty * weight
					$parsed_ok = $parsed_ok + 1

					if ($i % 8) == 0 {
						s_f = ($f64_acc / (($i + 1).to_f64())).to_str()
						s_d = price.to_str()
						if Str.count_utf8_bytes(s_f) > 0 and Str.count_utf8_bytes(s_d) > 0 {
							$fmt_count = $fmt_count + 1
						}
					}
				}
				Err(_) => {}
			}
			Err(_) => {}
		}
		$i = $i + 1
	}

	avg_f64 = $f64_acc / rows.to_f64()
	"float_csv_serde:${rows.to_str()}:${$parsed_ok.to_str()}:${$fmt_count.to_str()}:${$dec_acc.to_str()}=${avg_f64.to_str()}"
}
