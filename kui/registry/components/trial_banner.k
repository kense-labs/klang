// TrialBanner — Trial status with vector arc progress ring, Banner/Card/Pill variants, snooze menu, and billing flow.
// Source-to-source pure-K port of KUI `registry/src/components/trial_banner.rs` & `extra_story/trial_banner.rs`.

namespace kui_trial_banner;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum TrialVariant {
    Banner,
    Card,
    Pill,
}

enum TrialCollapse {
    Pill,
    Hidden,
}

enum TrialSnooze {
    Tomorrow,
    ThreeDays,
    AtWarning,
}

struct CivilDate {
    year: i64 = 2026,
    month: i64 = 10,
    day: i64 = 27,
}

struct TrialFeature {
    id: u8[..24] = [],
    label_en: u8[..48] = [],
    label_zh: u8[..48] = [],
    detail_en: u8[..32] = [],
    detail_zh: u8[..32] = [],
    glyph: kui::Glyph = kui::Glyph.Lock,
}

enum TrialEvent {
    ComparePlans,
    ManageBilling,
    Dismissed,
    Snoozed,
    Upgraded,
}

enum Status {
    Active,
    Warning,
    Expired,
    Upgraded,
}

struct Timing {
    reference: CivilDate = CivilDate {},
    left: i64 = 9,
    total: i64 = 14,
    warn_at: i64 = 3,
}

struct TrialBanner {
    initialized: bool = false,
    variant: TrialVariant = TrialVariant.Banner,
    collapse: TrialCollapse = TrialCollapse.Pill,
    plan: u8[..24] = [],
    workspace: u8[..24] = [],
    timing: Timing = Timing {},
    collapsed: bool = false,
    open: bool = false,
    menu: bool = false,
    upgraded: bool = false,
    pending: bool = false,
    pending_started_at: f64 = 0.0,
    has_notice: bool = false,
    notice_en: u8[..64] = [],
    notice_zh: u8[..64] = [],
    angle: kui_ui::Slide = kui_ui::Slide {},
    urgency: kui_ui::Slide = kui_ui::Slide {},
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 64) { dst.push(s[i]); } }

fn set_notice(st: TrialBanner&, en: const u8[:], zh: const u8[:]) {
    set_u8_64(st.notice_en, en);
    set_u8_64(st.notice_zh, zh);
    st.has_notice = true;
}

fn timing_status(t: Timing) -> Status {
    if t.left <= 0 { return Status.Expired; }
    if t.left <= t.warn_at { return Status.Warning; }
    Status.Active
}

fn timing_ratio(t: Timing) -> f32 {
    kui_ui::clamp01((t.left as f32) / max(1, t.total))
}

fn current_status(st: const TrialBanner&) -> Status {
    if st.upgraded { return Status.Upgraded; }
    timing_status(st.timing)
}

fn end_date_en(days: i64, with_wk: bool) -> const u8[:] {
    if days == 9 { return if with_wk { "Thu, Nov 5" } else { "Nov 5" }; }
    if days == 2 { return if with_wk { "Thu, Oct 29" } else { "Oct 29" }; }
    if with_wk { "Tue, Oct 27" } else { "Oct 27" }
}

fn end_date_zh(days: i64) -> const u8[:] {
    if days == 9 { return "11月5日"; }
    if days == 2 { return "10月29日"; }
    "10月27日"
}

fn init_demo(st: TrialBanner&) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_24(st.plan, "Pro");
    set_u8_24(st.workspace, "Northwind");
    st.variant = TrialVariant.Banner;
    st.timing = Timing { left: 9, total: 14, warn_at: 3 };
    st.collapsed = false;
    st.open = false;
    st.menu = false;
    st.upgraded = false;
    st.pending = false;
    st.has_notice = false;
    st.angle.reset(timing_ratio(st.timing));
    st.urgency.reset(0.0);
}

