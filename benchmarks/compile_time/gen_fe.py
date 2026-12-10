#!/usr/bin/env python3
"""Regenerate the frontend compile-time stress benchmarks (`compile-time` suite).

Each benchmark runs under `roc check --no-cache` (mode = "check") and targets a
distinct frontend/checker scaling axis:
  - dag_modules_50 : 50-module layered diamond DAG (scheduling, checked publication)
  - wide_row_poly  : wide open tag unions + extensible record row-polymorphism + exhaustiveness

Run from this directory: `python3 gen_fe.py`.
"""

import os

MANIFEST = """# roc-bench manifest — frontend compile-time workload ({name}); regenerate with ../gen_fe.py
manifest = {{
    name: "{name}",
    suite: "compile-time",
    mode: "check",
    archetype: "{archetype}",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: [],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}}
"""


def gen_dag_modules_50(base_dir):
    """50 modules arranged in a 10-layer x 5-wide diamond dependency DAG."""
    out_dir = os.path.join(base_dir, "dag_modules_50")
    os.makedirs(out_dir, exist_ok=True)
    layers = 10
    width = 5

    for layer in range(layers):
        for col in range(width):
            mod = f"L{layer}M{col}"
            imports = []
            if layer > 0:
                # Import 3 distinct parents from layer-1 (plus 1 skip-connection from layer-2 when layer >= 2)
                for dc in (0, 1, 2):
                    imports.append(f"L{layer - 1}M{(col + dc) % width}")
                if layer >= 2:
                    imports.append(f"L{layer - 2}M{(col + 3) % width}")

            import_lines = "".join(f"import {imp}\n" for imp in imports)
            if layer == 0:
                compute_body = (
                    f"\t\tval = x.times_wrap({col * 17 + 3}).plus_wrap({col * 31 + 7})\n"
                    f"\t\tMetric.({{ score: val, tag: if val % 2 == 0 {{ Tag.High(val) }} else {{ Tag.Low(val % 97) }} }})\n"
                )
            else:
                calls = []
                for idx, imp in enumerate(imports):
                    calls.append(f"\t\tm{idx} = {imp}.compute(x.plus_wrap({idx * 13 + col + 1}))\n")
                    calls.append(f"\t\ts{idx} = {imp}.extract(m{idx})\n")
                sum_expr = " .plus_wrap(".join(f"s{i}" for i in range(len(imports)))
                # Build clean left-associated plus_wrap chain
                acc = "s0"
                for i in range(1, len(imports)):
                    acc = f"{acc}.plus_wrap(s{i})"
                compute_body = (
                    "".join(calls)
                    + f"\t\tval = ({acc}).times_wrap({layer * 7 + col + 3}).plus_wrap(x)\n"
                    + f"\t\tMetric.({{ score: val, tag: if val % 3 == 0 {{ Tag.High(val) }} else {{ Tag.Low(val % 101) }} }})\n"
                )

            src = f"""{import_lines}{mod} :: [].{{
\tTag := [High(U64), Low(U64)]

\tMetric := {{
\t\tscore : U64,
\t\ttag : Tag,
\t}}

\tcompute : U64 -> Metric
\tcompute = |x| {{
{compute_body}\t}}

\textract : Metric -> U64
\textract = |Metric.(m)| match m.tag {{
\t\tHigh(v) => m.score.plus_wrap(v)
\t\tLow(v) => m.score.bitwise_xor(v.times_wrap(31))
\t}}

\tcombine_list : List(U64) -> U64
\tcombine_list = |xs| {{
\t\tvar $acc = 0.U64
\t\tvar $i = 0.U64
\t\tn = List.len(xs)
\t\twhile $i < n {{
\t\t\tv = List.get(xs, $i) ?? 0
\t\t\t$acc = $acc.plus_wrap(extract(compute(v)))
\t\t\t$i = $i + 1
\t\t}}
\t\t$acc
\t}}
}}
"""
            with open(os.path.join(out_dir, f"{mod}.roc"), "w") as f:
                f.write(src)

    # Top-level app importing all 5 sinks from layer 9
    top_imports = "".join(f"import L{layers - 1}M{c}\n" for c in range(width))
    top_calls = "".join(
        f"\t\tv{c} = L{layers - 1}M{c}.combine_list([seed + {c + 1}, seed + {c + 11}])\n"
        for c in range(width)
    )
    acc = "v0"
    for c in range(1, width):
        acc = f"{acc}.plus_wrap(v{c})"
    main_src = f"""app [run!] {{ pf: platform "../../platform/main.roc" }}

{top_imports}
run! : Str => Str
run! = |input| {{
\tseed = Str.count_utf8_bytes(input) + 42
{top_calls}\ttotal = {acc}
\t"dag_modules_50=${{total.to_str()}}"
}}
"""
    with open(os.path.join(out_dir, "main.roc"), "w") as f:
        f.write(main_src)
    with open(os.path.join(out_dir, "roc-bench.roc"), "w") as f:
        f.write(MANIFEST.format(name="dag_modules_50", archetype="fe/dag-50"))


