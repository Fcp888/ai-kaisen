extends Node3D
class_name MainMenu
## 3D 实时角色展示大厅 + 单人/训练场/局域网自动发现房间/直连 IP 四模式启动界面！

var turntable: Node3D = null
var preview_node: Node3D = null
var rooms_list_box: VBoxContainer = null
var status_label: Label = null
var ip_input: LineEdit = null
var room_input: LineEdit = null
var enemy_opt: OptionButton = null
var diff_opt: OptionButton = null
var start_lan_btn: Button = null
var char_buttons: Dictionary = {}
var desc_label: Label = null

func _ready() -> void:
	_build_3d_stage()
	_build_ui()
	_refresh_preview(GameState.local_char_id)
	NetworkManager.rooms_updated.connect(_on_rooms_updated)
	NetworkManager.peer_connected_game.connect(_on_peer_connected)
	NetworkManager.peer_disconnected_game.connect(_on_peer_disconnected)
	NetworkManager.connection_failed_game.connect(_on_conn_failed)
	NetworkManager.start_match_signal.connect(_on_start_match_rpc)
	NetworkManager.remote_char_selected.connect(func(cid): status_label.text = "对手已选：" + GameState.get_char(cid)["name"])

func _build_3d_stage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.07, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.65, 0.72, 0.92)
	e.ambient_light_energy = 1.15
	e.glow_enabled = true; e.glow_intensity = 0.55
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 32, 0)
	sun.light_energy = 2.0
	add_child(sun)

	var cam := Camera3D.new()
	add_child(cam)
	cam.look_at_from_position(Vector3(-0.35, 1.38, 3.65), Vector3(0.45, 0.95, 0.0), Vector3.UP)

	turntable = Node3D.new()
	turntable.position = Vector3(1.15, 0.0, 0.0)
	add_child(turntable)

	var ped := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.15; cyl.bottom_radius = 1.35; cyl.height = 0.18
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.14, 0.18, 0.30)
	pmat.emission_enabled = true; pmat.emission = Color(0.18, 0.45, 0.90)
	pmat.emission_energy_multiplier = 0.55
	ped.mesh = cyl; ped.position.y = -0.09; ped.material_override = pmat
	turntable.add_child(ped)

func _refresh_preview(char_id: String) -> void:
	if preview_node != null:
		preview_node.queue_free()
	preview_node = Node3D.new()
	turntable.add_child(preview_node)
	var info := GameState.get_char(char_id)
	var path: String = info["model"]
	if ResourceLoader.exists(path):
		var sc: PackedScene = load(path)
		var inst := sc.instantiate()
		preview_node.add_child(inst)
		var ap := _find_ap(inst)
		if ap and ap.has_animation("Idle"):
			var a := ap.get_animation("Idle")
			if a: a.loop_mode = Animation.LOOP_LINEAR
			ap.play("Idle")
	if desc_label:
		var sk: Dictionary = info["skills"]
		desc_label.text = "%s\n• [Q] %s：%s\n• [E] %s：%s\n• [R] %s：%s\n• [F] %s：%s" % [
			info["name"],
			sk["Q"]["name"], sk["Q"]["desc"],
			sk["E"]["name"], sk["E"]["desc"],
			sk["R"]["name"], sk["R"]["desc"],
			sk["F"]["name"], sk["F"]["desc"],
		]
	for k in char_buttons.keys():
		var st: StyleBoxFlat = char_buttons[k].get_theme_stylebox("normal")
		st.border_color = info["accent"] if k == char_id else Color(0.32, 0.38, 0.55, 0.7)
		st.set_border_width_all(3 if k == char_id else 1)

func _find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer: return n
	for c in n.get_children():
		var f := _find_ap(c)
		if f != null: return f
	return null

func _process(delta: float) -> void:
	if turntable:
		turntable.rotation.y += delta * 0.48

