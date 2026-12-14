extends "res://scripts/tools/test_autochess_tab.gd"
## Title -> new game -> shop -> debug console. Inherits isolated slot names.
const PLACE := preload("res://scripts/island/hillside_token_shop.gd")
const HERO := preload("res://scripts/world_character_controller.gd")


func _type_command(input: LineEdit, command: String) -> void:
	input.text = command
	input.grab_focus()
	_key(KEY_ENTER)
	await _frames()


func _exercise() -> void:
	var island := current_scene
	var p: HERO = island.player
	var menu = island._escape_menu
	var k = menu.token_shop_keeper
	var store = k.store
	var deck = menu._debug_console
	test(deck != null and not deck.visible and store.tokens == 0, "debug console closed on spawn")
	if deck == null:
		return
	var before := Input.mouse_mode
	_key(KEY_QUOTELEFT)
	await _frames()
	test(deck.visible and paused and deck._line.has_focus(), "grave key opens and focuses console")
	await _type_command(deck._line, "token add 10")
	test(store.tokens == 10 and store.awarded_days.is_empty(), "Enter grants 10 without a victory")
	for invalid in ["token add -1", "token add 10000", "token add 1.5", "token add 1 more", "unknown"]:
		await _type_command(deck._line, invalid)
	test(store.tokens == 10, "rejects invalid commands")
	await _type_command(deck._line, "token")
	test(deck._status.text.contains("10"), "balance command")
	var out := OS.get_environment("DEBUG_CONSOLE_CAPTURE")
	if not out.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		test(root.get_texture().get_image().save_png(out) == OK, "real gameplay capture")
	_key(KEY_ESCAPE)
	test(not paused and not deck.visible and Input.mouse_mode == before and not menu.is_open(), "Escape restores gameplay")
	_key(KEY_ESCAPE)
	_key(KEY_QUOTELEFT)
	test(deck.visible and menu.is_open() and paused, "opens over pause")
	_key(KEY_QUOTELEFT)
	test(not deck.visible and menu.is_open() and paused, "grave closes without dismissing underlying pause")
	_key(KEY_ESCAPE)
	p.global_position = PLACE.world_point(1.27, 7.28)
	p.velocity = Vector3.ZERO
	p.camera_pivot.rotation = Vector3(-.2,deg_to_rad(-150),0)
	p._camera_target_pitch = -.2
	p.camera.make_current()
	await _frames(22)
	_key(KEY_E)
	await _frames()
	test(k.is_open(), "E opens real merchant")
	_key(KEY_QUOTELEFT)
	test(deck.visible and k.is_open() and (deck.get_parent() as CanvasLayer).layer > (k._modal.get_parent() as CanvasLayer).layer, "console opens above merchant")
	await _type_command(deck._line, "token add 5")
	test(store.tokens == 15 and k._balance.text.contains("15"), "merchant refreshes immediately")
	_key(KEY_QUOTELEFT)
	test(k.is_open() and not paused, "returns to merchant")
	_click(k._buttons["gift_box"])
	await _frames(12)
	test(store.tokens == 14 and store.gift_count == 1, "merchant purchases with granted tokens")
	var checkpoint := SAVE.read_slot("auto")
	var saved: Dictionary = checkpoint.get("payload", checkpoint)
	test(saved.get("token_store", {}).get("tokens", -1) == 14, "balance stored by existing autosave")
	var restored := preload("res://scripts/autochess/autochess_token_store.gd").new()
	restored.restore_snapshot(saved.get("token_store", {}))
	test(restored.tokens == 14 and restored.gift_count == 1 and restored.awarded_days.is_empty(), "saved store restores granted balance and purchase")
	completed = true
