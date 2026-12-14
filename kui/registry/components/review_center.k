// ReviewCenter — Focused human-in-the-loop review workspace for agent actions, diffs, plans, and drafts
// with risk-sorted left queue, filter tabs, amber uncertain spans + Agent's Note inspector,
// Approve / Edit / Reject-with-reason / Skip / Undo workflow, and session progress bar.
// Source-level 1:1 port of KUI registry/src/components/review_center.rs.

namespace kui_review_center;

import std;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

let SEAL_BADGE_SVG: const u8[:] = "<path d=\"M18.99 19H19M18.99 19c-.62.62-1.75.46-2.54.46-.97 0-1.44.19-2.13.88-.59.59-1.38 1.66-2.32 1.66-.93 0-1.72-1.07-2.31-1.66-.69-.69-1.16-.88-2.13-.88-.79 0-1.92.16-2.54-.46-.63-.62-.47-1.75-.47-2.55 0-1.01-.22-1.47-.94-2.19C2.53 13.19 2 12.66 2 12s.53-1.19 1.61-2.26c.72-.72.94-1.18.94-2.19 0-.8-.16-1.93.47-2.55.62-.62 1.75-.46 2.54-.46.97 0 1.44-.19 2.13-.88C10.28 3.07 11.07 2 12 2s1.72 1.07 2.31 1.66c.69.69 1.16.88 2.13.88.79 0 1.92-.16 2.54.46.63.62.47 1.75.47 2.55 0 1.01.22 1.47.94 2.19C21.47 10.81 22 11.34 22 12s-.53 1.19-1.61 2.26c-.72.72-.94 1.18-.94 2.19 0 .8.16 1.93-.46 2.55Z\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"m9 12.3 2 2 4.2-4.4\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let PENCIL_EDIT_SVG: const u8[:] = "<path d=\"m16.42 4.6 1-.99a2.1 2.1 0 0 1 2.97 2.97l-.99 1m-2.98-2.98-6.66 6.66c-.51.51-.87 1.15-1.04 1.84L8 16l2.9-.72c.69-.18 1.33-.54 1.84-1.04l6.66-6.66m-2.98-2.98 2.98 2.98\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum ReviewRisk {
    High,
    Medium,
    Low,
}

struct ReviewItem {
    id: const u8[:],
    title: const u8[:],
    agent: const u8[:],
    model: const u8[:],
    app: const u8[:],
    kind_label: const u8[:],
    risk: ReviewRisk,
    conf_pct: i64,
    waiting_mins: i64,
    reasoning: const u8[:],
    has_flag: bool,
    flag_expr: const u8[:],
    flag_note: const u8[:],
    flag_src: const u8[:],
    source_lbl: const u8[:],
}

fn default_items() -> ReviewItem[..8] {
    var list: ReviewItem[..8] = [];
    list.push(ReviewItem {
        id: "merge-511", title: "Merge #511 – retries for webhook delivery",
        agent: "Code agent", model: "Opus 5.5", app: "github", kind_label: "Code change",
        risk: ReviewRisk.High, conf_pct: 41, waiting_mins: 28,
        reasoning: "Deliveries time out under load – I added retries with backoff. Tests pass.",
        has_flag: true,
        flag_expr: "maxAttempts = 10",
        flag_note: "Retries went from 3 to 10 with backoff – the last wait is over 2 minutes, longer than the worker's 60s timeout.",
        flag_src: "queue/worker.ts",
        source_lbl: "PR #511",
    });
    list.push(ReviewItem {
        id: "redline-72", title: "Redline §7.2 Limitation of liability",
        agent: "Legal agent", model: "Opus 5.5", app: "", kind_label: "Contract clause",
        risk: ReviewRisk.High, conf_pct: 58, waiting_mins: 18,
        reasoning: "Counterparty asked to raise the super-cap for data processing claims before Friday signature.",
        has_flag: true,
        flag_expr: "twenty-four (24) months of fees",
        flag_note: "Doubles our standard 12-month fee cap on a $140k ARR contract unless VP Legal signs off.",
        flag_src: "MSA Playbook §7.2",
        source_lbl: "MSA Playbook §7.2",
    });
    list.push(ReviewItem {
        id: "split-customers", title: "Split customers.name into first and last name",
        agent: "Data agent", model: "Sonnet 5.5", app: "", kind_label: "Migration",
        risk: ReviewRisk.Medium, conf_pct: 64, waiting_mins: 14,
        reasoning: "CRM sync requires separate given_name and family_name columns on customers.",
        has_flag: true,
        flag_expr: "nullif(split_part(name, ' ', 2), '')",
        flag_note: "Compound surnames like 'de la Cruz' lose tokens past the second space on 3.4% of rows.",
        flag_src: "migrations/0089_split_customer_name.sql",
        source_lbl: "0089_split_customer_name.sql",
    });
    list.push(ReviewItem {
        id: "rotate-stripe", title: "Rotate the Stripe API keys",
        agent: "Ops agent", model: "Sonnet 5.5", app: "stripe", kind_label: "Plan",
        risk: ReviewRisk.Medium, conf_pct: 72, waiting_mins: 11,
        reasoning: "Quarterly credential rotation scheduled by security policy.",
        has_flag: true,
        flag_expr: "Expire previous live key after 15m",
        flag_note: "Grace window (15m) is shorter than the 30m billing reconciliation cron interval.",
        flag_src: "stripe.keys.expire",
        source_lbl: "Stripe Security Runbook",
    });
    list.push(ReviewItem {
        id: "refund-4821", title: "Refund order #4821 for Maya Chen",
        agent: "Support agent", model: "Sonnet 5.5", app: "", kind_label: "Refund",
        risk: ReviewRisk.Medium, conf_pct: 62, waiting_mins: 9,
        reasoning: "Her blender arrived cracked – damaged items are covered within 30 days.",
        has_flag: true,
        flag_expr: "$184.00",
        flag_note: "Includes $20 express shipping – policy §4 normally refunds item subtotal ($164.00) only.",
        flag_src: "Refund policy §4",
        source_lbl: "Refund policy §4",
    });
    list.push(ReviewItem {
        id: "tag-billing", title: "Tag 14 tickets as Billing",
        agent: "Triage agent", model: "Haiku 5.5", app: "", kind_label: "Triage",
        risk: ReviewRisk.Low, conf_pct: 97, waiting_mins: 6,
        reasoning: "Matched invoice, VAT receipt, and proration keywords across 14 unassigned inbox threads.",
        has_flag: false, flag_expr: "", flag_note: "", flag_src: "", source_lbl: "Support Inbox",
    });
    list.push(ReviewItem {
        id: "bump-stripe", title: "Bump @stripe/stripe-js to 4.2.1",
        agent: "Deps agent", model: "Haiku 5.5", app: "github", kind_label: "Code change",
        risk: ReviewRisk.Low, conf_pct: 95, waiting_mins: 4,
        reasoning: "Patch release fixing TypeScript Element mount typings; 418 checkout tests green.",
        has_flag: false, flag_expr: "", flag_note: "", flag_src: "", source_lbl: "package.json",
    });
    list.push(ReviewItem {
        id: "post-release", title: "Post release notes to #announcements",
        agent: "Comms agent", model: "Sonnet 5.5", app: "slack", kind_label: "Slack message",
        risk: ReviewRisk.Low, conf_pct: 91, waiting_mins: 2,
        reasoning: "v2.18 deployment succeeded in all regions; summary drafted from merged PRs.",
        has_flag: false, flag_expr: "", flag_note: "", flag_src: "", source_lbl: "#announcements",
    });
    list
}

