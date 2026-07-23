extends SceneTree


const DEFAULT_WARMUP_S: float = 3.0
const DEFAULT_SAMPLE_S: float = 12.0
const FRAME_BUDGET_MSEC: float = 1000.0 / 60.0
const TARGET_PASS_RATIO: float = 0.90
const EXPECTED_RENDER_SIZE: Vector2i = Vector2i(1920, 1080)
const EXPECTED_GUEST_COUNT: int = 80
const PEAK_RIDE_NAMES: Array[String] = ["Carousel", "PirateShip"]
const MEDIUM_QUALITY_PROFILE: String = "medium_compatibility_native_1080p"
const MEDIUM_POSITIONAL_SHADOW_ATLAS_SIZE: int = 2048
const EXPECTED_RENDERING_METHOD: String = "gl_compatibility"
const EXPECTED_RENDERING_DRIVER: String = "opengl3"


func _initialize() -> void:
	_run_benchmark.call_deferred()


func _run_benchmark() -> void:
	if DisplayServer.get_name() == "headless":
		_fail("headless_run_is_not_a_rendering_benchmark")
		return
	_apply_medium_quality_baseline()
	_configure_1080p_render_window()
	await process_frame
	await process_frame
	var sample_duration_s: float = _duration_from_command_line()
	var packed: PackedScene = load("res://main/main.tscn") as PackedScene
	if packed == null:
		_fail("main_scene_load_failed")
		return
	var main: ParkCrewMain = packed.instantiate() as ParkCrewMain
	if main == null:
		_fail("main_scene_root_type_invalid")
		return
	root.add_child(main)
	await process_frame

	var environment_error: String = _render_environment_error()
	if not environment_error.is_empty():
		_fail(environment_error)
		return
	var preparation_error: String = _prepare_peak_load(main)
	if not preparation_error.is_empty():
		_fail(preparation_error)
		return
	var initial_motion: Dictionary[String, Transform3D] = _capture_ride_motion(main)
	await _sample_frames(DEFAULT_WARMUP_S, false)

	var warmup_load_error: String = _peak_load_error(main, initial_motion)
	if not warmup_load_error.is_empty():
		_fail(warmup_load_error)
		return
	var draw_calls: int = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
	)
	var primitives: int = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME
	)
	var rendered_objects: int = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME
	)
	if draw_calls <= 0 or primitives <= 0 or rendered_objects <= 0:
		_fail("rendering_server_reported_no_drawn_content")
		return
	_print_render_environment(draw_calls, primitives, rendered_objects)
	_print_peak_load(main)

	var sample_start_motion: Dictionary[String, Transform3D] = _capture_ride_motion(main)
	var samples_msec: PackedFloat64Array = await _sample_frames(sample_duration_s, true)
	if samples_msec.is_empty():
		_fail("no_rendered_frames")
		return
	var final_load_error: String = _peak_load_error(main, sample_start_motion)
	if not final_load_error.is_empty():
		_fail(final_load_error)
		return

	var sorted: Array[float] = []
	var passing_frames: int = 0
	var total_msec: float = 0.0
	var maximum_msec: float = 0.0
	for frame_msec: float in samples_msec:
		sorted.append(frame_msec)
		total_msec += frame_msec
		maximum_msec = maxf(maximum_msec, frame_msec)
		if frame_msec <= FRAME_BUDGET_MSEC:
			passing_frames += 1
	sorted.sort()
	var pass_ratio: float = float(passing_frames) / float(sorted.size())
	var average_msec: float = total_msec / float(sorted.size())
	var average_fps: float = 1000.0 / maxf(average_msec, 0.001)
	var p95_msec: float = _percentile(sorted, 0.95)
	var p99_msec: float = _percentile(sorted, 0.99)
	var passed: bool = pass_ratio >= TARGET_PASS_RATIO
	print(
		(
			"GATE1_RESULT status=%s frames=%d passing_frames=%d frame_budget_msec=%.2f "
			+ "within_budget_percent=%.2f target_percent=%.2f average_msec=%.3f "
			+ "average_fps=%.1f p95_msec=%.3f p99_msec=%.3f max_msec=%.3f"
		)
		% [
			"PASS" if passed else "FAIL",
			sorted.size(),
			passing_frames,
			FRAME_BUDGET_MSEC,
			pass_ratio * 100.0,
			TARGET_PASS_RATIO * 100.0,
			average_msec,
			average_fps,
			p95_msec,
			p99_msec,
			maximum_msec,
		]
	)
	quit(0 if passed else 2)


