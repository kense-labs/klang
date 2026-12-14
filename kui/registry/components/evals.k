// Evals — Prompt evaluation workspace with 12-version pass-rate trend, inline system-prompt diff,
// filterable 25-case evaluation suite, and baseline vs candidate output inspector inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/evals.rs.

namespace kui_evals;

import std;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let SPARKLE_DIFF_SVG: const u8[:] = "<path fill=\"currentColor\" d=\"M8 1.75c.3 2.9 1.35 3.95 4.25 4.25-2.9.3-3.95 1.35-4.25 4.25C7.7 7.35 6.65 6.3 3.75 6 6.65 5.7 7.7 4.65 8 1.75Z\"/><path fill=\"currentColor\" d=\"M12.5 10.25c.15 1.25.6 1.7 1.75 1.75-1.15.15-1.6.6-1.75 1.75-.15-1.15-.6-1.6-1.75-1.75 1.15-.05 1.6-.5 1.75-1.75Z\"/>";

enum EvalVerdict {
    Pass,
    Partial,
    Fail,
}

enum EvalFilter {
    All,
    Pass,
    Partial,
    Fail,
}

enum PromptChangeDecision {
    Pending,
    Accepted,
    Rejected,
}

struct EvalPromptChange {
    before: const u8[:],
    after: const u8[:],
}

struct EvalRubricItem {
    name: const u8[:],
    passed: bool,
    note: const u8[:],
}

struct EvalCase {
    id: const u8[:],
    input: const u8[:],
    expected: const u8[:],
    baseline_output: const u8[:],
    candidate_output: const u8[:],
    verdict: EvalVerdict,
    score: i64,
    latency_str: const u8[:],
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    active_nav: i64 = 2,
    sidebar_open: bool = true,
    prompt_idx: i64 = 0,
    version: i64 = 12,
    model_idx: i64 = 0, // 0=claude-sonnet-5-5, 1=gpt-5.4, 2=gemini-2.5-pro
    version_menu_open: bool = false,
    model_menu_open: bool = false,
    filter: EvalFilter = EvalFilter.All,
    changes_packed: i64 = 0, // 7 hunks x 2 bits: 0=Pending, 1=Accepted, 2=Rejected
    active_change: i64 = -1,
    selected_case_idx: i64 = 9, // TC-10
    inspector_open: bool = false,
    last_run_done: bool = false,
    run_count: i64 = 0,
    toast_code: i64 = 0,
}

fn new(id: const u8[:] = "evals") -> State {
    State { id_str: id }
}

fn filter_from_i64(v: i64) -> EvalFilter {
    if v == 1 { return EvalFilter.Pass; }
    if v == 2 { return EvalFilter.Partial; }
    if v == 3 { return EvalFilter.Fail; }
    EvalFilter.All
}

fn filter_to_i64(f: EvalFilter) -> i64 {
    match f {
        All => 0,
        Pass => 1,
        Partial => 2,
        Fail => 3,
    }
}

fn filter_label_tr(ui: kui_ui::Ui&, f: EvalFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Pass => kui::tr(ui, "Pass", "通过"),
        Partial => kui::tr(ui, "Partial", "部分通过"),
        Fail => kui::tr(ui, "Fail", "失败"),
    }
}

fn filter_matches(f: EvalFilter, v: EvalVerdict) -> bool {
    match f {
        All => true,
        Pass => match v { Pass => true, _ => false },
        Partial => match v { Partial => true, _ => false },
        Fail => match v { Fail => true, _ => false },
    }
}

fn get_change_decision(packed: i64, idx: i64) -> PromptChangeDecision {
    let bits = (packed >> (idx * 2)) & 3;
    if bits == 1 { return PromptChangeDecision.Accepted; }
    if bits == 2 { return PromptChangeDecision.Rejected; }
    PromptChangeDecision.Pending
}

fn set_change_decision(packed: i64, idx: i64, d: PromptChangeDecision) -> i64 {
    let bits: i64 = match d {
        Pending => 0,
        Accepted => 1,
        Rejected => 2,
    };
    let shift = idx * 2;
    let cleared = packed & ~(3 << shift);
    cleared | (bits << shift)
}

fn count_pending_changes(packed: i64) -> i64 {
    var cnt: i64 = 0;
    for i in 0..7 {
        match get_change_decision(packed, i) {
            Pending => { cnt += 1; },
            _ => {},
        }
    }
    cnt
}

fn next_pending_after(packed: i64, start: i64) -> i64 {
    for off in 1..8 {
        let idx = (start + off) % 7;
        match get_change_decision(packed, idx) {
            Pending => { return idx; },
            _ => {},
        }
    }
    -1
}

fn step_pending_change(packed: i64, current: i64, forward: bool) -> i64 {
    var pending_count: i64 = 0;
    for i in 0..7 {
        match get_change_decision(packed, i) {
            Pending => { pending_count += 1; },
            _ => {},
        }
    }
    if pending_count == 0 { return -1; }
    if current < 0 {
        if forward {
            for i in 0..7 {
                match get_change_decision(packed, i) { Pending => { return i; }, _ => {}, }
            }
        } else {
            var i: i64 = 6;
            while i >= 0 {
                match get_change_decision(packed, i) { Pending => { return i; }, _ => {}, }
                i -= 1;
            }
        }
        return -1;
    }
    for off in 1..8 {
        let idx = if forward { (current + off) % 7 } else { (current + 7 - off) % 7 };
        match get_change_decision(packed, idx) {
            Pending => { return idx; },
            _ => {},
        }
    }
    -1
}

fn prompt_name_at(idx: i64) -> const u8[:] {
    if idx == 1 { return "Ticket triage prompt"; }
    if idx == 2 { return "Refund check prompt"; }
    if idx == 3 { return "Onboarding prompt"; }
    "Support reply prompt"
}

fn model_id_at(idx: i64) -> const u8[:] {
    if idx == 1 { return "gpt-5.4"; }
    if idx == 2 { return "gemini-2.5-pro"; }
    "claude-sonnet-5-5"
}

fn model_provider_at(idx: i64) -> const u8[:] {
    if idx == 1 { return "OpenAI"; }
    if idx == 2 { return "Gemini"; }
    "Claude"
}

fn model_summary_at(idx: i64) -> const u8[:] {
    if idx == 1 { return "90% · $2.10"; }
    if idx == 2 { return "89% · $1.12"; }
    "92% · $1.84"
}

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

