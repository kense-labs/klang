//! Complete 16-chapter zero-to-mastery interactive K Language book.
//!
//! Adapted from 「大白话学透 K 语言」 into 4 parts (Chapters 00–15), with runnable K experiments,
//! everyday analogies, clickable technical terms, and concise takeaways (no interview Q&A clutter).

use crate::vm::RunResult;

#[derive(Clone, Copy)]
pub struct Preset {
    pub label: &'static str,
    pub code: &'static str,
}

#[derive(Clone, Copy)]
pub struct LessonSpec {
    pub id: &'static str,
    pub part: &'static str,
    pub num: &'static str,
    pub title: &'static str,
    pub short_title: &'static str,
    pub file: &'static str,
    pub lead: &'static str,
    pub notes: &'static [(&'static str, &'static str)],
    pub takeaways: &'static [&'static str],
    pub terms: &'static [&'static str],
    pub challenge: &'static str,
    pub hint: &'static str,
    pub starter: &'static str,
    pub solution: &'static str,
    pub presets: &'static [Preset],
    pub check: fn(&RunResult) -> bool,
}

pub const PARTS: &[&str] = &[
    "第一篇 · 计算机底层入门",
    "第二篇 · K 语言的灵魂设计",
    "第三篇 · 日常语法与数据结构",
    "第四篇 · 并发、编译器与工程",
];

