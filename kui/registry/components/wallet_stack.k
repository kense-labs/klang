// WalletStack — Layered 4-card wallet with continuous resting/fanned/opened geometry,
// procedural Metal/Black/Glass/Color card finishes, EMV chip & contactless wave artwork,
// rolling balance counter, and staggered transaction activity rows.
// Source-to-source pure-K port of KUI registry/src/components/wallet_stack.rs
// and apps/story/src/extra_story/wallet_stack.rs.

namespace kui_wallet_stack;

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
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

let CARD_BASE_W: f32 = 296.0;
let CARD_ASPECT: f32 = 53.98 / 85.6;
let MARGIN: f32 = 10.0;
let CARD_FAN: f32 = 0.24;
let OPEN_SCALE: f32 = 0.88;

enum WalletVariant {
    Metal,
    Black,
    Glass,
    Color,
}

struct WalletTransaction {
    merchant: const u8[:],
    detail: const u8[:],
    amount: f64,
    glyph: kui::Glyph,
    has_avatar: bool = false,
    av_c0: u32 = 0,
    av_c1: u32 = 0,
}

struct WalletStackCard {
    id: const u8[:],
    issuer: const u8[:],
    product: const u8[:],
    last_four: const u8[:],
    holder: const u8[:],
    variant: WalletVariant,
    tint_hex: u32,
    expires: const u8[:],
    balance: f64,
    balance_label: const u8[:],
}

struct Pose {
    top: f32,
    scale: f32,
}

fn mix_pose(a: Pose, b: Pose, t: f32) -> Pose {
    Pose {
        top: a.top + (b.top - a.top) * t,
        scale: a.scale + (b.scale - a.scale) * t,
    }
}

fn card_pose(i: i64, position: f32, open: f32, fan: f32, h: f32, stage: f32, count: i64) -> Pose {
    let max_idx = max(0, count - 1) as f32;
    let clamped = kui_ui::clampf(position, 0.0, max_idx);
    let d = (i as f32) - clamped;
    let pocket = stage - 29.6;
    let front = Pose {
        top: h * (0.76 + CARD_FAN * 0.45 * fan),
        scale: 1.0,
    };
    let closed = if d >= 0.0 {
        Pose {
            top: front.top - h * (0.21 + 0.06 * fan) * d,
            scale: max(0.60, 1.0 - 0.05 * d),
        }
    } else {
        let depth = -d;
        mix_pose(
            front,
            Pose {
                top: pocket + 7.0 * max(0.0, depth - 1.0),
                scale: min(0.96, 0.90 + 0.02 * max(0.0, depth - 1.0)),
            },
            min(1.0, depth),
        )
    };
    let weight = max(0.0, 1.0 - abs(d));
    let tail_i = min(4, max(0, count - (i + 1))) as f32;
    let tail_s = min(3, max(0, count - (i + 1))) as f32;
    let tucked = Pose {
        top: pocket + tail_i * 6.0,
        scale: min(0.96, 0.90 + tail_s * 0.02),
    };
    let lifted = Pose {
        top: MARGIN,
        scale: OPEN_SCALE,
    };
    var pose = mix_pose(closed, mix_pose(tucked, lifted, weight), open);
    pose.top += (position - clamped) * max(40.0, pocket - front.top) * (1.0 - open);
    pose
}

fn card_data(ui: const kui_ui::Ui&, idx: i64) -> WalletStackCard {
    if idx == 0 {
        return WalletStackCard {
            id: "debit",
            issuer: "Fieldnote",
            product: kui::tr(ui, "Everyday debit", "日常借记卡"),
            last_four: "4821",
            holder: "Jordan Hayes",
            variant: WalletVariant.Metal,
            tint_hex: 0xd9dbdd,
            expires: "09/29",
            balance: 3248.60,
            balance_label: kui::tr(ui, "Available", "可用余额"),
        };
    }
    if idx == 1 {
        return WalletStackCard {
            id: "credit",
            issuer: "Meridian",
            product: kui::tr(ui, "Reserve credit", "储备信用卡"),
            last_four: "0917",
            holder: "Jordan Hayes",
            variant: WalletVariant.Black,
            tint_hex: 0x141a20,
            expires: "03/28",
            balance: 1286.44,
            balance_label: kui::tr(ui, "Spent in September", "9月消费"),
        };
    }
    if idx == 2 {
        return WalletStackCard {
            id: "travel",
            issuer: "Tidewater",
            product: kui::tr(ui, "Transit pass", "交通卡"),
            last_four: "3306",
            holder: "Jordan Hayes",
            variant: WalletVariant.Glass,
            tint_hex: 0x2c6a63,
            expires: "11/27",
            balance: 42.25,
            balance_label: kui::tr(ui, "Pass balance", "交通卡余额"),
        };
    }
    WalletStackCard {
        id: "coffee",
        issuer: "Common Ground",
        product: kui::tr(ui, "Coffee club", "咖啡会员卡"),
        last_four: "7730",
        holder: "Jordan Hayes",
        variant: WalletVariant.Color,
        tint_hex: 0x00503b,
        expires: "06/28",
        balance: 18.40,
        balance_label: kui::tr(ui, "Prepaid", "预付余额"),
    }
}

