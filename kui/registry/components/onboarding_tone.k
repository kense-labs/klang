// OnboardingToneScreen — Step 3 of 4 in the AI assistant onboarding wizard:
// assistant display name, conversational tone, reply length, monochrome human handover
// switch + validated escalation email, and live 3x3x3 bilingual test-chat dashboard preview.
// Faithful 1:1 pure-K source-to-source port of KUI registry/src/components/onboarding_tone.rs.

namespace kui_onboarding_tone;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

// --- Verbatim SVG Artwork & Preview Geometry Constants (onboarding_tone.rs:27-46) ---

const LUMEN_MARK_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"11\" height=\"11\" rx=\"2.6\" fill=\"currentColor\"></rect><path d=\"M16.5 9H18.4C19.8359 9 21 10.1641 21 11.6V18.4C21 19.8359 19.8359 21 18.4 21H11.6C10.1641 21 9 19.8359 9 18.4V16.5H14C15.3807 16.5 16.5 15.3807 16.5 14V9Z\" fill=\"currentColor\"></path>";

const LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const CHART_BAR_PCTS: f32[28] = [
    0.36, 0.45, 0.40, 0.54, 0.49, 0.63, 0.56, 0.47, 0.67, 0.74, 0.65, 0.78, 0.72, 0.58,
    0.67, 0.80, 0.87, 0.78, 0.69, 0.83, 0.92, 0.85, 0.76, 0.89, 0.96, 0.87, 1.00, 0.94,
];

const SIDE_NAV_OFFSETS: i64[7] = [0, 2, 4, 6, 8, 11, 13];
const SIDE_NAV_COUNTS: i64[7] = [2, 2, 2, 2, 3, 2, 3];
const SIDE_NAV_WIDTHS: f32[16] = [
    75.0, 67.0,
    59.0, 75.0,
    80.0, 72.0,
    56.0, 64.0,
    83.0, 69.0, 59.0,
    72.0, 64.0,
    80.0, 56.0, 67.0,
];

// --- Public Domain Enums, Values, and Events (1:1 parity with onboarding_tone.rs) ---

enum OnboardingToneVoice {
    Friendly,
    Neutral,
    Formal,
}

fn tone_all() -> OnboardingToneVoice[3] {
    [OnboardingToneVoice.Friendly, OnboardingToneVoice.Neutral, OnboardingToneVoice.Formal]
}

fn tone_index(v: OnboardingToneVoice) -> i64 {
    match v {
        Friendly => 0,
        Neutral => 1,
        Formal => 2,
    }
}

fn tone_from_index(idx: i64) -> OnboardingToneVoice {
    let m = ((idx % 3) + 3) % 3;
    if m == 0 { return OnboardingToneVoice.Friendly; }
    if m == 1 { return OnboardingToneVoice.Neutral; }
    OnboardingToneVoice.Formal
}

fn as_str(v: OnboardingToneVoice) -> const u8[:] {
    match v {
        Friendly => "friendly",
        Neutral => "neutral",
        Formal => "formal",
    }
}

fn label(v: OnboardingToneVoice, ui: const kui_ui::Ui&) -> const u8[:] {
    match v {
        Friendly => kui::tr(ui, "Friendly", "友好"),
        Neutral => kui::tr(ui, "Neutral", "中性"),
        Formal => kui::tr(ui, "Formal", "正式"),
    }
}

fn step_by(v: OnboardingToneVoice, delta: i64) -> OnboardingToneVoice {
    tone_from_index(tone_index(v) + delta)
}

enum OnboardingReplyLength {
    Short,
    Balanced,
    Detailed,
}

fn length_all() -> OnboardingReplyLength[3] {
    [OnboardingReplyLength.Short, OnboardingReplyLength.Balanced, OnboardingReplyLength.Detailed]
}

fn length_index(v: OnboardingReplyLength) -> i64 {
    match v {
        Short => 0,
        Balanced => 1,
        Detailed => 2,
    }
}

fn length_from_index(idx: i64) -> OnboardingReplyLength {
    let m = ((idx % 3) + 3) % 3;
    if m == 0 { return OnboardingReplyLength.Short; }
    if m == 1 { return OnboardingReplyLength.Balanced; }
    OnboardingReplyLength.Detailed
}

fn as_str(v: OnboardingReplyLength) -> const u8[:] {
    match v {
        Short => "short",
        Balanced => "balanced",
        Detailed => "detailed",
    }
}

fn label(v: OnboardingReplyLength, ui: const kui_ui::Ui&) -> const u8[:] {
    match v {
        Short => kui::tr(ui, "Short", "简短"),
        Balanced => kui::tr(ui, "Balanced", "适中"),
        Detailed => kui::tr(ui, "Detailed", "详尽"),
    }
}

fn step_by(v: OnboardingReplyLength, delta: i64) -> OnboardingReplyLength {
    length_from_index(length_index(v) + delta)
}

enum ToneSampleScenario {
    Plan,
    Refund,
    Security,
}

fn scenario_all() -> ToneSampleScenario[3] {
    [ToneSampleScenario.Plan, ToneSampleScenario.Refund, ToneSampleScenario.Security]
}

fn scenario_index(sc: ToneSampleScenario) -> i64 {
    match sc {
        Plan => 0,
        Refund => 1,
        Security => 2,
    }
}

fn as_str(sc: ToneSampleScenario) -> const u8[:] {
    match sc {
        Plan => "plan",
        Refund => "refund",
        Security => "security",
    }
}

fn label(sc: ToneSampleScenario, ui: const kui_ui::Ui&) -> const u8[:] {
    match sc {
        Plan => kui::tr(ui, "Plan", "套餐"),
        Refund => kui::tr(ui, "Refund", "退款"),
        Security => kui::tr(ui, "Security", "安全"),
    }
}

fn question(sc: ToneSampleScenario, ui: const kui_ui::Ui&) -> const u8[:] {
    match sc {
        Plan => kui::tr(ui, "Can I change my plan mid-month?", "月中可以随时更换套餐吗？"),
        Refund => kui::tr(ui, "How do refunds work if we cancel?", "如果取消订阅，退款怎么计算？"),
        Security => kui::tr(ui, "Where is our workspace data stored?", "我们的工作区数据存储在哪里？"),
    }
}

// Sample test-chat reply matching the chosen OnboardingToneVoice and OnboardingReplyLength (English Plan).
fn sample_test_reply(tone: OnboardingToneVoice, length: OnboardingReplyLength) -> const u8[:] {
    match tone {
        Friendly => match length {
            Short => "Absolutely! Switch anytime and we'll prorate the rest of the month.",
            Balanced => "Of course! You can switch plans whenever you like, and we'll prorate the difference for the rest of the month.",
            Detailed => "Happy to help! You can change your plan anytime from Billing – upgrades start right away and we prorate your remaining days automatically.",
        },
        Neutral => match length {
            Short => "Yes – switch anytime and we prorate the difference.",
            Balanced => "Yes. You can change your plan at any time; the difference is prorated.",
            Detailed => "Yes. You can upgrade or downgrade your plan at any time from Billing. Changes take effect immediately and the remaining cycle is prorated.",
        },
        Formal => match length {
            Short => "Yes. Plan modifications take effect immediately on a prorated basis.",
            Balanced => "Certainly. Plans may be modified at any point during the billing cycle, with charges adjusted on a prorated basis.",
            Detailed => "Certainly. You may modify your subscription tier at any time under Billing Settings; any balance adjustment is calculated on a prorated basis.",
        },
    }
}

fn reply_zh(sc: ToneSampleScenario, tone: OnboardingToneVoice, length: OnboardingReplyLength) -> const u8[:] {
    match sc {
        Plan => match tone {
            Friendly => match length {
                Short => "当然可以！随时切换套餐，剩余天数会自动折算差价。",
                Balanced => "没问题！您可以随时切换订阅套餐，当月剩余天数的差价系统会自动按比例折算。",
                Detailed => "非常乐意为您解答！您随时可在「账单设置」中升级或变更套餐，升级立即生效，剩余周期费用会自动按天折算。",
            },
            Neutral => match length {
                Short => "可以，随时可变更套餐并按天折算差价。",
                Balanced => "可以。您可以随时调整当前套餐，剩余周期的费用差额将按比例自动折算。",
                Detailed => "可以。您可随时在「账单设置」中升级或降级套餐，变更立即生效，当前计费周期剩余天数会自动折算。",
            },
            Formal => match length {
                Short => "支持变更，套餐调整即时生效并按比例折算。",
                Balanced => "您好，计费周期内可随时变更订阅等级，相关费用将按剩余天数依比例折算调整。",
                Detailed => "您好，您可随时前往「账单设置」调整订阅方案；方案变更即时生效，差额将依据剩余账期按比例精确核算。",
            },
        },
        Refund => match tone {
            Friendly => match length {
                Short => "随时可取消！年付未使用的天数会在 5 个工作日内原路退回。",
                Balanced => "没有任何绑定限制！您随时可在账单页取消，年付方案的未使用余额会自动退还。",
                Detailed => "请放心！在「账单设置」一键即可取消订阅：月付方案将在当期结束停止续费，年付未使用天数将在 5 个工作日内退回。",
            },
            Neutral => match length {
                Short => "可随时取消；年付剩余未用额度按比例退还。",
                Balanced => "您可随时在账单设置中取消订阅，年付未使用的周期余额将在 5 个工作日内退回。",
                Detailed => "可随时在「账单设置」取消订阅。月付方案于当期结束终止；年付方案按剩余天数折算并在 5 个工作日内原路退款。",
            },
            Formal => match length {
                Short => "支持按周期终止订阅，年付结余按比例退还。",
                Balanced => "您可通过「账单设置」终止订阅服务；年付方案中未履约周期将按比例核算退回。",
                Detailed => "您可随时于「账单设置」提交终止申请。符合条件的年付按比例退款将在五个工作日内原路退回付款账户。",
            },
        },
        Security => match tone {
            Friendly => match length {
                Short => "全程加密存储于独立区域，通过 SOC 2 认证，绝不用于模型训练！",
                Balanced => "您的数据在所选区域内全程静态与传输加密，并且我们承诺绝不将客户数据用于模型训练。",
                Detailed => "非常好的问题！工作区数据采用 AES-256 加密存储于指定区域，已通过 SOC 2 Type II 审计，且执行零训练留存策略。",
            },
            Neutral => match length {
                Short => "在指定区域加密存储，已通过 SOC 2 Type II 认证。",
                Balanced => "数据在您选择的区域内受 SOC 2 Type II 安全管控与全程加密保护，零训练留存。",
                Detailed => "工作区数据采用 AES-256 静态加密与 TLS 1.3 传输加密存储于选定区域，符合 SOC 2 Type II 标准且不用于模型训练。",
            },
            Formal => match length {
                Short => "数据托管于通过 SOC 2 Type II 审计的隔离加密区域。",
                Balanced => "所有客户记录均托管于隔离合规区域，受 AES-256 加密与 SOC 2 Type II 内控体系保护。",
                Detailed => "客户数据托管于专属合规区域，严格执行静态 AES-256 加密、传输 TLS 1.3 加密及模型零数据留存策略。",
            },
        },
    }
}

