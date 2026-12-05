app [run!] { pf: platform "../../platform/main.roc" }
Tree := [Leaf, Node(Tree, U64, Tree)]
make_tree : U64, U64 -> Tree
make_tree = |depth, item| {
	if depth == 0 {
		Tree.Leaf
	} else {
		Tree.Node(make_tree(depth - 1, item * 2), item, make_tree(depth - 1, item * 2 + 1))
	}
}
check_tree : Tree -> U64
check_tree = |t| {
	match t {
		Tree.Leaf => 1
		Tree.Node(l, v, r) => 1 + (v % 7) + check_tree(l) + check_tree(r)
	}
}
run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	long_lived = make_tree(15, 1 + extra)
	var $total = 0.U64
	var $depth = 4.U64
	while $depth <= 14 {
		iters = 1.U64.shl_wrap((18 - $depth).to_u8_wrap())
		var $k = 0.U64
		while $k < iters {
			t = make_tree($depth, $k + 1)
			$total = $total + check_tree(t)
			$k = $k + 1
		}
		$depth = $depth + 1
	}
	$total = $total + check_tree(long_lived)
	"trees=${$total.to_str()}"
}
