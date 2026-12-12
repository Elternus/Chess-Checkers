class_name BossTutorialTabs
extends TabContainer
## Повесьте на TabContainer сцены обучения. Вкладка боссфайта доступна
## только если этот боссфайт открыт (BossFights.is_unlocked).
##
## Вкладки сопоставляются с боссфайтами по ИМЕНИ узла-вкладки (дочернего Control).
## Имена и id боссфайтов правятся в инспекторе (tab_to_boss).

## Имя узла вкладки -> id боссфайта ("chess" | "checkers" | "chapaev").
@export var tab_to_boss: Dictionary = {
	"Теневой орден": "chess",
	"Железный легион": "checkers",
	"Алый батальон": "chapaev",
}
## true — закрытые вкладки скрыты совсем, false — видны, но неактивны.
@export var hide_locked_tabs: bool = false
## Добавляется к названию закрытой вкладки (если она видна).
@export var locked_title_suffix: String = " 🔒"

var _original_titles: Dictionary = {}   # индекс вкладки -> исходное название


func _ready() -> void:
	refresh()


## Пересчитать доступность вкладок. Можно вызывать вручную (например, при открытии сцены).
func refresh() -> void:
	for i in range(get_tab_count()):
		var tab := get_tab_control(i)
		if tab == null or not tab_to_boss.has(String(tab.name)):
			continue
		var unlocked: bool = BossFights.is_unlocked(String(tab_to_boss[String(tab.name)]))
		_apply_tab_state(i, unlocked)
	_ensure_valid_current_tab()


func _apply_tab_state(index: int, unlocked: bool) -> void:
	if not _original_titles.has(index):
		_original_titles[index] = get_tab_title(index)
	set_tab_disabled(index, not unlocked)
	set_tab_hidden(index, hide_locked_tabs and not unlocked)
	var title: String = _original_titles[index]
	set_tab_title(index, title if unlocked else title + locked_title_suffix)


## Если открытая вкладка оказалась закрытой — переключаемся на первую доступную.
func _ensure_valid_current_tab() -> void:
	var current := current_tab
	if current >= 0 and current < get_tab_count() \
			and not is_tab_disabled(current) and not is_tab_hidden(current):
		return
	for i in range(get_tab_count()):
		if not is_tab_disabled(i) and not is_tab_hidden(i):
			current_tab = i
			return