fn reply_en(sc: ToneSampleScenario, tone: OnboardingToneVoice, length: OnboardingReplyLength) -> const u8[:] {
    match sc {
        Plan => sample_test_reply(tone, length),
        Refund => match tone {
            Friendly => match length {
                Short => "Cancel anytime! Unused days on annual plans are refunded within 5 business days.",
                Balanced => "No lock-in at all! You can cancel from Billing anytime, and unused annual credit is refunded automatically.",
                Detailed => "Happy to clarify! Cancel with one click under Billing — monthly plans stop at renewal, and annual plans refund unused days within 5 days.",
            },
            Neutral => match length {
                Short => "Cancel anytime; unused annual balance is refunded.",
                Balanced => "You can cancel from Billing at any time. Unused annual time is refunded within 5 business days.",
                Detailed => "Cancel anytime under Billing. Monthly subscriptions end at cycle close; annual plans receive a prorated refund within 5 business days.",
            },
            Formal => match length {
                Short => "Cancellations take effect per cycle; annual balances are refunded pro rata.",
                Balanced => "Subscriptions may be cancelled under Billing Settings; unused annual commitments are refunded on a prorated basis.",
                Detailed => "Subscriptions may be terminated at any time via Billing Settings. Eligible prorated annual refunds are issued within five business days.",
            },
        },
        Security => match tone {
            Friendly => match length {
                Short => "Encrypted in US or EU regions with SOC 2 Type II — never used for training!",
                Balanced => "Your data stays encrypted at rest and in transit in your chosen US or EU region, and we never train models on it.",
                Detailed => "Great question! Workspace data is AES-256 encrypted in US-East or EU-Central, SOC 2 Type II audited, with zero model training retention.",
            },
            Neutral => match length {
                Short => "Encrypted in US or EU regions; SOC 2 Type II certified.",
                Balanced => "Data is encrypted in your selected US or EU region under SOC 2 Type II controls, with zero training retention.",
                Detailed => "Workspace data is stored in US-East or EU-Central with AES-256 encryption, TLS 1.3 transport, SOC 2 Type II compliance, and zero training use.",
            },
            Formal => match length {
                Short => "Data resides in SOC 2 Type II audited US or EU regions with AES-256 encryption.",
                Balanced => "All customer records reside in isolated US or EU regions protected by AES-256 encryption and SOC 2 Type II controls.",
                Detailed => "Customer data is hosted in dedicated US or EU regions with AES-256 encryption at rest, TLS 1.3 in transit, and zero-retention model policies.",
            },
        },
    }
}

fn reply(sc: ToneSampleScenario, tone: OnboardingToneVoice, length: OnboardingReplyLength, ui: const kui_ui::Ui&) -> const u8[:] {
    if kui::tr(ui, "en", "zh") == "zh" {
        return reply_zh(sc, tone, length);
    }
    reply_en(sc, tone, length)
}

struct OnboardingToneValues {
    name: u8[..256] = [],
    tone: OnboardingToneVoice = OnboardingToneVoice.Neutral,
    length: OnboardingReplyLength = OnboardingReplyLength.Balanced,
    handover: bool = true,
    email: u8[..256] = [],
}

enum OnboardingToneEvent {
    Continue { values: OnboardingToneValues },
    Change { values: OnboardingToneValues },
    Back,
    Logout,
    OpenLegal { target: u8[..32] },
}

struct AliasItem {
    text: u8[..64] = [],
}

// --- String / Validation / Domain Helpers (onboarding_tone.rs:156-273) ---

fn is_ws(c: u8) -> bool {
    c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 11 || c == 12
}

fn trim_ascii(raw: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = raw.len;
    while lo < hi && is_ws(raw[lo]) { lo += 1; }
    while hi > lo && is_ws(raw[hi - 1]) { hi -= 1; }
    raw[lo..hi]
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    var n = min(s.len, 32);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(s.len, 128);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var n = min(s.len, 256);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn starts_with_bytes(hay: const u8[:], pfx: const u8[:]) -> bool {
    if pfx.len > hay.len { return false; }
    for i in 0..pfx.len {
        if hay[i] != pfx[i] { return false; }
    }
    true
}

fn eq_ascii_lower(a: const u8[:], lower_lit: const u8[:]) -> bool {
    if a.len != lower_lit.len { return false; }
    for i in 0..a.len {
        var ch = a[i];
        if ch >= 'A' && ch <= 'Z' { ch += 32; }
        if ch != lower_lit[i] { return false; }
    }
    true
}

fn is_ascii_alnum(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
}

// Validate a handover email address (`local@domain.tld`). Exact parity with onboarding_tone.rs:156-169.
fn is_valid_handover_email(raw: const u8[:]) -> bool {
    let s = trim_ascii(raw);
    if s.len == 0 { return false; }
    var at_pos: i64 = -1;
    for i in 0..s.len {
        let ch = s[i];
        if is_ws(ch) { return false; }
        if ch == '@' {
            if at_pos >= 0 { return false; }
            at_pos = i;
        }
    }
    if at_pos <= 0 || at_pos >= s.len - 1 { return false; }
    let rest = s[(at_pos + 1)..s.len];
    var parts: i64 = 1;
    var seg_len: i64 = 0;
    for i in 0..rest.len {
        if rest[i] == '.' {
            if seg_len == 0 { return false; }
            parts += 1;
            seg_len = 0;
        } else {
            seg_len += 1;
        }
    }
    if seg_len == 0 { return false; }
    parts >= 2
}

fn strip_scheme_and_path(domain: const u8[:]) -> const u8[:] {
    var s = trim_ascii(domain);
    if starts_with_bytes(s, "https://") {
        s = s[8..s.len];
    } else if starts_with_bytes(s, "http://") {
        s = s[7..s.len];
    }
    var stop = s.len;
    for i in 0..s.len {
        let ch = s[i];
        if ch == '/' || ch == '?' || ch == '#' || ch == ':' {
            stop = i;
            break;
        }
    }
    var lo: i64 = 0;
    var hi = stop;
    while lo < hi && s[lo] == '.' { lo += 1; }
    while hi > lo && s[hi - 1] == '.' { hi -= 1; }
    s[lo..hi]
}

fn clean_host(domain: const u8[:]) -> u8[..128] {
    var host = strip_scheme_and_path(domain);
    if starts_with_bytes(host, "www.") {
        host = host[4..host.len];
    }
    if host.len == 0 { return buf128("northwind.com"); }
    buf128(host)
}

fn is_common_subdomain(lbl: const u8[:]) -> bool {
    eq_ascii_lower(lbl, "www")
        || eq_ascii_lower(lbl, "docs")
        || eq_ascii_lower(lbl, "help")
        || eq_ascii_lower(lbl, "support")
        || eq_ascii_lower(lbl, "app")
        || eq_ascii_lower(lbl, "api")
        || eq_ascii_lower(lbl, "blog")
}

fn brand_from_domain(domain: const u8[:]) -> u8[..128] {
    let host = strip_scheme_and_path(domain);
    var lbl_lo: i64[16] = [0; 16];
    var lbl_hi: i64[16] = [0; 16];
    var lbl_count: i64 = 0;
    var pos: i64 = 0;
    while pos < host.len && lbl_count < 16 {
        while pos < host.len && host[pos] == '.' { pos += 1; }
        let start = pos;
        while pos < host.len && host[pos] != '.' { pos += 1; }
        if pos > start {
            lbl_lo[lbl_count] = start;
            lbl_hi[lbl_count] = pos;
            lbl_count += 1;
        }
    }
    if lbl_count == 0 { return buf128("Northwind"); }
    var chosen_idx: i64 = 0;
    if lbl_count >= 3 && is_common_subdomain(host[lbl_lo[0]..lbl_hi[0]]) {
        chosen_idx = 1;
    }
    let chosen = host[lbl_lo[chosen_idx]..lbl_hi[chosen_idx]];

    var out: u8[..128] = [];
    var wpos: i64 = 0;
    while wpos < chosen.len {
        while wpos < chosen.len && (chosen[wpos] == '-' || chosen[wpos] == '_') { wpos += 1; }
        let wstart = wpos;
        while wpos < chosen.len && chosen[wpos] != '-' && chosen[wpos] != '_' { wpos += 1; }
        if wpos > wstart {
            var has_alnum = false;
            for k in wstart..wpos {
                if is_ascii_alnum(chosen[k]) || chosen[k] >= 128 {
                    has_alnum = true;
                    break;
                }
            }
            if has_alnum {
                if out.len > 0 && out.len < 128 { out.push(' '); }
                for k in wstart..wpos {
                    if out.len >= 128 { break; }
                    var ch = chosen[k];
                    if k == wstart {
                        if ch >= 'a' && ch <= 'z' { ch -= 32; }
                    } else {
                        if ch >= 'A' && ch <= 'Z' { ch += 32; }
                    }
                    out.push(ch);
                }
            }
        }
    }
    if out.len == 0 { return buf128("Northwind"); }
    out
}

fn brand_initial(brand: const u8[:]) -> u8[..8] {
    var out: u8[..8] = [];
    var off: i64 = 0;
    while off < brand.len {
        let ch = brand[off];
        if is_ascii_alnum(ch) {
            var up = ch;
            if up >= 'a' && up <= 'z' { up -= 32; }
            out.push(up);
            return out;
        }
        if ch >= 128 {
            let _, nxt = kui_ui::utf8_next(brand, off);
            let span = min(nxt - off, 8);
            if span > 0 { out.append(brand[off..(off + span)]); return out; }
            off = nxt;
        } else {
            off += 1;
        }
    }
    out.push('N');
    out
}

// --- Visual Tokens (ObwTokens, exact parity with onboarding_tone.rs:275-342) ---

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
    focus: kgpui::Hsla,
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
            focus: pro.focus,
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
        focus: pro.focus,
    }
}

// --- Screen State, Builders & Runtime Mutators (onboarding_tone.rs:569-880) ---

