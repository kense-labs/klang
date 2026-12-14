// ResponseFeedback — Inline thumbs up/down rating bar with structured reason chips,
// multi-line optional note editor, spring expansion, simulated submission retry & thank-you confirmation.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/response_feedback.rs
// and apps/story/src/extra_story/feedback.rs.

namespace kui_response_feedback;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.clipboard;
import primitives.editor;
import primitives.brand_mark;
import primitives.pro_icons;
import components.pro_chrome;

/// Whether a response was useful.
enum FeedbackRating {
    None,
    Positive,
    Negative,
}

/// A single submission. The host owns networking and reports its result.
struct FeedbackSubmission {
    message_id: u8[..48] = [],
    request_id: u64 = 0,
    rating: FeedbackRating = FeedbackRating.None,
    reason_mask: i64 = 0,
    note: u8[..256] = [],
}

enum ResponseFeedbackEvent {
    None,
    Submit,
    RatingChanged,
}

enum FeedbackPhase {
    Form,
    Pending,
    Failed,
    ThankYou,
}

/// Inline feedback form with explicit host acknowledgement and retry.
struct ResponseFeedback {
    initialized: bool = false,
    id_str: u8[..48] = [],
    message_id: u8[..48] = [],
    model_name: u8[..64] = [],
    has_response: bool = false,
    rating: FeedbackRating = FeedbackRating.None,
    reason_mask: i64 = 0,
    editor: kui::Editor = kui::Editor { .. },
    phase: FeedbackPhase = FeedbackPhase.Form,
    expanded: bool = false,
    expansion: kui_ui::Slide = kui_ui::Slide {},
    sequence: u64 = 0,
    submitted_at: f64 = -10.0,
    thank_you_at: f64 = -10.0,
    copied_at: f64 = -10.0,
    fail_next: bool = true,
    last_event: ResponseFeedbackEvent = ResponseFeedbackEvent.None,
    last_submission: FeedbackSubmission = FeedbackSubmission { .. },
}

fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 48);
    for i in 0..n { dst.push(s[i]); }
}

fn set_u8_64(dst: u8[..64]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 64);
    for i in 0..n { dst.push(s[i]); }
}

fn set_u8_256(dst: u8[..256]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 256);
    for i in 0..n { dst.push(s[i]); }
}

fn has_bit(mask: i64, idx: i64) -> bool {
    let sh: i64 = if idx == 0 { 1 } else if idx == 1 { 2 } else { 4 };
    ((mask / sh) % 2) == 1
}

fn flip_bit(mask: i64, idx: i64) -> i64 {
    let sh: i64 = if idx == 0 { 1 } else if idx == 1 { 2 } else { 4 };
    if ((mask / sh) % 2) == 1 { mask - sh } else { mask + sh }
}

fn thumb_down_svg() -> const u8[:] {
    // Exact 180-degree rotation of Glyph::Like on the 24x24 grid
    "<path d=\"M21 14 L17 14 L17 3 L21 3 L21 14 M17 13 L13 17 L12 21 L10 21 L9 19 L10 14 L4 14 L3 12 L5 4 L7 3 L13 3 L17 5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>"
}

fn choose_rating(st: ResponseFeedback&, rating: FeedbackRating, rm: bool) {
    if st.phase == FeedbackPhase.Pending { return; }
    if st.rating == rating && st.expanded {
        st.expanded = false;
        st.expansion.duration(0.0, 0.24, rm);
    } else {
        if st.rating != rating {
            st.reason_mask = 0;
        }
        st.rating = rating;
        st.phase = FeedbackPhase.Form;
        st.expanded = true;
        st.expansion.duration(1.0, 0.24, rm);
        st.last_event = ResponseFeedbackEvent.RatingChanged;
    }
}

