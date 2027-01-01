extends RefCounted
## 关卡按稳定 id 存档。地图目录来自 map 字段，增减关卡不改变存档键。
## 地形幕次与饭点分开。orders 为客人数，seconds 仅供旧版配置兼容，span 为计划到店跨度。
const BUILTIN := {
	"yard": {"title":"四合院小馆", "cover":0, "line":"绕过荷池，端出第一份热薯条"},
	"street": {"title":"老街双档口", "cover":1, "line":"隔墙两扇窗，一对会送菜的托盘"},
	"river": {"title":"水巷浮厨", "cover":2, "line":"乘潮离岸，沿升起的回廊送上晚餐"},
	"lotus": {"title":"荷塘小筑", "cover":3, "line":"荷叶浮沉，走近桥还是绕木廊？"},
	"market": {"title":"水上集市", "cover":4, "line":"看准两艘货船的泊位，在两岸提前备料"},
	"train": {"title":"美食列车", "cover":5, "line":"穿过三节车厢，跟着站台换边出餐"},
	"carousel": {"title":"回转料理店", "cover":6, "line":"内圈抄近路，外圈把菜送到下一站"},
	"clockwork": {"title":"齿轮厨房", "cover":7, "line":"两座转台带锅转，留意转过来的菜"},
	"factory": {"title":"自动化工厂", "cover":8, "line":"踩下铜踏板，两条线一起换向"},
	"snow": {"title":"雪山小屋", "cover":9, "line":"踩上冰道，赶在落雪封桥前穿过两座木屋"},
	"bamboo": {"title":"竹林山庄", "cover":10, "line":"沿山阶备餐，让山泉带着竹筒送出三拼"},
	"sky": {"title":"云端茶楼", "cover":11, "line":"云桥起落，凌空折起最后一席"},
}
const PHASES := {
	"yard":"小院", "lane":"双窗", "street":"双档", "dock":"晨市合灶", "split":"午潮分船", "loft":"灯市登楼",
	"petals":"双桥初晴", "lily_w":"西桥通行", "lily_e":"东桥通行",
	"harbor":"早市靠岸", "ferry":"货船换岸",
	"coach":"始发车厢", "aisle":"过隧道", "stop":"站台开门",
	"orbit":"顺时针", "reverse":"逆时针",
	"brass":"横台", "quarter":"竖台", "half":"对调",
	"lines":"双线", "sort":"分拣",
	"frost":"冰河近道", "thaw":"索桥通行", "snowfall":"夜雪封桥",
	"spring":"上筒西送", "cascade":"双筒东送", "rapids":"下筒西送",
	"cloud":"下层开席", "rise":"云梯抬升", "fold":"折岛晚宴",
}
const ORIGINAL := [
	{"id":"basket", "map":"yard", "title":"第一篮", "goal":"golden", "task":"全程不烧焦",
	"learn":"土豆先切再炸。一锅两份，取走一份，另一份自动保温。空手点订单就能送出。",
	"phases":["yard"], "orders":20, "batch":2, "seconds":134, "span":120, "patience":17,
	"menu":["fries"],
	"gear":["board","fryer","","tray","","","",""]},
	{"id":"heat", "map":"yard", "title":"两种火候", "goal":"fast", "task":"完成 2 次快单",
	"learn":"鸡块可以直接炸。交齐时至少剩一半耐心，算快单。",
	"phases":["yard"], "orders":20, "batch":2, "seconds":139, "span":122, "patience":21,
	"menu":["nuggets","fries"],
	"gear":["board","fryer","","tray","","fryer","",""]},
	{"id":"corner", "map":"yard", "title":"转角开窗", "goal":"right", "task":"全程不送错窗口",
	"learn":"第 3 单起东窗接客。双拼可分两次送，看清窗口和剩余菜品。",
	"phases":["lane"], "orders":21, "batch":2, "seconds":157, "span":123, "patience":33, "second_at":3,
	"menu":["fries","cola","nuggets"],
	"gear":["board","fryer","","tray","","fryer","drink",""]},
	{"id":"wall", "map":"street", "title":"一墙之隔", "goal":"both", "task":"左右窗各完成 1 次快单",
	"learn":"沿两端过道穿行。看到耐心条上的白线了吗？过线前交齐。",
	"phases":["street"], "orders":22, "batch":2, "seconds":170, "span":126, "patience":42,
	"menu":["fries","cola"],
	"gear":["board","fryer","drink","tray","","","","",""]},
	{"id":"relay", "map":"street", "title":"传菜小道", "goal":"relay", "task":"交付 2 道经传菜盘转送的菜",
	"learn":"成品放上金色传菜盘，去墙另一侧取回并交给顾客。两边都能发。",
	"phases":["street"], "orders":23, "batch":2, "seconds":158, "span":130, "patience":32,
	"menu":["nuggets","onion_ring","cola"],
	"gear":["fryer","fryer","drink","tray","","","","",""]},
	{"id":"sunrise", "map":"river", "title":"冷热齐上", "goal":"pair", "task":"每张双拼两道菜在 8 秒内送齐",
	"learn":"把两道成品依次放上托盘，空手端走，一次送齐同一桌。",
	"phases":["dock"], "orders":24, "batch":2, "seconds":171, "span":132, "patience":34,
	"menu":["fries","ice_cream","onion_ring","cola"],
	"gear":["board","fryer","drink","ice","tray","","","","tray","","","","","","",""]},
	{"id":"tide", "map":"river", "title":"潮水分船", "goal":"tidy", "task":"全程不丢弃食物",
	"learn":"清完第一幕，主岛转向。外船无法步行到达，去主船两侧的吊篮取料。",
	"phases":["dock","split"], "orders":24, "batch":2, "seconds":162, "span":135, "patience":24,
	"menu":["nuggets","ice_cream"],
	"gear":["fryer","","ice","","tray","","","","tray","","","","","","",""]},
	{"id":"tomato", "map":"river", "title":"西楼的番茄", "goal":"wash", "task":"至少洗回 1 个脏盘",
	"learn":"番茄和蛋一起炒，盘架装盘。窗口空手拿脏盘，送水槽洗，自动归架。",
	"phases":["loft"], "orders":25, "batch":4, "seconds":239, "span":155, "patience":81, "plates":4,
	"menu":["tomato_egg_plated","cola"],
	"gear":["tray","","tray","","wok","rack","sink","","","","","","","","drink",""]},
	{"id":"lantern", "map":"river", "title":"华灯初上", "goal":"both", "task":"灯市两楼各完成 1 次快单",
	"learn":"晨市靠岸，午潮靠吊篮，灯市走回廊。开灶后可搬动空锅，记得洗盘。",
	"phases":["dock","split","loft"], "orders":26, "batch":3, "seconds":246, "span":158, "patience":85, "plates":3,
	"menu":["cola","tomato_egg_plated","onion_ring"],
	"gear":["wok","rack","wok","","tray","sink","","fryer","drink","tray","","","","","",""],
	"alternate":["wok","rack","","","tray","sink","","fryer","","drink","wok","","","tray","",""]},
	{"id":"petal_path", "map":"lotus", "title":"过荷塘", "goal":"streak", "task":"连续完成 2 次快单",
	"learn":"荷叶是近路。换幕时东桥下沉，去东亭可以绕下方木廊。",
	"phases":["petals","lily_w"], "orders":27, "batch":4, "seconds":243, "span":160, "patience":67, "plates":3,
	"menu":["nuggets","tomato_egg_plated"],
	"gear":["wok","rack","fryer","sink","tray","","","","tray","","","","",""]},
	{"id":"two_tastes", "map":"lotus", "title":"一锅两味", "goal":"golden", "task":"全程不烧焦",
	"learn":"番茄配鸡蛋或鸡块都能炒。鸡丁熟后取走，再去洗盘，别让锅烧焦。",
	"phases":["lily_w","lily_e"], "orders":28, "batch":4, "seconds":302, "span":165, "patience":85, "plates":3,
	"menu":["tomato_chicken_plated","cola","tomato_egg_plated"],
	"gear":["wok","rack","wok","sink","tray","drink","","","tray","","","","",""]},
	{"id":"lotus_heart", "map":"lotus", "title":"池心小路", "goal":"variety", "task":"土豆丝、薯条各有 1 次快单",
	"learn":"土豆切好后有两条路。配洋葱炒成土豆丝，或送进炸锅做薯条。",
	"phases":["lily_e","lily_w"], "orders":29, "batch":5, "seconds":299, "span":172, "patience":81, "plates":3,
	"menu":["fries","potato_shred_plated","tomato_chicken_plated"],
	"gear":["wok","rack","fryer","sink","board","tray","","","wok","","","tray","",""],
	"alternate":["board","fryer","rack","sink","","wok","tray","","wok","","","tray","",""]},
	{"id":"early_market", "map":"market", "title":"码头早集", "goal":"right", "task":"全程不送错窗口",
	"learn":"沿弧形码头取料。内港、外港各有一扇窗，顾客头顶会标明送餐处。",
	"phases":["harbor"], "orders":30, "batch":3, "seconds":245, "span":180, "patience":66, "plates":2,
	"menu":["onion_ring","ice_cream","potato_shred_plated"],
	"gear":["board","wok","rack","sink","fryer","tray","","ice","tray","","","","",""]},
	{"id":"barter", "map":"market", "title":"追着船取料", "goal":"fresh", "task":"换岸后前 3 单至少 2 次快单",
	"learn":"换岸前可以在空台存料。认准帆色和箱上图案，换岸后先抢两次快单。",
	"phases":["harbor","ferry"], "orders":31, "batch":3, "seconds":282, "span":185, "patience":67, "plates":3,
	"menu":["onion_egg_plated","nuggets","tomato_chicken_plated"],
	"gear":["wok","rack","wok","sink","tray","fryer","","","tray","","","","",""],
	"alternate":["rack","wok","sink","tray","tray","","","","wok","","","","fryer",""]},
	{"id":"depart", "map":"train", "title":"开往午市", "goal":"both", "task":"车头、车尾各完成 1 次快单",
	"learn":"车头在左、车尾在右。中间两扇门通往餐车，常用设备可移到窗边。",
	"phases":["coach"], "orders":31, "batch":3, "seconds":277, "span":193, "patience":79, "plates":2,
	"menu":["fries","cola","onion_egg_plated"],
	"gear":["board","fryer","wok","rack","tray","sink","","drink","tray","","","","",""]},
	{"id":"dining_car", "map":"train", "title":"穿过隧道", "goal":"combo", "task":"不烧焦，至少 2 份双拼为快单",
	"learn":"鸡块和洋葱同炒做宫保鸡丁。过隧道时车门错开，中岛带着锅一起移动。",
	"phases":["coach","aisle"], "orders":32, "batch":4, "seconds":302, "span":204, "patience":75, "plates":4,
	"menu":["kungpao_plated","onion_egg_plated","cola","tomato_egg_plated"],
	"gear":["wok","rack","sink","wok","tray","drink","","tray","","","","","",""]},
	{"id":"steamed_rice", "map":"train", "title":"第一锅饭", "goal":"wash", "count":2, "task":"至少洗回 2 个脏盘",
	"learn":"大米先在电饭煲煮熟，再和蛋同炒。米饭可以保温，趁这时去洗盘。",
	"phases":["coach","stop"], "orders":33, "batch":4, "seconds":300, "span":210, "patience":74, "plates":3,
	"menu":["fried_rice_plated","cola","tomato_egg_plated"],
	"gear":["cooker","wok","rack","sink","tray","","","","drink","tray","","","",""]},
	{"id":"last_stop", "map":"train", "title":"到站换边", "goal":"station", "task":"全程零错口，到站后连续 2 次快单",
	"learn":"炒饭配鸡蛋或鸡块。最后一站南侧两窗开放，沿车外站台抄近路。",
	"phases":["coach","aisle","stop"], "orders":34, "batch":4, "seconds":310, "span":215, "patience":70, "plates":3,
	"menu":["chicken_fried_rice_plated","cola","fries","fried_rice_plated"],
	"gear":["cooker","wok","rack","sink","fryer","board","","drink","wok","tray","","","",""],
	"alternate":["wok","sink","rack","drink","","cooker","board","","wok","tray","fryer","","",""]},
	{"id":"round_trip", "map":"carousel", "title":"内外两圈", "goal":"circuit", "task":"3 次快单，传送后交付 1 件",
	"learn":"成品放上外环，沿箭头走一站。到亮灯处取走，再送给顾客。",
	"phases":["orbit"], "orders":35, "batch":4, "seconds":289, "span":218, "patience":67, "plates":3,
	"menu":["ice_cream","fried_rice_plated","onion_egg_plated"],
	"gear":["cooker","wok","rack","sink","tray","ice","","wok","tray","","","","","","",""]},
	{"id":"bowl_turn", "map":"carousel", "title":"转一圈盖饭", "goal":"signature", "dish":"nugget_rice_plated", "task":"鸡块盖饭至少 2 次快单",
	"learn":"米饭和炸鸡块分开放到同一张组装台。拼好取走，再去盘架装盘。",
	"phases":["orbit","reverse"], "orders":36, "batch":5, "seconds":328, "span":223, "patience":86, "plates":3,
	"menu":["nugget_rice_plated","nuggets","chicken_fried_rice_plated"],
	"gear":["cooker","assembly","rack","fryer","sink","wok","","tray","fryer","","","","","tray","",""]},
	{"id":"full_circle", "map":"carousel", "title":"回转满席", "goal":"turn", "task":"改向后不烧焦，至少 2 次快单",
	"learn":"第二轮外环逆转，两阁移到下方。在途的菜照原方向送到下一站。",
	"phases":["orbit","reverse"], "orders":37, "batch":5, "seconds":321, "span":228, "patience":77, "plates":4,
	"menu":["cola","kungpao_plated","fried_rice_plated","nugget_rice_plated"],
	"gear":["wok","assembly","rack","cooker","wok","sink","tray","fryer","drink","tray","","","","","",""],
	"alternate":["sink","","","","fryer","","tray","","","drink","cooker","assembly","tray","wok","rack","wok"]},
	{"id":"escapement", "map":"clockwork", "title":"齿轮咬合", "goal":"tidy", "task":"全程不丢弃",
	"learn":"左右转台反向转过一格。锅和备料跟着转，先看好转位后的空台。",
	"phases":["brass","quarter"], "orders":38, "batch":5, "seconds":359, "span":230, "patience":88, "plates":3,
	"menu":["chicken_fried_rice_plated","ice_cream","nugget_rice_plated"],
	"gear":["cooker","assembly","rack","fryer","wok","sink","tray","ice","","tray","","","","","",""]},
	{"id":"corner_cutlet", "map":"clockwork", "title":"转角鸡排", "goal":"cutlet", "task":"转位前后，炸鸡排各 1 次快单",
	"learn":"生鸡排先裹粉再下炸锅，生鸡块直接炸。转位前后都要趁热送鸡排。",
	"phases":["brass","quarter"], "orders":39, "batch":3, "seconds":291, "span":233, "patience":41,
	"menu":["chicken_steak","nuggets","fries","cola"],
	"gear":["flour","fryer","board","fryer","drink","tray","tray","","","","","","","","",""]},
	{"id":"four_corners", "map":"clockwork", "title":"四角开席", "goal":"banquet", "task":"双拼均在 10 秒内送齐，全程不烧焦",
	"learn":"交第一件就开始计时。先在托盘上拼齐两份，再整盘送出。留意第二次转位。",
	"phases":["brass","quarter","half"], "orders":40, "batch":5, "seconds":361, "span":241, "patience":98, "plates":3,
	"menu":["chicken_rice_plated","cola","chicken_steak","fried_rice_plated"],
	"gear":["flour","fryer","assembly","rack","cooker","wok","sink","tray","fryer","drink","tray","","","","",""],
	"alternate":["cooker","sink","assembly","rack","wok","tray","","","","","drink","tray","fryer","flour","fryer",""]},
	{"id":"twin_lines", "map":"factory", "title":"两条生产线", "goal":"lines", "task":"红蓝两窗各 2 次快单，转送 1 件",
	"learn":"点铜踏板改变两条线的方向。把食物放入箭头起点，去另一端取走。",
	"phases":["lines","sort"], "orders":41, "batch":5, "seconds":351, "span":247, "patience":85, "plates":3,
	"menu":["onion_ring","cola","chicken_rice_plated"],
	"gear":["flour","fryer","rack","assembly","tray","cooker","","fryer","drink","tray","sink","","","","",""]},
	{"id":"close_bun", "map":"factory", "title":"合上面包", "goal":"signature", "dish":"burger", "task":"汉堡至少 2 次快单",
	"learn":"烤面包、煎肉饼，和生菜一起放在组装台。三样到齐才合上，直接送餐。",
	"phases":["lines","sort"], "orders":42, "batch":4, "seconds":337, "span":252, "patience":68,
	"menu":["burger","fries","cola"],
	"gear":["toaster","assembly","grill","drink","tray","board","fryer","tray","","","","","","","",""]},
	{"id":"sorting_rush", "map":"factory", "title":"分拣高峰", "goal":"sorting", "count":3, "task":"分拣台移动后零错口，至少 3 次快单",
	"learn":"分拣台右移，出餐窗换到下方。上线路线和下线相反，先看箭头再发货。",
	"phases":["lines","sort"], "orders":43, "batch":5, "seconds":394, "span":261, "patience":100, "plates":3,
	"menu":["burger","nuggets","ice_cream","chicken_rice_plated"],
	"gear":["assembly","fryer","rack","grill","flour","cooker","tray","toaster","ice","fryer","sink","tray","","","",""],
	"alternate":["rack","assembly","","tray","flour","","","sink","","tray","fryer","cooker","toaster","ice","fryer","grill"]},
	{"id":"pine_delivery", "map":"snow", "title":"雪地外送", "goal":"snow_fast", "count":3, "task":"全程不丢弃，完成 3 次快单",
	"learn":"中间冰道能加速，推摇杆松手会滑一小段。想走稳就沿木廊绕行。",
	"phases":["frost","thaw"], "orders":44, "batch":4, "seconds":337, "span":267, "patience":65,
	"menu":["burger","chicken_steak","cola"],
	"gear":["assembly","toaster","grill","drink","flour","fryer","grill","tray","tray","tray","","","","","",""],
	"alternate":["drink","flour","grill","assembly","toaster","fryer","","","","","","","grill","tray","tray","tray"]},
	{"id":"twin_skills", "map":"snow", "title":"双煎台", "goal":"golden", "task":"全程不烧焦",
	"learn":"烤面包、煎肉饼，再煎一个蛋。生菜和煎蛋二选一，决定成品是哪款汉堡。",
	"phases":["frost","snowfall"], "orders":45, "batch":5, "seconds":395, "span":280, "patience":93,
	"menu":["egg_burger","burger","ice_cream"],
	"gear":["assembly","toaster","grill","grill","ice","assembly","tray","tray","tray","","","","","","",""],
	"alternate":["grill","ice","grill","assembly","toaster","assembly","","","","","","","tray","tray","tray",""]},
	{"id":"rope_supper", "map":"snow", "title":"索桥晚餐", "goal":"cabins", "task":"两座木屋各交付 1 张双拼快单",
	"learn":"第二幕索桥换边，最后只留一条冰道。提前备好主食，留一只手送保温餐。",
	"phases":["frost","thaw","snowfall"], "orders":46, "batch":5, "seconds":401, "span":290, "patience":99, "plates":4,
	"menu":["egg_burger","chicken_rice_plated","fries","cola"],
	"gear":["assembly","grill","toaster","fryer","flour","cooker","board","drink","sink","rack","grill","fryer","tray","tray","",""],
	"alternate":["fryer","flour","toaster","assembly","grill","cooker","grill","fryer","tray","tray","","","board","drink","sink","rack"]},
	{"id":"jade_stairs", "map":"bamboo", "title":"竹间小院", "goal":"streak", "count":3, "task":"连续完成 3 次快单",
	"learn":"沿石阶往返三层平台。两条竹筒的水流方向不同，先确认箭头指向。",
	"phases":["spring","cascade"], "orders":46, "batch":6, "seconds":458, "span":298, "patience":116, "plates":4,
	"menu":["nugget_rice_plated","egg_burger","onion_ring"],
	"gear":["assembly","grill","toaster","fryer","cooker","rack","sink","grill","fryer","tray","tray","","","","",""],
	"alternate":["fryer","cooker","toaster","assembly","grill","rack","tray","","","","","","sink","grill","fryer","tray"]},
	{"id":"second_patty", "map":"bamboo", "title":"双层加码", "goal":"double", "count":1, "task":"全程不烧焦，双层堡快单至少 1 张",
	"learn":"烤面包配两块煎肉饼。第二块肉饼要单独煎，备好再上组装台。",
	"phases":["cascade","rapids"], "orders":47, "batch":5, "seconds":469, "span":315, "patience":108,
	"menu":["double_burger","burger","cola"],
	"gear":["assembly","grill","toaster","grill","drink","assembly","tray","tray","","","","","","","",""],
	"alternate":["grill","drink","toaster","assembly","grill","assembly","","","","","","","tray","tray","",""]},
	{"id":"bamboo_relay", "map":"bamboo", "title":"竹筒接力", "goal":"tubes", "count":3, "task":"竹筒转送 3 件，三拼均在 12 秒内送齐",
	"learn":"上、下竹筒先后转向。三拼可先把一件留在窗边空台，再带两件一起送。",
	"phases":["spring","cascade","rapids"], "orders":48, "batch":5, "seconds":488, "span":328, "patience":104,
	"menu":["double_burger","egg_burger","fries","cola"],
	"gear":["assembly","grill","toaster","grill","board","fryer","drink","assembly","tray","tray","","","","","",""],
	"alternate":["grill","board","toaster","assembly","grill","fryer","","","","","","","drink","assembly","tray","tray"]},
	{"id":"upper_room", "map":"sky", "title":"云上第一桌", "goal":"floors", "count":4, "task":"换层前后各完成 2 次快单",
	"learn":"浮台升起，出餐窗跟着换边。人站在浮台上也能一起升降。",
	"phases":["cloud","rise"], "orders":48, "batch":5, "seconds":450, "span":338, "patience":81, "plates":5,
	"menu":["tomato_egg_plated","kungpao_plated","chicken_rice_plated","cola"],
	"gear":["wok","assembly","flour","fryer","cooker","drink","rack","sink","wok","tray","tray","tray","","","",""],
	"alternate":["fryer","cooker","flour","wok","assembly","drink","tray","tray","","","","","rack","sink","wok","tray"]},
	{"id":"mist_bridge", "map":"sky", "title":"桥隐之时", "goal":"mist", "task":"双拼快单至少 2 张，全程零错口",
	"learn":"上桥隐去后走下桥。岛台折向中央，提前把主菜备进保温格。",
	"phases":["rise","fold"], "orders":49, "batch":6, "seconds":508, "span":343, "patience":116, "plates":5,
	"menu":["chicken_fried_rice_plated","egg_burger","double_burger","ice_cream"],
	"gear":["assembly","grill","toaster","cooker","wok","grill","rack","sink","ice","tray","tray","tray","","","",""],
	"alternate":["cooker","wok","toaster","assembly","grill","grill","tray","tray","","","","","rack","sink","ice","tray"]},
	{"id":"sky_feast", "map":"sky", "title":"今晚全城开席", "goal":"feast", "count":3, "task":"每幕至少 1 次快单，末幕三拼 12 秒内送齐",
	"learn":"先认清出餐窗。趁午后低谷备好双层堡与鸡排饭，预留净盘迎接压轴三拼。",
	"phases":["cloud","rise","fold"], "orders":50, "batch":6, "seconds":493, "span":355, "patience":112, "plates":5,
	"menu":["double_burger","chicken_rice_plated","fries","cola","tomato_egg_plated"],
	"gear":["assembly","grill","toaster","fryer","flour","cooker","board","drink","sink","rack","wok","grill","fryer","tray","tray",""],
	"alternate":["fryer","flour","toaster","assembly","grill","cooker","wok","grill","fryer","tray","tray","","board","drink","sink","rack"]},
]


