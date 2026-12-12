extends SceneTree

const Economy := preload("res://campaign/economy.gd")
const TICK := 1.0 / 60.0

var failures := 0


func _initialize() -> void:
	test_income()
	test_spending()
	test_ammo_stockpiles()
	if failures == 0:
		print("PASS: epoch income and spending")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func test_income() -> void:
	var economy := Economy.new()
	check(economy.gold == 300.0, "starting funds")
	economy.step(30.0)
	check(is_equal_approx(economy.gold, 312.5), "income accrues continuously within an epoch")
	economy.step(90.0)
	check(is_equal_approx(economy.gold, 350.0), "first epoch income")
	check(is_equal_approx(economy.income_per_minute, 26.25), "rate advances at the boundary")
	economy.step(180.0)
	check(is_equal_approx(economy.gold, 430.0625), "each portion earns its own epoch rate")
	var single_step := Economy.new()
	single_step.step(300.0)
	check(is_equal_approx(single_step.gold, economy.gold), "accelerated time matches partial steps")
	var ticked := Economy.new()
	for tick in range(7200):
		ticked.step(TICK)
	check(is_equal_approx(ticked.income_per_minute, 26.25), "60 Hz clock reaches epoch on time")


func test_spending() -> void:
	var economy := Economy.new()
	check(economy.spend(120.0) and economy.gold == 180.0, "spend debits once")
	check(not economy.spend(181.0) and economy.gold == 180.0, "insufficient gold rejected without change")
	check(not economy.spend(-5.0) and not economy.spend(INF) and economy.gold == 180.0, "negative and infinite amounts rejected")
	economy.step(0.0)
	check(economy.gold == 180.0, "paused time earns nothing")


func test_ammo_stockpiles() -> void:
	var economy := Economy.new()
	check(economy.stockpiles.ammo_bullets == 0 and economy.stockpiles.ammo_shells == 0 and economy.stockpiles.ammo_rockets == 0,
		"fresh economy starts with 0 basic ammo stockpiles")
	Economy.seed_starting_ammo(economy)
	check(economy.stockpiles.ammo_bullets == 9000 and economy.stockpiles.ammo_shells == 300 and economy.stockpiles.ammo_rockets == 1200,
		"seed_starting_ammo seeds Bullets/Shells/Rockets from settings")
	check(economy.spend_stockpile({"ammo_bullets": 150, "ammo_shells": 10, "ammo_rockets": 25}), "spend_stockpile debits basic ammo")
	check(economy.stockpiles.ammo_bullets == 8850 and economy.stockpiles.ammo_shells == 290 and economy.stockpiles.ammo_rockets == 1175,
		"basic ammo stockpile balances after spend")
	economy.refund_stockpile({"ammo_bullets": 150, "ammo_shells": 10, "ammo_rockets": 25})
	check(economy.stockpiles.ammo_bullets == 9000 and economy.stockpiles.ammo_shells == 300 and economy.stockpiles.ammo_rockets == 1200,
		"refund_stockpile restores basic ammo")
