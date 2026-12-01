//! Handcrafted GPUI editorial visual illustrations woven directly into progressive chapter steps.
//!
//! Every figure pairs directly with its concept prose using KUI's monochrome craft (`DESIGN.md`)
//! plus restrained semantic accents (`blue`, `green`, `amber`, `red`), crisp 1px hairlines,
//! proportional bars, memory tape strips, and architectural schematics.

use gpui::{prelude::*, *};
use kui::components::pro_chrome::{ProPalette, pro_mix_color};

/// Identifier for each bespoke inline GPUI diagram across chapters 00 through 15.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FigureId {
    // Ch 00
    BookVsLife,
    ThreeStepLoop,
    // Ch 01
    KitchenHardware,
    CopyVsRef,
    StackVsHeap,
    CacheLine,
    // Ch 02
    HeapDisasters,
    FourSchools,
    CompileVsRuntime,
    // Ch 03
    RingPrivilege,
    ProcThreadCoro,
    LockVsIsolation,
    VirtualMemory,
    // Ch 04
    RelocVsCorridor,
    VirtualPages,
    SpRewind,
    // Ch 05
    ScatterVsInline,
    SizeClasses,
    ExplicitCopy,
    // Ch 06
    SevenBrackets,
    ZeroCopySlice,
    StackOccupancy,
    // Ch 07
    LibraryReturn,
    RootInference,
    RootMonomorph,
    NoExclusiveBorrow,
    // Ch 08
    ZeroConfigCmd,
    GuardDeferFlow,
    EuclidMod,
    // Ch 09
    FixedVsVarEnum,
    RelOffset4B,
    DispatchNoVtable,
    // Ch 10
    SlotPoolCycle,
    ReturnFromElevator,
    // Ch 11
    CookieCutter,
    RecursionCtx,
    // Ch 12
    ThreadConveyor,
    ZeroCopyBytes,
    CInterop,
    // Ch 13
    CompilerPipeline,
    ThreeBackends,
    // Ch 14
    AsyncBookmark,
    LspLoop,
    CordisBike,
    // Ch 15
    TradeoffBalance,
    CapstoneFlow,
}

/// Render a framed editorial illustration tailored to a specific concept beat.
#[inline(never)]
pub fn render_figure(id: FigureId, p: &ProPalette) -> AnyElement {
    let (tag, caption, build): (&'static str, &'static str, fn(&ProPalette) -> AnyElement) =
        match id {
            FigureId::BookVsLife => ("学习对照", "把晦涩术语翻译成生活画面", fig_book_vs_life),
            FigureId::ThreeStepLoop => ("学习节奏", "每章三步闭环：先看图、点词译、右侧跑", fig_three_step_loop),
            FigureId::KitchenHardware => ("速度量级", "大厨大脑 (CPU) · 手边柜 (RAM) · 楼下冷库 (SSD)", fig_kitchen_hardware),
            FigureId::CopyVsRef => ("内存门牌", "整本复印 1000 页 vs 只递 8 字节门牌小纸条", fig_copy_vs_ref),
            FigureId::StackVsHeap => ("内存分区", "栈（按序叠放一步收回）vs 堆（零散租借手动退）", fig_stack_vs_heap),
            FigureId::CacheLine => ("缓存局部性", "CPU 一次抓走相邻一整排，挨得紧跑得飞快", fig_cache_line),
            FigureId::HeapDisasters => ("三大内存事故", "手动租还堆内存最容易踩中的三个深坑", fig_heap_disasters),
            FigureId::FourSchools => ("流派权衡", "四类语言在安全、速度与心智负担上的取舍", fig_four_schools),
            FigureId::CompileVsRuntime => ("安检时机", "在编译期零运行成本拦错，而不是上线后闪退", fig_compile_vs_runtime),
            FigureId::RingPrivilege => ("权限边界", "用户态租客通过系统调用向内核物业申请硬件", fig_ring_privilege),
            FigureId::ProcThreadCoro => ("写字楼层次", "独立办公室（进程）· 同屋员工（线程）· 轻便签（协程）", fig_proc_thread_coro),
            FigureId::LockVsIsolation => ("并发架构", "传统多线程抢共享白板 vs K 语言独立单间传包裹", fig_lock_vs_isolation),
            FigureId::VirtualMemory => ("虚拟内存", "先在虚拟地图预留编号，写入时才消耗真实物理内存", fig_virtual_memory),
            FigureId::RelocVsCorridor => ("永不搬家", "传统数组扩容整体搬家 vs K 专属数据栈空走廊直推", fig_reloc_vs_corridor),
            FigureId::VirtualPages => ("按需提交", "预订 4GB 虚拟走廊，未写区域占 0 字节物理内存", fig_virtual_pages),
            FigureId::SpRewind => ("1 条指令回收", "离开作用域 } 时 SP 滑块一步退回，瞬间清零", fig_sp_rewind),
            FigureId::ScatterVsInline => ("内存实测", "同一条订单：散装指针 153–160B vs K 内联仅 29B", fig_scatter_vs_inline),
            FigureId::SizeClasses => ("4 种体型", "按数据是否定长、能否增长，自动放进最合适的位置", fig_size_classes),
            FigureId::ExplicitCopy => ("显式拷贝铁律", "大数组绝不偷偷复印，复制必须亲眼看见 copy()", fig_explicit_copy),
            FigureId::SevenBrackets => ("7 种括号速览", "看括号里的点点和箭头，一秒认出存储形态", fig_seven_brackets),
            FigureId::ZeroCopySlice => ("零拷贝取景框", "切片只记起点和长度，框出片段一个字也不复印", fig_zero_copy_slice),
            FigureId::StackOccupancy => ("谁占数据栈", "只有带箭头的 [>..] 与 [>..<] 独占数据栈走廊", fig_stack_occupancy),
            FigureId::LibraryReturn => ("存活时间轴", "唯一铁律：借书小纸条绝不能比书架活得更久", fig_library_return),
            FigureId::RootInference => ("隐形根标签", "不用手写 'a，编译器自动顺藤摸瓜追踪源头「根」", fig_root_inference),
            FigureId::RootMonomorph => ("按根单态化", "不同调用点各自生成专享检查版，脏活全给编译器", fig_root_monomorph),
            FigureId::NoExclusiveBorrow => ("日常减负", "无排他借用冲突 + const 只读权限自动推导", fig_no_exclusive_borrow),
            FigureId::ZeroConfigCmd => ("极简工具链", "三个 k 子命令覆盖运行、检查与高速原生编译", fig_zero_config_cmd),
            FigureId::GuardDeferFlow => ("控制流瀑布", "入口 guard 拦截异常，主干平直，离开前 defer 必扫尾", fig_guard_defer_flow),
            FigureId::EuclidMod => ("欧几里得取模", "(-7) % 3 恒等于 2，永不为负，绝不把下标算崩", fig_euclid_mod),
            FigureId::FixedVsVarEnum => ("双尺寸枚举", "固定盒统按最大算 vs 可变模式 Shape.. 量体裁衣省 4 倍", fig_fixed_vs_var_enum),
            FigureId::RelOffset4B => ("4 字节相对偏移", "抛弃 8 字节绝对地址，改存「相对自己往前几字节」", fig_rel_offset_4b),
            FigureId::DispatchNoVtable => ("零虚表多态", "编译期直接按标签跳转分派，无需运行时查虚表", fig_dispatch_no_vtable),
            FigureId::SlotPoolCycle => ("循环寄存柜池", "释放只记进空闲表，槽位循环复用且内存永不失效", fig_slot_pool_cycle),
            FigureId::ReturnFromElevator => ("直达电梯报错", "中间层零样板代码，底层出错一键直达外层入口", fig_return_from_elevator),
            FigureId::CookieCutter => ("编译期单态化", "通用模具在上线前压成专属函数，运行时零抽象开销", fig_cookie_cutter),
            FigureId::RecursionCtx => ("递归上下文 Ctx&", "外层统一建表，递归只传轻引用，退出一键清空", fig_recursion_ctx),
            FigureId::ThreadConveyor => ("零锁工作线程", "thread_fn 独立内存空间，只靠类型化传送带传扁平值", fig_thread_conveyor),
            FigureId::ZeroCopyBytes => ("整块拍照存盘", "to_bytes 直写硬盘，from_bytes 严格验签后瞬时还原", fig_zero_copy_bytes),
            FigureId::CInterop => ("C 双向零成本互调", "K 本身编译成 C，extern / export 几乎零胶水损耗", fig_c_interop),
            FigureId::CompilerPipeline => ("7 站编译流水线", "从源码切词到越界消除 BCE，再到机器码的全自动工厂", fig_compiler_pipeline),
            FigureId::ThreeBackends => ("三条执行路径", "开发秒跑 TinyCC · 发布极速 Native · 隔离沙箱 WASI", fig_three_backends),
            FigureId::AsyncBookmark => ("异步任务帧书签", "遇 await 夹书签挂起保存局部状态，回复到了原地续读", fig_async_bookmark),
            FigureId::LspLoop => ("毫秒级语言服务", "命令行与编辑器共用同一前端，边打字边实时体检", fig_lsp_loop),
            FigureId::CordisBike => ("可插拔微内核", "默认是零依赖纯净 K 核心，按需挂载 Cordis 扩展套件", fig_cordis_bike),
            FigureId::TradeoffBalance => ("工程权衡天平", "用清晰可控的 6 条设计边界，换取极致简单与性能", fig_tradeoff_balance),
            FigureId::CapstoneFlow => ("收官实战流水线", "零拷贝切词 → 数据栈存储 → 尾随块排序 → 走出 } 清零", fig_capstone_flow),
        };
    let body = build(p);

    div()
        .w_full()
        .rounded(px(10.))
        .border_1()
        .border_color(p.line)
        .bg(p.side_tint)
        .overflow_hidden()
        .flex()
        .flex_col()
        .child(
            div()
                .px(px(14.))
                .py(px(8.))
                .border_b_1()
                .border_color(p.line_soft)
                .bg(p.page)
                .flex()
                .items_center()
                .justify_between()
                .gap(px(10.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap(px(8.))
                        .child(
                            div()
                                .px(px(6.))
                                .py(px(1.5))
                                .rounded(px(4.))
                                .bg(p.subtle)
                                .font_family(p.mono)
                                .text_size(px(10.5))
                                .font_weight(FontWeight::MEDIUM)
                                .text_color(p.ink)
                                .child(tag),
                        )
                        .child(
                            div()
                                .text_size(px(12.))
                                .text_color(p.muted)
                                .child(caption),
                        ),
                )
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(10.))
                        .text_color(p.faint)
                        .child("图解"),
                ),
        )
        .child(div().w_full().p(px(16.)).child(body))
        .into_any_element()
}

