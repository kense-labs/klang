// OnboardingReadyScreen — Step 4 of 4 completion summary with 4-row verifiable checklist,
// expandable details, starter prompt switcher, embed/share actions, and Live dashboard preview.
// Faithful pure-K source-to-source port of KUI registry/src/components/onboarding_ready.rs.

namespace kui_onboarding_ready;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;

let LUMEN_MARK_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"11\" height=\"11\" rx=\"2.6\" fill=\"currentColor\"></rect><path d=\"M16.5 9H18.4C19.8359 9 21 10.1641 21 11.6V18.4C21 19.8359 19.8359 21 18.4 21H11.6C10.1641 21 9 19.8359 9 18.4V16.5H14C15.3807 16.5 16.5 15.3807 16.5 14V9Z\" fill=\"currentColor\"></path>";
let LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";
let HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

let CHART_BAR_PCTS: f32[28] = [
    0.36, 0.45, 0.40, 0.54, 0.49, 0.63, 0.56, 0.47, 0.67, 0.74, 0.65, 0.78, 0.72, 0.58,
    0.67, 0.80, 0.87, 0.78, 0.69, 0.83, 0.92, 0.85, 0.76, 0.89, 0.96, 0.87, 1.00, 0.94,
];

enum OnboardingEditStep {
    Website,
    Brand,
    Tone,
}

enum StarterPromptKind {
    Support,
    Pricing,
    Docs,
}

struct ObwTokens {
    bg: kgpui::Hsla,
    ink: kgpui::Hsla,
    muted: kgpui::Hsla,
    faint: kgpui::Hsla,
    line: kgpui::Hsla,
    line_firm: kgpui::Hsla,
    card: kgpui::Hsla,
    sk: kgpui::Hsla,
    side: kgpui::Hsla,
    page: kgpui::Hsla,
    dark_fill: kgpui::Hsla,
    on_dark: kgpui::Hsla,
    blue: kgpui::Hsla,
    green_dot: kgpui::Hsla,
    green_soft: kgpui::Hsla,
    green_ink: kgpui::Hsla,
    mark: kgpui::Hsla,
}

fn resolve_tokens(dark: bool) -> ObwTokens {
    let pro = kui::pro_palette();
    if dark {
        return ObwTokens {
            bg: kui_ui::rgb(0x0f0f10),
            ink: kgpui::hsla(0.0, 0.0, 1.0, 0.92),
            muted: kgpui::hsla(0.0, 0.0, 1.0, 0.60),
            faint: kgpui::hsla(0.0, 0.0, 1.0, 0.42),
            line: kgpui::hsla(0.0, 0.0, 1.0, 0.07),
            line_firm: kgpui::hsla(0.0, 0.0, 1.0, 0.18),
            card: kui_ui::rgb(0x18181a),
            sk: kgpui::hsla(0.0, 0.0, 1.0, 0.06),
            side: kgpui::hsla(0.0, 0.0, 1.0, 0.016),
            page: kui_ui::rgb(0x0e0e10),
            dark_fill: kgpui::hsla(0.0, 0.0, 1.0, 0.92),
            on_dark: kui_ui::rgb(0x111111),
            blue: pro.blue,
            green_dot: kui_ui::rgb(0x5fc88a),
            green_soft: kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.14),
            green_ink: kui_ui::rgb(0x7dcf9f),
            mark: kui_ui::rgba(0x4d8dffda),
        };
    }
    ObwTokens {
        bg: kui_ui::rgb(0xffffff),
        ink: kgpui::hsla(0.0, 0.0, 0.0, 0.88),
        muted: kgpui::hsla(0.0, 0.0, 0.0, 0.61),
        faint: kgpui::hsla(0.0, 0.0, 0.0, 0.45),
        line: kgpui::hsla(0.0, 0.0, 0.0, 0.06),
        line_firm: kgpui::hsla(0.0, 0.0, 0.0, 0.14),
        card: kui_ui::rgb(0xffffff),
        sk: kgpui::hsla(0.0, 0.0, 0.0, 0.05),
        side: kgpui::hsla(0.0, 0.0, 0.0, 0.018),
        page: kui_ui::rgb(0xf8f8f8),
        dark_fill: kgpui::hsla(0.0, 0.0, 0.0, 0.88),
        on_dark: kui_ui::rgb(0xfcfcfc),
        blue: pro.blue,
        green_dot: kui_ui::rgb(0x5fc88a),
        green_soft: kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.14),
        green_ink: kui_ui::rgb(0x1e8a4f),
        mark: kui_ui::rgba(0x0060e2c7),
    }
}

