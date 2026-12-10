#!/usr/bin/env python3
"""Regenerate the backend-ct benchmarks.

Each program holds one procedure whose size is set by a single number, so the
time the compiler's backend spends on it is large enough to measure and grows
with that number. Run from this directory: `python3 gen_backend.py`.
"""

import os

HEADER = 'app [run!] { pf: platform "../../platform/main.roc" }\n'


def match_arms(n):
    """One `match` with n literal arms inside a loop: a long chain of tests
    that all reach one join block."""
    arms = "".join(f"\t\t\t{k} => $acc + {k * 7 + 1}\n" for k in range(n))
    return HEADER + f"""pick : U64, U64 -> U64
pick = |i, acc0| {{
\tvar $acc = acc0
\tvar $j = 0.U64
\twhile $j < 3 {{
\t\t$acc = match (i + $j) % {n} {{
{arms}\t\t\t_ => $acc
\t\t}}
\t\t$j = $j + 1
\t}}
\t$acc
}}
run! : Str => Str
run! = |input| {{
\tlimit = 100000.U64 + Str.count_utf8_bytes(input)
\tvar $total = 0.U64
\tvar $i = 0.U64
\twhile $i < limit {{
\t\t$total = pick($i, $total) % 1000003
\t\t$i = $i + 1
\t}}
\t"match_arms={n}=${{$total.to_str()}}"
}}
"""


def live_vars(n):
    """n variables that are all live around one loop with a call in it."""
    decl = "".join(f"\tvar $v{k} = seed + {k}\n" for k in range(n))
    upd = "".join(f"\t\t$v{k} = $v{k} + $v{(k + 1) % n} % 7\n" for k in range(n))
    total = " + ".join(f"$v{k}" for k in range(n))
    return HEADER + f"""helper : U64 -> U64
helper = |x| if x % 3 == 0 {{ x // 3 }} else {{ x + 1 }}
run! : Str => Str
run! = |input| {{
\tseed = Str.count_utf8_bytes(input)
{decl}\tvar $i = 0.U64
\twhile $i < 1000 {{
{upd}\t\t$i = $i + 1 + helper($i) % 2
\t}}
\ttotal = ({total}) % 1000003
\t"live_vars={n}=${{total.to_str()}}"
}}
"""


def loop_chain(n):
    """n loops one after another in one procedure, with calls between them."""
    body = "".join(f"""\tvar $j{k} = 0.U64
\twhile $j{k} < a {{
\t\t$acc = $acc + b * $j{k} + c
\t\t$j{k} = $j{k} + 1
\t}}
\t$acc = helper($acc)
""" for k in range(n))
    return HEADER + f"""helper : U64 -> U64
helper = |x| if x % 3 == 0 {{ x // 3 }} else {{ x % 1000003 + 1 }}
run! : Str => Str
run! = |input| {{
\ta = 50.U64 + Str.count_utf8_bytes(input)
\tb = helper(a)
\tc = helper(b)
\tvar $acc = 0.U64
{body}\t"loop_chain={n}=${{$acc.to_str()}}"
}}
"""


def mono_fanout(n_types):
    """Generic polymorphic helpers instantiated across n_types distinct concrete
    record & tag-union types, stressing Shared Monotype Lowering, SpecConstr,
    Lambda-Set Solving, and LIR/LLVM codegen."""
    lines = [HEADER, """
Pair(a, b) : { first : a, second : b }

swap_pair : Pair(a, b) -> Pair(b, a)
swap_pair = |p| { first: p.second, second: p.first }

map_both : List(a), (a -> b), (b -> U64) -> U64
map_both = |xs, f, score| {
\tvar $acc = 0.U64
\tvar $i = 0.U64
\tn = List.len(xs)
\twhile $i < n {
\t\tmatch List.get(xs, $i) {
\t\t\tOk(x) => { $acc = $acc.plus_wrap(score(f(x))) }
\t\t\tErr(_) => {}
\t\t}
\t\t$i = $i + 1
\t}
\t$acc
}

fold_pair_list : List(Pair(a, b)), U64, (U64, a, b -> U64) -> U64
fold_pair_list = |xs, init, step| {
\tvar $acc = init
\tvar $i = 0.U64
\tn = List.len(xs)
\twhile $i < n {
\t\tmatch List.get(xs, $i) {
\t\t\tOk(p) => {
\t\t\t\tsw = swap_pair(p)
\t\t\t\t$acc = step($acc, sw.second, sw.first)
\t\t\t}
\t\t\tErr(_) => {}
\t\t}
\t\t$i = $i + 1
\t}
\t$acc
}

pipe3 : a, (a -> b), (b -> c), (c -> d) -> d
pipe3 = |x, f, g, h| h(g(f(x)))

"""]
    for k in range(n_types):
        fields_decl = ", ".join(f"f{k}_{j} : U64" for j in range(3 + (k % 4)))
        fields_init = ", ".join(f"f{k}_{j}: seed + {j * 5 + k}" for j in range(3 + (k % 4)))
        fields_sum = ".plus_wrap(".join(f"r.f{k}_{j}" for j in range(3 + (k % 4)))
        # clean left-assoc sum
        fsum = f"r.f{k}_0"
        for j in range(1, 3 + (k % 4)):
            fsum = f"{fsum}.plus_wrap(r.f{k}_{j})"
        lines.append(f"Rec{k} : {{ {fields_decl} }}\n")
        lines.append(f"Tag{k} := [Val{k}(Rec{k}), Empty{k}(U64)]\n")
        lines.append(f"run_inst_{k} : U64 -> U64\n")
        lines.append(f"run_inst_{k} = |seed| {{\n")
        lines.append(f"\tr0 : Rec{k}\n\tr0 = {{ {fields_init} }}\n")
        lines.append(f"\tr1 : Rec{k}\n\tr1 = {{ {fields_init.replace('seed', '(seed + 1)')} }}\n")
        lines.append(f"\tscore_rec = |r| {fsum}\n")
        lines.append(f"\tscore_tag = |t| match t {{ Val{k}(r) => score_rec(r).plus_wrap({k + 1}), Empty{k}(v) => v }}\n")
        lines.append(f"\ta = map_both([r0, r1], |r| Tag{k}.Val{k}(r), score_tag)\n")
        lines.append(f"\tb = fold_pair_list([{{ first: r0, second: Tag{k}.Empty{k}(seed + {k}) }}], a, |acc, r, t| acc.plus_wrap(score_rec(r)).plus_wrap(score_tag(t)))\n")
        lines.append(f"\tpipe3(r0, |r| Tag{k}.Val{k}(r), score_tag, |v| v.plus_wrap(b))\n")
        lines.append("}\n\n")

    lines.append("run! : Str => Str\n")
    lines.append("run! = |input| {\n")
    lines.append("\tseed = Str.count_utf8_bytes(input) + 11\n")
    lines.append("\tvar $total = 0.U64\n")
    for k in range(n_types):
        lines.append(f"\t$total = $total.plus_wrap(run_inst_{k}(seed + {k}))\n")
    lines.append(f'\t"mono_fanout={n_types}=${{$total.to_str()}}"\n')
    lines.append("}\n")
    return "".join(lines)