// ===========================================================================
// Shared Editorial Drawing Primitives
// ===========================================================================

fn panel(p: &ProPalette) -> Div {
    div()
        .rounded(px(8.))
        .border_1()
        .border_color(p.line)
        .bg(p.page)
        .p(px(12.))
        .flex()
        .flex_col()
        .gap(px(6.))
}

fn tinted_panel(bg: Hsla, border: Hsla) -> Div {
    div()
        .rounded(px(8.))
        .border_1()
        .border_color(border)
        .bg(bg)
        .p(px(12.))
        .flex()
        .flex_col()
        .gap(px(6.))
}

fn blue_soft(p: &ProPalette) -> Hsla {
    pro_mix_color(p.page, p.blue, if p.dark { 0.16 } else { 0.09 })
}

fn blue_ink(p: &ProPalette) -> Hsla {
    if p.dark {
        pro_mix_color(p.blue, rgb(0xffffff).into(), 0.25)
    } else {
        pro_mix_color(p.blue, rgb(0x000000).into(), 0.18)
    }
}

fn chip(label: &'static str, bg: Hsla, fg: Hsla, border: Hsla, p: &ProPalette) -> AnyElement {
    div()
        .px(px(7.))
        .py(px(2.))
        .rounded(px(5.))
        .border_1()
        .border_color(border)
        .bg(bg)
        .font_family(p.mono)
        .text_size(px(10.5))
        .font_weight(FontWeight::MEDIUM)
        .text_color(fg)
        .whitespace_nowrap()
        .child(label)
        .into_any_element()
}

fn arrow_right(p: &ProPalette) -> AnyElement {
    div()
        .flex_shrink_0()
        .font_family(p.mono)
        .text_size(px(13.))
        .text_color(p.faint)
        .child("→")
        .into_any_element()
}

fn bar_row(
    label: &'static str,
    meta: &'static str,
    pct: f32,
    fill: Hsla,
    note: &'static str,
    p: &ProPalette,
) -> AnyElement {
    let w = (pct.clamp(0.04, 1.0) * 100.0).round();
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(4.))
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .gap(px(8.))
                .child(
                    div()
                        .text_size(px(12.))
                        .font_weight(FontWeight::MEDIUM)
                        .text_color(p.ink)
                        .child(label),
                )
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(11.5))
                        .text_color(p.muted)
                        .child(meta),
                ),
        )
        .child(
            div()
                .w_full()
                .h(px(8.))
                .rounded_full()
                .bg(p.subtle)
                .overflow_hidden()
                .child(div().h_full().w(relative(w / 100.0)).rounded_full().bg(fill)),
        )
        .when(!note.is_empty(), |d| {
            d.child(div().text_size(px(11.)).text_color(p.muted).child(note))
        })
        .into_any_element()
}

fn cell_box(addr: &'static str, val: &'static str, hi: bool, p: &ProPalette) -> AnyElement {
    div()
        .flex_1()
        .min_w(px(64.))
        .rounded(px(6.))
        .border_1()
        .border_color(if hi { p.ink } else { p.line })
        .bg(if hi { p.ink } else { p.page })
        .px(px(8.))
        .py(px(6.))
        .flex()
        .flex_col()
        .items_center()
        .gap(px(2.))
        .child(
            div()
                .font_family(p.mono)
                .text_size(px(9.5))
                .text_color(if hi {
                    pro_mix_color(p.page, p.ink, 0.35)
                } else {
                    p.faint
                })
                .child(addr),
        )
        .child(
            div()
                .font_family(p.mono)
                .text_size(px(11.5))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(if hi { p.page } else { p.ink })
                .child(val),
        )
        .into_any_element()
}