fn card_txn(ui: const kui_ui::Ui&, card_idx: i64, txn_idx: i64) -> WalletTransaction {
    if card_idx == 0 {
        if txn_idx == 0 {
            return WalletTransaction {
                merchant: "Ryan Mitchell",
                detail: kui::tr(ui, "Dinner split · Today", "餐费分摊 · 今天"),
                amount: 36.50,
                glyph: kui::Glyph.User,
                has_avatar: true,
                av_c0: 0xecee9a,
                av_c1: 0x309ba5,
            };
        }
        if txn_idx == 1 {
            return WalletTransaction {
                merchant: "Greenleaf Market",
                detail: kui::tr(ui, "Groceries · Yesterday", "杂货 · 昨天"),
                amount: -84.12,
                glyph: kui::Glyph.Bag,
                ..
            };
        }
        return WalletTransaction {
            merchant: "Brightline Studio",
            detail: kui::tr(ui, "Payroll · Sep 18", "工资 · 9月18日"),
            amount: 2860.00,
            glyph: kui::Glyph.Download,
            ..
        };
    }
    if card_idx == 1 {
        if txn_idx == 0 {
            return WalletTransaction {
                merchant: "Alder & Pine",
                detail: kui::tr(ui, "Dining · Sep 20", "餐饮 · 9月20日"),
                amount: -142.80,
                glyph: kui::Glyph.Bag,
                ..
            };
        }
        if txn_idx == 1 {
            return WalletTransaction {
                merchant: "Cascade Air",
                detail: kui::tr(ui, "Travel · Sep 17", "旅行 · 9月17日"),
                amount: -389.00,
                glyph: kui::Glyph.Plane,
                ..
            };
        }
        return WalletTransaction {
            merchant: "Emily Parker",
            detail: kui::tr(ui, "Concert tickets · Sep 16", "演出门票 · 9月16日"),
            amount: 64.00,
            glyph: kui::Glyph.User,
            has_avatar: true,
            av_c0: 0xb4e672,
            av_c1: 0xd13091,
        };
    }
    if card_idx == 2 {
        if txn_idx == 0 {
            return WalletTransaction {
                merchant: "Harbor line",
                detail: kui::tr(ui, "Ferry · Today, 7:52 AM", "渡轮 · 今天 07:52"),
                amount: -3.25,
                glyph: kui::Glyph.Globe,
                ..
            };
        }
        if txn_idx == 1 {
            return WalletTransaction {
                merchant: "Bike share",
                detail: kui::tr(ui, "22 min ride · Yesterday", "骑行 22 分钟 · 昨天"),
                amount: -2.50,
                glyph: kui::Glyph.Clock,
                ..
            };
        }
        return WalletTransaction {
            merchant: "Auto top up",
            detail: kui::tr(ui, "From Fieldnote · Sep 15", "来自 Fieldnote · 9月15日"),
            amount: 40.00,
            glyph: kui::Glyph.Plus,
            ..
        };
    }
    if txn_idx == 0 {
        return WalletTransaction {
            merchant: "Oat cortado",
            detail: kui::tr(ui, "Pearl Street · Today, 8:10 AM", "珍珠街 · 今天 08:10"),
            amount: -4.60,
            glyph: kui::Glyph.Bag,
            ..
        };
    }
    if txn_idx == 1 {
        return WalletTransaction {
            merchant: "Morning bun",
            detail: kui::tr(ui, "Pearl Street · Yesterday", "珍珠街 · 昨天"),
            amount: -3.90,
            glyph: kui::Glyph.Bag,
            ..
        };
    }
    WalletTransaction {
        merchant: "Reload",
        detail: kui::tr(ui, "From Fieldnote · Sep 14", "来自 Fieldnote · 9月14日"),
        amount: 25.00,
        glyph: kui::Glyph.Plus,
        ..
    }
}