static var MAPS := BUILTIN.duplicate(true)
static var STAGES := ORIGINAL.duplicate(true)


# 按本局实际菜单标价折算，拼单多的地图有独立的容错空间。
const GOAL_PERCENT := [
	76,86,82,84,75,88,97,95,102,
	104,100,100,96,102,99,106,105,104,
	92,107,104,103,109,107,106,104,107,
	109,108,108,110,107,108,104,110,113]


static func percent(index: int) -> int:
	return GOAL_PERCENT[mini(index,GOAL_PERCENT.size()-1)]


static func maps() -> Array:
	var ids := []
	for row in STAGES:
		var key = row.get("chapter",row.map)
		if not ids.has(key):
			ids.append(key)
	return ids


static func on_map(key: String) -> Array:
	var ids := []
	for index in STAGES.size():
		if STAGES[index].get("chapter",STAGES[index].map) == key:
			ids.append(index)
	return ids


static func progression(index: int) -> String:
	var names := PackedStringArray()
	for kind in STAGES[index].phases:
		names.append(PHASES[kind])
	return " → ".join(names)


static func menu(index: int) -> Array:
	return STAGES[index].menu.duplicate()


static func first_seen(index: int, dish: String) -> bool:
	for old in index:
		if menu(old).has(dish):
			return false
	return true