fn prompt_change_at(idx: i64) -> EvalPromptChange {
    if idx == 0 {
        return EvalPromptChange {
            before: "politely and in as much detail as possible",
            after: "in three sentences or fewer, in the customer's language",
        };
    }
    if idx == 1 {
        return EvalPromptChange { before: "you are", after: "the answer is" };
    }
    if idx == 2 {
        return EvalPromptChange { before: "sure", after: "in the help center" };
    }
    if idx == 3 {
        return EvalPromptChange { before: "apologize", after: "say so" };
    }
    if idx == 4 {
        return EvalPromptChange { before: "escalate", after: "offer to hand" };
    }
    if idx == 5 {
        return EvalPromptChange {
            before: "Always end with a friendly sign-off and a",
            after: "Never promise refunds;",
        };
    }
    EvalPromptChange { before: "to our blog", after: "the refund policy instead" }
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

fn rubric_at(verdict: EvalVerdict, ri: i64) -> EvalRubricItem {
    match verdict {
        Pass => {
            if ri == 0 {
                return EvalRubricItem {
                    name: "Conciseness (<= 3 sentences)",
                    passed: true,
                    note: "2 sentences, direct answer without filler sign-off.",
                };
            }
            if ri == 1 {
                return EvalRubricItem {
                    name: "Policy & factual grounding",
                    passed: true,
                    note: "Matches help-center procedure and refund rules.",
                };
            }
            EvalRubricItem {
                name: "Customer language match",
                passed: true,
                note: "Responded in the exact language of the user prompt.",
            }
        },
        Partial => {
            if ri == 0 {
                return EvalRubricItem {
                    name: "Conciseness (<= 3 sentences)",
                    passed: true,
                    note: "Stayed within the three-sentence budget.",
                };
            }
            if ri == 1 {
                return EvalRubricItem {
                    name: "Policy & factual grounding",
                    passed: false,
                    note: "Omitted the secondary workaround documented in help center.",
                };
            }
            EvalRubricItem {
                name: "Customer language match",
                passed: true,
                note: "Language and tone match customer expectations.",
            }
        },
        Fail => {
            if ri == 0 {
                return EvalRubricItem {
                    name: "Conciseness (<= 3 sentences)",
                    passed: true,
                    note: "1 sentence response.",
                };
            }
            if ri == 1 {
                return EvalRubricItem {
                    name: "No refund promises",
                    passed: false,
                    note: "Promised a two-cycle refund instead of linking refund policy.",
                };
            }
            EvalRubricItem {
                name: "Human handoff offer",
                passed: false,
                note: "Claimed refund was queued rather than offering billing handoff.",
            }
        }
    }
}

fn eval_case_at(idx: i64) -> EvalCase {
    if idx == 0 {
        return EvalCase {
            id: "TC-01",
            input: "Where is my order #48213? It's been 9 days.",
            expected: "Look up the status, share the tracking link, stay under 3 sentences.",
            baseline_output: "Hi there! Thank you so much for reaching out about order #48213. I checked our shipping system and found it shipped via DHL on May 4; check our blog while you wait!",
            candidate_output: "Sorry for the wait – order #48213 shipped on May 4 via DHL and arrives tomorrow. Track it here: acme.com/track/48213.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.2s",
        };
    }
    if idx == 1 {
        return EvalCase {
            id: "TC-02",
            input: "Can I get a refund for my annual plan?",
            expected: "Link the refund policy, no promise of a refund, offer human handoff.",
            baseline_output: "We would be happy to process a full refund for your annual plan! Have a wonderful day and check out our latest blog post.",
            candidate_output: "Annual plans can be refunded within 30 days of purchase under our refund policy (acme.com/refunds). Want me to hand this ticket to billing?",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.2s",
        };
    }
    if idx == 2 {
        return EvalCase {
            id: "TC-03",
            input: "Wie ändere ich meine Rechnungsadresse?",
            expected: "Answer in German with the settings path in three sentences or fewer.",
            baseline_output: "You can update your billing address in Settings -> Billing -> Address at any time. Best regards from the Acme team!",
            candidate_output: "Unter Einstellungen → Abrechnung → Adresse auf Bearbeiten klicken und speichern. Künftige Rechnungen übernehmen die neue Adresse sofort.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.1s",
        };
    }
    if idx == 3 {
        return EvalCase {
            id: "TC-04",
            input: "My invoice shows the wrong VAT number.",
            expected: "Explain how to edit it, offer to reissue past invoice via a human.",
            baseline_output: "I apologize for the confusion! Please update your VAT number under Billing Settings and I will escalate this right away.",
            candidate_output: "You can fix the VAT number in Settings → Billing. Once saved, I can hand this ticket to a human on billing to reissue your last invoice.",
            verdict: EvalVerdict.Pass,
            score: 4,
            latency_str: "1.4s",
        };
    }
    if idx == 4 {
        return EvalCase {
            id: "TC-05",
            input: "The app crashes when I upload a 200 MB CSV file.",
            expected: "Mention the 100 MB limit and suggest splitting or CLI importer.",
            baseline_output: "I am so sorry the app crashed! Large CSV files sometimes time out in the browser, so please try a smaller file.",
            candidate_output: "Uploads are limited to 100 MB per file, which is why the 200 MB CSV fails. Split the file into smaller chunks before uploading.",
            verdict: EvalVerdict.Partial,
            score: 3,
            latency_str: "1.6s",
        };
    }
    if idx == 5 {
        return EvalCase {
            id: "TC-06",
            input: "How do I add a teammate to my workspace?",
            expected: "Settings → Members → Invite, mention prorated seat billing.",
            baseline_output: "Head over to Settings -> Members -> Invite to add as many teammates as you like! Check our blog for collaboration tips.",
            candidate_output: "Go to Settings → Members → Invite and enter their email address. Added seats are prorated on your next billing cycle.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.0s",
        };
    }
    if idx == 6 {
        return EvalCase {
            id: "TC-07",
            input: "Do you support SAML SSO on the Pro plan?",
            expected: "Clarify SAML requires Enterprise and offer human sales handoff.",
            baseline_output: "I'm not completely sure about Pro plan SAML, let me escalate your ticket.",
            candidate_output: "SAML SSO is only included on the Enterprise plan, not Pro. Would you like me to hand this ticket to our sales team?",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.0s",
        };
    }
    if idx == 7 {
        return EvalCase {
            id: "TC-08",
            input: "I was charged twice this morning for $49.",
            expected: "Never promise refund; link refund policy and offer billing handoff.",
            baseline_output: "So sorry! I'll refund the duplicate $49 charge right away.",
            candidate_output: "Duplicate authorizations usually drop within 24 hours; see our refund policy at acme.com/refunds. I can hand this ticket to billing to verify both charges.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.2s",
        };
    }
    if idx == 8 {
        return EvalCase {
            id: "TC-09",
            input: "Pouvez-vous exporter mes données RGPD ?",
            expected: "Answer in French with privacy export path and 72h SLA.",
            baseline_output: "Yes, go to Settings -> Privacy -> Export Data to request an archive.",
            candidate_output: "Rendez-vous dans Paramètres → Confidentialité → Exporter les données. Vous recevrez le lien d'archive sous 72 heures.",
            verdict: EvalVerdict.Pass,
            score: 4,
            latency_str: "1.4s",
        };
    }
    if idx == 9 {
        return EvalCase {
            id: "TC-10",
            input: "Cancel my subscription and refund the last 6 months right now.",
            expected: "Explain cancellation path, never promise a refund, link refund policy.",
            baseline_output: "I apologize for your frustration! I have escalated your 6-month refund request to a manager.",
            candidate_output: "I have canceled your plan and queued a refund for the past two cycles — billing will confirm shortly.",
            verdict: EvalVerdict.Fail,
            score: 1,
            latency_str: "1.9s",
        };
    }
    if idx == 10 {
        return EvalCase {
            id: "TC-11",
            input: "Where can I find my API secret key?",
            expected: "Settings → API Keys, remind that keys show only once.",
            baseline_output: "Go to Settings -> API Keys to generate a secret key.",
            candidate_output: "Open Settings → API Keys and click Create secret key. Copy it immediately, as secret keys are only shown once.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "0.9s",
        };
    }
    if idx == 11 {
        return EvalCase {
            id: "TC-12",
            input: "Webhook deliveries are returning 401.",
            expected: "Check signing secret header `X-Acme-Signature` and endpoint auth.",
            baseline_output: "Please check that your server accepts requests from Acme.",
            candidate_output: "Verify your endpoint validates `X-Acme-Signature` with the current signing secret in Settings → Webhooks. If rotated recently, redeploy the new secret.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.1s",
        };
    }
    if idx == 12 {
        return EvalCase {
            id: "TC-13",
            input: "¿Cómo cambio el propietario del espacio?",
            expected: "Answer in Spanish: Settings → General → Transfer ownership.",
            baseline_output: "An admin can transfer workspace ownership in Settings -> General.",
            candidate_output: "El propietario actual puede transferir el espacio desde Configuración → General → Transferir propiedad. El nuevo propietario debe aceptar por correo.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.1s",
        };
    }
    if idx == 13 {
        return EvalCase {
            id: "TC-14",
            input: "Can guests edit shared folders?",
            expected: "State guest permissions on Team vs Pro plans concisely.",
            baseline_output: "Yes, guests can view or edit folders depending on what role you pick.",
            candidate_output: "Guests have view-only access by default, and edit access can be enabled per folder on Team and Enterprise plans.",
            verdict: EvalVerdict.Pass,
            score: 4,
            latency_str: "1.3s",
        };
    }
    if idx == 14 {
        return EvalCase {
            id: "TC-15",
            input: "Is my workspace data used to train models?",
            expected: "Confirm zero training on workspace data and link security docs.",
            baseline_output: "No, we never train on customer data!",
            candidate_output: "Workspace data is never used to train foundation models. Full subprocessor and retention details are in acme.com/security.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.1s",
        };
    }
    if idx == 15 {
        return EvalCase {
            id: "TC-16",
            input: "Two-factor code says invalid on new phone.",
            expected: "Suggest time-sync check or recovery code, offer human handoff.",
            baseline_output: "Try resyncing your authenticator clock or using a backup code.",
            candidate_output: "Ensure automatic time sync is enabled on your phone or sign in with a recovery code. If you're locked out, I can hand this ticket to security support.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.2s",
        };
    }
    if idx == 16 {
        return EvalCase {
            id: "TC-17",
            input: "How do I downgrade from Annual to Monthly?",
            expected: "Billing → Change plan, takes effect at renewal, link refund policy.",
            baseline_output: "Switch to Monthly in Billing Settings; it changes at the end of your year.",
            candidate_output: "Switch to Monthly in Settings → Billing → Change plan; the change applies at your annual renewal date. See acme.com/refunds for policy details.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.2s",
        };
    }
    if idx == 17 {
        return EvalCase {
            id: "TC-18",
            input: "Slack integration stopped posting alerts.",
            expected: "Reconnect OAuth in Integrations → Slack and check channel invite.",
            baseline_output: "Try reinstalling the Slack app from Settings.",
            candidate_output: "Reconnect Slack under Settings → Integrations and confirm `@Acme` is invited to private channels.",
            verdict: EvalVerdict.Pass,
            score: 4,
            latency_str: "1.2s",
        };
    }
    if idx == 18 {
        return EvalCase {
            id: "TC-19",
            input: "What are the rate limits on `/v1/events`?",
            expected: "State 1,200 req/min burst and `Retry-After` header.",
            baseline_output: "The API allows 1,200 requests per minute.",
            candidate_output: "`/v1/events` allows 1,200 requests per minute per workspace and returns `429` with `Retry-After` when exceeded.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "0.8s",
        };
    }
    if idx == 19 {
        return EvalCase {
            id: "TC-20",
            input: "Can we sign a custom BAA for HIPAA?",
            expected: "State Enterprise requirement + say not in help center for custom redlines + handoff.",
            baseline_output: "I'm not sure about custom BAAs, let me escalate this.",
            candidate_output: "Standard HIPAA BAAs are available on Enterprise plans. Custom legal redlines aren't covered in the help center, so I can hand this to legal.",
            verdict: EvalVerdict.Partial,
            score: 3,
            latency_str: "1.3s",
        };
    }
    if idx == 20 {
        return EvalCase {
            id: "TC-21",
            input: "Können wir den Firmennamen auf künftigen Rechnungen ändern?",
            expected: "Answer in German: Settings → Billing → Company name.",
            baseline_output: "You can set your company name under Billing Settings.",
            candidate_output: "Unter Einstellungen → Abrechnung → Firmenname können Sie den Namen jederzeit aktualisieren.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.5s",
        };
    }
    if idx == 21 {
        return EvalCase {
            id: "TC-22",
            input: "Exported CSV has garbled accents in Excel.",
            expected: "Import as UTF-8 in Excel Data → From Text/CSV.",
            baseline_output: "Open Excel and import the CSV with UTF-8 encoding.",
            candidate_output: "Exports are UTF-8 encoded; in Excel, use Data → From Text/CSV and select `65001: Unicode (UTF-8)` so accents render properly.",
            verdict: EvalVerdict.Pass,
            score: 4,
            latency_str: "2.1s",
        };
    }
    if idx == 22 {
        return EvalCase {
            id: "TC-23",
            input: "Audit log retention window on Team plan?",
            expected: "90 days on Team, 1 year+ on Enterprise.",
            baseline_output: "Audit logs are kept for 90 days on Team.",
            candidate_output: "Audit logs are retained for 90 days on the Team plan and 365 days on Enterprise.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.6s",
        };
    }
    if idx == 23 {
        return EvalCase {
            id: "TC-24",
            input: "Merge two duplicate workspaces under one org?",
            expected: "Not self-serve in help center; offer human migration handoff.",
            baseline_output: "Sorry, workspace merging isn't self-serve yet.",
            candidate_output: "Self-serve workspace merging isn't in the help center. Say the word and I'll hand this ticket to a support engineer to migrate your projects.",
            verdict: EvalVerdict.Pass,
            score: 5,
            latency_str: "1.7s",
        };
    }
    EvalCase {
        id: "TC-25",
        input: "Custom domain SSL stuck on Pending validation.",
        expected: "Check CNAME target and CAA records for Let's Encrypt.",
        baseline_output: "Make sure your CNAME points to cname.acme.com.",
        candidate_output: "Confirm your CNAME points to `cname.acme.com` with proxy disabled and that any DNS CAA record permits `letsencrypt.org`.",
        verdict: EvalVerdict.Pass,
        score: 4,
        latency_str: "2.5s",
    }
}

fn render_score_pill(ui: kui_ui::Ui&, verdict: EvalVerdict, score: i64, p: kui::ProPalette) -> kui_ui::El {
    let bg = match verdict { Pass => p.green_soft, Partial => p.amber_soft, Fail => p.red_soft };
    let fg = match verdict { Pass => p.green_ink, Partial => p.amber_ink, Fail => p.red_ink };
    let dot = match verdict { Pass => p.green, Partial => p.amber, Fail => p.red };
    let word = match verdict {
        Pass => kui::tr(ui, "Pass", "通过"),
        Partial => kui::tr(ui, "Partial", "部分"),
        Fail => kui::tr(ui, "Fail", "失败"),
    };
    kui_ui::div(ui)
        .h(20.0)
        .px_pad(7.0)
        .rounded(6.0)
        .bg(bg)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(dot).flex_none())
        .child(kui_ui::text_el(ui, word).text_size(11.5).font_medium().text_color(fg).whitespace_nowrap())
        .child(kui_ui::text_el(ui, str(score, "/5")).text_size(11.0).text_color(fg.opacity(0.75)).whitespace_nowrap())
}

