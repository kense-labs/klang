// CodeSuggestion (PatchReview) — Review generated edits in the context of their original source file.
// Direct pure-K port of upstream KUI `registry/src/components/code_suggestion.rs`
// and `apps/story/src/family_story/operations/patch_demo.rs` ("code-suggestion").

namespace kui_code_suggestion;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

enum Decision {
    Pending,
    Accepted,
    Rejected,
}

struct Hunk {
    line: i64,
    decision: Decision,
}

struct PatchEvent {
    hunk_index: i64,
    decision: Decision,
}

enum PatchPhase {
    Thinking,
    Streaming,
    Ready,
    Error,
}

enum PatchControlEvent {
    Stop,
    Retry,
    Regenerate,
}

enum Syntax {
    Keyword,
    Literal,
    Number,
    Comment,
}

enum LineKind {
    Context,
    Removed,
    Added,
}

struct CodeStyle {
    narrow: bool,
}

struct PatchReview {
    id_str: const u8[:],
    file: const u8[:],
    model: const u8[:],
    summary: const u8[:],
    phase: PatchPhase = PatchPhase.Ready,
    empty_mode: bool = false,
    decisions: i64[3] = [0, 0, 0], // 0=Pending, 1=Accepted, 2=Rejected
    stream_start: f64 = -1.0,
}

