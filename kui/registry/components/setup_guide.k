// Collapsible onboarding setup guide with animated check drawing and strikethrough groups.
// Direct pure-K port of upstream KUI `registry/src/components/setup_guide.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("setup-guide").

namespace kui_setup_guide;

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
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let ICON_MINIMIZE: const u8[:] = "<path d=\"M9.5 2.5v4h4M9.5 6.5l4.5-4.5M6.5 13.5v-4h-4M6.5 9.5 2 14\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_EXPAND: const u8[:] = "<path d=\"M10 2h4v4M14 2 9.2 6.8M6 14H2v-4M2 14l4.8-4.8\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

struct SetupTask {
    id: u8[..48],
    label: u8[..128],
    action_label: u8[..48],
    done: bool,
}

fn task(id: const u8[:], label: const u8[:], action_label: const u8[:], done: bool = false) -> SetupTask {
    var tid: u8[..48] = [];
    tid.append(id);
    var lbl: u8[..128] = [];
    lbl.append(label);
    var act: u8[..48] = [];
    act.append(action_label);
    return SetupTask { id: tid, label: lbl, action_label: act, done: done };
}

struct SetupGroup {
    id: u8[..48],
    title: u8[..128],
    tasks: SetupTask[..8],
    open: bool,
}

fn group(id: const u8[:], title: const u8[:], tasks: SetupTask[..8], open: bool) -> SetupGroup {
    var gid: u8[..48] = [];
    gid.append(id);
    var t: u8[..128] = [];
    t.append(title);
    return SetupGroup { id: gid, title: t, tasks: tasks, open: open };
}

fn default_setup_groups(zh: bool) -> SetupGroup[>..] {
    var groups: SetupGroup[>..] = [];
    if zh {
        var t0: SetupTask[..8] = [];
        t0.push(task("ws-name", "设置工作区名称与标识", "修改", true));
        t0.push(task("ws-invite", "邀请核心协作成员", "邀请", true));
        groups.push(group("workspace", "配置团队工作区", t0, false));

        var t1: SetupTask[..8] = [];
        t1.push(task("link-github", "关联 GitHub 代码仓库", "管理", true));
        t1.push(task("link-slack", "连接 Slack 消息通知频道", "连接", false));
        t1.push(task("webhook-key", "生成 Webhook 签名密钥", "生成", false));
        groups.push(group("integrations", "接入研发与沟通工具", t1, true));

        var t2: SetupTask[..8] = [];
        t2.push(task("custom-domain", "验证自定义访问域名", "验证", false));
        t2.push(task("first-check", "运行首次健康发布检查", "运行", false));
        groups.push(group("verify", "验证并上线生产环境", t2, false));
    } else {
        var t0: SetupTask[..8] = [];
        t0.push(task("ws-name", "Choose a workspace name", "Rename", true));
        t0.push(task("ws-invite", "Invite your teammates", "Invite", true));
        groups.push(group("workspace", "Set up your workspace", t0, false));

        var t1: SetupTask[..8] = [];
        t1.push(task("link-github", "Link GitHub repository", "Manage", true));
        t1.push(task("link-slack", "Connect Slack notifications", "Connect", false));
        t1.push(task("webhook-key", "Generate webhook signing key", "Generate", false));
        groups.push(group("integrations", "Connect your tools", t1, true));

        var t2: SetupTask[..8] = [];
        t2.push(task("custom-domain", "Verify custom domain", "Verify", false));
        t2.push(task("first-check", "Run first deployment check", "Run check", false));
        groups.push(group("verify", "Verify & go live", t2, false));
    }
    return groups;
}

