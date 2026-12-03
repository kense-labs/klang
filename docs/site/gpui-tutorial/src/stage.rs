//! 16 bespoke minimalist interactive GPUI concept simulators — one for every chapter (00–15).
//!
//! Strictly monochrome KUI craft (DESIGN.md): pure surfaces, 1px hairlines, crisp Fira Code metrics,
//! restrained single highlight, and tactile interactive controls.

use std::rc::Rc;

use gpui::{prelude::*, *};
use kui::components::pro_chrome::{ProPalette, pro_mix_color, pro_tactile};

use crate::vm::VarSnap;

#[derive(Clone, Debug)]
pub struct StageInspect {
    pub title: &'static str,
    pub desc: String,
    pub term: Option<&'static str>,
}

/// Interactive simulator state held by the tutorial view and reset cleanly on chapter switch.
#[derive(Clone, Debug, Default)]
pub struct SimState {
    pub tab: usize,
    pub sub: usize,
    pub count: usize,
    pub flag: bool,
    pub slots: [Option<&'static str>; 4],
}

impl SimState {
    pub fn for_chapter(idx: usize) -> Self {
        Self {
            tab: 0,
            sub: 0,
            count: match idx {
                1 => 2, // stack plates
                4 => 3, // corridor apples
                _ => 0,
            },
            flag: false,
            slots: [Some("Item#10"), Some("Item#11"), None, None],
        }
    }
}

pub struct StageData<'a> {
    pub lesson_idx: usize,
    pub sim: &'a SimState,
    pub vars: &'a [VarSnap],
    pub outputs: &'a [String],
    pub has_error: bool,
}

#[derive(Clone, Copy, Debug)]
pub enum SimCmd {
    SetTab(usize),
    SetSub(usize),
    ToggleFlag,
    IncCount(usize),
    DecCount,
    ResetCount(usize),
    JumpLesson(usize),
    PoolAlloc,
    PoolFree(usize),
    CodePreset(&'static str),
}

/// Render the bespoke interactive visual simulator for chapters 00 through 15.
pub fn render_stage<V: 'static>(
    data: &StageData<'_>,
    cx: &Context<V>,
    on_inspect: impl Fn(&mut V, StageInspect, &mut Window, &mut Context<V>) + Clone + 'static,
    on_cmd: impl Fn(&mut V, SimCmd, &mut Window, &mut Context<V>) + Clone + 'static,
) -> AnyElement {
    let p = ProPalette::get(cx);
    let ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)> = Rc::new(on_inspect);
    let cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)> = Rc::new(on_cmd);
    match data.lesson_idx {
        0 => stage_00_roadmap(data, &p, cx, ins, cmd),
        1 => stage_01_kitchen(data, &p, cx, ins, cmd),
        2 => stage_02_safety_gc(data, &p, cx, ins, cmd),
        3 => stage_03_office(data, &p, cx, ins, cmd),
        4 => stage_04_datastack(data, &p, cx, ins, cmd),
        5 => stage_05_inline(data, &p, cx, ins, cmd),
        6 => stage_06_arrays(data, &p, cx, ins, cmd),
        7 => stage_07_roots(data, &p, cx, ins, cmd),
        8 => stage_08_syntax(data, &p, cx, ins, cmd),
        9 => stage_09_enums(data, &p, cx, ins, cmd),
        10 => stage_10_pool_elevator(data, &p, cx, ins, cmd),
        11 => stage_11_generics(data, &p, cx, ins, cmd),
        12 => stage_12_threads_bytes(data, &p, cx, ins, cmd),
        13 => stage_13_pipeline(data, &p, cx, ins, cmd),
        14 => stage_14_ai_infra(data, &p, cx, ins, cmd),
        _ => stage_15_tradeoffs(data, &p, cx, ins, cmd),
    }
}

fn seg_btn<V: 'static>(
    id: impl Into<ElementId>,
    label: &'static str,
    active: bool,
    p: &ProPalette,
    cx: &Context<V>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
    action: SimCmd,
) -> AnyElement {
    pro_tactile(
        id,
        label,
        6.,
        if active { p.primary } else { p.page },
        if active { p.primary } else { p.hover },
        if active { p.primary } else { p.line },
        p.primary,
        active,
        div()
            .px(px(10.))
            .py(px(4.))
            .text_size(px(12.))
            .font_weight(FontWeight::MEDIUM)
            .text_color(if active { p.on_primary } else { p.text })
            .child(label),
        cx,
        move |this, w, cx| cmd(this, action, w, cx),
    )
    .into_any_element()
}

