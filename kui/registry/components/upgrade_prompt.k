// UpgradePrompt — Usage-limit upgrade card with Monthly/Yearly billing toggle, spring usage meter, model marks, and Offer/Success/Reminder panels.
// Source-to-source pure-K port of KUI `registry/src/components/upgrade_prompt.rs` & `extra_story/upgrade_prompt.rs`.

namespace kui_upgrade_prompt;

import std;
import math;
import kgpui;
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
import primitives.brand_mark;

enum BillingPeriod {
    Monthly,
    Yearly,
}

struct UpgradeFeature {
    id: u8[..24] = [],
    label_en: u8[..64] = [],
    label_zh: u8[..64] = [],
    has_brands: bool = false,
}

struct UpgradeLimit {
    label_en: u8[..32] = [],
    label_zh: u8[..32] = [],
    value_en: u8[..32] = [],
    value_zh: u8[..32] = [],
}

struct UpgradePlan {
    name: u8[..24] = [],
    currency: u8[..8] = [],
    monthly: u64 = 2000,
    yearly_per_month: u64 = 1600,
    limit: u64 = 2000,
    features: UpgradeFeature[..4] = [],
    limits: UpgradeLimit[..4] = [],
}

struct UpgradePromptOptions {
    used: u64 = 50,
    limit: u64 = 50,
    plan: UpgradePlan = UpgradePlan {},
    default_interval: BillingPeriod = BillingPeriod.Yearly,
}

struct UpgradeSelection {
    plan: u8[..24] = [],
    interval: BillingPeriod = BillingPeriod.Yearly,
    amount: u64 = 0,
}

enum UpgradeEvent {
    IntervalChanged,
    Dismissed,
    Upgraded,
    Continued,
}

enum Panel {
    Offer,
    Success,
    Reminder,
}

struct UpgradePrompt {
    initialized: bool = false,
    options: UpgradePromptOptions = UpgradePromptOptions {},
    interval: BillingPeriod = BillingPeriod.Yearly,
    panel: Panel = Panel.Offer,
    pending: bool = false,
    pending_started_at: f64 = 0.0,
    receipt_amount: u64 = 19200,
    meter: kui_ui::Slide = kui_ui::Slide {},
    price_slide: kui_ui::Slide = kui_ui::Slide {},
    billing_slide: kui_ui::Slide = kui_ui::Slide {},
}

fn set_u8_8(dst: u8[..8]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 8) { dst.push(s[i]); } }
fn set_u8_24(dst: u8[..24]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 64) { dst.push(s[i]); } }

fn make_feat(id: const u8[:], en: const u8[:], zh: const u8[:], brands: bool) -> UpgradeFeature {
    var f = UpgradeFeature { has_brands: brands };
    set_u8_24(f.id, id);
    set_u8_64(f.label_en, en);
    set_u8_64(f.label_zh, zh);
    f
}

fn make_lim(len: const u8[:], lzh: const u8[:], ven: const u8[:], vzh: const u8[:]) -> UpgradeLimit {
    var l = UpgradeLimit {};
    set_u8_32(l.label_en, len); set_u8_32(l.label_zh, lzh);
    set_u8_32(l.value_en, ven); set_u8_32(l.value_zh, vzh);
    l
}

fn init_demo(st: UpgradePrompt&) {
    if st.initialized { return; }
    st.initialized = true;
    var plan = UpgradePlan { monthly: 2000, yearly_per_month: 1600, limit: 2000 };
    set_u8_24(plan.name, "Pro");
    set_u8_8(plan.currency, "USD");
    plan.features.push(make_feat("credits", "2,000 AI credits a month", "每月 2,000 AI 点数", false));
    plan.features.push(make_feat("models", "Claude Opus 5.5 and GPT-6.1 Sol", "Claude Opus 5.5 and GPT-6.1 Sol", true));
    plan.features.push(make_feat("queue", "Priority queue with no daily caps", "优先队列，无每日上限", false));
    plan.limits.push(make_lim("AI credits", "AI 点数", "2,000 a month", "每月 2,000"));
    plan.limits.push(make_lim("Models", "模型", "Advanced models", "高级模型"));
    plan.limits.push(make_lim("Queue", "队列", "Priority", "优先"));

    st.options = UpgradePromptOptions { used: 50, limit: 50, plan: plan, default_interval: BillingPeriod.Yearly };
    st.interval = BillingPeriod.Yearly;
    st.panel = Panel.Offer;
    st.pending = false;
    st.meter.reset(1.0);
    st.price_slide.reset(16.0);
    st.billing_slide.reset(1.0);
}