fn risk_label(ui: kui_ui::Ui&, r: ReviewRisk) -> const u8[:] {
    match r {
        High => kui::tr(ui, "High risk", "高风险"),
        Medium => kui::tr(ui, "Medium risk", "中风险"),
        Low => kui::tr(ui, "Low risk", "低风险"),
    }
}

fn risk_short(ui: kui_ui::Ui&, r: ReviewRisk) -> const u8[:] {
    match r {
        High => kui::tr(ui, "High", "高"),
        Medium => kui::tr(ui, "Med", "中"),
        Low => kui::tr(ui, "Low", "低"),
    }
}

fn reject_reason_lbl(i: i64) -> const u8[:] {
    if i == 0 { return "Wrong info"; }
    if i == 1 { return "Tone"; }
    if i == 2 { return "Not allowed"; }
    "Other"
}

fn kbd_cap(ui: kui_ui::Ui&, ch: const u8[:], inverted: bool, p: kui::ProPalette) -> kui_ui::El {
    let bg = if inverted {
        if p.dark { kui_ui::rgba(0x00000024) } else { kui_ui::rgba(0xffffff29) }
    } else {
        p.chip
    };
    let fg = if inverted {
        if p.dark { kui_ui::rgba(0x0000009e) } else { kui_ui::rgba(0xffffffbf) }
    } else {
        p.muted
    };
    kui_ui::div(ui)
        .min_w(16.0).h(16.0).px_pad(4.0).rounded(4.0).bg(bg).flex_none()
        .flex_row().items_center().justify_center()
        .child(kui_ui::text_el(ui, ch).text_size(10.0).font_medium().text_color(fg).whitespace_nowrap())
}