fn metric_row(label: &'static str, val: impl Into<SharedString>, p: &ProPalette) -> AnyElement {
    div()
        .w_full()
        .py(px(5.))
        .border_b_1()
        .border_color(p.line_soft)
        .flex()
        .items_center()
        .justify_between()
        .gap(px(12.))
        .child(div().text_size(px(12.)).text_color(p.muted).child(label))
        .child(
            div()
                .font_family(p.mono)
                .text_size(px(12.))
                .font_weight(FontWeight::MEDIUM)
                .text_color(p.ink)
                .child(val.into()),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 00 · 4-Part Interactive Learning Roadmap
// ===========================================================================
fn stage_00_roadmap<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let parts = [
        (
            "第一篇",
            "01–03 章",
            "打通计算机地基",
            "厨房里的 CPU/内存/栈与堆、GC 代价、写字楼内核/进程/线程/协程。",
            1usize,
        ),
        (
            "第二篇",
            "04–07 章",
            "吃透 K 语言灵魂",
            "空走廊数据栈（永不搬家）、内联省 5 倍内存、7 种数组家族、无 'a 生命周期根检查。",
            4usize,
        ),
        (
            "第三篇",
            "08–11 章",
            "掌握日常实战",
            "guard / defer / 非负 %、省 4 倍双尺寸枚举、4B 相对引用、对象池与直达电梯报错、泛型递归。",
            8usize,
        ),
        (
            "第四篇",
            "12–15 章",
            "迈向底层工程",
            "零锁线程与零成本存盘、编译器 7 站流水线与 BCE、异步任务帧/LSP/Cordis 与 6 条设计取舍。",
            12usize,
        ),
    ];
    let cur = data.sim.tab.min(3);
    let mut tabs = div().w_full().flex().gap(px(8.));
    for (i, &(tag, span, title, _, _)) in parts.iter().enumerate() {
        let on = i == cur;
        let c = cmd.clone();
        tabs = tabs.child(
            div().flex_1().min_w_0().child(pro_tactile(
                ("s0-p", i),
                title,
                8.,
                if on { p.primary } else { p.page },
                if on { p.primary } else { p.hover },
                if on { p.primary } else { p.line },
                p.primary,
                on,
                div()
                    .w_full()
                    .px(px(10.))
                    .py(px(10.))
                    .flex()
                    .flex_col()
                    .gap(px(3.))
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(10.5))
                            .text_color(if on {
                                pro_mix_color(p.on_primary, p.primary, 0.3)
                            } else {
                                p.muted
                            })
                            .child(format!("{tag} · {span}")),
                    )
                    .child(
                        div()
                            .text_size(px(12.5))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(if on { p.on_primary } else { p.ink })
                            .child(title),
                    ),
                cx,
                move |this, w, cx| c(this, SimCmd::SetTab(i), w, cx),
            )),
        );
    }

    let (_, span, title, desc, jump_to) = parts[cur];
    let c_jump = cmd;
    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(tabs)
        .child(
            div()
                .w_full()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(p.line)
                .bg(p.page)
                .flex()
                .items_center()
                .justify_between()
                .gap(px(14.))
                .child(
                    div()
                        .flex_1()
                        .flex()
                        .flex_col()
                        .gap(px(4.))
                        .child(
                            div()
                                .text_size(px(13.))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(p.ink)
                                .child(format!("{title}（{span}）")),
                        )
                        .child(div().text_size(px(12.5)).text_color(p.text).child(desc)),
                )
                .child(seg_btn(
                    "s0-jump",
                    "直接进入 →",
                    false,
                    p,
                    cx,
                    c_jump,
                    SimCmd::JumpLesson(jump_to),
                )),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 01 · Kitchen Hardware + Copy vs Reference + Stack Plates
// ===========================================================================
fn stage_01_kitchen<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let tab = data.sim.tab.min(2);
    let nav = div()
        .flex()
        .items_center()
        .gap(px(6.))
        .child(seg_btn("s1-t0", "后厨三件套", tab == 0, p, cx, cmd.clone(), SimCmd::SetTab(0)))
        .child(seg_btn("s1-t1", "拷贝 vs 纸条引用", tab == 1, p, cx, cmd.clone(), SimCmd::SetTab(1)))
        .child(seg_btn("s1-t2", "栈盘子实验", tab == 2, p, cx, cmd.clone(), SimCmd::SetTab(2)));

    let body = match tab {
        0 => {
            let cards = [
                ("CPU 寄存器", "~0.3 ns", "大厨大脑：算得飞快，同时只记三五个数字", "寄存器"),
                ("内存 RAM", "~100 ns", "手边编号柜：按门牌号存放当前食材，断电清空", "内存"),
                ("硬盘 SSD", "~100,000 ns", "楼下大冷库：断电不丢，但跑一趟太慢", "内存"),
            ];
            let mut row = div().w_full().flex().gap(px(10.));
            for (i, &(name, lat, desc, term)) in cards.iter().enumerate() {
                let ic = ins.clone();
                row = row.child(
                    div().flex_1().min_w_0().child(pro_tactile(
                        ("s1-hw", i),
                        name,
                        8.,
                        p.page,
                        p.hover,
                        p.line,
                        p.primary,
                        false,
                        div()
                            .w_full()
                            .p(px(12.))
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
                                            .text_size(px(13.))
                                            .font_weight(FontWeight::SEMIBOLD)
                                            .text_color(p.ink)
                                            .child(name),
                                    )
                                    .child(
                                        div()
                                            .font_family(p.mono)
                                            .text_size(px(11.))
                                            .text_color(p.muted)
                                            .child(lat),
                                    ),
                            )
                            .child(div().text_size(px(12.)).text_color(p.text).child(desc)),
                        cx,
                        move |this, w, cx| {
                            ic(
                                this,
                                StageInspect {
                                    title: name,
                                    desc: format!("{desc}（典型访问耗时 {lat}）。"),
                                    term: Some(term),
                                },
                                w,
                                cx,
                            );
                        },
                    )),
                );
            }
            row.into_any_element()
        }
        1 => {
            let use_ref = data.sim.flag;
            div()
                .w_full()
                .flex()
                .flex_col()
                .gap(px(12.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap(px(8.))
                        .child(seg_btn(
                            "s1-cp",
                            "笨办法：整本复印 1000 页",
                            !use_ref,
                            p,
                            cx,
                            cmd.clone(),
                            SimCmd::ToggleFlag,
                        ))
                        .child(seg_btn(
                            "s1-rf",
                            "聪明办法：8 字节门牌纸条",
                            use_ref,
                            p,
                            cx,
                            cmd,
                            SimCmd::ToggleFlag,
                        )),
                )
                .child(
                    div()
                        .p(px(14.))
                        .rounded(px(8.))
                        .border_1()
                        .border_color(if use_ref { p.primary } else { p.line })
                        .bg(p.page)
                        .flex()
                        .flex_col()
                        .gap(px(4.))
                        .child(metric_row(
                            "传递方式",
                            if use_ref {
                                "纸条写着 0x1004（引用 T&）"
                            } else {
                                "把 1000 页书完整复印一份"
                            },
                            p,
                        ))
                        .child(metric_row(
                            "传输体积",
                            if use_ref { "8 字节" } else { "4,096,000 字节" },
                            p,
                        ))
                        .child(metric_row(
                            "对方修改后",
                            if use_ref {
                                "原书页数同步更新"
                            } else {
                                "只改了复印件，原书不变"
                            },
                            p,
                        )),
                )
                .into_any_element()
        }
        _ => {
            let n = data.sim.count.clamp(1, 4);
            let labels = ["main() 根帧", "foo() 临时盘子", "bar() 临时盘子", "局部 { } 盘子"];
            let mut plates = div().w(px(230.)).flex().flex_col().gap(px(5.));
            for i in (0..n).rev() {
                let top = i + 1 == n;
                plates = plates.child(
                    div()
                        .px(px(12.))
                        .py(px(7.))
                        .rounded(px(6.))
                        .border_1()
                        .border_color(if top { p.primary } else { p.line })
                        .bg(if top { p.primary } else { p.page })
                        .flex()
                        .justify_between()
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(11.5))
                                .text_color(if top { p.on_primary } else { p.ink })
                                .child(labels[i]),
                        )
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(10.5))
                                .text_color(if top {
                                    pro_mix_color(p.on_primary, p.primary, 0.3)
                                } else {
                                    p.muted
                                })
                                .child(if top { "← 栈顶" } else { "等待" }),
                        ),
                );
            }
            div()
                .w_full()
                .flex()
                .items_center()
                .justify_between()
                .gap(px(16.))
                .child(plates)
                .child(
                    div()
                        .flex_1()
                        .flex()
                        .flex_col()
                        .gap(px(8.))
                        .child(
                            div()
                                .text_size(px(12.5))
                                .text_color(p.text)
                                .child("栈像洗碗池边一摞盘子：只能从最顶上放、最顶上收（先进后出），函数一结束自动清空。"),
                        )
                        .child(
                            div()
                                .flex()
                                .gap(px(8.))
                                .child(seg_btn(
                                    "s1-push",
                                    "+ 进入函数压栈",
                                    false,
                                    p,
                                    cx,
                                    cmd.clone(),
                                    SimCmd::IncCount(4),
                                ))
                                .child(seg_btn(
                                    "s1-pop",
                                    "退出 } 弹栈",
                                    false,
                                    p,
                                    cx,
                                    cmd,
                                    SimCmd::DecCount,
                                )),
                        ),
                )
                .into_any_element()
        }
    };

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(nav)
        .child(body)
        .into_any_element()
}

