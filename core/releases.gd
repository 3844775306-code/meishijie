extends Node
## 管理员经私有隧道发布。客户端只相信固定地址和签名通过的限定平台清单。
const PUBLIC_KEY := """-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAwGo1lu5ZN5o+VatpnIec
+pMQJsWhdkoz2gpKq09YzUFRgFZuxnIJubYrDvj3Rsqz26OqqY57P7EmOekmUYpE
i/lhbVuW6HpnRMuZMdc4bJqXBXW/9y/bSaB/KTmcJgW6hIt2DugEadDuTi98mCM8
k35PcpONFOeTSFCa8eCJdoTRxZpCweL8KigQwchQdNJSzFB7csXSckUi6MJqBceE
M4l5jrDVUXwff3mulFV2ptIZnxn37JVQtltTVIe990FrlWmi/x7tmDr38LBPKzZM
2D23NyS24/zakIuhSktixpqwMbw68Wa9k9eTkqUyUe71KRSwnXhBWZ+jev7rf2OV
FmTqsL/5KqoTnWsE+esUPela3a1+UX7lqp59R1s0+Zqb1T3xocyhPZXCVGiKK5uM
5menqlJQH35F1KQy5Z5f4FoO3R79BExrbOmFXLUQieMjypUlzd3iJ8VF3hKCqo8F
8RjmuBUTA8Yn0KPQFhfSCP+BPZJyBnMM7YHMROfuf4N9AgMBAAE=
-----END PUBLIC KEY-----
"""
const BUILD := 1600
const INSTALL := preload("res://core/package_installer.gd")
const VERSION := "0.16.0-test"
var policy := {}
var code := ""
var blocked := ""
var status := ""
var busy := false
var checked := -1
var downloading: HTTPRequest
var platform := ""
var saved := ""
var prompted := -1
signal changed


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	platform = "Web" if OS.has_feature("web") else OS.get_name()
	if platform in ["Linux","Windows"]:
		platform += "-arm64" if Engine.get_architecture_name()=="arm64" else "-x64"
	if local() or platform=="Web":
		return
	blocked = "正在检查联机版本，请稍候"
	var config := ConfigFile.new()
	config.load(SaveManager.data_root+"updates.cfg")
	code = config.get_value("local","code","")
	if code.length()!=32 or not code.is_valid_hex_number(false):
		code = Crypto.new().generate_random_bytes(16).hex_encode()
		config.set_value("local","code",code)
		config.save(SaveManager.data_root+"updates.cfg")


func local() -> bool:
	return DisplayServer.get_name()=="headless" or OS.has_feature("editor")


func _request_node() -> HTTPRequest:
	var req := HTTPRequest.new()
	req.max_redirects = 0
	req.accept_gzip = false
	if platform!="Web":
		var cert := X509Certificate.new()
		if cert.load_from_string(RunMode.cloud.PUBLIC_CERT)!=OK:
			req.free()
			return null
		req.set_tls_options(TLSOptions.client(cert,"rooms.cr.internal"))
	add_child(req)
	return req


func _web_url() -> String:
	return str(JavaScriptBridge.eval("new URL('wok-version.json',document.baseURI).href",true))+"?v="+str(Time.get_ticks_msec())


func newer() -> bool:
	return int(policy.get("build",0))>BUILD


func verify(data: Dictionary, revision: int) -> Dictionary:
	if not data.get("body") is String or not data.get("signature") is String: return {}
	var pub := CryptoKey.new()
	if pub.load_from_string(PUBLIC_KEY,true)!=OK: return {}
	if not Crypto.new().verify(HashingContext.HASH_SHA256,String(data.body).sha256_buffer(),Marshalls.base64_to_raw(data.signature),pub): return {}
	var m = JSON.parse_string(data.body)
	if not m is Dictionary or m.get("project")!="wok" or m.get("platform")!=platform: return {}
	if not m.has_all(["revision","issued","maintenance","notice","build","min","size","sha","version","notes","trial"]): return {}
	if m.revision<revision or absf(Time.get_unix_time_from_system()-m.issued)>86400: return {}
	if m.min<0 or m.min>m.build or m.build>2100000000: return {}
	if m.build and (m.size<=0 or m.size>536870912 or m.sha.length()!=64 or not m.sha.is_valid_hex_number(false)): return {}
	return m


