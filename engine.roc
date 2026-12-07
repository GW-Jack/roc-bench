app [main!] { pf: platform "../roc/test/fx/platform/main.roc" }

import pf.Stdout
import pf.Stdin
import sim/EngineCore as EngineCore

main! = || {
	var $chunks = []
	var $seen_any = False

	while True {
		raw_chunk = Stdin.line!()
		chunk = raw_chunk.trim()
		if chunk == "END" {
			break
		}
		if chunk.is_empty() {
			if $seen_any {
				break
			}
		} else {
			$seen_any = True
			# Acknowledge chunk so parent streams arbitrarily large logs without pipe overflow
			Stdout.line!("__ACK__")
			$chunks = $chunks.append(chunk)
		}
	}

	payload = Str.join_with($chunks, "\n")
	res = EngineCore.run(payload)
	for line in res.lines {
		Stdout.line!(line)
	}
	Stdout.line!("__EXIT__:${res.exit_code.to_str()}")
}
