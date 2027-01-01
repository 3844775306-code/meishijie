extends Node
## 本地开发只连本机。发布配置必须使用 HTTPS，客户端仅持有公开 server key。
const DEFAULT_URL := "http://127.0.0.1:17350"
const SHANGHAI := "https://139.224.40.126/street"
const PUBLIC_CERT := """-----BEGIN CERTIFICATE-----
MIIEUTCCArmgAwIBAgIUEMOqnNah6oWmb8yzX/EL7f5DkwAwDQYJKoZIhvcNAQEL
BQAwHDEaMBgGA1UEAwwRcm9vbXMuY3IuaW50ZXJuYWwwHhcNMjYxMjI3MDcyNjMy
WhcNMjkwMzMxMDcyNjMyWjAcMRowGAYDVQQDDBFyb29tcy5jci5pbnRlcm5hbDCC
AaIwDQYJKoZIhvcNAQEBBQADggGPADCCAYoCggGBAKjM6W44J1y8M0VeHmyw/Acc
5899i6JSQY+vAvZwFVBQNDLxY5lqeNcisdNWtRnlrsiLp6wMPGzKLOJUteEPKotd
thxgX5Ct2kXSs1scgypWIM2CGjNlG4NNBp3cX2D2ZdljQ4XJNytCWKvExKumcXtL
cjgMfL4b7gMRGWa8r1FVNduGWNbGcKa0pEWC3IwQnEfAQucMowJ/4cnv7gmDqF2T
iFsjxCAwQQ5UfzT3VzZ5Gslu74kYQVz3Sk0ywHaKKxlau4qQuyZq5O4V0PQEgbuN
OrcPUC2nnGiyLJzeuQUbpFYo2EzyP/x3c/0x/sw6WTY4m38eTavDczHLtKnjISh3
sFbEuZdgzZOBc6FvHsX/sdKSMMznvCWSKoAMuyOCe3mIdYrw7m3mffbgkdkG5EJ7
KPe6YJsQ9/CsrTsa2JgKYQQXeuPZX2gDLBEoGMYmsaGMOnFVIRFvf0TdoQAj9j9E
2jjQ1GiAEZfi33FAyrTArj7YiUQWCnRUGaNbDU8fkQIDAQABo4GKMIGHMB0GA1Ud
DgQWBBSBQaottnepIjKcU0opFFryDS63MDAfBgNVHSMEGDAWgBSBQaottnepIjKc
U0opFFryDS63MDAiBgNVHREEGzAZghFyb29tcy5jci5pbnRlcm5hbIcEi+AofjAM
BgNVHRMBAf8EAjAAMBMGA1UdJQQMMAoGCCsGAQUFBwMBMA0GCSqGSIb3DQEBCwUA
A4IBgQBiKWt/0upC+TSMg2laP0AR+RZKR7MsdPBkXzrwKqy+iBQQ1CbCSjV0Xhle
Er3X/xqD9oIln0u/ARdLdDz4IkBL9ZxmXFHHHYiGWwtzGQB2joR9rLpdDvWhU1Hy
7tRX5buqgX4Od8M17c/E4fyHt+RLPQfcB/TMn9CTR8Yclpa7PBEyRID4Ew7OqXVL
lrkbYFMoDYNrmi5k4pngvd1VT/JJ58XXlXY5XlbXbvfMT3kJvrWy8sGBPK0JZUX9
Z5uzz+uUpzdep/SK+70Uf8twjTOlY8Af7byPHOQugEnOp//TpZJ+cgO6/+LaSz1I
zQZGw1Lr8wTN5FZ16HLCVuY5vBaievBik63XqozCbjn1XeZCVw4vQ7c2iPYIgCMz
/lM6zqPSSrdnbc1Rfwz2rx37iqlNH1wwn+zBL5WXgQUmBrWBgDTdBsrElrSxLs/l
WIPs0qE10qXB9Hj4hwLClRunDm5nbZrIGxyrxLyJTtExyKAD103/pIGlmdyaVk4D
zurwIYY=
-----END CERTIFICATE-----
"""
var endpoint := DEFAULT_URL
var client_key := "street-local"
var token := ""
var refresh := ""
var user := {}
var remember := false
var notice := ""
var busy := false
var restored := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() != "headless" or "--shanghai" in OS.get_cmdline_user_args():
		endpoint = SHANGHAI
		client_key = "street-v04"

func _config() -> String:
	return SaveManager.data_root + "street.cfg"

func _persist() -> void:
	var f := ConfigFile.new()
	f.load(_config())
	f.set_value("session", endpoint, refresh if remember else "")
	f.save(_config())

func _post(path: String, body: Dictionary, bearer := "") -> Dictionary:
	if OS.has_feature("web"):
		return {"error":"网页版暂只支持离线练习，请在客户端登录"}
	if RunMode.releases.blocked and path!="session/logout":
		return {"error":RunMode.releases.blocked}
	var req := HTTPRequest.new()
	if endpoint == SHANGHAI:
		var cert := X509Certificate.new()
		if cert.load_from_string(PUBLIC_CERT) != OK:
			req.free()
			return {"error":"无法载入服务器证书"}
		req.set_tls_options(TLSOptions.client(cert,"rooms.cr.internal"))
		req.max_redirects = 0
	add_child(req)
	req.timeout = 60 if endpoint==DEFAULT_URL and DisplayServer.get_name()=="headless" else 9
	req.body_size_limit = 2097152
	var auth := "Bearer " + bearer if bearer else "Basic " + Marshalls.utf8_to_base64(client_key + ":")
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: " + auth])
	var base := "http://127.0.0.1:17361" if path=="mail" and endpoint==DEFAULT_URL else endpoint
	if req.request(base + "/v2/" + path, headers, HTTPClient.METHOD_POST, JSON.stringify(body)) != OK:
		req.queue_free()
		return {"error":"连接失败，可继续离线玩"}
	var res = await req.request_completed
	req.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error":"云服务未连接，可继续离线玩"}
	if res[1] != 200:
		if path=="mail":
			return {"error":"操作太频繁，请稍后重试" if res[1]==429 else "邮件服务暂不可用，请稍后重试"}
		return {"error":"登录失效或凭据错误" if res[1] == 401 else "请求失败（%d），请检查输入或稍后重试" % res[1], "code":res[1]}
	var decoded = JSON.parse_string(res[3].get_string_from_utf8())
	return decoded if decoded is Dictionary else {"error":"响应异常"}

