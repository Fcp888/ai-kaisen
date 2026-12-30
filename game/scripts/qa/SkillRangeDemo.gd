extends Node3D
class_name SkillRangeDemo
## 技能范围优化独立体验 Demo：技能范围外不可锁定，但领域(F)恒可释放。

const CharacterCatalog = preload("res://scripts/autoload/state/CharacterCatalog.gd")
const DemoUiScript = preload("res://scripts/qa/SkillRangeDemoUi.gd")
const CHAR_CYCLE: Array[String] = ["whale", "chatgpt", "claude", "gemini"]
const SLOT_COLORS: Dictionary = {"Q": Color(0.22, 0.85, 1.0, 0.78), "E": Color(1.0, 0.62, 0.22, 0.78), "R": Color(0.78, 0.39, 1.0, 0.78)}
# [range, speed, dmg, shots, spread_deg, kind, radius]
const SKILL_CONFIGS: Dictionary = {
	"whale": {"Q": [24.0, 29.0, 52, 3, 7.5, "proj", 0.42], "E": [22.0, 23.0, 114, 1, 0.0, "proj", 0.95], "R": [18.0, 0.0, 92, 1, 0.0, "aoe", 3.8]},
	"chatgpt": {"Q": [25.0, 28.0, 112, 1, 0.0, "proj", 0.55], "E": [10.0, 26.0, 0, 1, 0.0, "dash", 0.60], "R": [22.0, 27.0, 39, 4, 10.0, "proj", 0.36]},
	"claude": {"Q": [20.0, 32.0, 62, 2, 5.0, "proj", 0.40], "E": [16.0, 24.5, 118, 1, 0.0, "proj", 0.85], "R": [9.5, 0.0, 108, 1, 0.0, "nova", 9.5]},
	"gemini": {"Q": [24.0, 31.0, 40, 5, 6.5, "proj", 0.34], "E": [18.0, 22.0, 21, 7, 7.5, "proj", 0.36], "R": [22.0, 28.0, 36, 5, 0.0, "rain", 0.42]},
}

var _prev_scale_mode: int = 0
var _arena: ArenaBuilder = null
var _domain_overlay: DomainOverlay = null
var _camera: Camera3D = null
var _ui: DemoUiScript = null
var _player: Node3D = null
var _player_anim: AnimationPlayer = null
var _dummy: Node3D = null
var _reticle_root: Node3D = null
var _reticle_diamond: MeshInstance3D = null
var _reticle_mat: StandardMaterial3D = null
var _reticle_label: Label3D = null
var _rings_root: Node3D = null
var _skill_rings: Dictionary = {}
var _domain_dash_root: Node3D = null
var _domain_dash_mat: StandardMaterial3D = null
var _fx_root: Node3D = null
var _char_id: String = "whale"
var _mode_b: bool = false
var _domain_closed: bool = true
var _player_vy: float = 0.0
var _dash_vel: Vector3 = Vector3.ZERO
var _dash_timer: float = 0.0
var _dummy_flash: float = 0.0
var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.36
var _cam_dist: float = 16.5
var _dragging_cam: bool = false
var _cds: Dictionary = {"Q": 0.0, "E": 0.0, "R": 0.0, "F": 0.0}
var _projectiles: Array[Dictionary] = []
var _fx_items: Array[Dictionary] = []

func _ready() -> void:
	_prev_scale_mode = GameState.arena_scale_mode
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	_arena = ArenaBuilder.new(); add_child(_arena)
	_domain_overlay = DomainOverlay.new(); _domain_overlay.arena_ref = _arena; add_child(_domain_overlay)
	_fx_root = Node3D.new(); add_child(_fx_root)
	_camera = Camera3D.new(); _camera.fov = 58.0; _camera.far = 260.0; add_child(_camera); _camera.current = true
	_build_actors_and_rings()
	_build_ui()
	_switch_character("whale")
	_set_dummy_distance(14.0)
	_update_camera(1.0)
	_sync_ui()