// ===========================================================================
// Ch 02 · Four Language Memory Paradigms Comparison
// ===========================================================================
fn stage_02_safety_gc<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let modes = [
        (
            "C / C++",
            "手动租还派",
            "0 ms",
            "1.0x",
            "不安全（易悬垂/泄漏）",
            "程序员靠人脑写 malloc / free，贴近硬件极快，但一疏忽就崩溃或爆漏洞。",
        ),
        (
            "Python / Go / Java",
            "保洁阿姨（GC）派",
            "10 ~ 80 ms 停顿",
            "1.5x ~ 2.5x",
            "内存安全",
            "GC 隔一会儿喊停业务代码（STW）扫垃圾，写着省心，但会掉帧或延迟尖刺。",
        ),
        (
            "Rust",
            "严格保安派",
            "0 ms",
            "1.0x",
            "编译期安全",
            "零 GC 极快且安全，但需要手写 <'a> 生命周期标注，且容器扩容搬家所以禁止借用时 push。",
        ),
        (
            "K 语言 (.k)",
            "专属走廊派",
            "0 ms（无 GC）",
            "极简内联（更省）",
            "编译期自动根检查",
            "零堆分配器 + N 条虚拟内存数据栈：扩容永不搬家，无需 <'a> 标注，退出作用域 O(1) 归零。",
        ),
    ];
    let cur = data.sim.tab.min(3);
    let mut tabs = div().flex().items_center().gap(px(6.)).flex_wrap();
    for (i, &(name, _, _, _, _, _)) in modes.iter().enumerate() {
        tabs = tabs.child(seg_btn(("s2-m", i), name, i == cur, p, cx, cmd.clone(), SimCmd::SetTab(i)));
    }
    let (name, style, stw, mem, safe, desc) = modes[cur];

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(tabs)
        .child(
            div()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(if cur == 3 { p.primary } else { p.line })
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(6.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .text_size(px(14.))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(p.ink)
                                .child(format!("{name} · {style}")),
                        ),
                )
                .child(div().text_size(px(12.5)).text_color(p.text).mb(px(4.)).child(desc))
                .child(metric_row("STW 停顿卡顿", stw, p))
                .child(metric_row("额外内存占用", mem, p))
                .child(metric_row("内存安全保障", safe, p)),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 03 · Office Model: Kernel / Process / Thread / Coroutine / K Isolated
// ===========================================================================
fn stage_03_office<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let modes = [
        (
            "系统调用",
            "租客按门铃 → 物业代办",
            "用户态程序没有硬件权限；读写磁盘/网卡必须发 Syscall 请操作系统内核代劳。",
            "权限边界：用户态 → 内核态",
        ),
        (
            "进程 Process",
            "各自独立上锁的办公室",
            "每个进程拥有完全隔离的内存空间，崩溃互不波及；但开新房间与切换最重。",
            "最适合：独立软件、沙箱强隔离",
        ),
        (
            "传统线程",
            "同屋抢同一块共享白板",
            "多核并行算得快，但员工 A 和 B 抢白板容易写丢数据（数据竞争），互等锁会死锁！",
            "痛点：需要互斥锁 Mutex 防打架",
        ),
        (
            "协程 Async",
            "统筹做饭的超级大厨",
            "烧水等待网络时立刻转身切菜，仅记几 KB 进度便签，单机轻松挂起上万并发请求。",
            "最适合：高并发网络与 AI 推理网关",
        ),
        (
            "K 零锁线程",
            "独立工作间 + 分类传送带",
            "K 的 thread_fn 彻底不共享内存！每人独立数据栈，靠类型化队列 qput/qget 传包裹。",
            "结果：0 锁、0 数据竞争、0 死锁",
        ),
    ];
    let cur = data.sim.tab.min(4);
    let mut tabs = div().flex().items_center().gap(px(6.)).flex_wrap();
    for (i, &(label, _, _, _)) in modes.iter().enumerate() {
        tabs = tabs.child(seg_btn(("s3-m", i), label, i == cur, p, cx, cmd.clone(), SimCmd::SetTab(i)));
    }
    let (label, analogy, desc, foot) = modes[cur];

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(tabs)
        .child(
            div()
                .p(px(16.))
                .rounded(px(8.))
                .border_1()
                .border_color(if cur == 4 { p.primary } else { p.line })
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(8.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .text_size(px(14.))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(p.ink)
                                .child(label),
                        )
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(11.5))
                                .text_color(p.muted)
                                .child(analogy),
                        ),
                )
                .child(div().text_size(px(13.)).text_color(p.text).child(desc))
                .child(
                    div()
                        .pt(px(6.))
                        .border_t_1()
                        .border_color(p.line_soft)
                        .font_family(p.mono)
                        .text_size(px(11.5))
                        .text_color(p.ink)
                        .child(foot),
                ),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 04 · Moving Vector vs K Empty-Corridor Data Stack Simulator
