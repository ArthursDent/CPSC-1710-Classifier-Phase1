extends RefCounted

const TREASURY_RESERVE := 250


func take_turn(model) -> Array[Dictionary]:
	var decisions: Array[Dictionary] = []
	_place_exports(model,decisions)
	_place_imports(model,decisions)
	for decision: Dictionary in decisions:
		var contract: Dictionary = {}
		for candidate: Dictionary in model.contracts:
			if candidate.type == decision.type and candidate.good == decision.good and candidate.status in ["staged","pending"]:
				contract = candidate
				break
		if not contract.is_empty():
			var dispatched: Dictionary = model.dispatch_rts_contract(contract)
			if not dispatched.ok:
				model.event_log.append("Blue RTS trade rejected: " + dispatched.error)
		model.event_log.append("Blue %s %d %s at %dg each" % [
			"exports" if decision.type == "export" else "imports",
			decision.quantity,
			model.Goods[decision.good].name,
			decision.unit_price,
		])
	if decisions.is_empty():
		model.event_log.append("Blue found no profitable trade this month")
	return decisions


func simulate(model, months: int) -> Dictionary:
	var starting_treasury: int = model.treasury
	var accepted_orders := 0
	for _month in maxi(0,months):
		accepted_orders += take_turn(model).size()
		model.advance_month()
	return {
		"months":maxi(0,months),
		"starting_treasury":starting_treasury,
		"ending_treasury":model.treasury,
		"net_gold":model.treasury-starting_treasury,
		"accepted_orders":accepted_orders,
	}


func _market_capacity(model, country_id: String, good: String) -> int:
	var country: Dictionary = model.countries[country_id]
	var stock: int = int(country.stock.get(good,0))
	var target_gap: int = int(country.targets.get(good,0))-stock
	var demand_gap: int = int(country.demand.get(good,0))-stock
	return maxi(0,maxi(target_gap,demand_gap))


func _place_exports(model, decisions: Array[Dictionary]) -> void:
	for good_variant: Variant in model.Goods:
		var good := str(good_variant)
		var available: int = int(model.hub_stock.get(good,0))
		if available <= 0:
			continue
		var best_country := ""
		var best_quantity := 0
		var best_price := 0
		var best_revenue := 0
		for country_id_variant: Variant in model.countries:
			var country_id := str(country_id_variant)
			if country_id == "player":
				continue
			var quantity: int = mini(available,_market_capacity(model,country_id,good))
			if quantity <= 0:
				continue
			if model.rts_world != null and quantity < 10:
				continue
			var unit_price: int = int(model.quote(country_id,good,"sell").unit_price)
			var revenue := quantity*unit_price
			if revenue > best_revenue:
				best_country = country_id
				best_quantity = quantity
				best_price = unit_price
				best_revenue = revenue
		if best_country == "":
			continue
		var result: Dictionary = model.accept_export(best_country,good,best_quantity,false)
		if result.ok:
			decisions.append({
				"type":"export",
				"good":good,
				"country":best_country,
				"quantity":best_quantity,
				"unit_price":best_price,
			})


func _pending_imports(model) -> Dictionary:
	var reserved := {}
	var pending_goods := {}
	for contract: Dictionary in model.contracts:
		if contract.type != "import" or contract.status != "pending":
			continue
		var good: String = contract.good
		pending_goods[good] = true
		if not reserved.has(contract.country):
			reserved[contract.country] = {}
		reserved[contract.country][good] = int(reserved[contract.country].get(good,0))+int(contract.quantity)
	return {"reserved":reserved,"goods":pending_goods}


func _place_imports(model, decisions: Array[Dictionary]) -> void:
	var pending: Dictionary = _pending_imports(model)
	for good_variant: Variant in model.Goods:
		var good := str(good_variant)
		if pending.goods.has(good):
			continue
		var best_seller := ""
		var best_buyer := ""
		var best_quantity := 0
		var best_cost := 0
		var best_unit_profit := 0
		var best_profit := 0
		for seller_id_variant: Variant in model.countries:
			var seller_id := str(seller_id_variant)
			if seller_id == "player":
				continue
			var seller: Dictionary = model.countries[seller_id]
			var supply: int = int(seller.stock.get(good,0))+int(seller.production.get(good,0))-int(seller.targets.get(good,0))
			supply -= int(pending.reserved.get(seller_id,{}).get(good,0))
			if supply <= 0:
				continue
			var unit_cost: int = int(model.quote(seller_id,good,"buy").unit_price)
			if unit_cost <= 0:
				continue
			for buyer_id_variant: Variant in model.countries:
				var buyer_id := str(buyer_id_variant)
				if buyer_id == "player" or buyer_id == seller_id:
					continue
				var quantity: int = mini(supply,_market_capacity(model,buyer_id,good))
				if quantity <= 0:
					continue
				if model.rts_world != null and quantity < 10:
					continue
				var unit_revenue: int = int(model.quote(buyer_id,good,"sell").unit_price)
				var unit_profit := unit_revenue-unit_cost
				if unit_profit <= 0:
					continue
				var affordable: int = maxi(0,model.treasury-TREASURY_RESERVE)/unit_cost
				quantity = mini(quantity,affordable)
				var profit := quantity*unit_profit
				if quantity > 0 and profit > best_profit:
					best_seller = seller_id
					best_buyer = buyer_id
					best_quantity = quantity
					best_cost = unit_cost
					best_unit_profit = unit_profit
					best_profit = profit
		if best_seller == "":
			continue
		var result: Dictionary = model.accept_import(best_seller,good,best_quantity,best_cost,false)
		if result.ok:
			result.contract["planned_buyer"] = best_buyer
			result.contract["expected_unit_profit"] = best_unit_profit
			decisions.append({
				"type":"import",
				"good":good,
				"country":best_seller,
				"planned_buyer":best_buyer,
				"quantity":best_quantity,
				"unit_price":best_cost,
				"expected_profit":best_profit,
			})
			if not pending.reserved.has(best_seller):
				pending.reserved[best_seller] = {}
			pending.reserved[best_seller][good] = int(pending.reserved[best_seller].get(good,0))+best_quantity
			pending.goods[good] = true
