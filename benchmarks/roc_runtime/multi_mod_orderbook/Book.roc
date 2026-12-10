import Order

Book :: [].{
	# Price-bucketed book over [9960..10040] (81 tick levels) storing resting quantities
	State := {
		bid_qty : List(U64),
		ask_qty : List(U64),
		base_price : I64,
		levels : U64,
	}

	empty : () -> State
	empty = || {
		levels = 81.U64
		State.({
			bid_qty: List.repeat(0.U64, levels),
			ask_qty: List.repeat(0.U64, levels),
			base_price: 9960.I64,
			levels,
		})
	}

	price_to_level : I64, I64, U64 -> Try(U64, [OutOfRange])
	price_to_level = |price, base, levels| {
		if price < base {
			Err(OutOfRange)
		} else {
			idx = (price - base).to_u64_wrap()
			if idx < levels { Ok(idx) } else { Err(OutOfRange) }
		}
	}

	resting_volume : State -> (U64, U64)
	resting_volume = |State.(b)| {
		var $bids = 0.U64
		var $asks = 0.U64
		var $i = 0.U64
		while $i < b.levels {
			$bids = $bids + (List.get(b.bid_qty, $i) ?? 0)
			$asks = $asks + (List.get(b.ask_qty, $i) ?? 0)
			$i = $i + 1
		}
		($bids, $asks)
	}
}
