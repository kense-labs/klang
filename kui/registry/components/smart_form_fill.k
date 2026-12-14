// SmartFormFill — Host-driven extraction into editable fields, with confidence review, source highlight & undo.
// Direct pure-K port of upstream KUI `registry/src/components/smart_form_fill.rs`
// and `apps/story/src/extra_story/inputs.rs` ("smart-form-fill").

namespace kui_smart_form_fill;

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
import primitives.ops_surface;
import components.pro_chrome;

struct SmartField {
    id: const u8[:],
    label: const u8[:],
    initial: const u8[:],
}

struct SmartSuggestion {
    field: const u8[:],
    value: const u8[:],
    confidence: f32,
    source: const u8[:],
}

enum SmartFillEvent {
    Requested,
    Cancelled,
    Submitted,
}

enum SmartFillStatus {
    Idle,
    Reading,
    Ready,
    Stopped,
    Failed,
    Submitted,
}

struct FieldState {
    value: const u8[:],
    confidence: i64,
    needs_review: bool,
    filled: bool,
}

struct SmartFormFill {
    id_str: const u8[:],
    status: SmartFillStatus = SmartFillStatus.Ready,
    filled_count: i64 = 6,
    role_checked: bool = false,
    fail_next: bool = false,
    hovered_field: i64 = -1,
    fill_start: f64 = -1.0,
}

