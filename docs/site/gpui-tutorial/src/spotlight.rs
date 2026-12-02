//! Code Hike–inspired synchronized Spotlight walkthroughs for every progressive step (all 16 chapters).
//!
//! Each step pairs with a runnable K program, a focused line range (unfocused lines dim softly),
//! optional `+` diff markers for newly added lines, and inline speech-bubble callouts anchored
//! directly underneath their target lines.

/// Inline Code Hike callout bubble rendered directly underneath a specific 1-based line.
#[derive(Clone, Copy, Debug)]
pub struct CodeCallout {
    /// 1-based line number this callout annotates.
    pub line: usize,
    /// Highlighted keyword / symbol pill shown at the start of the bubble.
    pub token: &'static str,
    /// One-sentence plain-Chinese explanation.
    pub note: &'static str,
}

/// Synchronized Spotlight state for one progressive reading step.
#[derive(Clone, Copy, Debug)]
pub struct CodeSpotlight {
    /// Short caption describing what the Spotlight is demonstrating in this step.
    pub caption: &'static str,
    /// Complete runnable K code for this step (verified by `vm::run_k` in tests).
    pub code: &'static str,
    /// 1-based inclusive line range illuminated at full contrast; other lines dim softly.
    pub focus: (usize, usize),
    /// 1-based line numbers highlighted with a subtle green `+` diff rail.
    pub added: &'static [usize],
    /// Inline callout bubbles anchored right beneath their target lines.
    pub callouts: &'static [CodeCallout],
}

const fn co(line: usize, token: &'static str, note: &'static str) -> CodeCallout {
    CodeCallout { line, token, note }
}

/// Return the Spotlight walkthrough array aligned 1:1 with `book::chapter_steps(idx)`.
pub fn chapter_spotlights(idx: usize) -> &'static [CodeSpotlight] {
    match idx {
        0 => SP_00,
        1 => SP_01,
        2 => SP_02,
        3 => SP_03,
        4 => SP_04,
        5 => SP_05,
        6 => SP_06,
        7 => SP_07,
        8 => SP_08,
        9 => SP_09,
        10 => SP_10,
        11 => SP_11,
        12 => SP_12,
        13 => SP_13,
        14 => SP_14,
        _ => SP_15,
    }
}

// ===========================================================================
// Ch 00 · 前言（4 steps）
// ===========================================================================
const SP_00: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "第 1 行 K 程序：让电脑开口打招呼",
        code: "fn main() {\n    print(\"你好，欢迎来到 K 语言\");\n    print(\"从零开始，也可以轻松看懂底层\");\n}",
        focus: (2, 2),
        added: &[2],
        callouts: &[co(
            2,
            "print(...)",
            "把双引号里的文字直接打印到下方终端，像给电脑递一张纸条。",
        )],
    },
    CodeSpotlight {
        caption: "逐行顺序执行：电脑从上往下读完每一句",
        code: "fn main() {\n    print(\"1. 先看懂生活图解\");\n    print(\"2. 遇陌生词点名词翻译器\");\n    print(\"3. 在右边亲手改代码验证\");\n}",
        focus: (2, 4),
        added: &[2, 3, 4],
        callouts: &[co(
            4,
            "分号 ;",
            "每条指令以分号结尾，代表“这一步说完了，请执行下一句”。",
        )],
    },
    CodeSpotlight {
        caption: "4 篇路线预览：程序总从 main() 入口出发",
        code: "fn main() {\n    let part = \"第一篇 · 打通计算机地基\";\n    print(\"当前出发点：\", part);\n}",
        focus: (1, 3),
        added: &[2],
        callouts: &[
            co(1, "fn main()", "每个独立 K 程序的固定起点，就像翻开书的第 1 页。"),
            co(2, "let", "给一段文字起个名字，后面直接拿名字就能用。"),
        ],
    },
    CodeSpotlight {
        caption: "动手热身：点右上「自由编辑」把文字改成你的名字",
        code: "fn main() {\n    print(\"你好，欢迎来到 K 语言\");\n    print(\"从零开始，也可以轻松看懂底层\");\n}",
        focus: (2, 3),
        added: &[],
        callouts: &[co(
            2,
            "动手试试",
            "点顶部「自由编辑」，把双引号里的问候语改成你自己的名字再按 运行！",
        )],
    },
];

// ===========================================================================
// Ch 01 · 厨房里的 CPU、内存、栈与堆（5 steps）
// ===========================================================================
const SP_01: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "在内存储物柜里放菜名与数量，让 CPU 算加法",
        code: "fn main() {\n    let dish = \"番茄炒蛋\";\n    var count = 2;\n    count = count + 1;\n    print(\"当前要做：\", dish, \" x \", count, \" 份\");\n}",
        focus: (2, 4),
        added: &[2, 3, 4],
        callouts: &[
            co(2, "let dish", "向内存申请一小格贴上标签 dish；let 表示以后不改写。"),
            co(3, "var count", "var 声明可修改的格子，大厨 CPU 随时能把里面的 2 改成 3。"),
        ],
    },
    CodeSpotlight {
        caption: "8 字节门牌小纸条（& 引用）：不用复印整份数据",
        code: "fn add_one(n: i64&) {\n    n = n + 1;\n}\n\nfn main() {\n    var dishes = 2;\n    add_one(dishes);\n    print(\"按门牌号原地加 1 后：\", dishes);\n}",
        focus: (1, 2),
        added: &[1, 2, 7],
        callouts: &[
            co(1, "i64&", "带 & 的参数只传 8 字节门牌纸条，不整份复印！"),
            co(7, "add_one(dishes)", "直接按门牌找到外面的 dishes 格子，把 2 原地改成 3。"),
        ],
    },
    CodeSpotlight {
        caption: "栈（Stack）：离开大括号 } 时临时变量一步清空",
        code: "fn main() {\n    let base = 10;\n    {\n        let temp = base + 5;\n        print(\"栈顶临时格 temp = \", temp);\n    }\n    print(\"离开 } 后 temp 已收回，base 仍在：\", base);\n}",
        focus: (3, 6),
        added: &[3, 4, 5, 6],
        callouts: &[
            co(4, "let temp", "进括号时在盘子堆最顶上划一格，极快且不用找管理员。"),
            co(6, "}", "走出大括号的瞬间，栈顶这格自动抹掉收回，绝不漏还！"),
        ],
    },
    CodeSpotlight {
        caption: "配合左侧互动实验，实时观察变量值变化",
        code: "fn main() {\n    let dish = \"番茄炒蛋\";\n    var count = 2;\n    count = count + 1;\n    print(\"当前要做：\", dish, \" x \", count, \" 份\");\n}",
        focus: (4, 5),
        added: &[],
        callouts: &[co(
            5,
            "内存变量",
            "点下方终端的「内存变量」标签，亲眼看看 dish 和 count 的实时值！",
        )],
    },
    CodeSpotlight {
        caption: "缓存局部性：把数字紧紧挨着排在一排，CPU 一次抓满",
        code: "fn main() {\n    let prices = [12, 18, 25, 30];\n    var total = 0;\n    for p in prices {\n        total = total + p;\n    }\n    print(\"连续排列一次扫完，合计：\", total);\n}",
        focus: (2, 5),
        added: &[2, 4],
        callouts: &[co(
            2,
            "[12, 18, 25, 30]",
            "4 个数字紧挨着存放在相邻内存格里，CPU 一次抓进缓存全命中！",
        )],
    },
];

