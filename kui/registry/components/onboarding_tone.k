// OnboardingToneScreen — Step 3 of 4 assistant name, conversational tone, reply length,
// human handover switch + email validation, and live 3x3x3 bilingual test chat preview.
// Faithful pure-K source-to-source port of KUI registry/src/components/onboarding_tone.rs.

namespace kui_onboarding_tone;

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
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

let LUMEN_MARK_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"11\" height=\"11\" rx=\"2.6\" fill=\"currentColor\"></rect><path d=\"M16.5 9H18.4C19.8359 9 21 10.1641 21 11.6V18.4C21 19.8359 19.8359 21 18.4 21H11.6C10.1641 21 9 19.8359 9 18.4V16.5H14C15.3807 16.5 16.5 15.3807 16.5 14V9Z\" fill=\"currentColor\"></path>";
let LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";
let HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

enum OnboardingToneVoice {
    Friendly,
    Neutral,
    Formal,
}

enum OnboardingReplyLength {
    Short,
    Balanced,
    Detailed,
}

enum ToneSampleScenario {
    Plan,
    Refund,
    Security,
}

struct ObwTokens {
    dark: bool,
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
    red: kgpui::Hsla,
    mark: kgpui::Hsla,
}

fn resolve_tokens(dark: bool) -> ObwTokens {
    let pro = kui::pro_palette();
    if dark {
        return ObwTokens {
            dark: true,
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
            red: kui_ui::rgb(0xff8a7a),
            mark: kui_ui::rgba(0x4d8dffda),
        };
    }
    ObwTokens {
        dark: false,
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
        red: kui_ui::rgb(0xd93a2b),
        mark: kui_ui::rgba(0x0060e2c7),
    }
}

struct State {
    id_str: const u8[:],
    tone: i64 = 1,       // 0=Friendly, 1=Neutral, 2=Formal
    length: i64 = 1,     // 0=Short, 1=Balanced, 2=Detailed
    scenario: i64 = 0,   // 0=Plan, 1=Refund, 2=Security
    handover: bool = true,
    toast_kind: i64 = 0, // 0=none, 1=continue, 2=back, 3=logout, 4=legal
    toast_ts: f32 = 0.0,
}

fn new(id_name: const u8[:] = "onboarding-tone") -> State {
    State {
        id_str: id_name,
        tone: 1,
        length: 1,
        scenario: 0,
        handover: true,
        toast_kind: 0,
        toast_ts: 0.0,
    }
}

fn is_valid_handover_email(raw: const u8[:]) -> bool {
    var lo: i64 = 0;
    var hi: i64 = raw.len;
    while lo < hi && (raw[lo] == ' ' || raw[lo] == '\t') { lo += 1; }
    while hi > lo && (raw[hi - 1] == ' ' || raw[hi - 1] == '\t') { hi -= 1; }
    if hi - lo < 5 { return false; }
    var at_pos: i64 = -1;
    for i in lo..hi {
        let c = raw[i];
        if c == ' ' || c == '\t' || c == '\n' { return false; }
        if c == '@' {
            if at_pos >= 0 { return false; }
            at_pos = i;
        }
    }
    if at_pos <= lo || at_pos >= hi - 3 { return false; }
    if raw[at_pos + 1] == '.' || raw[hi - 1] == '.' { return false; }
    var dots: i64 = 0;
    for i in (at_pos + 1)..hi {
        if raw[i] == '.' {
            if raw[i - 1] == '.' { return false; }
            dots += 1;
        }
    }
    dots >= 1
}

fn tone_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Friendly", "友好"); }
    if idx == 1 { return kui::tr(ui, "Neutral", "中性"); }
    kui::tr(ui, "Formal", "正式")
}

fn length_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Short", "简短"); }
    if idx == 1 { return kui::tr(ui, "Balanced", "适中"); }
    kui::tr(ui, "Detailed", "详尽")
}

fn scenario_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Plan", "套餐"); }
    if idx == 1 { return kui::tr(ui, "Refund", "退款"); }
    kui::tr(ui, "Security", "安全")
}