fn compare_two(
    left_tag: &'static str,
    left_title: &'static str,
    left_lines: &[&'static str],
    left_bad: bool,
    right_tag: &'static str,
    right_title: &'static str,
    right_lines: &[&'static str],
    p: &ProPalette,
) -> AnyElement {
    let mut left = tinted_panel(
        if left_bad { p.red_soft } else { p.page },
        if left_bad { p.red } else { p.line },
    )
    .flex_1()
    .min_w_0()
    .child(
        div()
            .flex()
            .items_center()
            .gap(px(6.))
            .child(chip(
                left_tag,
                p.page,
                if left_bad { p.red_ink } else { p.muted },
                if left_bad { p.red } else { p.line },
                p,
            ))
            .child(
                div()
                    .text_size(px(12.5))
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(p.ink)
                    .child(left_title),
            ),
    );
    for &ln in left_lines {
        left = left.child(
            div()
                .text_size(px(11.5))
                .line_height(px(18.))
                .text_color(p.text)
                .child(ln),
        );
    }

    let mut right = tinted_panel(p.green_soft, p.green)
        .flex_1()
        .min_w_0()
        .child(
            div()
                .flex()
                .items_center()
                .gap(px(6.))
                .child(chip(right_tag, p.page, p.green_ink, p.green, p))
                .child(
                    div()
                        .text_size(px(12.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.ink)
                        .child(right_title),
                ),
        );
    for &ln in right_lines {
        right = right.child(
            div()
                .text_size(px(11.5))
                .line_height(px(18.))
                .text_color(p.ink)
                .child(ln),
        );
    }

    div()
        .w_full()
        .flex()
        .items_stretch()
        .gap(px(10.))
        .child(left)
        .child(right)
        .into_any_element()
}

// ===========================================================================
// Ch 00
// ===========================================================================

fn fig_book_vs_life(p: &ProPalette) -> AnyElement {
    compare_two(
        "传统教材",
        "一上来甩天书术语",
        &[
            "× 「堆分配」「悬垂指针」「单态化」",
            "× 假定你已经精通 C++ / Rust / OS",
            "× 看两页就容易怀疑自己学不会",
        ],
        true,
        "本教程",
        "先画生活场景，再亮名词",
        &[
            "✓ 空走廊摆苹果 → 秒懂数据栈",
            "✓ 储物柜门牌号 → 秒懂引用与地址",
            "✓ 写字楼物业管权限 → 秒懂操作系统",
        ],
        p,
    )
}

fn fig_three_step_loop(p: &ProPalette) -> AnyElement {
    let steps = [
        ("01", "看图读故事", "每步一张定制图解 + 30 秒生活类比"),
        ("02", "点词秒翻译", "右侧名词卡一按即出大白话解释"),
        ("03", "右侧终端跑", "边学边改真实 .k 代码，即时看输出"),
    ];
    let mut row = div().w_full().flex().items_center().gap(px(8.));
    for (i, &(num, title, desc)) in steps.iter().enumerate() {
        if i > 0 {
            row = row.child(arrow_right(p));
        }
        row = row.child(
            panel(p)
                .flex_1()
                .min_w_0()
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(11.))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(blue_ink(p))
                        .child(num),
                )
                .child(
                    div()
                        .text_size(px(12.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.ink)
                        .child(title),
                )
                .child(
                    div()
                        .text_size(px(11.5))
                        .line_height(px(18.))
                        .text_color(p.muted)
                        .child(desc),
                ),
        );
    }
    row.into_any_element()
}

// ===========================================================================
// Ch 01
// ===========================================================================

fn fig_kitchen_hardware(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(10.))
        .child(bar_row(
            "CPU 寄存器 · 大厨大脑",
            "约 0.3 ns（闪电级）",
            0.08,
            p.green,
            "每秒算几十亿次，但同时只记得住眼前三五个数字。",
            p,
        ))
        .child(bar_row(
            "内存 RAM · 手边储物柜",
            "约 100 ns（慢 ~300 倍）",
            0.34,
            p.blue,
            "伸手就能拿到，正在跑的程序都在这里；一断电全清空。",
            p,
        ))
        .child(bar_row(
            "硬盘 SSD · 楼下大冷库",
            "约 100,000 ns（慢 ~30 万倍）",
            1.0,
            p.amber,
            "断电永存海量文件，但太慢；运行前要先搬进手边内存。",
            p,
        ))
        .child(
            div()
                .pt(px(6.))
                .border_t_1()
                .border_color(p.line_soft)
                .flex()
                .items_center()
                .gap(px(8.))
                .font_family(p.mono)
                .text_size(px(11.))
                .text_color(p.muted)
                .child("启动顺序：")
                .child(chip("SSD 冷库", p.page, p.ink, p.line, p))
                .child("→")
                .child(chip("RAM 储物柜", blue_soft(p), blue_ink(p), p.blue, p))
                .child("→")
                .child(chip("CPU 极速运算", p.green_soft, p.green_ink, p.green, p)),
        )
        .into_any_element()
}

fn fig_copy_vs_ref(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(10.))
        .child(
            div()
                .w_full()
                .flex()
                .items_center()
                .gap(px(6.))
                .child(cell_box("0x1000", "32", false, p))
                .child(cell_box("0x1004", "1000页厚书", true, p))
                .child(cell_box("0x1008", "96", false, p))
                .child(cell_box("0x100C", "空", false, p)),
        )
        .child(compare_two(
            "笨办法",
            "整本拷贝 Copy",
            &[
                "把 1000 页书完整复印一份再递过去",
                "× 占双倍内存，大文件拷贝极慢",
            ],
            true,
            "聪明办法",
            "8 字节门牌纸条（引用 &）",
            &[
                "小纸条只写「在 0x1004 号柜」",
                "✓ 零复印、固定 8 字节，瞬间传过去",
            ],
            p,
        ))
        .into_any_element()
}