// ===========================================================================
// Ch 02 · 内存安全与“保洁阿姨（GC）”的代价（4 steps）
// ===========================================================================
const SP_02: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "编译期铁闸：只读标签 let 绝不允许被误改",
        code: "fn main() {\n    let account_id = 1004;\n    var balance = 100;\n    balance = balance + 50;\n    print(\"账户 #\", account_id, \" 余额：\", balance);\n}",
        focus: (2, 4),
        added: &[2, 4],
        callouts: &[
            co(2, "let", "铁板钉钉的只读门牌，想改它会在编译期直接报错拦下。"),
            co(4, "var balance", "只有明确写 var 的变量才允许改写，意图一目了然。"),
        ],
    },
    CodeSpotlight {
        caption: "零 GC 停顿：按作用域自然回收，不请保洁阿姨喊暂停",
        code: "fn main() {\n    var orders: i64[>..] = [101, 102, 103];\n    orders.push(104);\n    print(\"零 GC 扫描，当前订单数：\", orders.len);\n}",
        focus: (2, 3),
        added: &[2, 3],
        callouts: &[co(
            2,
            "i64[>..]",
            "不用堆分配器也不靠 GC 扫地，走出作用域瞬间零停顿归还。",
        )],
    },
    CodeSpotlight {
        caption: "配合左侧四流派对比器，切一刀看懂性能与安全",
        code: "fn main() {\n    let account_id = 1004;\n    var balance = 100;\n    balance = balance + 50;\n    print(\"账户 #\", account_id, \" 余额：\", balance);\n}",
        focus: (3, 5),
        added: &[],
        callouts: &[co(
            3,
            "零停顿",
            "右侧「示例」里还能点「试改 let」，亲眼体验编译器如何提前抓错。",
        )],
    },
    CodeSpotlight {
        caption: "编译期安检：在软件交到用户手里之前 0 成本排雷",
        code: "fn main() {\n    let account_id = 1004;\n    var balance = 100;\n    balance = balance + 50;\n    print(\"账户 #\", account_id, \" 余额：\", balance);\n}",
        focus: (2, 5),
        added: &[],
        callouts: &[co(
            4,
            "动手挑战",
            "点右上「自由编辑」，把 balance 改成再加 100，运行看看结果变化！",
        )],
    },
];

// ===========================================================================
// Ch 03 · 写字楼里的秩序：内核、进程、线程与协程（5 steps）
// ===========================================================================
const SP_03: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "用户态程序通过系统调用请内核把结果打印到屏幕",
        code: "fn main() {\n    print(\"用户态程序：向物业内核递条子打印文字\");\n}",
        focus: (2, 2),
        added: &[2],
        callouts: &[co(
            2,
            "print(...)",
            "普通代码不能直接碰显卡和显示器，print 背后会安静请内核代办。",
        )],
    },
    CodeSpotlight {
        caption: "按顺序把任务装进消息队列，清晰分派给工作单元",
        code: "fn main() {\n    var queue: u8[..24][>..] = [];\n    queue.push(\"渲染帧 #1\");\n    queue.push(\"分词请求 #2\");\n    print(\"待办队列积压：\", queue.len, \" 条\");\n}",
        focus: (2, 4),
        added: &[2, 3, 4],
        callouts: &[co(
            2,
            "u8[..24][>..]",
            "每个任务名直接内联在 24 字节槽位里，排队传送零堆指针。",
        )],
    },
    CodeSpotlight {
        caption: "配合左侧写字楼互动图，感受多任务如何各司其职",
        code: "fn main() {\n    var queue: u8[..24][>..] = [];\n    queue.push(\"渲染帧 #1\");\n    queue.push(\"分词请求 #2\");\n    queue.push(\"推理请求 #3\");\n    for task, i in queue {\n        print(\"工作间收到包裹 #\", i + 1, \"：\", task);\n    }\n}",
        focus: (6, 8),
        added: &[6, 7, 8],
        callouts: &[co(
            6,
            "for task, i",
            "同时拿到包裹内容 task 和从 0 开始的序号 i，干净直白。",
        )],
    },
    CodeSpotlight {
        caption: "K 语言零锁根治：只传独立包裹，绝不抢同一块白板",
        code: "fn main() {\n    var queue: u8[..24][>..] = [];\n    queue.push(\"渲染帧 #1\");\n    queue.push(\"分词请求 #2\");\n    queue.push(\"推理请求 #3\");\n    for task, i in queue {\n        print(\"独立单间处理 #\", i + 1, \"：\", task);\n    }\n}",
        focus: (3, 5),
        added: &[5],
        callouts: &[co(
            5,
            "无共享白板",
            "每个工作线程有自己的独立内存，靠传送带收发包裹，彻底告别死锁。",
        )],
    },
    CodeSpotlight {
        caption: "虚拟内存画饼地图：先预留编号，写入时才真占物理内存",
        code: "fn main() {\n    var buf: i64[>..] = [];\n    buf.push(100);\n    buf.push(200);\n    print(\"只写入 2 个数，仅消耗极小真实物理页：\", buf.len);\n}",
        focus: (2, 4),
        added: &[2, 3, 4],
        callouts: &[co(
            2,
            "i64[>..]",
            "开出虚拟走廊时消耗 0 字节真内存，push 多少才按需点亮多少！",
        )],
    },
];