func _exit_tree() -> void:
	if is_instance_valid(_domain_overlay) and _domain_overlay.is_active: _domain_overlay.cancel_all()
	GameState.arena_scale_mode = _prev_scale_mode

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT: _dragging_cam = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed: _cam_dist = clampf(_cam_dist - 1.5, 9.0, 32.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed: _cam_dist = clampf(_cam_dist + 1.5, 9.0, 32.0)
	elif event is InputEventMouseMotion and _dragging_cam:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_cam_yaw -= mm.relative.x * 0.0055
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * 0.0042, -1.10, -0.14)
	elif event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			match ke.keycode:
				KEY_ESCAPE: get_tree().quit()
				KEY_Q: _cast_skill("Q")
				KEY_E: _cast_skill("E")
				KEY_R: _cast_skill("R")
				KEY_F: _cast_domain()
				KEY_1: _set_dummy_distance(6.0)
				KEY_2: _set_dummy_distance(14.0)
				KEY_3: _set_dummy_distance(24.0)
				KEY_4: _set_dummy_distance(36.0)
				KEY_TAB: _switch_character(CHAR_CYCLE[(CHAR_CYCLE.find(_char_id) + 1) % CHAR_CYCLE.size()])

func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	for k: Variant in _cds:
		var s: String = str(k)
		if float(_cds[s]) > 0.0: _cds[s] = maxf(0.0, float(_cds[s]) - dt)
	_step_movement(dt)
	_step_projectiles(dt)
	_step_fx(dt)
	_update_reticle(dt)
	_update_camera(dt)
	_sync_ui()

func _step_movement(dt: float) -> void:
	var yaw_in: float = Input.get_axis("ui_right", "ui_left")
	if absf(yaw_in) > 0.01: _cam_yaw += yaw_in * 1.9 * dt
	var fwd: Vector3 = Vector3(-sin(_cam_yaw), 0.0, -cos(_cam_yaw))
	var right: Vector3 = Vector3(cos(_cam_yaw), 0.0, -sin(_cam_yaw))
	var mv: Vector3 = Vector3.ZERO
	if Input.is_key_pressed(KEY_W): mv += fwd
	if Input.is_key_pressed(KEY_S): mv -= fwd
	if Input.is_key_pressed(KEY_D): mv += right
	if Input.is_key_pressed(KEY_A): mv -= right
	if _dash_timer > 0.0:
		_dash_timer = maxf(0.0, _dash_timer - dt); _player.position += _dash_vel * dt
	elif mv.length_squared() > 0.001:
		mv = mv.normalized()
		_player.position += mv * float(CharacterCatalog.get_char(_char_id).get("move_speed", 8.5)) * dt
		_player.rotation.y = lerp_angle(_player.rotation.y, atan2(-mv.x, -mv.z), minf(1.0, dt * 14.0))
		_play_anim(_player_anim, "Run")
	else: _play_anim(_player_anim, "Idle")
	if Input.is_key_pressed(KEY_SPACE) and _player.position.y <= 0.01: _player_vy = 9.5
	if _player.position.y > 0.0 or _player_vy > 0.0:
		_player_vy -= 24.0 * dt
		_player.position.y = maxf(0.0, _player.position.y + _player_vy * dt)
		if _player.position.y <= 0.0: _player_vy = 0.0
	var max_r: float = (_arena.arena_radius - 2.2) if is_instance_valid(_arena) else 48.0
	var flat: Vector2 = Vector2(_player.position.x, _player.position.z)
	if flat.length() > max_r:
		flat = flat.normalized() * max_r; _player.position = Vector3(flat.x, _player.position.y, flat.y)
	_rings_root.position = Vector3(_player.position.x, 0.0, _player.position.z)
	var to_p: Vector3 = _player.position - _dummy.position
	if Vector2(to_p.x, to_p.z).length_squared() > 0.01: _dummy.rotation.y = atan2(-to_p.x, -to_p.z)
	_dummy_flash = maxf(0.0, _dummy_flash - dt)
	var sc: float = 1.0 + 0.10 * clampf(_dummy_flash / 0.18, 0.0, 1.0)
	_dummy.scale = Vector3(sc, 1.0 / sc, sc) if _dummy_flash > 0.0 else Vector3.ONE

