//! Complete, unabridged, zero-jargon structured reading content for all 16 chapters (00–15).
//!
//! Preserves every everyday story, numbered explanation, comparison table, and beginner tip
//! from the full K Language guide — written in relaxed, conversational Chinese with zero
//! interview/exam framing.

use crate::visuals::FigureId;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StepBadge {
    Story,
    Concept,
    Compare,
    Lab,
    Practice,
}

impl StepBadge {
    pub fn label(self) -> &'static str {
        match self {
            Self::Story => "故事图解",
            Self::Concept => "原理图解",
            Self::Compare => "图表对比",
            Self::Lab => "互动实验",
            Self::Practice => "实操小结",
        }
    }
}

/// Bespoke anime/picture-book illustration woven directly into a progressive chapter step.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ArtSpec {
    pub slug: &'static str,
    pub title: &'static str,
    pub caption: &'static str,
}

/// One progressive illustrated step inside a chapter.
#[derive(Clone, Copy)]
pub struct BookStep {
    pub short_label: &'static str,
    pub badge: StepBadge,
    pub art: Option<ArtSpec>,
    pub figure: Option<FigureId>,
    pub embed_stage: bool,
    pub block_start: usize,
    pub block_end: usize,
    pub show_summary: bool,
}

#[derive(Clone, Copy)]
pub enum BookBlock {
    /// Warm everyday-life opening story that builds intuition before introducing terms.
    Story {
        title: &'static str,
        paragraphs: &'static [&'static str],
        bullets: &'static [(&'static str, &'static str)],
    },
    /// Clear numbered concept section with conversational prose and optional bullet breakdowns.
    Section {
        heading: &'static str,
        paragraphs: &'static [&'static str],
        bullets: &'static [(&'static str, &'static str)],
    },
    /// Clean hairline side-by-side comparison table.
    Table {
        caption: &'static str,
        headers: &'static [&'static str],
        rows: &'static [&'static [&'static str]],
    },
    /// Gentle callout box for beginner FAQs, safety rules, or key "aha!" moments.
    Callout {
        title: &'static str,
        body: &'static str,
    },
    /// Annotated code snippet that can be loaded directly into the compact right terminal.
    CodeSample {
        title: &'static str,
        caption: &'static str,
        code: &'static str,
    },
}

pub fn chapter_blocks(idx: usize) -> &'static [BookBlock] {
    match idx {
        0 => CH00,
        1 => CH01,
        2 => CH02,
        3 => CH03,
        4 => CH04,
        5 => CH05,
        6 => CH06,
        7 => CH07,
        8 => CH08,
        9 => CH09,
        10 => CH10,
        11 => CH11,
        12 => CH12,
        13 => CH13,
        14 => CH14,
        _ => CH15,
    }
}

// ===========================================================================
// 00 · 前言：写给零基础的你
// ===========================================================================
const CH00: &[BookBlock] = &[
    BookBlock::Story {
        title: "为什么会有这套零基础教程？",
        paragraphs: &[
            "大多数编程语言教材都有一个通病：翻开第一页就假定你已经学过 C++、写过 Rust、懂操作系统，动不动就甩出“堆分配”“单态化”“悬垂指针”“欧几里得取模”一大堆天书名词。零基础的同学看两页就会怀疑自己：“我是不是太笨了？”",
            "你绝对不是笨，只是书没说人话！计算机底层和 K 语言的设计，本质上全都是极其朴素的生活智慧——比如“在空走廊摆苹果”“给储物柜贴门牌号”“写字楼物业管权限”。",
        ],
        bullets: &[],
    },
    BookBlock::Section {
        heading: "这套教程的三个原则",
        paragraphs: &["我们把整套学习过程拆成 16 个轻松的小章节，每一章都坚持同样的节奏："],
        bullets: &[
            ("先讲生活故事，再亮专业名词", "绝不让你死记硬背任何概念，每一步都配一张定制图解与 30 秒看懂的生活类比，再加上穿插其中的可操作互动实验。"),
            ("每个专业名词都配「名词翻译器」", "遇到任何看不懂的词，直接点右侧底部的「本章名词」标签或顶部「词典」，立刻弹出大白话解释和生活例子。"),
            ("100% 对齐真实的 K 语言（.k）", "这里每一行代码、每一个性能数字和底层原理都来自真实的 K 编译器，右边小终端里可以随时修改、运行、单步看变化。"),
        ],
    },
    BookBlock::Table {
        caption: "全书 4 篇学习地图（循序渐进，零基础友好）",
        headers: &["阶段", "章节", "学完你能轻松搞懂什么"],
        rows: &[
            &["第一篇 · 打通地基", "第 01–03 章", "彻底明白 CPU、内存、栈与堆、GC、内核态/用户态、进程/线程/协程——以后听技术讨论不再发懵。"],
            &["第二篇 · K 语言灵魂", "第 04–07 章", "吃透 K 最独特的四大绝技：永不搬家的数据栈、省 5 倍内存的内联存储、7 种数组家族、免标注生命周期。"],
            &["第三篇 · 语法与实战", "第 08–11 章", "看懂并写出地道 .k 代码：guard/defer、双尺寸枚举、4 字节相对引用、对象池、直达报错、泛型与递归。"],
            &["第四篇 · 底层与工程", "第 12–15 章", "看懂零锁线程、零成本存盘、C 互调、编译器 7 站流水线、异步任务帧 / LSP / Cordis，以及 6 条真实取舍。"],
        ],
    },
    BookBlock::Callout {
        title: "给新手的小建议",
        body: "泡一杯喜欢的饮料，放轻松。不用一次记住所有名词——先试着把右边小终端里的文字改成你自己的名字，点一下「运行」，感受电脑听懂你指令的那一瞬间！",
    },
];

// ===========================================================================
// 01 · 第 1 章：厨房里的 CPU、内存、栈与堆
// ===========================================================================
const CH01: &[BookBlock] = &[
    BookBlock::Story {
        title: "生活故事：大厨做菜的三样家伙",
        paragraphs: &["在写复杂代码之前，先花 2 分钟把电脑肚子里最核心的三样硬件看透。把一台电脑想象成一间超级高效的后厨："],
        bullets: &[
            ("大厨的大脑（CPU）", "手速快到离谱，一秒能切几十亿刀、算几十亿道加减乘除，但脑子里同时只能记着眼前的三五个数字（寄存器）。"),
            ("手边带编号的储物柜（内存 RAM）", "伸手就能拿到，速度极快，用来放当前正在做菜用的所有食材。不过这排柜子有个脾气——一断电，里面全清空！"),
            ("楼下的超大冷库（硬盘 SSD）", "空间巨大、断电也不丢东西（存着你的照片、电影和 .k 代码文件），但跑下楼拿一趟太慢了。所以每次运行程序，电脑都会先把东西从冷库搬到手边内存里，再让 CPU 开工。"),
        ],
    },
    BookBlock::Section {
        heading: "1.1 门牌号与小纸条：内存地址 & 引用",
        paragraphs: &[
            "内存条里密密麻麻排着几十亿个小格子，每个最小格子装 1 个字节（Byte），刚好够存一个英文字母。为了不搞混，每个格子门上都贴着唯一的编号——这就叫「内存地址」，比如 0x1004 号柜子。",
            "假设 0x1004 号柜子里放着一本 1000 页的大厚书，你想把书借给另一个函数看，有两种办法：",
        ],
        bullets: &[
            ("笨办法（拷贝 Copy）", "把 1000 页书整本复印一份递给对方——既浪费纸（占双倍内存），又浪费时间。"),
            ("聪明办法（引用 Reference / 指针 Pointer）", "拿一张小纸条，上面只写“书在 0x1004 号柜子”递给对方！这张只记门牌号、只占 8 个字节的小纸条，在计算机底层就叫指针或引用。"),
        ],
    },
    BookBlock::Section {
        heading: "1.2 内存里的两大分区：栈（Stack）vs 堆（Heap）",
        paragraphs: &["电脑把内存这排储物柜分成了性格截然不同的两块区域——栈和堆，这是理解所有编程语言最重要的一对概念："],
        bullets: &[],
    },
    BookBlock::Table {
        caption: "栈与堆的核心对比",
        headers: &["区域", "生活比喻", "怎么存、怎么还？", "优点与短板"],
        rows: &[
            &[
                "栈（Stack）",
                "洗碗池边一摞盘子（先进后出，只从最顶上放和拿）",
                "调用函数就在顶上划一小格放临时变量；函数一结束，把顶上那格“唰”地抹掉收回。",
                "极快、绝不忘记回收；缺点是大小必须写代码时定死，装不下不断变长的数据。",
            ],
            &[
                "堆（Heap）",
                "楼下自助大仓库（需要多大就找管理员临时批一块空地）",
                "运行时需要多大就临时申请（malloc），用完必须再找管理员退租（free）。",
                "空间大、能装动态变长数据；缺点是找空地与退租都很慢，极易出内存事故。",
            ],
        ],
    },
    BookBlock::Callout {
        title: "隐藏的提速大秘密：缓存局部性（Cache Locality）",
        body: "CPU 每次去内存拿东西，为了省跑腿，会顺手把相邻一整排格子都抄到超快的临时小桌（CPU Cache）上。所以数据挨得越紧密连续，程序跑得越飞快——这正是后面 K 语言比 C++ 快 3 倍的大秘密之一！",
    },
];