// ===========================================================================
// Ch 04 · 空走廊摆苹果：K 语言的灵魂「数据栈」（5 steps）
// ===========================================================================
const SP_04: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "专属空走廊：狂塞新元素时，0 号元素原地永不搬家",
        code: "struct Item { id: i64, weight: f64 }\n\nfn main() {\n    var items: Item[>..] = [];\n    items.push(Item { id: 1, weight: 0.5 });\n    for i in 2..8 {\n        items.push(Item { id: i, weight: 1.0 });\n    }\n    items[0].weight = 99.5;\n    print(\"共 \", items.len, \" 件，0 号原地重量 = \", items[0].weight);\n}",
        focus: (4, 9),
        added: &[4, 9],
        callouts: &[
            co(4, "Item[>..]", "给 items 独开一条专属空走廊，前面没人挡路，扩容永不搬家！"),
            co(9, "items[0]", "就算后面新塞进再多元素，0 号位地址纹丝不动，随时原地修改。"),
        ],
    },
    CodeSpotlight {
        caption: "编译器静态算清需要几条走廊（N=2），绝不爆内存",
        code: "fn main() {\n    var a: i64[>..] = [1, 2];\n    var b: i64[>..] = [10, 20];\n    a.push(3);\n    b.push(30);\n    print(\"2 条独立走廊并行生长：\", a.len, \" 和 \", b.len);\n}",
        focus: (2, 3),
        added: &[2, 3],
        callouts: &[co(
            3,
            "静态 N 条栈",
            "编译器编译时就算清同时只需要 2 条走廊，各自按需提交物理页。",
        )],
    },
    CodeSpotlight {
        caption: "走出大括号 }：SP 滑块 1 条指令退回起点瞬时清零",
        code: "fn main() {\n    print(\"进入临时作用域\");\n    {\n        var temp: i64[>..] = [10, 20, 30];\n        temp.push(40);\n        print(\"临时走廊长度：\", temp.len);\n    }\n    print(\"走出 } ：SP 一步归零，无需逐个 free\");\n}",
        focus: (3, 7),
        added: &[4, 5, 7],
        callouts: &[
            co(5, "temp.push(40)", "进栈加元素只需把滑块 SP 往前推一格——1 条加法指令！"),
            co(7, "}", "走出大括号瞬间，SP 滑块一步退回原位，百万字节一瞬间清零。"),
        ],
    },
    CodeSpotlight {
        caption: "配合左侧数据栈沙盒，点击 +1 苹果与「走出 }」看 SP 归零",
        code: "struct Item { id: i64, weight: f64 }\n\nfn main() {\n    var items: Item[>..] = [];\n    items.push(Item { id: 1, weight: 0.5 });\n    for i in 2..8 {\n        items.push(Item { id: i, weight: 1.0 });\n    }\n    items[0].weight = 99.5;\n    print(\"共 \", items.len, \" 件，0 号重量 = \", items[0].weight);\n}",
        focus: (6, 8),
        added: &[],
        callouts: &[co(
            6,
            "2..8",
            "一口气顺着空走廊摆入 6 件新物品，0 次整体搬家复印！",
        )],
    },
    CodeSpotlight {
        caption: "比 Rust 更轻松：拿着引用也能安心继续 push",
        code: "struct Item { id: i64, weight: f64 }\n\nfn main() {\n    var items: Item[>..] = [];\n    items.push(Item { id: 1, weight: 0.5 });\n    for i in 2..8 {\n        items.push(Item { id: i, weight: 1.0 });\n    }\n    items[0].weight = 99.5;\n    print(\"共 \", items.len, \" 件，0 号重量 = \", items[0].weight);\n}",
        focus: (9, 10),
        added: &[],
        callouts: &[co(
            9,
            "动手挑战",
            "点右上「自由编辑」，把循环范围改成 2..12 让总件数达到 11 件以上！",
        )],
    },
];

// ===========================================================================
// Ch 05 · 内联存储与显式拷贝（4 steps）
// ===========================================================================
const SP_05: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "内联平铺：商品结构体紧贴排成一条压缩饼干，0 根指针",
        code: "struct Product { name: u8[..16], price: i64 }\n\nfn main() {\n    var cart: Product[>..] = [];\n    cart.push(Product { name: \"苹果\", price: 8 });\n    cart.push(Product { name: \"牛奶\", price: 15 });\n    print(\"内联连续存下 \", cart.len, \" 件商品，0 次堆分配\");\n}",
        focus: (1, 6),
        added: &[1, 5, 6],
        callouts: &[co(
            1,
            "u8[..16]",
            "商品名直接焊在结构体肚子里，不再另开堆内存发指针纸条！",
        )],
    },
    CodeSpotlight {
        caption: "4 种体型一目了然：定长放栈、定型内联、可增占数据栈",
        code: "fn main() {\n    let fixed: i64 = 42;\n    let sealed: u8[] = \"定型内联文本\";\n    var grow: i64[>..] = [1, 2, 3];\n    grow.push(4);\n    print(fixed, \" | \", sealed, \" | 长度=\", grow.len);\n}",
        focus: (2, 4),
        added: &[2, 3, 4],
        callouts: &[
            co(2, "i64", "Fixed 固定大小：编译时定死 8 字节，放最快的寄存器。"),
            co(4, "i64[>..]", "Resizable 可增长：独占数据栈顶部，随时 push。"),
        ],
    },
    CodeSpotlight {
        caption: "配合左侧实测对比图：29 字节 vs 160 字节的秘密",
        code: "fn main() {\n    var a: i64[>..] = [1, 2, 3];\n    var b = copy(a);\n    b.push(4);\n    print(\"原数组 a 长度：\", a.len);\n    print(\"副本 b 长度：\", b.len);\n}",
        focus: (2, 4),
        added: &[3],
        callouts: &[co(
            3,
            "copy(a)",
            "只有亲眼写下 copy(a) 才会真正复印，绝不背着你偷偷拷贝 100MB！",
        )],
    },
    CodeSpotlight {
        caption: "显式拷贝铁律：修改独立副本 b，原数组 a 丝毫不受影响",
        code: "fn main() {\n    var a: i64[>..] = [1, 2, 3];\n    var b = copy(a);\n    b.push(4);\n    print(\"原数组 a 长度：\", a.len);\n    print(\"副本 b 长度：\", b.len);\n}",
        focus: (3, 6),
        added: &[],
        callouts: &[co(
            4,
            "动手挑战",
            "点「自由编辑」往副本 b 里再 push 一个 5，验证 a 仍是 3 而 b 变成 5！",
        )],
    },
];

