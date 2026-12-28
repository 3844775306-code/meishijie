extends Node
## 信号总线：跨层通信只走这里，避免 UI 直接抓玩法节点。

signal focus_changed(target)
signal toast(text: String)
signal day_started
signal day_ended(stats: Dictionary)
## 一单成了 / 一单跑了 / 一口锅糊了：只给表情和反馈用，不带玩法逻辑
signal order_served(item)
signal order_lost(item)
signal station_burnt
## 收到钱：带着顾客站的那个世界坐标，HUD 拿它当金币飞向顶栏的起点
signal coin_fly(at: Vector2, amount: int)
