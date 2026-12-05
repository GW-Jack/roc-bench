import Math
import World
import Estimator
import Manifold
import Milestone

## Agent-first structured text formatters + bespoke snapshot emitter (zero JSON).
Format :: [].{
	fmt2 : F64 -> Str
	fmt2 = |x| {
		neg = x < 0.0
		ax = x.abs()
		scaled = ax * 100.0 + 0.5
		whole_i = match scaled.floor_to_i64_try() {
			Ok(v) => v
			Err(_) => 0
		}
		int_part = whole_i // 100
		frac_part = whole_i - int_part * 100
		frac_str = if frac_part < 10 {
			"0${frac_part.to_str()}"
		} else {
			frac_part.to_str()
		}
		sign = if neg and whole_i > 0 { "-" } else { "" }
		"${sign}${int_part.to_str()}.${frac_str}"
	}

	fmt1_pct_unsigned : F64 -> Str
	fmt1_pct_unsigned = |x| {
		scaled = x.max(0.0) * 1000.0 + 0.5
		whole_i = match scaled.floor_to_i64_try() {
			Ok(v) => v
			Err(_) => 0
		}
		int_part = whole_i // 10
		frac_part = whole_i - int_part * 10
		"${int_part.to_str()}.${frac_part.to_str()}%"
	}

	bar : F64, U64 -> Str
	bar = |frac, width| {
		clamped = frac.max(0.0).min(1.0)
		filled = match (clamped * width.to_f64() + 0.5).floor_to_u64_try() {
			Ok(v) => v.min(width)
			Err(_) => 0
		}
		empty = width - filled
		"[${"#".repeat(filled)}${".".repeat(empty)}]"
	}

	variant_name : World, U64 -> Str
	variant_name = |w, idx| {
		match w.variant_names.get(idx) {
			Ok(s) => s.trim()
			Err(_) => "v${idx.to_str()}"
		}
	}

	metric_name : U64 -> Str
	metric_name = |k| {
		if k == 0 {
			"frontend_ct"
		} else if k == 1 {
			"codegen_ct"
		} else if k == 2 {
			"runtime"
		} else {
			"peak_rss"
		}
	}

	arch_name : U64 -> Str
	arch_name = |a| {
		if a == 0 {
			"arm64-macos"
		} else if a == 1 {
			"x86_64-linux"
		} else {
			"arm64-linux"
		}
	}

	worker_name : U64 -> Str
	worker_name = |m| {
		names = [
			"jack-m5-max",
			"alice-m3-pro",
			"dev-macbook-air",
			"hetzner-cpx51-x86",
			"ryzen-9950x-box",
			"thinkpad-x1-linux",
			"aws-graviton4-ref",
			"rpi5-volunteer",
		]
		match names.get(m) {
			Ok(s) => s
			Err(_) => "worker-${m.to_str()}"
		}
	}

	noise_grade : F64 -> Str
	noise_grade = |sigma| {
		if sigma <= 0.018 {
			"A"
		} else if sigma <= 0.030 {
			"B"
		} else if sigma <= 0.045 {
			"C"
		} else {
			"D"
		}
	}

	class_str : Manifold.PrClass -> Str
	class_str = |c| {
		match c {
			FrontierExpansion => "EXPANSION"
			ManifoldSlide => "SLIDE"
			Dominated => "DOMINATED"
			NoOp => "NO-OP"
		}
	}

	factor_name : U64 -> Str
	factor_name = |j| {
		if j == 0 {
			"frontend_ct"
		} else if j == 1 {
			"codegen_ct "
		} else if j == 2 {
			"arm64_rt   "
		} else if j == 3 {
			"x86_rt     "
		} else {
			"mem_arc    "
		}
	}

	## Format `roc-bench gaps`
	render_gaps : World, Estimator, List(U64), Milestone.MilestoneSummary, F64 -> List(Str)
	render_gaps = |w, est, base_set, ms, utopia| {
		d = est.latent_dim
		q_dev = Manifold.query_manifold(est.z_mean, base_set, d, [0.45, 0.45, 0.04, 0.03, 0.03], utopia)
		q_arm = Manifold.query_manifold(est.z_mean, base_set, d, [0.04, 0.04, 0.52, 0.05, 0.35], utopia)
		q_x86 = Manifold.query_manifold(est.z_mean, base_set, d, [0.04, 0.04, 0.05, 0.55, 0.32], utopia)

		var $lines = [
			"MILESTONE:    ${ms.title} (${ms.id})",
			"PROGRESS:     ${bar(ms.solid_fill, 24)} ${fmt1_pct_unsigned(ms.solid_fill)} solid (main)  |  ${fmt1_pct_unsigned(ms.ghost_fill)} w/ open PRs",
			"BEATING C:    ${ms.repos_beating_c_main.to_str()}/${ms.total_repos.to_str()} repos on main  (${ms.repos_beating_c_preview.to_str()}/${ms.total_repos.to_str()} w/ open PRs)  |  fleet lock-in: ${fmt1_pct_unsigned(ms.cert_pct)}",
			"FLEET:        ${w.num_machines.to_str()} workers online (3 arm64-macos, 3 x86_64-linux, 2 arm64-linux)",
			"",
			"AXIS PROGRESS VS IDIOMATIC C (target <= 1.00x C):",
		]
		for ax in ms.axes {
			status = if ax.main_vs_c <= 1.0 { "BEATS C" } else { "gap ${fmt2(ax.main_vs_c - 1.0)}x" }
			$lines = $lines.append("  ${ax.name}: ${fmt2(ax.main_vs_c)}x C  (preview ${fmt2(ax.preview_vs_c)}x C)  ${bar(ax.solid_pct, 16)} ${fmt1_pct_unsigned(ax.solid_pct)}  [${status}]")
		}
		$lines = $lines.append("")
		$lines = $lines.append("HIGHEST REGRET ON MAIN (relative to estimated manifold M̂):")
		$lines = $lines.append("  1. x86-server      regret ${Math.fmt3(q_x86.main_regret)}  opt=${variant_name(w, q_x86.optimal_variant)}  local d(rt)/d(ct)=${Math.fmt3(q_x86.ct_to_rt_exchange)}")
		$lines = $lines.append("  2. arm64-prod      regret ${Math.fmt3(q_arm.main_regret)}  opt=${variant_name(w, q_arm.optimal_variant)}  local d(rt)/d(ct)=${Math.fmt3(q_arm.ct_to_rt_exchange)}")
		$lines = $lines.append("  3. dev-compile     regret ${Math.fmt3(q_dev.main_regret)}  opt=${variant_name(w, q_dev.optimal_variant)}  local d(rt)/d(ct)=${Math.fmt3(q_dev.ct_to_rt_exchange)}")
		$lines = $lines.append("")
		$lines = $lines.append("HIGHEST EPISTEMIC UNCERTAINTY (most valuable hardware/benchmarks right now):")
		$lines = $lines.append("  x86_64-linux x alloc-heavy repos  (3.1x Frontier Info Multiplier)")
		$lines = $lines.append("")
		$lines = $lines.append("next:")
		$lines = $lines.append("  ./roc-bench try cand-1 --wait       # evaluate unmerged local commit (global win)")
		$lines = $lines.append("  ./roc-bench try cand-5 --wait       # inspect a commit with a single-repo canary alert")
		$lines = $lines.append("  ./roc-bench ask --for x86-server    # project M̂ onto x86-64 server workloads")
		$lines = $lines.append("  ./roc-bench profiles --count 3      # synthesize minimum-regret default profiles")
		$lines
	}

	## Format `roc-bench try` / `roc-bench pr status` and return (lines, exit_code)
	render_pr_report : World, Estimator, U64, Manifold.PrReport, Milestone.MilestoneSummary, Bool -> { lines : List(Str), exit_code : U64 }
	render_pr_report = |w, est, main_var, rep, ms, is_try| {
		d = est.latent_dim
		c = rep.variant
		nm = variant_name(w, c)
		wit = variant_name(w, rep.witness_variant)
		cls = class_str(rep.classification)
		top_p = match rep.classification {
			FrontierExpansion => rep.p_expands
			ManifoldSlide => rep.p_slides
			Dominated => rep.p_dominated
			NoOp => rep.p_noop
		}

		m_delta = Milestone.pr_milestone_delta(w, est, main_var, c)
		header_kind = if is_try { "try_id:       try-${nm} (unmerged draft; routed to cloud-sandbox + local workers)" } else { "pr_id:        ${nm} (vetted PR; routed to full volunteer + cloud fleet)" }
		verdict_suffix = if rep.canary_alert { "  +  CANARY ALERT" } else { "" }

		var $lines = [
			header_kind,
			"VERDICT:      ${cls} (P=${Math.fmt3(top_p)})${verdict_suffix}",
			"PROBS:        exp=${Math.fmt3(rep.p_expands)}  slide=${Math.fmt3(rep.p_slides)}  dom=${Math.fmt3(rep.p_dominated)}  noop=${Math.fmt3(rep.p_noop)}",
			"MILESTONE:    ${ms.title} -> ${Math.fmt_pct(m_delta)} bar fill (${fmt1_pct_unsigned(ms.solid_fill)} -> ${fmt1_pct_unsigned((ms.solid_fill + m_delta).min(1.0))})",
			"DELTA_HV:     +${Math.fmt3(rep.mean_delta_hv)}",
			"SIGNED_DIST:  ${Math.fmt3(rep.mean_signed_dist)} +/- ${Math.fmt3(rep.std_signed_dist)}",
			"WITNESS:      ${wit}",
			"",
			"INTRINSIC FACTORS (delta vs launch baseline, lower is better):",
		]

		for j in 0.U64..<d {
			zm = Math.get_f64(est.z_mean, c * d + j)
			zs = Math.get_f64(est.z_cov, c * d * d + j * d + j).max(0.0).sqrt()
			c_note = if j >= 2 {
				ratio = Milestone.ratio_vs_c(Milestone.launch_c_log_gap(j) + zm)
				tag = if ratio <= 1.0 { "BEATS C!" } else { "vs C" }
				"  -> ${fmt2(ratio)}x C (${tag})"
			} else {
				""
			}
			$lines = $lines.append("  ${factor_name(j)}  ${Math.fmt_pct(zm)} +/- ${fmt1_pct_unsigned(zs)}${c_note}")
		}

		$lines = $lines.append("")
		if rep.canary_alert {
			rname = Milestone.repo_name(rep.canary_repo)
			$lines = $lines.append("CANARY ALERTS (1 repo broke the low-rank manifold prediction):")
			$lines = $lines.append("  ! repo=${rname} (r${rep.canary_repo.to_str()})  metric=${metric_name(rep.canary_metric)}  ${Math.fmt_pct(rep.canary_delta)}  (z=${Math.fmt3(rep.canary_zscore)})")
		} else {
			$lines = $lines.append("CANARY ALERTS: none")
		}

		$lines = $lines.append("")
		$lines = $lines.append("next:")
		if rep.canary_alert {
			rname = Milestone.repo_name(rep.canary_repo)
			$lines = $lines.append("  ./roc-bench repro ${nm} --repo ${rname}   # reproduce canary locally")
		}
		if rep.classification == FrontierExpansion {
			$lines = $lines.append("  ./roc-bench compose ${c.to_str()} 2       # test stacking with fast_typecheck")
		} else if rep.classification == ManifoldSlide {
			$lines = $lines.append("  ./roc-bench profiles --count 3            # check whether ${wit} already covers this corner")
		}
		$lines = $lines.append("  ./roc-bench gaps                          # view remaining milestone gaps")

		exit_code = if rep.canary_alert or rep.classification == Dominated {
			3.U64
		} else if top_p < 0.75 {
			2.U64
		} else {
			0.U64
		}

		{ lines: $lines, exit_code: exit_code }
	}

	## Emit bespoke line-record snapshot (ZERO JSON) for the read-only Milestone Website.
	## Every single number comes directly from the live pure-Roc Pareto manifold estimator!
	render_snapshot : World, Estimator, List(U64), List(Manifold.PrReport), Milestone.MilestoneSummary, List(U64), F64, F64 -> List(Str)
	render_snapshot = |w, est, obs_per_m, cand_reports, ms, synth_profiles, synth_reg, main_reg| {
		d = est.latent_dim
		var $lines = [
			"FORMAT|roc-bench-snapshot-v1",
			"MILESTONE|${ms.id}|${ms.title}|${Math.fmt3(ms.solid_fill)}|${Math.fmt3(ms.ghost_fill)}|${Math.fmt3(ms.cert_pct)}|${ms.repos_beating_c_main.to_str()}|${ms.repos_beating_c_preview.to_str()}|${ms.total_repos.to_str()}|${Math.fmt3(ms.compile_delta_pct)}|${if ms.compile_guardrail_ok { "ok" } else { "warn" }}",
			"REGRET|${Math.fmt3(main_reg)}|${Math.fmt3(synth_reg)}|${synth_profiles.len().to_str()}",
		]

		for ax in ms.axes {
			$lines = $lines.append("AXIS|${ax.name}|${fmt2(ax.launch_vs_c)}|${fmt2(ax.main_vs_c)}|${fmt2(ax.preview_vs_c)}|${Math.fmt3(ax.solid_pct)}|${Math.fmt3(ax.ghost_pct)}")
		}

		# Open candidate PRs evaluated against M̂
		for rep in cand_reports {
			nm = variant_name(w, rep.variant)
			wit = variant_name(w, rep.witness_variant)
			cls = class_str(rep.classification)
			m_delta = Milestone.pr_milestone_delta(w, est, ms.main_variant, rep.variant)
			z0 = Math.get_f64(est.z_mean, rep.variant * d + 0)
			z1 = Math.get_f64(est.z_mean, rep.variant * d + 1)
			z2 = Math.get_f64(est.z_mean, rep.variant * d + 2)
			z3 = Math.get_f64(est.z_mean, rep.variant * d + 3)
			z4 = Math.get_f64(est.z_mean, rep.variant * d + 4)
			canary_flag = if rep.canary_alert { "1" } else { "0" }
			canary_desc = if rep.canary_alert {
				"${Milestone.repo_name(rep.canary_repo)}/${metric_name(rep.canary_metric)} ${Math.fmt_pct(rep.canary_delta)} (z=${Math.fmt3(rep.canary_zscore)})"
			} else {
				"none"
			}
			$lines = $lines.append("PR|${rep.variant.to_str()}|${nm}|${cls}|${Math.fmt3(rep.p_expands)}|${Math.fmt3(rep.mean_delta_hv)}|${Math.fmt3(m_delta)}|${Math.fmt3(rep.mean_signed_dist)}|${wit}|${canary_flag}|${canary_desc}|${Math.fmt3(z0)}|${Math.fmt3(z1)}|${Math.fmt3(z2)}|${Math.fmt3(z3)}|${Math.fmt3(z4)}")
		}

		# Submitted benchmark repos (public + private-local)
		for r in ms.repos {
			priv = if r.is_private { "private" } else { "public" }
			bc = if r.beats_c { "1" } else { "0" }
			cc = if r.canary_caught { "1" } else { "0" }
			w0 = Math.get_f64(r.w_rt, 0)
			w1 = Math.get_f64(r.w_rt, 1)
			w2 = Math.get_f64(r.w_rt, 2)
			w3 = Math.get_f64(r.w_rt, 3)
			w4 = Math.get_f64(r.w_rt, 4)
			$lines = $lines.append("REPO|${r.id.to_str()}|${r.name}|${r.archetype}|${priv}|${fmt2(r.main_vs_c_rt)}|${fmt2(r.frontier_vs_c_rt)}|${Math.fmt3(r.beats_c_prob)}|${bc}|${Math.fmt3(r.novelty)}|${cc}|${r.canary_info}|${Math.fmt3(w0)}|${Math.fmt3(w1)}|${Math.fmt3(w2)}|${Math.fmt3(w3)}|${Math.fmt3(w4)}")
		}

		# Compute fleet workers (ranked by Information Gain = clean precision * runs)
		for m in 0.U64..<w.num_machines {
			arch = match w.machine_arch.get(m) {
				Ok(a) => a
				Err(_) => 0
			}
			sig = Math.get_f64(est.sigma_mk, m * w.num_metrics + 2)
			runs = match obs_per_m.get(m) {
				Ok(v) => v
				Err(_) => 0
			}
			# Info gain proxy: runs weighted by 1 / (1 + (sigma / 0.015)^2)
			prec_w = 1.0 / (1.0 + (sig / 0.015) * (sig / 0.015))
			info_score = runs.to_f64() * prec_w
			$lines = $lines.append("WORKER|${m.to_str()}|${worker_name(m)}|${arch_name(arch)}|${Math.fmt3(sig)}|${noise_grade(sig)}|${runs.to_str()}|${Math.fmt3(info_score)}")
		}

		# Synthesized default profiles
		for px in synth_profiles {
			$lines = $lines.append("PROFILE|${px.to_str()}|${variant_name(w, px)}")
		}

		$lines
	}
}