fn submit_feedback(st: ResponseFeedback&, now: f64) {
    if st.rating == FeedbackRating.None { return; }
    if st.phase == FeedbackPhase.Pending { return; }
    st.sequence += 1;
    st.phase = FeedbackPhase.Pending;
    st.submitted_at = now;
    st.last_event = ResponseFeedbackEvent.Submit;
    set_u8_48(st.last_submission.message_id, st.message_id);
    st.last_submission.request_id = st.sequence;
    st.last_submission.rating = st.rating;
    st.last_submission.reason_mask = st.reason_mask;
    set_u8_256(st.last_submission.note, st.editor.value);
}

fn complete_feedback(st: ResponseFeedback&, request_id: u64, success: bool, now: f64) {
    if st.phase != FeedbackPhase.Pending || request_id != st.sequence { return; }
    if success {
        st.phase = FeedbackPhase.ThankYou;
        st.thank_you_at = now;
    } else {
        st.phase = FeedbackPhase.Failed;
    }
}

fn init_feedback(st: ResponseFeedback&, id: const u8[:], message_id: const u8[:], model: const u8[:]) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_48(st.id_str, id);
    set_u8_48(st.message_id, message_id);
    set_u8_64(st.model_name, model);
    st.has_response = model.len > 0;
    st.rating = FeedbackRating.None;
    st.reason_mask = 0;
    st.editor = kui::editor_new(str(id, "-note"), kui::InputMode.Multi, "");
    st.phase = FeedbackPhase.Form;
    st.expanded = false;
    st.expansion = kui_ui::slide_new(0.0);
    st.sequence = 0;
    st.fail_next = true;
}