struct OnboardingToneScreen {
    id_str: const u8[:] = "onboarding-tone",
    domain: u8[..128] = [],
    has_brand: bool = false,
    brand: u8[..128] = [],
    aliases: AliasItem[..8] = [],
    assistant_name: u8[..256] = [],
    explicit_name: bool = false,
    tone: OnboardingToneVoice = OnboardingToneVoice.Neutral,
    length: OnboardingReplyLength = OnboardingReplyLength.Balanced,
    scenario: ToneSampleScenario = ToneSampleScenario.Plan,
    handover: bool = true,
    handover_email: u8[..256] = [],
    explicit_handover_email: bool = false,
    account_email: u8[..128] = [],
    product: u8[..64] = [],
    layout: kui::AppShellLayout = kui::AppShellLayout.Inset,
    step: i64 = 3,
    steps: i64 = 4,
    show_back: bool = true,
    auto_focus: bool = false,
    did_auto_focus: bool = false,
    loading: bool = false,
    empty: bool = false,
    editors_init: bool = false,
    pending_name_sync: bool = false,
    pending_email_sync: bool = false,
    name_ed: kui::Editor = kui::Editor { id: 0, .. },
    email_ed: kui::Editor = kui::Editor { id: 0, .. },
    opened_at: f64 = -1.0,
    events: OnboardingToneEvent[..16] = [],
    toast_message: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn make_name_editor(base: u64, initial: const u8[:]) -> kui::Editor {
    var ed = kui::Editor {
        id: key(base, "name-ed"),
        mode: kui::InputMode.InlineSingle,
        placeholder: "",
        ..
    };
    ed.set_text(initial);
    ed
}

fn make_email_editor(base: u64, initial: const u8[:], disabled: bool) -> kui::Editor {
    var ed = kui::Editor {
        id: key(base, "email-ed"),
        mode: kui::InputMode.InlineSingle,
        placeholder: "",
        disabled: disabled,
        ..
    };
    ed.set_text(initial);
    ed
}

fn new(id_name: const u8[:] = "onboarding-tone") -> OnboardingToneScreen {
    let base = kui_ui::eid_hash(id_name);
    let domain = "northwind.com";
    let brand_name = brand_from_domain(domain);
    let asst_name = buf256(str(brand_name, " Assistant"));
    let ho_email = buf256(str("support@", domain));
    var aliases_list: AliasItem[..8] = [];
    aliases_list.push(AliasItem { text: buf64("Northwind Co.") });
    OnboardingToneScreen {
        id_str: id_name,
        domain: buf128(domain),
        has_brand: false,
        brand: [],
        aliases: aliases_list,
        assistant_name: asst_name,
        explicit_name: false,
        tone: OnboardingToneVoice.Neutral,
        length: OnboardingReplyLength.Balanced,
        scenario: ToneSampleScenario.Plan,
        handover: true,
        handover_email: ho_email,
        explicit_handover_email: false,
        account_email: buf128("alex@northwind.com"),
        product: buf64("Lumen"),
        layout: kui::AppShellLayout.Inset,
        step: 3,
        steps: 4,
        show_back: true,
        auto_focus: false,
        did_auto_focus: false,
        loading: false,
        empty: false,
        editors_init: true,
        pending_name_sync: false,
        pending_email_sync: false,
        name_ed: make_name_editor(base, asst_name),
        email_ed: make_email_editor(base, ho_email, false),
        opened_at: -1.0,
        events: [],
        toast_message: [],
        toast_timer: kui::ProToastTimer {},
    }
}

// --- All 16 Builders (onboarding_tone.rs:646-763) ---

fn with_domain(s_in: OnboardingToneScreen, domain: const u8[:]) -> OnboardingToneScreen {
    var s = s_in;
    s.domain = buf128(domain);
    let host = clean_host(s.domain);
    if !s.explicit_name && !s.has_brand {
        let b = brand_from_domain(host);
        s.assistant_name = buf256(str(b, " Assistant"));
        s.name_ed.set_text(s.assistant_name);
    }
    if !s.explicit_handover_email {
        s.handover_email = buf256(str("support@", host));
        s.email_ed.set_text(s.handover_email);
    }
    s
}

fn with_brand(s_in: OnboardingToneScreen, brand: const u8[:]) -> OnboardingToneScreen {
    var s = s_in;
    let trimmed = trim_ascii(brand);
    if !s.explicit_name && trimmed.len > 0 {
        s.assistant_name = buf256(str(trimmed, " Assistant"));
        s.name_ed.set_text(s.assistant_name);
    }
    s.has_brand = true;
    s.brand = buf128(brand);
    s
}

fn with_aliases(s_in: OnboardingToneScreen, aliases_in: const (const u8[:])[:]) -> OnboardingToneScreen {
    var s = s_in;
    s.aliases.resize(0);
    for a in aliases_in {
        if trim_ascii(a).len > 0 && s.aliases.len < 8 {
            s.aliases.push(AliasItem { text: buf64(a) });
        }
    }
    s
}

fn with_default_name(s_in: OnboardingToneScreen, name: const u8[:]) -> OnboardingToneScreen {
    var s = s_in;
    s.explicit_name = true;
    s.assistant_name = buf256(name);
    s.name_ed.set_text(s.assistant_name);
    s
}

fn with_default_tone(s_in: OnboardingToneScreen, tone: OnboardingToneVoice) -> OnboardingToneScreen {
    var s = s_in;
    s.tone = tone;
    s
}

fn with_default_length(s_in: OnboardingToneScreen, length: OnboardingReplyLength) -> OnboardingToneScreen {
    var s = s_in;
    s.length = length;
    s
}

fn with_default_handover(s_in: OnboardingToneScreen, handover: bool) -> OnboardingToneScreen {
    var s = s_in;
    s.handover = handover;
    s.email_ed.disabled = !handover;
    s
}

fn with_default_email(s_in: OnboardingToneScreen, email: const u8[:]) -> OnboardingToneScreen {
    var s = s_in;
    s.explicit_handover_email = true;
    s.handover_email = buf256(email);
    s.email_ed.set_text(s.handover_email);
    s
}

fn with_email(s_in: OnboardingToneScreen, email: const u8[:]) -> OnboardingToneScreen {
    var s = s_in;
    s.account_email = buf128(email);
    s
}

fn with_product(s_in: OnboardingToneScreen, product: const u8[:]) -> OnboardingToneScreen {
    var s = s_in;
    s.product = buf64(product);
    s
}

fn with_layout(s_in: OnboardingToneScreen, layout: kui::AppShellLayout) -> OnboardingToneScreen {
    var s = s_in;
    s.layout = layout;
    s
}

fn with_step(s_in: OnboardingToneScreen, step: i64, steps: i64) -> OnboardingToneScreen {
    var s = s_in;
    s.step = max(1, step);
    s.steps = max(s.step, steps);
    s
}

fn with_show_back(s_in: OnboardingToneScreen, show: bool) -> OnboardingToneScreen {
    var s = s_in;
    s.show_back = show;
    s
}

fn with_auto_focus(s_in: OnboardingToneScreen, auto_focus: bool) -> OnboardingToneScreen {
    var s = s_in;
    s.auto_focus = auto_focus;
    s
}

fn with_loading(s_in: OnboardingToneScreen, loading: bool) -> OnboardingToneScreen {
    var s = s_in;
    s.loading = loading;
    s
}

fn with_empty(s_in: OnboardingToneScreen, empty: bool) -> OnboardingToneScreen {
    var s = s_in;
    s.empty = empty;
    s
}

// --- Event Queue & Toast Helpers ---

fn emit_event(s: OnboardingToneScreen&, ev: OnboardingToneEvent) {
    if s.events.len >= 16 {
        for i in 0..15 {
            s.events[i] = s.events[i + 1];
        }
        s.events[15] = ev;
    } else {
        s.events.push(ev);
    }
}

fn clear_events(s: OnboardingToneScreen&) {
    s.events.resize(0);
}

fn show_toast(s: OnboardingToneScreen&, message: const u8[:]) {
    s.toast_message = buf128(message);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Runtime Queries & Mutators (onboarding_tone.rs:766-880) ---

fn values(s: const OnboardingToneScreen&) -> OnboardingToneValues {
    OnboardingToneValues {
        name: buf256(trim_ascii(s.assistant_name)),
        tone: s.tone,
        length: s.length,
        handover: s.handover,
        email: buf256(trim_ascii(s.handover_email)),
    }
}

fn set_tone(s: OnboardingToneScreen&, tone: OnboardingToneVoice) {
    if s.tone != tone {
        s.tone = tone;
        let vals = s.values();
        s.emit_event(OnboardingToneEvent.Change { values: vals });
    }
}

fn set_length(s: OnboardingToneScreen&, length: OnboardingReplyLength) {
    if s.length != length {
        s.length = length;
        let vals = s.values();
        s.emit_event(OnboardingToneEvent.Change { values: vals });
    }
}

fn set_handover(s: OnboardingToneScreen&, enabled: bool) {
    if s.handover != enabled {
        s.handover = enabled;
        s.email_ed.disabled = !enabled;
        let vals = s.values();
        s.emit_event(OnboardingToneEvent.Change { values: vals });
    }
}

fn set_assistant_name(s: OnboardingToneScreen&, name: const u8[:]) {
    s.assistant_name = buf256(name);
    s.name_ed.set_text(s.assistant_name);
    s.pending_name_sync = true;
    let vals = s.values();
    s.emit_event(OnboardingToneEvent.Change { values: vals });
}

fn set_handover_email(s: OnboardingToneScreen&, email: const u8[:]) {
    s.handover_email = buf256(email);
    s.email_ed.set_text(s.handover_email);
    s.pending_email_sync = true;
    let vals = s.values();
    s.emit_event(OnboardingToneEvent.Change { values: vals });
}

fn can_submit(s: const OnboardingToneScreen&) -> bool {
    let vals = s.values();
    vals.name.len > 0 && (!vals.handover || is_valid_handover_email(vals.email))
}

fn submit(s: OnboardingToneScreen&) -> bool {
    if !s.can_submit() { return false; }
    let vals = s.values();
    s.emit_event(OnboardingToneEvent.Continue { values: vals });
    true
}

fn is_loading(s: const OnboardingToneScreen&) -> bool {
    s.loading
}

fn set_loading(s: OnboardingToneScreen&, loading: bool) {
    s.loading = loading;
}

fn is_empty(s: const OnboardingToneScreen&) -> bool {
    s.empty
}

fn set_empty(s: OnboardingToneScreen&, empty: bool) {
    s.empty = empty;
}

fn resolved_brand(s: const OnboardingToneScreen&) -> u8[..128] {
    if s.has_brand {
        let trimmed = trim_ascii(s.brand);
        if trimmed.len > 0 { return buf128(trimmed); }
    }
    brand_from_domain(s.domain)
}

fn set_scenario(s: OnboardingToneScreen&, sc: ToneSampleScenario) {
    s.scenario = sc;
}

// --- Element ID Helpers ---

fn tone_opt_eid(base: u64, opt: OnboardingToneVoice) -> u64 {
    match opt {
        Friendly => key(base, "tone-friendly"),
        Neutral => key(base, "tone-neutral"),
        Formal => key(base, "tone-formal"),
    }
}

fn tone_rail_eid(base: u64, opt: OnboardingToneVoice) -> u64 {
    match opt {
        Friendly => key(base, "tone-rail-friendly"),
        Neutral => key(base, "tone-rail-neutral"),
        Formal => key(base, "tone-rail-formal"),
    }
}

fn len_opt_eid(base: u64, opt: OnboardingReplyLength) -> u64 {
    match opt {
        Short => key(base, "len-short"),
        Balanced => key(base, "len-balanced"),
        Detailed => key(base, "len-detailed"),
    }
}

fn len_rail_eid(base: u64, opt: OnboardingReplyLength) -> u64 {
    match opt {
        Short => key(base, "len-rail-short"),
        Balanced => key(base, "len-rail-balanced"),
        Detailed => key(base, "len-rail-detailed"),
    }
}

fn scen_tab_eid(base: u64, sc: ToneSampleScenario) -> u64 {
    match sc {
        Plan => key(base, "pv-scen-plan"),
        Refund => key(base, "pv-scen-refund"),
        Security => key(base, "pv-scen-security"),
    }
}

// --- Key Classification Helpers ---

fn is_prev_arrow_key(kname: const u8[:]) -> bool {
    kname == "Left" || kname == "left" || kname == "ArrowLeft"
        || kname == "Up" || kname == "up" || kname == "ArrowUp"
}

fn is_next_arrow_key(kname: const u8[:]) -> bool {
    kname == "Right" || kname == "right" || kname == "ArrowRight"
        || kname == "Down" || kname == "down" || kname == "ArrowDown"
}

fn is_enter_key(kname: const u8[:]) -> bool {
    kname == "Return" || kname == "Enter"
}

fn is_tone_group_focused(ui: const kui_ui::Ui&, base: u64) -> bool {
    let f = ui.focused_eid;
    if f == 0 { return false; }
    f == key(base, "tone-group")
        || f == tone_opt_eid(base, OnboardingToneVoice.Friendly)
        || f == tone_opt_eid(base, OnboardingToneVoice.Neutral)
        || f == tone_opt_eid(base, OnboardingToneVoice.Formal)
}

fn is_len_group_focused(ui: const kui_ui::Ui&, base: u64) -> bool {
    let f = ui.focused_eid;
    if f == 0 { return false; }
    f == key(base, "length-group")
        || f == len_opt_eid(base, OnboardingReplyLength.Short)
        || f == len_opt_eid(base, OnboardingReplyLength.Balanced)
        || f == len_opt_eid(base, OnboardingReplyLength.Detailed)
}

// --- Persistent Editor Sync & Input Processing ---

fn ensure_editors(s: OnboardingToneScreen&, ui: kui_ui::Ui&, base: u64) -> bool {
    let expected_name_id = key(base, "name-ed");
    let expected_email_id = key(base, "email-ed");
    if !s.editors_init || s.name_ed.id != expected_name_id || s.email_ed.id != expected_email_id {
        s.name_ed = make_name_editor(base, s.assistant_name);
        s.email_ed = make_email_editor(base, s.handover_email, !s.handover);
        s.editors_init = true;
        s.pending_name_sync = false;
        s.pending_email_sync = false;
    } else {
        if s.pending_name_sync {
            s.name_ed.set_text(s.assistant_name);
            s.pending_name_sync = false;
        }
        if s.pending_email_sync {
            s.email_ed.set_text(s.handover_email);
            s.pending_email_sync = false;
        }
        s.email_ed.disabled = !s.handover;
    }

    if s.auto_focus && !s.did_auto_focus && !s.loading && !s.empty {
        s.did_auto_focus = true;
        ui.set_focus(s.name_ed.id, false);
    }

    var submitted = false;
    if !s.loading && !s.empty {
        let name_ev = s.name_ed.edit_input(ui);
        if name_ev == kui::EditEvent.Changed || s.name_ed.text_value() != s.assistant_name[..] {
            s.assistant_name = buf256(s.name_ed.text_value());
            let vals = s.values();
            s.emit_event(OnboardingToneEvent.Change { values: vals });
        }
        if name_ev == kui::EditEvent.Submitted {
            if s.submit() {
                s.show_toast(kui::tr(ui, "Assistant voice saved — ready to go live", "语气配置已保存，正在进入上线步骤"));
                submitted = true;
            }
        }

        let email_ev = s.email_ed.edit_input(ui);
        if email_ev == kui::EditEvent.Changed || s.email_ed.text_value() != s.handover_email[..] {
            s.handover_email = buf256(s.email_ed.text_value());
            let vals = s.values();
            s.emit_event(OnboardingToneEvent.Change { values: vals });
        }
        if email_ev == kui::EditEvent.Submitted && !submitted {
            if s.submit() {
                s.show_toast(kui::tr(ui, "Assistant voice saved — ready to go live", "语气配置已保存，正在进入上线步骤"));
                submitted = true;
            }
        }
    }
    submitted
}

// --- Skeleton & Decorative Preview Primitives (onboarding_tone.rs:2367-2792) ---

fn sk_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(4.0).bg(bg)
}

fn sk_sq(ui: kui_ui::Ui&, side: f32, rad: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).size(side).flex_none().rounded(rad).bg(bg)
}

