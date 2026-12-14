// ProjectCard — Two-line project summary card unfolding a segmented multi-arc progress ring,
// inline status picker, overlapping teammate filter avatars, and cross-linked subtask checklist.
// Source-to-source pure-K port of KUI registry/src/components/project_card.rs
// and apps/story/src/extra_story/affect_pro.rs.

namespace kui_project_card;

import std;
import math;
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
import primitives.pro_icons;
import components.pro_chrome;

let ICON_HALF_CIRCLE: const u8[:] = "<circle cx=\"6\" cy=\"6\" r=\"4.25\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.25\"/><path d=\"M6 3.3 A2.7 2.7 0 0 1 6 8.7 Z\" fill=\"currentColor\"/>";
let ICON_ARROW_RIGHT_SM: const u8[:] = "<path d=\"M2.5 6 L9.5 6 M6.5 3 L9.5 6 L6.5 9\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

enum ProjectStatus {
    OnTrack,
    AtRisk,
    OffTrack,
    Completed,
}

fn status_from_i64(v: i64) -> ProjectStatus {
    if v == 1 { return ProjectStatus.AtRisk; }
    if v == 2 { return ProjectStatus.OffTrack; }
    if v == 3 { return ProjectStatus.Completed; }
    ProjectStatus.OnTrack
}

fn status_to_i64(s: ProjectStatus) -> i64 {
    match s {
        OnTrack => 0,
        AtRisk => 1,
        OffTrack => 2,
        Completed => 3,
    }
}

fn status_label(ui: const kui_ui::Ui&, s: ProjectStatus) -> const u8[:] {
    match s {
        OnTrack => kui::tr(ui, "On track", "进展正常"),
        AtRisk => kui::tr(ui, "At risk", "存在风险"),
        OffTrack => kui::tr(ui, "Off track", "进度滞后"),
        Completed => kui::tr(ui, "Completed", "已完成"),
    }
}

fn status_colors(s: ProjectStatus, p: kui::ProPalette) -> kgpui::Hsla, kgpui::Hsla {
    match s {
        OnTrack => { return p.green_ink, p.green_soft; },
        AtRisk => { return p.amber_ink, p.amber_soft; },
        OffTrack => { return p.red_ink, p.red_soft; },
        Completed => {
            let fg = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0060e2).opacity(0.90) };
            return fg, p.accent_soft;
        },
    }
}

fn subtask_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Welcome screen & brand polish", "欢迎引导页与品牌主题适配"); }
    if idx == 1 { return kui::tr(ui, "Workspace provisioning API", "工作区初始化接口联调"); }
    if idx == 2 { return kui::tr(ui, "OAuth connector permissions", "第三方 OAuth 权限范围校验"); }
    if idx == 3 { return kui::tr(ui, "Invite teammates email flow", "成员邮件邀请模板走查"); }
    kui::tr(ui, "Production rollout checklist", "生产环境灰度发布核对单")
}

fn subtask_assignee_idx(idx: i64) -> i64 {
    if idx == 0 || idx == 3 { return 0; } // Mara
    if idx == 1 || idx == 4 { return 1; } // Jonas
    2 // Priya
}

fn member_name(idx: i64) -> const u8[:] {
    if idx == 0 { return "Mara"; }
    if idx == 1 { return "Jonas"; }
    "Priya"
}

fn hit_test_ring_segment(dx: f32, dy: f32, count: i64) -> i64 {
    if count <= 0 { return -1; }
    let dist = sqrt(dx * dx + dy * dy);
    if dist < 6.0 || dist > 18.0 { return -1; }
    var ang = atan2(dy, dx) + (PI as f32) * 0.5;
    if ang < 0.0 { ang += TAU; }
    let frac = kui_ui::clampf(ang / TAU, 0.0, 0.9999);
    min(count - 1, floor(frac * (count as f32)) as i64)
}

