app [run!] { pf: platform "../../platform/main.roc" }

## Builtin Json.parse (Decodable) + Json.to_str (Encodable) round-trip benchmark.
## Exercises Roc's derived JSON parser & serializer across nested records, Lists,
## booleans, signed/unsigned integers, and strings with escape sequences.

LineItem : { sku : Str, qty : U64, cents : I64, taxable : Bool }

Invoice : {
	id : U64,
	customer : Str,
	note : Str,
	paid : Bool,
	items : List(LineItem),
}

make_invoice : U64 -> Invoice
make_invoice = |idx| {
	n_items = 3 + (idx % 4)
	var $items = List.with_capacity(n_items)
	var $k = 0.U64
	while $k < n_items {
		sku = "SKU-${((idx + $k) % 997).to_str()}"
		qty = 1 + ((idx + $k * 3) % 12)
		cents = 150 + (((idx * 17 + $k * 31) % 9500).to_i64_wrap())
		taxable = (($k + idx) % 2) == 0
		$items = List.append($items, { sku, qty, cents, taxable })
		$k = $k + 1
	}
	{
		id: idx,
		customer: "cust_${(idx % 251).to_str()}",
		note: if (idx % 3) == 0 { "rush \"priority\"\\lane" } else { "standard_delivery" },
		paid: (idx % 2) == 0,
		items: $items,
	}
}

sum_invoice : Invoice -> (U64, I64)
sum_invoice = |inv| {
	n = List.len(inv.items)
	var $qty_sum = 0.U64
	var $total_cents = 0.I64
	var $i = 0.U64
	while $i < n {
		match List.get(inv.items, $i) {
			Ok(it) => {
				$qty_sum = $qty_sum + it.qty
				line = it.cents * (it.qty.to_i64_wrap())
				tax = if it.taxable { line // 10 } else { 0 }
				$total_cents = $total_cents + line + tax
			}
			Err(_) => {}
		}
		$i = $i + 1
	}
	($qty_sum, $total_cents)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_docs = 12000.U64 + extra * 500

	# Pre-encode deterministic JSON payloads via Json.to_str, then parse via Json.parse
	var $ok_docs = 0.U64
	var $qty_total = 0.U64
	var $cents_total = 0.I64
	var $json_bytes = 0.U64

	var $i = 0.U64
	while $i < n_docs {
		inv0 = make_invoice($i)
		encoded = Json.to_str(inv0)
		$json_bytes = $json_bytes + Str.count_utf8_bytes(encoded)
		parsed : Try(Invoice, [InvalidJson(Str)])
		parsed = Json.parse(encoded)
		match parsed {
			Ok(inv1) => {
				$ok_docs = $ok_docs + 1
				(q, c) = sum_invoice(inv1)
				$qty_total = $qty_total + q
				$cents_total = $cents_total + c
			}
			Err(_) => {}
		}
		$i = $i + 1
	}

	"json_roundtrip=${n_docs.to_str()}:${$ok_docs.to_str()}:${$qty_total.to_str()}:${$cents_total.to_str()}"
}