fn sk_sq_rect(ui: kui_ui::Ui&, w_px: f32, h_px: f32, rad: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(rad).bg(bg)
}

fn obw_agent_mark_row(ui: kui_ui::Ui&, cells: bool[9], r: i64, color: kgpui::Hsla, full: bool) -> kui_ui::El {
    var row_el = kui_ui::div(ui).flex_row().items_center().gap(1.5);
    for c in 0..3 {
        let on = full || cells[r * 3 + c];
        row_el = row_el.child(
            kui_ui::div(ui).size(3.0).rounded(0.75).bg(if on { color } else { kgpui::transparent_black() })
        );
    }
    row_el
}

fn obw_agent_mark(ui: kui_ui::Ui&, seed: const u8[:], color: kgpui::Hsla, full: bool) -> kui_ui::El {
    let cells = kui::agent_pixel_cells(seed);
    var grid = kui_ui::div(ui).size(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        grid = grid.child(obw_agent_mark_row(ui, cells, r, color, full));
    }
    grid
}

fn render_side_nav_item(ui: kui_ui::Ui&, w_bar: f32, compact_side: bool, pal: ObwTokens) -> kui_ui::El {
    var row = kui_ui::div(ui).flex_row().items_center().gap(10.0).child(sk_sq(ui, 10.0, 3.0, pal.sk));
    if !compact_side {
        row = row.child(sk_bar(ui, w_bar, 8.0, pal.sk));
    }
    row
}

fn render_side_nav_group(ui: kui_ui::Ui&, grp_idx: i64, compact_side: bool, pal: ObwTokens) -> kui_ui::El {
    let g = grp_idx % 7;
    let off = SIDE_NAV_OFFSETS[g];
    let cnt = SIDE_NAV_COUNTS[g];
    var nav = kui_ui::div(ui).flex_col().gap(12.0);
    if compact_side {
        nav = nav.items_center();
    } else {
        nav = nav.px_pad(4.0).child(sk_bar(ui, 30.0, 6.0, pal.sk));
    }
    for k in 0..cnt {
        nav = nav.child(render_side_nav_item(ui, SIDE_NAV_WIDTHS[off + k], compact_side, pal));
    }
    nav
}

fn render_alias_pill(ui: kui_ui::Ui&, alias_text: const u8[:], pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .max_w(140.0)
        .h(18.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(pal.blue.opacity(0.10))
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, alias_text)
                .text_size(11.0)
                .font_medium()
                .text_color(pal.blue)
                .truncate()
        )
}

fn render_body_top_bar(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .px_pad(16.0)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, pal.faint))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Overview", "概览"))
                        .text_size(13.0)
                        .font_medium()
                        .text_color(pal.muted)
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .size(28.0)
                        .rounded(6.0)
                        .bg(pal.side)
                        .border_1()
                        .border_color(pal.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Thread, 14.0, pal.faint))
                )
                .child(
                    kui_ui::div(ui)
                        .size(28.0)
                        .rounded(6.0)
                        .bg(pal.side)
                        .border_1()
                        .border_color(pal.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_svg(ui, HELP_CIRCLE_SVG, 14.0, 24.0, pal.faint))
                )
        )
}

fn render_skeleton_tab_item(ui: kui_ui::Ui&, w_lbl: f32, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .h(28.0)
        .pl(10.0)
        .pr(12.0)
        .rounded(7.0)
        .border_1()
        .border_color(pal.line)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(sk_sq(ui, 10.0, 3.0, pal.sk))
        .child(sk_bar(ui, w_lbl, 8.0, pal.sk))
}

fn render_skeleton_tabs(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    let widths: f32[4] = [96.0, 72.0, 112.0, 88.0];
    var strip = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(10.0)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .items_center()
        .gap(8.0);
    for i in 0..4 {
        strip = strip.child(render_skeleton_tab_item(ui, widths[i], pal));
    }
    strip
}

fn render_skeleton_kpi_card(ui: kui_ui::Ui&, w_lbl: f32, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(82.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .flex_col()
        .gap(14.0)
        .child(sk_bar(ui, w_lbl, 8.0, pal.sk))
        .child(sk_sq_rect(ui, 44.0, 16.0, 5.0, pal.sk))
}

fn render_skeleton_kpis(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    let widths: f32[3] = [64.0, 52.0, 72.0];
    var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
    for i in 0..3 {
        row = row.child(render_skeleton_kpi_card(ui, widths[i], pal));
    }
    row
}

fn render_section(ui: kui_ui::Ui&, has_title: bool, title: const u8[:], card: kui_ui::El, pal: ObwTokens) -> kui_ui::El {
    let heading_el = if has_title {
        kui_ui::text_el(ui, title)
            .text_size(14.0)
            .line_height(14.0)
            .font_medium()
            .text_color(pal.ink)
    } else {
        sk_bar(ui, 68.0, 10.0, pal.sk)
    };
    let head = kui_ui::div(ui)
        .min_h(28.0)
        .flex_col()
        .gap(8.0)
        .child(heading_el)
        .child(sk_bar(ui, 246.0, 8.0, pal.sk));
    kui_ui::div(ui).w_full().flex_col().gap(14.0).child(head).child(card)
}

fn render_chart_hairline(ui: kui_ui::Ui&, top_y: f32, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .absolute()
        .left(0.0)
        .right(0.0)
        .top(top_y)
        .h(1.0)
        .bg(pal.line)
}

fn render_chart_bar(ui: kui_ui::Ui&, pct: f32, max_bar_h: f32, pal: ObwTokens) -> kui_ui::El {
    let h_px = ((pct * max_bar_h + 0.5) as i64) * 1.0;
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(h_px)
        .rounded_tl(3.0)
        .rounded_tr(3.0)
        .bg(pal.sk)
}

fn render_conversations_chart(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    let max_bar_h: f32 = 176.0;
    let fracs: f32[4] = [0.0, 0.25, 0.50, 0.75];
    var plot_bars = kui_ui::div(ui)
        .relative()
        .flex_1()
        .min_w_0()
        .h_full()
        .pb(4.0)
        .flex_row()
        .items_end()
        .gap(6.0);
    for fi in 0..4 {
        plot_bars = plot_bars.child(render_chart_hairline(ui, fracs[fi] * max_bar_h, pal));
    }
    for bi in 0..28 {
        plot_bars = plot_bars.child(render_chart_bar(ui, CHART_BAR_PCTS[bi], max_bar_h, pal));
    }

    var y_ticks = kui_ui::div(ui)
        .h_full()
        .pb(4.0)
        .flex_col()
        .justify_between();
    for _ in 0..5 {
        y_ticks = y_ticks.child(sk_bar(ui, 26.0, 8.0, pal.sk));
    }

    kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(36.0)
                .px_pad(14.0)
                .border_b_1()
                .border_color(pal.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 88.0, 8.0, pal.sk))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(210.0)
                .pt(14.0)
                .pb(12.0)
                .px_pad(14.0)
                .flex_row()
                .gap(14.0)
                .child(y_ticks)
                .child(plot_bars)
        )
}