// ===========================================================================
fn stage_04_datastack<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let k_mode = data.sim.tab == 0;
    let apples = data.sim.count.clamp(0, 7);
    let moved = !k_mode && apples > 3;

    let mut slots = div().w_full().flex().items_center().gap(px(5.));
    for i in 0..7usize {
        let filled = i < apples;
        let is_first = i == 0 && filled;
        let blocked = !k_mode && i == 3 && !moved;
        let ic = ins.clone();
        slots = slots.child(
            div().flex_1().min_w_0().child(pro_tactile(
                ("s4-slot", i),
                format!("格 {i}"),
                6.,
                if is_first {
                    if moved { p.red_soft } else { p.primary }
                } else if filled {
                    p.subtle
                } else {
                    p.page
                },
                p.hover,
                if is_first {
                    if moved { p.red } else { p.primary }
                } else if blocked {
                    p.red
                } else if filled {
                    p.line_strong
                } else {
                    p.line
                },
                p.primary,
                is_first,
                div()
                    .h(px(52.))
                    .flex()
                    .flex_col()
                    .items_center()
                    .justify_center()
                    .gap(px(2.))
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(10.))
                            .text_color(if is_first && !moved {
                                pro_mix_color(p.on_primary, p.primary, 0.3)
                            } else {
                                p.muted
                            })
                            .child(format!("#{i}")),
                    )
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(11.5))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(if is_first {
                                if moved { p.red_ink } else { p.on_primary }
                            } else if blocked {
                                p.red_ink
                            } else if filled {
                                p.ink
                            } else {
                                p.faint
                            })
                            .child(if blocked {
                                "邻居占"
                            } else if is_first && moved {
                                "已搬走"
                            } else if is_first {
                                "first"
                            } else if filled {
                                "Item"
                            } else {
                                "空位"
                            }),
                    ),
                cx,
                move |this, w, cx| {
                    ic(
                        this,
                        StageInspect {
                            title: if k_mode { "K 专属数据栈走廊" } else { "传统堆数组扩容" },
                            desc: if k_mode {
                                "前方整条虚拟内存走廊全空着，追加时只需 SP 滑块 +1，0 号位 first 一辈子原地不动。".into()
                            } else {
                                "3 号格被邻居占用，装满被迫整体搬迁到远处新地址，原 first 纸条瞬间失效！".into()
                            },
                            term: Some("数据栈"),
                        },
                        w,
                        cx,
                    );
                },
            )),
        );
    }

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .gap(px(8.))
                .child(
                    div()
                        .flex()
                        .gap(px(6.))
                        .child(seg_btn("s4-k", "K 空走廊（永不搬家）", k_mode, p, cx, cmd.clone(), SimCmd::SetTab(0)))
                        .child(seg_btn("s4-vec", "传统数组（满了搬家）", !k_mode, p, cx, cmd.clone(), SimCmd::SetTab(1))),
                )
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(11.5))
                        .text_color(if moved { p.red_ink } else { p.ink })
                        .child(if apples == 0 {
                            "SP = 0（已清空）"
                        } else if moved {
                            "first 纸条已失效！"
                        } else {
                            "first 纸条 100% 有效"
                        }),
                ),
        )
        .child(slots)
        .child(
            div()
                .flex()
                .items_center()
                .gap(px(8.))
                .child(seg_btn("s4-add", "+ push 塞入新苹果", false, p, cx, cmd.clone(), SimCmd::IncCount(7)))
                .child(seg_btn("s4-clr", "走出 } ：SP 一步归零", apples == 0, p, cx, cmd, SimCmd::ResetCount(0))),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 05 · Inline Storage 29B vs Rust 153B vs C++ 160B
// ===========================================================================
fn stage_05_inline<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let rows = [
        ("K 语言（内联 + varint）", 29.0f32, "29 B · 0 次堆分配", true),
        ("Rust（String + Vec）", 153.0f32, "153 B · 4 次堆分配", false),
        ("C++（std::string/vector）", 160.0f32, "160 B · 1~4 次堆分配", false),
    ];

    let mut bars = div().w_full().flex().flex_col().gap(px(10.));
    for &(name, bytes, label, is_k) in &rows {
        let ratio = (bytes / 160.0).clamp(0.12, 1.0);
        bars = bars.child(
            div()
                .flex()
                .flex_col()
                .gap(px(4.))
                .child(
                    div()
                        .flex()
                        .justify_between()
                        .text_size(px(12.))
                        .child(
                            div()
                                .font_weight(if is_k {
                                    FontWeight::SEMIBOLD
                                } else {
                                    FontWeight::NORMAL
                                })
                                .text_color(if is_k { p.ink } else { p.text })
                                .child(name),
                        )
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(11.5))
                                .text_color(if is_k { p.ink } else { p.muted })
                                .child(label),
                        ),
                )
                .child(
                    div()
                        .w_full()
                        .h(px(10.))
                        .rounded(px(4.))
                        .bg(p.page)
                        .border_1()
                        .border_color(p.line_soft)
                        .overflow_hidden()
                        .child(
                            div()
                                .h_full()
                                .w(relative(ratio))
                                .bg(if is_k { p.primary } else { p.line_strong }),
                        ),
                ),
        );
    }

    let show_copy = data.sim.flag;
    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(bars)
        .child(
            div()
                .pt(px(10.))
                .border_t_1()
                .border_color(p.line_soft)
                .flex()
                .items_center()
                .justify_between()
                .gap(px(10.))
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(12.))
                        .text_color(p.text)
                        .child(if show_copy {
                            "var b = copy(a);  // 显式复印独立副本"
                        } else {
                            "var c = a;        // 仅按引用绑定，0 拷贝开销"
                        }),
                )
                .child(seg_btn(
                    "s5-tog",
                    if show_copy { "切回绑定 c = a" } else { "对比 copy(a)" },
                    show_copy,
                    p,
                    cx,
                    cmd,
                    SimCmd::ToggleFlag,
                )),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 06 · 7 Array Brackets Selector + Zero-Copy Slice
