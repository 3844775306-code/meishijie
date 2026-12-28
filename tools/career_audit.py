"""核对指定的无头试玩目录，在 build/rebalance 下生成逐日账单、操作表和原始资料。"""
from __future__ import annotations

import csv
import json
import re
import sys
from collections import defaultdict
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache" / "rebalance"
OUTPUT = ROOT / "build" / "rebalance"
NAMES = {
    "solo": "基础单人", "mixed": "综合套餐", "fried": "炸物专营", "burger": "汉堡快餐",
    "wok": "中式小炒", "cold": "饮品甜点", "premium": "小炒加投资", "crew": "雇员单店",
    "expand": "因地选菜", "copy": "全街同菜", "idle": "员工代做",
}
OPS = {"E": "交互", "buy": "加购原料", "change": "改点", "decline": "婉拒", "blocked": "重新寻路"}


def read(path):
    return path.read_text(encoding="utf-8")


def load(path):
    return json.loads(read(path))


def labels():
    catalog = read(ROOT / "core" / "shop_catalog.gd").split("const STATION_NAME := {")[1].split("}")[0]
    stations = dict(re.findall(r'&"(\w+)": "([^"]+)"', catalog))
    stations.update(DeliveryZone3="1 号口", DeliveryZone="2 号口", DeliveryZone2="3 号口")
    plans = read(ROOT / "core" / "kitchen_plan.gd")
    layouts = dict(re.findall(r'"id": &"(\w+)",\s*"name": "([^"]+)"', plans))
    items = {"": "空手"}
    for p in (ROOT / "data" / "items").glob("*.tres"):
        fields = dict(re.findall(r'^(id|display_name) = &?"([^"]+)"', read(p), re.M))
        if "id" in fields:
            items[fields["id"]] = fields["display_name"]
    return stations, layouts, items


def check(ok, folder, day, message):
    if not ok:
        raise ValueError(f"{folder.name} 第 {day} 天 {message}")


def audit(folder, station_names, plans, items):
    meta = load(folder / "run.json")
    days = load(folder / "days.json")
    first, cash, done_total, sales_total = 1, 40, 0, 0
    if meta["resume"] != "new":
        source = (ROOT / meta["resume"].removeprefix("res://")).resolve()
        check((ROOT / ".cache").resolve() in source.parents, folder, 0, "断点应在 .cache 内")
        state = load(source)
        first, cash = state["day"], state["money"]
        done_total, sales_total = state["orders_total"], state["total_revenue"]
    title = NAMES[meta["policy"]]
    if first != 1:
        title = f"第{first}天起 · {title}"
    check([r["day"] for r in days] == list(range(first, meta["last"] + 1)), folder, first, "日期不连续或未到目标日")
    actions = defaultdict(list)
    with (folder / "actions.csv").open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            day, op = int(row["day"]), row["action"]
            check(first <= day <= meta["last"], folder, day, "操作不在营业日期内")
            key = row["station"]
            label = station_names.get(key, items.get(key, key))
            before = row["hand_from"] if op == "E" else row["hand_to"]
            actions[day].append([float(row["second"]), OPS[op], label, items.get(before, before),
                                 items.get(row["hand_to"], row["hand_to"]), int(row["x"]), int(row["y"])])
    rows = []
    for r in days:
        n = r["day"]
        check(not r["failed"], folder, n, r["reason"])
        state = load(folder / f"day{n:02}.json")
        s, trace = r["stats"], actions[n]
        a, v, branches = s["accounts"], s["service"], s["branches"]
        done_total += r["done"]
        sales_total += r["revenue"]
        check(state["stage"] == "result" and state["day"] == n + 1 and state["day_stats"] == s, folder, n, "存档结算不符")
        check(done_total == state["orders_total"] and sales_total == state["total_revenue"], folder, n, "跨日累计不符")
        check(cash + a["cash"] == state["money"] == r["wallet"], folder, n, "钱包不平")
        cash = r["wallet"]
        check(r["done"] >= v["personal"] >= 0 and r["lost"] >= v["unfinished"] + v["declined"], folder, n, "订单分类不符")
        check(r["revenue"] == sum(x["price"] for x in a["sold"].values()) + s["tips"], folder, n, "菜价与小费不平")
        check(all(b["net"] == b["gross"] - b["food"] - b["wage"] - b["rent"] - b["utilities"] for b in branches)
              and sum(b["net"] for b in branches) == a["branches"], folder, n, "分店净收益不符")
        profit = r["revenue"] + a["bonus"] + a["branches"] - s["rent"] - s["tax"]
        check(profit - a["food"] - a["wages"] - a["repair"] - a["promotion"] == a["profit"], folder, n, "经营利润不平")
        check(sum(x[1] == "交互" for x in trace) == r["actions"] and sum(x[1] == "重新寻路" for x in trace) == r["stuck"],
              folder, n, "交互次数不符")
        check(119.9 <= r["duration"] <= 140.1, folder, n, "营业时间超出正常营业与最后出餐范围")
        if meta["policy"] == "idle" and n >= 31:
            check(not trace and v["personal"] == 0, folder, n, "员工代做时有玩家干预")
        times = [x[0] for x in trace]
        check(times == sorted(times) and all(0 <= x <= r["duration"] + .01 for x in times), folder, n, "操作时间不符")
        if s.get("feast", {}).get("name") == "全街金匾":
            check(r["medals"] == 8 and v["personal"] >= 4 and v["quality"] >= 90 and r["wrong"] == 0, folder, n, "金匾条件未满足")
        rows.append({
            "天": n, "格局": plans[r["layout"]], "分区": "是" if r["split"] else "否", "营业秒数": round(r["duration"], 2),
            "店数": r["shops"], "成交": r["done"], "亲送": v["personal"], "流失": r["lost"],
            "其中未交": v["unfinished"], "其中婉拒": v["declined"], "候位离开": v["passed"], "送错": r["wrong"],
            "服务分": v["quality"], "口碑": round(r["stars"], 2), "亲营收入": r["revenue"], "其中小费": s["tips"],
            "分店营业额": sum(b["gross"] for b in branches), "分店净收益": int(a["branches"]),
            "房租": s["rent"], "周税": s["tax"], "经营利润": a["profit"], "投资与设备": int(a["capital"]),
            "现金变化": a["cash"], "钱包": cash, "交互": r["actions"], "烧焦": r["burnt"],
            "焦锅累计秒数": round(r["clog"], 2), "行走重试": r["stuck"], "走向目标最长停滞秒数": round(r["longest"], 2),
            "纪念章": r["medals"], "宴席": s.get("feast", {}).get("name", ""),
        })
    return {"name": title, "id": folder.name, "run": meta, "days": rows, "actions": actions}


