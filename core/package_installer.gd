extends RefCounted

const UPDATER := "WokVoyage.Updater.exe"
const PLUGIN := "WokPackageInstaller"


# Called only after the release manifest has been authenticated. The download URL may
# require Godot's pinned certificate. Never hand it to a browser or command shell.
static func install(path: String, sha256: String, build: int, _url: String) -> String:
	if build < 1 or build > 2147483647 or sha256.length() != 64 or not sha256.is_valid_hex_number(false):
		return "安装包版本或校验值无效。"
	var file := ProjectSettings.globalize_path(path)
	if not file.is_absolute_path() or not FileAccess.file_exists(file):
		return "找不到已下载的安装包，请重新下载。"
	match OS.get_name():
		"Windows":
			return _windows(file, sha256, build)
		"Android":
			return _android(file, sha256, build)
	return "当前平台不支持直接安装。"


static func _windows(file: String, sha256: String, build: int) -> String:
	var game := OS.get_executable_path()
	var helper := game.get_base_dir().path_join(UPDATER)
	if game.get_file() != "锅铲奇旅.exe" or not FileAccess.file_exists(helper):
		return "缺少 Windows 更新器，请下载并解压完整版本。"
	# Run outside the install directory so the helper itself can be replaced.
	var cache := OS.get_cache_dir().path_join("wokvoyage/installer")
	if DirAccess.make_dir_recursive_absolute(cache) != OK:
		return "无法创建临时更新目录。"
	var worker := cache.path_join(UPDATER)
	if DirAccess.copy_absolute(helper, worker) != OK:
		return "无法启动更新器，请确认没有另一个更新任务正在运行。"
	var digest := FileAccess.get_sha256(helper)
	if digest.is_empty() or digest != FileAccess.get_sha256(worker):
		return "更新器复制校验失败。"
	var args := PackedStringArray([str(OS.get_process_id()), game, file, sha256, str(build)])
	if OS.create_process(worker, args) <= 0:
		return "Windows 无法启动更新器。"
	return ""


static func _android(file: String, sha256: String, build: int) -> String:
	var installer := Engine.get_singleton(PLUGIN) if Engine.has_singleton(PLUGIN) else null
	var method := ""
	if installer != null:
		for candidate in ["installUpdate", "install_update"]:
			if installer.has_method(candidate) or (installer.has_method("has_java_method") and installer.call("has_java_method", candidate)):
				method = candidate
				break
	if method.is_empty():
		return "缺少安装组件，无法打开官方下载页面。"
	var status := str(installer.call(method, file, sha256, build))
	match status:
		"", "permission": return status
		"path": return "APK 文件位置无效，请重新下载。"
		"hash": return "APK 校验失败，请重新下载。"
		"package": return "APK 包名与当前游戏不符，已停止安装。"
		"version": return "APK 版本不匹配或没有高于已安装版本。"
		"signature": return "APK 签名与当前游戏不一致，已停止安装。请勿卸载或清除数据。"
	return "无法启动系统安装程序，请确认设备允许安装应用后重试。"
