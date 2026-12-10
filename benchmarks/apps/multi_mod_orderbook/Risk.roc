import Order

Risk :: [].{
	RiskErr := [InvalidPrice, InvalidQty, NotionalExceeded]

	max_order_notional : I128
	max_order_notional = 50000000.I128

	validate : Order.Record -> Try(Order.Record, RiskErr)
	validate = |ord| {
		if ord.price <= 0 {
			Err(RiskErr.InvalidPrice)
		} else if ord.qty == 0 {
			Err(RiskErr.InvalidQty)
		} else {
			notional = ord.price.to_i128() * ord.qty.to_i128()
			if notional > max_order_notional {
				Err(RiskErr.NotionalExceeded)
			} else {
				Ok(ord)
			}
		}
	}
}
