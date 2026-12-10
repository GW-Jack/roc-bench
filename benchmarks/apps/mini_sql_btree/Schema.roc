Schema :: [].{
	OrderRow : {
		order_id : U64,
		cust_id : U64,
		amount : I64,
		category : U64,
	}

	CustomerRow : {
		cust_id : U64,
		region : U64,
		tier : U64,
	}

	QueryPlan : {
		id_lo : U64,
		id_hi : U64,
		min_amount : I64,
		tier_filter : U64,
		cat_mask : U64,
		limit : U64,
	}

	GroupAgg : {
		region : U64,
		sum_amount : I64,
		row_count : U64,
		max_amount : I64,
	}
}
