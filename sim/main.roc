app [main!] { pf: platform "../../roc/test/fx/platform/main.roc" }

import pf.Stdout
import Math
import Rng
import World
import Estimator
import Manifold
import Scheduler

variant_name : World, U64 -> Str
variant_name = |w, idx| {
	match w.variant_names.get(idx) {
		Ok(s) => s
		Err(_) => "v${idx.to_str()}"
	}
}

class_label : Manifold.PrClass -> Str
class_label = |c| {
	match c {
		FrontierExpansion => "EXPANSION "
		ManifoldSlide => "SLIDE     "
		Dominated => "DOMINATED "
		NoOp => "NO-OP     "
	}
}

metric_label : U64 -> Str
metric_label = |k| {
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
		s0: 0.0,
		s1: 0.0,
		s2: 0.0,
		s3: 0.0,
	}
}

collect_aa_calibration : World, Rng, U64 -> (List(Estimator.Obs), Rng)
collect_aa_calibration = |w, rng, pairs_per_machine| {
	var $r = rng
	var $obs = []
	for m in 0.U64..<w.num_machines {
		for rep in 0.U64..<pairs_per_machine {
			p = (m * 3 + rep) % w.num_repos
			(ys, r1) = World.observe_pair(w, $r, 0, 0, p, m)
			$r = r1
			$obs = $obs.append(mk_obs(0, 0, p, m, ys))
		}
	}
	($obs, $r)
}

run_base_experiment : World, List(U64), List(F64), U64, List(F64), U64, Bool, U64 -> {
	est : Estimator,
	obs : List(Estimator.Obs),
	checkpoints : List({ runs : U64, cost : F64, hv_err : F64, igd_val : F64, z_rmse : F64, front_rmse : F64 }),
}
run_base_experiment = |w, base_set, pref_grid, num_prefs, hv_pts, h_count, use_active, seed| {
	utopia = -0.30
	d = w.latent_dim
	true_front = Manifold.pareto_indices(w.z_true, base_set, d)
	true_hv = Manifold.hypervolume(w.z_true, base_set, d, hv_pts, h_count)

	var $rng = Rng.from_seed(seed)
	(aa_obs, r0) = collect_aa_calibration(w, $rng, 5)
	$rng = r0

	var $obs = aa_obs
	var $est = Estimator.init(w)
	$est = Estimator.fit($est, $obs)

	# Minimal seed: 1 run on each atomic PR 1..6 (6 runs total)
	for x in 1.U64..=6 {
		m = x % w.num_machines
		p = (x * 5) % w.num_repos
		(ys, r1) = World.observe_pair(w, $rng, x, 0, p, m)
		$rng = r1
		$obs = $obs.append(mk_obs(x, 0, p, m, ys))
	}
	$est = Estimator.fit($est, $obs)

	checkpoints_at : List(U64)
	checkpoints_at = [60, 120, 240, 360]
	var $results = []
	var $total_cost = 0.0
	var $runs_done = 6.U64

	while $runs_done < 360 {
		batch_size = if $runs_done == 6 { 9.U64 } else { 15.U64 }
		(draws, r_d) = Manifold.sample_z_draws($est, $rng, 24)
		$rng = r_d
		rel = Manifold.frontier_relevance(draws, 24, w.num_variants, base_set, d, pref_grid, num_prefs, utopia)

		var $batch_est = $est
		for step in 0.U64..<batch_size {
			if $runs_done >= 360 {
				break
			}
			m = ($runs_done + step) % w.num_machines

			job = if use_active {
				(j, r1) = Scheduler.select_job($batch_est, w, base_set, rel, m, w.num_base_variants, 0.0, $rng)
				$rng = r1
				$batch_est = Scheduler.update_inflight_cov($batch_est, j.x, j.p, m)
				j
			} else {
				(x_off, r1) = Rng.next_index($rng, w.num_base_variants - 1)
				(p_idx, r2) = Rng.next_index(r1, w.num_repos)
				$rng = r2
				{ x: x_off + 1, x_ref: 0, p: p_idx }
			}

			(ys, r_obs) = World.observe_pair(w, $rng, job.x, job.x_ref, job.p, m)
			$rng = r_obs
			$obs = $obs.append(mk_obs(job.x, job.x_ref, job.p, m, ys))
			$total_cost = $total_cost + Math.get_f64(w.repo_cost, job.p)
			$runs_done = $runs_done + 1
		}

		$est = Estimator.fit($est, $obs)

		for cp in checkpoints_at {
			if $runs_done == cp {
				est_front = Manifold.pareto_indices($est.z_mean, base_set, d)
				est_true_hv = Manifold.hypervolume(w.z_true, est_front, d, hv_pts, h_count)
				hv_err = (true_hv - est_true_hv).abs()
				igd_val = Manifold.igd(w.z_true, true_front, est_front, d)

				var $sq = 0.0
				for x in 1.U64..<w.num_base_variants {
					for j in 0.U64..<d {
						diff = Math.get_f64($est.z_mean, x * d + j) - Math.get_f64(w.z_true, x * d + j)
						$sq = $sq + diff * diff
					}
				}
				z_rmse = ($sq / ((w.num_base_variants - 1) * d).to_f64()).sqrt()

				var $fsq = 0.0
				for x in true_front {
					for j in 0.U64..<d {
						diff = Math.get_f64($est.z_mean, x * d + j) - Math.get_f64(w.z_true, x * d + j)
						$fsq = $fsq + diff * diff
					}
				}
				front_rmse = ($fsq / (true_front.len() * d).to_f64()).sqrt()

				$results = $results.append({
					runs: $runs_done,
					cost: $total_cost,
					hv_err: hv_err,
					igd_val: igd_val,
					z_rmse: z_rmse,
					front_rmse: front_rmse,
				})
			}
		}
	}

	{ est: $est, obs: $obs, checkpoints: $results }
}