fn render_segmented_ring(
    ui: kui_ui::Ui&,
    done_mask: i64,
    hot_idx: i64,
    filter_member: i64,
    ring_track: kgpui::Hsla,
    ring_hot_track: kgpui::Hsla,
    accent_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx: f32 = 16.0;
    let cy: f32 = 16.0;
    let r: f32 = 12.5;
    let n: i64 = 5;
    let gap_rad: f32 = 0.24;
    let slice = TAU / (n as f32);

    for i in 0..n {
        let a0 = -(PI as f32) * 0.5 + (i as f32) * slice + gap_rad * 0.5;
        let a1 = -(PI as f32) * 0.5 + ((i + 1) as f32) * slice - gap_rad * 0.5;
        let is_done = ((done_mask >> i) & 1) != 0;
        let is_hot = hot_idx == i;
        let is_dim = filter_member >= 0 && subtask_assignee_idx(i) != filter_member;
        let sw: f32 = if is_hot { 4.1 } else { 3.0 };
        let alpha: f32 = if is_dim { 0.28 } else { 1.0 };
        let base_c = if is_done {
            accent_col
        } else if is_hot {
            ring_hot_track
        } else {
            ring_track
        };
        pb.reset();
        pb.add_arc(cx, cy, r, a0, a1, 14);
        pb.stroke_into(dl, sw, base_c.opacity(alpha), true);
    }
    kui_ui::canvas_el(ui, 32.0, 32.0, dl.vertices)
}

struct State {
    id_str: const u8[:],
    status: ProjectStatus = ProjectStatus.OnTrack,
    done_mask: i64 = 7,           // bits 0,1,2 done (3 of 5)
    pinned_open: bool = true,     // story uses .with_default_open(true)
    status_picker_open: bool = false,
    pinned_member: i64 = -1,      // -1=none, 0=Mara, 1=Jonas, 2=Priya
    action_tapped: bool = false,
    body_slide: kui_ui::Slide = kui_ui::Slide {},
    picker_slide: kui_ui::Slide = kui_ui::Slide {},
}