// ===========================================================================
// Ch 06 · 7 种数组家族与零拷贝切片（4 steps）
// ===========================================================================
const SP_06: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "按需选收纳盒：固定盒 [3]、上限盒 [..16]、动态车队 [>..]",
        code: "fn main() {\n    let rgb: i64[3] = [255, 128, 0];\n    var log: u8[>..] = [];\n    log.append(\"K 数组\");\n    print(\"固定 3 格首元素：\", rgb[0], \" | 文本：\", log);\n}",
        focus: (2, 4),
        added: &[2, 3, 4],
        callouts: &[
            co(2, "i64[3]", "写死 3 格鸡蛋盒，绝不用重型动态数组装 3 个坐标。"),
            co(3, "u8[>..]", "字符串本质就是字节数组，append 顺着空走廊极速往后拼。"),
        ],
    },
    CodeSpotlight {
        caption: "零拷贝切片取景框：框出中间片段，0 字节复印",
        code: "fn main() {\n    var scores: i64[>..] = [88, 95, 72, 91];\n    let mid = scores[1..3];\n    print(\"切片长度：\", mid.len);\n    for x in mid { print(\"  窗口内：\", x); }\n}",
        focus: (3, 5),
        added: &[3],
        callouts: &[co(
            3,
            "scores[1..3]",
            "只记「起点 + 长度 2」，像透明取景框直接看原数组里的 95 和 72！",
        )],
    },
    CodeSpotlight {
        caption: "字符串即 u8 数组：format 拼接 + split 零拷贝切分",
        code: "import std;\n\nfn main() {\n    var s: u8[>..] = [];\n    s.append(\"hello\");\n    format(s, \", K! 6*7=\", 6 * 7);\n    print(s);\n\n    let parts = split(\"alice,30,paris\", ',');\n    print(\"切出 \", parts.len, \" 段：\");\n    for p in parts { print(\"  - \", p); }\n}",
        focus: (5, 9),
        added: &[6, 9],
        callouts: &[
            co(6, "format(s, ...)", "直接往 s 走廊末尾原地写入格式化文本，0 临时字符串！"),
            co(9, "split(...)", "切出的每段都是指向原文字的零拷贝取景框切片。"),
        ],
    },
    CodeSpotlight {
        caption: "一眼记住：只有带箭头的 [>..] / [>..<] 才占数据栈",
        code: "fn main() {\n    var grow: i64[>..] = [10, 20, 30];\n    grow.push(40);\n    let done: i64[] = copy(grow);\n    print(\"封口定型后长度：\", done.len);\n}",
        focus: (2, 4),
        added: &[4],
        callouts: &[co(
            4,
            "i64[]",
            "拼完用 copy(grow) 封口成真空袋 []，立刻腾出宝贵的数据栈走廊。",
        )],
    },
];

// ===========================================================================
// Ch 07 · 免标注生命周期与「根」（5 steps）
// ===========================================================================
const SP_07: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "借书条铁律：切片绝不能比它指着的源头变量活得久",
        code: "fn main() {\n    let book = \"K 语言零基础\";\n    let slip = book[0..7];\n    print(\"在书架存活期内安全读取：\", slip);\n}",
        focus: (2, 3),
        added: &[2, 3],
        callouts: &[co(
            3,
            "slip",
            "slip 是指向 book 的小纸条，只要在 book 销毁前用完就 100% 安全。",
        )],
    },
    CodeSpotlight {
        caption: "不用写任何 'a：编译器悄悄给返回值贴上双根标签 {a, b}",
        code: "fn longest(a: u8[:], b: u8[:]) -> u8[:] {\n    if a.len >= b.len { return a; }\n    return b;\n}\n\nfn main() {\n    let a = \"outer\";\n    let b = \"inner text\";\n    let win = longest(a, b);\n    print(\"更长的一段：\", win);\n}",
        focus: (1, 4),
        added: &[1, 9],
        callouts: &[
            co(1, "零 'a 标注", "跟普通函数长得一模一样，完全不需要 Rust 满屏的 <'a>！"),
            co(9, "roots={a, b}", "编译器自动记下：win 可能来自 a 也可能来自 b，任何一方先死都会拦截逃逸。"),
        ],
    },
    CodeSpotlight {
        caption: "配合左侧根检查实验室，点选合法/逃逸场景亲测编译拦截",
        code: "fn longest(a: u8[:], b: u8[:]) -> u8[:] {\n    if a.len >= b.len { return a; }\n    return b;\n}\n\nfn main() {\n    let a = \"outer\";\n    let b = \"inner text\";\n    let win = longest(a, b);\n    print(\"更长的一段：\", win);\n}",
        focus: (7, 10),
        added: &[],
        callouts: &[co(
            9,
            "安全存活",
            "这里 a 和 b 都在同一个 main() 里活着，所以编译器静默放行！",
        )],
    },
    CodeSpotlight {
        caption: "按根单态化：两处不同调用各自代入真实根精准验证",
        code: "fn pick_first(x: u8[:], y: u8[:]) -> u8[:] {\n    if x.len > 0 { return x; }\n    return y;\n}\n\nfn main() {\n    let r1 = pick_first(\"长命变量\", \"备选\");\n    let r2 = pick_first(\"\", \"第二处调用\");\n    print(r1, \" / \", r2);\n}",
        focus: (7, 8),
        added: &[7, 8],
        callouts: &[co(
            7,
            "按根特化",
            "编译器在后台按调用点 A/B 分别特化检查，把脏活累活全包揽了。",
        )],
    },
    CodeSpotlight {
        caption: "双倍减负：允许多个引用指向同一对象，写结构超轻松",
        code: "fn main() {\n    var score = 80;\n    let view_a = score;\n    let view_b = score + 10;\n    print(\"同时读取无借用冲突：\", view_a, \" & \", view_b);\n}",
        focus: (2, 4),
        added: &[3, 4],
        callouts: &[co(
            3,
            "轻松读取",
            "没有多线程共享内存也没有扩容搬家，不必跟排他借用规则天天搏斗。",
        )],
    },
];

