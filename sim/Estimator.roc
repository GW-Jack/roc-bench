import Math
import World

## Probabilistic Conic Low-Rank + Sparse Residual Surrogate Estimator.
##
## Models paired log-ratio observations across D = P * M * K ambient coordinates as:
##   f_{p, m, k}(x) = W_{p, arch(m), k} . z(x) + r_{x, p, k}
## with:
##   - Student-t (nu = 4) robust IRLS weighting per observation,
##   - Conic simplex constraint W_{c, j} >= 0, sum_j W_{c, j} = 1,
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
	## Conic loadings W on simplex, flat D * d
	w_est : List(F64),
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
	## Observation count per (variant, repo), flat N * P
	obs_count_xp : List(U64),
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

	## Structural metric-architecture prior loading on simplex Delta^{d-1}.
	## Metrics: 0=frontend_time, 1=codegen_time, 2=runtime, 3=peak_rss.
	## Strictly zero cross-arch loading in W (cross-arch correlation lives solely in the
	## hierarchical runtime prior Sigma_rt, preventing ARM64 residuals from leaking into x86_rt).
	prior_loading : U64, U64 -> List(F64)
	prior_loading = |arch, k| {
		if k == 0 {
			[0.80, 0.05, 0.0, 0.0, 0.15]
		} else if k == 1 {
			[0.06, 0.80, 0.0, 0.0, 0.14]
		} else if k == 2 {
			if arch == 1 {
				[0.0, 0.0, 0.0, 0.70, 0.30]
			} else {
				[0.0, 0.0, 0.70, 0.0, 0.30]
			}
		} else {
			[0.10, 0.12, 0.0, 0.0, 0.78]
		}
	}

	## Project candidate loading vector onto the structurally permitted face of Delta^{d-1}
	## for `(arch, k)` so gradient updates never leak across architectures or metric groups.
	project_structural_simplex : List(F64), U64, U64 -> List(F64)
	project_structural_simplex = |cand, arch, k| {
		if k == 2 {
			rt_idx = if arch == 1 { 3.U64 } else { 2.U64 }
			sub = Math.project_simplex([Math.get_f64(cand, rt_idx), Math.get_f64(cand, 4)])
			w_rt = Math.get_f64(sub, 0)
			w_mem = Math.get_f64(sub, 1)
			if arch == 1 {
				[0.0, 0.0, 0.0, w_rt, w_mem]
			} else {
				[0.0, 0.0, w_rt, 0.0, w_mem]
			}
		} else {
			sub = Math.project_simplex([Math.get_f64(cand, 0), Math.get_f64(cand, 1), Math.get_f64(cand, 4)])
			[Math.get_f64(sub, 0), Math.get_f64(sub, 1), 0.0, 0.0, Math.get_f64(sub, 2)]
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

		# Initialize W from structural prior
		total_coords = p_cnt * m_cnt * k_cnt
		var $w_est = List.with_capacity(total_coords * d)
		for _ in 0.U64..<p_cnt {
			for m in 0.U64..<m_cnt {
				arch = match machine_arch.get(m) {
					Ok(a) => a
					Err(_) => 0
				}
				for k in 0.U64..<k_cnt {
					pl = prior_loading(arch, k)
					for j in 0.U64..<d {
						$w_est = $w_est.append(Math.get_f64(pl, j))
					}
				}
			}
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

		var $obs_cnt = List.with_capacity(n * p_cnt)
		for _ in 0.U64..<(n * p_cnt) {
			$obs_cnt = $obs_cnt.append(0)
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
			w_est: $w_est,
			z_mean: z_mean,
			z_cov: $z_cov,
			z_chol: $z_chol,
			res_mean: res_mean,
			res_var: $res_var,
			res_pred: Math.zeros(n * p_cnt * k_cnt),
			obs_count_xp: $obs_cnt,
		}
	}

	## Fit (sigma_mk, z_mean, z_cov, z_chol, res_mean, res_var, w_est) from all observations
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

		# 1. Calibrate machine noise scales sigma_{m, k} via Student-t4 EM on A/A null runs
		var $sigma_mk = est.sigma_mk
		for _ in 0.U64..<4 {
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

		# Count observations per (x, p)
		var $obs_cnt = List.with_capacity(n * p_cnt)
		for _ in 0.U64..<(n * p_cnt) {
			$obs_cnt = $obs_cnt.append(0)
		}
		for obs in obs_list {
			if obs.x != obs.x_ref {
				idx1 = obs.x * p_cnt + obs.p
				c1 = match $obs_cnt.get(idx1) {
					Ok(v) => v
					Err(_) => 0
				}
				$obs_cnt = match $obs_cnt.set(idx1, c1 + 1) {
					Ok(u) => u
					Err(_) => $obs_cnt
				}
				if obs.x_ref > 0 {
					idx2 = obs.x_ref * p_cnt + obs.p
					c2 = match $obs_cnt.get(idx2) {
						Ok(v) => v
						Err(_) => 0
					}
					$obs_cnt = match $obs_cnt.set(idx2, c2 + 1) {
						Ok(u) => u
						Err(_) => $obs_cnt
					}
				}
			}
		}

		var $z_mean = est.z_mean
		var $z_cov = est.z_cov
		var $z_chol = est.z_chol
		var $w_est = est.w_est
		# Residuals start closed on every fit: one carried over from an earlier fit would keep
		# its share of an effect the factors should now be offered first.
		var $res_mean = Math.zeros(n * p_cnt * k_cnt)
		var $res_var = est.res_var
		var $res_pred = Math.zeros(n * p_cnt * k_cnt)

		# 2. Alternating robust IRLS updates over (Z, R, W)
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
					tail = if regime == 2 {
						(nu + 2.0) / (nu + compile_dist2)
					} else {
						rt_dist2 = ((su2 + sa2) * (z2 * z2 + z3 * z3) - 2.0 * su2 * z2 * z3) / det_rt
						(nu + 5.0) / (nu + compile_dist2 + rt_dist2 + gauss_prec * z4 * z4)
					}
					prior_prec = tail * gauss_prec
					p_off = x * d * d
					$prec = Math.set_f64($prec, p_off + 0 * d + 0, prior_prec)
					$prec = Math.set_f64($prec, p_off + 1 * d + 1, prior_prec)
					if regime == 2 {
						# Stage 0 (COMPILE_ONLY): identical machine code -> runtime & RSS provably 0
						pin_prec = 1.0e6
						$prec = Math.set_f64($prec, p_off + 2 * d + 2, pin_prec)
						$prec = Math.set_f64($prec, p_off + 3 * d + 3, pin_prec)
						$prec = Math.set_f64($prec, p_off + 4 * d + 4, pin_prec)
					} else {
						rt_diag = tail * (su2 + sa2) / det_rt
						rt_off = -tail * su2 / det_rt
						$prec = Math.set_f64($prec, p_off + 2 * d + 2, rt_diag)
						$prec = Math.set_f64($prec, p_off + 3 * d + 3, rt_diag)
						$prec = Math.set_f64($prec, p_off + 2 * d + 3, rt_off)
						$prec = Math.set_f64($prec, p_off + 3 * d + 2, rt_off)
						$prec = Math.set_f64($prec, p_off + 4 * d + 4, prior_prec)
					}
				} else {
					# Composition prior mean = sum of parent Z_means
					var $pmean = Math.zeros(d)
					for pidx in parents {
						for j in 0.U64..<d {
							$pmean = Math.add_at($pmean, j, Math.get_f64($z_mean, pidx * d + j))
						}
					}
					# Interaction prior std = 0.05 (tight enough to share strength, loose enough for nonlinearity)
					prior_prec = 1.0 / (0.05 * 0.05)
					for j in 0.U64..<d {
						$prec = Math.set_f64($prec, x * d * d + j * d + j, prior_prec)
						$rhs = Math.set_f64($rhs, x * d + j, prior_prec * Math.get_f64($pmean, j))
					}
				}
			}

			# Accumulate likelihood from paired observations with Student-t4 IRLS weights
			for obs in obs_list {
				if obs.x != obs.x_ref {
					for k in 0.U64..<k_cnt {
						c = World.coord(obs.p, obs.m, k, m_cnt, k_cnt)
						w_off = c * d
						s = Math.get_f64($sigma_mk, obs.m * k_cnt + k)
						s2 = obs_var(obs, k, s)
						y = obs_y(obs, k)
						r_diff = Math.get_f64($res_mean, (obs.x * p_cnt + obs.p) * k_cnt + k)
							- Math.get_f64($res_mean, (obs.x_ref * p_cnt + obs.p) * k_cnt + k)
						pred_x = Math.dot($w_est, w_off, $z_mean, obs.x * d, d)
						pred_ref = Math.dot($w_est, w_off, $z_mean, obs.x_ref * d, d)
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
							target_x = y - r_diff + pred_ref
							p_off = obs.x * d * d
							b_off = obs.x * d
							for i in 0.U64..<d {
								wi = Math.get_f64($w_est, w_off + i)
								if wi > 0.0 {
									$rhs = Math.add_at($rhs, b_off + i, wt * target_x * wi)
									for j in 0.U64..<d {
										wj = Math.get_f64($w_est, w_off + j)
										if wj > 0.0 {
											idx = p_off + i * d + j
											$prec = Math.add_at($prec, idx, wt * wi * wj)
										}
									}
								}
							}
						}

						# Contribution to obs.x_ref (if not anchor main)
						if obs.x_ref > 0 {
							target_ref = pred_x - (y - r_diff)
							p_off = obs.x_ref * d * d
							b_off = obs.x_ref * d
							for i in 0.U64..<d {
								wi = Math.get_f64($w_est, w_off + i)
								if wi > 0.0 {
									$rhs = Math.add_at($rhs, b_off + i, wt * target_ref * wi)
									for j in 0.U64..<d {
										wj = Math.get_f64($w_est, w_off + j)
										if wj > 0.0 {
											idx = p_off + i * d + j
											$prec = Math.add_at($prec, idx, wt * wi * wj)
										}
									}
								}
							}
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
					cov = Math.cholesky_invert(chol_prec, d)
					chol_cov = Math.cholesky(cov, d)
					for idx in 0.U64..<(d * d) {
						$z_cov = Math.set_f64($z_cov, p_off + idx, Math.get_f64(cov, idx))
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
				var $r_prec = Math.zeros(n * p_cnt * k_cnt)
				var $r_pred = Math.zeros(n * p_cnt * k_cnt)
				for obs in obs_list {
					if obs.x != obs.x_ref and obs.x > 0 {
						for k in 0.U64..<k_cnt {
							c = World.coord(obs.p, obs.m, k, m_cnt, k_cnt)
							w_off = c * d
							s = Math.get_f64($sigma_mk, obs.m * k_cnt + k)
							s2 = obs_var(obs, k, s)
							y = obs_y(obs, k)
							sys_diff = Math.dot($w_est, w_off, $z_mean, obs.x * d, d)
								- Math.dot($w_est, w_off, $z_mean, obs.x_ref * d, d)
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
							$r_prec = Math.add_at($r_prec, ridx, 1.0 / s2)
							$r_pred = Math.add_at($r_pred, ridx, wt * Math.dot($w_est, w_off, $z_mean, obs.x * d, d))
						}
					}
				}
				for ridx in 0.U64..<(n * p_cnt * k_cnt) {
					sw = Math.get_f64($r_wt, ridx)
					sp = Math.get_f64($r_prec, ridx)
					if sw > 1.0e-6 and sp > 1.0e-6 {
						v_obs = 1.0 / sp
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

			# --- Step 2c: Update conic loadings W_{p, arch, k} on simplex Delta^{d-1} ---
			# Pool across machines of the same architecture for statistical efficiency.
			if outer > $open_at and !last_pass {
				pak_count = p_cnt * a_cnt * k_cnt
				var $w_grad_num = Math.zeros(pak_count * d)
				var $w_grad_den = Math.zeros(pak_count)

				# Accumulate step direction from observations
				for obs in obs_list {
					if obs.x != obs.x_ref {
						arch = match est.machine_arch.get(obs.m) {
							Ok(a) => a
							Err(_) => 0
						}
						for k in 0.U64..<k_cnt {
							c = World.coord(obs.p, obs.m, k, m_cnt, k_cnt)
							w_off = c * d
							s = Math.get_f64($sigma_mk, obs.m * k_cnt + k)
							s2 = obs_var(obs, k, s)
							y = obs_y(obs, k)
							r_diff = Math.get_f64($res_mean, (obs.x * p_cnt + obs.p) * k_cnt + k)
								- Math.get_f64($res_mean, (obs.x_ref * p_cnt + obs.p) * k_cnt + k)
							pred = Math.dot($w_est, w_off, $z_mean, obs.x * d, d)
								- Math.dot($w_est, w_off, $z_mean, obs.x_ref * d, d)
							err = (y - r_diff) - pred
							wt = (nu + 1.0) / (nu * s2 + err * err)

							pak = (obs.p * a_cnt + arch) * k_cnt + k
							var $dz2 = 0.0
							for j in 0.U64..<d {
								dz = Math.get_f64($z_mean, obs.x * d + j) - Math.get_f64($z_mean, obs.x_ref * d + j)
								$dz2 = $dz2 + dz * dz
								gidx = pak * d + j
								$w_grad_num = Math.add_at($w_grad_num, gidx, wt * err * dz)
							}
							$w_grad_den = Math.add_at($w_grad_den, pak, wt * $dz2)
						}
					}
				}

				# Projected gradient update + hierarchical prior shrinkage per (p, arch, k)
				prior_reg = 40.0
				for p in 0.U64..<p_cnt {
					for arch in 0.U64..<a_cnt {
						for k in 0.U64..<k_cnt {
							pak = (p * a_cnt + arch) * k_cnt + k
							denom = Math.get_f64($w_grad_den, pak) + prior_reg
							if denom > prior_reg + 1.0e-6 {
								# Find first machine of this arch to read current W
								var $rep_m = 0.U64
								for m in 0.U64..<m_cnt {
									ma = match est.machine_arch.get(m) {
										Ok(a) => a
										Err(_) => 0
									}
									if ma == arch {
										$rep_m = m
										break
									}
								}
								rep_c = World.coord(p, $rep_m, k, m_cnt, k_cnt)
								pl = prior_loading(arch, k)
								var $cand = List.with_capacity(d)
								for j in 0.U64..<d {
									cur = Math.get_f64($w_est, rep_c * d + j)
									grad = Math.get_f64($w_grad_num, pak * d + j) + prior_reg * (Math.get_f64(pl, j) - cur)
									$cand = $cand.append(cur + 0.5 * grad / denom)
								}
								proj = project_structural_simplex($cand, arch, k)
								# Broadcast updated conic loading to all machines in this architecture
								for m in 0.U64..<m_cnt {
									ma = match est.machine_arch.get(m) {
										Ok(a) => a
										Err(_) => 0
									}
									if ma == arch {
										mc = World.coord(p, m, k, m_cnt, k_cnt)
										for j in 0.U64..<d {
											$w_est = Math.set_f64($w_est, mc * d + j, Math.get_f64(proj, j))
										}
									}
								}
							}
						}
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
			w_est: $w_est,
			z_mean: $z_mean,
			z_cov: $z_cov,
			z_chol: $z_chol,
			res_mean: $res_mean,
			res_var: $res_var,
			res_pred: $res_pred,
			obs_count_xp: $obs_cnt,
		}
	}

	## Cold-start onboarding: infer conic loading vector w_new on Delta^{d-1} for a newly submitted
	## repo from a small set of paired probe observations against known frontier variants Z_mean.
	infer_cold_start_loading : Estimator, U64, U64, List({ x : U64, y : F64, sigma : F64 }) -> List(F64)
	infer_cold_start_loading = |est, arch, k, probes| {
		d = est.latent_dim
		pl = prior_loading(arch, k)
		var $w = pl
		# Gentle hierarchical regularization (scaled to observation precision)
		prior_reg = 15.0

		# 150 iterations of simplex-projected gradient descent (exact convergence on small d=5)
		for _ in 0.U64..<150 {
			var $grad = Math.zeros(d)
			var $lip = prior_reg
			for pr in probes {
				pred = Math.dot($w, 0, est.z_mean, pr.x * d, d)
				err = pr.y - pred
				wt = 1.0 / (pr.sigma * pr.sigma).max(1.0e-6)
				var $z2 = 0.0
				for j in 0.U64..<d {
					zj = Math.get_f64(est.z_mean, pr.x * d + j)
					$z2 = $z2 + zj * zj
					$grad = Math.add_at($grad, j, wt * err * zj)
				}
				$lip = $lip + wt * $z2
			}
			var $next = List.with_capacity(d)
			for j in 0.U64..<d {
				cur = Math.get_f64($w, j)
				g = Math.get_f64($grad, j) + prior_reg * (Math.get_f64(pl, j) - cur)
				$next = $next.append(cur + 0.85 * g / $lip)
			}
			$w = Math.project_simplex($next)
		}
		$w
	}
}