// ===========================================================================
// 02 · 第 2 章：内存安全与“保洁阿姨（GC）”的代价
// ===========================================================================
const CH02: &[BookBlock] = &[
    BookBlock::Story {
        title: "生活故事：自助仓库里的两大惨案",
        paragraphs: &["第 1 章说过，用 C / C++ 这种老牌系统语言，碰到会变长的数据，程序员得自己去“堆仓库”租柜子、用完自己退租。人总有犯糊涂的时候，一不小心就会酿成三起经典事故："],
        bullets: &[
            ("惨案一：租了不还（内存泄漏）", "每次处理一个用户请求都租一个柜子，用完忘了退。程序跑三天，仓库被空占爆满，整台服务器直接卡死。"),
            ("惨案二：还了还在用（悬垂指针 / 野指针）", "你已经把 1004 号柜子退租了，管理员转手租给银行存密码。结果你手里还攥着写着 1004 的旧纸条跑去乱翻乱改——轻则当场闪退，重则变成严重安全漏洞。"),
            ("惨案三：数组越界", "你只租了 3 个柜子（0、1、2 号），却硬要去读写第 5 号柜子，把隔壁邻居的数据写烂了。"),
        ],
    },
    BookBlock::Section {
        heading: "2.1 什么是「内存安全」？四大流派怎么选？",
        paragraphs: &[
            "如果一门语言能从机制上保证绝不发生“拿旧门牌乱翻空柜子”和“越界乱改邻居柜子”，它就是内存安全的语言。过去几十年，编程语言界演化出三种经典路线，而 K 语言走出了第四条路：",
        ],
        bullets: &[],
    },
    BookBlock::Table {
        caption: "主流编程语言的内存管理流派",
        headers: &["语言流派", "怎么管内存？（大白话）", "优点", "痛点 / 代价"],
        rows: &[
            &["C / C++（手动派）", "靠人脑手动租（malloc）和手动还（free）", "运行极快、完全贴近硬件", "不安全！稍微写错就是悬垂指针崩溃和漏洞。"],
            &["Python / Java / Go（GC 派）", "雇一位“保洁阿姨”（GC）隔一会儿喊停程序，满仓库扫走没人用的柜子", "写代码省心，内存安全", "会突然卡顿（STW 停顿），还多占 1~2 倍内存。"],
            &["Rust（严格保安派）", "不请保洁阿姨（零 GC），编译前死盯所有权和借用规则", "零 GC 极快且 100% 内存安全", "学习曲线陡峭（要写 <'a> 标注），扩容会搬家所以借用时不能 push。"],
            &["K 语言（专属走廊派）", "零 GC、无堆分配器！用 N 条专属数据栈 + 编译期自动追踪「根」", "零卡顿、快且省内存、不用写 'a、扩容永不搬家", "需要遵循作用域归属规则（第 15 章坦诚展开）。"],
        ],
    },
    BookBlock::Callout {
        title: "编译期 vs 运行时：为什么要在运行前抓错？",
        body: "「编译期」是代码还没给用户跑、正在被翻译检查的时候——此时抓住错误花 0 毫秒运行开销；「运行时」是软件已经在用户设备上跑起来了。K 尽量把检查提前到编译期，右侧点一下「试改 let」就能亲眼看到编译器提前拦住错误。",
    },
];

// ===========================================================================
// 03 · 第 3 章：写字楼里的秩序 —— 内核、进程、线程与协程
// ===========================================================================
const CH03: &[BookBlock] = &[
    BookBlock::Story {
        title: "生活故事：写字楼物业与租客",
        paragraphs: &["把一整台电脑想象成一栋摩天写字楼，就能瞬间看懂操作系统的安全秩序："],
        bullets: &[
            ("操作系统内核（OS Kernel）", "整栋大楼唯一的物业大总管。CPU、内存、硬盘、网线全锁在物业总控室里，只有它能碰。"),
            ("用户态 vs 内核态", "你打开的微信、浏览器或 K 程序，都是租了一间房的普通租客，待在自己屋里叫「用户态」（搞砸了顶多自己屋断电）；物业进总控室调硬件叫「内核态」。"),
            ("系统调用（Syscall）", "租客想读硬盘文件或发网络数据，没权限自己动手，必须按门铃递条子请物业大总管代办——这个“按门铃请内核代办”的动作就是系统调用。"),
        ],
    },
    BookBlock::Section {
        heading: "3.1 进程、线程、协程 —— 一张表彻底分清",
        paragraphs: &["同时干很多件事，计算机世界一共有三种方式，对应写字楼里三种不同的干活形态："],
        bullets: &[],
    },
    BookBlock::Table {
        caption: "进程、线程、协程写字楼对照表",
        headers: &["概念", "写字楼比喻", "内存关系与开销", "最适合干什么"],
        rows: &[
            &["进程（Process）", "各自独立上锁的办公室（如微信和浏览器）", "完全独立的内存储物柜，最安全互不干扰；开新房与切换最重", "独立软件、强安全沙箱隔离"],
            &["线程（Thread）", "同一间办公室里的多个员工（跑在多核 CPU 上）", "默认共用屋里同一块白板（共享堆）；比进程轻，但容易抢白板打架", "榨干多核 CPU 做重计算"],
            &["协程（Coroutine）", "会统筹做饭的大厨（烧水时不傻等，转身去切菜）", "只在用户态记一张几 KB 进度便签，不惊动物业内核，单机扛上万并发", "高并发网络等待、AI 流式响应"],
        ],
    },
    BookBlock::Section {
        heading: "3.2 为什么传统多线程这么可怕？K 怎么一刀根治？",
        paragraphs: &["在 C++ / Java / Python 里，多个线程默认共用一块内存白板，极易触发两大噩梦："],
        bullets: &[
            ("数据竞争（Data Race）", "员工 A 和员工 B 同一微秒往白板上给余额加 100，两人同时读到 0 又同时写成 100，凭空丢了 100 块。"),
            ("死锁（Deadlock）", "为防抢白板加了互斥锁（Mutex）：员工 A 死攥着红笔等蓝笔，员工 B 死攥着蓝笔等红笔，两人大眼瞪小眼永远卡死。"),
            ("K 语言的根治铁律", "在 K 里，工作线程之间什么内存都不共享！每人拥有独立内存副本，只靠类型化消息队列传送带传递包裹——没有共享白板，也就根本不需要加锁。"),
        ],
    },
    BookBlock::Callout {
        title: "记住一个底层黑科技：虚拟内存（画饼地图）",
        body: "操作系统会给每个程序画一张超大的“虚拟地址地图”。哪怕真实内存条只剩 4GB，系统也可以先在地图上预留 100GB 连续编号（此时实际耗费 0 字节真内存）——只有当你真的往某格写数据时，才悄悄划一块真物理内存给你。下一章 K 语言的灵魂全靠它！",
    },
];