fn new(id: const u8[:] = "code-suggestion") -> PatchReview {
    PatchReview {
        id_str: id,
        file: "fetch_invoice.rs",
        model: "Claude Sonnet 5.5",
        summary: "",
        phase: PatchPhase.Ready,
        empty_mode: false,
        decisions: [0, 0, 0],
        stream_start: -1.0,
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn idx_to_decision(v: i64) -> Decision {
    match v {
        1 => Decision.Accepted,
        2 => Decision.Rejected,
        _ => Decision.Pending,
    }
}

fn render_patch_spinner(ui: kui_ui::Ui&, turn: f32, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let a0 = turn * TAU;
    pb.add_arc(7.0, 7.0, 5.2, a0, a0 + TAU * 0.65, 16);
    pb.stroke_into(dl, 1.7, color, true);
    kui_ui::canvas_el(ui, 14.0, 14.0, dl.vertices)
}

fn code_row(
    ui: kui_ui::Ui&,
    line_num: i64, // <= 0 for omitted
    text: const u8[:],
    kind: LineKind,
    strength: f32,
    p: kui::Paint,
    narrow: bool,
) -> kui_ui::El {
    let mark = match kind {
        Context => " ",
        Removed => "−",
        Added => "+",
    };
    let accent = match kind {
        Context => p.ink,
        Removed => p.danger,
        Added => p.success,
    };
    let num_str: u8[..16] = if line_num > 0 { int_to_str(line_num) } else { [] };
    let fs: f32 = if narrow { 11.5 } else { 12.5 };

    var row = kui_ui::div(ui)
        .w_full()
        .h(20.0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(0.0);
    if strength > 0.01 {
        row = row.bg(accent.opacity(0.11 * strength));
    }
    row
        .child(
            kui_ui::div(ui)
                .w(if narrow { 24.0 } else { 32.0 })
                .flex_none()
                .pr(5.0)
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, num_str).font_mono().text_size(fs - 1.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .w(16.0)
                .flex_none()
                .flex_row()
                .justify_center()
                .child(kui_ui::text_el(ui, mark).font_mono().text_size(fs).text_color(accent.opacity(max(0.2, strength))).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .overflow_hidden()
                .child(kui_ui::text_el(ui, text).font_mono().text_size(fs).text_color(p.ink).truncate())
        )
}

fn render_hunk_toolbar(ui: kui_ui::Ui&, base: u64, h_idx: i64, p: kui::Paint, radius: f32) -> kui_ui::El {
    let rej_id = kui_ui::eid_index(base, 40 + h_idx);
    let acc_id = kui_ui::eid_index(base, 50 + h_idx);
    kui_ui::div(ui)
        .w_full()
        .h(32.0)
        .px_pad(6.0)
        .flex_row()
        .items_center()
        .justify_end()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(rej_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Reject", "拒绝"))
                .tab_index(0)
                .h(26.0)
                .px_pad(9.0)
                .rounded(radius)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(acc_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Accept", "接受"))
                .tab_index(0)
                .h(26.0)
                .px_pad(9.0)
                .rounded(radius)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Accept", "接受")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
}

fn render(st: PatchReview&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 460.0;

    let seg_sug_id = kui_ui::eid_index(base, 1);
    let seg_emp_id = kui_ui::eid_index(base, 2);
    let seg_err_id = kui_ui::eid_index(base, 3);
    let rej_all_id = kui_ui::eid_index(base, 4);
    let acc_all_id = kui_ui::eid_index(base, 5);
    let ctrl_id = kui_ui::eid_index(base, 6);

    if ui.was_clicked(seg_sug_id) {
        st.empty_mode = false;
        st.decisions = [0, 0, 0];
        if rm {
            st.phase = PatchPhase.Ready;
            st.stream_start = -1.0;
        } else {
            st.phase = PatchPhase.Thinking;
            st.stream_start = kui_ui::now_secs();
        }
    }
    if ui.was_clicked(seg_emp_id) {
        st.empty_mode = true;
        st.phase = PatchPhase.Ready;
        st.stream_start = -1.0;
    }
    if ui.was_clicked(seg_err_id) {
        st.empty_mode = false;
        st.phase = PatchPhase.Error;
        st.stream_start = -1.0;
    }

    // Per-hunk accept/reject
    if st.phase == PatchPhase.Ready && !st.empty_mode {
        for hi in 0..3 {
            let rej_id = kui_ui::eid_index(base, 40 + hi);
            let acc_id = kui_ui::eid_index(base, 50 + hi);
            if ui.was_clicked(rej_id) && st.decisions[hi] == 0 {
                st.decisions[hi] = 2;
            }
            if ui.was_clicked(acc_id) && st.decisions[hi] == 0 {
                st.decisions[hi] = 1;
            }
        }
        if ui.was_clicked(rej_all_id) {
            for hi in 0..3 { if st.decisions[hi] == 0 { st.decisions[hi] = 2; } }
        }
        if ui.was_clicked(acc_all_id) {
            for hi in 0..3 { if st.decisions[hi] == 0 { st.decisions[hi] = 1; } }
        }
    }

    if ui.was_clicked(ctrl_id) {
        match st.phase {
            Thinking => {
                st.phase = PatchPhase.Ready;
                st.stream_start = -1.0;
            },
            Streaming => {
                st.phase = PatchPhase.Ready;
                st.stream_start = -1.0;
            },
            _ => {
                st.empty_mode = false;
                st.decisions = [0, 0, 0];
                if rm {
                    st.phase = PatchPhase.Ready;
                    st.stream_start = -1.0;
                } else {
                    st.phase = PatchPhase.Thinking;
                    st.stream_start = kui_ui::now_secs();
                }
            },
        }
    }

    // Advance thinking -> streaming -> ready simulation
    var visible_hunks: i64 = 3;
    var anim_secs: f32 = 0.0;
    if st.phase == PatchPhase.Thinking || st.phase == PatchPhase.Streaming {
        if rm || st.stream_start < 0.0 {
            st.phase = PatchPhase.Ready;
            visible_hunks = 3;
        } else {
            anim_secs = max(0.0, (kui_ui::now_secs() - st.stream_start) as f32);
            if anim_secs < 0.55 {
                st.phase = PatchPhase.Thinking;
                visible_hunks = 0;
                ui.request_animation_frame();
            } else if anim_secs < 1.35 {
                st.phase = PatchPhase.Streaming;
                visible_hunks = max(1, min(3, floor((anim_secs - 0.55) / 0.28) as i64 + 1));
                ui.request_animation_frame();
            } else {
                st.phase = PatchPhase.Ready;
                st.stream_start = -1.0;
                visible_hunks = 3;
            }
        }
    }

    let has_hunks = !st.empty_mode && st.phase != PatchPhase.Error && visible_hunks > 0;
    let d0 = idx_to_decision(st.decisions[0]);
    let d1 = idx_to_decision(st.decisions[1]);
    let d2 = idx_to_decision(st.decisions[2]);

    var pending: i64 = 0;
    var accepted = false;
    var plus_n: i64 = 0;
    var minus_n: i64 = 0;
    if has_hunks {
        let add_counts: i64[3] = [4, 6, 1];
        let del_counts: i64[3] = [0, 1, 1];
        for hi in 0..visible_hunks {
            if st.decisions[hi] == 0 { pending += 1; }
            if st.decisions[hi] == 1 { accepted = true; }
            if st.decisions[hi] != 2 {
                plus_n += add_counts[hi];
                minus_n += del_counts[hi];
            }
        }
    }

    // Build source + inline diff hunks body matching patch_demo.rs ORIGINAL + hunks()
    var body = kui_ui::div(ui)
        .w_full()
        .py_pad(4.0)
        .flex_col()
        .gap(0.0);

    var ln: i64 = 1;
    body = body
        .child(code_row(ui, ln, "use std::time::Duration;", LineKind.Context, 0.0, p, narrow))
        .child(code_row(ui, ln + 1, "use crate::billing::{Invoice, Request, send};", LineKind.Context, 0.0, p, narrow));
    ln += 2;

    // Hunk 0 (line 3: additions only)
    if has_hunks && visible_hunks >= 1 {
        if d0 != Decision.Rejected {
            let kept = d0 == Decision.Accepted;
            let lk = if kept { LineKind.Context } else { LineKind.Added };
            let str_v: f32 = if kept { 0.0 } else { 1.0 };
            body = body
                .child(code_row(ui, ln, "use crate::time::sleep;", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 1, "", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 2, "const MAX_ATTEMPTS: usize = 4;", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 3, "const RETRY_DELAY_MS: u64 = 250;", lk, str_v, p, narrow));
            ln += 4;
        }
        if st.phase == PatchPhase.Ready && d0 == Decision.Pending {
            body = body.child(render_hunk_toolbar(ui, base, 0, p, radius));
        }
    }

    body = body
        .child(code_row(ui, ln, "", LineKind.Context, 0.0, p, narrow))
        .child(code_row(ui, ln + 1, "pub async fn fetch_invoice(request: Request) -> Result<Invoice> {", LineKind.Context, 0.0, p, narrow));
    ln += 2;

    // Hunk 1 (line 5: replace send call with retry loop)
    if has_hunks && visible_hunks >= 2 {
        if d1 != Decision.Accepted {
            let kept = d1 == Decision.Rejected;
            let lk = if kept { LineKind.Context } else { LineKind.Removed };
            let str_v: f32 = if kept { 0.0 } else { 1.0 };
            let show_ln = if kept { ln } else { 0 };
            body = body.child(code_row(ui, show_ln, "    let response = send(request).await?;", lk, str_v, p, narrow));
            if kept { ln += 1; }
        }
        if d1 != Decision.Rejected {
            let kept = d1 == Decision.Accepted;
            let lk = if kept { LineKind.Context } else { LineKind.Added };
            let str_v: f32 = if kept { 0.0 } else { 1.0 };
            body = body
                .child(code_row(ui, ln, "    let mut response = send(request.clone()).await?;", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 1, "    for attempt in 1..MAX_ATTEMPTS {", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 2, "        if !response.is_retryable() { break; }", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 3, "        sleep(Duration::from_millis(RETRY_DELAY_MS << (attempt - 1))).await;", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 4, "        response = send(request.clone()).await?;", lk, str_v, p, narrow))
                .child(code_row(ui, ln + 5, "    }", lk, str_v, p, narrow));
            ln += 6;
        }
        if st.phase == PatchPhase.Ready && d1 == Decision.Pending {
            body = body.child(render_hunk_toolbar(ui, base, 1, p, radius));
        }
    } else {
        body = body.child(code_row(ui, ln, "    let response = send(request).await?;", LineKind.Context, 0.0, p, narrow));
        ln += 1;
    }

    // Hunk 2 (line 6: ensure_success()?.body())
    if has_hunks && visible_hunks >= 3 {
        if d2 != Decision.Accepted {
            let kept = d2 == Decision.Rejected;
            let lk = if kept { LineKind.Context } else { LineKind.Removed };
            let str_v: f32 = if kept { 0.0 } else { 1.0 };
            let show_ln = if kept { ln } else { 0 };
            body = body.child(code_row(ui, show_ln, "    response.body()", lk, str_v, p, narrow));
            if kept { ln += 1; }
        }
        if d2 != Decision.Rejected {
            let kept = d2 == Decision.Accepted;
            let lk = if kept { LineKind.Context } else { LineKind.Added };
            let str_v: f32 = if kept { 0.0 } else { 1.0 };
            body = body.child(code_row(ui, ln, "    response.ensure_success()?.body()", lk, str_v, p, narrow));
            ln += 1;
        }
        if st.phase == PatchPhase.Ready && d2 == Decision.Pending {
            body = body.child(render_hunk_toolbar(ui, base, 2, p, radius));
        }
    } else {
        body = body.child(code_row(ui, ln, "    response.body()", LineKind.Context, 0.0, p, narrow));
        ln += 1;
    }

    body = body.child(code_row(ui, ln, "}", LineKind.Context, 0.0, p, narrow));

    // Status message & icon
    var status_buf: u8[..128] = [];
    var status_c = p.secondary;
    var status_g = kui::Glyph.Edit;
    match st.phase {
        Thinking => {
            status_buf.append(kui::tr(ui, "Reading", "正在读取"));
            status_buf.append(" ");
            status_buf.append(st.file);
            status_g = kui::Glyph.Spinner;
        },
        Streaming => {
            status_buf.append(kui::tr(ui, "Writing changes", "正在写入改动"));
            status_g = kui::Glyph.Spinner;
        },
        Error => {
            status_buf.append(kui::tr(ui, "The model timed out. The original code is intact.", "模型响应超时，原始代码保持不变。"));
            status_c = p.danger;
            status_g = kui::Glyph.Alert;
        },
        Ready => {
            if st.empty_mode {
                status_buf.append(kui::tr(ui, "No changes needed", "无需修改"));
                status_g = kui::Glyph.Check;
            } else if pending > 0 {
                status_buf.append(int_to_str(pending));
                status_buf.append(" ");
                status_buf.append(kui::tr(ui, "changes to review", "项改动待审阅"));
                status_g = kui::Glyph.Edit;
            } else if accepted {
                status_buf.append(kui::tr(ui, "Changes accepted", "已接受改动"));
                status_c = p.success;
                status_g = kui::Glyph.Check;
            } else {
                status_buf.append(kui::tr(ui, "Changes rejected", "已拒绝改动"));
                status_g = kui::Glyph.Close;
            }
        },
    }

    let generating = st.phase == PatchPhase.Thinking || st.phase == PatchPhase.Streaming;
    let status_icon = if generating {
        render_patch_spinner(ui, anim_secs, status_c)
    } else {
        kui::glyph_icon(ui, status_g, 14.0, status_c)
    };

    var footer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(status_icon)
                .child(kui_ui::text_el(ui, status_buf).text_size(12.0).text_color(status_c))
        );

    if st.phase == PatchPhase.Ready && !st.empty_mode && pending > 0 {
        footer = footer.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .flex_none()
                .child(
                    kui_ui::div(ui)
                        .id_u64(rej_all_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reject all", "全部拒绝")).tab_index(0)
                        .h(30.0).px_pad(11.0).rounded(radius).bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                        .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Reject all", "全部拒绝")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(acc_all_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Accept all", "全部接受")).tab_index(0)
                        .h(30.0).px_pad(11.0).rounded(radius).bg(p.bright)
                        .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Accept all", "全部接受")).text_size(12.0).font_medium().text_color(p.inverse).whitespace_nowrap())
                )
        );
    } else {
        let ctrl_lbl = match st.phase {
            Thinking => kui::tr(ui, "Stop", "停止"),
            Streaming => kui::tr(ui, "Stop", "停止"),
            Error => kui::tr(ui, "Retry", "重试"),
            Ready => kui::tr(ui, "Regenerate", "重新生成"),
        };
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(ctrl_id).role(kgpui::Role.Button).aria_label(ctrl_lbl).tab_index(0)
                .h(30.0).px_pad(11.0).flex_none().rounded(radius).bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, ctrl_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    var plus_buf: u8[..16] = [];
    plus_buf.append("+");
    plus_buf.append(int_to_str(plus_n));
    var minus_buf: u8[..16] = [];
    minus_buf.append("−");
    minus_buf.append(int_to_str(minus_n));

    let summary_str: const u8[:] = if st.summary.len > 0 {
        st.summary
    } else {
        kui::tr(ui, "Add retry with backoff", "添加退避重试")
    };
    let mbm, has_mbm = kui::infer_app_brand(st.model);
    var top_head = kui_ui::div(ui).w_full().pl(4.0).flex_row().items_start().gap(8.0);
    if has_mbm {
        top_head = top_head.child(kui::brand_mark_el(ui, mbm, 16.0, p.ink));
    }
    top_head = top_head.child(
        kui_ui::div(ui)
            .flex_1()
            .min_w(0.0)
            .flex_col()
            .gap(2.0)
            .child(kui_ui::text_el(ui, summary_str).text_size(14.0).font_semibold().text_color(p.ink))
            .child(kui_ui::text_el(ui, st.model).text_size(12.0).text_color(p.secondary))
    );

    let code_box = kui_ui::div(ui)
        .w_full()
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(34.0)
                .px_pad(10.0)
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::glyph_icon(ui, kui::Glyph.FileText, 14.0, p.secondary))
                        .child(kui_ui::text_el(ui, st.file).text_size(12.0).font_medium().text_color(p.ink).truncate())
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .child(kui_ui::text_el(ui, plus_buf).text_size(12.0).font_medium().text_color(if plus_n == 0 { p.faint } else { p.success }).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, minus_buf).text_size(12.0).font_medium().text_color(if minus_n == 0 { p.faint } else { p.danger }).whitespace_nowrap())
                )
        )
        .child(body);

    let card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Code suggestion", "代码改动审阅"))
        .w_full()
        .max_w(700.0)
        .p(if narrow { 10.0 } else { 14.0 })
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(10.0)
        .child(top_head)
        .child(code_box)
        .child(footer);

    // Segmented scenario selector above card
    let seg_labels: const u8[:][3] = [
        kui::tr(ui, "Suggestion", "建议"),
        kui::tr(ui, "No changes", "无改动"),
        kui::tr(ui, "Error", "错误"),
    ];
    let seg_ids: u64[3] = [seg_sug_id, seg_emp_id, seg_err_id];
    let sel_seg: i64 = if st.phase == PatchPhase.Error { 2 } else if st.empty_mode { 1 } else { 0 };
    var seg = kui_ui::div(ui)
        .p(3.0)
        .rounded(radius)
        .bg(p.stage)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(3.0);

    for si in 0..3 {
        let act = sel_seg == si;
        seg = seg.child(
            kui_ui::div(ui)
                .id_u64(seg_ids[si])
                .role(kgpui::Role.Button)
                .aria_label(seg_labels[si])
                .tab_index(0)
                .h(30.0)
                .px_pad(12.0)
                .flex_none()
                .rounded(radius - 2.0)
                .bg(if act { p.panel } else { kgpui::transparent_black() })
                .when(act) { it.border_1().border_color(p.line) }
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, seg_labels[si]).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(seg)
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:code-suggestion");
    let sid_clk = kui_ui::eid_child(sid, "clk");
    var ph_i: i64 = 2; // Ready
    var emp: bool = false;
    var d0: i64 = 0;
    var d1: i64 = 0;
    var d2: i64 = 0;
    var s_start: f64 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // pack: ph_i + d0*10 + d1*100 + d2*1000
            r.int_val = 2;
            r.bool_val = false;
        }
        let v = r.int_val;
        ph_i = v % 10;
        d0 = (v / 10) % 10;
        d1 = (v / 100) % 10;
        d2 = (v / 1000) % 10;
        emp = r.bool_val;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized { rc.initialized = true; rc.clock.start_secs = -1.0; }
        s_start = rc.clock.start_secs;
    }

    let ph = match ph_i {
        0 => PatchPhase.Thinking,
        1 => PatchPhase.Streaming,
        2 => PatchPhase.Ready,
        _ => PatchPhase.Error,
    };
    var st = PatchReview {
        id_str: "code-suggestion",
        file: "fetch_invoice.rs",
        model: "Claude Sonnet 5.5",
        summary: "",
        phase: ph,
        empty_mode: emp,
        decisions: [d0, d1, d2],
        stream_start: s_start,
    };
    let el = st.render(ui);

    let out_ph: i64 = match st.phase {
        Thinking => 0,
        Streaming => 1,
        Ready => 2,
        Error => 3,
    };
    {
        let r .= ui.state_of(sid);
        r.int_val = out_ph + st.decisions[0] * 10 + st.decisions[1] * 100 + st.decisions[2] * 1000;
        r.bool_val = st.empty_mode;
    }
    {
        let rc .= ui.state_of(sid_clk);
        rc.clock.start_secs = st.stream_start;
    }
    el
}
