app [run!] { pf: platform "../../platform/main.roc" }

World : {
	tick : U64,
	px : I64,
	py : I64,
	vx : I64,
	vy : I64,
	hp : I64,
	mana : I64,
	score : I64,
	combo : I64,
	shield : I64,
	bonus : I64,
	rng : U64,
}

# Non-trivial multi-branch world tick returning a large by-memory aggregate (96B)
step_world : World, U64 -> World
step_world = |w, mode| {
	s1 = w.rng.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
	ev = (s1.shr_wrap(24)) % 16
	dvx = ((s1.shr_wrap(16) % 7).to_i64_wrap()) - 3
	dvy = ((s1.shr_wrap(8) % 7).to_i64_wrap()) - 3

	nvx0 = w.vx + dvx + (if mode == 1 { 1 } else { 0 })
	nvy0 = w.vy + dvy - (if mode == 2 { 1 } else { 0 })
	nvx = if nvx0 > 20 { 20 } else if nvx0 < -20 { -20 } else { nvx0 }
	nvy = if nvy0 > 20 { 20 } else if nvy0 < -20 { -20 } else { nvy0 }

	npx0 = w.px + nvx
	npy0 = w.py + nvy
	npx = if npx0 > 1000 { 1000 - (npx0 - 1000) } else if npx0 < -1000 { -1000 - (npx0 + 1000) } else { npx0 }
	npy = if npy0 > 1000 { 1000 - (npy0 - 1000) } else if npy0 < -1000 { -1000 - (npy0 + 1000) } else { npy0 }

	dmg = if ev < 3 { (ev + 2).to_i64_wrap() * 5 } else { 0 }
	absorbed = if dmg <= w.shield { dmg } else { w.shield }
	rem_dmg = dmg - absorbed
	nshield0 = w.shield - absorbed + (if ev == 12 { 15 } else { 0 })
	nshield = if nshield0 > 100 { 100 } else { nshield0 }

	nhp0 = w.hp - rem_dmg + (if ev == 14 and w.mana >= 10 { 12 } else { 0 })
	nhp = if nhp0 <= 0 { 100 } else if nhp0 > 200 { 200 } else { nhp0 }

	nmana0 = w.mana + 3 - (if ev == 14 and w.mana >= 10 { 10 } else { 0 }) - (if ev == 13 and w.mana >= 20 { 20 } else { 0 })
	nmana = if nmana0 > 100 { 100 } else if nmana0 < 0 { 0 } else { nmana0 }

	ncombo = if rem_dmg > 0 { 0 } else if ev >= 6 and ev <= 11 { w.combo + 1 } else { w.combo }
	gain = if ev == 13 and w.mana >= 20 {
		50 + ncombo * 4
	} else if ev >= 6 and ev <= 11 {
		10 + ncombo * 2
	} else {
		1
	}
	nbonus = w.bonus + (if (npx + npy) % 17 == 0 { 7 } else { 0 })

	{
		tick: w.tick + 1,
		px: npx,
		py: npy,
		vx: nvx,
		vy: nvy,
		hp: nhp,
		mana: nmana,
		score: w.score + gain,
		combo: ncombo,
		shield: nshield,
		bonus: nbonus,
		rng: s1,
	}
}

# Straight-line Box update wrappers (TEA/model update pattern -> box_reuse + return_slot)
update_world_normal : Box(World) -> Box(World)
update_world_normal = |bw| {
	w = Box.unbox(bw)
	Box.box(step_world(w, 0))
}

update_world_boost : Box(World) -> Box(World)
update_world_boost = |bw| {
	w = Box.unbox(bw)
	Box.box(step_world(w, 1))
}

update_world_brake : Box(World) -> Box(World)
update_world_brake = |bw| {
	w = Box.unbox(bw)
	Box.box(step_world(w, 2))
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	steps = 1500000.U64 + extra * 50000

	var $bw = Box.box({
		tick: 0.U64,
		px: 0.I64,
		py: 0.I64,
		vx: 2.I64,
		vy: -1.I64,
		hp: 150.I64,
		mana: 50.I64,
		score: 0.I64,
		combo: 0.I64,
		shield: 25.I64,
		bonus: 0.I64,
		rng: 0x13579bdf2468ace1.U64.plus_wrap(extra * 7919),
	})

	var $i = 0.U64
	while $i < steps {
		m = $i % 3
		$bw = if m == 0 {
			update_world_normal($bw)
		} else if m == 1 {
			update_world_boost($bw)
		} else {
			update_world_brake($bw)
		}
		$i = $i + 1
	}

	final = Box.unbox($bw)
	chk = final.px.to_u64_wrap()
		.times_wrap(131).plus_wrap(final.py.to_u64_wrap())
		.times_wrap(131).plus_wrap(final.mana.to_u64_wrap())
		.times_wrap(131).plus_wrap(final.shield.to_u64_wrap())
		.times_wrap(131).plus_wrap(final.bonus.to_u64_wrap())
	"box_ecs_sim=${final.tick.to_str()}:${final.score.to_str()}:${final.hp.to_str()}:${chk.to_str()}"
}