// ===========================================================================
fn stage_06_arrays<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let kinds = [
        ("T[4]", "4 格鸡蛋盒", "定长内联（不占数据栈）", "写死 4 个元素，适合坐标 f64[3]、小矩阵。"),
        ("T[]", "真空塑封袋", "一次定型内联", "构造那一刻定下长度，之后只看不改，零指针。"),
        ("T[varint]", "超薄压缩袋", "内联 + 1B 长度", "连长度字段也压缩成 varint，适合百万条短文本。"),
        ("T[..8]", "8 格铅笔盒", "预留上限内联", "空间焊死在结构体肚子里，最多装 8 个绝不越界。"),
        ("T[..]", "定制铅笔盒", "构造时定上限", "上限运行时决定，造完上限固定，仍紧凑内联。"),
        ("T[>..]", "空走廊车队", "独占数据栈（主力）", "只增不减、永不搬家，日志、节点池、字符串构建器首选。"),
        ("T[>..<]", "弹簧伸缩队列", "独占数据栈（可 pop）", "尾部既能 push 又能 pop，天然当作工作栈使用。"),
    ];
    let cur = data.sim.tab.min(kinds.len() - 1);
    let mut tabs = div().flex().items_center().gap(px(6.)).flex_wrap();
    for (i, &(sym, _, _, _)) in kinds.iter().enumerate() {
        tabs = tabs.child(seg_btn(("s6-k", i), sym, i == cur, p, cx, cmd.clone(), SimCmd::SetTab(i)));
    }
    let (sym, metaphor, storage, desc) = kinds[cur];
    let uses_stack = cur >= 5;

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(tabs)
        .child(
            div()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(if uses_stack { p.primary } else { p.line })
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(6.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(14.))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(p.ink)
                                .child(format!("{sym}  ·  {metaphor}")),
                        )
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(11.))
                                .text_color(if uses_stack { p.ink } else { p.muted })
                                .child(storage),
                        ),
                )
                .child(div().text_size(px(12.5)).text_color(p.text).child(desc))
                .child(
                    div()
                        .pt(px(6.))
                        .border_t_1()
                        .border_color(p.line_soft)
                        .font_family(p.mono)
                        .text_size(px(11.5))
                        .text_color(p.muted)
                        .child("无论哪种数组，套上切片 T[:] 都是零拷贝透明取景框（仅存 起点 + 长度）"),
                ),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 07 · Root-Based Lifetime Checker (Zero 'a Annotations!)
// ===========================================================================
fn stage_07_roots<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let blocked = data.sim.tab == 1;
    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(
            div()
                .flex()
                .gap(px(8.))
                .child(seg_btn("s7-ok", "安全：同层长命根", !blocked, p, cx, cmd.clone(), SimCmd::SetTab(0)))
                .child(seg_btn("s7-err", "拦截：短命 inner 逃逸", blocked, p, cx, cmd, SimCmd::SetTab(1))),
        )
        .child(
            div()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(if blocked { p.red } else { p.primary })
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(6.))
                .child(metric_row(
                    "外层接收变量 w 寿命",
                    "存活到 main() 结束",
                    p,
                ))
                .child(metric_row(
                    "编译器隐形根标签",
                    if blocked {
                        "Root(w) = { outer, inner }"
                    } else {
                        "Root(win) = { a, b }（均同层存活）"
                    },
                    p,
                ))
                .child(
                    div()
                        .pt(px(6.))
                        .text_size(px(12.5))
                        .font_weight(FontWeight::MEDIUM)
                        .text_color(if blocked { p.red_ink } else { p.ink })
                        .child(if blocked {
                            "编译期直接拦截：inner 走出 { } 就销毁，绝不准把以 inner 为根的切片存入外层 w！"
                        } else {
                            "编译期放行：所有可能的根都活得比接收者久，无需手写一行 <'a> 标注！"
                        }),
                ),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 08 · Everyday Syntax Blocks: guard / defer / multi-return / Euclidean %
// ===========================================================================
fn stage_08_syntax<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let tab = data.sim.tab.min(3);
    let items = [
        (
            "guard 保安",
            "guard b != 0 else { return 0, false; }",
            "把异常前提在函数门口直接拦下退出，后续主逻辑完全扁平，消灭五层深套 if。",
        ),
        (
            "defer 必扫",
            "defer gfx::close();",
            "打开文件或窗口后紧贴着写一句 defer，不管从哪条 return 离开，自动按后进先出收尾。",
        ),
        (
            "多返回值",
            "let q, ok = divide(17, 5);",
            "不需要包元组或包装类，函数直接 `-> i64, bool` 返回结果与成功标志。",
        ),
        (
            "非负取模 %",
            "(-7) % 3 == 2   （C / Java 为 -1）",
            "欧几里得取模保证余数恒 >= 0，拿它当数组下标永不越界，还帮 BCE 消除边界检查。",
        ),
    ];
    let mut nav = div().flex().items_center().gap(px(6.)).flex_wrap();
    for (i, &(label, _, _)) in items.iter().enumerate() {
        nav = nav.child(seg_btn(("s8-t", i), label, i == tab, p, cx, cmd.clone(), SimCmd::SetTab(i)));
    }
    let (_, code, desc) = items[tab];
    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(nav)
        .child(
            div()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(p.line)
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(8.))
                .child(
                    div()
                        .font_family(p.mono)
                        .text_size(px(12.5))
                        .font_weight(FontWeight::MEDIUM)
                        .text_color(p.ink)
                        .child(code),
                )
                .child(div().text_size(px(12.5)).text_color(p.text).child(desc)),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 09 · Dual-Size Enum (Shape vs Shape..) + 4-Byte Relative References
// ===========================================================================
fn stage_09_enums<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let compact = data.sim.tab == 1;
    let items = [
        ("Dot", 1.0f32, "1 B"),
        ("Circle { r }", 9.0f32, "9 B"),
        ("Rect { w, h }", 17.0f32, "17 B"),
    ];
    let mut rows = div().w_full().flex().flex_col().gap(px(8.));
    for &(name, real_b, tag) in &items {
        let shown = if compact { real_b } else { 17.0 };
        let ratio = (shown / 17.0).clamp(0.08, 1.0);
        rows = rows.child(
            div()
                .flex()
                .items_center()
                .gap(px(10.))
                .child(
                    div()
                        .w(px(100.))
                        .font_family(p.mono)
                        .text_size(px(11.5))
                        .text_color(p.ink)
                        .child(name),
                )
                .child(
                    div()
                        .flex_1()
                        .h(px(14.))
                        .rounded(px(4.))
                        .bg(p.page)
                        .border_1()
                        .border_color(p.line)
                        .overflow_hidden()
                        .flex()
                        .child(
                            div()
                                .h_full()
                                .w(relative((real_b / 17.0).clamp(0.08, 1.0)))
                                .bg(p.primary),
                        )
                        .when(!compact && real_b < 17.0, |d| {
                            d.child(
                                div()
                                    .h_full()
                                    .w(relative((17.0 - real_b) / 17.0))
                                    .bg(p.subtle)
                                    .flex()
                                    .items_center()
                                    .justify_center()
                                    .text_size(px(9.5))
                                    .text_color(p.muted)
                                    .child("空填充浪费"),
                            )
                        }),
                )
                .child(
                    div()
                        .w(px(44.))
                        .font_family(p.mono)
                        .text_size(px(11.5))
                        .text_color(if compact { p.ink } else { p.muted })
                        .child(if compact { tag } else { "17 B" }),
                )
                .when(ratio < 0.0, |d| d),
        );
    }

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .gap(px(8.))
                .child(
                    div()
                        .flex()
                        .gap(px(6.))
                        .child(seg_btn("s9-fix", "固定模式 Shape（统占 17B）", !compact, p, cx, cmd.clone(), SimCmd::SetTab(0)))
                        .child(seg_btn("s9-var", "可变模式 Shape..（量体裁衣）", compact, p, cx, cmd, SimCmd::SetTab(1))),
                ),
        )
        .child(rows)
        .child(
            div()
                .pt(px(8.))
                .border_t_1()
                .border_color(p.line_soft)
                .flex()
                .justify_between()
                .font_family(p.mono)
                .text_size(px(11.5))
                .text_color(p.muted)
                .child("相对引用 Node&<u32>? 仅占 4 字节（偏移 0 即为空），位置无关可直接存盘"),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 10 · Interactive slot_pool Freelist + Direct-Elevator `return from`
// ===========================================================================
fn stage_10_pool_elevator<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let tab = data.sim.tab.min(1);
    let nav = div()
        .flex()
        .gap(px(6.))
        .child(seg_btn("s10-t0", "储物柜池 slot_pool", tab == 0, p, cx, cmd.clone(), SimCmd::SetTab(0)))
        .child(seg_btn("s10-t1", "直达电梯 return ... from", tab == 1, p, cx, cmd.clone(), SimCmd::SetTab(1)));

    let body = if tab == 0 {
        let mut grid = div().w_full().flex().gap(px(8.));
        for (i, slot) in data.sim.slots.iter().enumerate() {
            let occupied = slot.is_some();
            let c = cmd.clone();
            grid = grid.child(
                div().flex_1().min_w_0().child(pro_tactile(
                    ("s10-sl", i),
                    format!("柜 #{i}"),
                    8.,
                    if occupied { p.primary } else { p.page },
                    if occupied { p.primary } else { p.hover },
                    if occupied { p.primary } else { p.line },
                    p.primary,
                    occupied,
                    div()
                        .h(px(58.))
                        .flex()
                        .flex_col()
                        .items_center()
                        .justify_center()
                        .gap(px(3.))
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(10.5))
                                .text_color(if occupied {
                                    pro_mix_color(p.on_primary, p.primary, 0.3)
                                } else {
                                    p.muted
                                })
                                .child(format!("柜 #{i}")),
                        )
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(12.))
                                .font_weight(FontWeight::MEDIUM)
                                .text_color(if occupied { p.on_primary } else { p.faint })
                                .child(slot.unwrap_or("空闲（可复用）")),
                        ),
                    cx,
                    move |this, w, cx| c(this, SimCmd::PoolFree(i), w, cx),
                )),
            );
        }
        div()
            .w_full()
            .flex()
            .flex_col()
            .gap(px(12.))
            .child(grid)
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(seg_btn("s10-alloc", "+ alloc 领空柜", false, p, cx, cmd, SimCmd::PoolAlloc))
                    .child(
                        div()
                            .text_size(px(12.))
                            .text_color(p.muted)
                            .child("点击任意占用柜触发 free() 放回空闲表（底层内存绝不失效）"),
                    ),
            )
            .into_any_element()
    } else {
        let direct = !data.sim.flag;
        div()
            .w_full()
            .p(px(14.))
            .rounded(px(8.))
            .border_1()
            .border_color(if direct { p.primary } else { p.line })
            .bg(p.page)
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
                            .font_family(p.mono)
                            .text_size(px(12.5))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.ink)
                            .child(if direct {
                                "8 楼 parse_age ──▶ 1 楼 load()（直达）"
                            } else {
                                "8 → 7 → 6 → 5 → 4 → 3 → 2 → 1（每层写 ?）"
                            }),
                    )
                    .child(seg_btn(
                        "s10-el",
                        if direct { "对比传统爬楼梯" } else { "切回 K 直达电梯" },
                        !direct,
                        p,
                        cx,
                        cmd,
                        SimCmd::ToggleFlag,
                    )),
            )
            .child(div().text_size(px(12.5)).text_color(p.text).child(if direct {
                "中间 6 层函数保持干净返回值，编译器静态保证外层必有 load，只用 1 字节小旗逐层退回数据栈。"
            } else {
                "传统 Result 风格必须给中间每一层改签名、挂满 ? 或 if err != nil；C++ 异常则要背沉重栈展开表。"
            }))
            .into_any_element()
    };

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(nav)
        .child(body)
        .into_any_element()
}