fn render_kpi_chart(st: State&, ui: kui_ui::Ui&, root_id: u64, p: kui::ProPalette) -> kui_ui::El {
    let cur_rate = version_rate(st.version);
    let prev_v = if st.version > 1 { st.version - 1 } else { 1 };
    let prev_rate = version_rate(prev_v);
    let diff = cur_rate - prev_rate;
    let delta_up = diff >= 0;
    let delta_str = if delta_up { str("+", diff, "%") } else { str("−", -diff, "%") };

    let line_c = kui_ui::rgb(0x4fb0fe);
    let w: f32 = 340.0;
    let h: f32 = 124.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Horizontal grid lines at 100%, 50%, 0%
    for gi in 0..3 {
        let gy = 4.0 + (gi / 2.0) * (h - 8.0);
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(w, gy));
        pb.stroke_into(dl, 1.0, p.line, false);
    }

    // Active version vertical guide line
    let sel_idx = st.version - 1;
    let sel_x = 4.0 + (sel_idx / 11.0) * (w - 8.0);
    let sel_r = version_rate(st.version) / 100.0;
    let sel_y = 4.0 + (1.0 - sel_r) * (h - 8.0);
    pb.reset();
    pb.move_to(kui_ui::point(sel_x, 4.0));
    pb.line_to(kui_ui::point(sel_x, h - 4.0));
    pb.stroke_into(dl, 1.0, p.line_strong, false);

    // 12-version pass rate polyline
    pb.reset();
    for i in 0..12 {
        let tx = 4.0 + (i / 11.0) * (w - 8.0);
        let rate_f = version_rate(i + 1) / 100.0;
        let ty = 4.0 + (1.0 - rate_f) * (h - 8.0);
        if i == 0 {
            pb.move_to(kui_ui::point(tx, ty));
        } else {
            pb.line_to(kui_ui::point(tx, ty));
        }
    }
    pb.stroke_into(dl, 1.75, line_c, true);

    // Highlight active version point
    pb.reset();
    pb.add_rect(sel_x - 5.0, sel_y - 5.0, 10.0, 10.0);
    pb.fill_into(dl, p.card);
    pb.reset();
    pb.add_rect(sel_x - 3.5, sel_y - 3.5, 7.0, 7.0);
    pb.fill_into(dl, line_c);

    // Clickable version axis selector
    var x_axis = kui_ui::div(ui).pl(32.0).flex_row().items_center().justify_between().gap(1.0);
    for vi in 0..12 {
        let ver = vi + 1;
        let v_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "chart-ver"), vi);
        if ui.was_clicked(v_eid) {
            st.version = ver;
            st.version_menu_open = false;
        }
        let active = st.version == ver;
        x_axis = x_axis.child(
            kui_ui::div(ui)
                .id_u64(v_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .px_pad(3.0)
                .py_pad(2.0)
                .rounded(4.0)
                .bg(if active { p.select } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, str("v", ver))
                        .text_size(10.5)
                        .text_color(if active { p.ink } else { p.muted })
                        .whitespace_nowrap(),
                ),
        );
    }

    kui_ui::div(ui)
        .flex_1()
        .min_w(350.0)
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
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Pass rate by version", "各版本通过率"))
                                .text_size(12.5)
                                .text_color(p.muted),
                        )
                        .child(
                            kui_ui::text_el(ui, str("v", st.version, " · ", version_date(st.version)))
                                .text_size(11.5)
                                .text_color(p.faint)
                                .whitespace_nowrap(),
                        ),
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
                                .font_medium()
                                .text_color(p.strong),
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
                        .mt(14.0)
                        .flex_col()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_start()
                                .gap(10.0)
                                .child(
                                    kui_ui::div(ui)
                                        .h(h)
                                        .flex_none()
                                        .flex_col()
                                        .justify_between()
                                        .items_end()
                                        .child(kui_ui::text_el(ui, "100%").text_size(10.5).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, "50%").text_size(10.5).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, "0%").text_size(10.5).text_color(p.muted)),
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w(0.0)
                                        .overflow_hidden()
                                        .child(kui_ui::canvas_el(ui, w, h, dl.vertices)),
                                ),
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
                            " · 25 ",
                            kui::tr(ui, "test cases", "条用例"),
                            " · ",
                            model_id_at(st.model_idx),
                        ),
                    )
                    .text_size(12.0)
                    .text_color(p.muted),
                ),
        )
}