fn new(id: const u8[:] = "project-card") -> State {
    State {
        id_str: id,
        status: ProjectStatus.OnTrack,
        done_mask: 7,
        pinned_open: true,
        status_picker_open: false,
        pinned_member: -1,
        action_tapped: false,
        body_slide: kui_ui::slide_new(1.0),
        picker_slide: kui_ui::slide_new(0.0),
    }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let head_eid = kui_ui::eid_child(base, "head-toggle");
    let ring_eid = kui_ui::eid_child(base, "seg-ring");
    let st_pill_eid = kui_ui::eid_child(base, "status-pill");
    let open_cta_eid = kui_ui::eid_child(base, "open-action-btn");

    // Process interactions (specific inner targets before head_toggle)
    var inner_handled = false;

    if ui.was_clicked(ring_eid) {
        inner_handled = true;
        let rb = ui.bounds_of(ring_eid);
        if rb.size.width > 4.0 {
            let dx = ui.mouse_pos.x - (rb.origin.x + rb.size.width * 0.5);
            let dy = ui.mouse_pos.y - (rb.origin.y + rb.size.height * 0.5);
            let seg = hit_test_ring_segment(dx, dy, 5);
            if seg >= 0 {
                st.done_mask ^= (1 << seg);
            } else {
                st.pinned_open = !st.pinned_open;
            }
        } else {
            st.pinned_open = !st.pinned_open;
        }
    }

    if ui.was_clicked(st_pill_eid) {
        inner_handled = true;
        st.pinned_open = true;
        st.status_picker_open = !st.status_picker_open;
    }

    for mi in 0..3 {
        let meid = kui_ui::eid_index(kui_ui::eid_child(base, "mem-btn"), mi);
        if ui.was_clicked(meid) {
            inner_handled = true;
            st.pinned_open = true;
            st.pinned_member = if st.pinned_member == mi { -1 } else { mi };
        }
    }

    for oi in 0..4 {
        let oeid = kui_ui::eid_index(kui_ui::eid_child(base, "st-opt"), oi);
        if ui.was_clicked(oeid) {
            inner_handled = true;
            st.status = status_from_i64(oi);
            st.status_picker_open = false;
        }
    }

    for ti in 0..5 {
        let teid = kui_ui::eid_index(kui_ui::eid_child(base, "subtask-row"), ti);
        if ui.was_clicked(teid) {
            inner_handled = true;
            st.done_mask ^= (1 << ti);
        }
    }

    if ui.was_clicked(open_cta_eid) {
        inner_handled = true;
        st.action_tapped = !st.action_tapped;
    }

    if !inner_handled && ui.was_clicked(head_eid) {
        st.pinned_open = !st.pinned_open;
        if !st.pinned_open { st.status_picker_open = false; }
    }

    if ui.key_pressed_named("escape") {
        if st.status_picker_open {
            st.status_picker_open = false;
        } else if st.pinned_member >= 0 {
            st.pinned_member = -1;
        } else if st.pinned_open {
            st.pinned_open = false;
        }
    }

    // Hover state cross-linking between tasks, ring segments, and teammate avatars
    var hovered_task: i64 = -1;
    for ti in 0..5 {
        let teid = kui_ui::eid_index(kui_ui::eid_child(base, "subtask-row"), ti);
        if ui.is_hovered(teid) { hovered_task = ti; }
    }
    if hovered_task < 0 && ui.is_hovered(ring_eid) {
        let rb = ui.bounds_of(ring_eid);
        if rb.size.width > 4.0 {
            let dx = ui.mouse_pos.x - (rb.origin.x + rb.size.width * 0.5);
            let dy = ui.mouse_pos.y - (rb.origin.y + rb.size.height * 0.5);
            hovered_task = hit_test_ring_segment(dx, dy, 5);
        }
    }
    var hovered_member: i64 = -1;
    for mi in 0..3 {
        let meid = kui_ui::eid_index(kui_ui::eid_child(base, "mem-btn"), mi);
        if ui.is_hovered(meid) { hovered_member = mi; }
    }
    let active_filter = if hovered_member >= 0 { hovered_member } else { st.pinned_member };
    let hovered_assignee = if hovered_task >= 0 { subtask_assignee_idx(hovered_task) } else { -1 };

    st.body_slide.duration(if st.pinned_open { 1.0 } else { 0.0 }, 0.28, ui.reduced_motion);
    st.picker_slide.duration(if st.status_picker_open { 1.0 } else { 0.0 }, 0.22, ui.reduced_motion);
    let body_t, body_act = st.body_slide.value(ui.reduced_motion);
    let pick_t, pick_act = st.picker_slide.value(ui.reduced_motion);
    if body_act || pick_act { ui.request_animation_frame(); }

    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let ring_track = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let ring_hot_track = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.28) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.22) };
    let accent_col = if st.status == ProjectStatus.Completed {
        p.green
    } else if p.dark {
        kui_ui::rgb(0x4fb0fe)
    } else {
        kui_ui::rgb(0x0060e2).opacity(0.85)
    };

    var done_count: i64 = 0;
    for i in 0..5 { if ((st.done_mask >> i) & 1) != 0 { done_count += 1; } }

    let done_str = str(done_count);
    let ring_widget = kui_ui::div(ui)
        .id_u64(ring_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Progress ring", "进度环"))
        .tab_index(0)
        .size(32.0)
        .flex_none()
        .relative()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(render_segmented_ring(ui, st.done_mask, hovered_task, active_filter, ring_track, ring_hot_track, accent_col)),
        )
        .child(
            kui_ui::text_el(ui, done_str)
                .text_size(12.0)
                .font_medium()
                .text_color(p.strong),
        );

    let st_fg, st_bg = status_colors(st.status, p);
    let st_lbl = status_label(ui, st.status);
    var status_pill = kui_ui::div(ui)
        .id_u64(st_pill_eid)
        .role(kgpui::Role.Button)
        .aria_label(st_lbl)
        .expanded(st.status_picker_open)
        .tab_index(0)
        .h(20.0)
        .pl(5.0)
        .pr(6.0)
        .flex_none()
        .rounded(5.0)
        .bg(st_bg)
        .flex_row()
        .items_center()
        .gap(4.5)
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, ICON_HALF_CIRCLE, 12.0, 12.0, st_fg))
        .child(
            kui_ui::text_el(ui, st_lbl)
                .text_size(11.5)
                .line_height(15.0)
                .font_medium()
                .whitespace_nowrap()
                .text_color(st_fg),
        );
    if st.status_picker_open {
        status_pill = status_pill.border_1().border_color(st_fg.opacity(0.38));
    }

    // Overlapping teammate filter avatars (Mara, Jonas, Priya)
    var people_row = kui_ui::div(ui).flex_none().flex_row().items_center();
    for mi in 0..3 {
        let name = member_name(mi);
        let is_pinned = st.pinned_member == mi;
        let is_spot = active_filter == mi || hovered_assignee == mi;
        let is_dim = (active_filter >= 0 || hovered_assignee >= 0) && !is_spot;
        let meid = kui_ui::eid_index(kui_ui::eid_child(base, "mem-btn"), mi);
        var av_btn = kui_ui::div(ui)
            .id_u64(meid)
            .role(kgpui::Role.Button)
            .aria_label(name)
            .tab_index(0)
            .size(22.0)
            .flex_none()
            .rounded_full()
            .bg(card_bg)
            .p(1.0)
            .opacity(if is_dim { 0.38 } else { 1.0 })
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui::pro_person_avatar(ui, name, 20.0, false, kui::ProPresence.Hidden));
        if mi > 0 { av_btn = av_btn.ml(-5.0); }
        if is_pinned { av_btn = av_btn.border_2().border_color(accent_col); }
        people_row = people_row.child(av_btn);
    }

    let title_str = kui::tr(ui, "Onboarding flow", "新用户引导改版");
    let due_str = kui::tr(ui, "Due Oct 24", "截止 10 月 24 日");

    let head = kui_ui::div(ui)
        .id_u64(head_eid)
        .role(kgpui::Role.Button)
        .aria_label(title_str)
        .expanded(st.pinned_open)
        .tab_index(0)
        .p(12.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .child(ring_widget)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, title_str)
                        .text_size(13.0)
                        .line_height(19.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate(),
                )
                .child(
                    kui_ui::div(ui)
                        .h(20.0)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .min_w_0()
                        .child(status_pill)
                        .child(
                            kui_ui::text_el(ui, due_str)
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted)
                                .truncate(),
                        ),
                ),
        )
        .child(people_row);

    let card_w = min(344.0, max(296.0, ui.viewport_w - 32.0));
    var card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "card-shell"))
        .w(card_w)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow_md()
        .overflow_hidden()
        .flex_col()
        .child(head);

    if st.pinned_open || body_t > 0.02 {
        var body_col = kui_ui::div(ui)
            .w_full()
            .opacity(kui_ui::clamp01(body_t))
            .flex_col();

        // Inline status picker strip when opened
        if st.status_picker_open || pick_t > 0.02 {
            var strip = kui_ui::div(ui)
                .px_pad(12.0)
                .pb(10.0)
                .pt(2.0)
                .flex_row()
                .flex_wrap()
                .gap(4.0)
                .opacity(kui_ui::clamp01(pick_t));
            for oi in 0..4 {
                let opt = status_from_i64(oi);
                let opt_fg, _ = status_colors(opt, p);
                let sel = opt == st.status;
                let oeid = kui_ui::eid_index(kui_ui::eid_child(base, "st-opt"), oi);
                let olbl = status_label(ui, opt);
                strip = strip.child(
                    kui_ui::div(ui)
                        .id_u64(oeid)
                        .role(kgpui::Role.RadioButton)
                        .aria_label(olbl)
                        .checked(sel)
                        .tab_index(0)
                        .h(24.0)
                        .px_pad(7.0)
                        .rounded(6.0)
                        .bg(if sel { p.select } else { kgpui::transparent_black() })
                        .hover_bg(p.hover)
                        .border_1()
                        .border_color(if sel { p.line_strong } else { p.line })
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui_ui::div(ui).size(6.0).flex_none().rounded(1.5).bg(opt_fg))
                        .child(
                            kui_ui::text_el(ui, olbl)
                                .text_size(11.5)
                                .font_medium()
                                .whitespace_nowrap()
                                .text_color(if sel { p.ink } else { p.text }),
                        ),
                );
            }
            body_col = body_col.child(strip);
        }

        // Subtask checklist + inline spring progress bar
        let bar_ratio = (done_count as f32) / 5.0;
        var tasks_col = kui_ui::div(ui)
            .mx_pad_col(12.0)
            .py_pad(6.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(1.0)
            .child(
                kui_ui::div(ui)
                    .pb(6.0)
                    .child(kui::pro_spring_bar(ui, bar_ratio, accent_col, 3.0)),
            );

        for ti in 0..5 {
            let teid = kui_ui::eid_index(kui_ui::eid_child(base, "subtask-row"), ti);
            let done = ((st.done_mask >> ti) & 1) != 0;
            let asg = subtask_assignee_idx(ti);
            let is_hot = hovered_task == ti;
            let is_dim = active_filter >= 0 && asg != active_filter;
            let lbl = subtask_label(ui, ti);

            var chk = kui_ui::div(ui)
                .size(16.0)
                .flex_none()
                .rounded(4.0)
                .bg(if done { accent_col } else { kgpui::transparent_black() })
                .border_1()
                .border_color(if done { accent_col } else { p.line_strong })
                .flex_row()
                .items_center()
                .justify_center();
            if done {
                chk = chk.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, kgpui::white()));
            }

            var row_el = kui_ui::div(ui)
                .id_u64(teid)
                .role(kgpui::Role.CheckBox)
                .aria_label(lbl)
                .checked(done)
                .tab_index(0)
                .px_pad(6.0)
                .h(32.0)
                .rounded(6.0)
                .opacity(if is_dim { 0.34 } else { 1.0 })
                .bg(if is_hot { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(9.0)
                .cursor_pointer()
                .child(chk)
                .child(
                    kui_ui::text_el(ui, lbl)
                        .flex_1()
                        .min_w_0()
                        .text_size(13.0)
                        .line_height(19.0)
                        .text_color(if done { p.muted } else { p.ink })
                        .truncate(),
                );
            if is_hot || active_filter >= 0 {
                row_el = row_el.child(kui::pro_person_avatar(ui, member_name(asg), 18.0, false, kui::ProPresence.Hidden));
            }
            tasks_col = tasks_col.child(row_el);
        }

        // Dynamic footer caption linked to hover / filter / remaining subtasks
        let rem = 5 - done_count;
        let footer_cap: u8[>..] = if hovered_task >= 0 {
            let who = member_name(subtask_assignee_idx(hovered_task));
            if ui.chinese { str("负责人：", who) } else { str("Assigned to ", who) }
        } else if active_filter >= 0 {
            let who = member_name(active_filter);
            var m_tot: i64 = 0;
            var m_done: i64 = 0;
            for i in 0..5 {
                if subtask_assignee_idx(i) == active_filter {
                    m_tot += 1;
                    if ((st.done_mask >> i) & 1) != 0 { m_done += 1; }
                }
            }
            if ui.chinese {
                str(who, " · 已完成 ", m_done, " / ", m_tot)
            } else {
                str(who, " · ", m_done, " of ", m_tot, " done")
            }
        } else if st.action_tapped {
            str(kui::tr(ui, "Opened Onboarding flow", "已打开新用户引导改版"))
        } else if rem == 0 {
            str(kui::tr(ui, "All done", "已全部完成"))
        } else if ui.chinese {
            str("剩余 ", rem, " 项")
        } else {
            str(rem, " left")
        };

        let open_cta = kui::tr(ui, "Open", "打开");
        let footer_tray = kui_ui::div(ui)
            .h(44.0)
            .pl(12.0)
            .pr(8.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, footer_cap)
                    .flex_1()
                    .min_w_0()
                    .text_size(12.0)
                    .text_color(p.muted)
                    .truncate(),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(open_cta_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(open_cta)
                    .tab_index(0)
                    .flex_none()
                    .h(28.0)
                    .pl(10.0)
                    .pr(7.0)
                    .rounded(6.0)
                    .bg(p.primary)
                    .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::text_el(ui, open_cta)
                            .text_size(12.5)
                            .font_medium()
                            .whitespace_nowrap()
                            .text_color(p.on_primary),
                    )
                    .child(kui_ui::svg_el(ui, ICON_ARROW_RIGHT_SM, 12.0, 12.0, p.on_primary)),
            );

        body_col = body_col.child(tasks_col).child(footer_tray);
        card = card.child(body_col);
    }

    card
}

fn mx_pad_col(e: kui_ui::El, v: f32) -> kui_ui::El {
    e.ml(v).mr(v)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:project_card");
    var st = new("project-card");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let v = r.int_val;
            st.status = status_from_i64(v & 3);
            st.done_mask = (v >> 2) & 31;
            st.pinned_open = ((v >> 7) & 1) != 0;
            st.status_picker_open = ((v >> 8) & 1) != 0;
            st.pinned_member = ((v >> 9) & 7) - 1;
            st.action_tapped = ((v >> 12) & 1) != 0;
            st.body_slide = r.primary_slide;
            st.picker_slide = r.secondary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (status_to_i64(st.status) & 3)
            | ((st.done_mask & 31) << 2)
            | (if st.pinned_open { 1 << 7 } else { 0 })
            | (if st.status_picker_open { 1 << 8 } else { 0 })
            | (((st.pinned_member + 1) & 7) << 9)
            | (if st.action_tapped { 1 << 12 } else { 0 });
        r.primary_slide = st.body_slide;
        r.secondary_slide = st.picker_slide;
    }
    el
}