// ===========================================================================
// 04 · 第 4 章：空走廊摆苹果 —— K 语言的灵魂「数据栈」
// ===========================================================================
const CH04: &[BookBlock] = &[
    BookBlock::Story {
        title: "经典故事：为什么别的语言要搬家，K 语言永不搬家？",
        paragraphs: &["假设你要在内存走廊里摆一排苹果，一开始不知道一共会有几个（可能先摆 2 个，过会儿又运来 100 万个）："],
        bullets: &[
            ("传统语言（C++ / Rust / Python）：跟邻居挤在一起，满了就大搬家", "你先租 1、2、3 号格，4 号格被邻居占了。你把红苹果放 1 号格，告诉朋友“红苹果在 1 号格”。下一秒运来 10 个新苹果，挤不下了！电脑只好在远处新找 1001~1013 号格整体搬家复印，旧的 1~3 号格拆给别人——你朋友手里的“1 号格纸条”当场作废（引用失效）！"),
            ("K 语言的绝招：直接给你单独开一条空走廊！", "只要你的数组会变大，K 绝不让你跟邻居挤，直接划出一条几 GB 长的空荡荡专属走廊——叫「数据栈（Data Stack）」。前面没人挡路，哪怕往里狂塞 100 万个苹果，顺着走廊一直往后摆就行——1 号格的红苹果一辈子原地不动，门牌号永远有效！"),
        ],
    },
    BookBlock::Section {
        heading: "4.1 小白必问：开那么多几 GB 的空走廊，内存条不会爆吗？",
        paragraphs: &[
            "绝对不会！靠的就是第 3 章刚讲过的「虚拟内存（画饼地图）」。K 开出一条 4GB 数据栈走廊，只是在虚拟地址地图上拉了警戒线预订编号，此刻消耗的真实物理内存是 0 字节！摆了 100KB 苹果，操作系统才默默分配 100KB 真内存。",
            "而且到底需要几条走廊（N 条数据栈），不需要你操心——K 编译器在编译那一刻扫完整个程序，就精确算出了“同一时刻最多同时有几个可增长数组”（通常只有 3、5、8 这样很小的整数）。哪个数组走出大括号了，这条空走廊立刻腾出来给下一个数组复用。",
        ],
        bullets: &[],
    },
    BookBlock::Section {
        heading: "4.2 放东西和删东西，统统只要 1 条指令！",
        paragraphs: &["每条数据栈走廊上，只配一根极简的进度条滑块，叫「指针碰撞（Bump Pointer）」："],
        bullets: &[
            ("往数组末尾加元素（push）", "不用找堆管理员查空闲链表，只需把滑块往前推一格——1 条加法指令搞定！"),
            ("离开大括号 }（释放整块内存）", "不需要像 C++/Rust 那样写析构函数把 100 万个元素逐个销毁，只需把滑块“唰”一下退回进大括号时的原位置——1 条写入指令，一瞬间清空百万字节，耗时接近 0！"),
        ],
    },
    BookBlock::CodeSample {
        title: "亲眼体验：走出 } 一键瞬时清零",
        caption: "点击按钮把这段代码加载到右侧终端跑一遍，体会作用域退出时 SP 滑块归零。",
        code: "fn main() {\n    print(\"进入临时作用域\");\n    {\n        var temp: i64[>..] = [10, 20, 30];\n        temp.push(40);\n        print(\"临时走廊长度：\", temp.len);\n    }\n    print(\"走出 } ：SP 一步归零，无需逐个 free\");\n}",
    },
    BookBlock::Callout {
        title: "为什么这让写代码比 Rust 更轻松？",
        body: "因为扩容必搬家，Rust 不得不禁止“手里捏着元素引用时再往 Vec 里 push”，很多数据结构被迫退化成存冷冰冰的整数下标。而 K 的 T[>..] 永不搬家，拿着带类型的元素引用照样放心 push！",
    },
];

// ===========================================================================
// 05 · 第 5 章：内联存储与显式拷贝（为什么 K 比 C++ 快 3.3 倍）
// ===========================================================================
const CH05: &[BookBlock] = &[
    BookBlock::Story {
        title: "生活故事：散装藏宝图 vs 一整条压缩饼干",
        paragraphs: &["假设你要记录一张购物订单：订单号 + 客户姓名 + 买的商品列表（每个商品还有商品名和价格）。"],
        bullets: &[
            ("传统语言（C++ / Rust / Java / Python）：满仓库发藏宝图", "订单本身是个小盒子，里面根本不装客户名字，只放一张写着“名字在 A 区 5 号柜”的指针纸条；也不装商品列表，只放一张“列表在 B 区 88 号柜”的纸条；翻到 B 区 88 号柜，每个商品名又是 C 区 201、202 号柜的纸条……CPU 读一张订单得满仓库来回跑五六趟！"),
            ("K 语言：压成一整条紧挨着的压缩饼干（内联 Inline）", "订单的客户名、商品列表、每个商品的名字，全部首尾相接、紧贴着平铺在一整块连续字节里，里面一根指针都没有！CPU 顺手抓一把塞进高速缓存（Cache），一次全读完。"),
        ],
    },
    BookBlock::Table {
        caption: "5.1 真实实测对比：存 1 条包含客户 \"alice\" 与 2 件商品的订单",
        headers: &["语言实现", "一共占多少字节？", "找堆管理员申请几次内存？"],
        rows: &[
            &["K 语言（内联 + varint）", "仅 29 字节！", "0 次（直接滑块前移）"],
            &["Rust（String + Vec<Item>）", "153 字节（足足大 5 倍）", "4 次堆分配"],
            &["C++（std::string + std::vector）", "160 字节", "1 ~ 4 次堆分配"],
        ],
    },
    BookBlock::Section {
        heading: "5.2 K 语言的 4 种「体型分类」",
        paragraphs: &["为了让数据稳稳住在最合适的地方，K 按体型把所有数据类型分成 4 类，非常直观："],
        bullets: &[
            ("固定大小（fixed）", "写代码时就定死占几字节（如 i32、i32[4]、引用纸条），直接放最快的寄存器或调用栈。"),
            ("变长（variable）", "造出来的那一刻才定长度，造完定型永不再改（如 u8[] 字符串），紧凑内联放在数据栈。"),
            ("可调整大小（resizable）", "造完还能继续往里塞元素（T[>..] 只增、T[>..<] 可增可减），独占一条数据栈顶部。"),
            ("根结构体（root struct）", "一种特殊的“管家结构体”，可以同时打包好几个独立的可增长数组，由局部变量或全局变量直接拥有。"),
        ],
    },
    BookBlock::Section {
        heading: "5.3 超贴心的防呆规矩：大东西绝不“偷偷拷贝”",
        paragraphs: &[
            "在 C++ 里，一不小心写了一句 b = a;，如果 a 是 100MB 大数组，电脑会在背后默默把 100MB 全部复印一遍，程序瞬间变慢你却毫无察觉。",
            "K 语言的铁律是「拷贝必须亲眼可见」：写 var c = a 只是零开销绑定，只有明明白白写 var b = copy(a) 才会真正复印出独立副本！而且函数返回大数组遵循「零拷贝就地构造」，直接写进调用方的最终位置，连一次多余搬运都没有。",
        ],
        bullets: &[],
    },
    BookBlock::Callout {
        title: "顺带了解一个小代价：顺序访问",
        body: "把变长订单首尾紧贴排成一排，因为每条订单胖瘦不同，电脑没法用乘法一步算出“第 50 条在第几字节”，只能用 for 顺序遍历。如果既要紧凑又要按编号秒查，第 9 章会教你用 4 字节相对引用轻松搞定！",
    },
];

// ===========================================================================
// 06 · 第 6 章：百变数组家族与零拷贝字符串
// ===========================================================================
const CH06: &[BookBlock] = &[
    BookBlock::Story {
        title: "生活故事：别拿搬家大卡车装三颗草莓！",
        paragraphs: &[
            "在其他语言里，往往只有一两种万能数组（比如 Python 的 list、Rust 的 Vec），不管装 3 个固定坐标还是 100 万条日志，全用同一种沉重箱子。",
            "K 语言像一位收纳大师，按“以后还会不会变长”准备了 7 种量身定制的收纳盒——看一眼括号里的点点和箭头，立刻就能认出它长什么样！",
        ],
        bullets: &[],
    },
    BookBlock::Table {
        caption: "6.1 一张表看懂 K 语言的全部 7 种数组括号",
        headers: &["写法", "收纳盒比喻", "怎么记符号", "典型用途"],
        rows: &[
            &["T[4]", "4 格鸡蛋盒", "写死数字 4", "坐标 f64[3]、固定小矩阵"],
            &["T[]", "真空塑封袋", "空括号：装完封口", "成品字符串、建完只读的列表"],
            &["T[varint]", "超薄压缩袋", "长度标签也压缩成 1B", "百万条紧凑短文本记录"],
            &["T[..8]", "8 格铅笔盒", "..8 = 最多到 8", "焊在结构体里的小名字 u8[..16]"],
            &["T[..]", "定制铅笔盒", "两点：造盒子时定上限", "固定容量上限的内联缓冲"],
            &["T[>..]", "空走廊只增车队", "> 向右伸长（占数据栈）", "默认主力！日志、节点池、拼文本"],
            &["T[>..<]", "弹簧伸缩队列", "> 能伸长，< 能缩回", "工作栈（push / pop）"],
        ],
    },
    BookBlock::Section {
        heading: "6.2 巧思：在 K 语言里，字符串就是字节数组！",
        paragraphs: &[
            "K 根本没有单独发明一个特殊的 String 类型！在计算机底层，英文和 UTF-8 中文文本本来就是一串 0~255 的无符号 8 位整数（u8）。所以你用哪种数组装 u8，就自然表达了你要怎么用这段文字：",
        ],
        bullets: &[
            ("u8[>..]（文字草稿本）", "不断 append 或 format 往后拼接文字，滑块前移，零搬家极速拼接。"),
            ("u8[] / u8[..16]（成品与名牌格）", "直接内联焊在结构体里，没有多余堆指针。"),
            ("u8[:]（透明取景框切片）", "内部只记「起点门牌号 + 长度」，用 split 切一整本书都完全零拷贝，一个字也不复印！"),
        ],
    },
    BookBlock::CodeSample {
        title: "体验零拷贝数字切片取景框",
        caption: "scores[1..3] 只框出第 1、2 号元素，不复制任何新数组。",
        code: "fn main() {\n    var scores: i64[>..] = [88, 95, 72, 91];\n    let mid = scores[1..3];\n    print(\"切片长度：\", mid.len);\n    for x in mid { print(\"  窗口内：\", x); }\n}",
    },
    BookBlock::Callout {
        title: "一眼记住谁占数据栈",
        body: "7 种数组里，只有带箭头的 [>..] 和 [>..<] 才会各占一条数据栈走廊；其余 5 种都是乖乖内联塞在载体肚子里的紧凑盒子！想把拼好的 [>..] 封口定型腾出走廊，只需写 let done: i64[] = copy(grow);。",
    },
];

