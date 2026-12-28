extends Node
## 原有合成提示音与独立厨房拟音。音乐与环境各走自己的通道。
## 用法：Sfx.play(&"coin")；油锅那种持续声用 Sfx.loop_player(&"sizzle") 自己挂节点。
const RATE := 22050
const POOL := 12
const BASE_DB := -6.0

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _last_music_stop := -1
var _next := 0
var _priority := 0
var _last_ms := {}
var _play_second := {}
var score := preload("res://core/score.gd").new()
const FOLEY := ["cut", "cut_second", "lift", "scrape", "steam", "ice", "bowl", "shutter", "immerse", "seal", "paper"]
const ALTERNATES := [&"lift", &"scrape", &"steam", &"seal", &"bowl", &"paper"]
const PROTECTED := [&"burn", &"coin", &"lift", &"done", &"seal"]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	add_child(score)
	for sound in FOLEY:
		_streams[StringName(sound)] = load("res://assets/audio/" + sound + ".ogg")
	for id in ALTERNATES:
		var variant := StringName(String(id) + "_alt")
		_streams[variant] = load("res://assets/audio/" + String(variant) + ".ogg")
	_streams[&"alarm"] = _wav(_alarm())
	_streams[&"ping"] = _wav(_call_chime())
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.bus = Settings.SFX_BUS
		add_child(p)
		_pool.append(p)


func stop_all() -> void:
	if score.section != &"off" and score.player.stream:
		_last_music_stop = Time.get_ticks_msec()
	score.section = &"off"
	score.player.stop()
	for voice in _pool:
		voice.stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop_all()


func _exit_tree() -> void:
	# 限帧退出等路径不会发窗口关闭通知，自动加载节点离树时也要收掉音乐。
	stop_all()
	score.player.stream = null
	# stop 会让混音线程淡出。正常退出按钮已留出 100 毫秒，只补足直接退出时的余量。
	if _last_music_stop >= 0 and not OS.has_feature("web"):
		var left := 100 - (Time.get_ticks_msec() - _last_music_stop)
		if left > 0:
			OS.delay_msec(left)


func has_sound(id: StringName) -> bool:
	return _streams.has(id)


## 一次性音效。pitch 用来给同一段声音加变化，避免脚步听起来像节拍器。
func play(id: StringName, volume_db := 0.0, pitch := 1.0) -> void:
	if not _streams.has(id) or _pool.is_empty():
		return
	var now := Time.get_ticks_msec()
	var interval := 0
	if id == &"step":
		interval = 80
	elif id == &"alarm":
		interval = 520
	elif id == &"ping":
		interval = 350
	elif id in [&"coin", &"done", &"cut", &"cut_second", &"immerse", &"lift"]:
		interval = 90
	if interval and now - int(_last_ms.get(id, -1000)) < interval:
		return
	_last_ms[id] = now
	if id in [&"burn", &"alarm", &"ping"]:
		score.quiet_for_cue()
	# 每种拟音交替轻、重版本，不动游戏随机数。警报和队友呼叫各留一路。
	var key := id
	if id in ALTERNATES:
		if _play_second.get(id, false):
			key = StringName(String(id) + "_alt")
		_play_second[id] = key == id
	var idx := _next
	if id == &"alarm":
		idx = POOL - 1
	elif id == &"ping":
		idx = POOL - 2
	elif id in PROTECTED:
		idx = POOL - 4 + _priority
		_priority = (_priority + 1) % 2
	else:
		_next = (_next + 1) % (POOL - 4)
	var p := _pool[idx]
	p.stream = _streams[key]
	p.volume_db = BASE_DB + volume_db
	p.pitch_scale = pitch
	p.play()


