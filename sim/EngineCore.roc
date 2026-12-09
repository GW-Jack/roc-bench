import Math
import Rng
import World
import Estimator
import Manifold
import Scheduler
import Format

## Pure-Roc manifold engine shared identically by the native CLI binary and the Cloudflare Worker WASM bundle.
EngineCore :: [].{
	VariantRec : {
		id : U64,
		name : Str,
		kind : Str, # main | atomic | comp | pr | try
		trust : Str, # tier1 | tier2
		parents : List(U64),
		author : Str,
		scope : Str, # auto | monotone | boundary
	}

	RepoRec : {
		id : U64,
		name : Str,
		archetype : Str,
		vis : Str, # public | private
		cost : F64,
		has_c : Bool,
		owner_worker : Str,
	}

	WorkerRec : {
		id : U64,
		name : Str,
		arch : U64, # 0=arm64-macos, 1=x86_64-linux, 2=arm64-linux
		trust : Str, # public-signed | self-only | all-cloud-sandbox
		owner : Str,
	}

	LeaseRec : {
		x : U64,
		p : U64,
		m : U64,
	}

	CRefObs : {
		x : U64,
		p : U64,
		m : U64,
		y_rt : F64,
		y_rss : F64,
	}

	ObsMeta : {
		x : U64,
		x_ref : U64,
		p : U64,
		y_fe : F64,
		y_cg : F64,
		y_rt : F64,
		y_rss : F64,
		y_text : F64,
		same_code : Bool,
		y_bin_size : F64,
		y_compile_rss : F64,
		y_allocs : F64,
		y_alloc_bytes : F64,
		y_insns : F64,
		y_cycles : F64,
		se_cg : F64,
		se_rt : F64,
	}

	pad_right : Str, U64 -> Str
	pad_right = |s, width| {
		len = Str.count_utf8_bytes(s)
		if len >= width {
			s
		} else {
			Str.concat(s, Str.repeat(" ", width - len))
		}
	}

	## The change that the factors of variant `x` imply for metric `k` on machine `m`, averaged
	## over the repos, with its posterior standard deviation.
	##
	## A factor is a latent bottleneck and not a metric. Every metric loads on several factors,
	## so a large move in one factor is offset in the others to match metrics that did not
	## move. The factors serve the geometry; this is the number to hold against a measurement.
	metric_effect : Estimator, U64, U64, U64 -> { mean : F64, std : F64 }
	metric_effect = |est, x, m, k| {
		d = est.latent_dim
		repos = est.num_repos.to_f64()
		var $w = Math.zeros(d)
		for p in 0.U64..<est.num_repos {
			c = World.coord(p, m, k, est.num_machines, est.num_metrics)
			for j in 0.U64..<d {
				$w = Math.add_at($w, j, Math.get_f64(est.w_est, c * d + j) / repos)
			}
		}
		var $variance = 0.0
		for i in 0.U64..<d {
			for j in 0.U64..<d {
				$variance = $variance + Math.get_f64($w, i) * Math.get_f64(est.z_cov, x * d * d + i * d + j) * Math.get_f64($w, j)
			}
		}
		{ mean: Math.dot($w, 0, est.z_mean, x * d, d), std: $variance.max(0.0).sqrt() }
	}

	RegimeInfo : {
		code : U64, # 0=BOUNDARY, 1=MONOTONE, 2=COMPILE_ONLY
		label : Str,
		detail : Str,
	}

	classify_variant_regime : U64, Str, List(ObsMeta) -> RegimeInfo
	classify_variant_regime = |vid, scope, meta_list| {
		var $n_runs = 0.U64
		var $all_same = True
		var $max_text = -1.0e9
		var $sum_fe = 0.0
		var $sum_cg = 0.0
		var $sum_rss = 0.0
		var $has_pos_rt = False
		var $has_neg_rt = False

		for om in meta_list {
			if om.x == vid and om.x_ref != vid {
				$n_runs = $n_runs + 1
				if !om.same_code {
					$all_same = False
				}
				if om.y_text > $max_text {
					$max_text = om.y_text
				}
				$sum_fe = $sum_fe + om.y_fe
				$sum_cg = $sum_cg + om.y_cg
				$sum_rss = $sum_rss + om.y_rss
				if om.y_rt > 0.015 {
					$has_pos_rt = True
				}
				if om.y_rt < -0.015 {
					$has_neg_rt = True
				}
			}
		}

		if $n_runs == 0 {
			{ code: 0, label: "BOUNDARY", detail: "no paired runs yet (scope=${scope}, default wide sigma_a=16.0%)" }
		} else if $all_same {
			{ code: 2, label: "COMPILE_ONLY", detail: "identical .text BLAKE3 -> runtime & RSS provably 0 (Stage 0)" }
		} else if scope == "boundary" {
			{
				code: 0,
				label: "BOUNDARY",
				detail: "compiler scope=boundary (backend/inliner/allocator) -> wide cross-arch sigma_a=16.0% (Stage 2 manifold)",
			}
		} else {
			nf = $n_runs.to_f64()
			mean_rss = $sum_rss / nf
			text_grew = $max_text > 0.005
			rss_grew = mean_rss > 0.010
			mixed_signs = $has_pos_rt and $has_neg_rt

			# Only hand-offs into opaque OS/hardware layers widen cross-arch runtime uncertainty:
			# compiler-layer scope=boundary, .text growth (icache/reg pressure), RSS growth (OS allocator/VM),
			# or split per-repo runtime signs. Compile-time cost is priced continuously by the --opt=speed cone.
			if $n_runs >= 2 and !text_grew and !rss_grew and !mixed_signs {
				{
					code: 1,
					label: "MONOTONE",
					detail: "scope=${scope}, code_size ${Math.fmt_pct($max_text)}, rss ${Math.fmt_pct(mean_rss)}, concordant repos -> tight sigma_a=3.0% (Stage 1)",
				}
			} else {
				reason = if text_grew {
					"code_size grew (${Math.fmt_pct($max_text)})"
				} else if rss_grew {
					"rss grew (${Math.fmt_pct(mean_rss)})"
				} else if mixed_signs {
					"mixed per-repo runtime signs"
				} else {
					"awaiting >=2 concordant runs"
				}
				{
					code: 0,
					label: "BOUNDARY",
					detail: "${reason} -> wide cross-arch sigma_a=16.0% (Stage 2 manifold)",
				}
			}
		}
	}

	EventRec : {
		ts : Str,
		kind : Str,
		msg : Str,
	}

	parse_u64 : Str, U64 -> U64
	parse_u64 = |s, default| {
		match U64.from_str(s.trim()) {
			Ok(v) => v
			Err(_) => default
		}
	}

	parse_f64 : Str, F64 -> F64
	parse_f64 = |s, default| {
		match F64.from_str(s.trim()) {
			Ok(v) => v
			Err(_) => default
		}
	}

	field_at : List(Str), U64, Str -> Str
	field_at = |parts, idx, default| {
		match parts.get(idx) {
			Ok(v) => v.trim()
			Err(_) => default
		}
	}

	parse_u64_csv : Str -> List(U64)
	parse_u64_csv = |s| {
		trimmed = s.trim()
		if trimmed.is_empty() or trimmed == "-" {
			[]
		} else {
			var $out = []
			for tok in trimmed.split_on(",") {
				match U64.from_str(tok.trim()) {
					Ok(v) => {
						$out = $out.append(v)
					}
					Err(_) => {}
				}
			}
			$out
		}
	}

	approx_norm_cdf : F64 -> F64
	approx_norm_cdf = |z| 1.0 / (1.0 + Math.exp(-1.702 * z))

	axis_fill_against : F64, F64, F64 -> F64
	axis_fill_against = |cur_log_vs_c, launch_log_vs_c, target_log_vs_c| {
		gap0 = (launch_log_vs_c - target_log_vs_c).max(0.05)
		cur_gap = cur_log_vs_c - target_log_vs_c
		if cur_gap <= 0.0 {
			1.0
		} else {
			(1.0 - cur_gap / gap0).max(0.0).min(1.0)
		}
	}

	vname : List(VariantRec), U64 -> Str
	vname = |variants, id| {
		match variants.get(id) {
			Ok(v) => v.name
			Err(_) => "v${id.to_str()}"
		}
	}

	rname : List(RepoRec), U64 -> Str
	rname = |repos, id| {
		match repos.get(id) {
			Ok(r) => r.name
			Err(_) => "repo-${id.to_str()}"
		}
	}

	wname : List(WorkerRec), U64 -> Str
	wname = |workers, id| {
		match workers.get(id) {
			Ok(w) => w.name
			Err(_) => "worker-${id.to_str()}"
		}
	}

	EngineOutput : { lines : List(Str), exit_code : U64 }

	run : Str -> EngineOutput
	run = |payload| {
		# 1. Read bespoke line-record state from stdin until END
		var $cmd = "gaps"
		var $arg1 = ""
		var $arg2 = ""
		var $ms_id = "beat-idiomatic-c"
		var $ms_title = "Beat Idiomatic C Across the Board"
		var $ms_target_ratio = 1.00 # <= 1.00x C
		var $variants = []
		var $repos = []
		var $workers = []
		var $leases = []
		var $obs = []
		var $obs_meta = []
		var $c_obs = []
		var $events = []

		for raw_chunk in payload.split_on("\n") {
			chunk = raw_chunk.trim()
			if !chunk.is_empty() and chunk != "END" {
				for raw_rec in chunk.split_on(";;") {
					line = raw_rec.trim()
					if !line.is_empty() {
						parts = line.split_on("|")
						tag = field_at(parts, 0, "")

						if tag == "CMD" {
							$cmd = field_at(parts, 1, "gaps").with_ascii_lowercased()
							$arg1 = field_at(parts, 2, "")
							$arg2 = field_at(parts, 3, "")
						} else if tag == "MILESTONE" {
							$ms_id = field_at(parts, 1, "beat-idiomatic-c")
							$ms_title = field_at(parts, 2, "Beat Idiomatic C Across the Board")
							$ms_target_ratio = parse_f64(field_at(parts, 3, "1.0"), 1.0)
						} else if tag == "VARIANT" {
							$variants = $variants.append({
								id: parse_u64(field_at(parts, 1, "0"), $variants.len()),
								name: field_at(parts, 2, "v"),
								kind: field_at(parts, 3, "pr"),
								trust: field_at(parts, 4, "tier2"),
								parents: parse_u64_csv(field_at(parts, 5, "")),
								author: field_at(parts, 6, "unknown"),
								scope: field_at(parts, 7, "auto"),
							})
						} else if tag == "REPO" {
							$repos = $repos.append({
								id: parse_u64(field_at(parts, 1, "0"), $repos.len()),
								name: field_at(parts, 2, "repo"),
								archetype: field_at(parts, 3, "general"),
								vis: field_at(parts, 4, "public"),
								cost: parse_f64(field_at(parts, 5, "1.0"), 1.0).max(0.25),
								has_c: field_at(parts, 6, "0") == "1",
								owner_worker: field_at(parts, 7, ""),
							})
						} else if tag == "WORKER" {
							$workers = $workers.append({
								id: parse_u64(field_at(parts, 1, "0"), $workers.len()),
								name: field_at(parts, 2, "worker"),
								arch: parse_u64(field_at(parts, 3, "0"), 0),
								trust: field_at(parts, 4, "public-signed"),
								owner: field_at(parts, 5, ""),
							})
						} else if tag == "LEASE" {
							$leases = $leases.append({
								x: parse_u64(field_at(parts, 1, "0"), 0),
								p: parse_u64(field_at(parts, 2, "0"), 0),
								m: parse_u64(field_at(parts, 3, "0"), 0),
							})
						} else if tag == "OBS" {
							x = parse_u64(field_at(parts, 1, "0"), 0)
							x_ref = parse_u64(field_at(parts, 2, "0"), 0)
							p = parse_u64(field_at(parts, 3, "0"), 0)
							m = parse_u64(field_at(parts, 4, "0"), 0)
							y0 = parse_f64(field_at(parts, 5, "0.0"), 0.0)
							y1 = parse_f64(field_at(parts, 6, "0.0"), 0.0)
							y2 = parse_f64(field_at(parts, 7, "0.0"), 0.0)
							y3 = parse_f64(field_at(parts, 8, "0.0"), 0.0)
							is_c = field_at(parts, 9, "0") == "1"
							y_text = parse_f64(field_at(parts, 10, "0.0"), 0.0)
							same_code = field_at(parts, 11, "0") == "1"
							y_bin = parse_f64(field_at(parts, 12, "0.0"), 0.0)
							y_crss = parse_f64(field_at(parts, 13, "0.0"), 0.0)
							y_allocs = parse_f64(field_at(parts, 14, "0.0"), 0.0)
							y_abytes = parse_f64(field_at(parts, 15, "0.0"), 0.0)
							y_insns = parse_f64(field_at(parts, 16, "0.0"), 0.0)
							y_cycles = parse_f64(field_at(parts, 17, "0.0"), 0.0)
							# A coordinator that does not record the spread of a job's pairs sends none.
							s0 = parse_f64(field_at(parts, 18, "0.0"), 0.0).max(0.0)
							s1 = parse_f64(field_at(parts, 19, "0.0"), 0.0).max(0.0)
							s2 = parse_f64(field_at(parts, 20, "0.0"), 0.0).max(0.0)
							s3 = parse_f64(field_at(parts, 21, "0.0"), 0.0).max(0.0)
							if is_c {
								$c_obs = $c_obs.append({ x: x, p: p, m: m, y_rt: y2, y_rss: y3 })
							} else {
								$obs = $obs.append({ x: x, x_ref: x_ref, p: p, m: m, y0: y0, y1: y1, y2: y2, y3: y3, s0: s0, s1: s1, s2: s2, s3: s3 })
								$obs_meta = $obs_meta.append({
									x: x,
									x_ref: x_ref,
									p: p,
									y_fe: y0,
									y_cg: y1,
									y_rt: y2,
									y_rss: y3,
									y_text: y_text,
									same_code: same_code,
									y_bin_size: y_bin,
									y_compile_rss: y_crss,
									y_allocs: y_allocs,
									y_alloc_bytes: y_abytes,
									y_insns: y_insns,
									y_cycles: y_cycles,
									se_cg: s1,
									se_rt: s2,
								})
							}
						} else if tag == "EVENT" {
							$events = $events.append({
								ts: field_at(parts, 1, ""),
								kind: field_at(parts, 2, "INFO"),
								msg: field_at(parts, 3, ""),
							})
						}
					}
				}
			}
		}

		# Ensure minimal safe dimensions (at least 1 variant main, 1 repo placeholder, 1 worker placeholder)
		if $variants.len() == 0 {
			$variants = [{ id: 0, name: "main", kind: "main", trust: "tier2", parents: [], author: "roc", scope: "auto" }]
		}
		if $repos.len() == 0 {
			$repos = [{ id: 0, name: "(none)", archetype: "general", vis: "public", cost: 1.0, has_c: False, owner_worker: "" }]
		}
		if $workers.len() == 0 {
			$workers = [{ id: 0, name: "(none)", arch: 0, trust: "public-signed", owner: "" }]
		}

		n = $variants.len()
		p_cnt = $repos.len()
		m_cnt = $workers.len()
		a_cnt = 3.U64
		k_cnt = 4.U64
		d = 5.U64
		utopia = -0.35
		ref_pt = 0.25

		var $machine_arch = List.with_capacity(m_cnt)
		for wk in $workers {
			$machine_arch = $machine_arch.append(wk.arch)
		}
		var $variant_parents = List.with_capacity(n)
		var $base_set = []
		var $cand_set = []
		for v in $variants {
			$variant_parents = $variant_parents.append(v.parents)
			if v.kind == "pr" or v.kind == "try" {
				$cand_set = $cand_set.append(v.id)
			} else {
				$base_set = $base_set.append(v.id)
			}
		}
		if $base_set.len() == 0 {
			$base_set = [0]
		}

		var $repo_cost = List.with_capacity(p_cnt)
		for r in $repos {
			$repo_cost = $repo_cost.append(r.cost)
		}

		# Count observations per worker and A/A observations per worker
		var $obs_per_m = List.with_capacity(m_cnt)
		var $aa_per_m = List.with_capacity(m_cnt)
		for _ in 0.U64..<m_cnt {
			$obs_per_m = $obs_per_m.append(0.U64)
			$aa_per_m = $aa_per_m.append(0.U64)
		}
		for o in $obs {
			if o.m < m_cnt {
				oc = match $obs_per_m.get(o.m) {
					Ok(v) => v
					Err(_) => 0
				}
				$obs_per_m = match $obs_per_m.set(o.m, oc + 1) {
					Ok(u) => u
					Err(_) => $obs_per_m
				}
				if o.x == o.x_ref {
					ac = match $aa_per_m.get(o.m) {
						Ok(v) => v
						Err(_) => 0
					}
					$aa_per_m = match $aa_per_m.set(o.m, ac + 1) {
						Ok(u) => u
						Err(_) => $aa_per_m
					}
				}
			}
		}
		for co in $c_obs {
			if co.m < m_cnt {
				oc = match $obs_per_m.get(co.m) {
					Ok(v) => v
					Err(_) => 0
				}
				$obs_per_m = match $obs_per_m.set(co.m, oc + 1) {
					Ok(u) => u
					Err(_) => $obs_per_m
				}
			}
		}

		# 2. Classify each variant's deterministic regime (Stage 0/1/2) & fit the Hierarchical Conic Estimator!
		var $regime_infos = List.with_capacity(n)
		var $regime_codes = List.with_capacity(n)
		for vid in 0.U64..<n {
			v_scope = match $variants.get(vid) {
				Ok(v) => v.scope
				Err(_) => "auto"
			}
			ri = if vid == 0 {
				{ code: 0, label: "ANCHOR", detail: "baseline main" }
			} else {
				classify_variant_regime(vid, v_scope, $obs_meta)
			}
			$regime_infos = $regime_infos.append(ri)
			$regime_codes = $regime_codes.append(ri.code)
		}
		est_init = Estimator.init_dynamic(n, p_cnt, m_cnt, a_cnt, k_cnt, d, $machine_arch, $variant_parents)
		est = Estimator.fit_with_regimes(est_init, $obs, $regime_codes)

		# 3. Compute real per-repo and per-arch Idiomatic C baseline offsets from c_obs
		# Track measured log(Roc(main) / C) per repo (and per arch)
		var $c_rt_sum_p = Math.zeros(p_cnt)
		var $c_rss_sum_p = Math.zeros(p_cnt)
		var $c_cnt_p = Math.zeros(p_cnt)
		var $c_rt_sum_a = Math.zeros(a_cnt)
		var $c_cnt_a = Math.zeros(a_cnt)
		var $c_rss_sum_all = 0.0
		var $c_cnt_all = 0.0

		for co in $c_obs {
			if co.p < p_cnt and co.m < m_cnt {
				# Adjust if measured on variant x != main: log(main/C) = log(x/C) - f(x)
				c_rt = World.coord(co.p, co.m, 2, m_cnt, k_cnt)
				c_rss = World.coord(co.p, co.m, 3, m_cnt, k_cnt)
				fx_rt = if co.x == 0 { 0.0 } else { Math.dot(est.w_est, c_rt * d, est.z_mean, co.x * d, d) }
				fx_rss = if co.x == 0 { 0.0 } else { Math.dot(est.w_est, c_rss * d, est.z_mean, co.x * d, d) }
				main_rt = co.y_rt - fx_rt
				main_rss = co.y_rss - fx_rss

				$c_rt_sum_p = Math.add_at($c_rt_sum_p, co.p, main_rt)
				$c_rss_sum_p = Math.add_at($c_rss_sum_p, co.p, main_rss)
				$c_cnt_p = Math.add_at($c_cnt_p, co.p, 1.0)

				arch = match $machine_arch.get(co.m) {
					Ok(a) => a
					Err(_) => 0
				}
				$c_rt_sum_a = Math.add_at($c_rt_sum_a, arch, main_rt)
				$c_cnt_a = Math.add_at($c_cnt_a, arch, 1.0)
				$c_rss_sum_all = $c_rss_sum_all + main_rss
				$c_cnt_all = $c_cnt_all + 1.0
			}
		}

		global_c_rt = if $c_cnt_all > 0.0 {
			(Math.get_f64($c_rt_sum_a, 0) + Math.get_f64($c_rt_sum_a, 1) + Math.get_f64($c_rt_sum_a, 2)) / $c_cnt_all
		} else {
			0.15
		}
		global_c_rss = if $c_cnt_all > 0.0 { $c_rss_sum_all / $c_cnt_all } else { 0.14 }

		# Build manifold structures:
		# - pref_grid: full 5D simplex for general `ask` / `profiles` queries
		# - speed_cone: bounded --opt=speed preference cone (compile weight in [4%, 20%], >=4:1 exchange rate)
		# - compile_cone: Stage 0 COMPILE_ONLY preference cone (96% weight on frontend_ct + codegen_ct)
		pref_grid = Manifold.build_pref_grid(d)
		num_prefs = pref_grid.len() // d
		speed_cone = Manifold.build_speed_cone(d)
		num_speed_prefs = speed_cone.len() // d
		compile_cone = Manifold.build_compile_cone(d)
		num_compile_prefs = compile_cone.len() // d
		h_count = 1200.U64
		hv_pts = Manifold.build_hv_points(h_count, d, utopia, ref_pt)
		seed = 20261204 + $obs.len() * 131 + $c_obs.len() * 17 + $variants.len() * 7
		(draws, rng_post) = Manifold.sample_z_draws(est, Rng.from_seed(seed), 32)

		# 4. Dispatch command
		if $cmd == "next-job" {
			wk_id = parse_u64($arg1, 0)
			wk = match $workers.get(wk_id) {
				Ok(w) => w
				Err(_) => { id: 0, name: "worker-0", arch: 0, trust: "public-signed", owner: "" }
			}

			# Step A: Check if worker needs A/A noise calibration (first 3 runs or every 15th run)
			aa_done = match $aa_per_m.get(wk_id) {
				Ok(v) => v
				Err(_) => 0
			}
			tot_done = match $obs_per_m.get(wk_id) {
				Ok(v) => v
				Err(_) => 0
			}
			if aa_done < 3 or (tot_done > 0 and tot_done % 15 == 0) {
				# Pick first eligible public repo for A/A calibration
				var $aa_p = 0.U64
				for r in $repos {
					if r.vis == "public" or r.owner_worker == wk.name {
						$aa_p = r.id
						break
					}
				}
				{ lines: ["JOB|0|0|${$aa_p.to_str()}|1|0|aa_calibration"], exit_code: 0 }
			} else {
				# Step B: Check if any C-baselined repo lacks a Roc-vs-C anchor measurement on this arch
				var $need_c_repo = 999999.U64
				for r in $repos {
					if r.has_c and (r.vis == "public" or r.owner_worker == wk.name) {
						var $has_on_arch = False
						for co in $c_obs {
							co_arch = match $machine_arch.get(co.m) {
								Ok(a) => a
								Err(_) => 0
							}
							if co.p == r.id and co_arch == wk.arch {
								$has_on_arch = True
								break
							}
						}
						# Also skip if already leased
						var $leased = False
						for l in $leases {
							if l.x == 0 and l.p == r.id and l.m == wk_id {
								$leased = True
								break
							}
						}
						if !$has_on_arch and !$leased {
							$need_c_repo = r.id
							break
						}
					}
				}
				if $need_c_repo < p_cnt {
					{ lines: ["JOB|0|0|${$need_c_repo.to_str()}|0|1|c_baseline_anchor"], exit_code: 0 }
				} else {
					# Step C: Filter eligible variants by two-tier trust policy!
					# Tier 1 (`try` / untrusted) -> ONLY `all-cloud-sandbox` or `self-only` matching author!
					# Tier 2 (`main`, `atomic`, `comp`, vetted `pr`) -> all workers!
					var $elig = []
					for v in $variants {
						if v.id > 0 {
							allowed = if v.trust == "tier2" {
								True
							} else if wk.trust == "all-cloud-sandbox" {
								True
							} else if wk.trust == "self-only" and (wk.owner.is_empty() or wk.owner == v.author) {
								True
							} else {
								False
							}
							if allowed {
								$elig = $elig.append(v.id)
							}
						}
					}

					if $elig.len() == 0 {
						{ lines: ["IDLE|no_eligible_variants_for_trust_${wk.trust}"], exit_code: 0 }
					} else {
						# Apply exact in-flight Sherman-Morrison covariance updates for all active leases!
						var $est_inflight = est
						for l in $leases {
							if l.x < n and l.p < p_cnt and l.m < m_cnt {
								$est_inflight = Scheduler.update_inflight_cov($est_inflight, l.x, l.p, l.m)
							}
						}

						# Compute frontier relevance (boost open PRs/try candidates!)
						rel_base = Manifold.frontier_relevance(draws, 32, n, $base_set, d, pref_grid, num_prefs, utopia)
						var $rel = rel_base
						for c in $cand_set {
							$rel = Math.set_f64($rel, c, 1.25)
						}

						# Build per-repo cost list penalizing private repos not owned by this worker
						var $adj_cost = List.with_capacity(p_cnt)
						for r in $repos {
							c_val = if r.vis == "private" and r.owner_worker != wk.name {
								1.0e9
							} else {
								r.cost
							}
							$adj_cost = $adj_cost.append(c_val)
						}

						cand_start = if $cand_set.len() > 0 {
							match $cand_set.get(0) {
								Ok(v) => v
								Err(_) => n
							}
						} else {
							n
						}
						(job, _) = Scheduler.select_job_with_costs($est_inflight, $adj_cost, $elig, $rel, wk_id, cand_start, 1.0, rng_post)
						{ lines: ["JOB|${job.x.to_str()}|${job.x_ref.to_str()}|${job.p.to_str()}|0|0|active_manifold_voi"], exit_code: 0 }
					}
				}
			}
		} else if $cmd == "cold-start" {
			est_front = Manifold.pareto_indices(est.z_mean, $base_set, d)
			num_probes = (d + 2).min(if est_front.len() > 1 { est_front.len() - 1 } else { 1 })
			probes = Scheduler.select_d_optimal_probes(est.z_mean, est_front, d, num_probes)
			var $csv = ""
			for i in 0.U64..<probes.len() {
				px = match probes.get(i) {
					Ok(v) => v
					Err(_) => 0
				}
				$csv = if i == 0 { px.to_str() } else { "${$csv},${px.to_str()}" }
			}
			{ lines: ["PROBES|${$csv}"], exit_code: 0 }
		} else {
			# Precompute candidate classifications & real milestone metrics for all query/snapshot commands
			var $cand_reps = []
			for c in $cand_set {
				rc = match $regime_codes.get(c) {
					Ok(code) => code
					Err(_) => 0
				}
				(cg, cnp) = if rc == 2 { (compile_cone, num_compile_prefs) } else { (speed_cone, num_speed_prefs) }
				rep = Manifold.classify_pr(est, c, $base_set, draws, 32, cg, cnp, hv_pts, h_count, utopia)
				$cand_reps = $cand_reps.append(rep)
			}

			# Pick best frontier variant across open candidates for ghost preview
			var $best_prev = 0.U64
			var $best_prev_rt = 0.0
			for c in $cand_set {
				rt = 0.4 * Math.get_f64(est.z_mean, c * d + 2)
					+ 0.4 * Math.get_f64(est.z_mean, c * d + 3)
					+ 0.2 * Math.get_f64(est.z_mean, c * d + 4)
				if rt < $best_prev_rt {
					$best_prev_rt = rt
					$best_prev = c
				}
			}

			# Compute corpus mean runtime loading for Novelty Score
			var $mean_w = Math.zeros(d)
			for p in 0.U64..<p_cnt {
				c_rt = World.coord(p, 0, 2, m_cnt, k_cnt)
				for j in 0.U64..<d {
					$mean_w = Math.add_at($mean_w, j, Math.get_f64(est.w_est, c_rt * d + j) / p_cnt.to_f64())
				}
			}

			target_log = Math.ln($ms_target_ratio.max(0.1))

			# Per-axis real C ratios (using real measured c_obs where present, fallback to global_c_rt)
			arch0_c = if Math.get_f64($c_cnt_a, 0) > 0.0 { Math.get_f64($c_rt_sum_a, 0) / Math.get_f64($c_cnt_a, 0) } else { global_c_rt }
			arch1_c = if Math.get_f64($c_cnt_a, 1) > 0.0 { Math.get_f64($c_rt_sum_a, 1) / Math.get_f64($c_cnt_a, 1) } else { global_c_rt }
			arch2_c = if Math.get_f64($c_cnt_a, 2) > 0.0 { Math.get_f64($c_rt_sum_a, 2) / Math.get_f64($c_cnt_a, 2) } else { global_c_rt }
			mem_c = global_c_rss

			# Launch baseline reference gap (+0.20 log-ratio above target so bar moves smoothly even when already beating C!)
			launch0 = arch0_c.max(target_log + 0.15)
			launch1 = arch1_c.max(target_log + 0.18)
			launch2 = arch2_c.max(target_log + 0.16)
			launch_mem = mem_c.max(target_log + 0.15)

			# Per-repo telemetry (using FULL model prediction W*z + res_mean, and tracking C-baselined repos cleanly)
			var $repo_rows = []
			var $beats_main_cnt = 0.U64
			var $beats_prev_cnt = 0.U64
			var $c_repos_cnt = 0.U64
			var $sum_cov_main = 0.0
			var $sum_cov_prev = 0.0
			var $cert_cnt = 0.U64
			var $sum_prev_rt_delta = 0.0
			var $sum_prev_rss_delta = 0.0

			for r in $repos {
				cnt_p = Math.get_f64($c_cnt_p, r.id)
				log_main_p = if cnt_p > 0.0 { Math.get_f64($c_rt_sum_p, r.id) / cnt_p } else { global_c_rt }
				c_rt = World.coord(r.id, 0, 2, m_cnt, k_cnt)
				c_rss = World.coord(r.id, 0, 3, m_cnt, k_cnt)
				prev_rt_pred = if $best_prev > 0 {
					(Math.dot(est.w_est, c_rt * d, est.z_mean, $best_prev * d, d)
						+ Math.get_f64(est.res_mean, ($best_prev * p_cnt + r.id) * k_cnt + 2)).min(0.0)
				} else {
					0.0
				}
				prev_rss_pred = if $best_prev > 0 {
					(Math.dot(est.w_est, c_rss * d, est.z_mean, $best_prev * d, d)
						+ Math.get_f64(est.res_mean, ($best_prev * p_cnt + r.id) * k_cnt + 3)).min(0.0)
				} else {
					0.0
				}
				log_prev_p = log_main_p + prev_rt_pred

				std_p = if cnt_p > 0.0 { 0.025 / cnt_p.sqrt() } else { 0.06 }
				p_beats_m = if r.has_c { approx_norm_cdf((target_log - log_main_p) / std_p) } else { 0.0 }
				p_beats_p = if r.has_c { approx_norm_cdf((target_log - log_prev_p) / std_p) } else { 0.0 }
				bm = r.has_c and log_main_p <= target_log
				bp = r.has_c and log_prev_p <= target_log
				if r.has_c {
					$c_repos_cnt = $c_repos_cnt + 1
					$sum_cov_main = $sum_cov_main + p_beats_m
					$sum_cov_prev = $sum_cov_prev + p_beats_p
					$sum_prev_rt_delta = $sum_prev_rt_delta + prev_rt_pred
					$sum_prev_rss_delta = $sum_prev_rss_delta + prev_rss_pred
					if bm {
						$beats_main_cnt = $beats_main_cnt + 1
					}
					if bp {
						$beats_prev_cnt = $beats_prev_cnt + 1
					}
				}
				if cnt_p > 0.0 {
					$cert_cnt = $cert_cnt + 1
				}

				# Check canary catch across candidate PRs
				var $caught = False
				var $cinfo = "none"
				for cx in $cand_set {
					for k in 0.U64..<k_cnt {
						cl = Manifold.cell(est, cx, r.id, k)
						if Manifold.is_canary(cl) {
							$caught = True
							$cinfo = "caught ${Math.fmt_pct(cl.total)} on ${vname($variants, cx)} (z=${Math.fmt3(cl.zscore)})"
						}
					}
				}

				var $w_rt = List.with_capacity(d)
				var $nov_sq = 0.0
				for j in 0.U64..<d {
					wj = Math.get_f64(est.w_est, c_rt * d + j)
					$w_rt = $w_rt.append(wj)
					dn = wj - Math.get_f64($mean_w, j)
					$nov_sq = $nov_sq + dn * dn
				}
				nov = ($nov_sq.sqrt() * 2.5 + (if $caught { 0.45 } else { 0.0 }) + (if r.vis == "private" { 0.15 } else { 0.0 }) + (if r.has_c { 0.10 } else { 0.0 })).min(0.99).max(0.20)

				$repo_rows = $repo_rows.append({
					id: r.id,
					name: r.name,
					archetype: r.archetype,
					vis: r.vis,
					has_c: r.has_c,
					main_vs_c: Math.exp(log_main_p),
					prev_vs_c: Math.exp(log_prev_p),
					beats_prob: p_beats_m,
					beats_c: bm,
					novelty: nov,
					canary: $caught,
					canary_info: $cinfo,
					w_rt: $w_rt,
				})
			}

			# Update axis previews using full per-repo W*z + res_mean geomean across C-baselined repos
			c_denom = if $c_repos_cnt > 0 { $c_repos_cnt.to_f64() } else { 1.0 }
			mean_rt_delta = if $c_repos_cnt > 0 { $sum_prev_rt_delta / c_denom } else { Math.get_f64(est.z_mean, $best_prev * d + 2).min(0.0) }
			mean_rss_delta = if $c_repos_cnt > 0 { $sum_prev_rss_delta / c_denom } else { Math.get_f64(est.z_mean, $best_prev * d + 4).min(0.0) }
			prev0_full = arch0_c + mean_rt_delta.min(Math.get_f64(est.z_mean, $best_prev * d + 2).min(0.0))
			prev1_full = arch1_c + Math.get_f64(est.z_mean, $best_prev * d + 3).min(0.0)
			prev2_full = arch2_c + mean_rt_delta.min(0.0)
			prev_mem_full = mem_c + mean_rss_delta.min(Math.get_f64(est.z_mean, $best_prev * d + 4).min(0.0))

			ax_rows_full = [
				{ name: "ARM64 Mac Runtime", launch: Math.exp(launch0), main: Math.exp(arch0_c), prev: Math.exp(prev0_full), solid: axis_fill_against(arch0_c, launch0, target_log), ghost: axis_fill_against(prev0_full, launch0, target_log) },
				{ name: "x86-64 Linux Runtime", launch: Math.exp(launch1), main: Math.exp(arch1_c), prev: Math.exp(prev1_full), solid: axis_fill_against(arch1_c, launch1, target_log), ghost: axis_fill_against(prev1_full, launch1, target_log) },
				{ name: "ARM64 Server Runtime", launch: Math.exp(launch2), main: Math.exp(arch2_c), prev: Math.exp(prev2_full), solid: axis_fill_against(arch2_c, launch2, target_log), ghost: axis_fill_against(prev2_full, launch2, target_log) },
				{ name: "Peak Memory / ARC", launch: Math.exp(launch_mem), main: Math.exp(mem_c), prev: Math.exp(prev_mem_full), solid: axis_fill_against(mem_c, launch_mem, target_log), ghost: axis_fill_against(prev_mem_full, launch_mem, target_log) },
			]

			var $ax_s_sum = 0.0
			var $ax_g_sum = 0.0
			for ax in ax_rows_full {
				$ax_s_sum = $ax_s_sum + ax.solid
				$ax_g_sum = $ax_g_sum + ax.ghost
			}
			solid_fill = (0.60 * ($ax_s_sum / 4.0) + 0.40 * ($sum_cov_main / c_denom)).max(0.0).min(1.0)
			ghost_fill = (0.60 * ($ax_g_sum / 4.0) + 0.40 * ($sum_cov_prev / c_denom)).max(solid_fill).min(1.0)
			cert_pct = ($cert_cnt.to_f64() / p_cnt.to_f64()).max(0.0).min(1.0)

			var $all_variants = []
			for v in $variants {
				$all_variants = $all_variants.append(v.id)
			}

			if $cmd == "gaps" {
				q_dev = Manifold.query_manifold(est.z_mean, $all_variants, d, [0.45, 0.45, 0.04, 0.03, 0.03], utopia)
				q_arm = Manifold.query_manifold(est.z_mean, $all_variants, d, [0.04, 0.04, 0.52, 0.05, 0.35], utopia)
				q_x86 = Manifold.query_manifold(est.z_mean, $all_variants, d, [0.04, 0.04, 0.05, 0.55, 0.32], utopia)

				var $lines = [
					"MILESTONE:    ${$ms_title} (${$ms_id}, target <= ${Format.fmt2($ms_target_ratio)}x C)",
					"PROGRESS:     ${Format.bar(solid_fill, 24)} ${Format.fmt1_pct_unsigned(solid_fill)} solid (main)  |  ${Format.fmt1_pct_unsigned(ghost_fill)} w/ open PRs",
					"BEATING C:    ${$beats_main_cnt.to_str()}/${$c_repos_cnt.to_str()} C-baselined repos on main  (${$beats_prev_cnt.to_str()}/${$c_repos_cnt.to_str()} w/ open PRs)  |  C-baseline coverage: ${Format.fmt1_pct_unsigned(cert_pct)}",
					"DATA:         ${$obs.len().to_str()} paired Roc runs, ${$c_obs.len().to_str()} Roc-vs-C anchor runs, ${$workers.len().to_str()} workers, ${$variants.len().to_str()} variants",
					"",
					"AXIS PROGRESS VS IDIOMATIC C:",
				]
				for ax in ax_rows_full {
					st = if ax.main <= $ms_target_ratio { "BEATS TARGET" } else { "gap ${Format.fmt2(ax.main - $ms_target_ratio)}x" }
					$lines = $lines.append("  ${pad_right(ax.name, 22)} ${Format.fmt2(ax.main)}x C  (preview ${Format.fmt2(ax.prev)}x C)  ${Format.bar(ax.solid, 16)} ${Format.fmt1_pct_unsigned(ax.solid)}  [${st}]")
				}
				$lines = $lines.append("")
				$lines = $lines.append("HIGHEST REGRET ON MAIN (relative to estimated manifold M̂):")
				$lines = $lines.append("  1. x86-server    regret ${Math.fmt3(q_x86.main_regret)}  opt=${vname($variants, q_x86.optimal_variant)}  local d(rt)/d(ct)=${Math.fmt3(q_x86.ct_to_rt_exchange)}")
				$lines = $lines.append("  2. arm64-prod    regret ${Math.fmt3(q_arm.main_regret)}  opt=${vname($variants, q_arm.optimal_variant)}  local d(rt)/d(ct)=${Math.fmt3(q_arm.ct_to_rt_exchange)}")
				$lines = $lines.append("  3. dev-compile   regret ${Math.fmt3(q_dev.main_regret)}  opt=${vname($variants, q_dev.optimal_variant)}  local d(rt)/d(ct)=${Math.fmt3(q_dev.ct_to_rt_exchange)}")
				$lines = $lines.append("")
				$lines = $lines.append("next:")
				$lines = $lines.append("  roc-bench pr list")
				$lines = $lines.append("  roc-bench bin path main")
				$lines = $lines.append("  roc-bench try --wait")
				$lines = $lines.append("  roc-bench ask --for arm64-prod")
				{ lines: $lines, exit_code: 0 }
			} else if $cmd == "pr-list" {
				var $lines = [
					"OPEN CANDIDATE PRS & TRIES (${$cand_reps.len().to_str()} active; milestone: ${$ms_title}):",
					"  ID | NAME                       | KIND | TRUST | REGIME       | VERDICT   | P(Exp) | dHV    | CANARY",
					"  ---+----------------------------+------+-------+--------------+-----------+--------+--------+------------------------",
				]
				for rep in $cand_reps {
					vr = match $variants.get(rep.variant) {
						Ok(v) => v
						Err(_) => { id: rep.variant, name: "v", kind: "pr", trust: "tier2", parents: [], author: "", scope: "auto" }
					}
					ri = match $regime_infos.get(rep.variant) {
						Ok(r) => r
						Err(_) => { code: 0, label: "BOUNDARY", detail: "" }
					}
					can = if rep.canary_alert { "ALERT ${rname($repos, rep.canary_repo)} ${Math.fmt_pct(rep.canary_delta)}" } else { "none" }
					$lines = $lines.append("  ${pad_right(vr.id.to_str(), 2)} | ${pad_right(vr.name, 26)} | ${pad_right(vr.kind, 4)} | ${pad_right(vr.trust, 5)} | ${pad_right(ri.label, 12)} | ${pad_right(Format.class_str(rep.classification), 9)} | ${Math.fmt3(rep.p_expands)}  | +${Math.fmt3(rep.mean_delta_hv)} | ${can}")
				}
				$lines = $lines.append("")
				$lines = $lines.append("next:")
				$lines = $lines.append("  roc-bench pr status <id>")
				{ lines: $lines, exit_code: 0 }
			} else if $cmd == "pr-status" {
				cid = parse_u64($arg1, if $cand_set.len() > 0 { match $cand_set.get(0) { Ok(v) => v Err(_) => 0 } } else { 0 })
				if cid >= n {
					{ lines: ["error: variant id ${cid.to_str()} not found"], exit_code: 1 }
				} else {
					vr = match $variants.get(cid) {
						Ok(v) => v
						Err(_) => { id: cid, name: "v", kind: "pr", trust: "tier2", parents: [], author: "", scope: "auto" }
					}
					ri = match $regime_infos.get(cid) {
						Ok(r) => r
						Err(_) => { code: 0, label: "BOUNDARY", detail: "" }
					}
					(cone_grid, cone_n) = if ri.code == 2 { (compile_cone, num_compile_prefs) } else { (speed_cone, num_speed_prefs) }
					rep = Manifold.classify_pr(est, cid, $base_set, draws, 32, cone_grid, cone_n, hv_pts, h_count, utopia)
					cls = Format.class_str(rep.classification)
					top_p = match rep.classification {
						FrontierExpansion => rep.p_expands
						ManifoldSlide => rep.p_slides
						Dominated => rep.p_dominated
						NoOp => rep.p_noop
					}
					# Count observations touching cid
					var $cid_runs = 0.U64
					for o in $obs {
						if o.x == cid or o.x_ref == cid {
							$cid_runs = $cid_runs + 1
						}
					}
					# Check posterior uncertainty across all 5 intrinsic factors:
					# if an axis is still unobserved (near prior std ~0.20), never declare confident EXPANSION!
					var $max_factor_std = 0.0
					for j in 0.U64..<d {
						js = Math.get_f64(est.z_cov, cid * d * d + j * d + j).max(0.0).sqrt()
						if js > $max_factor_std {
							$max_factor_std = js
						}
					}
					# Every class but NO-OP says the candidate differs from main, which the evidence must show.
					# COMPILE_ONLY pins the two runtime factors and memory to zero, leaving two free.
					free_factors = if ri.code == 2 { 2.U64 } else { d }
					vs_main = Manifold.distance_from_main(est, cid)
					vs_main_need = Manifold.differs_above(free_factors)
					apart = Manifold.standouts(est, cid)
					wins = apart.wins
					unproven_change = rep.classification != NoOp and vs_main <= vs_main_need
					under_sampled = $cid_runs == 0 or $max_factor_std > 0.09 or rep.std_signed_dist > 0.05 or top_p < Manifold.confident_p or unproven_change
					collecting_why = if $max_factor_std > 0.09 {
						"a factor is still unobserved, std +/-${Format.fmt1_pct_unsigned($max_factor_std)}"
					} else if unproven_change {
						"not distinguishable from main"
					} else if top_p < Manifold.confident_p {
						"P=${Math.fmt3(top_p)} is below ${Format.fmt2(Manifold.confident_p)}"
					} else {
						"signed distance std +/-${Math.fmt3(rep.std_signed_dist)}"
					}

					verdict_line = if $cid_runs == 0 {
						"COLLECTING (0 paired runs yet)"
					} else {
						class_part = if under_sampled {
							"COLLECTING (tentative ${cls}; ${collecting_why})"
						} else {
							"${cls} (P=${Math.fmt3(top_p)})"
						}
						with_canary = if rep.canary_alert { "${class_part}  +  CANARY ALERT" } else { class_part }
						if wins.len() == 0 {
							with_canary
						} else if wins.len() == 1 {
							"${with_canary}  +  TARGETED WIN"
						} else {
							"${with_canary}  +  ${wins.len().to_str()} TARGETED WINS"
						}
					}
					routing = if vr.trust == "tier1" { "tier1 (cloud-sandbox + author self-only workers)" } else { "tier2 (full volunteer + cloud fleet)" }
					var $lines = [
						"VARIANT:      ${vr.name} (id=${vr.id.to_str()}, kind=${vr.kind}, scope=${vr.scope}, author=${vr.author})",
						"ROUTING:      ${routing}",
						"REGIME:       ${ri.label} (${ri.detail})",
						"RUNS:         ${$cid_runs.to_str()} paired observations",
						"VERDICT:      ${verdict_line}",
						"PROBS:        exp=${Math.fmt3(rep.p_expands)}  slide=${Math.fmt3(rep.p_slides)}  dom=${Math.fmt3(rep.p_dominated)}  noop=${Math.fmt3(rep.p_noop)}",
						"VS_MAIN:      chi2=${Format.fmt2(vs_main)} over ${free_factors.to_str()} free factors (differs from main at 95% above ${Format.fmt2(vs_main_need)})",
						"DELTA_HV:     +${Math.fmt3(rep.mean_delta_hv)}",
						"SIGNED_DIST:  ${Math.fmt3(rep.mean_signed_dist)} +/- ${Math.fmt3(rep.std_signed_dist)}",
						"WITNESS:      ${vname($variants, rep.witness_variant)}",
						"",
						"INTRINSIC FACTORS (delta vs main, lower is better):",
					]
					for j in 0.U64..<d {
						zm = Math.get_f64(est.z_mean, cid * d + j)
						zs = Math.get_f64(est.z_cov, cid * d * d + j * d + j).max(0.0).sqrt()
						$lines = $lines.append("  ${Format.factor_name(j)}  ${Math.fmt_pct(zm)} +/- ${Format.fmt1_pct_unsigned(zs)}")
					}
					# The same estimate in the units of the measurements: runtime once per architecture
					# that has a worker, the other metrics on the first worker. Identical code leaves
					# runtime and memory unchanged whatever the loadings say.
					$lines = $lines.append("")
					$lines = $lines.append("PREDICTED CHANGE PER METRIC (what the factors imply across the repos, vs main):")
					for k in 0.U64..<k_cnt {
						if k == 2 {
							for a in 0.U64..<a_cnt {
								var $first_m = m_cnt
								for m in 0.U64..<m_cnt {
									ma = match $machine_arch.get(m) {
										Ok(v) => v
										Err(_) => a_cnt
									}
									if ma == a and $first_m == m_cnt {
										$first_m = m
									}
								}
								if ri.code == 2 {
									if a == 0 {
										$lines = $lines.append("  ${pad_right(Format.metric_name(k), 11)}   0.0%  (identical code)")
									}
								} else if $first_m < m_cnt {
									eff = metric_effect(est, cid, $first_m, k)
									$lines = $lines.append("  ${pad_right(Format.metric_name(k), 11)}  ${Math.fmt_pct(eff.mean)} +/- ${Format.fmt1_pct_unsigned(eff.std)}  (${Format.arch_name(a)})")
								}
							}
						} else if k == 3 and ri.code == 2 {
							$lines = $lines.append("  ${pad_right(Format.metric_name(k), 11)}   0.0%  (identical code)")
						} else {
							eff = metric_effect(est, cid, 0, k)
							$lines = $lines.append("  ${pad_right(Format.metric_name(k), 11)}  ${Math.fmt_pct(eff.mean)} +/- ${Format.fmt1_pct_unsigned(eff.std)}")
						}
					}
					# Per-repo measured breakdown for compiler engineers
					var $has_repo_obs = False
					for r in $repos {
						var $rcnt = 0.U64
						var $s_rt = 0.0
						var $s_rss = 0.0
						var $s_txt = 0.0
						var $s_bin = 0.0
						var $s_crss = 0.0
						var $s_alc = 0.0
						var $s_ins = 0.0
						var $s_cg = 0.0
						# Squared standard errors, and whether every run in the cell reported one.
						var $v_rt = 0.0
						var $v_cg = 0.0
						var $rt_known = True
						var $cg_known = True
						for om in $obs_meta {
							if om.x == cid and om.x_ref != cid and om.p == r.id {
								$rcnt = $rcnt + 1
								$v_rt = $v_rt + om.se_rt * om.se_rt
								$v_cg = $v_cg + om.se_cg * om.se_cg
								if om.se_rt <= 0.0 {
									$rt_known = False
								}
								if om.se_cg <= 0.0 {
									$cg_known = False
								}
								$s_rt = $s_rt + om.y_rt
								$s_rss = $s_rss + om.y_rss
								$s_txt = $s_txt + om.y_text
								$s_bin = $s_bin + om.y_bin_size
								$s_crss = $s_crss + om.y_compile_rss
								$s_alc = $s_alc + om.y_allocs
								$s_ins = $s_ins + om.y_insns
								$s_cg = $s_cg + om.y_cg
							}
						}
						if $rcnt > 0 {
							if !$has_repo_obs {
								$lines = $lines.append("")
								$lines = $lines.append("PER-REPO MEASURED DELTAS (mean vs main):")
								$lines = $lines.append("  REPO                   | RUNS | RT (RATIO)              | INSNS    | RSS      | ALLOCS   | .TEXT    | BIN      | CT_RSS   | CODEGEN")
								$lines = $lines.append("  -----------------------+------+-------------------------+----------+----------+----------+----------+----------+----------+----------------")
								$has_repo_obs = True
							}
							rf = $rcnt.to_f64()
							rt_mean = $s_rt / rf
							# The 95% interval of the mean of the cell's runs, where every run reported its spread.
							rt_err = if $rt_known { " ±${Format.fmt1_pct_unsigned(1.96 * $v_rt.sqrt() / rf)}" } else { "" }
							cg_err = if $cg_known { " ±${Format.fmt1_pct_unsigned(1.96 * $v_cg.sqrt() / rf)}" } else { "" }
							rt_col = "${Math.fmt_pct(rt_mean)}${rt_err} (${Format.fmt2(Math.exp(rt_mean))}x)"
							$lines = $lines.append("  ${pad_right(r.name, 22)} | ${pad_right($rcnt.to_str(), 4)} | ${pad_right(rt_col, 23)} | ${pad_right(Math.fmt_pct($s_ins / rf), 8)} | ${pad_right(Math.fmt_pct($s_rss / rf), 8)} | ${pad_right(Math.fmt_pct($s_alc / rf), 8)} | ${pad_right(Math.fmt_pct($s_txt / rf), 8)} | ${pad_right(Math.fmt_pct($s_bin / rf), 8)} | ${pad_right(Math.fmt_pct($s_crss / rf), 8)} | ${Math.fmt_pct($s_cg / rf)}${cg_err}")
						}
					}
					$lines = $lines.append("")
					if rep.canary_alert {
						$lines = $lines.append("CANARY ALERTS (change vs main; each stands apart from what the factors predict for its repo):")
						for canary in apart.canaries {
							$lines = $lines.append("  ! repo=${rname($repos, canary.repo)}  metric=${Format.metric_name(canary.metric)}  ${Math.fmt_pct(canary.delta)}  (z=${Math.fmt3(canary.zscore)})")
						}
					} else {
						$lines = $lines.append("CANARY ALERTS: none")
					}
					$lines = $lines.append("")
					# The class above speaks for the corpus. A repo the change improved on its own is listed here.
					if wins.len() == 0 {
						$lines = $lines.append("TARGETED WINS: none")
					} else {
						$lines = $lines.append("TARGETED WINS (change vs main; each stands apart from what the factors predict for its repo):")
						for win in wins {
							$lines = $lines.append("  + repo=${rname($repos, win.repo)}  metric=${Format.metric_name(win.metric)}  ${Math.fmt_pct(win.delta)}  (z=${Math.fmt3(win.zscore)})")
						}
					}
					$lines = $lines.append("")
					$lines = $lines.append("next:")
					if rep.canary_alert {
						$lines = $lines.append("  roc-bench repro ${vr.id.to_str()} --repo ${rname($repos, rep.canary_repo)}")
					} else {
						match wins.first() {
							Ok(win) => {
								$lines = $lines.append("  roc-bench repro ${vr.id.to_str()} --repo ${rname($repos, win.repo)}")
							}
							Err(_) => {}
						}
					}
					if under_sampled {
						$lines = $lines.append("  roc-bench worker start --once")
					}
					$lines = $lines.append("  roc-bench gaps")

					exit_code = if rep.canary_alert {
						3.U64
					} else if under_sampled {
						2.U64
					} else if rep.classification == Dominated {
						3.U64
					} else {
						0.U64
					}
					{ lines: $lines, exit_code: exit_code }
				}
			} else if $cmd == "compose" {
				a_id = parse_u64($arg1, 0)
				b_id = parse_u64($arg2, 0)
				if a_id >= n or b_id >= n {
					{ lines: ["error: invalid variant ids for compose"], exit_code: 1 }
				} else {
					var $lines = [
						"COMPOSITION:  ${vname($variants, a_id)} + ${vname($variants, b_id)}",
						"PRIOR MODEL:  z(A+B) ~ N(z(A) + z(B), tau_int^2 I)",
						"",
						"PROJECTED COMBINED FACTORS (lower is better):",
					]
					for j in 0.U64..<d {
						za = Math.get_f64(est.z_mean, a_id * d + j)
						zb = Math.get_f64(est.z_mean, b_id * d + j)
						dim = if za < 0.0 and zb < 0.0 { 0.15 * za.abs().min(zb.abs()) } else { 0.0 }
						$lines = $lines.append("  ${Format.factor_name(j)}  A=${Math.fmt_pct(za)}  B=${Math.fmt_pct(zb)}  -> A+B=${Math.fmt_pct(za + zb + dim)}")
					}
					{ lines: $lines, exit_code: 0 }
				}
			} else if $cmd == "ask" {
				target = $arg1.with_ascii_lowercased()
				lam_res = if target == "dev" or target == "dev-compile" {
					{ lam: [0.45, 0.45, 0.04, 0.03, 0.03], label: "preset:dev-compile" }
				} else if target == "x86-server" or target == "x86" {
					{ lam: [0.04, 0.04, 0.05, 0.55, 0.32], label: "preset:x86-server" }
				} else if target == "mem-tight" or target == "mem" {
					{ lam: [0.04, 0.04, 0.14, 0.14, 0.64], label: "preset:mem-tight" }
				} else if target == "arm64-prod" or target == "arm64" or target.is_empty() {
					{ lam: [0.04, 0.04, 0.52, 0.05, 0.35], label: "preset:arm64-prod" }
				} else {
					# Try matching a repo name
					var $w_match = [0.04, 0.04, 0.52, 0.05, 0.35]
					var $lbl = "repo:${target}"
					for rr in $repo_rows {
						if rr.name.with_ascii_lowercased() == target {
							$w_match = rr.w_rt
							$lbl = "repo:${rr.name}"
							break
						}
					}
					{ lam: $w_match, label: $lbl }
				}

				var $all_v = []
				for v in $variants {
					$all_v = $all_v.append(v.id)
				}
				q = Manifold.query_manifold(est.z_mean, $all_v, d, lam_res.lam, utopia)
				lines = [
					"QUERY:        ${lam_res.label}",
					"WEIGHTS:      [fe=${Format.fmt2(Math.get_f64(lam_res.lam, 0))}, cg=${Format.fmt2(Math.get_f64(lam_res.lam, 1))}, arm=${Format.fmt2(Math.get_f64(lam_res.lam, 2))}, x86=${Format.fmt2(Math.get_f64(lam_res.lam, 3))}, mem=${Format.fmt2(Math.get_f64(lam_res.lam, 4))}]",
					"OPTIMAL ON M̂: ${vname($variants, q.optimal_variant)}",
					"MAIN REGRET:  ${Math.fmt3(q.main_regret)}",
					"EXCHANGE:     local d(rt)/d(ct) = ${Math.fmt3(q.ct_to_rt_exchange)} via ${vname($variants, q.nearest_tradeoff_variant)}",
					"",
					"next:",
					"  roc-bench profiles --count 3",
					"  roc-bench gaps",
				]
				{ lines: lines, exit_code: 0 }
			} else if $cmd == "profiles" {
				cnt = parse_u64($arg1, 3).max(1).min(6)
				var $all_v = []
				for v in $variants {
					$all_v = $all_v.append(v.id)
				}
				synth = Manifold.synthesize_profiles(est.z_mean, $all_v, cnt, d, pref_grid, num_prefs, utopia)
				var $lines = [
					"PROFILE SYNTHESIS (minimax/expected Chebyshev regret cover on M̂):",
					"  Single default (main) regret: ${Math.fmt3(synth.single_main_regret)}",
					"  B=${cnt.to_str()} profile regret:          ${Math.fmt3(synth.expected_regret)}",
					"",
					"RECOMMENDED OPERATING POINTS:",
				]
				for i in 0.U64..<synth.profiles.len() {
					px = match synth.profiles.get(i) {
						Ok(v) => v
						Err(_) => 0
					}
					$lines = $lines.append("  profile #${(i + 1).to_str()}:  ${vname($variants, px)}  [fe=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 0))}, cg=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 1))}, arm=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 2))}, x86=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 3))}, mem=${Math.fmt_pct(Math.get_f64(est.z_mean, px * d + 4))}]")
				}
				{ lines: $lines, exit_code: 0 }
			} else if $cmd == "repo-list" {
				var $lines = [
					"BENCHMARK CORPUS (${$beats_main_cnt.to_str()}/${$c_repos_cnt.to_str()} C-baselined beating target ${Format.fmt2($ms_target_ratio)}x C; ${p_cnt.to_str()} total):",
					"  ID | REPO                   | ARCHETYPE    | VIS     | MAIN vs C | FRONTIER  | NOVELTY | CANARY",
					"  ---+------------------------+--------------+---------+-----------+-----------+---------+------------------------",
				]
				for rr in $repo_rows {
					main_col = if rr.has_c { "${Format.fmt2(rr.main_vs_c)}x C" } else { "n/a" }
					prev_col = if rr.has_c { "${Format.fmt2(rr.prev_vs_c)}x C" } else { "n/a" }
					$lines = $lines.append("  ${pad_right(rr.id.to_str(), 2)} | ${pad_right(rr.name, 22)} | ${pad_right(rr.archetype, 12)} | ${pad_right(rr.vis, 7)} | ${pad_right(main_col, 9)} | ${pad_right(prev_col, 9)} | ${Math.fmt3(rr.novelty)}   | ${rr.canary_info}")
				}
				{ lines: $lines, exit_code: 0 }
			} else if $cmd == "worker-status" {
				var $lines = [
					"COMPUTE FLEET (${m_cnt.to_str()} registered workers):",
					"  ID | WORKER               | ARCH         | TRUST             | NOISE(σ) | GRADE | RUNS | INFO GAIN",
					"  ---+----------------------+--------------+-------------------+----------+-------+------+----------",
				]
				for wk in $workers {
					sig = Math.get_f64(est.sigma_mk, wk.id * k_cnt + 2)
					runs = match $obs_per_m.get(wk.id) {
						Ok(v) => v
						Err(_) => 0
					}
					prec_w = 1.0 / (1.0 + (sig / 0.015) * (sig / 0.015))
					info = runs.to_f64() * prec_w
					$lines = $lines.append("  ${pad_right(wk.id.to_str(), 2)} | ${pad_right(wk.name, 20)} | ${pad_right(Format.arch_name(wk.arch), 12)} | ${pad_right(wk.trust, 17)} | ${Math.fmt3(sig)}    | ${Format.noise_grade(sig)}     | ${pad_right(runs.to_str(), 4)} | ${Format.fmt2(info)}")
				}
				{ lines: $lines, exit_code: 0 }
			} else if $cmd == "export-snapshot" {
				var $all_v = []
				for v in $variants {
					$all_v = $all_v.append(v.id)
				}
				synth = Manifold.synthesize_profiles(est.z_mean, $all_v, (3.U64).min(n), d, pref_grid, num_prefs, utopia)
				var $lines = [
					"FORMAT|roc-bench-snapshot-v1",
					"MILESTONE|${$ms_id}|${$ms_title}|${Math.fmt3(solid_fill)}|${Math.fmt3(ghost_fill)}|${Math.fmt3(cert_pct)}|${$beats_main_cnt.to_str()}|${$beats_prev_cnt.to_str()}|${$c_repos_cnt.to_str()}|0.000|ok",
					"REGRET|${Math.fmt3(synth.single_main_regret)}|${Math.fmt3(synth.expected_regret)}|${synth.profiles.len().to_str()}",
				]
				for ax in ax_rows_full {
					$lines = $lines.append("AXIS|${ax.name}|${Format.fmt2(ax.launch)}|${Format.fmt2(ax.main)}|${Format.fmt2(ax.prev)}|${Math.fmt3(ax.solid)}|${Math.fmt3(ax.ghost)}")
				}
				for rep in $cand_reps {
					vr = match $variants.get(rep.variant) {
						Ok(v) => v
						Err(_) => { id: rep.variant, name: "v", kind: "pr", trust: "tier2", parents: [], author: "", scope: "auto" }
					}
					z0 = Math.get_f64(est.z_mean, rep.variant * d + 0)
					z1 = Math.get_f64(est.z_mean, rep.variant * d + 1)
					z2 = Math.get_f64(est.z_mean, rep.variant * d + 2)
					z3 = Math.get_f64(est.z_mean, rep.variant * d + 3)
					z4 = Math.get_f64(est.z_mean, rep.variant * d + 4)
					# Milestone bar contribution estimate for this PR
					pr_rt = -(0.4 * z2 + 0.4 * z3 + 0.2 * z4)
					m_delta = if rep.classification == FrontierExpansion { (pr_rt * 0.65).max(0.01).min(0.35) } else { 0.0 }
					can_flag = if rep.canary_alert { "1" } else { "0" }
					can_desc = if rep.canary_alert {
						"${rname($repos, rep.canary_repo)}/${Format.metric_name(rep.canary_metric)} ${Math.fmt_pct(rep.canary_delta)} (z=${Math.fmt3(rep.canary_zscore)})"
					} else {
						"none"
					}
					$lines = $lines.append("PR|${vr.id.to_str()}|${vr.name}|${Format.class_str(rep.classification)}|${Math.fmt3(rep.p_expands)}|${Math.fmt3(rep.mean_delta_hv)}|${Math.fmt3(m_delta)}|${Math.fmt3(rep.mean_signed_dist)}|${vname($variants, rep.witness_variant)}|${can_flag}|${can_desc}|${Math.fmt3(z0)}|${Math.fmt3(z1)}|${Math.fmt3(z2)}|${Math.fmt3(z3)}|${Math.fmt3(z4)}")
				}
				for rr in $repo_rows {
					bc = if rr.beats_c { "1" } else { "0" }
					cc = if rr.canary { "1" } else { "0" }
					$lines = $lines.append("REPO|${rr.id.to_str()}|${rr.name}|${rr.archetype}|${rr.vis}|${Format.fmt2(rr.main_vs_c)}|${Format.fmt2(rr.prev_vs_c)}|${Math.fmt3(rr.beats_prob)}|${bc}|${Math.fmt3(rr.novelty)}|${cc}|${rr.canary_info}|${Math.fmt3(Math.get_f64(rr.w_rt, 0))}|${Math.fmt3(Math.get_f64(rr.w_rt, 1))}|${Math.fmt3(Math.get_f64(rr.w_rt, 2))}|${Math.fmt3(Math.get_f64(rr.w_rt, 3))}|${Math.fmt3(Math.get_f64(rr.w_rt, 4))}")
				}
				for wk in $workers {
					sig = Math.get_f64(est.sigma_mk, wk.id * k_cnt + 2)
					runs = match $obs_per_m.get(wk.id) {
						Ok(v) => v
						Err(_) => 0
					}
					prec_w = 1.0 / (1.0 + (sig / 0.015) * (sig / 0.015))
					info = runs.to_f64() * prec_w
					$lines = $lines.append("WORKER|${wk.id.to_str()}|${wk.name}|${Format.arch_name(wk.arch)}|${Math.fmt3(sig)}|${Format.noise_grade(sig)}|${runs.to_str()}|${Format.fmt2(info)}")
				}
				for px in synth.profiles {
					$lines = $lines.append("PROFILE|${px.to_str()}|${vname($variants, px)}")
				}
				for ev in $events {
					$lines = $lines.append("EVENT|${ev.ts}|${ev.kind}|${ev.msg}")
				}
				{ lines: $lines, exit_code: 0 }
			} else {
				{ lines: ["error: unknown engine command '${$cmd}'"], exit_code: 1 }
			}
		}
	}

	run_text : Str -> Str
	run_text = |payload| {
		res = run(payload)
		var $out = ""
		for line in res.lines {
			$out = "${$out}${line}\n"
		}
		"${$out}__EXIT__:${res.exit_code.to_str()}\n"
	}
}
