// Expand tasks and update completion independently of the disclosure state.
// Direct pure-K port of upstream KUI `registry/src/components/onboarding_checklist.rs`
// and `apps/story/src/family_story/insights.rs` ("onboarding-checklist").

namespace kui_onboarding_checklist;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct ChecklistItem {
    title: u8[..128],
    description: u8[..256],
    action: u8[..64],
    done: bool,
}

fn item(title: const u8[:], description: const u8[:], action: const u8[:], done: bool = false) -> ChecklistItem {
    var t: u8[..128] = [];
    t.append(title);
    var d: u8[..256] = [];
    d.append(description);
    var a: u8[..64] = [];
    a.append(action);
    return ChecklistItem { title: t, description: d, action: a, done: done };
}

struct SetupChecklist {
    id: u8[..96],
    heading: u8[..160],
    tasks: ChecklistItem[..16],
}

fn new(id: const u8[:], heading: const u8[:], tasks: ChecklistItem[..16]) -> SetupChecklist {
    var cid: u8[..96] = [];
    cid.append(id);
    var h: u8[..160] = [];
    h.append(heading);
    return SetupChecklist { id: cid, heading: h, tasks: tasks };
}

fn render(ctrl: const SetupChecklist&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let n = ctrl.tasks.len;

    let root_eid = kui_ui::eid_hash(ctrl.id);
    let fold_btn_eid = kui_ui::eid_child(root_eid, "fold");
    let arch_btn_eid = kui_ui::eid_child(root_eid, "completed");

    var body_open = true;
    var expanded: i64 = -1;
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = true;
            var init_exp: i64 = -1;
            var init_done: i64 = 0;
            for i in 0..n {
                if ctrl.tasks[i].done {
                    init_done = init_done + 1;
                } else if init_exp < 0 {
                    init_exp = i;
                }
            }
            st.int_val = init_exp;
            let init_ratio: f32 = if n > 0 { (init_done as f32) / n } else { 0.0 };
            st.primary_slide = kui_ui::slide_new(init_ratio);
            st.secondary_slide = kui_ui::slide_new(1.0);
        }
        body_open = st.bool_val;
        expanded = st.int_val;
    }

    if ui.was_clicked(fold_btn_eid) {
        body_open = !body_open;
        {
            let st .= ui.state_of(root_eid);
            st.bool_val = body_open;
            st.secondary_slide.duration(if body_open { 1.0 } else { 0.0 }, if body_open { 0.4 } else { 0.34 }, reduced);
        }
    }

    var done_flags: bool[>..] = [];
    var settled_flags: bool[>..] = [];
    for i in 0..n {
        let teid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "task-state"), i);
        var is_done = ctrl.tasks[i].done;
        var is_settled = ctrl.tasks[i].done;
        {
            let st .= ui.state_of(teid);
            if !st.initialized {
                st.initialized = true;
                st.bool_val = is_done;
                st.int_val = if is_done { 1 } else { 0 };
                st.primary_slide = kui_ui::slide_new(if is_done { 1.0 } else { 0.0 });
                st.secondary_slide = kui_ui::slide_new(if expanded == i { 1.0 } else { 0.0 });
                st.hover_slide = kui_ui::slide_new(if is_done { 0.0 } else { 1.0 });
            } else {
                is_done = st.bool_val;
                is_settled = st.int_val != 0;
            }
        }
        done_flags.push(is_done);
        settled_flags.push(is_settled);
    }

    var toggled_idx: i64 = -1;
    var toggled_to = false;
    var exp_changed = false;
    for i in 0..n {
        let cmp_eid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "complete"), i);
        let exp_eid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "explain"), i);
        let fin_eid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "finish"), i);
        let undo_eid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "undo"), i);

        if ui.was_clicked(cmp_eid) || ui.was_clicked(undo_eid) {
            toggled_idx = i;
            toggled_to = !done_flags[i];
        } else if ui.was_clicked(fin_eid) && !done_flags[i] {
            toggled_idx = i;
            toggled_to = true;
        } else if ui.was_clicked(exp_eid) {
            expanded = if expanded == i { -1 } else { i };
            exp_changed = true;
        }
    }

    if toggled_idx >= 0 {
        done_flags[toggled_idx] = toggled_to;
        if !toggled_to {
            settled_flags[toggled_idx] = false;
            expanded = toggled_idx;
            exp_changed = true;
        }
        let teid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "task-state"), toggled_idx);
        {
            let st .= ui.state_of(teid);
            st.bool_val = toggled_to;
            st.primary_slide.duration(if toggled_to { 1.0 } else { 0.0 }, 0.26, reduced);
            if toggled_to {
                st.clock.restart(false);
            } else {
                st.int_val = 0;
                st.hover_slide.duration(1.0, 0.4, reduced);
            }
        }
    }

    for i in 0..n {
        if done_flags[i] && !settled_flags[i] {
            let teid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "task-state"), i);
            {
                let st .= ui.state_of(teid);
                let elapsed = st.clock.age(false);
                if elapsed >= 0.72 || reduced {
                    st.int_val = 1;
                    st.hover_slide.duration(0.0, 0.32, reduced);
                    settled_flags[i] = true;
                    if expanded == i {
                        var next_open: i64 = -1;
                        for j in 0..n {
                            if !done_flags[j] && next_open < 0 { next_open = j; }
                        }
                        expanded = next_open;
                        exp_changed = true;
                    }
                } else {
                    ui.request_animation_frame();
                }
            }
        }
    }

    if exp_changed {
        for i in 0..n {
            let teid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "task-state"), i);
            let is_open = expanded == i;
            {
                let st .= ui.state_of(teid);
                st.secondary_slide.duration(if is_open { 1.0 } else { 0.0 }, if is_open { 0.4 } else { 0.32 }, reduced);
            }
        }
    }

    var done_count: i64 = 0;
    var archived_count: i64 = 0;
    for i in 0..n {
        if done_flags[i] { done_count = done_count + 1; }
        if settled_flags[i] { archived_count = archived_count + 1; }
    }
    let ratio_target: f32 = if n > 0 { (done_count as f32) / n } else { 0.0 };

    var ratio_shown: f32 = ratio_target;
    var body_frac: f32 = 1.0;
    {
        let st .= ui.state_of(root_eid);
        st.int_val = expanded;
        if abs(st.primary_slide.to - ratio_target) > 0.001 {
            st.primary_slide.duration(ratio_target, 0.42, reduced);
        }
        let rv, r_act = st.primary_slide.value(reduced);
        ratio_shown = kui_ui::clamp01(rv);
        if r_act { ui.request_animation_frame(); }
        let bv, b_act = st.secondary_slide.value(reduced);
        body_frac = kui_ui::clamp01(bv);
        if b_act { ui.request_animation_frame(); }
    }

    var archive_open = false;
    var archive_frac: f32 = 0.0;
    {
        let st .= ui.state_of(arch_btn_eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = false;
            st.primary_slide = kui_ui::slide_new(0.0);
        }
        if ui.was_clicked(arch_btn_eid) {
            st.bool_val = !st.bool_val;
            st.primary_slide.duration(if st.bool_val { 1.0 } else { 0.0 }, if st.bool_val { 0.4 } else { 0.32 }, reduced);
        }
        archive_open = st.bool_val;
        let av, a_act = st.primary_slide.value(reduced);
        archive_frac = kui_ui::clamp01(av);
        if a_act { ui.request_animation_frame(); }
    }

    var prog_txt: u8[>..] = [];
    format(prog_txt, done_count, "/", n, " ", kui::tr(ui, "complete", "已完成"));

    let fold_label = if body_open { kui::tr(ui, "Hide", "收起") } else { kui::tr(ui, "Show", "显示") };
    let fold_btn = kui_ui::div(ui)
        .id_u64(fold_btn_eid)
        .flex_none()
        .h(32.0)
        .px_pad(10.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(fold_btn_eid) { p.hover } else { p.panel })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, fold_label)
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let top_header = kui_ui::div(ui)
        .w_full()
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
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .child(kui::glyph_countdown_ring(ui, 36.0, ratio_shown, p.line, p.ink))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(
                            kui_ui::text_el(ui, ctrl.heading)
                                .text_size(14.0)
                                .font_medium()
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(ui, prog_txt)
                                .text_size(12.5)
                                .text_color(p.secondary)
                        )
                )
        )
        .child(fold_btn);

    var card = kui_ui::div(ui)
        .id(ctrl.id)
        .w_full()
        .max_w(450.0)
        .p(20.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(0.0)
        .child(top_header);

    if body_open || body_frac > 0.001 {
        var items = kui_ui::div(ui)
            .w_full()
            .pt(10.0)
            .flex_col()
            .gap(4.0)
            .opacity(body_frac);

        for i in 0..n {
            let teid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "task-state"), i);
            var comp_f: f32 = 0.0;
            var det_f: f32 = 0.0;
            var list_f: f32 = 1.0;
            {
                let st .= ui.state_of(teid);
                let cv, c_act = st.primary_slide.value(reduced);
                let dv, d_act = st.secondary_slide.value(reduced);
                let lv, l_act = st.hover_slide.value(reduced);
                comp_f = kui_ui::clamp01(cv);
                det_f = kui_ui::clamp01(dv);
                list_f = kui_ui::clamp01(lv);
                if c_act || d_act || l_act { ui.request_animation_frame(); }
            }
            if settled_flags[i] && list_f < 0.001 {
                continue;
            }

            let cmp_eid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "complete"), i);
            let exp_eid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "explain"), i);
            let fin_eid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "finish"), i);

            let box_sz = 12.0 + 8.0 * comp_f;
            var mark = kui_ui::div(ui)
                .relative()
                .flex_none()
                .size(20.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left((20.0 - box_sz) * 0.5)
                        .top((20.0 - box_sz) * 0.5)
                        .size(box_sz)
                        .rounded(r_surf)
                        .bg(p.ink.opacity(comp_f))
                );
            if comp_f > 0.05 {
                mark = mark.child(
                    kui_ui::div(ui)
                        .relative()
                        .child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.neutral_inverse.opacity(comp_f)))
                );
            }

            let is_done = done_flags[i];
            var title_row = kui_ui::div(ui)
                .relative()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, ctrl.tasks[i].title)
                        .text_size(14.0)
                        .text_color(if is_done { p.secondary } else { p.ink })
                );
            if is_done {
                title_row = title_row.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(0.0)
                        .top(9.0)
                        .w_full()
                        .h(1.0)
                        .bg(p.secondary)
                );
            }

            let row_hdr = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(cmp_eid)
                        .flex_none()
                        .size(34.0)
                        .rounded(r_surf)
                        .bg(if ui.is_hovered(cmp_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(mark)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(exp_eid)
                        .flex_1()
                        .min_w(0.0)
                        .h(34.0)
                        .px_pad(6.0)
                        .rounded(r_surf)
                        .bg(if ui.is_hovered(exp_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .child(title_row)
                );

            var task_block = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .opacity(list_f)
                .child(row_hdr);

            if expanded == i || det_f > 0.001 {
                let act_btn = kui_ui::div(ui)
                    .id_u64(fin_eid)
                    .flex_none()
                    .h(32.0)
                    .px_pad(12.0)
                    .rounded(r_surf)
                    .border_1()
                    .border_color(p.line)
                    .bg(if ui.is_hovered(fin_eid) { p.hover } else { p.panel })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, ctrl.tasks[i].action)
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    );
                task_block = task_block.child(
                    kui_ui::div(ui)
                        .ml(16.0)
                        .pl(26.0)
                        .py_pad(6.0)
                        .flex_col()
                        .items_start()
                        .gap(8.0)
                        .opacity(det_f)
                        .child(
                            kui_ui::text_el(ui, ctrl.tasks[i].description)
                                .text_size(13.0)
                                .text_color(p.secondary)
                        )
                        .child(act_btn)
                );
            }
            items = items.child(task_block);
        }

        if archived_count > 0 {
            var arch_lbl: u8[>..] = [];
            format(arch_lbl, archived_count, " ", kui::tr(ui, "completed", "项已完成"));

            items = items.child(
                kui_ui::div(ui)
                    .id_u64(arch_btn_eid)
                    .w_full()
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(r_surf)
                    .bg(if ui.is_hovered(arch_btn_eid) { p.hover } else { kui_ui::transparent_black() })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::glyph_icon(
                        ui,
                        if archive_open { kui::Glyph.Up } else { kui::Glyph.Down },
                        12.0,
                        p.secondary,
                    ))
                    .child(
                        kui_ui::text_el(ui, arch_lbl)
                            .text_size(13.0)
                            .text_color(p.secondary)
                    )
            );

            if archive_open || archive_frac > 0.001 {
                var arch_list = kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .gap(2.0)
                    .opacity(archive_frac);
                for i in 0..n {
                    if !settled_flags[i] { continue; }
                    let ueid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "undo"), i);
                    arch_list = arch_list.child(
                        kui_ui::div(ui)
                            .id_u64(ueid)
                            .w_full()
                            .h(32.0)
                            .px_pad(12.0)
                            .rounded(r_surf)
                            .bg(if ui.is_hovered(ueid) { p.hover } else { kui_ui::transparent_black() })
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.secondary))
                            .child(
                                kui_ui::div(ui)
                                    .relative()
                                    .flex_row()
                                    .items_center()
                                    .child(
                                        kui_ui::text_el(ui, ctrl.tasks[i].title)
                                            .text_size(13.0)
                                            .text_color(p.secondary)
                                    )
                                    .child(
                                        kui_ui::div(ui)
                                            .absolute()
                                            .left(0.0)
                                            .top(8.5)
                                            .w_full()
                                            .h(1.0)
                                            .bg(p.secondary)
                                    )
                            )
                    );
                }
                items = items.child(arch_list);
            }
        }

        card = card.child(items);
    }

    return card;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var tasks: ChecklistItem[..16] = [];
    tasks.push(item(
        kui::tr(ui, "Invite your team", "邀请团队"),
        kui::tr(ui, "Share access so comments and reviews land in one place.", "共享权限，让评论和审阅集中在一处。"),
        kui::tr(ui, "Send invites", "发送邀请"),
        false,
    ));
    tasks.push(item(
        kui::tr(ui, "Connect your repository", "连接仓库"),
        kui::tr(ui, "Link a repository so pull requests update tasks automatically.", "关联仓库后，拉取请求会自动更新任务状态。"),
        kui::tr(ui, "Connect", "连接"),
        false,
    ));
    tasks.push(item(
        kui::tr(ui, "Enable two-factor sign-in", "启用双重验证"),
        kui::tr(ui, "Require a verification code on new devices.", "在新设备上登录时需要输入验证码。"),
        kui::tr(ui, "Enable", "启用"),
        false,
    ));
    tasks.push(item(
        kui::tr(ui, "Create a workspace", "创建工作区"),
        kui::tr(ui, "Choose a name and shared address for your team.", "为团队设置名称和共享地址。"),
        kui::tr(ui, "Create", "创建"),
        true,
    ));

    let cl = new(
        "onboarding-checklist-demo",
        kui::tr(ui, "Set up Northwind", "配置 Northwind"),
        tasks,
    );
    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(cl, ui));
}