main! = || {
	w = World.build(20261204)
	d = w.latent_dim
	utopia = -0.30
	ref_pt = 0.20

	var $base_set = []
	for x in 0.U64..<w.num_base_variants {
		$base_set = $base_set.append(x)
	}

	pref_grid = Manifold.build_pref_grid(d)
	num_prefs = pref_grid.len() // d
	h_count = 2000.U64
	hv_pts = Manifold.build_hv_points(h_count, d, utopia, ref_pt)

	true_front = Manifold.pareto_indices(w.z_true, $base_set, d)
	true_hv = Manifold.hypervolume(w.z_true, $base_set, d, hv_pts, h_count)

	Stdout.line!("=======================================================================================")
	Stdout.line!("  ROC MULTIDIMENSIONAL PARETO MANIFOLD SANDBOX (Pure Roc Simulation)")
	Stdout.line!("=======================================================================================")
	Stdout.line!("World: P=${w.num_repos.to_str()} repos, M=${w.num_machines.to_str()} machines (3 archs), K=${w.num_metrics.to_str()} metrics => D=${(w.num_repos * w.num_machines * w.num_metrics).to_str()} coords")
	Stdout.line!("Intrinsic bottleneck dim: d=${d.to_str()} | Base variants: ${w.num_base_variants.to_str()} (true Pareto front: ${true_front.len().to_str()}, dominated: ${(w.num_base_variants - true_front.len()).to_str()}, HV=${Math.fmt3(true_hv)})")
	Stdout.line!("")

	# -------------------------------------------------------------------------
	# EXPERIMENT 1: Manifold Recovery vs. Compute Budget (Active vs Uniform)
	# -------------------------------------------------------------------------
	Stdout.line!("--- EXPERIMENT 1: Manifold Recovery at >95% Sparsity (Active vs Uniform) ---")
	unif_res = run_base_experiment(w, $base_set, pref_grid, num_prefs, hv_pts, h_count, False, 1001)
	act_res = run_base_experiment(w, $base_set, pref_grid, num_prefs, hv_pts, h_count, True, 1001)

	Stdout.line!("Runs | Mode    | Cost    | HV Error | IGD (Z*) | Front RMSE | All Z RMSE | Tensor Filled")
	Stdout.line!("-----+---------+---------+----------+----------+------------+------------+--------------")
	for idx in 0.U64..<unif_res.checkpoints.len() {
		u = match unif_res.checkpoints.get(idx) {
			Ok(v) => v
			Err(_) => { runs: 0, cost: 0.0, hv_err: 0.0, igd_val: 0.0, z_rmse: 0.0, front_rmse: 0.0 }
		}
		a = match act_res.checkpoints.get(idx) {
			Ok(v) => v
			Err(_) => { runs: 0, cost: 0.0, hv_err: 0.0, igd_val: 0.0, z_rmse: 0.0, front_rmse: 0.0 }
		}
		fill = u.runs.to_f64() / ((w.num_base_variants - 1) * w.num_repos * w.num_machines).to_f64()
		Stdout.line!("${u.runs.to_str()}  | Uniform | ${Math.fmt3(u.cost)} | ${Math.fmt3(u.hv_err)}    | ${Math.fmt3(u.igd_val)}    | ${Math.fmt3(u.front_rmse)}      | ${Math.fmt3(u.z_rmse)}      | ${Math.fmt_pct(fill)}")
		Stdout.line!("${a.runs.to_str()}  | Active  | ${Math.fmt3(a.cost)} | ${Math.fmt3(a.hv_err)}    | ${Math.fmt3(a.igd_val)}    | ${Math.fmt3(a.front_rmse)}      | ${Math.fmt3(a.z_rmse)}      | ${Math.fmt_pct(fill)}")
	}
	Stdout.line!("")

	Stdout.line!("Calibrated Machine Noise (runtime metric k=2, true vs Student-t4 A/A EM):")
	var $noise_line = "  "
	for m in 0.U64..<w.num_machines {
		t_s = Math.get_f64(w.machine_noise, m)
		e_s = Math.get_f64(act_res.est.sigma_mk, m * w.num_metrics + 2)
		$noise_line = "${$noise_line}m${m.to_str()}:${Math.fmt3(t_s)}/${Math.fmt3(e_s)}  "
	}
	Stdout.line!($noise_line)
	Stdout.line!("")

	# -------------------------------------------------------------------------
	# EXPERIMENT 2: Geometric PR Classification Across 6 Archetypes
	# -------------------------------------------------------------------------
	Stdout.line!("--- EXPERIMENT 2: Geometric PR Classification (6 Candidate Archetypes) ---")
	var $all_obs = act_res.obs
	var $est2 = act_res.est
	var $rng2 = Rng.from_seed(7777)

	var $cand_set = []
	for c in w.num_base_variants..<w.num_variants {
		$cand_set = $cand_set.append(c)
	}

	var $cand_runs = 0.U64
	while $cand_runs < 240 {
		var $cand_rel = Math.zeros(w.num_variants)
		for c in $cand_set {
			$cand_rel = Math.set_f64($cand_rel, c, 1.0)
		}

		var $batch_est2 = $est2
		for _ in 0.U64..<20 {
			m = $cand_runs % w.num_machines
			(job, r1) = Scheduler.select_job($batch_est2, w, $cand_set, $cand_rel, m, w.num_base_variants, 1.0, $rng2)
			$batch_est2 = Scheduler.update_inflight_cov($batch_est2, job.x, job.p, m)
			(ys, r2) = World.observe_pair(w, r1, job.x, job.x_ref, job.p, m)
			$rng2 = r2
			$all_obs = $all_obs.append(mk_obs(job.x, job.x_ref, job.p, m, ys))
			$cand_runs = $cand_runs + 1
		}
		$est2 = Estimator.fit($est2, $all_obs)
	}

	(draws2, r_fin) = Manifold.sample_z_draws($est2, $rng2, 32)
	_ = r_fin

	Stdout.line!("Candidate PR                   | Verdict    | P(Exp) | P(Sld) | P(Dom) | P(Nop) | dHV   | Dist   | Witness            | Canary")
	Stdout.line!("-------------------------------+------------+--------+--------+--------+--------+-------+--------+--------------------+-------------------------------------")
	for c in $cand_set {
		rep = Manifold.classify_pr($est2, c, $base_set, draws2, 32, pref_grid, num_prefs, hv_pts, h_count, utopia)
		nm = variant_name(w, c)
		wit = variant_name(w, rep.witness_variant)
		canary_str = if rep.canary_alert {
			"ALERT r${rep.canary_repo.to_str()}/${metric_label(rep.canary_metric)} ${Math.fmt_pct(rep.canary_delta)} (z=${Math.fmt3(rep.canary_zscore)})"
		} else {
			"none"
		}
		Stdout.line!("${nm} | ${class_label(rep.classification)} | ${Math.fmt3(rep.p_expands)}  | ${Math.fmt3(rep.p_slides)}  | ${Math.fmt3(rep.p_dominated)}  | ${Math.fmt3(rep.p_noop)}  | ${Math.fmt3(rep.mean_delta_hv)} | ${Math.fmt3(rep.mean_signed_dist)} | ${wit} | ${canary_str}")
	}
	Stdout.line!("")

	# -------------------------------------------------------------------------
	# EXPERIMENT 3: Cold-Start Onboarding of a Brand-New User Repo
	# -------------------------------------------------------------------------
	Stdout.line!("--- EXPERIMENT 3: Cold-Start Repo Onboarding (d+2 = 7 D-Optimal Probes) ---")
	est_front2 = Manifold.pareto_indices($est2.z_mean, $base_set, d)
	probes = Scheduler.select_d_optimal_probes($est2.z_mean, est_front2, d, d + 2)
	var $probe_str = "D-optimal probe variants: "
	for px in probes {
		$probe_str = "${$probe_str}${variant_name(w, px)}  "
	}
	Stdout.line!($probe_str)

	# Unseen allocation-heavy ARM64 repo (sharply different from the structural prior!)
	new_w_fe_true = [0.55, 0.05, 0.0, 0.0, 0.40]
	new_w_rt_true = [0.0, 0.0, 0.25, 0.05, 0.70]
	var $rng3 = Rng.from_seed(9001)
	sigma_m0 = Math.get_f64($est2.sigma_mk, 0)
	var $fe_probes = []
	var $rt_probes = []

	for px in probes {
		(t1, r1) = Rng.next_student_t4($rng3)
		(t2, r2) = Rng.next_student_t4(r1)
		$rng3 = r2
		y_fe = Math.dot(new_w_fe_true, 0, w.z_true, px * d, d) + t1 * Math.get_f64(w.machine_noise, 0)
		y_rt = Math.dot(new_w_rt_true, 0, w.z_true, px * d, d) + t2 * Math.get_f64(w.machine_noise, 0)
		$fe_probes = $fe_probes.append({ x: px, y: y_fe, sigma: sigma_m0 })
		$rt_probes = $rt_probes.append({ x: px, y: y_rt, sigma: sigma_m0 })
	}

	w_fe_inferred = Estimator.infer_cold_start_loading($est2, 0, 0, $fe_probes)
	w_rt_inferred = Estimator.infer_cold_start_loading($est2, 0, 2, $rt_probes)

	var $fe_err2 = 0.0
	var $rt_err2 = 0.0
	var $fe_prior_err2 = 0.0
	var $rt_prior_err2 = 0.0
	prior_fe = Estimator.prior_loading(0, 0)
	prior_rt = Estimator.prior_loading(0, 2)
	for x in 1.U64..<w.num_base_variants {
		t_fe = Math.dot(new_w_fe_true, 0, w.z_true, x * d, d)
		p_fe = Math.dot(w_fe_inferred, 0, $est2.z_mean, x * d, d)
		b_fe = Math.dot(prior_fe, 0, $est2.z_mean, x * d, d)
		$fe_err2 = $fe_err2 + (p_fe - t_fe) * (p_fe - t_fe)
		$fe_prior_err2 = $fe_prior_err2 + (b_fe - t_fe) * (b_fe - t_fe)

		t_rt = Math.dot(new_w_rt_true, 0, w.z_true, x * d, d)
		p_rt = Math.dot(w_rt_inferred, 0, $est2.z_mean, x * d, d)
		b_rt = Math.dot(prior_rt, 0, $est2.z_mean, x * d, d)
		$rt_err2 = $rt_err2 + (p_rt - t_rt) * (p_rt - t_rt)
		$rt_prior_err2 = $rt_prior_err2 + (b_rt - t_rt) * (b_rt - t_rt)
	}
	n_eval = (w.num_base_variants - 1).to_f64()
	Stdout.line!("  frontend_ct W* = [0.55, 0.05, 0.00, 0.00, 0.40]")
	Stdout.line!("  frontend_ct Ŵ  = [${Math.fmt3(Math.get_f64(w_fe_inferred, 0))}, ${Math.fmt3(Math.get_f64(w_fe_inferred, 1))}, ${Math.fmt3(Math.get_f64(w_fe_inferred, 2))}, ${Math.fmt3(Math.get_f64(w_fe_inferred, 3))}, ${Math.fmt3(Math.get_f64(w_fe_inferred, 4))}]")
	Stdout.line!("  frontend_ct pred RMSE across all 33 variants: prior=${Math.fmt3(($fe_prior_err2 / n_eval).sqrt())} -> after 7 probes=${Math.fmt3(($fe_err2 / n_eval).sqrt())}")
	Stdout.line!("  runtime     W* = [0.00, 0.00, 0.25, 0.05, 0.70]")
	Stdout.line!("  runtime     Ŵ  = [${Math.fmt3(Math.get_f64(w_rt_inferred, 0))}, ${Math.fmt3(Math.get_f64(w_rt_inferred, 1))}, ${Math.fmt3(Math.get_f64(w_rt_inferred, 2))}, ${Math.fmt3(Math.get_f64(w_rt_inferred, 3))}, ${Math.fmt3(Math.get_f64(w_rt_inferred, 4))}]")
	Stdout.line!("  runtime     pred RMSE across all 33 variants: prior=${Math.fmt3(($rt_prior_err2 / n_eval).sqrt())} -> after 7 probes=${Math.fmt3(($rt_err2 / n_eval).sqrt())}")
	Stdout.line!("")

	# -------------------------------------------------------------------------
	# EXPERIMENT 4: Profile Synthesis & "Ask the Manifold" Queries
	# -------------------------------------------------------------------------
	Stdout.line!("--- EXPERIMENT 4: Minimax-Regret Profile Synthesis & Manifold Queries ---")
	synth_est = Manifold.synthesize_profiles($est2.z_mean, $base_set, 3, d, pref_grid, num_prefs, utopia)
	synth_true = Manifold.synthesize_profiles(w.z_true, $base_set, 3, d, pref_grid, num_prefs, utopia)
	est_profiles_true_reg = Manifold.cover_regret(w.z_true, synth_est.profiles, true_front, d, pref_grid, num_prefs, utopia)

	var $p_names = ""
	for px in synth_est.profiles {
		$p_names = "${$p_names}[${variant_name(w, px)}] "
	}
	Stdout.line!("Synthesized B=3 default profiles from M̂: ${$p_names}")
	Stdout.line!("  Expected Chebyshev regret across preference simplex:")
	Stdout.line!("    Single default (main only):            ${Math.fmt3(synth_true.single_main_regret)}")
	Stdout.line!("    Oracle B=3 profiles (ground truth M*): ${Math.fmt3(synth_true.expected_regret)}")
	Stdout.line!("    Estimated B=3 profiles (from M̂):       ${Math.fmt3(est_profiles_true_reg)}")
	Stdout.line!("")

	Stdout.line!("Sample 'Ask the Manifold' User Queries (from M̂):")
	q_dev = Manifold.query_manifold($est2.z_mean, $base_set, d, [0.45, 0.45, 0.04, 0.03, 0.03], utopia)
	q_arm = Manifold.query_manifold($est2.z_mean, $base_set, d, [0.04, 0.04, 0.52, 0.05, 0.35], utopia)
	q_x86 = Manifold.query_manifold($est2.z_mean, $base_set, d, [0.04, 0.04, 0.05, 0.55, 0.32], utopia)

	Stdout.line!("  1) Dev fast-compile profile:  opt=${variant_name(w, q_dev.optimal_variant)} | main regret=${Math.fmt3(q_dev.main_regret)} | local d(rt)/d(ct)=${Math.fmt3(q_dev.ct_to_rt_exchange)} via ${variant_name(w, q_dev.nearest_tradeoff_variant)}")
	Stdout.line!("  2) Apple Silicon prod app:    opt=${variant_name(w, q_arm.optimal_variant)} | main regret=${Math.fmt3(q_arm.main_regret)} | local d(rt)/d(ct)=${Math.fmt3(q_arm.ct_to_rt_exchange)} via ${variant_name(w, q_arm.nearest_tradeoff_variant)}")
	Stdout.line!("  3) Linux x86-64 server:       opt=${variant_name(w, q_x86.optimal_variant)} | main regret=${Math.fmt3(q_x86.main_regret)} | local d(rt)/d(ct)=${Math.fmt3(q_x86.ct_to_rt_exchange)} via ${variant_name(w, q_x86.nearest_tradeoff_variant)}")
	Stdout.line!("")

	# -------------------------------------------------------------------------
	# EXPERIMENT 5: 3-Stage Hierarchical Cross-Arch Prior + Bounded Preference Cones (M5 Only)
	# -------------------------------------------------------------------------
	Stdout.line!("--- EXPERIMENT 5: Hierarchical Cross-Arch Prior + Bounded Preference Cones (M5 Only) ---")
	e5_init = Estimator.init_dynamic(6, 3, 2, 3, 4, 5, [0, 1], [[], [], [], [], [], []])
	# Only machine 0 (ARM64) observes 3 repos per candidate; machine 1 (x86-64) has ZERO observations!
	e5_obs = [
		# A/A noise calibration on machine 0
		{ x: 0, x_ref: 0, p: 0, m: 0, y0: 0.005, y1: -0.004, y2: 0.006, y3: 0.002, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 0, x_ref: 0, p: 1, m: 0, y0: -0.006, y1: 0.005, y2: -0.005, y3: -0.001, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 0, x_ref: 0, p: 2, m: 0, y0: 0.003, y1: -0.003, y2: 0.004, y3: 0.002, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		# Variant 1: COMPILE_ONLY (same .text BLAKE3 -> runtime/RSS provably 0, -14% frontend)
		{ x: 1, x_ref: 0, p: 0, m: 0, y0: -0.14, y1: -0.01, y2: 0.0, y3: 0.0, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 1, x_ref: 0, p: 1, m: 0, y0: -0.15, y1: 0.00, y2: 0.0, y3: 0.0, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 1, x_ref: 0, p: 2, m: 0, y0: -0.13, y1: -0.01, y2: 0.0, y3: 0.0, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		# Variant 2: MONOTONE win (new ARC pass: +3% codegen compile time, -16% ARM64 runtime, -8% RSS)
		{ x: 2, x_ref: 0, p: 0, m: 0, y0: 0.01, y1: 0.03, y2: -0.16, y3: -0.08, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 2, x_ref: 0, p: 1, m: 0, y0: 0.01, y1: 0.04, y2: -0.17, y3: -0.07, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 2, x_ref: 0, p: 2, m: 0, y0: 0.01, y1: 0.03, y2: -0.15, y3: -0.09, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		# Variant 3: MONOTONE pessimization (+14% ARM64 runtime everywhere)
		{ x: 3, x_ref: 0, p: 0, m: 0, y0: 0.01, y1: 0.01, y2: 0.14, y3: 0.05, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 3, x_ref: 0, p: 1, m: 0, y0: 0.00, y1: 0.02, y2: 0.13, y3: 0.04, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 3, x_ref: 0, p: 2, m: 0, y0: 0.01, y1: 0.01, y2: 0.15, y3: 0.06, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		# Variant 4: BOUNDARY tradeoff (scope=boundary / inlining: -10% ARM64 runtime, x86 unknown)
		{ x: 4, x_ref: 0, p: 0, m: 0, y0: 0.01, y1: 0.03, y2: -0.10, y3: 0.02, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 4, x_ref: 0, p: 1, m: 0, y0: 0.00, y1: 0.03, y2: -0.11, y3: 0.03, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 4, x_ref: 0, p: 2, m: 0, y0: 0.01, y1: 0.02, y2: -0.09, y3: 0.02, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		# Variant 5: Bad compile-time exchange rate ("death by 1000 cuts": +4% ct for -0.4% rt)
		{ x: 5, x_ref: 0, p: 0, m: 0, y0: 0.02, y1: 0.04, y2: -0.004, y3: 0.00, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 5, x_ref: 0, p: 1, m: 0, y0: 0.02, y1: 0.04, y2: -0.003, y3: 0.00, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
		{ x: 5, x_ref: 0, p: 2, m: 0, y0: 0.02, y1: 0.04, y2: -0.005, y3: 0.00, s0: 0.0, s1: 0.0, s2: 0.0, s3: 0.0 },
	]
	e5_regimes = [0, 2, 1, 1, 0, 1]
	e5_est = Estimator.fit_with_regimes(e5_init, e5_obs, e5_regimes)
	(e5_draws, _) = Manifold.sample_z_draws(e5_est, Rng.from_seed(555), 32)
	speed_cone = Manifold.build_speed_cone(d)
	num_speed = speed_cone.len() // d
	compile_cone = Manifold.build_compile_cone(d)
	num_compile = compile_cone.len() // d
	e5_labels = [
		"main",
		"V1 COMPILE_ONLY (-14% fe)       ",
		"V2 MONOTONE_WIN (+3% cg,-16% rt)",
		"V3 MONOTONE_PESS (+14% rt)      ",
		"V4 BOUNDARY (backend/inlining)  ",
		"V5 BAD_EXCHANGE (+4% cg,-0.4%rt)",
	]
	for vx in 1.U64..<6 {
		rg = match e5_regimes.get(vx) {
			Ok(v) => v
			Err(_) => 0
		}
		(cg, cnp) = if rg == 2 { (compile_cone, num_compile) } else { (speed_cone, num_speed) }
		rep = Manifold.classify_pr(e5_est, vx, [0], e5_draws, 32, cg, cnp, hv_pts, h_count, utopia)
		arm_m = Math.get_f64(e5_est.z_mean, vx * d + 2)
		arm_s = Math.get_f64(e5_est.z_cov, vx * d * d + 2 * d + 2).max(0.0).sqrt()
		x86_m = Math.get_f64(e5_est.z_mean, vx * d + 3)
		x86_s = Math.get_f64(e5_est.z_cov, vx * d * d + 3 * d + 3).max(0.0).sqrt()
		lbl = match e5_labels.get(vx) {
			Ok(s) => s
			Err(_) => "v"
		}
		top_p = match rep.classification {
			FrontierExpansion => rep.p_expands
			ManifoldSlide => rep.p_slides
			Dominated => rep.p_dominated
			NoOp => rep.p_noop
		}
		status = if x86_s > 0.09 {
			"COLLECTING(needs x86)"
		} else if top_p < Manifold.confident_p {
			"COLLECTING(uncertain P=${Math.fmt3(top_p)})"
		} else {
			"${class_label(rep.classification)}(P=${Math.fmt3(top_p)})"
		}
		Stdout.line!("  ${lbl} | arm64=${Math.fmt_pct(arm_m)} +/-${Math.fmt3(arm_s * 100.0)}% | x86=${Math.fmt_pct(x86_m)} +/-${Math.fmt3(x86_s * 100.0)}% -> ${status}")
	}
	Stdout.line!("=======================================================================================")
}
