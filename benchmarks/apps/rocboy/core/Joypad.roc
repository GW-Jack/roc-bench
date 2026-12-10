Joypad := {
	select : U8, # bits 4-5 of P1 (0 = selected)
	buttons : U8, # bit 0..3 = Right,Left,Up,Down; bit 4..7 = A,B,Select,Start (1 = pressed)
	prev_low : U8,
}.{
	new : () -> Joypad
	new = || Joypad.{
		select: 0x00,
		buttons: 0x00,
		prev_low: 0x0F,
	}

	read_p1 : Joypad -> U8
	read_p1 = |jp| {
		low = compute_low(jp.select, jp.buttons)
		(0xC0.U8).bitwise_or(jp.select.bitwise_and(0x30)).bitwise_or(low)
	}

	## Write P1; returns (updated Joypad, whether Joypad IRQ triggered on falling edge)
	write_p1 : Joypad, U8 -> (Joypad, Bool)
	write_p1 = |jp, val| {
		new_sel = val.bitwise_and(0x30)
		new_low = compute_low(new_sel, jp.buttons)
		# Falling edge on any of bits 0..3 triggers Joypad interrupt
		irq = jp.prev_low.bitwise_and(new_low.bitwise_not()) != 0
		({ ..jp, select: new_sel, prev_low: new_low }, irq)
	}

	## Update pressed buttons bitmask; returns (updated Joypad, IRQ triggered)
	set_buttons : Joypad, U8 -> (Joypad, Bool)
	set_buttons = |jp, new_buttons| {
		new_low = compute_low(jp.select, new_buttons)
		irq = jp.prev_low.bitwise_and(new_low.bitwise_not()) != 0
		({ ..jp, buttons: new_buttons, prev_low: new_low }, irq)
	}
}

compute_low : U8, U8 -> U8
compute_low = |select, buttons| {
	var $low = 0x0F.U8
	if select.bitwise_and(0x10) == 0 {
		# D-pad selected (bits 0..3 of buttons -> active low)
		$low = $low.bitwise_and(buttons.bitwise_and(0x0F).bitwise_not())
	}
	if select.bitwise_and(0x20) == 0 {
		# Action buttons selected (bits 4..7 of buttons -> active low)
		$low = $low.bitwise_and(buttons.shr_zf_wrap(4).bitwise_and(0x0F).bitwise_not())
	}
	$low.bitwise_and(0x0F)
}
