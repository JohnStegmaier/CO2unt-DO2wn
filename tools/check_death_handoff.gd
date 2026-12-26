extends SceneTree

## Needs a real viewport. Waiting for scene_changed alone misses the blank draw.
##   godot --fixed-fps 60 --script tools/check_death_handoff.gd -- --profile=fixed_seed

const GAME := "res://src/screens/game/game.tscn"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		_fail("Run without --headless to check rendered frames")
		return
	_check.call_deferred()


func _check() -> void:
	create_timer(10.0).timeout.connect(_fail.bind("Timed out waiting for death and replay"))
	change_scene_to_file(GAME)
	await scene_changed
	var hud := current_scene.get_node("Ui/CanvasLayer") as CanvasLayer
	var blackout := current_scene.get_node("Player/Camera2D/DeathOverlay/Blackout/Rect") as ColorRect
	# Shorten the lead-in only. The hold, capture and wipe run at game speed.
	var timer := hud.get_node("O2Timer")
	timer.time_left = 0.0
	timer.suffocation_time = 0.12
	while hud.visible:
		await RenderingServer.frame_post_draw

	var held: Image
	var wipe_complete := false
	while true:
		var frame := root.get_texture().get_image()
		# The closed vignette and the menu both have black corners. The reticle
		# can cover one of them, but the viewport clear colour fills both.
		var left := frame.get_pixel(0, 0)
		var right := frame.get_pixel(frame.get_width() - 1, 0)
		if current_scene == null or (left != Color.BLACK and right != Color.BLACK):
			_fail("Exposed background on draw %d: #%s" % [
					Engine.get_frames_drawn(), left.to_html(false)])
			return
		if current_scene.name == &"GameOver":
			break
		if blackout.color.a == 0.0:
			held = frame
		wipe_complete = blackout.color.a == 1.0
		await RenderingServer.frame_post_draw

	var last_frame := current_scene.get_node("CanvasLayer/LastFrame") as TextureRect
	if not wipe_complete or held == null or not last_frame.is_visible_in_tree() \
			or last_frame.texture == null \
			or last_frame.texture.get_image().get_data() != held.get_data():
		_fail("Expected a complete wipe followed by the captured death frame")
		return

	_check_replay(weakref(last_frame.texture))


func _check_replay(capture: WeakRef) -> void:
	await process_frame
	Input.action_press("ui_accept")
	await scene_changed
	Input.action_release("ui_accept")
	await RenderingServer.frame_post_draw
	if current_scene.scene_file_path != GAME or capture.get_ref() != null or paused:
		_fail("Replay did not release the death frame and start a fresh run")
		return
	print("OK: continuous death wipe, held frame and replay")
	quit()


func _fail(message: String) -> void:
	print("FAILED: ", message)
	quit(1)
