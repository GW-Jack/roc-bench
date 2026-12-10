app [run!] { pf: platform "../../platform/main.roc" }

## Builtin Crypto.SHA256 + Crypto.BLAKE3 Merkle-tree & streaming digest benchmark.
## Exercises Roc's builtin crypto kernels (Crypto.SHA256.hash, Crypto.SHA256.Hasher,
## Crypto.BLAKE3.hash, Crypto.BLAKE3.Hasher, Digest.to_bytes, Digest.to_hex).

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

make_block : U64, U64 -> List(U8)
make_block = |seed0, n| {
	var $s = seed0
	var $out = List.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		$s = lcg_next($s)
		$out = List.append($out, ($s.shr_wrap(40)).to_u8_wrap())
		$i = $i + 1
	}
	$out
}

sha256_merkle_root : List(List(U8)) -> List(U8)
sha256_merkle_root = |leaves| {
	var $level = leaves
	while List.len($level) > 1 {
		n = List.len($level)
		var $next = List.with_capacity(n // 2)
		var $i = 0.U64
		while $i + 1 < n {
			left = List.get($level, $i) ?? []
			right = List.get($level, $i + 1) ?? []
			h = Crypto.SHA256.Hasher.empty()
				.write(left)
				.write(right)
				.finish()
				.to_bytes()
			$next = List.append($next, h)
			$i = $i + 2
		}
		$level = $next
	}
	List.get($level, 0) ?? []
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_leaves = 1024.U64
	rounds = 20.U64 + extra

	var $stream_sha = Crypto.SHA256.Hasher.empty()
	var $stream_b3 = Crypto.BLAKE3.Hasher.empty()
	var $r = 0.U64
	while $r < rounds {
		var $leaves = List.with_capacity(n_leaves)
		var $i = 0.U64
		while $i < n_leaves {
			seed = 0x13572468ace0bdf1.U64.plus_wrap($r.times_wrap(1000003)).plus_wrap($i.times_wrap(7919)).plus_wrap(extra * 131)
			blk = make_block(seed, 128)
			# Combine SHA-256 and BLAKE3 leaf hashes into 64-byte Merkle leaves
			s_dig = Crypto.SHA256.hash(blk).to_bytes()
			b_dig = Crypto.BLAKE3.hash(blk).to_bytes()
			$leaves = List.append($leaves, List.concat(s_dig, b_dig))
			$i = $i + 1
		}
		root = sha256_merkle_root($leaves)
		$stream_sha = $stream_sha.write(root)
		$stream_b3 = $stream_b3.write(root)
		$r = $r + 1
	}

	final_sha = $stream_sha.finish().to_hex()
	final_b3 = $stream_b3.finish().to_hex()
	"crypto_merkle=${rounds.to_str()}:${final_sha}:${final_b3}"
}
