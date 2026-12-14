// EmptyState — Actionable empty view with animated copy and icon replacement.
// Source-to-source pure-K port of KUI registry/src/components/empty_state.rs
// and apps/story/src/family_story/workspace.rs.

namespace kui_empty_state;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct EmptyContent {
    title: const u8[:],
    description: const u8[:],
    glyph: kui::Glyph = kui::Glyph.ClosedFolder,
    action: const u8[:] = "",
    has_action: bool = false,
    secondary_action: bool = false,
}

fn empty_content(
    title: const u8[:],
    description: const u8[:],
    glyph: kui::Glyph,
    action: const u8[:],
    secondary_action: bool,
) -> EmptyContent {
    EmptyContent {
        title: title,
        description: description,
        glyph: glyph,
        action: action,
        has_action: action.len > 0,
        secondary_action: secondary_action,
    }
}

struct State {
    id_str: const u8[:],
    created: bool = false,
    had_prev: bool = false,
    prev_created: bool = false,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

fn new(id: const u8[:] = "saved-views") -> State {
    State {
        id_str: id,
        created: false,
        had_prev: false,
        prev_created: false,
        clock: kui_ui::phase_clock_new(),
    }
}

fn story_content(ui: const kui_ui::Ui&, saved: bool) -> EmptyContent {
    if saved {
        return empty_content(
            kui::tr(ui, "View created", "视图已创建"),
            kui::tr(
                ui,
                "Launch review is saved with your current filters.",
                "发布评审已保存当前筛选条件。",
            ),
            kui::Glyph.FolderCheck,
            kui::tr(ui, "Undo", "撤销"),
            true,
        );
    }
    empty_content(
        kui::tr(ui, "No saved views", "还没有保存的视图"),
        kui::tr(
            ui,
            "Create a view to keep your favorite filters close at hand.",
            "创建视图，随时使用常用的筛选条件。",
        ),
        kui::Glyph.ClosedFolder,
        kui::tr(ui, "Create view", "创建视图"),
        false,
    )
}

fn render_copy(ui: kui_ui::Ui&, c: EmptyContent, p: kui::Paint) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_col()
        .items_center()
        .w_full()
        .child(
            kui_ui::text_el(ui, c.title)
                .text_size(16.0)
                .line_height(22.0)
                .font_medium()
                .text_center()
                .text_color(p.ink),
        )
        .child(
            kui_ui::div(ui)
                .mt(8.0)
                .max_w(288.0)
                .w_full()
                .flex_col()
                .items_center()
                .child(
                    kui_ui::text_el(ui, c.description)
                        .text_size(14.0)
                        .line_height(20.0)
                        .text_center()
                        .text_color(p.secondary),
                ),
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let root_id = kui_ui::eid_hash(st.id_str);
    let action_eid = kui_ui::eid_child(root_id, "empty-action");

    if ui.was_clicked(action_eid) {
        st.prev_created = st.created;
        st.had_prev = true;
        st.created = !st.created;
        st.clock.restart(ui.reduced_motion);
        ui.request_animation_frame();
    }

    let content = story_content(ui, st.created);
    let prev = story_content(ui, st.prev_created);

    let age, anim = st.clock.time(0.6, ui.reduced_motion);
    if anim { ui.request_animation_frame(); }

    let f = if st.had_prev { kui_ui::ease(min(1.0, age / 0.24)) } else { 1.0 };
    let out = if st.had_prev { 1.0 - kui_ui::ease(min(1.0, age / 0.16)) } else { 0.0 };
    let glyph_changed = st.had_prev && prev.glyph != content.glyph;

    // Framed 48x48 icon badge with cross-fading / scaling glyphs
    var badge = kui_ui::div(ui)
        .relative()
        .flex_none()
        .size(48.0)
        .rounded(radius)
        .flex_row()
        .items_center()
        .justify_center()
        .border_1()
        .border_color(p.line)
        .bg(p.stage);

    if glyph_changed && out > 0.01 {
        badge = badge.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .opacity(out)
                .child(kui::glyph_icon(ui, prev.glyph, 24.0 * (0.6 + 0.4 * out), p.secondary)),
        );
    }
    let g = if glyph_changed { f } else { 1.0 };
    badge = badge.child(
        kui_ui::div(ui)
            .opacity(g)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::glyph_icon(ui, content.glyph, 24.0 * (0.6 + 0.4 * g), p.secondary)),
    );

    // Animated copy container
    var copy = kui_ui::div(ui)
        .relative()
        .mt(20.0)
        .w_full()
        .flex_col()
        .items_center();

    if st.had_prev && out > 0.01 {
        copy = copy.child(
            kui_ui::div(ui)
                .absolute()
                .w_full()
                .top(-4.0 * (1.0 - out))
                .opacity(out)
                .child(render_copy(ui, prev, p)),
        );
    }
    copy = copy.child(
        kui_ui::div(ui)
            .flex_none()
            .w_full()
            .relative()
            .top(4.0 * (1.0 - f))
            .opacity(f)
            .child(render_copy(ui, content, p)),
    );

    let max_w = min(288.0, max(220.0, ui.viewport_w - 32.0));
    var root = kui_ui::div(ui)
        .id_u64(root_id)
        .role(kgpui::Role.Region)
        .aria_label(content.title)
        .w(max_w)
        .max_w(max_w)
        .px_pad(20.0)
        .py_pad(16.0)
        .flex_col()
        .items_center()
        .child(badge)
        .child(copy);

    if content.has_action {
        let tone = if content.secondary_action { kui::Tone.Surface } else { kui::Tone.Primary };
        var btn = kui::face(ui, "empty-action-tmp", content.action, 36.0, radius, tone)
            .id_u64(action_eid)
            .mt(20.0)
            .px_pad(14.0)
            .hover_bg(if content.secondary_action { p.hover } else { kui::primary_hover(p, 0.14) })
            .child(
                kui_ui::text_el(ui, content.action)
                    .text_size(14.0)
                    .font_medium()
                    .whitespace_nowrap(),
            );
        if content.secondary_action {
            btn = btn.border_1().border_color(p.line);
        }
        root = root.child(btn);
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:empty_state");
    var st = new("saved-views");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.created = r.bool_val;
            st.had_prev = (r.int_val & 1) != 0;
            st.prev_created = ((r.int_val >> 1) & 1) != 0;
            st.clock = r.clock;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.bool_val = st.created;
        r.int_val = (if st.had_prev { 1 } else { 0 }) | (if st.prev_created { 2 } else { 0 });
        r.clock = st.clock;
    }
    el
}
