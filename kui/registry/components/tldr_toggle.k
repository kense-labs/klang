// TldrToggle — Article views with host-provided, cancellable streamed summaries & source jump links.
// Direct pure-K port of upstream KUI `registry/src/components/tldr_toggle.rs`
// and `apps/story/src/extra_story/inputs.rs` ("tldr-toggle").

namespace kui_tldr_toggle;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

struct TldrParagraph {
    id: const u8[:],
    text: const u8[:],
}

struct TldrArticle {
    title: const u8[:],
    source: const u8[:],
}

enum TldrMode {
    Full,
    Summary,
    KeyPoints,
}

enum TldrStatus {
    Idle,
    Thinking,
    Writing,
    Ready,
    Stopped,
    Failed,
}

struct TldrPoint {
    text: const u8[:],
    source: const u8[:],
}

struct TldrRequest {
    id: i64,
    mode: TldrMode,
    length: i64,
    target_words: i64,
    point_count: i64,
}

enum TldrEvent {
    Requested,
    Cancelled,
    Jumped,
}

struct ResultData {
    chunks_shown: i64,
}

struct TldrToggle {
    id_str: const u8[:],
    model: const u8[:],
    mode: TldrMode = TldrMode.Summary,
    length: i64 = 1,          // 0=short, 1=medium, 2=long
    status: TldrStatus = TldrStatus.Ready,
    highlighted: i64 = -1,    // 0..2 when jumped from KeyPoints
    fail_next: bool = false,
    req_start: f64 = -1.0,
    hl_start: f64 = -1.0,
}