// ===========================================================================
// Ch 08 · 日常语法、guard 与 defer（4 steps）
// ===========================================================================
const SP_08: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "自由函数 + UFCS 点号语法糖：total(xs) 等价于 xs.total()",
        code: "fn double_sum(a: i64, b: i64) -> i64 {\n    return (a + b) * 2;\n}\n\nfn main() {\n    let x = double_sum(3, 4);\n    let y = 3.double_sum(4);\n    print(\"两种写法完全等价：\", x, \" == \", y);\n}",
        focus: (6, 7),
        added: &[7],
        callouts: &[co(
            7,
            "3.double_sum(4)",
            "点号左边的 3 自动变成第一个参数，不用写繁琐的 class 继承！",
        )],
    },
    CodeSpotlight {
        caption: "门口保安 guard + 下班必扫 defer + 表达式 match",
        code: "fn divide(a: i64, b: i64) -> i64, bool {\n    guard b != 0 else { return 0, false; }\n    return a / b, true;\n}\n\nfn main() {\n    defer print(\"[defer] 离开 main 自动收尾！\");\n    let q, ok = divide(17, 5);\n    if ok { print(\"17 / 5 = \", q); }\n}",
        focus: (2, 7),
        added: &[2, 7],
        callouts: &[
            co(2, "guard ... else", "在函数门口直接拦下除数 0 并返回，下面主逻辑彻底告别深层缩进！"),
            co(7, "defer", "提前登记收尾动作：哪怕中途提前 return，离开大括号前也必定执行。"),
        ],
    },
    CodeSpotlight {
        caption: "表达式 match：直接算出结果赋给变量，不写冗余临时量",
        code: "fn main() {\n    let hp = 35;\n    let state = match hp {\n        0     => \"阵亡\",\n        1..50 => \"危险\",\n        _     => \"健康\",\n    };\n    print(\"血量 \", hp, \" -> \", state);\n}",
        focus: (3, 7),
        added: &[3, 5],
        callouts: &[co(
            5,
            "1..50",
            "match 本身就是有值的表达式，命中区间直接把结果“危险”赋给 state。",
        )],
    },
    CodeSpotlight {
        caption: "多返回值 & 欧几里得非负取模 (-7) % 3 == 2",
        code: "fn divide(a: i64, b: i64) -> i64, bool {\n    guard b != 0 else { return 0, false; }\n    return a / b, true;\n}\n\nfn main() {\n    defer print(\"[defer] 离开 main 自动收尾！\");\n    let q, ok = divide(17, 5);\n    if ok { print(\"17 / 5 = \", q); }\n    print(\"欧几里得取模 (-7) % 3 = \", (-7) % 3);\n}",
        focus: (8, 10),
        added: &[10],
        callouts: &[co(
            10,
            "(-7) % 3",
            "恒等于非负数 2（绝不出 -1），拿去当环形数组下标永不越界！",
        )],
    },
];

// ===========================================================================
// Ch 09 · 双尺寸枚举与 4 字节相对引用（4 steps）
// ===========================================================================
const SP_09: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "枚举几选一：Shape 固定盒 vs Shape.. 量体裁衣省 4 倍",
        code: "enum Shape {\n    Circle { r: f64 },\n    Rect { w: f64, h: f64 },\n    Dot,\n}\n\nfn area(s: Shape) -> f64 {\n    match s {\n        Circle c => 3.14 * c.r * c.r,\n        Rect r   => r.w * r.h,\n        Dot      => 0.0,\n    }\n}\n\nfn main() {\n    let s = Shape.Circle { r: 2.0 };\n    print(\"圆面积 = \", area(s));\n}",
        focus: (1, 5),
        added: &[1, 2, 3, 4],
        callouts: &[co(
            4,
            "Dot",
            "在可变模式 Shape.. 里 Dot 只占 1 字节，不必跟 Rect 一样白占 17 字节大箱！",
        )],
    },
    CodeSpotlight {
        caption: "模式匹配安全解包：编译器保证绝不漏掉任何一种形状",
        code: "enum Shape {\n    Circle { r: f64 },\n    Rect { w: f64, h: f64 },\n    Dot,\n}\n\nfn area(s: Shape) -> f64 {\n    match s {\n        Circle c => 3.14 * c.r * c.r,\n        Rect r   => r.w * r.h,\n        Dot      => 0.0,\n    }\n}\n\nfn main() {\n    let s = Shape.Rect { w: 4.0, h: 5.0 };\n    print(\"长方形面积 = \", area(s));\n}",
        focus: (8, 12),
        added: &[9, 10, 11],
        callouts: &[co(
            10,
            "Rect r =>",
            "按变体精准拆出长和宽，少写任何一个分支都会被编译器贴心提醒。",
        )],
    },
    CodeSpotlight {
        caption: "配合左侧体积实测仪，亲眼对比固定模式与可变模式字节数",
        code: "enum Shape {\n    Circle { r: f64 },\n    Rect { w: f64, h: f64 },\n    Dot,\n}\n\nfn area(s: Shape) -> f64 {\n    match s {\n        Circle c => 3.14 * c.r * c.r,\n        Rect r   => r.w * r.h,\n        Dot      => 0.0,\n    }\n}\n\nfn main() {\n    let s1 = Shape.Circle { r: 3.0 };\n    let s2 = Shape.Dot;\n    print(\"圆=\", area(s1), \" | 点=\", area(s2));\n}",
        focus: (16, 18),
        added: &[],
        callouts: &[co(
            16,
            "Shape.Circle",
            "4B 相对引用还能给紧凑的 Shape.. 旁配索引表，兼得省内存与随机查！",
        )],
    },
    CodeSpotlight {
        caption: "零虚表多态：编译期直接按标签跳转，极速可内联",
        code: "enum Shape {\n    Circle { r: f64 },\n    Rect { w: f64, h: f64 },\n    Dot,\n}\n\nfn area(s: Shape) -> f64 {\n    match s {\n        Circle c => 3.14 * c.r * c.r,\n        Rect r   => r.w * r.h,\n        Dot      => 0.0,\n    }\n}\n\nfn main() {\n    let list = [Shape.Dot, Shape.Circle { r: 2.0 }, Shape.Rect { w: 3.0, h: 4.0 }];\n    for s in list { print(\"面积：\", area(s)); }\n}",
        focus: (16, 17),
        added: &[16, 17],
        callouts: &[co(
            17,
            "area(s)",
            "不背 8 字节虚函数表指针，运行时直接跳转对应分支，CPU 极易优化。",
        )],
    },
];