## 给持续声用：返回一个配好 stream 的播放器，调用方 add_child 后自己控制 playing
func loop_player(id: StringName, volume_db := -20.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = "Loop_" + String(id)
	p.bus = Settings.STREET_BUS if id == &"ambience" else Settings.SFX_BUS
	p.stream = _streams.get(id)
	p.volume_db = volume_db
	return p


# ---------------------------------------------------------------- 合成

func _build() -> void:
	_streams[&"step"] = _wav(_step())
	_streams[&"pickup"] = _wav(_pickup())
	_streams[&"put"] = _wav(_put())
	_streams[&"done"] = _wav(_done())
	_streams[&"coin"] = _wav(_coin())
	_streams[&"burn"] = _wav(_burn())
	_streams[&"lost"] = _wav(_lost())
	_streams[&"arrive"] = _wav(_arrive())
	_streams[&"ui"] = _wav(_ui())
	_streams[&"mutter"] = _wav(_mutter())
	_streams[&"thanks"] = _wav(_thanks())
	_streams[&"sizzle"] = _wav(_sizzle(), true)
	_streams[&"ambience"] = _wav(_ambience(), true)
	# 玩家自己的"身体声音"：搬重物的哼、投掷破风、出餐小哼、被烫一咝、空闲吹口哨 / 叹气
	_streams[&"heave"] = _wav(_heave())
	_streams[&"whoosh"] = _wav(_whoosh())
	_streams[&"cheer"] = _wav(_cheer())
	_streams[&"hiss"] = _wav(_hiss())
	_streams[&"whistle"] = _wav(_whistle())
	_streams[&"sigh"] = _wav(_sigh())


func _buf(seconds: float) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(int(RATE * seconds))
	return a


func _wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	# Godot 4.7 的 WAV 混音器可能读取 loop_end 本身（godot#119778）。
	# 多存一帧循环开头，确保边界可读，又不改变原来的循环周期。
	var looping := loop and not samples.is_empty()
	bytes.resize((samples.size() + int(looping)) * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	if looping:
		bytes.encode_s16(samples.size() * 2, bytes.decode_s16(0))
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = samples.size()
	s.data = bytes
	return s


## 白噪声 + 一阶低通，alpha 越小越闷
func _lowpass_noise(n: int, alpha: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n)
	var y := 0.0
	for i in n:
		var x := rng.randf() * 2.0 - 1.0
		y += (x - y) * alpha
		a[i] = y
	return a


## 油锅：闷噪声 + 随机爆点 + 缓慢起伏，首尾交叉淡化让循环接得上
func _sizzle() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261223
	var n := int(RATE * 2.0)
	var a := _lowpass_noise(n, 0.28, rng)
	var hiss := _lowpass_noise(n, 0.02, rng)
	for i in n:
		var t := float(i) / RATE
		var breathe := 0.62 + 0.38 * sin(TAU * 1.7 * t) * sin(TAU * 0.6 * t)
		var pop := 0.0
		if rng.randf() < 0.0012:
			pop = (rng.randf() * 2.0 - 1.0) * 0.8
		a[i] = (a[i] * 2.0 * breathe + hiss[i] * 0.8 + pop) * 0.5
	var fade := int(RATE * 0.2)
	for i in fade:
		var k := float(i) / float(fade)
		a[i] = a[i] * k + a[n - fade + i] * (1.0 - k)
	return a


## 火候警报上行，搭档呼叫下行。
func _alarm() -> PackedFloat32Array:
	var a := _buf(0.38)
	for i in a.size():
		var sec := float(i) / RATE
		var x := fmod(sec, 0.19)
		var tone := 784.0 if sec < 0.19 else 988.0
		a[i] = 0.48 * sin(TAU * tone * x) * minf(1, x * 220) * exp(-x * 28)
	return a


func _call_chime() -> PackedFloat32Array:
	var a := _buf(0.42)
	for i in a.size():
		var sec := float(i) / RATE
		var x := sec if sec < 0.15 else sec - 0.15
		var phase := TAU * (660.0 if sec < 0.15 else 440.0) * x
		var note := 0.40 * sin(phase) + 0.12 * sin(phase * 2.02)
		a[i] = note * minf(1, x * 300) * exp(-x * 21)
	return a


## 脚步，低频的闷响。
func _step() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var a := _buf(0.09)
	var lp := 0.0
	var n := a.size()
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.09
		var env := exp(-t * 42.0)
		a[i] = (lp * 2.6 + sin(TAU * 92.0 * t) * 0.55) * env * 0.55
	return a


## 拿起：高频短噪声，像塑料碰撞
func _pickup() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var a := _buf(0.08)
	var lp := 0.0
	var n := a.size()
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.5
		var env := exp(-t * 70.0)
		a[i] = (x - lp) * env * 0.45 + sin(TAU * 620.0 * t) * env * 0.18
	return a


## 放入：闷而低的钝响
func _put() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var a := _buf(0.14)
	var n := a.size()
	var f := 150.0
	for i in n:
		var t := float(i) / RATE
		f = lerpf(150.0, 88.0, clampf(t / 0.14, 0.0, 1.0))
		var env := exp(-t * 26.0)
		a[i] = (sin(TAU * f * t) * 0.7 + (rng.randf() * 2.0 - 1.0) * 0.16) * env * 0.6
	return a


## 出炉：两声清亮的小铃，提示"该取了"
func _done() -> PackedFloat32Array:
	var a := _buf(0.55)
	var n := a.size()
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		v += sin(TAU * 1046.5 * t) * exp(-t * 7.0) * 0.42
		v += sin(TAU * 1568.0 * t) * exp(-t * 11.0) * 0.22
		if t > 0.09:
			var t2 := t - 0.09
			v += sin(TAU * 1318.5 * t2) * exp(-t2 * 9.0) * 0.3
		a[i] = v
	return a


## 收钱：两枚硬币
func _coin() -> PackedFloat32Array:
	var a := _buf(0.42)
	var n := a.size()
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		v += sin(TAU * 1318.5 * t) * exp(-t * 13.0) * 0.34
		v += sin(TAU * 1975.5 * t) * exp(-t * 19.0) * 0.16
		if t > 0.06:
			var t2 := t - 0.06
			v += sin(TAU * 1760.0 * t2) * exp(-t2 * 11.0) * 0.3
		a[i] = v
	return a


## 糊了：往下掉的嗡嗡声 + 噪声
func _burn() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var a := _buf(0.55)
	var n := a.size()
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(240.0, 92.0, clampf(t / 0.5, 0.0, 1.0))
		phase += TAU * f / RATE
		var env := exp(-t * 3.2) * clampf(t * 24.0, 0.0, 1.0)
		var saw := fmod(phase / TAU, 1.0) * 2.0 - 1.0
		a[i] = (saw * 0.34 + (rng.randf() * 2.0 - 1.0) * 0.1) * env
	return a


## 跑单：一声下行的叹气
func _lost() -> PackedFloat32Array:
	var a := _buf(0.6)
	var n := a.size()
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(392.0, 233.0, clampf(t / 0.55, 0.0, 1.0))
		phase += TAU * f / RATE
		var env := exp(-t * 3.0) * clampf(t * 18.0, 0.0, 1.0)
		a[i] = (sin(phase) * 0.3 + sin(phase * 2.0) * 0.08) * env
	return a


## 门铃：客人进门，两音下行
func _arrive() -> PackedFloat32Array:
	var a := _buf(0.7)
	var n := a.size()
	for i in n:
		var t := float(i) / RATE
		var v := sin(TAU * 987.8 * t) * exp(-t * 5.5) * 0.26
		if t > 0.16:
			var t2 := t - 0.16
			v += sin(TAU * 784.0 * t2) * exp(-t2 * 5.0) * 0.24
		a[i] = v
	return a


## 界面点击：极短的木鱼感
func _ui() -> PackedFloat32Array:
	var a := _buf(0.05)
	var n := a.size()
	for i in n:
		var t := float(i) / RATE
		a[i] = (sin(TAU * 1200.0 * t) * 0.3 + sin(TAU * 2400.0 * t) * 0.12) * exp(-t * 90.0)
	return a


## 市井底噪：12 秒一循环，远处车流 + 人声嗡鸣 + 两下喇叭
func _ambience() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var n := int(RATE * 12.0)
	var rumble := _lowpass_noise(n, 0.004, rng)   # 极低频：车流
	var crowd := _lowpass_noise(n, 0.055, rng)    # 中频：人声底
	var a := PackedFloat32Array()
	a.resize(n)
	for i in n:
		var t := float(i) / RATE
		# 两个不同周期的慢速包络相乘，听不出规律
		var traffic := 0.5 + 0.5 * sin(TAU * t / 6.0 + 0.4) * sin(TAU * t / 3.1)
		var voices := 0.45 + 0.55 * sin(TAU * t * 0.37) * sin(TAU * t * 0.23 + 1.1)
		a[i] = rumble[i] * 4.2 * traffic + crowd[i] * 2.2 * voices * 0.5
	_honk(a, 3.2)
	_honk(a, 8.6)
	# 首尾交叉淡化，循环接缝处不留"咔"
	var fade := int(RATE * 0.6)
	for i in fade:
		var k := float(i) / float(fade)
		a[i] = a[i] * k + a[n - fade + i] * (1.0 - k)
	return a


## 远处的车喇叭：两个近距离谐音，混得很轻
func _honk(a: PackedFloat32Array, at: float) -> void:
	var start := int(at * RATE)
	var dur := int(RATE * 0.28)
	for i in dur:
		var idx := start + i
		if idx >= a.size():
			return
		var t := float(i) / RATE
		var env := clampf(t * 30.0, 0.0, 1.0) * exp(-t * 6.0)
		a[idx] += (sin(TAU * 361.0 * t) + sin(TAU * 452.0 * t) * 0.7) * env * 0.03


## 等急了的咕哝：低通噪声 + 断续包络
func _mutter() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var n := int(RATE * 0.34)
	var base := _lowpass_noise(n, 0.1, rng)
	var a := PackedFloat32Array()
	a.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := clampf(t * 16.0, 0.0, 1.0) * exp(-t * 6.0)
		var wobble := 0.6 + 0.4 * sin(TAU * 7.0 * t)
		a[i] = base[i] * 3.4 * env * wobble * 0.5
	return a


## 拿到餐的两声轻"谢谢"
func _thanks() -> PackedFloat32Array:
	var a := _buf(0.34)
	var n := a.size()
	for i in n:
		var t := float(i) / RATE
		var v := sin(TAU * 784.0 * t) * exp(-t * 14.0) * 0.22
		if t > 0.09:
			var t2 := t - 0.09
			v += sin(TAU * 1046.5 * t2) * exp(-t2 * 12.0) * 0.2
		a[i] = v
	return a


# ---------------------------------------------------------------- 玩家的身体声音
#
# 这一组都是"人发出来的动静"，合成思路一律是：一个能滑音的低频基音（喉咙）
# + 一层滤过的噪声（气），再按动作给包络。比找素材可靠，也不会撞车。

## 搬起重物：闷在喉咙里的一声"嗯"——低频往下滑，裹一点气
func _heave() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var a := _buf(0.36)
	var n := a.size()
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(138.0, 88.0, clampf(t / 0.32, 0.0, 1.0))
		phase += TAU * f / RATE
		var x := rng.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.06
		var env := clampf(t * 24.0, 0.0, 1.0) * exp(-t * 6.5)
		a[i] = (sin(phase) * 0.5 + sin(phase * 2.0) * 0.16 + lp * 1.8) * env * 0.5
	return a


## 投掷破风：一阶低通的噪声再取差分（高通），越飞越亮 —— "嗖"
func _whoosh() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 43
	var a := _buf(0.26)
	var n := a.size()
	var lp := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := clampf(t / 0.26, 0.0, 1.0)
		var x := rng.randf() * 2.0 - 1.0
		lp += (x - lp) * lerpf(0.06, 0.26, k)      # 从闷到亮，听感上就是"飞出去"
		var hp := lp - prev
		prev = lp
		var env := clampf(t * 24.0, 0.0, 1.0) * exp(-t * 8.5)
		a[i] = hp * 9.0 * env
	return a


## 出餐小哼：两个音往上跳一下，鼻音重（+3 次谐音）才像人哼的
func _cheer() -> PackedFloat32Array:
	var a := _buf(0.32)
	var n := a.size()
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 659.3 if t < 0.13 else 880.0
		phase += TAU * f / RATE
		var env := clampf(t * 34.0, 0.0, 1.0) * exp(-t * 8.0)
		a[i] = (sin(phase) * 0.2 + sin(phase * 2.0) * 0.07 + sin(phase * 3.0) * 0.03) * env
	return a


## 被烫一咝：很亮很短的噪声（齿音），衰减极快
func _hiss() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 47
	var a := _buf(0.24)
	var n := a.size()
	var lp := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.44
		var hp := lp - prev
		prev = lp
		var env := clampf(t * 70.0, 0.0, 1.0) * exp(-t * 11.0)
		a[i] = hp * 14.0 * env * 0.7
	return a


## 空闲吹口哨：G5 → C6 → A5 三个音，音之间滑过去，加一点颤音才不像合成器
func _whistle() -> PackedFloat32Array:
	var a := _buf(1.05)
	var n := a.size()
	var keys := [784.0, 1046.5, 880.0]
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var seg := clampf(t / 0.32, 0.0, 2.999)
		var k := int(seg)
		var fk := seg - float(k)
		var f: float = keys[2]
		if k < 2:
			# 前 55% 稳住音高，后 45% 滑到下一个音
			f = lerpf(keys[k], keys[k + 1], smoothstep(0.55, 1.0, fk))
		phase += TAU * f / RATE
		var wob := sin(TAU * 5.6 * t) * 0.012          # 颤音
		var env := clampf(t * 16.0, 0.0, 1.0) * exp(-t * 2.1)
		a[i] = (sin(phase + wob) * 0.24 + sin(phase * 3.0) * 0.025) * env
	return a


## 叹气：一口气呼出来，噪声 + 一条往下滑的低音
func _sigh() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var a := _buf(0.72)
	var n := a.size()
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(236.0, 162.0, clampf(t / 0.66, 0.0, 1.0))
		phase += TAU * f / RATE
		var x := rng.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.085
		var env := clampf(t * 9.0, 0.0, 1.0) * exp(-t * 2.8)
		a[i] = (lp * 2.4 + sin(phase) * 0.11) * env * 0.5
	return a