func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)

	# 左侧半透明控制面板
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 36; panel.offset_top = 30; panel.offset_bottom = -30; panel.offset_right = 630
	var pst := StyleBoxFlat.new()
	pst.bg_color = Color(0.06, 0.08, 0.16, 0.90)
	pst.border_color = Color(0.32, 0.65, 1.0, 0.55)
	pst.set_border_width_all(2); pst.set_corner_radius_all(16)
	panel.add_theme_stylebox_override("panel", pst)
	root.add_child(panel)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 24)
	mg.add_theme_constant_override("margin_right", 24)
	mg.add_theme_constant_override("margin_top", 20)
	mg.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	mg.add_child(vb)

	var title := Label.new()
	title.text = "AI 拟人乱斗 · AI 咒术回战"
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	vb.add_child(title)

	var sub := Label.new()
	sub.text = "1:30 大圆形决斗场 · 巨型蓝鲸 / 3D封禁 / 算力碾压领域 / 紫星风暴 · 原生局域网联机"
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0))
	vb.add_child(sub)

	# 4 位角色选择卡
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 10)
	for cid in GameState.CHAR_ORDER:
		var info := GameState.get_char(cid)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(128, 72)
		btn.text = info["short"] + "\n" + str(info["tag"]).split(" / ")[0]
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(0.11, 0.14, 0.25, 0.95)
		bs.border_color = Color(0.32, 0.38, 0.55, 0.7)
		bs.set_border_width_all(1); bs.set_corner_radius_all(10)
		btn.add_theme_stylebox_override("normal", bs)
		btn.pressed.connect(func():
			AudioManager.play("ui_click")
			GameState.local_char_id = cid
			NetworkManager.send_char_choice(cid)
			_refresh_preview(cid)
		)
		crow.add_child(btn)
		char_buttons[cid] = btn
	vb.add_child(crow)

	# 技能简介栏
	desc_label = Label.new()
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	desc_label.add_theme_font_size_override("font_size", 14)
	desc_label.add_theme_color_override("font_color", Color(0.86, 0.91, 0.98))
	vb.add_child(desc_label)

	# 单人 vs AI 与 训练场设置
	var ai_row := HBoxContainer.new()
	ai_row.add_theme_constant_override("separation", 12)
	var e_lbl := Label.new(); e_lbl.text = "对手："
	enemy_opt = OptionButton.new()
	for idx in range(GameState.CHAR_ORDER.size()):
		var cid: String = GameState.CHAR_ORDER[idx]
		enemy_opt.add_item(GameState.get_char(cid)["short"], idx)
	enemy_opt.selected = 2  # 默认打白龙娘
	var d_lbl := Label.new(); d_lbl.text = "难度："
	diff_opt = OptionButton.new()
	diff_opt.add_item("简单", 0); diff_opt.add_item("标准", 1); diff_opt.add_item("地狱", 2)
	diff_opt.selected = 1
	ai_row.add_child(e_lbl); ai_row.add_child(enemy_opt); ai_row.add_child(d_lbl); ai_row.add_child(diff_opt)
	vb.add_child(ai_row)

	var play_row := HBoxContainer.new()
	play_row.add_theme_constant_override("separation", 12)
	var b_ai := Button.new(); b_ai.text = "单人开打 (VS AI)"; b_ai.custom_minimum_size = Vector2(220, 48)
	b_ai.pressed.connect(func():
		AudioManager.play("ui_click")
		GameState.mode = GameState.GameMode.VS_AI
		GameState.remote_char_id = GameState.CHAR_ORDER[enemy_opt.selected]
		GameState.ai_difficulty = diff_opt.selected
		get_tree().change_scene_to_file("res://scenes/Arena.tscn")
	)
	var b_tr := Button.new(); b_tr.text = "训练场 (无限蓝零CD)"; b_tr.custom_minimum_size = Vector2(210, 48)
	b_tr.pressed.connect(func():
		AudioManager.play("ui_click")
		GameState.mode = GameState.GameMode.TRAINING
		GameState.remote_char_id = GameState.CHAR_ORDER[enemy_opt.selected]
		get_tree().change_scene_to_file("res://scenes/Arena.tscn")
	)
	play_row.add_child(b_ai); play_row.add_child(b_tr)
	vb.add_child(play_row)

	# 局域网联机分区
	var sep := HSeparator.new(); vb.add_child(sep)
	var lan_title := Label.new()
	lan_title.text = "局域网联机（同 WiFi / 热点） · 本机 IP：" + ", ".join(GameState.get_lan_ips())
	lan_title.add_theme_font_size_override("font_size", 15)
	lan_title.add_theme_color_override("font_color", Color(0.55, 0.96, 0.72))
	vb.add_child(lan_title)

	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 10)
	room_input = LineEdit.new(); room_input.placeholder_text = "房间名（默认 AI角斗场房间）"
	room_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_host := Button.new(); b_host.text = "创建房间"; b_host.custom_minimum_size = Vector2(120, 38)
	b_host.pressed.connect(func():
		AudioManager.play("ui_click")
		var err := NetworkManager.start_host(room_input.text)
		status_label.text = "已开房！等待同学加入… IP: %s 端口 %d" % [", ".join(GameState.get_lan_ips()), GameState.DEFAULT_PORT] if err == OK else "开房失败，端口可能被占用"
	)
	start_lan_btn = Button.new(); start_lan_btn.text = "开始联机对战"; start_lan_btn.custom_minimum_size = Vector2(130, 38)
	start_lan_btn.disabled = true
	start_lan_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		NetworkManager.host_start_match()
	)
	host_row.add_child(room_input); host_row.add_child(b_host); host_row.add_child(start_lan_btn)
	vb.add_child(host_row)

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 10)
	ip_input = LineEdit.new(); ip_input.placeholder_text = "输入同学 IP（如 10.102.231.242）"
	ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_join := Button.new(); b_join.text = "直连加入"; b_join.custom_minimum_size = Vector2(120, 38)
	b_join.pressed.connect(func():
		AudioManager.play("ui_click")
		var ip := ip_input.text.strip_edges()
		if ip == "": status_label.text = "请先填写主机 IP 或点下方自动发现的房间！"; return
		var err := NetworkManager.join_host(ip)
		status_label.text = "正在连接 %s ..." % ip if err == OK else "连接失败"
	)
	join_row.add_child(ip_input); join_row.add_child(b_join)
	vb.add_child(join_row)

	rooms_list_box = VBoxContainer.new()
	var scan_hint := Label.new()
	scan_hint.text = "自动扫描到的局域网房间（同 WiFi 下无需手输 IP）："
	scan_hint.add_theme_font_size_override("font_size", 13)
	scan_hint.add_theme_color_override("font_color", Color(0.70, 0.80, 0.92))
	vb.add_child(scan_hint)
	vb.add_child(rooms_list_box)

	status_label = Label.new()
	status_label.text = "准备就绪！选好角色即可开战。"
	status_label.add_theme_font_size_override("font_size", 14)
	status_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.40))
	vb.add_child(status_label)

