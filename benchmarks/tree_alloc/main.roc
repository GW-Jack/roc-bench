app [main!] { pf: platform "../../../roc/test/fx/platform/main.roc" }

import pf.Stdout

Tree := [Leaf(I64), Node(Tree, Tree)]

make_tree : U64, I64 -> Tree
make_tree = |depth, item| {
	if depth == 0 {
		Tree.Leaf(item)
	} else {
		next_d = depth - 1
		Tree.Node(make_tree(next_d, item * 2 - 1), make_tree(next_d, item * 2))
	}
}

check_tree : Tree -> I64
check_tree = |t| {
	match t {
		Tree.Leaf(v) => v
		Tree.Node(l, r) => check_tree(l) - check_tree(r) + 1
	}
}

main! = || {
	var $acc = 0.I64
	for iter in 0.U64..<12 {
		t = make_tree(13, (iter % 5).to_i64_wrap())
		$acc = $acc + check_tree(t)
	}
	Stdout.line!($acc.to_str())
}