func _cast_skill(slot: String) -> void:
	var cd_left: float = float(_cds.get(slot, 0.0))
	if cd_left > 0.05:
		_ui.show_toast("[%s] 冷却中 %.1fs" % [slot, cd_left], Color(0.85, 0.88, 0.95), 0.9); return
	var cfg: Array = _slot_cfg(slot)
	var s_range: float = float(cfg[0])
	var dist: float = _target_distance()
	var locked: bool = dist <= s_range
	var s_name: String = _slot_name(slot)
	if not locked and _mode_b:
		_ui.show_toast("模式B拦截：[%s] %s 超出 %.1fm 射程（不可锁定，未进CD）" % [slot, s_name, s_range], Color(1.0, 0.42, 0.38), 1.7)
		_spawn_popup(_dummy.position + Vector3(0.0, 2.5, 0.0), "超距拦截!", Color(1.0, 0.42, 0.38)); return
	var skills_dict: Dictionary = CharacterCatalog.get_char(_char_id).get("skills", {})
	_cds[slot] = float((skills_dict.get(slot, {}) as Dictionary).get("cd", 3.0))
	var aim_dir: Vector3 = Vector3(-_player.global_basis.z.x, 0.0, -_player.global_basis.z.z)
	if locked:
		var to_d: Vector3 = Vector3(_dummy.position.x - _player.position.x, 0.0, _dummy.position.z - _player.position.z)
		if to_d.length_squared() > 0.001:
			aim_dir = to_d.normalized(); _player.rotation.y = atan2(-aim_dir.x, -aim_dir.z)
		_ui.show_toast("[%s] %s · 范围内锁定追踪（%.1fm / %.1fm）" % [slot, s_name, dist, s_range], Color(0.42, 0.96, 0.72), 1.5)
	else:
		aim_dir = aim_dir.normalized() if aim_dir.length_squared() > 0.001 else Vector3.FORWARD
		_ui.show_toast("模式A自由直发：[%s] %s 超距未锁（无追踪）" % [slot, s_name], Color(1.0, 0.76, 0.34), 1.6)
	_execute_skill_fx(slot, cfg, aim_dir, locked)

func _execute_skill_fx(slot: String, cfg: Array, aim_dir: Vector3, locked: bool) -> void:
	var s_range: float = float(cfg[0]); var spd: float = float(cfg[1]); var dmg: int = int(cfg[2])
	var shots: int = int(cfg[3]); var spread: float = float(cfg[4]); var kind: String = str(cfg[5]); var rad: float = float(cfg[6])
	var col: Color = SLOT_COLORS.get(slot, Color.CYAN) as Color
	if kind == "dash":
		_dash_vel = aim_dir * spd; _dash_timer = 0.34
		_spawn_ring_fx(_player.position + Vector3(0.0, 0.15, 0.0), Color(0.86, 0.96, 1.0), 4.5)
	elif kind == "nova":
		_spawn_ring_fx(_player.position + Vector3(0.0, 0.2, 0.0), Color(1.0, 0.24, 0.28), s_range)
		if locked: _apply_dummy_hit(dmg, Color(1.0, 0.32, 0.32))
	elif kind == "aoe":
		var c: Vector3 = _dummy.position if locked else (_player.position + aim_dir * minf(s_range, 10.0))
		_spawn_ring_fx(c + Vector3(0.0, 0.18, 0.0), Color(0.22, 0.80, 1.0), 5.0)
		if locked: _apply_dummy_hit(dmg, Color(0.32, 0.88, 1.0))
	elif kind == "rain":
		var tc: Vector3 = _dummy.position if locked else (_player.position + aim_dir * minf(s_range, 14.0))
		for i: int in range(shots):
			var off: Vector3 = Vector3(cos(float(i) * 1.3) * 2.2, 11.0 + float(i) * 1.2, sin(float(i) * 1.3) * 2.2)
			_spawn_proj(tc + off, Vector3.DOWN, spd, 16.0, dmg, rad, col, locked)
	else:
		var origin: Vector3 = _player.position + Vector3(0.0, 1.25, 0.0)
		for i: int in range(shots):
			var dir: Vector3 = aim_dir.rotated(Vector3.UP, deg_to_rad((float(i) - float(shots - 1) * 0.5) * spread)).normalized()
			_spawn_proj(origin + dir * 1.2, dir, spd, s_range, dmg, rad, col, locked)

