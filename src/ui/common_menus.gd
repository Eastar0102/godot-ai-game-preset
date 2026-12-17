extends RefCounted
## Menu pages every game needs: settings, credits, confirm dialog. Reusable as-is in new games.
## Text keys come from data/strings.json; credits from data/credits.json.

const MenuScreen := preload("res://src/ui/menu_screen.gd")
const UiTheme := preload("res://src/ui/ui_theme.gd")

const LANG_NAMES := {"ko": "한국어", "en": "English"}


## `on_reset`: called after the player confirms "reset progress" (pass Callable() to hide that button).
static func settings(on_reset: Callable) -> Control:
	var page := MenuScreen.new(Loc.t("menu_settings"), 600)
	page.add_slider(Loc.t("set_music"), Settings.music, func(v: float) -> void: Settings.set_value("music", v))
	page.add_slider(Loc.t("set_sfx"), Settings.sfx, func(v: float) -> void:
		Settings.set_value("sfx", v)
		Sfx.play("ui_focus"))
	if not OS.has_feature("web"):
		page.add_toggle(Loc.t("set_fullscreen"), Settings.fullscreen, func(on: bool) -> void: Settings.set_value("fullscreen", on))
	page.add_toggle(Loc.t("set_mute"), Settings.muted, func(on: bool) -> void: Settings.set_value("muted", on))
	var names: Array = []
	for l in Loc.LANGS:
		names.append(LANG_NAMES.get(l, l))
	page.add_choice(Loc.t("set_language"), names, Loc.LANGS.find(Loc.lang), func(i: int) -> void:
		Loc.set_lang(Loc.LANGS[i])
		Settings.save())
	if on_reset.is_valid():
		page.add_spacer(6)
		page.add_button(Loc.t("reset_progress"), func() -> void:
			Menus.open(func() -> Control:
				return confirm(Loc.t("confirm_reset"), func() -> void:
					on_reset.call()
					Menus.back())))
	page.add_spacer(6)
	page.add_button(Loc.t("back"), Menus.back)
	return page


static func credits() -> Control:
	var page := MenuScreen.new(Loc.t("menu_credits"), 640)
	var data: Dictionary = DataStore.get_data("credits")
	for section in data.get("sections", []):
		page.add_label(Loc.pick(section.get("title", "")), 18, UiTheme.C_ACCENT)
		for line in section.get("lines", []):
			page.add_label(Loc.pick(line), 18, UiTheme.C_TEXT)
		page.add_spacer(4)
	page.add_label(Loc.t("version") % ProjectSettings.get_setting("application/config/version", "0.0.0"), 14, UiTheme.C_DIM)
	page.add_spacer(4)
	page.add_button(Loc.t("back"), Menus.back)
	return page


static func confirm(question: String, on_yes: Callable) -> Control:
	var page := MenuScreen.new("", 480)
	page.add_label(question, 24)
	page.add_spacer(8)
	var row := page.add_row()
	# "No" first so an accidental Enter is harmless.
	var no := page.add_button(Loc.t("no"), Menus.back, false, row)
	var yes := page.add_button(Loc.t("yes"), on_yes, false, row)
	no.custom_minimum_size.x = 160
	yes.custom_minimum_size.x = 160
	return page
