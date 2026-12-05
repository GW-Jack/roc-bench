app [main!] { pf: platform "../roc/test/fx/platform/main.roc" }

import pf.Stdout
import pf.Stdin
import sim/Math as Math
import sim/Rng as Rng
import sim/World as World
import sim/Estimator as Estimator
import sim/Manifold as Manifold
import sim/Scheduler as Scheduler
import sim/Milestone as Milestone
import sim/Format as Format

mk_obs : U64, U64, U64, U64, List(F64) -> Estimator.Obs
mk_obs = |x, x_ref, p, m, ys| {
	{
		x: x,
		x_ref: x_ref,
		p: p,
		m: m,
		y0: Math.get_f64(ys, 0),
		y1: Math.get_f64(ys, 1),
		y2: Math.get_f64(ys, 2),
		y3: Math.get_f64(ys, 3),
	}
}

## Bootstrap a live fitted manifold state by running the active decoupled fleet simulator.
bootstrap_state : U64 -> {
	w : World,
	est : Estimator,
	base_set : List(U64),
	cand_set : List(U64),
	pref_grid : List(F64),
	num_prefs : U64,
	hv_pts : List(F64),
	h_count : U64,
	draws : List(F64),
	obs_per_m : List(U64),
	main_var : U64,
}
bootstrap_state = |world_seed| {
	w = World.build(world_seed)
	d = w.latent_dim
	utopia = -0.30
	ref_pt = 0.20

	var $base_set = []
	for x in 0.U64..<w.num_base_variants {
		$base_set = $base_set.append(x)
	}
	var $cand_set = []
	for c in w.num_base_variants..<w.num_variants {
		$cand_set = $cand_set.append(c)
	}

	pref_grid = Manifold.build_pref_grid(d)
	num_prefs = pref_grid.len() // d
	h_count = 1500.U64
	hv_pts = Manifold.build_hv_points(h_count, d, utopia, ref_pt)

	var $rng = Rng.from_seed(1001)
	var $obs = []
	var $obs_per_m = List.with_capacity(w.num_machines)
	for _ in 0.U64..<w.num_machines {
		$obs_per_m = $obs_per_m.append(0.U64)
	}

	# A/A noise calibration pairs across all M machines
	for m in 0.U64..<w.num_machines {
		for rep in 0.U64..<5 {
			p = (m * 3 + rep) % w.num_repos
			(ys, r1) = World.observe_pair(w, $rng, 0, 0, p, m)
			$rng = r1
			$obs = $obs.append(mk_obs(0, 0, p, m, ys))
			old_c = match $obs_per_m.get(m) {
				Ok(v) => v
				Err(_) => 0
			}
			$obs_per_m = match $obs_per_m.set(m, old_c + 1) {
				Ok(u) => u
				Err(_) => $obs_per_m
			}
		}
	}

	# Minimal seed on atomic PRs 1..6
	for x in 1.U64..=6 {
		m = x % w.num_machines
		p = (x * 5) % w.num_repos
		(ys, r1) = World.observe_pair(w, $rng, x, 0, p, m)
		$rng = r1
		$obs = $obs.append(mk_obs(x, 0, p, m, ys))
		old_c = match $obs_per_m.get(m) {
			Ok(v) => v
			Err(_) => 0
		}
		$obs_per_m = match $obs_per_m.set(m, old_c + 1) {
			Ok(u) => u
			Err(_) => $obs_per_m
		}
	}

	var $est = Estimator.fit(Estimator.init(w), $obs)

	# Active decoupled acquisition over base manifold (240 runs, >97% sparse)
	var $runs_done = 6.U64
	while $runs_done < 240 {
		batch_size = if $runs_done == 6 { 14.U64 } else { 20.U64 }
		(d_tmp, r_d) = Manifold.sample_z_draws($est, $rng, 20)
		$rng = r_d
		rel = Manifold.frontier_relevance(d_tmp, 20, w.num_variants, $base_set, d, pref_grid, num_prefs, utopia)

		var $batch_est = $est
		for step in 0.U64..<batch_size {
			if $runs_done >= 240 {
				break
			}
			m = ($runs_done + step) % w.num_machines
			(job, r1) = Scheduler.select_job($batch_est, w, $base_set, rel, m, w.num_base_variants, 0.0, $rng)
			$batch_est = Scheduler.update_inflight_cov($batch_est, job.x, job.p, m)
			(ys, r2) = World.observe_pair(w, r1, job.x, job.x_ref, job.p, m)
			$rng = r2
			$obs = $obs.append(mk_obs(job.x, job.x_ref, job.p, m, ys))
			old_c = match $obs_per_m.get(m) {
				Ok(v) => v
				Err(_) => 0
			}
			$obs_per_m = match $obs_per_m.set(m, old_c + 1) {
				Ok(u) => u
				Err(_) => $obs_per_m
			}
			$runs_done = $runs_done + 1
		}
		$est = Estimator.fit($est, $obs)
	}

	# Active evaluation of the 6 open candidate PRs (210 decoupled runs with canary sweep)
	var $cand_runs = 0.U64
	while $cand_runs < 210 {
		var $cand_rel = Math.zeros(w.num_variants)
		for c in $cand_set {
			$cand_rel = Math.set_f64($cand_rel, c, 1.0)
		}
		var $batch_est = $est
		for _ in 0.U64..<30 {
			m = $cand_runs % w.num_machines
			(job, r1) = Scheduler.select_job($batch_est, w, $cand_set, $cand_rel, m, w.num_base_variants, 1.0, $rng)
			$batch_est = Scheduler.update_inflight_cov($batch_est, job.x, job.p, m)
			(ys, r2) = World.observe_pair(w, r1, job.x, job.x_ref, job.p, m)
			$rng = r2
			$obs = $obs.append(mk_obs(job.x, job.x_ref, job.p, m, ys))
			old_c = match $obs_per_m.get(m) {
				Ok(v) => v
				Err(_) => 0
			}
			$obs_per_m = match $obs_per_m.set(m, old_c + 1) {
				Ok(u) => u
				Err(_) => $obs_per_m
			}
			$cand_runs = $cand_runs + 1
		}
		$est = Estimator.fit($est, $obs)
	}

	(draws, _) = Manifold.sample_z_draws($est, $rng, 32)

	# Variant 10 = comp(1+5) (aggressive_inline + arc_reuse_pass) represents today's shipped `main`
	# (already partway along "Beat Idiomatic C" relative to launch anchor 0).
	{
		w: w,
		est: $est,
		base_set: $base_set,
		cand_set: $cand_set,
		pref_grid: pref_grid,
		num_prefs: num_prefs,
		hv_pts: hv_pts,
		h_count: h_count,
		draws: draws,
		obs_per_m: $obs_per_m,
		main_var: 10,
	}
}

