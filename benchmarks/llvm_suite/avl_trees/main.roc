app [run!] { pf: platform "../../platform/main.roc" }

Tree := [Empty, Node(I64, I64, Tree, Tree)]

height : Tree -> I64
height = |t|
	match t {
		Tree.Empty => 0
		Tree.Node(_, h, _, _) => h
	}

mk : I64, Tree, Tree -> Tree
mk = |k, l, r| {
	hl = height(l)
	hr = height(r)
	h = 1 + (if hl > hr { hl } else { hr })
	Tree.Node(k, h, l, r)
}

rot_right : Tree -> Tree
rot_right = |t|
	match t {
		Tree.Node(y, _, Tree.Node(x, _, a, b), c) => mk(x, a, mk(y, b, c))
		_ => t
	}

rot_left : Tree -> Tree
rot_left = |t|
	match t {
		Tree.Node(x, _, a, Tree.Node(y, _, b, c)) => mk(y, mk(x, a, b), c)
		_ => t
	}

balance : I64, Tree, Tree -> Tree
balance = |k, l, r| {
	bf = height(l) - height(r)
	if bf > 1 {
		match l {
			Tree.Node(_, _, ll, lr) =>
				if height(ll) < height(lr) {
					rot_right(mk(k, rot_left(l), r))
				} else {
					rot_right(mk(k, l, r))
				}
			Tree.Empty => mk(k, l, r)
		}
	} else if bf < -1 {
		match r {
			Tree.Node(_, _, rl, rr) =>
				if height(rr) < height(rl) {
					rot_left(mk(k, l, rot_right(r)))
				} else {
					rot_left(mk(k, l, r))
				}
			Tree.Empty => mk(k, l, r)
		}
	} else {
		mk(k, l, r)
	}
}

insert : Tree, I64 -> Tree
insert = |t, key|
	match t {
		Tree.Empty => Tree.Node(key, 1, Tree.Empty, Tree.Empty)
		Tree.Node(k, h, l, r) =>
			if key < k {
				balance(k, insert(l, key), r)
			} else if key > k {
				balance(k, l, insert(r, key))
			} else {
				Tree.Node(k, h, l, r)
			}
	}

contains : Tree, I64 -> Bool
contains = |t, key|
	match t {
		Tree.Empty => False
		Tree.Node(k, _, l, r) =>
			if key < k {
				contains(l, key)
			} else if key > k {
				contains(r, key)
			} else {
				True
			}
	}

fold_inorder : Tree, { count : U64, chk : U64 } -> { count : U64, chk : U64 }
fold_inorder = |t, acc|
	match t {
		Tree.Empty => acc
		Tree.Node(k, _, l, r) => {
			left_acc = fold_inorder(l, acc)
			mid_acc = {
				count: left_acc.count + 1,
				chk: left_acc.chk.times_wrap(131).plus_wrap(k.to_u64_wrap()),
			}
			fold_inorder(r, mid_acc)
		}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n = 120000.U64 + extra * 1000

	var $tree = Tree.Empty
	var $state = 123456789.U64.plus_wrap(extra * 7919)
	var $i = 0.U64
	while $i < n {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		key = (($state.shr_wrap(16)) % 200000).to_i64_wrap()
		$tree = insert($tree, key)
		$i = $i + 1
	}

	var $hits = 0.U64
	var $qstate = 987654321.U64.plus_wrap(extra * 104729)
	var $q = 0.U64
	while $q < n {
		$qstate = $qstate.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		qkey = (($qstate.shr_wrap(16)) % 200000).to_i64_wrap()
		if contains($tree, qkey) {
			$hits = $hits + 1
		}
		$q = $q + 1
	}

	h = height($tree)
	res = fold_inorder($tree, { count: 0.U64, chk: 0.U64 })
	"avl_trees=${res.count.to_str()}:${h.to_str()}:${$hits.to_str()}:${res.chk.to_str()}"
}