fn format_usd(val: f64, show_plus: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if val < 0.0 {
        out.append("−");
    } else if show_plus && val > 0.0 {
        out.push('+');
    }
    out.push('$');
    let cents = round(abs(val) * 100.0) as i64;
    let whole = cents / 100;
    let frac = cents % 100;
    var wbuf: u8[>..] = [];
    format(wbuf, whole);
    for i in 0..wbuf.len {
        if i > 0 && ((wbuf.len - i) % 3) == 0 { out.push(','); }
        out.push(wbuf[i]);
    }
    out.push('.');
    if frac < 10 { out.push('0'); }
    format(out, frac);
    out
}

// Procedural metallic/obsidian/glass/emerald card texture + EMV chip + contactless arcs + orbit mark.
fn render_card_art(ui: kui_ui::Ui&, card: WalletStackCard, w_px: f32, h_px: f32, radius: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let s = w_px / CARD_BASE_W;
    let gold = card.variant == WalletVariant.Metal;
    let ink = kui_ui::rgb(if gold { 0x202224 } else { 0xe9f3f3 });

    // Surface finish texture bands
    match card.variant {
        Metal => {
            // Brushed metallic conical sheen across silver surface
            let strips = 12;
            for i in 0..strips {
                let t0 = (i as f32) / strips;
                let sheen = 0.5 + 0.5 * cos(t0 * 5.2 + 0.68);
                let col = kui_ui::mix_color(kui_ui::rgb(0xd4d6d9), kui_ui::rgb(0xf2f4f7), sheen);
                pb.reset();
                pb.add_rect(t0 * w_px, 0.0, w_px / strips + 1.0, h_px);
                pb.fill_into(dl, col);
            }
        },
        Black => {
            // Obsidian dark surface with subtle concentric contour ridges
            pb.reset();
            pb.add_rect(0.0, 0.0, w_px, h_px);
            pb.fill_into(dl, kui_ui::rgb(0x141a20));
            for ri in 1..8 {
                let rad = (ri as f32) * 26.0 * s;
                pb.reset();
                pb.add_circle(w_px * 0.72, h_px * 0.57, rad, 32);
                pb.stroke_into(dl, 1.0 * s, kui_ui::rgb(0x2a3642).opacity(0.45), true);
            }
        },
        Glass => {
            // Frosted translucent teal glass sheen
            pb.reset();
            pb.add_rect(0.0, 0.0, w_px, h_px);
            pb.fill_into(dl, kui_ui::rgb(0x285e58).opacity(0.92));
            pb.reset();
            pb.move_to(kgpui::Point { x: 0.0, y: 0.0 });
            pb.line_to(kgpui::Point { x: w_px * 0.72, y: 0.0 });
            pb.line_to(kgpui::Point { x: 0.0, y: h_px * 0.85 });
            pb.close();
            pb.fill_into(dl, kui_ui::rgb(0x6ec3ba).opacity(0.24));
        },
        Color => {
            pb.reset();
            pb.add_rect(0.0, 0.0, w_px, h_px);
            pb.fill_into(dl, kui_ui::rgb(card.tint_hex));
            pb.reset();
            pb.move_to(kgpui::Point { x: 0.0, y: 0.0 });
            pb.line_to(kgpui::Point { x: w_px * 0.85, y: 0.0 });
            pb.line_to(kgpui::Point { x: 0.0, y: h_px * 0.72 });
            pb.close();
            pb.fill_into(dl, kui_ui::rgb(0xe7fff3).opacity(0.14));
        },
    }

    // EMV chip (gold on Metal, silver on dark cards)
    let chip_start = kui_ui::rgb(if gold { 0xf8eac3 } else { 0xf4f6f9 });
    let chip_end = kui_ui::rgb(if gold { 0xab7940 } else { 0x8c949b });
    let chip_edge = kui_ui::rgb(if gold { 0x876037 } else { 0x69737e });
    pb.reset();
    pb.add_rounded_rect(25.2 * s, 63.6 * s, 40.2 * s, 30.6 * s, 5.0 * s, 5.0 * s);
    pb.fill_into(dl, kui_ui::mix_color(chip_start, chip_end, 0.35));
    pb.stroke_into(dl, max(0.6, 0.65 * s), chip_edge, true);

    pb.reset();
    pb.add_rounded_rect(38.0 * s, 69.0 * s, 13.6 * s, 19.8 * s, 2.5 * s, 2.5 * s);
    pb.fill_into(dl, kui_ui::mix_color(chip_start, chip_end, 0.58));

    let trace_col = chip_edge.opacity(0.70);
    let tw = max(0.6, 0.65 * s);
    pb.reset();
    pb.move_to(kgpui::Point { x: 25.4 * s, y: 72.8 * s }); pb.line_to(kgpui::Point { x: 35.0 * s, y: 72.8 * s }); pb.line_to(kgpui::Point { x: 38.2 * s, y: 76.4 * s });
    pb.move_to(kgpui::Point { x: 25.4 * s, y: 85.4 * s }); pb.line_to(kgpui::Point { x: 35.0 * s, y: 85.4 * s }); pb.line_to(kgpui::Point { x: 38.2 * s, y: 81.8 * s });
    pb.move_to(kgpui::Point { x: 65.1 * s, y: 72.8 * s }); pb.line_to(kgpui::Point { x: 54.7 * s, y: 72.8 * s }); pb.line_to(kgpui::Point { x: 51.5 * s, y: 76.4 * s });
    pb.move_to(kgpui::Point { x: 65.1 * s, y: 85.4 * s }); pb.line_to(kgpui::Point { x: 54.7 * s, y: 85.4 * s }); pb.line_to(kgpui::Point { x: 51.5 * s, y: 81.8 * s });
    pb.move_to(kgpui::Point { x: 44.8 * s, y: 64.0 * s }); pb.line_to(kgpui::Point { x: 44.8 * s, y: 69.0 * s });
    pb.move_to(kgpui::Point { x: 44.8 * s, y: 89.0 * s }); pb.line_to(kgpui::Point { x: 44.8 * s, y: 93.8 * s });
    pb.stroke_into(dl, tw, trace_col, true);

    // Contactless wave arcs next to chip
    let radii: f32[4] = [3.0, 6.0, 9.0, 12.0];
    for r in radii {
        pb.reset();
        pb.add_arc(78.0 * s, 79.0 * s, r * s, -0.63, 0.63, 10);
        pb.stroke_into(dl, max(0.8, 1.05 * s), ink.opacity(0.70), true);
    }

    // 3 groups of 4 masked card number dots
    for g in 0..3 {
        for d in 0..4 {
            let dx = (21.8 + (g as f32) * 24.0 + (d as f32) * 3.55) * s;
            pb.reset();
            pb.add_circle(dx + 1.3 * s, 120.0 * s, 1.3 * s, 8);
            pb.fill_into(dl, ink.opacity(0.83));
        }
    }

    // Fictional "orbit" network ring glyph
    pb.reset();
    pb.add_arc(241.0 * s, 159.5 * s, 5.2 * s, -0.7, 4.7, 14);
    pb.stroke_into(dl, max(1.4, 1.9 * s), ink, true);

    // Subtle specular top highlight border
    pb.reset();
    pb.add_rounded_rect(0.5, 0.5, max(1.0, w_px - 1.0), max(1.0, h_px - 1.0), radius, radius);
    pb.stroke_into(dl, 1.0, kgpui::white().opacity(if gold { 0.30 } else { 0.16 }), true);

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

struct State {
    id_str: const u8[:],
    front: i64 = 0,
    opened: bool = false,
    position: kui_ui::Slide = kui_ui::Slide {},
    open_slide: kui_ui::Slide = kui_ui::Slide {},
    fan: kui_ui::Slide = kui_ui::Slide {},
    amount_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    detail_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

fn new(id: const u8[:] = "wallet-demo") -> State {
    State {
        id_str: id,
        front: 0,
        opened: false,
        position: kui_ui::slide_new(0.0),
        open_slide: kui_ui::slide_new(0.0),
        fan: kui_ui::slide_snappy(0.0),
        amount_clock: kui_ui::phase_clock_new(),
        detail_clock: kui_ui::phase_clock_new(),
    }
}

fn select_card(st: State&, idx: i64, open_next: bool, reduced: bool, ui: kui_ui::Ui&) {
    let clamped = if idx < 0 { 0 } else if idx > 3 { 3 } else { idx };
    let moved = clamped != st.front;
    let changed = open_next != st.opened;
    st.front = clamped;
    st.opened = open_next;
    st.position.duration(clamped as f32, 0.40, reduced);
    st.open_slide.duration(if open_next { 1.0 } else { 0.0 }, 0.40, reduced);
    if open_next && (moved || changed) {
        st.amount_clock.restart(reduced);
        st.detail_clock.restart(reduced);
    }
    ui.request_animation_frame();
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let stage_eid = kui_ui::eid_child(base, "wallet-stage");
    let back_eid = kui_ui::eid_child(base, "wallet-back");

    // Back ("All cards") button click
    if st.opened && (ui.was_clicked(back_eid) || ui.key_pressed_named("escape")) {
        st.select_card(st.front, false, ui.reduced_motion, ui);
    }

    // Keyboard navigation between cards
    if ui.key_pressed_named("right") || ui.key_pressed_named("down") {
        st.select_card(min(3, st.front + 1), st.opened, ui.reduced_motion, ui);
    } else if ui.key_pressed_named("left") || ui.key_pressed_named("up") {
        st.select_card(max(0, st.front - 1), st.opened, ui.reduced_motion, ui);
    }

    // Card clicks (pull forward & open, or collapse if front is already open)
    for ci in 0..4 {
        let ceid = kui_ui::eid_index(kui_ui::eid_child(base, "wallet-card"), ci);
        if ui.was_clicked(ceid) {
            let next_open = !st.opened || ci != st.front;
            st.select_card(ci, next_open, ui.reduced_motion, ui);
        }
    }

    // Hover fanning when closed
    let sb = ui.bounds_of(stage_eid);
    let over_stage = sb.size.width > 1.0 && sb.size.height > 1.0
        && ui.mouse_pos.x >= sb.origin.x && ui.mouse_pos.x <= sb.origin.x + sb.size.width
        && ui.mouse_pos.y >= sb.origin.y && ui.mouse_pos.y <= sb.origin.y + sb.size.height;
    st.fan.duration(if over_stage && !st.opened { 1.0 } else { 0.0 }, 0.32, ui.reduced_motion);

    let pos_val, pos_act = st.position.value(ui.reduced_motion);
    let open_raw, open_act = st.open_slide.value(ui.reduced_motion);
    let fan_raw, fan_act = st.fan.value(ui.reduced_motion);
    let amt_age, amt_act = st.amount_clock.time(0.53, ui.reduced_motion);
    let det_age, det_act = st.detail_clock.time(0.52, ui.reduced_motion);
    if pos_act || open_act || fan_act || amt_act || det_act { ui.request_animation_frame(); }

    let open_t = kui_ui::clamp01(open_raw);
    let fan_t = kui_ui::clamp01(fan_raw);
    let width = min(CARD_BASE_W, max(260.0, ui.viewport_w - 40.0));
    let card_h = width * CARD_ASPECT;
    let stage_h = card_h + 216.0;

    // Header row: "Jordan’s cards" + counter or "All cards" back pill
    let title_str = kui::tr(ui, "Jordan’s cards", "乔丹的钱包");
    var header = kui_ui::div(ui)
        .w(width)
        .h(32.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, title_str)
                .text_size(15.0)
                .font_medium()
                .text_color(p.ink)
                .flex_1()
                .min_w_0()
                .truncate(),
        );

    if st.opened {
        let all_lbl = kui::tr(ui, "All cards", "所有卡片");
        header = header.child(
            kui_ui::div(ui)
                .id_u64(back_eid)
                .role(kgpui::Role.Button)
                .aria_label(all_lbl)
                .tab_index(0)
                .flex_none()
                .h(28.0)
                .px_pad(10.0)
                .gap(4.0)
                .rounded_full()
                .bg(p.panel)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "←").text_size(12.0).text_color(p.secondary))
                .child(
                    kui_ui::text_el(ui, all_lbl)
                        .text_size(12.0)
                        .whitespace_nowrap()
                        .text_color(p.ink),
                ),
        );
    } else {
        let ctr: u8[>..] = if ui.chinese {
            str(st.front + 1, " / 4")
        } else {
            str(st.front + 1, " of 4")
        };
        header = header.child(
            kui_ui::text_el(ui, ctr)
                .flex_none()
                .text_size(12.0)
                .whitespace_nowrap()
                .text_color(p.faint),
        );
    }

    // Stage containing activity sheet + 4 layered cards drawn back-to-front (3 down to 0)
    var stage = kui_ui::div(ui)
        .id_u64(stage_eid)
        .relative()
        .w(width)
        .h(stage_h)
        .overflow_hidden();

    let approach = abs((st.front as f32) - pos_val);
    let reveal = kui_ui::ease(kui_ui::clamp01((open_t - 0.65) / 0.35))
        * (1.0 - kui_ui::ease(kui_ui::clamp01((approach - 0.04) / 0.40)));

    if st.opened || reveal > 0.01 {
        let active_card = card_data(ui, st.front);
        let bal_frac = kui_ui::ease(kui_ui::clamp01((amt_age - 0.12) / 0.38));
        let shown_bal = format_usd(active_card.balance * (bal_frac as f64), false);

        var act_col = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "wallet-activity"))
            .role(kgpui::Role.Region)
            .aria_label(kui::tr(ui, "Recent activity", "近期交易"))
            .absolute()
            .top(22.0 + card_h * OPEN_SCALE + (1.0 - reveal) * 9.0)
            .left(0.0)
            .right(0.0)
            .opacity(reveal)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .h(26.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::text_el(ui, active_card.balance_label)
                            .text_size(13.0)
                            .text_color(p.secondary)
                            .flex_1()
                            .min_w_0()
                            .truncate(),
                    )
                    .child(
                        kui_ui::text_el(ui, shown_bal)
                            .flex_none()
                            .text_size(19.0)
                            .font_medium()
                            .whitespace_nowrap()
                            .text_color(p.ink),
                    ),
            );

        var tx_list = kui_ui::div(ui)
            .mt(4.0)
            .pt(8.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(2.0);

        for ti in 0..3 {
            let tx = card_txn(ui, st.front, ti);
            let tp = kui_ui::ease(kui_ui::clamp01((det_age - 0.14 - (ti as f32) * 0.055) / 0.22));
            let av_el = if tx.has_avatar {
                kui_ui::div(ui)
                    .size(30.0)
                    .flex_none()
                    .rounded_full()
                    .bg_gradient(kui_ui::rgb(tx.av_c0), kui_ui::rgb(tx.av_c1), 0.78)
            } else {
                kui_ui::div(ui)
                    .size(30.0)
                    .flex_none()
                    .rounded_full()
                    .bg(p.tray)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::glyph_icon(ui, tx.glyph, 14.0, p.secondary))
            };
            let amt_str = format_usd(tx.amount, true);
            tx_list = tx_list.child(
                kui_ui::div(ui)
                    .relative()
                    .top((1.0 - tp) * 7.0)
                    .opacity(tp)
                    .h(40.0)
                    .flex_row()
                    .items_center()
                    .gap(9.0)
                    .child(av_el)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .gap(1.0)
                            .child(
                                kui_ui::text_el(ui, tx.merchant)
                                    .text_size(13.0)
                                    .line_height(16.0)
                                    .text_color(p.ink)
                                    .truncate(),
                            )
                            .child(
                                kui_ui::text_el(ui, tx.detail)
                                    .text_size(11.0)
                                    .line_height(14.0)
                                    .text_color(p.faint)
                                    .truncate(),
                            ),
                    )
                    .child(
                        kui_ui::text_el(ui, amt_str)
                            .flex_none()
                            .text_size(13.0)
                            .font_medium()
                            .whitespace_nowrap()
                            .text_color(if tx.amount > 0.0 { p.success } else { p.ink }),
                    ),
            );
        }
        act_col = act_col.child(tx_list);
        stage = stage.child(act_col);
    }

    // Draw cards back-to-front (i = 3, 2, 1, 0)
    let expiry_lbl = kui::tr(ui, "Valid thru", "有效期");
    for rev in 0..4 {
        let i = 3 - rev;
        let card = card_data(ui, i);
        let ceid = kui_ui::eid_index(kui_ui::eid_child(base, "wallet-card"), i);
        let is_front = st.front == i;
        let hovered = ui.is_hovered(ceid);
        let lift: f32 = if hovered && !st.opened { 1.0 } else { 0.0 };

        var pose = card_pose(i, pos_val, open_t, fan_t, card_h, stage_h, 4);
        pose.top -= 8.0 * lift * (1.0 - open_t);
        let cw = width * pose.scale;
        let ch = card_h * pose.scale;
        let s = cw / CARD_BASE_W;
        let gold = card.variant == WalletVariant.Metal;
        let ink = kui_ui::rgb(if gold { 0x202224 } else { 0xe9f3f3 });
        let r_card = radius * min(1.0, s * 1.06);

        var card_el = kui_ui::div(ui)
            .id_u64(ceid)
            .role(kgpui::Role.Button)
            .aria_label(card.issuer)
            .expanded(st.opened && is_front)
            .tab_index(if is_front { 0 } else { -1 })
            .absolute()
            .left((width - cw) * 0.5)
            .top(pose.top)
            .w(cw)
            .h(ch)
            .rounded(r_card)
            .overflow_hidden()
            .shadow_md()
            .cursor_pointer()
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .child(render_card_art(ui, card, cw, ch, r_card)),
            );

        // Issuer & product header inside card (visible in each card's distinct top peek band when stacked, or on the lifted active card)
        if is_front || !st.opened {
            card_el = card_el.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(18.0 * s)
                    .right(18.0 * s)
                    .top(12.0 * s)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(6.0)
                    .child(
                        kui_ui::text_el(ui, card.issuer)
                            .text_size(15.0 * s)
                            .line_height(18.0 * s)
                            .font_medium()
                            .whitespace_nowrap()
                            .text_color(ink),
                    )
                    .child(
                        kui_ui::text_el(ui, card.product)
                            .text_size(9.8 * s)
                            .line_height(14.0 * s)
                            .whitespace_nowrap()
                            .text_color(ink.opacity(0.74)),
                    ),
            );
        }

        // Full interior card details rendered on the front/active card (preventing covered back-card text collisions)
        if is_front {
            card_el = card_el
                // Last-four digits beside the 3 dot groups
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(93.0 * s)
                        .top(109.0 * s)
                        .child(
                            kui_ui::text_el(ui, card.last_four)
                                .text_size(15.5 * s)
                                .font_medium()
                                .whitespace_nowrap()
                                .text_color(ink),
                        ),
                )
                // Bottom row: holder, Valid thru + expiry, and "orbit" network label
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(18.0 * s)
                        .right(16.0 * s)
                        .bottom(14.0 * s)
                        .flex_row()
                        .items_end()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::text_el(ui, card.holder)
                                .text_size(10.4 * s)
                                .whitespace_nowrap()
                                .text_color(ink),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(1.0)
                                .child(
                                    kui_ui::text_el(ui, expiry_lbl)
                                        .text_size(6.8 * s)
                                        .whitespace_nowrap()
                                        .text_color(ink.opacity(0.66)),
                                )
                                .child(
                                    kui_ui::text_el(ui, card.expires)
                                        .text_size(10.2 * s)
                                        .font_medium()
                                        .whitespace_nowrap()
                                        .text_color(ink),
                                ),
                        )
                        .child(
                            kui_ui::text_el(ui, "orbit")
                                .text_size(11.8 * s)
                                .font_medium()
                                .whitespace_nowrap()
                                .text_color(ink),
                        ),
                );
        }

        stage = stage.child(card_el);
    }

    kui_ui::div(ui)
        .flex_col()
        .items_center()
        .gap(8.0)
        .child(header)
        .child(stage)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:wallet_stack");
    let sid_f = kui_ui::eid_hash("demo:wallet_stack:fan");
    var st = new("wallet-demo");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.front = r.int_val & 3;
            st.opened = r.bool_val;
            st.position = r.primary_slide;
            st.open_slide = r.secondary_slide;
            st.amount_clock = r.clock;
            st.detail_clock = r.clock2;
        }
    }
    {
        let rf .= ui.state_of(sid_f);
        if rf.initialized {
            st.fan = rf.primary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = st.front & 3;
        r.bool_val = st.opened;
        r.primary_slide = st.position;
        r.secondary_slide = st.open_slide;
        r.clock = st.amount_clock;
        r.clock2 = st.detail_clock;
    }
    {
        let rf .= ui.state_of(sid_f);
        rf.initialized = true;
        rf.primary_slide = st.fan;
    }
    el
}