// ===========================================================================
// Ch 10 · 寄存柜对象池与“直达电梯报错”（3 steps）
// ===========================================================================
const SP_10: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "对象池思想：空出的槽位记进空闲表，原地循环复用不拆柜",
        code: "fn main() {\n    var slots: i64[>..] = [10, 20, 30];\n    var freelist: i64[>..] = [];\n    freelist.push(1);\n    let reuse = freelist.pop();\n    slots[reuse] = 99;\n    print(\"原地复用 #\", reuse, \" 号柜 -> \", slots);\n}",
        focus: (3, 6),
        added: &[3, 4, 5, 6],
        callouts: &[
            co(4, "freelist", "释放 #1 号柜时不还给操作系统，只往空闲登记表记一笔。"),
            co(6, "slots[reuse]", "新对象直接复用 #1 号槽，零堆分配且底层内存永不悬空！"),
        ],
    },
    CodeSpotlight {
        caption: "直达电梯 return ... from：底层报错一键落回外层 load",
        code: "import std;\n\nfn parse_age(line: u8[:]) -> i64 {\n    let pos = find(line, \",\");\n    guard pos >= 0 else {\n        return 0, \"格式错：缺少逗号\" from load;\n    }\n    let _, age_txt, _ = split_once(line, ',');\n    let n, ok = parse_int(trim(age_txt));\n    guard ok else { return 0, \"年龄不是数字\" from load; }\n    return n;\n}\n\nfn load(line: u8[:]) -> i64, u8[] {\n    let age = parse_age(line);\n    return age, \"\";\n}\n\nfn main() {\n    let age, err = load(\"小王 没写逗号\");\n    print(\"结果=\", age, \" | 错误=\", err);\n}",
        focus: (5, 7),
        added: &[6, 10],
        callouts: &[
            co(6, "from load", "底层一发现缺逗号，坐直达电梯瞬间把错误送回 1 楼 load 前台！"),
            co(15, "let age = parse_age", "中间层无需写满 if err != nil 或 ?，保持干干净净的正常返回。"),
        ],
    },
    CodeSpotlight {
        caption: "配合左侧对象池 + 电梯沙盒，体验正常数据与直达报错",
        code: "import std;\n\nfn parse_age(line: u8[:]) -> i64 {\n    let pos = find(line, \",\");\n    guard pos >= 0 else {\n        return 0, \"格式错：缺少逗号\" from load;\n    }\n    let _, age_txt, _ = split_once(line, ',');\n    let n, ok = parse_int(trim(age_txt));\n    guard ok else { return 0, \"年龄不是数字\" from load; }\n    return n;\n}\n\nfn load(line: u8[:]) -> i64, u8[] {\n    let age = parse_age(line);\n    return age, \"\";\n}\n\nfn main() {\n    let a1, e1 = load(\"林晓, 24\");\n    let a2, e2 = load(\"陈默, abc\");\n    print(\"合法=\", a1, \" err=\", e1);\n    print(\"报错=\", a2, \" err=\", e2);\n}",
        focus: (20, 23),
        added: &[20, 21],
        callouts: &[co(
            21,
            "零异常表开销",
            "正常路径几乎零额外成本，出错路径顺手退回每层数据栈滑块。",
        )],
    },
];

// ===========================================================================
// Ch 11 · 泛型单态化、尾随块与递归（3 steps）
// ===========================================================================
const SP_11: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "尾随代码块 { ... }：写着像自然语言，编译期展开成零开销循环",
        code: "import std;\n\nfn main() {\n    var xs: i64[>..] = [1, 2, 3, 4, 5, 6];\n    let evens = xs.filter() { it % 2 == 0 };\n    let squares = evens.map() { it * it };\n    let sum = fold(squares, 0) { acc, x => acc + x };\n    print(\"偶数平方和 = \", sum);\n}",
        focus: (5, 7),
        added: &[5, 6, 7],
        callouts: &[
            co(5, "{ it % 2 == 0 }", "尾随块默认元素名是 it；编译期直接内联展开成普通 for 循环！"),
            co(7, "fold(...)", "把每项累加进 acc，不产生多余的闭包堆对象。"),
        ],
    },
    CodeSpotlight {
        caption: "外层建表 + 递归传引用 Ctx&：既安全又极轻的递归套路",
        code: "fn walk(n: i64, out: i64[>..]& ) {\n    if n <= 0 { return; }\n    out.push(n);\n    walk(n - 1, out);\n}\n\nfn main() {\n    var log: i64[>..] = [];\n    walk(4, log);\n    print(\"外层统一建表收集结果：\", log);\n}",
        focus: (1, 4),
        added: &[1, 3, 8, 9],
        callouts: &[
            co(1, "out: i64[>..]&", "不在递归每层新开数据栈走廊，而是把外层建好的表按引用传进去！"),
            co(8, "var log", "只在入口 main() 占 1 条走廊，递归结束一键全清空。"),
        ],
    },
    CodeSpotlight {
        caption: "配合左侧单态化演示，再试试自定义排序 sort 尾随块",
        code: "import std;\n\nfn main() {\n    var nums: i64[>..] = [42, 7, 99, 18, 63];\n    sort(nums) { a, b => a > b };\n    print(\"从大到小：\", nums);\n}",
        focus: (5, 5),
        added: &[5],
        callouts: &[co(
            5,
            "a > b",
            "一行尾随块定好排序方向，编译器自动特化成原生高速比较逻辑。",
        )],
    },
];

