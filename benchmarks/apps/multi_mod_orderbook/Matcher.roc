import Order
import Book

Matcher :: [].{
	FillResult : {
		book : Book.State,
		filled : U64,
		notional : I128,
		trades : U64,
	}

	match_order : Book.State, Order.Record -> FillResult
	match_order = |Book.State.(b), ord| {
		lvl = Book.price_to_level(ord.price, b.base_price, b.levels) ?? 0
		var $bids = b.bid_qty
		var $asks = b.ask_qty
		var $rem = ord.qty
		var $filled = 0.U64
		var $notional = 0.I128
		var $trades = 0.U64

		if Order.is_buy(ord) {
			# Cross against lowest asks up to ord.price (lvl)
			var $lv = 0.U64
			while $lv <= lvl and $rem > 0 {
				avail = List.get($asks, $lv) ?? 0
				if avail > 0 {
					take = if avail < $rem { avail } else { $rem }
					$asks = List.set($asks, $lv, avail - take) ?? $asks
					$rem = $rem - take
					$filled = $filled + take
					exec_px = b.base_price + $lv.to_i64_wrap()
					$notional = $notional + exec_px.to_i128() * take.to_i128()
					$trades = $trades + 1
				}
				$lv = $lv + 1
			}
			if $rem > 0 {
				cur = List.get($bids, lvl) ?? 0
				$bids = List.set($bids, lvl, cur + $rem) ?? $bids
			}
		} else {
			# Sell: cross against highest bids down to ord.price (lvl)
			var $lv = b.levels - 1
			var $keep_going = Bool.True
			while $keep_going and $rem > 0 {
				if $lv < lvl {
					$keep_going = Bool.False
				} else {
					avail = List.get($bids, $lv) ?? 0
					if avail > 0 {
						take = if avail < $rem { avail } else { $rem }
						$bids = List.set($bids, $lv, avail - take) ?? $bids
						$rem = $rem - take
						$filled = $filled + take
						exec_px = b.base_price + $lv.to_i64_wrap()
						# Signed I128 net flow: sells contribute negative signed notional for imbalance check
						$notional = $notional - exec_px.to_i128() * take.to_i128()
						$trades = $trades + 1
					}
					if $lv == 0 {
						$keep_going = Bool.False
					} else {
						$lv = $lv - 1
					}
				}
			}
			if $rem > 0 {
				cur = List.get($asks, lvl) ?? 0
				$asks = List.set($asks, lvl, cur + $rem) ?? $asks
			}
		}

		{
			book: Book.State.({ bid_qty: $bids, ask_qty: $asks, base_price: b.base_price, levels: b.levels }),
			filled: $filled,
			notional: $notional,
			trades: $trades,
		}
	}
}