func check(force := false) -> void:
	if busy: return
	if local():
		status = "开发环境 · 不连接发布服务"
		return
	if not force and checked>=0 and Time.get_ticks_msec()-checked<300000: return
	busy = true
	status = "正在检查版本…"
	changed.emit()
	var req := _request_node()
	var web := platform=="Web"
	var url := _web_url() if web else RunMode.cloud.SHANGHAI+"/updates/v1/"+platform+"/"+code
	var incoming := {}
	if req:
		req.timeout = 6
		req.body_size_limit = 32768
		if req.request(url)==OK:
			var reply = await req.request_completed
			if reply[0]==HTTPRequest.RESULT_SUCCESS and reply[1]==200:
				var parsed = JSON.parse_string(reply[3].get_string_from_utf8())
				if parsed is Dictionary: incoming = parsed
		req.queue_free()
	var config := ConfigFile.new()
	var path := SaveManager.data_root+"updates.cfg"
	config.load(path)
	policy = {}
	if web:
		if incoming.get("platform")=="Web" and incoming.get("build") is float and incoming.get("version") is String:
			policy = {"build":int(incoming.build),"version":incoming.version,"revision":int(incoming.build),"notice":"","notes":"刷新页面载入新版本","trial":false,"min":0,"maintenance":false}
	else:
		policy = verify(incoming,int(config.get_value("local","revision",0)))
	if policy.is_empty():
		status = "暂时无法核实版本，可继续单机游戏"
		blocked = status
		checked = -1
	else:
		saved = ""
		checked = Time.get_ticks_msec()
		blocked = "服务器维护中" if policy.maintenance else ("联网前请先更新" if BUILD<policy.min else "")
		status = blocked if blocked else ("发现新版本" if newer() else "已是最新版本")
		if not web:
			config.set_value("local","revision",int(policy.revision))
			config.save(path)
	busy = false
	changed.emit()


func download() -> void:
	if busy or not newer() or local(): return
	if platform=="Web":
		JavaScriptBridge.eval("location.reload()",true)
		return
	var ext := ".apk" if platform=="Android" else ".zip"
	var dir := "user://updates/"
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))!=OK:
		status = "无法写入更新目录，请检查剩余空间"
		changed.emit()
		return
	var path := dir+"WokVoyage-"+platform+"-"+str(int(policy.build))+ext
	if not valid_file(path):
		downloading = _request_node()
		if not downloading: return
		busy = true
		downloading.timeout = 1800
		downloading.body_size_limit = int(policy.size)
		downloading.download_file = path
		status = "正在下载更新"
		changed.emit()
		var ok := false
		if downloading.request(RunMode.cloud.SHANGHAI+"/updates/files/"+policy.sha)==OK:
			var result = await downloading.request_completed
			ok = result[0]==HTTPRequest.RESULT_SUCCESS and result[1]==200
		downloading.queue_free()
		downloading = null
		busy = false
		if not ok or not valid_file(path):
			status = "下载或校验失败，当前版本未变，请重试"
			changed.emit()
			return
	if not get_tree().current_scene or not is_instance_valid(get_tree().current_scene.get("_popup_card")) or not get_tree().current_scene.get("_popup_card").has_method("_install"):
		status = "下载完成，回主菜单后可安装"
		changed.emit()
		return
	if platform=="Android" or platform.begins_with("Windows"):
		var message := INSTALL.install(path,policy.sha,int(policy.build),"")
		if message=="" and platform.begins_with("Windows"):
			get_tree().quit()
			return
		status = "请允许安装后返回，重新点安装" if message=="permission" else ("请在系统窗口确认安装" if message=="" else message)
	else:
		saved = ProjectSettings.globalize_path(dir)
		status = "下载已校验，请解压并安装新版本"
	changed.emit()


func valid_file(path: String) -> bool:
	return FileAccess.file_exists(path) and FileAccess.get_sha256(path)==policy.sha