fn fig_stack_vs_heap(p: &ProPalette) -> AnyElement {
    let stack_box = panel(p)
        .flex_1()
        .min_w_0()
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .child(
                    div()
                        .text_size(px(12.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.ink)
                        .child("栈 Stack（洗碗池一摞盘子）"),
                )
                .child(chip("极快", p.green_soft, p.green_ink, p.green, p)),
        )
        .child(
            div()
                .flex()
                .flex_col()
                .gap(px(4.))
                .pt(px(2.))
                .child(
                    div()
                        .px(px(10.))
                        .py(px(5.))
                        .rounded(px(5.))
                        .border_1()
                        .border_color(p.blue)
                        .bg(blue_soft(p))
                        .font_family(p.mono)
                        .text_size(px(11.))
                        .text_color(blue_ink(p))
                        .child("#3 temp = 42   ← 栈顶（结束唰地收回）"),
                )
                .child(
                    div()
                        .px(px(10.))
                        .py(px(5.))
                        .rounded(px(5.))
                        .border_1()
                        .border_color(p.line)
                        .bg(p.side_tint)
                        .font_family(p.mono)
                        .text_size(px(11.))
                        .text_color(p.ink)
                        .child("#2 score = 96"),
                )
                .child(
                    div()
                        .px(px(10.))
                        .py(px(5.))
                        .rounded(px(5.))
                        .border_1()
                        .border_color(p.line)
                        .bg(p.side_tint)
                        .font_family(p.mono)
                        .text_size(px(11.))
                        .text_color(p.muted)
                        .child("#1 main() 根帧"),
                ),
        );

    let heap_box = panel(p)
        .flex_1()
        .min_w_0()
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .child(
                    div()
                        .text_size(px(12.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.ink)
                        .child("堆 Heap（自助大仓库）"),
                )
                .child(chip("慢且易错", p.amber_soft, p.amber_ink, p.amber, p)),
        )
        .child(
            div()
                .flex()
                .flex_wrap()
                .gap(px(5.))
                .pt(px(2.))
                .child(chip("A区: 订单", p.amber_soft, p.amber_ink, p.amber, p))
                .child(chip("空隙碎片", p.subtle, p.faint, p.line, p))
                .child(chip("C区: 列表", p.amber_soft, p.amber_ink, p.amber, p))
                .child(chip("空隙", p.subtle, p.faint, p.line, p))
                .child(chip("F区: 文本", p.amber_soft, p.amber_ink, p.amber, p)),
        )
        .child(
            div()
                .text_size(px(11.))
                .line_height(px(17.))
                .text_color(p.muted)
                .child("每次变长都要找管理员申请 (malloc) 并手动退租 (free)，东一块西一块。"),
        );

    div()
        .w_full()
        .flex()
        .items_stretch()
        .gap(px(10.))
        .child(stack_box)
        .child(heap_box)
        .into_any_element()
}

fn fig_cache_line(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(10.))
        .child(
            div()
                .flex()
                .flex_col()
                .gap(px(5.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .text_size(px(12.))
                                .font_weight(FontWeight::MEDIUM)
                                .text_color(p.green_ink)
                                .child("✓ 连续紧密排列（1 次抓取，4 格全命中 CPU 缓存）"),
                        )
                        .child(chip("Cache HIT", p.green_soft, p.green_ink, p.green, p)),
                )
                .child(
                    div()
                        .p(px(6.))
                        .rounded(px(8.))
                        .border_1()
                        .border_color(p.green)
                        .bg(p.green_soft)
                        .flex()
                        .gap(px(6.))
                        .child(cell_box("0x1000", "A", true, p))
                        .child(cell_box("0x1004", "B", true, p))
                        .child(cell_box("0x1008", "C", true, p))
                        .child(cell_box("0x100C", "D", true, p)),
                ),
        )
        .child(
            div()
                .flex()
                .flex_col()
                .gap(px(5.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .text_size(px(12.))
                                .font_weight(FontWeight::MEDIUM)
                                .text_color(p.red_ink)
                                .child("× 指针跳来跳去（东跑西跑，反复空跑内存）"),
                        )
                        .child(chip("Cache MISS", p.red_soft, p.red_ink, p.red, p)),
                )
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap(px(6.))
                        .child(cell_box("0x1000", "A →", false, p))
                        .child(arrow_right(p))
                        .child(cell_box("0x8420", "B →", false, p))
                        .child(arrow_right(p))
                        .child(cell_box("0x3F90", "C →", false, p))
                        .child(arrow_right(p))
                        .child(cell_box("0xC108", "D", false, p)),
                ),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 02
// ===========================================================================

fn fig_heap_disasters(p: &ProPalette) -> AnyElement {
    let items = [
        ("惨案 1 · 内存泄漏", "只租不还", "柜子越占越满，程序跑久了直接卡死崩掉。"),
        ("惨案 2 · 悬垂指针", "还了还乱翻", "旧纸条指向已转租给别人的柜子，酿成高危漏洞。"),
        ("惨案 3 · 数组越界", "砸穿隔壁墙", "只租了 0..2 号格，硬写 5 号格把邻居数据写烂。"),
    ];
    let mut row = div().w_full().flex().items_stretch().gap(px(8.));
    for &(tag, title, desc) in &items {
        row = row.child(
            tinted_panel(p.red_soft, p.red)
                .flex_1()
                .min_w_0()
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(10.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.red_ink)
                        .child(tag),
                )
                .child(
                    div()
                        .text_size(px(12.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.ink)
                        .child(title),
                )
                .child(
                    div()
                        .text_size(px(11.5))
                        .line_height(px(18.))
                        .text_color(p.text)
                        .child(desc),
                ),
        );
    }
    row.into_any_element()
}

fn fig_four_schools(p: &ProPalette) -> AnyElement {
    let lanes = [
        ("C / C++", "手动租还", "极快，但极易踩坑崩溃", p.red, 0.25),
        ("Java / Go", "GC 保洁阿姨", "省心，但会突然 STW 卡顿", p.amber, 0.58),
        ("Rust", "严格保安 'a", "零 GC 安全，但心智负担较重", p.blue, 0.78),
        ("K 语言", "专属数据栈 + 根", "零 GC、免写 'a、扩容永不搬家", p.green, 0.96),
    ];
    let mut col = div().w_full().flex().flex_col().gap(px(8.));
    for &(name, sub, desc, fill, pct) in &lanes {
        col = col.child(bar_row(name, sub, pct, fill, desc, p));
    }
    col.into_any_element()
}

fn fig_compile_vs_runtime(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("1. 写完代码"))
                .child(div().text_size(px(11.)).text_color(p.muted).child("开发阶段")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("2. 编译期安检"))
                .child(div().text_size(px(11.)).text_color(p.ink).child("0 ms 运行开销拦错")),
        )
        .child(arrow_right(p))
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("3. 用户运行"))
                .child(div().text_size(px(11.)).text_color(p.muted).child("稳且极速不闪退")),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 03
// ===========================================================================

