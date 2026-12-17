import Math
import Rng
import Estimator

## Multidimensional Pareto Manifold Geometry, Posterior Draws, PR Classification,
## Minimax-Regret Profile Synthesis, and "Ask the Manifold" Queries.
Manifold :: [].{
	PrClass : [
		FrontierExpansion,
		ManifoldSlide,
		Dominated,
		NoOp,
	]

	## How much of the posterior must agree on a candidate's class before the class is
	## reported as the verdict; below it the verdict is COLLECTING. A verdict gates a
	## compiler change, so it is not given on evidence that noise alone produces
	## one time in three.
	confident_p : F64
	confident_p = 0.90

	## How far a candidate's posterior mean is from main, measured in its own posterior
	## covariance: z' Sigma^-1 z. When the candidate is main, this is chi-square distributed.
	##
	## The class probabilities cannot answer whether a candidate differs from main at all.
	## A class is a vote over posterior draws, and a draw counts as an expansion when the
	## candidate is ahead in any one direction. A wide posterior centred on main is ahead
	## in some direction in nearly every draw, so noise alone votes EXPANSION.
	distance_from_main : Estimator, U64 -> F64
	distance_from_main = |est, cand| {
		d = est.latent_dim
		var $chol = List.with_capacity(d * d)
		for idx in 0.U64..<(d * d) {
			$chol = $chol.append(Math.get_f64(est.z_chol, cand * d * d + idx))
		}
		var $z = List.with_capacity(d)
		for j in 0.U64..<d {
			$z = $z.append(Math.get_f64(est.z_mean, cand * d + j))
		}
		Math.dot(Math.cholesky_solve($chol, $z, d), 0, $z, 0, d)
	}

	## The distance above which a candidate differs from main: the 95% quantile of
	## chi-square with as many degrees of freedom as the candidate has free factors.
	differs_above : U64 -> F64
	differs_above = |free_factors| {
		if free_factors <= 1 {
			3.841
		} else if free_factors == 2 {
			5.991
		} else if free_factors == 3 {
			7.815
		} else if free_factors == 4 {
			9.488
		} else {
			11.070
		}
	}

	## A (repo, metric) cell where a candidate's measurements stand apart from what its
	## factors predict for that repo. `delta` is the cell's fitted change against main.
	ResidualCell : {
		repo : U64,
		metric : U64,
		delta : F64,
		zscore : F64,
	}

	## One (repo, metric) cell of a candidate: how far its measurements stand from what the
	## factors predict (`beyond`, with its z-score), and its fitted change against main on
	## the machines that measured it (`total`).
	##
	## A cell is reported when both pass the threshold in the same direction: the repo
	## changed against main, and the factors do not account for it. A repo that gained less
	## than the rest of the corpus stands apart on the slow side, but it did not regress, so
	## it is no canary; the mirror holds for a win.
	cell : Estimator, U64, U64, U64 -> { beyond : F64, zscore : F64, total : F64 }
	cell = |est, cand, p, k| {
		ridx = (cand * est.num_repos + p) * est.num_metrics + k
		rm = Math.get_f64(est.res_mean, ridx)
		rv = Math.get_f64(est.res_var, ridx)
		{ beyond: rm, zscore: rm / (rv.sqrt().max(1.0e-4)), total: rm + Math.get_f64(est.res_pred, ridx) }
	}

	is_canary : { beyond : F64, zscore : F64, total : F64 } -> Bool
	is_canary = |c| c.beyond > residual_tau and c.zscore > residual_z and c.total > residual_tau

	is_targeted_win : { beyond : F64, zscore : F64, total : F64 } -> Bool
	is_targeted_win = |c| c.beyond < -residual_tau and c.zscore < -residual_z and c.total < -residual_tau

	## The size a cell's change against main and its residual must both reach, and the z-score
	## the residual must reach it with, before the cell is reported: as a canary alert when it
	## is a regression, as a targeted win when it is an improvement.
	residual_tau : F64
	residual_tau = 0.12

	residual_z : F64
	residual_z = 3.5

	## The cells of a candidate that are reported on their own: the repos it made worse and
	## the repos it made better, where the factors do not account for the change.
	##
	## The factors describe what a change does across the corpus, and the fit sets a repo
	## that departs from them aside as a residual so that it cannot move them. A change
	## aimed at one benchmark therefore leaves the factors, and so the class, where they
	## were: without the list of wins it reads as NO-OP.
	standouts : Estimator, U64 -> { canaries : List(ResidualCell), wins : List(ResidualCell) }
	standouts = |est, cand| {
		var $canaries = []
		var $wins = []
		for p in 0.U64..<est.num_repos {
			for k in 0.U64..<est.num_metrics {
				c = cell(est, cand, p, k)
				if is_canary(c) {
					$canaries = $canaries.append({ repo: p, metric: k, delta: c.total, zscore: c.zscore })
				} else if is_targeted_win(c) {
					$wins = $wins.append({ repo: p, metric: k, delta: c.total, zscore: c.zscore })
				}
			}
		}
		{ canaries: $canaries, wins: $wins }
	}

	PrReport : {
		variant : U64,
		classification : PrClass,
		p_expands : F64,
		p_slides : F64,
		p_dominated : F64,
		p_noop : F64,
		mean_delta_hv : F64,
		mean_signed_dist : F64,
		std_signed_dist : F64,
		witness_variant : U64,
		top_direction : List(F64),
		canary_alert : Bool,
		canary_repo : U64,
		canary_metric : U64,
		canary_delta : F64,
		canary_zscore : F64,
	}

	QueryResult : {
		optimal_variant : U64,
		optimal_score : F64,
		main_regret : F64,
		ct_to_rt_exchange : F64,
		nearest_tradeoff_variant : U64,
	}

	## Van der Corput radical inverse in given prime base for low-discrepancy Halton sequences.
	halton : U64, U64 -> F64
	halton = |index, base| {
		var $f = 1.0
		var $r = 0.0
		var $i = index
		while $i > 0 {
			$f = $f / base.to_f64()
			$r = $r + $f * ($i % base).to_f64()
			$i = $i // base
		}
		$r
	}

	## Build L well-spread positive preference vectors on simplex Delta^{d-1}.
	## Includes 5 corner-focused directions + 10 pairwise directions + 65 Halton interior directions.
	build_pref_grid : U64 -> List(F64)
	build_pref_grid = |d| {
		var $grid = List.with_capacity(80 * d)

		# 5 corner-focused directions (0.76 on axis i, 0.06 on others)
		for i in 0.U64..<d {
			for j in 0.U64..<d {
				$grid = $grid.append(if i == j { 0.76 } else { 0.06 })
			}
		}

		# 10 pairwise directions (0.44 on axes i, j; 0.04 on others)
		for i in 0.U64..<d {
			for j in (i + 1)..<d {
				for f in 0.U64..<d {
					w = if f == i or f == j { 0.44 } else { 0.04 }
					$grid = $grid.append(w)
				}
			}
		}

		# 65 Halton-Dirichlet interior directions (via -ln(u) exponential mapping)
		primes = [2.U64, 3.U64, 5.U64, 7.U64, 11.U64]
		for s in 1.U64..=65 {
			var $raw = List.with_capacity(d)
			var $sum = 0.0
			for j in 0.U64..<d {
				base = match primes.get(j) {
					Ok(b) => b
					Err(_) => 13
				}
				u = halton(s + 7, base).max(0.02).min(0.98)
				e = (-Math.ln(u)).max(0.05)
				$raw = $raw.append(e)
				$sum = $sum + e
			}
			for j in 0.U64..<d {
				$grid = $grid.append(Math.get_f64($raw, j) / $sum)
			}
		}

		$grid
	}

	## Bounded preference cone for `--opt=speed` runtime optimization PRs:
	## Compile-time weight (fe + cg) lives in [0.10, 0.25] (3:1 to 9:1 runtime-to-compile
	## marginal exchange rate), while runtime/memory weights (arm64, x86_64, mem_arc)
	## span [0.75, 0.90] across hardware/allocator tradeoffs.
	## Eliminates absurd (96% compile, 1% runtime) corners AND blocks death-by-a-thousand-cuts.
	build_speed_cone : U64 -> List(F64)
	build_speed_cone = |d| {
		var $grid = List.with_capacity(60 * d)
		# 8 anchor directions spanning (arm64, x86, mem) x (10%..25% compile weight)
		anchors = [
			[0.05, 0.05, 0.66, 0.14, 0.10],
			[0.05, 0.05, 0.14, 0.66, 0.10],
			[0.05, 0.05, 0.22, 0.22, 0.46],
			[0.08, 0.17, 0.33, 0.33, 0.09],
			[0.12, 0.13, 0.30, 0.30, 0.15],
			[0.05, 0.20, 0.51, 0.14, 0.10],
			[0.05, 0.20, 0.14, 0.51, 0.10],
			[0.05, 0.20, 0.18, 0.18, 0.39],
		]
		for a in anchors {
			for j in 0.U64..<d {
				$grid = $grid.append(Math.get_f64(a, j))
			}
		}

		# 52 Halton interior directions strictly inside the --opt=speed cone:
		# - compile weight (fe + cg) in [0.10, 0.25] (3:1 to 9:1 runtime:compile exchange)
		# - memory/ARC weight in [0.10, 0.45] of the non-compile budget (never starving CPU runtime)
		# - ARM64 vs x86-64 share in [0.15, 0.85] of the CPU runtime budget
		for s in 1.U64..=52 {
			u_ct = halton(s + 3, 2)
			ct_total = 0.10 + 0.15 * u_ct
			u_fe = halton(s + 3, 3)
			w_fe = ct_total * (0.20 + 0.60 * u_fe)
			w_cg = ct_total - w_fe

			rt_budget = 1.0 - ct_total
			u_mem = halton(s + 11, 5)
			w_mem = rt_budget * (0.10 + 0.35 * u_mem)
			cpu_budget = rt_budget - w_mem
			u_arm = halton(s + 11, 7)
			w_arm = cpu_budget * (0.15 + 0.70 * u_arm)
			w_x86 = cpu_budget - w_arm

			row = [w_fe, w_cg, w_arm, w_x86, w_mem]
			for j in 0.U64..<d {
				$grid = $grid.append(Math.get_f64(row, j))
			}
		}
		$grid
	}

	## Preference cone for Stage 0 `COMPILE_ONLY` PRs (identical emitted .text BLAKE3):
	## Concentrates 96% weight on (frontend_ct, codegen_ct) since runtime & RSS are provably 0.
	build_compile_cone : U64 -> List(F64)
	build_compile_cone = |d| {
		var $grid = List.with_capacity(20 * d)
		for s in 0.U64..<20 {
			frac = 0.05 + 0.90 * (s.to_f64() / 19.0)
			row = [0.96 * frac, 0.96 * (1.0 - frac), 0.015, 0.015, 0.01]
			for j in 0.U64..<d {
				$grid = $grid.append(Math.get_f64(row, j))
			}
		}
		$grid
	}

	## Compute dynamic (utopia, ref_pt) bounding box from all active variants with margin,
	## preventing hypervolume clipping and Chebyshev inversion on large (>30%) wins or regressions.
	compute_bounds : List(F64), List(U64), U64 -> { utopia : F64, ref_pt : F64 }
	compute_bounds = |z_mean, variants, d| {
		var $mn = -0.20
		var $mx = 0.10
		for v in variants {
			for j in 0.U64..<d {
				val = Math.get_f64(z_mean, v * d + j)
				if Math.is_finite(val) {
					if val < $mn {
						$mn = val
					}
					if val > $mx {
						$mx = val
					}
				}
			}
		}
		{ utopia: ($mn - 0.15).min(-0.35), ref_pt: ($mx + 0.15).max(0.25) }
	}

	## Build H deterministic Halton QMC points in [utopia, ref]^d for fast, zero-jitter 5D hypervolume.
	build_hv_points : U64, U64, F64, F64 -> List(F64)
	build_hv_points = |h_count, d, utopia, ref_pt| {
		primes = [2.U64, 3.U64, 5.U64, 7.U64, 11.U64]
		span = ref_pt - utopia
		var $pts = List.with_capacity(h_count * d)
		for i in 1.U64..=h_count {
			for j in 0.U64..<d {
				base = match primes.get(j) {
					Ok(b) => b
					Err(_) => 13
				}
				$pts = $pts.append(utopia + span * halton(i + 11, base))
			}
		}
		$pts
	}

	## Augmented Chebyshev scalarization s_lambda(z) relative to utopia point.
	chebyshev : List(F64), U64, List(F64), U64, U64, F64 -> F64
	chebyshev = |z_flat, z_off, lam_flat, lam_off, d, utopia| {
		var $mx = -1.0e30
		var $sum = 0.0
		for j in 0.U64..<d {
			val = Math.get_f64(lam_flat, lam_off + j) * (Math.get_f64(z_flat, z_off + j) - utopia)
			if val > $mx {
				$mx = val
			}
			$sum = $sum + val
		}
		$mx + 0.05 * $sum
	}

	## Check if a dominates b (componentwise <= with at least one strict <).
	dominates : List(F64), U64, List(F64), U64, U64 -> Bool
	dominates = |z_a, off_a, z_b, off_b, d| {
		var $strict = False
		for j in 0.U64..<d {
			va = Math.get_f64(z_a, off_a + j)
			vb = Math.get_f64(z_b, off_b + j)
			if va > vb + 1.0e-12 {
				return False
			}
			if va < vb - 1.0e-12 {
				$strict = True
			}
		}
		$strict
	}

	## Return the exact non-dominated Pareto indices among candidates.
	pareto_indices : List(F64), List(U64), U64 -> List(U64)
	pareto_indices = |z_flat, candidates, d| {
		var $front = List.with_capacity(candidates.len())
		for a in candidates {
			var $is_dom = False
			for b in candidates {
				if b != a and dominates(z_flat, b * d, z_flat, a * d, d) {
					$is_dom = True
					break
				}
			}
			if !$is_dom {
				$front = $front.append(a)
			}
		}
		$front
	}

	## Normalized 5D dominated hypervolume (fraction of [utopia, ref]^d dominated by front).
	hypervolume : List(F64), List(U64), U64, List(F64), U64 -> F64
	hypervolume = |z_flat, candidates, d, hv_pts, h_count| {
		front = pareto_indices(z_flat, candidates, d)
		var $covered = 0.U64
		for h in 0.U64..<h_count {
			h_off = h * d
			var $hit = False
			for x in front {
				x_off = x * d
				var $all_le = True
				for j in 0.U64..<d {
					if Math.get_f64(z_flat, x_off + j) > Math.get_f64(hv_pts, h_off + j) {
						$all_le = False
						break
					}
				}
				if $all_le {
					$hit = True
					break
				}
			}
			if $hit {
				$covered = $covered + 1
			}
		}
		$covered.to_f64() / h_count.to_f64()
	}

	## Inverted Generational Distance (IGD) in ground-truth Z* space:
	## average Euclidean distance from each true Pareto point to the nearest point in est_front.
	igd : List(F64), List(U64), List(U64), U64 -> F64
	igd = |z_true, true_front, est_front, d| {
		if true_front.len() == 0 or est_front.len() == 0 {
			1.0
		} else {
			var $sum_dist = 0.0
			for t in true_front {
				var $best = 1.0e30
				for e in est_front {
					var $sq = 0.0
					for j in 0.U64..<d {
						diff = Math.get_f64(z_true, t * d + j) - Math.get_f64(z_true, e * d + j)
						$sq = $sq + diff * diff
					}
					dist = $sq.sqrt()
					if dist < $best {
						$best = dist
					}
				}
				$sum_dist = $sum_dist + $best
			}
			$sum_dist / true_front.len().to_f64()
		}
	}

	## Draw S posterior samples Z^{(s)} (flat S * N * d) from the estimator's Gaussian posterior.
	sample_z_draws : Estimator, Rng, U64 -> (List(F64), Rng)
	sample_z_draws = |est, rng, num_draws| {
		n = est.num_variants
		d = est.latent_dim
		var $r = rng
		var $draws = List.with_capacity(num_draws * n * d)

		for _ in 0.U64..<num_draws {
			# Anchor variant 0 (main) is fixed at 0
			for _ in 0.U64..<d {
				$draws = $draws.append(0.0)
			}
			for x in 1.U64..<n {
				var $eta = List.with_capacity(d)
				for _ in 0.U64..<d {
					(g, r1) = Rng.next_normal($r)
					$r = r1
					$eta = $eta.append(g)
				}
				c_off = x * d * d
				m_off = x * d
				for i in 0.U64..<d {
					var $delta = 0.0
					for j in 0.U64..=i {
						$delta = $delta + Math.get_f64(est.z_chol, c_off + i * d + j) * Math.get_f64($eta, j)
					}
					$draws = $draws.append(Math.get_f64(est.z_mean, m_off + i) + $delta)
				}
			}
		}
		($draws, $r)
	}

	## Compute per-variant frontier relevance weights q(x) in [0.05, 1.0] across posterior draws.
	## High for variants near/on the Pareto frontier or with uncertain boundary status; low for
	## variants confidently dominated in the interior.
	frontier_relevance : List(F64), U64, U64, List(U64), U64, List(F64), U64, F64 -> List(F64)
	frontier_relevance = |z_draws, num_draws, num_variants, active_set, d, pref_grid, num_prefs, utopia| {
		var $on_front_hits = Math.zeros(num_variants)
		var $near_hits = Math.zeros(num_variants)

		for s in 0.U64..<num_draws {
			s_off = s * num_variants * d
			# Track best Chebyshev score per preference direction
			var $best_s = List.with_capacity(num_prefs)
			var $best_x = List.with_capacity(num_prefs)
			for l in 0.U64..<num_prefs {
				var $mn = 1.0e30
				var $bx = 0.U64
				for x in active_set {
					sc = chebyshev(z_draws, s_off + x * d, pref_grid, l * d, d, utopia)
					if sc < $mn {
						$mn = sc
						$bx = x
					}
				}
				$best_s = $best_s.append($mn)
				$best_x = $best_x.append($bx)
			}

			for x in active_set {
				var $min_gap = 1.0e30
				var $won = False
				for l in 0.U64..<num_prefs {
					bx = match $best_x.get(l) {
						Ok(v) => v
						Err(_) => 0
					}
					if bx == x {
						$won = True
						$min_gap = 0.0
						break
					}
					sc = chebyshev(z_draws, s_off + x * d, pref_grid, l * d, d, utopia)
					gap = sc - Math.get_f64($best_s, l)
					if gap < $min_gap {
						$min_gap = gap
					}
				}
				if $won {
					$on_front_hits = Math.add_at($on_front_hits, x, 1.0)
				} else if $min_gap < 0.015 {
					$near_hits = Math.add_at($near_hits, x, 1.0)
				}
			}
		}

		var $rel = Math.zeros(num_variants)
		nd = num_draws.to_f64()
		for x in active_set {
			p_front = Math.get_f64($on_front_hits, x) / nd
			p_near = Math.get_f64($near_hits, x) / nd
			# Highest priority on uncertain boundary variants (p_front in (0.1, 0.9)) and frontier anchors
			uncert = 4.0 * p_front * (1.0 - p_front)
			q = (0.05 + 0.55 * p_front + 0.45 * p_near + 0.85 * uncert).min(1.5)
			$rel = Math.set_f64($rel, x, q)
		}
		$rel
	}

	## Geometrically classify a candidate PR against the base manifold M̂_-.
	classify_pr : Estimator, U64, List(U64), List(F64), U64, List(F64), U64, List(F64), U64, F64 -> PrReport
	classify_pr = |est, cand, base_set, z_draws, num_draws, pref_grid, num_prefs, hv_pts, h_count, utopia| {
		n = est.num_variants
		d = est.latent_dim
		p_cnt = est.num_repos
		k_cnt = est.num_metrics

		var $with_cand = base_set
		$with_cand = $with_cand.append(cand)

		var $expands_cnt = 0.U64
		var $slides_cnt = 0.U64
		var $dom_cnt = 0.U64
		var $noop_cnt = 0.U64
		var $sum_dhv = 0.0
		var $sum_dist = 0.0
		var $sum_dist2 = 0.0
		var $witness_votes = Math.zeros(n)
		var $dir_accum = Math.zeros(d)

		for s in 0.U64..<num_draws {
			s_off = s * n * d
			# Slice draw s into a compact N * d view
			var $zs = List.with_capacity(n * d)
			for idx in 0.U64..<(n * d) {
				$zs = $zs.append(Math.get_f64(z_draws, s_off + idx))
			}

			hv_before = hypervolume($zs, base_set, d, hv_pts, h_count)
			hv_after = hypervolume($zs, $with_cand, d, hv_pts, h_count)
			dhv = hv_after - hv_before
			$sum_dhv = $sum_dhv + dhv

			# Signed Chebyshev distance: min_lambda (s_lambda(cand) - min_{b in base} s_lambda(b))
			var $min_signed = 1.0e30
			var $best_l = 0.U64
			var $best_witness = 0.U64
			for l in 0.U64..<num_prefs {
				var $base_best = 1.0e30
				var $base_w = 0.U64
				for b in base_set {
					sc = chebyshev($zs, b * d, pref_grid, l * d, d, utopia)
					if sc < $base_best {
						$base_best = sc
						$base_w = b
					}
				}
				cand_sc = chebyshev($zs, cand * d, pref_grid, l * d, d, utopia)
				signed = cand_sc - $base_best
				if signed < $min_signed {
					$min_signed = signed
					$best_l = l
					$best_witness = $base_w
				}
			}

			$sum_dist = $sum_dist + $min_signed
			$sum_dist2 = $sum_dist2 + $min_signed * $min_signed
			$witness_votes = Math.add_at($witness_votes, $best_witness, 1.0)
			for j in 0.U64..<d {
				$dir_accum = Math.add_at($dir_accum, j, Math.get_f64(pref_grid, $best_l * d + j))
			}

			# Practical-equivalence (ROPE) max-norm of z(cand) relative to main
			var $linf = 0.0
			for j in 0.U64..<d {
				av = Math.get_f64($zs, cand * d + j).abs()
				if av > $linf {
					$linf = av
				}
			}

			# Direct Pareto dominance check (with ROPE margin): if any base variant `b` is
			# no worse than `cand` on EVERY axis (z_b[j] <= z_c[j] + 0.005) and strictly better
			# on at least one axis (z_b[j] < z_c[j] - 0.015), then `cand` is strictly Pareto-dominated
			# regardless of preference weights — preventing pure regressions from sliding through as SLIDE!
			# Plus cone dominance check: if `b` beats `cand` strictly on EVERY preference vector
			# lambda in the active cone (min_lambda lambda.(z(c) - z(b)) > 0.012), blocks bad exchange rates.
			var $strictly_dom = False
			for b in base_set {
				var $all_le = True
				var $one_strict = False
				for j in 0.U64..<d {
					zb = Math.get_f64($zs, b * d + j)
					zc = Math.get_f64($zs, cand * d + j)
					if zb > zc + 0.005 {
						$all_le = False
					}
					if zb < zc - 0.015 {
						$one_strict = True
					}
				}
				if $all_le and $one_strict {
					$strictly_dom = True
					break
				}

				var $min_cone_gap = 1.0e30
				for l in 0.U64..<num_prefs {
					var $gap = 0.0
					for j in 0.U64..<d {
						lam_j = Math.get_f64(pref_grid, l * d + j)
						diff = Math.get_f64($zs, cand * d + j) - Math.get_f64($zs, b * d + j)
						$gap = $gap + lam_j * diff
					}
					if $gap < $min_cone_gap {
						$min_cone_gap = $gap
					}
				}
				if $min_cone_gap > 0.012 {
					$strictly_dom = True
					break
				}
			}

			# ROPE-aware geometric classification:
			# 1. If every factor is within +/-2.5% of main, it is practically a No-Op.
			# 2. Direct Pareto domination by any base variant -> Dominated.
			# 3. Genuine frontier expansion requires exceeding the 5D Chebyshev noise floor
			#    (signed dist < -0.012 or hypervolume gain > 0.002).
			# 4. Strictly dominated interior requires signed dist > +0.010.
			# 5. Otherwise it sits on the existing frontier (tradeoff slide matched by witness).
			if $linf < 0.025 {
				$noop_cnt = $noop_cnt + 1
			} else if $strictly_dom {
				$dom_cnt = $dom_cnt + 1
			} else if $min_signed < -0.012 or (dhv > 0.002 and $min_signed < -0.005) {
				$expands_cnt = $expands_cnt + 1
			} else if $min_signed > 0.010 {
				$dom_cnt = $dom_cnt + 1
			} else {
				$slides_cnt = $slides_cnt + 1
			}
		}

		nd = num_draws.to_f64()
		p_exp = $expands_cnt.to_f64() / nd
		p_sld = $slides_cnt.to_f64() / nd
		p_dom = $dom_cnt.to_f64() / nd
		p_nop = $noop_cnt.to_f64() / nd
		mean_d = $sum_dist / nd
		var_d = ($sum_dist2 / nd - mean_d * mean_d).max(0.0)

		var $top_witness = 0.U64
		var $top_votes = -1.0
		for x in base_set {
			v = Math.get_f64($witness_votes, x)
			if v > $top_votes {
				$top_votes = v
				$top_witness = x
			}
		}

		var $top_dir = List.with_capacity(d)
		for j in 0.U64..<d {
			$top_dir = $top_dir.append(Math.get_f64($dir_accum, j) / nd)
		}

		# Dominant class
		cls = if p_exp >= p_sld and p_exp >= p_dom and p_exp >= p_nop {
			FrontierExpansion
		} else if p_nop >= p_sld and p_nop >= p_dom {
			NoOp
		} else if p_dom >= p_sld {
			Dominated
		} else {
			ManifoldSlide
		}

		# Canary scan across all (repo, metric) for this candidate PR: the worst regression among
		# the cells that qualify.
		var $max_z = 0.0
		var $max_delta = 0.0
		var $max_p = 0.U64
		var $max_k = 0.U64
		for p in 0.U64..<p_cnt {
			for k in 0.U64..<k_cnt {
				c = cell(est, cand, p, k)
				if is_canary(c) and c.total > $max_delta {
					$max_delta = c.total
					$max_z = c.zscore
					$max_p = p
					$max_k = k
				}
			}
		}

		{
			variant: cand,
			classification: cls,
			p_expands: p_exp,
			p_slides: p_sld,
			p_dominated: p_dom,
			p_noop: p_nop,
			mean_delta_hv: $sum_dhv / nd,
			mean_signed_dist: mean_d,
			std_signed_dist: var_d.sqrt(),
			witness_variant: $top_witness,
			top_direction: $top_dir,
			canary_alert: $max_delta > 0.0,
			canary_repo: $max_p,
			canary_metric: $max_k,
			canary_delta: $max_delta,
			canary_zscore: $max_z,
		}
	}

	## Expected Chebyshev regret of a chosen subset of profiles on the preference grid.
	cover_regret : List(F64), List(U64), List(U64), U64, List(F64), U64, F64 -> F64
	cover_regret = |z_flat, chosen, full_front, d, pref_grid, num_prefs, utopia| {
		var $sum_reg = 0.0
		for l in 0.U64..<num_prefs {
			var $best_all = 1.0e30
			for x in full_front {
				sc = chebyshev(z_flat, x * d, pref_grid, l * d, d, utopia)
				if sc < $best_all {
					$best_all = sc
				}
			}
			var $best_sub = 1.0e30
			for x in chosen {
				sc = chebyshev(z_flat, x * d, pref_grid, l * d, d, utopia)
				if sc < $best_sub {
					$best_sub = sc
				}
			}
			$sum_reg = $sum_reg + ($best_sub - $best_all)
		}
		$sum_reg / num_prefs.to_f64()
	}

	## Synthesize B default operating points on the estimated manifold minimizing expected regret.
	synthesize_profiles : List(F64), List(U64), U64, U64, List(F64), U64, F64 -> { profiles : List(U64), expected_regret : F64, single_main_regret : F64 }
	synthesize_profiles = |z_flat, candidates, b_count, d, pref_grid, num_prefs, utopia| {
		front = pareto_indices(z_flat, candidates, d)
		main_reg = cover_regret(z_flat, [0], front, d, pref_grid, num_prefs, utopia)

		# Greedy facility-location selection on the manifold (deduplicated)
		target_count = b_count.min(front.len()).max(1)
		var $chosen = []
		for _ in 0.U64..<target_count {
			var $best_cand = 0.U64
			var $best_reg = 1.0e30
			var $found = False
			for x in front {
				if !$chosen.contains(x) {
					var $trial = $chosen
					$trial = $trial.append(x)
					reg = cover_regret(z_flat, $trial, front, d, pref_grid, num_prefs, utopia)
					if reg < $best_reg {
						$best_reg = reg
						$best_cand = x
						$found = True
					}
				}
			}
			if $found {
				$chosen = $chosen.append($best_cand)
			}
		}

		# 1-swap local refinement (preserving uniqueness)
		for _ in 0.U64..<2 {
			for slot in 0.U64..<$chosen.len() {
				var $best_reg = cover_regret(z_flat, $chosen, front, d, pref_grid, num_prefs, utopia)
				var $best_x = match $chosen.get(slot) {
					Ok(v) => v
					Err(_) => 0
				}
				for x in front {
					if x == $best_x or !$chosen.contains(x) {
						trial = match $chosen.set(slot, x) {
							Ok(u) => u
							Err(_) => $chosen
						}
						reg = cover_regret(z_flat, trial, front, d, pref_grid, num_prefs, utopia)
						if reg < $best_reg {
							$best_reg = reg
							$best_x = x
						}
					}
				}
				$chosen = match $chosen.set(slot, $best_x) {
					Ok(u) => u
					Err(_) => $chosen
				}
			}
		}

		final_reg = cover_regret(z_flat, $chosen, front, d, pref_grid, num_prefs, utopia)
		{ profiles: $chosen, expected_regret: final_reg, single_main_regret: main_reg }
	}

	## "Ask the Manifold": given a user preference vector lambda on Delta^{d-1}, return the
	## optimal operating point on M̂, main's regret, and local compile-vs-runtime exchange rate.
	query_manifold : List(F64), List(U64), U64, List(F64), F64 -> QueryResult
	query_manifold = |z_flat, candidates, d, lam, utopia| {
		front = pareto_indices(z_flat, candidates, d)
		var $best_x = 0.U64
		var $best_sc = 1.0e30
		for x in front {
			sc = chebyshev(z_flat, x * d, lam, 0, d, utopia)
			if sc < $best_sc {
				$best_sc = sc
				$best_x = x
			}
		}
		main_sc = chebyshev(z_flat, 0, lam, 0, d, utopia)

		# Local finite-difference exchange rate along the frontier:
		# find closest Pareto neighbor that trades compile cost (0+1) for runtime (2+3)
		ct_best = 0.5 * (Math.get_f64(z_flat, $best_x * d + 0) + Math.get_f64(z_flat, $best_x * d + 1))
		rt_best = 0.5 * (Math.get_f64(z_flat, $best_x * d + 2) + Math.get_f64(z_flat, $best_x * d + 3))
		var $nbr = $best_x
		var $best_dist = 1.0e30
		var $exchange = 0.0
		for x in front {
			if x != $best_x {
				ct_x = 0.5 * (Math.get_f64(z_flat, x * d + 0) + Math.get_f64(z_flat, x * d + 1))
				rt_x = 0.5 * (Math.get_f64(z_flat, x * d + 2) + Math.get_f64(z_flat, x * d + 3))
				dct = ct_x - ct_best
				drt = rt_x - rt_best
				# Opposite signs = genuine compile-vs-runtime tradeoff neighbor
				if dct * drt < -0.0002 {
					dist = (dct * dct + drt * drt).sqrt()
					if dist < $best_dist {
						$best_dist = dist
						$nbr = x
						$exchange = (-drt) / dct
					}
				}
			}
		}

		{
			optimal_variant: $best_x,
			optimal_score: $best_sc,
			main_regret: main_sc - $best_sc,
			ct_to_rt_exchange: $exchange,
			nearest_tradeoff_variant: $nbr,
		}
	}
}