pub const LESSONS: &[LessonSpec] = &[
    // =========================================================================
    // 00 · 前言
    // =========================================================================
    LessonSpec {
        id: "ch00_preface",
        part: "第一篇 · 计算机底层入门",
        num: "00",
        title: "写给零基础的你",
        short_title: "前言与路线",
        file: "welcome.k",
        lead: "学编程最怕一翻开就被“堆分配”“悬垂指针”“单态化”吓退。其实计算机底层和 K 语言的设计，全都是极其朴素的生活智慧——在空走廊摆苹果、给储物柜贴门牌、让物业管门禁。跟着顶部 4 个步骤循序渐进，边看图解边把右侧第一段 K 程序跑起来。",
        notes: &[
            ("先看图与故事，再看名词", "每一章中间都有专属可交互图解，文中任意专业名词点一下就能看大白话翻译。"),
            ("右边随时改，实时见结果", "右侧是一个真正的 K 轻量终端，改完代码点「运行」或按 ⌘Enter，立刻看到输出与内存变化。"),
        ],
        takeaways: &[
            "全书 15 章分为 4 篇：从零打通硬件与操作系统直觉，再一步步掌握 K 语言核心设计。",
            "不用死记硬背任何语法或术语，边点图解边改右边代码，自然就能看懂。",
        ],
        terms: &["程序", "源码", "编译器", "终端", "print", "分号"],
        challenge: "把上方 print(...) 双引号里的文字改成你自己的名字或一句问候，点「运行」看终端响应。",
        hint: "保留英文双引号 \"...\" 和行尾英文分号 ;，改写括号里的文字即可。",
        starter: "fn main() {\n    print(\"你好，欢迎来到 K 语言\");\n    print(\"从零开始，也可以轻松看懂底层\");\n}",
        solution: "fn main() {\n    print(\"你好，我是 K 语言新朋友！\");\n    print(\"第一行代码运行成功\");\n}",
        presets: &[
            Preset {
                label: "第一声问候",
                code: "fn main() {\n    print(\"你好，欢迎来到 K 语言\");\n    print(\"从零开始，也可以轻松看懂底层\");\n}",
            },
            Preset {
                label: "让电脑算账",
                code: "fn main() {\n    print(\"一年共有 \", 365 * 24, \" 小时\");\n    print(\"单价 19.5 x 3 = \", 19.5 * 3.0);\n}",
            },
        ],
        check: |res| {
            res.ok
                && !res.outputs.is_empty()
                && !(res.outputs.len() == 2 && res.outputs[0] == "你好，欢迎来到 K 语言")
        },
    },
    // =========================================================================
    // 01 · 厨房里的 CPU、内存、栈与堆
    // =========================================================================
    LessonSpec {
        id: "ch01_memory_basics",
        part: "第一篇 · 计算机底层入门",
        num: "01",
        title: "厨房里的 CPU、内存、栈与堆",
        short_title: "CPU、内存、栈与堆",
        file: "kitchen.k",
        lead: "把电脑想象成一间超级高效的后厨：大厨的大脑是 CPU（算得飞快，手心只能记三五个数字），手边带门牌号的储物柜是内存 RAM（随手可取、断电清空），楼下的大冷库是硬盘 SSD（空间大但跑一趟太慢）。",
        notes: &[
            ("门牌号纸条 = 引用 / 指针", "把 1000 页厚书借给别人，不用整本复印（拷贝），递一张写着“0x1004 号柜”的 8 字节纸条就行。"),
            ("栈（盘子）vs 堆（自助仓库）", "栈像一摞盘子，函数结束“唰”地收回、快到极致，但装不下会变长的数据；堆能临时租空地，但找空地与退租都很慢。"),
        ],
        takeaways: &[
            "程序运行时，数据会从硬盘搬进按字节编好门牌号的内存条，再送进 CPU 寄存器运算。",
            "引用本质是一张只记门牌号的纸条；数据在内存里挨得越紧密，CPU 缓存命中率越高。",
            "栈快且自动收回但尺寸固定；堆灵活但申请慢、极易忘还或误用。",
        ],
        terms: &["内存", "栈与堆", "寄存器", "字节", "引用", "作用域", "缓存局部性"],
        challenge: "把上方代码里的 dish 菜名或份数 count 改成你喜欢的，点「运行」并切到「内存变量」标签看看变量是怎么住进格子的。",
        hint: "把 var count = 2; 改成 var count = 5;，或者改一下双引号里的菜名再运行。",
        starter: "fn main() {\n    let dish = \"番茄炒蛋\";  // 放进内存格子里贴上标签 dish\n    var count = 2;          // 可变的数字格子，当前存着 2\n    count = count + 1;      // 客人又加了一份\n    print(\"当前要做：\", dish, \" x \", count, \" 份\");\n}",
        solution: "fn main() {\n    let dish = \"宫保鸡丁\";\n    var count = 4;\n    count = count + 1;\n    print(\"当前要做：\", dish, \" x \", count, \" 份\");\n}",
        presets: &[
            Preset {
                label: "厨房变量盒子",
                code: "fn main() {\n    let dish = \"番茄炒蛋\";  // 放进内存格子里贴上标签 dish\n    var count = 2;          // 可变的数字格子，当前存着 2\n    count = count + 1;      // 客人又加了一份\n    print(\"当前要做：\", dish, \" x \", count, \" 份\");\n}",
            },
            Preset {
                label: "传纸条（引用）",
                code: "fn add_pages(p: i64&, delta: i64) {\n    p = p + delta; // 顺着门牌纸条原地修改，不复印整本书\n}\n\nfn main() {\n    var pages = 1000;\n    add_pages(pages, 50);\n    print(\"原书最新页数：\", pages);\n}",
            },
            Preset {
                label: "作用域自动清空",
                code: "fn main() {\n    let outer = 10;\n    {\n        let temp = 99;\n        print(\"花括号内：\", outer + temp);\n    }\n    print(\"走出 }，temp 已自动消失，outer 仍在：\", outer);\n}",
            },
        ],
        check: |res| {
            res.ok && !res.outputs.iter().any(|l| l == "当前要做：番茄炒蛋 x 3 份")
        },
    },
    // =========================================================================
    // 02 · 内存安全与“保洁阿姨（GC）”的代价
    // =========================================================================
    LessonSpec {
        id: "ch02_safety_gc",
        part: "第一篇 · 计算机底层入门",
        num: "02",
        title: "内存安全与“保洁阿姨（GC）”的代价",
        short_title: "内存安全与 GC",
        file: "safety.k",
        lead: "在自助堆仓库里手动租柜子、退柜子，稍一疏忽就会酿成两大惨案：租了不还（内存泄漏），或还了还在用旧门牌号乱翻（悬垂指针）。不同编程语言为此分成了四大流派，进入「互动实验」步即可亲自对比它们的代价。",
        notes: &[
            ("保洁阿姨（GC）的代价", "Python / Java / Go 靠垃圾回收器定时喊停程序大扫除（STW 停顿），且常多占 1~2 倍内存，不适合高刷 UI 和低延迟推理网关。"),
            ("K 的第四条路", "和 Rust 一样在编译期做零 GC 内存安全检查，但 K 彻底告别传统堆分配器，改用专属数据栈 + 自动推导引用归属。"),
        ],
        takeaways: &[
            "内存安全的核心是彻底杜绝悬垂指针（访问已释放内存）和数组越界读写。",
            "GC 虽然写起来省心，但会带来不可控停顿（STW）与额外内存开销。",
            "把检查尽量提前到编译期，既能 100% 防错，运行时又不花一分钱性能。",
        ],
        terms: &["悬垂指针", "垃圾回收", "STW", "引用计数", "编译期", "let", "var"],
        challenge: "先点上方示例「试改 let」看编译器如何在运行前拦住危险改写，再把 let 改成 var 让代码安全通过。",
        hint: "把 let balance = 100; 改成 var balance = 100;，再给它加一笔金额并打印。",
        starter: "fn main() {\n    let account_id = 1004;  // 只读门牌，编译器保护永不误改\n    var balance = 100;\n    balance = balance + 50;\n    print(\"账户 #\", account_id, \" 余额：\", balance);\n}",
        solution: "fn main() {\n    let account_id = 1004;\n    var balance = 100;\n    balance = balance + 200;\n    print(\"账户 #\", account_id, \" 余额：\", balance);\n}",
        presets: &[
            Preset {
                label: "安全读写",
                code: "fn main() {\n    let account_id = 1004;  // 只读门牌，编译器保护永不误改\n    var balance = 100;\n    balance = balance + 50;\n    print(\"账户 #\", account_id, \" 余额：\", balance);\n}",
            },
            Preset {
                label: "试改 let（拦住！）",
                code: "fn main() {\n    let account_id = 1004;\n    account_id = 2008;\n    print(account_id);\n}",
            },
        ],
        check: |res| {
            res.ok
                && res
                    .final_vars
                    .iter()
                    .any(|v| v.name == "balance" && v.display != "150")
        },
    },
    // =========================================================================
    // 03 · 写字楼里的秩序：内核、进程、线程与协程
    // =========================================================================
    LessonSpec {
        id: "ch03_os_concurrency",
        part: "第一篇 · 计算机底层入门",
        num: "03",
        title: "写字楼里的秩序：内核、进程、线程与协程",
        short_title: "内核、进程与协程",
        file: "office.k",
        lead: "整台电脑像一栋摩天写字楼：操作系统内核是唯一的物业大总管（内核态），普通软件是住户（用户态），碰硬盘或网卡必须按门铃发「系统调用」。而同时干很多件事有三种方式：开独立办公室（进程）、同屋派员工（线程）、和统筹切菜的大厨（协程）。",
        notes: &[
            ("为什么传统多线程总死锁？", "几个员工抢屋里同一块白板（共享堆内存），同时写余额会丢钱（数据竞争），互相抓着笔不放就会死锁。"),
            ("K 的根治方案 + 虚拟内存铺垫", "K 干脆规定工作线程彻底不共享内存、只靠传送带发消息；同时操作系统「虚拟内存画饼地图」也是下一章数据栈的基石。"),
        ],
        takeaways: &[
            "用户态程序碰硬件必须经系统调用请内核代办；协程在用户态用几 KB 便签就能挂起上万并发。",
            "进程管隔离、线程跑多核并行、协程扛高并发网络 I/O 等待。",
            "K 靠线程不共享内存 + 类型消息队列，从架构源头消灭数据竞争与死锁。",
        ],
        terms: &["系统调用", "进程与线程", "协程", "虚拟内存", "零锁线程"],
        challenge: "把上方模拟队列里再加一个新任务（如 \"推理请求 #4\"），运行观察隔离工作间如何顺序处理。",
        hint: "调用 queue.push(\"推理请求 #4\"); 然后点「运行」。",
        starter: "fn main() {\n    var queue: u8[..24][>..] = [];\n    queue.push(\"渲染帧 #1\");\n    queue.push(\"分词请求 #2\");\n    queue.push(\"推理请求 #3\");\n\n    for task, i in queue {\n        print(\"工作间收到包裹 #\", i + 1, \"：\", task);\n    }\n}",
        solution: "fn main() {\n    var queue: u8[..24][>..] = [];\n    queue.push(\"渲染帧 #1\");\n    queue.push(\"分词请求 #2\");\n    queue.push(\"推理请求 #3\");\n    queue.push(\"推理请求 #4\");\n\n    for task, i in queue {\n        print(\"工作间收到包裹 #\", i + 1, \"：\", task);\n    }\n}",
        presets: &[Preset {
            label: "传送带消息处理",
            code: "fn main() {\n    var queue: u8[..24][>..] = [];\n    queue.push(\"渲染帧 #1\");\n    queue.push(\"分词请求 #2\");\n    queue.push(\"推理请求 #3\");\n\n    for task, i in queue {\n        print(\"工作间收到包裹 #\", i + 1, \"：\", task);\n    }\n}",
        }],
        check: |res| res.ok && res.outputs.len() >= 4,
    },
    // =========================================================================
    // 04 · 空走廊摆苹果：K 语言的灵魂「数据栈」
    // =========================================================================
    LessonSpec {
        id: "ch04_data_stacks",
        part: "第二篇 · K 语言的灵魂设计",
        num: "04",
        title: "空走廊摆苹果：K 语言的灵魂「数据栈」",
        short_title: "数据栈（永不搬家）",
        file: "datastack.k",
        lead: "C++ 和 Rust 的动态数组和邻居挤在一起，一装满就必须全员大搬家，旧门牌号瞬间作废。K 语言的绝招是给每个可增长数组单独开一条虚拟内存空走廊——「数据栈」：前面没人挡路，往里狂塞一百万个苹果，1 号苹果一辈子原地不动！",
        notes: &[
            ("为什么不会撑爆内存？", "在虚拟地址地图上预留 4GB 走廊此刻耗费 0 字节物理内存，摆了多少苹果才按需提交多少页，而且编译器静态算清最多开 N 条走廊。"),
            ("1 条指令增长，1 条指令清空", "每条走廊只配一根滑块（Bump Pointer）：追加元素滑块往前推一格；走出 } 时滑块一键退回原位，无须析构函数。"),
        ],
        takeaways: &[
            "K 零 malloc、零 GC、零析构函数：由编译器静态算出 N 条保留虚拟地址空间的数据栈。",
            "每条数据栈顶最多放 1 个可增长数组 T[>..]，扩容绝不搬家，旧引用永远有效。",
            "离开作用域只需 1 条写指令将指针退回原位，整块百万字节瞬间清空。",
        ],
        terms: &["数据栈", "虚拟内存", "指针碰撞", "析构函数", "可增长列表", "引用"],
        challenge: "把上方 for i in 2..8 改成 for i in 2..20，再运行看看追加更多元素后第 0 号元素是否依然稳稳原地更新。",
        hint: "把循环范围 2..8 改成 2..20（或更大），然后点「运行」。",
        starter: "struct Item { id: i64, weight: f64 }\n\nfn main() {\n    var items: Item[>..] = [];\n    items.push(Item { id: 1, weight: 0.5 });\n    for i in 2..8 {\n        items.push(Item { id: i, weight: 1.0 });\n    }\n    items[0].weight = 99.5; // 扩容永不搬家，0 号位原地修改\n    print(\"共 \", items.len, \" 件，0 号重量 = \", items[0].weight);\n}",
        solution: "struct Item { id: i64, weight: f64 }\n\nfn main() {\n    var items: Item[>..] = [];\n    items.push(Item { id: 1, weight: 0.5 });\n    for i in 2..20 {\n        items.push(Item { id: i, weight: 1.0 });\n    }\n    items[0].weight = 99.5;\n    print(\"共 \", items.len, \" 件，0 号重量 = \", items[0].weight);\n}",
        presets: &[
            Preset {
                label: "只增走廊",
                code: "struct Item { id: i64, weight: f64 }\n\nfn main() {\n    var items: Item[>..] = [];\n    items.push(Item { id: 1, weight: 0.5 });\n    for i in 2..8 {\n        items.push(Item { id: i, weight: 1.0 });\n    }\n    items[0].weight = 99.5; // 扩容永不搬家，0 号位原地修改\n    print(\"共 \", items.len, \" 件，0 号重量 = \", items[0].weight);\n}",
            },
            Preset {
                label: "走出 } 瞬时归零",
                code: "fn main() {\n    print(\"进入临时作用域\");\n    {\n        var temp: i64[>..] = [10, 20, 30];\n        temp.push(40);\n        print(\"临时走廊长度：\", temp.len);\n    }\n    print(\"走出 } ：SP 一步归零，无需逐个 free\");\n}",
            },
        ],
        check: |res| {
            res.ok
                && res.outputs.iter().any(|l| l.contains("共 "))
                && !res.outputs.iter().any(|l| l.contains("共 7 件"))
        },
    },
    // =========================================================================
    // 05 · 为什么 K 比 C++ 快 3.3 倍？内联存储与显式拷贝
    // =========================================================================
    LessonSpec {
        id: "ch05_inline_storage",
        part: "第二篇 · K 语言的灵魂设计",
        num: "05",
        title: "内联存储与显式拷贝",
        short_title: "内联存储与显式拷贝",
        file: "inline.k",
        lead: "存一条包含客户名和两件商品的订单，传统语言满仓库发指针“藏宝图”，CPU 读一趟得来回跑五六次；K 把整张订单压成一整条紧挨着的压缩饼干（内联存储）——官方实测仅占 29 字节、0 次堆分配，比 Rust（153 字节）省下 5 倍空间！",
        notes: &[
            ("4 种体型各安其位", "固定大小（fixed）直接放寄存器/调用栈；变长（variable）紧凑内联在数据栈；可调整大小（resizable）独占数据栈顶；根结构体（root struct）可打包多个可增长表。"),
            ("绝不偷偷拷贝大数组", "写 var c = a 不偷偷复印 100MB；只有明明白白写 copy(a) 才会真的复制出独立副本。"),
        ],
        takeaways: &[
            "内联平铺消除了指针跳转和零碎堆分配，这是 K 综合跑赢地道 C++ 3.3 倍的关键。",
            "大对象默认按引用绑定，需要独立副本必须显式调用 copy()，彻底消灭隐式性能陷阱。",
            "函数返回大对象遵循零拷贝就地构造，直接写进调用方的最终位置。",
        ],
        terms: &["内联存储", "缓存局部性", "varint", "结构体", "引用"],
        challenge: "在上方代码里往 b 再 push(5)，观察显式 copy(a) 之后改 b 完全不影响原数组 a。",
        hint: "在 b.push(4); 下面再加一行 b.push(5);，点「运行」。",
        starter: "fn main() {\n    var a: i64[>..] = [1, 2, 3];\n    var b = copy(a); // 显式拷贝：真正复印出独立副本\n    b.push(4);\n\n    print(\"原数组 a 长度：\", a.len);\n    print(\"副本 b 长度：\", b.len);\n}",
        solution: "fn main() {\n    var a: i64[>..] = [1, 2, 3];\n    var b = copy(a);\n    b.push(4);\n    b.push(5);\n\n    print(\"原数组 a 长度：\", a.len);\n    print(\"副本 b 长度：\", b.len);\n}",
        presets: &[
            Preset {
                label: "显式 copy()",
                code: "fn main() {\n    var a: i64[>..] = [1, 2, 3];\n    var b = copy(a); // 显式拷贝：真正复印出独立副本\n    b.push(4);\n\n    print(\"原数组 a 长度：\", a.len);\n    print(\"副本 b 长度：\", b.len);\n}",
            },
            Preset {
                label: "内联订单卡片",
                code: "struct Order {\n    id: i64,\n    customer: u8[..16],\n    total: f64,\n}\n\nfn main() {\n    let ord = Order { id: 441, customer: \"alice\", total: 59.9 };\n    print(\"订单 #\", ord.id, \" 客户：\", ord.customer, \" ¥\", ord.total);\n}",
            },
        ],
        check: |res| {
            res.ok && res.outputs.iter().any(|l| l.contains("副本 b 长度：5"))
        },
    },
    // =========================================================================
    // 06 · 百变数组家族与零拷贝字符串
    // =========================================================================
    LessonSpec {
        id: "ch06_array_and_string",
        part: "第二篇 · K 语言的灵魂设计",
        num: "06",
        title: "百变数组家族与零拷贝字符串",
        short_title: "7 种数组与切片",
        file: "arrays.k",
        lead: "别拿搬家卡车装三颗草莓！K 按“以后还会不会变长”准备了 7 种收纳盒：看一眼括号里的点点和箭头就懂。而且 K 根本没有单独的 String 类——字符串就是 u8 字节数组，配合 u8[:] 取景框切片，切整本书都是零拷贝！",
        notes: &[
            ("一眼记住 7 种括号", "只有带箭头的 [>..]（只增）和 [>..<]（可增可减）才占数据栈；其余 [4]、[]、[varint]、[..8]、[..] 都是紧凑内联盒子。"),
            ("字符串 = u8 数组，切片 = 取景框", "用 u8[>..] 拼接文字，用 u8[:] 切片框出一段范围，只记“起点 + 长度”，一个字节都不复印。"),
        ],
        takeaways: &[
            "7 种数组把定长、一次定型、固定上限、只增、可伸缩全部明明白白写在类型里。",
            "字符串就是 u8 字节数组，split(...) 切出来的每一段都是零拷贝切片视图。",
            "format(...) 原地把数字和文本直接拼进目标草稿本，不产生中间垃圾字符串。",
        ],
        terms: &["数组", "可增长列表", "切片", "字节", "varint", "索引"],
        challenge: "把上方 split(\"alice,30,paris\", ',') 里再加一个字段（如 ,klang），或改一下 format 里的文字再运行。",
        hint: "把 \"alice,30,paris\" 改成 \"alice,30,paris,klang\"。",
        starter: "import std;\n\nfn main() {\n    var s: u8[>..] = [];\n    s.append(\"hello\");\n    format(s, \", K! 6*7=\", 6 * 7);\n    print(s);\n\n    let parts = split(\"alice,30,paris\", ',');\n    print(\"切出 \", parts.len, \" 段：\");\n    for p in parts {\n        print(\"  - \", p);\n    }\n}",
        solution: "import std;\n\nfn main() {\n    var s: u8[>..] = [];\n    s.append(\"hello\");\n    format(s, \", K! 6*7=\", 6 * 7);\n    print(s);\n\n    let parts = split(\"alice,30,paris,klang\", ',');\n    print(\"切出 \", parts.len, \" 段：\");\n    for p in parts {\n        print(\"  - \", p);\n    }\n}",
        presets: &[
            Preset {
                label: "零拷贝拼切",
                code: "import std;\n\nfn main() {\n    var s: u8[>..] = [];\n    s.append(\"hello\");\n    format(s, \", K! 6*7=\", 6 * 7);\n    print(s);\n\n    let parts = split(\"alice,30,paris\", ',');\n    print(\"切出 \", parts.len, \" 段：\");\n    for p in parts {\n        print(\"  - \", p);\n    }\n}",
            },
            Preset {
                label: "数字切片取景框",
                code: "fn main() {\n    var scores: i64[>..] = [88, 95, 72, 91];\n    let mid = scores[1..3];\n    print(\"切片长度：\", mid.len);\n    for x in mid { print(\"  元素：\", x); }\n}",
            },
        ],
        check: |res| {
            res.ok && res.outputs.iter().any(|l| l.contains("切出 4 段"))
        },
    },
    // =========================================================================
    // 07 · 不用写天书符号的安全网：生命周期与「根」
    // =========================================================================
    LessonSpec {
        id: "ch07_lifetimes_roots",
        part: "第二篇 · K 语言的灵魂设计",
        num: "07",
        title: "不用写天书符号的安全网：生命周期与「根」",
        short_title: "生命周期与「根」",
        file: "roots.k",
        lead: "K 语言压根没有 Rust 式满屏的 <'a> 生命周期标注。它的安全检查只有一条人话铁律：“小纸条（引用或切片）绝对不许比它指着的正主（根变量）活得更久！”编译器在后台悄悄给每张纸条贴上隐形「根」标签并按调用点精准检查。",
        notes: &[
            ("自动追踪「根（Root）」", "调用 longest(outer, inner) 时，编译器悄悄给返回值贴上双根 {outer, inner}——只要其中任意一个马上要死，就不准存进外层长命变量。"),
            ("告别排他借用折磨", "因为线程不共享内存且数组扩容永不搬家，K 允许同时拿着多张指向同一对象的引用，写树和链表轻松得多。"),
        ],
        takeaways: &[
            "核心铁律只有一条：任何引用或切片都不能比它的源头「根」变量活得更久。",
            "编译器自动推导引用根并按调用点单态化检查，无需人类手写 <'a> 标注。",
            "只读权限 const 只能收紧不能偷偷放大，普通参数由编译器按实参自动推导。",
        ],
        terms: &["根", "单态化", "切片", "引用", "作用域", "悬垂指针"],
        challenge: "把上方 a 和 b 改成不同长度的文字（让 longest 挑出另一段），点「运行」并配合左侧互动实验对比安全与拦截两种场景。",
        hint: "比如把 \"outer\" 改成 \"longer_outer_text\"，再点「运行」。",
        starter: "fn longest(a: u8[:], b: u8[:]) -> u8[:] {\n    if a.len >= b.len { return a; }\n    return b;\n}\n\nfn main() {\n    let a = \"outer\";\n    let b = \"inner text\";\n    let win = longest(a, b); // 无需写任何 'a 标注！\n    print(\"更长的一段：\", win);\n}",
        solution: "fn longest(a: u8[:], b: u8[:]) -> u8[:] {\n    if a.len >= b.len { return a; }\n    return b;\n}\n\nfn main() {\n    let a = \"outer_long_text\";\n    let b = \"short\";\n    let win = longest(a, b);\n    print(\"更长的一段：\", win);\n}",
        presets: &[Preset {
            label: "无 'a 标注的 longest",
            code: "fn longest(a: u8[:], b: u8[:]) -> u8[:] {\n    if a.len >= b.len { return a; }\n    return b;\n}\n\nfn main() {\n    let a = \"outer\";\n    let b = \"inner text\";\n    let win = longest(a, b); // 无需写任何 'a 标注！\n    print(\"更长的一段：\", win);\n}",
        }],
        check: |res| {
            res.ok && !res.outputs.iter().any(|l| l == "更长的一段：inner text")
        },
    },
    // =========================================================================
    // 08 · 轻松写你的第一个 .k 程序（日常语法精讲）
    // =========================================================================
    LessonSpec {
        id: "ch08_syntax_control",
        part: "第三篇 · 日常语法与数据结构",
        num: "08",
        title: "日常语法积木：guard、defer 与非负取模",
        short_title: "日常语法积木",
        file: "syntax.k",
        lead: "K 没有繁重的类与继承，看懂这几块清爽积木就能读懂 80% 的真实代码：表达式 if/match、门口保安 guard 拉平嵌套、下班必扫 defer 替代隐式析构、原生多返回值，以及永远非负的欧几里得取模 %。",
        notes: &[
            ("guard 保安 + defer 下班必扫", "guard ok else { return; } 在函数开头拦下非法输入；打开资源后紧跟 defer close();，无论从哪条路离开都会按后进先出自动收尾。"),
            ("欧几里得取模：-7 % 3 == 2", "C / Java 里负数取模会算出 -1 导致数组下标崩溃；K 保证余数恒非负，既防 Bug 又帮编译器省掉越界检查。"),
        ],
        takeaways: &[
            "没有类与继承，自由函数配合点号调用语法糖（UFCS），写起来极其干净。",
            "用 guard 拉平深层嵌套，用 defer / errdefer 确定性清理文件、窗口等外部资源。",
            "多返回值 (val, ok) 轻量直白，非负取模 % 彻底告别负数索引越界。",
        ],
        terms: &["guard", "defer", "表达式", "match", "点号调用", "欧几里得取模", "返回值"],
        challenge: "试试把上方 divide(17, 5) 的除数改成 0（或改成其他数字）再运行，观察多返回值 ok 与 guard 如何优雅兜底。",
        hint: "把 divide(17, 5) 改成 divide(17, 0) 或 divide(42, 6)。",
        starter: "fn divide(a: i64, b: i64) -> i64, bool {\n    guard b != 0 else { return 0, false; }\n    return a / b, true;\n}\n\nfn main() {\n    defer print(\"[defer] 离开 main 自动收尾！\");\n    let q, ok = divide(17, 5);\n    if ok { print(\"17 / 5 = \", q); } else { print(\"除数不能为 0\"); }\n    print(\"欧几里得取模 (-7) % 3 = \", (-7) % 3);\n}",
        solution: "fn divide(a: i64, b: i64) -> i64, bool {\n    guard b != 0 else { return 0, false; }\n    return a / b, true;\n}\n\nfn main() {\n    defer print(\"[defer] 离开 main 自动收尾！\");\n    let q, ok = divide(17, 0);\n    if ok { print(\"17 / 0 = \", q); } else { print(\"除数不能为 0\"); }\n    print(\"欧几里得取模 (-7) % 3 = \", (-7) % 3);\n}",
        presets: &[
            Preset {
                label: "guard + defer + %",
                code: "fn divide(a: i64, b: i64) -> i64, bool {\n    guard b != 0 else { return 0, false; }\n    return a / b, true;\n}\n\nfn main() {\n    defer print(\"[defer] 离开 main 自动收尾！\");\n    let q, ok = divide(17, 5);\n    if ok { print(\"17 / 5 = \", q); } else { print(\"除数不能为 0\"); }\n    print(\"欧几里得取模 (-7) % 3 = \", (-7) % 3);\n}",
            },
            Preset {
                label: "match 表达式",
                code: "fn main() {\n    let hp = 35;\n    let state = match hp {\n        0     => \"阵亡\",\n        1..50 => \"危险\",\n        _     => \"健康\",\n    };\n    print(\"血量 \", hp, \" -> \", state);\n}",
            },
        ],
        check: |res| {
            res.ok && !res.outputs.iter().any(|l| l == "17 / 5 = 3")
        },
    },
    // =========================================================================
    // 09 · 变魔术的双尺寸枚举与 4 字节相对引用
    // =========================================================================
    LessonSpec {
        id: "ch09_enums_and_links",
        part: "第三篇 · 日常语法与数据结构",
        num: "09",
        title: "双尺寸枚举与 4 字节相对引用",
        short_title: "双尺寸枚举与相对引用",
        file: "enums.k",
        lead: "存 100 万个只占 1 字节的点（Dot），传统语言却被迫全都发 17 字节的大纸箱，94% 全是空空气！K 独创固定模式 Shape 与可变模式 Shape.. 双尺寸枚举，内存立省 4 倍；再把 8 字节绝对地址换成 4 字节相对偏移，链接直接砍半还能直接写盘。",
        notes: &[
            ("固定 Shape vs 可变 Shape..", "固定模式按最大变体统一占位，可下标访问、可改写变体；末尾加两点的可变模式 Shape.. 按真实大小紧贴排列，极省内存且允许借用内部字段修改。"),
            ("4 字节相对偏移 + .=", "不存绝对经纬度，只存“往前数第几字节”（偏移 0 直接代表空 ?，零额外空间）；写 cur = x 改内容，写 cur .= x 换纸条指向。"),
        ],
        takeaways: &[
            "可变模式枚举 T.. 按实际变体尺寸紧贴排列，比传统定长枚举节省高达 4 倍内存。",
            "相对引用 T&<u32> 只占 4 字节且位置无关，整棵树搬到硬盘再读回所有链接依然精准。",
            "可空引用 ? 强制经 if / guard 窄化判断后才可使用，彻底杜绝空指针崩溃。",
        ],
        terms: &["双尺寸枚举", "枚举", "相对引用", "match", "空值"],
        challenge: "把上方图形改成 Shape.Circle { r: 10.0 } 或 Shape.Rect { w: 4.0, h: 6.0 }（也可以在左侧互动实验里直接切），看看面积计算变化。",
        hint: "修改 let s: Shape = ...; 里的半径或换成 Shape.Rect { w: 4.0, h: 6.0 }。",
        starter: "enum Shape {\n    Circle { r: f64 },\n    Rect { w: f64, h: f64 },\n    Dot,\n}\n\nfn area(s: Shape) -> f64 {\n    match s {\n        Circle c => 3.14 * c.r * c.r,\n        Rect r   => r.w * r.h,\n        Dot      => 0.0,\n    }\n}\n\nfn main() {\n    let s: Shape = Shape.Circle { r: 5.0 };\n    print(\"图形面积 = \", area(s));\n}",
        solution: "enum Shape {\n    Circle { r: f64 },\n    Rect { w: f64, h: f64 },\n    Dot,\n}\n\nfn area(s: Shape) -> f64 {\n    match s {\n        Circle c => 3.14 * c.r * c.r,\n        Rect r   => r.w * r.h,\n        Dot      => 0.0,\n    }\n}\n\nfn main() {\n    let s: Shape = Shape.Rect { w: 4.0, h: 6.0 };\n    print(\"图形面积 = \", area(s));\n}",
        presets: &[Preset {
            label: "图形枚举与面积",
            code: "enum Shape {\n    Circle { r: f64 },\n    Rect { w: f64, h: f64 },\n    Dot,\n}\n\nfn area(s: Shape) -> f64 {\n    match s {\n        Circle c => 3.14 * c.r * c.r,\n        Rect r   => r.w * r.h,\n        Dot      => 0.0,\n    }\n}\n\nfn main() {\n    let s: Shape = Shape.Circle { r: 5.0 };\n    print(\"图形面积 = \", area(s));\n}",
        }],
        check: |res| {
            res.ok && !res.outputs.iter().any(|l| l == "图形面积 = 78.5")
        },
    },
    // =========================================================================
    // 10 · 储物柜复用池（Pool）与“直达电梯报错”
    // =========================================================================
    LessonSpec {
        id: "ch10_pools_and_errors",
        part: "第三篇 · 日常语法与数据结构",
        num: "10",
        title: "储物柜复用池与“直达电梯报错”",
        short_title: "对象池与跨层返回",
        file: "elevator.k",
        lead: "两个工程高频痛点：如果数据像游戏怪物或缓存一样不按大括号顺序销毁，用储物柜池 slot_pool 复用槽位；如果八层函数嵌套在最底层出错，用 return E from 外层函数 坐直达电梯一步送到前台，中间七层干干净净！",
        notes: &[
            ("slot_pool 永不触发野指针", "调 free(0) 并不退还底层内存，只把 0 号柜记进空闲表供下次覆写复用——所有格子始终是合法类型，100% 内存安全。"),
            ("零异常表的直达电梯", "return ... from load 由编译器静态验证外层必有 load；底层只用 1 字节隐藏标志位逐层退回数据栈，没有 C++/Java 沉重的异常展开表。"),
        ],
        takeaways: &[
            "非嵌套生命周期（缓存、图节点、实体）用 slot_pool / slice_pool 配合空闲表安全复用。",
            "return E from f 让深层报错直达外层，中间函数无需挂满 Result 和 ?。",
            "编译期静态检查外层目标必存在，绝不会出现“异常没人接导致崩溃”。",
        ],
        terms: &["对象池", "跨层返回", "guard", "返回值", "数据栈"],
        challenge: "把上方测试输入里的坏数据 \"坏行无逗号\" 修成 \"周小川,88\"（或故意制造新错误），运行体验直达电梯如何瞬间返回！",
        hint: "把 load(\"林晓,92\\n坏行无逗号\") 改成 load(\"林晓,92\\n周小川,88\")。",
        starter: "import std;\n\nfn parse_age(line: u8[:]) -> i64 {\n    let pos = find(line, \",\");\n    guard pos >= 0 else {\n        return 0, \"格式错：缺少逗号\" from load; // 直达外层 load！\n    }\n    let _, age_txt, _ = split_once(line, ',');\n    let n, ok = parse_int(trim(age_txt));\n    guard ok else { return 0, \"年龄不是数字\" from load; }\n    return n;\n}\n\nfn load(text: u8[:]) -> i64, u8[] {\n    var sum = 0;\n    each_split(text, '\\n') {\n        if trim(it).len > 0 { sum += parse_age(it); }\n    };\n    return sum, \"\";\n}\n\nfn main() {\n    let sum, err = load(\"林晓,92\\n坏行无逗号\");\n    if err.len > 0 { print(\"直达拦截：\", err); } else { print(\"总分：\", sum); }\n}",
        solution: "import std;\n\nfn parse_age(line: u8[:]) -> i64 {\n    let pos = find(line, \",\");\n    guard pos >= 0 else {\n        return 0, \"格式错：缺少逗号\" from load;\n    }\n    let _, age_txt, _ = split_once(line, ',');\n    let n, ok = parse_int(trim(age_txt));\n    guard ok else { return 0, \"年龄不是数字\" from load; }\n    return n;\n}\n\nfn load(text: u8[:]) -> i64, u8[] {\n    var sum = 0;\n    each_split(text, '\\n') {\n        if trim(it).len > 0 { sum += parse_age(it); }\n    };\n    return sum, \"\";\n}\n\nfn main() {\n    let sum, err = load(\"林晓,92\\n周小川,88\");\n    if err.len > 0 { print(\"直达拦截：\", err); } else { print(\"总分：\", sum); }\n}",
        presets: &[
            Preset {
                label: "直达电梯报错",
                code: "import std;\n\nfn parse_age(line: u8[:]) -> i64 {\n    let pos = find(line, \",\");\n    guard pos >= 0 else {\n        return 0, \"格式错：缺少逗号\" from load; // 直达外层 load！\n    }\n    let _, age_txt, _ = split_once(line, ',');\n    let n, ok = parse_int(trim(age_txt));\n    guard ok else { return 0, \"年龄不是数字\" from load; }\n    return n;\n}\n\nfn load(text: u8[:]) -> i64, u8[] {\n    var sum = 0;\n    each_split(text, '\\n') {\n        if trim(it).len > 0 { sum += parse_age(it); }\n    };\n    return sum, \"\";\n}\n\nfn main() {\n    let sum, err = load(\"林晓,92\\n坏行无逗号\");\n    if err.len > 0 { print(\"直达拦截：\", err); } else { print(\"总分：\", sum); }\n}",
            },
            Preset {
                label: "正常全量通过",
                code: "import std;\n\nfn parse_age(line: u8[:]) -> i64 {\n    let pos = find(line, \",\");\n    guard pos >= 0 else { return 0, \"格式错：缺少逗号\" from load; }\n    let _, age_txt, _ = split_once(line, ',');\n    let n, ok = parse_int(trim(age_txt));\n    guard ok else { return 0, \"年龄不是数字\" from load; }\n    return n;\n}\n\nfn load(text: u8[:]) -> i64, u8[] {\n    var sum = 0;\n    each_split(text, '\\n') {\n        if trim(it).len > 0 { sum += parse_age(it); }\n    };\n    return sum, \"\";\n}\n\nfn main() {\n    let sum, err = load(\"林晓,92\\n周小川,88\");\n    if err.len > 0 { print(\"直达拦截：\", err); } else { print(\"总分：\", sum); }\n}",
            },
        ],
        check: |res| res.ok && res.outputs.iter().any(|l| l.contains("总分：")),
    },
    // =========================================================================
    // 11 · 编译期会消失的魔法：泛型、尾随块与递归
    // =========================================================================
    LessonSpec {
        id: "ch11_generics_recursion",
        part: "第三篇 · 日常语法与数据结构",
        num: "11",
        title: "泛型、尾随代码块与显式递归",
        short_title: "泛型、尾随块与递归",
        file: "generics.k",
        lead: "K 的泛型像饼干模具：编译期按实际类型啪啪印出专属函数，上线后模具直接消失、零运行损耗。尾随代码块 filter / map / fold 更是会被直接内联成手写 for 循环，既清爽又快。",
        notes: &[
            ("零开销尾随代码块", "xs.filter() { it % 2 == 0 } 的结果直接原地写进目标变量，连中间垃圾数组都不产生。"),
            ("为什么递归要标 recursive fn？", "编译器必须静态算清要开 N 条数据栈，递归不能每层私开新走廊；标准工程套路是外层入口建好所有表，把轻量引用打包成 Ctx& 传进递归。"),
        ],
        takeaways: &[
            "泛型函数与尾随块（filter/map/fold/sort）在编译期全部单态化并内联，零抽象开销。",
            "递归必须显式标记 recursive fn，且不能跨递归调用持有新开的可增长数组。",
            "外层建表 + 传 Ctx& 引用进递归，让复杂树/编译器遍历清晰又能在退出时一键清空。",
        ],
        terms: &["泛型", "单态化", "尾随块", "递归", "数据栈"],
        challenge: "把上方的 filter 条件改成挑出奇数（it % 2 == 1）或挑出大于 3 的数，点「运行」看结果联动变化。",
        hint: "把 it % 2 == 0 改成 it % 2 == 1 或 it > 3。",
        starter: "import std;\n\nfn main() {\n    var xs: i64[>..] = [1, 2, 3, 4, 5, 6];\n    let evens = xs.filter() { it % 2 == 0 };\n    let squares = evens.map() { it * it };\n    let sum = fold(squares, 0) { acc, x => acc + x };\n\n    print(\"筛选结果：\", evens);\n    print(\"平方后：\", squares);\n    print(\"累计求和：\", sum);\n}",
        solution: "import std;\n\nfn main() {\n    var xs: i64[>..] = [1, 2, 3, 4, 5, 6];\n    let evens = xs.filter() { it % 2 == 1 };\n    let squares = evens.map() { it * it };\n    let sum = fold(squares, 0) { acc, x => acc + x };\n\n    print(\"筛选结果：\", evens);\n    print(\"平方后：\", squares);\n    print(\"累计求和：\", sum);\n}",
        presets: &[
            Preset {
                label: "filter / map / fold",
                code: "import std;\n\nfn main() {\n    var xs: i64[>..] = [1, 2, 3, 4, 5, 6];\n    let evens = xs.filter() { it % 2 == 0 };\n    let squares = evens.map() { it * it };\n    let sum = fold(squares, 0) { acc, x => acc + x };\n\n    print(\"筛选结果：\", evens);\n    print(\"平方后：\", squares);\n    print(\"累计求和：\", sum);\n}",
            },
            Preset {
                label: "sort 自定义排序",
                code: "import std;\n\nfn main() {\n    var nums: i64[>..] = [42, 7, 99, 18, 63];\n    sort(nums) { a, b => a > b };\n    print(\"从大到小：\", nums);\n}",
            },
        ],
        check: |res| {
            res.ok && !res.outputs.iter().any(|l| l == "累计求和：56")
        },
    },
    // =========================================================================
    // 12 · 零锁并发线程、零成本存盘与 C 互调
    // =========================================================================
    LessonSpec {
        id: "ch12_threads_bytes_c",
        part: "第四篇 · 并发、编译器与工程",
        num: "12",
        title: "零锁线程、零成本存盘与 C 互调",
        short_title: "线程、存盘与 C 互调",
        file: "interop.k",
        lead: "系统工程里最头疼的三座大山——多线程加锁死锁、复杂数据序列化存盘、复用海量 C/AI 生态库——K 语言全部用极其干净的底层设计化繁为简。",
        notes: &[
            ("零锁线程 thread_fn", "每个工作线程都是独立小世界（独立数据栈与全局副本），只靠类型化传送带 qput / qget 传递不含引用的扁平连续值，彻底无需加锁。"),
            ("整盒存盘 + 零损耗 C FFI", "内联布局 + 4 字节相对偏移位置无关，直接 to_bytes() 存盘、from_bytes() 校验后零解析秒读；extern fn / export fn 零胶水双向对接 C ABI。"),
        ],
        takeaways: &[
            "thread_fn 线程间彻底不共享内存，仅用类型化消息队列传递扁平连续值，根治死锁。",
            "to_bytes / from_bytes 省去 JSON/Protobuf 解析器，并在读盘时自动校验偏移量防篡改。",
            "通过 extern fn 和 export fn 与 C/C++、CUDA、ONNX 等底层库零成本双向互调。",
        ],
        terms: &["零锁线程", "零成本存盘", "FFI", "相对引用", "进程与线程"],
        challenge: "往上方工作队列里再塞入一个大数字（比如 123456），运行看看工作流水线如何批量算出位数并传回结果。",
        hint: "在 jobs 里多加一个数字，例如 [7, 42, 1024, 123456]。",
        starter: "struct Result { n: i64, digits: i64 }\n\nfn count_digits(v: i64) -> i64 {\n    var x = if v < 0 { -v } else { v };\n    if x == 0 { return 1; }\n    var c = 0;\n    while x > 0 { x = x / 10; c += 1; }\n    return c;\n}\n\nfn main() {\n    let jobs = [7, 42, 1024];\n    var results: Result[>..] = [];\n    for n in jobs {\n        results.push(Result { n: n, digits: count_digits(n) });\n    }\n    for r in results {\n        print(\"Job \", r.n, \" -> \", r.digits, \" 位数\");\n    }\n}",
        solution: "struct Result { n: i64, digits: i64 }\n\nfn count_digits(v: i64) -> i64 {\n    var x = if v < 0 { -v } else { v };\n    if x == 0 { return 1; }\n    var c = 0;\n    while x > 0 { x = x / 10; c += 1; }\n    return c;\n}\n\nfn main() {\n    let jobs = [7, 42, 1024, 123456];\n    var results: Result[>..] = [];\n    for n in jobs {\n        results.push(Result { n: n, digits: count_digits(n) });\n    }\n    for r in results {\n        print(\"Job \", r.n, \" -> \", r.digits, \" 位数\");\n    }\n}",
        presets: &[Preset {
            label: "扁平包裹流水线",
            code: "struct Result { n: i64, digits: i64 }\n\nfn count_digits(v: i64) -> i64 {\n    var x = if v < 0 { -v } else { v };\n    if x == 0 { return 1; }\n    var c = 0;\n    while x > 0 { x = x / 10; c += 1; }\n    return c;\n}\n\nfn main() {\n    let jobs = [7, 42, 1024];\n    var results: Result[>..] = [];\n    for n in jobs {\n        results.push(Result { n: n, digits: count_digits(n) });\n    }\n    for r in results {\n        print(\"Job \", r.n, \" -> \", r.digits, \" 位数\");\n    }\n}",
        }],
        check: |res| res.ok && res.outputs.len() >= 4,
    },
    // =========================================================================
    // 13 · 揭秘 K 编译器 7 站流水线与三条执行路径
    // =========================================================================
    LessonSpec {
        id: "ch13_compiler_pipeline",
        part: "第四篇 · 并发、编译器与工程",
        num: "13",
        title: "编译器 7 站流水线与三条执行路径",
        short_title: "编译器 7 站流水线",
        file: "pipeline.k",
        lead: "一行 .k 代码敲下去，在编译器肚子里究竟经历了什么？进入「互动实验」点开 7 站流水线逐站查看它的真实分工，以及 K 为什么选择先输出干净的 C 代码，瞬间打通 Native、WASI WebAssembly 和内置 TinyCC 三条执行路径。",
        notes: &[
            ("第 5 站 BCE：安全与极速兼得", "越界检查消除（BCE）根据循环范围、assert 和非负 % 在数学上证明索引必合法，把热点循环里的越界检查全删掉，直接追平手写 C。"),
            ("为什么输出 C 代码？", "站在 GCC / Clang 五十年芯片向量化优化的肩膀上，同一套前端检查器无缝覆盖本机原生、WASI 沙箱和零配置秒跑的内置 TinyCC。"),
        ],
        takeaways: &[
            "7 站依次为：词法语法解析 → 名称消解 → 类型/根检查与特化 → 优化 → 越界检查消除(BCE) → C 代码生成 → 执行。",
            "BCE 能在 100% 保证内存安全的前提下，把热点循环里多余的越界检查彻底消除。",
            "运行 k check --stats --bce-lines 可亲眼查看编译器帮你消除了多少处越界检查。",
        ],
        terms: &["编译器", "BCE", "编译期", "单态化", "欧几里得取模"],
        challenge: "把上方热点循环里的数组元素多加几个数，运行体验清晰范围循环（正是 BCE 最擅长消除边界检查的写法）。",
        hint: "给 xs 多加几个数字，比如 [10, 20, 30, 40, 50, 60]。",
        starter: "fn main() {\n    let xs = [10, 20, 30, 40];\n    var total = 0;\n    for i in 0..xs.len {\n        total += xs[i]; // 0..xs.len 由 BCE 数学证明 0 越界风险\n    }\n    print(\"热点循环求和（0 次越界检查）：\", total);\n}",
        solution: "fn main() {\n    let xs = [10, 20, 30, 40, 50, 60];\n    var total = 0;\n    for i in 0..xs.len {\n        total += xs[i];\n    }\n    print(\"热点循环求和（0 次越界检查）：\", total);\n}",
        presets: &[Preset {
            label: "BCE 热点循环",
            code: "fn main() {\n    let xs = [10, 20, 30, 40];\n    var total = 0;\n    for i in 0..xs.len {\n        total += xs[i]; // 0..xs.len 由 BCE 数学证明 0 越界风险\n    }\n    print(\"热点循环求和（0 次越界检查）：\", total);\n}",
        }],
        check: |res| {
            res.ok && !res.outputs.iter().any(|l| l.ends_with("100"))
        },
    },
    // =========================================================================
    // 14 · 面向 AI 基础设施：异步任务帧、LSP 与 Cordis
    // =========================================================================
    LessonSpec {
        id: "ch14_async_lsp_cordis",
        part: "第四篇 · 并发、编译器与工程",
        num: "14",
        title: "异步任务帧、LSP 语言服务与 Cordis",
        short_title: "异步、LSP 与 Cordis",
        file: "ai_infra.k",
        lead: "当 K 用来构建云端 AI 推理网关、高刷桌面客户端和实时编辑器时，背后有三大工程武装：给异步协程夹书签的「任务帧」、与 CLI 共用核心的「LSP 语言服务」、以及默认零侵入的可选微内核「Cordis」。",
        notes: &[
            ("任务帧 + 可插拔调度器", "async fn 在 await 挂起时，编译器把跨挂起点存活的变量打包进任务帧，并照样做引用根检查；调度器在裸机内核与云端网关间自由插拔。"),
            ("同源 LSP + 纯净 Cordis 边界", "编辑器与 k CLI 共享同一套解析与检查核心，通过 SourceProvider 覆盖未保存文本；Cordis 默认关闭零符号污染，按需通过薄 SPI 挂载外部推理运行时。"),
        ],
        takeaways: &[
            "任务帧让高并发异步协程同时拥有零 GC 停顿与编译期引用安全保障。",
            "LSP 复用同一语义前端，支持未保存覆盖、离线包解析与过期分析自动取消。",
            "Cordis 是默认关闭的可选微内核扩展，受信任组件进程内直跑，第三方插件走 WASI 隔离。",
        ],
        terms: &["任务帧", "协程", "LSP", "Cordis", "根"],
        challenge: "往上方的请求路由模拟里把 tokens 改大或增加一条新推理请求，点「运行」观察任务帧分批调度。",
        hint: "把 requests 数组里再加一个 token 数量，比如 [128, 512, 256, 1024]。",
        starter: "fn main() {\n    let requests = [128, 512, 256];\n    var total_tokens = 0;\n    for tok, id in requests {\n        total_tokens += tok;\n        print(\"任务帧 #\", id + 1, \" 恢复完成：\", tok, \" tokens\");\n    }\n    print(\"本批合计吞吐：\", total_tokens, \" tokens\");\n}",
        solution: "fn main() {\n    let requests = [128, 512, 256, 1024];\n    var total_tokens = 0;\n    for tok, id in requests {\n        total_tokens += tok;\n        print(\"任务帧 #\", id + 1, \" 恢复完成：\", tok, \" tokens\");\n    }\n    print(\"本批合计吞吐：\", total_tokens, \" tokens\");\n}",
        presets: &[Preset {
            label: "任务帧批次调度",
            code: "fn main() {\n    let requests = [128, 512, 256];\n    var total_tokens = 0;\n    for tok, id in requests {\n        total_tokens += tok;\n        print(\"任务帧 #\", id + 1, \" 恢复完成：\", tok, \" tokens\");\n    }\n    print(\"本批合计吞吐：\", total_tokens, \" tokens\");\n}",
        }],
        check: |res| res.ok && res.outputs.len() >= 5,
    },
    // =========================================================================
    // 15 · 看透 K 的 6 条真实局限与综合实战（不含口试 15 问）
    // =========================================================================
    LessonSpec {
        id: "ch15_tradeoffs_capstone",
        part: "第四篇 · 并发、编译器与工程",
        num: "15",
        title: "看透 K 的 6 条真实取舍与综合实战",
        short_title: "6 条取舍与综合实战",
        file: "gradebook.k",
        lead: "工程世界没有免费的午餐。为了换取零 GC、无堆分配器、3.3 倍速度优势和免生命周期标注，K 主动做出了 6 条极其清醒的设计取舍。在「互动取舍看板」里逐条查看底层原因与官方解法，再用右边的综合成绩单程序完成收官实战。",
        notes: &[
            ("用对工具，扬长避短", "非嵌套生命周期交给 slot_pool，递归建表外提打包 Ctx&，变长紧凑数组需要随机查时配 4 字节相对引用索引。"),
            ("收官实战：班级成绩单分析", "右边整合了本书一路学来的多行文本、结构体、可增长数据栈、尾随块排序与格式化输出。"),
        ],
        takeaways: &[
            "真正掌握一门语言，既要知道它的独门优势，也要清楚它的边界与对应工程解法。",
            "全程序编译换来了数据栈计数、按根单态化和跨层返回校验；对外扩展通过 export fn 或 WASI 边界完成。",
            "合上教程时，从后厨储物柜到 7 站编译流水线，你已经打通了完整的系统编程底层地图。",
        ],
        terms: &["数据栈", "对象池", "双尺寸枚举", "相对引用", "递归", "FFI"],
        challenge: "在上方 raw 文本里加上第 5 位同学 赵明, 100，运行程序算出 5 位同学的新排名与平均分！",
        hint: "在 苏晴, 96 下一行加入 赵明, 100，然后点击「运行」。",
        starter: "import std;\n\nstruct Student { name: u8[..24], score: i64 }\n\nfn main() {\n    let raw = \"\"\"\n        林晓, 92\n        陈默, 78\n        周小川, 58\n        苏晴, 96\n        \"\"\";\n    var list: Student[>..] = [];\n    each_split(raw, '\\n') {\n        let ln = trim(it);\n        if ln.len > 0 {\n            let n, s, ok1 = split_once(ln, ',');\n            let sc, ok2 = parse_int(trim(s));\n            if ok1 && ok2 { list.push(Student { name: trim(n), score: sc }); }\n        }\n    };\n    sort(list) { a, b => a.score > b.score };\n    var total = 0;\n    for st, i in list {\n        total += st.score;\n        print(\"第 \", i + 1, \" 名：\", st.name, \"  \", st.score, \" 分\");\n    }\n    var out: u8[>..] = [];\n    format(out, \"共 \", list.len, \" 人 · 平均 \");\n    format_flt(out, (total as f64) / list.len, 1);\n    print(out);\n}",
        solution: "import std;\n\nstruct Student { name: u8[..24], score: i64 }\n\nfn main() {\n    let raw = \"\"\"\n        林晓, 92\n        陈默, 78\n        周小川, 58\n        苏晴, 96\n        赵明, 100\n        \"\"\";\n    var list: Student[>..] = [];\n    each_split(raw, '\\n') {\n        let ln = trim(it);\n        if ln.len > 0 {\n            let n, s, ok1 = split_once(ln, ',');\n            let sc, ok2 = parse_int(trim(s));\n            if ok1 && ok2 { list.push(Student { name: trim(n), score: sc }); }\n        }\n    };\n    sort(list) { a, b => a.score > b.score };\n    var total = 0;\n    for st, i in list {\n        total += st.score;\n        print(\"第 \", i + 1, \" 名：\", st.name, \"  \", st.score, \" 分\");\n    }\n    var out: u8[>..] = [];\n    format(out, \"共 \", list.len, \" 人 · 平均 \");\n    format_flt(out, (total as f64) / list.len, 1);\n    print(out);\n}",
        presets: &[Preset {
            label: "成绩单综合实战",
            code: "import std;\n\nstruct Student { name: u8[..24], score: i64 }\n\nfn main() {\n    let raw = \"\"\"\n        林晓, 92\n        陈默, 78\n        周小川, 58\n        苏晴, 96\n        \"\"\";\n    var list: Student[>..] = [];\n    each_split(raw, '\\n') {\n        let ln = trim(it);\n        if ln.len > 0 {\n            let n, s, ok1 = split_once(ln, ',');\n            let sc, ok2 = parse_int(trim(s));\n            if ok1 && ok2 { list.push(Student { name: trim(n), score: sc }); }\n        }\n    };\n    sort(list) { a, b => a.score > b.score };\n    var total = 0;\n    for st, i in list {\n        total += st.score;\n        print(\"第 \", i + 1, \" 名：\", st.name, \"  \", st.score, \" 分\");\n    }\n    var out: u8[>..] = [];\n    format(out, \"共 \", list.len, \" 人 · 平均 \");\n    format_flt(out, (total as f64) / list.len, 1);\n    print(out);\n}",
        }],
        check: |res| res.ok && res.outputs.iter().any(|l| l.contains("共 5 人")),
    },
];
