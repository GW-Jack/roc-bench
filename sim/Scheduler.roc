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

	## Given an idle worker on machine m, select the (x, x_ref, repo p) job maximizing
	## expected manifold variance reduction + canary confirmation value per unit repo cost.
	select_job : Estimator, World, List(U64), List(F64), U64, U64, F64, Rng -> (Job, Rng)
	select_job = |est, w, active_variants, frontier_rel, m, cand_start, canary_beta, rng| {
		select_job_with_costs(est, w.repo_cost, active_variants, frontier_rel, m, cand_start, canary_beta, rng)
	}

	select_job_with_costs : Estimator, List(F64), List(U64), List(F64), U64, U64, F64, Rng -> (Job, Rng)
	select_job_with_costs = |est, repo_cost, active_variants, frontier_rel, m, cand_start, canary_beta, rng| {
		d = est.latent_dim
		p_cnt = est.num_repos
		m_cnt = est.num_machines
		k_cnt = est.num_metrics

		var $best_score = -1.0
		var $best_x = 1.U64
		var $best_p = 0.U64

		for x in active_variants {
			if x == 0 {
				# main is anchor, skip as primary target
			} else {
				q_x = Math.get_f64(frontier_rel, x)
				cov_off = x * d * d

				for p in 0.U64..<p_cnt {
					cost = Math.get_f64(repo_cost, p).max(0.25)

					# Exact Sherman-Morrison trace(Delta Sigma_z(x)) across all K metrics observed in one run
					var $trace_red = 0.0
					for k in 0.U64..<k_cnt {
						c = World.coord(p, m, k, m_cnt, k_cnt)
						w_off = c * d
						s = Math.get_f64(est.sigma_mk, m * k_cnt + k)
						s2 = (s * s).max(1.0e-6)

						# Compute v = Sigma_z(x) * w_c
						var $w_dot_v = 0.0
						var $v_norm2 = 0.0
						for i in 0.U64..<d {
							var $vi = 0.0
							for j in 0.U64..<d {
								$vi = $vi + Math.get_f64(est.z_cov, cov_off + i * d + j) * Math.get_f64(est.w_est, w_off + j)
							}
							wi = Math.get_f64(est.w_est, w_off + i)
							$w_dot_v = $w_dot_v + wi * $vi
							$v_norm2 = $v_norm2 + $vi * $vi
						}
						$trace_red = $trace_red + $v_norm2 / (s2 + $w_dot_v)
					}

					# Broad suite coverage first, then canary regression confirmation:
					# 1. Every unprobed (candidate PR, repo) gets first priority so no repo in the
					#    corpus is starved while repeating already-measured repos.
					# 2. Only positive regression residuals (rm > +0.07) trigger canary confirmation
					#    re-runs (never waste re-runs re-confirming a huge speedup before covering
					#    the rest of the suite).
					var $canary_bonus = 0.0
					if x >= cand_start and canary_beta > 0.0 {
						cnt = match est.obs_count_xp.get(x * p_cnt + p) {
							Ok(v) => v
							Err(_) => 0
						}
						if cnt == 0 {
							$canary_bonus = canary_beta * 0.030
						} else if cnt < 3 {
							var $max_pos_r = 0.0
							for k in 0.U64..<k_cnt {
								rm = Math.get_f64(est.res_mean, (x * p_cnt + p) * k_cnt + k)
								if rm > $max_pos_r {
									$max_pos_r = rm
								}
							}
							if $max_pos_r > 0.07 {
								$canary_bonus = canary_beta * 0.015
							}
						}
					}

					score = (q_x * $trace_red + $canary_bonus) / cost
					if score > $best_score {
						$best_score = score
						$best_x = x
						$best_p = p
					}
				}
			}
		}

		# Choose reference anchor: mostly main (0) for clean conditioning, occasionally a nearby frontier variant
		(u, r1) = Rng.next_f64(rng)
		x_ref = if u < 0.70 or $best_x >= cand_start {
			0.U64
		} else {
			# Nearest other active variant in estimated Z space (helps tighten local boundary differences)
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

		({ x: $best_x, x_ref: x_ref, p: $best_p }, r1)
	}

	## Apply exact rank-1 Sherman-Morrison update to Sigma_z(x) for an in-flight job on (x, p, m).
	## Because Gaussian covariance updates do not depend on observed y, this prevents batch/concurrent
	## workers from redundantly hammering the same (variant, repo) pair!
	update_inflight_cov : Estimator, U64, U64, U64 -> Estimator
	update_inflight_cov = |est, x, p, m| {
		if x == 0 {
			est
		} else {
			d = est.latent_dim
			m_cnt = est.num_machines
			k_cnt = est.num_metrics
			cov_off = x * d * d
			var $z_cov = est.z_cov

			for k in 0.U64..<k_cnt {
				c = World.coord(p, m, k, m_cnt, k_cnt)
				w_off = c * d
				s = Math.get_f64(est.sigma_mk, m * k_cnt + k)
				s2 = (s * s).max(1.0e-6)

				var $v = List.with_capacity(d)
				var $w_dot_v = 0.0
				for i in 0.U64..<d {
					var $vi = 0.0
					for j in 0.U64..<d {
						$vi = $vi + Math.get_f64($z_cov, cov_off + i * d + j) * Math.get_f64(est.w_est, w_off + j)
					}
					$v = $v.append($vi)
					$w_dot_v = $w_dot_v + Math.get_f64(est.w_est, w_off + i) * $vi
				}
				denom = s2 + $w_dot_v
				for i in 0.U64..<d {
					vi = Math.get_f64($v, i)
					for j in 0.U64..<d {
						vj = Math.get_f64($v, j)
						idx = cov_off + i * d + j
						$z_cov = Math.add_at($z_cov, idx, -(vi * vj) / denom)
					}
				}
			}

			# Also bump in-flight obs_count_xp so concurrent canary sweeps spread across repos
			p_cnt = est.num_repos
			xp_idx = x * p_cnt + p
			old_cnt = match est.obs_count_xp.get(xp_idx) {
				Ok(v) => v
				Err(_) => 0
			}
			new_cnt = match est.obs_count_xp.set(xp_idx, old_cnt + 1) {
				Ok(u) => u
				Err(_) => est.obs_count_xp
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
				w_est: est.w_est,
				z_mean: est.z_mean,
				z_cov: $z_cov,
				z_chol: est.z_chol,
				res_mean: est.res_mean,
				res_var: est.res_var,
				res_pred: est.res_pred,
				obs_count_xp: new_cnt,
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
