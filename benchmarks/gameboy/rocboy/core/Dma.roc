Dma := {
	# OAM DMA (FF46)
	reg : U8,
	active : Bool,
	restarting : Bool,
	delay : U8, # 2 M-cycle startup delay before first byte transfers (oam_dma_start / oam_dma_timing)
	pending_src : U8,
	src_hi : U8,
	cursor : U8, # 0..159
	# CGB HDMA / GDMA (FF51..FF55)
	hdma_src : U16,
	hdma_dst : U16,
	hdma_active : Bool,
	hdma_hblank_mode : Bool,
	hdma_remaining : U8, # remaining blocks - 1 (0xFF when done)
	hdma_block_bytes : U8, # bytes remaining in current 16-byte burst
	hdma_pending_hblank : Bool,
	hdma_last_stat_mode : U8,
}.{
	new : Bool -> Dma
	new = |is_cgb| Dma.{
		reg: if is_cgb { 0x00 } else { 0xFF },
		active: False,
		restarting: False,
		delay: 0,
		pending_src: 0,
		src_hi: 0,
		cursor: 0,
		hdma_src: 0xD430,
		hdma_dst: 0x99D0,
		hdma_active: False,
		hdma_hblank_mode: False,
		hdma_remaining: 0xFF,
		hdma_block_bytes: 0,
		hdma_pending_hblank: False,
		hdma_last_stat_mode: 0,
	}

	start_oam_dma : Dma, U8 -> Dma
	start_oam_dma = |d, val| {
		src = if val >= 0xE0 { val.bitwise_and(0xDF) } else { val }
		{
			..d,
			reg: val,
			restarting: True,
			delay: 2,
			pending_src: src,
		}
	}

	## Check if OAM bus is currently blocked by active OAM DMA
	blocks_oam : Dma -> Bool
	blocks_oam = |d| d.active

	## Source bus conflict checks
	src_is_vram : Dma -> Bool
	src_is_vram = |d| d.active and d.src_hi >= 0x80 and d.src_hi <= 0x9F

	src_is_ext : Dma -> Bool
	src_is_ext = |d| d.active and (d.src_hi < 0x80 or d.src_hi >= 0xA0)

	src_is_ext_cgb : Dma -> Bool
	src_is_ext_cgb = |d| d.active and (d.src_hi < 0x80 or (d.src_hi >= 0xA0 and d.src_hi <= 0xBF))

	src_is_wram_cgb : Dma -> Bool
	src_is_wram_cgb = |d| d.active and d.src_hi >= 0xC0
}
