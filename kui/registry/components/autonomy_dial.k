namespace kui_autonomy_dial;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// ---------------------------------------------------------------------------
// AutonomyDial — Three-stop agent autonomy selector (`Always ask`, `If risky`,
// `Full auto`) with custom PathBuilder icons, risk pills, live action
// partitioning (`Runs on its own` vs `Asks you first`), and per-action
// padlock overrides + red-line policy guard.
// 1:1 port of upstream `registry/src/components/autonomy_dial.rs`.
// ---------------------------------------------------------------------------

enum AutonomyLevel {
    AlwaysAsk,
    IfRisky,
    FullAuto,
}

enum AutonomyActionRisk {
    Safe,
    Risky,
    Destructive,
}

struct AutonomyAction {
    id: const u8[:] = "",
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
    detail: const u8[:] = "",
    risk: AutonomyActionRisk = AutonomyActionRisk.Safe,
    app: const u8[:] = "",
    red_line: bool = false,
}

enum AutonomyDialEvent {
    LevelChanged,
    PinnedChanged,
}

struct AutonomyDial {
    id: const u8[:] = "autonomy-dial",
    title: const u8[:] = "Sales agent",
    title_zh: const u8[:] = "销售智能体",
    subtitle: const u8[:] = "What it may do without asking you",
    subtitle_zh: const u8[:] = "无需提前询问即可自主执行的操作范围",
    level: AutonomyLevel = AutonomyLevel.FullAuto,
    actions: AutonomyAction[..8] = [],
    pinned_mask: i64 = 32,
    toast_redline: bool = false,
}

fn populate_default_dial(ad: AutonomyDial&) {
    ad.id = "autonomy-dial";
    ad.title = "Sales agent";
    ad.title_zh = "销售智能体";
    ad.subtitle = "What it may do without asking you";
    ad.subtitle_zh = "无需提前询问即可自主执行的操作范围";
    ad.level = AutonomyLevel.FullAuto;
    ad.pinned_mask = 1 << 5; // "spend" locked by default
    ad.toast_redline = false;
    ad.actions.clear();

    ad.actions.push(AutonomyAction {
        id: "read",
        label: "Read files and docs",
        label_zh: "读取文档与知识库",
        risk: AutonomyActionRisk.Safe,
        app: "notion",
    });
    ad.actions.push(AutonomyAction {
        id: "draft",
        label: "Draft emails",
        label_zh: "起草邮件草稿",
        risk: AutonomyActionRisk.Safe,
        app: "gmail",
    });
    ad.actions.push(AutonomyAction {
        id: "crm",
        label: "Update CRM records",
        label_zh: "更新 CRM 客户记录",
        risk: AutonomyActionRisk.Risky,
        app: "hubspot",
    });
    ad.actions.push(AutonomyAction {
        id: "send",
        label: "Send emails",
        label_zh: "对外发送邮件",
        risk: AutonomyActionRisk.Risky,
        app: "gmail",
    });
    ad.actions.push(AutonomyAction {
        id: "delete",
        label: "Delete files",
        label_zh: "删除云端文件",
        risk: AutonomyActionRisk.Destructive,
        app: "google-drive",
    });
    ad.actions.push(AutonomyAction {
        id: "spend",
        label: "Spend money",
        label_zh: "执行资金扣款",
        risk: AutonomyActionRisk.Destructive,
        app: "stripe",
        red_line: false,
    });
}

fn asks_first(act: const AutonomyAction&, level: AutonomyLevel, pinned: bool) -> bool {
    if act.red_line || pinned {
        return true;
    }
    match level {
        AlwaysAsk => true,
        IfRisky => act.risk != AutonomyActionRisk.Safe,
        FullAuto => false,
    }
}