// ===========================================================================
// Ch 12 · 零锁并发线程、零成本存盘与 C 互调（4 steps）
// ===========================================================================
const SP_12: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "零锁线程：只把扁平值结构体放上传送带，零共享内存",
        code: "struct Result { n: i64, digits: i64 }\n\nfn count_digits(v: i64) -> i64 {\n    var x = if v < 0 { -v } else { v };\n    if x == 0 { return 1; }\n    var c = 0;\n    while x > 0 { x = x / 10; c += 1; }\n    return c;\n}\n\nfn main() {\n    let pkg = Result { n: 202604, digits: count_digits(202604) };\n    print(\"扁平包裹直发传送带：n=\", pkg.n, \" 位数=\", pkg.digits);\n}",
        focus: (1, 12),
        added: &[1, 12],
        callouts: &[co(
            1,
            "扁平结构体",
            "不含任何指向本线程的悬空引用，可以整块零锁高速发给其他工作线程！",
        )],
    },
    CodeSpotlight {
        caption: "整盒拍照存盘：连续内联字节 + 4B 相对偏移，零 JSON 解析",
        code: "struct Record { id: i64, label: u8[..16] }\n\nfn main() {\n    var records: Record[>..] = [];\n    records.push(Record { id: 1, label: \"快照A\" });\n    records.push(Record { id: 2, label: \"快照B\" });\n    print(\"连续内联镜像已就绪，记录数：\", records.len);\n}",
        focus: (1, 6),
        added: &[1, 5, 6],
        callouts: &[co(
            1,
            "零指针连续块",
            "内存里本来就是紧凑连续字节，to_bytes() 直接写盘，from_bytes() 验签后秒还原。",
        )],
    },
    CodeSpotlight {
        caption: "配合左侧隔离线程与二进制存盘演示，验证扁平值打包",
        code: "struct Result { n: i64, digits: i64 }\n\nfn count_digits(v: i64) -> i64 {\n    var x = if v < 0 { -v } else { v };\n    if x == 0 { return 1; }\n    var c = 0;\n    while x > 0 { x = x / 10; c += 1; }\n    return c;\n}\n\nfn main() {\n    let inputs = [7, 42, 2026];\n    for v in inputs {\n        let r = Result { n: v, digits: count_digits(v) };\n        print(r.n, \" -> \", r.digits, \" 位\");\n    }\n}",
        focus: (12, 16),
        added: &[12, 14],
        callouts: &[co(
            14,
            "纯值结果",
            "批量产出扁平 Result 包裹，既可直接跨线程发送也可整块存盘。",
        )],
    },
    CodeSpotlight {
        caption: "与 C 语言零成本双向互调：extern fn 调 C，export fn 给 C 调",
        code: "fn c_friendly_sum(a: i64, b: i64) -> i64 {\n    return a + b;\n}\n\nfn main() {\n    print(\"C ABI 布局 1:1 对齐，零胶水损耗：\", c_friendly_sum(19, 23));\n}",
        focus: (1, 3),
        added: &[1],
        callouts: &[co(
            1,
            "原生 C ABI",
            "K 直接编译成干净的 C 代码，调用 CUDA / ONNX / 系统库几乎零包装损耗。",
        )],
    },
];

// ===========================================================================
// Ch 13 · 编译器 7 站流水线与三条执行路径（4 steps）
// ===========================================================================
const SP_13: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "第 5 站越界消除 BCE：数学证明循环永不越界，删掉检查极速起飞",
        code: "fn main() {\n    let xs = [10, 20, 30, 40];\n    var total = 0;\n    for i in 0..xs.len {\n        total += xs[i];\n    }\n    print(\"热点循环求和（0 次越界检查）：\", total);\n}",
        focus: (4, 6),
        added: &[4, 5],
        callouts: &[
            co(4, "0..xs.len", "编译器看到范围严格锁定在 0 到长度之间，数学上 100% 不会越界！"),
            co(5, "xs[i]", "BCE 自动删掉循环内每次边界检查，跑出和手写 C 一样的极致速度。"),
        ],
    },
    CodeSpotlight {
        caption: "输出干净的 C 代码：一条源码打通 TinyCC / Native / WASI 三条路",
        code: "fn main() {\n    let paths = [\"TinyCC 毫秒开发\", \"Native -O2 发布\", \"WASI 安全沙箱\"];\n    for name, i in paths {\n        print(\"路径 \", i + 1, \"：\", name);\n    }\n}",
        focus: (2, 4),
        added: &[2],
        callouts: &[co(
            2,
            "三条执行路径",
            "同一份 .k 代码，平时秒跑、上线原生极速、云端沙箱隔离自由切换。",
        )],
    },
    CodeSpotlight {
        caption: "配合左侧 7 站流水线模拟器，逐站查看编译器如何体检优化",
        code: "fn main() {\n    let xs = [10, 20, 30, 40];\n    var total = 0;\n    for i in 0..xs.len {\n        total += xs[i];\n    }\n    print(\"热点循环求和（0 次越界检查）：\", total);\n}",
        focus: (2, 7),
        added: &[],
        callouts: &[co(
            5,
            "k check --stats",
            "真实 CLI 里运行 --bce-lines 就能亲眼看到编译器消掉了哪几行越界检查。",
        )],
    },
    CodeSpotlight {
        caption: "64MB 虚拟编译栈 + 常量折叠：深层泛型也稳如泰山",
        code: "fn main() {\n    let folded = 6 * 7 + 58;\n    print(\"编译期常量折叠直接算出：\", folded);\n}",
        focus: (2, 2),
        added: &[2],
        callouts: &[co(
            2,
            "6 * 7 + 58",
            "第 4 站优化器在编译时就直接算成 100，运行时连一次乘法都省了！",
        )],
    },
];