static func count_orders(index: int) -> int:
	return STAGES[index].orders


static func batch_size(index: int) -> int:
	return STAGES[index].batch


static func ingredients(index: int) -> Array:
	var ids := []
	for dish in STAGES[index].get("stock",menu(index)):
		for raw in StationLibrary.inputs_of(StationLibrary.find_item(dish)):
			if raw != &"plate" and not ids.has(String(raw)):
				ids.append(String(raw))
	return ids


static func equipment(index: int) -> Array:
	var list := []
	for dish in menu(index):
		var item := StationLibrary.find_item(dish)
		for action in StationLibrary.operations(item):
			var key: String = GEAR.get(action.machine, "")
			if not list.has(key):
				list.append(key)
		if item.on_plate and not list.has("rack"):
			list.append_array(["rack","sink"])
	return list


const GEAR := {
	"CuttingBoard":"board", "Fryer":"fryer", "Wok":"wok", "DrinkMachine":"drink", "IceCreamMachine":"ice",
	"RiceCooker":"cooker", "Assemble":"assembly", "Grill":"grill", "Toaster":"toaster", "FlourStation":"flour"
}
const NAMES := {
	"board":"切板", "fryer":"炸锅", "tray":"托盘", "ice":"甜筒机", "drink":"饮料机",
	"wok":"炒锅", "sink":"水槽", "rack":"盘架", "bin":"垃圾桶", "send":"传菜盘",
	"north":"北窗", "east":"东窗", "west":"西窗", "left":"西楼", "right":"东楼",
	"cooker":"电饭煲", "pond_w":"西亭", "pond_e":"东亭", "inner":"内港", "outer":"外港",
	"head":"车头", "tail":"车尾", "stop_w":"西站台", "stop_e":"东站台",
	"assembly":"组装台", "grill":"煎台", "toaster":"烤面包机", "flour":"裹粉台",
	"plum":"梅阁", "bamboo":"竹阁", "sun":"日轮", "moon":"月轮",
	"red":"红窗", "blue":"蓝窗", "belt":"传送台", "pedal":"换向",
	"ring_w":"西站", "ring_n":"北站", "ring_e":"东站", "ring_s":"南站",
	"upper_l":"上左", "upper_r":"上右", "lower_l":"下左", "lower_r":"下右",
	"chalet_w":"松屋", "chalet_e":"杉屋", "jade_w":"西苑", "jade_e":"东苑",
	"mist_w":"云西", "mist_e":"云东", "tea_w":"天西", "tea_e":"天东",
	"pipe_nw":"竹西", "pipe_ne":"竹东", "pipe_sw":"泉西", "pipe_se":"泉东",
	"pass_w":"备餐台", "pass_e":"备餐台", "":"空台"
}