fn format_digits(n: u64) -> u8[..24] {
    let raw = str(n);
    var out: u8[..24] = [];
    for i in 0..raw.len {
        if i > 0 && ((raw.len - i) % 3) == 0 && out.len < 24 { out.push(','); }
        if out.len < 24 { out.push(raw[i]); }
    }
    out
}

fn format_money_cents(cents: u64) -> u8[..24] {
    var out: u8[..24] = [];
    out.push('$');
    let whole = format_digits(cents / 100);
    for i in 0..whole.len { if out.len < 24 { out.push(whole[i]); } }
    let rem = cents % 100;
    if rem != 0 {
        if out.len < 24 { out.push('.'); }
        if rem < 10 && out.len < 24 { out.push('0'); }
        let rs = str(rem);
        for i in 0..rs.len { if out.len < 24 { out.push(rs[i]); } }
    }
    out
}

fn render(st: UpgradePrompt&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_demo(st);

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let now = kui_ui::now_secs();
    let dark = ui.dark_mode;

    // Settle simulated 1.1s upgrade
    if st.pending {
        if now - st.pending_started_at >= 1.1 {
            st.pending = false;
            st.receipt_amount = if st.interval == BillingPeriod.Yearly {
                st.options.plan.yearly_per_month * 12
            } else {
                st.options.plan.monthly
            };
            st.panel = Panel.Success;
            let new_ratio: f32 = (st.options.used as f32) / st.options.plan.limit;
            st.meter.duration(new_ratio, 0.5, ui.reduced_motion);
        } else {
            ui.request_animation_frame();
        }
    }

    let meter_val, _, m_act = st.meter.sample(now);
    let price_val, _, p_act = st.price_slide.sample(now);
    let bill_val, _, b_act = st.billing_slide.sample(now);
    if m_act || p_act || b_act { ui.request_animation_frame(); }

    let limit = if st.panel == Panel.Success { st.options.plan.limit } else { st.options.limit };
    let used = st.options.used;
    let exhausted = used >= limit;
    let amber = if dark { kui_ui::rgb(0xe9b65f) } else { kui_ui::rgb(0x995e1a) };
    let meter_fill_col = if exhausted {
        if dark { kui_ui::rgb(0xe9b65f) } else { kui_ui::rgb(0xb47728) }
    } else {
        p.secondary
    };

    // Header copy
    let title_str = if st.panel == Panel.Success {
        str(kui::tr(ui, "You're on ", "已升级至 "), st.options.plan.name)
    } else {
        str(
            kui::tr(ui, "You've used all ", "已用完全部 "),
            format_digits(st.options.limit),
            " ",
            kui::tr(ui, "AI credits", "AI 点数")
        )
    };
    let desc_str = if st.panel == Panel.Success {
        str(kui::tr(ui, "Your new limits are live. Pick up right where you left off.", "新额度已生效，可继续操作。"))
    } else {
        str(kui::tr(
            ui,
            "Your free AI credits reset Nov 1. Upgrade to keep going without the wait.",
            "免费AI 点数将于11 月 1 日恢复。升级后即可继续使用。"
        ))
    };

    let header = kui_ui::div(ui).w_full().flex().flex_col().gap(4.0)
        .child(kui_ui::text_el(ui, title_str).text_size(17.5).font_semibold().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc_str).text_size(13.5).text_color(p.secondary));

    // Meter section
    let meter_lbl = if exhausted {
        str(kui::tr(ui, "Limit reached", "已达到上限"))
    } else {
        let left = format_digits(limit - used);
        if ui.chinese {
            str("剩余 ", left, " AI 点数")
        } else {
            str(left, " AI credits left")
        }
    };
    let meter_count = if ui.chinese {
        str(format_digits(used), " / ", format_digits(limit))
    } else {
        str(format_digits(used), " of ", format_digits(limit))
    };
    let st_ink = if exhausted { amber } else { p.success };
    let st_icon = kui_ui::div(ui).w(14.0).h(14.0).rounded(7.0).border_1().border_color(st_ink)
        .flex().items_center().justify_center().flex_none()
        .child(
            if exhausted {
                kui_ui::text_el(ui, "!").text_size(9.5).font_bold().text_color(st_ink).whitespace_nowrap()
            } else {
                kui::glyph_icon(ui, kui::Glyph.Check, 8.5, st_ink)
            }
        );

    let meter_w = min(398.0, max(240.0, ui.viewport_w - 84.0));
    let meter_sec = kui_ui::div(ui).w_full().flex().flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex().items_center().gap(6.0).flex_1().min_w(0.0)
                        .child(st_icon)
                        .child(kui_ui::text_el(ui, meter_lbl).text_size(13.0).text_color(p.ink))
                )
                .child(kui_ui::text_el(ui, meter_count).text_size(12.5).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).w(meter_w).h(6.0).rounded(3.0).bg(p.ink.opacity(0.08)).overflow_hidden()
                .child(kui_ui::div(ui).w(max(6.0, meter_w * kui_ui::clamp01(meter_val))).h(6.0).rounded(3.0).bg(meter_fill_col))
        );

    // Body section depending on Panel (Offer / Success / Reminder)
    var body_el = kui_ui::div(ui).w_full().flex().flex_col().gap(14.0);
    if st.panel == Panel.Offer {
        let mo_id = kui_ui::eid_hash("upgrade-bill-mo");
        let yr_id = kui_ui::eid_hash("upgrade-bill-yr");
        if !st.pending {
            if ui.was_clicked(mo_id) && st.interval != BillingPeriod.Monthly {
                st.interval = BillingPeriod.Monthly;
                st.price_slide.duration(st.options.plan.monthly / 100.0, 0.28, ui.reduced_motion);
                st.billing_slide.duration(0.0, 0.22, ui.reduced_motion);
            }
            if ui.was_clicked(yr_id) && st.interval != BillingPeriod.Yearly {
                st.interval = BillingPeriod.Yearly;
                st.price_slide.duration(st.options.plan.yearly_per_month / 100.0, 0.28, ui.reduced_motion);
                st.billing_slide.duration(1.0, 0.22, ui.reduced_motion);
            }
        }
        let yr_total = st.options.plan.yearly_per_month * 12;
        let recurring = if st.interval == BillingPeriod.Yearly {
            if ui.chinese {
                str("每年支付 ", format_money_cents(yr_total), " · 可随时取消")
            } else {
                str(format_money_cents(yr_total), " billed yearly · Cancel anytime")
            }
        } else {
            str(kui::tr(ui, "Billed monthly · Cancel anytime", "按月付费 · 可随时取消"))
        };
        let disp_dollars = round(price_val) as u64;

        let toggle_w: f32 = 176.0;
        let half_w: f32 = (toggle_w - 6.0) * 0.5;
        let billing_toggle = kui_ui::div(ui).w(toggle_w).h(34.0).p(3.0).rounded(rad).bg(p.stage)
            .border_1().border_color(p.line).relative().flex().items_center().flex_none()
            .child(
                kui_ui::div(ui).absolute().top(3.0).left(3.0 + bill_val * half_w)
                    .w(half_w).h(26.0).rounded(max(4.0, rad - 2.0)).bg(p.panel).border_1().border_color(p.line)
            )
            .child(
                kui_ui::div(ui).id_u64(mo_id).w(half_w).h(26.0)
                    .flex().items_center().justify_center().cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Monthly", "月付")).text_size(12.0).font_medium().text_color(if st.interval == BillingPeriod.Monthly { p.ink } else { p.secondary }).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(yr_id).w(half_w).h(26.0)
                    .flex().items_center().justify_center().gap(3.0).cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Yearly", "年付")).text_size(12.0).font_medium().text_color(if st.interval == BillingPeriod.Yearly { p.ink } else { p.secondary }).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "−20%").text_size(10.0).font_semibold().text_color(p.success).whitespace_nowrap())
            );

        let price_row = kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0).flex_wrap()
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                    .child(
                        kui_ui::div(ui).flex().items_center().gap(4.0)
                            .child(kui_ui::text_el(ui, str("$", disp_dollars)).text_size(20.0).font_semibold().text_color(p.ink).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, kui::tr(ui, "/ month", "/ 月")).text_size(13.0).text_color(p.faint).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, recurring).text_size(11.5).text_color(p.faint))
            )
            .child(billing_toggle);

        var feats = kui_ui::div(ui).w_full().flex().flex_col().gap(8.0);
        for fi in 0..st.options.plan.features.len {
            let f = st.options.plan.features[fi];
            var frow = kui_ui::div(ui).w_full().flex().items_center().gap(8.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Check, 14.0, p.secondary));
            if f.has_brands {
                frow = frow
                    .child(kui::brand_mark_el(ui, kui::BrandMark.Claude, 13.5, p.ink))
                    .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 13.5, p.ink));
            }
            frow = frow.child(kui_ui::text_el(ui, kui::tr(ui, f.label_en, f.label_zh)).text_size(13.5).text_color(p.ink));
            feats = feats.child(frow);
        }
        body_el = body_el.child(price_row).child(feats);
    } else if st.panel == Panel.Success {
        var lims = kui_ui::div(ui).w_full().flex().flex_col();
        for li in 0..st.options.plan.limits.len {
            let l = st.options.plan.limits[li];
            var lrow = kui_ui::div(ui).w_full().min_h(34.0).flex().items_center().justify_between().gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, l.label_en, l.label_zh)).text_size(13.0).text_color(p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, l.value_en, l.value_zh)).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
            if li > 0 { lrow = lrow.border_t_1().border_color(p.line.opacity(0.65)); }
            lims = lims.child(lrow);
        }
        let rec_note = if ui.chinese {
            str("本次仅为模拟，未扣款。账单金额 ", format_money_cents(st.receipt_amount), "。")
        } else {
            str(format_money_cents(st.receipt_amount), " today. Simulation only, no charge.")
        };
        body_el = body_el
            .child(lims)
            .child(kui_ui::text_el(ui, rec_note).text_size(12.0).text_color(p.faint));
    } else {
        body_el = body_el.child(
            kui_ui::div(ui).w_full().pt(10.0).pb(6.0).flex().items_start().gap(10.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Bell, 18.0, p.secondary))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "We'll remind you Nov 1", "将在11 月 1 日提醒你")).text_size(14.0).font_semibold().text_color(p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Your credits reset then, and your work stays here. You can upgrade whenever you need more.", "额度恢复后即可继续使用，已有内容会保留。需要更多额度时，可以随时回来。")).text_size(13.0).text_color(p.secondary))
                )
        );
    }

    // Footer buttons
    let primary_id = kui_ui::eid_hash("upgrade-primary");
    let later_id = kui_ui::eid_hash("upgrade-later");
    if !st.pending {
        if ui.was_clicked(primary_id) {
            if st.panel == Panel.Offer {
                st.pending = true;
                st.pending_started_at = now;
            } else {
                st.panel = Panel.Offer;
                st.meter.duration(1.0, 0.5, ui.reduced_motion);
            }
        }
        if st.panel == Panel.Offer && ui.was_clicked(later_id) {
            st.panel = Panel.Reminder;
        }
    }

    let main_lbl = if st.pending {
        str(kui::tr(ui, "Upgrading", "正在升级"))
    } else if st.panel == Panel.Success {
        str(kui::tr(ui, "Continue", "继续"))
    } else if st.panel == Panel.Reminder {
        str(kui::tr(ui, "See ", "再次查看 "), st.options.plan.name, kui::tr(ui, " again", ""))
    } else {
        str(kui::tr(ui, "Upgrade to ", "升级至 "), st.options.plan.name)
    };

    let is_prim = st.panel != Panel.Reminder;
    var main_btn = kui_ui::div(ui).id_u64(primary_id).flex_1().min_w(0.0).h(42.0).px_pad(12.0).rounded(rad)
        .bg(if is_prim { p.bright } else { p.stage })
        .border_1().border_color(if is_prim { p.bright } else { p.line })
        .flex().items_center().justify_center().gap(6.0).cursor_pointer();
    if st.pending {
        main_btn = main_btn.child(kui::glyph_spinner(ui, 14.0, (now * 1.4) as f32, p.inverse));
    }
    main_btn = main_btn.child(kui_ui::text_el(ui, main_lbl).text_size(13.5).font_medium().text_color(if is_prim { p.inverse } else { p.ink }).whitespace_nowrap());

    var btn_row = kui_ui::div(ui).w_full().pt(6.0).flex().items_center().gap(8.0);
    if st.panel == Panel.Offer {
        btn_row = btn_row.child(
            kui_ui::div(ui).id_u64(later_id).h(42.0).px_pad(16.0).rounded(rad)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Maybe later", "稍后再说")).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }
    btn_row = btn_row.child(main_btn);

    let card = kui_ui::div(ui).id("upgrade-prompt")
        .w_full().max_w(440.0).px_pad(20.0).py_pad(22.0).rounded(rad)
        .bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col().gap(18.0)
        .child(header)
        .child(meter_sec)
        .child(
            kui_ui::div(ui).w_full().pt(18.0).border_t_1().border_color(p.line.opacity(0.65))
                .flex().flex_col().gap(14.0)
                .child(body_el)
                .child(btn_row)
        );

    kui_ui::div(ui).w_full().flex().flex_col().items_center().p(16.0).bg(p.stage).rounded(rad)
        .child(card)
}

var preview_states: UpgradePrompt[24] = [UpgradePrompt {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:upgrade_prompt:session") {
        g_demo = UpgradePrompt {};
    }
    render(g_demo, ui)
}
