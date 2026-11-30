class_name RDData
extends RefCounted
## Loads all data-driven definitions (heroes, cards, items, waves, map, balance) from res://data/*.json.
## Pure data: no engine nodes, safe for the headless core and for tests.

var heroes: Dictionary = {}       # id -> hero def
var hero_order: Array = []        # ids in file order
var exp_curve: Dictionary = {}
var cards: Dictionary = {}        # id -> card def
var card_order: Array = []
var items: Dictionary = {}        # id -> item def
var item_order: Array = []
var paths: Dictionary = {}        # hero id -> [ {name, items[]} x3 ]
var decks: Dictionary = {}        # deck preset id -> {name, selectable, style, key_cards, cards{id: n}}
var default_deck: String = "legacy"
var deck_size: int = 24
var max_copies: int = 4
var waves: Dictionary = {}
var map: Dictionary = {}
var balance: Dictionary = {}


static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("RDData: missing file " + path)
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed == null:
		push_error("RDData: invalid JSON in " + path)
		return {}
	return parsed


## balance_overrides lets tests / debug panel tweak rule constants without editing files.
static func load_default(balance_overrides: Dictionary = {}) -> RDData:
	var d := RDData.new()
	var h: Dictionary = read_json("res://data/heroes.json")
	d.exp_curve = h.get("exp_curve", {})
	for hd in h.get("heroes", []):
		d.heroes[hd["id"]] = hd
		d.hero_order.append(hd["id"])
	var c: Dictionary = read_json("res://data/cards.json")
	for cd in c.get("cards", []):
		d.cards[cd["id"]] = cd
		d.card_order.append(cd["id"])
	d.decks = c.get("decks", {})
	d.default_deck = String(c.get("default_deck", "legacy"))
	d.deck_size = int(c.get("deck_size", 24))
	d.max_copies = int(c.get("max_copies", 4))
	if not d.decks.has(d.default_deck):
		d.decks[d.default_deck] = {"name": "Standard", "selectable": false, "style": "", "key_cards": [], "cards": d.deck_counts()}
	for did in d.decks:
		var problems := d.validate_deck(did)
		if not problems.is_empty():
			push_error("RDData: deck '%s' invalid: %s" % [did, ", ".join(problems)])
	var it: Dictionary = read_json("res://data/items.json")
	for idef in it.get("items", []):
		d.items[idef["id"]] = idef
		d.item_order.append(idef["id"])
	d.paths = it.get("paths", {})
	d.waves = read_json("res://data/waves.json")
	d.map = read_json("res://data/map.json")
	d.balance = read_json("res://data/balance.json")
	for k in balance_overrides:
		d.balance[k] = balance_overrides[k]
	return d


## The 24-card starter list (unshuffled), expanded from per-card counts.
func starter_deck() -> Array:
	var deck: Array = []
	for cid in card_order:
		for i in int(cards[cid].get("count", 0)):
			deck.append(cid)
	return deck


func deck_counts(deck_id: String = "") -> Dictionary:
	var out := {}
	if deck_id == "" or not decks.has(deck_id):
		for cid in card_order:
			out[cid] = int(cards[cid].get("count", 0))
		return out
	var dc: Dictionary = decks[deck_id]["cards"]
	for cid in card_order:
		out[cid] = int(dc.get(cid, 0))
	return out


## Unshuffled list for a deck preset, always in card_order (legacy == starter_deck(), so the
## shuffle of legacy matches is byte-for-byte the pre-preset build).
func deck_list(deck_id: String) -> Array:
	var counts := deck_counts(deck_id if decks.has(deck_id) else default_deck)
	var out: Array = []
	for cid in card_order:
		for i in int(counts.get(cid, 0)):
			out.append(cid)
	return out


func resolve_deck_id(deck_id: String) -> String:
	return deck_id if decks.has(deck_id) else default_deck


func deck_name(deck_id: String) -> String:
	return String(decks.get(resolve_deck_id(deck_id), {}).get("name", deck_id))


func selectable_decks() -> Array:
	var out: Array = []
	for did in decks:
		if bool(decks[did].get("selectable", false)):
			out.append(did)
	return out


func validate_deck(deck_id: String) -> Array:
	var problems: Array = []
	var dc: Dictionary = decks[deck_id].get("cards", {})
	var total := 0
	for cid in dc:
		if not cards.has(cid):
			problems.append("unknown card %s" % cid)
		elif int(dc[cid]) > max_copies:
			problems.append("%s x%d > %d copies" % [cid, int(dc[cid]), max_copies])
		total += int(dc[cid])
	if total != deck_size:
		problems.append("%d cards (needs %d)" % [total, deck_size])
	return problems


func card_name(cid: String) -> String:
	return String(cards.get(cid, {}).get("name", cid))


func hero_name(hid: String) -> String:
	return String(heroes.get(hid, {}).get("name", hid))


func exp_needed(level: int) -> float:
	return float(exp_curve.get("base", 120)) + float(exp_curve.get("per_level", 80)) * float(level - 1)


func max_level() -> int:
	return int(exp_curve.get("max_level", 10))
