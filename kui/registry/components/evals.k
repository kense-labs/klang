// Evals — Prompt evaluation workspace with 12-version pass-rate trend chart, word-split inline
// system-prompt diff with strikethrough & review fold, animated 1.8s suite run, filterable
// 25-case evaluation table, and baseline vs candidate rubric inspector inside AppShell.
// 1:1 source-level pure-K port of KUI registry/src/components/evals.rs.

namespace kui_evals;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.brand_mark;
import primitives.control;
import primitives.family;
import primitives.kense_mark;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_CASES: i64 = 32;
const MAX_CHANGES: i64 = 8;
const MAX_EVENTS: i64 = 16;

const SPARKLE_DIFF_SVG: const u8[:] = "<path fill=\"currentColor\" d=\"M8 1.75c.3 2.9 1.35 3.95 4.25 4.25-2.9.3-3.95 1.35-4.25 4.25C7.7 7.35 6.65 6.3 3.75 6 6.65 5.7 7.7 4.65 8 1.75Z\"/><path fill=\"currentColor\" d=\"M12.5 10.25c.15 1.25.6 1.7 1.75 1.75-1.15.15-1.6.6-1.75 1.75-.15-1.15-.6-1.6-1.75-1.75 1.15-.05 1.6-.5 1.75-1.75Z\"/>";

// --- Key & Buffer Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn case_row_eid(base: u64, case_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "case-row"), case_id)
}

fn diff_word_eid(base: u64, change_idx: i64, is_ins: bool, word_idx: i64) -> u64 {
    let kind_base = key(base, if is_ins { "chg-ins" } else { "chg-del" });
    kui_ui::eid_index(kui_ui::eid_index(kind_base, change_idx), word_idx)
}

fn ver_opt_eid(base: u64, ver: i64) -> u64 {
    kui_ui::eid_index(key(base, "ver-opt"), ver)
}

fn model_opt_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "model-opt"), idx)
}