// ===========================================================================
// Ch 11 · Compile-Time Monomorphization & Recursion Ctx Pattern
// ===========================================================================
fn stage_11_generics<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let tab = data.sim.tab.min(1);
    let nav = div()
        .flex()
        .gap(px(6.))
        .child(seg_btn("s11-t0", "泛型单态化模具", tab == 0, p, cx, cmd.clone(), SimCmd::SetTab(0)))
        .child(seg_btn("s11-t1", "递归 Ctx& 工程模式", tab == 1, p, cx, cmd.clone(), SimCmd::SetTab(1)));

    let body = if tab == 0 {
        let is_float = data.sim.flag;
        div()
            .w_full()
            .p(px(14.))
            .rounded(px(8.))
            .border_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .flex_col()
            .gap(px(10.))
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap(px(8.))
                    .child(seg_btn("s11-i", "调用 twice(5)", !is_float, p, cx, cmd.clone(), SimCmd::ToggleFlag))
                    .child(seg_btn("s11-f", "调用 twice(1.5)", is_float, p, cx, cmd, SimCmd::ToggleFlag)),
            )
            .child(metric_row("通用源码模具", "fn twice(x) { x + x }", p))
            .child(metric_row(
                "编译期展开产物",
                if is_float {
                    "fn twice_f64(x: f64) -> f64"
                } else {
                    "fn twice_i64(x: i64) -> i64"
                },
                p,
            ))
            .child(metric_row("运行时泛型开销", "0（模具上线前已完全消失）", p))
            .into_any_element()
    } else {
        let safe = !data.sim.flag;
        div()
            .w_full()
            .p(px(14.))
            .rounded(px(8.))
            .border_1()
            .border_color(if safe { p.primary } else { p.red })
            .bg(p.page)
            .flex()
            .flex_col()
            .gap(px(8.))
            .child(
                div()
                    .flex()
                    .gap(px(8.))
                    .child(seg_btn("s11-ok", "推荐：外层建表 + 传 Ctx&", safe, p, cx, cmd.clone(), SimCmd::ToggleFlag))
                    .child(seg_btn("s11-no", "禁止：每层递归私开走廊", !safe, p, cx, cmd, SimCmd::ToggleFlag)),
            )
            .child(div().text_size(px(12.5)).text_color(if safe { p.text } else { p.red_ink }).child(
                if safe {
                    "外层入口一次性建好 nodes / text，打包 8B 引用放进 Ctx& 传给 recursive fn walk()，退出即一键全清空。"
                } else {
                    "递归深度编译期未知，若每层私开新可增长数组，编译器无法静态算出 N 条数据栈，因此编译期直接禁止。"
                },
            ))
            .into_any_element()
    };

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(nav)
        .child(body)
        .into_any_element()
}