fn draw_sparkle_icon(ui: kui_ui::Ui&, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx = side * 0.48;
    let cy = side * 0.44;
    let ro = side * 0.37;
    let d = side * 0.08;

    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(cx, cy - ro));
    pb.cubic_to(kui_ui::point(cx + d, cy - d), kui_ui::point(cx + d, cy - d), kui_ui::point(cx + ro, cy));
    pb.cubic_to(kui_ui::point(cx + d, cy + d), kui_ui::point(cx + d, cy + d), kui_ui::point(cx, cy + ro));
    pb.cubic_to(kui_ui::point(cx - d, cy + d), kui_ui::point(cx - d, cy + d), kui_ui::point(cx - ro, cy));
    pb.cubic_to(kui_ui::point(cx - d, cy - d), kui_ui::point(cx - d, cy - d), kui_ui::point(cx, cy - ro));
    pb.close();
    pb.fill_into(dl, col);

    var dot = kui_ui::PathBuilder { .. };
    dot.add_circle(side * 0.82, side * 0.80, side * 0.09, 10);
    dot.fill_into(dl, col.with_alpha(0.62));
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn draw_warn_triangle(ui: kui_ui::Ui&, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let s = side / 24.0;
    var tri = kui_ui::PathBuilder { .. };
    tri.move_to(kui_ui::point(12.0 * s, 3.6 * s));
    tri.line_to(kui_ui::point(21.0 * s, 19.6 * s));
    tri.line_to(kui_ui::point(3.0 * s, 19.6 * s));
    tri.close();
    tri.stroke_into(dl, 1.35, col, true);

    var stem = kui_ui::PathBuilder { .. };
    stem.move_to(kui_ui::point(12.0 * s, 9.2 * s));
    stem.line_to(kui_ui::point(12.0 * s, 13.8 * s));
    stem.stroke_into(dl, 1.35, col, false);

    var dot = kui_ui::PathBuilder { .. };
    dot.add_circle(12.0 * s, 16.8 * s, 0.95, 10);
    dot.fill_into(dl, col);
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn draw_danger_diamond(ui: kui_ui::Ui&, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let s = side / 24.0;
    var dia = kui_ui::PathBuilder { .. };
    dia.move_to(kui_ui::point(12.0 * s, 2.8 * s));
    dia.line_to(kui_ui::point(21.2 * s, 12.0 * s));
    dia.line_to(kui_ui::point(12.0 * s, 21.2 * s));
    dia.line_to(kui_ui::point(2.8 * s, 12.0 * s));
    dia.close();
    dia.stroke_into(dl, 1.35, col, true);

    var stem = kui_ui::PathBuilder { .. };
    stem.move_to(kui_ui::point(12.0 * s, 8.2 * s));
    stem.line_to(kui_ui::point(12.0 * s, 13.0 * s));
    stem.stroke_into(dl, 1.35, col, false);

    var dot = kui_ui::PathBuilder { .. };
    dot.add_circle(12.0 * s, 16.2 * s, 0.95, 10);
    dot.fill_into(dl, col);
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn draw_padlock(ui: kui_ui::Ui&, side: f32, locked: bool, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let s = side / 24.0;

    // Lock body rectangle
    var body = kui_ui::PathBuilder { .. };
    body.move_to(kui_ui::point(5.0 * s, 10.0 * s));
    body.line_to(kui_ui::point(19.0 * s, 10.0 * s));
    body.line_to(kui_ui::point(19.0 * s, 20.5 * s));
    body.line_to(kui_ui::point(5.0 * s, 20.5 * s));
    body.close();
    body.stroke_into(dl, 1.35, col, true);

    // Shackle arc
    var sh = kui_ui::PathBuilder { .. };
    sh.move_to(kui_ui::point(8.0 * s, 10.0 * s));
    sh.line_to(kui_ui::point(8.0 * s, 6.8 * s));
    let pi: f32 = 3.14159265;
    let end_a: f32 = if locked { 0.0 } else { -0.52 };
    var k: i64 = 0;
    while k <= 10 {
        let kf: f32 = k;
        let a = -pi + (kf / 10.0) * (pi + end_a);
        sh.line_to(kui_ui::point((12.0 + 4.0 * cos(a)) * s, (6.8 + 4.0 * sin(a)) * s));
        k = k + 1;
    }
    if locked {
        sh.line_to(kui_ui::point(16.0 * s, 10.0 * s));
    }
    sh.stroke_into(dl, 1.35, col, false);

    // Keyhole
    var kh = kui_ui::PathBuilder { .. };
    kh.add_circle(12.0 * s, 14.5 * s, 1.0, 10);
    kh.fill_into(dl, col);
    var ks = kui_ui::PathBuilder { .. };
    ks.move_to(kui_ui::point(12.0 * s, 14.8 * s));
    ks.line_to(kui_ui::point(12.0 * s, 17.5 * s));
    ks.stroke_into(dl, 1.25, col, false);

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn render_action_row(ui: kui_ui::Ui&, base_id: const u8[:], act: const AutonomyAction&, idx: i64, is_locked: bool, in_ask: bool, p: kui::ProPalette) -> kui_ui::El {
    let row_eid = kui_ui::eid_hash(str(base_id, "_row_", if in_ask { "a_" } else { "u_" }, idx));
    let pin_eid = kui_ui::eid_hash(str(base_id, "_pin_", idx));
    let row_hov = ui.is_hovered(row_eid) || ui.is_hovered(pin_eid);

    var label_row = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, act.label, act.label_zh)).text_size(12.5).text_color(p.ink));

    if act.risk == AutonomyActionRisk.Risky {
        let rbg = if p.dark { kui_ui::hsla(26.0 / 360.0, 0.96, 0.49, 0.16) } else { kui_ui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16) };
        let rfg = if p.dark { kui_ui::rgb(0xffb35c) } else { kui_ui::rgb(0xb25e00) };
        label_row = label_row.child(
            kui_ui::div(ui)
                .flex_none()
                .h(18.0)
                .pl(4.5)
                .pr(6.0)
                .rounded(4.0)
                .bg(rbg)
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(draw_warn_triangle(ui, 12.0, rfg))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Risky", "有风险")).text_size(10.5).font_medium().text_color(rfg).whitespace_nowrap())
        );
    } else if act.risk == AutonomyActionRisk.Destructive {
        let dbg = if p.dark { kui_ui::hsla(5.0 / 360.0, 1.0, 0.57, 0.17) } else { kui_ui::hsla(10.0 / 360.0, 0.96, 0.48, 0.10) };
        let dfg = if p.dark { kui_ui::rgb(0xff8a7a) } else { kui_ui::rgb(0xc4320a) };
        label_row = label_row.child(
            kui_ui::div(ui)
                .flex_none()
                .h(18.0)
                .pl(4.5)
                .pr(6.0)
                .rounded(4.0)
                .bg(dbg)
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(draw_danger_diamond(ui, 12.0, dfg))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Destructive", "破坏性")).text_size(10.5).font_medium().text_color(dfg).whitespace_nowrap())
        );
    }

    let pin_col = if act.red_line {
        p.red_ink
    } else if is_locked {
        p.muted
    } else if row_hov {
        p.ink
    } else {
        p.faint.with_alpha(0.35)
    };

    kui_ui::div(ui)
        .id_u64(row_eid)
        .w_full()
        .h(34.0)
        .pl(6.0)
        .pr(4.0)
        .rounded(6.0)
        .bg(if row_hov { p.hover } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui_ui::div(ui).flex_none().child(kui::pro_app_tile(ui, act.app, 18.0)))
        .child(label_row)
        .child(
            kui_ui::div(ui)
                .id_u64(pin_eid)
                .flex_none()
                .size(26.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(pin_eid) { p.chip } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(draw_padlock(ui, 15.0, is_locked, pin_col))
        )
}

