# 锅铲奇旅

**十位客人同时催菜，手上只能拿一份。你先上哪一桌？**

[在线试玩](https://3844775306-code.github.io/meishijie/)　·　[下载 v0.16.0 测试版](https://github.com/3844775306-code/meishijie/releases/tag/v0.16.0-test)　·　[94 秒玩法预告](https://github.com/3844775306-code/meishijie/releases/download/v0.16.0-test/WokVoyage-Trailer.mp4)　·　[36 秒竖屏版](https://github.com/3844775306-code/meishijie/releases/download/v0.16.0-test/WokVoyage-Short.mp4)

[![锅铲奇旅 · 十位客人，一只手](media/cover.jpg)](https://github.com/3844775306-code/meishijie/releases/download/v0.16.0-test/WokVoyage-Trailer.mp4)

从街头一锅薯条到云端茶楼的最后一桌。列车到站会换出餐口，脚下的云桥也会收起。挑一位主厨，在 12 座立体厨房里挑战 36 关。

- **先看客人，再看锅。** 每关 20 至 50 单，按饭点分波到店。整关不限时，客人仍会等不及。跑单算已处理，最后一桌离开才看营业额。想拿高星，还要完成关卡任务和快单目标。
- **一只手也能上三道菜。** 双份薯条先拿一份，另一份进保温区。把最多三份成品放上托盘，一次送齐同一桌。开灶后空手走近厨具，按 G 或点「搬动」，走到空位再放下。
- **六位主厨，各有一招。** 喜欢切配、炒炸还是端盘？在收藏里试穿和看动作。单机闯关、营业与离线百味有专长加成，竞技使用统一数值。
- **换种节奏。** 营业时备货、雇人、开分店，按小票调奶茶。百味选天赋，每日挑战解同一道题，无尽晚高峰逐轮冲营收。双人可以合作传菜，也能分场对战。

**本次只更新客户端。** 网页版适合离线玩法。原生版新榜单尚未在服务器开放，部分新版联网玩法需等待服务端更新。旧存档请先保留，安卓玩家请直接覆盖同签名测试包。

## 怎么选版本

| 设备 | 下载文件名后缀 | 使用方式 |
|---|---|---|
| Windows | Windows-x64.zip 或 Windows-arm64.zip | 解压整个文件夹，保留同目录更新器 |
| Android | test.apk | 测试包名 `com.mtjs.street.preview`，可覆盖同签名测试版。与早期正式版包名不同，切勿先卸载旧游戏 |
| Linux | Linux-x64.zip 或 Linux-arm64.zip | 解压后运行对应架构的 WokVoyage |
| macOS | macOS.zip | Intel 与 Apple 芯片通用，仅临时签名，未做 Apple 公证 |
| 浏览器 | Web.zip | 推荐直接在线试玩。本地可解压后用 HTTP 静态服务器打开，需支持 WebGL 2 |

网页版存档保存在当前浏览器。换设备或清理站点数据前请留意存档。移动端建议横屏。没有单独的 iOS 安装包。

宣传片采用本版实机自动操作，含加速、裁切和字幕。双人段在本地测试房间编排录制，奶茶特写使用游戏内的 3D 杯体。

## 从源码运行

本仓库的 `source` 分支为 Godot 客户端，`main` 分支为 GitHub Pages 试玩文件。使用 Godot 4.7.2 打开 `project.godot`，等待首次导入结束，运行 `scenes/main_menu.tscn`。首次打开若提示字体仍在导入，导入完成后重新打开项目。

离线玩法无需自行部署服务。此分支不包含生产后台、运营凭据、发布签名材料或玩家数据。自行导出不带官方签名。Web 导出后运行 `node tools/finalize_web.cjs --dir=build/web`。第三方组件见 [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt)。