fn fig_ring_privilege(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .rounded(px(10.))
        .border_1()
        .border_color(p.line)
        .bg(p.page)
        .p(px(12.))
        .flex()
        .flex_col()
        .gap(px(10.))
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .child(
                    div()
                        .text_size(px(12.))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.ink)
                        .child("外圈 · 用户态 User Mode（微信 / 浏览器 / 你的 K 程序）"),
                )
                .child(chip("普通租客", p.subtle, p.muted, p.line, p)),
        )
        .child(
            div()
                .flex()
                .items_center()
                .gap(px(8.))
                .px(px(10.))
                .py(px(6.))
                .rounded(px(6.))
                .bg(blue_soft(p))
                .border_1()
                .border_color(p.blue)
                .child(div().font_family(p.mono).text_size(px(11.)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("↓ 系统调用 Syscall"))
                .child(div().text_size(px(11.5)).text_color(p.ink).child("按门铃递条子请物业代办读文件 / 发网络")),
        )
        .child(
            tinted_panel(p.side_tint, p.line_strong)
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .text_size(px(12.))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(p.ink)
                                .child("核心 · 内核态 Kernel Mode（操作系统大总管）"),
                        )
                        .child(chip("唯一碰硬件", p.ink, p.page, p.ink, p)),
                )
                .child(
                    div()
                        .flex()
                        .gap(px(6.))
                        .child(chip("CPU 调度", p.page, p.ink, p.line, p))
                        .child(chip("内存分配", p.page, p.ink, p.line, p))
                        .child(chip("硬盘读写", p.page, p.ink, p.line, p))
                        .child(chip("网卡通信", p.page, p.ink, p.line, p)),
                ),
        )
        .into_any_element()
}

fn fig_proc_thread_coro(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_stretch()
        .gap(px(10.))
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("进程 A · 独立办公室"))
                .child(
                    div()
                        .flex()
                        .gap(px(6.))
                        .child(
                            div()
                                .flex_1()
                                .p(px(8.))
                                .rounded(px(6.))
                                .bg(blue_soft(p))
                                .border_1()
                                .border_color(p.blue)
                                .flex()
                                .flex_col()
                                .gap(px(4.))
                                .child(div().text_size(px(11.)).font_weight(FontWeight::MEDIUM).text_color(blue_ink(p)).child("线程 1（多核）"))
                                .child(
                                    div()
                                        .flex()
                                        .gap(px(4.))
                                        .child(chip("协程1", p.page, p.ink, p.line, p))
                                        .child(chip("协程2", p.page, p.ink, p.line, p)),
                                ),
                        )
                        .child(
                            div()
                                .flex_1()
                                .p(px(8.))
                                .rounded(px(6.))
                                .bg(p.side_tint)
                                .border_1()
                                .border_color(p.line)
                                .flex()
                                .flex_col()
                                .gap(px(4.))
                                .child(div().text_size(px(11.)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child("线程 2（多核）"))
                                .child(chip("协程3", p.page, p.ink, p.line, p)),
                        ),
                ),
        )
        .child(
            panel(p)
                .w(px(160.))
                .flex_shrink_0()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("进程 B · 另一间"))
                .child(div().text_size(px(11.)).line_height(px(17.)).text_color(p.muted).child("彻底上锁隔离，互不偷看对方内存。")),
        )
        .into_any_element()
}

fn fig_lock_vs_isolation(p: &ProPalette) -> AnyElement {
    compare_two(
        "传统多线程",
        "共用一块白板，靠锁硬扛",
        &[
            "员工 A / B 同时改余额 → 数据竞争丢钱",
            "互相死攥红笔蓝笔 → 死锁永远卡住",
        ],
        true,
        "K thread_fn",
        "独立单间 + 传送带传包裹",
        &[
            "每条线程独享内存，零共享白板",
            "只传扁平消息包裹 → 彻底免锁零死锁",
        ],
        p,
    )
}

fn fig_virtual_memory(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(10.))
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("虚拟地址地图（100 GB 画饼）"))
                .child(
                    div()
                        .flex()
                        .gap(px(4.))
                        .child(chip("已写 4KB", p.ink, p.page, p.ink, p))
                        .child(chip("空预留", p.side_tint, p.faint, p.line, p))
                        .child(chip("空预留", p.side_tint, p.faint, p.line, p))
                        .child(chip("空预留", p.side_tint, p.faint, p.line, p)),
                ),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(p.green_soft, p.green)
                .w(px(190.))
                .flex_shrink_0()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("真实物理内存条"))
                .child(div().font_family(p.mono).text_size(px(11.5)).text_color(p.ink).child("实际只消耗 4 KB！")),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 04
// ===========================================================================

fn fig_reloc_vs_corridor(p: &ProPalette) -> AnyElement {
    compare_two(
        "传统扩容",
        "挤不下就大搬家",
        &[
            "[1][2][3] | 邻居挡路!",
            "搬去 [1001..1010] 后，旧门牌 1 号当场失效",
        ],
        true,
        "K 数据栈",
        "专属空走廊，永不搬家",
        &[
            "[1][2][3][4][5] ...... (前方数 GB 全空)",
            "1 号红苹果原地不动，引用一辈子有效！",
        ],
        p,
    )
}

fn fig_virtual_pages(p: &ProPalette) -> AnyElement {
    let mut strip = div().w_full().flex().gap(px(5.));
    for i in 0..6 {
        let used = i < 2;
        strip = strip.child(
            div()
                .flex_1()
                .py(px(8.))
                .rounded(px(6.))
                .border_1()
                .border_color(if used { p.ink } else { p.line })
                .bg(if used { p.ink } else { p.page })
                .flex()
                .flex_col()
                .items_center()
                .gap(px(2.))
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(10.))
                        .text_color(if used { p.page } else { p.muted })
                        .child(format!("页 #{i}")),
                )
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(10.))
                        .text_color(if used {
                            pro_mix_color(p.page, p.ink, 0.3)
                        } else {
                            p.faint
                        })
                        .child(if used { "4 KB" } else { "0 B" }),
                ),
        );
    }
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(8.))
        .child(strip)
        .child(
            div()
                .text_size(px(11.5))
                .text_color(p.muted)
                .child("实心格 = 已写入才分配真物理内存；空白格 = 虚拟预留，占 0 字节真内存。"),
        )
        .into_any_element()
}

fn fig_sp_rewind(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            panel(p)
                .flex_1()
                .child(div().font_family(p.mono).text_size(px(11.)).text_color(p.muted).child("进入 {"))
                .child(div().font_family(p.mono).text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("保存 SP = 0x100")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().font_family(p.mono).text_size(px(11.)).text_color(blue_ink(p)).child("push 1 万次"))
                .child(div().font_family(p.mono).text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("SP → 0x9000")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().font_family(p.mono).text_size(px(11.)).text_color(p.green_ink).child("离开 } 瞬时清零"))
                .child(div().font_family(p.mono).text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("SP ← 0x100 (1 指令)")),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 05
// ===========================================================================

fn fig_scatter_vs_inline(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(10.))
        .child(bar_row(
            "K 语言（一整条内联压缩饼干）",
            "29 字节 · 0 次堆分配",
            0.18,
            p.green,
            "[id | \"alice\" | item1 | item2] 紧挨着连续平铺，0 根指针！",
            p,
        ))
        .child(bar_row(
            "Rust（String + Vec<Item>）",
            "153 字节 · 4 次堆分配",
            0.95,
            p.amber,
            "订单盒 + 客户名堆块 + 商品表堆块 + 商品名堆块，来回跳指针。",
            p,
        ))
        .child(bar_row(
            "C++（std::string + vector）",
            "160 字节 · 1~4 次堆分配",
            1.0,
            p.red,
            "多段堆内存与长度/容量头部开销，缓存命中率大幅下降。",
            p,
        ))
        .into_any_element()
}

