extends "res://tests/test_production.gd"

# The fast half of test_production (sheet values, placement, refunds) so it runs by default;
# the world half stays in SOAK as `production`.
func _run() -> void:
	_rules()
	if failures == 0:
		print("PASS: production rules")
	quit(1 if failures else 0)
