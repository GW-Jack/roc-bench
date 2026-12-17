app [run!] { pf: platform "../../platform/main.roc" }

Tx := [
	Deposit(U64, Dec),
	Withdraw(U64, Dec),
	Transfer(U64, U64, Dec),
	Fee(U64, Dec),
	Dividend(U64, Dec),
	Interest(U64, Dec),
	Rebate(U64, Dec),
	Tax(U64, Dec),
]

get_dec : List(Dec), U64 -> Dec
get_dec = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0.0.Dec
	}

set_dec : List(Dec), U64, Dec -> List(Dec)
set_dec = |xs, i, v|
	match List.set(xs, i, v) {
		Ok(n) => n
		Err(_) => xs
	}

make_tx : U64, U64 -> { tx : Tx, state : U64 }
make_tx = |s0, n_accts| {
	s1 = s0.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
	kind = (s1.shr_wrap(24)) % 8
	a = (s1.shr_wrap(16)) % n_accts
	b = (s1.shr_wrap(8)) % n_accts
	amt_u = ((s1.shr_wrap(32)) % 500) + 1
	amt = amt_u.to_dec() / 10.0.Dec
	tx = if kind == 0 {
		Tx.Deposit(a, amt)
	} else if kind == 1 {
		Tx.Withdraw(a, amt * 0.5.Dec)
	} else if kind == 2 {
		Tx.Transfer(a, b, amt * 0.25.Dec)
	} else if kind == 3 {
		Tx.Fee(a, 0.0025.Dec)
	} else if kind == 4 {
		Tx.Dividend(a, 0.0015.Dec)
	} else if kind == 5 {
		Tx.Interest(a, 0.0005.Dec)
	} else if kind == 6 {
		Tx.Rebate(a, amt * 0.05.Dec)
	} else {
		Tx.Tax(a, 0.001.Dec)
	}
	{ tx, state: s1 }
}

apply_tx : List(Dec), Tx -> List(Dec)
apply_tx = |accts, tx|
	match tx {
		Tx.Deposit(a, amt) => set_dec(accts, a, get_dec(accts, a) + amt)
		Tx.Withdraw(a, amt) => {
			cur = get_dec(accts, a)
			if cur >= amt { set_dec(accts, a, cur - amt) } else { accts }
		}
		Tx.Transfer(a, b, amt) => {
			ca = get_dec(accts, a)
			if a != b and ca >= amt {
				a1 = set_dec(accts, a, ca - amt)
				set_dec(a1, b, get_dec(a1, b) + amt)
			} else {
				accts
			}
		}
		Tx.Fee(a, rate) => {
			cur = get_dec(accts, a)
			set_dec(accts, a, cur - cur * rate)
		}
		Tx.Dividend(a, rate) => {
			cur = get_dec(accts, a)
			set_dec(accts, a, cur + cur * rate)
		}
		Tx.Interest(a, rate) => {
			cur = get_dec(accts, a)
			set_dec(accts, a, cur + cur * rate)
		}
		Tx.Rebate(a, amt) => set_dec(accts, a, get_dec(accts, a) + amt)
		Tx.Tax(a, rate) => {
			cur = get_dec(accts, a)
			if cur > 1000.0.Dec {
				set_dec(accts, a, cur - (cur - 1000.0.Dec) * rate)
			} else {
				accts
			}
		}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_txs = 1250000.U64 + extra * 25000
	n_accts = 64.U64

	var $accts = List.repeat(1000.0.Dec, n_accts)
	var $state = 0x9876543210fedcb1.U64.plus_wrap(extra * 7919)
	var $i = 0.U64
	while $i < n_txs {
		gen = make_tx($state, n_accts)
		$state = gen.state
		$accts = apply_tx($accts, gen.tx)
		$i = $i + 1
	}

	var $total = 0.0.Dec
	var $j = 0.U64
	while $j < n_accts {
		$total = $total + get_dec($accts, $j)
		$j = $j + 1
	}

	"ledger_dec=${$total.to_str()}"
}