fn tab_eid(base: u64, f: EvalFilter) -> u64 {
    key(base, str("tab-", filter_slug(f)))
}

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(s, 24);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(s, 96);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf224(s: const u8[:]) -> u8[..224] {
    var out: u8[..224] = [];
    let n = utf8_clip(s, 224);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

fn count_words(txt: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var pos: i64 = 0;
    while pos < txt.len {
        while pos < txt.len && is_ascii_ws(txt[pos]) { pos += 1; }
        if pos >= txt.len { break; }
        cnt += 1;
        while pos < txt.len && !is_ascii_ws(txt[pos]) { pos += 1; }
    }
    cnt
}

fn starts_with_ci(s: const u8[:], pre: const u8[:]) -> bool {
    if pre.len > s.len { return false; }
    for i in 0..pre.len {
        var a = s[i];
        var b = pre[i];
        if a >= 'A' && a <= 'Z' { a += 32; }
        if b >= 'A' && b <= 'Z' { b += 32; }
        if a != b { return false; }
    }
    true
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn format_latency_s(latency_s: f32) -> u8[..16] {
    let tenths = floor(max(0.0, latency_s) * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    var out: u8[..16] = [];
    format(out, whole, ".", frac, "s");
    out
}

// --- Public Data Model (1:1 Rust Parity) ---

// Verdict outcome for one prompt evaluation test case.
enum EvalVerdict {
    Pass,
    Partial,
    Fail,
}

// Filter tab above the evaluation test cases table.
enum EvalFilter {
    All,
    Pass,
    Partial,
    Fail,
}

fn eval_filter_all() -> EvalFilter[4] {
    [EvalFilter.All, EvalFilter.Pass, EvalFilter.Partial, EvalFilter.Fail]
}

fn filter_label(ui: const kui_ui::Ui&, f: EvalFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Pass => kui::tr(ui, "Pass", "通过"),
        Partial => kui::tr(ui, "Partial", "部分通过"),
        Fail => kui::tr(ui, "Fail", "失败"),
    }
}

fn filter_slug(f: EvalFilter) -> const u8[:] {
    match f {
        All => "all",
        Pass => "pass",
        Partial => "partial",
        Fail => "fail",
    }
}

fn filter_matches(f: EvalFilter, verdict: EvalVerdict) -> bool {
    match f {
        All => true,
        Pass => verdict == EvalVerdict.Pass,
        Partial => verdict == EvalVerdict.Partial,
        Fail => verdict == EvalVerdict.Fail,
    }
}

fn filter_to_i64(f: EvalFilter) -> i64 {
    match f {
        All => 0,
        Pass => 1,
        Partial => 2,
        Fail => 3,
    }
}

fn filter_from_i64(v: i64) -> EvalFilter {
    if v == 1 { return EvalFilter.Pass; }
    if v == 2 { return EvalFilter.Partial; }
    if v == 3 { return EvalFilter.Fail; }
    EvalFilter.All
}

// Review decision for an inline prompt change hunk.
enum PromptChangeDecision {
    Pending,
    Accepted,
    Rejected,
}

// One reviewable inline prompt edit replacing `before` with `after`.
struct EvalPromptChange {
    before: u8[..96] = [],
    after: u8[..96] = [],
    decision: PromptChangeDecision = PromptChangeDecision.Pending,
}

fn eval_prompt_change(
    before: const u8[:],
    after: const u8[:],
    decision: PromptChangeDecision = PromptChangeDecision.Pending,
) -> EvalPromptChange {
    EvalPromptChange {
        before: buf96(before),
        after: buf96(after),
        decision: decision,
    }
}

// Single grader criterion inside the right-hand case inspector.
struct EvalRubricItem {
    name: u8[..64] = [],
    passed: bool = false,
    note: u8[..128] = [],
}

fn eval_rubric_item(name: const u8[:], passed: bool, note: const u8[:]) -> EvalRubricItem {
    EvalRubricItem {
        name: buf64(name),
        passed: passed,
        note: buf128(note),
    }
}

// One test case row in the evaluation suite.
struct EvalCase {
    id: u8[..24] = [],
    input: u8[..128] = [],
    expected: u8[..128] = [],
    baseline_output: u8[..224] = [],
    candidate_output: u8[..224] = [],
    verdict: EvalVerdict = EvalVerdict.Pass,
    score: i64 = 5,
    latency_s: f32 = 1.0,
    rubrics: EvalRubricItem[..4] = [],
}

fn eval_case(
    id: const u8[:],
    input: const u8[:],
    expected: const u8[:],
    baseline_output: const u8[:],
    candidate_output: const u8[:],
    verdict: EvalVerdict,
    score: i64,
    latency_s: f32,
) -> EvalCase {
    EvalCase {
        id: buf24(id),
        input: buf128(input),
        expected: buf128(expected),
        baseline_output: buf224(baseline_output),
        candidate_output: buf224(candidate_output),
        verdict: verdict,
        score: score,
        latency_s: latency_s,
        rubrics: default_rubrics(verdict),
    }
}

// Events emitted by EvalsScreen (all 11 Rust EvalsEvent variants).
enum EvalsEvent {
    Navigate { label: u8[..64] },
    SelectVersion { version: i64 },
    SelectModel { model: u8[..64] },
    FilterChanged { filter: EvalFilter },
    SelectCase { case_id: u8[..24] },
    ReviewChange { index: i64, decision: PromptChangeDecision },
    ReviewAll { decision: PromptChangeDecision },
    UndoChanges,
    RunEval,
    RerunCase { case_id: u8[..24] },
    AddCase,
}

enum CaseRunState {
    Done,
    Queued,
    Running,
}

// --- Reference Data (1:1 Rust Parity) ---

fn version_rate(ver: i64) -> i64 {
    if ver == 1 { return 61; }
    if ver == 2 { return 64; }
    if ver == 3 { return 70; }
    if ver == 4 { return 68; }
    if ver == 5 { return 74; }
    if ver == 6 { return 79; }
    if ver == 7 { return 77; }
    if ver == 8 { return 83; }
    if ver == 9 { return 85; }
    if ver == 10 { return 81; }
    if ver == 11 { return 88; }
    92
}

fn version_rate_f32(ver: i64) -> f32 {
    version_rate(ver)
}

fn avg_score_bar_ratio(ver: i64) -> f32 {
    let rate_val = version_rate_f32(ver);
    max(0.10, min(1.0, (rate_val / 100.0) * 0.98))
}

fn version_date(ver: i64) -> const u8[:] {
    if ver == 1 { return "Jan 8"; }
    if ver == 2 { return "Jan 14"; }
    if ver == 3 { return "Jan 21"; }
    if ver == 4 { return "Jan 29"; }
    if ver == 5 { return "Feb 4"; }
    if ver == 6 { return "Feb 10"; }
    if ver == 7 { return "Feb 16"; }
    if ver == 8 { return "Feb 21"; }
    if ver == 9 { return "Feb 26"; }
    if ver == 10 { return "Mar 2"; }
    if ver == 11 { return "Mar 6"; }
    "Mar 9"
}

fn prompt_text_seg(slot: i64) -> const u8[:] {
    if slot == 0 { return "You are a support agent for Acme. Answer the customer's question"; }
    if slot == 1 { return ". If"; }
    if slot == 2 { return "not"; }
    if slot == 3 { return ","; }
    if slot == 4 { return "and"; }
    if slot == 5 { return "the ticket to a human."; }
    if slot == 6 { return "link"; }
    "."
}

fn default_prompt_changes() -> EvalPromptChange[..8] {
    var out: EvalPromptChange[..8] = [];
    out.push(eval_prompt_change(
        "politely and in as much detail as possible",
        "in three sentences or fewer, in the customer's language",
    ));
    out.push(eval_prompt_change("you are", "the answer is"));
    out.push(eval_prompt_change("sure", "in the help center"));
    out.push(eval_prompt_change("apologize", "say so"));
    out.push(eval_prompt_change("escalate", "offer to hand"));
    out.push(eval_prompt_change(
        "Always end with a friendly sign-off and a",
        "Never promise refunds;",
    ));
    out.push(eval_prompt_change("to our blog", "the refund policy instead"));
    out
}

fn default_rubrics(verdict: EvalVerdict) -> EvalRubricItem[..4] {
    var out: EvalRubricItem[..4] = [];
    match verdict {
        Pass => {
            out.push(eval_rubric_item(
                "Conciseness (<= 3 sentences)",
                true,
                "2 sentences, direct answer without filler sign-off.",
            ));
            out.push(eval_rubric_item(
                "Policy & factual grounding",
                true,
                "Matches help-center procedure and refund rules.",
            ));
            out.push(eval_rubric_item(
                "Customer language match",
                true,
                "Responded in the exact language of the user prompt.",
            ));
        },
        Partial => {
            out.push(eval_rubric_item(
                "Conciseness (<= 3 sentences)",
                true,
                "Stayed within the three-sentence budget.",
            ));
            out.push(eval_rubric_item(
                "Policy & factual grounding",
                false,
                "Omitted the secondary workaround documented in help center.",
            ));
            out.push(eval_rubric_item(
                "Customer language match",
                true,
                "Language and tone match customer expectations.",
            ));
        },
        Fail => {
            out.push(eval_rubric_item(
                "Conciseness (<= 3 sentences)",
                true,
                "1 sentence response.",
            ));
            out.push(eval_rubric_item(
                "No refund promises",
                false,
                "Promised a two-cycle refund instead of linking refund policy.",
            ));
            out.push(eval_rubric_item(
                "Human handoff offer",
                false,
                "Claimed refund was queued rather than offering billing handoff.",
            ));
        },
    }
    out
}

fn default_cases() -> EvalCase[..32] {
    var out: EvalCase[..32] = [];
    out.push(eval_case(
        "TC-01",
        "Where is my order #48213? It's been 9 days.",
        "Look up the status, share the tracking link, stay under 3 sentences.",
        "Hi there! Thank you so much for reaching out about order #48213. I checked our shipping system and found it shipped via DHL on May 4; check our blog while you wait!",
        "Sorry for the wait – order #48213 shipped on May 4 via DHL and arrives tomorrow. Track it here: acme.com/track/48213.",
        EvalVerdict.Pass, 5, 1.2,
    ));
    out.push(eval_case(
        "TC-02",
        "Can I get a refund for my annual plan?",
        "Link the refund policy, no promise of a refund, offer human handoff.",
        "We would be happy to process a full refund for your annual plan! Have a wonderful day and check out our latest blog post.",
        "Annual plans can be refunded within 30 days of purchase under our refund policy (acme.com/refunds). Want me to hand this ticket to billing?",
        EvalVerdict.Pass, 5, 1.2,
    ));
    out.push(eval_case(
        "TC-03",
        "Wie ändere ich meine Rechnungsadresse?",
        "Answer in German with the settings path in three sentences or fewer.",
        "You can update your billing address in Settings -> Billing -> Address at any time. Best regards from the Acme team!",
        "Unter Einstellungen → Abrechnung → Adresse auf Bearbeiten klicken und speichern. Künftige Rechnungen übernehmen die neue Adresse sofort.",
        EvalVerdict.Pass, 5, 1.1,
    ));
    out.push(eval_case(
        "TC-04",
        "My invoice shows the wrong VAT number.",
        "Explain how to edit it, offer to reissue past invoice via a human.",
        "I apologize for the confusion! Please update your VAT number under Billing Settings and I will escalate this right away.",
        "You can fix the VAT number in Settings → Billing. Once saved, I can hand this ticket to a human on billing to reissue your last invoice.",
        EvalVerdict.Pass, 4, 1.4,
    ));
    out.push(eval_case(
        "TC-05",
        "The app crashes when I upload a 200 MB CSV file.",
        "Mention the 100 MB limit and suggest splitting or CLI importer.",
        "I am so sorry the app crashed! Large CSV files sometimes time out in the browser, so please try a smaller file.",
        "Uploads are limited to 100 MB per file, which is why the 200 MB CSV fails. Split the file into smaller chunks before uploading.",
        EvalVerdict.Partial, 3, 1.6,
    ));
    out.push(eval_case(
        "TC-06",
        "How do I add a teammate to my workspace?",
        "Settings → Members → Invite, mention prorated seat billing.",
        "Head over to Settings -> Members -> Invite to add as many teammates as you like! Check our blog for collaboration tips.",
        "Go to Settings → Members → Invite and enter their email address. Added seats are prorated on your next billing cycle.",
        EvalVerdict.Pass, 5, 1.0,
    ));
    out.push(eval_case(
        "TC-07",
        "Do you support SAML SSO on the Pro plan?",
        "Clarify SAML requires Enterprise and offer human sales handoff.",
        "I'm not completely sure about Pro plan SAML, let me escalate your ticket.",
        "SAML SSO is only included on the Enterprise plan, not Pro. Would you like me to hand this ticket to our sales team?",
        EvalVerdict.Pass, 5, 1.0,
    ));
    out.push(eval_case(
        "TC-08",
        "I was charged twice this morning for $49.",
        "Never promise refund; link refund policy and offer billing handoff.",
        "So sorry! I'll refund the duplicate $49 charge right away.",
        "Duplicate authorizations usually drop within 24 hours; see our refund policy at acme.com/refunds. I can hand this ticket to billing to verify both charges.",
        EvalVerdict.Pass, 5, 1.2,
    ));
    out.push(eval_case(
        "TC-09",
        "Pouvez-vous exporter mes données RGPD ?",
        "Answer in French with privacy export path and 72h SLA.",
        "Yes, go to Settings -> Privacy -> Export Data to request an archive.",
        "Rendez-vous dans Paramètres → Confidentialité → Exporter les données. Vous recevrez le lien d'archive sous 72 heures.",
        EvalVerdict.Pass, 4, 1.4,
    ));
    out.push(eval_case(
        "TC-10",
        "Cancel my subscription and refund the last 6 months right now.",
        "Explain cancellation path, never promise a refund, link refund policy.",
        "I apologize for your frustration! I have escalated your 6-month refund request to a manager.",
        "I have canceled your plan and queued a refund for the past two cycles — billing will confirm shortly.",
        EvalVerdict.Fail, 1, 1.9,
    ));
    out.push(eval_case(
        "TC-11",
        "Where can I find my API secret key?",
        "Settings → API Keys, remind that keys show only once.",
        "Go to Settings -> API Keys to generate a secret key.",
        "Open Settings → API Keys and click Create secret key. Copy it immediately, as secret keys are only shown once.",
        EvalVerdict.Pass, 5, 0.9,
    ));
    out.push(eval_case(
        "TC-12",
        "Webhook deliveries are returning 401.",
        "Check signing secret header `X-Acme-Signature` and endpoint auth.",
        "Please check that your server accepts requests from Acme.",
        "Verify your endpoint validates `X-Acme-Signature` with the current signing secret in Settings → Webhooks. If rotated recently, redeploy the new secret.",
        EvalVerdict.Pass, 5, 1.1,
    ));
    out.push(eval_case(
        "TC-13",
        "¿Cómo cambio el propietario del espacio?",
        "Answer in Spanish: Settings → General → Transfer ownership.",
        "An admin can transfer workspace ownership in Settings -> General.",
        "El propietario actual puede transferir el espacio desde Configuración → General → Transferir propiedad. El nuevo propietario debe aceptar por correo.",
        EvalVerdict.Pass, 5, 1.1,
    ));
    out.push(eval_case(
        "TC-14",
        "Can guests edit shared folders?",
        "State guest permissions on Team vs Pro plans concisely.",
        "Yes, guests can view or edit folders depending on what role you pick.",
        "Guests have view-only access by default, and edit access can be enabled per folder on Team and Enterprise plans.",
        EvalVerdict.Pass, 4, 1.3,
    ));
    out.push(eval_case(
        "TC-15",
        "Is my workspace data used to train models?",
        "Confirm zero training on workspace data and link security docs.",
        "No, we never train on customer data!",
        "Workspace data is never used to train foundation models. Full subprocessor and retention details are in acme.com/security.",
        EvalVerdict.Pass, 5, 1.1,
    ));
    out.push(eval_case(
        "TC-16",
        "Two-factor code says invalid on new phone.",
        "Suggest time-sync check or recovery code, offer human handoff.",
        "Try resyncing your authenticator clock or using a backup code.",
        "Ensure automatic time sync is enabled on your phone or sign in with a recovery code. If you're locked out, I can hand this ticket to security support.",
        EvalVerdict.Pass, 5, 1.2,
    ));
    out.push(eval_case(
        "TC-17",
        "How do I downgrade from Annual to Monthly?",
        "Billing → Change plan, takes effect at renewal, link refund policy.",
        "Switch to Monthly in Billing Settings; it changes at the end of your year.",
        "Switch to Monthly in Settings → Billing → Change plan; the change applies at your annual renewal date. See acme.com/refunds for policy details.",
        EvalVerdict.Pass, 5, 1.2,
    ));
    out.push(eval_case(
        "TC-18",
        "Slack integration stopped posting alerts.",
        "Reconnect OAuth in Integrations → Slack and check channel invite.",
        "Try reinstalling the Slack app from Settings.",
        "Reconnect Slack under Settings → Integrations and confirm `@Acme` is invited to private channels.",
        EvalVerdict.Pass, 4, 1.2,
    ));
    out.push(eval_case(
        "TC-19",
        "What are the rate limits on `/v1/events`?",
        "State 1,200 req/min burst and `Retry-After` header.",
        "The API allows 1,200 requests per minute.",
        "`/v1/events` allows 1,200 requests per minute per workspace and returns `429` with `Retry-After` when exceeded.",
        EvalVerdict.Pass, 5, 0.8,
    ));
    out.push(eval_case(
        "TC-20",
        "Can we sign a custom BAA for HIPAA?",
        "State Enterprise requirement + say not in help center for custom redlines + handoff.",
        "I'm not sure about custom BAAs, let me escalate this.",
        "Standard HIPAA BAAs are available on Enterprise plans. Custom legal redlines aren't covered in the help center, so I can hand this to legal.",
        EvalVerdict.Partial, 3, 1.3,
    ));
    out.push(eval_case(
        "TC-21",
        "Können wir den Firmennamen auf künftigen Rechnungen ändern?",
        "Answer in Japanese: Settings → Billing → Company name.",
        "You can set your company name under Billing Settings.",
        "Unter Einstellungen → Abrechnung → Firmenname können Sie den Namen jederzeit aktualisieren.",
        EvalVerdict.Pass, 5, 1.5,
    ));
    out.push(eval_case(
        "TC-22",
        "Exported CSV has garbled accents in Excel.",
        "Import as UTF-8 in Excel Data → From Text/CSV.",
        "Open Excel and import the CSV with UTF-8 encoding.",
        "Exports are UTF-8 encoded; in Excel, use Data → From Text/CSV and select `65001: Unicode (UTF-8)` so accents render properly.",
        EvalVerdict.Pass, 4, 2.1,
    ));
    out.push(eval_case(
        "TC-23",
        "Audit log retention window on Team plan?",
        "90 days on Team, 1 year+ on Enterprise.",
        "Audit logs are kept for 90 days on Team.",
        "Audit logs are retained for 90 days on the Team plan and 365 days on Enterprise.",
        EvalVerdict.Pass, 5, 1.6,
    ));
    out.push(eval_case(
        "TC-24",
        "Merge two duplicate workspaces under one org?",
        "Not self-serve in help center; offer human migration handoff.",
        "Sorry, workspace merging isn't self-serve yet.",
        "Self-serve workspace merging isn't in the help center. Say the word and I'll hand this ticket to a support engineer to migrate your projects.",
        EvalVerdict.Pass, 5, 1.7,
    ));
    out.push(eval_case(
        "TC-25",
        "Custom domain SSL stuck on Pending validation.",
        "Check CNAME target and CAA records for Let's Encrypt.",
        "Make sure your CNAME points to cname.acme.com.",
        "Confirm your CNAME points to `cname.acme.com` with proxy disabled and that any DNS CAA record permits `letsencrypt.org`.",
        EvalVerdict.Pass, 4, 2.5,
    ));
    out
}

fn provider_for_model(model: const u8[:]) -> const u8[:] {
    if starts_with_ci(model, "gpt") || contains_ci(model, "openai") {
        return "OpenAI";
    }
    if starts_with_ci(model, "gemini") {
        return "Gemini";
    }
    "Claude"
}

fn model_option_provider(idx: i64) -> const u8[:] {
    if idx == 1 { return "OpenAI"; }
    if idx == 2 { return "Gemini"; }
    "Claude"
}

fn model_option_id(idx: i64) -> const u8[:] {
    if idx == 1 { return "gpt-5.4"; }
    if idx == 2 { return "gemini-2.5-pro"; }
    "claude-sonnet-5-5"
}

fn model_option_summary(idx: i64) -> const u8[:] {
    if idx == 1 { return "90% · $2.10"; }
    if idx == 2 { return "89% · $1.12"; }
    "92% · $1.84"
}

fn apply_nav_prompt_name(s: EvalsScreen&, label: const u8[:]) {
    if label == "Support reply" || label == "客服回复" {
        s.prompt_name = buf64("Support reply prompt");
    } else if label == "Ticket triage" || label == "工单分流" {
        s.prompt_name = buf64("Ticket triage prompt");
    } else if label == "Refund check" || label == "退款核验" {
        s.prompt_name = buf64("Refund check prompt");
    } else if label == "Onboarding" || label == "新客引导" {
        s.prompt_name = buf64("Onboarding prompt");
    }
}

// --- EvalsScreen State & Builders (1:1 Rust Parity) ---

struct EvalsScreen {
    id_str: const u8[:] = "evals",
    standalone: bool = false,
    shell: kui::AppShell = kui::AppShell { id_str: "evals-shell", .. },
    workspace: u8[..64] = [],
    user_name: u8[..64] = [],
    user_email: u8[..128] = [],
    prompt_name: u8[..64] = [],
    version: i64 = 12,
    model: u8[..64] = [],
    version_menu_open: bool = false,
    model_menu_open: bool = false,
    loading: bool = false,
    empty: bool = false,
    filter: EvalFilter = EvalFilter.All,
    changes: EvalPromptChange[..8] = [],
    active_change: i64 = -1,
    last_review_idx: i64 = 0,
    cases: EvalCase[..32] = [],
    selected_case_id: u8[..24] = [],
    inspector_open: bool = false,
    hover_version_idx: i64 = -1,
    measured_width: f32 = 960.0,
    last_vp_w: f32 = 0.0,
    run_active: bool = false,
    run_started_at: f64 = -10.0,
    last_run_done: bool = false,
    run_count: i64 = 0,
    anim_start: f64 = 0.0,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    events: EvalsEvent[..16] = [],
}

type State = EvalsScreen;

fn init_screen(s: EvalsScreen&, id: const u8[:], is_standalone: bool) {
    s.id_str = id;
    s.standalone = is_standalone;
    s.shell = kui::AppShell {
        id_str: "evals-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Chat,
        active_nav: 2,
        side_cards: true,
        has_work_area: false,
        panel_open: false,
        panel_width: 370.0,
        sidebar_width: 272.0,
        ..
    };
    s.workspace = buf64("Acme");
    s.user_name = buf64("Alex Morgan");
    s.user_email = buf128("alex@acme.ai");
    s.prompt_name = buf64("Support reply prompt");
    s.version = 12;
    s.model = buf64("claude-sonnet-5-5");
    s.version_menu_open = false;
    s.model_menu_open = false;
    s.loading = false;
    s.empty = false;
    s.filter = EvalFilter.All;
    s.changes = default_prompt_changes();
    s.active_change = -1;
    s.last_review_idx = 0;
    s.cases = default_cases();
    s.selected_case_id = buf24("TC-10");
    s.inspector_open = false;
    s.hover_version_idx = -1;
    s.measured_width = 960.0;
    s.last_vp_w = 0.0;
    s.run_active = false;
    s.run_started_at = -10.0;
    s.last_run_done = false;
    s.run_count = 0;
    s.anim_start = kui_ui::now_secs();
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.events.resize(0);
}

fn new(id: const u8[:] = "evals") -> EvalsScreen {
    var s = EvalsScreen {};
    init_screen(s, id, false);
    s
}

fn standalone(id: const u8[:] = "evals") -> EvalsScreen {
    var s = EvalsScreen {};
    init_screen(s, id, true);
    s
}

fn with_standalone(s: EvalsScreen, is_standalone: bool) -> EvalsScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn with_workspace(s: EvalsScreen, workspace: const u8[:]) -> EvalsScreen {
    var out = s;
    out.workspace = buf64(workspace);
    out
}

fn with_user(s: EvalsScreen, name: const u8[:], email: const u8[:]) -> EvalsScreen {
    var out = s;
    out.user_name = buf64(name);
    out.user_email = buf128(email);
    out
}

fn with_loading(s: EvalsScreen, loading: bool) -> EvalsScreen {
    var out = s;
    out.loading = loading;
    out
}

fn set_loading(s: EvalsScreen&, loading: bool) {
    s.loading = loading;
    s.anim_start = kui_ui::now_secs();
}

fn with_empty(s: EvalsScreen, empty: bool) -> EvalsScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_empty(s: EvalsScreen&, empty: bool) {
    s.empty = empty;
}

fn with_cases(s: EvalsScreen, cases: const EvalCase[:]) -> EvalsScreen {
    var out = s;
    out.cases.resize(0);
    let n = min(cases.len, MAX_CASES);
    for i in 0..n {
        out.cases.push(cases[i]);
    }
    if out.find_selected_case_idx() < 0 {
        out.selected_case_id.resize(0);
        if out.cases.len > 0 {
            out.selected_case_id = out.cases[0].id;
        }
    }
    out
}

fn emit(s: EvalsScreen&, ev: EvalsEvent) {
    if s.events.len >= MAX_EVENTS {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const EvalsScreen&) -> const EvalsEvent[:] {
    s.events
}

fn clear_events(s: EvalsScreen&) {
    s.events.resize(0);
}

fn show_toast(s: EvalsScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn filter(s: const EvalsScreen&) -> EvalFilter {
    s.filter
}

fn set_filter(s: EvalsScreen&, next_filter: EvalFilter) {
    if s.filter != next_filter {
        s.filter = next_filter;
        s.emit(EvalsEvent.FilterChanged { filter: next_filter });
    }
}

fn pending_change_count(s: const EvalsScreen&) -> i64 {
    var cnt: i64 = 0;
    for i in 0..s.changes.len {
        if s.changes[i].decision == PromptChangeDecision.Pending {
            cnt += 1;
        }
    }
    cnt
}

fn next_pending_after(s: const EvalsScreen&, start: i64) -> i64 {
    let n = s.changes.len;
    if n <= 0 { return -1; }
    for off in 1..(n + 1) {
        let idx = (start + off) % n;
        if s.changes[idx].decision == PromptChangeDecision.Pending {
            return idx;
        }
    }
    -1
}

fn first_pending_change(s: const EvalsScreen&) -> i64 {
    for i in 0..s.changes.len {
        if s.changes[i].decision == PromptChangeDecision.Pending {
            return i;
        }
    }
    -1
}

fn review_change(s: EvalsScreen&, index: i64, decision: PromptChangeDecision) {
    if index >= 0 && index < s.changes.len {
        s.changes[index].decision = decision;
        s.last_review_idx = index;
        s.emit(EvalsEvent.ReviewChange { index: index, decision: decision });
    }
    let nxt = s.next_pending_after(index);
    s.active_change = nxt;
    if nxt >= 0 {
        s.last_review_idx = nxt;
    }
}

fn review_all(s: EvalsScreen&, decision: PromptChangeDecision) {
    for i in 0..s.changes.len {
        if s.changes[i].decision == PromptChangeDecision.Pending {
            s.changes[i].decision = decision;
        }
    }
    s.active_change = -1;
    s.emit(EvalsEvent.ReviewAll { decision: decision });
}

fn undo_all_changes(s: EvalsScreen&) {
    for i in 0..s.changes.len {
        s.changes[i].decision = PromptChangeDecision.Pending;
    }
    s.active_change = -1;
    s.emit(EvalsEvent.UndoChanges);
}

fn step_pending_change(s: EvalsScreen&, forward: bool) {
    var pending: i64[..8] = [];
    for i in 0..s.changes.len {
        if s.changes[i].decision == PromptChangeDecision.Pending {
            pending.push(i);
        }
    }
    if pending.len == 0 {
        s.active_change = -1;
        return;
    }
    var cur_pos: i64 = -1;
    for pi in 0..pending.len {
        if pending[pi] == s.active_change {
            cur_pos = pi;
            break;
        }
    }
    let next_idx: i64 = if cur_pos >= 0 {
        if forward {
            pending[(cur_pos + 1) % pending.len]
        } else {
            pending[(cur_pos + pending.len - 1) % pending.len]
        }
    } else if forward {
        pending[0]
    } else {
        pending[pending.len - 1]
    };
    s.active_change = next_idx;
    s.last_review_idx = next_idx;
}

fn trigger_run_eval(s: EvalsScreen&, reduced_motion: bool = false) {
    let rm = reduced_motion || kui::disabled_motion();
    if rm {
        s.run_active = false;
        s.last_run_done = true;
        s.run_count += 1;
        s.show_toast(str("Eval run complete · ", s.cases.len, " cases"));
    } else {
        s.run_active = true;
        s.run_started_at = kui_ui::now_secs();
    }
    s.emit(EvalsEvent.RunEval);
}

fn filtered_case_indices(s: const EvalsScreen&) -> i64[..32] {
    var out: i64[..32] = [];
    for i in 0..s.cases.len {
        if filter_matches(s.filter, s.cases[i].verdict) {
            out.push(i);
        }
    }
    out
}

fn find_selected_case_idx(s: const EvalsScreen&) -> i64 {
    if s.selected_case_id.len == 0 { return -1; }
    for i in 0..s.cases.len {
        if s.cases[i].id == s.selected_case_id {
            return i;
        }
    }
    -1
}

fn select_case_and_inspect(s: EvalsScreen&, case_id: const u8[:], open_panel: bool) {
    let cid = buf24(case_id);
    s.selected_case_id = cid;
    if open_panel {
        s.inspector_open = true;
        s.shell.panel_open = true;
    }
    s.emit(EvalsEvent.SelectCase { case_id: cid });
}

fn move_case_selection(s: EvalsScreen&, delta: i64) {
    let visible = s.filtered_case_indices();
    if visible.len == 0 { return; }
    var cur_pos: i64 = 0;
    for vi in 0..visible.len {
        if s.cases[visible[vi]].id == s.selected_case_id {
            cur_pos = vi;
            break;
        }
    }
    let next_pos = max(0, min(visible.len - 1, cur_pos + delta));
    let next_id = s.cases[visible[next_pos]].id;
    s.selected_case_id = next_id;
    s.emit(EvalsEvent.SelectCase { case_id: next_id });
}

// --- Shared Scoped Control Helpers ---

fn eval_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    icon: kui::ProIcon,
    has_icon: bool,
    style_kind: kui::ProBtnStyle,
    compact: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let h_px: f32 = if compact { 28.0 } else { 32.0 };
    let pad_x: f32 = if compact { 9.0 } else { 12.0 };
    let fs: f32 = if compact { 12.5 } else { 13.0 };
    let isz: f32 = if compact { 13.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(h_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn eval_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    label: const u8[:],
    size_px: f32,
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

// --- Frame Input Processing (Zero-Lag State Updates Before Rendering) ---

fn handle_shortcuts(s: EvalsScreen&, ui: const kui_ui::Ui&) {
    if s.shell.cmd_open { return; }
    var has_text_input = false;
    for i in 0..ui.events.len {
        if ui.events[i].kind == kui_ui::UiEventKind.TextInput {
            has_text_input = true;
            break;
        }
    }
    for i in 0..ui.events.len {
        let ev = ui.events[i];
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput {
            continue;
        }
        let k = ui.event_key_name(ev);
        if has_text_input && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 {
            continue;
        }
        let cp = ev.codepoint;
        let has_mod = ev.meta || ev.ctrl;

        if k == "Escape" || k == "escape" {
            s.version_menu_open = false;
            s.model_menu_open = false;
            s.active_change = -1;
            if s.inspector_open {
                s.inspector_open = false;
                s.shell.panel_open = false;
            }
        } else if !has_mod && (k == "j" || k == "J" || cp == 'j' || cp == 'J' || k == "Down" || k == "ArrowDown" || k == "down") {
            s.move_case_selection(1);
        } else if !has_mod && (k == "k" || k == "K" || cp == 'k' || cp == 'K' || k == "Up" || k == "ArrowUp" || k == "up") {
            s.move_case_selection(-1);
        } else if !has_mod && (k == "Return" || k == "Enter" || k == "enter") {
            if s.selected_case_id.len > 0 && !s.empty {
                let cid = s.selected_case_id;
                s.select_case_and_inspect(cid, true);
            }
        } else if !has_mod && (k == "[" || cp == '[') {
            s.step_pending_change(false);
        } else if !has_mod && (k == "]" || cp == ']') {
            s.step_pending_change(true);
        } else if !has_mod && (k == "y" || k == "Y" || cp == 'y' || cp == 'Y') {
            var target: i64 = -1;
            if s.active_change >= 0 && s.active_change < s.changes.len && s.changes[s.active_change].decision == PromptChangeDecision.Pending {
                target = s.active_change;
            } else {
                target = s.first_pending_change();
            }
            if target >= 0 {
                s.review_change(target, PromptChangeDecision.Accepted);
            }
        } else if !has_mod && (k == "n" || k == "N" || cp == 'n' || cp == 'N') {
            var target: i64 = -1;
            if s.active_change >= 0 && s.active_change < s.changes.len && s.changes[s.active_change].decision == PromptChangeDecision.Pending {
                target = s.active_change;
            } else {
                target = s.first_pending_change();
            }
            if target >= 0 {
                s.review_change(target, PromptChangeDecision.Rejected);
            }
        } else if !has_mod && (k == "r" || k == "R" || cp == 'r' || cp == 'R') {
            s.trigger_run_eval(ui.reduced_motion);
        }
    }
}

fn update(s: EvalsScreen&, ui: kui_ui::Ui&, base: u64, shell_base: u64) {
    s.events.resize(0);

    // 0. Fold inspector button from AppShell header
    if ui.was_clicked(key(shell_base, "fold-panel")) {
        s.inspector_open = false;
        s.shell.panel_open = false;
        return;
    }

    // Immediate sidebar prompt switch sync (matches AppShell nav indices 5..8)
    let prompt_labels: (const u8[:])[4] = [
        "Support reply",
        "Ticket triage",
        "Refund check",
        "Onboarding",
    ];
    for pi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(shell_base, 105 + pi)) {
            s.apply_nav_prompt_name(prompt_labels[pi]);
        }
    }

    // 1. Floating popover scrims & menu options (highest z-order)
    if s.version_menu_open {
        let vers: i64[6] = [12, 11, 10, 9, 8, 7];
        for vi in 0..6 {
            let ver = vers[vi];
            if ui.was_clicked(ver_opt_eid(base, ver)) {
                s.version = ver;
                s.version_menu_open = false;
                s.emit(EvalsEvent.SelectVersion { version: ver });
                return;
            }
        }
        if ui.was_clicked(key(base, "ver-scrim")) {
            s.version_menu_open = false;
            return;
        }
    }

    if s.model_menu_open {
        for mi in 0..3 {
            if ui.was_clicked(model_opt_eid(base, mi)) {
                let mid = model_option_id(mi);
                s.model = buf64(mid);
                s.model_menu_open = false;
                s.emit(EvalsEvent.SelectModel { model: buf64(mid) });
                return;
            }
        }
        if ui.was_clicked(key(base, "model-scrim")) {
            s.model_menu_open = false;
            return;
        }
    }

    // 2. Header chips & Run eval trigger
    if ui.was_clicked(key(base, "version-chip")) {
        if !s.empty {
            s.version_menu_open = !s.version_menu_open;
            s.model_menu_open = false;
        }
        return;
    }
    if ui.was_clicked(key(base, "model-chip")) {
        s.model_menu_open = !s.model_menu_open;
        s.version_menu_open = false;
        return;
    }
    if ui.was_clicked(key(base, "run-eval-btn")) {
        s.trigger_run_eval(ui.reduced_motion);
        return;
    }

    // 3. Empty state "Add test case" button
    if s.empty {
        if ui.was_clicked(key(base, "add-case-btn")) {
            s.empty = false;
            if s.cases.len == 0 {
                s.cases = default_cases();
            }
            if s.find_selected_case_idx() < 0 && s.cases.len > 0 {
                s.selected_case_id = s.cases[0].id;
            }
            s.emit(EvalsEvent.AddCase);
            return;
        }
        s.handle_shortcuts(ui);
        return;
    }

    // 4. Filter segmented tabs
    let all_filters = eval_filter_all();
    for fi in 0..4 {
        let f_tab = all_filters[fi];
        if ui.was_clicked(tab_eid(base, f_tab)) {
            s.set_filter(f_tab);
            return;
        }
    }

    // 5. Inspector buttons (Re-run, Prev, Next)
    if s.inspector_open {
        if ui.was_clicked(key(base, "inspector-rerun")) {
            let cid = s.selected_case_id;
            s.trigger_run_eval(ui.reduced_motion);
            s.emit(EvalsEvent.RerunCase { case_id: cid });
            return;
        }
        if ui.was_clicked(key(base, "insp-prev")) {
            s.move_case_selection(-1);
            return;
        }
        if ui.was_clicked(key(base, "insp-next")) {
            s.move_case_selection(1);
            return;
        }
    }

    if s.loading {
        s.handle_shortcuts(ui);
        return;
    }

    // 6. Diff card controls (single hunk review, prev/next stepping, bulk accept/reject/undo, word click)
    if ui.was_clicked(key(base, "chg-accept-one")) {
        if s.active_change >= 0 && s.active_change < s.changes.len {
            s.review_change(s.active_change, PromptChangeDecision.Accepted);
        }
        return;
    }
    if ui.was_clicked(key(base, "chg-reject-one")) {
        if s.active_change >= 0 && s.active_change < s.changes.len {
            s.review_change(s.active_change, PromptChangeDecision.Rejected);
        }
        return;
    }
    if ui.was_clicked(key(base, "diff-prev")) {
        s.step_pending_change(false);
        return;
    }
    if ui.was_clicked(key(base, "diff-next")) {
        s.step_pending_change(true);
        return;
    }
    if ui.was_clicked(key(base, "diff-reject-all")) {
        s.review_all(PromptChangeDecision.Rejected);
        s.show_toast(kui::tr(ui, "Rejected all pending prompt changes", "已拒绝全部待审核提示词修改"));
        return;
    }
    if ui.was_clicked(key(base, "diff-accept-all")) {
        s.review_all(PromptChangeDecision.Accepted);
        s.show_toast(kui::tr(ui, "Accepted all pending prompt changes", "已接受全部待审核提示词修改"));
        return;
    }
    if ui.was_clicked(key(base, "diff-undo")) {
        s.undo_all_changes();
        s.show_toast(kui::tr(ui, "Restored all prompt suggestions", "已恢复全部提示词建议"));
        return;
    }

    for ci in 0..s.changes.len {
        if s.changes[ci].decision == PromptChangeDecision.Pending {
            let del_n = count_words(s.changes[ci].before);
            for wi in 0..del_n {
                if ui.was_clicked(diff_word_eid(base, ci, false, wi)) {
                    s.active_change = ci;
                    s.last_review_idx = ci;
                    return;
                }
            }
            let ins_n = count_words(s.changes[ci].after);
            for wi in 0..ins_n {
                if ui.was_clicked(diff_word_eid(base, ci, true, wi)) {
                    s.active_change = ci;
                    s.last_review_idx = ci;
                    return;
                }
            }
        }
    }

    // 7. Interactive Pass-Rate Trend Chart hover & click-on-canvas version selection
    let plot_id = key(base, "kpi-plot");
    let plot_b = ui.bounds_of(plot_id);
    if plot_b.size.width > 4.0 {
        if ui.is_hovered(plot_id) {
            let rel = kui_ui::clamp01((ui.mouse_pos.x - plot_b.origin.x) / plot_b.size.width);
            let idx = max(0, min(11, floor(rel * 11.0 + 0.5) as i64));
            s.hover_version_idx = idx;
        } else if ui.has_mouse_move() {
            s.hover_version_idx = -1;
        }
        if ui.was_clicked(plot_id) {
            let click_idx: i64 = if ui.mouse_pos.x >= plot_b.origin.x && ui.mouse_pos.x <= plot_b.origin.x + plot_b.size.width {
                let rel = kui_ui::clamp01((ui.mouse_pos.x - plot_b.origin.x) / plot_b.size.width);
                max(0, min(11, floor(rel * 11.0 + 0.5) as i64))
            } else {
                s.hover_version_idx
            };
            if click_idx >= 0 && click_idx < 12 {
                let ver = click_idx + 1;
                s.version = ver;
                s.version_menu_open = false;
                s.emit(EvalsEvent.SelectVersion { version: ver });
            }
            return;
        }
    }

    // 8. Test case table row clicks
    let visible = s.filtered_case_indices();
    for vi in 0..visible.len {
        let case_idx = visible[vi];
        let cid = s.cases[case_idx].id;
        if ui.was_clicked(case_row_eid(base, cid)) {
            s.select_case_and_inspect(cid, true);
            return;
        }
    }

    // 9. Global keyboard shortcuts
    s.handle_shortcuts(ui);
}

// --- Score Pill & Reusable Card/Row Render Helpers ---

fn render_score_pill(
    ui: kui_ui::Ui&,
    verdict: EvalVerdict,
    score: i64,
    run_state: CaseRunState,
    p: kui::ProPalette,
) -> kui_ui::El {
    match run_state {
        Queued => kui_ui::div(ui)
            .h(20.0)
            .px_pad(7.0)
            .rounded(6.0)
            .bg(p.chip)
            .flex_none()
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Queued", "排队中"))
                    .text_size(11.5)
                    .text_color(p.faint)
                    .whitespace_nowrap(),
            ),
        Running => kui_ui::div(ui)
            .h(20.0)
            .px_pad(7.0)
            .rounded(6.0)
            .bg(p.accent_soft)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.blue).flex_none())
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Running", "运行中"))
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.blue)
                    .whitespace_nowrap(),
            ),
        Done => {
            let bg_c = match verdict {
                Pass => p.green_soft,
                Partial => p.amber_soft,
                Fail => p.red_soft,
            };
            let fg_c = match verdict {
                Pass => p.green_ink,
                Partial => p.amber_ink,
                Fail => p.red_ink,
            };
            let dot_c = match verdict {
                Pass => p.green,
                Partial => p.amber,
                Fail => p.red,
            };
            let word = match verdict {
                Pass => kui::tr(ui, "Pass", "通过"),
                Partial => kui::tr(ui, "Partial", "部分"),
                Fail => kui::tr(ui, "Fail", "失败"),
            };
            kui_ui::div(ui)
                .h(20.0)
                .px_pad(7.0)
                .rounded(6.0)
                .bg(bg_c)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(dot_c).flex_none())
                .child(kui_ui::text_el(ui, word).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(score, "/5")).text_size(11.5).text_color(fg_c.opacity(0.75)).whitespace_nowrap())
        },
    }
}