fn scenario_question(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Can I change my plan mid-month?", "月中可以随时更换套餐吗？"); }
    if idx == 1 { return kui::tr(ui, "How do refunds work if we cancel?", "如果取消订阅，退款怎么计算？"); }
    kui::tr(ui, "Where is our workspace data stored?", "我们的工作区数据存储在哪里？")
}

fn scenario_reply(ui: kui_ui::Ui&, scen: i64, tone: i64, length: i64) -> const u8[:] {
    if scen == 0 {
        if tone == 0 {
            if length == 0 { return kui::tr(ui, "Absolutely! Switch anytime and we'll prorate the rest of the month.", "当然可以！随时切换套餐，剩余天数会自动折算差价。"); }
            if length == 1 { return kui::tr(ui, "Of course! You can switch plans whenever you like, and we'll prorate the difference for the rest of the month.", "没问题！您可以随时切换订阅套餐，当月剩余天数的差价系统会自动按比例折算。"); }
            return kui::tr(ui, "Happy to help! You can change your plan anytime from Billing – upgrades start right away and we prorate your remaining days automatically.", "非常乐意为您解答！您随时可在「账单设置」中升级或变更套餐，升级立即生效，剩余周期费用会自动按天折算。");
        }
        if tone == 1 {
            if length == 0 { return kui::tr(ui, "Yes – switch anytime and we prorate the difference.", "可以，随时可变更套餐并按天折算差价。"); }
            if length == 1 { return kui::tr(ui, "Yes. You can change your plan at any time; the difference is prorated.", "可以。您可以随时调整当前套餐，剩余周期的费用差额将按比例自动折算。"); }
            return kui::tr(ui, "Yes. You can upgrade or downgrade your plan at any time from Billing. Changes take effect immediately and the remaining cycle is prorated.", "可以。您可随时在「账单设置」中升级或降级套餐，变更立即生效，当前计费周期剩余天数会自动折算。");
        }
        if length == 0 { return kui::tr(ui, "Yes. Plan modifications take effect immediately on a prorated basis.", "支持变更，套餐调整即时生效并按比例折算。"); }
        if length == 1 { return kui::tr(ui, "Certainly. Plans may be modified at any point during the billing cycle, with charges adjusted on a prorated basis.", "您好，计费周期内可随时变更订阅等级，相关费用将按剩余天数依比例折算调整。"); }
        return kui::tr(ui, "Certainly. You may modify your subscription tier at any time under Billing Settings; any balance adjustment is calculated on a prorated basis.", "您好，您可随时前往「账单设置」调整订阅方案；方案变更即时生效，差额将依据剩余账期按比例精确核算。");
    }
    if scen == 1 {
        if tone == 0 {
            if length == 0 { return kui::tr(ui, "Cancel anytime! Unused days on annual plans are refunded within 5 business days.", "随时可取消！年付未使用的天数会在 5 个工作日内原路退回。"); }
            if length == 1 { return kui::tr(ui, "No lock-in at all! You can cancel from Billing anytime, and unused annual credit is refunded automatically.", "没有任何绑定限制！您随时可在账单页取消，年付方案的未使用余额会自动退还。"); }
            return kui::tr(ui, "Happy to clarify! Cancel with one click under Billing — monthly plans stop at renewal, and annual plans refund unused days within 5 days.", "请放心！在「账单设置」一键即可取消订阅：月付方案将在当期结束停止续费，年付未使用天数将在 5 个工作日内退回。");
        }
        if tone == 1 {
            if length == 0 { return kui::tr(ui, "Cancel anytime; unused annual balance is refunded.", "可随时取消；年付剩余未用额度按比例退还。"); }
            if length == 1 { return kui::tr(ui, "You can cancel from Billing at any time. Unused annual time is refunded within 5 business days.", "您可随时在账单设置中取消订阅，年付未使用的周期余额将在 5 个工作日内退回。"); }
            return kui::tr(ui, "Cancel anytime under Billing. Monthly subscriptions end at cycle close; annual plans receive a prorated refund within 5 business days.", "可随时在「账单设置」取消订阅。月付方案于当期结束终止；年付方案按剩余天数折算并在 5 个工作日内原路退款。");
        }
        if length == 0 { return kui::tr(ui, "Cancellations take effect per cycle; annual balances are refunded pro rata.", "支持按周期终止订阅，年付结余按比例退还。"); }
        if length == 1 { return kui::tr(ui, "Subscriptions may be cancelled under Billing Settings; unused annual commitments are refunded on a prorated basis.", "您可通过「账单设置」终止订阅服务；年付方案中未履约周期将按比例核算退回。"); }
        return kui::tr(ui, "Subscriptions may be terminated at any time via Billing Settings. Eligible prorated annual refunds are issued within five business days.", "您可随时于「账单设置」提交终止申请。符合条件的年付按比例退款将在五个工作日内原路退回付款账户。");
    }
    if tone == 0 {
        if length == 0 { return kui::tr(ui, "Encrypted in US or EU regions with SOC 2 Type II — never used for training!", "全程加密存储于独立区域，通过 SOC 2 认证，绝不用于模型训练！"); }
        if length == 1 { return kui::tr(ui, "Your data stays encrypted at rest and in transit in your chosen US or EU region, and we never train models on it.", "您的数据在所选区域内全程静态与传输加密，并且我们承诺绝不将客户数据用于模型训练。"); }
        return kui::tr(ui, "Great question! Workspace data is AES-256 encrypted in US-East or EU-Central, SOC 2 Type II audited, with zero model training retention.", "非常好的问题！工作区数据采用 AES-256 加密存储于指定区域，已通过 SOC 2 Type II 审计，且执行零训练留存策略。");
    }
    if tone == 1 {
        if length == 0 { return kui::tr(ui, "Encrypted in US or EU regions; SOC 2 Type II certified.", "在指定区域加密存储，已通过 SOC 2 Type II 认证。"); }
        if length == 1 { return kui::tr(ui, "Data is encrypted in your selected US or EU region under SOC 2 Type II controls, with zero training retention.", "数据在您选择的区域内受 SOC 2 Type II 安全管控与全程加密保护，零训练留存。"); }
        return kui::tr(ui, "Workspace data is stored in US-East or EU-Central with AES-256 encryption, TLS 1.3 transport, SOC 2 Type II compliance, and zero training use.", "工作区数据采用 AES-256 静态加密与 TLS 1.3 传输加密存储于选定区域，符合 SOC 2 Type II 标准且不用于模型训练。");
    }
    if length == 0 { return kui::tr(ui, "Data resides in SOC 2 Type II audited US or EU regions with AES-256 encryption.", "数据托管于通过 SOC 2 Type II 审计的隔离加密区域。"); }
    if length == 1 { return kui::tr(ui, "All customer records reside in isolated US or EU regions protected by AES-256 encryption and SOC 2 Type II controls.", "所有客户记录均托管于隔离合规区域，受 AES-256 加密与 SOC 2 Type II 内控体系保护。"); }
    kui::tr(ui, "Customer data is hosted in dedicated US or EU regions with AES-256 encryption at rest, TLS 1.3 in transit, and zero-retention model policies.", "客户数据托管于专属合规区域，严格执行静态 AES-256 加密、传输 TLS 1.3 加密及模型零数据留存策略。")
}