static func name_of(key: String) -> String:
	if NAMES.has(key):
		return NAMES[key]
	var item := StationLibrary.find_item(StringName(key))
	return item.display_name if item else key


static func guide(dish: String) -> String:
	return {
		"fries":"土豆 → 切板 → 炸锅", "nuggets":"生鸡块 → 炸锅", "onion_ring":"生洋葱圈 → 炸锅",
		"cola":"空纸杯 → 饮料机", "ice_cream":"空蛋筒 → 甜筒机",
		"tomato_egg_plated":"番茄 + 鸡蛋 → 炒锅 → 盘架",
		"tomato_chicken_plated":"番茄 + 生鸡块 → 炒锅 → 盘架",
		"potato_shred_plated":"土豆 → 切板 → 加生洋葱圈 → 炒锅 → 盘架",
		"onion_egg_plated":"生洋葱圈 + 鸡蛋 → 炒锅 → 盘架",
		"kungpao_plated":"生鸡块 + 生洋葱圈 → 炒锅 → 盘架",
		"fried_rice_plated":"大米 → 电饭煲 → 加鸡蛋 → 炒锅 → 盘架",
		"chicken_fried_rice_plated":"大米 → 电饭煲 → 加生鸡块 → 炒锅 → 盘架",
		"nugget_rice_plated":"煮饭 + 炸鸡块 → 组装台 → 盘架",
		"chicken_steak":"生鸡排 → 裹粉台 → 炸锅",
		"chicken_rice_plated":"煮饭 + 裹粉炸鸡排 → 组装台 → 盘架",
		"burger":"烤面包 + 煎肉饼 + 生菜 → 组装台",
		"egg_burger":"烤面包 + 煎肉饼 + 煎蛋 → 组装台",
		"double_burger":"烤面包 + 两块煎肉饼 → 组装台"
	}.get(dish,"")