// ===========================================================================
// Ch 12 · Isolated Thread Conveyor + to_bytes/from_bytes + C FFI
// ===========================================================================
fn stage_12_threads_bytes<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let tab = data.sim.tab.min(2);
    let nav = div()
        .flex()
        .gap(px(6.))
        .child(seg_btn("s12-t0", "零锁线程传送带", tab == 0, p, cx, cmd.clone(), SimCmd::SetTab(0)))
        .child(seg_btn("s12-t1", "整盒存盘与篡改安检", tab == 1, p, cx, cmd.clone(), SimCmd::SetTab(1)))
        .child(seg_btn("s12-t2", "双向 C FFI", tab == 2, p, cx, cmd.clone(), SimCmd::SetTab(2)));

    let body = match tab {
        0 => div()
            .w_full()
            .p(px(14.))
            .rounded(px(8.))
            .border_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .flex_col()
            .gap(px(6.))
            .child(metric_row("工作线程隔离", "独立数据栈 + 独立全局副本（0 共享）", p))
            .child(metric_row("通信通道", "qput(Job) ──▶ 分类传送带 ──▶ qget<Job>()", p))
            .child(metric_row("安检规则", "仅允许不含引用的扁平连续值（整块 memcpy）", p))
            .into_any_element(),
        1 => {
            let tampered = data.sim.flag;
            div()
                .w_full()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(if tampered { p.red } else { p.primary })
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(10.))
                .child(
                    div()
                        .flex()
                        .gap(px(8.))
                        .child(seg_btn("s12-good", "正常磁盘镜像", !tampered, p, cx, cmd.clone(), SimCmd::ToggleFlag))
                        .child(seg_btn("s12-bad", "模拟黑客篡改偏移量", tampered, p, cx, cmd, SimCmd::ToggleFlag)),
                )
                .child(div().text_size(px(12.5)).text_color(if tampered { p.red_ink } else { p.text }).child(
                    if tampered {
                        "from_bytes 校验器发现相对偏移越出镜像边界：立刻返回 false 与空数组，绝不产生野指针！"
                    } else {
                        "内联布局 + 4B 相对偏移位置无关：to_bytes() 原封存盘，from_bytes() 校验通过后零解析瞬间可用。"
                    },
                ))
                .into_any_element()
        }
        _ => div()
            .w_full()
            .p(px(14.))
            .rounded(px(8.))
            .border_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .flex_col()
            .gap(px(6.))
            .child(metric_row("K 调用 C 库", "extern fn cube_root(x: f64) -> f64 = \"cbrt\";", p))
            .child(metric_row("C 调用 K 库", "export fn add(a: i32, b: i32) -> i32", p))
            .child(metric_row("生命周期钩子", "k_init(argc, argv) 启动，k_exit() 一键清空", p))
            .into_any_element(),
    };

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(nav)
        .child(body)
        .into_any_element()
}

// ===========================================================================
// Ch 13 · 7-Station Compiler Pipeline + 3 Execution Paths
// ===========================================================================
fn stage_13_pipeline<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let stations = [
        ("01 解析", "lexer.h / parser.h", "把字符切成词块并搭建带行列号的语法树（AST），整理模块导入与全局初始化顺序。"),
        ("02 消解", "resolve.h", "查清每个结构体、枚举和类型别名的真实归属。"),
        ("03 检查", "typecheck*.h", "最严安检站：泛型单态化、算出 N 条数据栈、核对每张引用纸条的根与跨 await 存活值。"),
        ("04 优化", "optimize*.h", "内联尾随块与小函数、常量折叠、尾递归转循环（TRE）、识别规约模式。"),
        ("05 BCE", "bce.h", "利用循环范围、assert 与非负 % 在数学上证明不会越界，删掉热点循环边界检查追平裸 C！"),
        ("06 生成 C", "codegen*.h", "输出高度优化的干净 C 代码并链接精简运行时，站在 GCC/Clang 优化肩膀上。"),
        ("07 执行", "jit.h / 驱动层", "三条路径任选：1) Native 原生高速构建 · 2) WASI 沙箱字节码 · 3) 内置 TinyCC 零依赖秒跑。"),
    ];
    let cur = data.sim.tab.min(6);
    let mut rail = div().flex().items_center().gap(px(5.)).flex_wrap();
    for (i, &(label, _, _)) in stations.iter().enumerate() {
        rail = rail.child(seg_btn(("s13-s", i), label, i == cur, p, cx, cmd.clone(), SimCmd::SetTab(i)));
    }
    let (label, files, desc) = stations[cur];
    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(rail)
        .child(
            div()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(if cur == 4 { p.primary } else { p.line })
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(6.))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .text_size(px(13.5))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(p.ink)
                                .child(label),
                        )
                        .child(
                            div()
                                .font_family(p.mono)
                                .text_size(px(11.5))
                                .text_color(p.muted)
                                .child(files),
                        ),
                )
                .child(div().text_size(px(12.5)).text_color(p.text).child(desc)),
        )
        .into_any_element()
}

