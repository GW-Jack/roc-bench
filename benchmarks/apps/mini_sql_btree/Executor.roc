import Schema
import BTree

Executor :: [].{
	execute : BTree.Node, List(Schema.OrderRow), Dict(U64, Schema.CustomerRow), Schema.QueryPlan -> List(Schema.GroupAgg)
	execute = |index, orders, cust_map, plan| {
		# 1. B-tree range scan on order_id
		row_ids = BTree.range_scan(index, plan.id_lo, plan.id_hi)
		n = List.len(row_ids)

		# 2. Hash-join with customers + predicate filter + GROUP BY region
		var $groups = Dict.with_capacity(32)
		var $i = 0.U64
		while $i < n {
			rid = List.get(row_ids, $i) ?? 0
			match List.get(orders, rid) {
				Ok(ord) => {
					cat_bit = (1.U64).shl_wrap(ord.category.to_u8_wrap())
					if ord.amount >= plan.min_amount and (plan.cat_mask.bitwise_and(cat_bit)) != 0 {
						match Dict.get(cust_map, ord.cust_id) {
							Ok(cust) => {
								if plan.tier_filter == 0 or cust.tier == plan.tier_filter {
									next_agg = match Dict.get($groups, cust.region) {
										Ok(g) => {
											region: g.region,
											sum_amount: g.sum_amount + ord.amount,
											row_count: g.row_count + 1,
											max_amount: if ord.amount > g.max_amount { ord.amount } else { g.max_amount },
										}
										Err(_) => {
											region: cust.region,
											sum_amount: ord.amount,
											row_count: 1,
											max_amount: ord.amount,
										}
									}
									$groups = Dict.insert($groups, cust.region, next_agg)
								}
							}
							Err(_) => {}
						}
					}
				}
				Err(_) => {}
			}
			$i = $i + 1
		}

		# 3. ORDER BY sum_amount DESC, region ASC + LIMIT
		aggs = Dict.values($groups)
		sorted = List.sort_with(aggs, |a, b| {
			if a.sum_amount > b.sum_amount {
				Before
			} else if a.sum_amount < b.sum_amount {
				After
			} else if a.region < b.region {
				Before
			} else if a.region > b.region {
				After
			} else {
				Same
			}
		})
		take_n = if List.len(sorted) < plan.limit { List.len(sorted) } else { plan.limit }
		List.sublist(sorted, { start: 0, len: take_n })
	}
}
