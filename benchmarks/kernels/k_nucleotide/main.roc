app [run!] { pf: platform "../../platform/main.roc" }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

count_kmer : List(U8), U64, U64, U64 -> { target : U64, uniq : U64 }
count_kmer = |seq, n, k, query| {
	mask = (1.U64.shl_wrap((2 * k).to_u8_wrap())) - 1
	cap = if k <= 4 { 256.U64 } else if k <= 6 { 4096.U64 } else { 262144.U64 }
	var $tbl = Dict.with_capacity(cap)
	var $uniq = 0.U64
	var $key = 0.U64
	var $i = 0.U64
	while $i < n {
		base = get_u8(seq, $i).to_u64()
		$key = ($key.shl_wrap(2).bitwise_or(base)).bitwise_and(mask)
		if $i + 1 >= k {
			prev = match Dict.get($tbl, $key) {
				Ok(v) => v
				Err(_) => {
					$uniq = $uniq + 1
					0.U64
				}
			}
			$tbl = Dict.insert($tbl, $key, prev + 1)
		}
		$i = $i + 1
	}
	target = match Dict.get($tbl, query) {
		Ok(v) => v
		Err(_) => 0.U64
	}
	{ target, uniq: $uniq }
}

pack_str : List(U8) -> U64
pack_str = |bases| {
	var $acc = 0.U64
	var $i = 0.U64
	n = List.len(bases)
	while $i < n {
		$acc = $acc.shl_wrap(2).bitwise_or(get_u8(bases, $i).to_u64())
		$i = $i + 1
	}
	$acc
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 250000.U64 + extra * 5000

	# Generate biased DNA sequence: 0=A (30%), 1=C (20%), 2=G (20%), 3=T (30%)
	var $seq = List.with_capacity(n)
	var $state = 0x1337beefcafe0001.U64.plus_wrap(extra * 9973)
	var $i = 0.U64
	while $i < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		r = ($state.shr_wrap(24)) % 100
		b = if r < 30 { 0.U8 } else if r < 50 { 1.U8 } else if r < 70 { 2.U8 } else { 3.U8 }
		$seq = List.append($seq, b)
		$i = $i + 1
	}

	r1 = count_kmer($seq, n, 1, pack_str([0]))
	r2 = count_kmer($seq, n, 2, pack_str([1, 2]))
	r3 = count_kmer($seq, n, 3, pack_str([2, 2, 3]))
	r4 = count_kmer($seq, n, 4, pack_str([2, 2, 3, 0]))
	r6 = count_kmer($seq, n, 6, pack_str([2, 2, 3, 0, 3, 3]))
	r10 = count_kmer($seq, n, 10, pack_str([2, 2, 3, 0, 3, 3, 3, 3, 0, 0]))

	"k_nucleotide=${n.to_str()}:${r1.target.to_str()}:${r2.target.to_str()}:${r3.target.to_str()}:${r4.target.to_str()}:${r6.target.to_str()}:${r10.target.to_str()}:${r10.uniq.to_str()}"
}
