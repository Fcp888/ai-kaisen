extends Node
## 双进程真实 ENet 局域网联机自动化验收测试（Host + Client 真 TCP/UDP 握手 + 同步选人 + 进角斗场！）

var is_server: bool = false
var step: int = 0
var timer: float = 0.0
var seen_connected: bool = false
var seen_char_sync: bool = false
var seen_match_start: bool = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--server":
			is_server = true
	NetworkManager.peer_connected_game.connect(func(id):
		print("[LAN_TEST ", "HOST" if is_server else "CLIENT", "] peer_connected=", id)
		seen_connected = true
	)
	NetworkManager.remote_char_selected.connect(func(cid):
		print("[LAN_TEST ", "HOST" if is_server else "CLIENT", "] remote_char=", cid)
		seen_char_sync = true
	)
	NetworkManager.start_match_signal.connect(func(p1c, p2c):
		print("[LAN_TEST ", "HOST" if is_server else "CLIENT", "] MATCH_START p1=", p1c, " p2=", p2c)
		seen_match_start = true
	)

	if is_server:
		GameState.local_char_id = "claude"
		var err := NetworkManager.start_host("QA自动测试房间")
		print("[LAN_TEST HOST] start_host err=", err)
	else:
		GameState.local_char_id = "gemini"
		timer = 0.7

func _process(delta: float) -> void:
	timer += delta
	if is_server:
		if seen_connected and seen_char_sync and step == 0:
			step = 1
			NetworkManager.host_start_match()
		if seen_match_start and timer > 2.2:
			var ok := seen_connected and seen_char_sync and seen_match_start
			print("[LAN_TEST HOST] RESULT=", "PASS" if ok else "FAIL")
			NetworkManager.close_connection()
			get_tree().quit(0 if ok else 1)
		elif timer > 8.0:
			print("[LAN_TEST HOST] TIMEOUT FAIL conn=", seen_connected, " sync=", seen_char_sync, " start=", seen_match_start)
			get_tree().quit(1)
	else:
		if step == 0 and timer >= 1.2:
			step = 1
			var err := NetworkManager.join_host("127.0.0.1", GameState.DEFAULT_PORT)
			print("[LAN_TEST CLIENT] join_host err=", err)
		if seen_match_start and timer > 2.4:
			var ok := seen_connected and seen_char_sync and seen_match_start
			print("[LAN_TEST CLIENT] RESULT=", "PASS" if ok else "FAIL")
			NetworkManager.close_connection()
			get_tree().quit(0 if ok else 1)
		elif timer > 8.0:
			print("[LAN_TEST CLIENT] TIMEOUT FAIL conn=", seen_connected, " sync=", seen_char_sync, " start=", seen_match_start)
			get_tree().quit(1)