// ===========================================================================
// Ch 14 · AI Infra: Async Task Frame / LSP SourceProvider / Cordis SPI
// ===========================================================================
fn stage_14_ai_infra<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let tab = data.sim.tab.min(2);
    let nav = div()
        .flex()
        .gap(px(6.))
        .child(seg_btn("s14-t0", "异步任务帧", tab == 0, p, cx, cmd.clone(), SimCmd::SetTab(0)))
        .child(seg_btn("s14-t1", "LSP 语言服务", tab == 1, p, cx, cmd.clone(), SimCmd::SetTab(1)))
        .child(seg_btn("s14-t2", "Cordis 可选微内核", tab == 2, p, cx, cmd.clone(), SimCmd::SetTab(2)));

    let body = match tab {
        0 => div()
            .w_full()
            .p(px(14.))
            .rounded(px(8.))
            .border_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .flex_col()
            .gap(px(6.))
            .child(metric_row("挂起机制", "跨 await 存活的变量自动打包进显式任务帧", p))
            .child(metric_row("安全保障", "任务帧照样接受编译期引用「根」检查，绝不悬垂", p))
            .child(metric_row("调度器解耦", "裸机内核 / 云端 AI 事件循环自由插拔", p))
            .into_any_element(),
        1 => div()
            .w_full()
            .p(px(14.))
            .rounded(px(8.))
            .border_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .flex_col()
            .gap(px(6.))
            .child(metric_row("同源前端", "编辑器 LSP 与 k CLI 共用同一套解析与检查核心", p))
            .child(metric_row("未保存覆盖", "SourceProvider 把内存中编辑草稿直接盖在磁盘上实时查错", p))
            .child(metric_row("零卡顿体验", "离线解析包 + 连续打字时自动取消过期分析", p))
            .into_any_element(),
        _ => {
            let on = data.sim.flag;
            div()
                .w_full()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(if on { p.primary } else { p.line })
                .bg(p.page)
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
                                .font_family(p.mono)
                                .text_size(px(12.))
                                .text_color(p.ink)
                                .child(if on {
                                    "K_ENABLE_CORDIS = ON"
                                } else {
                                    "K_ENABLE_CORDIS = OFF（默认纯净构建）"
                                }),
                        )
                        .child(seg_btn(
                            "s14-cor",
                            if on { "关闭回纯净 K" } else { "按需开启 Cordis" },
                            on,
                            p,
                            cx,
                            cmd,
                            SimCmd::ToggleFlag,
                        )),
                )
                .child(div().text_size(px(12.5)).text_color(p.text).child(if on {
                    "通过极薄 SPI 挂载 CPython / QuickJS / ONNX，支持锁文件校验、平滑切流热替换与 WASI 插件隔离。"
                } else {
                    "默认二进制不含任何一字节 Cordis 代码或符号，保持 K 语言核心绝对纯粹轻量。"
                }))
                .into_any_element()
        }
    };

    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(nav)
        .child(body)
        .into_any_element()
}

// ===========================================================================
// Ch 15 · 6 Honest Trade-Offs Explorer (No Interview Q&A)
// ===========================================================================
fn stage_15_tradeoffs<V: 'static>(
    data: &StageData<'_>,
    p: &ProPalette,
    cx: &Context<V>,
    _ins: Rc<dyn Fn(&mut V, StageInspect, &mut Window, &mut Context<V>)>,
    cmd: Rc<dyn Fn(&mut V, SimCmd, &mut Window, &mut Context<V>)>,
) -> AnyElement {
    let items = [
        (
            "1. 数据归属",
            "无 GC 兜底，每份动态数据都必须挂靠在明确的作用域或全局变量上。",
            "绝大多数情况直接归属构建它的函数；缓存或图节点改用标准库 slot_pool / slice_pool。",
        ),
        (
            "2. 递归建表",
            "编译期必须静态算死 N 条数据栈，动态深度递归无法预知 N。",
            "外层非递归函数建好所有表，打包成引用结构体 Ctx& 传进 recursive fn。",
        ),
        (
            "3. 变长索引",
            "变长元素首尾紧贴、胖瘦不一，无法用 起点 + i×大小 一步跳取。",
            "顺序处理直接 for 遍历；需随机查则在旁配 4 字节相对引用索引数组 T..&<u32 in pool>。",
        ),
        (
            "4. 枚举二选一",
            "固定模式可改写变体故禁借内部；可变模式许借内部故禁改写变体。",
            "需要频繁变身用 Shape；追求极致省 4 倍内存并就地改字段用 Shape..。",
        ),
        (
            "5. 全程序编译",
            "计算 N 条数据栈、按根单态化与跨层返回校验需要看清全程序调用图。",
            "对外通过 export fn 暴露 C 接口，或通过 WASI / Cordis 边界组合独立插件。",
        ),
        (
            "6. C 边界隔离",
            "编译器管得住纯 K 代码零共享内存，管不住外部 C 库私自碰全局状态。",
            "对非线程安全 C 包明确标注并在宿主边界做好同步，保持纯 K 线程完全无锁。",
        ),
    ];
    let cur = data.sim.tab.min(5);
    let mut tabs = div().flex().items_center().gap(px(6.)).flex_wrap();
    for (i, &(label, _, _)) in items.iter().enumerate() {
        tabs = tabs.child(seg_btn(("s15-t", i), label, i == cur, p, cx, cmd.clone(), SimCmd::SetTab(i)));
    }
    let (title, why, solve) = items[cur];
    div()
        .w_full()
        .p(px(20.))
        .flex()
        .flex_col()
        .gap(px(14.))
        .child(tabs)
        .child(
            div()
                .p(px(14.))
                .rounded(px(8.))
                .border_1()
                .border_color(p.line)
                .bg(p.page)
                .flex()
                .flex_col()
                .gap(px(8.))
                .child(
                    div()
                        .text_size(px(13.5))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(p.ink)
                        .child(title),
                )
                .child(
                    div()
                        .flex()
                        .flex_col()
                        .gap(px(3.))
                        .child(div().text_size(px(11.5)).text_color(p.muted).child("底层原因"))
                        .child(div().text_size(px(12.5)).text_color(p.text).child(why)),
                )
                .child(
                    div()
                        .pt(px(6.))
                        .border_t_1()
                        .border_color(p.line_soft)
                        .flex()
                        .flex_col()
                        .gap(px(3.))
                        .child(div().text_size(px(11.5)).text_color(p.muted).child("工程应对"))
                        .child(div().text_size(px(12.5)).text_color(p.ink).child(solve)),
                ),
        )
        .into_any_element()
}