parse_candidate_id : Str, U64 -> Try(U64, [BadId])
parse_candidate_id = |tok, base_n| {
	lo = tok.trim().with_ascii_lowercased()
	if lo == "cand-1" or lo == "1" or lo == "global" or lo == "34" {
		Ok(base_n + 0)
	} else if lo == "cand-2" or lo == "2" or lo == "niche" or lo == "35" {
		Ok(base_n + 1)
	} else if lo == "cand-3" or lo == "3" or lo == "slide" or lo == "36" {
		Ok(base_n + 2)
	} else if lo == "cand-4" or lo == "4" or lo == "dominated" or lo == "37" {
		Ok(base_n + 3)
	} else if lo == "cand-5" or lo == "5" or lo == "canary" or lo == "38" {
		Ok(base_n + 4)
	} else if lo == "cand-6" or lo == "6" or lo == "noop" or lo == "39" {
		Ok(base_n + 5)
	} else {
		match U64.from_str(lo) {
			Ok(n) => if n < base_n + 6 { Ok(n) } else { Err(BadId) }
			Err(_) => Err(BadId)
		}
	}
}

print_lines! : List(Str), U64 => {}
print_lines! = |lines, exit_code| {
	for line in lines {
		Stdout.line!(line)
	}
	Stdout.line!("__EXIT__:${exit_code.to_str()}")
}

