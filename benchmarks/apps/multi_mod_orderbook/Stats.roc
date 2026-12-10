Stats :: [].{
	Summary : {
		accepted : U64,
		rejected : U64,
		trades : U64,
		volume : U64,
		net_notional : I128,
		abs_notional : I128,
		hash : U64,
	}

	init : () -> Summary
	init = || {
		accepted: 0,
		rejected: 0,
		trades: 0,
		volume: 0,
		net_notional: 0.I128,
		abs_notional: 0.I128,
		hash: 1469598103934665603.U64,
	}

	record_fill : Summary, U64, U64, I128 -> Summary
	record_fill = |st, trades, filled, notional| {
		abs_n = if notional < 0.I128 { 0.I128 - notional } else { notional }
		h1 = st.hash.bitwise_xor(filled).times_wrap(1099511628211).bitwise_xor(trades)
		{
			accepted: st.accepted + 1,
			rejected: st.rejected,
			trades: st.trades + trades,
			volume: st.volume + filled,
			net_notional: st.net_notional + notional,
			abs_notional: st.abs_notional + abs_n,
			hash: h1,
		}
	}

	record_reject : Summary -> Summary
	record_reject = |st| {
		accepted: st.accepted,
		rejected: st.rejected + 1,
		trades: st.trades,
		volume: st.volume,
		net_notional: st.net_notional,
		abs_notional: st.abs_notional,
		hash: st.hash.times_wrap(1099511628211).plus_wrap(7),
	}

	format : Summary, U64, U64 -> Str
	format = |st, rest_bids, rest_asks| {
		"multi_mod_orderbook=${st.accepted.to_str()}:${st.rejected.to_str()}:${st.trades.to_str()}:${st.volume.to_str()}:${st.net_notional.to_str()}:${st.abs_notional.to_str()}:${rest_bids.to_str()}:${rest_asks.to_str()}:${st.hash.to_str()}"
	}
}