fn table_cell(ui: kui_ui::Ui&, has_w: bool, w_px: f32, centered: bool, pal: ObwTokens, child_el: kui_ui::El) -> kui_ui::El {
    var cell = kui_ui::div(ui).h_full().flex_row().items_center().child(child_el);
    if has_w {
        cell = cell.w(w_px).flex_none().border_r_1().border_color(pal.line);
    } else {
        cell = cell.flex_1().min_w_0();
    }
    if centered {
        cell = cell.justify_center();
    } else {
        cell = cell.px_pad(12.0);
    }
    cell
}

fn render_knowledge_skel_row(ui: kui_ui::Ui&, row_idx: i64, pal: ObwTokens) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().h(34.0).flex_row();
    if row_idx < 4 {
        row = row.border_b_1().border_color(pal.line);
    }
    row
        .child(table_cell(ui, true, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(table_cell(
            ui, true, 200.0, false, pal,
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 104.0, 8.0, pal.sk))
        ))
        .child(table_cell(
            ui, true, 120.0, false, pal,
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 52.0, 8.0, pal.sk))
        ))
        .child(table_cell(
            ui, false, 0.0, false, pal,
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 104.0, 8.0, pal.sk))
        ))
}

fn render_knowledge_table(ui: kui_ui::Ui&, domain: const u8[:], initial: const u8[:], pal: ObwTokens) -> kui_ui::El {
    let header = kui_ui::div(ui)
        .w_full()
        .h(36.0)
        .bg(pal.side)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .child(table_cell(ui, true, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(table_cell(ui, true, 200.0, false, pal, sk_bar(ui, 56.0, 8.0, pal.sk)))
        .child(table_cell(ui, true, 120.0, false, pal, sk_bar(ui, 40.0, 8.0, pal.sk)))
        .child(table_cell(ui, false, 0.0, false, pal, sk_bar(ui, 72.0, 8.0, pal.sk)));

    let first_row = kui_ui::div(ui)
        .w_full()
        .h(34.0)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .child(table_cell(ui, true, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(table_cell(
            ui, true, 200.0, false, pal,
            kui_ui::div(ui)
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .size(15.0)
                        .flex_none()
                        .rounded(4.0)
                        .bg(pal.dark_fill)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::text_el(ui, initial).text_size(9.0).font_medium().text_color(pal.on_dark))
                )
                .child(
                    kui_ui::text_el(ui, domain)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(pal.ink)
                        .truncate()
                )
        ))
        .child(table_cell(
            ui, true, 120.0, false, pal,
            kui_ui::div(ui)
                .h(18.0)
                .px_pad(6.0)
                .rounded(5.0)
                .bg(pal.blue.opacity(0.10))
                .flex_row()
                .items_center()
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Learning", "学习中")).text_size(11.0).font_medium().text_color(pal.blue))
        ))
        .child(table_cell(
            ui, false, 0.0, false, pal,
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 104.0, 8.0, pal.sk))
        ));

    var tbl = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(first_row);

    for idx in 0..5 {
        tbl = tbl.child(render_knowledge_skel_row(ui, idx, pal));
    }
    tbl
}

fn render_trailing_skel_row(ui: kui_ui::Ui&, row_idx: i64, pal: ObwTokens) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().h(34.0).flex_row();
    if row_idx < 5 {
        row = row.border_b_1().border_color(pal.line);
    }
    row
        .child(table_cell(ui, true, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(table_cell(
            ui, true, 200.0, false, pal,
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 118.0, 8.0, pal.sk))
        ))
        .child(table_cell(ui, true, 120.0, false, pal, sk_bar(ui, 48.0, 8.0, pal.sk)))
        .child(table_cell(ui, false, 0.0, false, pal, sk_bar(ui, 88.0, 8.0, pal.sk)))
}

fn render_trailing_skeleton_table(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    var tbl = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_col();
    for idx in 0..6 {
        tbl = tbl.child(render_trailing_skel_row(ui, idx, pal));
    }
    tbl
}

fn render_pair_card(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(178.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .flex_col()
        .gap(14.0)
        .child(sk_bar(ui, 88.0, 8.0, pal.sk))
        .child(sk_bar(ui, 158.0, 8.0, pal.sk))
}

fn render_scenario_tab(
    ui: kui_ui::Ui&,
    base: u64,
    sc: ToneSampleScenario,
    active_sc: ToneSampleScenario,
    pill_ready: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    let sid = scen_tab_eid(base, sc);
    let on = sc == active_sc;
    let hov = ui.is_hovered(sid);
    let lbl = sc.label(ui);
    var tab = kui_ui::div(ui)
        .id_u64(sid)
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .selected(on)
        .tab_index(0)
        .relative()
        .h(22.0)
        .px_pad(8.0)
        .rounded(5.0)
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(11.5)
                .font_medium()
                .text_color(if on || hov { pal.ink } else { pal.muted })
        );
    if on && !pill_ready {
        tab = tab.bg(pal.card).border_1().border_color(pal.line);
    }
    tab
}

// --- Left Form Sub-Builders (extracted outside loops for compiler safety) ---

fn render_step_dash(ui: kui_ui::Ui&, on: bool, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .w(16.0)
        .h(3.0)
        .rounded(2.0)
        .bg(if on { pal.dark_fill } else { pal.line })
}

fn render_tone_option(
    ui: kui_ui::Ui&,
    base: u64,
    opt: OnboardingToneVoice,
    active_tone: OnboardingToneVoice,
    pill_ready: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    let tid = tone_opt_eid(base, opt);
    let checked = opt == active_tone;
    let hov = ui.is_hovered(tid);
    let lbl = opt.label(ui);
    var el = kui_ui::div(ui)
        .id_u64(tid)
        .role(kgpui::Role.RadioButton)
        .aria_label(lbl)
        .checked(checked)
        .tab_index(if checked { 0 } else { -1 })
        .relative()
        .flex_1()
        .min_w_0()
        .h(30.0)
        .px_pad(10.0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_medium()
                .text_color(if checked || hov { pal.ink } else { pal.muted })
        );
    if checked && !pill_ready {
        el = el.bg(pal.card).border_1().border_color(pal.line);
        if !pal.dark { el = el.shadow_sm(); }
    }
    el
}

fn render_tone_rail_hit(ui: kui_ui::Ui&, base: u64, opt: OnboardingToneVoice) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(tone_rail_eid(base, opt))
        .flex_1()
        .h_full()
        .cursor_pointer()
}

fn render_length_option(
    ui: kui_ui::Ui&,
    base: u64,
    opt: OnboardingReplyLength,
    active_len: OnboardingReplyLength,
    pill_ready: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    let lid = len_opt_eid(base, opt);
    let checked = opt == active_len;
    let hov = ui.is_hovered(lid);
    let lbl = opt.label(ui);
    var el = kui_ui::div(ui)
        .id_u64(lid)
        .role(kgpui::Role.RadioButton)
        .aria_label(lbl)
        .checked(checked)
        .tab_index(if checked { 0 } else { -1 })
        .relative()
        .flex_1()
        .min_w_0()
        .h(30.0)
        .px_pad(10.0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_medium()
                .text_color(if checked || hov { pal.ink } else { pal.muted })
        );
    if checked && !pill_ready {
        el = el.bg(pal.card).border_1().border_color(pal.line);
        if !pal.dark { el = el.shadow_sm(); }
    }
    el
}

fn render_length_rail_hit(ui: kui_ui::Ui&, base: u64, opt: OnboardingReplyLength) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(len_rail_eid(base, opt))
        .flex_1()
        .h_full()
        .cursor_pointer()
}

// Axis track with spring-animated blue fill bar AND 10x10 bordered circular thumb knob.
fn render_axis_track(
    ui: kui_ui::Ui&,
    track_id: u64,
    thumb_id: u64,
    pos: f32,
    pal: ObwTokens,
    hits_row: kui_ui::El,
) -> kui_ui::El {
    let clamped = kui_ui::clamp01(pos);
    kui_ui::div(ui)
        .id_u64(track_id)
        .relative()
        .w_full()
        .h(12.0)
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(4.0)
                .rounded_full()
                .bg(pal.line)
                .overflow_hidden()
                .flex_row()
                .child(
                    kui_ui::div(ui)
                        .w_pct(clamped)
                        .h_full()
                        .rounded_full()
                        .bg(pal.blue)
                )
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .child(kui_ui::div(ui).w_pct(clamped).h(1.0).flex_none())
                .child(
                    kui_ui::div(ui)
                        .id_u64(thumb_id)
                        .ml(-5.0)
                        .size(10.0)
                        .flex_none()
                        .rounded_full()
                        .bg(pal.card)
                        .border_2()
                        .border_color(pal.blue)
                )
        )
        .child(hits_row)
}

// --- Top Bar & Footer (onboarding_tone.rs:973-1110) ---