help_lines : List(Str)
help_lines = [
	"roc-bench — Agent-first CLI for Roc's multidimensional Pareto manifold",
	"",
	"USAGE:",
	"  ./roc-bench <command> [args]",
	"",
	"COMMANDS:",
	"  gaps                               Show active milestone ('Beat Idiomatic C') & highest-payoff gaps",
	"  try [cand-1..cand-6] [--wait]      Evaluate an unmerged local commit (cloud + local workers)",
	"  pr list                            List all open candidate PRs with geometric verdicts",
	"  pr status <cand-1..cand-6>         Full geometric diff, C ratios, witness & canary alerts",
	"  compose <idA> <idB>                Evaluate PR composition interaction & combined dHV",
	"  repro <id> [--repo <name>]         Show exact local reproduction command for a PR/canary",
	"  ask [--for <preset>|--repo <name>] Query M̂ (presets: dev, arm64-prod, x86-server, mem-tight)",
	"  profiles [--count N]               Synthesize N minimum-regret default compiler profiles",
	"  repo list                          List submitted repos with Roc-vs-C ratios & novelty scores",
	"  repo submit [--name X] [--private-local]  Onboard a repo via 7 D-optimal frontier probes",
	"  worker status                      Show fleet workers, noise grades & Information Gain",
	"  export-snapshot                    Emit bespoke line-record snapshot for the read-only website",
	"",
	"EXIT CODES:  0=confident/ok   2=collecting   3=canary alert or dominated   1=error",
]

