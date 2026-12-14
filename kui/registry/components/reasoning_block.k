// ReasoningBlock (ExplanationNote) — Stream public progress notes and disclose their completed transcript.
// Direct pure-K port of upstream KUI `registry/src/components/reasoning_block.rs`
// and `apps/story/src/family_story/operations/reasoning.rs` ("reasoning-block").

namespace kui_reasoning_block;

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
import primitives.clipboard;
import primitives.ops_surface;
import components.pro_chrome;

enum NoteState {
    Live,
    Finished,
    Stopped,
    Interrupted,
}

struct StopRequested {}
struct RetryRequested {}

struct ParagraphInk {
    visible_len: i64,
}

struct ExplanationNote {
    id_str: const u8[:],
    state: NoteState = NoteState.Live,
    expanded: bool = false,
    elapsed: i64 = 4,
    copied: bool = false,
    stream_start: f64 = -1.0,
    visible_steps: i64 = 3,
}

fn new(id: const u8[:] = "reasoning-block") -> ExplanationNote {
    ExplanationNote {
        id_str: id,
        state: NoteState.Live,
        expanded: false,
        elapsed: 3,
        copied: false,
        stream_start: -1.0,
        visible_steps: 3,
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn step_heading(ui: const kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "Inspecting the receipt worker", "检查收据任务"),
        1 => kui::tr(ui, "Comparing the delivery times", "核对投递时间"),
        2 => kui::tr(ui, "Following the duplicate", "追踪重复记录"),
        _ => kui::tr(ui, "Preparing the change", "准备修复方案"),
    }
}

fn step_body(ui: const kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(
            ui,
            "The worker stores each invoice before sending its receipt. I'm checking which part can run a second time when the same event arrives again.",
            "收据任务先保存账单，再发送邮件。我要核对同一事件再次送达时，哪些步骤会被重复执行。",
        ),
        1 => kui::tr(
            ui,
            "The second delivery arrived while the first receipt was still rendering. Both requests carry the same event ID, even though they reached different workers.",
            "第二次投递发生在第一份收据还在渲染时。两次请求被不同进程接收，但它们携带的事件标识相同。",
        ),
        2 => kui::tr(
            ui,
            "Each worker made a fresh dispatch key. The mail queue accepted both jobs because it had no stable identifier that connected them to the original invoice.",
            "两个进程各自生成了发送标识。邮件队列无法据此识别同一张账单，所以两个任务都被接收了。",
        ),
        _ => kui::tr(
            ui,
            "Reserve the event ID in the invoice transaction, acknowledge the delivery, and let the queue render the receipt. A repeated event will reuse the existing record.",
            "在账单事务中记录事件标识，先确认投递，再由队列渲染收据。相同事件再次到达时，就能复用已有记录。",
        ),
    }
}