fn fig_size_classes(p: &ProPalette) -> AnyElement {
    let classes = [
        ("1. Fixed", "固定尺寸", "i32 / f64 / 引用", "寄存器或调用栈"),
        ("2. Variable", "造完定型", "u8[] 成品文本", "紧凑内联数据栈"),
        ("3. Resizable", "可增长", "T[>..] / T[>..<]", "独占数据栈顶部"),
        ("4. Root", "根管家", "打包多个可增长表", "局部或全局变量"),
    ];
    let mut row = div().w_full().flex().items_stretch().gap(px(6.));
    for &(tag, title, ex, place) in &classes {
        row = row.child(
            panel(p)
                .flex_1()
                .min_w_0()
                .child(div().font_family(p.mono).text_size(px(10.5)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child(tag))
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child(title))
                .child(div().font_family(p.mono).text_size(px(10.5)).text_color(p.muted).child(ex))
                .child(div().text_size(px(10.5)).text_color(p.text).child(place)),
        );
    }
    row.into_any_element()
}

fn fig_explicit_copy(p: &ProPalette) -> AnyElement {
    compare_two(
        "静默拷贝陷阱",
        "b = big_data; (传统隐式复制)",
        &[
            "看起来只是一行简单赋值",
            "× 背后默默把 100 MB 整份复印一遍",
        ],
        true,
        "K 显式规矩",
        "copy(a) 才复制，否则零拷贝",
        &[
            "var c = a; → 零拷贝绑定",
            "var b = copy(a); → 亲眼可见才复印",
        ],
        p,
    )
}

// ===========================================================================
// Ch 06
// ===========================================================================

fn fig_seven_brackets(p: &ProPalette) -> AnyElement {
    let groups = [
        ("固定与上限盒（内联）", &["T[4] 鸡蛋盒", "T[..8] 8格铅笔盒", "T[..] 定制上限"][..], false),
        ("封口定型袋（内联）", &["T[] 真空封口袋", "T[varint] 超薄压缩"][..], false),
        ("动态车队（占数据栈）", &["T[>..] 只增主力", "T[>..<] 伸缩栈"][..], true),
    ];
    let mut col = div().w_full().flex().flex_col().gap(px(8.));
    for &(title, items, stack) in &groups {
        let mut chips = div().flex().flex_wrap().gap(px(6.));
        for &it in items {
            chips = chips.child(if stack {
                chip(it, blue_soft(p), blue_ink(p), p.blue, p)
            } else {
                chip(it, p.page, p.ink, p.line, p)
            });
        }
        col = col.child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .gap(px(8.))
                .child(div().text_size(px(12.)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(title))
                .child(chips),
        );
    }
    col.into_any_element()
}

fn fig_zero_copy_slice(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(8.))
        .child(
            div()
                .w_full()
                .flex()
                .gap(px(5.))
                .child(cell_box("[0]", "88", false, p))
                .child(cell_box("[1]", "95", true, p))
                .child(cell_box("[2]", "72", true, p))
                .child(cell_box("[3]", "91", false, p)),
        )
        .child(
            div()
                .px(px(10.))
                .py(px(7.))
                .rounded(px(6.))
                .border_1()
                .border_color(p.green)
                .bg(p.green_soft)
                .flex()
                .items_center()
                .justify_between()
                .child(div().font_family(p.mono).text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("let mid = scores[1..3]"))
                .child(div().text_size(px(11.5)).text_color(p.ink).child("仅存 { 起点=&scores[1], 长度=2 } · 0 字节复印")),
        )
        .into_any_element()
}

fn fig_stack_occupancy(p: &ProPalette) -> AnyElement {
    compare_two(
        "其余 5 种数组",
        "不占独立走廊",
        &[
            "[4] / [] / [varint] / [..8] / [..]",
            "乖乖内联在载体或结构体肚子里",
        ],
        false,
        "带箭头的 2 种",
        "独占一条数据栈走廊",
        &[
            "[>..]（只增）与 [>..<]（可增可减）",
            "想腾出走廊？用 copy() 封口成 [] 即可",
        ],
        p,
    )
}

// ===========================================================================
// Ch 07
// ===========================================================================

fn fig_library_return(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(8.))
        .child(bar_row(
            "图书馆（源头变量 outer 存活期）",
            "08:00 — 22:00",
            0.82,
            p.ink,
            "",
            p,
        ))
        .child(bar_row(
            "✓ 合法借书条 r（在闭馆前用完）",
            "09:00 — 18:00",
            0.54,
            p.green,
            "纸条寿命 <= 书架寿命 → 编译通过",
            p,
        ))
        .child(bar_row(
            "× 逃逸纸条 bad（带出闭馆后继续用）",
            "09:00 — 23:30 越界!",
            1.0,
            p.red,
            "纸条比书架活得久 → 编译期当场拦下！",
            p,
        ))
        .into_any_element()
}

fn fig_root_inference(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            panel(p)
                .flex_1()
                .child(div().font_family(p.mono).text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("outer (长命)"))
                .child(div().font_family(p.mono).text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.red_ink).child("inner (短命)")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().font_family(p.mono).text_size(px(11.)).text_color(blue_ink(p)).child("编译器自动贴标签"))
                .child(div().font_family(p.mono).text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("roots(w) = {outer, inner}")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(p.red_soft, p.red)
                .flex_1()
                .child(div().text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.red_ink).child("inner 离开 } 时"))
                .child(div().text_size(px(11.)).text_color(p.ink).child("w 若想逃出，立刻精准报警")),
        )
        .into_any_element()
}

fn fig_root_monomorph(p: &ProPalette) -> AnyElement {
    compare_two(
        "手动生命周期",
        "人类手写 <'a> 标注",
        &[
            "fn longest<'a>(x: &'a str, y: &'a str) -> &'a str",
            "× 代码长满尖括号，新手一头雾水",
        ],
        true,
        "K 按根单态化",
        "不写 'a，编译器自动特化检查",
        &[
            "fn longest(x: u8[:], y: u8[:]) -> u8[:]",
            "✓ A / B 两处调用各自代入真实根精准验证",
        ],
        p,
    )
}

fn fig_no_exclusive_borrow(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_stretch()
        .gap(px(10.))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("1. 允许多个同向引用"))
                .child(div().text_size(px(11.5)).line_height(px(18.)).text_color(p.ink).child("线程不共享内存且数组永不搬家，写树与图结构不再被排他借用卡住。")),
        )
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("2. const 只读自动推导"))
                .child(div().text_size(px(11.5)).line_height(px(18.)).text_color(p.ink).child("可写 → 只读（收紧）随时允许；只读 → 可写（放大）编译期拦住。")),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 08
// ===========================================================================