// ===========================================================================
// 07 · 第 7 章：不用写天书符号的安全网 —— 生命周期与「根」
// ===========================================================================
const CH07: &[BookBlock] = &[
    BookBlock::Story {
        title: "生活故事：借书条与“图书馆几点关门”",
        paragraphs: &[
            "引用（T&）和切片（T[:]）本质上都是“写着门牌号的小纸条”。既然小纸条本身不存书，只指着书架上的书，那唯一会出事故的情况就是：书架已经到点被清空拆掉了，你手里居然还留着指向它的旧纸条，准备明天继续拿它翻书！",
            "K 语言的整套安全检查系统，其实只有唯一一条人话铁律：“小纸条（引用/切片）绝对不许比它指着的正主（变量）活得更久！”",
        ],
        bullets: &[],
    },
    BookBlock::Section {
        heading: "7.1 什么是编译器自动推导的「根（Root）」？",
        paragraphs: &[
            "写过 Rust 的人都头疼过满屏的 fn longest<'a>(x: &'a str, y: &'a str) -> &'a str。K 语言里压根没有 'a 这种符号！每当代码里产生一张引用或切片小纸条，K 编译器在后台悄悄给它贴一张隐形标签——写着“这张纸条的源头大树（根）是变量 X”：",
        ],
        bullets: &[
            ("单一源头", "写 let view = outer[..]，编译器悄悄标记：view 的根是 outer。"),
            ("分支合并双根", "调用 let w = longest(outer, inner)，结果可能来自 outer 也可能来自 inner，编译器给 w 同时贴上两个根标签 {outer, inner}。"),
            ("逃逸当场拦截", "只要其中有一个短命的 inner 快走出花括号死了，你还想把 w 存进外面的长命变量，编译器立刻拉响警报并同时指出源头和存入位置！"),
        ],
    },
    BookBlock::Section {
        heading: "7.2 不用写 'a 为何同样精准？—— 按根单态化",
        paragraphs: &[
            "原理其实非常直白：如果函数 longest 在程序里被两处不同地方调用（A 处传了两个长命变量，B 处传了一个短命变量），K 编译器在编译期会把 longest 悄悄复印成 A、B 两份专享版，分别代入真实的“根”去精准检查——脏活累活全交给编译器，干干净净的代码留给人类。",
        ],
        bullets: &[],
    },
    BookBlock::Section {
        heading: "7.3 两大额外减负：无排他借用 + 自动只读推导",
        paragraphs: &["除了免写 'a，K 在日常写代码上还悄悄卸掉了两副重担："],
        bullets: &[
            ("没有严苛的排他借用限制", "Rust 禁止同时存在两个可变引用，是为了防多线程抢内存和数组扩容搬家。K 线程不共享内存且数组永不搬家，所以大大方方允许多个引用指向同一对象，写树和链表轻松得多！"),
            ("const 只读权限自动推导", "把可写数组传给 const u8[:]（权限收紧）随时允许；把只读字符串塞进可写变量（权限偷偷放大）编译报错。普通函数参数几乎不用操心写 const，编译器会按你实际传进去的参数自动推导检查。"),
        ],
    },
];

// ===========================================================================
// 08 · 第 8 章：轻松写你的第一个 .k 程序（日常语法精讲）
// ===========================================================================
const CH08: &[BookBlock] = &[
    BookBlock::Section {
        heading: "8.1 一句话零配置运行 .k 文件",
        paragraphs: &["K 语言的命令行工具就一个字母 k，日常开发只需要记住三个极简命令："],
        bullets: &[
            ("k hello.k", "零配置秒跑！调用内置 TinyCC 在进程内瞬间编译运行，电脑连 C 编译器都不用装。"),
            ("k check hello.k", "只让编译器检查类型、生命周期和错误，不真正运行。"),
            ("k build hello.k", "正式生成独立高速的本机可执行程序 ./hello。"),
        ],
    },
    BookBlock::Section {
        heading: "8.2 变量、结构体默认值与“点号调用语法糖”",
        paragraphs: &[
            "let 表示绑定后不改指向，var 表示允许重新赋值（而 const 管的是内容只读）。结构体可以写默认值，末尾写 .. 自动补齐未填字段。",
            "K 没有繁琐的类（class）和继承，所有函数都是干干净净的自由函数 fn total(xs: i64[:]) -> i64；但你可以用「统一函数调用语法（UFCS）」，既能写 total(xs)，也能写成顺眼的 xs.total()，编译器自动把点号左边的 xs 当成第一个参数！",
        ],
        bullets: &[],
    },
    BookBlock::Section {
        heading: "8.3 流程控制三大神器：表达式、保安 guard、下班必扫 defer",
        paragraphs: &["这三块积木让 K 代码写出来既平直又安全："],
        bullets: &[
            ("if 与 match 都是带结果的表达式", "不用先建空变量再往里赋值，直接写 let state = match hp { ... };。"),
            ("门口保安 guard", "写 guard b != 0 else { return 0, false; }，在门口就把不合法输入拦下返回，主逻辑彻底告别五层深套 if。"),
            ("下班必扫 defer（与 errdefer）", "K 没有隐式析构函数；打开文件或图形窗口后紧跟一句 defer close();，不管后面从哪条路离开大括号，一定按后进先出自动关掉（只在出错时清理用 errdefer）。"),
        ],
    },
    BookBlock::CodeSample {
        title: "试试表达式 match 判断血量状态",
        caption: "点击加载到右侧终端，改一改 hp 数值观察不同分支输出。",
        code: "fn main() {\n    let hp = 35;\n    let state = match hp {\n        0     => \"阵亡\",\n        1..50 => \"危险\",\n        _     => \"健康\",\n    };\n    print(\"血量 \", hp, \" -> \", state);\n}",
    },
    BookBlock::Callout {
        title: "8.4 贴心细节：多返回值 & 永不为负的取模 %",
        body: "函数可以直接返回多个值（如 -> i64, bool），末尾常带一个 ok 标志表示成没成功。另外在 C/Java 里 -7 % 3 会算出负数 -1 导致数组下标崩溃；K 采用欧几里得取模，(-7) % 3 恒等于 2，永不为负，既防越界 Bug 又帮编译器自动提速！",
    },
];