def main(names):
    if not names or len(names) != len(set(names)):
        raise SystemExit("请提供 .cache/rebalance 中互不重复的试玩目录名")
    paths = [(CACHE / n).resolve() for n in names]
    if any(p.parent != CACHE.resolve() or not re.fullmatch(r"[a-z]+_-?\d+_\d+_\d+", p.name) for p in paths):
        raise SystemExit("只能读取 .cache/rebalance 下的独立试玩目录")
    terms = labels()
    runs = [audit(p, *terms) for p in paths]
    OUTPUT.mkdir(exist_ok=True, parents=True)
    # 账单是给玩家看的。防止编辑器将每列自动导入为翻译资源。
    if not (OUTPUT / ".gdignore").exists():
        (OUTPUT / ".gdignore").touch(exist_ok=False)
    files = [OUTPUT / "逐日账单.csv", OUTPUT / "操作记录.csv"]
    with files[0].open("w", encoding="utf-8-sig", newline="") as f, files[1].open("w", encoding="utf-8-sig", newline="") as g:
        days, actions = csv.writer(f), csv.writer(g)
        keys = ["路线", "试玩目录", "种子"]
        days.writerow(keys + list(runs[0]["days"][0]))
        actions.writerow(keys + ["天", "秒", "操作", "工位或对象", "操作前", "操作后", "玩家X", "玩家Y"])
        for r in runs:
            prefix = [r["name"], r["id"], r["run"]["seed"]]
            for line in r["days"]:
                days.writerow(prefix + list(line.values()))
                actions.writerows(prefix + [line["天"]] + a for a in r["actions"][line["天"]])
            print(r["id"], r["name"], len(r["days"]), "天", sum(x["交互"] for x in r["days"]), "次交互，核对通过")
    with ZipFile(OUTPUT / "试玩原始资料.zip", "w", ZIP_DEFLATED, compresslevel=6) as z:
        for f in files:
            z.write(f, f.name)
        for p in paths:
            for name in ("run.json", "actions.csv", "days.json"):
                z.write(p / name, f"{p.name}/{name}")
            for result in sorted(p.glob("day[0-9][0-9]*.json")):
                z.write(result, f"{p.name}/{result.name}")
    data = json.dumps(runs, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c")
    template = read(ROOT / "tools" / "career_review.html")
    (OUTPUT / "试玩复盘.html").write_text(template.replace("/*RUNS*/[]", data), encoding="utf-8")


if __name__ == "__main__":
    main(sys.argv[1:])
