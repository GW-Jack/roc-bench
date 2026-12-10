app [run!] { pf: platform "../../platform/main.roc" }

## Bounded FIFO/ring eviction cache + hot-key Set tracker.
## Exercises Dict.remove, Dict.insert, Dict.get, Set.insert, Set.remove,
## Set.contains, and Set.len under heavy delete/tombstone/rehash churn.

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	ops = 160000.U64 + extra * 5000
	cap = 2048.U64

	var $cache = Dict.with_capacity(cap * 2)
	var $hot = Set.empty()
	var $ring = List.repeat(0.U64, cap)
	var $ring_used = List.repeat(0.U8, cap)
	var $head = 0.U64

	var $rng = 0x517cc1b727220a95.U64.plus_wrap(extra * 4099)
	var $hits = 0.U64
	var $misses = 0.U64
	var $evictions = 0.U64
	var $hot_hits = 0.U64
	var $acc = 0.U64

	var $i = 0.U64
	while $i < ops {
		$rng = lcg_next($rng)
		# Skewed key distribution: 60% from a 1024-key hot band, 40% from a 16384-key cold band
		band = ($rng.shr_wrap(16)) % 10
		key = if band < 6 {
			1 + (($rng.shr_wrap(24)) % 1024)
		} else {
			1025 + (($rng.shr_wrap(24)) % 16384)
		}

		match Dict.get($cache, key) {
			Ok(val) => {
				$hits = $hits + 1
				$acc = $acc.plus_wrap(val)
				if Set.contains($hot, key) {
					$hot_hits = $hot_hits + 1
				} else {
					$hot = Set.insert($hot, key)
				}
				# Update value on every 4th hit
				if ($hits % 4) == 0 {
					$cache = Dict.insert($cache, key, val.plus_wrap($i + 1))
				}
			}
			Err(_) => {
				$misses = $misses + 1
				# Evict existing slot in ring buffer if occupied
				occupied = List.get($ring_used, $head) ?? 0
				if occupied == 1 {
					old_key = List.get($ring, $head) ?? 0
					$cache = Dict.remove($cache, old_key)
					$hot = Set.remove($hot, old_key)
					$evictions = $evictions + 1
				}
				new_val = key.times_wrap(2654435761).bitwise_xor($i)
				$cache = Dict.insert($cache, key, new_val)
				$ring = List.set($ring, $head, key) ?? $ring
				$ring_used = List.set($ring_used, $head, 1) ?? $ring_used
				$head = ($head + 1) % cap
			}
		}

		# Periodic explicit invalidation to stress Dict.remove + Set.remove on both present & absent keys
		if ($i % 31) == 0 {
			inv_key = 1 + (($rng.shr_wrap(40)) % 4096)
			$cache = Dict.remove($cache, inv_key)
			$hot = Set.remove($hot, inv_key)
		}

		$i = $i + 1
	}

	final_cache_len = Dict.len($cache)
	final_hot_len = Set.len($hot)
	"lru_cache_dict=${ops.to_str()}:${$hits.to_str()}:${$misses.to_str()}:${$evictions.to_str()}:${$hot_hits.to_str()}:${final_cache_len.to_str()}:${final_hot_len.to_str()}:${$acc.to_str()}"
}
