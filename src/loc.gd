extends Node
## Localization (ko / en). UI strings live in data/strings.json; story and level text carry {"ko":…, "en":…} dicts.

signal changed

const LANGS := ["ko", "en"]

var lang := "ko"


func _ready() -> void:
	lang = "ko" if OS.get_locale_language() == "ko" else "en"


func set_lang(l: String) -> void:
	if l in LANGS and l != lang:
		lang = l
		changed.emit()


func toggle() -> void:
	set_lang(LANGS[(LANGS.find(lang) + 1) % LANGS.size()])


## UI string by key. Falls back to English, then to the key itself.
func t(key: String) -> String:
	var table: Dictionary = DataStore.get_value("strings", lang, {})
	if table.has(key):
		return str(table[key])
	return str(DataStore.get_value("strings", "en", {}).get(key, key))


## Picks the current language from a {"ko": …, "en": …} dictionary (plain strings pass through).
func pick(v: Variant) -> String:
	if typeof(v) == TYPE_DICTIONARY:
		return str(v.get(lang, v.get("en", "")))
	return str(v) if v != null else ""