// ===========================================================================
// 09 · 第 9 章：变魔术的双尺寸枚举与 4 字节相对引用
// ===========================================================================
const CH09: &[BookBlock] = &[
    BookBlock::Story {
        title: "故事一：为什么传统“枚举”超级浪费快递盒？",
        paragraphs: &[
            "假设程序要存三种图形：一个点 Dot（0 字节数据）、一个圆 Circle（8 字节半径）、一个长方形 Rect（16 字节长和宽）。这种“几选一”的类型叫枚举（Enum）。",
            "在 C++ 和 Rust 里，为了能按编号跳着查，必须全按最大的长方形（17 字节）统一发大纸箱！就算你存了 100 万个小小的 Dot，每个也要白占 17 字节，94% 全是空空气！K 独创了固定模式与可变模式双尺寸枚举：",
        ],
        bullets: &[],
    },
    BookBlock::Table {
        caption: "9.1 固定模式 Shape vs 可变模式 Shape..",
        headers: &["模式", "每个元素占多大", "好处", "安全取舍"],
        rows: &[
            &["固定模式 Shape", "统按最大变体算（全 17 字节）", "支持 shapes[2] 跳着索引，可原地把点改写成圆", "因随时可能变身，不许拿纸条指着它肚子里的字段"],
            &["可变模式 Shape..", "量体裁衣：Dot 1B、Circle 9B、Rect 17B", "内存立省 4 倍！永不变身，允许用 & 借用内部字段原地改", "胖瘦不一只能顺序遍历（或旁配 4 字节索引数组）"],
        ],
    },
    BookBlock::Section {
        heading: "9.2 故事二：不用 8 字节地球经纬度，改用 4 字节“往前走 3 步”",
        paragraphs: &[
            "在 64 位电脑上，一个普通引用 T& 存完整绝对门牌号，要占足足 8 字节；而且绝对门牌号每次重启电脑都会变，没法直接存硬盘。K 的「相对引用（Relative Reference）」只存“从我这里往后数第几字节”的 4 字节偏移量：",
        ],
        bullets: &[
            ("自相对引用 Node&<u32>?", "记录目标离自己差几个字节（用偏移 0 直接代表空 null，零额外空间！），整棵树搬进硬盘再读到另一台电脑，所有链接照样精准有效。"),
            ("池相对引用 Mark..&<u32 in marks>", "记录目标离大池子开头的字节偏移——刚好给紧凑的 Shape.. 配上一张极小的 4 字节随机索引表！"),
            ("一秒分清 = 和 .=", "写 cur = other 是把内容复印进目标格子；写 cur .= other 是换纸条，只把引用重新指向 other！（可空引用 ? 必须经 if l { ... } 窄化判空才能使用，彻底杜绝空指针崩溃。）"),
        ],
    },
    BookBlock::Callout {
        title: "零虚表多态：分派函数",
        body: "K 没有面向对象的虚函数表，对不同图形算面积只需给每种变体写同名函数（fn area(s: Shape.Circle) 等），编译器自动生成极速跳转表，还帮你检查有没有漏写某一种形状。",
    },
];

// ===========================================================================
// 10 · 第 10 章：储物柜复用池（Pool）与“直达电梯报错”
// ===========================================================================
const CH10: &[BookBlock] = &[
    BookBlock::Story {
        title: "10.1 商场寄存柜的“循环复用”：对象池 slot_pool",
        paragraphs: &[
            "数据栈是“按大括号顺序排队退房”的。可现实里有很多数据不按顺序销毁——比如游戏里 100 只怪物、LRU 缓存或社交图节点，3 号随时可能销毁而 1 号和 5 号还活着（这叫非嵌套生命周期）。",
            "K 的解法是标准库储物柜池 slot_pool<T>：在外层开一排专属储物柜，旁边挂一张「空闲登记表（Freelist）」。新怪物出生先领空柜子；3 号死了调 pool.free(3) 时，绝不把内存退给操作系统，只在登记表记一笔“3 号空了可供下个复用”！",
        ],
        bullets: &[],
    },
    BookBlock::Callout {
        title: "为什么复用槽位依然 100% 内存安全？",
        body: "因为 0 号柜自始至终都是一个合法存活的 Item 格子，底层内存从未释放或挪作他用——绝不可能读到野内存或崩溃！（需要一次复用一段连续元素时，标准库还提供 slice_pool<T>。）",
    },
    BookBlock::Story {
        title: "10.2 爬 8 层楼梯传话 vs 一键直达 1 楼前台",
        paragraphs: &["假设解析器函数套了 8 层：load() 调 parse_file() 一路套到第 8 层 parse_age()，突然最底层发现格式错误："],
        bullets: &[
            ("Go / Rust 的繁琐", "中间 6 层哪怕根本不管报错，也必须全都改签名返回 Result / error，每行后面挂满 ? 或 if err != nil，像爬 8 层楼梯层层传话。"),
            ("C++ / Java 异常的负担", "虽然能 throw 直接抛出，但底层要背沉重的栈展开表，运行慢且难以静态检查漏没漏接。"),
            ("K 语言的直达电梯：return 结果 from 外层函数名", "只有最外层 load 声明返回“结果 + 错误文字”，最底层直接写 return 0, \"格式错\" from load;——中间所有函数保持干干净净的正常返回值！"),
        ],
    },
    BookBlock::Section {
        heading: "直达电梯为什么又快又安全？",
        paragraphs: &["背后有三条非常巧妙的编译器设计："],
        bullets: &[
            ("编译期静态校验", "编译器顺着全程序调用图确认：任何写了 return ... from load 的函数，上方调用链必定存在活跃的 load，绝不会“没人接导致崩溃”。"),
            ("零沉重异常表", "底层只给中间每层加一个 1 字节隐藏小旗子；平时没出错几乎零开销，出错时每层顺手把自己数据栈滑块退回原位，干净利落。"),
            ("错误文字就地构造", "错误结果直接写进外层 load 的最终返回值里，连一次中间搬运都没有。"),
        ],
    },
];

// ===========================================================================
// 11 · 第 11 章：编译期会消失的魔法 —— 泛型、尾随块与递归
// ===========================================================================
const CH11: &[BookBlock] = &[
    BookBlock::Story {
        title: "11.1 生活故事：通用饼干模具（上线前模具就消失了！）",
        paragraphs: &[
            "写一个算两倍的函数 fn twice(x) { x + x }，不写 x 是整数还是小数，它天生就是一枚“泛型模具”。当你分别调用 twice(5) 和 twice(1.5)，K 编译器在编译期用模具啪啪压出整数版和小数版两份专属真函数——这就叫「单态化（Monomorphization）」。程序真正跑起来时模具已彻底消失，零运行开销！",
            "更顺手的是「尾随代码块（Trailing-block）」：把 { ... } 直接跟在 filter / map / fold / sort 后面（默认参数叫 it）。编译期会把它直接内联展开成普通 for 循环——写着像自然语言一样清爽，跑起来跟手写 C 循环一样快，还不产生任何中间垃圾数组！",
        ],
        bullets: &[],
    },
    BookBlock::CodeSample {
        title: "试试尾随块自定义排序 sort",
        caption: "点击加载到右侧终端，把 a > b 改成 a < b 即可一键切换升序。",
        code: "import std;\n\nfn main() {\n    var nums: i64[>..] = [42, 7, 99, 18, 63];\n    sort(nums) { a, b => a > b };\n    print(\"从大到小：\", nums);\n}",
    },
    BookBlock::Story {
        title: "11.2 生活故事：无限照镜子为什么不能每层开新走廊？",
        paragraphs: &[
            "记得第 4 章吗？编译器必须在编译期算死整个程序一共要开 N 条数据栈走廊。如果一个自己调自己的递归函数（比如遍历未知深度的树）在递归前手里建了可增长数组 T[>..]，那递归 1000 层就需要 1000 条走廊——编译期根本算不出 N 是几！",
            "所以 K 定了条很清醒的规矩：凡是递归函数必须显式标上 recursive fn，而且不能跨递归调用持有自己新开的可增长数组。",
        ],
        bullets: &[],
    },
    BookBlock::Section {
        heading: "实战优雅套路：「多张表，一个上下文结构体 Ctx&」",
        paragraphs: &["写编译器或遍历复杂树时，完全不用发愁，只需三步："],
        bullets: &[
            ("1. 外层入口统一建表", "在最外层不递归的函数（如 compile()）里，一次性建好节点表 nodes、输出文本 text 等可增长表。"),
            ("2. 打包轻量引用 Ctx", "把指向这些表的 8 字节引用纸条打包成定长结构体 Ctx。"),
            ("3. 传 Ctx& 进递归", "recursive fn walk(c: Ctx&, ...) 只拿着 Ctx& 往外层表里塞数据——每层递归极轻，退出入口函数时所有表一键全清空！（在递归调用前用局部 { ... } 临时开闭小数组也是完全允许的。）"),
        ],
    },
];