fn render_top_bar(s: const OnboardingToneScreen&, ui: kui_ui::Ui&, base: u64, narrow: bool, pal: ObwTokens) -> kui_ui::El {
    let back_id = key(base, "back");
    let logout_id = key(base, "logout");
    let back_hov = ui.is_hovered(back_id);
    let logout_hov = ui.is_hovered(logout_id);

    var left_grp = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .mr(4.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_svg(ui, LUMEN_MARK_SVG, 20.0, 24.0, pal.dark_fill))
        );
    if s.show_back {
        let back_lbl = kui::tr(ui, "Back", "返回");
        left_grp = left_grp.child(
            kui_ui::div(ui)
                .id_u64(back_id)
                .role(kgpui::Role.Button)
                .aria_label(back_lbl)
                .tab_index(0)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .rounded(6.0)
                .bg(pal.card)
                .border_1()
                .border_color(if back_hov { pal.line_firm } else { pal.line })
                .focus_ring(pal.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(6.0)
                .whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowLeft, 14.0, pal.faint))
                .child(kui_ui::text_el(ui, back_lbl).text_size(13.0).font_medium().text_color(pal.ink))
        );
    }

    var right_grp = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !narrow {
        right_grp = right_grp.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(4.0)
                .whitespace_nowrap()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Logged in as", "当前登录"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(pal.faint)
                )
                .child(
                    kui_ui::text_el(ui, s.account_email)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(pal.muted)
                )
        );
    }
    let logout_lbl = kui::tr(ui, "Log out", "退出登录");
    right_grp = right_grp.child(
        kui_ui::div(ui)
            .id_u64(logout_id)
            .role(kgpui::Role.Button)
            .aria_label(logout_lbl)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .rounded(6.0)
            .bg(pal.card)
            .border_1()
            .border_color(if logout_hov { pal.line_firm } else { pal.line })
            .focus_ring(pal.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(6.0)
            .whitespace_nowrap()
            .child(kui::pro_svg(ui, LOGOUT_SVG, 14.0, 24.0, pal.faint))
            .child(kui_ui::text_el(ui, logout_lbl).text_size(13.0).font_medium().text_color(pal.ink))
    );

    kui_ui::div(ui)
        .w_full()
        .h(56.0)
        .flex_none()
        .pl(if narrow { 16.0 } else { 24.0 })
        .pr(if narrow { 16.0 } else { 20.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(left_grp)
        .child(right_grp)
}

fn render_footer(s: const OnboardingToneScreen&, ui: kui_ui::Ui&, base: u64, narrow: bool, pal: ObwTokens) -> kui_ui::El {
    let terms_id = key(base, "terms");
    let priv_id = key(base, "privacy");
    let t_hov = ui.is_hovered(terms_id);
    let p_hov = ui.is_hovered(priv_id);
    let terms_lbl = kui::tr(ui, "Terms", "条款");
    let priv_lbl = kui::tr(ui, "Privacy", "隐私");

    kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .bg(pal.bg)
        .px_pad(if narrow { 20.0 } else { 24.0 })
        .flex_row()
        .items_center()
        .gap(16.0)
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, str("© 2026 ", s.product))
                .text_size(12.0)
                .line_height(16.0)
                .text_color(pal.faint)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(terms_id)
                .role(kgpui::Role.Button)
                .aria_label(terms_lbl)
                .tab_index(0)
                .cursor_pointer()
                .focus_ring(pal.focus)
                .child(
                    kui_ui::text_el(ui, terms_lbl)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(if t_hov { pal.muted } else { pal.faint })
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(priv_id)
                .role(kgpui::Role.Button)
                .aria_label(priv_lbl)
                .tab_index(0)
                .cursor_pointer()
                .focus_ring(pal.focus)
                .child(
                    kui_ui::text_el(ui, priv_lbl)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(if p_hov { pal.muted } else { pal.faint })
                )
        )
}

// --- Full Right-Hand Live Dashboard Preview (onboarding_tone.rs:1113-1663) ---

fn render_dashboard_preview(
    s: const OnboardingToneScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    preview_left: f32,
    compact_side: bool,
    offset_y: f32,
    live_name: const u8[:],
    live_email: const u8[:],
    pal: ObwTokens,
) -> kui_ui::El {
    let is_flat = s.layout == kui::AppShellLayout.Flat;
    let brand = s.resolved_brand();
    let initial = brand_initial(brand);
    let host = clean_host(s.domain);

    let trimmed_name = trim_ascii(live_name);
    let display_name = if trimmed_name.len == 0 {
        buf256(str(brand, " Assistant"))
    } else {
        buf256(trimmed_name)
    };

    let trimmed_email = trim_ascii(live_email);
    let shown_email = if trimmed_email.len == 0 {
        buf256(str("support@", host))
    } else {
        buf256(trimmed_email)
    };

    // Sidebar (.ui-obw-side): 232px desktop, 52px compact_side (<= 1120px), 14 nav groups
    var ws_row = kui_ui::div(ui)
        .h(32.0)
        .rounded(8.0)
        .flex_row()
        .items_center();
    if compact_side {
        ws_row = ws_row.justify_center();
    } else {
        ws_row = ws_row.ml(-4.0).mr(-4.0).px_pad(8.0).gap(8.0);
    }
    ws_row = ws_row.child(
        kui_ui::div(ui)
            .size(16.0)
            .flex_none()
            .rounded(4.0)
            .bg(pal.dark_fill)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, initial).text_size(10.0).font_medium().text_color(pal.on_dark))
    );
    if !compact_side {
        ws_row = ws_row
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .child(kui_ui::text_el(ui, brand).text_size(13.0).font_medium().text_color(pal.ink).truncate())
            )
            .child(kui_ui::div(ui).size(4.0).flex_none().rounded_full().bg(pal.faint.opacity(0.6)));
    }

    var side = kui_ui::div(ui)
        .id_u64(key(base, "pv-side"))
        .w(if compact_side { 52.0 } else { 232.0 })
        .flex_none()
        .py_pad(10.0)
        .px_pad(if compact_side { 8.0 } else { 12.0 })
        .flex_col()
        .gap(22.0)
        .child(ws_row);
    if is_flat {
        side = side.bg(pal.side).border_r_1().border_color(pal.line);
    }
    for gi in 0..14 {
        side = side.child(render_side_nav_group(ui, gi, compact_side, pal));
    }

    // Agent summary card (above fold, matches onboarding_tone.rs:1215-1324)
    var aka_row = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(6.0);
    if s.aliases.len > 0 {
        aka_row = aka_row.child(
            kui_ui::div(ui)
                .mr(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Also answers to", "同时响应简称")).text_size(12.0).text_color(pal.faint))
        );
        let alias_cap = min(s.aliases.len, 3);
        for ai in 0..alias_cap {
            aka_row = aka_row.child(render_alias_pill(ui, s.aliases[ai].text, pal));
        }
    } else {
        aka_row = aka_row
            .child(sk_bar(ui, 88.0, 8.0, pal.sk))
            .child(sk_sq_rect(ui, 56.0, 16.0, 5.0, pal.sk));
    }

    let agent_greet = if kui::tr(ui, "en", "zh") == "zh" {
        str("你好，我是 ", display_name, "，欢迎随时咨询产品功能、订阅套餐或账户问题。")
    } else {
        str("Hi, I'm ", display_name, " – ask me anything about our products, plans or your account.")
    };

    let agent_card = kui_ui::div(ui)
        .w_full()
        .h(168.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .h(28.0)
                .max_w(420.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(obw_agent_mark(ui, display_name, pal.mark, false))
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .child(kui_ui::text_el(ui, display_name).text_size(13.0).font_medium().text_color(pal.ink).truncate())
                )
                .child(
                    kui_ui::div(ui)
                        .ml(2.0)
                        .h(18.0)
                        .px_pad(6.0)
                        .rounded(5.0)
                        .bg(pal.line)
                        .flex_row()
                        .items_center()
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Draft", "草稿")).text_size(11.0).font_medium().text_color(pal.muted))
                )
        )
        .child(
            kui_ui::div(ui)
                .max_w(420.0)
                .min_h(52.0)
                .px_pad(14.0)
                .py_pad(10.0)
                .rounded_tl(4.0)
                .rounded_tr(12.0)
                .rounded_br(12.0)
                .rounded_bl(12.0)
                .bg(pal.side)
                .border_1()
                .border_color(pal.line)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, agent_greet).text_size(13.0).line_height(20.0).text_color(pal.ink))
        )
        .child(aka_row);

    let knowledge_card = render_knowledge_table(ui, host, initial, pal);

    // Live Test chat card (.ui-obw-chat) framed at offset_y = -946px
    let question_text = s.scenario.question(ui);
    let reply_text = s.scenario.reply(s.tone, s.length, ui);
    let reply_tx_key: i64 = tone_index(s.tone) * 9 + length_index(s.length) * 3 + scenario_index(s.scenario);

    let handover_line = if s.handover {
        kui_ui::div(ui)
            .h(20.0)
            .pl(26.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Not sure? It hands over to", "不确定时转交给")).text_size(12.0).text_color(pal.ink).whitespace_nowrap())
            .child(
                kui_ui::div(ui)
                    .max_w(220.0)
                    .h(18.0)
                    .px_pad(6.0)
                    .rounded(5.0)
                    .bg(pal.blue.opacity(0.10))
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, shown_email).text_size(11.0).font_medium().text_color(pal.blue).truncate())
            )
    } else {
        kui_ui::div(ui)
            .h(20.0)
            .pl(26.0)
            .flex_row()
            .items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "It answers everything itself", "所有问题均由助手独立解答")).text_size(12.0).text_color(pal.ink))
    };

    let scen_surface = key(base, "pv-scen-pill");
    let active_scen_eid = scen_tab_eid(base, s.scenario);
    let scen_pill_ready = ui.bounds_of(scen_surface).size.width >= 1.0 && ui.bounds_of(active_scen_eid).size.height >= 1.0;

    var pv_scen_strip = kui_ui::div(ui)
        .id_u64(scen_surface)
        .role(kgpui::Role.TabList)
        .aria_label(kui::tr(ui, "Sample scenario", "示例场景"))
        .relative()
        .p(2.0)
        .rounded(7.0)
        .bg(pal.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, scen_surface, active_scen_eid, 5.0, pal.card, pal.line, false));
    let all_sc = scenario_all();
    for si in 0..3 {
        pv_scen_strip = pv_scen_strip.child(render_scenario_tab(ui, base, all_sc[si], s.scenario, scen_pill_ready, pal));
    }

    let q_row = kui_ui::div(ui)
        .max_w(400.0)
        .flex_row()
        .items_start()
        .gap(10.0)
        .child(kui_ui::div(ui).mt(10.0).flex_none().child(obw_agent_mark(ui, "customer", pal.ink, true)))
        .child(
            kui_ui::div(ui)
                .px_pad(14.0)
                .py_pad(10.0)
                .rounded_tl(4.0)
                .rounded_tr(12.0)
                .rounded_br(12.0)
                .rounded_bl(12.0)
                .bg(pal.card)
                .border_1()
                .border_color(pal.line)
                .child(kui_ui::text_el(ui, question_text).text_size(13.0).line_height(20.0).text_color(pal.ink))
        );

    let reply_bubble = kui_ui::div(ui)
        .max_w(394.0)
        .px_pad(14.0)
        .py_pad(10.0)
        .rounded_tl(4.0)
        .rounded_tr(12.0)
        .rounded_br(12.0)
        .rounded_bl(12.0)
        .bg(pal.side)
        .border_1()
        .border_color(pal.line)
        .child(kui_ui::text_el(ui, reply_text).text_size(13.0).line_height(20.0).text_color(pal.ink));

    let chat_card = kui_ui::div(ui)
        .id_u64(key(base, "pv-chat-card"))
        .w_full()
        .min_h(252.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sample scenario", "示例场景")).text_size(11.5).text_color(pal.faint))
                .child(pv_scen_strip)
        )
        .child(kui::pro_view_transition(ui, key(base, "sample-q-tx"), scenario_index(s.scenario), q_row))
        .child(
            kui_ui::div(ui)
                .max_w(420.0)
                .flex_row()
                .items_start()
                .gap(10.0)
                .child(kui_ui::div(ui).mt(30.0).flex_none().child(obw_agent_mark(ui, display_name, pal.mark, false)))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(4.0)
                        .child(
                            kui_ui::div(ui)
                                .pl(2.0)
                                .child(
                                    kui_ui::text_el(ui, display_name)
                                        .text_size(12.0)
                                        .line_height(16.0)
                                        .font_medium()
                                        .text_color(pal.muted)
                                        .truncate()
                                )
                        )
                        .child(kui::pro_view_transition(ui, key(base, "sample-reply-tx"), reply_tx_key, reply_bubble))
                )
        )
        .child(kui::pro_view_transition(ui, key(base, "handover-line-tx"), if s.handover { 1 } else { 0 }, handover_line));

    let pair_cards = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .gap(12.0)
        .child(render_pair_card(ui, pal))
        .child(render_pair_card(ui, pal));

    let trailing_table = render_trailing_skeleton_table(ui, pal);

    let content = kui_ui::div(ui)
        .w_full()
        .pt(20.0)
        .pb(40.0)
        .px_pad(16.0)
        .flex_col()
        .gap(28.0)
        .child(render_skeleton_kpis(ui, pal))
        .child(render_section(ui, true, kui::tr(ui, "Your assistant", "你的助手"), agent_card, pal))
        .child(render_section(ui, true, kui::tr(ui, "Conversations", "对话量"), render_conversations_chart(ui, pal), pal))
        .child(render_section(ui, true, kui::tr(ui, "Knowledge", "知识库"), knowledge_card, pal))
        .child(render_section(ui, true, kui::tr(ui, "Test chat", "测试对话"), chat_card, pal))
        .child(pair_cards)
        .child(render_section(ui, false, "", trailing_table, pal));

    var body = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col();
    if !is_flat {
        body = body
            .mt(8.0)
            .mb(8.0)
            .rounded_tl(10.0)
            .rounded_bl(10.0)
            .bg(pal.card)
            .border_t_1()
            .border_l_1()
            .border_b_1()
            .border_color(pal.line);
    }
    body = body
        .child(render_body_top_bar(ui, pal))
        .child(render_skeleton_tabs(ui, pal))
        .child(content);

    let win = kui_ui::div(ui)
        .w_full()
        .min_h(1760.0)
        .rounded_tl(12.0)
        .bg(if is_flat { pal.card } else { pal.page })
        .border_t_1()
        .border_l_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_row()
        .child(side)
        .child(body);

    kui_ui::div(ui)
        .id_u64(key(base, "pv-stage"))
        .absolute()
        .top(56.0)
        .bottom(0.0)
        .left(preview_left)
        .right(0.0)
        .pl(8.0)
        .overflow_hidden()
        .child(kui_ui::div(ui).mt(24.0 + offset_y).w_full().child(win))
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .right(0.0)
                .h(22.0)
                .bg_gradient(pal.bg, pal.bg.opacity(0.0), 1.5707963)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .bottom(0.0)
                .left(0.0)
                .right(0.0)
                .h(190.0)
                .bg_gradient(pal.bg.opacity(0.0), pal.bg, 1.5707963)
        )
}