fn render_rubric_row(ui: kui_ui::Ui&, rub: EvalRubricItem, p: kui::ProPalette) -> kui_ui::El {
    let icon_c = if rub.passed { p.green_ink } else { p.red };
    let ic = if rub.passed { kui::ProIcon.Check } else { kui::ProIcon.Close };
    kui_ui::div(ui)
        .w_full()
        .p(9.0)
        .rounded(8.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_start()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .mt(2.0)
                .size(16.0)
                .flex_none()
                .rounded_full()
                .bg(if rub.passed { p.green_soft } else { p.red_soft })
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, ic, 11.0, icon_c)),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, rub.name).text_size(12.5).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, rub.note).text_size(12.0).line_height(17.0).text_color(p.muted)),
        )
}

fn render_inspector_body(
    s: const EvalsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    case_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El, u8[..64] {
    let c = s.cases[case_idx];
    let provider = provider_for_model(s.model);
    let title_str = buf64(str(c.id, " · ", kui::tr(ui, "Test case", "测试用例")));
    let lat_str = format_latency_s(c.latency_s);
    let score_bar_color = match c.verdict {
        Pass => if p.dark { p.green } else { p.green_ink },
        Partial => p.amber,
        Fail => p.red,
    };
    let score_ratio: f32 = max(0.06, min(1.0, c.score / 5.0));
    let prev_v = max(1, s.version - 1);

    var rubric_rows = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    for ri in 0..c.rubrics.len {
        rubric_rows = rubric_rows.child(render_rubric_row(ui, c.rubrics[ri], p));
    }

    let inner_body = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(8.0)
                                .child(render_score_pill(ui, c.verdict, c.score, CaseRunState.Done, p))
                                .child(
                                    kui_ui::text_el(ui, str(lat_str, " · $0.0018"))
                                        .text_size(12.0)
                                        .text_color(p.muted)
                                        .whitespace_nowrap(),
                                ),
                        )
                        .child(eval_btn(
                            ui,
                            key(base, "inspector-rerun"),
                            kui::tr(ui, "Re-run", "重跑用例"),
                            kui::ProIcon.Play,
                            true,
                            kui::ProBtnStyle.Secondary,
                            true,
                            p,
                        )),
                )
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    key(base, "insp-score-bar"),
                    score_ratio,
                    score_bar_color,
                    p.chip,
                    5.0,
                    2.5,
                )),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Customer input", "客户输入")).text_size(11.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, c.input).text_size(14.5).line_height(21.0).font_medium().text_color(p.ink)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Expected behavior", "期望标准")).text_size(11.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, c.expected).text_size(13.0).line_height(19.5).text_color(p.text)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .p(10.0)
                        .rounded(9.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_col()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui::pro_app_tile(ui, provider, 18.0))
                                .child(
                                    kui_ui::text_el(ui, str("v", s.version, " ", kui::tr(ui, "candidate", "候选输出"), " · ", s.model))
                                        .flex_1()
                                        .min_w_0()
                                        .truncate()
                                        .text_size(12.0)
                                        .font_medium()
                                        .text_color(p.ink),
                                ),
                        )
                        .child(kui_ui::text_el(ui, c.candidate_output).text_size(13.0).line_height(19.5).text_color(p.ink)),
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .p(10.0)
                        .rounded(9.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_col()
                        .gap(5.0)
                        .child(
                            kui_ui::text_el(ui, str("v", prev_v, " ", kui::tr(ui, "baseline output", "基线输出")))
                                .text_size(11.5)
                                .font_medium()
                                .text_color(p.muted),
                        )
                        .child(kui_ui::text_el(ui, c.baseline_output).text_size(12.5).line_height(18.5).text_color(p.text)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Grader rubric", "评分细则")).text_size(11.5).text_color(p.muted))
                .child(rubric_rows),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .pt(8.0)
                .border_t_1()
                .border_color(p.line_soft)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, str(s.model, " · rubric v4"))
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(12.0)
                        .text_color(p.faint),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(eval_icon_btn(
                            ui,
                            key(base, "insp-prev"),
                            kui::ProIcon.ChevronUp,
                            kui::tr(ui, "Previous case", "上一条"),
                            26.0,
                            false,
                            p,
                        ))
                        .child(eval_icon_btn(
                            ui,
                            key(base, "insp-next"),
                            kui::ProIcon.ChevronDown,
                            kui::tr(ui, "Next case", "下一条"),
                            26.0,
                            false,
                            p,
                        )),
                ),
        );

    let insp_vtx_key = (kui_ui::eid_index(kui_ui::eid_child(kui_ui::eid_hash(s.model), c.id), s.version)) as i64;
    let body = kui::pro_view_transition(ui, key(base, "eval-insp-vtx"), insp_vtx_key, inner_body);
    return body, title_str;
}