func _render_environment_error() -> String:
	var render_size: Vector2i = root.size
	var window_size: Vector2i = DisplayServer.window_get_size()
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return "benchmark_window_is_not_windowed"
	if not DisplayServer.window_can_draw():
		return "benchmark_window_cannot_draw"
	if render_size != EXPECTED_RENDER_SIZE:
		return "render_size_%dx%d_expected_%dx%d" % [
			render_size.x,
			render_size.y,
			EXPECTED_RENDER_SIZE.x,
			EXPECTED_RENDER_SIZE.y,
		]
	if window_size != EXPECTED_RENDER_SIZE:
		return "window_size_%dx%d_expected_%dx%d" % [
			window_size.x,
			window_size.y,
			EXPECTED_RENDER_SIZE.x,
			EXPECTED_RENDER_SIZE.y,
		]
	if RenderingServer.get_current_rendering_method() != EXPECTED_RENDERING_METHOD:
		return "rendering_method_%s_expected_%s" % [
			RenderingServer.get_current_rendering_method(),
			EXPECTED_RENDERING_METHOD,
		]
	if RenderingServer.get_current_rendering_driver_name() != EXPECTED_RENDERING_DRIVER:
		return "rendering_driver_%s_expected_%s" % [
			RenderingServer.get_current_rendering_driver_name(),
			EXPECTED_RENDERING_DRIVER,
		]
	if RenderingServer.get_video_adapter_name().is_empty():
		return "video_adapter_missing"
	if root.scaling_3d_mode != Viewport.SCALING_3D_MODE_BILINEAR:
		return "medium_quality_scaling_mode_not_bilinear"
	if not is_equal_approx(root.scaling_3d_scale, 1.0):
		return "medium_quality_render_scale_not_native"
	if root.msaa_3d != Viewport.MSAA_2X:
		return "medium_quality_msaa_not_2x"
	if root.screen_space_aa != Viewport.SCREEN_SPACE_AA_DISABLED:
		return "medium_compatibility_screen_space_aa_not_disabled"
	if root.anisotropic_filtering_level != Viewport.ANISOTROPY_4X:
		return "medium_quality_anisotropy_not_4x"
	if root.positional_shadow_atlas_size != MEDIUM_POSITIONAL_SHADOW_ATLAS_SIZE:
		return "medium_quality_shadow_atlas_not_2048"
	return ""


func _apply_medium_quality_baseline() -> void:
	# Godot has no engine-wide "Medium" preset. Keep this Gate 1 baseline explicit,
	# runtime-applied, and verified so benchmark results cannot inherit editor state.
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	root.scaling_3d_scale = 1.0
	root.msaa_3d = Viewport.MSAA_2X
	# FXAA is unavailable in Godot's Compatibility renderer. MSAA 2x is the
	# explicit anti-aliasing baseline for the renderer used by this project.
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	root.anisotropic_filtering_level = Viewport.ANISOTROPY_4X
	root.positional_shadow_atlas_size = MEDIUM_POSITIONAL_SHADOW_ATLAS_SIZE


func _configure_1080p_render_window() -> void:
	# DisplayServer window sizes and Window.size are reported in pixels on the
	# Windows backend. Project stretch can make the backing viewport texture
	# larger; the measured 3D scale remains native (1.0) and therefore makes the
	# test at least as demanding as the 1920x1080 client area required by GDD.
	DisplayServer.window_set_size(EXPECTED_RENDER_SIZE)