fn new(id: const u8[:] = "tldr-toggle") -> TldrToggle {
    TldrToggle {
        id_str: id,
        model: "Claude Haiku 5.5",
        mode: TldrMode.Summary,
        length: 1,
        status: TldrStatus.Ready,
        highlighted: -1,
        fail_next: false,
        req_start: -1.0,
        hl_start: -1.0,
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn target_words_for(len_i: i64) -> i64 {
    match len_i {
        0 => 35,
        1 => 60,
        _ => 100,
    }
}

fn target_points_for(len_i: i64) -> i64 {
    match len_i {
        0 => 3,
        1 => 4,
        _ => 6,
    }
}

fn start_request(st: TldrToggle&, rm: bool) {
    if st.mode == TldrMode.Full {
        st.status = TldrStatus.Idle;
        st.req_start = -1.0;
        return;
    }
    if st.fail_next {
        st.fail_next = false;
        st.status = TldrStatus.Failed;
        st.req_start = -1.0;
        return;
    }
    if rm {
        st.status = TldrStatus.Ready;
        st.req_start = -1.0;
    } else {
        st.status = TldrStatus.Thinking;
        st.req_start = kui_ui::now_secs();
    }
}

fn render(st: TldrToggle&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);

    let paragraphs: TldrParagraph[3] = [
        TldrParagraph {
            id: "context",
            text: kui::tr(
                ui,
                "Large workspaces are busiest at the start of the day, when many clients reconnect and request recent changes.",
                "工作日开始时，许多客户端重新连接并请求近期改动，大型工作区最为繁忙。",
            ),
        },
        TldrParagraph {
            id: "small",
            text: kui::tr(
                ui,
                "Loading the most important changes first keeps the interface responsive while older items arrive in the background.",
                "优先加载关键改动，旧内容在后台到达，界面可保持响应。",
            ),
        },
        TldrParagraph {
            id: "review",
            text: kui::tr(
                ui,
                "We measured first paint and time to catch up independently, so each change could be evaluated.",
                "我们分别测量首帧时间和完成同步的时间，便于评估每项改动。",
            ),
        },
    ];

    let summary_chunks: const u8[:][3] = [
        kui::tr(ui, "Load the most important workspace changes first, ", "大型工作区在重新连接时优先加载关键改动，"),
        kui::tr(ui, "let older content catch up in the background, ", "旧内容在后台加载，"),
        kui::tr(ui, "and measure first paint separately from total sync time.", "首帧与完整同步时间分开测量。"),
    ];

    let points: TldrPoint[3] = [
        TldrPoint { text: kui::tr(ui, "Load the most important changes first.", "优先加载关键改动。"), source: "context" },
        TldrPoint { text: kui::tr(ui, "Sync older content in the background.", "旧内容在后台同步。"), source: "small" },
        TldrPoint { text: kui::tr(ui, "Measure first paint and full sync separately.", "分开测量首帧与完整同步。"), source: "review" },
    ];

    let mode_ids: u64[3] = [
        kui_ui::eid_index(base, 1),
        kui_ui::eid_index(base, 2),
        kui_ui::eid_index(base, 3),
    ];
    let len_id = kui_ui::eid_index(base, 4);
    let stop_id = kui_ui::eid_index(base, 5);
    let retry_id = kui_ui::eid_index(base, 6);
    let fail_opt_id = kui_ui::eid_index(base, 7);

    // Handle mode clicks
    if ui.was_clicked(mode_ids[0]) && st.mode != TldrMode.Full {
        st.mode = TldrMode.Full;
        st.status = TldrStatus.Idle;
        st.highlighted = -1;
        st.req_start = -1.0;
    }
    if ui.was_clicked(mode_ids[1]) && st.mode != TldrMode.Summary {
        st.mode = TldrMode.Summary;
        st.highlighted = -1;
        st.start_request(rm);
    }
    if ui.was_clicked(mode_ids[2]) && st.mode != TldrMode.KeyPoints {
        st.mode = TldrMode.KeyPoints;
        st.highlighted = -1;
        st.start_request(rm);
    }

    // Handle length slider scrub
    if st.mode != TldrMode.Full && (ui.was_clicked(len_id) || (ui.mouse_down_left && ui.is_hovered(len_id))) {
        let lb = ui.bounds_of(len_id);
        if lb.size.width > 1.0 {
            let t = kui_ui::clamp01((ui.mouse_pos.x - lb.origin.x) / lb.size.width);
            let next_len = max(0, min(2, round(t * 2.0) as i64));
            if next_len != st.length {
                st.length = next_len;
                st.start_request(rm);
            }
        }
    }

    // Handle key point jump-to-source clicks
    if st.mode == TldrMode.KeyPoints {
        for pi in 0..3 {
            let pid = kui_ui::eid_index(base, 20 + pi);
            if ui.was_clicked(pid) {
                st.mode = TldrMode.Full;
                st.status = TldrStatus.Idle;
                st.highlighted = pi;
                st.hl_start = kui_ui::now_secs();
                st.req_start = -1.0;
            }
        }
    }

    if ui.was_clicked(stop_id) && (st.status == TldrStatus.Thinking || st.status == TldrStatus.Writing) {
        st.status = TldrStatus.Stopped;
        st.req_start = -1.0;
    }
    if ui.was_clicked(retry_id) && (st.status == TldrStatus.Stopped || st.status == TldrStatus.Failed) {
        st.start_request(rm);
    }
    if ui.was_clicked(fail_opt_id) {
        st.fail_next = !st.fail_next;
    }

    // Stream simulation for Thinking -> Writing -> Ready
    var visible_chunks: i64 = 3;
    if st.status == TldrStatus.Thinking || st.status == TldrStatus.Writing {
        if rm || st.req_start < 0.0 {
            st.status = TldrStatus.Ready;
            visible_chunks = 3;
        } else {
            let dt = max(0.0, (kui_ui::now_secs() - st.req_start) as f32);
            if dt < 0.45 {
                st.status = TldrStatus.Thinking;
                visible_chunks = 0;
                ui.request_animation_frame();
            } else if dt < 1.05 {
                st.status = TldrStatus.Writing;
                visible_chunks = max(1, min(3, floor((dt - 0.45) / 0.20) as i64 + 1));
                ui.request_animation_frame();
            } else {
                st.status = TldrStatus.Ready;
                st.req_start = -1.0;
                visible_chunks = 3;
            }
        }
    } else if st.status == TldrStatus.Failed {
        visible_chunks = 0;
    }

    // Paragraph highlight pulse after jumping from KeyPoints
    var hl_alpha: f32 = 0.0;
    if st.highlighted >= 0 && st.mode == TldrMode.Full {
        if rm {
            hl_alpha = 0.25;
        } else if st.hl_start > 0.0 {
            let age = max(0.0, (kui_ui::now_secs() - st.hl_start) as f32);
            if age < 0.76 {
                hl_alpha = if age < 0.16 { kui_ui::ease(age / 0.16) } else { 1.0 - kui_ui::ease((age - 0.16) / 0.60) };
                ui.request_animation_frame();
            }
        }
    }

    // Mode segmented bar
    let mode_labels: const u8[:][3] = [
        kui::tr(ui, "Full", "全文"),
        kui::tr(ui, "Summary", "摘要"),
        kui::tr(ui, "Key points", "要点"),
    ];
    let cur_mode: i64 = match st.mode {
        Full => 0,
        Summary => 1,
        KeyPoints => 2,
    };
    var mode_bar = kui_ui::div(ui)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Reading mode", "阅读模式"))
        .p(3.0)
        .rounded(radius)
        .bg(p.stage)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0);
    for mi in 0..3 {
        let sel = cur_mode == mi;
        mode_bar = mode_bar.child(
            kui_ui::div(ui)
                .id_u64(mode_ids[mi])
                .role(kgpui::Role.Button)
                .aria_label(mode_labels[mi])
                .tab_index(0)
                .h(30.0)
                .px_pad(12.0)
                .flex_none()
                .rounded(radius - 2.0)
                .bg(if sel { p.panel } else { kgpui::transparent_black() })
                .when(sel) { it.border_1().border_color(p.line) }
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, mode_labels[mi]).text_size(12.5).font_medium().text_color(if sel { p.ink } else { p.secondary }).whitespace_nowrap())
        );
    }

    // Length slider + readout
    let len_disabled = st.mode == TldrMode.Full;
    let len_frac = st.length / 2.0;
    var spoken: u8[..32] = [];
    if st.mode == TldrMode.KeyPoints {
        spoken.append(int_to_str(target_points_for(st.length)));
        spoken.append(" ");
        spoken.append(kui::tr(ui, "points", "个要点"));
    } else {
        spoken.append("~");
        spoken.append(int_to_str(target_words_for(st.length)));
        spoken.append(" ");
        spoken.append(kui::tr(ui, "words", "字"));
    }

    let len_slider = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .opacity(if len_disabled { 0.45 } else { 1.0 })
        .child(
            kui_ui::div(ui)
                .id_u64(len_id)
                .role(kgpui::Role.Slider)
                .aria_label(kui::tr(ui, "Summary length", "摘要长度"))
                .tab_index(if len_disabled { -1 } else { 0 })
                .relative()
                .w(116.0)
                .h(28.0)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(4.0)
                        .rounded_full()
                        .bg(p.hover)
                        .overflow_hidden()
                        .child(kui_ui::div(ui).h_full().w_pct(len_frac).bg(p.bright))
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(len_frac * 102.0)
                        .top(7.0)
                        .size(14.0)
                        .rounded_full()
                        .bg(p.panel)
                        .border_1()
                        .border_color(p.faint)
                        .shadow_sm()
                )
        )
        .child(kui_ui::text_el(ui, spoken).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

    // Content body
    var body = kui_ui::div(ui).w_full().min_h(112.0).flex_col().gap(8.0);
    match st.mode {
        Full => {
            for i in 0..3 {
                let marked = st.highlighted == i;
                body = body.child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(8.0)
                        .py_pad(5.0)
                        .rounded(8.0)
                        .bg(if marked { p.focus.opacity(hl_alpha * 0.22) } else { kgpui::transparent_black() })
                        .child(kui_ui::text_el(ui, paragraphs[i].text).text_size(14.0).line_height(22.0).text_color(p.ink))
                );
            }
        },
        Summary => {
            if visible_chunks > 0 {
                var sum_buf: u8[..320] = [];
                for ci in 0..visible_chunks {
                    sum_buf.append(summary_chunks[ci]);
                }
                body = body.child(kui_ui::text_el(ui, sum_buf).text_size(14.0).line_height(22.0).text_color(p.ink));
            }
        },
        KeyPoints => {
            for pi in 0..visible_chunks {
                let pt = points[pi];
                let pid = kui_ui::eid_index(base, 20 + pi);
                var ref_buf: u8[..12] = [];
                ref_buf.append("§");
                ref_buf.append(int_to_str(pi + 1));
                body = body.child(
                    kui_ui::div(ui)
                        .id_u64(pid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Jump to source", "跳转到原文"))
                        .tab_index(0)
                        .w_full()
                        .py_pad(6.0)
                        .px_pad(6.0)
                        .rounded(radius)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui_ui::div(ui).pt(3.0).flex_none().child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.secondary)))
                        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, pt.text).text_size(14.0).line_height(21.0).text_color(p.ink)))
                        .child(
                            kui_ui::div(ui)
                                .h(24.0)
                                .px_pad(8.0)
                                .flex_none()
                                .rounded(6.0)
                                .bg(p.stage)
                                .flex_row()
                                .items_center()
                                .child(kui_ui::text_el(ui, ref_buf).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                        )
                );
            }
        },
    }

    if st.mode != TldrMode.Full && st.status == TldrStatus.Thinking {
        body = body.child(kui_ui::text_el(ui, kui::tr(ui, "Thinking…", "正在思考…")).text_size(14.0).text_color(p.secondary));
    }
    if st.status == TldrStatus.Failed {
        body = body.child(
            kui_ui::div(ui)
                .role(kgpui::Role.Alert)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Example request failed. Try again.", "示例请求失败，请重试。")).text_size(13.0).text_color(p.danger))
        );
    }

    // Footer status & stop/retry controls
    let st_lbl = match st.status {
        Idle => "",
        Thinking => kui::tr(ui, "Thinking", "思考中"),
        Writing => kui::tr(ui, "Writing", "生成中"),
        Ready => kui::tr(ui, "Ready", "已完成"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
        Failed => kui::tr(ui, "Failed", "失败"),
    };
    var foot_buf: u8[..64] = [];
    foot_buf.append(st.model);
    if st_lbl.len > 0 {
        foot_buf.append(" · ");
        foot_buf.append(st_lbl);
    }

    let mbm, has_mbm = kui::infer_app_brand(st.model);
    var foot_left = kui_ui::div(ui).flex_row().items_center().gap(7.0);
    if has_mbm { foot_left = foot_left.child(kui::brand_mark_el(ui, mbm, 14.0, p.ink)); }
    foot_left = foot_left.child(kui_ui::text_el(ui, foot_buf).text_size(12.0).text_color(p.secondary));

    var footer = kui_ui::div(ui)
        .w_full()
        .min_h(30.0)
        .pt(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(foot_left);

    if st.status == TldrStatus.Thinking || st.status == TldrStatus.Writing {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(stop_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Stop", "停止")).tab_index(0)
                .h(28.0).px_pad(10.0).flex_none().rounded(radius).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Stop", "停止")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    } else if st.status == TldrStatus.Stopped || st.status == TldrStatus.Failed {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(retry_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Try again", "重试")).tab_index(0)
                .h(28.0).px_pad(10.0).flex_none().rounded(radius).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Try again", "重试")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    let art_title = kui::tr(ui, "Making workspace sync faster", "让工作区同步更快");
    let card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Article)
        .aria_label(art_title)
        .w_full()
        .max_w(640.0)
        .p(22.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::brand_mark_el(ui, kui::BrandMark.Linear, 14.0, p.ink))
                .child(kui_ui::text_el(ui, "Linear").text_size(12.0).text_color(p.secondary))
        )
        .child(kui_ui::text_el(ui, art_title).text_size(18.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::div(ui)
                .w_full()
                .pt(4.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(14.0)
                .child(mode_bar)
                .child(len_slider)
        )
        .child(body)
        .child(footer);

    let fail_lbl = if st.fail_next {
        kui::tr(ui, "Next request will fail", "下次请求将失败")
    } else {
        kui::tr(ui, "Simulate a failed request", "模拟一次请求失败")
    };

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(fail_opt_id)
                .role(kgpui::Role.Button)
                .aria_label(fail_lbl)
                .tab_index(0)
                .h(28.0)
                .px_pad(10.0)
                .rounded(radius)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, fail_lbl).text_size(12.0).text_color(if st.fail_next { p.danger } else { p.secondary }).whitespace_nowrap())
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:tldr-toggle");
    let sid_clk = kui_ui::eid_child(sid, "clk");
    var m_i: i64 = 1; // Summary
    var len_i: i64 = 1;
    var st_i: i64 = 3; // Ready
    var hl: i64 = -1;
    var fail_n: bool = false;
    var req_s: f64 = -1.0;
    var hl_s: f64 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // pack: m_i + len_i*10 + st_i*100 + (hl+1)*1000
            r.int_val = 1 + 10 + 300;
            r.bool_val = false;
        }
        let v = r.int_val;
        m_i = v % 10;
        len_i = (v / 10) % 10;
        st_i = (v / 100) % 10;
        hl = ((v / 1000) % 10) - 1;
        fail_n = r.bool_val;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized {
            rc.initialized = true;
            rc.clock.start_secs = -1.0;
            rc.clock2.start_secs = -1.0;
        }
        req_s = rc.clock.start_secs;
        hl_s = rc.clock2.start_secs;
    }

    let mode = match m_i {
        0 => TldrMode.Full,
        1 => TldrMode.Summary,
        _ => TldrMode.KeyPoints,
    };
    let status = match st_i {
        0 => TldrStatus.Idle,
        1 => TldrStatus.Thinking,
        2 => TldrStatus.Writing,
        3 => TldrStatus.Ready,
        4 => TldrStatus.Stopped,
        _ => TldrStatus.Failed,
    };

    var st = TldrToggle {
        id_str: "tldr-toggle",
        model: "Claude Haiku 5.5",
        mode: mode,
        length: len_i,
        status: status,
        highlighted: hl,
        fail_next: fail_n,
        req_start: req_s,
        hl_start: hl_s,
    };
    let el = st.render(ui);

    let om: i64 = match st.mode { Full => 0, Summary => 1, KeyPoints => 2 };
    let os: i64 = match st.status { Idle => 0, Thinking => 1, Writing => 2, Ready => 3, Stopped => 4, Failed => 5 };
    {
        let r .= ui.state_of(sid);
        r.int_val = om + st.length * 10 + os * 100 + (st.highlighted + 1) * 1000;
        r.bool_val = st.fail_next;
    }
    {
        let rc .= ui.state_of(sid_clk);
        rc.clock.start_secs = st.req_start;
        rc.clock2.start_secs = st.hl_start;
    }
    el
}
