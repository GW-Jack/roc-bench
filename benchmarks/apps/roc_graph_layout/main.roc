app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	layout: ".upstream/package/main.roc",
}

import layout.Layered
import layout.Route

build_dag : U64, U64 -> { nodes : List({ width : F64, height : F64 }), edges : List({ from : U64, to : U64 }) }
build_dag = |layers, per_layer| {
	n_nodes = layers * per_layer
	var $nodes = List.with_capacity(n_nodes)
	var $i = 0.U64
	while $i < n_nodes {
		w = 72.0.F64 + (($i % 5) * 12).to_f64()
		h = 34.0.F64 + (($i % 3) * 6).to_f64()
		$nodes = List.append($nodes, { width: w, height: h })
		$i = $i + 1
	}

	var $edges = List.with_capacity(n_nodes * 3)
	var $l = 0.U64
	while $l + 1 < layers {
		base = $l * per_layer
		next_base = ($l + 1) * per_layer
		var $u = 0.U64
		while $u < per_layer {
			src = base + $u
			t1 = next_base + (($u + $l) % per_layer)
			t2 = next_base + (($u * 3 + 1) % per_layer)
			$edges = List.append($edges, { from: src, to: t1 })
			if t2 != t1 {
				$edges = List.append($edges, { from: src, to: t2 })
			}
			if $l + 2 < layers and ($u % 3) == 0 {
				t3 = ($l + 2) * per_layer + (($u + 2) % per_layer)
				$edges = List.append($edges, { from: src, to: t3 })
			}
			$u = $u + 1
		}
		$l = $l + 1
	}
	{ nodes: $nodes, edges: $edges }
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	g_small = build_dag(6, 7 + (extra % 2))
	g_med = build_dag(8, 8 + (extra % 2))

	var $pos_total = 0.U64
	var $route_total = 0.U64
	var $layer_total = 0.U64

	var $rep = 0.U64
	while $rep < 3 {
		# 1. Straight-edge Sugiyama layered layout on medium DAG
		in_med = { ..Layered.default_input, graph: g_med }
		st_straight = { ..Layered.default_settings, routing: Straight }
		match Layered.layout(in_med, st_straight, Layered.default_run) {
			Ok(res) => {
				$pos_total = $pos_total + List.len(res.layout.positions)
				$route_total = $route_total + List.len(res.layout.routes)
				$layer_total = $layer_total + List.len(res.layers)
			}
			Err(_) => {}
		}

		# 2. Orthogonal-routed Sugiyama layered layout on smaller DAG
		in_sm = { ..Layered.default_input, graph: g_small }
		st_ortho = { ..Layered.default_settings, routing: Orthogonal(Route.default_settings) }
		match Layered.layout(in_sm, st_ortho, Layered.default_run) {
			Ok(res) => {
				$pos_total = $pos_total + List.len(res.layout.positions)
				$route_total = $route_total + List.len(res.layout.routes)
				$layer_total = $layer_total + List.len(res.layers)
			}
			Err(_) => {}
		}
		$rep = $rep + 1
	}

	"roc_graph_layout=${$pos_total.to_str()}:${$route_total.to_str()}:${$layer_total.to_str()}"
}