func _prepare_peak_load(main: ParkCrewMain) -> String:
	var power_grid := main.get_node_or_null(
		"Match/MatchSystems/PowerGrid"
	) as ParkPowerGrid
	if power_grid == null:
		return "power_grid_missing"
	if not power_grid.source_online:
		power_grid.set_source_online(true)
	while main.phase_manager.current_phase < GamePhaseManager.Phase.PEAK:
		main.phase_manager.advance_phase()
	if main.phase_manager.current_phase != GamePhaseManager.Phase.PEAK:
		return "could_not_enter_peak_phase"
	var park: Node3D = main.get_node_or_null("Match/WorldRoot/PrototypePark") as Node3D
	if park == null:
		return "prototype_park_missing"
	var crowd: GuestCrowdSimulator = park.get_node_or_null("GuestCrowd") as GuestCrowdSimulator
	if crowd == null:
		return "guest_crowd_missing"
	crowd.set_active_guest_count(EXPECTED_GUEST_COUNT)
	main.weather_manager.start_vertical_slice_rain()
	for ride_name: String in PEAK_RIDE_NAMES:
		var ride: RideStateMachine = park.get_node_or_null(ride_name) as RideStateMachine
		if ride == null:
			return "ride_%s_missing" % ride_name
		if ride.get_node_or_null(ride.rotating_assembly_path) as Node3D == null:
			return "ride_%s_motion_node_missing" % ride_name
		ride.has_power = true
		ride.has_fault = false
		ride.current_state = RideStateMachine.State.RUNNING
		ride.state_elapsed_s = 0.0
	return ""


func _peak_load_error(
	main: ParkCrewMain,
	reference_motion: Dictionary[String, Transform3D]
) -> String:
	if main.phase_manager.current_phase != GamePhaseManager.Phase.PEAK:
		return "phase_left_peak_during_measurement"
	var park: Node3D = main.get_node("Match/WorldRoot/PrototypePark") as Node3D
	var crowd: GuestCrowdSimulator = park.get_node("GuestCrowd") as GuestCrowdSimulator
	if crowd.guest_count != EXPECTED_GUEST_COUNT:
		return "configured_guest_count_%d_expected_%d" % [
			crowd.guest_count,
			EXPECTED_GUEST_COUNT,
		]
	if crowd.active_guest_count != EXPECTED_GUEST_COUNT:
		return "active_guest_count_%d_expected_%d" % [
			crowd.active_guest_count,
			EXPECTED_GUEST_COUNT,
		]
	if main.weather_manager.current_weather != WeatherManager.Weather.LIGHT_RAIN:
		return "rain_not_active"
	var rain_particles: GPUParticles3D = main.weather_manager.get_node_or_null(
		main.weather_manager.rain_particles_path
	) as GPUParticles3D
	if rain_particles == null or not rain_particles.emitting or rain_particles.amount <= 0:
		return "rain_particles_not_rendering"
	for ride_name: String in PEAK_RIDE_NAMES:
		var ride: RideStateMachine = park.get_node(ride_name) as RideStateMachine
		if ride.current_state != RideStateMachine.State.RUNNING or not ride.has_power:
			return "ride_%s_not_running" % ride_name
		var motion_node: Node3D = ride.get_node(ride.rotating_assembly_path) as Node3D
		var reference_transform: Transform3D = reference_motion.get(
			ride_name,
			motion_node.transform
		)
		if motion_node.transform.is_equal_approx(reference_transform):
			return "ride_%s_did_not_move" % ride_name
	return ""


func _capture_ride_motion(main: ParkCrewMain) -> Dictionary[String, Transform3D]:
	var result: Dictionary[String, Transform3D] = {}
	var park: Node3D = main.get_node("Match/WorldRoot/PrototypePark") as Node3D
	for ride_name: String in PEAK_RIDE_NAMES:
		var ride: RideStateMachine = park.get_node(ride_name) as RideStateMachine
		var motion_node: Node3D = ride.get_node(ride.rotating_assembly_path) as Node3D
		result[ride_name] = motion_node.transform
	return result