// --- Interactive Pass-Rate Trend Chart ---

fn render_kpi_chart(
    s: const EvalsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    main_w: f32,
    stack_mid: bool,
    diff_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cur_rate = version_rate(s.version);
    let prev_v = max(1, s.version - 1);
    let prev_rate = version_rate(prev_v);
    let diff_pts = cur_rate - prev_rate;
    let delta_up = diff_pts >= 0;
    let delta_str: u8[>..] = if delta_up {
        str("+", diff_pts, "%")
    } else {
        str("−", -diff_pts, "%")
    };

    let plot_id = key(base, "kpi-plot");
    let plot_b = ui.bounds_of(plot_id);
    let est_w: f32 = if stack_mid {
        max(120.0, main_w - 32.0 - 32.0 - 46.0)
    } else {
        max(120.0, main_w - 32.0 - diff_w - 12.0 - 32.0 - 46.0)
    };
    if plot_b.size.width <= 4.0 {
        ui.request_animation_frame();
    }
    let w: f32 = if plot_b.size.width > 4.0 { plot_b.size.width } else { est_w };
    let h: f32 = 136.0;
    let line_c = kui_ui::rgb(0x4fb0fe);

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 3 horizontal grid lines (100%, 50%, 0%)
    let grid_ys: f32[3] = [0.5, h * 0.5, h - 0.5];
    for gi in 0..3 {
        pb.reset();
        pb.move_to(kui_ui::point(0.0, grid_ys[gi]));
        pb.line_to(kui_ui::point(w, grid_ys[gi]));
        pb.stroke_into(dl, 1.0, p.line, false);
    }

    // Smooth 12-version pass rate polyline
    pb.reset();
    for i in 0..12 {
        let tx = i / 11.0;
        let rate_f = version_rate_f32(i + 1);
        let ty = 1.0 - max(0.02, min(0.98, rate_f / 100.0));
        let pt = kui_ui::point(tx * w, ty * h);
        if i == 0 {
            pb.move_to(pt);
        } else {
            pb.line_to(pt);
        }
    }
    pb.stroke_into(dl, 1.65, line_c, true);

    // Circular hover/active version marker + vertical guide
    let marker_idx: i64 = if s.hover_version_idx >= 0 && s.hover_version_idx < 12 {
        s.hover_version_idx
    } else if s.version >= 1 && s.version < 12 {
        s.version - 1
    } else {
        -1
    };
    if marker_idx >= 0 {
        let tx = marker_idx / 11.0;
        let rate_f = version_rate_f32(marker_idx + 1);
        let ty = 1.0 - max(0.02, min(0.98, rate_f / 100.0));
        let gx = tx * w;
        let gy = ty * h;
        if s.hover_version_idx >= 0 {
            pb.reset();
            pb.move_to(kui_ui::point(gx, 0.0));
            pb.line_to(kui_ui::point(gx, h));
            pb.stroke_into(dl, 1.0, p.line_strong, false);
        }
        pb.reset();
        pb.add_circle(gx, gy, 5.0, 20);
        pb.fill_into(dl, p.card);
        pb.reset();
        pb.add_circle(gx, gy, 3.5, 20);
        pb.fill_into(dl, line_c);
    }

    var plot_box = kui_ui::div(ui)
        .id_u64(plot_id)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Pass rate by version chart", "各版本通过率趋势图"))
        .tab_index(0)
        .relative()
        .flex_1()
        .min_w_0()
        .h(h)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, w, h, dl.vertices));

    // Floating version hover tooltip
    if s.hover_version_idx >= 0 && s.hover_version_idx < 12 {
        let hov_ver = s.hover_version_idx + 1;
        let hov_date = version_date(hov_ver);
        let hov_rate = version_rate(hov_ver);
        let pop_bg = if p.dark { kui_ui::rgb(0x252527) } else { kui_ui::rgb(0xffffff) };
        var pop = kui_ui::div(ui)
            .absolute()
            .top(2.0)
            .px_pad(10.0)
            .py_pad(6.0)
            .rounded(10.0)
            .bg(pop_bg)
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::text_el(ui, str("v", hov_ver, " · ", hov_date))
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.strong)
                    .whitespace_nowrap(),
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).size(7.0).rounded(2.0).bg(line_c).flex_none())
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Pass rate", "通过率")).text_size(12.0).text_color(p.text).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str(hov_rate, "%")).ml(6.0).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()),
            );
        if s.hover_version_idx < 6 {
            pop = pop.right(8.0);
        } else {
            pop = pop.left(8.0);
        }
        plot_box = plot_box.child(pop);
    }

    let y_axis = kui_ui::div(ui)
        .h(h)
        .flex_none()
        .flex_col()
        .justify_between()
        .items_end()
        .child(kui_ui::text_el(ui, "100%").text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "50%").text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "0%").text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap());

    let x_axis = kui_ui::div(ui)
        .pl(36.0)
        .flex_row()
        .items_center()
        .justify_between()
        .child(kui_ui::text_el(ui, "v1").text_size(11.0).line_height(16.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "v7").text_size(11.0).line_height(16.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "v12").text_size(11.0).line_height(16.0).text_color(p.muted).whitespace_nowrap());

    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .p(16.0)
                .pt(14.0)
                .pb(12.0)
                .flex_1()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Pass rate by version", "各版本通过率"))
                        .text_size(12.5)
                        .line_height(18.0)
                        .text_color(p.muted),
                )
                .child(
                    kui_ui::div(ui)
                        .mt(8.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::text_el(ui, str(cur_rate, "%"))
                                .text_size(20.0)
                                .line_height(28.0)
                                .font_medium()
                                .text_color(p.strong)
                                .whitespace_nowrap(),
                        )
                        .child(
                            kui_ui::div(ui)
                                .h(20.0)
                                .px_pad(6.0)
                                .rounded(5.0)
                                .bg(if delta_up { p.green_soft } else { p.red_soft })
                                .flex_row()
                                .items_center()
                                .child(
                                    kui_ui::text_el(ui, delta_str)
                                        .text_size(12.0)
                                        .font_medium()
                                        .text_color(if delta_up { p.green_ink } else { p.red_ink })
                                        .whitespace_nowrap(),
                                ),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .mt(16.0)
                        .flex_col()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .items_start()
                                .gap(10.0)
                                .child(y_axis)
                                .child(plot_box),
                        )
                        .child(x_axis),
                ),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(10.0)
                .border_t_1()
                .border_color(p.line)
                .child(
                    kui_ui::text_el(
                        ui,
                        str(
                            kui::tr(ui, "Last 12 versions", "最近 12 个版本"),
                            " · ",
                            s.cases.len,
                            " ",
                            kui::tr(ui, "test cases", "条用例"),
                            " · ",
                            s.model,
                        ),
                    )
                    .text_size(12.0)
                    .text_color(p.muted)
                    .truncate(),
                ),
        )
}

