app [run!] { pf: platform "../../platform/main.roc" }

import Schema
import BTree
import SqlParser
import Executor

## Embedded mini-SQL engine with order-16 B-tree index, SQL query parser,
## hash-join executor, GROUP BY aggregation, and ORDER BY + LIMIT.
## Whole-program benchmark inspired by llvm-test-suite/MultiSource/Applications/sqlite3.

lcg_next : U64 -> U64
lcg_next = |s| s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_customers = 512.U64
	n_orders = 8000.U64 + extra * 200
	n_queries = 360.U64 + extra * 12

	var $rng = 0x55aa33cc11ee7799.U64.plus_wrap(extra * 4099)

	# Build customers hash table
	var $cust_map = Dict.with_capacity(n_customers * 2)
	var $c = 0.U64
	while $c < n_customers {
		$rng = lcg_next($rng)
		region = ($rng.shr_wrap(16)) % 16
		tier = 1 + (($rng.shr_wrap(24)) % 4)
		$cust_map = Dict.insert($cust_map, $c, { cust_id: $c, region, tier })
		$c = $c + 1
	}

	# Populate orders table + B-tree index on pseudo-random order_id
	var $orders = List.with_capacity(n_orders)
	var $index = BTree.empty()
	var $o = 0.U64
	while $o < n_orders {
		$rng = lcg_next($rng)
		# Scrambled unique-ish order_id in [0..100000) so B-tree inserts aren't purely monotonic
		oid = (($o.times_wrap(2654435761).shr_wrap(12)) % 100000) * 10 + ($o % 10)
		cust_id = ($rng.shr_wrap(16)) % n_customers
		amount = 50 + ((($rng.shr_wrap(24)) % 1951).to_i64_wrap())
		cat = ($rng.shr_wrap(40)) % 8
		$orders = List.append($orders, { order_id: oid, cust_id, amount, category: cat })
		$index = BTree.insert($index, oid, $o)
		$o = $o + 1
	}

	# Execute parsed SQL queries
	var $total_rows = 0.U64
	var $total_amount = 0.I64
	var $top_region_hash = 1469598103934665603.U64

	var $q = 0.U64
	while $q < n_queries {
		$rng = lcg_next($rng)
		lo = (($rng.shr_wrap(16)) % 70000) * 10
		span = (8000 + (($rng.shr_wrap(28)) % 16000)) * 10
		hi = lo + span
		min_amt = 100 + (($rng.shr_wrap(36)) % 800)
		tier = ($q % 5) # 0 = any tier, 1..4 = specific tier
		cmask = 15 + (($q * 17) % 240)
		lim = 4 + ($q % 8)

		sql = "SELECT region, SUM(amount) FROM orders JOIN customers WHERE id BETWEEN ${lo.to_str()} AND ${hi.to_str()} AND amount >= ${min_amt.to_str()} AND tier = ${tier.to_str()} AND catmask = ${cmask.to_str()} LIMIT ${lim.to_str()}"
		plan = SqlParser.parse_query(sql)
		rows = Executor.execute($index, $orders, $cust_map, plan)

		nr = List.len(rows)
		var $k = 0.U64
		while $k < nr {
			match List.get(rows, $k) {
				Ok(g) => {
					$total_rows = $total_rows + g.row_count
					$total_amount = $total_amount + g.sum_amount
					$top_region_hash = $top_region_hash
						.bitwise_xor(g.region)
						.times_wrap(1099511628211)
						.bitwise_xor(g.max_amount.to_u64_wrap())
				}
				Err(_) => {}
			}
			$k = $k + 1
		}
		$q = $q + 1
	}

	"mini_sql_btree=${n_orders.to_str()}:${n_queries.to_str()}:${$total_rows.to_str()}:${$total_amount.to_str()}:${$top_region_hash.to_str()}"
}