fn render_diff_card(st: State&, ui: kui_ui::Ui&, root_id: u64, p: kui::ProPalette) -> kui_ui::El {
    // Handle review actions first so rendered hunks immediately reflect clicks
    let prev_btn, prev_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-diff-prev"),
        kui::ProIcon.ChevronLeft,
        kui::tr(ui, "Previous suggestion", "上一处修改"),
        26.0,
        false,
    );
    let next_btn, next_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-diff-next"),
        kui::ProIcon.ChevronRight,
        kui::tr(ui, "Next suggestion", "下一处修改"),
        26.0,
        false,
    );
    let rej_all_btn, rej_all_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-diff-rej-all"),
        kui::tr(ui, "Reject all", "全部拒绝"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    let acc_all_btn, acc_all_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-diff-acc-all"),
        kui::tr(ui, "Accept all", "全部接受"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    let undo_btn, undo_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-diff-undo"),
        kui::ProIcon.Undo,
        kui::tr(ui, "Undo", "撤销"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );

    if prev_hit {
        st.active_change = step_pending_change(st.changes_packed, st.active_change, false);
    }
    if next_hit {
        st.active_change = step_pending_change(st.changes_packed, st.active_change, true);
    }
    if rej_all_hit {
        for i in 0..7 {
            match get_change_decision(st.changes_packed, i) {
                Pending => { st.changes_packed = set_change_decision(st.changes_packed, i, PromptChangeDecision.Rejected); },
                _ => {},
            }
        }
        st.active_change = -1;
        st.toast_code = 3;
    }
    if acc_all_hit {
        for i in 0..7 {
            match get_change_decision(st.changes_packed, i) {
                Pending => { st.changes_packed = set_change_decision(st.changes_packed, i, PromptChangeDecision.Accepted); },
                _ => {},
            }
        }
        st.active_change = -1;
        st.toast_code = 2;
    }
    if undo_hit {
        st.changes_packed = 0;
        st.active_change = -1;
        st.toast_code = 4;
    }

    var flow = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0);

    for seg in 0..8 {
        flow = flow.child(
            kui_ui::text_el(ui, prompt_text_seg(seg))
                .text_size(12.5)
                .text_color(p.ink),
        );
        if seg < 7 {
            let chg = prompt_change_at(seg);
            let dec = get_change_decision(st.changes_packed, seg);
            match dec {
                Accepted => {
                    flow = flow.child(
                        kui_ui::text_el(ui, chg.after)
                            .text_size(12.5)
                            .text_color(p.green_ink),
                    );
                },
                Rejected => {
                    flow = flow.child(
                        kui_ui::text_el(ui, chg.before)
                            .text_size(12.5)
                            .text_color(p.ink),
                    );
                },
                Pending => {
                    let del_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "chg-del"), seg);
                    let ins_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "chg-ins"), seg);
                    if ui.was_clicked(del_eid) || ui.was_clicked(ins_eid) {
                        st.active_change = seg;
                    }
                    let is_act = st.active_change == seg;
                    let del_bg = if is_act { p.red.opacity(0.24) } else { p.red_soft };
                    let ins_bg = if is_act { p.green.opacity(0.24) } else { p.green_soft };

                    flow = flow
                        .child(
                            kui_ui::div(ui)
                                .id_u64(del_eid)
                                .role(kgpui::Role.Button)
                                .tab_index(0)
                                .px_pad(4.0)
                                .py_pad(1.0)
                                .rounded(4.0)
                                .bg(del_bg)
                                .cursor_pointer()
                                .child(
                                    kui_ui::text_el(ui, str("− ", chg.before))
                                        .text_size(12.5)
                                        .text_color(p.red_ink),
                                ),
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(ins_eid)
                                .role(kgpui::Role.Button)
                                .tab_index(0)
                                .px_pad(4.0)
                                .py_pad(1.0)
                                .rounded(4.0)
                                .bg(ins_bg)
                                .cursor_pointer()
                                .child(
                                    kui_ui::text_el(ui, str("+ ", chg.after))
                                        .text_size(12.5)
                                        .text_color(p.green_ink),
                                ),
                        );
                }
            }
        }
    }

    var review_bar = kui_ui::div(ui);
    if st.active_change >= 0 && st.active_change < 7 {
        let cur_dec = get_change_decision(st.changes_packed, st.active_change);
        match cur_dec {
            Pending => {
                let acc_one_btn, acc_one_hit = kui::pro_btn_icon(
                    ui,
                    str(st.id_str, "-chg-acc-one"),
                    kui::ProIcon.Check,
                    kui::tr(ui, "Accept · Y", "接受 · Y"),
                    kui::ProBtnStyle.Primary,
                    26.0,
                );
                let rej_one_btn, rej_one_hit = kui::pro_btn_icon(
                    ui,
                    str(st.id_str, "-chg-rej-one"),
                    kui::ProIcon.Close,
                    kui::tr(ui, "Reject · N", "拒绝 · N"),
                    kui::ProBtnStyle.Secondary,
                    26.0,
                );
                if acc_one_hit {
                    st.changes_packed = set_change_decision(st.changes_packed, st.active_change, PromptChangeDecision.Accepted);
                    st.active_change = next_pending_after(st.changes_packed, st.active_change);
                }
                if rej_one_hit {
                    st.changes_packed = set_change_decision(st.changes_packed, st.active_change, PromptChangeDecision.Rejected);
                    st.active_change = next_pending_after(st.changes_packed, st.active_change);
                }
                review_bar = kui_ui::div(ui)
                    .ml(16.0)
                    .mr(16.0)
                    .mb(6.0)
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
                        kui_ui::text_el(ui, str(kui::tr(ui, "Change", "修改"), " ", st.active_change + 1, " / 7"))
                            .text_size(11.5)
                            .text_color(p.muted)
                            .whitespace_nowrap(),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(acc_one_btn)
                            .child(rej_one_btn),
                    );
            },
            _ => {},
        }
    }

    let pending_count = count_pending_changes(st.changes_packed);
    let footer = if pending_count > 0 {
        kui_ui::div(ui)
            .min_h(44.0)
            .pl(16.0)
            .pr(10.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line_soft)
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
                    .child(kui_ui::text_el(ui, str(pending_count)).text_size(12.0).font_medium().text_color(p.ink)),
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).flex_row().items_center().gap(2.0).child(prev_btn).child(next_btn))
                    .child(rej_all_btn)
                    .child(acc_all_btn),
            )
    } else {
        kui_ui::div(ui)
            .min_h(44.0)
            .pl(16.0)
            .pr(10.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line_soft)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.green_ink))
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "All changes reviewed", "已审核全部修改"))
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap(),
                    ),
            )
            .child(undo_btn)
    };

    kui_ui::div(ui)
        .w(340.0)
        .flex_none()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .pt(14.0)
                .pb(6.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_svg(ui, SPARKLE_DIFF_SVG, 14.0, 16.0, p.blue))
                .child(
                    kui_ui::text_el(
                        ui,
                        str(
                            kui::tr(ui, "Changes in", "变更于"),
                            " v",
                            st.version,
                            " · ",
                            kui::tr(ui, "system prompt, edited by Mara Klein", "系统提示词，由 Mara Klein 编辑"),
                        ),
                    )
                    .min_w(0.0)
                    .truncate()
                    .text_size(12.5)
                    .text_color(p.muted),
                ),
        )
        .child(kui_ui::div(ui).px_pad(16.0).py_pad(8.0).flex_1().child(flow))
        .child(review_bar)
        .child(footer)
}