struct State {
    id_str: const u8[:],
    verified_mask: i64 = 15,  // bits 0..3 (all 4 verified by default)
    expanded_row: i64 = -1,   // -1 none, 0..3 expanded summary row
    starter_prompt: i64 = 0,  // 0=Support, 1=Pricing, 2=Docs
    preview_tab: i64 = 0,     // 0=Overview, 1=Conversations, 2=Knowledge, 3=Settings
    toast_kind: i64 = 0,      // 0=none, 1=open dash, 2=copy embed, 3=share link, 4=edit, 5=back/logout/legal
    toast_ts: f32 = 0.0,
}

fn new(id_name: const u8[:] = "onboarding-ready") -> State {
    State {
        id_str: id_name,
        verified_mask: 15,
        expanded_row: -1,
        starter_prompt: 0,
        preview_tab: 0,
        toast_kind: 0,
        toast_ts: 0.0,
    }
}

fn starter_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Support", "客服"); }
    if idx == 1 { return kui::tr(ui, "Pricing", "定价"); }
    kui::tr(ui, "Docs", "文档")
}

fn starter_desc(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Greets visitors and resolves account & billing questions.", "主动问候访客并解答账户与账单咨询。"); }
    if idx == 1 { return kui::tr(ui, "Compares subscription tiers, seat bands, and proration.", "对比订阅套餐、席位档位及按比例计费规则。"); }
    kui::tr(ui, "Guides builders to quickstarts, SDKs, and API references.", "引导开发者快速定位入门指南、SDK 与 API 文档。")
}

fn starter_greeting(idx: i64) -> const u8[:] {
    if idx == 0 { return "Hi, I'm Northwind Assistant – ask me anything about our products, plans or your account."; }
    if idx == 1 { return "Welcome! I'm Northwind Assistant – compare plans, seats, or ask for an enterprise quote."; }
    "Hey! I'm Northwind Assistant – tell me what you're building and I'll link the exact docs."
}

fn verified_count(mask: i64) -> i64 {
    var c: i64 = 0;
    for i in 0..4 {
        if ((mask >> (i as u32)) & 1) != 0 { c += 1; }
    }
    c
}

fn sk_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(4.0).bg(bg)
}

fn sk_sq(ui: kui_ui::Ui&, side: f32, rad: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(side).h(side).flex_none().rounded(rad).bg(bg)
}

fn obw_agent_mark(ui: kui_ui::Ui&, seed: const u8[:], color: kgpui::Hsla) -> kui_ui::El {
    let cells = kui::agent_pixel_cells(seed);
    var grid = kui_ui::div(ui).w(16.0).h(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        var row_el = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let on = cells[r * 3 + c];
            row_el = row_el.child(
                kui_ui::div(ui).w(3.0).h(3.0).rounded(0.75).bg(if on { color } else { kgpui::transparent_black() })
            );
        }
        grid = grid.child(row_el);
    }
    grid
}