// --- Left Form Body (Loading, Empty, and Active Form — onboarding_tone.rs:1665-2263) ---

fn render_step_body(
    s: const OnboardingToneScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    switch_el: kui_ui::El,
    skel_phase: f32,
    pal: ObwTokens,
) -> kui_ui::El {
    if s.loading {
        return kui_ui::div(ui)
            .id_u64(key(base, "loading-body"))
            .w_full()
            .max_w(440.0)
            .flex_col()
            .items_center()
            .gap(14.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 4.0, 2.0, skel_phase + 0.1))
            .child(kui::pro_skeleton_bar_shimmer(ui, 290.0, 26.0, 6.0, skel_phase + 0.2))
            .child(kui::pro_skeleton_bar_shimmer(ui, 240.0, 14.0, 4.0, skel_phase + 0.3))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(14.0)
                    .flex_col()
                    .gap(16.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 440.0, 36.0, 8.0, skel_phase + 0.4).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 440.0, 34.0, 8.0, skel_phase + 0.5).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 440.0, 34.0, 8.0, skel_phase + 0.6).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 440.0, 36.0, 8.0, skel_phase + 0.7).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 440.0, 36.0, 8.0, skel_phase + 0.8).w_full())
            );
    }

    if s.empty {
        let cta_id = key(base, "empty-defaults");
        let cta_lbl = kui::tr(ui, "Use recommended voice", "使用推荐语气配置");
        let cta_hov = ui.is_hovered(cta_id);
        let cta_btn = kui_ui::div(ui)
            .id_u64(cta_id)
            .role(kgpui::Role.Button)
            .aria_label(cta_lbl)
            .tab_index(0)
            .mt(4.0)
            .h(32.0)
            .px_pad(12.0)
            .rounded(7.0)
            .bg(pal.dark_fill)
            .opacity(if cta_hov { 0.88 } else { 1.0 })
            .cursor_pointer()
            .focus_ring(pal.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, cta_lbl).text_size(13.0).font_medium().text_color(pal.on_dark));

        return kui_ui::div(ui)
            .id_u64(key(base, "empty-body"))
            .w_full()
            .max_w(440.0)
            .child(
                kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Sparkles,
                    kui::tr(ui, "Voice settings unavailable", "尚未配置助手语气"),
                    kui::tr(
                        ui,
                        "Choose a name, conversational tone, reply length, and human escalation rule.",
                        "为助手设置名称、回复语气、长度与人工转交规则。",
                    ),
                )
                .child(cta_btn)
            );
    }

    let brand = s.resolved_brand();
    let host = clean_host(s.domain);
    let name_ph = str(brand, " Assistant");
    let email_ph = str("support@", host);

    let live_name = s.name_ed.text_value();
    let live_email = s.email_ed.text_value();
    let name_focused = ui.is_focused(s.name_ed.id);
    let email_focused = ui.is_focused(s.email_ed.id);
    let name_empty = trim_ascii(live_name).len == 0;
    let handover_on = s.handover;
    // Exact Rust rule: border turns red ONLY when handover is enabled AND email is non-empty AND invalid.
    let email_invalid = handover_on && trim_ascii(live_email).len > 0 && !is_valid_handover_email(live_email);

    let tone_target: f32 = match s.tone {
        Friendly => 0.16,
        Neutral => 0.50,
        Formal => 0.84,
    };
    let tone_pos = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "tone-axis-sp"), tone_target, 0.20));

    let len_target: f32 = match s.length {
        Short => 0.16,
        Balanced => 0.50,
        Detailed => 0.84,
    };
    let len_pos = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "len-axis-sp"), len_target, 0.20));

    let name_focus_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "tone-name-fsp"), if name_focused { 1.0 } else { 0.0 }, 0.18));
    let email_focus_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "tone-email-fsp"), if email_focused && handover_on { 1.0 } else { 0.0 }, 0.18));

    // Progress dashes (.ui-obw-steps)
    let total_steps = min(max(1, s.steps), 12);
    var steps_bar = kui_ui::div(ui).mb(20.0).flex_none().flex_row().items_center().gap(4.0);
    for idx in 1..(total_steps + 1) {
        steps_bar = steps_bar.child(render_step_dash(ui, idx <= s.step, pal));
    }

    // 1. Assistant Name field
    let name_border = if name_empty {
        pal.red.opacity(0.55)
    } else {
        kui::pro_mix_color(pal.line, pal.line_firm, name_focus_t)
    };
    let name_line = kui::input_line(
        ui, s.name_ed, name_ph, 13.0, 20.0, pal.ink, pal.faint, pal.blue.opacity(0.22)
    ).aria_label(kui::tr(ui, "Name", "名称"));

    let name_field = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "名称")).text_size(13.0).font_medium().text_color(pal.ink))
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "name-box"))
                .w_full()
                .h(36.0)
                .px_pad(12.0)
                .rounded(8.0)
                .bg(pal.card)
                .border_1()
                .border_color(name_border)
                .flex_row()
                .items_center()
                .child(name_line)
        );

    // 2. Tone segmented radio group + spring axis slider with blue fill & 10x10 circular thumb knob
    let tone_group_id = key(base, "tone-group");
    let active_tone_eid = tone_opt_eid(base, s.tone);
    let tone_pill_ready = ui.bounds_of(tone_group_id).size.width >= 1.0 && ui.bounds_of(active_tone_eid).size.height >= 1.0;

    var tone_seg = kui_ui::div(ui)
        .id_u64(tone_group_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Tone", "语气"))
        .relative()
        .w_full()
        .p(2.0)
        .rounded(8.0)
        .bg(pal.line)
        .flex_row()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, tone_group_id, active_tone_eid, 6.0, pal.card, pal.line, !pal.dark));
    let all_tones = tone_all();
    for ti in 0..3 {
        tone_seg = tone_seg.child(render_tone_option(ui, base, all_tones[ti], s.tone, tone_pill_ready, pal));
    }

    var tone_hits = kui_ui::div(ui).absolute().inset_0().flex_row();
    for ti in 0..3 {
        tone_hits = tone_hits.child(render_tone_rail_hit(ui, base, all_tones[ti]));
    }
    let tone_slider = render_axis_track(ui, key(base, "tone-axis-track"), key(base, "tone-axis-thumb"), tone_pos, pal, tone_hits);

    let tone_field = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Tone", "语气")).text_size(13.0).font_medium().text_color(pal.ink))
        .child(tone_seg)
        .child(tone_slider);

    // 3. Reply length segmented radio group + spring axis slider with blue fill & 10x10 circular thumb knob
    let len_group_id = key(base, "length-group");
    let active_len_eid = len_opt_eid(base, s.length);
    let len_pill_ready = ui.bounds_of(len_group_id).size.width >= 1.0 && ui.bounds_of(active_len_eid).size.height >= 1.0;

    var len_seg = kui_ui::div(ui)
        .id_u64(len_group_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Reply length", "回复长度"))
        .relative()
        .w_full()
        .p(2.0)
        .rounded(8.0)
        .bg(pal.line)
        .flex_row()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, len_group_id, active_len_eid, 6.0, pal.card, pal.line, !pal.dark));
    let all_lens = length_all();
    for li in 0..3 {
        len_seg = len_seg.child(render_length_option(ui, base, all_lens[li], s.length, len_pill_ready, pal));
    }

    var len_hits = kui_ui::div(ui).absolute().inset_0().flex_row();
    for li in 0..3 {
        len_hits = len_hits.child(render_length_rail_hit(ui, base, all_lens[li]));
    }
    let len_slider = render_axis_track(ui, key(base, "len-axis-track"), key(base, "len-axis-thumb"), len_pos, pal, len_hits);

    let length_field = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Reply length", "回复长度")).text_size(13.0).font_medium().text_color(pal.ink))
        .child(len_seg)
        .child(len_slider);

    // 4. Handover monochrome 32x20 switch + foldable email input
    let email_border = if email_invalid {
        pal.red
    } else {
        kui::pro_mix_color(pal.line, pal.line_firm, email_focus_t)
    };
    let fold_amt = kui::pro_phase(ui, key(base, "handover-email-fold-ph"), handover_on, 0.22, 0.18);

    var handover_field = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Hand over to a person", "转交给人工")).text_size(13.0).font_medium().text_color(pal.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "When it can't answer for sure", "当助手无法确定答案时")).text_size(12.0).line_height(16.0).text_color(pal.faint))
                )
                .child(switch_el)
        );

    if handover_on || fold_amt > 0.001 {
        let email_line = kui::input_line(
            ui, s.email_ed, email_ph, 13.0, 20.0, pal.ink, pal.faint, pal.blue.opacity(0.22)
        ).aria_label(kui::tr(ui, "Hand over to", "转人工邮箱"));
        let email_wrap = kui_ui::div(ui)
            .w_full()
            .pt(8.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "email-box"))
                    .w_full()
                    .h(36.0)
                    .px_pad(12.0)
                    .rounded(8.0)
                    .bg(pal.card)
                    .border_1()
                    .border_color(email_border)
                    .flex_row()
                    .items_center()
                    .child(email_line)
            );
        handover_field = handover_field.child(kui::pro_fold(ui, key(base, "handover-email-fold"), fold_amt, 44.0, email_wrap));
    }

    // 5. Continue button (.ui-obt-go): NO cursor_pointer() when disabled!
    let valid = s.can_submit();
    let go_id = key(base, "continue");
    let go_hov = ui.is_hovered(go_id);
    let go_lbl = kui::tr(ui, "Continue", "继续");
    var go_btn = kui_ui::div(ui)
        .id_u64(go_id)
        .role(kgpui::Role.Button)
        .aria_label(go_lbl)
        .disabled(!valid)
        .tab_index(if valid { 0 } else { -1 })
        .mt(4.0)
        .w_full()
        .h(36.0)
        .flex_none()
        .px_pad(14.0)
        .rounded(8.0)
        .bg(pal.dark_fill)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(6.0)
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, go_lbl).text_size(13.0).font_medium().text_color(pal.on_dark))
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, pal.on_dark));
    if !valid {
        go_btn = go_btn.opacity(0.45);
    } else {
        go_btn = go_btn
            .cursor_pointer()
            .opacity(if go_hov { 0.88 } else { 1.0 })
            .focus_ring(pal.focus);
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(440.0)
        .flex_col()
        .items_center()
        .child(steps_bar)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "How should your assistant sound?", "你的助手应该以什么语气交流？"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(pal.ink)
                .text_center()
        )
        .child(
            kui_ui::div(ui)
                .mt(6.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Give it a name, a voice and someone to ask.", "为它起个名字、选好语气，并指定转交对象。"))
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(pal.muted)
                        .text_center()
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(22.0)
                .flex_col()
                .gap(14.0)
                .child(name_field)
                .child(tone_field)
                .child(length_field)
                .child(handover_field)
                .child(go_btn)
        )
}