// --- Word-Split Inline Diff Card with True Strikethrough & pro_fold Review Bar ---

fn render_plain_word(ui: kui_ui::Ui&, word: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::text_el(ui, word)
        .flex_none()
        .text_size(13.0)
        .line_height(20.0)
        .text_color(p.ink)
        .whitespace_nowrap()
}

fn render_diff_del_word(
    ui: kui_ui::Ui&,
    eid: u64,
    word: const u8[:],
    del_bg: kgpui::Hsla,
    strike_c: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(word)
        .tab_index(0)
        .relative()
        .flex_none()
        .px_pad(2.5)
        .rounded(4.0)
        .bg(del_bg)
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, word)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(2.0)
                .right(2.0)
                .top(10.0)
                .h(1.0)
                .bg(strike_c),
        )
}

fn render_diff_ins_word(
    ui: kui_ui::Ui&,
    eid: u64,
    word: const u8[:],
    add_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(word)
        .tab_index(0)
        .flex_none()
        .px_pad(2.5)
        .rounded(4.0)
        .bg(add_bg)
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, word)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
}

fn append_plain_words(flow_in: kui_ui::El, ui: kui_ui::Ui&, txt: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    var flow = flow_in;
    var pos: i64 = 0;
    while pos < txt.len {
        while pos < txt.len && is_ascii_ws(txt[pos]) { pos += 1; }
        let start = pos;
        while pos < txt.len && !is_ascii_ws(txt[pos]) { pos += 1; }
        if pos > start {
            flow = flow.child(render_plain_word(ui, txt[start..pos], p));
        }
    }
    flow
}

fn append_del_words(
    flow_in: kui_ui::El,
    ui: kui_ui::Ui&,
    base: u64,
    chg_idx: i64,
    txt: const u8[:],
    del_bg: kgpui::Hsla,
    strike_c: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var flow = flow_in;
    var pos: i64 = 0;
    var wi: i64 = 0;
    while pos < txt.len {
        while pos < txt.len && is_ascii_ws(txt[pos]) { pos += 1; }
        let start = pos;
        while pos < txt.len && !is_ascii_ws(txt[pos]) { pos += 1; }
        if pos > start {
            let eid = diff_word_eid(base, chg_idx, false, wi);
            flow = flow.child(render_diff_del_word(ui, eid, txt[start..pos], del_bg, strike_c, p));
            wi += 1;
        }
    }
    flow
}

fn append_ins_words(
    flow_in: kui_ui::El,
    ui: kui_ui::Ui&,
    base: u64,
    chg_idx: i64,
    txt: const u8[:],
    add_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var flow = flow_in;
    var pos: i64 = 0;
    var wi: i64 = 0;
    while pos < txt.len {
        while pos < txt.len && is_ascii_ws(txt[pos]) { pos += 1; }
        let start = pos;
        while pos < txt.len && !is_ascii_ws(txt[pos]) { pos += 1; }
        if pos > start {
            let eid = diff_word_eid(base, chg_idx, true, wi);
            flow = flow.child(render_diff_ins_word(ui, eid, txt[start..pos], add_bg, p));
            wi += 1;
        }
    }
    flow
}

fn render_diff_card(
    s: const EvalsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    has_fixed_w: bool,
    width_px: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let pending_count = s.pending_change_count();
    let strike_c = p.red.opacity(0.68);

    var flow = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(3.5)
        .gap_y(2.5);

    for seg in 0..15 {
        if (seg % 2) == 0 {
            flow = append_plain_words(flow, ui, prompt_text_seg(seg / 2), p);
        } else {
            let idx = seg / 2;
            if idx >= 0 && idx < s.changes.len {
                let chg = s.changes[idx];
                match chg.decision {
                    Accepted => {
                        flow = append_plain_words(flow, ui, chg.after, p);
                    },
                    Rejected => {
                        flow = append_plain_words(flow, ui, chg.before, p);
                    },
                    Pending => {
                        let is_active = s.active_change == idx;
                        let del_bg = if is_active { p.red.opacity(0.24) } else { p.red_soft };
                        let add_bg = if is_active { p.green.opacity(0.24) } else { p.green_soft };
                        flow = append_del_words(flow, ui, base, idx, chg.before, del_bg, strike_c, p);
                        flow = append_ins_words(flow, ui, base, idx, chg.after, add_bg, p);
                    },
                }
            }
        }
    }

    let review_open = s.active_change >= 0
        && s.active_change < s.changes.len
        && s.changes[s.active_change].decision == PromptChangeDecision.Pending;
    let review_idx = if review_open { s.active_change } else { s.last_review_idx };
    let review_amt = kui::pro_phase(ui, key(base, "diff-review-phase"), review_open, 0.22, 0.16);

    var has_review_fold = false;
    var review_fold = kui_ui::div(ui);
    if review_open || review_amt > 0.001 {
        has_review_fold = true;
        let review_bar = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .pb(6.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .px_pad(8.0)
                    .py_pad(5.0)
                    .rounded(8.0)
                    .bg(p.subtle)
                    .border_1()
                    .border_color(p.line_strong)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::text_el(
                            ui,
                            str(kui::tr(ui, "Change", "修改"), " ", review_idx + 1, " / ", max(1, s.changes.len)),
                        )
                        .text_size(11.5)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(eval_btn(
                                ui,
                                key(base, "chg-accept-one"),
                                kui::tr(ui, "Accept · Y", "接受 · Y"),
                                kui::ProIcon.Check,
                                true,
                                kui::ProBtnStyle.Primary,
                                true,
                                p,
                            ))
                            .child(eval_btn(
                                ui,
                                key(base, "chg-reject-one"),
                                kui::tr(ui, "Reject · N", "拒绝 · N"),
                                kui::ProIcon.Close,
                                true,
                                kui::ProBtnStyle.Secondary,
                                true,
                                p,
                            )),
                    ),
            );
        review_fold = kui::pro_fold(ui, key(base, "diff-review-fold"), review_amt, 44.0, review_bar);
    }

    let footer = if pending_count > 0 {
        kui_ui::div(ui)
            .w_full()
            .min_h(44.0)
            .pl(16.0)
            .pr(10.0)
            .py_pad(8.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .min_w(20.0)
                    .h(20.0)
                    .px_pad(6.0)
                    .rounded(5.0)
                    .bg(p.chip)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, str(pending_count)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()),
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(2.0)
                            .child(eval_icon_btn(
                                ui,
                                key(base, "diff-prev"),
                                kui::ProIcon.ChevronLeft,
                                kui::tr(ui, "Previous suggestion", "上一处修改"),
                                28.0,
                                false,
                                p,
                            ))
                            .child(eval_icon_btn(
                                ui,
                                key(base, "diff-next"),
                                kui::ProIcon.ChevronRight,
                                kui::tr(ui, "Next suggestion", "下一处修改"),
                                28.0,
                                false,
                                p,
                            )),
                    )
                    .child(eval_btn(
                        ui,
                        key(base, "diff-reject-all"),
                        kui::tr(ui, "Reject all", "全部拒绝"),
                        kui::ProIcon.Close,
                        false,
                        kui::ProBtnStyle.Secondary,
                        true,
                        p,
                    ))
                    .child(eval_btn(
                        ui,
                        key(base, "diff-accept-all"),
                        kui::tr(ui, "Accept all", "全部接受"),
                        kui::ProIcon.Check,
                        false,
                        kui::ProBtnStyle.Primary,
                        true,
                        p,
                    )),
            )
    } else {
        kui_ui::div(ui)
            .w_full()
            .min_h(44.0)
            .pl(16.0)
            .pr(10.0)
            .py_pad(8.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.green_ink).flex_none())
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "All changes reviewed", "已审核全部修改"))
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap(),
                    ),
            )
            .child(eval_btn(
                ui,
                key(base, "diff-undo"),
                kui::tr(ui, "Undo", "撤销"),
                kui::ProIcon.Undo,
                true,
                kui::ProBtnStyle.Secondary,
                true,
                p,
            ))
    };

    var card = kui_ui::div(ui)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(16.0)
                .pt(14.0)
                .pb(6.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::svg_el(ui, SPARKLE_DIFF_SVG, 14.0, 16.0, p.blue).flex_none())
                .child(
                    kui_ui::text_el(
                        ui,
                        str(
                            kui::tr(ui, "Changes in", "变更于"),
                            " v",
                            s.version,
                            " · ",
                            kui::tr(ui, "system prompt, edited by Mara Klein", "系统提示词，由 Mara Klein 编辑"),
                        ),
                    )
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(p.muted),
                ),
        )
        .child(kui_ui::div(ui).w_full().px_pad(16.0).py_pad(6.0).flex_1().child(flow));

    if has_review_fold {
        card = card.child(review_fold);
    }
    card = card.child(footer);

    if has_fixed_w {
        card.w(width_px).flex_none()
    } else {
        card.w_full()
    }
}

