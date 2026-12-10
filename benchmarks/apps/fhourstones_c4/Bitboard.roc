Bitboard :: [].{
	# Standard 7x6 Connect-4 bitboard (7 bits per column: rows 0..5 + sentinel bit 6)
	# pos = bitmask of current player's stones; mask = bitmask of all stones
	Board : {
		pos : U64,
		mask : U64,
		moves : U64,
	}

	empty : () -> Board
	empty = || { pos: 0, mask: 0, moves: 0 }

	# Top playable cell mask for column c (bit c*7 + 5)
	top_mask : U64 -> U64
	top_mask = |col| (1.U64).shl_wrap((col * 7 + 5).to_u8_wrap())

	# Bottom cell mask for column c (bit c*7)
	bottom_mask : U64 -> U64
	bottom_mask = |col| (1.U64).shl_wrap((col * 7).to_u8_wrap())

	can_play : Board, U64 -> Bool
	can_play = |b, col| (b.mask.bitwise_and(top_mask(col))) == 0

	# O(1) bitboard check for 4-in-a-row in any of the 4 directions
	is_alignment : U64 -> Bool
	is_alignment = |p| {
		# Horizontal (stride 7)
		h1 = p.bitwise_and(p.shr_wrap(7))
		if (h1.bitwise_and(h1.shr_wrap(14))) != 0 {
			Bool.True
		} else {
			# Diagonal \ (stride 6)
			d1 = p.bitwise_and(p.shr_wrap(6))
			if (d1.bitwise_and(d1.shr_wrap(12))) != 0 {
				Bool.True
			} else {
				# Diagonal / (stride 8)
				d2 = p.bitwise_and(p.shr_wrap(8))
				if (d2.bitwise_and(d2.shr_wrap(16))) != 0 {
					Bool.True
				} else {
					# Vertical (stride 1)
					v1 = p.bitwise_and(p.shr_wrap(1))
					(v1.bitwise_and(v1.shr_wrap(2))) != 0
				}
			}
		}
	}

	is_winning_move : Board, U64 -> Bool
	is_winning_move = |b, col| {
		played = b.pos.bitwise_or(b.mask.plus_wrap(bottom_mask(col)).bitwise_and(
			((1.U64).shl_wrap(6) - 1).shl_wrap((col * 7).to_u8_wrap()),
		))
		is_alignment(played)
	}

	play : Board, U64 -> Board
	play = |b, col| {
		new_pos = b.pos.bitwise_xor(b.mask)
		new_mask = b.mask.bitwise_or(b.mask.plus_wrap(bottom_mask(col)))
		{ pos: new_pos, mask: new_mask, moves: b.moves + 1 }
	}

	# Unique 49-bit position key (current player's stones + all-stones mask)
	key : Board -> U64
	key = |b| b.pos.plus_wrap(b.mask)
}