// ===========================================================================
// 12 · 第 12 章：零锁并发线程、零成本存盘与 C 语言无缝互调
// ===========================================================================
const CH12: &[BookBlock] = &[
    BookBlock::Story {
        title: "12.1 独立工作间 + 分类传送带：零锁线程 thread_fn",
        paragraphs: &[
            "传统多线程动不动就数据竞争和死锁，根源就是几个员工抢同一块内存白板。K 的做法极其干脆：凡是用 thread_fn 声明的工作线程，编译器都给它配独立的数据栈和独立的全局变量副本——线程之间绝不共享任何 K 托管的内存！",
            "大家靠类型化消息队列（qput 放包裹 / qget<类型>() 取包裹）配合干活，每种类型自动对应一条专属传送带，不用加一把锁！唯一安检规定：上传送带的数据必须是「扁平值（Flat）」，不能夹带指向自己屋里的引用/切片纸条（内联数组和字符串完全允许，整块高速 memcpy 送过去）。",
        ],
        bullets: &[],
    },
    BookBlock::Story {
        title: "12.2 不用打包拆箱，整盒直接拍照存盘：to_bytes & from_bytes",
        paragraphs: &[
            "普通语言想把内存里一棵树存进硬盘，得费劲转成 JSON 或 Protobuf，下次读回来再一行行解析、重新申请几万次内存、重新连指针。",
            "但在 K 里，整棵树本来就是一块连续字节，里面的链接全是 4 字节相对偏移（不依赖绝对门牌号）！所以直接 to_bytes() 把整块内存倒进硬盘，下次 from_bytes<Node[>..]>(img) 整块读回来，零解析、零指针修复，瞬间就能用！",
        ],
        bullets: &[],
    },
    BookBlock::Callout {
        title: "安全必问：黑客篡改了硬盘文件里的偏移量怎么办？",
        body: "来自外部的字节流是唯一未经编译器检查的入口，所以 from_bytes 在还原成 K 变量前，会自动跑一遍严格校验器：逐个核对帧头、枚举标签、长度字段以及每一个相对偏移是否落在镜像内部合法元素开头。只要被篡改，立刻安全返回 false 和空数组，绝不产生野引用！",
    },
    BookBlock::Section {
        heading: "12.3 站在巨人肩膀上：与 C 语言零成本双向互调（FFI）",
        paragraphs: &["全世界的操作系统底层、显卡驱动、AI 推理库（CUDA / ONNX）都暴露 C 接口，而 K 本身就编译成 C，互调几乎零胶水损耗："],
        bullets: &[
            ("K 调用 C（extern fn）", "写 extern fn cube_root(x: f64) -> f64 = \"cbrt\"; 直接调用 C 库，切片 const u8[:] 也能直接以 { data, len } 传给 C。"),
            ("C / C++ 调用 K（export fn）", "标上 export fn 并生成 .h 头文件，宿主程序调一次 k_init() 启动数据栈，用完调 k_exit() 一键清空，甚至支持热重载。"),
        ],
    },
];

// ===========================================================================
// 13 · 第 13 章：揭秘 K 编译器内部 7 站流水线与三条执行路径
// ===========================================================================
const CH13: &[BookBlock] = &[
    BookBlock::Story {
        title: "生活故事：把人类菜谱翻译成芯片秒懂的标准动作",
        paragraphs: &[
            "CPU 看不懂英文字母 fn main() { print(42); }，它只认 0 和 1 的电信号。把人类代码一步步检查、优化、翻译成可执行程序的全自动工厂，就叫「编译器」。K 编译器用干净高效的 C++ 写成，包含清晰的 7 站流水线：",
        ],
        bullets: &[],
    },
    BookBlock::Table {
        caption: "13.1 K 编译器真实的 7 站流水线",
        headers: &["站次", "源码文件", "这一站到底干了什么（大白话）"],
        rows: &[
            &["1. 解析 Parse", "lexer.h / parser.h", "切词 + 搭语法树（AST），记住每个词的行列号方便精准报错。"],
            &["2. 名称消解", "resolve.h", "认人找名牌：查清每个类型名指代哪个结构体、枚举或别名。"],
            &["3. 类型与根检查", "typecheck*.h", "最严安检站：泛型单态化、算出 N 条数据栈、查清每张引用纸条的根与跨 await 存活值。"],
            &["4. 优化器", "optimize*.h", "代码瘦身提速：内联尾随块与小函数、常量折叠、尾递归转循环（TRE）。"],
            &["5. 越界消除 BCE", "bce.h", "性能起飞武器：结合循环范围、assert 与非负 % 数学证明不越界，删掉热点循环边界检查！"],
            &["6. 生成 C 代码", "codegen*.h", "把检查优化好的特化函数与精简运行时翻译成干净的 C 代码。"],
            &["7. 三条执行路径", "jit.h / 驱动层", "交给 Native 原生编译器、WASI 沙箱或内置 TinyCC 瞬间跑起来。"],
        ],
    },
    BookBlock::Section {
        heading: "13.2 为什么先生成 C 代码？三条执行路径各有什么绝活？",
        paragraphs: &["全世界的 C 编译器（GCC / Clang）被打磨了近五十年，对各种芯片的向量化与指令调度优化到极致。K 做好内存安全、数据栈布局与 BCE 后输出干净的 C，直接站在巨人肩膀上打通三条路径："],
        bullets: &[
            ("路径 1 · Native 原生程序（k build）", "调用本机 C 编译器生成极致高速原生程序，完整支持多线程与消息队列。"),
            ("路径 2 · WASI WebAssembly", "编译成跨平台 .wasm 字节码，放进 WASI 沙箱按预授权目录安全运行，天然适合云端与插件隔离。"),
            ("路径 3 · 内置 TinyCC 秒跑（k hello.k）", "内置轻量 libtcc，不用电脑安装任何外部 C 编译器，毫秒级在内存里编成机器码运行。"),
        ],
    },
    BookBlock::Callout {
        title: "有趣的工程小细节",
        body: "为了防止编译深层泛型调用链时普通主线程栈溢出，K 编译器专门开了一条 64MB 虚拟栈编译线程（按需提交物理页，绝不浪费内存）。想看自己循环消除了几处越界检查，运行 k check --stats --bce-lines 就能一目了然！",
    },
];

// ===========================================================================
// 14 · 第 14 章：异步任务帧、LSP 语言服务与可选微内核 Cordis
// ===========================================================================
const CH14: &[BookBlock] = &[
    BookBlock::Story {
        title: "14.1 异步协程与任务帧：给看到一半的小说夹张“书签”",
        paragraphs: &[
            "写高并发网络或 AI 推理网关时，经常要等远程模型回复。普通函数的临时变量放在调用栈上，一退出就清空；但 async fn 走到 await 时只是暂时挂起，过 100 毫秒回复到了还要接着往下跑——暂停前算到一半的变量存在哪呢？",
            "答案是存进 K 编译器专门生成的「任务帧（Task Frame）」里！语义检查器精确分析哪些变量在 await 前建好、await 后还要用，安全打包进任务帧，并照样执行引用「根」生命周期检查——而且异步机制与底层调度器完全解耦，裸机内核和云端高并发事件循环可自由插拔。",
        ],
        bullets: &[],
    },
    BookBlock::Section {
        heading: "14.2 编辑器语言服务（LSP）：为什么能边打字边毫秒级提示？",
        paragraphs: &["命令行工具 k 和编辑器语言服务器（LSP）共用同一套前端解析器（ParseProgram）和语义检查器，绝不出现“编辑器说对、编译报错”的分裂："],
        bullets: &[
            ("未保存文档覆盖（SourceProvider）", "你刚敲了半行字还没按保存，编辑器直接把内存里的草稿文本盖在磁盘文件上喂给检查器，毫秒级出红线与补全。"),
            ("离线解析不卡网", "打字时绝不会偷偷联网下载依赖，严格按本地缓存离线分析，缺包原地提示。"),
            ("容错与过期取消", "打字太快时，上一轮还没算完的旧分析立刻取消，只算最新内容，编辑器丝般顺滑。"),
        ],
    },
    BookBlock::Story {
        title: "14.3 Cordis 可选微内核：纯净单车 vs 按需插拔的电动套件",
        paragraphs: &[
            "K 有一个非常克制的架构原则：默认构建出来的 k（K_ENABLE_CORDIS=OFF）是 100% 纯粹的 K 语言核心，不含任何一字节 Cordis 代码或符号。",
            "只有当你搭建复杂生产级 AI 推理网关、需要装配 Python（CPython）、TypeScript（QuickJS）、ONNX 模型推理甚至不停机热替换底层服务时，才按需开启 Cordis 扩展：",
        ],
        bullets: &[
            ("单向薄 SPI 解耦", "仅通过极薄的扩展接口挂在 K 外部，绝不污染语言本身。"),
            ("锁文件校验与不停机热替换", "先拉起新版本候选并校验 ABI → 再切流量发布 → 等旧版本处理完存量请求再优雅下线。"),
            ("按信任度划隔离边界", "完全受信任组件进程内直跑；不信任的第三方插件则走跨进程或 WASI 沙箱边界，按最小权限发句柄。"),
        ],
    },
];

