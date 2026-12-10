app [run!] { pf: platform "../../platform/main.roc" }

import Bitboard
import TransTable

## Connect-4 bitboard alpha-beta negamax solver with transposition table.
## Inspired by llvm-test-suite/MultiSource/Benchmarks/Fhourstones.
## Exercises 64-bit bitboard ops, irregular alpha-beta pruning, and random-access TT lookups.

col_order : List(U64)
col_order = [3, 2, 4, 1, 5, 0, 6]

negamax : Bitboard.Board, I64, I64, U64, TransTable.Table, U64 -> { score : I64, tt : TransTable.Table, nodes : U64 }
negamax = |b, alpha0, beta0, depth, tt0, nodes0| {
	nodes1 = nodes0 + 1
	if b.moves >= 42 {
		return { score: 0, tt: tt0, nodes: nodes1 }
	}

	# Check immediate winning move for current player
	var $ci = 0.U64
	while $ci < 7 {
		c = List.get(col_order, $ci) ?? 0
		if Bitboard.can_play(b, c) and Bitboard.is_winning_move(b, c) {
			return { score: (43 - b.moves.to_i64_wrap()) // 2, tt: tt0, nodes: nodes1 }
		}
		$ci = $ci + 1
	}

	if depth == 0 {
		return { score: 0, tt: tt0, nodes: nodes1 }
	}

	max_possible = (41 - b.moves.to_i64_wrap()) // 2
	k = Bitboard.key(b)
	# Pack (depth, bound) in TT: only reuse when stored depth >= current depth
	beta1 = match TransTable.probe(tt0, k) {
		Ok(packed) => {
			stored_depth = (packed.shr_wrap(16)).to_u64_wrap()
			stored_ub = (packed.bitwise_and(0xFFFF)) - 1024
			if stored_depth >= depth and stored_ub < beta0 {
				stored_ub
			} else {
				beta0
			}
		}
		Err(_) => beta0
	}
	beta2 = if max_possible < beta1 { max_possible } else { beta1 }
	if alpha0 >= beta2 {
		return { score: beta2, tt: tt0, nodes: nodes1 }
	}

	var $alpha = alpha0
	var $tt = tt0
	var $nodes = nodes1
	var $i = 0.U64
	var $cut = Bool.False
	var $cut_score = 0.I64

	while !$cut and $i < 7 {
		c = List.get(col_order, $i) ?? 0
		if Bitboard.can_play(b, c) {
			child = Bitboard.play(b, c)
			res = negamax(child, 0 - beta2, 0 - $alpha, depth - 1, $tt, $nodes)
			$tt = res.tt
			$nodes = res.nodes
			sc = 0 - res.score
			if sc >= beta2 {
				$cut = Bool.True
				$cut_score = sc
			} else if sc > $alpha {
				$alpha = sc
			}
		}
		$i = $i + 1
	}

	if $cut {
		{ score: $cut_score, tt: $tt, nodes: $nodes }
	} else {
		packed_val = (depth.to_i64_wrap().shl_wrap(16)).bitwise_or(($alpha + 1024).bitwise_and(0xFFFF))
		tt_next = TransTable.store($tt, k, packed_val)
		{ score: $alpha, tt: tt_next, nodes: $nodes }
	}
}

build_position : U64, U64 -> Bitboard.Board
build_position = |seed0, plies| {
	var $b = Bitboard.empty()
	var $s = seed0
	var $p = 0.U64
	while $p < plies {
		$s = $s.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		c0 = ($s.shr_wrap(24)) % 7
		# Pick first legal non-winning column from c0 so search starts from a live mid-game position
		var $t = 0.U64
		var $placed = Bool.False
		while !$placed and $t < 7 {
			c = (c0 + $t) % 7
			if Bitboard.can_play($b, c) and !Bitboard.is_winning_move($b, c) {
				$b = Bitboard.play($b, c)
				$placed = Bool.True
			}
			$t = $t + 1
		}
		$p = $p + 1
	}
	$b
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	n_positions = 14.U64 + extra
	search_depth = 13.U64

	var $tt = TransTable.create(65536)
	var $score_hash = 1469598103934665603.U64
	var $total_nodes = 0.U64

	var $i = 0.U64
	while $i < n_positions {
		seed = 0x1122334455667781.U64.plus_wrap($i.times_wrap(1000003)).plus_wrap(extra * 97)
		board = build_position(seed, 10 + ($i % 5))
		res = negamax(board, -25, 25, search_depth, $tt, 0)
		$tt = res.tt
		$total_nodes = $total_nodes + res.nodes
		$score_hash = $score_hash.bitwise_xor((res.score + 64).to_u64_wrap()).times_wrap(1099511628211)
		$i = $i + 1
	}

	"fhourstones_c4=${n_positions.to_str()}:${$total_nodes.to_str()}:${$score_hash.to_str()}"
}
