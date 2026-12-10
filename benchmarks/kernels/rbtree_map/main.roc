app [run!] { pf: platform "../../platform/main.roc" }

RBTree := [
	Empty,
	Red(I64, I64, RBTree, RBTree),
	Black(I64, I64, RBTree, RBTree),
]

balance_left : I64, I64, RBTree, RBTree -> RBTree
balance_left = |zk, zv, l, d|
	match l {
		RBTree.Red(yk, yv, RBTree.Red(xk, xv, a, b), c) =>
			RBTree.Red(yk, yv, RBTree.Black(xk, xv, a, b), RBTree.Black(zk, zv, c, d))
		RBTree.Red(xk, xv, a, RBTree.Red(yk, yv, b, c)) =>
			RBTree.Red(yk, yv, RBTree.Black(xk, xv, a, b), RBTree.Black(zk, zv, c, d))
		_ => RBTree.Black(zk, zv, l, d)
	}

balance_right : I64, I64, RBTree, RBTree -> RBTree
balance_right = |xk, xv, a, r|
	match r {
		RBTree.Red(zk, zv, RBTree.Red(yk, yv, b, c), d) =>
			RBTree.Red(yk, yv, RBTree.Black(xk, xv, a, b), RBTree.Black(zk, zv, c, d))
		RBTree.Red(yk, yv, b, RBTree.Red(zk, zv, c, d)) =>
			RBTree.Red(yk, yv, RBTree.Black(xk, xv, a, b), RBTree.Black(zk, zv, c, d))
		_ => RBTree.Black(xk, xv, a, r)
	}

ins : RBTree, I64, I64 -> RBTree
ins = |t, key, val|
	match t {
		RBTree.Empty => RBTree.Red(key, val, RBTree.Empty, RBTree.Empty)
		RBTree.Red(k, v, l, r) =>
			if key < k {
				RBTree.Red(k, v, ins(l, key, val), r)
			} else if key > k {
				RBTree.Red(k, v, l, ins(r, key, val))
			} else {
				RBTree.Red(k, val, l, r)
			}
		RBTree.Black(k, v, l, r) =>
			if key < k {
				balance_left(k, v, ins(l, key, val), r)
			} else if key > k {
				balance_right(k, v, l, ins(r, key, val))
			} else {
				RBTree.Black(k, val, l, r)
			}
	}

insert_rb : RBTree, I64, I64 -> RBTree
insert_rb = |t, key, val|
	match ins(t, key, val) {
		RBTree.Red(k, v, l, r) => RBTree.Black(k, v, l, r)
		other => other
	}

lookup_rb : RBTree, I64 -> I64
lookup_rb = |t, key|
	match t {
		RBTree.Empty => 0
		RBTree.Red(k, v, l, r) =>
			if key < k { lookup_rb(l, key) } else if key > k { lookup_rb(r, key) } else { v }
		RBTree.Black(k, v, l, r) =>
			if key < k { lookup_rb(l, key) } else if key > k { lookup_rb(r, key) } else { v }
	}

fold_rb : RBTree, { count : U64, chk : U64 } -> { count : U64, chk : U64 }
fold_rb = |t, acc|
	match t {
		RBTree.Empty => acc
		RBTree.Red(k, v, l, r) => {
			a1 = fold_rb(l, acc)
			a2 = { count: a1.count + 1, chk: a1.chk.times_wrap(131).plus_wrap(k.to_u64_wrap().bitwise_xor(v.to_u64_wrap())) }
			fold_rb(r, a2)
		}
		RBTree.Black(k, v, l, r) => {
			a1 = fold_rb(l, acc)
			a2 = { count: a1.count + 1, chk: a1.chk.times_wrap(131).plus_wrap(k.to_u64_wrap().bitwise_xor(v.to_u64_wrap())) }
			fold_rb(r, a2)
		}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 40000.U64 + extra * 500

	var $tree = RBTree.Empty
	var $state = 0x1234abcd5678ef01.U64.plus_wrap(extra * 7919)
	var $i = 0.U64
	while $i < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		key = (($state.shr_wrap(16)) % 60000).to_i64_wrap()
		val = (($i * 3 + 7) % 10000).to_i64_wrap() + 1
		$tree = insert_rb($tree, key, val)
		$i = $i + 1
	}

	var $sum_hits = 0.I64
	var $qstate = 0xfedcba9876543211.U64.plus_wrap(extra * 104729)
	var $q = 0.U64
	while $q < n {
		$qstate = $qstate.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		qkey = (($qstate.shr_wrap(16)) % 60000).to_i64_wrap()
		$sum_hits = $sum_hits + lookup_rb($tree, qkey)
		$q = $q + 1
	}

	res = fold_rb($tree, { count: 0.U64, chk: 0.U64 })
	"rbtree_map=${res.count.to_str()}:${$sum_hits.to_str()}:${res.chk.to_str()}"
}
