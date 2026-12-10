app [run!] { pf: platform "../../platform/main.roc" }

import Order
import Risk
import Book
import Matcher
import Stats

## 6-module limit-order-book matching engine exercising cross-module imports,
## nominal opaque types, Try error handling, and signed I128 notional accounting.

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_orders = 320000.U64 + extra * 10000

	var $rng = 0x3141592653589793.U64.plus_wrap(extra * 7919)
	var $book = Book.empty()
	var $stats = Stats.init()

	var $i = 0.U64
	while $i < n_orders {
		(ord, nrng) = Order.generate($rng, $i)
		$rng = nrng
		match Risk.validate(ord) {
			Ok(valid_ord) => {
				res = Matcher.match_order($book, valid_ord)
				$book = res.book
				$stats = Stats.record_fill($stats, res.trades, res.filled, res.notional)
			}
			Err(_) => {
				$stats = Stats.record_reject($stats)
			}
		}
		$i = $i + 1
	}

	(rest_bids, rest_asks) = Book.resting_volume($book)
	Stats.format($stats, rest_bids, rest_asks)
}