// ===========================================================================
// 15 · 第 15 章：看透 K 的 6 条真实取舍与综合收官实战
// ===========================================================================
const CH15: &[BookBlock] = &[
    BookBlock::Story {
        title: "工程世界没有免费午餐：清醒看清边界才算真正学会",
        paragraphs: &[
            "任何优秀的系统设计都是权衡的艺术。为了换取零 GC 停顿、无堆分配器、比地道 C++ 快 3.3 倍、内存省一半且免写生命周期标注，K 主动做出了以下 6 条非常清醒的取舍——了解每条取舍的原因和官方优雅解法，你就能在实际项目里游刃有余：",
        ],
        bullets: &[],
    },
    BookBlock::Table {
        caption: "15.1 K 语言的 6 条真实局限与对应解法",
        headers: &["真实局限", "底层原因", "官方推荐怎么应对"],
        rows: &[
            &["1. 必须思考谁拥有数据", "没有 GC 兜底，每份动态数据都挂靠在作用域或全局变量上", "大多数情况归属创建它的函数；缓存/图节点改用 slot_pool / slice_pool"],
            &["2. 递归不能跨调用持有可增长数组", "编译期要算死 N 条数据栈，动态深度递归无法预知 N", "外层非递归函数建好所有表，打包成引用结构体 Ctx& 传进 recursive fn"],
            &["3. 变长元素数组不能下标跳查", "元素首尾紧贴胖瘦不一，无法用 起点 + i×大小 一步定位", "顺序处理用 for；既要紧凑又要随机查，旁配 4B 相对引用索引数组"],
            &["4. 枚举两模式二选一", "固定模式可改写变体故禁借内部；可变模式许借内部故禁变身", "要频繁变身用 Shape；追求省 4 倍内存并原地改字段用 Shape.."],
            &["5. 全程序编译（无独立动态库）", "计算 N 条数据栈、按根单态化、校验 return from 需看全调用图", "对外用 export fn 暴露 C 接口，或经 WASI / Cordis 组合独立插件"],
            &["6. C FFI 边界不受线程隔离保护", "编译器管得住纯 K 代码零共享，管不住外部 C 库私碰全局状态", "明确标注非线程安全 C 包并在宿主接口层做好同步边界"],
        ],
    },
    BookBlock::Callout {
        title: "收官综合实战：班级成绩单分析器",
        body: "右侧终端里是一份完整可运行的 K 实战程序：把一路学到的多行字符串、结构体、可增长数据栈、split_once 解析、尾随块排序 sort 和 format_flt 串在了一起。给它加上第 5 位 100 分同学，亲自跑出完整榜单吧！",
    },
];

/// Return the progressive step-by-step illustrated sequence for chapter `idx` (0..16).
pub fn chapter_steps(idx: usize) -> &'static [BookStep] {
    match idx {
        0 => STEPS_00,
        1 => STEPS_01,
        2 => STEPS_02,
        3 => STEPS_03,
        4 => STEPS_04,
        5 => STEPS_05,
        6 => STEPS_06,
        7 => STEPS_07,
        8 => STEPS_08,
        9 => STEPS_09,
        10 => STEPS_10,
        11 => STEPS_11,
        12 => STEPS_12,
        13 => STEPS_13,
        14 => STEPS_14,
        _ => STEPS_15,
    }
}

const fn art(slug: &'static str, title: &'static str, caption: &'static str) -> Option<ArtSpec> {
    Some(ArtSpec {
        slug,
        title,
        caption,
    })
}

const fn step(
    short_label: &'static str,
    badge: StepBadge,
    art: Option<ArtSpec>,
    figure: Option<FigureId>,
    embed_stage: bool,
    block_start: usize,
    block_end: usize,
    show_summary: bool,
) -> BookStep {
    BookStep {
        short_label,
        badge,
        art,
        figure,
        embed_stage,
        block_start,
        block_end,
        show_summary,
    }
}

const STEPS_00: &[BookStep] = &[
    step(
        "写给新手",
        StepBadge::Story,
        art("ch00_welcome", "漫画导览 · 用生活画面学透计算机", "把空走廊苹果、储物柜门牌和写字楼物业装进脑海，底层原理自然一看就通。"),
        Some(FigureId::BookVsLife),
        false,
        0,
        1,
        false,
    ),
    step("三步学法", StepBadge::Concept, None, Some(FigureId::ThreeStepLoop), false, 1, 2, false),
    step("路线地图", StepBadge::Lab, None, None, true, 2, 3, false),
    step("开始出发", StepBadge::Practice, None, None, false, 3, 4, true),
];

const STEPS_01: &[BookStep] = &[
    step(
        "后厨三件套",
        StepBadge::Story,
        art("ch01_kitchen", "漫画故事 · 后厨里的 CPU、内存与冷库", "左：切菜飞快的大厨（CPU）；中：伸手即拿的储物柜（内存 RAM）；右：楼下大冷库（硬盘 SSD）。"),
        Some(FigureId::KitchenHardware),
        false,
        0,
        1,
        false,
    ),
    step("门牌与纸条", StepBadge::Concept, None, Some(FigureId::CopyVsRef), false, 1, 2, false),
    step(
        "栈 vs 堆",
        StepBadge::Compare,
        art("ch01_stack_heap", "漫画对照 · 一摞盘子（栈）vs 自助大仓库（堆）", "左：栈只从顶上放和拿，极快且绝不遗漏；右：堆里满地空隙，找空位与退租又慢又易错。"),
        Some(FigureId::StackVsHeap),
        false,
        2,
        4,
        false,
    ),
    step("互动实验", StepBadge::Lab, None, None, true, 4, 4, false),
    step("缓存与小结", StepBadge::Practice, None, Some(FigureId::CacheLine), false, 4, 5, true),
];

const STEPS_02: &[BookStep] = &[
    step(
        "三大惨案与 GC",
        StepBadge::Story,
        art("ch02_gc_cleaner", "漫画现场 · 保洁阿姨（GC）突然喊「全体定住！」", "传统 GC 扫地时会让所有工作瞬间停摆（STW 卡顿）；K 语言直接用专属数据栈彻底省掉保洁阿姨。"),
        Some(FigureId::HeapDisasters),
        false,
        0,
        1,
        false,
    ),
    step("四大流派", StepBadge::Compare, None, Some(FigureId::FourSchools), false, 1, 3, false),
    step("互动实验", StepBadge::Lab, None, None, true, 3, 3, false),
    step("编译安检", StepBadge::Practice, None, Some(FigureId::CompileVsRuntime), false, 3, 4, true),
];

const STEPS_03: &[BookStep] = &[
    step(
        "写字楼物业",
        StepBadge::Story,
        art("ch03_office", "漫画剖面 · 写字楼里的内核、进程、线程与协程", "底层物业中控（内核）掌握硬件钥匙；楼上独立上锁的套间是进程，同屋协作的是线程，一人统筹多事的是协程。"),
        Some(FigureId::RingPrivilege),
        false,
        0,
        1,
        false,
    ),
    step("进程与协程", StepBadge::Compare, None, Some(FigureId::ProcThreadCoro), false, 1, 3, false),
    step("互动实验", StepBadge::Lab, None, None, true, 3, 3, false),
    step("零锁根治", StepBadge::Concept, None, Some(FigureId::LockVsIsolation), false, 3, 4, false),
    step("虚拟内存", StepBadge::Practice, None, Some(FigureId::VirtualMemory), false, 4, 5, true),
];

const STEPS_04: &[BookStep] = &[
    step(
        "永不搬家",
        StepBadge::Story,
        art("ch04_corridor", "漫画核心 · 挤柜子大搬家 vs 专属空走廊摆苹果", "上：邻居挡路被迫搬家，旧门牌纸条当场作废；下：K 的空走廊一直往后摆，1 号红苹果原地永不搬家！"),
        Some(FigureId::RelocVsCorridor),
        false,
        0,
        1,
        false,
    ),
    step("按需占内存", StepBadge::Concept, None, Some(FigureId::VirtualPages), false, 1, 2, false),
    step(
        "1 指令清零",
        StepBadge::Concept,
        art("ch04_sp_rewind", "漫画原理 · SP 进度滑块一步退回，瞬间清零", "离开大括号 } 时不用逐个销毁百万元素，只需把滑块「唰」地推回起点——1 条指令搞定！"),
        Some(FigureId::SpRewind),
        false,
        2,
        4,
        false,
    ),
    step("互动实验", StepBadge::Lab, None, None, true, 4, 4, false),
    step("对比与小结", StepBadge::Practice, None, None, false, 4, 5, true),
];