fn render(st: ExplanationNote&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);

    let seg_live_id = kui_ui::eid_index(base, 1);
    let seg_fin_id = kui_ui::eid_index(base, 2);
    let seg_int_id = kui_ui::eid_index(base, 3);
    let toggle_id = kui_ui::eid_index(base, 4);
    let action_id = kui_ui::eid_index(base, 5);
    let preview_id = kui_ui::eid_index(base, 6);
    let copy_id = kui_ui::eid_index(base, 7);

    if ui.was_clicked(seg_live_id) {
        st.state = NoteState.Live;
        st.expanded = false;
        st.copied = false;
        st.elapsed = 0;
        st.visible_steps = 1;
        st.stream_start = kui_ui::now_secs();
    }
    if ui.was_clicked(seg_fin_id) {
        st.state = NoteState.Finished;
        st.expanded = true;
        st.copied = false;
        st.elapsed = 7;
        st.visible_steps = 4;
        st.stream_start = -1.0;
    }
    if ui.was_clicked(seg_int_id) {
        st.state = NoteState.Interrupted;
        st.expanded = true;
        st.copied = false;
        st.elapsed = 4;
        st.visible_steps = 2;
        st.stream_start = -1.0;
    }
    if ui.was_clicked(toggle_id) {
        st.expanded = !st.expanded;
    }
    if ui.was_clicked(preview_id) {
        st.expanded = true;
    }
    if ui.was_clicked(action_id) {
        if st.state == NoteState.Live {
            st.state = NoteState.Stopped;
            st.stream_start = -1.0;
        } else if st.state == NoteState.Interrupted {
            st.state = NoteState.Live;
            st.expanded = false;
            st.copied = false;
            st.elapsed = 0;
            st.visible_steps = 1;
            st.stream_start = kui_ui::now_secs();
        }
    }
    if ui.was_clicked(copy_id) {
        st.copied = true;
        kui::clipboard_write(ui, step_body(ui, 0));
    }

    // Live shimmer & streaming progression
    let is_live = st.state == NoteState.Live;
    var shimmer_alpha: f32 = 1.0;
    if is_live && !rm {
        let now = kui_ui::now_secs();
        if st.stream_start < 0.0 { st.stream_start = now; }
        let dt = max(0.0, (now - st.stream_start) as f32);
        st.elapsed = min(4, floor(dt) as i64);
        st.visible_steps = max(1, min(4, floor(dt / 0.95) as i64 + 1));
        shimmer_alpha = 0.55 + 0.45 * (0.5 + 0.5 * sin(dt * PI));
        if dt >= 4.2 {
            st.state = NoteState.Finished;
            st.elapsed = 4;
            st.visible_steps = 4;
            st.expanded = true;
            st.stream_start = -1.0;
        } else {
            ui.request_animation_frame();
        }
    }

    let live_now = st.state == NoteState.Live;

    // Header label
    var label_buf: u8[..64] = [];
    match st.state {
        Live => {
            label_buf.append(kui::tr(ui, "Thinking", "正在思考"));
        },
        Finished => {
            if st.elapsed == 0 {
                label_buf.append(kui::tr(ui, "Thought process", "思考过程"));
            } else {
                label_buf.append(kui::tr(ui, "Thought for", "思考用时"));
                label_buf.append(" ");
                label_buf.append(int_to_str(st.elapsed));
                label_buf.append("s");
            }
        },
        Stopped => {
            label_buf.append(kui::tr(ui, "Stopped after", "已停止，用时"));
            label_buf.append(" ");
            label_buf.append(int_to_str(max(1, st.elapsed)));
            label_buf.append("s");
        },
        Interrupted => {
            label_buf.append(kui::tr(ui, "Thinking interrupted", "思考中断"));
        },
    }

    var heading = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui_ui::div(ui).role(kgpui::Role.Image).aria_label("Kense")
            .size(18.0).flex_none().flex_row().items_center().justify_center()
            .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 22.0, p.ink)));

    if st.state == NoteState.Interrupted {
        heading = heading.child(kui::glyph_icon(ui, kui::Glyph.Alert, 14.0, p.danger));
    }
    heading = heading.child(
        kui_ui::text_el(ui, label_buf)
            .text_size(14.0)
            .font_medium()
            .text_color(if live_now { p.secondary.blend(p.ink.opacity(shimmer_alpha)) } else { p.ink })
            .whitespace_nowrap()
    );
    if live_now {
        var sbuf: u8[..16] = [];
        sbuf.append(int_to_str(st.elapsed));
        sbuf.append("s");
        heading = heading.child(kui_ui::text_el(ui, sbuf).text_size(12.0).text_color(p.faint).whitespace_nowrap());
    }

    var header = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(toggle_id)
                .role(kgpui::Role.Button)
                .aria_label(label_buf)
                .expanded(st.expanded)
                .tab_index(0)
                .h_full()
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(heading)
        );

    if live_now || st.state == NoteState.Interrupted {
        let act_lbl = if live_now { kui::tr(ui, "Stop", "停止") } else { kui::tr(ui, "Retry", "重试") };
        var act_btn = kui_ui::div(ui)
            .id_u64(action_id)
            .role(kgpui::Role.Button)
            .aria_label(act_lbl)
            .tab_index(0)
            .h(28.0)
            .px_pad(10.0)
            .flex_none()
            .rounded(radius)
            .bg(p.panel)
            .hover_bg(p.hover)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .focus_ring(p.focus);
        if live_now {
            act_btn = act_btn.child(kui_ui::div(ui).size(6.0).rounded(1.5).bg(p.secondary));
        }
        act_btn = act_btn.child(kui_ui::text_el(ui, act_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        header = header.child(act_btn);
    }

    header = header.child(
        kui::glyph_icon(ui, if st.expanded { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.faint)
    );

    var card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(label_buf)
        .w_full()
        .max_w(522.0)
        .px_pad(16.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .child(header);

    // Live 2-line preview with subtle top fade when collapsed
    if live_now && !st.expanded {
        let latest_i = max(0, min(3, st.visible_steps - 1));
        card = card.child(
            kui_ui::div(ui)
                .id_u64(preview_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Expand reasoning", "展开思考过程"))
                .tab_index(0)
                .w_full()
                .pl(28.0)
                .pb(12.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .w_full()
                        .max_h(44.0)
                        .overflow_hidden()
                        .child(
                            kui_ui::text_el(ui, step_body(ui, latest_i))
                                .text_size(13.5)
                                .line_height(20.0)
                                .text_color(p.secondary)
                        )
                        .child(
                            kui_ui::div(ui)
                                .absolute()
                                .top(0.0)
                                .left(0.0)
                                .right(0.0)
                                .h(14.0)
                                .bg_gradient(p.panel, p.panel.opacity(0.0), (PI as f32) * 0.5)
                        )
                )
        );
    }

    // Expanded full step-by-step transcript
    if st.expanded {
        let show_n = max(1, min(4, st.visible_steps));
        var steps_col = kui_ui::div(ui)
            .w_full()
            .ml(9.0)
            .border_l_1()
            .border_color(p.line)
            .flex_col()
            .gap(13.0);

        for i in 0..show_n {
            steps_col = steps_col.child(
                kui_ui::div(ui)
                    .relative()
                    .w_full()
                    .pl(18.0)
                    .flex_col()
                    .gap(3.0)
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(-4.0)
                            .top(6.0)
                            .size(7.0)
                            .rounded_full()
                            .border_1()
                            .border_color(p.faint)
                            .bg(p.panel)
                    )
                    .child(kui_ui::text_el(ui, step_heading(ui, i)).text_size(13.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, step_body(ui, i)).text_size(13.0).line_height(20.0).text_color(p.secondary))
            );
        }

        let foot_g = match st.state {
            Finished => kui::Glyph.Check,
            Stopped => kui::Glyph.Pause,
            Interrupted => kui::Glyph.Alert,
            Live => kui::Glyph.Clock,
        };
        let foot_ink = match st.state {
            Finished => p.success,
            Interrupted => p.danger,
            _ => p.secondary,
        };
        let foot_text = match st.state {
            Finished => kui::tr(ui, "Done", "已完成"),
            Stopped => kui::tr(ui, "Stopped", "已停止"),
            Interrupted => kui::tr(ui, "The connection was lost while receiving the next step.", "接收下一步内容时连接中断。"),
            Live => kui::tr(ui, "Thinking", "正在思考"),
        };
        let copy_lbl = if st.copied {
            kui::tr(ui, "Copied", "已复制")
        } else {
            kui::tr(ui, "Copy reasoning", "复制思考过程")
        };

        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .pt(2.0)
                .pb(12.0)
                .flex_col()
                .gap(11.0)
                .child(steps_col)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .min_h(28.0)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui::glyph_icon(ui, foot_g, 14.0, foot_ink))
                        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, foot_text).text_size(12.0).text_color(p.secondary)))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(copy_id)
                                .role(kgpui::Role.Button)
                                .aria_label(copy_lbl)
                                .tab_index(0)
                                .h(28.0)
                                .px_pad(8.0)
                                .flex_none()
                                .rounded(radius)
                                .hover_bg(p.hover)
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .cursor_pointer()
                                .focus_ring(p.focus)
                                .child(kui::glyph_icon(ui, if st.copied { kui::Glyph.Check } else { kui::Glyph.Copy }, 14.0, p.secondary))
                                .child(kui_ui::text_el(ui, copy_lbl).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                        )
                )
        );
    }

    // Segmented scenario controls above card (matching reasoning.rs + operations.rs)
    let seg_labels: const u8[:][3] = [
        kui::tr(ui, "Live", "进行中"),
        kui::tr(ui, "Finished", "已完成"),
        kui::tr(ui, "Interrupted", "已中断"),
    ];
    let seg_ids: u64[3] = [seg_live_id, seg_fin_id, seg_int_id];
    let sel_seg: i64 = match st.state {
        Finished => 1,
        Interrupted => 2,
        _ => 0,
    };

    var seg_bar = kui_ui::div(ui)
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
        seg_bar = seg_bar.child(
            kui_ui::div(ui)
                .id_u64(seg_ids[si])
                .role(kgpui::Role.Button)
                .aria_label(seg_labels[si])
                .tab_index(0)
                .h(32.0)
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
                .child(kui_ui::text_el(ui, seg_labels[si]).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(16.0)
        .child(seg_bar)
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:reasoning-block");
    let sid_clk = kui_ui::eid_child(sid, "clk");
    var st_idx: i64 = 1; // Default to Finished expanded so first render shows rich reasoning transcript!
    var expanded: bool = true;
    var elapsed: i64 = 7;
    var copied: bool = false;
    var v_steps: i64 = 4;
    var s_start: f64 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // pack: st_idx + v_steps*10 + elapsed*100 + flags*10000
            r.int_val = 1 + 4 * 10 + 7 * 100 + 1 * 10000;
        }
        let v = r.int_val;
        st_idx = v % 10;
        v_steps = (v / 10) % 10;
        elapsed = (v / 100) % 100;
        let flags = v / 10000;
        expanded = (flags & 1) != 0;
        copied = (flags & 2) != 0;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized { rc.initialized = true; rc.clock.start_secs = -1.0; }
        s_start = rc.clock.start_secs;
    }

    let ns = match st_idx {
        0 => NoteState.Live,
        1 => NoteState.Finished,
        2 => NoteState.Stopped,
        _ => NoteState.Interrupted,
    };
    var st = ExplanationNote {
        id_str: "reasoning-block",
        state: ns,
        expanded: expanded,
        elapsed: elapsed,
        copied: copied,
        stream_start: s_start,
        visible_steps: v_steps,
    };
    let el = st.render(ui);

    let out_idx: i64 = match st.state {
        Live => 0,
        Finished => 1,
        Stopped => 2,
        Interrupted => 3,
    };
    {
        let r .= ui.state_of(sid);
        var flags: i64 = 0;
        if st.expanded { flags |= 1; }
        if st.copied { flags |= 2; }
        r.int_val = out_idx + st.visible_steps * 10 + min(99, st.elapsed) * 100 + flags * 10000;
    }
    {
        let rc .= ui.state_of(sid_clk);
        rc.clock.start_secs = st.stream_start;
    }
    el
}
