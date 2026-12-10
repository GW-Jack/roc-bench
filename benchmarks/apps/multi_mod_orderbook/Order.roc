Order :: [].{
	Side := [Buy, Sell]

	Record : {
		id : U64,
		side : Side,
		price : I64,
		qty : U64,
		trader : U64,
	}

	next_rng : U64 -> U64
	next_rng = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

	generate : U64, U64 -> (Record, U64)
	generate = |rng0, id| {
		s1 = next_rng(rng0)
		side = if (s1.shr_wrap(16)) % 2 == 0 { Side.Buy } else { Side.Sell }
		# Prices cluster around 10000 +/- 40 ticks so bids and asks frequently cross
		offset = ((s1.shr_wrap(20) % 81).to_i64_wrap()) - 40
		# Occasional invalid order (price <= 0 or qty == 0) to exercise Risk Try errors
		raw_price = if (id % 97) == 13 { -5.I64 } else { 10000 + offset }
		raw_qty = if (id % 113) == 7 { 0.U64 } else { 1 + ((s1.shr_wrap(32)) % 200) }
		trader = (s1.shr_wrap(44)) % 16
		({ id, side, price: raw_price, qty: raw_qty, trader }, s1)
	}

	is_buy : Record -> Bool
	is_buy = |o| match o.side {
		Buy => Bool.True
		Sell => Bool.False
	}
}