fn new(id: const u8[:] = "smart-form-fill") -> SmartFormFill {
    SmartFormFill {
        id_str: id,
        status: SmartFillStatus.Ready,
        filled_count: 6,
        role_checked: false,
        fail_next: false,
        hovered_field: -1,
        fill_start: -1.0,
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn render(st: SmartFormFill&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pp = kui::pro_palette();
    let rm = kui::disabled_motion();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);

    let field_labels: const u8[:][6] = [
        kui::tr(ui, "Full name", "全名"),
        kui::tr(ui, "Job title", "职位"),
        kui::tr(ui, "Company", "公司"),
        kui::tr(ui, "Email", "邮箱"),
        kui::tr(ui, "Phone", "电话"),
        kui::tr(ui, "Address", "地址"),
    ];
    let extracted_vals: const u8[:][6] = [
        "Maya Okafor",
        "Head of Partnerships",
        "Stripe",
        "maya@example.com",
        "+1 415 555 0100",
        "San Francisco, CA",
    ];
    let source_lines: const u8[:][6] = [
        "Name: Maya Okafor",
        "Role: Head of Partnerships",
        "Company: Stripe",
        "Email: maya@example.com",
        "Phone: +1 415 555 0100",
        "Address: San Francisco, CA",
    ];
    let confidences: i64[6] = [96, 72, 96, 96, 96, 96];

    let run_id = kui_ui::eid_index(base, 1);
    let stop_id = kui_ui::eid_index(base, 2);
    let undo_id = kui_ui::eid_index(base, 3);
    let save_id = kui_ui::eid_index(base, 4);
    let review_role_id = kui_ui::eid_index(base, 5);
    let fail_opt_id = kui_ui::eid_index(base, 6);

    if ui.was_clicked(run_id) {
        if st.fail_next {
            st.fail_next = false;
            st.status = SmartFillStatus.Failed;
            st.filled_count = 0;
            st.fill_start = -1.0;
        } else if rm {
            st.status = SmartFillStatus.Ready;
            st.filled_count = 6;
            st.role_checked = false;
            st.fill_start = -1.0;
        } else {
            st.status = SmartFillStatus.Reading;
            st.filled_count = 0;
            st.role_checked = false;
            st.fill_start = kui_ui::now_secs();
        }
    }
    if ui.was_clicked(stop_id) && st.status == SmartFillStatus.Reading {
        st.status = SmartFillStatus.Stopped;
        st.fill_start = -1.0;
    }
    if ui.was_clicked(undo_id) {
        st.status = SmartFillStatus.Idle;
        st.filled_count = 0;
        st.role_checked = false;
        st.fill_start = -1.0;
    }
    if ui.was_clicked(review_role_id) {
        st.role_checked = true;
    }
    if ui.was_clicked(save_id) && st.status != SmartFillStatus.Reading {
        let needs_rev = st.filled_count >= 2 && !st.role_checked;
        if !needs_rev {
            st.status = SmartFillStatus.Submitted;
        }
    }
    if ui.was_clicked(fail_opt_id) {
        st.fail_next = !st.fail_next;
    }

    // Sequential fill animation (600ms initial read + 140ms per field)
    if st.status == SmartFillStatus.Reading {
        if rm || st.fill_start < 0.0 {
            st.status = SmartFillStatus.Ready;
            st.filled_count = 6;
        } else {
            let dt = max(0.0, (kui_ui::now_secs() - st.fill_start) as f32);
            if dt < 0.45 {
                st.filled_count = 0;
                ui.request_animation_frame();
            } else {
                let n = min(6, floor((dt - 0.45) / 0.14) as i64 + 1);
                st.filled_count = n;
                if n >= 6 {
                    st.status = SmartFillStatus.Ready;
                    st.fill_start = -1.0;
                } else {
                    ui.request_animation_frame();
                }
            }
        }
    }

    // Track hovered field for source line highlighting
    var hov: i64 = -1;
    for fi in 0..6 {
        let fid = kui_ui::eid_index(base, 20 + fi);
        if ui.is_hovered(fid) { hov = fi; }
    }
    st.hovered_field = hov;

    // Source text box with line highlight corresponding to hovered field
    var source_lines_el = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .rounded(radius)
        .bg(p.stage)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(2.0);
    for li in 0..6 {
        let hl = st.hovered_field == li && li < st.filled_count;
        source_lines_el = source_lines_el.child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(4.0)
                .py_pad(1.0)
                .rounded(4.0)
                .bg(if hl { p.focus.opacity(0.20) } else { kgpui::transparent_black() })
                .child(kui_ui::text_el(ui, source_lines[li]).font_mono().text_size(12.0).text_color(p.ink))
        );
    }

    let source_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(5.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Source text", "来源文本")).text_size(12.0).font_medium().text_color(p.secondary))
        .child(source_lines_el);

    // 2-column extracted fields grid
    let cols: i64 = if ui.viewport_w >= 480.0 { 2 } else { 1 };
    let rows_n: i64 = (6 + cols - 1) / cols;
    var fields_grid = kui_ui::div(ui).w_full().flex_col().gap(10.0);

    for ri in 0..rows_n {
        var row_el = kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0);
        for ci in 0..cols {
            let fi = ri * cols + ci;
            if fi < 6 {
                let fid = kui_ui::eid_index(base, 20 + fi);
                let is_filled = fi < st.filled_count;
                let needs_rev = fi == 1 && is_filled && !st.role_checked;
                var conf_buf: u8[..48] = [];
                if is_filled {
                    conf_buf.append(kui::tr(ui, "Confidence", "可信度"));
                    conf_buf.append(" ");
                    conf_buf.append(int_to_str(confidences[fi]));
                    conf_buf.append("%");
                }
                var cell = kui_ui::div(ui)
                    .id_u64(fid)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, field_labels[fi]).text_size(12.0).font_medium().text_color(p.ink))
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .h(34.0)
                            .px_pad(10.0)
                            .rounded(radius)
                            .bg(p.panel)
                            .border_1()
                            .border_color(if needs_rev { pp.amber } else if is_filled { p.line } else { p.line })
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, if is_filled { extracted_vals[fi] } else { "—" })
                                    .text_size(13.0)
                                    .text_color(if is_filled { p.ink } else { p.faint })
                                    .truncate()
                            )
                    );
                if is_filled {
                    cell = cell.child(kui_ui::text_el(ui, conf_buf).text_size(11.0).text_color(p.secondary));
                }
                if needs_rev {
                    cell = cell
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Review this value", "请核对该值")).text_size(11.0).text_color(pp.amber_ink))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(review_role_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Mark checked", "确认无误"))
                                .tab_index(0)
                                .h(26.0)
                                .px_pad(9.0)
                                .rounded(6.0)
                                .bg(p.stage)
                                .hover_bg(p.hover)
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .cursor_pointer()
                                .focus_ring(p.focus)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Mark checked", "确认无误")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        );
                }
                row_el = row_el.child(cell);
            }
        }
        fields_grid = fields_grid.child(row_el);
    }

    // Status + footer actions
    let status_lbl = match st.status {
        Idle => kui::tr(ui, "Ready", "准备就绪"),
        Reading => kui::tr(ui, "Reading", "正在读取"),
        Ready => kui::tr(ui, "Review results", "请核对结果"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Submitted => kui::tr(ui, "Submitted", "已提交"),
    };

    var actions = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0);
    if st.status == SmartFillStatus.Reading {
        actions = actions.child(
            kui_ui::div(ui)
                .id_u64(stop_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Stop", "停止")).tab_index(0)
                .h(32.0).px_pad(11.0).flex_none().rounded(radius).bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Stop", "停止")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    } else {
        let run_lbl = if st.status == SmartFillStatus.Failed || st.status == SmartFillStatus.Stopped {
            kui::tr(ui, "Try again", "重试")
        } else {
            kui::tr(ui, "Fill from text", "从文本填写")
        };
        actions = actions.child(
            kui_ui::div(ui)
                .id_u64(run_id).role(kgpui::Role.Button).aria_label(run_lbl).tab_index(0)
                .h(32.0).px_pad(11.0).flex_none().rounded(radius).bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, run_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }
    actions = actions
        .child(
            kui_ui::div(ui)
                .id_u64(undo_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Undo fill", "撤销填写")).tab_index(0)
                .h(32.0).px_pad(10.0).flex_none().rounded(radius).hover_bg(p.hover)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(12.5).font_medium().text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(save_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Save", "保存")).tab_index(0)
                .h(32.0).px_pad(12.0).flex_none().rounded(radius).bg(p.bright)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Save", "保存")).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
        );

    var card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Smart form fill", "智能表单填写"))
        .w_full()
        .max_w(540.0)
        .p(20.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(14.0)
        .child(source_section)
        .child(fields_grid);

    if st.status == SmartFillStatus.Failed {
        card = card.child(
            kui_ui::div(ui)
                .role(kgpui::Role.Alert)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sample extraction failed. Try again.", "样例提取失败，请重试。")).text_size(12.5).text_color(p.danger))
        );
    }

    card = card.child(
        kui_ui::div(ui)
            .w_full()
            .pt(12.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(kui_ui::text_el(ui, status_lbl).text_size(12.0).text_color(p.secondary))
            .child(actions)
    );

    let fail_lbl = if st.fail_next {
        kui::tr(ui, "Next request will fail", "下次请求将失败")
    } else {
        kui::tr(ui, "Simulate a failed request", "模拟一次请求失败")
    };

    var wrap = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(fail_opt_id).role(kgpui::Role.Button).aria_label(fail_lbl).tab_index(0)
                .h(28.0).px_pad(10.0).rounded(radius).hover_bg(p.hover)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, fail_lbl).text_size(12.0).text_color(if st.fail_next { p.danger } else { p.secondary }).whitespace_nowrap())
        );

    if st.status == SmartFillStatus.Submitted {
        wrap = wrap.child(
            kui_ui::text_el(ui, kui::tr(ui, "Example submitted; no data saved", "示例已提交，未保存数据"))
                .text_size(12.0)
                .text_color(pp.green_ink)
        );
    }
    wrap
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:smart-form-fill");
    let sid_clk = kui_ui::eid_child(sid, "clk");
    var st_i: i64 = 2; // Ready
    var filled: i64 = 6;
    var r_chk: bool = false;
    var f_nxt: bool = false;
    var f_start: f64 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // pack: st_i + filled*10 + flags*100
            r.int_val = 2 + 60;
        }
        let v = r.int_val;
        st_i = v % 10;
        filled = (v / 10) % 10;
        let flags = v / 100;
        r_chk = (flags & 1) != 0;
        f_nxt = (flags & 2) != 0;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized { rc.initialized = true; rc.clock.start_secs = -1.0; }
        f_start = rc.clock.start_secs;
    }

    let status = match st_i {
        0 => SmartFillStatus.Idle,
        1 => SmartFillStatus.Reading,
        2 => SmartFillStatus.Ready,
        3 => SmartFillStatus.Stopped,
        4 => SmartFillStatus.Failed,
        _ => SmartFillStatus.Submitted,
    };

    var st = SmartFormFill {
        id_str: "smart-form-fill",
        status: status,
        filled_count: filled,
        role_checked: r_chk,
        fail_next: f_nxt,
        hovered_field: -1,
        fill_start: f_start,
    };
    let el = st.render(ui);

    let os: i64 = match st.status { Idle => 0, Reading => 1, Ready => 2, Stopped => 3, Failed => 4, Submitted => 5 };
    {
        let r .= ui.state_of(sid);
        var flags: i64 = 0;
        if st.role_checked { flags |= 1; }
        if st.fail_next { flags |= 2; }
        r.int_val = os + st.filled_count * 10 + flags * 100;
    }
    {
        let rc .= ui.state_of(sid_clk);
        rc.clock.start_secs = st.fill_start;
    }
    el
}
