app [run!] { pf: platform "../../platform/main.roc" }

## Out-of-order mixed-size heap allocation/retention/eviction churn.
## Maintains a 1024-slot table of variable-size List(U8) payloads across 6 size classes
## (16B, 48B, 128B, 512B, 2048B, 4096B) with pseudo-random replacement and reads.
## Stresses allocator size-class fragmentation, ARC decref on nested List(List(U8)), and RSS.

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

size_for_class : U64 -> U64
size_for_class = |cls| {
	if cls == 0 {
		16
	} else if cls == 1 {
		48
	} else if cls == 2 {
		128
	} else if cls == 3 {
		512
	} else if cls == 4 {
		2048
	} else {
		4096
	}
}

make_payload : U64, U64 -> List(U8)
make_payload = |len, seed| {
	var $buf = List.repeat((seed.shr_wrap(24)).to_u8_wrap(), len)
	# Stamp header & tail bytes so contents are input-dependent
	$buf = List.set($buf, 0, (seed.shr_wrap(8)).to_u8_wrap()) ?? $buf
	$buf = List.set($buf, len - 1, (seed.shr_wrap(16)).to_u8_wrap()) ?? $buf
	$buf = List.set($buf, len // 2, (seed.shr_wrap(32)).to_u8_wrap()) ?? $buf
	$buf
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	slots = 1024.U64
	ops = 160000.U64 + extra * 4000

	var $table = List.with_capacity(slots)
	var $i = 0.U64
	while $i < slots {
		$table = List.append($table, [])
		$i = $i + 1
	}

	var $rng = 0x76543210fedcba99.U64.plus_wrap(extra * 4093)
	var $live_bytes = 0.U64
	var $alloc_bytes = 0.U64
	var $chk = 0.U64

	var $op = 0.U64
	while $op < ops {
		$rng = lcg_next($rng)
		slot = ($rng.shr_wrap(16)) % slots
		action = ($rng.shr_wrap(28)) % 10

		old_len = List.len(List.get($table, slot) ?? [])
		if action < 7 {
			# Allocate a new mixed-size payload and replace the slot out-of-order
			cls = ($rng.shr_wrap(36)) % 6
			sz = size_for_class(cls)
			payload = make_payload(sz, $rng)
			$table = List.set($table, slot, payload) ?? $table
			$live_bytes = ($live_bytes + sz) - old_len
			$alloc_bytes = $alloc_bytes + sz
		} else if action == 7 {
			# Evict slot to empty list
			if old_len > 0 {
				$table = List.set($table, slot, []) ?? $table
				$live_bytes = $live_bytes - old_len
			}
		} else {
			# Read and checksum live payload
			cur = List.get($table, slot) ?? []
			clen = List.len(cur)
			if clen > 0 {
				b0 = (List.get(cur, 0) ?? 0).to_u64()
				bm = (List.get(cur, clen // 2) ?? 0).to_u64()
				bl = (List.get(cur, clen - 1) ?? 0).to_u64()
				$chk = $chk.times_wrap(131).plus_wrap(b0).plus_wrap(bm.shl_wrap(8)).plus_wrap(bl.shl_wrap(16))
			}
		}
		$op = $op + 1
	}

	"mixed_heap_churn=${ops.to_str()}:${$live_bytes.to_str()}:${$alloc_bytes.to_str()}:${$chk.to_str()}"
}