fn render_check_draw(ui: kui_ui::Ui&, ceid: u64, checked: bool, sz: f32, accent: kgpui::Hsla) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion();
    let target: f32 = if checked { 1.0 } else { 0.0 };
    var t: f32 = target;
    {
        let st .= ui.state_of(ceid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_new(target);
        } else if abs(st.primary_slide.to - target) > 0.001 {
            st.primary_slide.duration(target, 0.24, reduced);
        }
        let v, act = st.primary_slide.value(reduced);
        t = kui_ui::clamp01(v);
        if act { ui.request_animation_frame(); }
    }

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = sz * 0.5;
    let cy = sz * 0.5;
    let rad = sz * 0.44;

    if t < 0.99 {
        pb.reset();
        pb.add_circle(cx, cy, rad, 24);
        pb.stroke_into(dl, 1.35, p.line_strong.opacity(1.0 - t * 0.8), true);
    }
    if t > 0.01 {
        pb.reset();
        pb.add_circle(cx, cy, rad * (0.65 + 0.35 * t), 24);
        pb.fill_into(dl, accent.opacity(t));

        let draw_t = kui_ui::clamp01((t - 0.15) / 0.85);
        if draw_t > 0.01 {
            let x0 = sz * 0.28;
            let y0 = sz * 0.52;
            let x1 = sz * 0.44;
            let y1 = sz * 0.68;
            let x2 = sz * 0.74;
            let y2 = sz * 0.35;
            pb.reset();
            pb.move_to(kgpui::Point { x: x0, y: y0 });
            if draw_t <= 0.42 {
                let u = draw_t / 0.42;
                pb.line_to(kgpui::Point { x: x0 + (x1 - x0) * u, y: y0 + (y1 - y0) * u });
            } else {
                let u = (draw_t - 0.42) / 0.58;
                pb.line_to(kgpui::Point { x: x1, y: y1 });
                pb.line_to(kgpui::Point { x: x1 + (x2 - x1) * u, y: y1 + (y2 - y1) * u });
            }
            pb.stroke_into(dl, 1.7, kui_ui::rgb(0xffffff), false);
        }
    }

    return kui_ui::canvas_el(ui, sz, sz, dl.vertices);
}

fn render_strikethrough_label(
    ui: kui_ui::Ui&,
    seid: u64,
    label: const u8[:],
    struck: bool,
    font_size: f32,
    medium: bool,
    active_fg: kgpui::Hsla,
    done_fg: kgpui::Hsla,
) -> kui_ui::El {
    let reduced = kui::disabled_motion();
    let target: f32 = if struck { 1.0 } else { 0.0 };
    var strike_t: f32 = target;
    {
        let st .= ui.state_of(seid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_new(target);
        } else if abs(st.primary_slide.to - target) > 0.001 {
            st.primary_slide.duration(target, 0.30, reduced);
        }
        let v, act = st.primary_slide.value(reduced);
        strike_t = kui_ui::clamp01(v);
        if act { ui.request_animation_frame(); }
    }

    let fg = if struck { done_fg } else { active_fg };
    var txt = kui_ui::text_el(ui, label)
        .text_size(font_size)
        .text_color(fg);
    if medium { txt = txt.font_medium(); }

    var inner = kui_ui::div(ui)
        .relative()
        .min_w(0.0)
        .child(txt);
    if strike_t > 0.005 {
        inner = inner.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(9.5)
                .h(1.0)
                .w_pct(strike_t)
                .bg(done_fg)
        );
    }

    return kui_ui::div(ui)
        .relative()
        .flex_row()
        .items_center()
        .min_w(0.0)
        .overflow_hidden()
        .child(inner);
}

fn render_group_ring(ui: kui_ui::Ui&, frac: f32, sz: f32, fill_c: kgpui::Hsla, track_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = sz * 0.5;
    let cy = sz * 0.5;
    let rad = sz * 0.42;
    pb.reset();
    pb.add_circle(cx, cy, rad, 24);
    pb.stroke_into(dl, 1.8, track_c, true);

    let f = kui_ui::clamp01(frac);
    if f > 0.005 {
        let a0: f32 = -1.5707963;
        let a1: f32 = a0 + f * 6.2831853;
        pb.reset();
        pb.add_arc(cx, cy, rad, a0, a1, 24);
        pb.stroke_into(dl, 1.8, fill_c, false);
    }
    return kui_ui::canvas_el(ui, sz, sz, dl.vertices);
}

struct SetupGuide {
    id: u8[..96],
    title: u8[..128],
    show_edit: bool,
    show_close: bool,
}

fn new(id: const u8[:]) -> SetupGuide {
    var gid: u8[..96] = [];
    gid.append(id);
    return SetupGuide {
        id: gid,
        title: [],
        show_edit: true,
        show_close: true,
    };
}

