# 锅铲奇旅

**最后一关，50 单。一个客人也不能等走。**

[浏览器直接开玩](https://3844775306-code.github.io/meishijie/)　·　[下载 v0.15.0 公开测试版](https://github.com/3844775306-code/meishijie/releases/tag/v0.15.0-test)　·　[42 秒宣传片](https://github.com/3844775306-code/meishijie/releases/download/v0.15.0-test/WokVoyage-Trailer.mp4)　·　[竖屏短片](https://github.com/3844775306-code/meishijie/releases/download/v0.15.0-test/WokVoyage-Short.mp4)

[![锅铲奇旅 · 主厨开席](media/cover.jpg)](https://github.com/3844775306-code/meishijie/releases/download/v0.15.0-test/WokVoyage-Trailer.mp4)

从第一锅薯条开始，穿过美食列车，在雪山小屋的冰面上抢时间，最后把三拼送到云端茶楼。开火之前，先把岛台和厨具摆到顺手的位置。

- **36 关，12 座厨房。** 顾客分波到店。看准饭点预警，趁低峰备料。主线要零跑单，还要完成当关目标。
- **6 位主厨。** 在收藏里试穿和转身，带上喜欢的造型进厨房。双人各自穿戴，对战结算和新战报也会保留造型。
- **一个人练手，两个人接力。** 推进主线，解锁经营、百味、每日挑战、无尽和多人模式。网页适合离线试玩，云账号和在线联机请用原生客户端。
- **账号找回。** 请用独立密码注册并验证邮箱。以后可以在登录页通过邮件验证码重置密码。

## 怎么选版本

| 设备 | 下载文件名后缀 | 使用方式 |
|---|---|---|
| Windows | Windows-x64.zip 或 Windows-arm64.zip | 解压整个文件夹，保留同目录更新器 |
| Android | test.apk | 测试包名 `com.mtjs.street.preview`，可覆盖同签名测试版。与早期正式版包名不同，切勿先卸载旧游戏 |
| Linux | Linux-x64.zip 或 Linux-arm64.zip | 解压后运行对应架构的 WokVoyage |
| macOS | macOS.zip | Intel 与 Apple 芯片通用，仅临时签名，未做 Apple 公证 |
| 浏览器 | Web.zip | 推荐直接在线试玩。本地可解压后用 HTTP 静态服务器打开，需支持 WebGL 2 |

网页版存档保存在当前浏览器。换设备或清理站点数据前请留意存档。移动端建议横屏。没有单独的 iOS 安装包。

宣传片内关卡取自本版实机自动操作，剪辑有加速和裁切。双人接盘为用游戏角色和场景单独编排的演示镜头。

## 从源码运行

本仓库的 `source` 分支为 Godot 客户端，`main` 分支为 GitHub Pages 试玩文件。使用 Godot 4.7.2 打开 `project.godot`，等待首次导入结束，运行 `scenes/main_menu.tscn`。首次打开若提示字体仍在导入，导入完成后重新打开项目。

离线玩法无需自行部署服务。此分支不包含生产后台、运营凭据、发布签名材料或玩家数据。自行导出不带官方签名。Web 导出后运行 `node tools/finalize_web.cjs --dir=build/web`。第三方组件见 [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt)。