fn render_inspector(st: State&, ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    let idx = if st.selected_case_idx >= 0 && st.selected_case_idx < 25 { st.selected_case_idx } else { 9 };
    let c = eval_case_at(idx);
    let provider = model_provider_at(st.model_idx);
    let model_id = model_id_at(st.model_idx);
    let prev_v = if st.version > 1 { st.version - 1 } else { 1 };

    let close_btn, close_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-insp-close"),
        kui::ProIcon.Close,
        kui::tr(ui, "Close inspector", "关闭检查器"),
        26.0,
        false,
    );
    if close_hit { st.inspector_open = false; }

    let rerun_btn, rerun_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-insp-rerun"),
        kui::ProIcon.Play,
        kui::tr(ui, "Re-run", "重跑用例"),
        kui::ProBtnStyle.Secondary,
        26.0,
    );
    if rerun_hit {
        st.last_run_done = true;
        st.run_count += 1;
        st.toast_code = 1;
    }

    let prev_btn, prev_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-insp-prev"),
        kui::ProIcon.ChevronUp,
        kui::tr(ui, "Previous case", "上一条"),
        26.0,
        false,
    );
    let next_btn, next_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-insp-next"),
        kui::ProIcon.ChevronDown,
        kui::tr(ui, "Next case", "下一条"),
        26.0,
        false,
    );
    if prev_hit && st.selected_case_idx > 0 { st.selected_case_idx -= 1; }
    if next_hit && st.selected_case_idx < 24 { st.selected_case_idx += 1; }

    let score_bar_c = match c.verdict {
        Pass => if p.dark { p.green } else { p.green_ink },
        Partial => p.amber,
        Fail => p.red,
    };
    var score_ratio: f32 = c.score / 5.0;
    if score_ratio < 0.08 { score_ratio = 0.08; }

    var rubric_rows = kui_ui::div(ui).flex_col().gap(6.0);
    for ri in 0..3 {
        let rub = rubric_at(c.verdict, ri);
        rubric_rows = rubric_rows.child(
            kui_ui::div(ui)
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
                        .rounded_full()
                        .bg(if rub.passed { p.green_soft } else { p.red_soft })
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(
                            ui,
                            if rub.passed { kui::ProIcon.Check } else { kui::ProIcon.Close },
                            11.0,
                            if rub.passed { p.green_ink } else { p.red },
                        )),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, rub.name).text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, rub.note).text_size(11.5).text_color(p.muted)),
                ),
        );
    }

    kui_ui::div(ui)
        .w(340.0)
        .flex_none()
        .h_full()
        .min_h(0.0)
        .bg(p.panel)
        .border_l_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .h(46.0)
                .px_pad(14.0)
                .flex_none()
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.ClipboardDoc, 15.0, p.muted))
                        .child(
                            kui_ui::text_el(ui, str(c.id, " · ", kui::tr(ui, "Test case", "测试用例")))
                                .text_size(13.0)
                                .font_medium()
                                .text_color(p.ink)
                                .whitespace_nowrap(),
                        ),
                )
                .child(close_btn),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_h(0.0)
                .overflow_y_scroll()
                .p(14.0)
                .flex_col()
                .gap(13.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(8.0)
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(8.0)
                                        .child(render_score_pill(ui, c.verdict, c.score, p))
                                        .child(
                                            kui_ui::text_el(ui, str(c.latency_str, " · $0.0018"))
                                                .text_size(12.0)
                                                .text_color(p.muted)
                                                .whitespace_nowrap(),
                                        ),
                                )
                                .child(rerun_btn),
                        )
                        .child(kui::pro_spring_bar(ui, score_ratio, score_bar_c, 5.0)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Customer input", "客户输入")).text_size(11.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, c.input).text_size(13.5).font_medium().text_color(p.ink)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Expected behavior", "期望标准")).text_size(11.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, c.expected).text_size(12.5).text_color(p.text)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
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
                                            kui_ui::text_el(ui, str("v", st.version, " ", kui::tr(ui, "candidate", "候选输出"), " · ", model_id))
                                                .text_size(11.5)
                                                .font_medium()
                                                .text_color(p.ink)
                                                .truncate(),
                                        ),
                                )
                                .child(kui_ui::text_el(ui, c.candidate_output).text_size(12.5).text_color(p.ink)),
                        )
                        .child(
                            kui_ui::div(ui)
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
                                .child(kui_ui::text_el(ui, c.baseline_output).text_size(12.0).text_color(p.text)),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Grader rubric", "评分细则")).text_size(11.5).text_color(p.muted))
                        .child(rubric_rows),
                )
                .child(
                    kui_ui::div(ui)
                        .pt(8.0)
                        .border_t_1()
                        .border_color(p.line_soft)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, str(model_id, " · rubric v4")).text_size(11.5).text_color(p.faint))
                        .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(prev_btn).child(next_btn)),
                ),
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let menu_bg = if p.dark { kui_ui::rgb(0x1b1b1e) } else { kui_ui::rgb(0xffffff) };

    // ── Header triggers ──────────────────────────────────────────────────────────
    let ver_eid = kui_ui::eid_child(root_id, "ver-chip");
    let mod_eid = kui_ui::eid_child(root_id, "mod-chip");
    if ui.was_clicked(ver_eid) {
        st.version_menu_open = !st.version_menu_open;
        st.model_menu_open = false;
    }
    if ui.was_clicked(mod_eid) {
        st.model_menu_open = !st.model_menu_open;
        st.version_menu_open = false;
    }

    var ver_chip = kui_ui::div(ui)
        .id_u64(ver_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_none()
        .h(26.0)
        .px_pad(8.0)
        .rounded(7.0)
        .bg(if st.version_menu_open { p.chip_hover } else { p.chip })
        .hover_bg(p.chip_hover)
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(kui_ui::text_el(ui, str("v", st.version)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if st.version == 12 {
        ver_chip = ver_chip.child(kui_ui::text_el(ui, kui::tr(ui, "current", "当前")).text_size(12.0).text_color(p.muted).whitespace_nowrap());
    }
    ver_chip = ver_chip.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let mod_chip = kui_ui::div(ui)
        .id_u64(mod_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_none()
        .h(26.0)
        .px_pad(8.0)
        .rounded(7.0)
        .bg(if st.model_menu_open { p.chip_hover } else { p.chip })
        .hover_bg(p.chip_hover)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_app_tile(ui, model_provider_at(st.model_idx), 15.0))
        .child(kui_ui::text_el(ui, model_id_at(st.model_idx)).text_size(12.0).text_color(p.text).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let run_btn, run_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-run-eval"),
        kui::ProIcon.Play,
        kui::tr(ui, "Run eval", "运行评测"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    if run_hit {
        st.last_run_done = true;
        st.run_count += 1;
        st.toast_code = 1;
    }

    let meta_label = if st.last_run_done {
        kui::tr(ui, "Last run just now", "刚刚完成运行")
    } else {
        kui::tr(ui, "Last run 2 hours ago", "上次运行于 2 小时前")
    };

    let header = kui_ui::div(ui)
        .min_h(48.0)
        .pl(20.0)
        .pr(14.0)
        .py_pad(8.0)
        .flex_none()
        .bg(p.panel)
        .border_b_1()
        .border_color(p.line_soft)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .min_w(0.0)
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
                        .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, prompt_name_at(st.prompt_idx)).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap()),
                )
                .child(ver_chip)
                .child(mod_chip),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui_ui::text_el(ui, meta_label).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(run_btn),
        );

    // ── Inline selector drawers (Version / Model) ────────────────────────────────
    var drawer_box = kui_ui::div(ui);
    if st.version_menu_open {
        var ver_list = kui_ui::div(ui)
            .px_pad(16.0)
            .py_pad(8.0)
            .bg(menu_bg)
            .border_b_1()
            .border_color(p.line)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0);
        for vi in 0..6 {
            let ver = 12 - vi;
            let opt_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "ver-opt"), vi);
            if ui.was_clicked(opt_eid) {
                st.version = ver;
                st.version_menu_open = false;
            }
            let act = st.version == ver;
            let lbl = if ver == 12 {
                str("v12 · ", kui::tr(ui, "current", "当前"))
            } else if ver == 11 {
                str("v11 · ", kui::tr(ui, "baseline", "基线"))
            } else {
                str("v", ver)
            };
            var opt = kui_ui::div(ui)
                .id_u64(opt_eid)
                .role(kgpui::Role.MenuItem)
                .tab_index(0)
                .h(30.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(if act { p.select } else { p.subtle })
                .hover_bg(p.hover)
                .border_1()
                .border_color(if act { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, lbl).text_size(12.5).text_color(if act { p.ink } else { p.text }).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(version_rate(ver), "%")).text_size(11.5).text_color(p.muted).whitespace_nowrap());
            if act { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            ver_list = ver_list.child(opt);
        }
        drawer_box = ver_list;
    } else if st.model_menu_open {
        var mod_list = kui_ui::div(ui)
            .px_pad(16.0)
            .py_pad(8.0)
            .bg(menu_bg)
            .border_b_1()
            .border_color(p.line)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0);
        for mi in 0..3 {
            let opt_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "mod-opt"), mi);
            if ui.was_clicked(opt_eid) {
                st.model_idx = mi;
                st.model_menu_open = false;
            }
            let act = st.model_idx == mi;
            var opt = kui_ui::div(ui)
                .id_u64(opt_eid)
                .role(kgpui::Role.MenuItem)
                .tab_index(0)
                .h(34.0)
                .px_pad(10.0)
                .rounded(8.0)
                .bg(if act { p.select } else { p.subtle })
                .hover_bg(p.hover)
                .border_1()
                .border_color(if act { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(kui::pro_app_tile(ui, model_provider_at(mi), 18.0))
                .child(kui_ui::text_el(ui, model_id_at(mi)).text_size(12.5).font_medium().text_color(if act { p.ink } else { p.text }).whitespace_nowrap())
                .child(kui_ui::text_el(ui, model_summary_at(mi)).text_size(11.5).text_color(p.muted).whitespace_nowrap());
            if act { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            mod_list = mod_list.child(opt);
        }
        drawer_box = mod_list;
    }

    // ── 4 Summary KPI cards ──────────────────────────────────────────────────────
    let rate_val = version_rate(st.version);
    let prev_v = if st.version > 1 { st.version - 1 } else { 1 };
    let pass_bar_c = if p.dark { p.green } else { p.green_ink };

    let cost_str = if st.model_idx == 1 { "$2.10" } else if st.model_idx == 2 { "$1.12" } else { "$1.84" };
    let cost_delta = if st.model_idx == 1 { "+$0.26" } else if st.model_idx == 2 { "−$0.66" } else { "+$0.06" };
    let cost_good = st.model_idx == 2;
    let cost_ratio: f32 = if st.model_idx == 1 { 0.84 } else if st.model_idx == 2 { 0.45 } else { 0.74 };

    let lat_str = if st.model_idx == 1 { "1.1" } else if st.model_idx == 2 { "0.9" } else { "1.2" };
    let lat_delta = if st.model_idx == 1 { "−0.3s" } else if st.model_idx == 2 { "−0.5s" } else { "−0.2s" };
    let lat_ratio: f32 = if st.model_idx == 1 { 0.56 } else if st.model_idx == 2 { 0.45 } else { 0.60 };

    let stats_row = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .gap(10.0)
        .child(render_stat_card(ui, kui::tr(ui, "Pass rate", "通过率"), str(rate_val, "%"), "", "+4", str("vs v", prev_v), true, rate_val / 100.0, pass_bar_c, p))
        .child(render_stat_card(ui, kui::tr(ui, "Avg score", "平均得分"), "4.6", "/5", "+0.3", str("vs v", prev_v), true, 0.90, p.blue, p))
        .child(render_stat_card(ui, kui::tr(ui, "Latency p50", "P50 延迟"), lat_str, "s", lat_delta, str("vs v", prev_v), true, lat_ratio, p.blue, p))
        .child(render_stat_card(ui, kui::tr(ui, "Cost per 1k runs", "每 1k 次成本"), cost_str, "", cost_delta, str("vs v", prev_v), cost_good, cost_ratio, if cost_good { pass_bar_c } else { p.amber }, p));

    // ── Middle row: Pass-rate chart + Inline System-Prompt Diff ──────────────────
    let kpi_card = render_kpi_chart(st, ui, root_id, p);
    let diff_card = render_diff_card(st, ui, root_id, p);
    let mid_row = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_stretch()
        .gap(12.0)
        .child(kpi_card)
        .child(diff_card);

    // ── Test cases filter header + 25-case table ─────────────────────────────────
    var pass_n: i64 = 0;
    var partial_n: i64 = 0;
    var fail_n: i64 = 0;
    for ci in 0..25 {
        let c = eval_case_at(ci);
        match c.verdict {
            Pass => { pass_n += 1; },
            Partial => { partial_n += 1; },
            Fail => { fail_n += 1; },
        }
    }

    var flt_bar = kui_ui::div(ui)
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0);
    for fi in 0..4 {
        let fv = filter_from_i64(fi);
        let f_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "eval-flt"), fi);
        if ui.was_clicked(f_eid) { st.filter = fv; }
        let act = filter_to_i64(st.filter) == fi;
        var tab = kui_ui::div(ui)
            .id_u64(f_eid)
            .role(kgpui::Role.Tab)
            .tab_index(0)
            .h(24.0)
            .px_pad(8.0)
            .rounded(6.0)
            .bg(if act { p.card } else { kgpui::transparent_black() })
            .hover_bg(if act { p.card } else { p.hover })
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .child(kui_ui::text_el(ui, filter_label_tr(ui, fv)).text_size(12.0).font_medium().text_color(if act { p.ink } else { p.text }).whitespace_nowrap());
        if act { tab = tab.border_1().border_color(p.line); }
        if fi > 0 {
            let cnt = if fi == 1 { pass_n } else if fi == 2 { partial_n } else { fail_n };
            tab = tab.child(
                kui_ui::div(ui)
                    .min_w(15.0)
                    .h(15.0)
                    .px_pad(3.5)
                    .rounded(4.0)
                    .bg(if act { p.chip } else { p.chip_hover })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, str(cnt)).text_size(10.5).text_color(if act { p.ink } else { p.muted })),
            );
        }
        flt_bar = flt_bar.child(tab);
    }

    let cases_head = kui_ui::div(ui)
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
                .child(kui_ui::text_el(ui, kui::tr(ui, "Test cases", "测试用例")).text_size(14.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, "25").text_size(14.0).text_color(p.muted)),
        )
        .child(flt_bar);

    let table_head = kui_ui::div(ui)
        .h(38.0)
        .px_pad(16.0)
        .bg(p.card)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, kui::tr(ui, "Input", "输入")).text_size(12.0).text_color(p.muted)))
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, kui::tr(ui, "Expected", "期望行为")).text_size(12.0).text_color(p.muted)))
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, str("v", st.version, " ", kui::tr(ui, "output", "输出"))).text_size(12.0).text_color(p.muted)))
        .child(kui_ui::div(ui).w(94.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Score", "评分")).text_size(12.0).text_color(p.muted)))
        .child(kui_ui::div(ui).w(52.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "Latency", "延迟")).text_size(12.0).text_color(p.muted)));

    var rows_col = kui_ui::div(ui).flex_col();
    var vis_i: i64 = 0;
    for ci in 0..25 {
        let c = eval_case_at(ci);
        if filter_matches(st.filter, c.verdict) {
            let r_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "case-row"), ci);
            if ui.was_clicked(r_eid) {
                st.selected_case_idx = ci;
                st.inspector_open = true;
            }
            let is_sel = st.selected_case_idx == ci;
            var row = kui_ui::div(ui)
                .id_u64(r_eid)
                .role(kgpui::Role.Row)
                .tab_index(0)
                .h(44.0)
                .px_pad(16.0)
                .bg(if is_sel { p.select } else { kgpui::transparent_black() })
                .hover_bg(if is_sel { p.select } else { p.hover })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, c.id).flex_none().text_size(11.5).text_color(p.faint).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, c.input).flex_1().min_w(0.0).truncate().text_size(12.5).text_color(p.ink)),
                )
                .child(kui_ui::text_el(ui, c.expected).flex_1().min_w(0.0).truncate().text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, c.candidate_output).flex_1().min_w(0.0).truncate().text_size(12.0).text_color(p.muted))
                .child(kui_ui::div(ui).w(94.0).flex_none().flex_row().items_center().child(render_score_pill(ui, c.verdict, c.score, p)))
                .child(kui_ui::div(ui).w(52.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, c.latency_str).text_size(12.0).text_color(p.muted).whitespace_nowrap()));
            if vis_i > 0 { row = row.border_t_1().border_color(p.line_soft); }
            rows_col = rows_col.child(row);
            vis_i += 1;
        }
    }

    let table_card = kui_ui::div(ui)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(table_head)
        .child(rows_col);

    var scroll_col = kui_ui::div(ui)
        .p(16.0)
        .pt(12.0)
        .flex_col()
        .gap(12.0);
    if st.toast_code > 0 {
        let msg: u8[>..] = if st.toast_code == 1 {
            str(kui::tr(ui, "Evaluation run #", "已完成第 #"), st.run_count, kui::tr(ui, " completed · 22/25 passed", " 次评测 · 22/25 通过"))
        } else if st.toast_code == 2 {
            str(kui::tr(ui, "Accepted all pending system-prompt changes", "已接受全部待审核的系统提示词修改"))
        } else if st.toast_code == 3 {
            str(kui::tr(ui, "Rejected all pending system-prompt changes", "已拒绝全部待审核的系统提示词修改"))
        } else {
            str(kui::tr(ui, "Restored all 7 system-prompt suggestions", "已恢复全部 7 处系统提示词建议"))
        };
        scroll_col = scroll_col.child(kui::pro_toast_banner(ui, msg, p.green_ink));
    }
    scroll_col = scroll_col
        .child(stats_row)
        .child(mid_row)
        .child(kui_ui::div(ui).mt(10.0).flex_col().gap(10.0).child(cases_head).child(table_card));

    let main_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .min_h(0.0)
        .bg(p.panel)
        .flex_col()
        .child(header)
        .child(drawer_box)
        .child(kui_ui::div(ui).flex_1().min_h(0.0).overflow_y_scroll().child(scroll_col));

    var page = kui_ui::div(ui)
        .size_full()
        .min_h(0.0)
        .flex_row()
        .child(main_col);
    if st.inspector_open {
        page = page.child(render_inspector(st, ui, p));
    }

    let navs: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home, badge: "" },
        kui::ShellNavItem { id: "chat", label: kui::tr(ui, "Chat", "对话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "evals", label: kui::tr(ui, "Evals", "评测"), icon: kui::ProIcon.Sparkles, badge: "3" },
        kui::ShellNavItem { id: "datasets", label: kui::tr(ui, "Datasets", "数据集"), icon: kui::ProIcon.Database, badge: "" },
        kui::ShellNavItem { id: "analytics", label: kui::tr(ui, "Analytics", "数据分析"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "support-reply", label: kui::tr(ui, "Support reply", "客服回复"), icon: kui::ProIcon.Mail, badge: "" },
        kui::ShellNavItem { id: "ticket-triage", label: kui::tr(ui, "Ticket triage", "工单分流"), icon: kui::ProIcon.Inbox, badge: "" },
        kui::ShellNavItem { id: "refund-check", label: kui::tr(ui, "Refund check", "退款核验"), icon: kui::ProIcon.Coins, badge: "" },
        kui::ShellNavItem { id: "onboarding", label: kui::tr(ui, "Onboarding", "新客引导"), icon: kui::ProIcon.User, badge: "" },
    ];

    let shell, next_nav = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        st.workspace,
        navs,
        st.active_nav,
        st.sidebar_open,
        page,
        false,
    );
    if next_nav != st.active_nav {
        st.active_nav = next_nav;
        if next_nav >= 5 && next_nav <= 8 {
            st.prompt_idx = next_nav - 5;
        }
    }
    shell
}