func _cast_domain() -> void:
	var d_info: Dictionary = CharacterCatalog.get_char(_char_id).get("domain", {})
	var rad: float = _domain_radius()
	if is_instance_valid(_domain_overlay):
		if _domain_overlay.is_active: _domain_overlay.cancel_all()
		_domain_overlay.activate(_player, _player.position, 5.2, _char_id, rad, _domain_closed, 0)
	_cds["F"] = 4.0
	var inside_txt: String = "目标在领域内!" if _target_distance() <= rad else "目标在领域外（仍成功展开）"
	_ui.show_toast("领域展开 · %s（%.1fm 恒可放 · %s）" % [str(d_info.get("name", "领域")), rad, inside_txt], Color(1.0, 0.86, 0.34), 2.4)
	_spawn_ring_fx(_player.position + Vector3(0.0, 0.25, 0.0), Color(1.0, 0.84, 0.32), rad)

func _spawn_proj(pos: Vector3, dir: Vector3, spd: float, max_d: float, dmg: int, rad: float, col: Color, homing: bool) -> void:
	var sm: SphereMesh = SphereMesh.new(); sm.radius = rad; sm.height = rad * 2.0
	var mi: MeshInstance3D = _make_mesh(_fx_root, sm, _unshaded_mat(Color(col.r, col.g, col.b, 1.0), false), pos)
	_projectiles.append({"node": mi, "dir": dir, "speed": spd, "traveled": 0.0, "max_dist": max_d, "dmg": dmg, "rad": rad, "col": col, "homing": homing})

func _step_projectiles(dt: float) -> void:
	var chest: Vector3 = _dummy.position + Vector3(0.0, 1.15, 0.0)
	for i: int in range(_projectiles.size() - 1, -1, -1):
		var p: Dictionary = _projectiles[i]
		var node: MeshInstance3D = p["node"] as MeshInstance3D
		if not is_instance_valid(node): _projectiles.remove_at(i); continue
		var dir: Vector3 = p["dir"] as Vector3
		if bool(p["homing"]) and (chest - node.position).length_squared() > 0.01:
			dir = dir.lerp((chest - node.position).normalized(), minf(1.0, dt * 11.0)).normalized()
			p["dir"] = dir
		var step_len: float = float(p["speed"]) * dt
		node.position += dir * step_len
		p["traveled"] = float(p["traveled"]) + step_len
		if node.position.distance_to(chest) <= float(p["rad"]) + 0.95:
			_apply_dummy_hit(int(p["dmg"]), p["col"] as Color); _spawn_ring_fx(node.position, p["col"] as Color, 2.2)
			node.queue_free(); _projectiles.remove_at(i)
		elif float(p["traveled"]) >= float(p["max_dist"]) or node.position.y < 0.05:
			_spawn_ring_fx(Vector3(node.position.x, 0.12, node.position.z), Color(0.7, 0.72, 0.8), 1.4)
			node.queue_free(); _projectiles.remove_at(i)

func _apply_dummy_hit(dmg: int, col: Color) -> void:
	_dummy_flash = 0.18
	_spawn_popup(_dummy.position + Vector3(randf_range(-0.6, 0.6), 2.35, 0.0), "-%d" % dmg, col)

func _spawn_ring_fx(pos: Vector3, col: Color, target_r: float) -> void:
	var tm: TorusMesh = TorusMesh.new(); tm.inner_radius = 0.86; tm.outer_radius = 1.0
	var mat: StandardMaterial3D = _unshaded_mat(Color(col.r, col.g, col.b, 0.85), true)
	var mi: MeshInstance3D = _make_mesh(_fx_root, tm, mat, pos); mi.scale = Vector3(0.4, 1.0, 0.4)
	_fx_items.append({"kind": "ring", "node": mi, "mat": mat, "age": 0.0, "life": 0.38, "max_r": target_r})