def derived_codecs_ct(n_models):
    """n_models distinct domain record/list types all synthesizing derived
    Json.to_str, Json.parse, and Str.inspect codecs."""
    lines = [HEADER, "\n"]
    for k in range(n_models):
        extra_f = "".join(f"\tmetric_{k}_{j} : I64,\n" for j in range(3 + (k % 3)))
        extra_v = "".join(f"\t\tmetric_{k}_{j}: (seed.to_i64_wrap()) * {j + 2} - {k},\n" for j in range(3 + (k % 3)))
        lines.append(f"""Sub{k} : {{ code_{k} : Str, qty_{k} : U64, ok_{k} : Bool }}

Model{k} : {{
\tid_{k} : U64,
\tlabel_{k} : Str,
\tactive_{k} : Bool,
{extra_f}\titems_{k} : List(Sub{k}),
}}

roundtrip_{k} : U64 -> U64
roundtrip_{k} = |seed| {{
\tm : Model{k}
\tm = {{
\t\tid_{k}: seed + {k},
\t\tlabel_{k}: "m{k}_${{seed.to_str()}}",
\t\tactive_{k}: (seed + {k}) % 2 == 0,
{extra_v}\t\titems_{k}: [
\t\t\t{{ code_{k}: "a{k}", qty_{k}: seed + 1, ok_{k}: Bool.True }},
\t\t\t{{ code_{k}: "b{k}", qty_{k}: seed + 2, ok_{k}: Bool.False }},
\t\t],
\t}}
\tjs = Json.to_str(m)
\tins = Str.inspect(m)
\tparsed : Try(Model{k}, [InvalidJson(Str)])
\tparsed = Json.parse(js)
\tok_len = match parsed {{
\t\tOk(m2) => List.len(m2.items_{k}) + m2.id_{k}
\t\tErr(_) => 0
\t}}
\tStr.count_utf8_bytes(js) + Str.count_utf8_bytes(ins) + ok_len
}}

""")

    lines.append("run! : Str => Str\n")
    lines.append("run! = |input| {\n")
    lines.append("\tseed = Str.count_utf8_bytes(input) + 5\n")
    lines.append("\tvar $total = 0.U64\n")
    for k in range(n_models):
        lines.append(f"\t$total = $total.plus_wrap(roundtrip_{k}(seed + {k}))\n")
    lines.append(f'\t"derived_codecs_ct={n_models}=${{$total.to_str()}}"\n')
    lines.append("}\n")
    return "".join(lines)


MANIFEST = """# roc-bench manifest — backend compile-time workload ({name}); regenerate with ../gen_backend.py
manifest = {{
    name: "{name}",
    suite: "compile-time",
    mode: "app",
    archetype: "{archetype}",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}}
"""

# Sized so that a build takes seconds, not minutes, at every opt level. LLVM
# is the limit: at --opt=speed 1,000 live variables take three minutes.
BENCHMARKS = [
    ("match_arms_4k", "backend/match", match_arms(4000)),
    ("live_vars_300", "backend/liveness", live_vars(300)),
    ("loop_chain_200", "backend/loops", loop_chain(200)),
    ("mono_fanout", "backend/mono-fanout", mono_fanout(28)),
    ("derived_codecs_ct", "backend/derived-codecs", derived_codecs_ct(12)),
]

here = os.path.dirname(os.path.abspath(__file__))
for name, archetype, source in BENCHMARKS:
    directory = os.path.join(here, name)
    os.makedirs(directory, exist_ok=True)
    with open(os.path.join(directory, "main.roc"), "w") as f:
        f.write(source)
    with open(os.path.join(directory, "roc-bench.roc"), "w") as f:
        f.write(MANIFEST.format(name=name, archetype=archetype))