fn render(ui: kui_ui::Ui&, ad: AutonomyDial&) -> kui_ui::El {
    let p = kui::pro_palette();

    // State bitfield:
    // bits 0..1: level (0=AlwaysAsk, 1=IfRisky, 2=FullAuto; default 2)
    // bits 2..7: pinned_mask for 6 actions (default bit 5 = 32 -> shifted left 2 = 128)
    let sid = kui_ui::eid_hash(str(ad.id, "_state"));
    var level_code: i64 = 2;
    var pinned_mask: i64 = 32;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 2 | (32 << 2);
        }
        level_code = r.int_val & 3;
        pinned_mask = (r.int_val >> 2) & 63;
    }

    let eid_lvl0 = kui_ui::eid_hash(str(ad.id, "_lvl_0"));
    let eid_lvl1 = kui_ui::eid_hash(str(ad.id, "_lvl_1"));
    let eid_lvl2 = kui_ui::eid_hash(str(ad.id, "_lvl_2"));

    var dirty = false;
    if ui.was_clicked(eid_lvl0) { level_code = 0; dirty = true; }
    if ui.was_clicked(eid_lvl1) { level_code = 1; dirty = true; }
    if ui.was_clicked(eid_lvl2) { level_code = 2; dirty = true; }

    var pi: i64 = 0;
    while pi < ad.actions.len {
        let pin_eid = kui_ui::eid_hash(str(ad.id, "_pin_", pi));
        if ui.was_clicked(pin_eid) && !ad.actions[pi].red_line {
            pinned_mask = pinned_mask ^ (1 << pi);
            dirty = true;
        }
        pi = pi + 1;
    }

    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (level_code & 3) | ((pinned_mask & 63) << 2);
    }

    let cur_level = match level_code {
        0 => AutonomyLevel.AlwaysAsk,
        1 => AutonomyLevel.IfRisky,
        _ => AutonomyLevel.FullAuto,
    };
    ad.level = cur_level;
    ad.pinned_mask = pinned_mask;

    // Partition actions into Runs on its own vs Asks you first
    var auto_list = kui_ui::div(ui).w_full().flex_col().gap(1.0);
    var ask_list = kui_ui::div(ui).w_full().flex_col().gap(1.0);
    var auto_n: i64 = 0;
    var ask_n: i64 = 0;

    var ai: i64 = 0;
    while ai < ad.actions.len {
        let act .= ad.actions[ai];
        let is_pin = ((pinned_mask >> ai) & 1) != 0;
        let locked = act.red_line || is_pin;
        if asks_first(act, cur_level, is_pin) {
            ask_list = ask_list.child(render_action_row(ui, ad.id, act, ai, locked, true, p));
            ask_n = ask_n + 1;
        } else {
            auto_list = auto_list.child(render_action_row(ui, ad.id, act, ai, locked, false, p));
            auto_n = auto_n + 1;
        }
        ai = ai + 1;
    }

    if auto_n == 0 {
        auto_list = auto_list.child(
            kui_ui::div(ui)
                .w_full()
                .h(30.0)
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing runs without asking", "所有操作均需先征得你同意")).text_size(11.5).text_color(p.muted))
        );
    }
    if ask_n == 0 {
        ask_list = ask_list.child(
            kui_ui::div(ui)
                .w_full()
                .h(30.0)
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Everything runs automatically", "全部动作均自动执行")).text_size(11.5).text_color(p.muted))
        );
    }

    var auto_cnt_buf: u8[..12] = [];
    auto_cnt_buf.append(str(auto_n));
    var ask_cnt_buf: u8[..12] = [];
    ask_cnt_buf.append(str(ask_n));

    let seg_bg = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.08) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.055) };

    // 3-stop segmented autonomy selector
    let seg_strip = kui_ui::div(ui)
        .w_full()
        .p(2.5)
        .rounded(8.0)
        .bg(seg_bg)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .id_u64(eid_lvl0)
                .flex_1()
                .h(26.0)
                .rounded(6.0)
                .bg(if level_code == 0 { p.card } else { kgpui::transparent_black() })
                .border_1()
                .border_color(if level_code == 0 { p.line_strong } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Always ask", "每次询问")).text_size(12.0).font_medium().text_color(if level_code == 0 { p.strong } else { p.text }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(eid_lvl1)
                .flex_1()
                .h(26.0)
                .rounded(6.0)
                .bg(if level_code == 1 { p.card } else { kgpui::transparent_black() })
                .border_1()
                .border_color(if level_code == 1 { p.line_strong } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "If risky", "有风险时询问")).text_size(12.0).font_medium().text_color(if level_code == 1 { p.strong } else { p.text }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(eid_lvl2)
                .flex_1()
                .h(26.0)
                .rounded(6.0)
                .bg(if level_code == 2 { p.card } else { kgpui::transparent_black() })
                .border_1()
                .border_color(if level_code == 2 { p.line_strong } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Full auto", "全自动")).text_size(12.0).font_medium().text_color(if level_code == 2 { p.strong } else { p.text }).whitespace_nowrap())
        );

    kui_ui::div(ui)
        .w_full()
        .max_w(412.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(16.0)
                .pt(16.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(draw_sparkle_icon(ui, 16.0, p.blue))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, ad.title, ad.title_zh)).text_size(13.5).font_semibold().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, ad.subtitle, ad.subtitle_zh)).text_size(11.5).text_color(p.muted))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(16.0)
                .pt(14.0)
                .pb(15.0)
                .child(seg_strip)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(10.0)
                .pt(13.0)
                .pb(12.0)
                .border_t_1()
                .border_color(p.line)
                .flex_col()
                .gap(13.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(4.0)
                        .child(
                            kui_ui::div(ui)
                                .px_pad(6.0)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Runs on its own", "自主运行")).text_size(11.5).text_color(p.muted))
                                .child(
                                    kui_ui::div(ui)
                                        .px_pad(5.0)
                                        .h(17.0)
                                        .rounded(4.0)
                                        .bg(p.chip)
                                        .border_1()
                                        .border_color(p.line_strong)
                                        .flex_row()
                                        .items_center()
                                        .justify_center()
                                        .child(kui_ui::text_el(ui, auto_cnt_buf).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap())
                                )
                        )
                        .child(auto_list)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(4.0)
                        .child(
                            kui_ui::div(ui)
                                .px_pad(6.0)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Asks you first", "先询问你")).text_size(11.5).text_color(p.muted))
                                .child(
                                    kui_ui::div(ui)
                                        .px_pad(5.0)
                                        .h(17.0)
                                        .rounded(4.0)
                                        .bg(p.chip)
                                        .border_1()
                                        .border_color(p.line_strong)
                                        .flex_row()
                                        .items_center()
                                        .justify_center()
                                        .child(kui_ui::text_el(ui, ask_cnt_buf).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap())
                                )
                        )
                        .child(ask_list)
                )
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var ad = AutonomyDial { .. };
    populate_default_dial(ad);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, ad))
}
