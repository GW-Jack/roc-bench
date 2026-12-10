app [run!] { pf: platform "../../platform/main.roc" }

# Persistent functional treap (deterministic priority = hash(key)) supporting
# immutable snapshots (rc > 1 structural sharing), insert, delete, and lookup.
Treap := [Empty, Node(I64, I64, U64, Treap, Treap)]

key_prio : I64 -> U64
key_prio = |k| {
	u = k.to_u64_wrap().times_wrap(0x9e3779b97f4a7c15)
	u.bitwise_xor(u.shr_wrap(30)).times_wrap(0xbf58476d1ce4e5b9)
}

split_treap : Treap, I64 -> { left : Treap, right : Treap }
split_treap = |t, key|
	match t {
		Treap.Empty => { left: Treap.Empty, right: Treap.Empty }
		Treap.Node(k, v, p, l, r) =>
			if k < key {
				sp = split_treap(r, key)
				{ left: Treap.Node(k, v, p, l, sp.left), right: sp.right }
			} else {
				sp = split_treap(l, key)
				{ left: sp.left, right: Treap.Node(k, v, p, sp.right, r) }
			}
	}

merge_treap : Treap, Treap -> Treap
merge_treap = |a, b|
	match a {
		Treap.Empty => b
		Treap.Node(ka, va, pa, la, ra) =>
			match b {
				Treap.Empty => a
				Treap.Node(kb, vb, pb, lb, rb) =>
					if pa >= pb {
						Treap.Node(ka, va, pa, la, merge_treap(ra, b))
					} else {
						Treap.Node(kb, vb, pb, merge_treap(a, lb), rb)
					}
			}
	}

insert_treap : Treap, I64, I64 -> Treap
insert_treap = |t, key, val| {
	s1 = split_treap(t, key)
	s2 = split_treap(s1.right, key + 1)
	fresh = Treap.Node(key, val, key_prio(key), Treap.Empty, Treap.Empty)
	merge_treap(merge_treap(s1.left, fresh), s2.right)
}

delete_treap : Treap, I64 -> Treap
delete_treap = |t, key| {
	s1 = split_treap(t, key)
	s2 = split_treap(s1.right, key + 1)
	merge_treap(s1.left, s2.right)
}

lookup_treap : Treap, I64 -> I64
lookup_treap = |t, key|
	match t {
		Treap.Empty => 0
		Treap.Node(k, v, _, l, r) =>
			if key < k {
				lookup_treap(l, key)
			} else if key > k {
				lookup_treap(r, key)
			} else {
				v
			}
	}

get_tree : List(Treap), U64 -> Treap
get_tree = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => Treap.Empty
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	ops = 24000.U64 + extra * 800

	var $cur = Treap.Empty
	var $snaps = List.with_capacity(64)
	var $state = 0x1111222233334445.U64.plus_wrap(extra * 7919)

	var $i = 0.U64
	while $i < ops {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		key = (($state.shr_wrap(20)) % 8000).to_i64_wrap()
		action = ($state.shr_wrap(16)) % 5
		if action == 0 {
			$cur = delete_treap($cur, key)
		} else {
			val = (($i * 7 + 3) % 5000).to_i64_wrap() + 1
			$cur = insert_treap($cur, key, val)
		}
		# Snapshot every 500 ops so older trees stay live (rc > 1 sharing!)
		if ($i % 500) == 499 {
			$snaps = List.append($snaps, $cur)
		}
		$i = $i + 1
	}

	# Query across ALL historical snapshots + latest version
	n_snaps = List.len($snaps)
	var $sum = 0.I64
	var $chk = 0.U64
	var $si = 0.U64
	while $si < n_snaps {
		snap = get_tree($snaps, $si)
		var $q = 0.U64
		while $q < 200 {
			qkey = (($q * 37 + $si * 13) % 8000).to_i64_wrap()
			v = lookup_treap(snap, qkey)
			$sum = $sum + v
			$chk = $chk.times_wrap(131).plus_wrap(v.to_u64_wrap())
			$q = $q + 1
		}
		$si = $si + 1
	}

	"persistent_tree=${ops.to_str()}:${n_snaps.to_str()}:${$sum.to_str()}:${$chk.to_str()}"
}
