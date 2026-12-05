app [run!] { pf: platform "../../platform/main.roc" }
Item : { id : U64, name : Str, active : Bool, score : U64 }
run! : Str => Str
run! = |input| {
	count = 500.U64 + Str.count_utf8_bytes(input)
	var $items = List.with_capacity(count)
	var $i = 0.U64
	while $i < count {
		item : Item
		item = { id: $i, name: "item_${$i.to_str()}", active: $i % 2 == 0, score: $i * 17 }
		$items = List.append($items, item)
		$i = $i + 1
	}
	var $total_bytes = 0.U64
	var $rep = 0.U64
	while $rep < 4000 {
		encoded = Json.to_str($items)
		$total_bytes = $total_bytes + Str.count_utf8_bytes(encoded)
		$rep = $rep + 1
	}
	"json=${$total_bytes.to_str()}"
}
