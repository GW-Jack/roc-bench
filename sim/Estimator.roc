import Math
import World

## Robust Factor + Sparse Residual Estimator.
##
## Models a paired log-ratio observation of variant x against x_ref on repo p, machine m, metric k as:
##   y = z_f(x) - z_f(x_ref) + r_{x, p, k} - r_{x_ref, p, k} + noise,   f = factor_of(arch(m), k)
## with:
##   - one factor per metric: what a variant does to that metric across the corpus,
##   - Student-t (nu = 4) robust IRLS weighting per observation,
##   - Student-t (nu = 4) prior on the free factors of an atomic variant,
##   - Composition prior z(v_i + v_j) ~ N(z(v_i) + z(v_j), tau_int^2 I),
##   - Empirical-Bayes sparse shrinkage on idiosyncratic residuals r_{x, p, k}.
Estimator := {
	num_variants : U64,
	num_repos : U64,
	num_machines : U64,
	num_archs : U64,
	num_metrics : U64,
	latent_dim : U64,
	machine_arch : List(U64),
	variant_parents : List(List(U64)),
	## Calibrated empirical noise std per (machine, metric), flat M * K
	sigma_mk : List(F64),
	## Posterior mean Z, flat N * d
	z_mean : List(F64),
	## Posterior covariance Sigma_z per variant, flat N * d * d
	z_cov : List(F64),
	## Cholesky factor L of Sigma_z per variant, flat N * d * d
	z_chol : List(F64),
	## Sparse residual mean r_{x, p, k}, flat N * P * K
	res_mean : List(F64),
	## Sparse residual variance Var(r_{x, p, k}), flat N * P * K
	res_var : List(F64),
	## What the factors predict for the variant against main in each (x, p, k), averaged over
	## the machines that measured the cell, flat N * P * K. With res_mean it gives the cell's
	## fitted change against main.
	res_pred : List(F64),
}.{
	Obs : {
		x : U64,
		x_ref : U64,
		p : U64,
		m : U64,
		y0 : F64,
		y1 : F64,
		y2 : F64,
		y3 : F64,
		## The standard error of each y over the pairs the job ran, as the worker
		## measured it and widened for how few pairs there were. Zero means the job
		## did not say.
		s0 : F64,
		s1 : F64,
		s2 : F64,
		s3 : F64,
	}

	obs_se : Obs, U64 -> F64
	obs_se = |obs, k| {
		if k == 0 {
			obs.s0
		} else if k == 1 {
			obs.s1
		} else if k == 2 {
			obs.s2
		} else {
			obs.s3
		}
	}

	## The noise variance of one observation of metric k, given the calibrated noise
	## std `sigma` of its machine for that metric.
	##
	## `sigma` is one number for every benchmark a machine runs, learned from a few A/A
	## jobs. A job's own pairs say how noisy that job was: a 30 ms build and a 5 s build
	## on one machine differ several-fold. The job's standard error is used when it is
	## the larger of the two. `sigma` stays the floor: a job's pairs run back to back,
	## so a disturbance that outlasts them moves its mean without widening its spread.
	obs_var : Obs, U64, F64 -> F64
	obs_var = |obs, k, sigma| {
		se = obs_se(obs, k)
		(sigma * sigma).max(se * se).max(1.0e-6)
	}

	obs_y : Obs, U64 -> F64
	obs_y = |obs, k| {
		if k == 0 {
			obs.y0
		} else if k == 1 {
			obs.y1
		} else if k == 2 {
			obs.y2
		} else {
			obs.y3
		}
	}

	## The factor a metric is measured on.
	## Metrics: 0=frontend_time, 1=codegen_time, 2=runtime, 3=peak_rss.
	## Factors: 0=frontend_ct, 1=codegen_ct, 2=arm64_rt, 3=x86_rt, 4=peak_rss.
	##
	## Each metric is its own factor, so a factor reads as the change in that metric. Runtime
	## has one factor per instruction set, since a change can speed one up and slow the other
	## down; the two are tied only by the hierarchical runtime prior. A metric is not a blend
	## of several factors: a blend makes a large move in one factor show up, offset, in
	## factors whose metrics did not move.
	factor_of : U64, U64 -> U64
	factor_of = |arch, k| {
		if k == 0 {
			0
		} else if k == 1 {
			1
		} else if k == 2 {
			if arch == 1 or arch == 3 { 3 } else { 2 }
		} else {
			4
		}
	}

	## The factor that metric `k` is measured on by machine `m`.
	machine_factor : List(U64), U64, U64 -> U64
	machine_factor = |machine_arch, m, k| {
		arch = match machine_arch.get(m) {
			Ok(a) => a
			Err(_) => 0
		}
		factor_of(arch, k)
	}

	## Whether any machine measures runtime on the given runtime factor (2 = arm64, 3 = x86).
	measures_runtime_on : List(U64), U64 -> Bool
	measures_runtime_on = |machine_arch, factor| {
		var $found = False
		for arch in machine_arch {
			if factor_of(arch, 2) == factor {
				$found = True
			}
		}
		$found
	}

	## The one runtime factor a set of machines measures, when it measures only one.
	##
	## What a store can say about a variant is bounded by the instruction sets it has
	## machines for. A runtime factor that none of them measures is left out of the fit,
	## pinned at main, so that a verdict is about the instruction sets that were measured
	## and does not wait for one that never will be. A store with machines of both, or with
	## none yet, keeps both factors and the prior that ties them.
	sole_runtime_factor : List(U64) -> [Sole(U64), Both]
	sole_runtime_factor = |machine_arch| {
		arm = measures_runtime_on(machine_arch, 2)
		x86 = measures_runtime_on(machine_arch, 3)
		if arm and !x86 {
			Sole(2)
		} else if x86 and !arm {
			Sole(3)
		} else {
			Both
		}
	}

	init : World -> Estimator
	init = |w| {
		init_dynamic(
			w.num_variants,
			w.num_repos,
			w.num_machines,
			w.num_archs,
			w.num_metrics,
			w.latent_dim,
			w.machine_arch,
			w.variant_parents,
		)
	}

	init_dynamic : U64, U64, U64, U64, U64, U64, List(U64), List(List(U64)) -> Estimator
	init_dynamic = |n, p_cnt, m_cnt, a_cnt, k_cnt, d, machine_arch, variant_parents| {

		# Initial conservative noise guess before A/A calibration (4 metrics)
		var $sigma_mk = List.with_capacity(m_cnt * k_cnt)
		for _ in 0.U64..<m_cnt {
			$sigma_mk = $sigma_mk.append(0.030)
			$sigma_mk = $sigma_mk.append(0.030)
			$sigma_mk = $sigma_mk.append(0.030)
			$sigma_mk = $sigma_mk.append(0.012)
		}

		# Initialize Z_mean = 0, Z_cov = 0.04 * I (0 for anchor main)
		z_mean = Math.zeros(n * d)
		var $z_cov = Math.zeros(n * d * d)
		var $z_chol = Math.zeros(n * d * d)
		for x in 1.U64..<n {
			for j in 0.U64..<d {
				$z_cov = Math.set_f64($z_cov, x * d * d + j * d + j, 0.04)
				$z_chol = Math.set_f64($z_chol, x * d * d + j * d + j, 0.20)
			}
		}

		res_mean = Math.zeros(n * p_cnt * k_cnt)
		var $res_var = List.with_capacity(n * p_cnt * k_cnt)
		for _ in 0.U64..<(n * p_cnt * k_cnt) {
			$res_var = $res_var.append(0.0025)
		}

		{
			num_variants: n,
			num_repos: p_cnt,
			num_machines: m_cnt,
			num_archs: a_cnt,
			num_metrics: k_cnt,
			latent_dim: d,
			machine_arch: machine_arch,
			variant_parents: variant_parents,
			sigma_mk: $sigma_mk,
			z_mean: z_mean,
			z_cov: $z_cov,
			z_chol: $z_chol,
			res_mean: res_mean,
			res_var: $res_var,
			res_pred: Math.zeros(n * p_cnt * k_cnt),
		}
	}

	## Fit (sigma_mk, z_mean, z_cov, z_chol, res_mean, res_var, res_pred) from all observations
	## using the default BOUNDARY regime (wide cross-arch residual sigma_a = 0.16).
	fit : Estimator, List(Obs) -> Estimator
	fit = |est, obs_list| {
		var $regimes = List.with_capacity(est.num_variants)
		for _ in 0.U64..<est.num_variants {
			$regimes = $regimes.append(0.U64)
		}
		fit_with_regimes(est, obs_list, $regimes)
	}

	## Fit with explicit per-variant hierarchical cross-arch regimes:
	##   0 = BOUNDARY     (opaque hardware/OS boundary -> wide sigma_a = 0.16)
	##   1 = MONOTONE     (strict abstract-machine work reduction -> tight sigma_a = 0.03)
	##   2 = COMPILE_ONLY (identical emitted .text BLAKE3 -> runtime/RSS pinned to exact 0)
	fit_with_regimes : Estimator, List(Obs), List(U64) -> Estimator
	fit_with_regimes = |est, obs_list, variant_regimes| {
		n = est.num_variants
		p_cnt = est.num_repos
		m_cnt = est.num_machines
		a_cnt = est.num_archs
		k_cnt = est.num_metrics
		d = est.latent_dim
		nu = 4.0

		# 1. Calibrate machine noise scales sigma_{m, k} via Student-t4 EM on A/A null runs (12 iterations)
		var $sigma_mk = est.sigma_mk
		for _ in 0.U64..<12 {
			var $num = Math.zeros(m_cnt * k_cnt)
			var $den = Math.zeros(m_cnt * k_cnt)
			# Weak prior pseudocounts so uncalibrated machines stay stable
			for m in 0.U64..<m_cnt {
				for k in 0.U64..<k_cnt {
					idx = m * k_cnt + k
					prior_s = if k == 3 { 0.010 } else { 0.025 }
					$num = Math.set_f64($num, idx, 2.0 * prior_s * prior_s)
					$den = Math.set_f64($den, idx, 2.0)
				}
			}
			for obs in obs_list {
				if obs.x == obs.x_ref {
					for k in 0.U64..<k_cnt {
						idx = obs.m * k_cnt + k
						s = Math.get_f64($sigma_mk, idx)
						s2 = (s * s).max(1.0e-6)
						y = obs_y(obs, k)
						wt = (nu + 1.0) / (nu + (y * y) / s2)
						$num = Math.add_at($num, idx, wt * y * y)
						$den = Math.add_at($den, idx, 1.0)
					}
				}
			}
			for idx in 0.U64..<(m_cnt * k_cnt) {
				s2 = (Math.get_f64($num, idx) / Math.get_f64($den, idx)).max(1.0e-6)
				$sigma_mk = Math.set_f64($sigma_mk, idx, s2.sqrt())
			}
		}

		var $z_mean = est.z_mean
		var $z_cov = est.z_cov
		var $z_chol = est.z_chol
		sole_runtime = sole_runtime_factor(est.machine_arch)

		# Residuals start closed on every fit: one carried over from an earlier fit would keep
		# its share of an effect the factors should now be offered first.
		var $res_mean = Math.zeros(n * p_cnt * k_cnt)
		var $res_var = est.res_var
		var $res_pred = Math.zeros(n * p_cnt * k_cnt)

		# 2. Alternating robust IRLS updates over (Z, R)
		#
		# The factors are fitted alone first, with the residuals closed: one least-squares pass,
		# then Student-t passes that pull them from the mean of the repos to their robust centre.
		# Only then do the residuals open, so that a residual holds what the corpus does not
		# share. Opened earlier, a residual takes whatever the factors have not reached yet and
		# the factors are then fitted to the remainder, which fixes the split at its first guess.
		#
		# The residuals open once a pass moves no factor by more than `settled`. How many passes
		# that takes depends on how far the repos disagree, so it is not a fixed count.
		settled = 1.0e-4
		max_z_only_passes = 40.U64
		full_passes = 6.U64
		var $open_at = max_z_only_passes
		for outer in 0.U64..<(max_z_only_passes + full_passes) {
			last_pass = outer + 1 == $open_at + full_passes
			var $max_step = 0.0
			# --- Step 2a: Update Z (exact 5x5 Laplace / Cholesky block solve per variant) ---
			# An observation bears on one factor, so the likelihood adds to the diagonal alone;
			# the block solve is for the prior, which ties the two runtime factors together.
			# Pre-allocate per-variant normal equations (precision Lambda_x and RHS b_x)
			var $prec = Math.zeros(n * d * d)
			var $rhs = Math.zeros(n * d)

			# Prior terms:
			#   - Atomic variants use the exact hierarchical runtime prior on (arm64_rt, x86_rt):
			#       z_arch(x) = z_univ(x) + delta_arch(x),  sigma_u = 0.22,  sigma_a(x) in {0.03, 0.16}
			#     or exact zero-runtime pinning when regime == 2 (COMPILE_ONLY, identical .text BLAKE3).
			#     The prior on the free factors is Student-t4 with these scales, not Gaussian: most
			#     changes move a factor by a few percent and a few (another opt level, another
			#     backend) by a multiple. It is applied as a scale mixture: the Gaussian precision
			#     times (nu + free) / (nu + dist2), where dist2 is the variant's squared distance
			#     from main in prior units. A Gaussian of scale 0.2 holds an effect of e^-2.5 back
			#     by an eighth even when every repo shows it.
			#   - Compositions shrink toward sum of parents with interaction std = 0.05.
			for x in 1.U64..<n {
				parents = match est.variant_parents.get(x) {
					Ok(ps) => ps
					Err(_) => []
				}
				regime = match variant_regimes.get(x) {
					Ok(rv) => rv
					Err(_) => 0
				}
				if parents.len() == 0 {
					gauss_prec = 1.0 / (0.20 * 0.20)
					# Hierarchical 2x2 runtime block inverse:
					# Sigma_rt = [[su2 + sa2, su2], [su2, su2 + sa2]]
					# Lambda_rt = (1 / (sa2 * (2*su2 + sa2))) * [[su2 + sa2, -su2], [-su2, su2 + sa2]]
					su2 = 0.22 * 0.22
					sa = if regime == 1 { 0.03 } else { 0.16 }
					sa2 = sa * sa
					det_rt = sa2 * (2.0 * su2 + sa2)
					z0 = Math.get_f64($z_mean, x * d + 0)
					z1 = Math.get_f64($z_mean, x * d + 1)
					z2 = Math.get_f64($z_mean, x * d + 2)
					z3 = Math.get_f64($z_mean, x * d + 3)
					z4 = Math.get_f64($z_mean, x * d + 4)
					compile_dist2 = gauss_prec * (z0 * z0 + z1 * z1)
					pin_prec = 1.0e6
					p_off = x * d * d
					if regime == 2 {
						# Stage 0 (COMPILE_ONLY): identical machine code -> runtime & RSS provably 0
						prior_prec = gauss_prec * (nu + 2.0) / (nu + compile_dist2)
						$prec = Math.set_f64($prec, p_off + 0 * d + 0, prior_prec)
						$prec = Math.set_f64($prec, p_off + 1 * d + 1, prior_prec)
						$prec = Math.set_f64($prec, p_off + 2 * d + 2, pin_prec)
						$prec = Math.set_f64($prec, p_off + 3 * d + 3, pin_prec)
						$prec = Math.set_f64($prec, p_off + 4 * d + 4, pin_prec)
					} else {
						match sole_runtime {
							Both => {
								rt_dist2 = ((su2 + sa2) * (z2 * z2 + z3 * z3) - 2.0 * su2 * z2 * z3) / det_rt
								tail = (nu + 5.0) / (nu + compile_dist2 + rt_dist2 + gauss_prec * z4 * z4)
								$prec = Math.set_f64($prec, p_off + 2 * d + 2, tail * (su2 + sa2) / det_rt)
								$prec = Math.set_f64($prec, p_off + 3 * d + 3, tail * (su2 + sa2) / det_rt)
								$prec = Math.set_f64($prec, p_off + 2 * d + 3, -tail * su2 / det_rt)
								$prec = Math.set_f64($prec, p_off + 3 * d + 2, -tail * su2 / det_rt)
								$prec = Math.set_f64($prec, p_off + 0 * d + 0, tail * gauss_prec)
								$prec = Math.set_f64($prec, p_off + 1 * d + 1, tail * gauss_prec)
								$prec = Math.set_f64($prec, p_off + 4 * d + 4, tail * gauss_prec)
							}
							Sole(measured) => {
								# The measured runtime factor keeps its marginal prior, variance su2 + sa2;
								# the other is pinned at main.
								unmeasured = if measured == 2 { 3.U64 } else { 2.U64 }
								z_rt = if measured == 2 { z2 } else { z3 }
								rt_prec = 1.0 / (su2 + sa2)
								tail = (nu + 4.0) / (nu + compile_dist2 + rt_prec * z_rt * z_rt + gauss_prec * z4 * z4)
								$prec = Math.set_f64($prec, p_off + measured * d + measured, tail * rt_prec)
								$prec = Math.set_f64($prec, p_off + unmeasured * d + unmeasured, pin_prec)
								$prec = Math.set_f64($prec, p_off + 0 * d + 0, tail * gauss_prec)
								$prec = Math.set_f64($prec, p_off + 1 * d + 1, tail * gauss_prec)
								$prec = Math.set_f64($prec, p_off + 4 * d + 4, tail * gauss_prec)
							}
						}
					}
				} else {
					# Composition prior mean = sum of parent Z_means;
					# prior variance propagates parent posterior variances + interaction tau_int^2 (0.05^2),
					# and still respects COMPILE_ONLY and sole-runtime-arch pinning.
					var $pmean = Math.zeros(d)
					var $pvar = Math.zeros(d)
					for pidx in parents {
						for j in 0.U64..<d {
							$pmean = Math.add_at($pmean, j, Math.get_f64($z_mean, pidx * d + j))
							$pvar = Math.add_at($pvar, j, Math.get_f64($z_cov, pidx * d * d + j * d + j).max(0.0))
						}
					}
					pin_prec = 1.0e6
					for j in 0.U64..<d {
						is_pinned = if regime == 2 and j >= 2 {
							True
						} else {
							match sole_runtime {
								Both => False
								Sole(measured) => (j == 2 or j == 3) and j != measured
							}
						}
						if is_pinned {
							$prec = Math.set_f64($prec, x * d * d + j * d + j, pin_prec)
							$rhs = Math.set_f64($rhs, x * d + j, 0.0)
						} else {
							prior_var = (Math.get_f64($pvar, j) + 0.05 * 0.05).max(0.0025)
							prior_prec = 1.0 / prior_var
							$prec = Math.set_f64($prec, x * d * d + j * d + j, prior_prec)
							$rhs = Math.set_f64($rhs, x * d + j, prior_prec * Math.get_f64($pmean, j))
						}
					}
				}
			}

			# Accumulate likelihood from paired observations with Student-t4 IRLS weights
			for obs in obs_list {
				if obs.x != obs.x_ref {
					for k in 0.U64..<k_cnt {
						f = machine_factor(est.machine_arch, obs.m, k)
						s = Math.get_f64($sigma_mk, obs.m * k_cnt + k)
						s2 = obs_var(obs, k, s)
						y = obs_y(obs, k)
						r_diff = Math.get_f64($res_mean, (obs.x * p_cnt + obs.p) * k_cnt + k)
							- Math.get_f64($res_mean, (obs.x_ref * p_cnt + obs.p) * k_cnt + k)
						pred_x = Math.get_f64($z_mean, obs.x * d + f)
						pred_ref = Math.get_f64($z_mean, obs.x_ref * d + f)
						err = y - r_diff - (pred_x - pred_ref)
						# The first pass is least squares, so that the factors start from what the repos
						# show on average. Student-t weights measured from main would call a large effect
						# an outlier in every repo and never let the factors reach it.
						wt = if outer == 0 {
							1.0 / s2
						} else {
							(nu + 1.0) / (nu * s2 + err * err)
						}

						# Contribution to obs.x (if not anchor main)
						if obs.x > 0 {
							$rhs = Math.add_at($rhs, obs.x * d + f, wt * (y - r_diff + pred_ref))
							$prec = Math.add_at($prec, obs.x * d * d + f * d + f, wt)
						}

						# Contribution to obs.x_ref (if not anchor main)
						if obs.x_ref > 0 {
							$rhs = Math.add_at($rhs, obs.x_ref * d + f, wt * (pred_x - (y - r_diff)))
							$prec = Math.add_at($prec, obs.x_ref * d * d + f * d + f, wt)
						}
					}
				}
			}

			# Solve 5x5 SPD system per variant; compute covariance + Cholesky on final outer pass
			for x in 1.U64..<n {
				var $mat = List.with_capacity(d * d)
				p_off = x * d * d
				for idx in 0.U64..<(d * d) {
					$mat = $mat.append(Math.get_f64($prec, p_off + idx))
				}
				var $vec = List.with_capacity(d)
				b_off = x * d
				for i in 0.U64..<d {
					$vec = $vec.append(Math.get_f64($rhs, b_off + i))
				}
				chol_prec = Math.cholesky($mat, d)
				sol = Math.cholesky_solve(chol_prec, $vec, d)
				for i in 0.U64..<d {
					# Gentle damping during intermediate iterations for stability with paired references
					old_v = Math.get_f64($z_mean, b_off + i)
					new_v = Math.get_f64(sol, i)
					blended = if outer == 0 { new_v } else { 0.75 * new_v + 0.25 * old_v }
					$z_mean = Math.set_f64($z_mean, b_off + i, blended)
					step = (blended - old_v).abs()
					if step > $max_step {
						$max_step = step
					}
				}

				if last_pass {
					var $cov = Math.cholesky_invert(chol_prec, d)
					# Empirical between-repo heterogeneity inflation (random-effects variance):
					# When residuals `res_mean` open, subtracting `r_diff` in Step 2a makes `chol_prec`
					# reflect only within-cell measurement noise, collapsing `z_cov` by up to 45x on
					# heterogeneous corpora. Add the empirical variance of the mean across observed
					# repos (`sum r_p^2 / (R * (R - 1))`) back onto the factor diagonal before Cholesky.
					for f in 0.U64..<d {
						k_for_f = if f == 0 {
							0.U64
						} else if f == 1 {
							1.U64
						} else if f == 4 {
							3.U64
						} else {
							2.U64
						}
						# Count observed repos for (x, f) and accumulate squared fitted residuals
						var $r_cnt = 0.U64
						var $sum_r2 = 0.0
						for p_idx in 0.U64..<p_cnt {
							var $seen_pf = False
							for obs in obs_list {
								if obs.x != obs.x_ref and (obs.x == x or obs.x_ref == x) and obs.p == p_idx {
									if machine_factor(est.machine_arch, obs.m, k_for_f) == f {
										$seen_pf = True
										break
									}
								}
							}
							if $seen_pf {
								$r_cnt = $r_cnt + 1
								rm = Math.get_f64($res_mean, (x * p_cnt + p_idx) * k_cnt + k_for_f)
								$sum_r2 = $sum_r2 + rm * rm
							}
						}
						if $r_cnt >= 2 and $sum_r2 > 0.0 {
							rf = $r_cnt.to_f64()
							between_var_of_mean = $sum_r2 / (rf * (rf - 1.0))
							$cov = Math.add_at($cov, f * d + f, between_var_of_mean)
						}
					}
					chol_cov = Math.cholesky($cov, d)
					for idx in 0.U64..<(d * d) {
						$z_cov = Math.set_f64($z_cov, p_off + idx, Math.get_f64($cov, idx))
						$z_chol = Math.set_f64($z_chol, p_off + idx, Math.get_f64(chol_cov, idx))
					}
				}
			}

			# --- Step 2b: Update sparse canary residuals r_{x, p, k} (Empirical Bayes shrinkage) ---
			# Use calibrated measurement precision (1/s2) on the first residual pass so a large true
			# per-repo shift (e.g. -1.50 on binary_trees) is never trapped at cur_r = 0 by Student-t
			# self-clipping; on later passes, Student-t4 IRLS rejects one-off noise glitches within
			# multi-run cells.
			if outer >= $open_at {
				var $r_sum = Math.zeros(n * p_cnt * k_cnt)
				var $r_wt = Math.zeros(n * p_cnt * k_cnt)
				var $r_pred = Math.zeros(n * p_cnt * k_cnt)
				for obs in obs_list {
					if obs.x != obs.x_ref {
						for k in 0.U64..<k_cnt {
							f = machine_factor(est.machine_arch, obs.m, k)
							s = Math.get_f64($sigma_mk, obs.m * k_cnt + k)
							s2 = obs_var(obs, k, s)
							y = obs_y(obs, k)
							sys_diff = Math.get_f64($z_mean, obs.x * d + f) - Math.get_f64($z_mean, obs.x_ref * d + f)
							if obs.x > 0 {
								r_ref = Math.get_f64($res_mean, (obs.x_ref * p_cnt + obs.p) * k_cnt + k)
								raw_res = y - sys_diff + r_ref
								cur_r = Math.get_f64($res_mean, (obs.x * p_cnt + obs.p) * k_cnt + k)
								err = raw_res - cur_r
								wt = if outer == $open_at {
									1.0 / s2
								} else {
									(nu + 1.0) / (nu * s2 + err * err)
								}
								ridx = (obs.x * p_cnt + obs.p) * k_cnt + k
								$r_sum = Math.add_at($r_sum, ridx, wt * raw_res)
								$r_wt = Math.add_at($r_wt, ridx, wt)
								$r_pred = Math.add_at($r_pred, ridx, wt * Math.get_f64($z_mean, obs.x * d + f))
							}
							if obs.x_ref > 0 {
								r_x = Math.get_f64($res_mean, (obs.x * p_cnt + obs.p) * k_cnt + k)
								raw_res_ref = r_x - (y - sys_diff)
								cur_r_ref = Math.get_f64($res_mean, (obs.x_ref * p_cnt + obs.p) * k_cnt + k)
								err_ref = raw_res_ref - cur_r_ref
								wt_ref = if outer == $open_at {
									1.0 / s2
								} else {
									(nu + 1.0) / (nu * s2 + err_ref * err_ref)
								}
								ridx_ref = (obs.x_ref * p_cnt + obs.p) * k_cnt + k
								$r_sum = Math.add_at($r_sum, ridx_ref, wt_ref * raw_res_ref)
								$r_wt = Math.add_at($r_wt, ridx_ref, wt_ref)
								$r_pred = Math.add_at($r_pred, ridx_ref, wt_ref * Math.get_f64($z_mean, obs.x_ref * d + f))
							}
						}
					}
				}
				for ridx in 0.U64..<(n * p_cnt * k_cnt) {
					sw = Math.get_f64($r_wt, ridx)
					if sw > 1.0e-6 {
						# Use Student-t4 effective precision `sw` so outlier runs don't over-tighten v_obs
						v_obs = 1.0 / sw
						u_bar = Math.get_f64($r_sum, ridx) / sw
						# Empirical-Bayes adaptive variance: stays tiny unless evidence exceeds ~3 sigma
						excess = u_bar * u_bar - 9.0 * v_obs
						tau2 = if excess > 0.0001 { excess } else { 0.0001 }
						shrink = tau2 / (tau2 + v_obs)
						$res_mean = Math.set_f64($res_mean, ridx, shrink * u_bar)
						$res_var = Math.set_f64($res_var, ridx, (tau2 * v_obs) / (tau2 + v_obs))
						$res_pred = Math.set_f64($res_pred, ridx, Math.get_f64($r_pred, ridx) / sw)
					} else {
						$res_mean = Math.set_f64($res_mean, ridx, 0.0)
						$res_var = Math.set_f64($res_var, ridx, 0.0025)
						$res_pred = Math.set_f64($res_pred, ridx, 0.0)
					}
				}
			}

			if last_pass {
				break
			}
			# The least-squares pass always moves the factors, so it does not count as settled.
			if outer > 0 and outer < $open_at and $max_step < settled {
				$open_at = outer + 1
			}
		}

		{
			num_variants: n,
			num_repos: p_cnt,
			num_machines: m_cnt,
			num_archs: a_cnt,
			num_metrics: k_cnt,
			latent_dim: d,
			machine_arch: est.machine_arch,
			variant_parents: est.variant_parents,
			sigma_mk: $sigma_mk,
			z_mean: $z_mean,
			z_cov: $z_cov,
			z_chol: $z_chol,
			res_mean: $res_mean,
			res_var: $res_var,
			res_pred: $res_pred,
		}
	}
}