// --- Top-Level Screen Render (onboarding_tone.rs:2266-2365) ---

fn render(s: OnboardingToneScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let pal = resolve_tokens(ui.dark_mode);
    let base = kui_ui::eid_hash(s.id_str);
    let reduced = kui::disabled_motion() || ui.reduced_motion;

    if s.opened_at < 0.0 {
        s.opened_at = kui_ui::now_secs();
    }

    // 1. Sync persistent editors & handle text input first
    var submitted_this_frame = ensure_editors(s, ui, base);

    // 2. Process all clicks & keyboard shortcuts BEFORE rendering preview (zero 1-frame stale render)
    let back_id = key(base, "back");
    let logout_id = key(base, "logout");
    let terms_id = key(base, "terms");
    let priv_id = key(base, "privacy");
    let empty_cta_id = key(base, "empty-defaults");
    let go_id = key(base, "continue");
    let switch_id_str = str(s.id_str, "-handover-switch");
    let switch_eid = kui_ui::eid_hash(switch_id_str);

    var other_action = false;
    if s.show_back && ui.was_clicked(back_id) {
        s.emit_event(OnboardingToneEvent.Back);
        s.show_toast(kui::tr(ui, "Returned to brand setup", "已返回品牌设置"));
        other_action = true;
    }
    if ui.was_clicked(logout_id) {
        s.emit_event(OnboardingToneEvent.Logout);
        s.show_toast(str(kui::tr(ui, "Signed out of ", "已退出 "), s.account_email));
        other_action = true;
    }
    if ui.was_clicked(terms_id) {
        s.emit_event(OnboardingToneEvent.OpenLegal { target: buf32("terms") });
        s.show_toast(str(s.product, kui::tr(ui, " legal policies", " 法律条款")));
        other_action = true;
    }
    if ui.was_clicked(priv_id) {
        s.emit_event(OnboardingToneEvent.OpenLegal { target: buf32("privacy") });
        s.show_toast(str(s.product, kui::tr(ui, " legal policies", " 法律条款")));
        other_action = true;
    }

    if s.empty && ui.was_clicked(empty_cta_id) {
        s.empty = false;
        s.tone = OnboardingToneVoice.Neutral;
        s.length = OnboardingReplyLength.Balanced;
        s.handover = true;
        s.email_ed.disabled = false;
        other_action = true;
    }

    // Scenario tabs click handling
    let all_sc = scenario_all();
    for si in 0..3 {
        let sc = all_sc[si];
        if ui.was_clicked(scen_tab_eid(base, sc)) {
            s.scenario = sc;
            other_action = true;
        }
    }

    // Tone & Reply length clicks + arrow-key radio navigation + monochrome handover switch
    var switch_el = kui_ui::div(ui);
    if !s.loading && !s.empty {
        let all_tones = tone_all();
        for ti in 0..3 {
            let opt = all_tones[ti];
            if ui.was_clicked(tone_opt_eid(base, opt)) || ui.was_clicked(tone_rail_eid(base, opt)) {
                s.set_tone(opt);
            }
        }
        let all_lens = length_all();
        for li in 0..3 {
            let opt = all_lens[li];
            if ui.was_clicked(len_opt_eid(base, opt)) || ui.was_clicked(len_rail_eid(base, opt)) {
                s.set_length(opt);
            }
        }

        // Keyboard shortcuts: Left/Up/Right/Down on Tone & Reply length radio groups + Enter submits when valid
        let tone_focused = is_tone_group_focused(ui, base);
        let len_focused = is_len_group_focused(ui, base);
        for ev_i in 0..ui.events.len {
            let ev = ui.events[ev_i];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let kname = ui.event_key_name(ev);
                if tone_focused {
                    if is_prev_arrow_key(kname) {
                        let nxt = s.tone.step_by(-1);
                        s.set_tone(nxt);
                        ui.set_focus(tone_opt_eid(base, nxt), true);
                    } else if is_next_arrow_key(kname) {
                        let nxt = s.tone.step_by(1);
                        s.set_tone(nxt);
                        ui.set_focus(tone_opt_eid(base, nxt), true);
                    }
                } else if len_focused {
                    if is_prev_arrow_key(kname) {
                        let nxt = s.length.step_by(-1);
                        s.set_length(nxt);
                        ui.set_focus(len_opt_eid(base, nxt), true);
                    } else if is_next_arrow_key(kname) {
                        let nxt = s.length.step_by(1);
                        s.set_length(nxt);
                        ui.set_focus(len_opt_eid(base, nxt), true);
                    }
                }
            }
        }

        // Monochrome 32x20 switch (ZERO duplicate label) — run before preview & submit check!
        let sw_built, next_ho = kui::pro_switch_aria(
            ui,
            switch_id_str,
            s.handover,
            kui::tr(ui, "Hand over to a person", "转交给人工"),
            32.0,
            20.0,
            false,
        );
        switch_el = sw_built;
        if next_ho != s.handover {
            s.set_handover(next_ho);
            other_action = true;
        }

        if ui.was_clicked(go_id) && !submitted_this_frame {
            if s.submit() {
                s.show_toast(kui::tr(ui, "Assistant voice saved — ready to go live", "语气配置已保存，正在进入上线步骤"));
                submitted_this_frame = true;
            }
        }

        // Enter submits when valid (unless another non-submit control was activated or focused)
        let focus_is_other = ui.focused_eid == back_id
            || ui.focused_eid == logout_id
            || ui.focused_eid == terms_id
            || ui.focused_eid == priv_id
            || ui.focused_eid == switch_eid
            || ui.focused_eid == scen_tab_eid(base, ToneSampleScenario.Plan)
            || ui.focused_eid == scen_tab_eid(base, ToneSampleScenario.Refund)
            || ui.focused_eid == scen_tab_eid(base, ToneSampleScenario.Security);
        if !submitted_this_frame && !other_action && !focus_is_other {
            for ev_i in 0..ui.events.len {
                let ev = ui.events[ev_i];
                if ev.kind == kui_ui::UiEventKind.KeyDown && is_enter_key(ui.event_key_name(ev)) {
                    if s.submit() {
                        s.show_toast(kui::tr(ui, "Assistant voice saved — ready to go live", "语气配置已保存，正在进入上线步骤"));
                        submitted_this_frame = true;
                    }
                    break;
                }
            }
        }
    }

    // 3. Motion clocks: 420ms intro vertical glide (-900px -> -946px) & loading shimmer
    let elapsed_s: f32 = max(0.0, (kui_ui::now_secs() - s.opened_at) as f32);
    let elapsed_ms: f32 = elapsed_s * 1000.0;
    let skel_phase: f32 = if reduced { 0.0 } else { elapsed_s * 0.75 };
    if s.loading && !reduced {
        ui.request_animation_frame();
    }

    let target_offset_y: f32 = -946.0;
    let offset_y: f32 = if reduced || elapsed_ms >= 420.0 {
        target_offset_y
    } else {
        ui.request_animation_frame();
        let t = kui::pro_ease(elapsed_ms / 420.0);
        -900.0 + (target_offset_y - -900.0) * t
    };

    // 4. Responsive breakpoints (exact parity with onboarding_tone.rs:2286-2297)
    let measured_w = ui.bounds_of(base).size.width;
    let container_w = if measured_w > 10.0 { measured_w } else { ui.viewport_w };
    let narrow = container_w < 740.0;
    let compact_side = container_w <= 1120.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if narrow { 20.0 } else if container_w < 980.0 { 24.0 } else { 40.0 };
    let preview_left: f32 = ((container_w * split_ratio + 0.5) as i64) * 1.0;

    let live_name = s.name_ed.text_value();
    let live_email = s.email_ed.text_value();

    let top_bar = render_top_bar(s, ui, base, narrow, pal);
    let step_body = render_step_body(s, ui, base, switch_el, skel_phase, pal);
    let footer = render_footer(s, ui, base, narrow, pal);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .min_h(560.0)
        .bg(pal.bg)
        .overflow_hidden()
        .flex_col();

    if !narrow {
        root = root.child(render_dashboard_preview(
            s, ui, base, preview_left, compact_side, offset_y, live_name, live_email, pal
        ));
    }

    root = root
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "left-pane"))
                .flex_1()
                .min_h_0()
                .w_pct(if narrow { 1.0 } else { split_ratio })
                .px_pad(left_pad)
                .py_pad(24.0)
                .flex_col()
                .items_center()
                .justify_center()
                .child(step_body)
        )
        .child(footer);

    if s.toast_message.len > 0 {
        root = root.child(kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_message));
    }

    root
}

// --- Session-Isolated Demo Entrypoint (previews[16] + begin_demo) ---

var previews: OnboardingToneScreen[16] = [OnboardingToneScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let st .= previews[slot];
    if ui.begin_demo("onboarding-tone:preview") {
        st = new("onboarding-tone");
    }
    st.render(ui)
}