func _spawn_popup(pos: Vector3, txt: String, col: Color) -> void:
	var lbl: Label3D = _make_label3d(_fx_root, pos, 56, 0.010)
	lbl.text = txt; lbl.modulate = Color(col.r, col.g, col.b, 1.0)
	_fx_items.append({"kind": "pop", "node": lbl, "age": 0.0, "life": 0.95})

func _step_fx(dt: float) -> void:
	for i: int in range(_fx_items.size() - 1, -1, -1):
		var it: Dictionary = _fx_items[i]
		var n: Node3D = it["node"] as Node3D
		it["age"] = float(it["age"]) + dt
		var t: float = clampf(float(it["age"]) / float(it["life"]), 0.0, 1.0)
		if not is_instance_valid(n) or t >= 1.0:
			if is_instance_valid(n): n.queue_free()
			_fx_items.remove_at(i)
		elif str(it["kind"]) == "ring":
			var cur_r: float = lerpf(0.5, float(it["max_r"]), t)
			n.scale = Vector3(cur_r, 1.0, cur_r)
			(it["mat"] as StandardMaterial3D).albedo_color.a = (1.0 - t) * 0.82
		else:
			n.position.y += 1.8 * dt; (n as Label3D).modulate.a = 1.0 - t

func _build_actors_and_rings() -> void:
	_player = Node3D.new(); add_child(_player)
	_dummy = Node3D.new(); add_child(_dummy)
	_reticle_root = Node3D.new(); _reticle_root.position = Vector3(0.0, 1.35, 0.0); _dummy.add_child(_reticle_root)
	_reticle_mat = _unshaded_mat(Color(1.0, 0.84, 0.28, 0.92), true); _reticle_mat.no_depth_test = true
	var rt: TorusMesh = TorusMesh.new(); rt.inner_radius = 0.62; rt.outer_radius = 0.72
	_make_mesh(_reticle_root, rt, _reticle_mat, Vector3.ZERO).rotation.x = PI * 0.5
	var bm: BoxMesh = BoxMesh.new(); bm.size = Vector3(0.32, 0.32, 0.06)
	_reticle_diamond = _make_mesh(_reticle_root, bm, _reticle_mat, Vector3.ZERO); _reticle_diamond.rotation.z = PI * 0.25
	_reticle_label = _make_label3d(_reticle_root, Vector3(0.0, 1.35, 0.0), 44, 0.0085)
	_rings_root = Node3D.new(); add_child(_rings_root)
	var idx: int = 0
	for slot: String in ["Q", "E", "R"]:
		_skill_rings[slot] = _make_mesh(_rings_root, null, _unshaded_mat(SLOT_COLORS[slot] as Color, true), Vector3(0.0, 0.08 + float(idx) * 0.015, 0.0))
		idx += 1
	_domain_dash_root = Node3D.new(); _domain_dash_root.position.y = 0.06; _rings_root.add_child(_domain_dash_root)
	_domain_dash_mat = _unshaded_mat(Color(1.0, 0.84, 0.30, 0.85), true)
	_rebuild_domain_dashes()

func _rebuild_skill_rings() -> void:
	for slot: String in ["Q", "E", "R"]:
		var r: float = float(_slot_cfg(slot)[0])
		var tm: TorusMesh = TorusMesh.new()
		tm.inner_radius = maxf(0.1, r - 0.14); tm.outer_radius = r + 0.14; tm.rings = 64; tm.ring_segments = 8
		(_skill_rings[slot] as MeshInstance3D).mesh = tm

func _rebuild_domain_dashes() -> void:
	for c: Node in _domain_dash_root.get_children(): c.queue_free()
	var rad: float = _domain_radius()
	_domain_dash_mat.albedo_color = Color(1.0, 0.84, 0.30, 0.85) if _domain_closed else Color(0.32, 0.96, 0.84, 0.85)
	var bm: BoxMesh = BoxMesh.new(); bm.size = Vector3(TAU * rad / 36.0 * 0.56, 0.03, 0.24)
	for i: int in range(36):
		var ang: float = TAU * float(i) / 36.0
		_make_mesh(_domain_dash_root, bm, _domain_dash_mat, Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)).rotation.y = -ang + PI * 0.5