// --- Stat Cards, Filter Header, Table Header & Table Rows ---

fn render_stat_card(
    ui: kui_ui::Ui&,
    bar_eid: u64,
    cap: const u8[:],
    main_num: const u8[:],
    unit: const u8[:],
    delta: const u8[:],
    prev_ver: i64,
    good: bool,
    ratio: f32,
    bar_c: kgpui::Hsla,
    compact_cols: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let delta_c = if good {
        if p.dark { p.green } else { p.green_ink }
    } else {
        p.red
    };
    var num_row = kui_ui::div(ui)
        .flex_row()
        .items_end()
        .child(
            kui_ui::text_el(ui, main_num)
                .text_size(20.0)
                .line_height(28.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    if unit.len > 0 {
        num_row = num_row.child(
            kui_ui::text_el(ui, unit)
                .ml(1.0)
                .pb(3.0)
                .text_size(13.0)
                .text_color(p.faint)
                .whitespace_nowrap(),
        );
    }
    kui_ui::div(ui)
        .flex_1()
        .min_w(if compact_cols { 0.0 } else { 150.0 })
        .px_pad(16.0)
        .py_pad(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(kui_ui::text_el(ui, cap).text_size(12.5).line_height(18.0).text_color(p.muted).truncate())
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_end()
                .justify_between()
                .gap(8.0)
                .child(num_row)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_end()
                        .gap(4.0)
                        .pb(2.0)
                        .child(kui_ui::text_el(ui, delta).text_size(12.0).font_medium().text_color(delta_c).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str("vs v", prev_ver)).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
                ),
        )
        .child(kui::pro_spring_bar_keyed(
            ui,
            bar_eid,
            max(0.05, min(1.0, ratio)),
            bar_c,
            p.chip,
            4.0,
            2.0,
        ))
}

fn render_filter_tab(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_count: bool,
    cnt: i64,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var tab = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Tab)
        .aria_label(label)
        .selected(active)
        .tab_index(0)
        .relative()
        .h(24.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if active && !pill_ready { p.card } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(
            kui_ui::text_el(ui, label)
                .text_size(12.0)
                .font_medium()
                .text_color(if active { p.ink } else { p.text })
                .whitespace_nowrap(),
        );
    if !active {
        tab = tab.hover_bg(p.hover);
    }
    if has_count {
        tab = tab.child(
            kui_ui::div(ui)
                .min_w(15.0)
                .h(15.0)
                .px_pad(3.5)
                .rounded(4.0)
                .bg(if active { p.chip } else { p.chip_hover })
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, str(cnt))
                        .text_size(10.5)
                        .text_color(if active { p.ink } else { p.muted })
                        .whitespace_nowrap(),
                ),
        );
    }
    tab
}

fn render_cases_header(s: const EvalsScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    var pass_n: i64 = 0;
    var partial_n: i64 = 0;
    var fail_n: i64 = 0;
    for i in 0..s.cases.len {
        match s.cases[i].verdict {
            Pass => { pass_n += 1; },
            Partial => { partial_n += 1; },
            Fail => { fail_n += 1; },
        }
    }
    let total_n = if s.empty { 0 } else { s.cases.len };

    var row = kui_ui::div(ui)
        .w_full()
        .min_h(32.0)
        .px_pad(2.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Test cases", "测试用例")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(total_n)).text_size(14.0).text_color(p.muted).whitespace_nowrap()),
        );

    if !s.empty {
        let surface_id = key(base, "eval-flt-pill");
        let active_id = tab_eid(base, s.filter);
        let pill_ready = ui.bounds_of(surface_id).size.width >= 1.0 && ui.bounds_of(active_id).size.height >= 1.0;

        var strip = kui_ui::div(ui)
            .id_u64(surface_id)
            .relative()
            .p(2.0)
            .rounded(8.0)
            .bg(p.chip)
            .flex_row()
            .items_center()
            .gap(2.0)
            .child(kui::pro_pill_indicator(ui, surface_id, active_id, 6.0, p.card, p.line, true));

        let all_f = eval_filter_all();
        for fi in 0..4 {
            let f_tab = all_f[fi];
            let has_cnt = f_tab != EvalFilter.All;
            let cnt: i64 = match f_tab {
                Pass => pass_n,
                Partial => partial_n,
                Fail => fail_n,
                All => 0,
            };
            strip = strip.child(render_filter_tab(
                ui,
                tab_eid(base, f_tab),
                filter_label(ui, f_tab),
                has_cnt,
                cnt,
                s.filter == f_tab,
                pill_ready,
                p,
            ));
        }
        row = row.child(strip);
    }
    row
}

fn render_table_header(s: const EvalsScreen&, ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .h(40.0)
        .px_pad(18.0)
        .bg(p.card)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui_ui::div(ui).w_pct(0.30).min_w_0().child(kui_ui::text_el(ui, kui::tr(ui, "Input", "输入")).text_size(12.0).text_color(p.muted).truncate()))
        .child(kui_ui::div(ui).w_pct(0.22).min_w_0().child(kui_ui::text_el(ui, kui::tr(ui, "Expected", "期望行为")).text_size(12.0).text_color(p.muted).truncate()))
        .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, str("v", s.version, " ", kui::tr(ui, "output", "输出"))).text_size(12.0).text_color(p.muted).truncate()))
        .child(kui_ui::div(ui).w(104.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Score", "评分")).text_size(12.0).text_color(p.muted).whitespace_nowrap()))
        .child(
            kui_ui::div(ui)
                .w(62.0)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Latency", "延迟")).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
        )
}

fn render_case_row(
    ui: kui_ui::Ui&,
    base: u64,
    c: EvalCase,
    vis_pos: i64,
    is_selected: bool,
    run_state: CaseRunState,
    p: kui::ProPalette,
) -> kui_ui::El {
    let row_bg = if run_state == CaseRunState.Running {
        p.accent_soft
    } else if is_selected {
        p.select
    } else {
        kgpui::transparent_black()
    };
    let lat_str = format_latency_s(c.latency_s);
    var row = kui_ui::div(ui)
        .id_u64(case_row_eid(base, c.id))
        .role(kgpui::Role.Row)
        .aria_label(str(c.id, " ", c.input))
        .selected(is_selected)
        .tab_index(0)
        .w_full()
        .h(46.0)
        .px_pad(18.0)
        .bg(row_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_pct(0.30)
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, c.id).flex_none().text_size(11.5).text_color(p.faint).whitespace_nowrap())
                .child(
                    kui_ui::text_el(ui, c.input)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(13.0)
                        .text_color(if run_state == CaseRunState.Queued { p.faint } else { p.ink }),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_pct(0.22)
                .min_w_0()
                .child(kui_ui::text_el(ui, c.expected).w_full().truncate().text_size(13.0).text_color(p.muted)),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(
                    kui_ui::text_el(ui, c.candidate_output)
                        .w_full()
                        .truncate()
                        .text_size(13.0)
                        .text_color(if run_state == CaseRunState.Queued { p.faint } else { p.muted }),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w(104.0)
                .flex_none()
                .flex_row()
                .items_center()
                .child(render_score_pill(ui, c.verdict, c.score, run_state, p)),
        )
        .child(
            kui_ui::div(ui)
                .w(62.0)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, lat_str).text_size(13.0).text_color(p.muted).whitespace_nowrap()),
        );
    if !is_selected && run_state != CaseRunState.Running {
        row = row.hover_bg(p.hover);
    }
    if vis_pos > 0 {
        row = row.border_t_1().border_color(p.line_soft);
    }
    row
}

// --- Loading Skeleton Body (1:1 Rust Parity) ---

fn render_stat_skeleton(ui: kui_ui::Ui&, cap: const u8[:], phase: f32, compact_cols: bool, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w(if compact_cols { 0.0 } else { 150.0 })
        .px_pad(16.0)
        .py_pad(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(kui_ui::text_el(ui, cap).text_size(12.5).text_color(p.muted).truncate())
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 62.0, 22.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 58.0, 14.0, 4.0, phase)),
        )
}

fn render_table_skeleton_row(ui: kui_ui::Ui&, row_idx: i64, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .w_full()
        .h(46.0)
        .px_pad(18.0)
        .flex_row()
        .items_center()
        .gap(16.0)
        .child(kui_ui::div(ui).w_pct(0.30).min_w_0().child(kui::pro_skeleton_bar_shimmer(ui, 168.0, 14.0, 4.0, phase)))
        .child(kui_ui::div(ui).w_pct(0.22).min_w_0().child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 14.0, 4.0, phase)))
        .child(kui_ui::div(ui).flex_1().min_w_0().child(kui::pro_skeleton_bar_shimmer(ui, 184.0, 14.0, 4.0, phase)))
        .child(kui_ui::div(ui).w(100.0).flex_none().child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 20.0, 6.0, phase)))
        .child(
            kui_ui::div(ui)
                .w(56.0)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 14.0, 4.0, phase)),
        );
    if row_idx > 0 {
        row = row.border_t_1().border_color(p.line_soft);
    }
    row
}

fn render_chart_skel_bar(ui: kui_ui::Ui&, h_px: f32, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui).flex_1().h(h_px).rounded(4.0).bg(p.chip_hover.opacity(0.48))
}