func _print_render_environment(
	draw_calls: int,
	primitives: int,
	rendered_objects: int
) -> void:
	var render_size: Vector2i = root.size
	var viewport_texture_size: Vector2i = root.get_texture().get_size()
	var window_size: Vector2i = DisplayServer.window_get_size()
	var screen_id: int = DisplayServer.window_get_current_screen()
	var screen_size: Vector2i = DisplayServer.screen_get_size(screen_id)
	var screen_scale: float = DisplayServer.screen_get_scale(screen_id)
	var physical_window_size: Vector2i = window_size
	print(
		(
			"GATE1_ENV display=%s rendering_method=%s rendering_driver=%s adapter=\"%s\" "
			+ "visible_window=%s render_size=%dx%d physical_window_size=%dx%d window_size=%dx%d "
			+ "viewport_texture_size=%dx%d screen_size=%dx%d screen_scale=%.2f quality_profile=%s render_scale=%.2f "
			+ "msaa_3d=2x screen_space_aa=disabled anisotropy=4x shadow_atlas=%d "
			+ "draw_calls=%d primitives=%d rendered_objects=%d"
		)
		% [
			DisplayServer.get_name(),
			RenderingServer.get_current_rendering_method(),
			RenderingServer.get_current_rendering_driver_name(),
			RenderingServer.get_video_adapter_name(),
			str(DisplayServer.window_can_draw()),
			render_size.x,
			render_size.y,
			physical_window_size.x,
			physical_window_size.y,
			window_size.x,
			window_size.y,
			viewport_texture_size.x,
			viewport_texture_size.y,
			screen_size.x,
			screen_size.y,
			screen_scale,
			MEDIUM_QUALITY_PROFILE,
			root.scaling_3d_scale,
			root.positional_shadow_atlas_size,
			draw_calls,
			primitives,
			rendered_objects,
		]
	)


func _print_peak_load(main: ParkCrewMain) -> void:
	var park: Node3D = main.get_node("Match/WorldRoot/PrototypePark") as Node3D
	var crowd: GuestCrowdSimulator = park.get_node("GuestCrowd") as GuestCrowdSimulator
	var rain_particles: GPUParticles3D = main.weather_manager.get_node(
		main.weather_manager.rain_particles_path
	) as GPUParticles3D
	print(
		(
			"GATE1_LOAD phase=%s guests_active=%d guests_configured=%d rain=%s "
			+ "rain_particles=%d carousel=running_moving pirate_ship=running_moving"
		)
		% [
			main.phase_manager.phase_name(),
			crowd.active_guest_count,
			crowd.guest_count,
			WeatherManager.Weather.keys()[main.weather_manager.current_weather],
			rain_particles.amount,
		]
	)


func _sample_frames(duration_s: float, collect: bool) -> PackedFloat64Array:
	var samples: PackedFloat64Array = PackedFloat64Array()
	var deadline_usec: int = Time.get_ticks_usec() + int(duration_s * 1_000_000.0)
	var previous_usec: int = Time.get_ticks_usec()
	while Time.get_ticks_usec() < deadline_usec:
		await process_frame
		var now_usec: int = Time.get_ticks_usec()
		if collect:
			samples.append(float(now_usec - previous_usec) / 1000.0)
		previous_usec = now_usec
	return samples


func _percentile(sorted: Array[float], percentile: float) -> float:
	var index: int = clampi(
		ceili(float(sorted.size()) * clampf(percentile, 0.0, 1.0)) - 1,
		0,
		sorted.size() - 1
	)
	return sorted[index]


func _duration_from_command_line() -> float:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--duration="):
			return maxf(argument.trim_prefix("--duration=").to_float(), 3.0)
	return DEFAULT_SAMPLE_S


func _fail(reason: String) -> void:
	printerr("GATE1_BENCHMARK error=%s" % reason)
	quit(1)