fn render(st: ResponseFeedback&, ui: kui_ui::Ui&, response_text: const u8[:]) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(st.id_str);

    // Simulated async submission (550ms) and thank-you auto-collapse (1600ms) from extra_story/feedback.rs
    if st.phase == FeedbackPhase.Pending {
        if now - st.submitted_at >= 0.55 {
            let fail = st.fail_next;
            st.fail_next = false;
            complete_feedback(st, st.sequence, !fail, now);
        } else {
            ui.request_animation_frame();
        }
    } else if st.phase == FeedbackPhase.ThankYou && st.expanded {
        if now - st.thank_you_at >= 1.6 {
            st.expanded = false;
            st.expansion.duration(0.0, 0.24, rm);
        } else {
            ui.request_animation_frame();
        }
    }

    // Handle copy, thumbs up, thumbs down clicks
    let copy_id = kui_ui::eid_child(base, "copy");
    if ui.was_clicked(copy_id) {
        let _ = kui::clipboard_write(ui, response_text);
        st.copied_at = now;
    }
    let copied = (now - st.copied_at) < 1.8;
    if copied { ui.request_animation_frame(); }

    let pos_id = kui_ui::eid_child(base, "positive");
    if ui.was_clicked(pos_id) {
        choose_rating(st, FeedbackRating.Positive, rm);
    }

    let neg_id = kui_ui::eid_child(base, "negative");
    if ui.was_clicked(neg_id) {
        choose_rating(st, FeedbackRating.Negative, rm);
    }

    // Handle reason chip toggles & submit button click
    if st.expanded && st.phase != FeedbackPhase.ThankYou {
        for idx in 0..3 {
            let rid = kui_ui::eid_index(base, 20 + idx);
            if ui.was_clicked(rid) && st.phase != FeedbackPhase.Pending {
                st.reason_mask = flip_bit(st.reason_mask, idx);
            }
        }
        let submit_id = kui_ui::eid_child(base, "submit-feedback");
        if ui.was_clicked(submit_id) {
            submit_feedback(st, now);
        }
        let note_id = st.editor.id;
        if ui.was_clicked(note_id) {
            ui.set_focus(note_id, false);
        }
        let _ = st.editor.handle_input(ui);
    }

    let raw_h, h_anim = st.expansion.value(rm);
    if h_anim { ui.request_animation_frame(); }
    let height = kui_ui::clamp01(raw_h);

    // Action bar: optional CopyButton + Thumbs Up + Thumbs Down
    var actions = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    if st.has_response {
        let copy_lbl = kui::tr(ui, "Copy answer", "复制回答");
        actions = actions.child(
            kui_ui::div(ui)
                .id_u64(copy_id)
                .role(kgpui::Role.Button)
                .aria_label(copy_lbl)
                .tab_index(0)
                .size(36.0)
                .flex_none()
                .rounded(8.0)
                .bg(kgpui::transparent_black())
                .hover_bg(p.tray)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(
                    ui,
                    if copied { kui::Glyph.Check } else { kui::Glyph.Copy },
                    16.0,
                    if copied { p.success } else { p.secondary },
                ))
        );
    }

    let pos_active = st.rating == FeedbackRating.Positive;
    let pos_lbl = kui::tr(ui, "Good response", "回答有帮助");
    actions = actions.child(
        kui_ui::div(ui)
            .id_u64(pos_id)
            .role(kgpui::Role.Button)
            .aria_label(pos_lbl)
            .tab_index(0)
            .selected(pos_active)
            .size(36.0)
            .flex_none()
            .rounded(8.0)
            .bg(if pos_active { p.tray } else { kgpui::transparent_black() })
            .hover_bg(p.tray)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Like, 16.0, if pos_active { p.ink } else { p.secondary }))
    );

    let neg_active = st.rating == FeedbackRating.Negative;
    let neg_lbl = kui::tr(ui, "Bad response", "回答没有帮助");
    actions = actions.child(
        kui_ui::div(ui)
            .id_u64(neg_id)
            .role(kgpui::Role.Button)
            .aria_label(neg_lbl)
            .tab_index(0)
            .selected(neg_active)
            .size(36.0)
            .flex_none()
            .rounded(8.0)
            .bg(if neg_active { p.tray } else { kgpui::transparent_black() })
            .hover_bg(p.tray)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui_ui::svg_el(ui, thumb_down_svg(), 16.0, 24.0, if neg_active { p.ink } else { p.secondary }))
    );

    // Collapsible feedback drawer
    var panel = kui_ui::div(ui)
        .w_full()
        .overflow_hidden()
        .max_h(280.0 * height)
        .opacity(height);

    if height > 0.01 || st.expanded {
        var body = kui_ui::div(ui).w_full().flex_col().gap(12.0).p(12.0);
        if st.phase == FeedbackPhase.ThankYou {
            body = body.child(
                kui_ui::div(ui)
                    .w_full()
                    .min_h(32.0)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::glyph_icon(ui, kui::Glyph.Check, 16.0, p.success))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Thank you for your feedback", "感谢你的反馈")).text_size(14.0).font_medium().text_color(p.ink))
            );
        } else {
            let positive = st.rating == FeedbackRating.Positive;
            let prompt = if positive {
                kui::tr(ui, "What was helpful?", "哪些地方有帮助？")
            } else {
                kui::tr(ui, "What could be better?", "哪些地方需要改进？")
            };
            body = body.child(kui_ui::text_el(ui, prompt).text_size(14.0).font_medium().text_color(p.ink));

            var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(8.0);
            for idx in 0..3 {
                let chip_lbl = if positive {
                    if idx == 0 { kui::tr(ui, "Accurate", "准确") }
                    else if idx == 1 { kui::tr(ui, "Clear", "清晰") }
                    else { kui::tr(ui, "Useful", "有用") }
                } else {
                    if idx == 0 { kui::tr(ui, "Inaccurate", "不准确") }
                    else if idx == 1 { kui::tr(ui, "Incomplete", "不完整") }
                    else { kui::tr(ui, "Unsafe", "不安全") }
                };
                let sel = has_bit(st.reason_mask, idx);
                let rid = kui_ui::eid_index(base, 20 + idx);
                chips = chips.child(
                    kui_ui::div(ui)
                        .id_u64(rid)
                        .role(kgpui::Role.Button)
                        .aria_label(chip_lbl)
                        .tab_index(0)
                        .selected(sel)
                        .h(32.0)
                        .px_pad(12.0)
                        .flex_none()
                        .rounded(8.0)
                        .border_1()
                        .border_color(if sel { p.ink } else { p.line })
                        .bg(if sel { p.ink } else { p.panel })
                        .hover_bg(if sel { p.ink } else { p.tray })
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, chip_lbl).text_size(12.0).font_medium().text_color(if sel { p.inverse } else { p.secondary }).whitespace_nowrap())
                );
            }
            body = body.child(chips);

            // Multi-line note editor
            let focused = ui.is_focused(st.editor.id);
            let placeholder = kui::tr(ui, "Optional note", "补充说明（可选）");
            let note_text: const u8[:] = if st.editor.value.len > 0 { st.editor.value } else { placeholder };
            let note_col = if st.editor.value.len > 0 { p.ink } else { p.faint };
            body = body.child(
                kui_ui::div(ui)
                    .id_u64(st.editor.id)
                    .role(kgpui::Role.TextField)
                    .aria_label(placeholder)
                    .tab_index(0)
                    .w_full()
                    .h(72.0)
                    .px_pad(12.0)
                    .py_pad(8.0)
                    .rounded(8.0)
                    .border_1()
                    .border_color(if focused { p.focus } else { p.line })
                    .bg(p.panel)
                    .cursor_text()
                    .child(kui_ui::text_el(ui, note_text).text_size(13.0).text_color(note_col))
            );

            if st.phase == FeedbackPhase.Failed {
                body = body.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Could not send. Please retry.", "发送失败，请重试。"))
                        .text_size(12.5)
                        .text_color(p.danger)
                );
            }

            let submit_lbl = match st.phase {
                Pending => kui::tr(ui, "Sending…", "发送中…"),
                Failed => kui::tr(ui, "Try again", "重试"),
                _ => kui::tr(ui, "Submit", "提交"),
            };
            let submit_id = kui_ui::eid_child(base, "submit-feedback");
            body = body.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::div(ui)
                            .id_u64(submit_id)
                            .role(kgpui::Role.Button)
                            .aria_label(submit_lbl)
                            .tab_index(0)
                            .h(32.0)
                            .px_pad(12.0)
                            .flex_none()
                            .rounded(radius)
                            .bg(p.bright)
                            .hover_bg(kui::primary_hover(p, 0.12))
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .focus_ring(p.focus)
                            .child(kui_ui::text_el(ui, submit_lbl).text_size(13.0).font_medium().text_color(p.inverse).whitespace_nowrap())
                    )
            );
        }
        panel = panel.child(body);
    }

    var root_el = kui_ui::div(ui)
        .id_u64(base)
        .flex_col()
        .w_full()
        .max_w(600.0);

    if st.has_response {
        let bm, has_bm = kui::infer_app_brand(st.model_name);
        var hdr = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0);
        if has_bm {
            hdr = hdr.child(kui::brand_mark_el(ui, bm, 16.0, p.ink));
        }
        hdr = hdr.child(kui_ui::text_el(ui, st.model_name).text_size(13.5).font_medium().text_color(p.ink));

        root_el = root_el
            .p(16.0)
            .gap(10.0)
            .bg(p.panel)
            .rounded(radius)
            .border_1()
            .border_color(p.line)
            .child(hdr)
            .child(kui_ui::text_el(ui, response_text).text_size(14.0).line_height(22.0).text_color(p.ink));
    }

    root_el.child(actions).child(panel)
}

var preview_states: ResponseFeedback[24] = [ResponseFeedback { .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:response_feedback:session") {
        g_demo = ResponseFeedback { .. };
    }
    init_feedback(g_demo, "example-feedback", "example-message", "Claude Sonnet 5.5");
    let answer = kui::tr(
        ui,
        "To prepare the release, verify the build in staging and run the checkout smoke test. Then publish the changelog and keep an eye on the first deployment.",
        "发布前，先在预发布环境验证构建并测试结账流程。然后发布更新日志，留意首次部署的运行情况。",
    );
    kui_ui::div(ui)
        .w_full()
        .max_w(522.0)
        .flex_col()
        .child(render(g_demo, ui, answer))
}
