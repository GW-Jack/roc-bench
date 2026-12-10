app [run!] { pf: platform "../../platform/main.roc" }

get_f64 : List(F64), U64 -> F64
get_f64 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 1.0 }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i| match List.get(xs, i) { Ok(v) => v, Err(_) => 65 }

gen_random_fasta : U64, List(U8), List(F64), U64, U64 -> (U64, U64)
gen_random_fasta = |n, syms, probs, seed_init, chk_init| {
	table_len = List.len(syms)
	var $seed = seed_init
	var $chk = chk_init
	var $i = 0.U64
	while $i < n {
		$seed = ($seed * 3877 + 29573) % 139968
		r = $seed.to_f64() / 139968.0
		var $j = 0.U64
		while $j + 1 < table_len and r >= get_f64(probs, $j) {
			$j = $j + 1
		}
		ch = get_u8(syms, $j).to_u64()
		$chk = $chk.times_wrap(131).plus_wrap(ch)
		$i = $i + 1
	}
	($seed, $chk)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 400000.U64 + extra * 1000

	# IUB nucleotide cumulative probabilities
	iub_syms : List(U8)
	iub_syms = [97, 99, 103, 116, 66, 68, 72, 75, 77, 78, 82, 83, 86, 87, 89]
	iub_probs = [0.27, 0.39, 0.51, 0.78, 0.80, 0.82, 0.84, 0.86, 0.88, 0.90, 0.92, 0.94, 0.96, 0.98, 1.00]

	# Homo sapiens cumulative probabilities
	homo_syms : List(U8)
	homo_syms = [97, 99, 103, 116]
	homo_probs = [0.3029549426680, 0.5009432431601, 0.6984903427055, 1.0000000000000]

	(seed1, chk1) = gen_random_fasta(3 * n, iub_syms, iub_probs, 42, 0)
	(seed2, chk2) = gen_random_fasta(5 * n, homo_syms, homo_probs, seed1, chk1)
	total = 8 * n
	"fasta=${total.to_str()}:${seed2.to_str()}:${chk2.to_str()}"
}
