app [run!] { pf: platform "../../platform/main.roc" }
helper : U64 -> U64
helper = |x| if x % 3 == 0 { x // 3 } else { x % 1000003 + 1 }
run! : Str => Str
run! = |input| {
	a = 50.U64 + Str.count_utf8_bytes(input)
	b = helper(a)
	c = helper(b)
	var $acc = 0.U64
	var $j0 = 0.U64
	while $j0 < a {
		$acc = $acc + b * $j0 + c
		$j0 = $j0 + 1
	}
	$acc = helper($acc)
	var $j1 = 0.U64
	while $j1 < a {
		$acc = $acc + b * $j1 + c
		$j1 = $j1 + 1
	}
	$acc = helper($acc)
	var $j2 = 0.U64
	while $j2 < a {
		$acc = $acc + b * $j2 + c
		$j2 = $j2 + 1
	}
	$acc = helper($acc)
	var $j3 = 0.U64
	while $j3 < a {
		$acc = $acc + b * $j3 + c
		$j3 = $j3 + 1
	}
	$acc = helper($acc)
	var $j4 = 0.U64
	while $j4 < a {
		$acc = $acc + b * $j4 + c
		$j4 = $j4 + 1
	}
	$acc = helper($acc)
	var $j5 = 0.U64
	while $j5 < a {
		$acc = $acc + b * $j5 + c
		$j5 = $j5 + 1
	}
	$acc = helper($acc)
	var $j6 = 0.U64
	while $j6 < a {
		$acc = $acc + b * $j6 + c
		$j6 = $j6 + 1
	}
	$acc = helper($acc)
	var $j7 = 0.U64
	while $j7 < a {
		$acc = $acc + b * $j7 + c
		$j7 = $j7 + 1
	}
	$acc = helper($acc)
	var $j8 = 0.U64
	while $j8 < a {
		$acc = $acc + b * $j8 + c
		$j8 = $j8 + 1
	}
	$acc = helper($acc)
	var $j9 = 0.U64
	while $j9 < a {
		$acc = $acc + b * $j9 + c
		$j9 = $j9 + 1
	}
	$acc = helper($acc)
	var $j10 = 0.U64
	while $j10 < a {
		$acc = $acc + b * $j10 + c
		$j10 = $j10 + 1
	}
	$acc = helper($acc)
	var $j11 = 0.U64
	while $j11 < a {
		$acc = $acc + b * $j11 + c
		$j11 = $j11 + 1
	}
	$acc = helper($acc)
	var $j12 = 0.U64
	while $j12 < a {
		$acc = $acc + b * $j12 + c
		$j12 = $j12 + 1
	}
	$acc = helper($acc)
	var $j13 = 0.U64
	while $j13 < a {
		$acc = $acc + b * $j13 + c
		$j13 = $j13 + 1
	}
	$acc = helper($acc)
	var $j14 = 0.U64
	while $j14 < a {
		$acc = $acc + b * $j14 + c
		$j14 = $j14 + 1
	}
	$acc = helper($acc)
	var $j15 = 0.U64
	while $j15 < a {
		$acc = $acc + b * $j15 + c
		$j15 = $j15 + 1
	}
	$acc = helper($acc)
	var $j16 = 0.U64
	while $j16 < a {
		$acc = $acc + b * $j16 + c
		$j16 = $j16 + 1
	}
	$acc = helper($acc)
	var $j17 = 0.U64
	while $j17 < a {
		$acc = $acc + b * $j17 + c
		$j17 = $j17 + 1
	}
	$acc = helper($acc)
	var $j18 = 0.U64
	while $j18 < a {
		$acc = $acc + b * $j18 + c
		$j18 = $j18 + 1
	}
	$acc = helper($acc)
	var $j19 = 0.U64
	while $j19 < a {
		$acc = $acc + b * $j19 + c
		$j19 = $j19 + 1
	}
	$acc = helper($acc)
	var $j20 = 0.U64
	while $j20 < a {
		$acc = $acc + b * $j20 + c
		$j20 = $j20 + 1
	}
	$acc = helper($acc)
	var $j21 = 0.U64
	while $j21 < a {
		$acc = $acc + b * $j21 + c
		$j21 = $j21 + 1
	}
	$acc = helper($acc)
	var $j22 = 0.U64
	while $j22 < a {
		$acc = $acc + b * $j22 + c
		$j22 = $j22 + 1
	}
	$acc = helper($acc)
	var $j23 = 0.U64
	while $j23 < a {
		$acc = $acc + b * $j23 + c
		$j23 = $j23 + 1
	}
	$acc = helper($acc)
	var $j24 = 0.U64
	while $j24 < a {
		$acc = $acc + b * $j24 + c
		$j24 = $j24 + 1
	}
	$acc = helper($acc)
	var $j25 = 0.U64
	while $j25 < a {
		$acc = $acc + b * $j25 + c
		$j25 = $j25 + 1
	}
	$acc = helper($acc)
	var $j26 = 0.U64
	while $j26 < a {
		$acc = $acc + b * $j26 + c
		$j26 = $j26 + 1
	}
	$acc = helper($acc)
	var $j27 = 0.U64
	while $j27 < a {
		$acc = $acc + b * $j27 + c
		$j27 = $j27 + 1
	}
	$acc = helper($acc)
	var $j28 = 0.U64
	while $j28 < a {
		$acc = $acc + b * $j28 + c
		$j28 = $j28 + 1
	}
	$acc = helper($acc)
	var $j29 = 0.U64
	while $j29 < a {
		$acc = $acc + b * $j29 + c
		$j29 = $j29 + 1
	}
	$acc = helper($acc)
	var $j30 = 0.U64
	while $j30 < a {
		$acc = $acc + b * $j30 + c
		$j30 = $j30 + 1
	}
	$acc = helper($acc)
	var $j31 = 0.U64
	while $j31 < a {
		$acc = $acc + b * $j31 + c
		$j31 = $j31 + 1
	}
	$acc = helper($acc)
	var $j32 = 0.U64
	while $j32 < a {
		$acc = $acc + b * $j32 + c
		$j32 = $j32 + 1
	}
	$acc = helper($acc)
	var $j33 = 0.U64
	while $j33 < a {
		$acc = $acc + b * $j33 + c
		$j33 = $j33 + 1
	}
	$acc = helper($acc)
	var $j34 = 0.U64
	while $j34 < a {
		$acc = $acc + b * $j34 + c
		$j34 = $j34 + 1
	}
	$acc = helper($acc)
	var $j35 = 0.U64
	while $j35 < a {
		$acc = $acc + b * $j35 + c
		$j35 = $j35 + 1
	}
	$acc = helper($acc)
	var $j36 = 0.U64
	while $j36 < a {
		$acc = $acc + b * $j36 + c
		$j36 = $j36 + 1
	}
	$acc = helper($acc)
	var $j37 = 0.U64
	while $j37 < a {
		$acc = $acc + b * $j37 + c
		$j37 = $j37 + 1
	}
	$acc = helper($acc)
	var $j38 = 0.U64
	while $j38 < a {
		$acc = $acc + b * $j38 + c
		$j38 = $j38 + 1
	}
	$acc = helper($acc)
	var $j39 = 0.U64
	while $j39 < a {
		$acc = $acc + b * $j39 + c
		$j39 = $j39 + 1
	}
	$acc = helper($acc)
	var $j40 = 0.U64
	while $j40 < a {
		$acc = $acc + b * $j40 + c
		$j40 = $j40 + 1
	}
	$acc = helper($acc)
	var $j41 = 0.U64
	while $j41 < a {
		$acc = $acc + b * $j41 + c
		$j41 = $j41 + 1
	}
	$acc = helper($acc)
	var $j42 = 0.U64
	while $j42 < a {
		$acc = $acc + b * $j42 + c
		$j42 = $j42 + 1
	}
	$acc = helper($acc)
	var $j43 = 0.U64
	while $j43 < a {
		$acc = $acc + b * $j43 + c
		$j43 = $j43 + 1
	}
	$acc = helper($acc)
	var $j44 = 0.U64
	while $j44 < a {
		$acc = $acc + b * $j44 + c
		$j44 = $j44 + 1
	}
	$acc = helper($acc)
	var $j45 = 0.U64
	while $j45 < a {
		$acc = $acc + b * $j45 + c
		$j45 = $j45 + 1
	}
	$acc = helper($acc)
	var $j46 = 0.U64
	while $j46 < a {
		$acc = $acc + b * $j46 + c
		$j46 = $j46 + 1
	}
	$acc = helper($acc)
	var $j47 = 0.U64
	while $j47 < a {
		$acc = $acc + b * $j47 + c
		$j47 = $j47 + 1
	}
	$acc = helper($acc)
	var $j48 = 0.U64
	while $j48 < a {
		$acc = $acc + b * $j48 + c
		$j48 = $j48 + 1
	}
	$acc = helper($acc)
	var $j49 = 0.U64
	while $j49 < a {
		$acc = $acc + b * $j49 + c
		$j49 = $j49 + 1
	}
	$acc = helper($acc)
	var $j50 = 0.U64
	while $j50 < a {
		$acc = $acc + b * $j50 + c
		$j50 = $j50 + 1
	}
	$acc = helper($acc)
	var $j51 = 0.U64
	while $j51 < a {
		$acc = $acc + b * $j51 + c
		$j51 = $j51 + 1
	}
	$acc = helper($acc)
	var $j52 = 0.U64
	while $j52 < a {
		$acc = $acc + b * $j52 + c
		$j52 = $j52 + 1
	}
	$acc = helper($acc)
	var $j53 = 0.U64
	while $j53 < a {
		$acc = $acc + b * $j53 + c
		$j53 = $j53 + 1
	}
	$acc = helper($acc)
	var $j54 = 0.U64
	while $j54 < a {
		$acc = $acc + b * $j54 + c
		$j54 = $j54 + 1
	}
	$acc = helper($acc)
	var $j55 = 0.U64
	while $j55 < a {
		$acc = $acc + b * $j55 + c
		$j55 = $j55 + 1
	}
	$acc = helper($acc)
	var $j56 = 0.U64
	while $j56 < a {
		$acc = $acc + b * $j56 + c
		$j56 = $j56 + 1
	}
	$acc = helper($acc)
	var $j57 = 0.U64
	while $j57 < a {
		$acc = $acc + b * $j57 + c
		$j57 = $j57 + 1
	}
	$acc = helper($acc)
	var $j58 = 0.U64
	while $j58 < a {
		$acc = $acc + b * $j58 + c
		$j58 = $j58 + 1
	}
	$acc = helper($acc)
	var $j59 = 0.U64
	while $j59 < a {
		$acc = $acc + b * $j59 + c
		$j59 = $j59 + 1
	}
	$acc = helper($acc)
	var $j60 = 0.U64
	while $j60 < a {
		$acc = $acc + b * $j60 + c
		$j60 = $j60 + 1
	}
	$acc = helper($acc)
	var $j61 = 0.U64
	while $j61 < a {
		$acc = $acc + b * $j61 + c
		$j61 = $j61 + 1
	}
	$acc = helper($acc)
	var $j62 = 0.U64
	while $j62 < a {
		$acc = $acc + b * $j62 + c
		$j62 = $j62 + 1
	}
	$acc = helper($acc)
	var $j63 = 0.U64
	while $j63 < a {
		$acc = $acc + b * $j63 + c
		$j63 = $j63 + 1
	}
	$acc = helper($acc)
	var $j64 = 0.U64
	while $j64 < a {
		$acc = $acc + b * $j64 + c
		$j64 = $j64 + 1
	}
	$acc = helper($acc)
	var $j65 = 0.U64
	while $j65 < a {
		$acc = $acc + b * $j65 + c
		$j65 = $j65 + 1
	}
	$acc = helper($acc)
	var $j66 = 0.U64
	while $j66 < a {
		$acc = $acc + b * $j66 + c
		$j66 = $j66 + 1
	}
	$acc = helper($acc)
	var $j67 = 0.U64
	while $j67 < a {
		$acc = $acc + b * $j67 + c
		$j67 = $j67 + 1
	}
	$acc = helper($acc)
	var $j68 = 0.U64
	while $j68 < a {
		$acc = $acc + b * $j68 + c
		$j68 = $j68 + 1
	}
	$acc = helper($acc)
	var $j69 = 0.U64
	while $j69 < a {
		$acc = $acc + b * $j69 + c
		$j69 = $j69 + 1
	}
	$acc = helper($acc)
	var $j70 = 0.U64
	while $j70 < a {
		$acc = $acc + b * $j70 + c
		$j70 = $j70 + 1
	}
	$acc = helper($acc)
	var $j71 = 0.U64
	while $j71 < a {
		$acc = $acc + b * $j71 + c
		$j71 = $j71 + 1
	}
	$acc = helper($acc)
	var $j72 = 0.U64
	while $j72 < a {
		$acc = $acc + b * $j72 + c
		$j72 = $j72 + 1
	}
	$acc = helper($acc)
	var $j73 = 0.U64
	while $j73 < a {
		$acc = $acc + b * $j73 + c
		$j73 = $j73 + 1
	}
	$acc = helper($acc)
	var $j74 = 0.U64
	while $j74 < a {
		$acc = $acc + b * $j74 + c
		$j74 = $j74 + 1
	}
	$acc = helper($acc)
	var $j75 = 0.U64
	while $j75 < a {
		$acc = $acc + b * $j75 + c
		$j75 = $j75 + 1
	}
	$acc = helper($acc)
	var $j76 = 0.U64
	while $j76 < a {
		$acc = $acc + b * $j76 + c
		$j76 = $j76 + 1
	}
	$acc = helper($acc)
	var $j77 = 0.U64
	while $j77 < a {
		$acc = $acc + b * $j77 + c
		$j77 = $j77 + 1
	}
	$acc = helper($acc)
	var $j78 = 0.U64
	while $j78 < a {
		$acc = $acc + b * $j78 + c
		$j78 = $j78 + 1
	}
	$acc = helper($acc)
	var $j79 = 0.U64
	while $j79 < a {
		$acc = $acc + b * $j79 + c
		$j79 = $j79 + 1
	}
	$acc = helper($acc)
	var $j80 = 0.U64
	while $j80 < a {
		$acc = $acc + b * $j80 + c
		$j80 = $j80 + 1
	}
	$acc = helper($acc)
	var $j81 = 0.U64
	while $j81 < a {
		$acc = $acc + b * $j81 + c
		$j81 = $j81 + 1
	}
	$acc = helper($acc)
	var $j82 = 0.U64
	while $j82 < a {
		$acc = $acc + b * $j82 + c
		$j82 = $j82 + 1
	}
	$acc = helper($acc)
	var $j83 = 0.U64
	while $j83 < a {
		$acc = $acc + b * $j83 + c
		$j83 = $j83 + 1
	}
	$acc = helper($acc)
	var $j84 = 0.U64
	while $j84 < a {
		$acc = $acc + b * $j84 + c
		$j84 = $j84 + 1
	}
	$acc = helper($acc)
	var $j85 = 0.U64
	while $j85 < a {
		$acc = $acc + b * $j85 + c
		$j85 = $j85 + 1
	}
	$acc = helper($acc)
	var $j86 = 0.U64
	while $j86 < a {
		$acc = $acc + b * $j86 + c
		$j86 = $j86 + 1
	}
	$acc = helper($acc)
	var $j87 = 0.U64
	while $j87 < a {
		$acc = $acc + b * $j87 + c
		$j87 = $j87 + 1
	}
	$acc = helper($acc)
	var $j88 = 0.U64
	while $j88 < a {
		$acc = $acc + b * $j88 + c
		$j88 = $j88 + 1
	}
	$acc = helper($acc)
	var $j89 = 0.U64
	while $j89 < a {
		$acc = $acc + b * $j89 + c
		$j89 = $j89 + 1
	}
	$acc = helper($acc)
	var $j90 = 0.U64
	while $j90 < a {
		$acc = $acc + b * $j90 + c
		$j90 = $j90 + 1
	}
	$acc = helper($acc)
	var $j91 = 0.U64
	while $j91 < a {
		$acc = $acc + b * $j91 + c
		$j91 = $j91 + 1
	}
	$acc = helper($acc)
	var $j92 = 0.U64
	while $j92 < a {
		$acc = $acc + b * $j92 + c
		$j92 = $j92 + 1
	}
	$acc = helper($acc)
	var $j93 = 0.U64
	while $j93 < a {
		$acc = $acc + b * $j93 + c
		$j93 = $j93 + 1
	}
	$acc = helper($acc)
	var $j94 = 0.U64
	while $j94 < a {
		$acc = $acc + b * $j94 + c
		$j94 = $j94 + 1
	}
	$acc = helper($acc)
	var $j95 = 0.U64
	while $j95 < a {
		$acc = $acc + b * $j95 + c
		$j95 = $j95 + 1
	}
	$acc = helper($acc)
	var $j96 = 0.U64
	while $j96 < a {
		$acc = $acc + b * $j96 + c
		$j96 = $j96 + 1
	}
	$acc = helper($acc)
	var $j97 = 0.U64
	while $j97 < a {
		$acc = $acc + b * $j97 + c
		$j97 = $j97 + 1
	}
	$acc = helper($acc)
	var $j98 = 0.U64
	while $j98 < a {
		$acc = $acc + b * $j98 + c
		$j98 = $j98 + 1
	}
	$acc = helper($acc)
	var $j99 = 0.U64
	while $j99 < a {
		$acc = $acc + b * $j99 + c
		$j99 = $j99 + 1
	}
	$acc = helper($acc)
	var $j100 = 0.U64
	while $j100 < a {
		$acc = $acc + b * $j100 + c
		$j100 = $j100 + 1
	}
	$acc = helper($acc)
	var $j101 = 0.U64
	while $j101 < a {
		$acc = $acc + b * $j101 + c
		$j101 = $j101 + 1
	}
	$acc = helper($acc)
	var $j102 = 0.U64
	while $j102 < a {
		$acc = $acc + b * $j102 + c
		$j102 = $j102 + 1
	}
	$acc = helper($acc)
	var $j103 = 0.U64
	while $j103 < a {
		$acc = $acc + b * $j103 + c
		$j103 = $j103 + 1
	}
	$acc = helper($acc)
	var $j104 = 0.U64
	while $j104 < a {
		$acc = $acc + b * $j104 + c
		$j104 = $j104 + 1
	}
	$acc = helper($acc)
	var $j105 = 0.U64
	while $j105 < a {
		$acc = $acc + b * $j105 + c
		$j105 = $j105 + 1
	}
	$acc = helper($acc)
	var $j106 = 0.U64
	while $j106 < a {
		$acc = $acc + b * $j106 + c
		$j106 = $j106 + 1
	}
	$acc = helper($acc)
	var $j107 = 0.U64
	while $j107 < a {
		$acc = $acc + b * $j107 + c
		$j107 = $j107 + 1
	}
	$acc = helper($acc)
	var $j108 = 0.U64
	while $j108 < a {
		$acc = $acc + b * $j108 + c
		$j108 = $j108 + 1
	}
	$acc = helper($acc)
	var $j109 = 0.U64
	while $j109 < a {
		$acc = $acc + b * $j109 + c
		$j109 = $j109 + 1
	}
	$acc = helper($acc)
	var $j110 = 0.U64
	while $j110 < a {
		$acc = $acc + b * $j110 + c
		$j110 = $j110 + 1
	}
	$acc = helper($acc)
	var $j111 = 0.U64
	while $j111 < a {
		$acc = $acc + b * $j111 + c
		$j111 = $j111 + 1
	}
	$acc = helper($acc)
	var $j112 = 0.U64
	while $j112 < a {
		$acc = $acc + b * $j112 + c
		$j112 = $j112 + 1
	}
	$acc = helper($acc)
	var $j113 = 0.U64
	while $j113 < a {
		$acc = $acc + b * $j113 + c
		$j113 = $j113 + 1
	}
	$acc = helper($acc)
	var $j114 = 0.U64
	while $j114 < a {
		$acc = $acc + b * $j114 + c
		$j114 = $j114 + 1
	}
	$acc = helper($acc)
	var $j115 = 0.U64
	while $j115 < a {
		$acc = $acc + b * $j115 + c
		$j115 = $j115 + 1
	}
	$acc = helper($acc)
	var $j116 = 0.U64
	while $j116 < a {
		$acc = $acc + b * $j116 + c
		$j116 = $j116 + 1
	}
	$acc = helper($acc)
	var $j117 = 0.U64
	while $j117 < a {
		$acc = $acc + b * $j117 + c
		$j117 = $j117 + 1
	}
	$acc = helper($acc)
	var $j118 = 0.U64
	while $j118 < a {
		$acc = $acc + b * $j118 + c
		$j118 = $j118 + 1
	}
	$acc = helper($acc)
	var $j119 = 0.U64
	while $j119 < a {
		$acc = $acc + b * $j119 + c
		$j119 = $j119 + 1
	}
	$acc = helper($acc)
	var $j120 = 0.U64
	while $j120 < a {
		$acc = $acc + b * $j120 + c
		$j120 = $j120 + 1
	}
	$acc = helper($acc)
	var $j121 = 0.U64
	while $j121 < a {
		$acc = $acc + b * $j121 + c
		$j121 = $j121 + 1
	}
	$acc = helper($acc)
	var $j122 = 0.U64
	while $j122 < a {
		$acc = $acc + b * $j122 + c
		$j122 = $j122 + 1
	}
	$acc = helper($acc)
	var $j123 = 0.U64
	while $j123 < a {
		$acc = $acc + b * $j123 + c
		$j123 = $j123 + 1
	}
	$acc = helper($acc)
	var $j124 = 0.U64
	while $j124 < a {
		$acc = $acc + b * $j124 + c
		$j124 = $j124 + 1
	}
	$acc = helper($acc)
	var $j125 = 0.U64
	while $j125 < a {
		$acc = $acc + b * $j125 + c
		$j125 = $j125 + 1
	}
	$acc = helper($acc)
	var $j126 = 0.U64
	while $j126 < a {
		$acc = $acc + b * $j126 + c
		$j126 = $j126 + 1
	}
	$acc = helper($acc)
	var $j127 = 0.U64
	while $j127 < a {
		$acc = $acc + b * $j127 + c
		$j127 = $j127 + 1
	}
	$acc = helper($acc)
	var $j128 = 0.U64
	while $j128 < a {
		$acc = $acc + b * $j128 + c
		$j128 = $j128 + 1
	}
	$acc = helper($acc)
	var $j129 = 0.U64
	while $j129 < a {
		$acc = $acc + b * $j129 + c
		$j129 = $j129 + 1
	}
	$acc = helper($acc)
	var $j130 = 0.U64
	while $j130 < a {
		$acc = $acc + b * $j130 + c
		$j130 = $j130 + 1
	}
	$acc = helper($acc)
	var $j131 = 0.U64
	while $j131 < a {
		$acc = $acc + b * $j131 + c
		$j131 = $j131 + 1
	}
	$acc = helper($acc)
	var $j132 = 0.U64
	while $j132 < a {
		$acc = $acc + b * $j132 + c
		$j132 = $j132 + 1
	}
	$acc = helper($acc)
	var $j133 = 0.U64
	while $j133 < a {
		$acc = $acc + b * $j133 + c
		$j133 = $j133 + 1
	}
	$acc = helper($acc)
	var $j134 = 0.U64
	while $j134 < a {
		$acc = $acc + b * $j134 + c
		$j134 = $j134 + 1
	}
	$acc = helper($acc)
	var $j135 = 0.U64
	while $j135 < a {
		$acc = $acc + b * $j135 + c
		$j135 = $j135 + 1
	}
	$acc = helper($acc)
	var $j136 = 0.U64
	while $j136 < a {
		$acc = $acc + b * $j136 + c
		$j136 = $j136 + 1
	}
	$acc = helper($acc)
	var $j137 = 0.U64
	while $j137 < a {
		$acc = $acc + b * $j137 + c
		$j137 = $j137 + 1
	}
	$acc = helper($acc)
	var $j138 = 0.U64
	while $j138 < a {
		$acc = $acc + b * $j138 + c
		$j138 = $j138 + 1
	}
	$acc = helper($acc)
	var $j139 = 0.U64
	while $j139 < a {
		$acc = $acc + b * $j139 + c
		$j139 = $j139 + 1
	}
	$acc = helper($acc)
	var $j140 = 0.U64
	while $j140 < a {
		$acc = $acc + b * $j140 + c
		$j140 = $j140 + 1
	}
	$acc = helper($acc)
	var $j141 = 0.U64
	while $j141 < a {
		$acc = $acc + b * $j141 + c
		$j141 = $j141 + 1
	}
	$acc = helper($acc)
	var $j142 = 0.U64
	while $j142 < a {
		$acc = $acc + b * $j142 + c
		$j142 = $j142 + 1
	}
	$acc = helper($acc)
	var $j143 = 0.U64
	while $j143 < a {
		$acc = $acc + b * $j143 + c
		$j143 = $j143 + 1
	}
	$acc = helper($acc)
	var $j144 = 0.U64
	while $j144 < a {
		$acc = $acc + b * $j144 + c
		$j144 = $j144 + 1
	}
	$acc = helper($acc)
	var $j145 = 0.U64
	while $j145 < a {
		$acc = $acc + b * $j145 + c
		$j145 = $j145 + 1
	}
	$acc = helper($acc)
	var $j146 = 0.U64
	while $j146 < a {
		$acc = $acc + b * $j146 + c
		$j146 = $j146 + 1
	}
	$acc = helper($acc)
	var $j147 = 0.U64
	while $j147 < a {
		$acc = $acc + b * $j147 + c
		$j147 = $j147 + 1
	}
	$acc = helper($acc)
	var $j148 = 0.U64
	while $j148 < a {
		$acc = $acc + b * $j148 + c
		$j148 = $j148 + 1
	}
	$acc = helper($acc)
	var $j149 = 0.U64
	while $j149 < a {
		$acc = $acc + b * $j149 + c
		$j149 = $j149 + 1
	}
	$acc = helper($acc)
	var $j150 = 0.U64
	while $j150 < a {
		$acc = $acc + b * $j150 + c
		$j150 = $j150 + 1
	}
	$acc = helper($acc)
	var $j151 = 0.U64
	while $j151 < a {
		$acc = $acc + b * $j151 + c
		$j151 = $j151 + 1
	}
	$acc = helper($acc)
	var $j152 = 0.U64
	while $j152 < a {
		$acc = $acc + b * $j152 + c
		$j152 = $j152 + 1
	}
	$acc = helper($acc)
	var $j153 = 0.U64
	while $j153 < a {
		$acc = $acc + b * $j153 + c
		$j153 = $j153 + 1
	}
	$acc = helper($acc)
	var $j154 = 0.U64
	while $j154 < a {
		$acc = $acc + b * $j154 + c
		$j154 = $j154 + 1
	}
	$acc = helper($acc)
	var $j155 = 0.U64
	while $j155 < a {
		$acc = $acc + b * $j155 + c
		$j155 = $j155 + 1
	}
	$acc = helper($acc)
	var $j156 = 0.U64
	while $j156 < a {
		$acc = $acc + b * $j156 + c
		$j156 = $j156 + 1
	}
	$acc = helper($acc)
	var $j157 = 0.U64
	while $j157 < a {
		$acc = $acc + b * $j157 + c
		$j157 = $j157 + 1
	}
	$acc = helper($acc)
	var $j158 = 0.U64
	while $j158 < a {
		$acc = $acc + b * $j158 + c
		$j158 = $j158 + 1
	}
	$acc = helper($acc)
	var $j159 = 0.U64
	while $j159 < a {
		$acc = $acc + b * $j159 + c
		$j159 = $j159 + 1
	}
	$acc = helper($acc)
	var $j160 = 0.U64
	while $j160 < a {
		$acc = $acc + b * $j160 + c
		$j160 = $j160 + 1
	}
	$acc = helper($acc)
	var $j161 = 0.U64
	while $j161 < a {
		$acc = $acc + b * $j161 + c
		$j161 = $j161 + 1
	}
	$acc = helper($acc)
	var $j162 = 0.U64
	while $j162 < a {
		$acc = $acc + b * $j162 + c
		$j162 = $j162 + 1
	}
	$acc = helper($acc)
	var $j163 = 0.U64
	while $j163 < a {
		$acc = $acc + b * $j163 + c
		$j163 = $j163 + 1
	}
	$acc = helper($acc)
	var $j164 = 0.U64
	while $j164 < a {
		$acc = $acc + b * $j164 + c
		$j164 = $j164 + 1
	}
	$acc = helper($acc)
	var $j165 = 0.U64
	while $j165 < a {
		$acc = $acc + b * $j165 + c
		$j165 = $j165 + 1
	}
	$acc = helper($acc)
	var $j166 = 0.U64
	while $j166 < a {
		$acc = $acc + b * $j166 + c
		$j166 = $j166 + 1
	}
	$acc = helper($acc)
	var $j167 = 0.U64
	while $j167 < a {
		$acc = $acc + b * $j167 + c
		$j167 = $j167 + 1
	}
	$acc = helper($acc)
	var $j168 = 0.U64
	while $j168 < a {
		$acc = $acc + b * $j168 + c
		$j168 = $j168 + 1
	}
	$acc = helper($acc)
	var $j169 = 0.U64
	while $j169 < a {
		$acc = $acc + b * $j169 + c
		$j169 = $j169 + 1
	}
	$acc = helper($acc)
	var $j170 = 0.U64
	while $j170 < a {
		$acc = $acc + b * $j170 + c
		$j170 = $j170 + 1
	}
	$acc = helper($acc)
	var $j171 = 0.U64
	while $j171 < a {
		$acc = $acc + b * $j171 + c
		$j171 = $j171 + 1
	}
	$acc = helper($acc)
	var $j172 = 0.U64
	while $j172 < a {
		$acc = $acc + b * $j172 + c
		$j172 = $j172 + 1
	}
	$acc = helper($acc)
	var $j173 = 0.U64
	while $j173 < a {
		$acc = $acc + b * $j173 + c
		$j173 = $j173 + 1
	}
	$acc = helper($acc)
	var $j174 = 0.U64
	while $j174 < a {
		$acc = $acc + b * $j174 + c
		$j174 = $j174 + 1
	}
	$acc = helper($acc)
	var $j175 = 0.U64
	while $j175 < a {
		$acc = $acc + b * $j175 + c
		$j175 = $j175 + 1
	}
	$acc = helper($acc)
	var $j176 = 0.U64
	while $j176 < a {
		$acc = $acc + b * $j176 + c
		$j176 = $j176 + 1
	}
	$acc = helper($acc)
	var $j177 = 0.U64
	while $j177 < a {
		$acc = $acc + b * $j177 + c
		$j177 = $j177 + 1
	}
	$acc = helper($acc)
	var $j178 = 0.U64
	while $j178 < a {
		$acc = $acc + b * $j178 + c
		$j178 = $j178 + 1
	}
	$acc = helper($acc)
	var $j179 = 0.U64
	while $j179 < a {
		$acc = $acc + b * $j179 + c
		$j179 = $j179 + 1
	}
	$acc = helper($acc)
	var $j180 = 0.U64
	while $j180 < a {
		$acc = $acc + b * $j180 + c
		$j180 = $j180 + 1
	}
	$acc = helper($acc)
	var $j181 = 0.U64
	while $j181 < a {
		$acc = $acc + b * $j181 + c
		$j181 = $j181 + 1
	}
	$acc = helper($acc)
	var $j182 = 0.U64
	while $j182 < a {
		$acc = $acc + b * $j182 + c
		$j182 = $j182 + 1
	}
	$acc = helper($acc)
	var $j183 = 0.U64
	while $j183 < a {
		$acc = $acc + b * $j183 + c
		$j183 = $j183 + 1
	}
	$acc = helper($acc)
	var $j184 = 0.U64
	while $j184 < a {
		$acc = $acc + b * $j184 + c
		$j184 = $j184 + 1
	}
	$acc = helper($acc)
	var $j185 = 0.U64
	while $j185 < a {
		$acc = $acc + b * $j185 + c
		$j185 = $j185 + 1
	}
	$acc = helper($acc)
	var $j186 = 0.U64
	while $j186 < a {
		$acc = $acc + b * $j186 + c
		$j186 = $j186 + 1
	}
	$acc = helper($acc)
	var $j187 = 0.U64
	while $j187 < a {
		$acc = $acc + b * $j187 + c
		$j187 = $j187 + 1
	}
	$acc = helper($acc)
	var $j188 = 0.U64
	while $j188 < a {
		$acc = $acc + b * $j188 + c
		$j188 = $j188 + 1
	}
	$acc = helper($acc)
	var $j189 = 0.U64
	while $j189 < a {
		$acc = $acc + b * $j189 + c
		$j189 = $j189 + 1
	}
	$acc = helper($acc)
	var $j190 = 0.U64
	while $j190 < a {
		$acc = $acc + b * $j190 + c
		$j190 = $j190 + 1
	}
	$acc = helper($acc)
	var $j191 = 0.U64
	while $j191 < a {
		$acc = $acc + b * $j191 + c
		$j191 = $j191 + 1
	}
	$acc = helper($acc)
	var $j192 = 0.U64
	while $j192 < a {
		$acc = $acc + b * $j192 + c
		$j192 = $j192 + 1
	}
	$acc = helper($acc)
	var $j193 = 0.U64
	while $j193 < a {
		$acc = $acc + b * $j193 + c
		$j193 = $j193 + 1
	}
	$acc = helper($acc)
	var $j194 = 0.U64
	while $j194 < a {
		$acc = $acc + b * $j194 + c
		$j194 = $j194 + 1
	}
	$acc = helper($acc)
	var $j195 = 0.U64
	while $j195 < a {
		$acc = $acc + b * $j195 + c
		$j195 = $j195 + 1
	}
	$acc = helper($acc)
	var $j196 = 0.U64
	while $j196 < a {
		$acc = $acc + b * $j196 + c
		$j196 = $j196 + 1
	}
	$acc = helper($acc)
	var $j197 = 0.U64
	while $j197 < a {
		$acc = $acc + b * $j197 + c
		$j197 = $j197 + 1
	}
	$acc = helper($acc)
	var $j198 = 0.U64
	while $j198 < a {
		$acc = $acc + b * $j198 + c
		$j198 = $j198 + 1
	}
	$acc = helper($acc)
	var $j199 = 0.U64
	while $j199 < a {
		$acc = $acc + b * $j199 + c
		$j199 = $j199 + 1
	}
	$acc = helper($acc)
	"loop_chain=200=${$acc.to_str()}"
}