fn render(sg: const SetupGuide&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion();
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let groups_tpl = default_setup_groups(is_zh);
    let ng = groups_tpl.len;

    let root_eid = kui_ui::eid_hash(sg.id);
    var bits: i64 = 7 | (1 << 9);
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = bits;
            st.primary_slide = kui_ui::slide_new(3.0 / 7.0);
            st.secondary_slide = kui_ui::slide_new(1.0);
        }
        bits = st.int_val;
    }

    var minimized = ((bits >> 12) & 1) != 0;
    var dismissed = ((bits >> 13) & 1) != 0;

    let reopen_eid = kui_ui::eid_child(root_eid, "reopen");
    if dismissed && ui.was_clicked(reopen_eid) {
        dismissed = false;
        bits = bits & ~(1 << 13);
        {
            let st .= ui.state_of(root_eid);
            st.int_val = bits;
        }
    }

    if dismissed {
        let reopen_lbl = kui::tr(ui, "Reopen setup guide", "重新打开配置向导");
        return kui_ui::div(ui)
            .id(sg.id)
            .w_full()
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .id_u64(reopen_eid)
                    .h(34.0)
                    .px_pad(14.0)
                    .rounded(8.0)
                    .border_1()
                    .border_color(p.line)
                    .bg(if ui.is_hovered(reopen_eid) { p.hover } else { p.card })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 15.0, p.muted))
                    .child(
                        kui_ui::text_el(ui, reopen_lbl)
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    )
            );
    }

    let edit_eid = kui_ui::eid_child(root_eid, "edit-btn");
    let min_eid = kui_ui::eid_child(root_eid, "min-btn");
    let close_eid = kui_ui::eid_child(root_eid, "close-btn");

    if ui.was_clicked(min_eid) {
        minimized = !minimized;
        if minimized {
            bits = bits | (1 << 12);
        } else {
            bits = bits & ~(1 << 12);
        }
    }
    if ui.was_clicked(close_eid) {
        dismissed = true;
        bits = bits | (1 << 13);
    }

    let grp_head_base = kui_ui::eid_child(root_eid, "grp-head");
    let task_row_base = kui_ui::eid_child(root_eid, "task-row");
    let task_act_base = kui_ui::eid_child(root_eid, "task-act");

    var flat_offset: i64 = 0;
    for gi in 0..ng {
        if ui.was_clicked(kui_ui::eid_child(grp_head_base, groups_tpl[gi].id)) {
            let gbit: i64 = 1 << (8 + gi);
            bits = bits ^ gbit;
        }

        let nt = groups_tpl[gi].tasks.len;
        for ti in 0..nt {
            let tid_s = groups_tpl[gi].tasks[ti].id;
            let row_clicked = ui.was_clicked(kui_ui::eid_child(task_row_base, tid_s));
            let act_clicked = ui.was_clicked(kui_ui::eid_child(task_act_base, tid_s));
            if row_clicked || act_clicked {
                let tbit: i64 = 1 << (flat_offset + ti);
                let was_done = (bits & tbit) != 0;
                let now_done = if act_clicked { true } else { !was_done };
                if now_done {
                    bits = bits | tbit;
                } else {
                    bits = bits & ~tbit;
                }
                if now_done {
                    var all_g_done = true;
                    for k in 0..nt {
                        if (bits & (1 << (flat_offset + k))) == 0 {
                            all_g_done = false;
                        }
                    }
                    if all_g_done {
                        bits = bits & ~(1 << (8 + gi));
                        var off2: i64 = 0;
                        var opened_next = false;
                        for g2 in 0..ng {
                            let nt2 = groups_tpl[g2].tasks.len;
                            if !opened_next && g2 != gi {
                                var g2_done = true;
                                for k2 in 0..nt2 {
                                    if (bits & (1 << (off2 + k2))) == 0 {
                                        g2_done = false;
                                    }
                                }
                                if !g2_done {
                                    bits = bits | (1 << (8 + g2));
                                    opened_next = true;
                                }
                            }
                            off2 = off2 + nt2;
                        }
                    }
                }
            }
        }
        flat_offset = flat_offset + nt;
    }

    var done_count: i64 = 0;
    var total_count: i64 = 0;
    var first_inc_g: i64 = -1;
    var first_inc_t: i64 = -1;
    var off_cnt: i64 = 0;
    for gi in 0..ng {
        let nt = groups_tpl[gi].tasks.len;
        for ti in 0..nt {
            total_count = total_count + 1;
            let is_done = (bits & (1 << (off_cnt + ti))) != 0;
            if is_done {
                done_count = done_count + 1;
            } else if first_inc_g < 0 {
                first_inc_g = gi;
                first_inc_t = ti;
            }
        }
        off_cnt = off_cnt + nt;
    }

    let ratio_target: f32 = if total_count > 0 { (done_count as f32) / total_count } else { 0.0 };
    var ratio_shown: f32 = ratio_target;
    var body_fold: f32 = if minimized { 0.0 } else { 1.0 };
    {
        let st .= ui.state_of(root_eid);
        st.int_val = bits;
        if abs(st.primary_slide.to - ratio_target) > 0.001 {
            st.primary_slide.duration(ratio_target, 0.30, reduced);
        }
        let target_body: f32 = if minimized { 0.0 } else { 1.0 };
        if abs(st.secondary_slide.to - target_body) > 0.001 {
            st.secondary_slide.duration(target_body, 0.24, reduced);
        }
        let rv, r_act = st.primary_slide.value(reduced);
        let bv, b_act = st.secondary_slide.value(reduced);
        ratio_shown = kui_ui::clamp01(rv);
        body_fold = kui_ui::clamp01(bv);
        if r_act || b_act { ui.request_animation_frame(); }
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.10) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.06) };
    let open_group_bg = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.03) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.025) };
    let track_bg = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.08) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.06) };
    let accent_col = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0060e2).opacity(0.77) };

    let all_finished = total_count > 0 && done_count == total_count;
    let bar_fill = if all_finished { p.green } else { accent_col };

    let title_str = if sg.title.len > 0 { sg.title } else { kui::tr(ui, "Setup guide", "配置向导") };

    var hdr_actions = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0);
    if sg.show_edit {
        hdr_actions = hdr_actions.child(
            kui_ui::div(ui)
                .id_u64(edit_eid)
                .flex_none()
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(edit_eid) { p.hover } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Edit", "编辑"))
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap()
                )
        );
    }
    hdr_actions = hdr_actions.child(
        kui_ui::div(ui)
            .id_u64(min_eid)
            .flex_none()
            .size(28.0)
            .rounded(6.0)
            .bg(if ui.is_hovered(min_eid) { p.hover } else { kui_ui::transparent_black() })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_svg(ui, if minimized { ICON_EXPAND } else { ICON_MINIMIZE }, 15.0, 16.0, p.muted))
    );
    if sg.show_close {
        hdr_actions = hdr_actions.child(
            kui_ui::div(ui)
                .id_u64(close_eid)
                .flex_none()
                .size(28.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(close_eid) { p.hover } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 15.0, p.muted))
        );
    }

    let header = kui_ui::div(ui)
        .w_full()
        .pl(16.0)
        .pr(10.0)
        .pt(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::text_el(ui, title_str)
                .flex_1()
                .min_w(0.0)
                .text_size(15.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(hdr_actions);

    var count_caption: u8[>..] = [];
    if is_zh {
        format(count_caption, "已完成 ", done_count, " / ", total_count, " 项");
    } else {
        format(count_caption, done_count, " of ", total_count, " completed");
    }

    let overall_bar = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .h(4.0)
        .rounded(2.0)
        .bg(track_bg)
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .h_full()
                .w_pct(ratio_shown)
                .rounded(2.0)
                .bg(bar_fill)
        );

    let progress_row = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pt(8.0)
        .pb(12.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(overall_bar)
        .child(
            kui_ui::text_el(ui, count_caption)
                .flex_none()
                .text_size(12.0)
                .text_color(if all_finished { p.green_ink } else { p.muted })
                .whitespace_nowrap()
        );

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(368.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(progress_row);

    let grp_ring_base = kui_ui::eid_child(root_eid, "grp-ring");
    let grp_lbl_base = kui_ui::eid_child(root_eid, "grp-lbl");
    let task_chk_base = kui_ui::eid_child(root_eid, "task-chk");
    let task_lbl_base = kui_ui::eid_child(root_eid, "task-lbl");

    if !minimized || body_fold > 0.01 {
        var groups_col = kui_ui::div(ui)
            .w_full()
            .px_pad(4.0)
            .py_pad(4.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(2.0)
            .opacity(body_fold);

        var off_r: i64 = 0;
        for gi in 0..ng {
            let nt = groups_tpl[gi].tasks.len;
            let g_open = ((bits >> (8 + gi)) & 1) != 0;
            var g_done: i64 = 0;
            for ti in 0..nt {
                if (bits & (1 << (off_r + ti))) != 0 { g_done = g_done + 1; }
            }
            let g_complete = nt > 0 && g_done == nt;
            let g_ratio_target: f32 = if nt > 0 { (g_done as f32) / nt } else { 0.0 };

            let gsp_eid = kui_ui::eid_child(grp_ring_base, groups_tpl[gi].id);
            var g_ratio: f32 = g_ratio_target;
            {
                let st .= ui.state_of(gsp_eid);
                if !st.initialized {
                    st.initialized = true;
                    st.primary_slide = kui_ui::slide_new(g_ratio_target);
                } else if abs(st.primary_slide.to - g_ratio_target) > 0.001 {
                    st.primary_slide.duration(g_ratio_target, 0.26, reduced);
                }
                let v, act = st.primary_slide.value(reduced);
                g_ratio = kui_ui::clamp01(v);
                if act { ui.request_animation_frame(); }
            }

            let gh_eid = kui_ui::eid_child(grp_head_base, groups_tpl[gi].id);
            let gl_eid = kui_ui::eid_child(grp_lbl_base, groups_tpl[gi].id);

            var g_cnt_txt: u8[>..] = [];
            format(g_cnt_txt, g_done, "/", nt);

            let head_title = render_strikethrough_label(ui, gl_eid, groups_tpl[gi].title, g_complete, 13.0, true, p.strong, p.muted);
            let g_ring = render_group_ring(ui, g_ratio, 14.0, if g_complete { p.green } else { accent_col }, track_bg);

            let gh_bg = if !g_open && ui.is_hovered(gh_eid) { p.hover } else { kui_ui::transparent_black() };
            let group_head = kui_ui::div(ui)
                .id_u64(gh_eid)
                .w_full()
                .pl(12.0)
                .pr(8.0)
                .py_pad(8.0)
                .rounded(8.0)
                .bg(gh_bg)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(head_title))
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(g_ring)
                        .child(kui_ui::text_el(ui, g_cnt_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                        .child(kui::pro_icon(ui, if g_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 15.0, p.muted))
                );

            var grp_box = kui_ui::div(ui)
                .w_full()
                .rounded(8.0)
                .flex_col()
                .child(group_head);
            if g_open {
                grp_box = grp_box.bg(open_group_bg);
                var tasks_list = kui_ui::div(ui)
                    .w_full()
                    .px_pad(4.0)
                    .pb(6.0)
                    .flex_col()
                    .gap(2.0);
                for ti in 0..nt {
                    let is_done = (bits & (1 << (off_r + ti))) != 0;
                    let is_next = first_inc_g == gi && first_inc_t == ti;
                    let tid_s = groups_tpl[gi].tasks[ti].id;

                    let tr_eid = kui_ui::eid_child(task_row_base, tid_s);
                    let tc_eid = kui_ui::eid_child(task_chk_base, tid_s);
                    let tl_eid = kui_ui::eid_child(task_lbl_base, tid_s);

                    var chk_wrap = kui_ui::div(ui)
                        .relative()
                        .flex_none()
                        .size(16.0)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_check_draw(ui, tc_eid, is_done, 16.0, accent_col));
                    if is_next && !is_done {
                        chk_wrap = chk_wrap.rounded_full().border_1().border_color(accent_col.opacity(0.45));
                    }

                    let t_lbl = render_strikethrough_label(ui, tl_eid, groups_tpl[gi].tasks[ti].label, is_done, 13.0, false, p.ink, p.muted);

                    var trow = kui_ui::div(ui)
                        .id_u64(tr_eid)
                        .w_full()
                        .px_pad(8.0)
                        .py_pad(6.0)
                        .rounded(6.0)
                        .bg(if ui.is_hovered(tr_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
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
                                .child(chk_wrap)
                                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(t_lbl))
                        );

                    if groups_tpl[gi].tasks[ti].action_label.len > 0 {
                        let ta_eid = kui_ui::eid_child(task_act_base, tid_s);
                        let act_bg = if ui.is_hovered(ta_eid) {
                            p.chip_hover
                        } else if is_done {
                            kui_ui::transparent_black()
                        } else if is_next {
                            p.card
                        } else {
                            p.chip
                        };
                        let act_bdr = if is_next && !is_done { p.line_strong } else { p.line };
                        trow = trow.child(
                            kui_ui::div(ui)
                                .id_u64(ta_eid)
                                .flex_none()
                                .h(23.0)
                                .px_pad(7.5)
                                .rounded(5.0)
                                .border_1()
                                .border_color(act_bdr)
                                .bg(act_bg)
                                .cursor_pointer()
                                .flex_row()
                                .items_center()
                                .child(
                                    kui_ui::text_el(ui, groups_tpl[gi].tasks[ti].action_label)
                                        .text_size(11.5)
                                        .font_medium()
                                        .text_color(if is_done { p.muted } else { p.ink })
                                        .whitespace_nowrap()
                                )
                        );
                    }
                    tasks_list = tasks_list.child(trow);
                }
                grp_box = grp_box.child(tasks_list);
            }
            groups_col = groups_col.child(grp_box);
            off_r = off_r + nt;
        }
        card = card.child(groups_col);
    }

    return kui_ui::div(ui)
        .id(sg.id)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card);
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sg = new("setup-guide-demo");
    return render(sg, ui);
}