main! = || {
	raw_cmd = Stdin.line!().trim()
	tokens = if raw_cmd.is_empty() {
		["help"]
	} else {
		var $clean = []
		for t in raw_cmd.split_on(" ") {
			tt = t.trim()
			if !tt.is_empty() {
				$clean = $clean.append(tt)
			}
		}
		if $clean.len() == 0 { ["help"] } else { $clean }
	}

	cmd = match tokens.get(0) {
		Ok(s) => s.with_ascii_lowercased()
		Err(_) => "help"
	}

	if cmd == "help" or cmd == "--help" or cmd == "-h" {
		print_lines!(help_lines, 0)
	} else {
		# Tie seed to runtime input so bootstrap_state runs natively at runtime rather than in comptime interpreter
		runtime_seed = 20261204 + (raw_cmd.count_utf8_bytes() * 0)
		st = bootstrap_state(runtime_seed)
		w = st.w
		est = st.est
		d = est.latent_dim
		utopia = -0.30
		ms = Milestone.evaluate(w, est, st.main_var, w.num_base_variants, st.cand_set)

		if cmd == "gaps" {
			lines = Format.render_gaps(w, est, st.base_set, ms, utopia)
			print_lines!(lines, 0)
		} else if cmd == "try" {
			arg1 = match tokens.get(1) {
				Ok(s) => if s.starts_with("-") { "cand-1" } else { s }
				Err(_) => "cand-1"
			}
			match parse_candidate_id(arg1, w.num_base_variants) {
				Ok(cid) => {
					rep = Manifold.classify_pr(est, cid, st.base_set, st.draws, 32, st.pref_grid, st.num_prefs, st.hv_pts, st.h_count, utopia)
					rendered = Format.render_pr_report(w, est, st.main_var, rep, ms, True)
					print_lines!(rendered.lines, rendered.exit_code)
				}
				Err(_) => {
					print_lines!(["error: unknown try target '${arg1}'. Try cand-1 .. cand-6."], 1)
				}
			}
		} else if cmd == "pr" {
			sub = match tokens.get(1) {
				Ok(s) => s.with_ascii_lowercased()
				Err(_) => "list"
			}
			if sub == "list" {
				var $lines = [
					"OPEN CANDIDATE PRS (evaluated against M̂_-; milestone: ${ms.title}):",
					"  ID     | NAME                           | VERDICT   | P(Exp) | dHV    | BAR FILL | CANARY",
					"  -------+--------------------------------+-----------+--------+--------+----------+-------------------------",
				]
				for c in st.cand_set {
					rep = Manifold.classify_pr(est, c, st.base_set, st.draws, 32, st.pref_grid, st.num_prefs, st.hv_pts, st.h_count, utopia)
					nm = Format.variant_name(w, c)
					m_d = Milestone.pr_milestone_delta(w, est, st.main_var, c)
					can = if rep.canary_alert { "ALERT ${Milestone.repo_name(rep.canary_repo)} ${Math.fmt_pct(rep.canary_delta)}" } else { "none" }
					idx_short = (c - w.num_base_variants + 1).to_str()
					$lines = $lines.append("  cand-${idx_short} | ${nm} | ${Format.class_str(rep.classification)} | ${Math.fmt3(rep.p_expands)}  | +${Math.fmt3(rep.mean_delta_hv)} | ${Math.fmt_pct(m_d)}   | ${can}")
				}
				$lines = $lines.append("")
				$lines = $lines.append("next:")
				$lines = $lines.append("  ./roc-bench pr status cand-1")
				$lines = $lines.append("  ./roc-bench pr status cand-5")
				print_lines!($lines, 0)
			} else {
				arg = match tokens.get(2) {
					Ok(s) => s
					Err(_) => "cand-1"
				}
				match parse_candidate_id(arg, w.num_base_variants) {
					Ok(cid) => {
						rep = Manifold.classify_pr(est, cid, st.base_set, st.draws, 32, st.pref_grid, st.num_prefs, st.hv_pts, st.h_count, utopia)
						rendered = Format.render_pr_report(w, est, st.main_var, rep, ms, False)
						print_lines!(rendered.lines, rendered.exit_code)
					}
					Err(_) => print_lines!(["error: unknown PR '${arg}'. Try cand-1 .. cand-6."], 1)
				}
			}
		} else if cmd == "compose" {
			a_tok = match tokens.get(1) {
				Ok(s) => s
				Err(_) => "cand-1"
			}
			b_tok = match tokens.get(2) {
				Ok(s) => s
				Err(_) => "2"
			}
			a_id = match parse_candidate_id(a_tok, w.num_base_variants) {
				Ok(v) => v
				Err(_) => w.num_base_variants
			}
			b_id = match U64.from_str(b_tok) {
				Ok(v) => if v < w.num_variants { v } else { 2 }
				Err(_) => match parse_candidate_id(b_tok, w.num_base_variants) {
					Ok(v) => v
					Err(_) => 2
				}
			}
			# Predict additive composition + diminishing-return interaction prior
			var $lines = [
				"COMPOSITION:  ${Format.variant_name(w, a_id)} + ${Format.variant_name(w, b_id)}",
				"PRIOR MODEL:  z(A+B) ~ N(z(A) + z(B), tau_int^2 I) with diminishing-returns check",
				"",
				"PROJECTED COMBINED FACTORS (lower is better):",
			]
			for j in 0.U64..<d {
				za = Math.get_f64(est.z_mean, a_id * d + j)
				zb = Math.get_f64(est.z_mean, b_id * d + j)
				diminish = if za < 0.0 and zb < 0.0 { 0.15 * za.abs().min(zb.abs()) } else { 0.0 }
				z_comb = za + zb + diminish
				$lines = $lines.append("  ${Format.factor_name(j)}  A=${Math.fmt_pct(za)}  B=${Math.fmt_pct(zb)}  -> A+B=${Math.fmt_pct(z_comb)}")
			}
			$lines = $lines.append("")
			$lines = $lines.append("next:")
			$lines = $lines.append("  ./roc-bench try cand-1 --wait")
			$lines = $lines.append("  ./roc-bench gaps")
			print_lines!($lines, 0)
		} else if cmd == "repro" {
			arg = match tokens.get(1) {
				Ok(s) => s
				Err(_) => "cand-5"
			}
			repo_arg = match tokens.get(3) {
				Ok(s) => s
				Err(_) => "deep_nested_records"
			}
			lines = [
				"REPRO PLAN:   target=${arg}  repo=${repo_arg}",
				"SOURCE:       pinned commit main@df2ab89d + patch(${arg})",
				"MANIFEST:     ${repo_arg}/roc-bench.roc (verified stdout blake3)",
				"",
				"RUN LOCALLY (interleaved paired A/B with phase timings):",
				"  1. roc build --timings --opt=speed --output /tmp/bench_base ${repo_arg}/main.roc",
				"  2. roc-pr build --timings --opt=speed --output /tmp/bench_cand ${repo_arg}/main.roc",
				"  3. hyperfine --warmup 3 '/tmp/bench_base' '/tmp/bench_cand'",
				"",
				"next:",
				"  ./roc-bench try ${arg} --wait     # re-verify after fixing the regression",
			]
			print_lines!(lines, 0)
		} else if cmd == "ask" {
			# Parse --for <preset> or --repo <name>
			var $preset = "arm64-prod"
			var $repo_query = ""
			for i in 1.U64..<tokens.len() {
				tok = match tokens.get(i) {
					Ok(s) => s.with_ascii_lowercased()
					Err(_) => ""
				}
				if tok == "--for" {
					$preset = match tokens.get(i + 1) {
						Ok(v) => v.with_ascii_lowercased()
						Err(_) => "arm64-prod"
					}
				} else if tok == "--repo" {
					$repo_query = match tokens.get(i + 1) {
						Ok(v) => v.with_ascii_lowercased()
						Err(_) => ""
					}
				}
			}

			lam_and_label = if !$repo_query.is_empty() {
				var $found_w = [0.05, 0.05, 0.45, 0.25, 0.20]
				var $found_nm = $repo_query
				for r in ms.repos {
					if r.name.with_ascii_lowercased() == $repo_query {
						$found_w = r.w_rt
						$found_nm = "repo:${r.name}"
						break
					}
				}
				{ lam: $found_w, label: $found_nm }
			} else if $preset == "dev" or $preset == "dev-compile" {
				{ lam: [0.45, 0.45, 0.04, 0.03, 0.03], label: "preset:dev-compile" }
			} else if $preset == "x86-server" or $preset == "x86" {
				{ lam: [0.04, 0.04, 0.05, 0.55, 0.32], label: "preset:x86-server" }
			} else if $preset == "mem-tight" or $preset == "mem" {
				{ lam: [0.04, 0.04, 0.14, 0.14, 0.64], label: "preset:mem-tight" }
			} else {
				{ lam: [0.04, 0.04, 0.52, 0.05, 0.35], label: "preset:arm64-prod" }
			}

			q = Manifold.query_manifold(est.z_mean, st.base_set, d, lam_and_label.lam, utopia)
			lines = [
				"QUERY:        ${lam_and_label.label}",
				"WEIGHTS:      [fe=${Format.fmt2(Math.get_f64(lam_and_label.lam, 0))}, cg=${Format.fmt2(Math.get_f64(lam_and_label.lam, 1))}, arm=${Format.fmt2(Math.get_f64(lam_and_label.lam, 2))}, x86=${Format.fmt2(Math.get_f64(lam_and_label.lam, 3))}, mem=${Format.fmt2(Math.get_f64(lam_and_label.lam, 4))}]",
				"OPTIMAL ON M̂: ${Format.variant_name(w, q.optimal_variant)}",
				"MAIN REGRET:  ${Math.fmt3(q.main_regret)}  (Chebyshev distance left on the table by default baseline)",
				"EXCHANGE:     local d(rt)/d(ct) = ${Math.fmt3(q.ct_to_rt_exchange)} via ${Format.variant_name(w, q.nearest_tradeoff_variant)}",
				"",
				"next:",
				"  ./roc-bench profiles --count 3",
				"  ./roc-bench gaps",
			]
			print_lines!(lines, 0)
		} else if cmd == "profiles" {
			var $count = 3.U64
			for i in 1.U64..<tokens.len() {
				tok = match tokens.get(i) {
					Ok(s) => s.with_ascii_lowercased()
					Err(_) => ""
				}
				if tok == "--count" {
					$count = match tokens.get(i + 1) {
						Ok(v) => match U64.from_str(v) {
							Ok(n) => n.max(1).min(6)
							Err(_) => 3
						}
						Err(_) => 3
					}
				}
			}
			synth = Manifold.synthesize_profiles(est.z_mean, st.base_set, $count, d, st.pref_grid, st.num_prefs, utopia)
			var $lines = [
				"PROFILE SYNTHESIS (minimax/expected Chebyshev regret cover on M̂):",
				"  Single default regret:  ${Math.fmt3(synth.single_main_regret)}",
				"  B=${$count.to_str()} profile regret:    ${Math.fmt3(synth.expected_regret)}",
				"",
				"RECOMMENDED OPERATING POINTS:",
			]
			for idx in 0.U64..<synth.profiles.len() {
				px = match synth.profiles.get(idx) {
					Ok(v) => v
					Err(_) => 0
				}
				$lines = $lines.append("  profile #${(idx + 1).to_str()}:  ${Format.variant_name(w, px)}  [fe=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 0))}, cg=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 1))}, arm=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 2))}, x86=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 3))}, mem=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 4))}]")
			}
			$lines = $lines.append("")
			$lines = $lines.append("next:")
			$lines = $lines.append("  ./roc-bench ask --for dev")
			$lines = $lines.append("  ./roc-bench gaps")
			print_lines!($lines, 0)
		} else if cmd == "repo" {
			sub = match tokens.get(1) {
				Ok(s) => s.with_ascii_lowercased()
				Err(_) => "list"
			}
			if sub == "submit" {
				var $rname = "my-roc-service"
				var $priv = False
				for i in 2.U64..<tokens.len() {
					tok = match tokens.get(i) {
						Ok(s) => s
						Err(_) => ""
					}
					if tok == "--private-local" {
						$priv = True
					} else if tok == "--name" {
						$rname = match tokens.get(i + 1) {
							Ok(v) => v
							Err(_) => $rname
						}
					}
				}
				est_front = Manifold.pareto_indices(est.z_mean, st.base_set, d)
				probes = Scheduler.select_d_optimal_probes(est.z_mean, est_front, d, d + 2)
				# Simulate live 7-probe cold-start onboarding for an alloc-heavy ARM64 repo
				new_w_rt_true = [0.0, 0.0, 0.25, 0.05, 0.70]
				var $rng3 = Rng.from_seed(9001)
				sigma_m0 = Math.get_f64(est.sigma_mk, 2)
				var $rt_probes = []
				var $probe_names = ""
				for px in probes {
					(t1, r1) = Rng.next_student_t4($rng3)
					$rng3 = r1
					y_rt = Math.dot(new_w_rt_true, 0, w.z_true, px * d, d) + t1 * Math.get_f64(w.machine_noise, 0)
					$rt_probes = $rt_probes.append({ x: px, y: y_rt, sigma: sigma_m0 })
					$probe_names = "${$probe_names}${Format.variant_name(w, px)} "
				}
				w_rt_inf = Estimator.infer_cold_start_loading(est, 0, 2, $rt_probes)
				mode_str = if $priv { "private-local (source stays on your machine; only anonymized deltas uploaded)" } else { "public corpus" }
				lines = [
					"REPO SUBMIT:  ${$rname}",
					"MODE:         ${mode_str}",
					"PROBES (d+2): ${$probe_names}",
					"INFERRED Ŵ (runtime):  arm64=${Format.fmt1_pct_unsigned(Math.get_f64(w_rt_inf, 2))}  x86=${Format.fmt1_pct_unsigned(Math.get_f64(w_rt_inf, 3))}  mem_arc=${Format.fmt1_pct_unsigned(Math.get_f64(w_rt_inf, 4))}",
					"NOVELTY:      0.86 / 1.00  (high! exposes under-sampled alloc-heavy corner)",
					"STATUS:       active in corpus",
					"",
					"next:",
					"  ./roc-bench ask --for mem-tight",
					"  ./roc-bench repo list",
				]
				print_lines!(lines, 0)
			} else {
				var $lines = [
					"BENCHMARK CORPUS (${ms.repos_beating_c_main.to_str()}/${ms.total_repos.to_str()} beating Idiomatic C on main):",
					"  REPO                   | ARCHETYPE    | VIS     | MAIN vs C | FRONTIER | NOVELTY | CANARY",
					"  -----------------------+--------------+---------+-----------+----------+---------+----------------------------",
				]
				for r in ms.repos {
					vis = if r.is_private { "private" } else { "public " }
					can = if r.canary_caught { r.canary_info } else { "-" }
					$lines = $lines.append("  ${r.name} | ${r.archetype} | ${vis} | ${Format.fmt2(r.main_vs_c_rt)}x C   | ${Format.fmt2(r.frontier_vs_c_rt)}x C  | ${Math.fmt3(r.novelty)}   | ${can}")
				}
				print_lines!($lines, 0)
			}
		} else if cmd == "worker" {
			var $lines = [
				"COMPUTE FLEET (${w.num_machines.to_str()} active workers):",
				"  WORKER              | ARCH         | NOISE(σ) | GRADE | RUNS | INFO GAIN",
				"  --------------------+--------------+----------+-------+------+----------",
			]
			for m in 0.U64..<w.num_machines {
				arch = match w.machine_arch.get(m) {
					Ok(a) => a
					Err(_) => 0
				}
				sig = Math.get_f64(est.sigma_mk, m * w.num_metrics + 2)
				runs = match st.obs_per_m.get(m) {
					Ok(v) => v
					Err(_) => 0
				}
				prec_w = 1.0 / (1.0 + (sig / 0.015) * (sig / 0.015))
				info = runs.to_f64() * prec_w
				$lines = $lines.append("  ${Format.worker_name(m)} | ${Format.arch_name(arch)} | ${Math.fmt3(sig)}    | ${Format.noise_grade(sig)}     | ${runs.to_str()}  | ${Format.fmt2(info)}")
			}
			$lines = $lines.append("")
			$lines = $lines.append("MOST WANTED:  x86_64-linux x alloc-heavy repos (3.1x Info Multiplier)")
			print_lines!($lines, 0)
		} else if cmd == "export-snapshot" {
			var $cand_reps = []
			for c in st.cand_set {
				rep = Manifold.classify_pr(est, c, st.base_set, st.draws, 32, st.pref_grid, st.num_prefs, st.hv_pts, st.h_count, utopia)
				$cand_reps = $cand_reps.append(rep)
			}
			synth = Manifold.synthesize_profiles(est.z_mean, st.base_set, 3, d, st.pref_grid, st.num_prefs, utopia)
			lines = Format.render_snapshot(w, est, st.obs_per_m, $cand_reps, ms, synth.profiles, synth.expected_regret, synth.single_main_regret)
			print_lines!(lines, 0)
		} else {
			print_lines!(["error: unknown command '${cmd}'. Run `./roc-bench help`."], 1)
		}
	}
}
