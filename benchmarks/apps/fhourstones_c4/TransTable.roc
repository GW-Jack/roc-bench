TransTable :: [].{
	# Direct-mapped power-of-2 transposition table storing upper bounds + depth
	Table : {
		keys : List(U64),
		vals : List(I64),
		mask : U64,
	}

	create : U64 -> Table
	create = |size| {
		{
			keys: List.repeat(0.U64, size),
			vals: List.repeat(0.I64, size),
			mask: size - 1,
		}
	}

	# Multiplicative hash of 49-bit board key into table slot
	slot_of : U64, U64 -> U64
	slot_of = |k, mask| (k.times_wrap(11400714819323198485)).shr_wrap(48).bitwise_and(mask)

	probe : Table, U64 -> Try(I64, [Miss])
	probe = |tt, k| {
		idx = slot_of(k, tt.mask)
		stored = List.get(tt.keys, idx) ?? 0
		if stored == k and k != 0 {
			Ok(List.get(tt.vals, idx) ?? 0)
		} else {
			Err(Miss)
		}
	}

	store : Table, U64, I64 -> Table
	store = |tt, k, val| {
		idx = slot_of(k, tt.mask)
		nkeys = List.set(tt.keys, idx, k) ?? tt.keys
		nvals = List.set(tt.vals, idx, val) ?? tt.vals
		{ keys: nkeys, vals: nvals, mask: tt.mask }
	}
}