fn paint_arc(dl: kui_ui::DrawList&, cx: f32, cy: f32, radius: f32, ratio: f32, col: kgpui::Hsla) {
    if ratio <= 0.001 { return; }
    let steps = max(4, ceil(ratio * 48.0) as i64);
    var pb = kui_ui::PathBuilder { .. };
    let tau: f32 = 6.28318530718;
    for i in 0..(steps + 1) {
        let theta = tau * (ratio * i / steps - 0.25);
        let pt = kui_ui::point(cx + cos(theta) * radius, cy + sin(theta) * radius);
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 2.0, col, true);
}

fn render_indicator(ui: kui_ui::Ui&, st: const TrialBanner&, size_px: f32, angle_val: f32, urg_val: f32, p: kui::Paint) -> kui_ui::El {
    let status = current_status(st);
    let warn_col = if ui.dark_mode { kui_ui::rgb(0xe9b65f) } else { kui_ui::rgb(0xb47728) };
    let col = p.ink.blend(warn_col.opacity(kui_ui::clamp01(urg_val)));

    if status == Status.Expired || status == Status.Upgraded {
        return kui_ui::div(ui).w(size_px).h(size_px).rounded(size_px * 0.5).bg(p.hover)
            .flex().items_center().justify_center().flex_none()
            .child(kui::glyph_icon(
                ui,
                if status == Status.Expired { kui::Glyph.Lock } else { kui::Glyph.Check },
                size_px * 0.52,
                if status == Status.Expired { p.secondary } else { p.success }
            ));
    }

    var dl = kui_ui::DrawList { .. };
    let c = size_px * 0.5;
    let r = c - 2.0;
    paint_arc(dl, c, c, r, 1.0, p.line);
    paint_arc(dl, c, c, r, kui_ui::clamp01(angle_val), col);

    var wrap = kui_ui::div(ui).w(size_px).h(size_px).relative()
        .flex().items_center().justify_center().flex_none()
        .child(kui_ui::div(ui).absolute().inset_0().child(kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)));
    if size_px >= 28.0 {
        wrap = wrap.child(
            kui_ui::text_el(ui, str(st.timing.left))
                .text_size(if size_px > 30.0 { 15.0 } else { 11.0 })
                .font_semibold().text_color(col).whitespace_nowrap()
        );
    }
    wrap
}

fn render_heading(ui: kui_ui::Ui&, st: const TrialBanner&, card: bool, p: kui::Paint) -> kui_ui::El {
    let status = current_status(st);
    let days = st.timing.left;
    let day_w = if days == 1 { "day" } else { "days" };
    let end_en = end_date_en(days, false);
    let dated_en = end_date_en(days, true);
    let end_zh = end_date_zh(days);

    let title = if ui.chinese {
        match status {
            .Active => str(st.plan, " 试用还剩 ", days, " 天"),
            .Warning => str(st.plan, " 试用将在 ", days, " 天后结束"),
            .Expired => str(st.plan, " 试用已结束"),
            .Upgraded => str("已升级至 ", st.plan),
        }
    } else {
        match status {
            .Active => str(days, " ", day_w, " left in your ", st.plan, " trial"),
            .Warning => str("Your ", st.plan, " trial ends in ", days, " ", day_w),
            .Expired => str("Your ", st.plan, " trial has ended"),
            .Upgraded => str("You're on ", st.plan),
        }
    };

    let detail = if ui.chinese {
        match status {
            .Active => if card { str("结束于 ", end_zh) } else { str(end_zh, "后保留Okta SSO 和 12 个席位。") },
            .Warning => if card { str("结束于 ", end_zh) } else { str("你将在", end_zh, "失去Okta SSO 和 12 个席位。") },
            .Expired => if card { str("已于", end_zh, "结束") } else { str("免费版已暂停Okta SSO 和 12 个席位。") },
            .Upgraded => str("你的功能现已可用。"),
        }
    } else {
        match status {
            .Active => if card { str("Trial ends ", dated_en) } else { str("Keep Okta SSO and 12 seats after ", end_en, ".") },
            .Warning => if card { str("Ends ", dated_en) } else { str("On Thursday you lose Okta SSO and 12 seats.") },
            .Expired => if card { str("Ended ", dated_en) } else { str("Okta SSO and 12 seats are paused on Free.") },
            .Upgraded => str("Your features are ready to use."),
        }
    };

    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_semibold().text_color(p.ink))
        .child(kui_ui::text_el(ui, detail).text_size(12.5).text_color(p.secondary))
}

