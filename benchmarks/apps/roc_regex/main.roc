app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	rx: ".upstream/package/main.roc",
}

import rx.Regex

build_corpus : U64 -> List(U8)
build_corpus = |lines| {
	var $s = Str.with_capacity(lines * 96)
	var $i = 0.U64
	while $i < lines {
		$s = Str.concat($s, "2026-12-10T14:")
		$s = Str.concat($s, (($i % 50) + 10).to_str())
		$s = Str.concat($s, ":0")
		$s = Str.concat($s, ($i % 9).to_str())
		$s = Str.concat($s, "Z ip=10.")
		$s = Str.concat($s, ($i % 250).to_str())
		$s = Str.concat($s, ".")
		$s = Str.concat($s, (($i * 7) % 250).to_str())
		$s = Str.concat($s, ".42 user=dev")
		$s = Str.concat($s, ($i % 99).to_str())
		$s = Str.concat($s, "@roc-lang.org path=/api/v2/items/")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, " status=")
		$s = Str.concat($s, if ($i % 7) == 0 { "503" } else { "200" })
		$s = Str.concat($s, "\n")
		$i = $i + 1
	}
	Str.to_utf8($s)
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	corpus = build_corpus(1500 + extra * 50)

	patterns = [
		"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z",
		"10\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}",
		"[a-z]+[0-9]+@[a-z-]+\\.[a-z]+",
		"/api/v[0-9]+/[a-z]+/[0-9]+",
		"status=(200|503)",
	]

	var $matches = 0.U64
	var $span_sum = 0.U64
	for pat_str in patterns {
		match Regex.compile(pat_str) {
			Ok(pat) => {
				spans = Regex.find_all(pat, corpus)
				$matches = $matches + List.len(spans)
				for sp in spans {
					$span_sum = $span_sum.plus_wrap(sp.end - sp.start)
				}
			}
			Err(_) => {}
		}
	}

	"roc_regex=${$matches.to_str()}:${$span_sum.to_str()}"
}
