import Math
import Rng

## Ground-truth synthetic Roc compiler benchmarking world.
##
## Ambient space: P = 30 repos, M = 8 machines (3 architectures), K = 4 metrics => D = 960 coordinates.
## Metrics (all measured in a single paired `roc build --timings` + benchmark run):
##   0: frontend_time  (parse + canonicalize + typecheck)
##   1: codegen_time   (monomorphize + LIR + backend + link)
##   2: runtime        (generated executable wall-clock time)
##   3: peak_rss       (peak memory footprint)
##
## Intrinsic space: d = 5 shared bottleneck archetypes:
##   0: Frontend / typecheck compute
##   1: Codegen / optimization compute
##   2: ARM64 (Apple Silicon / Graviton) CPU throughput
##   3: x86-64 CPU throughput
##   4: Memory / ARC allocation pressure
##
## Variants (N = 40):
##   0:      main (anchor, z = 0)
##   1..6:   6 foundational atomic optimization PRs
##   7..21:  15 pairwise PR compositions (with non-linear interaction terms)
##   22..23: 2 three-way PR compositions
##   24..33: 10 historical suboptimal / superseded PRs & compositions (interior dominated!)
##   34..39: 6 candidate PRs representing the 6 validation archetypes
World := {
	num_repos : U64,
	num_machines : U64,
	num_archs : U64,
	num_metrics : U64,
	latent_dim : U64,
	num_base_variants : U64,
	num_variants : U64,
	machine_arch : List(U64),
	machine_noise : List(F64),
	machine_burst_prob : List(F64),
	repo_cost : List(F64),
	w_true : List(F64),
	z_true : List(F64),
	canary_variant : U64,
	canary_repo : U64,
	canary_metric : U64,
	canary_delta : F64,
	variant_parents : List(List(U64)),
	variant_names : List(Str),
}.{
	coord : U64, U64, U64, U64, U64 -> U64
	coord = |p, m, k, num_machines, num_metrics| {
		(p * num_machines + m) * num_metrics + k
	}

	build : U64 -> World
	build = |seed| {
		p_count = 30.U64
		m_count = 8.U64
		a_count = 3.U64
		k_count = 4.U64
		d = 5.U64
		base_n = 34.U64
		total_n = 40.U64

		# 0..2: Apple Silicon, 3..5: x86-64 Linux, 6..7: ARM64 Linux
		machine_arch = [0, 0, 0, 1, 1, 1, 2, 2]
		machine_noise = [0.008, 0.032, 0.052, 0.006, 0.026, 0.045, 0.009, 0.038]
		machine_burst_prob = [0.005, 0.04, 0.07, 0.002, 0.03, 0.06, 0.005, 0.05]

		var $rng = Rng.from_seed(seed)

		var $repo_cost = List.with_capacity(p_count)
		for p in 0.U64..<p_count {
			(u, r1) = Rng.next_f64($rng)
			$rng = r1
			cost = if p >= 22 { 2.5 + 1.5 * u } else { 0.5 + 1.1 * u }
			$repo_cost = $repo_cost.append(cost)
		}

		# Per-repo workload mix: alloc_intensity (runtime & compile memory sensitivity) and codegen_spill
		var $repo_alloc = List.with_capacity(p_count)
		var $repo_mix = List.with_capacity(p_count)
		for p in 0.U64..<p_count {
			(u1, r1) = Rng.next_f64($rng)
			(u2, r2) = Rng.next_f64(r1)
			$rng = r2
			cluster = p % 5
			alloc = if cluster == 0 {
				0.55 + 0.25 * u1
			} else if cluster == 1 {
				0.08 + 0.10 * u1
			} else {
				0.18 + 0.30 * u1
			}
			mix = 0.05 + 0.25 * u2
			$repo_alloc = $repo_alloc.append(alloc)
			$repo_mix = $repo_mix.append(mix)
		}

		# Build ground-truth conic loadings W* (D * d, each row on simplex Delta^{d-1})
		total_coords = p_count * m_count * k_count
		var $w_true = List.with_capacity(total_coords * d)
		for p in 0.U64..<p_count {
			alloc = Math.get_f64($repo_alloc, p)
			mix = Math.get_f64($repo_mix, p)
			for m in 0.U64..<m_count {
				arch = match machine_arch.get(m) {
					Ok(a) => a
					Err(_) => 0
				}
				(jitter_m, r1) = Rng.next_f64($rng)
				$rng = r1
				m_shift = (jitter_m - 0.5) * 0.06

				for k in 0.U64..<k_count {
					raw = if k == 0 {
						# frontend_time: predominantly factor 0 + repo-dependent memory pressure (4)
						mem_f = (0.05 + 0.35 * alloc + m_shift).max(0.03).min(0.45)
						[1.0 - mem_f - 0.05, 0.05, 0.0, 0.0, mem_f]
					} else if k == 1 {
						# codegen_time: predominantly factor 1 + slight frontend/memory coupling
						mem_c = (0.05 + 0.25 * mix + m_shift).max(0.03).min(0.35)
						[0.06, 1.0 - mem_c - 0.06, 0.0, 0.0, mem_c]
					} else if k == 2 {
						# runtime: arch CPU throughput (2 for ARM, 3 for x86) + repo-specific ARC/memory (4)
						mem_w = (alloc + m_shift).max(0.05).min(0.80)
						cpu_w = 1.0 - mem_w
						if arch == 1 {
							[0.0, 0.0, cpu_w * 0.08, cpu_w * 0.92, mem_w]
						} else {
							[0.0, 0.0, cpu_w * 0.92, cpu_w * 0.08, mem_w]
						}
					} else {
						# peak_rss: memory/ARC (4) + repo-dependent frontend/codegen arena footprint
						fe_m = (0.05 + 0.15 * mix).min(0.25)
						cg_m = (0.08 + 0.10 * (1.0 - alloc)).min(0.22)
						[fe_m, cg_m, 0.0, 0.0, (1.0 - fe_m - cg_m).max(0.50)]
					}
					proj = Math.project_simplex(raw)
					for j in 0.U64..<d {
						$w_true = $w_true.append(Math.get_f64(proj, j))
					}
				}
			}
		}

		# Ground-truth Z* for atomic PRs 0..6
		# [frontend_ct, codegen_ct, arm_rt, x86_rt, mem_arc] (lower is better)
		atomic_z : List(List(F64))
		atomic_z = [
			[0.0, 0.0, 0.0, 0.0, 0.0], # 0: main
			[0.02, 0.09, -0.11, -0.10, 0.01], # 1: aggressive_inline (slower codegen, faster rt)
			[-0.12, 0.01, 0.02, 0.02, 0.04], # 2: fast_typecheck (faster frontend, slight rt/mem cost)
			[0.01, 0.03, -0.13, 0.04, 0.00], # 3: arm64_regalloc (great ARM, hurts x86)
			[0.01, 0.04, 0.03, -0.14, 0.00], # 4: x86_vectorize (great x86, hurts ARM)
			[0.03, 0.02, -0.04, -0.03, -0.14], # 5: arc_reuse_pass (great memory, slight compile cost)
			[0.00, -0.11, 0.07, 0.06, -0.02], # 6: fast_dev_codegen (fast codegen, slower runtime)
		]

		atomic_names = [
			"main",
			"PR-A:aggressive_inline",
			"PR-B:fast_typecheck",
			"PR-C:arm64_regalloc",
			"PR-D:x86_vectorize",
			"PR-E:arc_reuse_pass",
			"PR-F:fast_dev_codegen",
		]

		var $z_rows = atomic_z
		var $parents = [[], [], [], [], [], [], []]
		var $names = atomic_names

		# 15 pairwise PR compositions (indices 7..21) with realistic non-linear interaction terms
		for i in 1.U64..=6 {
			for j in (i + 1)..=6 {
				zi = match atomic_z.get(i) {
					Ok(v) => v
					Err(_) => Math.zeros(d)
				}
				zj = match atomic_z.get(j) {
					Ok(v) => v
					Err(_) => Math.zeros(d)
				}
				var $comb = List.with_capacity(d)
				for f in 0.U64..<d {
					(g, r1) = Rng.next_normal($rng)
					$rng = r1
					vi = Math.get_f64(zi, f)
					vj = Math.get_f64(zj, f)
					diminish = if vi < 0.0 and vj < 0.0 { 0.15 * (vi.abs().min(vj.abs())) } else { 0.0 }
					$comb = $comb.append(vi + vj + diminish + 0.010 * g)
				}
				$z_rows = $z_rows.append($comb)
				$parents = $parents.append([i, j])
				$names = $names.append("comp(${i.to_str()}+${j.to_str()})")
			}
		}

		# 2 three-way compositions (indices 22..23)
		triples : List({ idxs : List(U64), name : Str })
		triples = [
			{ idxs: [1, 3, 5], name: "comp(1+3+5)" },
			{ idxs: [1, 4, 5], name: "comp(1+4+5)" },
		]
		for tri in triples {
			var $comb = Math.zeros(d)
			for idx in tri.idxs {
				zidx = match atomic_z.get(idx) {
					Ok(v) => v
					Err(_) => Math.zeros(d)
				}
				for f in 0.U64..<d {
					$comb = Math.add_at($comb, f, Math.get_f64(zidx, f) * 0.88)
				}
			}
			$z_rows = $z_rows.append($comb)
			$parents = $parents.append(tri.idxs)
			$names = $names.append(tri.name)
		}

		# 10 historical dominated / interior variants (indices 24..33)
		# Realistic compiler history: earlier attempts or superseded tuning points that sit strictly inside M*.
		for k in 0.U64..<10 {
			src_idx = 7 + (k * 2) % 15
			src = match $z_rows.get(src_idx) {
				Ok(v) => v
				Err(_) => Math.zeros(d)
			}
			var $dom_row = List.with_capacity(d)
			for f in 0.U64..<d {
				(u, r1) = Rng.next_f64($rng)
				$rng = r1
				# Strictly worse than src by +0.04 to +0.10 on every axis
				$dom_row = $dom_row.append(Math.get_f64(src, f) + 0.045 + 0.055 * u)
			}
			$z_rows = $z_rows.append($dom_row)
			$parents = $parents.append([])
			$names = $names.append("hist_old_${k.to_str()}")
		}

		# 6 Candidate PR Archetypes (indices 34..39) evaluated against base manifold (0..33):
		# 34: Global Breakthrough
		cand_global = [-0.15, -0.13, -0.16, -0.15, -0.14]
		# 35: Niche Breakthrough (ARM64 + Memory)
		cand_niche = [0.02, 0.03, -0.24, 0.04, -0.23]
		# 36: Pure Tradeoff / Manifold Slide (sits right on existing frontier at comp(1+5), index 10)
		z_comp_1_5 = match $z_rows.get(10) {
			Ok(v) => v
			Err(_) => [0.05, 0.11, -0.14, -0.12, -0.13]
		}
		cand_slide = [
			Math.get_f64(z_comp_1_5, 0) + 0.001,
			Math.get_f64(z_comp_1_5, 1) + 0.001,
			Math.get_f64(z_comp_1_5, 2) + 0.001,
			Math.get_f64(z_comp_1_5, 3) + 0.001,
			Math.get_f64(z_comp_1_5, 4) + 0.001,
		]
		# 37: Dominated Interior (strictly worse than comp(1+5) on every axis)
		cand_dominated = [
			Math.get_f64(z_comp_1_5, 0) + 0.075,
			Math.get_f64(z_comp_1_5, 1) + 0.080,
			Math.get_f64(z_comp_1_5, 2) + 0.065,
			Math.get_f64(z_comp_1_5, 3) + 0.070,
			Math.get_f64(z_comp_1_5, 4) + 0.075,
		]
		# 38: Canary Outlier Regression (modest global improvement, +0.38 sparse residual on repo 17 runtime)
		cand_canary = [-0.04, -0.03, -0.05, -0.04, -0.03]
		# 39: No-Op (zero true effect)
		cand_noop = [0.0, 0.0, 0.0, 0.0, 0.0]

		cand_rows = [cand_global, cand_niche, cand_slide, cand_dominated, cand_canary, cand_noop]
		cand_names = [
			"CAND-1:GlobalBreakthrough     ",
			"CAND-2:NicheArmMemBreakthrough",
			"CAND-3:ManifoldSlide(Tradeoff)",
			"CAND-4:DominatedInterior      ",
			"CAND-5:CanaryRegression       ",
			"CAND-6:NoOp                   ",
		]

		for row in cand_rows {
			$z_rows = $z_rows.append(row)
			$parents = $parents.append([])
		}
		for nm in cand_names {
			$names = $names.append(nm)
		}

		var $z_true = List.with_capacity(total_n * d)
		for row in $z_rows {
			for f in 0.U64..<d {
				$z_true = $z_true.append(Math.get_f64(row, f))
			}
		}

		{
			num_repos: p_count,
			num_machines: m_count,
			num_archs: a_count,
			num_metrics: k_count,
			latent_dim: d,
			num_base_variants: base_n,
			num_variants: total_n,
			machine_arch: machine_arch,
			machine_noise: machine_noise,
			machine_burst_prob: machine_burst_prob,
			repo_cost: $repo_cost,
			w_true: $w_true,
			z_true: $z_true,
			canary_variant: 38,
			canary_repo: 17,
			canary_metric: 2,
			canary_delta: 0.38,
			variant_parents: $parents,
			variant_names: $names,
		}
	}

	true_perf : World, U64, U64, U64, U64 -> F64
	true_perf = |w, x, p, m, k| {
		c = coord(p, m, k, w.num_machines, w.num_metrics)
		sys = Math.dot(w.w_true, c * w.latent_dim, w.z_true, x * w.latent_dim, w.latent_dim)
		res = if x == w.canary_variant and p == w.canary_repo and k == w.canary_metric {
			w.canary_delta
		} else {
			0.0
		}
		sys + res
	}

	observe_pair : World, Rng, U64, U64, U64, U64 -> (List(F64), Rng)
	observe_pair = |w, rng, x, x_ref, p, m| {
		base_sigma = Math.get_f64(w.machine_noise, m)
		burst_p = Math.get_f64(w.machine_burst_prob, m)
		var $r = rng
		var $ys = List.with_capacity(w.num_metrics)
		for k in 0.U64..<w.num_metrics {
			# peak_rss (k=3) is much cleaner than wall-clock timings
			metric_scale = if k == 3 { 0.35 } else { 1.0 }
			sigma = base_sigma * metric_scale
			(t_draw, r1) = Rng.next_student_t4($r)
			(u_burst, r2) = Rng.next_f64(r1)
			$r = r2
			burst_mult = if u_burst < burst_p { 4.0 } else { 1.0 }
			truth = true_perf(w, x, p, m, k) - true_perf(w, x_ref, p, m, k)
			$ys = $ys.append(truth + t_draw * sigma * burst_mult)
		}
		($ys, $r)
	}
}