func _build_ui() -> void:
	_ui = DemoUiScript.new() as DemoUiScript; add_child(_ui)
	_ui.mode_toggled.connect(func() -> void:
		_mode_b = not _mode_b
		_ui.show_toast("已切换为：" + ("模式B 超距拦截（不进CD）" if _mode_b else "模式A 超距自由直发（无追踪）"), Color(0.45, 0.95, 1.0), 1.5))
	_ui.domain_toggled.connect(func() -> void:
		_domain_closed = not _domain_closed; _rebuild_domain_dashes()
		_ui.show_toast("已切换领域：%s（%.1fm）" % [("封闭结界" if _domain_closed else "开放领域"), _domain_radius()], Color(1.0, 0.86, 0.36), 1.5))
	_ui.character_selected.connect(_switch_character)
	_ui.distance_preset_selected.connect(_set_dummy_distance)
	_ui.distance_slider_changed.connect(_set_dummy_distance)
	_ui.skill_clicked.connect(func(slot: String) -> void:
		if slot == "F": _cast_domain()
		else: _cast_skill(slot))
	_ui.reset_requested.connect(_reset_demo)
	_ui.exit_requested.connect(func() -> void: get_tree().quit())

func _switch_character(cid: String) -> void:
	_char_id = cid if SKILL_CONFIGS.has(cid) else "whale"
	_player_anim = _mount_model(_player, _char_id)
	_mount_model(_dummy, "claude" if _char_id != "claude" else "whale")
	_rebuild_skill_rings()
	_cds = {"Q": 0.0, "E": 0.0, "R": 0.0, "F": 0.0}
	if is_instance_valid(_ui): _ui.show_toast("已切换角色：%s" % str(CharacterCatalog.get_char(_char_id).get("short", _char_id)), Color(0.42, 0.90, 1.0), 1.3)

func _mount_model(parent: Node3D, cid: String) -> AnimationPlayer:
	var old: Node = parent.get_node_or_null("ModelRoot")
	if is_instance_valid(old): parent.remove_child(old); old.queue_free()
	var m_root: Node3D = Node3D.new(); m_root.name = "ModelRoot"; parent.add_child(m_root)
	var c_info: Dictionary = CharacterCatalog.get_char(cid)
	var m_path: String = str(c_info.get("model", ""))
	if ResourceLoader.exists(m_path):
		var sc: PackedScene = load(m_path) as PackedScene
		if sc != null:
			var inst: Node = sc.instantiate(); m_root.add_child(inst)
			if inst is Node3D: (inst as Node3D).rotation.y = PI
			var ap: AnimationPlayer = _find_anim_player(inst); _play_anim(ap, "Idle"); return ap
	var cm: CapsuleMesh = CapsuleMesh.new(); cm.radius = 0.42; cm.height = 1.65
	_make_mesh(m_root, cm, _unshaded_mat(c_info.get("color", Color.CYAN) as Color, false), Vector3(0.0, 0.95, 0.0))
	return null

func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer: return node as AnimationPlayer
	for c: Node in node.get_children():
		var found: AnimationPlayer = _find_anim_player(c)
		if found != null: return found
	return null

func _play_anim(ap: AnimationPlayer, anim_name: String) -> void:
	if ap != null and is_instance_valid(ap) and ap.has_animation(anim_name) and ap.current_animation != anim_name: ap.play(anim_name, 0.12)

func _set_dummy_distance(dist: float) -> void:
	var dir: Vector3 = Vector3(_dummy.position.x - _player.position.x, 0.0, _dummy.position.z - _player.position.z)
	dir = dir.normalized() if dir.length_squared() >= 0.01 else Vector3.FORWARD
	var d: float = clampf(dist, 3.0, 44.0)
	_dummy.position = Vector3(_player.position.x + dir.x * d, 0.0, _player.position.z + dir.z * d)