fn fig_zero_config_cmd(p: &ProPalette) -> AnyElement {
    let cmds = [
        ("k hello.k", "秒跑脚本", "内置 TinyCC 毫秒直出"),
        ("k check hello.k", "极速体检", "查类型、根与越界消除"),
        ("k build hello.k", "高速发布", "生成原生可执行文件"),
    ];
    let mut row = div().w_full().flex().items_stretch().gap(px(8.));
    for &(cmd, title, desc) in &cmds {
        row = row.child(
            panel(p)
                .flex_1()
                .min_w_0()
                .child(div().font_family(p.mono).text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child(format!("$ {cmd}")))
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child(title))
                .child(div().text_size(px(11.)).text_color(p.muted).child(desc)),
        );
    }
    row.into_any_element()
}

fn fig_guard_defer_flow(p: &ProPalette) -> AnyElement {
    let steps = [
        ("1. 入口安检", "guard b != 0 else { return 0, false; }", p.amber_soft, p.amber, p.amber_ink),
        ("2. 登记扫尾", "defer close(file);   // 离开大括号必执行", blue_soft(p), p.blue, blue_ink(p)),
        ("3. 平直主干", "正常业务逻辑，零深层 if 嵌套缩进！", p.green_soft, p.green, p.green_ink),
    ];
    let mut col = div().w_full().flex().flex_col().gap(px(6.));
    for &(tag, code, bg, border, fg) in &steps {
        col = col.child(
            div()
                .px(px(12.))
                .py(px(8.))
                .rounded(px(7.))
                .border_1()
                .border_color(border)
                .bg(bg)
                .flex()
                .items_center()
                .justify_between()
                .gap(px(10.))
                .child(div().text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(fg).child(tag))
                .child(div().font_family(p.mono).text_size(px(11.)).text_color(p.ink).child(code)),
        );
    }
    col.into_any_element()
}

fn fig_euclid_mod(p: &ProPalette) -> AnyElement {
    compare_two(
        "C / Java 取模",
        "(-7) % 3 == -1",
        &[
            "算出负数下标 arr[-1]",
            "× 直接触发越界或绕圈 Bug",
        ],
        true,
        "K 欧几里得取模",
        "(-7) % 3 == 2",
        &[
            "结果永远落在合法区间 0..3 内",
            "✓ 既防越界，又帮编译器自动提速",
        ],
        p,
    )
}

// ===========================================================================
// Ch 09
// ===========================================================================

fn fig_fixed_vs_var_enum(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(10.))
        .child(bar_row(
            "传统固定枚举 Shape（统按最大 Rect 发 17B 大箱）",
            "Dot: 17B · Circle: 17B · Rect: 17B",
            1.0,
            p.red,
            "存 100 万个 Dot 时，94% 的空间全在装空气！",
            p,
        ))
        .child(bar_row(
            "K 可变模式 Shape..（量体裁衣紧贴排布）",
            "Dot: 1B · Circle: 9B · Rect: 17B",
            0.28,
            p.green,
            "内存立省 4 倍，且永不变身，支持 & 借用内部字段原地修改。",
            p,
        ))
        .into_any_element()
}

fn fig_rel_offset_4b(p: &ProPalette) -> AnyElement {
    compare_two(
        "64 位绝对指针",
        "8 字节（占双倍 + 不可存盘）",
        &[
            "0x00007FF812A40020",
            "× 重启换地址即失效，没法整块存硬盘",
        ],
        true,
        "K 相对引用 <u32>",
        "仅 4 字节（存「往前走几步」）",
        &[
            "+24 bytes（0 直接代表 null）",
            "✓ 体积减半，整棵树搬进硬盘照样有效",
        ],
        p,
    )
}

fn fig_dispatch_no_vtable(p: &ProPalette) -> AnyElement {
    compare_two(
        "传统 OOP 虚表",
        "obj → vptr → vtable → fn",
        &[
            "每个对象额外背 8 字节虚表指针",
            "× 运行时两次间接跳转，难以内联",
        ],
        true,
        "K 分派函数",
        "tag → 直接跳转目标函数",
        &[
            "按变体写同名 fn area(s: Shape.Circle)",
            "✓ 编译期查漏补缺，零虚表可内联",
        ],
        p,
    )
}

// ===========================================================================
// Ch 10
// ===========================================================================

fn fig_slot_pool_cycle(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .flex_col()
        .gap(px(8.))
        .child(
            div()
                .w_full()
                .flex()
                .gap(px(6.))
                .child(cell_box("柜 #0", "怪物A", true, p))
                .child(cell_box("柜 #1", "空(复用)", false, p))
                .child(cell_box("柜 #2", "怪物C", true, p))
                .child(cell_box("柜 #3", "空(复用)", false, p)),
        )
        .child(
            div()
                .px(px(10.))
                .py(px(6.))
                .rounded(px(6.))
                .bg(blue_soft(p))
                .border_1()
                .border_color(p.blue)
                .font_family(p.mono)
                .text_size(px(11.))
                .text_color(blue_ink(p))
                .child("空闲登记表 Freelist = [ #1, #3 ]  →  新对象优先复用 #1，底层内存永不悬空"),
        )
        .into_any_element()
}

fn fig_return_from_elevator(p: &ProPalette) -> AnyElement {
    compare_two(
        "爬 8 层楼梯",
        "每层都写 if err != nil / ?",
        &[
            "8F parse_age → 7F → ... → 2F → 1F load",
            "× 中间 6 层被迫改签名层层传话",
        ],
        true,
        "K 直达电梯",
        "return 0, err from load;",
        &[
            "8F 出错直接一步落到 1F load 前台",
            "✓ 沿途自动退回数据栈，中间层零污染",
        ],
        p,
    )
}

// ===========================================================================
// Ch 11
// ===========================================================================

fn fig_cookie_cutter(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("编译期模具"))
                .child(div().font_family(p.mono).text_size(px(11.5)).text_color(p.ink).child("fn twice(x) { x + x }")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("上线前压出专属版"))
                .child(div().font_family(p.mono).text_size(px(11.)).text_color(p.ink).child("twice_i64(5) · twice_f64(1.5)"))
                .child(div().text_size(px(10.5)).text_color(p.muted).child("运行时模具消失，零额外开销")),
        )
        .into_any_element()
}

fn fig_recursion_ctx(p: &ProPalette) -> AnyElement {
    compare_two(
        "每层新开走廊",
        "编译期算不出要开几条栈",
        &[
            "递归 1000 层 → 需要 1000 条数据栈",
            "× 违背静态确定 N 条走廊原则",
        ],
        true,
        "共享上下文 Ctx&",
        "外层建好表，递归只传轻引用",
        &[
            "recursive fn walk(c: Ctx&, node)",
            "✓ 递归帧极轻，退出外层函数一键全清",
        ],
        p,
    )
}

// ===========================================================================
// Ch 12
// ===========================================================================

fn fig_thread_conveyor(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("主线程工作间"))
                .child(div().text_size(px(11.)).text_color(p.muted).child("独立数据栈 + 独立全局副本")),
        )
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .w(px(165.))
                .flex_shrink_0()
                .items_center()
                .child(div().font_family(p.mono).text_size(px(11.)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("qput → qget<T>"))
                .child(div().text_size(px(10.5)).text_color(p.ink).child("扁平值传送带 · 零锁")),
        )
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("thread_fn 工作间"))
                .child(div().text_size(px(11.)).text_color(p.muted).child("零共享内存，绝不死锁")),
        )
        .into_any_element()
}

