import Schema

SqlParser :: [].{
	# Parses structured SQL queries of the form:
	# "SELECT region, SUM(amount) FROM orders JOIN customers WHERE id BETWEEN 100 AND 900 AND amount >= 250 AND tier = 2 AND catmask = 15 LIMIT 8"
	parse_u64_tok : Str -> U64
	parse_u64_tok = |s| U64.from_str(s) ?? 0

	parse_i64_tok : Str -> I64
	parse_i64_tok = |s| I64.from_str(s) ?? 0

	parse_query : Str -> Schema.QueryPlan
	parse_query = |sql| {
		toks = Str.split_on(sql, " ")
		n = List.len(toks)
		var $id_lo = 0.U64
		var $id_hi = 1000000.U64
		var $min_amount = 0.I64
		var $tier_filter = 0.U64
		var $cat_mask = 255.U64
		var $limit = 16.U64

		var $i = 0.U64
		while $i < n {
			t = List.get(toks, $i) ?? ""
			if t == "BETWEEN" and $i + 3 < n {
				$id_lo = parse_u64_tok(List.get(toks, $i + 1) ?? "0")
				$id_hi = parse_u64_tok(List.get(toks, $i + 3) ?? "0")
				$i = $i + 4
			} else if t == "amount" and $i + 2 < n {
				$min_amount = parse_i64_tok(List.get(toks, $i + 2) ?? "0")
				$i = $i + 3
			} else if t == "tier" and $i + 2 < n {
				$tier_filter = parse_u64_tok(List.get(toks, $i + 2) ?? "0")
				$i = $i + 3
			} else if t == "catmask" and $i + 2 < n {
				$cat_mask = parse_u64_tok(List.get(toks, $i + 2) ?? "255")
				$i = $i + 3
			} else if t == "LIMIT" and $i + 1 < n {
				$limit = parse_u64_tok(List.get(toks, $i + 1) ?? "16")
				$i = $i + 2
			} else {
				$i = $i + 1
			}
		}

		{
			id_lo: $id_lo,
			id_hi: $id_hi,
			min_amount: $min_amount,
			tier_filter: $tier_filter,
			cat_mask: $cat_mask,
			limit: $limit,
		}
	}
}