fn render_item_body(ui: kui_ui::Ui&, idx: i64, show_note: bool, is_edited: bool, p: kui::ProPalette) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col().gap(10.0);
    if is_edited {
        col = col.child(
            kui_ui::div(ui).w_full().px_pad(10.0).py_pad(7.0).rounded(7.0)
                .bg(p.green_soft).border_1().border_color(p.green.opacity(0.35))
                .flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green_ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Edited inline — capped maxAttempts = 5 & maxBackoffMs = 30_000 before approval.", "已行内微调 — 已在批准前添加安全上限与边界保护。")).text_size(12.0).text_color(p.green_ink))
        );
        return col;
    }

    if idx == 0 {
        // Unified diff for src/queue/worker.ts
        let add_bg = p.green.opacity(if p.dark { 0.13 } else { 0.11 });
        let del_bg = p.red.opacity(if p.dark { 0.13 } else { 0.10 });
        col = col.child(
            kui_ui::div(ui).w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
                .child(
                    kui_ui::div(ui).w_full().h(34.0).px_pad(12.0).border_b_1().border_color(p.line)
                        .flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Code, 13.0, p.muted))
                                .child(kui_ui::text_el(ui, "src/queue/worker.ts").text_size(12.0).font_medium().text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(kui_ui::text_el(ui, "+14").text_size(11.5).font_medium().text_color(p.green_ink))
                                .child(kui_ui::text_el(ui, "-3").text_size(11.5).font_medium().text_color(p.red_ink))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().py_pad(5.0).flex_col().gap(1.0)
                        .child(kui_ui::div(ui).w_full().px_pad(10.0).py_pad(1.0).child(kui_ui::text_el(ui, "   41  export async function deliverWebhook(job: WebhookJob) {").text_size(11.5).text_color(p.text).truncate()))
                        .child(kui_ui::div(ui).w_full().px_pad(10.0).py_pad(1.0).bg(del_bg).child(kui_ui::text_el(ui, "−  42    const maxAttempts = 3;").text_size(11.5).text_color(p.red_ink).truncate()))
                        .child(
                            kui_ui::div(ui).w_full().px_pad(10.0).py_pad(1.0).bg(add_bg).flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, "+  42    const").text_size(11.5).text_color(p.green_ink).whitespace_nowrap())
                                .child(kui_ui::div(ui).px_pad(4.0).rounded(4.0).bg(if show_note { p.amber.opacity(0.30) } else { p.amber_soft }).border_b_1().border_color(p.orange.opacity(0.6)).child(kui_ui::text_el(ui, "maxAttempts = 10").text_size(11.5).font_medium().text_color(p.amber_ink).whitespace_nowrap()))
                                .child(kui_ui::text_el(ui, ";").text_size(11.5).text_color(p.green_ink))
                        )
                        .child(
                            kui_ui::div(ui).w_full().px_pad(10.0).py_pad(1.0).bg(add_bg).flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, "+  43    const waitMs =").text_size(11.5).text_color(p.green_ink).whitespace_nowrap())
                                .child(kui_ui::div(ui).px_pad(4.0).rounded(4.0).bg(p.amber_soft).border_b_1().border_color(p.orange.opacity(0.6)).child(kui_ui::text_el(ui, "2_000 * 2 ** attempt").text_size(11.5).font_medium().text_color(p.amber_ink).whitespace_nowrap()))
                                .child(kui_ui::text_el(ui, ";").text_size(11.5).text_color(p.green_ink))
                        )
                        .child(kui_ui::div(ui).w_full().px_pad(10.0).py_pad(1.0).child(kui_ui::text_el(ui, "   44    return dispatchWithTimeout(job.url, job.payload, waitMs);").text_size(11.5).text_color(p.text).truncate()))
                )
        );
    } else if idx == 1 {
        // Redline §7.2
        col = col
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(24.0)
                    .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Counterparty").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "Northwind Health").text_size(12.5).font_medium().text_color(p.ink)))
                    .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Liability cap").text_size(11.5).text_color(p.muted)).child(kui_ui::div(ui).px_pad(4.0).rounded(4.0).bg(p.amber_soft).child(kui_ui::text_el(ui, "24 months of fees paid").text_size(12.5).font_medium().text_color(p.amber_ink))))
            )
            .child(
                kui_ui::div(ui).w_full().pl(12.0).border_l_1().border_color(p.line_strong).flex_col().gap(3.0)
                    .child(kui_ui::text_el(ui, "Proposed clause §7.2").text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Each party's aggregate liability under this Agreement shall not exceed twenty-four (24) months of fees paid in the preceding period, excluding indirect or consequential damages.").text_size(12.5).text_color(p.ink))
            );
    } else if idx == 2 {
        // SQL migration diff
        let add_bg = p.green.opacity(if p.dark { 0.13 } else { 0.11 });
        col = col.child(
            kui_ui::div(ui).w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
                .child(
                    kui_ui::div(ui).w_full().h(34.0).px_pad(12.0).border_b_1().border_color(p.line)
                        .flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, "migrations/0089_split_customer_name.sql").text_size(12.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "+6 -0").text_size(11.5).font_medium().text_color(p.green_ink))
                )
                .child(
                    kui_ui::div(ui).w_full().py_pad(5.0).flex_col().gap(2.0)
                        .child(kui_ui::div(ui).w_full().px_pad(10.0).py_pad(1.0).bg(add_bg).child(kui_ui::text_el(ui, "+ 1  ALTER TABLE customers ADD COLUMN first_name text, ADD COLUMN last_name text;").text_size(11.5).text_color(p.green_ink).truncate()))
                        .child(kui_ui::div(ui).w_full().px_pad(10.0).py_pad(1.0).bg(add_bg).child(kui_ui::text_el(ui, "+ 2  UPDATE customers SET last_name = nullif(split_part(name, ' ', 2), '');").text_size(11.5).text_color(p.amber_ink).truncate()))
                )
        );
    } else if idx == 3 {
        // 3-step Stripe rotation plan
        col = col
            .child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).size(20.0).rounded(99.0).border_1().border_color(p.line_strong).flex_none().flex_row().items_center().justify_center().child(kui_ui::text_el(ui, "1").text_size(11.0).text_color(p.muted)))
                    .child(kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0).child(kui_ui::text_el(ui, "Create restricted live key with Billing & Webhook scopes").text_size(12.5).text_color(p.ink).truncate()).child(kui_ui::div(ui).px_pad(5.0).rounded(4.0).bg(p.chip).flex_none().child(kui_ui::text_el(ui, "stripe.keys.create").text_size(10.5).text_color(p.muted))))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).size(20.0).rounded(99.0).border_1().border_color(p.line_strong).flex_none().flex_row().items_center().justify_center().child(kui_ui::text_el(ui, "2").text_size(11.0).text_color(p.muted)))
                    .child(kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0).child(kui_ui::text_el(ui, "Roll production secrets across 4 checkout workers").text_size(12.5).text_color(p.ink).truncate()).child(kui_ui::div(ui).px_pad(5.0).rounded(4.0).bg(p.chip).flex_none().child(kui_ui::text_el(ui, "k8s.secret.patch").text_size(10.5).text_color(p.muted))))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).size(20.0).rounded(99.0).bg(p.amber_soft).border_1().border_color(p.orange.opacity(0.6)).flex_none().flex_row().items_center().justify_center().child(kui_ui::text_el(ui, "3").text_size(11.0).font_medium().text_color(p.amber_ink)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui_ui::text_el(ui, "Expire previous live key after 15m grace window").text_size(12.5).font_medium().text_color(p.amber_ink).truncate()).child(kui_ui::div(ui).px_pad(5.0).rounded(4.0).bg(p.chip).flex_none().child(kui_ui::text_el(ui, "stripe.keys.expire").text_size(10.5).text_color(p.muted))))
                            .child(kui_ui::text_el(ui, "Legacy cron retry queue runs every 30m and could still reference the old secret.").text_size(11.5).text_color(p.muted))
                    )
            );
    } else if idx == 4 {
        // Refund #4821
        col = col
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(24.0)
                    .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Amount").text_size(11.5).text_color(p.muted)).child(kui_ui::div(ui).px_pad(4.0).rounded(4.0).bg(p.amber_soft).child(kui_ui::text_el(ui, "$184.00").text_size(12.5).font_medium().text_color(p.amber_ink))))
                    .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Order").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "#4821").text_size(12.5).font_medium().text_color(p.ink)))
                    .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Customer").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "Maya Chen").text_size(12.5).font_medium().text_color(p.ink)))
            )
            .child(
                kui_ui::div(ui).w_full().pl(12.0).border_l_1().border_color(p.line_strong).flex_col().gap(3.0)
                    .child(kui_ui::text_el(ui, "Reply to Maya").text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Hi Maya, I'm so sorry your blender arrived cracked. I've issued a full $184.00 refund including express shipping back to your original card—it should post within 3–5 business days.").text_size(12.5).text_color(p.ink))
            );
    } else if idx == 5 {
        col = col.child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(24.0)
                .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Queue").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "Support Inbox").text_size(12.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Matched threads").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "14 tickets").text_size(12.5).font_medium().text_color(p.ink)))
        );
    } else if idx == 6 {
        col = col.child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(24.0)
                .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Package").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "@stripe/stripe-js").text_size(12.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_col().gap(2.0).child(kui_ui::text_el(ui, "Version").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "4.2.0 -> 4.2.1").text_size(12.5).font_medium().text_color(p.ink)))
        );
    } else {
        col = col.child(
            kui_ui::div(ui).w_full().pl(12.0).border_l_1().border_color(p.line_strong).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, "Message to #announcements").text_size(11.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, "KUI v2.18 is live: faster webhook retries, refined billing exports, and zero-downtime key rotation.").text_size(12.5).text_color(p.ink))
        );
    }
    col
}

