app [run!] { pf: platform "../../platform/main.roc" }

## Flag-controlled stream decoder (`while !$done`) carrying live List buffers.
## Pins LIR's known_tag_jump pass: without known_tag_jump threading the `$done = Bool.True`
## edge straight to the loop exit, ARC retains `$out` across the producer call and
## COW-clones the entire list on every append (O(N^2) blowup).

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

# Decode variable-length varint frames from a byte stream using a `while !$done` flag loop
decode_frame : List(U8), U64 -> { values : List(U64), next_pos : U64, crc : U64 }
decode_frame = |stream, start_pos| {
	n = List.len(stream)
	var $pos = start_pos
	var $done = Bool.False
	var $out = List.with_capacity(256)
	var $crc = 1469598103934665603.U64

	while !$done {
		if $pos >= n {
			$done = Bool.True
		} else {
			tag = List.get(stream, $pos) ?? 0
			$pos = $pos + 1
			if tag == 0xFF {
				# End-of-frame sentinel
				$done = Bool.True
			} else if tag < 128 {
				val = tag.to_u64()
				$out = List.append($out, val)
				$crc = $crc.bitwise_xor(val).times_wrap(1099511628211)
			} else {
				# 2-byte varint payload
				if $pos >= n {
					$done = Bool.True
				} else {
					lo = (tag.bitwise_and(0x7F)).to_u64()
					hi = (List.get(stream, $pos) ?? 0).to_u64()
					$pos = $pos + 1
					val = lo.plus_wrap(hi.shl_wrap(7))
					$out = List.append($out, val)
					$crc = $crc.bitwise_xor(val).times_wrap(1099511628211)
				}
			}
		}
	}

	{ values: $out, next_pos: $pos, crc: $crc }
}

# Second flag-controlled loop filtering/compacting decoded frames until a budget is reached
compact_until_budget : List(U64), U64 -> (List(U64), U64)
compact_until_budget = |vals, budget| {
	n = List.len(vals)
	var $i = 0.U64
	var $sum = 0.U64
	var $stop = Bool.False
	var $kept = List.with_capacity(128)

	while !$stop {
		if $i >= n {
			$stop = Bool.True
		} else {
			v = List.get(vals, $i) ?? 0
			$i = $i + 1
			if v % 3 != 0 {
				next_sum = $sum + v
				if next_sum > budget {
					$stop = Bool.True
				} else {
					$sum = next_sum
					$kept = List.append($kept, v)
				}
			}
		}
	}

	($kept, $sum)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_frames = 900.U64 + extra * 30
	frame_elems = 1800.U64

	# Build packed byte stream with `n_frames` frames separated by 0xFF
	var $stream = List.with_capacity(n_frames * (frame_elems * 2 + 1))
	var $rng = 0xabcdef0123456789.U64.plus_wrap(extra * 8191)
	var $f = 0.U64
	while $f < n_frames {
		var $k = 0.U64
		while $k < frame_elems {
			$rng = lcg_next($rng)
			b0 = (($rng.shr_wrap(24)) % 254).to_u8_wrap()
			$stream = List.append($stream, b0)
			if b0 >= 128 {
				b1 = (($rng.shr_wrap(32)) % 255).to_u8_wrap()
				$stream = List.append($stream, b1)
			}
			$k = $k + 1
		}
		$stream = List.append($stream, 0xFF)
		$f = $f + 1
	}

	var $pos = 0.U64
	var $decoded_total = 0.U64
	var $kept_total = 0.U64
	var $budget_sum = 0.U64
	var $crc_xor = 0.U64
	stream_len = List.len($stream)

	while $pos < stream_len {
		fr = decode_frame($stream, $pos)
		$pos = fr.next_pos
		$decoded_total = $decoded_total + List.len(fr.values)
		$crc_xor = $crc_xor.bitwise_xor(fr.crc)
		(kept, bsum) = compact_until_budget(fr.values, 2000000)
		$kept_total = $kept_total + List.len(kept)
		$budget_sum = $budget_sum + bsum
	}

	"flag_loop_cow=${n_frames.to_str()}:${$decoded_total.to_str()}:${$kept_total.to_str()}:${$budget_sum.to_str()}:${$crc_xor.to_str()}"
}
