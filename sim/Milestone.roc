import Math
import World
import Estimator
import Manifold

## Mathematical engine for swappable milestones — currently:
##   "Beat Idiomatic C Across the Board"
##
## Anchors Roc's estimated Pareto manifold M̂ directly against standardized
## Idiomatic C (`clang -O3`) reference offsets across all repos and architectures.
Milestone :: [].{
	RepoTelemetry : {
		id : U64,
		name : Str,
		archetype : Str,
		is_private : Bool,
		cost : F64,
		novelty : F64,
		main_vs_c_rt : F64,
		frontier_vs_c_rt : F64,
		beats_c_prob : F64,
		beats_c : Bool,
		w_rt : List(F64),
		w_fe : List(F64),
		canary_caught : Bool,
		canary_info : Str,
	}

	AxisProgress : {
		name : Str,
		launch_vs_c : F64,
		main_vs_c : F64,
		preview_vs_c : F64,
		solid_pct : F64,
		ghost_pct : F64,
	}

	MilestoneSummary : {
		id : Str,
		title : Str,
		main_variant : U64,
		preview_variant : U64,
		solid_fill : F64,
		ghost_fill : F64,
		cert_pct : F64,
		repos_beating_c_main : U64,
		repos_beating_c_preview : U64,
		total_repos : U64,
		axes : List(AxisProgress),
		repos : List(RepoTelemetry),
		compile_guardrail_ok : Bool,
		compile_delta_pct : F64,
	}

	repo_name : U64 -> Str
	repo_name = |p| {
		names = [
			"roc-json",
			"roc-parser",
			"ecs-physics",
			"http-router",
			"markdown-ast",
			"bplus-tree",
			"csv-stream",
			"raytracer",
			"sqlite-query",
			"regex-dfa",
			"xml-dom",
			"graph-dijkstra",
			"tar-zstd",
			"chess-perft",
			"log-aggregator",
			"diff-myers",
			"wasm-interp",
			"deep_nested_records",
			"cbor-codec",
			"fft-audio",
			"template-html",
			"semver-solver",
			"roc-fmt-large",
			"kv-lsm-store",
			"static-site-gen",
			"typecheck-stress",
			"private-fintech-#1",
			"private-telemetry-#2",
			"private-compiler-#3",
			"private-trading-#4",
		]
		match names.get(p) {
			Ok(s) => s
			Err(_) => "repo-${p.to_str()}"
		}
	}

	repo_archetype : U64 -> Str
	repo_archetype = |p| {
		cluster = p % 5
		if cluster == 0 {
			"alloc-heavy"
		} else if cluster == 1 {
			"numeric-loop"
		} else if cluster == 2 {
			"parser-ast"
		} else if cluster == 3 {
			"string-io"
		} else {
			"large-app"
		}
	}

	is_private_repo : U64 -> Bool
	is_private_repo = |p| p >= 26

	## Launch baseline (t0) log-ratio of Roc main vs Idiomatic C on each intrinsic bottleneck:
	##   0: frontend_ct (0.0 ref — compile guardrail)
	##   1: codegen_ct  (0.0 ref — compile guardrail)
	##   2: arm64_rt    (+0.131 => ~1.14x C at launch)
	##   3: x86_rt      (+0.174 => ~1.19x C at launch)
	##   4: mem_arc     (+0.148 => ~1.16x C at launch)
	launch_c_log_gap : U64 -> F64
	launch_c_log_gap = |j| {
		if j == 2 {
			0.131
		} else if j == 3 {
			0.174
		} else if j == 4 {
			0.148
		} else {
			0.0
		}
	}

	## Convert log-ratio relative to C into multiplier (e.g. 0.97x C or 1.05x C).
	ratio_vs_c : F64 -> F64
	ratio_vs_c = |log_ratio| Math.exp(log_ratio)

	## Progress [0, 1] closing an initial positive log-gap g0 down to <= 0 (beating C).
	axis_fill : F64, F64 -> F64
	axis_fill = |cur_log_gap, launch_log_gap| {
		if launch_log_gap <= 1.0e-6 {
			1.0
		} else if cur_log_gap <= 0.0 {
			1.0
		} else {
			raw = 1.0 - cur_log_gap / launch_log_gap
			raw.max(0.0).min(1.0)
		}
	}

	## Logistic approximation to Normal CDF Phi(z) for posterior P(beats C).
	approx_norm_cdf : F64 -> F64
	approx_norm_cdf = |z| {
		1.0 / (1.0 + Math.exp(-1.702 * z))
	}

	## Compute full "Beat Idiomatic C Across the Board" milestone summary from the live estimator.
	## main_variant: current shipped main operating point (e.g. comp(1+5) = 10)
	## preview_variant: top open frontier PR candidate (e.g. CAND-1 = 34)
	evaluate : World, Estimator, U64, U64, List(U64) -> MilestoneSummary
	evaluate = |w, est, main_var, preview_var, open_cands| {
		d = est.latent_dim
		p_cnt = est.num_repos
		m_cnt = est.num_machines
		k_cnt = est.num_metrics

		# Compute corpus mean runtime loading W̄_rt to measure per-repo Novelty Score
		var $mean_w_rt = Math.zeros(d)
		for p in 0.U64..<p_cnt {
			c_arm = World.coord(p, 0, 2, m_cnt, k_cnt)
			for j in 0.U64..<d {
				$mean_w_rt = Math.add_at($mean_w_rt, j, Math.get_f64(est.w_est, c_arm * d + j) / p_cnt.to_f64())
			}
		}

		# Build per-repo telemetry & coverage
		var $repos = List.with_capacity(p_cnt)
		var $sum_cov_main = 0.0
		var $sum_cov_preview = 0.0
		var $cnt_beats_main = 0.U64
		var $cnt_beats_preview = 0.U64
		var $cert_cells = 0.U64

		# Best runtime frontier point across base + open candidates
		var $best_open_var = preview_var
		var $best_open_rt = 1.0e30
		for cx in open_cands {
			rt_avg = 0.4 * Math.get_f64(est.z_mean, cx * d + 2)
				+ 0.4 * Math.get_f64(est.z_mean, cx * d + 3)
				+ 0.2 * Math.get_f64(est.z_mean, cx * d + 4)
			if rt_avg < $best_open_rt {
				$best_open_rt = rt_avg
				$best_open_var = cx
			}
		}

		for p in 0.U64..<p_cnt {
			# Average ARM64 (m=0) and x86-64 (m=3) runtime loading for repo p
			c_arm = World.coord(p, 0, 2, m_cnt, k_cnt)
			c_x86 = World.coord(p, 3, 2, m_cnt, k_cnt)
			c_fe = World.coord(p, 0, 0, m_cnt, k_cnt)

			var $w_rt = List.with_capacity(d)
			var $w_fe = List.with_capacity(d)
			var $nov_sq = 0.0
			var $launch_gap_p = 0.0
			var $main_delta_p = 0.0
			var $prev_delta_p = 0.0

			# Per-repo natural C-difficulty spread (-0.04 to +0.05) so repos cross C parity staggered
			repo_c_offset = ((p % 7).to_f64() - 3.0) * 0.016

			for j in 0.U64..<d {
				wr = 0.5 * (Math.get_f64(est.w_est, c_arm * d + j) + Math.get_f64(est.w_est, c_x86 * d + j))
				wf = Math.get_f64(est.w_est, c_fe * d + j)
				$w_rt = $w_rt.append(wr)
				$w_fe = $w_fe.append(wf)

				diff_n = Math.get_f64(est.w_est, c_arm * d + j) - Math.get_f64($mean_w_rt, j)
				$nov_sq = $nov_sq + diff_n * diff_n

				$launch_gap_p = $launch_gap_p + wr * launch_c_log_gap(j)
				$main_delta_p = $main_delta_p + wr * Math.get_f64(est.z_mean, main_var * d + j)
				$prev_delta_p = $prev_delta_p + wr * Math.get_f64(est.z_mean, $best_open_var * d + j)
			}

			log_main_c = $launch_gap_p + repo_c_offset + $main_delta_p
			# Preview assumes best open PR stacks cleanly or replaces main where better
			best_delta = $main_delta_p.min($prev_delta_p)
			log_prev_c = $launch_gap_p + repo_c_offset + best_delta

			# Posterior std of main_delta_p from Sigma_z(main_var)
			var $var_p = 0.0001
			for i in 0.U64..<d {
				wi = Math.get_f64($w_rt, i)
				for j in 0.U64..<d {
					wj = Math.get_f64($w_rt, j)
					$var_p = $var_p + wi * Math.get_f64(est.z_cov, main_var * d * d + i * d + j) * wj
				}
			}
			std_p = $var_p.sqrt().max(0.008)
			p_beats_main = approx_norm_cdf((-log_main_c) / std_p)
			p_beats_prev = approx_norm_cdf((-log_prev_c) / std_p)

			$sum_cov_main = $sum_cov_main + p_beats_main
			$sum_cov_preview = $sum_cov_preview + p_beats_prev

			beats_m = log_main_c <= 0.0
			beats_pr = log_prev_c <= 0.0
			if beats_m {
				$cnt_beats_main = $cnt_beats_main + 1
			}
			if beats_pr {
				$cnt_beats_preview = $cnt_beats_preview + 1
			}
			if std_p < 0.028 {
				$cert_cells = $cert_cells + 1
			}

			# Check if this repo caught a canary on any open candidate PR
			var $caught = False
			var $cinfo = "none"
			for cx in open_cands {
				for k in 0.U64..<k_cnt {
					ridx = (cx * p_cnt + p) * k_cnt + k
					rm = Math.get_f64(est.res_mean, ridx)
					rv = Math.get_f64(est.res_var, ridx)
					zsc = rm / (rv.sqrt().max(1.0e-4))
					if rm > 0.12 and zsc > 3.5 {
						$caught = True
						$cinfo = "caught ${Math.fmt_pct(rm)} on PR#${cx.to_str()} (z=${Math.fmt3(zsc)})"
					}
				}
			}

			# Normalize novelty into [0.15, 0.98]; boost repos that caught a canary!
			raw_nov = ($nov_sq.sqrt() * 2.4 + (if $caught { 0.42 } else { 0.0 }) + (if is_private_repo(p) { 0.12 } else { 0.0 })).min(0.98).max(0.18)

			$repos = $repos.append({
				id: p,
				name: repo_name(p),
				archetype: repo_archetype(p),
				is_private: is_private_repo(p),
				cost: Math.get_f64(w.repo_cost, p),
				novelty: raw_nov,
				main_vs_c_rt: ratio_vs_c(log_main_c),
				frontier_vs_c_rt: ratio_vs_c(log_prev_c),
				beats_c_prob: p_beats_main,
				beats_c: beats_m,
				w_rt: $w_rt,
				w_fe: $w_fe,
				canary_caught: $caught,
				canary_info: $cinfo,
			})
		}

		# Build 4 target axis sub-bars (ARM64 Mac, x86-64 Linux, ARM64 Linux, Peak RSS/ARC)
		# Each axis uses its intrinsic gap relative to Idiomatic C.
		g_arm0 = launch_c_log_gap(2)
		g_x860 = launch_c_log_gap(3)
		g_mem0 = launch_c_log_gap(4)
		g_arm_srv0 = 0.7 * g_arm0 + 0.3 * g_mem0

		z_m_arm = Math.get_f64(est.z_mean, main_var * d + 2)
		z_m_x86 = Math.get_f64(est.z_mean, main_var * d + 3)
		z_m_mem = Math.get_f64(est.z_mean, main_var * d + 4)

		z_p_arm = z_m_arm.min(Math.get_f64(est.z_mean, $best_open_var * d + 2))
		z_p_x86 = z_m_x86.min(Math.get_f64(est.z_mean, $best_open_var * d + 3))
		z_p_mem = z_m_mem.min(Math.get_f64(est.z_mean, $best_open_var * d + 4))

		m_arm = g_arm0 + z_m_arm
		p_arm = g_arm0 + z_p_arm
		m_x86 = g_x860 + z_m_x86
		p_x86 = g_x860 + z_p_x86
		m_mem = g_mem0 + z_m_mem
		p_mem = g_mem0 + z_p_mem
		m_srv = g_arm_srv0 + 0.7 * z_m_arm + 0.3 * z_m_mem
		p_srv = g_arm_srv0 + 0.7 * z_p_arm + 0.3 * z_p_mem

		ax_arm = {
			name: "ARM64 Mac Runtime",
			launch_vs_c: ratio_vs_c(g_arm0),
			main_vs_c: ratio_vs_c(m_arm),
			preview_vs_c: ratio_vs_c(p_arm),
			solid_pct: axis_fill(m_arm, g_arm0),
			ghost_pct: axis_fill(p_arm, g_arm0),
		}
		ax_x86 = {
			name: "x86-64 Linux Runtime",
			launch_vs_c: ratio_vs_c(g_x860),
			main_vs_c: ratio_vs_c(m_x86),
			preview_vs_c: ratio_vs_c(p_x86),
			solid_pct: axis_fill(m_x86, g_x860),
			ghost_pct: axis_fill(p_x86, g_x860),
		}
		ax_srv = {
			name: "ARM64 Server Runtime",
			launch_vs_c: ratio_vs_c(g_arm_srv0),
			main_vs_c: ratio_vs_c(m_srv),
			preview_vs_c: ratio_vs_c(p_srv),
			solid_pct: axis_fill(m_srv, g_arm_srv0),
			ghost_pct: axis_fill(p_srv, g_arm_srv0),
		}
		ax_mem = {
			name: "Peak Memory / ARC",
			launch_vs_c: ratio_vs_c(g_mem0),
			main_vs_c: ratio_vs_c(m_mem),
			preview_vs_c: ratio_vs_c(p_mem),
			solid_pct: axis_fill(m_mem, g_mem0),
			ghost_pct: axis_fill(p_mem, g_mem0),
		}

		axes = [ax_arm, ax_x86, ax_srv, ax_mem]
		mean_ax_solid = 0.25 * (ax_arm.solid_pct + ax_x86.solid_pct + ax_srv.solid_pct + ax_mem.solid_pct)
		mean_ax_ghost = 0.25 * (ax_arm.ghost_pct + ax_x86.ghost_pct + ax_srv.ghost_pct + ax_mem.ghost_pct)
		cov_main = $sum_cov_main / p_cnt.to_f64()
		cov_prev = $sum_cov_preview / p_cnt.to_f64()

		solid_fill = (0.60 * mean_ax_solid + 0.40 * cov_main).max(0.0).min(1.0)
		ghost_fill = (0.60 * mean_ax_ghost + 0.40 * cov_prev).max(solid_fill).min(1.0)
		cert_pct = ($cert_cells.to_f64() / p_cnt.to_f64()).max(0.0).min(1.0)

		# Compile-speed guardrail: average of frontend + codegen delta relative to launch
		ct_delta = 0.5 * (Math.get_f64(est.z_mean, main_var * d + 0) + Math.get_f64(est.z_mean, main_var * d + 1))

		{
			id: "beat-idiomatic-c",
			title: "Beat Idiomatic C Across the Board",
			main_variant: main_var,
			preview_variant: $best_open_var,
			solid_fill: solid_fill,
			ghost_fill: ghost_fill,
			cert_pct: cert_pct,
			repos_beating_c_main: $cnt_beats_main,
			repos_beating_c_preview: $cnt_beats_preview,
			total_repos: p_cnt,
			axes: axes,
			repos: $repos,
			compile_guardrail_ok: ct_delta <= 0.25,
			compile_delta_pct: ct_delta,
		}
	}

	## Estimate how much a single candidate PR x would fill the milestone bar if landed.
	pr_milestone_delta : World, Estimator, U64, U64 -> F64
	pr_milestone_delta = |w, est, main_var, cand_var| {
		base_m = evaluate(w, est, main_var, main_var, [])
		with_m = evaluate(w, est, main_var, cand_var, [cand_var])
		(with_m.ghost_fill - base_m.solid_fill).max(0.0)
	}
}