func _tokens(data: Dictionary) -> void:
	token = data.token
	refresh = data.get("refresh_token", refresh)
	_persist()

func login(email: String, password: String, register: bool, keep: bool) -> Dictionary:
	if password.length() < 8 or not email.contains("@"):
		return {"error":"请填写邮箱和至少 8 位密码"}
	var data := await _post("account/authenticate/email?create=" + ("true" if register else "false"), {"email":email.strip_edges().to_lower(),"password":password})
	if data.has("error"):
		if data.get("code")==429:
			return {"error":"登录次数较多，请稍后再试"}
		return data
	notice = ""
	remember = keep
	_tokens(data)
	return await street_request("me")

func on_home() -> void:
	await restore()
	if user.is_empty() or busy or SaveManager.current_id.is_empty():
		return
	var id := SaveManager.current_id
	if not automatic(id):
		return
	busy = true
	var r := await upload(id)
	notice = r.get("error","已自动备份")
	busy = false

func automatic(id: String, set_flag := -1) -> bool:
	var f := ConfigFile.new()
	f.load(_config())
	var section := "auto_" + str(user.uid)
	if set_flag >= 0:
		f.set_value(section,id,set_flag == 1)
		f.save(_config())
	return f.get_value(section,id,false)

func restore() -> void:
	if restored:
		return
	restored = true
	var f := ConfigFile.new()
	f.load(_config())
	refresh = f.get_value("session", endpoint, "")
	if refresh:
		remember = true
		busy = true
		var r := await street_request("me")
		notice = r.get("error","")
		busy = false

func logout() -> void:
	RunMode.arena.disconnect_live()
	var old := token
	var other := refresh
	token = ""
	refresh = ""
	user = {}
	remember = false
	notice = ""
	_persist()
	if old:
		_post("session/logout", {"token":old,"refresh_token":other}, old)

func street_request(op: String, args := {}) -> Dictionary:
	var p: Dictionary = args.duplicate()
	p.op = op
	if op in ["start","finish","rank"]: p.rules = 10
	var result := {"code":401,"error":"请先登录"}
	if token:
		result = await _post("rpc/street?unwrap=true", p, token)
	if result.get("code") == 401 and refresh:
		var session := await _post("account/session/refresh", {"token":refresh})
		if session.has("error"):
			return session
		_tokens(session)
		result = await _post("rpc/street?unwrap=true", p, token)
	if (op=="start" and result.has("ticket") and result.get("rules")!=10) or (op=="rank" and result.has("rows") and not str(result.get("board","")).begins_with("v10_")):
		return {"error":"服务器尚未启用新赛季规则，可先离线游玩"}
	if op in ["me","profile"] and result.has("uid"):
		user = result
	return result

func submit_service(mode: String, ticket: String, events: Array, elapsed: float) -> void:
	busy = true
	var r := await street_request("finish",{"mode":mode,"ticket":ticket,"events":events,"elapsed":elapsed})
	notice = str(r.get("error","今日 %d 分 · 榜单保留最高分" % r.get("score",0)))
	if r.has("score") and user: user.best = maxi(user.best,int(r.get("served",0)))
	busy = false


func revision(id: String, update := -1) -> int:
	var f := ConfigFile.new()
	f.load(_config())
	if update >= 0:
		f.set_value(user.uid, id, update)
		f.save(_config())
	return int(f.get_value(user.uid, id, 0))

func upload(id: String) -> Dictionary:
	var save = SaveManager._read(id)
	if not save is Dictionary:
		return {"error":"无法读取本机存档"}
	if user.is_empty():
		return {"error":"请先登录"}
	var owner = user.uid
	var result := await street_request("push", {"slot":id,"rev":revision(id),"save":save})
	if owner!=user.get("uid",""):
		return {"error":"账号已切换，请重新查看备份"}
	if result.has("rev"):
		revision(id,int(result.rev))
	return result

func download(slot: String, index: int) -> Dictionary:
	var owner = user.get("uid","")
	var r := await street_request("pull", {"slot":slot,"index":index})
	if owner!=user.get("uid",""):
		return {"error":"账号已切换，已取消下载"}
	if not r.has("save"):
		return r
	var s = r.save
	if not s is Dictionary or not s.get("stock") is Dictionary or not s.get("meta") is Dictionary or not s.has("day") or not s.has("money"):
		return {"error":"存档不完整"}
	var id := slot
	if not id.is_valid_identifier() or not id.begins_with("run_") or id.length()>80:
		return {"error":"存档编号无效"}
	if FileAccess.file_exists(SaveManager.path_of(id)) or index > 0:
		id = "run_copy_" + Crypto.new().generate_random_bytes(12).hex_encode()
	if not SaveManager._write(id,s):
		return {"error":"写入失败"}
	if id == slot:
		revision(id,int(r.rev))
	return {"local":id}
