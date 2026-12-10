app [run!] { pf: platform "../../platform_hosted/main.roc" }

import pf.Host

## High-frequency hosted-effect ABI boundary benchmark:
##   - Scalar ABI crossing (`Host.mix_u64! : U64, U64 => U64`)
##   - 32-byte record ABI crossing (`Host.step_rec! : { a, b, c, d } => { a, b, c, d }`)
##   - Owned `Str` (both SSO and heap-allocated) ABI crossing (`Host.hash_str! : Str, U64 => U64`)
##   - Effectful helper propagation (`=>`)

Rec : { a : U64, b : U64, c : U64, d : U64 }

step_hosted! : Rec, U64, U64 => (Rec, U64)
step_hosted! = |rec, acc, idx| {
	m = Host.mix_u64!(acc, idx)
	rec2 = Host.step_rec!(rec)
	next_acc = m.bitwise_xor(rec2.a).plus_wrap(rec2.d)
	if (idx % 4) == 0 {
		s = if (idx % 8) == 0 {
			Str.concat("evt:", (idx % 997).to_str())
		} else {
			Str.concat("payload:region=us-west-01,seq=", (idx % 9973).to_str())
		}
		h = Host.hash_str!(s, next_acc)
		(rec2, h)
	} else {
		(rec2, next_acc)
	}
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	iters = 300000.U64 + extra * 5000

	var $rec = { a: 1.U64 + extra, b: 0x9e3779b97f4a7c15.U64, c: 0x123456789abcdef0.U64, d: 7.U64 }
	var $acc = 0xdeadbeefcafebabe.U64.bitwise_xor(extra)
	var $i = 0.U64
	while $i < iters {
		(r2, a2) = step_hosted!($rec, $acc, $i)
		$rec = r2
		$acc = a2
		$i = $i + 1
	}

	"hosted_abi_loop=${$acc.to_str()}:${$rec.a.to_str()}:${$rec.b.to_str()}:${$rec.c.to_str()}:${$rec.d.to_str()}"
}