fn render_card_panel(ui: kui_ui::Ui&, st: TrialBanner&, now: f64, angle_val: f32, urg_val: f32, p: kui::Paint, rad: f32) -> kui_ui::El {
    let status = current_status(st);
    let snooze_id = kui_ui::eid_hash("trial-snooze");
    let dismiss_id = kui_ui::eid_hash("trial-dismiss");
    let prim_id = kui_ui::eid_hash("trial-primary");
    let cmp_id = kui_ui::eid_hash("trial-compare");

    if ui.was_clicked(snooze_id) && !st.upgraded { st.menu = !st.menu; }
    if ui.was_clicked(dismiss_id) {
        if st.open {
            st.open = false;
            st.menu = false;
        } else {
            st.collapsed = true;
            st.open = false;
            st.menu = false;
            set_notice(st, "Trial banner dismissed.", "已关闭试用横幅。");
        }
    }
    if ui.was_clicked(prim_id) && !st.pending {
        if st.upgraded {
            set_notice(st, "Simulated: open billing settings.", "模拟打开账单设置。");
        } else {
            st.pending = true;
            st.pending_started_at = now;
            set_notice(st, "Opening billing…", "正在打开账单…");
        }
    }
    if ui.was_clicked(cmp_id) {
        set_notice(st, "Simulated: open the plans page.", "模拟打开方案页。");
    }

    var utils = kui_ui::div(ui).flex().items_center().gap(2.0).flex_none();
    if !st.upgraded {
        utils = utils.child(
            kui_ui::div(ui).id_u64(snooze_id).w(32.0).h(32.0).rounded(rad)
                .flex().items_center().justify_center().cursor_pointer()
                .child(kui::glyph_icon(ui, kui::Glyph.Clock, 15.0, p.faint))
        );
    }
    utils = utils.child(
        kui_ui::div(ui).id_u64(dismiss_id).w(32.0).h(32.0).rounded(rad)
            .flex().items_center().justify_center().cursor_pointer()
            .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.faint))
    );

    let top_row = kui_ui::div(ui).w_full().flex().items_start().justify_between().gap(8.0)
        .child(render_indicator(ui, st, 40.0, angle_val, urg_val, p))
        .child(utils);

    var card = kui_ui::div(ui).id("trial-card").w_full().max_w(340.0).p(16.0).rounded(rad)
        .bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col().gap(12.0)
        .child(top_row)
        .child(render_heading(ui, st, true, p));

    if !st.upgraded {
        let feat_title = if ui.chinese {
            match status {
                .Warning => str("你将在 ", end_date_zh(st.timing.left), " 失去以下功能"),
                .Expired => str(st.workspace, " 使用免费版期间暂停"),
                _ => str("添加付款方式以保留"),
            }
        } else {
            match status {
                .Warning => str("You lose these on Thursday"),
                .Expired => str("Paused while ", st.workspace, " is on Free"),
                _ => str("Add a card to keep"),
            }
        };

        let feats = kui_ui::div(ui).w_full().pt(12.0).border_t_1().border_color(p.line)
            .flex().flex_col().gap(6.0)
            .child(kui_ui::text_el(ui, feat_title).text_size(12.0).font_medium().text_color(p.secondary))
            .child(
                kui_ui::div(ui).w_full().flex().items_center().gap(8.0).min_h(26.0)
                    .child(kui::glyph_icon(ui, kui::Glyph.Lock, 13.5, p.secondary))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Single sign-on with Okta", "Okta 单点登录")).text_size(13.0).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0).min_h(26.0)
                    .child(
                        kui_ui::div(ui).flex().items_center().gap(8.0)
                            .child(kui::glyph_icon(ui, kui::Glyph.Bell, 13.5, p.secondary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Slack alerts", "Slack 通知")).text_size(13.0).text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "4 channels", "4 个频道")).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0).min_h(26.0)
                    .child(
                        kui_ui::div(ui).flex().items_center().gap(8.0)
                            .child(kui::glyph_icon(ui, kui::Glyph.Link, 13.5, p.secondary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Linear issue sync", "Linear 问题同步")).text_size(13.0).text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "148 issues", "148 个问题")).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0).min_h(26.0)
                    .child(
                        kui_ui::div(ui).flex().items_center().gap(8.0)
                            .child(kui::glyph_icon(ui, kui::Glyph.User, 13.5, p.secondary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Team seats", "团队席位")).text_size(13.0).text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "12 in use", "已使用 12 个")).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
            );
        card = card.child(feats);
    }

    let prim_lbl = if st.upgraded {
        str(kui::tr(ui, "Manage billing", "管理账单"))
    } else if st.pending {
        str(kui::tr(ui, "Opening billing…", "正在打开账单…"))
    } else if status == Status.Expired {
        str(kui::tr(ui, "Upgrade to ", "升级至 "), st.plan)
    } else {
        str(kui::tr(ui, "Add payment method", "添加付款方式"))
    };

    var btns = kui_ui::div(ui).w_full().pt(4.0).flex().flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).id_u64(prim_id).w_full().h(40.0).px_pad(14.0).rounded(rad)
                .bg(p.bright).flex().items_center().justify_center().cursor_pointer()
                .child(kui_ui::text_el(ui, prim_lbl).text_size(13.5).font_medium().text_color(p.inverse).whitespace_nowrap())
        );
    if !st.upgraded {
        btns = btns.child(
            kui_ui::div(ui).id_u64(cmp_id).w_full().h(36.0).px_pad(14.0).rounded(rad)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Compare plans", "比较方案")).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
        );
    }
    card.child(btns)
}

fn render(st: TrialBanner&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_demo(st);

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let now = kui_ui::now_secs();

    if st.pending {
        if now - st.pending_started_at >= 0.9 {
            st.pending = false;
            st.upgraded = true;
            set_notice(st, "Upgrade simulated. Nothing was charged.", "已模拟升级，未产生费用。");
        } else {
            ui.request_animation_frame();
        }
    }

    let ang_val, _, a_act = st.angle.sample(now);
    let urg_val, _, u_act = st.urgency.sample(now);
    if a_act || u_act { ui.request_animation_frame(); }

    // Story controls: Variant segmented + Trial days segmented
    var var_seg = kui_ui::div(ui).p(3.0).rounded(rad).bg(p.panel).border_1().border_color(p.line)
        .flex().items_center().gap(2.0);
    let vars: TrialVariant[3] = [TrialVariant.Banner, TrialVariant.Card, TrialVariant.Pill];
    for vi in 0..3 {
        let vid = kui_ui::eid_hash(str("trial-var-", vi));
        if ui.was_clicked(vid) {
            st.variant = vars[vi];
            st.collapsed = false;
            st.open = false;
            st.menu = false;
            st.has_notice = false;
        }
        let active = st.variant == vars[vi];
        let vlbl = if vi == 0 { kui::tr(ui, "Banner", "横幅") }
            else if vi == 1 { kui::tr(ui, "Sidebar card", "侧栏卡片") }
            else { kui::tr(ui, "Pill", "胶囊") };
        var_seg = var_seg.child(
            kui_ui::div(ui).id_u64(vid).h(28.0).px_pad(10.0).rounded(max(4.0, rad - 2.0))
                .bg(if active { p.bright } else { kui_ui::transparent_black() })
                .flex().items_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, vlbl).text_size(12.0).font_medium().text_color(if active { p.inverse } else { p.secondary }).whitespace_nowrap())
        );
    }

    var day_seg = kui_ui::div(ui).p(3.0).rounded(rad).bg(p.panel).border_1().border_color(p.line)
        .flex().items_center().gap(2.0);
    let dvals: i64[3] = [9, 2, 0];
    for di in 0..3 {
        let did = kui_ui::eid_hash(str("trial-days-", di));
        if ui.was_clicked(did) {
            st.timing.left = dvals[di];
            st.upgraded = false;
            st.collapsed = false;
            st.menu = false;
            st.has_notice = false;
            st.angle.duration(timing_ratio(st.timing), 0.24, ui.reduced_motion);
            st.urgency.duration(if timing_status(st.timing) == Status.Warning { 1.0 } else { 0.0 }, 0.16, ui.reduced_motion);
        }
        let active = st.timing.left == dvals[di] && !st.upgraded;
        let dlbl = if di == 0 { kui::tr(ui, "9 days left", "剩 9 天") }
            else if di == 1 { kui::tr(ui, "2 days left", "剩 2 天") }
            else { kui::tr(ui, "Expired", "已结束") };
        day_seg = day_seg.child(
            kui_ui::div(ui).id_u64(did).h(28.0).px_pad(10.0).rounded(max(4.0, rad - 2.0))
                .bg(if active { p.bright } else { kui_ui::transparent_black() })
                .flex().items_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, dlbl).text_size(12.0).font_medium().text_color(if active { p.inverse } else { p.secondary }).whitespace_nowrap())
        );
    }

    let toolbar = kui_ui::div(ui).w_full().flex().items_center().justify_center().gap(12.0).flex_wrap()
        .child(var_seg)
        .child(day_seg);

    // Main trial surface
    var body = kui_ui::div(ui).w_full().flex().flex_col().items_center().gap(10.0);

    if st.collapsed || st.variant == TrialVariant.Pill {
        let pill_id = kui_ui::eid_hash("trial-pill");
        if ui.was_clicked(pill_id) {
            st.open = !st.open;
            st.menu = false;
        }
        let status = current_status(st);
        let cap = match status {
            .Upgraded => str(st.plan),
            .Expired => str(kui::tr(ui, "Trial ended", "试用已结束")),
            _ => if ui.chinese {
                str("剩 ", st.timing.left, " 天")
            } else {
                str(st.timing.left, if st.timing.left == 1 { " day left" } else { " days left" })
            },
        };
        body = body.child(
            kui_ui::div(ui).id_u64(pill_id).h(36.0).px_pad(14.0).rounded(18.0)
                .bg(p.panel).border_1().border_color(p.line)
                .flex().items_center().gap(8.0).cursor_pointer().flex_none()
                .child(render_indicator(ui, st, 18.0, ang_val, urg_val, p))
                .child(kui_ui::text_el(ui, cap).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
        if st.open {
            body = body.child(render_card_panel(ui, st, now, ang_val, urg_val, p, rad));
        }
    } else if st.variant == TrialVariant.Card {
        body = body.child(render_card_panel(ui, st, now, ang_val, urg_val, p, rad));
    } else {
        // Banner variant
        let status = current_status(st);
        let snooze_id = kui_ui::eid_hash("trial-banner-snooze");
        let dismiss_id = kui_ui::eid_hash("trial-banner-dismiss");
        let prim_id = kui_ui::eid_hash("trial-banner-primary");
        let cmp_id = kui_ui::eid_hash("trial-banner-compare");

        if ui.was_clicked(snooze_id) && !st.upgraded { st.menu = !st.menu; }
        if ui.was_clicked(dismiss_id) {
            st.collapsed = true;
            st.menu = false;
            set_notice(st, "Trial banner dismissed.", "已关闭试用横幅。");
        }
        if ui.was_clicked(prim_id) && !st.pending {
            if st.upgraded {
                set_notice(st, "Simulated: open billing settings.", "模拟打开账单设置。");
            } else {
                st.pending = true;
                st.pending_started_at = now;
                set_notice(st, "Opening billing…", "正在打开账单…");
            }
        }
        if ui.was_clicked(cmp_id) {
            set_notice(st, "Simulated: open the plans page.", "模拟打开方案页。");
        }

        let prim_lbl = if st.upgraded {
            str(kui::tr(ui, "Manage billing", "管理账单"))
        } else if st.pending {
            str(kui::tr(ui, "Opening billing…", "正在打开账单…"))
        } else if status == Status.Expired {
            str(kui::tr(ui, "Upgrade to ", "升级至 "), st.plan)
        } else {
            str(kui::tr(ui, "Add payment method", "添加付款方式"))
        };

        var acts = kui_ui::div(ui).flex().items_center().gap(6.0).flex_none();
        if !st.upgraded {
            acts = acts.child(
                kui_ui::div(ui).id_u64(cmp_id).h(34.0).px_pad(10.0).rounded(rad)
                    .flex().items_center().cursor_pointer().flex_none()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Compare plans", "比较方案")).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
            );
        }
        acts = acts.child(
            kui_ui::div(ui).id_u64(prim_id).h(34.0).px_pad(12.0).rounded(rad)
                .bg(p.bright).flex().items_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, prim_lbl).text_size(13.0).font_medium().text_color(p.inverse).whitespace_nowrap())
        );

        var utils = kui_ui::div(ui).flex().items_center().gap(2.0).flex_none();
        if !st.upgraded {
            utils = utils.child(
                kui_ui::div(ui).id_u64(snooze_id).w(32.0).h(32.0).rounded(rad)
                    .flex().items_center().justify_center().cursor_pointer()
                    .child(kui::glyph_icon(ui, kui::Glyph.Clock, 15.0, p.faint))
            );
        }
        utils = utils.child(
            kui_ui::div(ui).id_u64(dismiss_id).w(32.0).h(32.0).rounded(rad)
                .flex().items_center().justify_center().cursor_pointer()
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.faint))
        );

        let banner_el = kui_ui::div(ui).id("trial-banner").w_full().max_w(720.0)
            .pl(14.0).pr(8.0).py_pad(12.0).rounded(rad)
            .bg(p.panel).border_1().border_color(p.line)
            .flex().items_center().justify_between().gap(10.0).flex_wrap()
            .child(
                kui_ui::div(ui).flex().items_center().gap(10.0).flex_1().min_w(220.0)
                    .child(render_indicator(ui, st, 28.0, ang_val, urg_val, p))
                    .child(render_heading(ui, st, false, p))
            )
            .child(
                kui_ui::div(ui).flex().items_center().gap(4.0).flex_none()
                    .child(acts)
                    .child(utils)
            );
        body = body.child(banner_el);
    }

    // Snooze menu inline popover when open
    if st.menu {
        var menu_box = kui_ui::div(ui).id("trial-snooze-menu").w(240.0).p(4.0).rounded(rad)
            .bg(p.panel).border_1().border_color(p.line).shadow_md()
            .flex().flex_col().gap(2.0);
        let opt_cnt: i64 = if st.timing.left > 3 { 3 } else { 1 };
        for oi in 0..opt_cnt {
            let oid = kui_ui::eid_hash(str("trial-rem-", oi));
            if ui.was_clicked(oid) {
                st.menu = false;
                st.collapsed = true;
                st.open = false;
                if oi == 0 { set_notice(st, "Reminder set for Oct 28", "提醒日期 10月28日"); }
                else if oi == 1 { set_notice(st, "Reminder set for Oct 30", "提醒日期 10月30日"); }
                else { set_notice(st, "Reminder set for Nov 2", "提醒日期 11月2日"); }
            }
            let olbl = if oi == 0 { kui::tr(ui, "Remind me tomorrow", "明天提醒我") }
                else if oi == 1 { kui::tr(ui, "Remind me in 3 days", "3 天后提醒我") }
                else { kui::tr(ui, "Remind me when 3 days are left", "剩 3 天时提醒我") };
            menu_box = menu_box.child(
                kui_ui::div(ui).id_u64(oid).w_full().h(32.0).px_pad(10.0).rounded(max(4.0, rad - 2.0))
                    .flex().items_center().cursor_pointer()
                    .child(kui_ui::text_el(ui, olbl).text_size(12.5).text_color(p.ink).whitespace_nowrap())
            );
        }
        body = body.child(menu_box);
    }

    if st.has_notice {
        body = body.child(
            kui_ui::text_el(ui, kui::tr(ui, st.notice_en, st.notice_zh)).text_size(12.0).text_color(p.secondary)
        );
    }

    kui_ui::div(ui).w_full().flex().flex_col().items_center().gap(18.0).p(16.0).bg(p.stage).rounded(rad)
        .child(toolbar)
        .child(body)
}

var preview_states: TrialBanner[24] = [TrialBanner {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:trial_banner:session") {
        g_demo = TrialBanner {};
    }
    render(g_demo, ui)
}
