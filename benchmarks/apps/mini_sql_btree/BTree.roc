BTree :: [].{
	# Order-16 B-tree index mapping U64 key -> U64 row_index with splitting & range scan
	max_keys : U64
	max_keys = 15

	Node := [
		Leaf({ keys : List(U64), vals : List(U64) }),
		Internal({ keys : List(U64), children : List(Node) }),
	]

	empty : () -> Node
	empty = || Node.Leaf({ keys: [], vals: [] })

	# Binary search for first index i where keys[i] >= target
	lower_bound : List(U64), U64 -> U64
	lower_bound = |keys, target| {
		var $lo = 0.U64
		var $hi = List.len(keys)
		while $lo < $hi {
			mid = $lo + ($hi - $lo) // 2
			k = List.get(keys, mid) ?? 0
			if k < target {
				$lo = mid + 1
			} else {
				$hi = mid
			}
		}
		$lo
	}

	insert_at_u64 : List(U64), U64, U64 -> List(U64)
	insert_at_u64 = |xs, idx, val| {
		n = List.len(xs)
		var $out = List.with_capacity(n + 1)
		var $i = 0.U64
		while $i < idx {
			$out = List.append($out, List.get(xs, $i) ?? 0)
			$i = $i + 1
		}
		$out = List.append($out, val)
		while $i < n {
			$out = List.append($out, List.get(xs, $i) ?? 0)
			$i = $i + 1
		}
		$out
	}

	insert_at_node : List(Node), U64, Node -> List(Node)
	insert_at_node = |xs, idx, val| {
		n = List.len(xs)
		var $out = List.with_capacity(n + 1)
		var $i = 0.U64
		while $i < idx {
			$out = List.append($out, List.get(xs, $i) ?? empty())
			$i = $i + 1
		}
		$out = List.append($out, val)
		while $i < n {
			$out = List.append($out, List.get(xs, $i) ?? empty())
			$i = $i + 1
		}
		$out
	}

	InsertRes := [
		Fit(Node),
		Split({ left : Node, sep_key : U64, right : Node }),
	]

	insert_rec : Node, U64, U64 -> InsertRes
	insert_rec = |node, key, val| {
		match node {
			Leaf(lf) => {
				idx = lower_bound(lf.keys, key)
				nkeys = insert_at_u64(lf.keys, idx, key)
				nvals = insert_at_u64(lf.vals, idx, val)
				if List.len(nkeys) <= max_keys {
					InsertRes.Fit(Node.Leaf({ keys: nkeys, vals: nvals }))
				} else {
					mid = List.len(nkeys) // 2
					lkeys = List.sublist(nkeys, { start: 0, len: mid })
					lvals = List.sublist(nvals, { start: 0, len: mid })
					rkeys = List.sublist(nkeys, { start: mid, len: List.len(nkeys) - mid })
					rvals = List.sublist(nvals, { start: mid, len: List.len(nvals) - mid })
					sep = List.get(rkeys, 0) ?? 0
					InsertRes.Split({
						left: Node.Leaf({ keys: lkeys, vals: lvals }),
						sep_key: sep,
						right: Node.Leaf({ keys: rkeys, vals: rvals }),
					})
				}
			}
			Internal(inn) => {
				# Find child index: first key > target (or right child if key == sep)
				var $ci = 0.U64
				nk = List.len(inn.keys)
				while $ci < nk and (List.get(inn.keys, $ci) ?? 0) <= key {
					$ci = $ci + 1
				}
				child = List.get(inn.children, $ci) ?? empty()
				match insert_rec(child, key, val) {
					Fit(updated_child) => {
						nch = List.set(inn.children, $ci, updated_child) ?? inn.children
						InsertRes.Fit(Node.Internal({ keys: inn.keys, children: nch }))
					}
					Split(sp) => {
						ch0 = List.set(inn.children, $ci, sp.left) ?? inn.children
						nch = insert_at_node(ch0, $ci + 1, sp.right)
						nkeys = insert_at_u64(inn.keys, $ci, sp.sep_key)
						if List.len(nkeys) <= max_keys {
							InsertRes.Fit(Node.Internal({ keys: nkeys, children: nch }))
						} else {
							mid = List.len(nkeys) // 2
							up_key = List.get(nkeys, mid) ?? 0
							lkeys = List.sublist(nkeys, { start: 0, len: mid })
							rkeys = List.sublist(nkeys, { start: mid + 1, len: List.len(nkeys) - mid - 1 })
							lch = List.sublist(nch, { start: 0, len: mid + 1 })
							rch = List.sublist(nch, { start: mid + 1, len: List.len(nch) - mid - 1 })
							InsertRes.Split({
								left: Node.Internal({ keys: lkeys, children: lch }),
								sep_key: up_key,
								right: Node.Internal({ keys: rkeys, children: rch }),
							})
						}
					}
				}
			}
		}
	}

	insert : Node, U64, U64 -> Node
	insert = |root, key, val| {
		match insert_rec(root, key, val) {
			Fit(n) => n
			Split(sp) => Node.Internal({ keys: [sp.sep_key], children: [sp.left, sp.right] })
		}
	}

	range_scan_acc : Node, U64, U64, List(U64) -> List(U64)
	range_scan_acc = |node, lo, hi, acc| {
		match node {
			Leaf(lf) => {
				var $out = acc
				n = List.len(lf.keys)
				var $i = lower_bound(lf.keys, lo)
				while $i < n {
					k = List.get(lf.keys, $i) ?? 0
					if k > hi {
						$i = n
					} else {
						$out = List.append($out, List.get(lf.vals, $i) ?? 0)
						$i = $i + 1
					}
				}
				$out
			}
			Internal(inn) => {
				var $out = acc
				nk = List.len(inn.keys)
				var $i = 0.U64
				# Skip children strictly below lo
				while $i < nk and (List.get(inn.keys, $i) ?? 0) <= lo {
					$i = $i + 1
				}
				nch = List.len(inn.children)
				var $done = Bool.False
				while !$done and $i < nch {
					ch = List.get(inn.children, $i) ?? empty()
					$out = range_scan_acc(ch, lo, hi, $out)
					if $i < nk and (List.get(inn.keys, $i) ?? 0) > hi {
						$done = Bool.True
					} else {
						$i = $i + 1
					}
				}
				$out
			}
		}
	}

	range_scan : Node, U64, U64 -> List(U64)
	range_scan = |root, lo, hi| range_scan_acc(root, lo, hi, List.with_capacity(256))
}
