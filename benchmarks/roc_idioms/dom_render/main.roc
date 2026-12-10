app [run!] { pf: platform "../../platform/main.roc" }

Dom := [
	Text(Str),
	Elem(Str, Str, List(Dom)),
]

get_dom : List(Dom), U64 -> Dom
get_dom = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => Dom.Text("")
	}

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

tag_for : U64 -> Str
tag_for = |k|
	if k == 0 {
		"div"
	} else if k == 1 {
		"section"
	} else if k == 2 {
		"article"
	} else {
		"span"
	}

class_for : U64 -> Str
class_for = |k|
	if k == 0 {
		"card"
	} else if k == 1 {
		"panel"
	} else if k == 2 {
		"row"
	} else if k == 3 {
		"badge-primary"
	} else {
		"item-container-wide-layout"
	}

build_dom : U64, U64 -> { node : Dom, state : U64 }
build_dom = |depth, s0| {
	s1 = s0.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
	if depth == 0 {
		v = (s1.shr_wrap(24)) % 10000
		{ node: Dom.Text(Str.concat("val-", v.to_str())), state: s1 }
	} else {
		t = tag_for((s1.shr_wrap(24)) % 4)
		c = class_for((s1.shr_wrap(16)) % 5)
		n_children = 2 + ((s1.shr_wrap(8)) % 3)
		var $kids = List.with_capacity(n_children)
		var $st = s1
		var $i = 0.U64
		while $i < n_children {
			ch = build_dom(depth - 1, $st)
			$kids = List.append($kids, ch.node)
			$st = ch.state
			$i = $i + 1
		}
		{ node: Dom.Elem(t, c, $kids), state: $st }
	}
}

render_dom : Dom -> Str
render_dom = |node|
	match node {
		Dom.Text(s) => s
		Dom.Elem(tag, cls, kids) => {
			var $out = Str.concat("<", tag)
			$out = Str.concat($out, " class=\"")
			$out = Str.concat($out, cls)
			$out = Str.concat($out, "\">")
			n = List.len(kids)
			var $i = 0.U64
			while $i < n {
				$out = Str.concat($out, render_dom(get_dom(kids, $i)))
				$i = $i + 1
			}
			$out = Str.concat($out, "</")
			$out = Str.concat($out, tag)
			Str.concat($out, ">")
		}
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	docs = 1600.U64 + extra * 40

	var $state = 0x1234567890abcdef.U64.plus_wrap(extra * 7919)
	var $total_bytes = 0.U64
	var $chk = 0.U64

	var $d = 0.U64
	while $d < docs {
		built = build_dom(4, $state)
		$state = built.state
		html = render_dom(built.node)
		bytes = Str.to_utf8(html)
		blen = List.len(bytes)
		$total_bytes = $total_bytes + blen
		var $k = 0.U64
		while $k < blen {
			$chk = $chk.times_wrap(131).plus_wrap(get_u8(bytes, $k).to_u64())
			$k = $k + 1
		}
		$d = $d + 1
	}

	"dom_render=${docs.to_str()}:${$total_bytes.to_str()}:${$chk.to_str()}"
}