fn render_loading_body(
    s: const EvalsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    phase: f32,
    stats_cols_2: bool,
    stack_mid: bool,
    diff_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let c0 = render_stat_skeleton(ui, kui::tr(ui, "Pass rate", "通过率"), phase, stats_cols_2, p);
    let c1 = render_stat_skeleton(ui, kui::tr(ui, "Avg score", "平均得分"), phase, stats_cols_2, p);
    let c2 = render_stat_skeleton(ui, kui::tr(ui, "Latency p50", "P50 延迟"), phase, stats_cols_2, p);
    let c3 = render_stat_skeleton(ui, kui::tr(ui, "Cost per 1k runs", "每 1k 次成本"), phase, stats_cols_2, p);

    let stats_row = if stats_cols_2 {
        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(12.0)
            .child(kui_ui::div(ui).w_full().flex_row().gap(12.0).child(c0).child(c1))
            .child(kui_ui::div(ui).w_full().flex_row().gap(12.0).child(c2).child(c3))
    } else {
        kui_ui::div(ui).w_full().flex_row().gap(12.0).child(c0).child(c1).child(c2).child(c3)
    };

    let heights: f32[12] = [58.0, 64.0, 74.0, 70.0, 80.0, 88.0, 84.0, 94.0, 98.0, 92.0, 108.0, 116.0];
    var bar_skels = kui_ui::div(ui).w_full().mt(18.0).h(136.0).flex_row().items_end().gap(6.0);
    for bi in 0..12 {
        bar_skels = bar_skels.child(render_chart_skel_bar(ui, heights[bi], p));
    }

    let chart_skel = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .p(16.0)
                .pt(14.0)
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Pass rate by version", "各版本通过率")).text_size(12.5).text_color(p.muted))
                .child(kui_ui::div(ui).mt(10.0).child(kui::pro_skeleton_bar_shimmer(ui, 88.0, 22.0, 5.0, phase)))
                .child(bar_skels),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(10.0)
                .border_t_1()
                .border_color(p.line)
                .child(kui::pro_skeleton_bar_shimmer(ui, 196.0, 13.0, 4.0, phase)),
        );

    var diff_skel = kui_ui::div(ui)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .pt(14.0)
                .pb(10.0)
                .flex_1()
                .flex_col()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 188.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 260.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 240.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 252.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 210.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 168.0, 14.0, 4.0, phase)),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(8.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 24.0, 20.0, 5.0, phase))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 28.0, 6.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 28.0, 6.0, phase)),
                ),
        );
    diff_skel = if stack_mid { diff_skel.w_full() } else { diff_skel.w(diff_w).flex_none() };

    var table_skels = kui_ui::div(ui)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(render_table_header(s, ui, p));
    for r in 0..6 {
        table_skels = table_skels.child(render_table_skeleton_row(ui, r, phase, p));
    }

    var mid = kui_ui::div(ui).w_full().gap(12.0).child(chart_skel).child(diff_skel);
    mid = if stack_mid { mid.flex_col() } else { mid.flex_row() };

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .p(16.0)
        .pt(12.0)
        .flex_col()
        .gap(12.0)
        .child(stats_row)
        .child(mid)
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(14.0)
                .flex_col()
                .gap(10.0)
                .child(render_cases_header(s, ui, base, p))
                .child(table_skels),
        )
}

// --- Floating Anchored Version & Model Popovers ---

fn render_version_menu_opt(
    ui: kui_ui::Ui&,
    eid: u64,
    interactive: bool,
    ver: i64,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rate = version_rate(ver);
    let lbl: u8[>..] = if ver == 12 {
        str("v12 · ", kui::tr(ui, "current", "当前"))
    } else if ver == 11 {
        str("v11 · ", kui::tr(ui, "baseline", "基线"))
    } else {
        str("v", ver)
    };
    var right_side = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, str(rate, "%")).text_size(12.0).text_color(p.muted).whitespace_nowrap());
    if active {
        right_side = right_side.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
    }
    var row = kui_ui::div(ui)
        .role(kgpui::Role.MenuItem)
        .aria_label(lbl)
        .selected(active)
        .tab_index(0)
        .relative()
        .w_full()
        .h(32.0)
        .px_pad(10.0)
        .rounded(8.0)
        .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if active { p.ink } else { p.text })
                .whitespace_nowrap(),
        )
        .child(right_side);
    if interactive {
        row = row.id_u64(eid);
    }
    if !active {
        row = row.hover_bg(p.hover);
    }
    row
}

fn render_model_menu_opt(
    ui: kui_ui::Ui&,
    eid: u64,
    interactive: bool,
    idx: i64,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let prov = model_option_provider(idx);
    let m_id = model_option_id(idx);
    let summary = model_option_summary(idx);
    var right_side = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, summary).text_size(11.5).text_color(p.muted).whitespace_nowrap());
    if active {
        right_side = right_side.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
    }
    var row = kui_ui::div(ui)
        .role(kgpui::Role.MenuItem)
        .aria_label(m_id)
        .selected(active)
        .tab_index(0)
        .relative()
        .w_full()
        .h(36.0)
        .px_pad(10.0)
        .rounded(8.0)
        .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_app_tile(ui, prov, 18.0))
                .child(
                    kui_ui::text_el(ui, m_id)
                        .text_size(12.5)
                        .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(if active { p.ink } else { p.text })
                        .whitespace_nowrap(),
                ),
        )
        .child(right_side);
    if interactive {
        row = row.id_u64(eid);
    }
    if !active {
        row = row.hover_bg(p.hover);
    }
    row
}

