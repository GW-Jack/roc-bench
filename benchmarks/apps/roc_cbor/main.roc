app [run!] {
	pf: platform "../../platform_alloc/main.roc",
	cbor: ".upstream/src/main.roc",
}

import cbor.Cbor

Event : {
	id : U64,
	seq : I64,
	service : Str,
	active : Bool,
	tags : List(Str),
	scores : List(U64),
}

Envelope : {
	cluster : Str,
	epoch : U64,
	events : List(Event),
}

build_envelope : U64 -> Envelope
build_envelope = |n| {
	var $events = List.with_capacity(n)
	var $i = 0.U64
	while $i < n {
		ev : Event
		ev = {
			id: $i,
			seq: ($i.to_i64_wrap() * 17) - 500,
			service: Str.concat("svc-", ($i % 13).to_str()),
			active: ($i % 3) != 0,
			tags: ["west", Str.concat("t", ($i % 19).to_str()), "v2"],
			scores: [$i % 100, ($i * 7) % 1000, ($i * 13) % 10000],
		}
		$events = List.append($events, ev)
		$i = $i + 1
	}
	{ cluster: "prod-arm64", epoch: 1796918640 + n, events: $events }
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	env = build_envelope(600 + extra * 25)

	var $enc_bytes = 0.U64
	var $dec_events = 0.U64
	var $seq_sum = 0.I64
	var $stream_bytes = 0.U64

	var $rep = 0.U64
	while $rep < 5 {
		bytes = Cbor.encode(env)
		$enc_bytes = $enc_bytes + List.len(bytes)
		parsed : Try(Envelope, [InvalidCbor(U64), MissingRequiredField(Str)])
		parsed = Cbor.parse(bytes)
		match parsed {
			Ok(out) => {
				$dec_events = $dec_events + List.len(out.events)
				for e in out.events {
					$seq_sum = $seq_sum.plus_wrap(e.seq)
				}
			}
			Err(_) => {}
		}
		$rep = $rep + 1
	}

	# Also exercise streaming writer
	match Cbor.StreamWriter.new({}).open_array(Indefinite) {
		Ok(opened) => {
			var $w = opened.writer
			$stream_bytes = $stream_bytes + List.len(opened.bytes)
			for ev in env.events {
				match $w.item(ev) {
					Ok(step) => {
						$stream_bytes = $stream_bytes + List.len(step.bytes)
						$w = step.writer
					}
					Err(_) => {}
				}
			}
		}
		Err(_) => {}
	}

	"roc_cbor=${$enc_bytes.to_str()}:${$dec_events.to_str()}:${$seq_sum.to_str()}:${$stream_bytes.to_str()}"
}
