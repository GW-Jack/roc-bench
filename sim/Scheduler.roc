import Math
import Rng
import World
import Estimator

## Decoupled Active Manifold Scheduler + D-Optimal Cold-Start Probe Selector.
Scheduler :: [].{
	Job : {
		x : U64,
		x_ref : U64,
		p : U64,
	}

	## Given an idle worker on machine m, select the (x, x_ref, repo p) job maximizing the
	## variance a run is expected to remove, per unit repo cost.
	##
	## A run tells two things. It tells about the variant's factors, and that is the same
	## whichever repo is run. It also tells about what the variant does to that repo in
	## particular, its residual, and that is what makes one repo worth more than another:
	## a repo the variant has never run on, or one whose residual is still uncertain,
	## removes the most. Scoring by the factors alone always picks the cheapest repo.
	## `residual_weight` says how much the residuals of candidates matter beside the
	## factors; the residuals of variants before `cand_start` are not scheduled for.
	select_job : Estimator, World, List(U64), List(F64), U64, U64, F64, Rng -> (Job, Rng)
	select_job = |est, w, active_variants, frontier_rel, m, cand_start, residual_weight, rng| {
		select_job_with_costs(est, w.repo_cost, active_variants, frontier_rel, m, cand_start, residual_weight, rng)
	}

	select_job_with_costs : Estimator, List(F64), List(U64), List(F64), U64, U64, F64, Rng -> (Job, Rng)
	select_job_with_costs = |est, repo_cost, active_variants, frontier_rel, m, cand_start, residual_weight, rng| {
		var $elig_repos = List.with_capacity(est.num_repos)
		for p in 0.U64..<est.num_repos {
			$elig_repos = $elig_repos.append(p)
		}
		var $is_cand = List.with_capacity(est.num_variants)
		for x in 0.U64..<est.num_variants {
			$is_cand = $is_cand.append(x >= cand_start)
		}
		match select_job_filtered(est, repo_cost, $elig_repos, active_variants, $is_cand, frontier_rel, m, residual_weight, rng) {
			(Found(j), r1) => (j, r1)
			(None, r1) => ({ x: 1.U64, x_ref: 0.U64, p: 0.U64 }, r1)
		}
	}

	## Hard-filtered variant/repo selector: only evaluates authorized `eligible_repos`
	## and uses explicit `is_cand` flags (safe for arbitrary interleaved variant IDs).
	## Returns `None` if no eligible (variant, repo) pair exists.
	select_job_filtered : Estimator, List(F64), List(U64), List(U64), List(Bool), List(F64), U64, F64, Rng -> ([Found(Job), None], Rng)
	select_job_filtered = |est, repo_cost, eligible_repos, active_variants, is_cand, frontier_rel, m, residual_weight, rng| {
		d = est.latent_dim
		p_cnt = est.num_repos
		k_cnt = est.num_metrics

		var $best_score = -1.0
		var $best_x = 0.U64
		var $best_p = 0.U64
		var $found = False

		for x in active_variants {
			if x == 0 {
				# main is anchor, skip as primary target
			} else {
				q_x = Math.get_f64(frontier_rel, x)
				cov_off = x * d * d
				x_is_cand = match is_cand.get(x) {
					Ok(b) => b
					Err(_) => False
				}

				for p in eligible_repos {
					if p < p_cnt {
						cost = Math.get_f64(repo_cost, p).max(0.25)

						# Exact Sherman-Morrison trace(Delta Sigma_z(x)) across all K metrics observed in one run.
						var $trace_red = 0.0
						var $residual_red = 0.0
						for k in 0.U64..<k_cnt {
							f = Estimator.machine_factor(est.machine_arch, m, k)
							s = Math.get_f64(est.sigma_mk, m * k_cnt + k)
							s2 = (s * s).max(1.0e-6)
							var $v_norm2 = 0.0
							for i in 0.U64..<d {
								vi = Math.get_f64(est.z_cov, cov_off + i * d + f)
								$v_norm2 = $v_norm2 + vi * vi
							}
							$trace_red = $trace_red + $v_norm2 / (s2 + Math.get_f64(est.z_cov, cov_off + f * d + f))
							b = Math.get_f64(est.res_var, (x * p_cnt + p) * k_cnt + k)
							$residual_red = $residual_red + b * b / (s2 + b)
						}
						residual_part = if x_is_cand { residual_weight * $residual_red } else { 0.0 }

						score = q_x * ($trace_red + residual_part) / cost
						if Math.is_finite(score) and score > $best_score {
							$best_score = score
							$best_x = x
							$best_p = p
							$found = True
						}
					}
				}
			}
		}

		if !$found {
			(None, rng)
		} else {
			best_is_cand = match is_cand.get($best_x) {
				Ok(b) => b
				Err(_) => False
			}
			# Choose reference anchor: mostly main (0) for clean conditioning, occasionally a nearby eligible variant
			(u, r1) = Rng.next_f64(rng)
			x_ref = if u < 0.70 or best_is_cand {
				0.U64
			} else {
				var $nearest = 0.U64
				var $best_d2 = 1.0e30
				for other in active_variants {
					if other != $best_x {
						var $d2 = 0.0
						for j in 0.U64..<d {
							diff = Math.get_f64(est.z_mean, $best_x * d + j) - Math.get_f64(est.z_mean, other * d + j)
							$d2 = $d2 + diff * diff
						}
						if $d2 < $best_d2 {
							$best_d2 = $d2
							$nearest = other
						}
					}
				}
				$nearest
			}
			(Found({ x: $best_x, x_ref: x_ref, p: $best_p }), r1)
		}
	}

	## Apply exact rank-1 Sherman-Morrison update to Sigma_z(x), and the matching update to the
	## residual variances of (x, p), for an in-flight job on (x, p, m).
	## Because Gaussian covariance updates do not depend on observed y, this prevents batch/concurrent
	## workers from redundantly hammering the same (variant, repo) pair!
	update_inflight_cov : Estimator, U64, U64, U64 -> Estimator
	update_inflight_cov = |est, x, p, m| {
		if x == 0 {
			est
		} else {
			d = est.latent_dim
			k_cnt = est.num_metrics
			cov_off = x * d * d
			p_cnt = est.num_repos
			var $z_cov = est.z_cov
			var $res_var = est.res_var

			for k in 0.U64..<k_cnt {
				f = Estimator.machine_factor(est.machine_arch, m, k)
				s = Math.get_f64(est.sigma_mk, m * k_cnt + k)
				s2 = (s * s).max(1.0e-6)

				# v = Sigma_z(x) * e_f, the column of the factor this metric observes
				var $v = List.with_capacity(d)
				for i in 0.U64..<d {
					$v = $v.append(Math.get_f64($z_cov, cov_off + i * d + f))
				}
				denom = s2 + Math.get_f64($v, f)
				for i in 0.U64..<d {
					vi = Math.get_f64($v, i)
					for j in 0.U64..<d {
						vj = Math.get_f64($v, j)
						idx = cov_off + i * d + j
						$z_cov = Math.add_at($z_cov, idx, -(vi * vj) / denom)
					}
				}
				ridx = (x * p_cnt + p) * k_cnt + k
				b = Math.get_f64($res_var, ridx)
				$res_var = Math.set_f64($res_var, ridx, b * s2 / (s2 + b))
			}

			{
				num_variants: est.num_variants,
				num_repos: est.num_repos,
				num_machines: est.num_machines,
				num_archs: est.num_archs,
				num_metrics: est.num_metrics,
				latent_dim: est.latent_dim,
				machine_arch: est.machine_arch,
				variant_parents: est.variant_parents,
				sigma_mk: est.sigma_mk,
				z_mean: est.z_mean,
				z_cov: $z_cov,
				z_chol: est.z_chol,
				res_mean: est.res_mean,
				res_var: $res_var,
				res_pred: est.res_pred,
			}
		}
	}

	## Greedy D-optimal probe selection (without replacement) on the estimated frontier:
	## picks num_probes distinct variants maximizing log det(lambda*I + sum z_x z_x^T).
	select_d_optimal_probes : List(F64), List(U64), U64, U64 -> List(U64)
	select_d_optimal_probes = |z_mean, candidates, d, num_probes| {
		var $p_inv = Math.zeros(d * d)
		for i in 0.U64..<d {
			$p_inv = Math.set_f64($p_inv, i * d + i, 100.0)
		}

		var $chosen = []
		for _ in 0.U64..<num_probes {
			var $best_x = 1.U64
			var $best_gain = -1.0
			for x in candidates {
				if x > 0 {
					var $already = False
					for cx in $chosen {
						if cx == x {
							$already = True
							break
						}
					}
					if !$already {
						var $gain = 0.0
						for i in 0.U64..<d {
							zi = Math.get_f64(z_mean, x * d + i)
							for j in 0.U64..<d {
								$gain = $gain + zi * Math.get_f64($p_inv, i * d + j) * Math.get_f64(z_mean, x * d + j)
							}
						}
						if $gain > $best_gain {
							$best_gain = $gain
							$best_x = x
						}
					}
				}
			}
			$chosen = $chosen.append($best_x)

			# Sherman-Morrison rank-1 update: P <- P - (P z)(P z)^T / (1 + z^T P z)
			var $pz = Math.zeros(d)
			for i in 0.U64..<d {
				var $s = 0.0
				for j in 0.U64..<d {
					$s = $s + Math.get_f64($p_inv, i * d + j) * Math.get_f64(z_mean, $best_x * d + j)
				}
				$pz = Math.set_f64($pz, i, $s)
			}
			denom = 1.0 + $best_gain
			for i in 0.U64..<d {
				pzi = Math.get_f64($pz, i)
				for j in 0.U64..<d {
					idx = i * d + j
					$p_inv = Math.add_at($p_inv, idx, -((pzi * Math.get_f64($pz, j)) / denom))
				}
			}
		}
		$chosen
	}
}
