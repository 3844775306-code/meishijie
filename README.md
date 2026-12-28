# 美食街 · 街坊与分店

**[在线开店](https://3844775306-code.github.io/meishijie/)　·　[下载 v0.3.0](https://github.com/3844775306-code/meishijie/releases/tag/v0.3.0)　·　[玩家指南](玩法_街坊与分店.md)**

从土豆箱里拿出一颗土豆，切条、下锅，把第一份薯条送到 2 号窗口。两分钟的午市收摊后，看看赚了多少钱，再决定明天买一台新炸锅，还是攒钱开分店。

![美食街的店铺街景](assets/textures/home_stall.png)

## 一个人经营，两个人同厨

- **生涯**　八章各有一种厨房布局。18 道主线菜和 10 道街口小吃可以搭成套餐。记住熟客的口味，备战第 48 天的街坊宴，之后还能继续经营。
- **分店**　在六处店面里挑一家亲自掌勺，给其他店安排员工。每天打烊都能查账，看清原料、工资、房租和税费。
- **合作**　两台设备使用同版本客户端，连入同一个局域网。房主在「双人联机」里开房，搭档填写房主的局域网 IP。按 C 认领订单，两人同时踩圆盘能开门 12 秒，隔着柜台也能传菜。默认使用 UDP 7777，进度由房主保存。

## 选择版本

| 平台 | 下载与启动 |
| --- | --- |
| Windows | [常用 x64 版](https://github.com/3844775306-code/meishijie/releases/download/v0.3.0/Meishijie-v0.3.0-Windows-x64.zip) · [ARM64 版](https://github.com/3844775306-code/meishijie/releases/download/v0.3.0/Meishijie-v0.3.0-Windows-arm64.zip)　解压后运行 `Meishijie.exe` |
| Android | [APK](https://github.com/3844775306-code/meishijie/releases/download/v0.3.0/Meishijie-v0.3.0-Android.apk)　Android 7.0 起，含 ARM64、ARMv7 和 x86_64。与早期调试包独立安装，存档分开 |
| macOS | [通用版](https://github.com/3844775306-code/meishijie/releases/download/v0.3.0/Meishijie-v0.3.0-macOS-universal.zip)　支持 Apple 芯片与 Intel。临时签名，未经 Apple 公证，系统可能阻止首次启动 |
| Linux | [x86_64](https://github.com/3844775306-code/meishijie/releases/download/v0.3.0/Meishijie-v0.3.0-Linux-x86_64.tar.gz) · [ARM64](https://github.com/3844775306-code/meishijie/releases/download/v0.3.0/Meishijie-v0.3.0-Linux-arm64.tar.gz)　解压后运行对应架构的可执行文件 |
| Web | [在线玩](https://3844775306-code.github.io/meishijie/) · [静态网页包](https://github.com/3844775306-code/meishijie/releases/download/v0.3.0/Meishijie-v0.3.0-Web.zip)　需要 WebGL 2，支持触屏与单机存档。解压后用静态服务器托管 |

**存档提醒**　网页版存档跟随浏览器和网址。使用其他浏览器、隐私窗口或清除网站数据都可能找不到之前的进度。客户端与网页版之间不自动同步。

## 第一单

| 要做的事 | 键盘 | 触屏 |
| --- | --- | --- |
| 走到土豆箱、切板、炸锅和取餐口 | WASD | 推动摇杆 |
| 取料、加工、出锅、交单 | E | 点当前操作按钮 |
| 查单 | Q | 点顾客头顶的小票 |
| 投掷 | 按住 F 蓄力，松手投出 | 拖动轮盘瞄准，松手投出 |
| 搬动工位 | G | 点「搬起」或「放下」 |

顾客头顶的小票用来查单。点顾客本人会让价，换来额外的等待时间。更多操作见[玩家指南](玩法_街坊与分店.md)。

## 从源码运行

使用 Godot 4.7.2 标准版打开根目录的 `project.godot`。等待首次资源导入完成后按 F5，主场景为 `scenes/main_menu.tscn`。如果首次打开时提示中文字体缓存不存在，等资源导入完成后重新打开项目。

仓库的 `source` 分支包含游戏源码、运行素材和验收脚本。`main` 分支托管网页版，版本标签指向源码。导出客户端需要与 Godot 版本匹配的导出模板。Android 正式构建需自行配置 Android SDK、JDK 和签名凭据。

```powershell
New-Item -ItemType Directory -Force -Path .cache,build/street-visual/web,build/street-visual/windows
godot --headless --single-threaded-scene --path . --log-file .cache/import.log --import
godot --headless --path . --log-file .cache/web.log --export-release "Web" build/street-visual/web/index.html
godot --headless --path . --log-file .cache/windows.log --export-release "Windows Desktop" build/street-visual/windows/Meishijie.exe
```

Windows 上可以用 `.\tools\check_street.ps1 -Godot godot -Cases layout` 检查操作界面。用 `-Network -FreshRoom` 验证联机和重连。网页验收脚本 `node tools/check_web.cjs` 和 `node tools/check_web.cjs --touch` 需要 Playwright 和 Edge。

[第三方组件说明](THIRD_PARTY_NOTICES.txt)列出了 Godot、引擎依赖项和 Noto Sans SC 字体的许可与署名。
