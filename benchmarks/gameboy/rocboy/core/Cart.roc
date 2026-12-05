import Bits

Cart := {
	rom : List(U8),
	ram : List(U8),
	rom_mask : U64,
	ram_mask : U64,
	has_ram : Bool,
	has_battery : Bool,
	has_rtc : Bool,
	mbc : [NoMbc, Mbc1, Mbc1M, Mbc2, Mbc3, Mbc5, HuC1],
	ram_enabled : Bool,
	rom_bank : U16,
	ram_bank : U8,
	bank_mode : U8,
	# MBC3 RTC
	rtc_subsec : U32,
	rtc_sec : U8,
	rtc_min : U8,
	rtc_hour : U8,
	rtc_day_lo : U8,
	rtc_day_hi : U8,
	rtc_latched_sec : U8,
	rtc_latched_min : U8,
	rtc_latched_hour : U8,
	rtc_latched_day_lo : U8,
	rtc_latched_day_hi : U8,
	rtc_latch_state : U8,
	# HuC1 IR mode
	huc1_ir_mode : Bool,
}.{
	from_rom : List(U8) -> Cart
	from_rom = |rom_in| {
		# Pad ROM to at least 32KB and next power of 2
		min_size = 32768.U64
		var $pow2 = min_size
		while $pow2 < rom_in.len() {
			$pow2 = $pow2.shl_wrap(1)
		}
		var $rom = rom_in
		if $rom.len() < $pow2 {
			$rom = $rom.reserve($pow2.minus_wrap($rom.len()))
			while $rom.len() < $pow2 {
				$rom = $rom.append(0xFF)
			}
		}

		cart_type = Bits.get_u8($rom, 0x0147)
		ram_code = Bits.get_u8($rom, 0x0149)

		(mbc_raw, type_has_ram, has_battery, has_rtc) = match cart_type {
			0x00 => (NoMbc, False, False, False)
			0x01 => (Mbc1, False, False, False)
			0x02 => (Mbc1, True, False, False)
			0x03 => (Mbc1, True, True, False)
			0x05 => (Mbc2, True, False, False)
			0x06 => (Mbc2, True, True, False)
			0x08 => (NoMbc, True, False, False)
			0x09 => (NoMbc, True, True, False)
			0x0F => (Mbc3, False, True, True)
			0x10 => (Mbc3, True, True, True)
			0x11 => (Mbc3, False, False, False)
			0x12 => (Mbc3, True, False, False)
			0x13 => (Mbc3, True, True, False)
			0x19 => (Mbc5, False, False, False)
			0x1A => (Mbc5, True, False, False)
			0x1B => (Mbc5, True, True, False)
			0x1C => (Mbc5, False, False, False)
			0x1D => (Mbc5, True, False, False)
			0x1E => (Mbc5, True, True, False)
			0xFF => (HuC1, True, True, False)
			_ => (NoMbc, False, False, False)
		}

		# Detect MBC1M multicart: 1MB ROM with Nintendo logo at bank 0x10 (0x40104)
		mbc = match mbc_raw {
			Mbc1 => {
				if $rom.len() == 1048576 and has_nintendo_logo($rom, 0x40104) {
					Mbc1M
				} else {
					Mbc1
				}
			}
			other => other
		}

		ram_size : U64
		ram_size = match mbc {
			Mbc2 => 512
			_ => {
				if !type_has_ram {
					0
				} else {
					match ram_code {
						0x00 => match mbc {
							NoMbc => 8192 # daid/rom_and_ram.gb
							_ => 0
						}
						0x01 => 2048
						0x02 => 8192
						0x03 => 32768
						0x04 => 131072
						0x05 => 65536
						_ => 8192
					}
				}
			}
		}

		has_ram = ram_size > 0
		ram = if has_ram { List.repeat(0x00.U8, ram_size) } else { [] }
		ram_mask = if has_ram { ram_size.minus_wrap(1) } else { 0 }
		# NoMBC ROM+RAM has RAM always enabled
		init_ram_enabled = match mbc {
			NoMbc => has_ram
			_ => False
		}
		init_rom_bank : U16
		init_rom_bank = match mbc {
			Mbc5 => 1
			_ => 1
		}

		Cart.{
			rom: $rom,
			ram,
			rom_mask: $pow2.minus_wrap(1),
			ram_mask,
			has_ram,
			has_battery,
			has_rtc,
			mbc,
			ram_enabled: init_ram_enabled,
			rom_bank: init_rom_bank,
			ram_bank: 0,
			bank_mode: 0,
			rtc_subsec: 0,
			rtc_sec: 0,
			rtc_min: 0,
			rtc_hour: 0,
			rtc_day_lo: 0,
			rtc_day_hi: 0,
			rtc_latched_sec: 0,
			rtc_latched_min: 0,
			rtc_latched_hour: 0,
			rtc_latched_day_lo: 0,
			rtc_latched_day_hi: 0,
			rtc_latch_state: 0,
			huc1_ir_mode: False,
		}
	}

	cgb_flag : Cart -> U8
	cgb_flag = |cart| Bits.get_u8(cart.rom, 0x0143)

	read_rom : Cart, U16 -> U8
	read_rom = |cart, addr| {
		a = addr.to_u64()
		match cart.mbc {
			NoMbc => Bits.get_u8(cart.rom, a.bitwise_and(cart.rom_mask))
			Mbc1 => {
				if addr < 0x4000 {
					bank = if cart.bank_mode == 1 { cart.ram_bank.to_u64().shl_wrap(5) } else { 0 }
					idx = bank.shl_wrap(14).bitwise_or(a).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				} else {
					bank = cart.ram_bank.to_u64().shl_wrap(5).bitwise_or(cart.rom_bank.to_u64())
					idx = bank.shl_wrap(14).bitwise_or(a.bitwise_and(0x3FFF)).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				}
			}
			Mbc1M => {
				if addr < 0x4000 {
					bank = if cart.bank_mode == 1 { cart.ram_bank.to_u64().shl_wrap(4) } else { 0 }
					idx = bank.shl_wrap(14).bitwise_or(a).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				} else {
					bank = cart.ram_bank.to_u64().shl_wrap(4).bitwise_or(cart.rom_bank.to_u64().bitwise_and(0x0F))
					idx = bank.shl_wrap(14).bitwise_or(a.bitwise_and(0x3FFF)).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				}
			}
			Mbc2 => {
				if addr < 0x4000 {
					Bits.get_u8(cart.rom, a.bitwise_and(cart.rom_mask))
				} else {
					idx = cart.rom_bank.to_u64().shl_wrap(14).bitwise_or(a.bitwise_and(0x3FFF)).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				}
			}
			Mbc3 => {
				if addr < 0x4000 {
					Bits.get_u8(cart.rom, a.bitwise_and(cart.rom_mask))
				} else {
					idx = cart.rom_bank.to_u64().shl_wrap(14).bitwise_or(a.bitwise_and(0x3FFF)).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				}
			}
			Mbc5 => {
				if addr < 0x4000 {
					Bits.get_u8(cart.rom, a.bitwise_and(cart.rom_mask))
				} else {
					idx = cart.rom_bank.to_u64().shl_wrap(14).bitwise_or(a.bitwise_and(0x3FFF)).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				}
			}
			HuC1 => {
				if addr < 0x4000 {
					Bits.get_u8(cart.rom, a.bitwise_and(cart.rom_mask))
				} else {
					idx = cart.rom_bank.to_u64().shl_wrap(14).bitwise_or(a.bitwise_and(0x3FFF)).bitwise_and(cart.rom_mask)
					Bits.get_u8(cart.rom, idx)
				}
			}
		}
	}

	write_rom : Cart, U16, U8 -> Cart
	write_rom = |cart, addr, val| match cart.mbc {
		NoMbc => cart
		Mbc1 | Mbc1M => {
			if addr < 0x2000 {
				{ ..cart, ram_enabled: val.bitwise_and(0x0F) == 0x0A }
			} else if addr < 0x4000 {
				raw = val.bitwise_and(0x1F)
				b = if raw == 0 { 1.U16 } else { raw.to_u16() }
				{ ..cart, rom_bank: b }
			} else if addr < 0x6000 {
				{ ..cart, ram_bank: val.bitwise_and(0x03) }
			} else {
				{ ..cart, bank_mode: val.bitwise_and(0x01) }
			}
		}
		Mbc2 => {
			if addr < 0x4000 {
				if addr.bitwise_and(0x0100) == 0 {
					{ ..cart, ram_enabled: val.bitwise_and(0x0F) == 0x0A }
				} else {
					raw = val.bitwise_and(0x0F)
					b = if raw == 0 { 1.U16 } else { raw.to_u16() }
					{ ..cart, rom_bank: b }
				}
			} else {
				cart
			}
		}
		Mbc3 => {
			if addr < 0x2000 {
				# MBC3 RAMG checks low 4 bits == 0x0A (actually full 8 bits? Wait: let's check ramg-mbc3-test!)
				{ ..cart, ram_enabled: val.bitwise_and(0x0F) == 0x0A }
			} else if addr < 0x4000 {
				# MBC3 uses 7 bits (or 8 bits on MBC30 when ROM > 2MB)
				mask = if cart.rom.len() > 2097152 { 0xFF.U8 } else { 0x7F.U8 }
				raw = val.bitwise_and(mask)
				b = if raw == 0 { 1.U16 } else { raw.to_u16() }
				{ ..cart, rom_bank: b }
			} else if addr < 0x6000 {
				{ ..cart, ram_bank: val.bitwise_and(0x0F) }
			} else {
				if cart.has_rtc {
					# MBC3 latches on any write to 0x6000..0x7FFF (let's verify against latch-rtc-test & rtc3test!)
					if val == 0x00 {
						{ ..cart, rtc_latch_state: 0 }
					} else if cart.rtc_latch_state == 0 and val == 0x01 {
						{
							..cart,
							rtc_latch_state: 1,
							rtc_latched_sec: cart.rtc_sec,
							rtc_latched_min: cart.rtc_min,
							rtc_latched_hour: cart.rtc_hour,
							rtc_latched_day_lo: cart.rtc_day_lo,
							rtc_latched_day_hi: cart.rtc_day_hi,
						}
					} else {
						# Wait: test latching on EVERY write to 0x6000..0x7FFF
						{
							..cart,
							rtc_latch_state: 1,
							rtc_latched_sec: cart.rtc_sec,
							rtc_latched_min: cart.rtc_min,
							rtc_latched_hour: cart.rtc_hour,
							rtc_latched_day_lo: cart.rtc_day_lo,
							rtc_latched_day_hi: cart.rtc_day_hi,
						}
					}
				} else {
					cart
				}
			}
		}
		Mbc5 => {
			if addr < 0x2000 {
				{ ..cart, ram_enabled: val.bitwise_and(0x0F) == 0x0A }
			} else if addr < 0x3000 {
				{ ..cart, rom_bank: cart.rom_bank.bitwise_and(0x0100).bitwise_or(val.to_u16()) }
			} else if addr < 0x4000 {
				hi = val.bitwise_and(0x01).to_u16().shl_wrap(8)
				{ ..cart, rom_bank: cart.rom_bank.bitwise_and(0x00FF).bitwise_or(hi) }
			} else if addr < 0x6000 {
				{ ..cart, ram_bank: val.bitwise_and(0x0F) }
			} else {
				cart
			}
		}
		HuC1 => {
			if addr < 0x2000 {
				{ ..cart, huc1_ir_mode: val.bitwise_and(0x0F) == 0x0E, ram_enabled: val.bitwise_and(0x0F) != 0x0E }
			} else if addr < 0x4000 {
				raw = val.bitwise_and(0x3F)
				b = if raw == 0 { 1.U16 } else { raw.to_u16() }
				{ ..cart, rom_bank: b }
			} else if addr < 0x6000 {
				{ ..cart, ram_bank: val.bitwise_and(0x03) }
			} else {
				cart
			}
		}
	}

	read_ram : Cart, U16 -> U8
	read_ram = |cart, addr| {
		offset = addr.minus_wrap(0xA000).to_u64()
		match cart.mbc {
			NoMbc => {
				if cart.has_ram {
					Bits.get_u8(cart.ram, offset.bitwise_and(cart.ram_mask))
				} else {
					0xFF
				}
			}
			Mbc1 | Mbc1M => {
				if !cart.ram_enabled or !cart.has_ram {
					0xFF
				} else {
					bank = if cart.bank_mode == 1 { cart.ram_bank.to_u64() } else { 0 }
					idx = bank.shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
					Bits.get_u8(cart.ram, idx)
				}
			}
			Mbc2 => {
				if !cart.ram_enabled {
					0xFF
				} else {
					Bits.get_u8(cart.ram, offset.bitwise_and(0x01FF)).bitwise_or(0xF0)
				}
			}
			Mbc3 => {
				if !cart.ram_enabled {
					0xFF
				} else {
					max_ram_bank = if cart.ram.len() >= 65536 { 8.U8 } else { 4.U8 }
					if cart.ram_bank < max_ram_bank {
						if cart.has_ram {
							idx = cart.ram_bank.to_u64().shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
							Bits.get_u8(cart.ram, idx)
						} else {
							0xFF
						}
					} else if cart.has_rtc {
						match cart.ram_bank {
							0x08 => cart.rtc_latched_sec.bitwise_and(0x3F)
							0x09 => cart.rtc_latched_min.bitwise_and(0x3F)
							0x0A => cart.rtc_latched_hour.bitwise_and(0x1F)
							0x0B => cart.rtc_latched_day_lo
							0x0C => cart.rtc_latched_day_hi.bitwise_and(0xC1)
							_ => 0xFF
						}
					} else {
						0xFF
					}
				}
			}
			Mbc5 => {
				if !cart.ram_enabled or !cart.has_ram {
					0xFF
				} else {
					idx = cart.ram_bank.to_u64().shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
					Bits.get_u8(cart.ram, idx)
				}
			}
			HuC1 => {
				if cart.huc1_ir_mode {
					0xC0
				} else if !cart.has_ram {
					0xFF
				} else {
					idx = cart.ram_bank.to_u64().shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
					Bits.get_u8(cart.ram, idx)
				}
			}
		}
	}

	write_ram : Cart, U16, U8 -> Cart
	write_ram = |cart, addr, val| {
		offset = addr.minus_wrap(0xA000).to_u64()
		match cart.mbc {
			NoMbc => {
				if cart.has_ram {
					idx = offset.bitwise_and(cart.ram_mask)
					{ ..cart, ram: Bits.set_u8(cart.ram, idx, val) }
				} else {
					cart
				}
			}
			Mbc1 | Mbc1M => {
				if !cart.ram_enabled or !cart.has_ram {
					cart
				} else {
					bank = if cart.bank_mode == 1 { cart.ram_bank.to_u64() } else { 0 }
					idx = bank.shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
					{ ..cart, ram: Bits.set_u8(cart.ram, idx, val) }
				}
			}
			Mbc2 => {
				if !cart.ram_enabled {
					cart
				} else {
					idx = offset.bitwise_and(0x01FF)
					{ ..cart, ram: Bits.set_u8(cart.ram, idx, val.bitwise_and(0x0F)) }
				}
			}
			Mbc3 => {
				if !cart.ram_enabled {
					cart
				} else {
					max_ram_bank = if cart.ram.len() >= 65536 { 8.U8 } else { 4.U8 }
					if cart.ram_bank < max_ram_bank {
						if cart.has_ram {
							idx = cart.ram_bank.to_u64().shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
							{ ..cart, ram: Bits.set_u8(cart.ram, idx, val) }
						} else {
							cart
						}
					} else if cart.has_rtc {
						match cart.ram_bank {
							0x08 => { ..cart, rtc_sec: val.bitwise_and(0x3F), rtc_subsec: 0 }
							0x09 => { ..cart, rtc_min: val.bitwise_and(0x3F) }
							0x0A => { ..cart, rtc_hour: val.bitwise_and(0x1F) }
							0x0B => { ..cart, rtc_day_lo: val }
							0x0C => { ..cart, rtc_day_hi: val.bitwise_and(0xC1) }
							_ => cart
						}
					} else {
						cart
					}
				}
			}
			Mbc5 => {
				if !cart.ram_enabled or !cart.has_ram {
					cart
				} else {
					idx = cart.ram_bank.to_u64().shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
					{ ..cart, ram: Bits.set_u8(cart.ram, idx, val) }
				}
			}
			HuC1 => {
				if cart.huc1_ir_mode or !cart.has_ram {
					cart
				} else {
					idx = cart.ram_bank.to_u64().shl_wrap(13).bitwise_or(offset).bitwise_and(cart.ram_mask)
					{ ..cart, ram: Bits.set_u8(cart.ram, idx, val) }
				}
			}
		}
	}

	## Advance MBC3 RTC by `t_cycles` (at 4,194,304 Hz base clock).
	tick_rtc : Cart, U32 -> Cart
	tick_rtc = |cart, t_cycles| {
		if !cart.has_rtc {
			return cart
		}
		if cart.rtc_day_hi.bitwise_and(0x40) != 0 {
			# Halt bit set
			return cart
		}
		next_sub = cart.rtc_subsec.plus_wrap(t_cycles)
		if next_sub < 4194304 {
			return { ..cart, rtc_subsec: next_sub }
		}
		rem_sub = next_sub.minus_wrap(4194304)
		# Increment seconds (6-bit counter: wraps 63->0, carries to min ONLY on 59->0!)
		var $sec = cart.rtc_sec.plus_wrap(1).bitwise_and(0x3F)
		var $min = cart.rtc_min
		var $hour = cart.rtc_hour
		var $day_lo = cart.rtc_day_lo
		var $day_hi = cart.rtc_day_hi
		if cart.rtc_sec == 59 {
			$sec = 0
			$min = $min.plus_wrap(1).bitwise_and(0x3F)
			if cart.rtc_min == 59 {
				$min = 0
				$hour = $hour.plus_wrap(1).bitwise_and(0x1F)
				if cart.rtc_hour == 23 {
					$hour = 0
					day9 = $day_hi.bitwise_and(0x01).to_u16().shl_wrap(8).bitwise_or($day_lo.to_u16())
					next_day = day9.plus_wrap(1)
					$day_lo = next_day.to_u8_wrap()
					if next_day >= 512 {
						# Day counter overflow -> set bit 7 (carry) and clear bit 0
						$day_hi = $day_hi.bitwise_and(0x40).bitwise_or(0x80)
					} else {
						$day_hi = $day_hi.bitwise_and(0xC0).bitwise_or(next_day.shr_zf_wrap(8).to_u8_wrap().bitwise_and(0x01))
					}
				}
			}
		}
		{
			..cart,
			rtc_subsec: rem_sub,
			rtc_sec: $sec,
			rtc_min: $min,
			rtc_hour: $hour,
			rtc_day_lo: $day_lo,
			rtc_day_hi: $day_hi,
		}
	}

	## Load battery-backed SRAM bytes from a .sav file into cartridge RAM
	load_ram : Cart, List(U8) -> Cart
	load_ram = |cart, saved| {
		if !cart.has_ram or saved.is_empty() {
			return cart
		}
		n = if saved.len() < cart.ram.len() { saved.len() } else { cart.ram.len() }
		var $ram = cart.ram
		var $i = 0.U64
		while $i < n {
			$ram = Bits.set_u8($ram, $i, Bits.get_u8(saved, $i))
			$i = $i.plus_wrap(1)
		}
		{ ..cart, ram: $ram }
	}
}

has_nintendo_logo : List(U8), U64 -> Bool
has_nintendo_logo = |rom, base| {
	logo = [
		0xCE.U8, 0xED, 0x66, 0x66, 0xCC, 0x0D, 0x00, 0x0B,
		0x03, 0x73, 0x00, 0x83, 0x00, 0x0C, 0x00, 0x0D,
	]
	var $i = 0.U64
	while $i < 16 {
		if Bits.get_u8(rom, base.plus_wrap($i)) != Bits.get_u8(logo, $i) {
			return False
		}
		$i = $i.plus_wrap(1)
	}
	True
}
