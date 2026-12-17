extends Node2D
## Stub game made by tools/new_game.py: a title screen with the kit's menus. Replace with the real game.

const MenuScreen := preload("res://src/ui/menu_screen.gd")
const CommonMenus := preload("res://src/ui/common_menus.gd")


func _ready() -> void:
	Loc.changed.connect(queue_redraw)
	Menus.open(_title)


func _title() -> Control:
	var page := MenuScreen.new(Loc.t("game_title"), 380)
	page.add_button(Loc.t("menu_settings"), func() -> void: Menus.open(func() -> Control: return CommonMenus.settings(Callable())))
	page.add_button(Loc.t("menu_credits"), func() -> void: Menus.open(CommonMenus.credits))
	if not OS.has_feature("web"):
		page.add_button(Loc.t("menu_quit"), func() -> void: Settings.quit())
	return page


func studio_state() -> Dictionary:
	return {"mode": "title", "menus": Menus.depth()}