fn render_summary_row(
    st: State&,
    ui: kui_ui::Ui&,
    row_idx: i64,
    dt_label: const u8[:],
    dd_content: kui_ui::El,
    detail_content: kui_ui::El,
    now_s: f32,
    pal: ObwTokens
) -> kui_ui::El {
    let bit: i64 = 1 << (row_idx as u32);
    let checked = (st.verified_mask & bit) != 0;
    let is_open = st.expanded_row == row_idx;

    let chk_id = kui_ui::eid_hash(str(st.id_str, "-ready-chk-", row_idx));
    if ui.was_clicked(chk_id) {
        st.verified_mask = st.verified_mask ^ bit;
    }

    let exp_id = kui_ui::eid_hash(str(st.id_str, "-ready-exp-", row_idx));
    let exp_hov = ui.is_hovered(exp_id);
    if ui.was_clicked(exp_id) {
        st.expanded_row = if is_open { -1 } else { row_idx };
    }

    let edit_id = kui_ui::eid_hash(str(st.id_str, "-ready-edit-", row_idx));
    let edit_hov = ui.is_hovered(edit_id);
    if ui.was_clicked(edit_id) {
        st.toast_kind = 4;
        st.toast_ts = now_s;
    }

    var chk_box = kui_ui::div(ui)
        .id_u64(chk_id).w(15.0).h(15.0).flex_none().rounded(4.0)
        .border_1().border_color(if checked { pal.green_dot } else { pal.line_firm })
        .bg(if checked { pal.green_dot } else { kgpui::transparent_black() })
        .cursor_pointer().flex_row().items_center().justify_center();
    if checked {
        chk_box = chk_box.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, kui_ui::rgb(0xffffff)));
    }

    var wrap = kui_ui::div(ui)
        .w_full().rounded(8.0)
        .bg(if is_open { pal.side } else { kgpui::transparent_black() })
        .flex_col()
        .child(
            kui_ui::div(ui).w_full().min_h(34.0).px_pad(4.0).flex_row().items_center().gap(8.0)
                .child(chk_box)
                .child(
                    kui_ui::div(ui)
                        .id_u64(exp_id).flex_1().min_w_0().py_pad(4.0).rounded(6.0)
                        .bg(if exp_hov { pal.side } else { kgpui::transparent_black() })
                        .cursor_pointer().flex_row().items_center().gap(10.0)
                        .child(kui_ui::div(ui).w(92.0).flex_none().child(kui_ui::text_el(ui, dt_label).text_size(12.5).text_color(pal.faint).whitespace_nowrap()))
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(dd_content))
                        .child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, pal.faint))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(edit_id).h(26.0).px_pad(8.0).flex_none().rounded(6.0)
                        .bg(if edit_hov { pal.line } else { kgpui::transparent_black() })
                        .cursor_pointer().flex_row().items_center().justify_center().whitespace_nowrap()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Edit", "编辑")).text_size(12.5).font_medium().text_color(if edit_hov { pal.ink } else { pal.faint }))
                )
        );

    if is_open {
        wrap = wrap.child(
            kui_ui::div(ui).w_full().pt(4.0).pb(8.0).pl(24.0).pr(8.0)
                .child(detail_content)
        );
    }
    wrap
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let pal = resolve_tokens(ui.dark_mode);
    let now_s = kui_ui::now_secs() as f32;
    let is_zh = kui::tr(ui, "en", "zh") == "zh";

    let container_w = ui.viewport_w;
    let narrow = container_w < 740.0;
    let compact_side = container_w <= 1060.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if narrow { 20.0 } else if container_w < 980.0 { 24.0 } else { 40.0 };

    // ---- Top 56px Bar ----
    let back_id = kui_ui::eid_hash(str(st.id_str, "-back"));
    let back_hov = ui.is_hovered(back_id);
    if ui.was_clicked(back_id) { st.toast_kind = 5; st.toast_ts = now_s; }

    let logout_id = kui_ui::eid_hash(str(st.id_str, "-logout"));
    let logout_hov = ui.is_hovered(logout_id);
    if ui.was_clicked(logout_id) { st.toast_kind = 5; st.toast_ts = now_s; }

    var top_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !narrow {
        top_right = top_right.child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0).whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Logged in as", "当前登录")).text_size(12.0).line_height(16.0).text_color(pal.faint))
                .child(kui_ui::text_el(ui, "alex@northwind.com").text_size(12.0).line_height(16.0).text_color(pal.muted))
        );
    }
    top_right = top_right.child(
        kui_ui::div(ui)
            .id_u64(logout_id).h(28.0).pl(8.0).pr(10.0).rounded(6.0)
            .bg(pal.card).border_1().border_color(if logout_hov { pal.line_firm } else { pal.line })
            .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
            .child(kui::pro_svg(ui, LOGOUT_SVG, 14.0, 24.0, pal.faint))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Log out", "退出登录")).text_size(13.0).font_medium().text_color(pal.ink))
    );

    let top_bar = kui_ui::div(ui)
        .w_full().h(56.0).flex_none().pl(if narrow { 16.0 } else { 24.0 }).pr(if narrow { 16.0 } else { 20.0 })
        .flex_row().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(12.0)
                .child(kui::pro_svg(ui, LUMEN_MARK_SVG, 20.0, 24.0, pal.dark_fill))
                .child(
                    kui_ui::div(ui)
                        .id_u64(back_id).h(28.0).pl(8.0).pr(10.0).rounded(6.0)
                        .bg(pal.card).border_1().border_color(if back_hov { pal.line_firm } else { pal.line })
                        .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowLeft, 14.0, pal.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Back", "返回")).text_size(13.0).font_medium().text_color(pal.ink))
                )
        )
        .child(top_right);

    // ---- Bottom 48px Footer ----
    let terms_id = kui_ui::eid_hash(str(st.id_str, "-terms"));
    let priv_id = kui_ui::eid_hash(str(st.id_str, "-privacy"));
    let t_hov = ui.is_hovered(terms_id);
    let p_hov = ui.is_hovered(priv_id);
    if ui.was_clicked(terms_id) || ui.was_clicked(priv_id) { st.toast_kind = 5; st.toast_ts = now_s; }

    let footer = kui_ui::div(ui)
        .w_full().h(48.0).flex_none().px_pad(if narrow { 20.0 } else { 24.0 })
        .flex_row().items_center().gap(16.0).whitespace_nowrap()
        .child(kui_ui::text_el(ui, "© 2026 Lumen").text_size(12.0).line_height(16.0).text_color(pal.faint))
        .child(kui_ui::div(ui).id_u64(terms_id).cursor_pointer().child(kui_ui::text_el(ui, kui::tr(ui, "Terms", "条款")).text_size(12.0).text_color(if t_hov { pal.muted } else { pal.faint })))
        .child(kui_ui::div(ui).id_u64(priv_id).cursor_pointer().child(kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私")).text_size(12.0).text_color(if p_hov { pal.muted } else { pal.faint })));

    // ---- Left Summary Column ----
    var steps_bar = kui_ui::div(ui).mb(16.0).flex_row().items_center().gap(4.0);
    for _ in 0..4 {
        steps_bar = steps_bar.child(kui_ui::div(ui).w(16.0).h(3.0).rounded(2.0).bg(pal.dark_fill));
    }

    let ver_n = verified_count(st.verified_mask);
    let ready_ratio = ver_n / 4.0;
    let ver_lbl_el = if is_zh {
        kui_ui::text_el(ui, str(ver_n, " / 4 项已确认")).text_size(12.0).text_color(pal.muted)
    } else {
        kui_ui::text_el(ui, str(ver_n, " of 4 verified")).text_size(12.0).text_color(pal.muted)
    };
    let readiness_meter = kui_ui::div(ui).w_full().flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Launch checklist", "上线检查清单")).text_size(12.0).font_medium().text_color(pal.ink))
                .child(ver_lbl_el)
        )
        .child(kui::pro_spring_bar(ui, ready_ratio, pal.green_dot, 4.0));

    // Row 1..4 summary items
    let row_1 = render_summary_row(
        st, ui, 0,
        kui::tr(ui, "Learns from", "知识来源"),
        kui_ui::text_el(ui, "northwind.com").text_size(12.5).font_medium().text_color(pal.ink).truncate(),
        kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0)
            .child(
                kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(pal.card).border_1().border_color(pal.line)
                    .flex_row().items_center().gap(5.0).whitespace_nowrap()
                    .child(kui_ui::div(ui).w(5.0).h(5.0).rounded_full().bg(pal.green_dot))
                    .child(kui_ui::text_el(ui, "northwind.com").text_size(11.5).text_color(pal.ink))
            ),
        now_s, pal
    );

    let row_2 = render_summary_row(
        st, ui, 1,
        kui::tr(ui, "Name", "名称"),
        kui_ui::div(ui).flex_row().items_center().gap(8.0)
            .child(obw_agent_mark(ui, "Northwind Assistant", pal.mark))
            .child(kui_ui::text_el(ui, "Northwind Assistant").text_size(12.5).font_medium().text_color(pal.ink).truncate()),
        kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0)
            .child(kui_ui::text_el(ui, str(kui::tr(ui, "Brand", "品牌主名"), ": Northwind")).text_size(12.0).text_color(pal.muted))
            .child(
                kui_ui::div(ui).px_pad(6.0).py_pad(1.0).rounded(4.0).bg(pal.blue.opacity(0.10)).whitespace_nowrap()
                    .child(kui_ui::text_el(ui, "Northwind Co.").text_size(11.0).font_medium().text_color(pal.blue))
            ),
        now_s, pal
    );

    let row_3 = render_summary_row(
        st, ui, 2,
        kui::tr(ui, "Voice", "语气与长度"),
        kui_ui::text_el(ui, kui::tr(ui, "Neutral, balanced replies", "中性，适中回复")).text_size(12.5).font_medium().text_color(pal.ink).truncate(),
        kui_ui::text_el(ui, kui::tr(ui, "Grounded strictly in your indexed knowledge sources with citations.", "严格基于已索引的知识库内容生成带引用出处的回复。")).text_size(12.0).line_height(17.0).text_color(pal.muted),
        now_s, pal
    );

    let row_4 = render_summary_row(
        st, ui, 3,
        kui::tr(ui, "Hands over to", "转人工至"),
        kui_ui::text_el(ui, "support@northwind.com").text_size(12.5).font_medium().text_color(pal.ink).truncate(),
        kui_ui::text_el(ui, kui::tr(ui, "Includes full conversation transcript when confidence is low.", "当置信度较低时将自动附上完整对话上下文转交。")).text_size(12.0).line_height(17.0).text_color(pal.muted),
        now_s, pal
    );

    // Starter prompt card (`Support / Pricing / Docs`)
    var wf_strip = kui_ui::div(ui).p(2.0).rounded(7.0).bg(pal.line).flex_row().items_center().gap(2.0);
    for wi in 0..3 {
        let wid = kui_ui::eid_hash(str(st.id_str, "-starter-wf-", wi));
        let on = st.starter_prompt == wi;
        let hov = ui.is_hovered(wid);
        if ui.was_clicked(wid) { st.starter_prompt = wi; }
        var tab = kui_ui::div(ui)
            .id_u64(wid).h(22.0).px_pad(8.0).rounded(5.0)
            .cursor_pointer().flex_row().items_center().justify_center().whitespace_nowrap()
            .child(kui_ui::text_el(ui, starter_label(ui, wi)).text_size(11.5).font_medium().text_color(if on || hov { pal.ink } else { pal.muted }));
        if on { tab = tab.bg(pal.card).border_1().border_color(pal.line); }
        wf_strip = wf_strip.child(tab);
    }

    let starter_box = kui_ui::div(ui)
        .w_full().p(10.0).rounded(9.0).bg(pal.card).border_1().border_color(pal.line)
        .flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Starter prompt", "预设欢迎工作流")).text_size(12.0).font_medium().text_color(pal.ink))
                .child(wf_strip)
        )
        .child(kui_ui::text_el(ui, starter_desc(ui, st.starter_prompt)).text_size(12.0).line_height(17.0).text_color(pal.muted));

    // Open dashboard CTA + Copy embed / Share test link
    let go_id = kui_ui::eid_hash(str(st.id_str, "-open-dashboard"));
    let go_hov = ui.is_hovered(go_id);
    if ui.was_clicked(go_id) { st.toast_kind = 1; st.toast_ts = now_s; }

    let copy_id = kui_ui::eid_hash(str(st.id_str, "-copy-embed-btn"));
    let copy_hov = ui.is_hovered(copy_id);
    if ui.was_clicked(copy_id) { st.toast_kind = 2; st.toast_ts = now_s; }

    let share_id = kui_ui::eid_hash(str(st.id_str, "-share-preview-btn"));
    let share_hov = ui.is_hovered(share_id);
    if ui.was_clicked(share_id) { st.toast_kind = 3; st.toast_ts = now_s; }

    let actions_col = kui_ui::div(ui).w_full().flex_col().gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(go_id).w_full().h(36.0).px_pad(14.0).rounded(8.0)
                .bg(if go_hov { pal.dark_fill.opacity(0.88) } else { pal.dark_fill })
                .cursor_pointer().flex_row().items_center().justify_center().gap(6.0).whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Open dashboard", "打开控制台")).text_size(13.0).font_medium().text_color(pal.on_dark))
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, pal.on_dark))
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(copy_id).flex_1().h(30.0).px_pad(10.0).rounded(7.0)
                        .bg(pal.card).border_1().border_color(if copy_hov { pal.line_firm } else { pal.line })
                        .cursor_pointer().flex_row().items_center().justify_center().gap(6.0).whitespace_nowrap()
                        .child(kui::pro_icon(ui, kui::ProIcon.Copy, 12.5, pal.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Copy embed", "复制嵌入代码")).text_size(12.0).font_medium().text_color(pal.ink))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(share_id).flex_1().h(30.0).px_pad(10.0).rounded(7.0)
                        .bg(pal.card).border_1().border_color(if share_hov { pal.line_firm } else { pal.line })
                        .cursor_pointer().flex_row().items_center().justify_center().gap(6.0).whitespace_nowrap()
                        .child(kui::pro_icon(ui, kui::ProIcon.Link, 12.5, pal.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Share test link", "分享测试链接")).text_size(12.0).font_medium().text_color(pal.ink))
                )
        );

    let left_w: f32 = if narrow { container_w } else { container_w * split_ratio };
    let left_main = kui_ui::div(ui)
        .w(left_w).flex_1().min_h(0.0).px_pad(left_pad).py_pad(12.0)
        .flex_col().items_center().justify_center()
        .child(
            kui_ui::div(ui).w_full().max_w(440.0).flex_col().items_center()
                .child(steps_bar)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Your assistant is ready", "你的助手已准备就绪")).text_size(22.0).line_height(28.0).font_medium().text_color(pal.ink).text_center())
                .child(
                    kui_ui::div(ui).mt(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Here's what it knows. You can change all of it later.", "以下是它已掌握的配置，你随时可以在设置中修改。")).text_size(13.0).line_height(19.0).text_color(pal.muted).text_center())
                )
                .child(
                    kui_ui::div(ui).w_full().mt(18.0).flex_col().gap(12.0)
                        .child(readiness_meter)
                        .child(kui_ui::div(ui).w_full().flex_col().gap(2.0).child(row_1).child(row_2).child(row_3).child(row_4))
                        .child(starter_box)
                        .child(actions_col)
                )
        );

    var root = kui_ui::div(ui).w_full().h_full().relative().bg(pal.bg).overflow_hidden().flex_col();

    // ---- Right Decorative Live Dashboard (glided to top, Live status!) ----
    if !narrow {
        var ws_row = kui_ui::div(ui).h(32.0).px_pad(if compact_side { 0.0 } else { 8.0 }).rounded(8.0).flex_row().items_center().gap(8.0);
        if compact_side { ws_row = ws_row.justify_center(); }
        ws_row = ws_row.child(
            kui_ui::div(ui).w(16.0).h(16.0).flex_none().rounded(4.0).bg(pal.dark_fill)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, "N").text_size(10.0).font_medium().text_color(pal.on_dark))
        );
        if !compact_side {
            ws_row = ws_row
                .child(kui_ui::text_el(ui, "Northwind").text_size(13.0).font_medium().text_color(pal.ink))
                .child(kui_ui::div(ui).w(4.0).h(4.0).rounded_full().bg(pal.faint.opacity(0.6)));
        }

        var side = kui_ui::div(ui)
            .w(if compact_side { 52.0 } else { 172.0 }).flex_none()
            .py_pad(10.0).px_pad(if compact_side { 8.0 } else { 12.0 })
            .flex_col().gap(18.0).child(ws_row);

        let nav_ws: f32[8] = [75.0, 67.0, 59.0, 75.0, 80.0, 72.0, 56.0, 64.0];
        for gi in 0..4 {
            var grp = kui_ui::div(ui).px_pad(if compact_side { 0.0 } else { 4.0 }).flex_col().gap(10.0);
            if compact_side { grp = grp.items_center(); }
            if !compact_side { grp = grp.child(sk_bar(ui, 30.0, 6.0, pal.sk)); }
            for k in 0..2 {
                var row = kui_ui::div(ui).flex_row().items_center().gap(10.0).child(sk_sq(ui, 10.0, 3.0, pal.sk));
                if !compact_side { row = row.child(sk_bar(ui, nav_ws[gi * 2 + k], 8.0, pal.sk)); }
                grp = grp.child(row);
            }
            side = side.child(grp);
        }

        // Interactive live tabs (`Overview / Conversations / Knowledge / Settings`)
        var tabs_bar = kui_ui::div(ui)
            .w_full().px_pad(14.0).py_pad(8.0).border_b_1().border_color(pal.line)
            .flex_row().items_center().gap(6.0).overflow_hidden();
        for ti in 0..4 {
            let tid = kui_ui::eid_hash(str(st.id_str, "-ready-pv-tab-", ti));
            let active = st.preview_tab == ti;
            if ui.was_clicked(tid) { st.preview_tab = ti; }
            let lbl = if ti == 0 { kui::tr(ui, "Overview", "概览") }
                else if ti == 1 { kui::tr(ui, "Conversations", "对话") }
                else if ti == 2 { kui::tr(ui, "Knowledge", "知识库") }
                else { kui::tr(ui, "Settings", "设置") };
            tabs_bar = tabs_bar.child(
                kui_ui::div(ui)
                    .id_u64(tid).h(26.0).pl(8.0).pr(10.0).rounded(7.0)
                    .bg(if active { pal.side } else { kgpui::transparent_black() })
                    .border_1().border_color(if active { pal.line_firm } else { pal.line })
                    .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
                    .child(sk_sq(ui, 8.0, 3.0, pal.sk))
                    .child(kui_ui::text_el(ui, lbl).text_size(11.5).font_medium().text_color(if active { pal.ink } else { pal.muted }))
            );
        }

        // 3 Live KPIs
        let kpis_row = kui_ui::div(ui).w_full().flex_row().gap(10.0)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().h(74.0).p(13.0).rounded(10.0).border_1().border_color(pal.line)
                    .flex_col().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库")).text_size(11.5).text_color(pal.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "1 source", "1 个来源")).text_size(16.0).font_medium().text_color(pal.ink))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w_0().h(74.0).p(13.0).rounded(10.0).border_1().border_color(pal.line)
                    .flex_col().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Conversations", "对话量")).text_size(11.5).text_color(pal.muted))
                    .child(kui_ui::text_el(ui, "0").text_size(16.0).font_medium().text_color(pal.ink))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w_0().h(74.0).p(13.0).rounded(10.0).border_1().border_color(pal.line)
                    .flex_col().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Status", "运行状态")).text_size(11.5).text_color(pal.muted))
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0).whitespace_nowrap()
                            .child(kui_ui::div(ui).w(7.0).h(7.0).rounded_full().bg(pal.green_dot))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Live", "已上线")).text_size(16.0).font_medium().text_color(pal.ink))
                    )
            );

        // Live assistant card with green "Live" badge & greeting synced to starter_prompt
        let agent_card = kui_ui::div(ui)
            .w_full().p(14.0).rounded(10.0).border_1().border_color(pal.line)
            .flex_col().gap(12.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(obw_agent_mark(ui, "Northwind Assistant", pal.mark))
                    .child(kui_ui::text_el(ui, "Northwind Assistant").text_size(13.0).font_medium().text_color(pal.ink).truncate())
                    .child(
                        kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(pal.green_soft)
                            .flex_row().items_center().gap(5.0).whitespace_nowrap()
                            .child(kui_ui::div(ui).w(5.0).h(5.0).rounded_full().bg(pal.green_ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Live", "已上线")).text_size(11.0).font_medium().text_color(pal.green_ink))
                    )
            )
            .child(
                kui_ui::div(ui).px_pad(13.0).py_pad(9.0)
                    .rounded_tl(4.0).rounded_tr(12.0).rounded_br(12.0).rounded_bl(12.0)
                    .bg(pal.side).border_1().border_color(pal.line)
                    .child(kui_ui::text_el(ui, starter_greeting(st.starter_prompt)).text_size(12.5).line_height(19.0).text_color(pal.ink))
            )
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Also answers to", "同时响应简称")).text_size(11.5).text_color(pal.faint))
                    .child(
                        kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(pal.blue.opacity(0.10)).flex_row().items_center().whitespace_nowrap()
                            .child(kui_ui::text_el(ui, "Northwind Co.").text_size(11.0).font_medium().text_color(pal.blue))
                    )
            );

        // Conversations 28-bar chart
        var plot_bars = kui_ui::div(ui).flex_1().min_w_0().h(92.0).flex_row().items_end().gap(4.0);
        for bi in 0..28 {
            plot_bars = plot_bars.child(
                kui_ui::div(ui).flex_1().min_w_0().h(CHART_BAR_PCTS[bi] * 86.0).rounded_tl(3.0).rounded_tr(3.0).bg(pal.sk)
            );
        }
        let chart_card = kui_ui::div(ui)
            .w_full().rounded(10.0).border_1().border_color(pal.line).overflow_hidden().p(12.0)
            .child(plot_bars);

        // Knowledge table preview row
        let know_card = kui_ui::div(ui)
            .w_full().rounded(10.0).border_1().border_color(pal.line).overflow_hidden()
            .child(
                kui_ui::div(ui).h(34.0).px_pad(12.0).flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui_ui::div(ui).w(15.0).h(15.0).rounded(4.0).bg(pal.dark_fill).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, "N").text_size(9.0).font_medium().text_color(pal.on_dark)))
                            .child(kui_ui::text_el(ui, "northwind.com").text_size(12.5).font_medium().text_color(pal.ink))
                    )
                    .child(
                        kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(pal.blue.opacity(0.10)).flex_row().items_center().whitespace_nowrap()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Learning", "学习中")).text_size(11.0).font_medium().text_color(pal.blue))
                    )
            );

        let body_top = kui_ui::div(ui)
            .w_full().h(42.0).flex_none().px_pad(14.0).border_b_1().border_color(pal.line)
            .flex_row().items_center().justify_between()
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, pal.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Overview", "概览")).text_size(12.5).font_medium().text_color(pal.muted))
            )
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui_ui::div(ui).w(24.0).h(24.0).rounded(6.0).bg(pal.side).border_1().border_color(pal.line).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Thread, 13.0, pal.faint)))
                    .child(kui_ui::div(ui).w(24.0).h(24.0).rounded(6.0).bg(pal.side).border_1().border_color(pal.line).flex_row().items_center().justify_center().child(kui::pro_svg(ui, HELP_CIRCLE_SVG, 13.0, 24.0, pal.faint)))
            );

        let body = kui_ui::div(ui)
            .flex_1().min_w_0().mt(8.0).mb(8.0).rounded_tl(10.0).rounded_bl(10.0)
            .bg(pal.card).border_1().border_color(pal.line).flex_col().overflow_hidden()
            .child(body_top)
            .child(tabs_bar)
            .child(
                kui_ui::div(ui).w_full().px_pad(14.0).pt(14.0).pb(24.0).flex_col().gap(16.0)
                    .child(kpis_row)
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Your assistant", "你的助手")).text_size(13.5).font_medium().text_color(pal.ink))
                            .child(agent_card)
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Conversations", "对话量")).text_size(13.5).font_medium().text_color(pal.ink))
                            .child(chart_card)
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库")).text_size(13.5).font_medium().text_color(pal.ink))
                            .child(know_card)
                    )
            );

        let win = kui_ui::div(ui)
            .w_full().rounded_tl(12.0).bg(pal.page).border_t_1().border_l_1().border_color(pal.line)
            .overflow_hidden().flex_row().child(side).child(body);

        root = root.child(
            kui_ui::div(ui)
                .absolute().top(56.0).bottom(0.0).left(container_w * split_ratio).right(0.0)
                .pt(12.0).pl(8.0).overflow_hidden()
                .child(win)
                .child(kui_ui::div(ui).absolute().bottom(0.0).left(0.0).right(0.0).h(80.0).bg_gradient(pal.bg.opacity(0.0), pal.bg, 1.5707963))
        );
    }

    root = root.child(top_bar).child(left_main).child(footer);

    if st.toast_kind != 0 && (now_s - st.toast_ts) < 2.6 {
        let msg = if st.toast_kind == 1 {
            kui::tr(ui, "Northwind Assistant is now live!", "Northwind Assistant 已正式上线！")
        } else if st.toast_kind == 2 {
            kui::tr(ui, "Widget snippet copied to clipboard", "嵌入代码已复制到剪贴板")
        } else if st.toast_kind == 3 {
            kui::tr(ui, "Preview link copied to clipboard", "预览链接已复制到剪贴板")
        } else if st.toast_kind == 4 {
            kui::tr(ui, "Jumping to step editor", "正在跳转至对应配置步骤")
        } else {
            kui::tr(ui, "Navigation triggered", "已执行导航操作")
        };
        let tone_c = if st.toast_kind == 1 { pal.green_dot } else { pal.blue };
        root = root.child(
            kui_ui::div(ui).absolute().bottom(18.0).left(24.0)
                .child(kui::pro_toast_banner(ui, msg, tone_c))
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("onboarding-ready-demo-st");
    var st = new("onboarding-ready-demo");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let p0 = r.int_val;
            st.verified_mask = p0 & 15;
            st.expanded_row = ((p0 >> 4) & 7) - 1;
            st.starter_prompt = (p0 >> 7) & 3;
            st.preview_tab = (p0 >> 9) & 3;
            st.toast_kind = (p0 >> 11) & 7;
            st.toast_ts = r.float_val;
        }
    }

    let out = render(st, ui);

    {
        let w .= ui.state_of(sid);
        w.initialized = true;
        w.int_val = (st.verified_mask & 15)
            | (((st.expanded_row + 1) & 7) << 4)
            | ((st.starter_prompt & 3) << 7)
            | ((st.preview_tab & 3) << 9)
            | ((st.toast_kind & 7) << 11);
        w.float_val = st.toast_ts;
    }
    out
}
