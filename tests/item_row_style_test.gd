extends Node

## Equipped rows opt in with "swap_label_styles": the slot (top) takes the
## muted style with no colour override and the item (subtitle) below takes
## the prominent style with the label colour. Rows without the flag (for
## example the equip slot chooser in universe.gd) and rows without a
## subtitle keep the default styles, including on a reused row instance.

const ITEM_COLOR: Color = Color(0.25, 0.5, 0.75)
const OTHER_COLOR: Color = Color(0.75, 0.25, 0.125)

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var row_scene: PackedScene = load("res://scenes/hud/item_row.tscn")
	var row: HudItemRow = row_scene.instantiate() as HudItemRow
	add_child(row)
	await get_tree().process_frame
	var name_label: Label = row.get_node("%NameLabel") as Label
	var subtitle_label: Label = row.get_node("%SubtitleLabel") as Label
	var rich_text_label: RichTextLabel = (
			row.get_node("%RichTextLabel") as RichTextLabel)

	# Flagged row with a subtitle: slot muted with no override, item
	# prominent with the label colour.
	row.setup({
		"text": "Main Hand",
		"subtitle": "Long Sword",
		"label_color": ITEM_COLOR,
		"swap_label_styles": true,
	})
	_expect_label_style(
			name_label, &"HudRowSuffix", ITEM_COLOR, false,
			"A flagged row's slot label")
	_expect_label_style(
			subtitle_label, &"HudRowLabel", ITEM_COLOR, true,
			"A flagged row's item label")
	_expect(
			name_label.text == "Main Hand"
			and subtitle_label.text == "Long Sword"
			and name_label.visible and subtitle_label.visible,
			"A flagged row should keep its texts and show both labels.")

	# Reusing the same row without the flag (the equip slot chooser shape)
	# restores the default styles and applies the new label colour to both.
	row.setup({
		"text": "Left Finger",
		"subtitle": "Empty",
		"label_color": OTHER_COLOR,
	})
	_expect_label_style(
			name_label, &"HudRowLabel", OTHER_COLOR, true,
			"An unflagged row's top label after a flagged row")
	_expect_label_style(
			subtitle_label, &"HudRowSuffix", OTHER_COLOR, true,
			"An unflagged row's subtitle label after a flagged row")

	# Reusing the same row with the flag but no subtitle keeps the default
	# styles.
	row.setup({
		"text": "Sword",
		"label_color": ITEM_COLOR,
		"swap_label_styles": true,
	})
	_expect_label_style(
			name_label, &"HudRowLabel", ITEM_COLOR, true,
			"A flagged row without a subtitle's top label")
	_expect_label_style(
			subtitle_label, &"HudRowSuffix", ITEM_COLOR, true,
			"A flagged row without a subtitle's subtitle label")
	_expect(
			not subtitle_label.visible,
			"A row without a subtitle should hide the subtitle label.")

	# A flagged white row clears the colour overrides left by coloured rows.
	row.setup({
		"text": "Main Hand",
		"subtitle": "Long Sword",
		"label_color": Color.WHITE,
		"swap_label_styles": true,
	})
	_expect_label_style(
			name_label, &"HudRowSuffix", ITEM_COLOR, false,
			"A flagged white row's slot label")
	_expect_label_style(
			subtitle_label, &"HudRowLabel", ITEM_COLOR, false,
			"A flagged white row's item label")

	# And an unflagged white row after it restores the default variations
	# with no overrides (the reverse reuse order).
	row.setup({"text": "Sword", "label_color": Color.WHITE})
	_expect_label_style(
			name_label, &"HudRowLabel", ITEM_COLOR, false,
			"An unflagged white row's top label after a flagged row")
	_expect_label_style(
			subtitle_label, &"HudRowSuffix", ITEM_COLOR, false,
			"An unflagged white row's subtitle label after a flagged row")

	# BBCode rows are unaffected even when flagged.
	row.setup({
		"text": "[b]Journal entry[/b]",
		"subtitle": "Should stay muted",
		"label_color": ITEM_COLOR,
		"swap_label_styles": true,
		"bbcode": true,
	})
	_expect(
			rich_text_label.visible and not name_label.visible
			and rich_text_label.text == "[b]Journal entry[/b]",
			"A BBCode row should show its rich text instead of the name label.")
	_expect_label_style(
			subtitle_label, &"HudRowSuffix", ITEM_COLOR, true,
			"A flagged BBCode row's subtitle label")
	_expect(
			name_label.theme_type_variation == &"HudRowLabel",
			"A flagged BBCode row's hidden name label should keep the "
			+ "default variation.")

	# Reusing the same row for a flagged row again after BBCode restores the
	# swapped styles.
	row.setup({
		"text": "Main Hand",
		"subtitle": "Long Sword",
		"label_color": ITEM_COLOR,
		"swap_label_styles": true,
	})
	_expect_label_style(
			name_label, &"HudRowSuffix", ITEM_COLOR, false,
			"A flagged row's slot label after a BBCode row")
	_expect_label_style(
			subtitle_label, &"HudRowLabel", ITEM_COLOR, true,
			"A flagged row's item label after a BBCode row")

	# The equipped-row builder is the producer that opts in.
	var hud: Hud = Hud.new()
	var item_data: ItemData = ItemData.new()
	item_data.name = "Long Sword"
	var item: Item = Item.new()
	item.data = item_data
	var equipped_row: Dictionary = hud._make_equipped_row(item, "Main Hand")
	_expect(
			equipped_row.get("text") == "Main Hand"
			and equipped_row.get("subtitle") == item.get_panel_name()
			and equipped_row.get("swap_label_styles") == true,
			"The equipped-row builder should flag its rows for the swap.")
	hud.free()
	item.free()
	row.free()

	if failures.is_empty():
		print("Item row style tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _expect_label_style(the_label: Label, variation: StringName,
		override_color: Color, expect_override: bool, context: String) -> void:
	_expect(
			the_label.theme_type_variation == variation,
			"%s should use %s (got %s)." % [
				context, String(variation),
				String(the_label.theme_type_variation)])
	if expect_override:
		_expect(
				the_label.has_theme_color_override("font_color")
				and the_label.get_theme_color("font_color") == override_color,
				"%s should carry the label colour override." % context)
	else:
		_expect(
				not the_label.has_theme_color_override("font_color"),
				"%s should have no colour override." % context)


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