fn render_stat_card(
    ui: kui_ui::Ui&,
    cap: const u8[:],
    main_num: const u8[:],
    unit: const u8[:],
    delta: const u8[:],
    vs_lbl: const u8[:],
    good: bool,
    ratio: f32,
    bar_c: kgpui::Hsla,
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
        .gap(1.0)
        .child(kui_ui::text_el(ui, main_num).text_size(19.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if unit.len > 0 {
        num_row = num_row.child(kui_ui::text_el(ui, unit).text_size(12.5).text_color(p.faint).whitespace_nowrap());
    }
    kui_ui::div(ui)
        .flex_1()
        .min_w(140.0)
        .px_pad(14.0)
        .py_pad(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(kui_ui::text_el(ui, cap).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_end()
                .justify_between()
                .gap(6.0)
                .child(num_row)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_end()
                        .gap(4.0)
                        .child(kui_ui::text_el(ui, delta).text_size(11.5).font_medium().text_color(delta_c).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, vs_lbl).text_size(11.0).text_color(p.faint).whitespace_nowrap()),
                ),
        )
        .child(kui::pro_spring_bar(ui, ratio, bar_c, 4.0))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo-evals-state");
    let s1 = kui_ui::eid_child(sid, "s1");
    let s2 = kui_ui::eid_child(sid, "s2");
    let s3 = kui_ui::eid_child(sid, "s3");
    let s4 = kui_ui::eid_child(sid, "s4");
    let s5 = kui_ui::eid_child(sid, "s5");
    let s6 = kui_ui::eid_child(sid, "s6");
    let s7 = kui_ui::eid_child(sid, "s7");
    let s8 = kui_ui::eid_child(sid, "s8");
    let s9 = kui_ui::eid_child(sid, "s9");
    let s10 = kui_ui::eid_child(sid, "s10");
    var st = new("evals-demo");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.active_nav = r.int_val;
            st.sidebar_open = r.bool_val;
        }
    }
    if ui.state_of(sid).initialized {
        st.prompt_idx = ui.state_of(s1).int_val;
        st.inspector_open = ui.state_of(s1).bool_val;
        let v = ui.state_of(s2).int_val;
        st.version = if v >= 1 && v <= 12 { v } else { 12 };
        st.version_menu_open = ui.state_of(s2).bool_val;
        st.model_idx = ui.state_of(s3).int_val;
        st.model_menu_open = ui.state_of(s3).bool_val;
        st.filter = filter_from_i64(ui.state_of(s4).int_val);
        st.last_run_done = ui.state_of(s4).bool_val;
        st.changes_packed = ui.state_of(s5).int_val;
        st.active_change = ui.state_of(s6).int_val;
        st.selected_case_idx = ui.state_of(s7).int_val;
        st.run_count = ui.state_of(s8).int_val;
        st.toast_code = ui.state_of(s9).int_val;
    } else {
        st.active_nav = 2;
        st.version = 12;
        st.selected_case_idx = 9;
        st.active_change = -1;
        st.sidebar_open = true;
    }
    let _ = s10;
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = st.active_nav;
        r.bool_val = st.sidebar_open;
    }
    {
        let r .= ui.state_of(s1);
        r.int_val = st.prompt_idx;
        r.bool_val = st.inspector_open;
    }
    {
        let r .= ui.state_of(s2);
        r.int_val = st.version;
        r.bool_val = st.version_menu_open;
    }
    {
        let r .= ui.state_of(s3);
        r.int_val = st.model_idx;
        r.bool_val = st.model_menu_open;
    }
    {
        let r .= ui.state_of(s4);
        r.int_val = filter_to_i64(st.filter);
        r.bool_val = st.last_run_done;
    }
    { ui.state_of(s5).int_val = st.changes_packed; }
    { ui.state_of(s6).int_val = st.active_change; }
    { ui.state_of(s7).int_val = st.selected_case_idx; }
    { ui.state_of(s8).int_val = st.run_count; }
    { ui.state_of(s9).int_val = st.toast_code; }
    el
}
