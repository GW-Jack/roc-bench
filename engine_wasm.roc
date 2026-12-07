app [run] { pf: platform "worker/platform/main.roc" }

import sim/EngineCore as EngineCore

run : Str -> Str
run = |payload| EngineCore.run_text(payload)