fn sk_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(4.0).bg(bg)
}

fn sk_sq(ui: kui_ui::Ui&, side: f32, rad: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(side).h(side).flex_none().rounded(rad).bg(bg)
}

fn obw_agent_mark(ui: kui_ui::Ui&, seed: const u8[:], color: kgpui::Hsla, full: bool) -> kui_ui::El {
    let cells = kui::agent_pixel_cells(seed);
    var grid = kui_ui::div(ui).w(16.0).h(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        var row_el = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let on = full || cells[r * 3 + c];
            row_el = row_el.child(
                kui_ui::div(ui).w(3.0).h(3.0).rounded(0.75).bg(if on { color } else { kgpui::transparent_black() })
            );
        }
        grid = grid.child(row_el);
    }
    grid
}

fn render_axis_slider(ui: kui_ui::Ui&, id_prefix: const u8[:], active_idx: i64&, pal: ObwTokens) -> kui_ui::El {
    let frac: f32 = if active_idx == 0 { 0.16 } else if active_idx == 1 { 0.50 } else { 0.84 };
    var seg_hits = kui_ui::div(ui).absolute().top(0.0).left(0.0).right(0.0).bottom(0.0).flex_row();
    for si in 0..3 {
        let hit_id = kui_ui::eid_hash(str(id_prefix, "-hit-", si));
        if ui.was_clicked(hit_id) { active_idx = si; }
        seg_hits = seg_hits.child(kui_ui::div(ui).id_u64(hit_id).flex_1().h_full().cursor_pointer());
    }
    kui_ui::div(ui)
        .relative().w_full().h(12.0).flex_row().items_center()
        .child(
            kui_ui::div(ui).w_full().h(4.0).rounded_full().bg(pal.line).overflow_hidden().flex_row()
                .child(kui_ui::div(ui).flex_grow(frac).h_full().rounded_full().bg(pal.blue))
                .child(kui_ui::div(ui).flex_grow(1.0 - frac).h_full())
        )
        .child(seg_hits)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let pal = resolve_tokens(ui.dark_mode);
    let now_s = kui_ui::now_secs() as f32;

    let name_state_id = kui_ui::eid_hash(str(st.id_str, "-asst-name"));
    let email_state_id = kui_ui::eid_hash(str(st.id_str, "-ho-email"));

    let name_buf = ui.read_text_state(name_state_id, "Northwind Assistant");
    var name_ed = kui::editor_new(str(st.id_str, "-name-ed"), kui::InputMode.InlineSingle, "Northwind Assistant");
    name_ed.set_text(name_buf);
    let name_ev = name_ed.handle_input(ui);
    if name_ev == kui::EditEvent.Changed {
        ui.write_text_state(name_state_id, name_ed.text_value());
    }

    let email_buf = ui.read_text_state(email_state_id, "support@northwind.com");
    var email_ed = kui::editor_new(str(st.id_str, "-email-ed"), kui::InputMode.InlineSingle, "support@northwind.com");
    email_ed.disabled = !st.handover;
    email_ed.set_text(email_buf);
    let email_ev = email_ed.handle_input(ui);
    if email_ev == kui::EditEvent.Changed {
        ui.write_text_state(email_state_id, email_ed.text_value());
    }

    let live_name = ui.read_text_state(name_state_id, "Northwind Assistant");
    let live_email = ui.read_text_state(email_state_id, "support@northwind.com");
    let display_name: const u8[:] = if live_name.len > 0 { live_name } else { "Northwind Assistant" };
    let shown_email: const u8[:] = if live_email.len > 0 { live_email } else { "support@northwind.com" };

    let name_empty = live_name.len == 0;
    let email_invalid = st.handover && !is_valid_handover_email(live_email);
    let can_submit = !name_empty && !email_invalid;

    if (name_ev == kui::EditEvent.Submitted || email_ev == kui::EditEvent.Submitted) && can_submit {
        st.toast_kind = 1;
        st.toast_ts = now_s;
    }

    let container_w = ui.viewport_w;
    let narrow = container_w < 740.0;
    let compact_side = container_w <= 1060.0;
    let short_vh = ui.viewport_h < 600.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if narrow { 20.0 } else if container_w < 980.0 { 24.0 } else { 40.0 };

    // ---- Top 56px Bar ----
    let back_id = kui_ui::eid_hash(str(st.id_str, "-back"));
    let back_hov = ui.is_hovered(back_id);
    if ui.was_clicked(back_id) { st.toast_kind = 2; st.toast_ts = now_s; }

    let logout_id = kui_ui::eid_hash(str(st.id_str, "-logout"));
    let logout_hov = ui.is_hovered(logout_id);
    if ui.was_clicked(logout_id) { st.toast_kind = 3; st.toast_ts = now_s; }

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
    if ui.was_clicked(terms_id) || ui.was_clicked(priv_id) { st.toast_kind = 4; st.toast_ts = now_s; }

    let footer = kui_ui::div(ui)
        .w_full().h(48.0).flex_none().bg(pal.bg).px_pad(if narrow { 20.0 } else { 24.0 })
        .flex_row().items_center().gap(16.0).whitespace_nowrap()
        .child(kui_ui::text_el(ui, "© 2026 Lumen").text_size(12.0).line_height(16.0).text_color(pal.faint))
        .child(kui_ui::div(ui).id_u64(terms_id).cursor_pointer().child(kui_ui::text_el(ui, kui::tr(ui, "Terms", "条款")).text_size(12.0).text_color(if t_hov { pal.muted } else { pal.faint })))
        .child(kui_ui::div(ui).id_u64(priv_id).cursor_pointer().child(kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私")).text_size(12.0).text_color(if p_hov { pal.muted } else { pal.faint })));

    // ---- Left Form Column ----
    var steps_bar = kui_ui::div(ui).mb(if short_vh { 8.0 } else { 16.0 }).flex_none().flex_row().items_center().gap(4.0);
    for di in 0..4 {
        steps_bar = steps_bar.child(
            kui_ui::div(ui).w(16.0).h(3.0).rounded(2.0).bg(if di < 3 { pal.dark_fill } else { pal.line })
        );
    }

    // 1. Assistant Name field
    let name_focused = ui.is_focused(name_ed.id);
    var name_in_el = kui_ui::div(ui)
        .id_u64(name_ed.id).role(kgpui::Role.TextInput).tab_index(0)
        .flex_1().min_w_0().h_full().cursor_text().flex_row().items_center().overflow_hidden()
        .child(kui_ui::text_el(ui, if name_empty { "Northwind Assistant" } else { live_name }).text_size(13.0).text_color(if name_empty { pal.faint } else { pal.ink }).whitespace_nowrap());
    if name_focused { name_in_el = name_in_el.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(pal.ink)); }

    let name_field = kui_ui::div(ui).w_full().flex_col().gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "名称")).text_size(13.0).font_medium().text_color(pal.ink))
        .child(
            kui_ui::div(ui).w_full().h(34.0).px_pad(12.0).rounded(8.0)
                .bg(pal.card).border_1().border_color(if name_empty { pal.red.opacity(0.6) } else if name_focused { pal.line_firm } else { pal.line })
                .flex_row().items_center().child(name_in_el)
        );

    // 2. Tone segmented radio group + axis slider
    var tone_seg = kui_ui::div(ui).w_full().p(2.0).rounded(8.0).bg(pal.line).flex_row().gap(2.0);
    for ti in 0..3 {
        let tid = kui_ui::eid_hash(str(st.id_str, "-tone-", ti));
        let checked = st.tone == ti;
        let hov = ui.is_hovered(tid);
        if ui.was_clicked(tid) { st.tone = ti; }
        var opt = kui_ui::div(ui)
            .id_u64(tid).flex_1().min_w_0().h(28.0).px_pad(8.0).rounded(6.0)
            .cursor_pointer().flex_row().items_center().justify_center().whitespace_nowrap()
            .child(kui_ui::text_el(ui, tone_label(ui, ti)).text_size(12.5).font_medium().text_color(if checked || hov { pal.ink } else { pal.muted }));
        if checked { opt = opt.bg(pal.card).border_1().border_color(pal.line); }
        tone_seg = tone_seg.child(opt);
    }
    let tone_field = kui_ui::div(ui).w_full().flex_col().gap(5.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Tone", "语气")).text_size(13.0).font_medium().text_color(pal.ink))
        .child(tone_seg)
        .child(render_axis_slider(ui, str(st.id_str, "-tone-axis"), st.tone, pal));

    // 3. Reply length segmented radio group + axis slider
    var len_seg = kui_ui::div(ui).w_full().p(2.0).rounded(8.0).bg(pal.line).flex_row().gap(2.0);
    for li in 0..3 {
        let lid = kui_ui::eid_hash(str(st.id_str, "-len-", li));
        let checked = st.length == li;
        let hov = ui.is_hovered(lid);
        if ui.was_clicked(lid) { st.length = li; }
        var opt = kui_ui::div(ui)
            .id_u64(lid).flex_1().min_w_0().h(28.0).px_pad(8.0).rounded(6.0)
            .cursor_pointer().flex_row().items_center().justify_center().whitespace_nowrap()
            .child(kui_ui::text_el(ui, length_label(ui, li)).text_size(12.5).font_medium().text_color(if checked || hov { pal.ink } else { pal.muted }));
        if checked { opt = opt.bg(pal.card).border_1().border_color(pal.line); }
        len_seg = len_seg.child(opt);
    }
    let length_field = kui_ui::div(ui).w_full().flex_col().gap(5.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Reply length", "回复长度")).text_size(13.0).font_medium().text_color(pal.ink))
        .child(len_seg)
        .child(render_axis_slider(ui, str(st.id_str, "-len-axis"), st.length, pal));

    // 4. Handover capsule switch + collapsible email field
    let sw_el, _ = kui::pro_switch(ui, str(st.id_str, "-handover-sw"), st.handover);
    var handover_field = kui_ui::div(ui).w_full().flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Hand over to a person", "转交给人工")).text_size(13.0).font_medium().text_color(pal.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "When it can't answer for sure", "当助手无法确定答案时")).text_size(12.0).line_height(16.0).text_color(pal.faint))
                )
                .child(kui_ui::div(ui).flex_none().child(sw_el))
        );

    if st.handover {
        let email_focused = ui.is_focused(email_ed.id);
        let email_empty = live_email.len == 0;
        var em_in_el = kui_ui::div(ui)
            .id_u64(email_ed.id).role(kgpui::Role.TextInput).tab_index(0)
            .flex_1().min_w_0().h_full().cursor_text().flex_row().items_center().overflow_hidden()
            .child(kui_ui::text_el(ui, if email_empty { "support@northwind.com" } else { live_email }).text_size(13.0).text_color(if email_empty { pal.faint } else { pal.ink }).whitespace_nowrap());
        if email_focused { em_in_el = em_in_el.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(pal.ink)); }

        handover_field = handover_field.child(
            kui_ui::div(ui).w_full().h(34.0).px_pad(12.0).rounded(8.0)
                .bg(pal.card).border_1().border_color(if email_invalid { pal.red } else if email_focused { pal.line_firm } else { pal.line })
                .flex_row().items_center().child(em_in_el)
        );
    }

    // 5. Continue button
    let go_id = kui_ui::eid_hash(str(st.id_str, "-continue"));
    let go_hov = ui.is_hovered(go_id);
    if ui.was_clicked(go_id) && can_submit {
        st.toast_kind = 1;
        st.toast_ts = now_s;
    }
    let go_btn = kui_ui::div(ui)
        .id_u64(go_id).mt(if short_vh { 2.0 } else { 4.0 }).w_full().h(if short_vh { 34.0 } else { 36.0 }).flex_none().px_pad(14.0).rounded(8.0)
        .bg(pal.dark_fill)
        .opacity(if !can_submit { 0.45 } else if go_hov { 0.88 } else { 1.0 })
        .cursor_pointer().flex_row().items_center().justify_center().gap(6.0).whitespace_nowrap()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Continue", "继续")).text_size(13.0).font_medium().text_color(pal.on_dark))
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, pal.on_dark));

    let left_w: f32 = if narrow { container_w } else { container_w * split_ratio };
    var left_main = kui_ui::div(ui)
        .w(left_w).flex_1().min_h(0.0).overflow_y_scroll().px_pad(left_pad).py_pad(if short_vh { 6.0 } else { 12.0 })
        .flex_col().items_center();
    if !short_vh {
        left_main = left_main.justify_center();
    }
    left_main = left_main.child(
            kui_ui::div(ui).w_full().max_w(420.0).flex_none().flex_col().items_center()
                .child(steps_bar)
                .child(kui_ui::text_el(ui, kui::tr(ui, "How should your assistant sound?", "你的助手应该以什么语气交流？")).text_size(if short_vh { 19.0 } else { 22.0 }).line_height(if short_vh { 24.0 } else { 28.0 }).font_medium().text_color(pal.ink).text_center())
                .child(
                    kui_ui::div(ui).mt(if short_vh { 2.0 } else { 4.0 })
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Give it a name, a voice and someone to ask.", "为它起个名字、选好语气，并指定转交对象。")).text_size(if short_vh { 12.0 } else { 13.0 }).line_height(if short_vh { 16.0 } else { 19.0 }).text_color(pal.muted).text_center())
                )
                .child(
                    kui_ui::div(ui).w_full().mt(if short_vh { 10.0 } else { 18.0 }).flex_col().gap(if short_vh { 8.0 } else { 12.0 })
                        .child(name_field)
                        .child(tone_field)
                        .child(length_field)
                        .child(handover_field)
                        .child(go_btn)
                )
        );

    var root = kui_ui::div(ui).w_full().h_full().relative().bg(pal.bg).overflow_hidden().flex_col();

    // ---- Right Decorative Live Test-Chat Dashboard Preview ----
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

        // Scenario strip (`Plan / Refund / Security`)
        var scen_strip = kui_ui::div(ui).p(2.0).rounded(7.0).bg(pal.line).flex_row().items_center().gap(2.0);
        for si in 0..3 {
            let sid = kui_ui::eid_hash(str(st.id_str, "-pv-scen-", si));
            let on = st.scenario == si;
            let hov = ui.is_hovered(sid);
            if ui.was_clicked(sid) { st.scenario = si; }
            var tab = kui_ui::div(ui)
                .id_u64(sid).h(22.0).px_pad(8.0).rounded(5.0)
                .cursor_pointer().flex_row().items_center().justify_center().whitespace_nowrap()
                .child(kui_ui::text_el(ui, scenario_label(ui, si)).text_size(11.5).font_medium().text_color(if on || hov { pal.ink } else { pal.muted }));
            if on { tab = tab.bg(pal.card).border_1().border_color(pal.line); }
            scen_strip = scen_strip.child(tab);
        }

        let handover_line = if st.handover {
            kui_ui::div(ui).pl(26.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Not sure? It hands over to", "不确定时转交给")).text_size(12.0).text_color(pal.ink))
                .child(
                    kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(pal.blue.opacity(0.10))
                        .flex_row().items_center().whitespace_nowrap()
                        .child(kui_ui::text_el(ui, shown_email).text_size(11.0).font_medium().text_color(pal.blue))
                )
        } else {
            kui_ui::div(ui).pl(26.0).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "It answers everything itself", "所有问题均由助手独立解答")).text_size(12.0).text_color(pal.ink))
        };

        let chat_card = kui_ui::div(ui)
            .w_full().min_h(232.0).p(14.0).rounded(10.0).border_1().border_color(pal.line)
            .flex_col().gap(12.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Sample scenario", "示例场景")).text_size(11.5).text_color(pal.faint))
                    .child(scen_strip)
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(10.0).child(obw_agent_mark(ui, "customer", pal.ink, true)))
                    .child(
                        kui_ui::div(ui).px_pad(13.0).py_pad(9.0)
                            .rounded_tl(4.0).rounded_tr(12.0).rounded_br(12.0).rounded_bl(12.0)
                            .bg(pal.card).border_1().border_color(pal.line)
                            .child(kui_ui::text_el(ui, scenario_question(ui, st.scenario)).text_size(12.5).line_height(19.0).text_color(pal.ink))
                    )
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(26.0).child(obw_agent_mark(ui, display_name, pal.mark, false)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(4.0)
                            .child(kui_ui::div(ui).pl(2.0).child(kui_ui::text_el(ui, display_name).text_size(12.0).line_height(16.0).font_medium().text_color(pal.muted).truncate()))
                            .child(
                                kui_ui::div(ui).px_pad(13.0).py_pad(9.0)
                                    .rounded_tl(4.0).rounded_tr(12.0).rounded_br(12.0).rounded_bl(12.0)
                                    .bg(pal.side).border_1().border_color(pal.line)
                                    .child(kui_ui::text_el(ui, scenario_reply(ui, st.scenario, st.tone, st.length)).text_size(12.5).line_height(19.0).text_color(pal.ink))
                            )
                    )
            )
            .child(handover_line);

        // Peeking Knowledge row above Test chat
        let know_peek = kui_ui::div(ui)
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

        // Bottom skeleton pair cards
        let pair_cards = kui_ui::div(ui).w_full().flex_row().gap(12.0)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().h(112.0).p(14.0).rounded(10.0).border_1().border_color(pal.line)
                    .flex_col().gap(12.0).child(sk_bar(ui, 82.0, 8.0, pal.sk)).child(sk_bar(ui, 136.0, 8.0, pal.sk))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w_0().h(112.0).p(14.0).rounded(10.0).border_1().border_color(pal.line)
                    .flex_col().gap(12.0).child(sk_bar(ui, 76.0, 8.0, pal.sk)).child(sk_bar(ui, 128.0, 8.0, pal.sk))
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
            .child(
                kui_ui::div(ui).w_full().px_pad(14.0).pt(12.0).pb(24.0).flex_col().gap(16.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库")).text_size(13.0).font_medium().text_color(pal.ink))
                            .child(know_peek)
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Test chat", "测试对话")).text_size(13.5).font_medium().text_color(pal.ink))
                            .child(chat_card)
                    )
                    .child(pair_cards)
            );

        let win = kui_ui::div(ui)
            .w_full().rounded_tl(12.0).bg(pal.page).border_t_1().border_l_1().border_color(pal.line)
            .overflow_hidden().flex_row().child(side).child(body);

        root = root.child(
            kui_ui::div(ui)
                .absolute().top(56.0).bottom(0.0).left(container_w * split_ratio).right(0.0)
                .pt(12.0).pl(8.0).overflow_hidden()
                .child(win)
                .child(kui_ui::div(ui).absolute().top(0.0).left(0.0).right(0.0).h(22.0).bg_gradient(pal.bg, pal.bg.opacity(0.0), 1.5707963))
                .child(kui_ui::div(ui).absolute().bottom(0.0).left(0.0).right(0.0).h(72.0).bg_gradient(pal.bg.opacity(0.0), pal.bg, 1.5707963))
        );
    }

    root = root.child(top_bar).child(left_main).child(footer);

    if st.toast_kind != 0 && (now_s - st.toast_ts) < 2.6 {
        let msg = if st.toast_kind == 1 {
            kui::tr(ui, "Assistant voice saved — ready to go live", "语气配置已保存，正在进入上线步骤")
        } else if st.toast_kind == 2 {
            kui::tr(ui, "Returned to brand setup", "已返回品牌设置")
        } else if st.toast_kind == 3 {
            kui::tr(ui, "Signed out of alex@northwind.com", "已退出 alex@northwind.com")
        } else {
            kui::tr(ui, "Lumen legal policies", "Lumen 法律条款")
        };
        root = root.child(
            kui_ui::div(ui).absolute().bottom(18.0).left(24.0)
                .child(kui::pro_toast_banner(ui, msg, pal.blue))
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("onboarding-tone-demo-st");
    var st = new("onboarding-tone-demo");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let p0 = r.int_val;
            st.tone = p0 & 3;
            st.length = (p0 >> 2) & 3;
            st.scenario = (p0 >> 4) & 3;
            st.toast_kind = (p0 >> 6) & 7;
            st.handover = r.bool_val;
            st.toast_ts = r.float_val;
        }
    }

    let out = render(st, ui);

    {
        let w .= ui.state_of(sid);
        w.initialized = true;
        w.int_val = (st.tone & 3)
            | ((st.length & 3) << 2)
            | ((st.scenario & 3) << 4)
            | ((st.toast_kind & 7) << 6);
        w.bool_val = st.handover;
        w.float_val = st.toast_ts;
    }
    out
}