func _reset_demo() -> void:
	_player.position = Vector3.ZERO; _player.rotation = Vector3.ZERO; _player_vy = 0.0; _dash_timer = 0.0
	_cam_yaw = 0.0; _cam_pitch = -0.36; _cam_dist = 16.5; _dummy.position = Vector3(0.0, 0.0, -14.0)
	_cds = {"Q": 0.0, "E": 0.0, "R": 0.0, "F": 0.0}
	if is_instance_valid(_domain_overlay) and _domain_overlay.is_active: _domain_overlay.cancel_all()
	_ui.show_toast("已重置位置与冷却（默认 14m 中距）", Color(0.55, 0.90, 1.0), 1.3)

func _update_reticle(dt: float) -> void:
	var dist: float = _target_distance()
	var max_r: float = maxf(float(_slot_cfg("Q")[0]), maxf(float(_slot_cfg("E")[0]), float(_slot_cfg("R")[0])))
	var any_locked: bool = dist <= max_r
	_reticle_root.look_at(_camera.global_position, Vector3.UP)
	_reticle_diamond.rotation.z += dt * (2.2 if any_locked else 0.35)
	_reticle_mat.albedo_color = Color(1.0, 0.84, 0.28, 0.92) if any_locked else Color(0.75, 0.34, 0.34, 0.42)
	_reticle_label.text = ("已锁定 %.1fm" if any_locked else "超距 · 无法锁定 (%.1fm)") % dist
	_reticle_label.modulate = Color(1.0, 0.90, 0.38, 0.96) if any_locked else Color(1.0, 0.48, 0.44, 0.88)

func _update_camera(dt: float) -> void:
	var offset: Vector3 = Vector3(sin(_cam_yaw) * cos(_cam_pitch) * _cam_dist, -sin(_cam_pitch) * _cam_dist + 2.6, cos(_cam_yaw) * cos(_cam_pitch) * _cam_dist)
	_camera.position = _camera.position.lerp(_player.position + offset, minf(1.0, dt * 10.0))
	_camera.look_at(_player.position + Vector3(0.0, 1.4, 0.0), Vector3.UP)

func _sync_ui() -> void:
	var c_info: Dictionary = CharacterCatalog.get_char(_char_id)
	var slots_info: Dictionary = {
		"Q": {"name": _slot_name("Q"), "range": float(_slot_cfg("Q")[0])},
		"E": {"name": _slot_name("E"), "range": float(_slot_cfg("E")[0])},
		"R": {"name": _slot_name("R"), "range": float(_slot_cfg("R")[0])},
		"F": {"name": str((c_info.get("domain", {}) as Dictionary).get("name", "领域")), "range": _domain_radius()},
	}
	_ui.update_state(_char_id, str(c_info.get("short", _char_id)), _target_distance(), _mode_b, _domain_closed, _domain_radius(), slots_info, _cds)

func _make_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	if mesh != null: mi.mesh = mesh
	mi.material_override = mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.position = pos
	parent.add_child(mi); return mi

func _make_label3d(parent: Node3D, pos: Vector3, font_px: int, pix_sz: float) -> Label3D:
	var lbl: Label3D = Label3D.new()
	lbl.position = pos; lbl.font_size = font_px; lbl.pixel_size = pix_sz
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED; lbl.no_depth_test = true; lbl.outline_size = 8
	parent.add_child(lbl); return lbl

func _unshaded_mat(col: Color, alpha: bool) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col; return m

func _slot_cfg(slot: String) -> Array:
	return (SKILL_CONFIGS.get(_char_id, SKILL_CONFIGS["whale"]) as Dictionary).get(slot, [20.0, 26.0, 50, 1, 0.0, "proj", 0.45])

func _slot_name(slot: String) -> String:
	return str((CharacterCatalog.get_char(_char_id).get("skills", {}) as Dictionary).get(slot, {}).get("name", slot))

func _domain_radius() -> float:
	return GameState.DOMAIN_RADIUS_CLOSED if _domain_closed else GameState.DOMAIN_RADIUS_OPEN

func _target_distance() -> float:
	return Vector2(_dummy.position.x - _player.position.x, _dummy.position.z - _player.position.z).length()