const STEPS_05: &[BookStep] = &[
    step(
        "内联实测",
        StepBadge::Compare,
        art("ch05_inline_biscuit", "漫画对比 · 满仓库扯红线找箱子 vs 一整盒紧致便当", "左：传统语言靠指针满屋来回跳；右：K 把嵌套数据紧紧平铺在同一块内存里，CPU 一次全抓进缓存。"),
        Some(FigureId::ScatterVsInline),
        false,
        0,
        2,
        false,
    ),
    step("4 种体型", StepBadge::Concept, None, Some(FigureId::SizeClasses), false, 2, 3, false),
    step("互动实验", StepBadge::Lab, None, None, true, 3, 3, false),
    step("显式拷贝", StepBadge::Practice, None, Some(FigureId::ExplicitCopy), false, 3, 5, true),
];

const STEPS_06: &[BookStep] = &[
    step(
        "7 种收纳盒",
        StepBadge::Compare,
        art("ch06_strawberries", "漫画对照 · 别开重型卡车只装三颗草莓！", "左：万金油大箱子装小数太沉重；右：K 备齐鸡蛋盒、铅笔盒、封口袋与伸缩车队，按需挑选零浪费。"),
        Some(FigureId::SevenBrackets),
        false,
        0,
        2,
        false,
    ),
    step(
        "零拷贝切片",
        StepBadge::Concept,
        art("ch06_slice_window", "漫画巧思 · 透明取景框框出中间三盏灯笼", "切片只记录起点和长度，不剪断也不复印原数组里的任何一个字节——切一整本书都是零拷贝！"),
        Some(FigureId::ZeroCopySlice),
        false,
        2,
        4,
        false,
    ),
    step("互动实验", StepBadge::Lab, None, None, true, 4, 4, false),
    step("速记与小结", StepBadge::Practice, None, Some(FigureId::StackOccupancy), false, 4, 5, true),
];

const STEPS_07: &[BookStep] = &[
    step(
        "借书条铁律",
        StepBadge::Story,
        art("ch07_library_slip", "漫画铁律 · 图书馆要关门了，旧借书条不许带出去", "书架马上要推走清空，管理员在门口及时拦下仍攥着旧门牌纸条的读者——编译器正是这样防悬垂引用！"),
        Some(FigureId::LibraryReturn),
        false,
        0,
        1,
        false,
    ),
    step("隐形根标签", StepBadge::Concept, None, Some(FigureId::RootInference), false, 1, 2, false),
    step("互动实验", StepBadge::Lab, None, None, true, 2, 2, false),
    step("按根单态化", StepBadge::Concept, None, Some(FigureId::RootMonomorph), false, 2, 3, false),
    step("双倍减负", StepBadge::Practice, None, Some(FigureId::NoExclusiveBorrow), false, 3, 4, true),
];

const STEPS_08: &[BookStep] = &[
    step("零配置起步", StepBadge::Concept, None, Some(FigureId::ZeroConfigCmd), false, 0, 2, false),
    step(
        "guard/defer",
        StepBadge::Concept,
        art("ch08_guard_defer", "漫画流程 · 门口保安 guard 与下班必扫 defer", "门口保安先拦掉不合法输入，屋里小助手记着在离开时自动关灯锁门——代码平直又绝不漏清理。"),
        Some(FigureId::GuardDeferFlow),
        false,
        2,
        4,
        false,
    ),
    step("互动实验", StepBadge::Lab, None, None, true, 4, 4, false),
    step("非负 % 小结", StepBadge::Practice, None, Some(FigureId::EuclidMod), false, 4, 5, true),
];

const STEPS_09: &[BookStep] = &[
    step(
        "双尺寸枚举",
        StepBadge::Compare,
        art("ch09_enum_boxes", "漫画对照 · 全发特大空纸箱 vs 量体裁衣小包装", "左：传统枚举全按最大件发箱，94% 装空气；右：K 的 Shape.. 按真实体型紧贴排布，内存立省 4 倍。"),
        Some(FigureId::FixedVsVarEnum),
        false,
        0,
        2,
        false,
    ),
    step("4B 相对引用", StepBadge::Concept, None, Some(FigureId::RelOffset4B), false, 2, 3, false),
    step("互动实验", StepBadge::Lab, None, None, true, 3, 3, false),
    step("零虚表分派", StepBadge::Practice, None, Some(FigureId::DispatchNoVtable), false, 3, 4, true),
];

const STEPS_10: &[BookStep] = &[
    step(
        "寄存柜对象池",
        StepBadge::Story,
        art("ch10_lockers", "漫画机制 · 商场寄存柜循环复用（slot_pool）", "腾空的柜子不拆掉，只登记在空闲表里立刻把钥匙交给下一位——O(1) 复用且底层内存永不悬空。"),
        Some(FigureId::SlotPoolCycle),
        false,
        0,
        2,
        false,
    ),
    step(
        "直达电梯报错",
        StepBadge::Concept,
        art("ch10_elevator", "漫画对比 · 爬 8 层楼梯层层传话 vs 一键直达 1 楼前台", "左：传统每层写满 if err / ? 层层转交；右：K 的 return ... from 坐直达电梯一步落回外层入口。"),
        Some(FigureId::ReturnFromElevator),
        false,
        2,
        4,
        false,
    ),
    step("互动实验", StepBadge::Lab, None, None, true, 4, 4, true),
];

const STEPS_11: &[BookStep] = &[
    step(
        "通用模具",
        StepBadge::Story,
        art("ch11_cookie_cutter", "漫画原理 · 通用饼干模具（上线前模具就收起来了）", "编译期用泛型模具压出整数、小数等专属真函数；真正端给用户运行时模具已收起，零运行开销。"),
        Some(FigureId::CookieCutter),
        false,
        0,
        2,
        false,
    ),
    step("递归与 Ctx&", StepBadge::Concept, None, Some(FigureId::RecursionCtx), false, 2, 4, false),
    step("互动实验", StepBadge::Lab, None, None, true, 4, 4, true),
];

const STEPS_12: &[BookStep] = &[
    step(
        "零锁线程",
        StepBadge::Story,
        art("ch12_workshops", "漫画架构 · 独立隔音工作间 + 分类传送带", "每条 thread_fn 独享一间独立工作室，不抢共用白板；靠小窗口传送带传扁平包裹，彻底告别锁与死锁。"),
        Some(FigureId::ThreadConveyor),
        false,
        0,
        1,
        false,
    ),
    step("拍照存盘", StepBadge::Concept, None, Some(FigureId::ZeroCopyBytes), false, 1, 3, false),
    step("互动实验", StepBadge::Lab, None, None, true, 3, 3, false),
    step("C 双向互调", StepBadge::Practice, None, Some(FigureId::CInterop), false, 3, 4, true),
];

const STEPS_13: &[BookStep] = &[
    step(
        "7 站流水线",
        StepBadge::Compare,
        art("ch13_factory", "漫画工厂 · 把人类菜谱变成高速芯片指令的流水线", "左侧放进手写 .k 菜谱，经过检查、裁剪、抛光与越界消除，右侧产出闪闪发亮的原生可执行程序。"),
        Some(FigureId::CompilerPipeline),
        false,
        0,
        2,
        false,
    ),
    step("三条路径", StepBadge::Concept, None, Some(FigureId::ThreeBackends), false, 2, 3, false),
    step("互动实验", StepBadge::Lab, None, None, true, 3, 3, false),
    step("细节与小结", StepBadge::Practice, None, None, false, 3, 4, true),
];

const STEPS_14: &[BookStep] = &[
    step(
        "异步书签",
        StepBadge::Story,
        art("ch14_bookmark", "漫画比喻 · 给看到一半的小说夹张金书签（任务帧）", "等咖啡（网络回复）时不干坐着傻等：给当前进度夹张书签保存现场，先做别的活，回复一到原地续读！"),
        Some(FigureId::AsyncBookmark),
        false,
        0,
        1,
        false,
    ),
    step("毫秒 LSP", StepBadge::Concept, None, Some(FigureId::LspLoop), false, 1, 2, false),
    step("可插拔 Cordis", StepBadge::Concept, None, Some(FigureId::CordisBike), false, 2, 3, false),
    step("互动实验", StepBadge::Lab, None, None, true, 3, 3, true),
];

const STEPS_15: &[BookStep] = &[
    step(
        "6 条真实取舍",
        StepBadge::Compare,
        art("ch15_capstone", "漫画收官 · 看清工程天平的取舍，恭喜学透 K 语言", "任何好设计都在天平两端精准平衡——理解了这 6 条边界与官方解法，你就能在实际工程里游刃有余。"),
        Some(FigureId::TradeoffBalance),
        false,
        0,
        2,
        false,
    ),
    step("互动取舍看板", StepBadge::Lab, None, None, true, 2, 2, false),
    step("收官实战", StepBadge::Practice, None, Some(FigureId::CapstoneFlow), false, 2, 3, true),
];
