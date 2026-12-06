extends RefCounted

const BUYER_ORDER := ["selvar","namar","kavren","ostara","demer"]


func run_month(countries: Dictionary) -> Array[Dictionary]:
	var trades: Array[Dictionary] = []
	for buyer_id: String in BUYER_ORDER:
		var buyer: Dictionary = countries[buyer_id]
		var preferences: Dictionary = buyer.get("supplier_preferences",{})
		var priorities: Array = buyer.get("buy_priorities",[])
		for good_variant: Variant in priorities:
			var good := str(good_variant)
			var target: int = int(buyer.targets.get(good,0))
			var buyer_stock: int = int(buyer.stock.get(good,0))
			var gap: int = target-buyer_stock
			if gap <= 0:
				continue
			var sellers: Array = preferences.get(good,[])
			for seller_variant: Variant in sellers:
				var seller_id := str(seller_variant)
				if not countries.has(seller_id) or seller_id == buyer_id or seller_id == "player":
					continue
				var seller: Dictionary = countries[seller_id]
				var reserve: int = int(seller.targets.get(good,0))
				var surplus: int = int(seller.stock.get(good,0))-reserve
				if surplus <= 0:
					continue
				var quantity: int = mini(gap,surplus)
				seller.stock[good] = int(seller.stock.get(good,0))-quantity
				buyer.stock[good] = int(buyer.stock.get(good,0))+quantity
				trades.append({
					"buyer":buyer_id,
					"seller":seller_id,
					"good":good,
					"quantity":quantity,
				})
				gap -= quantity
				if gap <= 0:
					break
	return trades
