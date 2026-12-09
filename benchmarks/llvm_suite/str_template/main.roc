app [run!] { pf: platform "../../platform/main.roc" }

get_u8 : List(U8), U64 -> U8
get_u8 = |xs, i|
	match List.get(xs, i) {
		Ok(v) => v
		Err(_) => 0
	}

region_name : U64 -> Str
region_name = |r|
	if r == 0 {
		"us-east"
	} else if r == 1 {
		"us-west"
	} else if r == 2 {
		"eu-central"
	} else if r == 3 {
		"ap-south"
	} else {
		"sa-east"
	}

status_name : U64 -> Str
status_name = |s|
	if s == 0 {
		"ok"
	} else if s == 1 {
		"warn"
	} else {
		"retry"
	}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	rows = 60000.U64 + extra * 1000

	var $out = Str.with_capacity(rows * 80)
	$out = Str.concat($out, "<table>\n")

	var $state = 0x4242424212345679.U64.plus_wrap(extra * 4099)
	var $i = 0.U64
	while $i < rows {
		$state = $state.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)
		reg = ($state.shr_wrap(24)) % 5
		stat = ($state.shr_wrap(16)) % 3
		qty = (($state.shr_wrap(8)) % 97) + 1
		price = (($state.shr_wrap(32)) % 5000) + 100

		$out = Str.concat($out, "<tr><td>")
		$out = Str.concat($out, $i.to_str())
		$out = Str.concat($out, "</td><td>")
		$out = Str.concat($out, region_name(reg))
		$out = Str.concat($out, "</td><td>")
		$out = Str.concat($out, status_name(stat))
		$out = Str.concat($out, "</td><td>")
		$out = Str.concat($out, qty.to_str())
		$out = Str.concat($out, "</td><td>")
		$out = Str.concat($out, price.to_str())
		$out = Str.concat($out, "</td></tr>\n")
		$i = $i + 1
	}

	$out = Str.concat($out, "</table>\n")
	bytes = Str.to_utf8($out)
	blen = List.len(bytes)
	var $chk = 0.U64
	var $k = 0.U64
	while $k < blen {
		$chk = $chk.times_wrap(131).plus_wrap(get_u8(bytes, $k).to_u64())
		$k = $k + 1
	}

	"str_template=${rows.to_str()}:${blen.to_str()}:${$chk.to_str()}"
}
