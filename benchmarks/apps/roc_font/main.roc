app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	font: ".upstream/package/main.roc",
}

import font.Font

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	reps = 24.U64 + extra * 2

	sans = Font.sans
	serif = Font.serif
	mono = Font.mono

	plan_sans = Font.plan(sans, Font.ShapeOptions.{})
	plan_serif = Font.plan(serif, Font.ShapeOptions.{})
	plan_mono = Font.plan(mono, Font.ShapeOptions.{})

	paragraphs = [
		"The quick brown fox jumps over the lazy dog; office waffle affine -> => != <= >= 0123456789.",
		"AVATAR Wave Type To We Yo: typography kerning pairs, café résumé naïve über Straße.",
		"fn compile_pipeline(ir: &[Block]) -> Result<Object, Error> { ir.iter().map(|b| b.opt()).collect() }",
		"Efficiency of differential rendering depends on accurate glyph metrics, advances, and outline ink boxes.",
	]

	var $glyph_total = 0.U64
	var $adv_sum = 0.I64
	var $ink_sum = 0.I64

	var $r = 0.U64
	while $r < reps {
		for text in paragraphs {
			r1 = Font.shape_planned(sans, plan_sans, text)
			r2 = Font.shape_planned(serif, plan_serif, text)
			r3 = Font.shape_planned(mono, plan_mono, text)

			$glyph_total = $glyph_total + List.len(r1.glyphs) + List.len(r2.glyphs) + List.len(r3.glyphs)
			for a in r1.advances {
				$adv_sum = $adv_sum.plus_wrap(a.x.to_i64())
			}
			for a in r2.advances {
				$adv_sum = $adv_sum.plus_wrap(a.x.to_i64())
			}
			for a in r3.advances {
				$adv_sum = $adv_sum.plus_wrap(a.x.to_i64())
			}
		}
		$r = $r + 1
	}

	# Also query glyph outline extents across ASCII printable range
	var $cp = 33.U32
	while $cp < 127 {
		match Font.glyph(sans, $cp) {
			Ok(gid) => {
				match Font.extents(sans, gid) {
					Extents(ex) => {
						$ink_sum = $ink_sum.plus_wrap((ex.x_max - ex.x_min).to_i64()).plus_wrap((ex.y_max - ex.y_min).to_i64())
					}
					Empty => {}
					Unknown => {}
				}
			}
			Err(Missing) => {}
		}
		$cp = $cp + 1
	}

	"roc_font=${$glyph_total.to_str()}:${$adv_sum.to_str()}:${$ink_sum.to_str()}"
}