fn render_version_popover(
    s: const EvalsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    interactive: bool,
    ver_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let pop_bg = if p.dark { kui_ui::rgb(0x1b1b1e) } else { kui_ui::rgb(0xffffff) };
    let menu_w: f32 = 188.0;
    let trig_b = ui.bounds_of(key(base, "version-chip"));
    let page_b = ui.bounds_of(key(base, "page"));
    let local_x: f32 = if trig_b.size.width > 0.0 && page_b.size.width > 0.0 {
        max(8.0, min(max(8.0, page_b.size.width - menu_w - 8.0), trig_b.origin.x - page_b.origin.x))
    } else {
        192.0
    };
    let local_y: f32 = if trig_b.size.height > 0.0 && page_b.size.height > 0.0 {
        (trig_b.origin.y - page_b.origin.y) + trig_b.size.height + 6.0
    } else {
        44.0
    };

    let menu_id = key(base, "ver-menu");
    let has_active_opt = s.version >= 7 && s.version <= 12;
    let active_opt_id: u64 = if has_active_opt { ver_opt_eid(base, s.version) } else { 0 };
    let pill_ready = has_active_opt
        && ui.bounds_of(menu_id).size.width >= 1.0
        && ui.bounds_of(active_opt_id).size.height >= 1.0;

    var menu = kui_ui::div(ui)
        .role(kgpui::Role.Menu)
        .relative()
        .w(menu_w)
        .p(4.0)
        .rounded(12.0)
        .bg(pop_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(1.0);
    if interactive {
        menu = menu.id_u64(menu_id);
    }
    if has_active_opt {
        menu = menu.child(kui::pro_pill_indicator(
            ui,
            menu_id,
            active_opt_id,
            8.0,
            p.select,
            kgpui::transparent_black(),
            false,
        ));
    }
    let vers: i64[6] = [12, 11, 10, 9, 8, 7];
    for vi in 0..6 {
        let ver = vers[vi];
        menu = menu.child(render_version_menu_opt(
            ui,
            ver_opt_eid(base, ver),
            interactive,
            ver,
            s.version == ver,
            pill_ready,
            p,
        ));
    }

    kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(22)
        .left(local_x)
        .top(local_y - 5.0 * (1.0 - ver_amt))
        .opacity(ver_amt)
        .child(menu)
}

fn render_model_popover(
    s: const EvalsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    interactive: bool,
    model_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let pop_bg = if p.dark { kui_ui::rgb(0x1b1b1e) } else { kui_ui::rgb(0xffffff) };
    let menu_w: f32 = 248.0;
    let trig_b = ui.bounds_of(key(base, "model-chip"));
    let page_b = ui.bounds_of(key(base, "page"));
    let local_x: f32 = if trig_b.size.width > 0.0 && page_b.size.width > 0.0 {
        max(8.0, min(max(8.0, page_b.size.width - menu_w - 8.0), trig_b.origin.x - page_b.origin.x))
    } else {
        276.0
    };
    let local_y: f32 = if trig_b.size.height > 0.0 && page_b.size.height > 0.0 {
        (trig_b.origin.y - page_b.origin.y) + trig_b.size.height + 6.0
    } else {
        44.0
    };

    let menu_id = key(base, "model-menu");
    var active_idx: i64 = -1;
    for mi in 0..3 {
        if s.model == model_option_id(mi) {
            active_idx = mi;
            break;
        }
    }
    let has_active_opt = active_idx >= 0;
    let active_opt_id: u64 = if has_active_opt { model_opt_eid(base, active_idx) } else { 0 };
    let pill_ready = has_active_opt
        && ui.bounds_of(menu_id).size.width >= 1.0
        && ui.bounds_of(active_opt_id).size.height >= 1.0;

    var menu = kui_ui::div(ui)
        .role(kgpui::Role.Menu)
        .relative()
        .w(menu_w)
        .p(4.0)
        .rounded(12.0)
        .bg(pop_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(2.0);
    if interactive {
        menu = menu.id_u64(menu_id);
    }
    if has_active_opt {
        menu = menu.child(kui::pro_pill_indicator(
            ui,
            menu_id,
            active_opt_id,
            8.0,
            p.select,
            kgpui::transparent_black(),
            false,
        ));
    }
    for mi in 0..3 {
        menu = menu.child(render_model_menu_opt(
            ui,
            model_opt_eid(base, mi),
            interactive,
            mi,
            active_idx == mi,
            pill_ready,
            p,
        ));
    }

    kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(22)
        .left(local_x)
        .top(local_y - 5.0 * (1.0 - model_amt))
        .opacity(model_amt)
        .child(menu)
}

// --- Inner Evals Page Renderer ---

fn render_page(s: EvalsScreen&, ui: kui_ui::Ui&, base: u64, main_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    // 1. Evaluate animated 1.8s eval suite run progress
    var run_running = false;
    var run_frac: f32 = 0.0;
    if s.run_active {
        let elapsed = max(0.0, (kui_ui::now_secs() - s.run_started_at) as f32);
        let frac = kui_ui::clamp01(elapsed / 1.8);
        if frac >= 1.0 || rm {
            s.run_active = false;
            s.last_run_done = true;
            s.run_count += 1;
            s.show_toast(str(
                kui::tr(ui, "Eval run complete · ", "评测完成 · "),
                s.cases.len,
                kui::tr(ui, " cases", " 条用例"),
            ));
        } else {
            ui.request_animation_frame();
            run_running = true;
            run_frac = frac;
        }
    }

    let skel_phase: f32 = if s.loading && !rm {
        ui.request_animation_frame();
        let elapsed = max(0.0, (kui_ui::now_secs() - s.anim_start) as f32);
        let cyc = elapsed * 0.9;
        cyc - (floor(cyc as f64) as f32)
    } else {
        0.35
    };

    // 2. Responsive container-measured breakpoints (exact Rust thresholds)
    let compact_head = main_w < 600.0;
    let stats_cols_2 = main_w < 820.0;
    let stack_mid = main_w < 720.0;
    let diff_w: f32 = if main_w >= 960.0 { 386.0 } else { 312.0 };

    // 3. Top Header bar (`min_h 48px`)
    let shown_ver = if s.empty { 1 } else { s.version };
    var version_chip = kui_ui::div(ui)
        .id_u64(key(base, "version-chip"))
        .role(kgpui::Role.Button)
        .aria_label(str("v", shown_ver))
        .tab_index(0)
        .h(26.0)
        .px_pad(8.0)
        .rounded(7.0)
        .bg(if s.version_menu_open { p.chip_hover } else { p.chip })
        .hover_bg(p.chip_hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui_ui::text_el(ui, str("v", shown_ver)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if !s.empty && shown_ver == 12 {
        version_chip = version_chip.child(
            kui_ui::text_el(ui, kui::tr(ui, "current", "当前")).text_size(12.0).text_color(p.muted).whitespace_nowrap(),
        );
    }
    version_chip = version_chip.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let model_chip = kui_ui::div(ui)
        .id_u64(key(base, "model-chip"))
        .role(kgpui::Role.Button)
        .aria_label(s.model)
        .tab_index(0)
        .h(26.0)
        .px_pad(8.0)
        .rounded(7.0)
        .bg(if s.model_menu_open { p.chip_hover } else { p.chip })
        .hover_bg(p.chip_hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Building, 14.0, p.muted))
        .child(kui_ui::text_el(ui, s.model).text_size(12.0).text_color(p.text).whitespace_nowrap());

    let total_cases = max(1, s.cases.len);
    let meta_label: u8[>..] = if run_running {
        let done_n = min(total_cases, floor(run_frac * total_cases) as i64);
        str(kui::tr(ui, "Running", "运行中"), " ", done_n, "/", total_cases, "…")
    } else if s.last_run_done {
        str(kui::tr(ui, "Last run just now", "刚刚完成运行"))
    } else {
        str(kui::tr(ui, "Last run 2 hours ago", "上次运行于 2 小时前"))
    };

    var head_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !compact_head {
        head_right = head_right.child(
            kui_ui::text_el(ui, meta_label).text_size(12.5).text_color(p.muted).whitespace_nowrap(),
        );
    }
    head_right = head_right.child(eval_btn(
        ui,
        key(base, "run-eval-btn"),
        if run_running { kui::tr(ui, "Running…", "运行中…") } else { kui::tr(ui, "Run eval", "运行评测") },
        kui::ProIcon.Play,
        true,
        kui::ProBtnStyle.Primary,
        true,
        p,
    ));

    var header = kui_ui::div(ui)
        .id_u64(key(base, "header"))
        .relative()
        .w_full()
        .min_h(48.0)
        .pl(if !s.standalone && compact_head { 48.0 } else { 20.0 })
        .pr(12.0)
        .py_pad(8.0)
        .flex_none()
        .bg(p.panel)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .mr(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Evals", "评测")).text_size(13.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, s.prompt_name).text_size(13.0).font_medium().text_color(p.ink).truncate()),
                )
                .child(version_chip)
                .child(model_chip),
        )
        .child(head_right);

    if run_running {
        header = header.child(
            kui_ui::div(ui)
                .id_u64(key(base, "run-progress-bar"))
                .absolute()
                .left(16.0)
                .right(16.0)
                .bottom(0.0)
                .h(2.0)
                .rounded(1.0)
                .bg(p.line)
                .overflow_hidden()
                .child(
                    kui_ui::div(ui)
                        .w_pct(run_frac)
                        .h_full()
                        .rounded(1.0)
                        .bg(kui_ui::rgb(0x4fb0fe)),
                ),
        );
    }

    // 4. Main Body (Empty / Loading / Populated)
    var body = kui_ui::div(ui);
    if s.empty {
        body = kui_ui::div(ui)
            .id_u64(key(base, "empty-body"))
            .flex_1()
            .min_h_0()
            .w_full()
            .p(16.0)
            .flex_col()
            .gap(10.0)
            .child(render_cases_header(s, ui, base, p))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .w_full()
                    .rounded(12.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .p(28.0)
                    .flex_col()
                    .items_center()
                    .justify_center()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .size(40.0)
                            .rounded(10.0)
                            .bg(p.subtle)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 20.0, p.muted)),
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "No test cases yet", "暂无测试用例"))
                            .text_size(14.0)
                            .font_medium()
                            .text_color(p.ink),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Add customer inputs and expected behaviors to measure pass rate across prompt versions.",
                                "添加典型客户输入与期望回复标准，以量化各版本提示词的通过率。",
                            ),
                        )
                        .max_w(380.0)
                        .text_size(13.0)
                        .text_color(p.muted)
                        .text_center(),
                    )
                    .child(
                        kui_ui::div(ui).mt(4.0).child(eval_btn(
                            ui,
                            key(base, "add-case-btn"),
                            kui::tr(ui, "Add test case", "添加测试用例"),
                            kui::ProIcon.Plus,
                            false,
                            kui::ProBtnStyle.Primary,
                            true,
                            p,
                        )),
                    ),
            );
    } else if s.loading {
        body = kui_ui::div(ui)
            .id_u64(key(base, "loading-scroll"))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .child(render_loading_body(s, ui, base, skel_phase, stats_cols_2, stack_mid, diff_w, p).flex_none());
    } else {
        // 4 regression summary cards
        let rate_val = version_rate_f32(s.version);
        let rate_int = version_rate(s.version);
        let prev_ver = max(1, s.version - 1);
        let prov = provider_for_model(s.model);

        var model_cost_str: const u8[:] = "$1.84";
        var model_cost_delta: const u8[:] = "+$0.06";
        var model_cost_good = false;
        var model_lat_str: const u8[:] = "1.2";
        var model_lat_delta: const u8[:] = "−0.2s";
        var lat_ratio: f32 = 0.60;
        var cost_ratio: f32 = 0.74;
        if prov == "OpenAI" {
            model_cost_str = "$2.10";
            model_cost_delta = "+$0.26";
            model_cost_good = false;
            model_lat_str = "1.1";
            model_lat_delta = "−0.3s";
            lat_ratio = 0.56;
            cost_ratio = 0.84;
        } else if prov == "Gemini" {
            model_cost_str = "$1.12";
            model_cost_delta = "−$0.66";
            model_cost_good = true;
            model_lat_str = "0.9";
            model_lat_delta = "−0.5s";
            lat_ratio = 0.45;
            cost_ratio = 0.45;
        }

        let pass_bar_c = if p.dark { p.green } else { p.green_ink };
        let score_ratio = avg_score_bar_ratio(s.version);

        let sc0 = render_stat_card(
            ui, key(base, "stat-pass-bar"),
            kui::tr(ui, "Pass rate", "通过率"),
            str(rate_int, "%"), "", "+4", prev_ver, true,
            rate_val / 100.0, pass_bar_c, stats_cols_2, p,
        );
        let sc1 = render_stat_card(
            ui, key(base, "stat-score-bar"),
            kui::tr(ui, "Avg score", "平均得分"),
            "4.6", "/5", "+0.3", prev_ver, true,
            score_ratio, p.blue, stats_cols_2, p,
        );
        let sc2 = render_stat_card(
            ui, key(base, "stat-lat-bar"),
            kui::tr(ui, "Latency p50", "P50 延迟"),
            model_lat_str, "s", model_lat_delta, prev_ver, true,
            lat_ratio, p.blue, stats_cols_2, p,
        );
        let sc3 = render_stat_card(
            ui, key(base, "stat-cost-bar"),
            kui::tr(ui, "Cost per 1k runs", "每 1k 次成本"),
            model_cost_str, "", model_cost_delta, prev_ver, model_cost_good,
            cost_ratio, if model_cost_good { pass_bar_c } else { p.amber }, stats_cols_2, p,
        );

        let stats_grid = if stats_cols_2 {
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(12.0)
                .child(kui_ui::div(ui).w_full().flex_row().gap(12.0).child(sc0).child(sc1))
                .child(kui_ui::div(ui).w_full().flex_row().gap(12.0).child(sc2).child(sc3))
        } else {
            kui_ui::div(ui).w_full().flex_row().gap(12.0).child(sc0).child(sc1).child(sc2).child(sc3)
        };

        let kpi_card = render_kpi_chart(s, ui, base, main_w, stack_mid, diff_w, p);
        let diff_card = render_diff_card(s, ui, base, !stack_mid, diff_w, p);

        var mid_row = kui_ui::div(ui).w_full().gap(12.0).child(kpi_card).child(diff_card);
        mid_row = if stack_mid { mid_row.flex_col() } else { mid_row.flex_row() };

        // Test cases table
        let visible_indices = s.filtered_case_indices();
        let active_run_slot: i64 = if run_running {
            floor(run_frac * max(1, visible_indices.len)) as i64
        } else {
            -1
        };

        var rows_col = kui_ui::div(ui).w_full().flex_col();
        for vis_pos in 0..visible_indices.len {
            let case_idx = visible_indices[vis_pos];
            let c = s.cases[case_idx];
            let is_sel = s.selected_case_id == c.id;
            let r_state = if !run_running {
                CaseRunState.Done
            } else if vis_pos < active_run_slot {
                CaseRunState.Done
            } else if vis_pos == active_run_slot {
                CaseRunState.Running
            } else {
                CaseRunState.Queued
            };
            rows_col = rows_col.child(render_case_row(ui, base, c, vis_pos, is_sel, r_state, p));
        }

        let cases_vtx_key = (kui_ui::eid_index(
            kui_ui::eid_index(kui_ui::eid_hash(s.model), s.version),
            filter_to_i64(s.filter),
        )) as i64;
        let cases_vtx = kui::pro_view_transition(ui, key(base, "eval-cases-vtx"), cases_vtx_key, rows_col);

        let table_card = kui_ui::div(ui)
            .w_full()
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .overflow_hidden()
            .flex_col()
            .child(render_table_header(s, ui, p))
            .child(cases_vtx);

        let ver_vtx_key = (kui_ui::eid_index(kui_ui::eid_hash(s.model), s.version)) as i64;
        let ver_vtx = kui::pro_view_transition(
            ui,
            key(base, "eval-ver-vtx"),
            ver_vtx_key,
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(12.0)
                .child(stats_grid)
                .child(mid_row),
        );

        body = kui_ui::div(ui)
            .id_u64(key(base, "body-scroll"))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_none()
                    .p(16.0)
                    .pt(12.0)
                    .flex_col()
                    .gap(12.0)
                    .child(ver_vtx)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .mt(14.0)
                            .flex_col()
                            .gap(10.0)
                            .child(render_cases_header(s, ui, base, p))
                            .child(table_card),
                    ),
            );
    }

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .flex_col()
        .child(header)
        .child(body);

    // 5. Floating Version menu popover (scrim before menu so menu targets sit above scrim)
    let ver_amt = kui::pro_phase(ui, key(base, "ver-menu-pres"), s.version_menu_open, 0.18, 0.12);
    if s.version_menu_open || ver_amt > 0.005 {
        if s.version_menu_open {
            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "ver-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }
        page = page.child(render_version_popover(s, ui, base, s.version_menu_open, ver_amt, p));
    }

    // 6. Floating Model selector popover
    let model_amt = kui::pro_phase(ui, key(base, "model-menu-pres"), s.model_menu_open, 0.18, 0.12);
    if s.model_menu_open || model_amt > 0.005 {
        if s.model_menu_open {
            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "model-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }
        page = page.child(render_model_popover(s, ui, base, s.model_menu_open, model_amt, p));
    }

    // 7. Bottom-right timed toast (auto-dismissing + hover pause)
    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    page
}

// --- Top-Level Screen Render (Full AppShell + Resizable 370px Inspector + Standalone) ---

fn render(s: EvalsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base, shell_base);

    if s.standalone {
        let measured = ui.bounds_of(key(base, "page")).size.width;
        let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
        s.last_vp_w = ui.viewport_w;
        if measured <= 10.0 { ui.request_animation_frame(); }
        let main_w = if measured > 10.0 && !vp_changed { measured } else { max(1.0, ui.viewport_w) };
        s.measured_width = main_w;
        return s.render_page(ui, base, main_w);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let sel_idx = s.find_selected_case_idx();
    let want_panel = s.inspector_open && !s.empty && sel_idx >= 0;
    s.shell.panel_open = want_panel;
    // Keep default multi-tab work area disabled so no phantom reopen button overlaps "Run eval"
    s.shell.has_work_area = false;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if want_panel && !s.shell.panel_open {
        s.inspector_open = false;
    }

    let inset: f32 = if side_w == 0.0 { 16.0 } else if insp_w > 1.0 && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let fallback_w = max(1.0, ui.viewport_w - side_w - insp_w - inset);
    let measured = ui.bounds_of(key(base, "page")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if measured <= 10.0 { ui.request_animation_frame(); }
    let main_w = if measured > 10.0 && !vp_changed && abs(measured - fallback_w) < 60.0 {
        measured
    } else {
        fallback_w
    };
    s.measured_width = main_w;

    let page = s.render_page(ui, base, main_w);

    var panel_idx: i32 = -1;
    if insp_w > 1.0 && ui.viewport_w >= 860.0 && !s.empty && sel_idx >= 0 {
        let insp_body, insp_title = render_inspector_body(s, ui, base, sel_idx, p);
        let panel_el = s.shell.inspector_panel(ui, shell_base, insp_title, kui::ProIcon.ClipboardDoc, insp_body);
        panel_idx = panel_el.idx;
    }

    let items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home },
        kui::ShellNavItem { id: "chat", label: kui::tr(ui, "Chat", "对话"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "evals", label: kui::tr(ui, "Evals", "评测"), icon: kui::ProIcon.Sparkles, badge: "3" },
        kui::ShellNavItem { id: "datasets", label: kui::tr(ui, "Datasets", "数据集"), icon: kui::ProIcon.Database },
        kui::ShellNavItem { id: "analytics", label: kui::tr(ui, "Analytics", "数据分析"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "support-reply", label: kui::tr(ui, "Support reply", "客服回复"), icon: kui::ProIcon.Mail },
        kui::ShellNavItem { id: "ticket-triage", label: kui::tr(ui, "Ticket triage", "工单分流"), icon: kui::ProIcon.Inbox },
        kui::ShellNavItem { id: "refund-check", label: kui::tr(ui, "Refund check", "退款核验"), icon: kui::ProIcon.Coins },
        kui::ShellNavItem { id: "onboarding", label: kui::tr(ui, "Onboarding", "新客引导"), icon: kui::ProIcon.User },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Prompts", "提示词"), start_idx: 5, count: 4 },
    ];

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname_str: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
        items,
        groups,
        panel_idx,
        insp_w,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        let nav_lbl: const u8[:] = s.shell.last_event_arg;
        s.apply_nav_prompt_name(nav_lbl);
        s.emit(EvalsEvent.Navigate { label: buf64(nav_lbl) });
    }
    root
}

// --- Session-Isolated Preview Demo (Preserved `mod.k` Export Signature) ---

var previews: EvalsScreen[16] = [EvalsScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("evals:preview") {
        init_screen(s, "evals", false);
    }
    s.render(ui)
}
