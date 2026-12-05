# 03 — Read-Only Website & Milestone Showcase Specification

## 1. Design Rule: Zero Chores on the Website

The website has one job: **get the Roc community excited, make collective compiler progress visceral, and celebrate every way people contribute.**

Strictly out of scope for the website:
- No login, OAuth flows, or account settings.
- No benchmark submission forms or YAML/JSON upload widgets.
- No PR review/triage admin UI or giant 200-row diff spreadsheets.
- No manual worker management console.

All of those live in `roc-bench` on the CLI. The website is a **fast, read-only, visually engaging telemetry board** fed by periodic static/streamed snapshots from the coordinator.

---

## 2. Page Structure

### 2.1 Hero: "Fill Up the Bar" Active Milestone
The unmistakable centerpiece at the top of the page is the **current community milestone bar**. Milestones swap over time as goals are conquered; the flagship launch milestone is **Beat Idiomatic C Across the Board**.

- **Primary Progress Bar:**
  - **Solid fill:** Current `main` (shipped compiler) progress toward 100% of the milestone goal.
  - **Ghost / striped preview extension:** Additional progress already proven by open frontier-expanding PRs queued on $\widehat{\mathcal{M}}$ (so visitors can literally watch open PRs lining up to push the bar over 100%!).
- **Axis Sub-Bars (Directly Grounded in $\widehat{\mathcal{M}}$):**
  For **Beat Idiomatic C**, sub-bars track Roc vs. Idiomatic C (`clang -O3`) across the real manifold axes:
  1. **Apple Silicon / ARM64 Runtime** (e.g., `0.97x C` — *beating C!*)
  2. **x86-64 Linux Runtime** (e.g., `1.05x C`)
  3. **ARM64 Server Runtime** (e.g., `1.02x C`)
  4. **Peak Memory / ARC Footprint** (e.g., `1.04x C`)
  5. **Compile Speed Guardrail** (`frontend_ct` + `codegen_ct` staying fast so runtime wins aren't bought by 10x slower builds)
- **Fleet Confidence / Lock-In Bar:**
  Shows statistical certainty on the milestone (e.g., *"91% certified — 85 more x86-64 runs needed to lock in"*). Every volunteer machine run visibly nudges this bar forward.
- **Milestone History Strip:**
  Compact clickable badges for completed past milestones and upcoming ones, letting visitors scrub backward in time to see how fast the bar filled and which breakthrough PRs unlocked each milestone.

### 2.2 Package / Benchmark Explorer (Read-Only)
Visitors can browse and click into every submitted Roc package/repo (plus anonymized entries like `private-alloc-heavy-#4` for private-local benchmarks):
- **Overview grid/list:** Filterable by workload archetype (`alloc-heavy`, `numeric/loop`, `parser/compiler`, `string/io`, `large-app`) or status (`Beating C ✓`, `Within 10% of C`, `Needs Work`).
- **Package Detail Drawer (on click):**
  - **Speedup Sparkline:** Roc `main` vs. Idiomatic C baseline (if present) vs. best point on $\widehat{\mathcal{M}}$ over time.
  - **Inferred Bottleneck Fingerprint ($\hat{W}_p$):** Simple horizontal stacked bar showing what this package actually stresses (e.g., `58% mem_arc · 31% arm64_rt · 11% x86_rt`).
  - **Novelty Score & Canary History:** Highlights how much new manifold geometry this repo contributed and lists any regressions it caught before landing on `main`.

### 2.3 Three-Pillar Contributor Highlights
Milestone-focused rather than a vanity ego board—framed around **"Who Moved This Milestone Forward"** (toggleable between *Current Milestone* and *All-Time*):

| Pillar | Ranked By | Why It Matters |
| :--- | :--- | :--- |
| **PR Improvements** | Milestone % filled & cumulative $\Delta\text{HV}$ | Rewards genuine frontier-expanding breakthroughs (crediting humans and opt-in `human + agent` tags) rather than noisy heuristic tweaks. |
| **Informative Benchmarks** | Novelty Score + Canaries Caught | Celebrates users who submit diverse, real-world Roc repos that expose blind spots and save `main` from regressions. |
| **Compute Fleet** | **Information Gain Delivered** (clean runs weighted by uncertainty reduction) | Rewards reliable volunteer hardware & cloud nodes—especially underrepresented architectures—rather than raw wasted CPU cycles. |

Also includes a **"Most Wanted Hardware / Workloads"** callout generated straight from $\widehat{\mathcal{M}}$'s epistemic uncertainty map (e.g., *"x86-64 Linux × alloc-heavy repos: 3.1× Info Multiplier"*).

### 2.4 Live Activity Ticker
Short, energetic event stream showing what just moved the system:
- `PR #512 pushed "Beat Idiomatic C" +4.8% (arm64_rt -6.8%, x86_rt -5.4%)`
- `Canary caught: deep_nested_records flagged +37.4% regression on PR #519`
- `Synergy found: PR #508 + PR #514 unlocked +1.9% extra frontier volume`
- `New repo onboarded: json-stream (Novelty 0.88, beats C on ARM64!)`

### 2.5 Compact "Contribute via CLI / Agent" Footer
One lightweight expandable snippet box with copy-pasteable `roc-bench` commands (and a one-liner prompt users can hand directly to their coding agent) for joining the fleet, submitting a repo, or running `roc-bench gaps`. No web forms.
