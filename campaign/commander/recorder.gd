extends RefCounted

# Writes one commander match as JSON Lines (planning/enemy-commander.md):
# manifest.json, decisions.jsonl, execution.jsonl, outcome.jsonl,
# evaluation.jsonl (full world state, never shown to a commander) and
# inputs.jsonl (every order from both sides, for replay). Floats are written at
# full precision so a replay reads back exactly what was issued.

const FILES := ["decisions","execution","outcome","evaluation","inputs","scenario"] # scenario: scheduled events (raids, expansions)
const ROOT := "res://data/matches"
const SCHEMA_VERSION := 1 # Increment when recorded unit/order types change.

var folder := ""
var _files := {}

func open(match_id: String, manifest: Dictionary) -> bool:
	if OS.has_feature("commercial"): return false
	folder = ProjectSettings.globalize_path(ROOT if OS.has_feature("editor") else "user://replays").path_join(match_id)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return false
	var file := FileAccess.open(folder.path_join("manifest.json"),FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(plain(manifest.merged({"schema_version":SCHEMA_VERSION},true)),"  ",false,true))
	file.close()
	for key: String in FILES:
		_files[key] = FileAccess.open(folder.path_join(key+".jsonl"),FileAccess.WRITE)
		if _files[key] == null:
			return false
	return true

func write(key: String, record: Dictionary) -> void:
	if _files.has(key):
		_files[key].store_line(JSON.stringify(plain(record),"",false,true))
		# A provider may block until the runner's wall timeout kills the process.
		# Completed rows must be on disk before starting the next request.
		_files[key].flush()

func close() -> void:
	for key: String in _files:
		_files[key].close()
	_files.clear()

# JSON-safe copy: vectors become [x, y] lists.
static func plain(value: Variant) -> Variant:
	match typeof(value):
		TYPE_VECTOR2:
			return [value.x,value.y]
		TYPE_PACKED_VECTOR2_ARRAY:
			return Array(value).map(func(p): return [p.x,p.y])
		TYPE_DICTIONARY:
			var out := {}
			for key in value:
				out[str(key)] = plain(value[key])
			return out
		TYPE_ARRAY:
			return value.map(func(v): return plain(v))
	return value

static func read_lines(path: String) -> Array:
	var rows := []
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null:
		return rows
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line != "":
			rows.append(JSON.parse_string(line))
	return rows
