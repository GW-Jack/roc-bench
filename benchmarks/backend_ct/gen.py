#!/usr/bin/env python3
"""Regenerate the backend-ct benchmarks.

Each program holds one procedure whose size is set by a single number, so the
time the compiler's backend spends on it is large enough to measure and grows
with that number. Run from this directory: `python3 gen.py`.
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


MANIFEST = """# roc-bench manifest — backend compile-time workload ({name}); regenerate with ../gen.py
manifest = {{
    name: "{name}",
    suite: "backend-ct",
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
]

here = os.path.dirname(os.path.abspath(__file__))
for name, archetype, source in BENCHMARKS:
    directory = os.path.join(here, name)
    os.makedirs(directory, exist_ok=True)
    with open(os.path.join(directory, "main.roc"), "w") as f:
        f.write(source)
    with open(os.path.join(directory, "roc-bench.roc"), "w") as f:
        f.write(MANIFEST.format(name=name, archetype=archetype))