func _on_rooms_updated(rooms: Array) -> void:
	for c in rooms_list_box.get_children():
		c.queue_free()
	for r in rooms:
		var b := Button.new()
		b.text = "加入 [%s] (%s:%d)" % [r["name"], r["ip"], r["port"]]
		var rip: String = r["ip"]; var rport: int = r["port"]
		b.pressed.connect(func():
			AudioManager.play("ui_click")
			NetworkManager.join_host(rip, rport)
			status_label.text = "正在加入 %s ..." % rip
		)
		rooms_list_box.add_child(b)

func _on_peer_connected(id: int) -> void:
	if NetworkManager.is_hosting:
		status_label.text = "同学已连入！(ID %d) 点【开始联机对战】即可开打！" % id
		start_lan_btn.disabled = false
	else:
		status_label.text = "已连入主机！等待房主开始对战……"

func _on_peer_disconnected(_id: int) -> void:
	start_lan_btn.disabled = true
	status_label.text = "对方已断开连接。"

func _on_conn_failed() -> void:
	start_lan_btn.disabled = true
	status_label.text = "连接主机失败，请确认同一 WiFi 且已放行防火墙端口 27890。"

func _on_start_match_rpc(_p1: String, _p2: String) -> void:
	get_tree().change_scene_to_file("res://scenes/Arena.tscn")