fn fig_zero_copy_bytes(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("连续内联内存"))
                .child(div().text_size(px(10.5)).text_color(p.muted).child("含 4B 相对偏移")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().font_family(p.mono).text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("to_bytes()"))
                .child(div().text_size(px(10.5)).text_color(p.ink).child("整块直写硬盘")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().font_family(p.mono).text_size(px(11.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("from_bytes()"))
                .child(div().text_size(px(10.5)).text_color(p.ink).child("验签防篡改 · 零解析")),
        )
        .into_any_element()
}

fn fig_c_interop(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("K 调 C（extern fn）"))
                .child(div().text_size(px(11.)).text_color(p.ink).child("直接调系统库 / CUDA / ONNX，切片零拷贝直传")),
        )
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("C 调 K（export fn）"))
                .child(div().text_size(px(11.)).text_color(p.ink).child("生成标准 .h 头文件，k_init / k_exit 一键收放")),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 13
// ===========================================================================

fn fig_compiler_pipeline(p: &ProPalette) -> AnyElement {
    let stages = [
        ("1", "解析"),
        ("2", "消解"),
        ("3", "类型/根"),
        ("4", "优化"),
        ("5", "BCE消界"),
        ("6", "生成C"),
        ("7", "执行"),
    ];
    let mut row = div().w_full().flex().flex_wrap().items_center().gap(px(5.));
    for (i, &(n, name)) in stages.iter().enumerate() {
        if i > 0 {
            row = row.child(arrow_right(p));
        }
        let hi = i == 2 || i == 4;
        row = row.child(
            div()
                .px(px(8.))
                .py(px(5.))
                .rounded(px(6.))
                .border_1()
                .border_color(if hi { p.blue } else { p.line })
                .bg(if hi { blue_soft(p) } else { p.page })
                .flex()
                .items_center()
                .gap(px(4.))
                .child(div().font_family(p.mono).text_size(px(10.5)).text_color(if hi { blue_ink(p) } else { p.muted }).child(n))
                .child(div().text_size(px(11.5)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(name)),
        );
    }
    row.into_any_element()
}

fn fig_three_backends(p: &ProPalette) -> AnyElement {
    let paths = [
        ("TinyCC 内置", "毫秒秒跑", "开发调试零安装", p.green),
        ("Native C -O2", "极致原生性能", "发布与多线程主力", p.blue),
        ("WASI 沙箱", "安全跨平台", "云端插件按目录授权", p.amber),
    ];
    let mut row = div().w_full().flex().items_stretch().gap(px(8.));
    for &(name, tag, desc, accent) in &paths {
        row = row.child(
            panel(p)
                .flex_1()
                .min_w_0()
                .child(div().w(px(24.)).h(px(3.)).rounded_full().bg(accent))
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child(name))
                .child(div().text_size(px(11.5)).font_weight(FontWeight::MEDIUM).text_color(p.text).child(tag))
                .child(div().text_size(px(11.)).text_color(p.muted).child(desc)),
        );
    }
    row.into_any_element()
}

// ===========================================================================
// Ch 14
// ===========================================================================

fn fig_async_bookmark(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(
            panel(p)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.ink).child("任务 A 遇 await"))
                .child(div().text_size(px(11.)).text_color(p.muted).child("局部状态存进任务帧「夹书签」")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("CPU 切去跑任务 B"))
                .child(div().text_size(px(11.)).text_color(p.ink).child("绝不傻等网络，单线程扛万并发")),
        )
        .child(arrow_right(p))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("回复到达"))
                .child(div().text_size(px(11.)).text_color(p.ink).child("翻开书签原地继续")),
        )
        .into_any_element()
}

fn fig_lsp_loop(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(8.))
        .child(chip("未保存草稿", p.page, p.ink, p.line, p))
        .child(arrow_right(p))
        .child(chip("同一套前端检查器", blue_soft(p), blue_ink(p), p.blue, p))
        .child(arrow_right(p))
        .child(chip("过期自动取消", p.page, p.muted, p.line, p))
        .child(arrow_right(p))
        .child(chip("毫秒级红线/补全", p.green_soft, p.green_ink, p.green, p))
        .into_any_element()
}

fn fig_cordis_bike(p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .flex()
        .items_stretch()
        .gap(px(10.))
        .child(
            tinted_panel(p.green_soft, p.green)
                .flex_1()
                .child(div().text_size(px(12.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.green_ink).child("默认纯净 K 核心（单车）"))
                .child(div().text_size(px(11.5)).line_height(px(18.)).text_color(p.ink).child("K_ENABLE_CORDIS=OFF：零额外依赖，干干净净的语言与工具链。")),
        )
        .child(
            tinted_panel(blue_soft(p), p.blue)
                .flex_1()
                .child(div().text_size(px(12.5)).font_weight(FontWeight::SEMIBOLD).text_color(blue_ink(p)).child("+ 按需插拔 Cordis（电动套件）"))
                .child(div().text_size(px(11.5)).line_height(px(18.)).text_color(p.ink).child("通过薄 SPI 挂载 Python / TS / ONNX 推理与不停机热替换。")),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 15
// ===========================================================================

fn fig_tradeoff_balance(p: &ProPalette) -> AnyElement {
    compare_two(
        "明确边界（6 条取舍）",
        "清楚什么刻意不做",
        &[
            "显式思考作用域归属与拷贝",
            "无隐式堆、无面向对象继承、递归需传 Ctx&",
        ],
        false,
        "换来的极致红利",
        "简单、飞快、内存省一半",
        &[
            "零 GC 卡顿、无需写 'a 标注",
            "永不搬家的数据栈 + 紧密内联高速缓存",
        ],
        p,
    )
}

fn fig_capstone_flow(p: &ProPalette) -> AnyElement {
    let steps = [
        ("原始成绩文本", "u8[:]"),
        ("零拷贝切分", "split_once"),
        ("数据栈存储", "Student[>..]"),
        ("尾随块排序", "sort { a, b => }"),
        ("走出 } 清零", "O(1) SP 归零"),
    ];
    let mut row = div().w_full().flex().flex_wrap().items_center().gap(px(5.));
    for (i, &(label, code)) in steps.iter().enumerate() {
        if i > 0 {
            row = row.child(arrow_right(p));
        }
        row = row.child(
            div()
                .px(px(8.))
                .py(px(6.))
                .rounded(px(6.))
                .border_1()
                .border_color(if i == 4 { p.green } else { p.line })
                .bg(if i == 4 { p.green_soft } else { p.page })
                .flex()
                .flex_col()
                .gap(px(1.))
                .child(div().text_size(px(11.)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(label))
                .child(div().font_family(p.mono).text_size(px(10.)).text_color(if i == 4 { p.green_ink } else { p.muted }).child(code)),
        );
    }
    row.into_any_element()
}