def gen_wide_row_poly(base_dir):
    """Wide open tag unions (48 tags) + polymorphic extensible records across 32 wide shapes."""
    out_dir = os.path.join(base_dir, "wide_row_poly")
    os.makedirs(out_dir, exist_ok=True)

    n_tags = 48
    n_shapes = 32
    lines = ['app [run!] { pf: platform "../../platform/main.roc" }\n\n']

    # 1. Wide 48-tag union type + multi-stage exhaustive transformers
    tags_decl = ",\n".join(f"\tT{k}(U64)" if k % 2 == 0 else f"\tT{k}({{ a : U64, b : I64 }})" for k in range(n_tags))
    lines.append(f"WideEvent : [\n{tags_decl},\n]\n\n")

    # Builder function producing all 48 tags
    lines.append("make_event : U64, U64 -> WideEvent\n")
    lines.append("make_event = |k, v| match k % 48 {\n")
    for k in range(n_tags):
        if k % 2 == 0:
            lines.append(f"\t{k} => T{k}(v + {k})\n")
        else:
            lines.append(f"\t{k} => T{k}({{ a: v + {k}, b: (v.to_i64_wrap()) - {k} }})\n")
    lines.append("\t_ => T0(v)\n}\n\n")

    # 4 distinct exhaustive 48-arm matches (stresses exhaustiveness + union unification)
    for pass_id in range(4):
        lines.append(f"score_event_{pass_id} : WideEvent -> U64\n")
        lines.append(f"score_event_{pass_id} = |ev| match ev {{\n")
        for k in range(n_tags):
            mult = (k + pass_id * 5 + 3)
            if k % 2 == 0:
                lines.append(f"\tT{k}(x) => x.times_wrap({mult}).plus_wrap({pass_id + k})\n")
            else:
                lines.append(f"\tT{k}(r) => r.a.times_wrap({mult}).plus_wrap(r.b.to_u64_wrap())\n")
        lines.append("}\n\n")

    # Open-union polymorphic handler accepting a subset + rest
    lines.append("remap_event = |ev| match ev {\n")
    for k in range(0, n_tags, 2):
        lines.append(f"\tT{k}(x) => T{(k + 2) % n_tags}(x + 1)\n")
    lines.append("\tother => other\n}\n\n")

    # 2. Row-polymorphic functions over extensible records (unannotated to stress HM row inference)
    lines.append("read_core = |r| r.id.plus_wrap(r.weight).plus_wrap(r.prio).plus_wrap(r.code)\n")
    lines.append("read_meta = |r| r.epoch.plus_wrap(r.shard).plus_wrap(r.version)\n")
    lines.append("read_metrics = |r| r.m0.plus_wrap(r.m1).plus_wrap(r.m2).plus_wrap(r.m3)\n")
    lines.append("bump_core = |r, d| { ..r, id: r.id + d, weight: r.weight.plus_wrap(d * 3) }\n")
    lines.append("bump_meta = |r, d| { ..r, epoch: r.epoch + d, version: r.version + 1 }\n\n")

    # 32 distinct wide record shapes (14-22 fields each) all passed through the same row-poly helpers
    for s in range(n_shapes):
        extra_fields = ", ".join(f"f{s}_{j}: seed + {j * 7 + s}" for j in range(6 + (s % 8)))
        lines.append(f"eval_shape_{s} : U64 -> U64\n")
        lines.append(f"eval_shape_{s} = |seed| {{\n")
        lines.append(
            f"\trec0 = {{ id: seed + {s}, weight: seed * 3 + {s}, prio: {s + 1}, code: {s * 11 + 5}, "
            f"epoch: seed + 100, shard: {s % 8}, version: 1, "
            f"m0: seed + 1, m1: seed + 2, m2: seed + 3, m3: seed + 4, {extra_fields} }}\n"
        )
        lines.append(f"\trec1 = bump_meta(bump_core(rec0, {s + 1}), {s + 2})\n")
        lines.append(f"\tread_core(rec1).plus_wrap(read_meta(rec1)).plus_wrap(read_metrics(rec1))\n")
        lines.append("}\n\n")

    lines.append("run! : Str => Str\n")
    lines.append("run! = |input| {\n")
    lines.append("\tseed = Str.count_utf8_bytes(input) + 7\n")
    lines.append("\tvar $acc = 0.U64\n")
    for s in range(n_shapes):
        lines.append(f"\t$acc = $acc.plus_wrap(eval_shape_{s}(seed + {s}))\n")
    lines.append("\tvar $i = 0.U64\n")
    lines.append("\twhile $i < 48 {\n")
    lines.append("\t\tev = remap_event(make_event($i, seed + $i))\n")
    lines.append("\t\t$acc = $acc.plus_wrap(score_event_0(ev)).plus_wrap(score_event_1(ev)).plus_wrap(score_event_2(ev)).plus_wrap(score_event_3(ev))\n")
    lines.append("\t\t$i = $i + 1\n")
    lines.append("\t}\n")
    lines.append('\t"wide_row_poly=${$acc.to_str()}"\n')
    lines.append("}\n")

    with open(os.path.join(out_dir, "main.roc"), "w") as f:
        f.write("".join(lines))
    with open(os.path.join(out_dir, "roc-bench.roc"), "w") as f:
        f.write(MANIFEST.format(name="wide_row_poly", archetype="fe/row-poly"))


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    gen_dag_modules_50(here)
    gen_wide_row_poly(here)
    print("Generated dag_modules_50 and wide_row_poly")