fn render_review_center(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(id_name);
    let items = default_items();
    let base_reviewed: i64 = 24;

    // State layout:
    // st.int_val = packed: filter (bits 0..2), selected_idx (bits 2..6), decided_mask (bits 6..14), skipped_mask (bits 14..22), edited_mask (bits 22..30)
    // st.float_val as i64 = last_decided_idx (-1 none, 0..7)
    // st.float_val2 as i64 = sub_mode (0=normal, 1=reject_picker, 2=editing)
    // st.bool_val = show_note (true by default)
    var flt: i64 = 0;
    var sel_idx: i64 = 0;
    var decided_mask: i64 = 0;
    var skipped_mask: i64 = 0;
    var edited_mask: i64 = 0;
    var last_decided: i64 = -1;
    var sub_mode: i64 = 0;
    var show_note = true;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
            st.float_val = -1.0;
            st.float_val2 = 0.0;
            st.bool_val = true;
        }
        let pk = st.int_val;
        flt = pk & 3;
        sel_idx = (pk >> 2) & 15;
        decided_mask = (pk >> 6) & 255;
        skipped_mask = (pk >> 14) & 255;
        edited_mask = (pk >> 22) & 255;
        last_decided = st.float_val as i64;
        sub_mode = st.float_val2 as i64;
        show_note = st.bool_val;
    }

    // Filter tab clicks
    for f in 0..3 {
        let feid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "flt"), f);
        if ui.was_clicked(feid) {
            flt = f;
            sub_mode = 0;
        }
    }

    // Queue item clicks
    for i in 0..8 {
        let qeid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "qrow"), i);
        if ui.was_clicked(qeid) {
            sel_idx = i;
            sub_mode = 0;
            show_note = items[i].has_flag;
        }
    }

    // Build visible undecided indices
    var vis: i64[..8] = [];
    var all_cnt: i64 = 0;
    var high_cnt: i64 = 0;
    var unsure_cnt: i64 = 0;
    var oldest_mins: i64 = 0;
    for i in 0..8 {
        if (decided_mask & (1 << i)) != 0 { continue; }
        all_cnt += 1;
        let it = items[i];
        if it.waiting_mins > oldest_mins { oldest_mins = it.waiting_mins; }
        let is_high = it.risk == ReviewRisk.High;
        let is_unsure = it.conf_pct < 70 || it.has_flag;
        if is_high { high_cnt += 1; }
        if is_unsure { unsure_cnt += 1; }
        if flt == 0 || (flt == 1 && is_high) || (flt == 2 && is_unsure) {
            vis.push(i);
        }
    }

    // Resolve current visible position
    var cur_vis_pos: i64 = -1;
    for vi in 0..vis.len {
        if vis[vi] == sel_idx { cur_vis_pos = vi; break; }
    }
    if cur_vis_pos < 0 && vis.len > 0 {
        cur_vis_pos = 0;
        sel_idx = vis[0];
    }
    let has_cur = cur_vis_pos >= 0;

    // Action clicks
    let app_eid = kui_ui::eid_child(base_eid, "act-approve");
    let edt_eid = kui_ui::eid_child(base_eid, "act-edit");
    let rej_eid = kui_ui::eid_child(base_eid, "act-reject");
    let skp_eid = kui_ui::eid_child(base_eid, "act-skip");
    let undo_eid = kui_ui::eid_child(base_eid, "act-undo");
    let flg_eid = kui_ui::eid_child(base_eid, "act-flag");
    let prev_eid = kui_ui::eid_child(base_eid, "nav-prev");
    let next_eid = kui_ui::eid_child(base_eid, "nav-next");
    let save_edt_eid = kui_ui::eid_child(base_eid, "save-edit");
    let cancel_sub_eid = kui_ui::eid_child(base_eid, "cancel-sub");

    if ui.was_clicked(flg_eid) { show_note = !show_note; }
    if ui.was_clicked(cancel_sub_eid) { sub_mode = 0; }

    if has_cur && ui.was_clicked(app_eid) {
        decided_mask = decided_mask | (1 << sel_idx);
        last_decided = sel_idx;
        sub_mode = 0;
    }
    if has_cur && ui.was_clicked(edt_eid) {
        sub_mode = 2;
    }
    if has_cur && ui.was_clicked(save_edt_eid) {
        edited_mask = edited_mask | (1 << sel_idx);
        decided_mask = decided_mask | (1 << sel_idx);
        last_decided = sel_idx;
        sub_mode = 0;
    }
    if has_cur && ui.was_clicked(rej_eid) {
        sub_mode = 1;
    }
    for r_i in 0..4 {
        let reid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "reason"), r_i);
        if has_cur && ui.was_clicked(reid) {
            decided_mask = decided_mask | (1 << sel_idx);
            last_decided = sel_idx;
            sub_mode = 0;
        }
    }
    if has_cur && ui.was_clicked(skp_eid) {
        skipped_mask = skipped_mask | (1 << sel_idx);
        if vis.len > 1 {
            let np = (cur_vis_pos + 1) % vis.len;
            sel_idx = vis[np];
        }
        sub_mode = 0;
    }
    if ui.was_clicked(prev_eid) && vis.len > 1 {
        let np = if cur_vis_pos > 0 { cur_vis_pos - 1 } else { 0 };
        sel_idx = vis[np];
        sub_mode = 0;
    }
    if ui.was_clicked(next_eid) && vis.len > 1 {
        let np = if cur_vis_pos + 1 < vis.len { cur_vis_pos + 1 } else { vis.len - 1 };
        sel_idx = vis[np];
        sub_mode = 0;
    }
    if ui.was_clicked(undo_eid) && last_decided >= 0 {
        let bit = 1 << last_decided;
        if (decided_mask & bit) != 0 { decided_mask -= bit; }
        sel_idx = last_decided;
        last_decided = -1;
        sub_mode = 0;
    }

    // Recompute visible after mutations
    vis.resize(0);
    all_cnt = 0;
    high_cnt = 0;
    unsure_cnt = 0;
    oldest_mins = 0;
    var decided_cnt: i64 = 0;
    for i in 0..8 {
        if (decided_mask & (1 << i)) != 0 { decided_cnt += 1; continue; }
        all_cnt += 1;
        let it = items[i];
        if it.waiting_mins > oldest_mins { oldest_mins = it.waiting_mins; }
        let is_high = it.risk == ReviewRisk.High;
        let is_unsure = it.conf_pct < 70 || it.has_flag;
        if is_high { high_cnt += 1; }
        if is_unsure { unsure_cnt += 1; }
        if flt == 0 || (flt == 1 && is_high) || (flt == 2 && is_unsure) {
            vis.push(i);
        }
    }
    cur_vis_pos = -1;
    for vi in 0..vis.len {
        if vis[vi] == sel_idx { cur_vis_pos = vi; break; }
    }
    if cur_vis_pos < 0 && vis.len > 0 {
        cur_vis_pos = 0;
        sel_idx = vis[0];
    }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = (flt & 3) | ((sel_idx & 15) << 2) | ((decided_mask & 255) << 6) | ((skipped_mask & 255) << 14) | ((edited_mask & 255) << 22);
        st.float_val = last_decided;
        st.float_val2 = sub_mode;
        st.bool_val = show_note;
    }

    let reviewed_now = base_reviewed + decided_cnt;
    let total_session = base_reviewed + 8;
    let rev_f: f32 = reviewed_now;
    let tot_f: f32 = total_session;
    let prog_ratio = rev_f / tot_f;

    let oldest_col = if oldest_mins >= 30 { p.red_ink } else if oldest_mins >= 22 { p.amber_ink } else { p.text };

    var rev_lbl: u8[..48] = [];
    rev_lbl.append(str(reviewed_now));
    rev_lbl.append(kui::tr(ui, " of ", " / "));
    rev_lbl.append(str(total_session));
    rev_lbl.append(kui::tr(ui, " reviewed", " 已审"));

    var old_lbl: u8[..24] = [];
    old_lbl.append(kui::tr(ui, "oldest ", "最久等待 "));
    old_lbl.append(str(oldest_mins));
    old_lbl.append("m");

    var header = kui_ui::div(ui)
        .w_full().min_h(46.0).px_pad(16.0).py_pad(9.0)
        .border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(7.0)
                        .child(kui::pro_svg(ui, SEAL_BADGE_SVG, 16.0, 24.0, p.blue))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Review center", "审查工作台")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                )
                .child(kui_ui::div(ui).w(76.0).flex_none().child(kui::pro_spring_bar(ui, prog_ratio, p.blue.opacity(0.75), 6.0)))
                .child(kui_ui::text_el(ui, rev_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );
    if oldest_mins > 0 {
        header = header.child(kui_ui::text_el(ui, old_lbl).text_size(12.0).font_medium().text_color(oldest_col).whitespace_nowrap().flex_none());
    }

    // Left Queue Column (260px wide so 800x500 still has 500px+ detail pane!)
    var flt_bar = kui_ui::div(ui).w_full().p(2.0).rounded(8.0).bg(p.subtle).flex_row().items_center().gap(2.0);
    for f in 0..3 {
        let sel = flt == f;
        let lbl: const u8[:] = if f == 0 { kui::tr(ui, "All", "全部") } else if f == 1 { kui::tr(ui, "High", "高风险") } else { kui::tr(ui, "Unsure", "存疑") };
        let cnt = if f == 0 { all_cnt } else if f == 1 { high_cnt } else { unsure_cnt };
        let feid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "flt"), f);
        var tab = kui_ui::div(ui)
            .id_u64(feid).role(kgpui::Role.Button).tab_index(0)
            .flex_1().h(26.0).px_pad(6.0).rounded(6.0).cursor_pointer()
            .flex_row().items_center().justify_center().gap(4.0)
            .child(kui_ui::text_el(ui, lbl).text_size(11.5).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap())
            .child(kui_ui::text_el(ui, str(cnt)).text_size(11.0).text_color(if sel { p.muted } else { p.faint }).whitespace_nowrap());
        if sel { tab = tab.bg(p.card).border_1().border_color(p.line); }
        flt_bar = flt_bar.child(tab);
    }

    var queue_list = kui_ui::div(ui).w_full().p(6.0).flex_col().gap(2.0);
    if vis.len == 0 {
        queue_list = queue_list.child(
            kui_ui::div(ui).w_full().h(110.0).flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Queue clear", "队列已清空")).text_size(12.0).text_color(p.faint))
        );
    } else {
        for vi in 0..vis.len {
            let idx = vis[vi];
            let it = items[idx];
            let is_cur = idx == sel_idx;
            let skipped = (skipped_mask & (1 << idx)) != 0;
            let wait_col = if it.waiting_mins >= 30 { p.red_ink } else if it.waiting_mins >= 22 { p.amber_ink } else { p.faint };
            let risk_col = match it.risk { High => p.red_ink, Medium => p.amber_ink, Low => p.muted };
            let qeid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "qrow"), idx);

            let tile = if it.app.len > 0 {
                kui::pro_app_tile(ui, it.app, 22.0)
            } else {
                kui::pro_agent_avatar(ui, it.agent, 22.0)
            };

            var wm_s: u8[..12] = [];
            wm_s.append(str(it.waiting_mins));
            wm_s.append("m");

            var sub_meta = kui_ui::div(ui).flex_row().items_center().gap(4.0)
                .child(kui_ui::text_el(ui, it.kind_label).text_size(11.0).text_color(p.muted).whitespace_nowrap());
            if it.risk != ReviewRisk.Low {
                sub_meta = sub_meta
                    .child(kui_ui::text_el(ui, "·").text_size(11.0).text_color(p.faint))
                    .child(kui_ui::text_el(ui, risk_short(ui, it.risk)).text_size(11.0).font_medium().text_color(risk_col).whitespace_nowrap());
            }
            if skipped {
                sub_meta = sub_meta
                    .child(kui_ui::text_el(ui, "·").text_size(11.0).text_color(p.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Skipped", "已跳过")).text_size(11.0).text_color(p.faint).whitespace_nowrap());
            }

            let row_bg = if is_cur { if p.dark { kui_ui::rgba(0xffffff10) } else { p.card } } else { kgpui::transparent_black() };
            var qrow = kui_ui::div(ui)
                .id_u64(qeid).role(kgpui::Role.Button).tab_index(0)
                .w_full().min_h(50.0).px_pad(8.0).py_pad(6.0).rounded(8.0)
                .bg(row_bg).hover_bg(if is_cur { row_bg } else { p.hover })
                .cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(tile)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                        .child(
                            kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(6.0)
                                .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, it.title).text_size(12.0).font_medium().text_color(p.ink).truncate()))
                                .child(kui_ui::text_el(ui, wm_s).text_size(11.0).text_color(wait_col).whitespace_nowrap().flex_none())
                        )
                        .child(sub_meta)
                );
            if is_cur { qrow = qrow.border_1().border_color(p.line); }
            queue_list = queue_list.child(qrow);
        }
    }

    let left_queue = kui_ui::div(ui)
        .w(260.0).flex_none()
        .border_r_1().border_color(p.line)
        .bg(if p.dark { kui_ui::rgba(0xffffff04) } else { kui_ui::rgba(0x00000004) })
        .flex_col()
        .child(kui_ui::div(ui).p(8.0).bg(p.card).border_b_1().border_color(p.line).child(flt_bar))
        .child(queue_list);

    // Right Detail Stage
    var stage = kui_ui::div(ui).w_full().p(18.0).flex_col().gap(12.0);
    if cur_vis_pos < 0 {
        stage = kui_ui::div(ui).w_full().py_pad(56.0).px_pad(24.0)
            .flex_col().items_center().justify_center().gap(8.0)
            .child(
                kui_ui::div(ui).size(40.0).rounded(10.0).bg(p.green_soft).border_1().border_color(p.green.opacity(0.32))
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 18.0, p.green_ink))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "All caught up", "已全部审阅完毕")).text_size(15.0).font_medium().text_color(p.strong))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Every queued proposal in this view has been resolved.", "当前筛选视图下的所有智能体提案均已处理完成。")).text_size(12.5).text_color(p.muted));
    } else {
        let it = items[sel_idx];
        let risk_bg = match it.risk { High => p.red_soft, Medium => p.amber_soft, Low => p.green_soft };
        let risk_fg = match it.risk { High => p.red_ink, Medium => p.amber_ink, Low => p.green_ink };
        let conf_unsure = it.conf_pct < 70;

        var conf_s: u8[..28] = [];
        conf_s.append(str(it.conf_pct));
        conf_s.append(kui::tr(ui, "% confidence", "% 置信度"));

        let av = if it.app.len > 0 { kui::pro_app_tile(ui, it.app, 30.0) } else { kui::pro_agent_avatar(ui, it.agent, 30.0) };

        let who_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
            .child(av)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui_ui::text_el(ui, it.agent).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                            .child(
                                kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(risk_bg).flex_none()
                                    .flex_row().items_center()
                                    .child(kui_ui::text_el(ui, risk_label(ui, it.risk)).text_size(11.0).font_medium().text_color(risk_fg).whitespace_nowrap())
                            )
                    )
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui_ui::text_el(ui, it.model).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
                            .child(kui_ui::text_el(ui, it.kind_label).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
                            .child(kui_ui::text_el(ui, conf_s).text_size(12.0).font_medium().text_color(if conf_unsure { p.amber_ink } else { p.muted }).whitespace_nowrap())
                    )
            );

        stage = stage
            .child(who_row)
            .child(kui_ui::text_el(ui, it.title).text_size(15.0).font_medium().text_color(p.strong))
            .child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Why", "原因")).text_size(12.5).font_medium().text_color(p.text).whitespace_nowrap().flex_none())
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, it.reasoning).text_size(12.5).text_color(p.muted)))
            );

        if sub_mode == 2 {
            stage = stage.child(
                kui_ui::div(ui).w_full().p(10.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.focus)
                    .flex_col().gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Editing proposal inline (Save & approve commits revised parameters)", "行内编辑提案（保存并批准将应用修订后的安全参数）")).text_size(11.5).font_medium().text_color(p.blue))
                    .child(kui_ui::text_el(ui, "const maxAttempts = 5;  // capped from 10\nconst waitMs = Math.min(30_000, 2_000 * 2 ** attempt);").text_size(12.0).text_color(p.ink))
            );
        } else {
            let is_ed = (edited_mask & (1 << sel_idx)) != 0;
            stage = stage.child(render_item_body(ui, sel_idx, show_note, is_ed, p));
        }

        // Agent's Note callout card
        if it.has_flag && show_note {
            stage = stage.child(
                kui_ui::div(ui).w_full().p(11.0).rounded(10.0)
                    .bg(if p.dark { kui_ui::rgb(0x202024) } else { p.subtle })
                    .border_1().border_color(p.orange.opacity(0.42))
                    .flex_col().gap(5.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.0, p.amber_ink))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "AGENT'S NOTE", "智能体存疑说明")).text_size(10.5).font_semibold().text_color(p.amber_ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui).px_pad(6.0).py_pad(1.0).rounded(4.0).bg(p.amber_soft).max_w(190.0).overflow_hidden()
                                    .child(kui_ui::text_el(ui, it.flag_expr).text_size(11.0).text_color(p.amber_ink).truncate())
                            )
                    )
                    .child(kui_ui::text_el(ui, it.flag_note).text_size(12.5).text_color(p.ink))
                    .child(
                        kui_ui::div(ui).flex_row()
                            .child(kui_ui::div(ui).px_pad(6.0).py_pad(2.0).rounded(5.0).bg(p.chip).child(kui_ui::text_el(ui, it.flag_src).text_size(11.0).text_color(p.text)))
                    )
            );
        }

        // Footer sources + Flag toggle
        var src_foot = kui_ui::div(ui).w_full().pt(4.0).flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(if it.app.len > 0 { kui::pro_app_tile(ui, it.app, 15.0) } else { kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.muted) })
                    .child(kui_ui::text_el(ui, it.source_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
        if it.has_flag {
            src_foot = src_foot.child(
                kui_ui::div(ui).id_u64(flg_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(22.0).px_pad(7.0).rounded(5.0).bg(p.amber_soft).hover_bg(p.amber.opacity(0.24)).cursor_pointer().flex_none()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.0, p.amber_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "1 flagged", "1 处存疑")).text_size(11.5).font_medium().text_color(p.amber_ink).whitespace_nowrap())
                    .child(kbd_cap(ui, "F", false, p))
            );
        }
        stage = stage.child(src_foot);
    }

    // Bottom Action Bar
    var action_bar = kui_ui::div(ui)
        .w_full().min_h(50.0).px_pad(16.0).py_pad(9.0)
        .border_t_1().border_color(p.line).bg(p.card)
        .flex_row().items_center().justify_between().gap(8.0);

    var left_acts = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if sub_mode == 2 {
        left_acts = left_acts
            .child(
                kui_ui::div(ui).id_u64(save_edt_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(30.0).px_pad(10.0).rounded(6.0).bg(p.primary).cursor_pointer().flex_none()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.on_primary))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Save & approve", "保存并批准")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(cancel_sub_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(30.0).px_pad(9.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).text_color(p.text).whitespace_nowrap())
            );
    } else if sub_mode == 1 && cur_vis_pos >= 0 {
        left_acts = left_acts.child(kui_ui::text_el(ui, kui::tr(ui, "Reason:", "驳回原因：")).text_size(12.0).font_medium().text_color(p.strong).whitespace_nowrap());
        for r_i in 0..4 {
            let reid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "reason"), r_i);
            left_acts = left_acts.child(
                kui_ui::div(ui).id_u64(reid).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(7.0).rounded(6.0).bg(p.card).hover_bg(p.red_soft)
                    .border_1().border_color(p.line_strong).cursor_pointer().flex_none()
                    .flex_row().items_center().gap(4.0)
                    .child(kbd_cap(ui, str(r_i + 1), false, p))
                    .child(kui_ui::text_el(ui, reject_reason_lbl(r_i)).text_size(11.5).font_medium().text_color(p.strong).whitespace_nowrap())
            );
        }
        left_acts = left_acts.child(
            kui_ui::div(ui).id_u64(cancel_sub_eid).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(7.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(11.5).text_color(p.text).whitespace_nowrap())
        );
    } else {
        let rest_b = if p.dark { kui_ui::rgb(0x26262a) } else { p.card };
        let op_a: f32 = if cur_vis_pos >= 0 { 1.0 } else { 0.45 };
        left_acts = left_acts
            .child(
                kui_ui::div(ui).id_u64(app_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(30.0).px_pad(9.0).rounded(6.0).bg(p.primary).opacity(op_a).cursor_pointer().flex_none()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.on_primary))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                    .child(kbd_cap(ui, "A", true, p))
            )
            .child(
                kui_ui::div(ui).id_u64(edt_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(30.0).px_pad(8.0).rounded(6.0).bg(rest_b).hover_bg(p.chip_hover).border_1().border_color(p.line_strong).opacity(op_a).cursor_pointer().flex_none()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_svg(ui, PENCIL_EDIT_SVG, 13.0, 24.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Edit", "编辑")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                    .child(kbd_cap(ui, "E", false, p))
            )
            .child(
                kui_ui::div(ui).id_u64(rej_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(30.0).px_pad(8.0).rounded(6.0).bg(rest_b).hover_bg(p.chip_hover).border_1().border_color(p.line_strong).opacity(op_a).cursor_pointer().flex_none()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "驳回")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                    .child(kbd_cap(ui, "R", false, p))
            )
            .child(
                kui_ui::div(ui).id_u64(skp_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(30.0).px_pad(8.0).rounded(6.0).bg(rest_b).hover_bg(p.chip_hover).border_1().border_color(p.line_strong).opacity(op_a).cursor_pointer().flex_none()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Skip", "跳过")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                    .child(kbd_cap(ui, "S", false, p))
            );
    }

    var right_acts = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
    if vis.len > 1 && sub_mode == 0 {
        var pos_s: u8[..12] = [];
        pos_s.append(str(cur_vis_pos + 1));
        pos_s.append("/");
        pos_s.append(str(vis.len));
        right_acts = right_acts
            .child(
                kui_ui::div(ui).id_u64(prev_eid).role(kgpui::Role.Button).tab_index(0)
                    .size(26.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 13.0, p.muted))
            )
            .child(kui_ui::text_el(ui, pos_s).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
            .child(
                kui_ui::div(ui).id_u64(next_eid).role(kgpui::Role.Button).tab_index(0)
                    .size(26.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.0, p.muted))
            );
    }
    if last_decided >= 0 {
        right_acts = right_acts.child(
            kui_ui::div(ui).id_u64(undo_eid).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).px_pad(8.0).rounded(6.0).bg(p.subtle).hover_bg(p.chip_hover).border_1().border_color(p.line).cursor_pointer().flex_none()
                .flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.0, p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(11.5).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kbd_cap(ui, "Z", false, p))
        );
    }

    action_bar = action_bar.child(left_acts).child(right_acts);

    let right_main = kui_ui::div(ui)
        .flex_1().min_w_0().bg(p.card)
        .flex_col().justify_between()
        .child(stage)
        .child(action_bar);

    kui_ui::div(ui)
        .w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .overflow_hidden().flex_col()
        .child(header)
        .child(
            kui_ui::div(ui).w_full().min_h(440.0).flex_row()
                .child(left_queue)
                .child(right_main)
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_review_center(ui, "review-center-demo")
}
