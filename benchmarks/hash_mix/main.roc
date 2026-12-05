app [main!] { pf: platform "../../../roc/test/fx/platform/main.roc" }

import pf.Stdout

main! = || {
	var $state = 0x243f6a8885a308d3.U64
	var $acc = 0xcbf29ce484222325.U64
	for _ in 0.U64..<2_000_000 {
		$state = $state.plus_wrap(0x9e3779b97f4a7c15)
		z1 = $state.bitwise_xor($state.shr_zf_wrap(30)).times_wrap(0xbf58476d1ce4e5b9)
		z2 = z1.bitwise_xor(z1.shr_zf_wrap(27)).times_wrap(0x94d049bb133111eb)
		v = z2.bitwise_xor(z2.shr_zf_wrap(31))
		$acc = $acc.bitwise_xor(v).times_wrap(0x100000001b3)
	}
	Stdout.line!($acc.to_str())
}
