import State
import Cpu
import Joypad

Core :: [].{
	## Run emulation for exactly one frame (70,224 base T-cycles, or until PPU signals frame_ready).
	step_frame : State -> State
	step_frame = |s| {
		var $cur = { ..s, ppu: { ..s.ppu, frame_ready: False } }
		target_t = $cur.total_t_cycles.plus_wrap(70224)
		while !$cur.ppu.frame_ready and $cur.total_t_cycles < target_t {
			$cur = Cpu.step($cur)
		}
		$cur
	}

	update_joypad : State, U8 -> State
	update_joypad = |s, buttons| {
		(jp2, irq) = Joypad.set_buttons(s.joypad, buttons)
		s1 = { ..s, joypad: jp2 }
		s2 = if irq { State.raise_irq(s1, 4) } else { s1 }
		if irq and s2.stopped {
			{ ..s2, stopped: False, ppu: { ..s2.ppu, color_resolver_disabled: False } }
		} else {
			s2
		}
	}
}