// ===========================================================================
// Ch 14 · 异步任务帧、LSP 与 Cordis 微内核（4 steps）
// ===========================================================================
const SP_14: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "异步任务帧：给暂停中的并发请求夹上书签，回来接着算",
        code: "fn main() {\n    let requests = [128, 512, 256];\n    var total_tokens = 0;\n    for tok, id in requests {\n        total_tokens += tok;\n        print(\"任务帧 #\", id + 1, \" 恢复完成：\", tok, \" tokens\");\n    }\n    print(\"本批合计吞吐：\", total_tokens, \" tokens\");\n}",
        focus: (4, 7),
        added: &[5, 6],
        callouts: &[co(
            6,
            "任务帧续跑",
            "跨 await 存活的局部变量安全打包进任务帧，照样享受编译期根检查！",
        )],
    },
    CodeSpotlight {
        caption: "LSP 共用同一前端：敲代码还没保存就毫秒级给出红线提示",
        code: "fn greet(name: u8[:]) -> i64 {\n    return name.len;\n}\n\nfn main() {\n    print(\"LSP 与 k check 共用一套前端，字节长度：\", greet(\"Klang\"));\n}",
        focus: (1, 2),
        added: &[1, 2],
        callouts: &[co(
            1,
            "同一套语义检查",
            "编辑器里看到的提示和真正编译 100% 一致，绝不“编辑器说对、编译报错”。",
        )],
    },
    CodeSpotlight {
        caption: "Cordis 可选微内核：默认是纯净单车，需要时才插拔电动套件",
        code: "fn main() {\n    let core_only = true;\n    if core_only {\n        print(\"默认构建：100% 纯净 K 语言核心，零 Cordis 依赖\");\n    }\n}",
        focus: (2, 4),
        added: &[2],
        callouts: &[co(
            2,
            "K_ENABLE_CORDIS=OFF",
            "不需要 AI 网关热替换时，编译产物里不含一字节 Cordis 代码。",
        )],
    },
    CodeSpotlight {
        caption: "配合左侧三合一看板，切换体验任务帧、LSP 与热替换发布流",
        code: "fn main() {\n    let requests = [128, 512, 256];\n    var total_tokens = 0;\n    for tok, id in requests {\n        total_tokens += tok;\n        print(\"任务帧 #\", id + 1, \" 恢复完成：\", tok, \" tokens\");\n    }\n    print(\"本批合计吞吐：\", total_tokens, \" tokens\");\n}",
        focus: (2, 8),
        added: &[],
        callouts: &[co(
            2,
            "动手挑战",
            "点「自由编辑」往 requests 再加一个 512 令牌请求，让总吞吐突破 1200！",
        )],
    },
];

// ===========================================================================
// Ch 15 · 6 条真实取舍与收官成绩单实战（3 steps）
// ===========================================================================
const SP_15: &[CodeSpotlight] = &[
    CodeSpotlight {
        caption: "收官程序数据结构：内联名字槽 + 专属数据栈，零堆分配",
        code: "import std;\n\nstruct Student { name: u8[..24], score: i64 }\n\nfn main() {\n    var list: Student[>..] = [];\n    list.push(Student { name: \"苏晴\", score: 96 });\n    list.push(Student { name: \"林晓\", score: 92 });\n    print(\"内联学生卡数：\", list.len, \"，0 次堆 malloc\");\n}",
        focus: (3, 7),
        added: &[3, 6],
        callouts: &[
            co(3, "u8[..24]", "学生姓名直接内联焊在结构体里，不产生零散字符串堆指针。"),
            co(6, "Student[>..]", "动态增长的学生名单独占一条数据栈走廊，离开 main 一键清零。"),
        ],
    },
    CodeSpotlight {
        caption: "配合左侧 6 条取舍看板，看看零拷贝解析 + 尾随块排序的合力",
        code: "import std;\n\nstruct Student { name: u8[..24], score: i64 }\n\nfn main() {\n    var list: Student[>..] = [\n        Student { name: \"林晓\", score: 92 },\n        Student { name: \"陈默\", score: 78 },\n        Student { name: \"苏晴\", score: 96 },\n    ];\n    sort(list) { a, b => a.score > b.score };\n    for st, i in list {\n        print(\"第 \", i + 1, \" 名：\", st.name, \" - \", st.score, \" 分\");\n    }\n}",
        focus: (11, 14),
        added: &[11],
        callouts: &[co(
            11,
            "sort(list) { ... }",
            "尾随块按分数降序排榜，编译期展开成零开销循环！",
        )],
    },
    CodeSpotlight {
        caption: "收官毕业实战：把全书绝技串成完整的班级成绩单分析器",
        code: "import std;\n\nstruct Student { name: u8[..24], score: i64 }\n\nfn main() {\n    let raw = \"\"\"\n        林晓, 92\n        陈默, 78\n        周小川, 58\n        苏晴, 96\n    \"\"\";\n    var list: Student[>..] = [];\n    each_split(raw, '\\n') {\n        let t = trim(it);\n        if t.len == 0 { continue; }\n        let name, s, ok = split_once(t, ',');\n        if !ok { continue; }\n        let score, ok2 = parse_int(trim(s));\n        if ok2 { list.push(Student { name: trim(name), score: score }); }\n    };\n    sort(list) { a, b => a.score > b.score };\n    var total = 0;\n    for st, i in list {\n        total += st.score;\n        print(\"第 \", i + 1, \" 名：\", st.name, \" - \", st.score, \" 分\");\n    }\n    var msg: u8[>..] = [];\n    format(msg, \"总人数：\", list.len, \" 人 | 平均分：\");\n    format_flt(msg, (total as f64) / list.len, 1);\n    print(msg);\n}",
        focus: (13, 21),
        added: &[13, 16, 21],
        callouts: &[
            co(16, "split_once", "零拷贝按逗号拆出姓名和分数，整段文本一个字都不复印！"),
            co(21, "sort(list)", "点右上「自由编辑」往名单里加上第 5 位 100 分同学，完成全书通关！"),
        ],
    },
];
