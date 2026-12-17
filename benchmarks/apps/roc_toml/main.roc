app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	toml: ".upstream/package/main.roc",
}

import toml.Toml

build_toml : U64 -> Str
build_toml = |services| {
	var $s = Str.with_capacity(services * 180)
	$s = Str.concat($s, "# Cluster manifest\ntitle = \"roc-bench-cluster\"\nversion = 2\n\n")
	var $i = 0.U64
	while $i < services {
		$s = Str.concat($s, "[[service]]\nname = \"svc-")
		$s = Str.concat($s, $i.to_str())
		$s = Str.concat($s, "\"\nport = ")
		$s = Str.concat($s, (8000 + $i).to_str())
		$s = Str.concat($s, "\nenabled = true\nweights = [1, 2, 3, ")
		$s = Str.concat($s, ($i % 19).to_str())
		$s = Str.concat($s, "]\nmeta = { region = \"us-west\", tier = ")
		$s = Str.concat($s, ($i % 4).to_str())
		$s = Str.concat($s, " }\n\n")
		$i = $i + 1
	}
	$s
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	doc_str = build_toml(140 + extra * 5)

	var $ok_cnt = 0.U64
	var $port_sum = 0.I64
	var $name_bytes = 0.U64
	var $rep = 0.U64
	while $rep < 6 {
		doc = match Toml.parse(doc_str) {
			Ok(d) => d
			Err(_) => crash "Toml.parse failed"
		}
		$ok_cnt = $ok_cnt + 1
		match Toml.get(doc, ["title"]) {
			Ok(String(t)) => { $name_bytes = $name_bytes + Str.count_utf8_bytes(t) }
			_ => crash "missing title"
		}
		match Toml.get(doc, ["service"]) {
			Ok(Array(svcs)) => {
				for svc in svcs {
					match svc {
						Table(tbl) => {
							match Dict.get(tbl, "port") {
								Ok(Integer(p)) => { $port_sum = $port_sum.plus_wrap(p) }
								_ => crash "missing service port"
							}
							match Dict.get(tbl, "name") {
								Ok(String(nm)) => { $name_bytes = $name_bytes + Str.count_utf8_bytes(nm) }
								_ => crash "missing service name"
							}
						}
						_ => crash "service item not a table"
					}
				}
			}
			_ => crash "missing service array"
		}
		$rep = $rep + 1
	}

	"roc_toml=${$ok_cnt.to_str()}:${$port_sum.to_str()}:${$name_bytes.to_str()}"
}
