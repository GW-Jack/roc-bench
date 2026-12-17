app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	parser: ".upstream/package/main.roc",
}

import parser.CSV
import parser.JsonValue
import parser.Markdown
import parser.Html

build_csv : U64 -> Str
build_csv = |rows| {
	var $s = Str.with_capacity(rows * 64)
	$s = Str.concat($s, "id,region,service,latency_ms,status,note\n")
	var $i = 0.U64
	while $i < rows {
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, ",us-west-01,svc-")
		$s = Str.concat($s, ($i % 17).to_str())
		$s = Str.concat($s, ",")
		$s = Str.concat($s, (($i * 37) % 250).to_str())
		$s = Str.concat($s, ",\"ok,healthy\",\"batch #")
		$s = Str.concat($s, ($i % 97).to_str())
		$s = Str.concat($s, "\"\n")
		$i = $i + 1
	}
	$s
}

build_json : U64 -> Str
build_json = |items| {
	var $s = Str.with_capacity(items * 96)
	$s = Str.concat($s, "{\"cluster\":\"prod-west\",\"items\":[")
	var $i = 0.U64
	while $i < items {
		if $i > 0 {
			$s = Str.concat($s, ",")
		}
		$s = Str.concat($s, "{\"id\":")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, ",\"ok\":true,\"score\":")
		$s = Str.concat($s, (($i * 13) % 100).to_str())
		$s = Str.concat($s, ".25,\"tags\":[\"alpha\",\"beta\",\"n")
		$s = Str.concat($s, ($i % 31).to_str())
		$s = Str.concat($s, "\"]}")
		$i = $i + 1
	}
	Str.concat($s, "]}")
}

build_markdown : U64 -> Str
build_markdown = |sections| {
	var $s = Str.with_capacity(sections * 160)
	var $i = 0.U64
	while $i < sections {
		$s = Str.concat($s, "## Section ")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, "\n\nThis is **bold** and *italic* with `inline_code_")
		$s = Str.concat($s, ($i % 19).to_str())
		$s = Str.concat($s, "` and a [link](https://example.org/p/")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, ").\n\n- item one\n- item two\n- item three\n\n")
		$i = $i + 1
	}
	$s
}

build_html : U64 -> Str
build_html = |cards| {
	var $s = Str.with_capacity(cards * 128)
	$s = Str.concat($s, "<!doctype html><html><body><main id=\"app\">")
	var $i = 0.U64
	while $i < cards {
		$s = Str.concat($s, "<article class=\"card\" data-id=\"")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, "\"><h3>Node ")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, "</h3><p>Status: <strong>ok</strong></p></article>")
		$i = $i + 1
	}
	Str.concat($s, "</main></body></html>")
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	csv_doc = build_csv(320 + extra * 10)
	json_doc = build_json(220 + extra * 8)
	md_doc = build_markdown(90 + extra * 4)
	html_doc = build_html(120 + extra * 4)

	var $csv_chk = 0.U64
	var $json_items = 0.U64
	var $md_blocks = 0.U64
	var $html_ok = 0.U64

	var $rep = 0.U64
	while $rep < 4 {
		rows = match CSV.parse_string_records(csv_doc, {}) {
			Ok(r) => r
			Err(_) => crash "CSV.parse_string_records failed"
		}
		for row in rows {
			for field in row {
				$csv_chk = $csv_chk.times_wrap(131).plus_wrap(Str.count_utf8_bytes(field))
			}
		}

		jval = match JsonValue.parse_str(json_doc, {}) {
			Ok(v) => v
			Err(_) => crash "JsonValue.parse_str failed"
		}
		jlist = match JsonValue.get(jval, "items") {
			Ok(items_v) => match JsonValue.as_list(items_v) {
				Ok(xs) => xs
				Err(_) => crash "items not a list"
			}
			Err(_) => crash "missing items"
		}
		$json_items = $json_items + List.len(jlist) + List.len(JsonValue.keys(jval))

		md_nodes = Markdown.parse_str(md_doc, {})
		$md_blocks = $md_blocks + List.len(md_nodes)

		match Html.parse_str(html_doc, {}) {
			Ok(_) => { $html_ok = $html_ok + 1 }
			Err(_) => crash "Html.parse_str failed"
		}
		$rep = $rep + 1
	}

	"roc_parser=${$csv_chk.to_str()}:${$json_items.to_str()}:${$md_blocks.to_str()}:${$html_ok.to_str()}"
}
