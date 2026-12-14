// Client workspace block with live KPI numbers, switcher, and chronological context timeline.
// Reference: registry/src/components/client_context.rs

namespace kui_client_context;

import std;
import math;
import engine.motion;
import primitives.editor;
import components.pro_series;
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
import primitives.brand_mark;
import components.pro_chrome;

let CHEVRON_SWITCH_SVG: const u8[:] = "<path d=\"m8 9 4-4 4 4M8 15l4 4 4-4\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let RETURN_KEY_SVG: const u8[:] = "<path d=\"M17 5v6a3 3 0 0 1-3 3H5m0 0 4-4M5 14l4 4\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

enum ContextFileKind {
    Pdf,
    Xlsx,
    Csv,
    Doc,
}

struct ContextFile {
    name: const u8[:],
    kind: ContextFileKind,
}

enum ContextEntryKind {
    Note,
    Meeting,
    Email,
    File,
    Report,
    Integration,
}

enum ContextTypeFilter {
    All,
    Meetings,
    Emails,
    Files,
    Notes,
}

enum ClientSectionTab {
    Context,
    Reports,
    Financials,
    Settings,
}

struct ClientKpi {
    id: const u8[:],
    label: const u8[:],
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    delta: const u8[:],
    favorable: bool,
    spark: f32[..16] = [],
}

fn kpi(id: const u8[:], label: const u8[:], value: f64, decimals: i64, prefix: const u8[:], suffix: const u8[:],
       delta: const u8[:], favorable: bool, points: const f32[:]) -> ClientKpi {
    var item = ClientKpi { id: id, label: label, value: value, decimals: decimals, prefix: prefix,
        suffix: suffix, delta: delta, favorable: favorable, .. };
    item.spark.append(points);
    item
}

struct ClientReport {
    id: const u8[:],
    title: const u8[:],
    updated: const u8[:],
    summary: const u8[:],
}

struct ContextEntry {
    id: u8[..64] = [],
    kind: ContextEntryKind,
    author: const u8[:],
    action: u8[..128] = [],
    when: const u8[:],
    body: u8[..256] = [],
    mention: const u8[:] = "",
    app_name: const u8[:] = "",
    files: ContextFile[..4] = [],
    added: bool = false,
}

fn entry(id: const u8[:], kind: ContextEntryKind, author: const u8[:], action: const u8[:], when: const u8[:],
         body: const u8[:] = "", mention: const u8[:] = "", app: const u8[:] = "") -> ContextEntry {
    var result = ContextEntry { kind: kind, author: author, when: when, mention: mention, app_name: app, .. };
    result.id.append(id);
    result.action.append(action);
    result.body.append(body);
    result
}

struct ContextClient {
    id: u8[..64] = [],
    name: u8[..256] = [],
    meta: const u8[:],
    mark_color: kgpui::Hsla,
    kpis: ClientKpi[..4] = [],
    reports: ClientReport[..8] = [],
    context: ContextEntry[..24] = [],
    synced: bool = false,
}

fn client(id: const u8[:], name: const u8[:], meta: const u8[:], color: kgpui::Hsla) -> ContextClient {
    var item = ContextClient { meta: meta, mark_color: color, .. };
    item.id.append(id);
    item.name.append(name);
    item
}

enum ClientContextEvent {
    None,
    ClientSwitched,
    ClientCreated,
    ContextAdded,
    ContextRemoved,
    FilterChanged,
    TabChanged,
    Synced,
}

struct ClientContextBlock {
    id_str: const u8[:],
    clients: ContextClient[..8] = [],
    active_client_idx: i64 = 0,
    me_name: const u8[:] = "Lena Hart",
    section_tab: ClientSectionTab = ClientSectionTab.Context,
    type_filter: ContextTypeFilter = ContextTypeFilter.All,
    selected_kpi: i64 = -1,
    open_report_idx: i64 = 0,
    switcher_open: bool = false,
    mention_menu_open: bool = false,
    staged_files: ContextFile[..4] = [],
    next_sample: i64 = 0,
    seq: i64 = 100,
    ground_ai_answers: bool = true,
    auto_sync_meetings: bool = true,
    auto_sync_emails: bool = true,
    toast_code: i64 = 0,
    timer: kui::ProToastTimer = kui::ProToastTimer {},
    search: kui::Editor = kui::Editor { id: 0, .. },
    composer: kui::Editor = kui::Editor { id: 0, .. },
    new_client: kui::Editor = kui::Editor { id: 0, .. },
    event: ClientContextEvent = ClientContextEvent.None,
    entry_id: u8[..64] = [],
    loading: bool = false,
    empty: bool = false,
}

fn new(id: const u8[:] = "client-context") -> ClientContextBlock {
    var st = ClientContextBlock { id_str: id, .. };
    st.search = kui::editor_new(str(id,"-search"),kui::InputMode.Search);
    st.composer = kui::editor_new(str(id,"-composer"),kui::InputMode.Multi);
    st.new_client = kui::editor_new(str(id,"-new-client"));
    st.restore();
    st
}

fn restore(st: ClientContextBlock&) {
    st.clients.clear();
    for i in 0..3 { st.clients.push(build_client(i)); }
    st.active_client_idx = 0;
    st.open_report_idx = 0;
    st.empty = false;
}

fn file_kind_badge(k: ContextFileKind) -> const u8[:] {
    match k {
        Pdf => "PDF",
        Xlsx => "XLSX",
        Csv => "CSV",
        Doc => "DOC",
    }
}

fn filter_from_i64(v: i64) -> ContextTypeFilter {
    if v == 1 { ContextTypeFilter.Meetings }
    else if v == 2 { ContextTypeFilter.Emails }
    else if v == 3 { ContextTypeFilter.Files }
    else if v == 4 { ContextTypeFilter.Notes }
    else { ContextTypeFilter.All }
}

fn filter_to_i64(f: ContextTypeFilter) -> i64 {
    match f {
        All => 0,
        Meetings => 1,
        Emails => 2,
        Files => 3,
        Notes => 4,
    }
}

fn filter_label(ui: const kui_ui::Ui&, f: ContextTypeFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Meetings => kui::tr(ui, "Meetings", "会议"),
        Emails => kui::tr(ui, "Emails", "邮件"),
        Files => kui::tr(ui, "Files", "文件"),
        Notes => kui::tr(ui, "Notes", "笔记"),
    }
}

fn filter_matches(f: ContextTypeFilter, k: ContextEntryKind, has_files: bool) -> bool {
    match f {
        All => true,
        Meetings => k == ContextEntryKind.Meeting,
        Emails => k == ContextEntryKind.Email,
        Files => has_files || k == ContextEntryKind.File,
        Notes => k == ContextEntryKind.Note,
    }
}

fn tab_from_i64(v: i64) -> ClientSectionTab {
    if v == 1 { ClientSectionTab.Reports }
    else if v == 2 { ClientSectionTab.Financials }
    else if v == 3 { ClientSectionTab.Settings }
    else { ClientSectionTab.Context }
}

fn tab_to_i64(t: ClientSectionTab) -> i64 {
    match t {
        Context => 0,
        Reports => 1,
        Financials => 2,
        Settings => 3,
    }
}

fn tab_label(ui: const kui_ui::Ui&, t: ClientSectionTab) -> const u8[:] {
    match t {
        Context => kui::tr(ui, "Context", "上下文"),
        Reports => kui::tr(ui, "Reports", "报告"),
        Financials => kui::tr(ui, "Financials", "财务"),
        Settings => kui::tr(ui, "Settings", "设置"),
    }
}

fn sample_file_name(idx: i64) -> const u8[:] {
    if idx == 0 { "Q4_Forecast_Model.xlsx" }
    else if idx == 1 { "Signed_MSA_Addendum.pdf" }
    else if idx == 2 { "Cohort_Retention_Export.csv" }
    else { "Executive_Decision_Brief.doc" }
}

fn sample_file_kind(idx: i64) -> ContextFileKind {
    if idx == 0 { ContextFileKind.Xlsx }
    else if idx == 1 { ContextFileKind.Pdf }
    else if idx == 2 { ContextFileKind.Csv }
    else { ContextFileKind.Doc }
}

fn localized_kpi_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { kui::tr(ui, "MRR", "月经常性收入 MRR") }
    else if idx == 1 { kui::tr(ui, "Cash", "现金储备") }
    else if idx == 2 { kui::tr(ui, "Gross margin", "毛利率") }
    else { kui::tr(ui, "Net burn", "月净消耗") }
}

fn build_client(idx: i64) -> ContextClient {
    if idx == 1 {
        var c = client("lumen","Lumen Studio","Lumen Design Systems Ltd · USD · Fiscal year ends Mar 31",kui_ui::rgb(0x13b3a0));
        c.kpis.push(kpi("mrr", "MRR", 82.5, 1, "$", "k", "+14.2%", true, [0.18, 0.24, 0.32, 0.38, 0.48, 0.56, 0.66, 0.74, 0.86, 0.95]));
        c.kpis.push(kpi("cash", "Cash", 1240.0, 0, "$", "k", "+6.8%", true, [0.42, 0.46, 0.50, 0.54, 0.60, 0.66, 0.72, 0.78, 0.84, 0.90]));
        c.kpis.push(kpi("margin", "Gross margin", 78.4, 1, "", "%", "+1.6pp", true, [0.60, 0.64, 0.62, 0.68, 0.72, 0.76, 0.78, 0.82, 0.86, 0.92]));
        c.kpis.push(kpi("burn", "Net burn", 14.5, 1, "$", "k", "-22.0%", true, [0.76, 0.70, 0.64, 0.58, 0.50, 0.44, 0.38, 0.32, 0.24, 0.18]));
        c.reports.append(build_client_reports(idx));
        c.context.append(build_client_context(idx));
        return c;
    }
    if idx == 2 {
        var c = client("vesper","Vesper Bio","Vesper Therapeutics, Inc. · USD · Series B · Ends Dec 31",kui_ui::rgb(0xa651f0));
        c.kpis.push(kpi("mrr", "MRR", 129.0, 1, "$", "k", "+19.5%", true, [0.12, 0.22, 0.30, 0.40, 0.52, 0.60, 0.72, 0.80, 0.88, 0.98]));
        c.kpis.push(kpi("cash", "Cash", 4850.0, 0, "$", "k", "-2.4%", true, [0.94, 0.90, 0.86, 0.82, 0.78, 0.74, 0.70, 0.68, 0.64, 0.60]));
        c.kpis.push(kpi("margin", "Gross margin", 71.8, 1, "", "%", "+3.1pp", true, [0.40, 0.46, 0.50, 0.56, 0.62, 0.66, 0.72, 0.76, 0.82, 0.88]));
        c.kpis.push(kpi("burn", "Net burn", 94.0, 1, "$", "k", "+4.2%", false, [0.36, 0.40, 0.44, 0.48, 0.52, 0.56, 0.60, 0.64, 0.68, 0.74]));
        c.reports.append(build_client_reports(idx));
        c.context.append(build_client_context(idx));
        return c;
    }
    if idx == 3 {
        var c = client("client-4","Meridian Labs","USD · Fiscal year ends Dec 31",kui_ui::rgb(0xf28a2e));
        c.kpis.push(kpi("mrr", "MRR", 12.0, 1, "$", "k", "New", true, [0.2, 0.3, 0.4, 0.5, 0.6, 0.7]));
        c.kpis.push(kpi("cash", "Cash", 250.0, 0, "$", "k", "—", true, [0.5, 0.5, 0.52, 0.54, 0.55, 0.58]));
        c.kpis.push(kpi("margin", "Gross margin", 68.0, 1, "", "%", "—", true, [0.6, 0.62, 0.64, 0.65, 0.67, 0.68]));
        c.kpis.push(kpi("burn", "Net burn", 8.5, 1, "$", "k", "—", true, [0.4, 0.38, 0.36, 0.35, 0.34, 0.32]));
        c.reports.append(build_client_reports(idx));
        c.context.append(build_client_context(idx));
        return c;
    }
    {
        var c = client("northwind","Northwind Logistics","Northwind Logistics GmbH · EUR · Fiscal year ends Dec 31",kui_ui::rgb(0x0190fe));
        c.kpis.push(kpi("mrr", "MRR", 48.2, 1, "€", "k", "+8.4%", true, [0.14, 0.28, 0.22, 0.42, 0.48, 0.42, 0.62, 0.76, 0.82, 0.96]));
        c.kpis.push(kpi("cash", "Cash", 612.0, 0, "€", "k", "-3.1%", true, [0.92, 0.84, 0.84, 0.68, 0.58, 0.68, 0.40, 0.30, 0.20, 0.14]));
        c.kpis.push(kpi("margin", "Gross margin", 64.1, 1, "", "%", "+2.3pp", true, [0.14, 0.34, 0.14, 0.54, 0.34, 0.74, 0.54, 0.74, 0.94, 0.94]));
        c.kpis.push(kpi("burn", "Net burn", 36.0, 1, "€", "k", "-11.2%", true, [0.86, 0.78, 0.94, 0.70, 0.62, 0.54, 0.62, 0.38, 0.28, 0.14]));
        c.reports.append(build_client_reports(idx));
        c.context.append(build_client_context(idx));
        return c;
    }
}

fn build_client_reports(idx: i64) -> ClientReport[>..] {
    if idx == 1 {
        return [
            ClientReport { id: "r-lumen-arr", title: "Enterprise Seat Expansion Review", updated: "Updated yesterday · 9 slides", summary: "Net dollar retention climbed to 126% driven by multi-brand design system upgrades." },
            ClientReport { id: "r-lumen-tax", title: "UK R&D Tax Relief Filing", updated: "Updated Sep 28 · Approved", summary: "Qualified engineering payroll schedule finalized with external tax counsel." },
        ];
    } else if idx == 2 {
        return [
            ClientReport { id: "r-vesper-gpu", title: "Lab Compute & Cloud Spend Audit", updated: "Updated 3 days ago · Ops", summary: "Reserved GPU cluster commitments reduced spot training spend by 28% in Q3." },
        ];
    } else if idx == 3 {
        return [];
    }
    [
        ClientReport { id: "r-q3-board", title: "Q3 Board Pack", updated: "Updated 2 days ago · 14 slides", summary: "DACH freight volume grew 19% QoQ while warehouse automation cut unit handling cost by €0.42 per shipment." },
        ClientReport { id: "r-unit-econ", title: "Unit Economics Deep Dive", updated: "Updated Oct 12 · Finance & Ops", summary: "Contribution margin reached 64.1% across enterprise annual contracts with 14-month payback." },
        ClientReport { id: "r-cash-runway", title: "18-Month Cash Runway Model", updated: "Updated Oct 4 · Scenario B", summary: "At €36.0k net monthly burn, cash reserves of €612k fund 17.0 months before expansion credit lines." },
    ]
}

fn attached(e: ContextEntry, name: const u8[:], kind: ContextFileKind) -> ContextEntry {
    var item = e;
    item.files.push(ContextFile { name: name, kind: kind });
    item
}

fn build_client_context(idx: i64) -> ContextEntry[>..] {
    if idx == 1 {
        return [
            entry("l1", ContextEntryKind.Note, "Lena Hart", "added a note", "35m ago", "Annual multi-seat renewals now include dedicated SSO onboarding at $24k ARR minimum.", "Enterprise Seat Expansion Review", ""),
            entry("l2", ContextEntryKind.Meeting, "Google Calendar", "synced recap · Annual Renewal Prep (30m)", "5h ago", "Reviewed Q1 roadmap commitments and enterprise SLA uptime guarantees.", "", "Google Calendar"),
            entry("l3", ContextEntryKind.File, "Maya Lin", "attached renewal schedule", "2d ago", "", "", "").attached("Lumen_FY27_Cohort_Model.csv",ContextFileKind.Csv),
        ];
    } else if idx == 2 {
        return [
            entry("v1", ContextEntryKind.Email, "Gmail", "logged CFO approval from d.chen@vesper.bio", "1h ago", "Approved multi-year wet-lab equipment lease cap at $420k.", "", "Gmail"),
            entry("v2", ContextEntryKind.File, "Samir Rao", "uploaded audit memo", "3d ago", "", "", "").attached("SeriesB_Board_Covenants.doc",ContextFileKind.Doc),
        ];
    } else if idx == 3 {
        return [
            entry("init-client-4", ContextEntryKind.Note, "Lena Hart", "created client workspace", "Just now", "", "", ""),
        ];
    }
    [
        entry("c1", ContextEntryKind.Note, "Lena Hart", "added a note", "12m ago", "Board approved expanding the DACH freight lane budget by €18k/mo starting November provided gross margin stays above 62%.", "Q3 Board Pack", ""),
        entry("c2", ContextEntryKind.Meeting, "Zoom", "synced meeting recap · Quarterly CFO Review (42m)", "2h ago", "Confirmed net-30 enterprise billing terms and Q4 warehouse automation milestones with Claire Vogel.", "", "Zoom"),
        entry("c3", ContextEntryKind.File, "Theo Park", "uploaded 2 files", "Yesterday", "", "", "").attached("Northwind_Q3_Actuals.xlsx",ContextFileKind.Xlsx).attached("Carrier_SLA_Addendum.pdf",ContextFileKind.Pdf),
        entry("c4", ContextEntryKind.Email, "Gmail", "logged thread with claire.vogel@northwind.de", "2d ago", "Re: Updated VAT reverse-charge schedule & October PO #NW-884.", "", "Gmail"),
        entry("c5", ContextEntryKind.Integration, "Stripe", "connected live EUR subscription & invoice feed", "4d ago", "", "", "Stripe"),
    ]
}

// ---------------------------------------------------------------------------
// Visual helpers
// ---------------------------------------------------------------------------

fn render_kpi_spark(ui: kui_ui::Ui&, pts: const f32[:], color: kgpui::Hsla, card_bg: kgpui::Hsla) -> kui_ui::El {
    let w_px: f32 = 52.0;
    let h_px: f32 = 20.0;
    let inset: f32 = 3.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if pts.len >= 2 {
        let denom = (pts.len - 1) * 1.0;
        var ex: f32 = inset;
        var ey: f32 = inset;
        for i in 0..pts.len {
            let x = inset + (i / denom) * (w_px - 2.0 * inset);
            let y = inset + (1.0 - kui_ui::clamp01(pts[i])) * (h_px - 2.0 * inset);
            if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
            ex = x;
            ey = y;
        }
        pb.stroke_into(dl, 1.5, color, false);
        pb.reset();
        pb.add_circle(ex, ey, 2.5, 12);
        pb.fill_into(dl, card_bg);
        pb.reset();
        pb.add_circle(ex, ey, 2.5, 12);
        pb.stroke_into(dl, 1.4, color, true);
    }
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().child(kui_ui::canvas_el(ui, w_px, h_px, dl.vertices))
}

fn render_file_badge(ui: kui_ui::Ui&, kind: ContextFileKind) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg = match kind {
        Pdf => p.red_soft,
        Xlsx => p.green_soft,
        Csv => p.green_soft,
        Doc => p.accent_soft,
    };
    let fg = match kind {
        Pdf => p.red_ink,
        Xlsx => p.green_ink,
        Csv => p.green_ink,
        Doc => p.accent_info,
    };
    kui_ui::div(ui).h(16.0).px_pad(4.5).rounded(4.0).bg(bg)
        .flex_none().flex_row().items_center()
        .child(kui_ui::text_el(ui, file_kind_badge(kind)).text_size(9.5).font_semibold().text_color(fg).whitespace_nowrap())
}

fn render_entry_node(ui: kui_ui::Ui&, e: const ContextEntry&) -> kui_ui::El {
    let p = kui::pro_palette();
    if e.app_name.len > 0 {
        return kui::pro_app_tile(ui, e.app_name, 24.0);
    }
    if e.kind == ContextEntryKind.Note {
        return kui::pro_person_avatar(ui, e.author, 24.0, false, kui::ProPresence.Hidden);
    }
    let ic = match e.kind {
        Meeting => kui::ProIcon.Calendar,
        Email => kui::ProIcon.Mail,
        File => kui::ProIcon.Folder,
        Report => kui::ProIcon.UsageChart,
        Integration => kui::ProIcon.Link,
        Note => kui::ProIcon.Note,
    };
    kui_ui::div(ui).size(24.0).rounded(6.5)
        .bg(if p.dark { kui_ui::rgb(0x27272b) } else { p.subtle })
        .border_1().border_color(p.line)
        .flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, ic, 13.0, p.muted))
}

// Timeline filtering and workspace actions.


fn trimmed(text: const u8[:]) -> const u8[:] {
    var i = 0;
    var j = text.len;
    while i < j && text[i] <= 32 { i += 1; }
    while j > i && text[j-1] <= 32 { j -= 1; }
    text[i..j]
}

fn matches_query(e: const ContextEntry&, query: const u8[:]) -> bool {
    let q = trimmed(query);
    if q.len == 0 || kui::contains_ci(e.author,q) || kui::contains_ci(e.action,q) || kui::contains_ci(e.body,q)
        || kui::contains_ci(e.mention,q) || kui::contains_ci(e.app_name,q) { return true; }
    for file in e.files { if kui::contains_ci(file.name,q) { return true; } }
    false
}

fn visible(st: const ClientContextBlock&, e: const ContextEntry&) -> bool {
    filter_matches(st.type_filter,e.kind,e.files.len > 0) && e.matches_query(st.search.value)
}

fn with_clients(st: ClientContextBlock&, items: const ContextClient[:]) -> bool {
    if items.len > 8 { return false; }
    st.clients.clear();
    st.clients.append(items);
    st.active_client_idx = 0;
    st.open_report_idx = if items.len > 0 && items[0].reports.len > 0 { 0 } else { -1 };
    st.selected_kpi = -1;
    st.switcher_open = false;
    true
}

fn switch_client(st: ClientContextBlock&, id: const u8[:]) -> bool {
    for i in 0..st.clients.len {
        if st.clients[i].id != id { continue; }
        st.switcher_open = false;
        if st.active_client_idx == i { return false; }
        st.active_client_idx = i;
        st.selected_kpi = -1;
        st.mention_menu_open = false;
        st.open_report_idx = if st.clients[i].reports.len > 0 { 0 } else { -1 };
        st.event = ClientContextEvent.ClientSwitched;
        return true;
    }
    false
}

fn notify(st: ClientContextBlock&, code: i64) {
    st.timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
    st.toast_code = code;
}

fn create_client(st: ClientContextBlock&) -> bool {
    let name = trimmed(st.new_client.text_value());
    if name.len == 0 || st.clients.len >= 8 { return false; }
    let i = st.clients.len;
    let palette: u32[5] = [0x0190fe,0x13b3a0,0xa651f0,0xf28a2e,0xee3e9e];
    var c = build_client(3);
    c.id.clear();
    c.id.append(str("client-",i+1));
    c.name.clear();
    c.name.append(name);
    c.mark_color = kui_ui::rgb(palette[i%5]);
    c.context[0] = entry(str("init-",c.id),ContextEntryKind.Note,st.me_name,"created client workspace","Just now");
    st.clients.push(c);
    st.new_client.set_text("");
    st.switch_client(c.id);
    st.event = ClientContextEvent.ClientCreated;
    st.notify(3);
    true
}

fn insert_report_mention(st: ClientContextBlock&, title: const u8[:]) {
    let cur = st.composer.text_value();
    let end = if cur.len > 0 && cur[cur.len-1] == '@' { cur.len-1 } else { cur.len };
    let sep = if end == 0 || cur[end-1] == ' ' { "" } else { " " };
    let text = str(cur[0..end],sep,"@",title," ");
    if text.len > 256 { return; }
    st.composer.set_text(text);
    st.mention_menu_open = false;
}

fn add_context_entry(st: ClientContextBlock&, text: const u8[:], files: const ContextFile[:]) -> bool {
    if st.clients.len == 0 || files.len > 4 || text.len > 256 { return false; }
    let cl .= st.clients[st.active_client_idx];
    let only_files = trimmed(text).len == 0;
    if (only_files && files.len == 0) || cl.context.len >= 24 { return false; }
    st.seq += 1;
    let action = if only_files { str("uploaded ",files.len," file(s)") } else { str("added a note") };
    var e = entry(str("ctx-",st.seq),if only_files { ContextEntryKind.File } else { ContextEntryKind.Note },
        st.me_name,action,"Just now",if only_files { "" } else { text });
    for r in cl.reports {
        let key = str("@",r.title);
        if key.len > text.len { continue; }
        for i in 0..(text.len-key.len+1) {
            if text[i..i+key.len] == key { e.mention = r.title; break; }
        }
        if e.mention.len > 0 { break; }
    }
    e.added = true;
    e.files.append(files);
    var i = cl.context.len;
    cl.context.push(e);
    while i > 0 { cl.context[i] = cl.context[i-1]; i -= 1; }
    cl.context[0] = e;
    st.entry_id = e.id;
    st.event = ClientContextEvent.ContextAdded;
    true
}

fn submit(st: ClientContextBlock&) {
    if st.clients.len > 0 && st.clients[st.active_client_idx].context.len >= 24 { st.notify(4); return; }
    if st.add_context_entry(trimmed(st.composer.text_value()),st.staged_files) {
        st.composer.set_text("");
        st.staged_files.clear();
        st.mention_menu_open = false;
        st.notify(1);
    }
}

fn stage_file(st: ClientContextBlock&) {
    let i = st.next_sample % 4;
    st.next_sample += 1;
    let file = ContextFile { name: sample_file_name(i),kind: sample_file_kind(i) };
    for other in st.staged_files { if other.name == file.name { return; } }
    if st.staged_files.len < 4 { st.staged_files.push(file); }
}

fn remove_entry(st: ClientContextBlock&, i: i64) {
    let cl .= st.clients[st.active_client_idx];
    if i < 0 || i >= cl.context.len { return; }
    st.entry_id = cl.context[i].id;
    for j in (i+1)..cl.context.len { cl.context[j-1] = cl.context[j]; }
    cl.context.pop();
    st.event = ClientContextEvent.ContextRemoved;
}

fn change_tab(st: ClientContextBlock&, tab: ClientSectionTab) {
    if st.section_tab == tab { return; }
    st.section_tab = tab;
    st.event = ClientContextEvent.TabChanged;
}

fn select_kpi(st: ClientContextBlock&, i: i64) {
    st.selected_kpi = if st.selected_kpi == i { -1 } else { i };
}

fn update(st: ClientContextBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = ClientContextEvent.None;
    if st.loading { return; }
    if st.clients.len == 0 || st.empty {
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-restore"))) {
            if st.clients.len == 0 { st.restore(); }
            st.empty = false;
        }
        return;
    }
    if ui.key_pressed_named("Escape") {
        if st.switcher_open { st.switcher_open = false; ui.clear_focus(); }
        else if st.mention_menu_open { st.mention_menu_open = false; }
        else if ui.is_focused(st.search.id) && st.search.value.len > 0 { st.search.set_text(""); }
        else { ui.clear_focus(); }
        return;
    }
    if ui.was_clicked(kui_ui::eid_index(base,2)) {
        st.switcher_open = !st.switcher_open;
        return;
    }
    if st.switcher_open {
        for i in 0..st.clients.len {
            if ui.was_clicked(kui_ui::eid_index(base,10+i)) { st.switch_client(st.clients[i].id); return; }
        }
        if ui.was_clicked(kui_ui::eid_child(base,"new-field")) { ui.set_focus(st.new_client.id); }
        let ev = kui::edit_input(st.new_client,ui);
        if ev == kui::EditEvent.Submitted || ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-create"))) {
            if st.create_client() { ui.clear_focus(); }
            return;
        }
        if ui.clicked_eid != 0 && !ui.is_focused(st.new_client.id) && ui.clicked_eid != kui_ui::eid_child(base,"menu") {
            st.switcher_open = false;
        }
        return;
    }
    let cl .= st.clients[st.active_client_idx];
    if ui.was_clicked(kui_ui::eid_index(base,1)) {
        cl.synced = true;
        ui.state_of(kui_ui::eid_child(base,"sync-clock")).clock.restart(ui.reduced_motion || kui::disabled_motion());
        st.notify(2);
        st.event = ClientContextEvent.Synced;
    }
    for i in 0..cl.kpis.len {
        if ui.was_clicked(kui_ui::eid_index(base,20+i)) || ui.was_clicked(kui_ui::eid_index(base,90+i)) { st.select_kpi(i); }
    }
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base,30+i)) { st.change_tab(tab_from_i64(i)); return; }
    }
    if st.section_tab == ClientSectionTab.Reports {
        for i in 0..cl.reports.len {
            if ui.was_clicked(kui_ui::eid_index(base,70+i)) { st.open_report_idx = if st.open_report_idx == i { -1 } else { i }; }
            if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-cite-",i))) {
                st.change_tab(ClientSectionTab.Context);
                st.insert_report_mention(cl.reports[i].title);
                ui.set_focus(st.composer.id);
            }
        }
        return;
    }
    if st.section_tab != ClientSectionTab.Context { return; }
    if ui.was_clicked(kui_ui::eid_child(base,"search-field")) { ui.set_focus(st.search.id); }
    let _ = kui::edit_input(st.search,ui);
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-clear"))) { st.search.set_text(""); }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-all"))) { st.search.set_text(""); st.type_filter = ContextTypeFilter.All; }
    for i in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(base,40+i)) {
            st.type_filter = filter_from_i64(i);
            st.event = ClientContextEvent.FilterChanged;
        }
    }
    if ui.was_clicked(kui_ui::eid_child(base,"compose-field")) { ui.set_focus(st.composer.id); }
    let change = kui::edit_input(st.composer,ui,false,true);
    if change == kui::EditEvent.Changed {
        let n = st.composer.value.len;
        st.mention_menu_open = n > 0 && st.composer.value[n-1] == '@';
    }
    if ui.was_clicked(kui_ui::eid_index(base,50)) { st.mention_menu_open = !st.mention_menu_open; }
    if st.mention_menu_open {
        for i in 0..cl.reports.len {
            if ui.was_clicked(kui_ui::eid_index(base,60+i)) {
                st.insert_report_mention(cl.reports[i].title);
                ui.set_focus(st.composer.id);
            }
        }
    }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-attach"))) { st.stage_file(); }
    for i in 0..st.staged_files.len {
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-unstage-",i))) {
            for j in (i+1)..st.staged_files.len { st.staged_files[j-1] = st.staged_files[j]; }
            st.staged_files.pop();
            break;
        }
    }
    for i in 0..cl.context.len {
        let token = cl.context[i].id;
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-remove-",token))) { st.remove_entry(i); return; }
        if ui.was_clicked(kui_ui::eid_child(kui_ui::eid_child(base,token),"jump")) { st.change_tab(ClientSectionTab.Reports); return; }
    }
    if change == kui::EditEvent.Submitted || ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-add"))) { st.submit(); }
}


fn tactile(ui: kui_ui::Ui&, id: u64, label: const u8[:], active: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let press = kui::pro_snappy(ui,kui_ui::eid_child(id,"press"),ui.is_pressed(id));
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(label).tab_index(0).selected(active)
        .cursor_pointer().focus_ring(p.focus).relative().top(0.5*press).rounded(8.0).hover_bg(p.hover)
}

fn sync_icon(ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let age,moving = ui.state_of(kui_ui::eid_child(base,"sync-clock")).clock.time(0.48,ui.reduced_motion || kui::disabled_motion());
    if !moving { return kui::pro_icon(ui,kui::ProIcon.Refresh,12.5,p.muted); }
    ui.request_animation_frame();
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let angle = kui::pro_ease(age/0.48)*6.2831853;
    for j in 0..2 {
        pb.reset();
        for i in 0..13 {
            let a = angle + 0.25 + j*3.14159265 + i*0.17802358;
            let pt = kui_ui::point(6.25+4.625*cos(a),6.25+4.625*sin(a));
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl,1.35,p.muted,false);
    }
    kui_ui::canvas_el(ui,12.5,12.5,dl.vertices)
}

fn mark(ui: kui_ui::Ui&, c: const ContextClient&, small: bool) -> kui_ui::El {
    let n = if c.name.len == 0 { 0 } else { kui::following_char(c.name,0) };
    kui_ui::div(ui).size(if small { 18.0 } else { 32.0 }).flex_none().rounded(if small { 5.0 } else { 8.0 }).bg(c.mark_color)
        .flex_row().items_center().justify_center().child(kui_ui::text_el(ui,if n == 0 { "?" } else { c.name[0..n] })
            .text_size(if small { 10.5 } else { 15.5 }).font_semibold().text_color(kgpui::white()))
}

fn header(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let c .= st.clients[st.active_client_idx];
    let label = if c.synced { kui::tr(ui,"Synced just now","刚刚同步") } else { kui::tr(ui,"Synced 3m ago","3 分钟前已同步") };
    let sync = tactile(ui,kui_ui::eid_index(base,1),kui::tr(ui,"Sync now","立即同步")).h(28.0).px_pad(10.0)
        .bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong).flex_row().items_center().gap(7.0).flex_none()
        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.green).flex_none())
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"sync-label"),label,12.0,p.text))
        .child(sync_icon(ui,base));
    let sw = kui::tr(ui,"Switch client","切换客户");
    let open = st.switcher_open;
    let button = tactile(ui,kui_ui::eid_index(base,2),sw,open).h(28.0).pl(10.0).pr(8.0)
        .bg(if open { p.accent_soft } else { p.card }).hover_bg(if open { p.accent_soft } else { p.chip_hover })
        .border_1().border_color(if open { p.accent_info.opacity(0.40) } else { p.line_strong }).flex_row().items_center().gap(6.0).flex_none()
        .child(kui_ui::text_el(ui,sw).text_size(12.5).font_medium().text_color(if open { p.accent_info } else { p.strong }).whitespace_nowrap())
        .child(kui_ui::svg_el(ui,CHEVRON_SWITCH_SVG,12.5,24.0,if open { p.accent_info } else { p.muted }));
    let title = kui_ui::div(ui).w_full().flex_row().items_center().gap(11.0)
        .child(mark(ui,c,false)).child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
            .child(kui_ui::text_el(ui,c.name).truncate().text_size(if compact { 18.0 } else { 20.0 }).line_height(if compact { 24.0 } else { 26.0 }).font_semibold().text_color(p.strong))
            .child(kui_ui::text_el(ui,c.meta).text_size(12.0).line_height(16.0).text_color(p.muted).truncate()));
    var who = kui::pro_view_transition(ui,kui_ui::eid_child(base,"who"),st.active_client_idx,title);
    var buttons = kui_ui::div(ui).flex_none().flex_row().items_center().justify_between().gap(8.0).child(sync).child(button);
    var head = kui_ui::div(ui).w_full().pb(14.0).flex_none();
    if compact { head = head.flex_col().gap(10.0); buttons = buttons.w_full(); }
    else { head = head.flex_row().items_center().justify_between().gap(16.0); who = kui_ui::div(ui).flex_1().min_w_0().child(who); }
    head.child(who).child(buttons)
}

fn switcher(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, t: f32, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let y = ui.bounds_of(kui_ui::eid_index(base,2)).origin.y-ui.bounds_of(base).origin.y+34.0;
    var menu = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"menu")).role(kgpui::Role.Menu)
        .absolute().right(if compact { 16.0 } else { 28.0 }).top(y+5.0*(1.0-t)).opacity(t)
        .w(268.0).p(5.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().flex_col().gap(2.0);
    for i in 0..st.clients.len {
        let c .= st.clients[i];
        let active = i == st.active_client_idx;
        let id = kui_ui::eid_index(base,10+i);
        var row = tactile(ui,id,c.name,active).w_full().h(32.0).px_pad(8.0).flex_row().items_center().gap(8.0)
            .child(mark(ui,c,true)).child(kui_ui::text_el(ui,c.name).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
            .child(kui_ui::text_el(ui,str(c.context.len)).text_size(11.5).text_color(p.muted))
            .child(kui::pro_check_draw(ui,kui_ui::eid_child(id,"active"),active,14.0,false,p.accent_info));
        if active { row = row.bg(p.hover); }
        menu = menu.child(row);
    }
    if st.clients.len < 8 {
        let add,_ = kui::pro_btn_icon(ui,str(st.id_str,"-create"),kui::ProIcon.Plus,kui::tr(ui,"Add","新建"),kui::ProBtnStyle.Primary,28.0);
        menu = menu.child(kui_ui::div(ui).w_full().mt(4.0).mb(4.0).h(1.0).bg(p.line))
            .child(kui_ui::div(ui).w_full().px_pad(3.0).py_pad(2.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"new-field")).flex_1().min_w_0().flex_row().items_center()
                    .h(28.0).px_pad(8.0).rounded(8.0).bg(p.chip).border_1().border_color(p.line).cursor_text()
                    .child(kui::input_line(ui,st.new_client,kui::tr(ui,"New client name...","新客户名称..."),12.5,20.0,p.ink,p.muted,p.accent_soft))).child(add));
    }
    menu
}

fn number(ui: kui_ui::Ui&, id: u64, metric: const ClientKpi&, size: f32, h: f32) -> kui_ui::El {
    let v,dy = kui::pro_rolling_value(ui,id,metric.value);
    let value = str(metric.prefix,kui_series::number(if dy == 0.0 { metric.value } else { v },metric.decimals,false),metric.suffix);
    kui_ui::text_el(ui,value).relative().top(dy).text_size(size).line_height(h).whitespace_nowrap().font_medium().text_color(kui::pro_palette().strong)
}

fn grid(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let c .= st.clients[st.active_client_idx];
    let split = compact && c.kpis.len == 4;
    let cols = if split { 2 } else { c.kpis.len };
    var group = kui_ui::div(ui).w_full().flex_col().flex_none().gap(8.0).mb(10.0);
    for r in 0..(if split { 2 } else { 1 }) {
        var row = kui_ui::div(ui).w_full().flex_row().flex_none().gap(if split { 8.0 } else { 10.0 });
        for j in 0..cols {
            let i = r*cols+j;
            let m = c.kpis[i];
            let id = kui_ui::eid_index(base,20+i);
            let picked = st.selected_kpi == i;
            let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),st.selected_kpi >= 0 && !picked,0.20,0.20);
            let label = if m.label == "MRR" { localized_kpi_label(ui,0) } else if m.label == "Cash" { localized_kpi_label(ui,1) }
                else if m.label == "Gross margin" { localized_kpi_label(ui,2) } else if m.label == "Net burn" { localized_kpi_label(ui,3) } else { m.label };
            row = row.child(tactile(ui,id,label,picked).flex_1().min_w_0().p(12.0).flex_col().gap(5.0).opacity(1.0-0.44*dim)
                .bg(p.card).hover_bg(kui::pro_mix_color(p.card,p.ink,0.022)).border_1().border_color(if picked { p.accent_info.opacity(0.45) } else { p.line }).shadow_sm()
                .child(kui_ui::text_el(ui,label).text_size(12.0).line_height(18.0).text_color(p.muted).truncate())
                .child(kui_ui::div(ui).w_full().h(29.0).flex_row().items_end().justify_between().gap(8.0)
                    .child(number(ui,kui_ui::eid_child(id,"roll"),m,18.5,29.0).font_semibold().truncate())
                    .child(render_kpi_spark(ui,m.spark,p.accent_info,p.card))));
        }
        group = group.child(row);
    }
    group
}


fn choices(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, filters: bool, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let start = if filters { 40 } else { 30 };
    let selected = if filters { filter_to_i64(st.type_filter) } else { tab_to_i64(st.section_tab) };
    let surface = kui_ui::eid_child(base,if filters { "filters" } else { "tabs" });
    let fill = if !p.dark { kgpui::white() } else if filters { p.card } else { kui_ui::rgb(0x2c2c2e) };
    var track = kui_ui::div(ui).id_u64(surface).relative().p(2.0).rounded(8.0).bg(p.chip).flex_row().flex_none()
        .gap(if filters { 1.0 } else { 0.0 })
        .child(kui::pro_pill_indicator(ui,surface,kui_ui::eid_index(base,start+selected),6.0,fill,p.line,true));
    if compact && !filters { track = track.w_full(); }
    for i in 0..(if filters { 5 } else { 4 }) {
        let label = if filters { filter_label(ui,filter_from_i64(i)) } else { tab_label(ui,tab_from_i64(i)) };
        let active = i == selected;
        var button = tactile(ui,kui_ui::eid_index(base,start+i),label,active).role(kgpui::Role.Tab)
            .h(24.0).rounded(6.0).flex_row().items_center().justify_center().hover_bg(if active { kgpui::transparent_black() } else { p.hover });
        if compact && !filters { button = button.flex_1().min_w_0(); }
        else { button = button.px_pad(if filters { 8.0 } else { 12.0 }).flex_none(); }
        track = track.child(button.child(kui_ui::text_el(ui,label).whitespace_nowrap().text_size(if filters { 11.5 } else { 12.5 })
            .font_medium().text_color(if active { p.strong } else { p.text })));
    }
    track
}

fn toolbar(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, compact: bool, wide: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var bar = kui_ui::div(ui).w_full().flex_none().gap(10.0);
    if compact { bar = bar.flex_col(); } else { bar = bar.flex_row().items_center().justify_between(); }
    bar = bar.child(st.choices(ui,base,false,compact));
    if st.section_tab != ClientSectionTab.Context { return bar; }
    var search = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"search-field")).flex_row().items_center().cursor_text()
        .gap(6.0).h(28.0).px_pad(8.0).rounded(8.0).bg(p.chip).border_1().border_color(if ui.is_focus_visible(st.search.id) { p.focus } else { p.line })
        .child(kui::pro_icon(ui,kui::ProIcon.Search,13.0,p.muted))
        .child(kui::input_line(ui,st.search,kui::tr(ui,"Search context...","搜索上下文..."),12.5,20.0,p.ink,p.muted,p.accent_soft));
    if st.search.value.len > 0 {
        let clear,_ = kui::pro_icon_btn(ui,str(st.id_str,"-clear"),kui::ProIcon.Close,kui::tr(ui,"Clear search","清空搜索"),18.0);
        search = search.child(clear);
    }
    if compact { bar = bar.child(search.w_full()); }
    else {
        var side = kui_ui::div(ui).flex_row().items_center().gap(8.0).child(search.w(if wide { 154.0 } else { 196.0 }));
        if wide { side = side.child(st.choices(ui,base,true,false)); }
        bar = bar.child(side);
    }
    if !wide { return kui_ui::div(ui).w_full().flex_col().gap(10.0).child(bar).child(kui_ui::div(ui).flex_row().child(st.choices(ui,base,true,compact))); }
    bar
}

fn mention(ui: kui_ui::Ui&, id: u64, title: const u8[:], insert: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let label = str("@",title);
    tactile(ui,id,label).h(if insert { 22.0 } else { 19.0 }).px_pad(if insert { 7.0 } else { 6.0 })
        .rounded(5.0).bg(p.accent_soft).hover_bg(p.select).flex_row().items_center().gap(if insert { 4.0 } else { 3.0 })
        .child(kui::pro_icon(ui,kui::ProIcon.UsageChart,11.0,p.accent_info))
        .child(kui_ui::text_el(ui,label).text_size(11.5).font_medium().text_color(p.accent_info).truncate())
}

fn attachment(ui: kui_ui::Ui&, f: ContextFile, staged: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var label = kui_ui::text_el(ui,f.name).text_size(12.0).text_color(p.ink).truncate();
    if staged { label = label.max_w(180.0); }
    kui_ui::div(ui).h(if staged { 24.0 } else { 23.0 }).pl(7.0).pr(if staged { 3.0 } else { 7.0 })
        .rounded(6.0).bg(p.subtle).border_1().border_color(p.line).flex_row().items_center().gap(if staged { 6.0 } else { 5.0 })
        .child(render_file_badge(ui,f.kind)).child(label)
}

fn composer_input(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let ph = kui::tr(ui,"Add a client note, decision, or type @ to mention a report...","添加客户备注、关键决策，或输入 @ 引用财务报告...");
    var field = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"compose-field")).w_full().min_h(36.0).px_pad(12.0).pt(8.0).pb(2.0).flex_col().cursor_text();
    let ed .= st.composer;
    var start = 0;
    for i in 0..(ed.value.len+1) {
        if i != ed.value.len && ed.value[i] != 10 { continue; }
        let part = ed.value[start..i];
        if ed.cursor >= start && ed.cursor <= i {
            var current = kui::Editor { id: ed.id, .. };
            current.set_text(part);
            current.cursor = ed.cursor-start;
            current.select_all = ed.select_all;
            field = field.child(kui_ui::div(ui).w_full().h(26.0).flex_row().overflow_hidden()
                .child(kui::input_line(ui,current,if ed.value.len == 0 { ph } else { "" },13.0,20.0,p.ink,p.muted,p.accent_soft).aria_label(ph)));
        } else {
            var line = kui_ui::div(ui).w_full().min_h(20.0);
            if ed.select_all && ui.is_focused(ed.id) { line = line.bg(p.accent_soft); }
            field = field.child(line.child(kui_ui::text_el(ui,part).text_size(13.0).line_height(20.0).text_color(p.ink)));
        }
        start = i+1;
    }
    field
}

fn composer_row(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, compact: bool, wide: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let cl .= st.clients[st.active_client_idx];
    var card = kui_ui::div(ui).flex_1().min_w_0().flex_col().rounded(8.0).bg(p.subtle).border_1()
        .border_color(if ui.is_focus_visible(st.composer.id) { p.focus } else { p.line }).child(st.composer_input(ui,base));
    if st.staged_files.len > 0 {
        var files = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0).px_pad(12.0).pt(4.0);
        for i in 0..st.staged_files.len {
            let remove,_ = kui::pro_icon_btn(ui,str(st.id_str,"-unstage-",i),kui::ProIcon.Close,kui::tr(ui,"Remove attachment","移除附件"),16.0);
            files = files.child(attachment(ui,st.staged_files[i],true).child(remove));
        }
        card = card.child(files);
    }
    let open = st.mention_menu_open && cl.reports.len > 0;
    let t = kui::pro_phase(ui,kui_ui::eid_child(base,"suggest"),open,0.23,0.18);
    if open || t > 0.001 {
        var box = kui_ui::div(ui).w_full().p(4.0).rounded(8.0).bg(p.tray).border_1().border_color(p.line_strong).flex_row().items_center().flex_wrap().gap(6.0)
            .child(kui_ui::text_el(ui,kui::tr(ui,"Mention report:","引用报告：")).px_pad(4.0).text_size(11.5).text_color(p.muted));
        for i in 0..cl.reports.len { box = box.child(mention(ui,kui_ui::eid_index(base,60+i),cl.reports[i].title,true)); }
        card = card.child(kui::pro_fold(ui,kui_ui::eid_child(base,"suggest-height"),t,38.0,
            kui_ui::div(ui).w_full().px_pad(10.0).pt(6.0).flex_col().child(box)));
    }
    let attach,_ = kui::pro_icon_btn(ui,str(st.id_str,"-attach"),kui::ProIcon.Paperclip,kui::tr(ui,"Attach file","添加附件文件"),26.0);
    var bar = kui_ui::div(ui).w_full().px_pad(8.0).py_pad(5.0).flex_row().items_center().gap(4.0)
        .child(attach)
        .child(tactile(ui,kui_ui::eid_index(base,50),kui::tr(ui,"Mention client report","引用客户报告"),open)
            .h(26.0).px_pad(7.0).bg(if open { p.accent_soft } else { kgpui::transparent_black() }).flex_row().items_center()
            .child(kui_ui::text_el(ui,kui::tr(ui,"@ Report","@ 报告")).text_size(12.0).text_color(if open { p.accent_info } else { p.muted })))
        .child(kui_ui::div(ui).flex_1());
    if !compact {
        bar = bar.child(kui_ui::div(ui).h(20.0).px_pad(5.0).rounded(4.0).bg(p.chip).flex_row().items_center()
                .child(kui_ui::text_el(ui,"⌘").text_size(11.0).text_color(p.muted)))
            .child(kui_ui::div(ui).h(20.0).px_pad(5.0).mr(4.0).rounded(4.0).bg(p.chip).flex_row().items_center()
                .child(kui_ui::svg_el(ui,RETURN_KEY_SVG,11.0,24.0,p.muted)));
    }
    let add,_ = kui::pro_btn_icon(ui,str(st.id_str,"-add"),kui::ProIcon.Plus,kui::tr(ui,"Add context","添加上下文"),kui::ProBtnStyle.Primary,28.0);
    kui_ui::div(ui).w_full().mt(if wide { 12.0 } else { 10.0 }).flex_row().items_start().gap(10.0).flex_none()
        .child(kui::pro_person_avatar(ui,st.me_name,24.0,false,kui::ProPresence.Hidden).mt(4.0)).child(card.child(bar.child(add)))
}


fn entry_row(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, e: const ContextEntry&, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let id = kui_ui::eid_child(base,e.id);
    let hovered = ui.bounds_of(id).contains(ui.mouse_pos);
    let remove_id = str(st.id_str,"-remove-",e.id);
    let remove,_ = kui::pro_icon_btn(ui,remove_id,kui::ProIcon.Close,kui::tr(ui,"Remove context entry","移除此条记录"),20.0);
    var meta = kui_ui::div(ui).flex_1().min_w_0().flex_row().flex_wrap().items_center().gap_x(5.0)
        .child(kui_ui::text_el(ui,e.author).text_size(12.5).line_height(19.0).font_semibold().text_color(p.strong))
        .child(kui_ui::text_el(ui,e.action).text_size(12.5).line_height(19.0).text_color(p.text));
    if e.mention.len > 0 { meta = meta.child(mention(ui,kui_ui::eid_child(id,"jump"),e.mention,false)); }
    meta = meta.child(kui_ui::text_el(ui,str("· ",e.when)).text_size(11.5).line_height(19.0).text_color(p.muted));
    var content = kui_ui::div(ui).flex_1().min_w_0().pt(1.0).flex_col()
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).child(meta)
            .child(remove.opacity(if compact || hovered || ui.is_focus_visible(kui_ui::eid_hash(remove_id)) { 1.0 } else { 0.0 })));
    if e.body.len > 0 {
        content = content.child(kui_ui::text_el(ui,e.body).w_full().mt(2.0).text_size(12.5).line_height(19.0).text_color(p.ink));
    }
    if e.files.len > 0 {
        var files = kui_ui::div(ui).w_full().mt(5.0).flex_row().flex_wrap().gap(6.0);
        for f in e.files { files = files.child(attachment(ui,f,false)); }
        content = content.child(files);
    }
    let row = kui_ui::div(ui).id_u64(id).w_full().flex_row().items_start().flex_none().gap(10.0)
        .child(render_entry_node(ui,e)).child(content);
    if !e.added { return row; }
    let phase = kui_ui::eid_child(id,"appearance");
    if !ui.state_of(phase).initialized { let _ = kui::pro_phase(ui,phase,false,0.26,0.26); }
    let t = kui::pro_phase(ui,phase,true,0.26,0.26);
    kui::pro_fold(ui,kui_ui::eid_child(id,"height"),t,56.0,kui_ui::div(ui).w_full().flex_col()
        .child(row.relative().top(7.0*(1.0-t)))).mt(-12.0*(1.0-t))
}

fn timeline(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let c .= st.clients[st.active_client_idx];
    var list = kui_ui::div(ui).w_full().flex_none().mt(14.0).flex_col().gap(12.0);
    var count = 0;
    for i in 0..c.context.len {
        if !st.visible(c.context[i]) { continue; }
        list = list.child(st.entry_row(ui,base,c.context[i],compact));
        count += 1;
    }
    if count == 0 {
        let all,_ = kui::pro_btn(ui,str(st.id_str,"-all"),kui::tr(ui,"Show all entries","查看全部记录"),kui::ProBtnStyle.Secondary,28.0);
        list = kui_ui::div(ui).w_full().mt(16.0).rounded(8.0).py_pad(22.0).px_pad(16.0).flex_col().items_center().gap(8.0).bg(p.subtle)
            .child(kui_ui::text_el(ui,kui::tr(ui,"No context entries match the current filter.","当前筛选条件下暂无匹配的上下文记录。"))
                .text_size(13.0).text_color(p.muted).text_center()).child(all);
    }
    kui::pro_view_transition(ui,kui_ui::eid_child(base,"timeline"),st.active_client_idx*5+filter_to_i64(st.type_filter),list)
}

fn reports_panel(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let c .= st.clients[st.active_client_idx];
    var panel = kui_ui::div(ui).w_full().pt(16.0).flex_col().gap(6.0);
    if c.reports.len == 0 { return panel.pt(24.0).child(kui_ui::text_el(ui,kui::tr(ui,"No reports published yet.","暂无已发布的客户报告。")).text_size(13.0).text_color(p.muted)); }
    for i in 0..c.reports.len {
        let r = c.reports[i];
        let id = kui_ui::eid_index(base,70+i);
        let open = st.open_report_idx == i;
        let head = tactile(ui,id,r.title,open).w_full().min_h(52.0).px_pad(10.0).py_pad(8.0).flex_row().items_center().gap(12.0)
            .child(kui_ui::div(ui).size(32.0).flex_none().rounded(8.0).bg(p.card).border_1().border_color(p.line).flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui,kui::ProIcon.UsageChart,15.0,p.accent_info)))
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
                .child(kui_ui::text_el(ui,r.title).truncate().text_size(13.0).line_height(21.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui,r.updated).truncate().text_size(12.0).line_height(19.0).text_color(p.muted)))
            .child(kui::pro_icon(ui,if open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },14.0,p.muted));
        var row = kui_ui::div(ui).w_full().flex_none().flex_col().rounded(8.0).border_1()
            .bg(if open { p.hover } else { kgpui::transparent_black() }).border_color(if open { p.line } else { kgpui::transparent_black() }).child(head);
        let key = kui_ui::eid_child(base,r.id);
        let t = kui::pro_phase(ui,key,open,0.25,0.20);
        if open || t > 0.001 {
            let cite,_ = kui::pro_btn(ui,str(st.id_str,"-cite-",i),kui::tr(ui,"Cite in note","在笔记中引用"),kui::ProBtnStyle.Secondary,28.0);
            let body = kui_ui::div(ui).w_full().pl(44.0).pr(12.0).pb(12.0).flex_col().gap(10.0)
                .child(kui_ui::text_el(ui,r.summary).w_full().text_size(13.0).line_height(20.0).text_color(p.text))
                .child(kui_ui::div(ui).flex_row().child(cite));
            row = row.child(kui::pro_fold(ui,kui_ui::eid_child(key,"body"),t,84.0,body));
        }
        panel = panel.child(row);
    }
    panel
}

fn financials(st: const ClientContextBlock&, ui: kui_ui::Ui&, base: u64, compact: bool) -> kui_ui::El {
    let c .= st.clients[st.active_client_idx];
    let p = kui::pro_palette();
    var list = kui_ui::div(ui).w_full().pt(16.0).flex_col().gap(6.0);
    for i in 0..c.kpis.len {
        let m = c.kpis[i];
        let active = st.selected_kpi == i;
        let id = kui_ui::eid_index(base,90+i);
        var row = tactile(ui,id,m.label,active).w_full().min_h(54.0).px_pad(10.0).py_pad(8.0).flex_row().items_center().gap(16.0)
            .bg(if active { p.select } else { kgpui::transparent_black() }).border_1().border_color(if active { p.line } else { kgpui::transparent_black() })
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
                .child(kui_ui::text_el(ui,m.label).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui,kui::tr(ui,"Trailing 10-period ledger","近 10 期账本序列")).text_size(12.0).text_color(p.muted)));
        if !compact { row = row.child(render_kpi_spark(ui,m.spark,p.accent_info,p.card)); }
        list = list.child(row.child(kui_ui::div(ui).flex_col().items_end().gap(2.0)
            .child(number(ui,kui_ui::eid_child(id,"roll"),m,13.5,20.0))
            .child(kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(5.0).bg(if m.favorable { p.green_soft } else { p.red_soft }).flex_row().items_center()
                .child(kui_ui::text_el(ui,m.delta).text_size(11.5).font_medium().text_color(if m.favorable { p.green_ink } else { p.red_ink })))));
    }
    list
}

fn setting(ui: kui_ui::Ui&, id: const u8[:], title: const u8[:], detail: const u8[:], value: bool&) -> kui_ui::El {
    let p = kui::pro_palette();
    let toggle,_ = kui::pro_switch(ui,id,value,title);
    kui_ui::div(ui).w_full().min_h(56.0).p(8.0).rounded(8.0).flex_row().items_center().gap(16.0)
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
            .child(kui_ui::text_el(ui,title).text_size(13.0).line_height(20.0).font_medium().text_color(p.strong))
            .child(kui_ui::text_el(ui,detail).text_size(12.0).line_height(18.0).text_color(p.muted)))
        .child(toggle)
}

fn settings(st: ClientContextBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    kui_ui::div(ui).w_full().pt(14.0).flex_col().gap(4.0)
        .child(setting(ui,str(st.id_str,"-ground"),kui::tr(ui,"Ground AI answers in client context","使用客户上下文增强 AI 回答"),
            kui::tr(ui,"Include notes, @Reports, and uploaded files automatically in workspace threads.","在工作区对话中自动注入此客户的笔记、@报告与已上传文件。"),st.ground_ai_answers))
        .child(setting(ui,str(st.id_str,"-meetings"),kui::tr(ui,"Auto-import meeting recaps","自动导入会议纪要"),
            kui::tr(ui,"Append Zoom and Google Calendar call summaries matching this client's domain.","自动将匹配此客户域名的 Zoom 与日历通话纪要同步至时间线。"),st.auto_sync_meetings))
        .child(setting(ui,str(st.id_str,"-emails"),kui::tr(ui,"Log stakeholder email threads","归档关键联系人邮件"),
            kui::tr(ui,"Capture billing and executive threads from connected Gmail inboxes.","从已连接的 Gmail 收件箱归档账单与高管往来会话。"),st.auto_sync_emails))
}


fn skeleton(ui: kui_ui::Ui&, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = ui.reduced_motion || kui::disabled_motion();
    if !rm { ui.request_animation_frame(); }
    let alpha = if rm { 1.0 } else { (0.72+0.28*sin(kui_ui::now_secs()*4.712389)) as f32 };
    var cards = kui_ui::div(ui).w_full().flex_row().gap(12.0);
    for i in 0..(if compact { 2 } else { 4 }) {
        cards = cards.child(kui_ui::div(ui).flex_1().min_w_0().rounded(8.0).bg(p.card).border_1().border_color(p.line).p(16.0).flex_col().gap(10.0)
            .child(kui::pro_skeleton_bar(ui,68.0,12.0)).child(kui::pro_skeleton_bar(ui,92.0,20.0)));
    }
    kui_ui::div(ui).w_full().flex_col().py_pad(8.0).gap(14.0).opacity(alpha)
        .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui::pro_skeleton_bar(ui,210.0,26.0)).child(kui::pro_skeleton_bar(ui,140.0,26.0)))
        .child(cards).child(kui_ui::div(ui).w_full().flex_col().p(16.0).rounded(8.0).bg(p.card).border_1().border_color(p.line).gap(14.0)
            .child(kui::pro_skeleton_bar(ui,260.0,26.0)).child(kui::pro_skeleton_bar(ui,min(ui.viewport_w-34.0,420.0),68.0))
            .child(kui::pro_skeleton_bar(ui,min(ui.viewport_w-34.0,340.0),36.0)))
}

fn render(st: ClientContextBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    st.update(ui,base);
    let measured = ui.bounds_of(base).size.width;
    let width = if measured > 10.0 && measured <= ui.viewport_w { measured } else { ui.viewport_w };
    if measured <= 10.0 { ui.request_animation_frame(); }
    let compact = width <= 680.0;
    let wide = width >= 760.0;
    if st.loading { return skeleton(ui,compact).id_u64(base); }
    if st.empty || st.clients.len == 0 {
        let missing = st.clients.len == 0;
        let title = if missing { kui::tr(ui,"No client workspace selected","尚未选择客户工作区") } else { kui::tr(ui,"Client workspace is empty","客户上下文为空") };
        let detail = if missing { kui::tr(ui,"Create or load a client to track live KPIs, notes, and shared files.","创建或载入客户档案即可在此追踪实时指标、笔记与共享文件。") }
            else { kui::tr(ui,"Restore default client records to preview live KPIs and timeline history.","恢复默认客户档案即可预览实时财务指标与上下文时间线。") };
        let label = if missing { kui::tr(ui,"Load sample clients","载入示例客户") } else { kui::tr(ui,"Show client workspace","显示客户工作区") };
        let restore,_ = kui::pro_btn(ui,str(st.id_str,"-restore"),label);
        return kui_ui::div(ui).id_u64(base).w_full().flex_col().items_center().pb(24.0).rounded(8.0).bg(p.panel).border_1().border_color(p.line)
            .child(kui::pro_empty_state(ui,kui::ProIcon.Building,title,detail)).child(restore);
    }
    let content = match st.section_tab {
        Context => kui_ui::div(ui).w_full().flex_col().child(st.composer_row(ui,base,compact,wide)).child(st.timeline(ui,base,compact)),
        Reports => st.reports_panel(ui,base),
        Financials => st.financials(ui,base,compact),
        Settings => st.settings(ui),
    };
    let key = st.active_client_idx*4+tab_to_i64(st.section_tab);
    let panel = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"panel")).w_full().flex_none().flex_col()
        .p(if compact { 12.0 } else { 14.0 }).rounded(8.0).bg(p.card).border_1().border_color(p.line).shadow_sm()
        .child(st.toolbar(ui,base,compact,wide)).child(kui::pro_view_transition(ui,kui_ui::eid_child(base,"section"),key,content));
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().flex_col().flex_none()
        .px_pad(if compact { 16.0 } else { 28.0 }).py_pad(if compact { 16.0 } else { 20.0 })
        .child(st.header(ui,base,compact)).child(st.grid(ui,base,compact)).child(panel);
    let t = kui::pro_phase(ui,kui_ui::eid_child(base,"menu-open"),st.switcher_open,0.20,0.15);
    if st.switcher_open || t > 0.001 { root = root.child(st.switcher(ui,base,kui::pro_ease(t),compact)); }
    if st.toast_code > 0 {
        let msg = if st.toast_code == 1 { str(kui::tr(ui,"Added to client timeline","已添加到客户上下文时间线")) }
            else if st.toast_code == 2 { str(kui::tr(ui,"Refreshed live client metrics","已刷新客户实时指标")) }
            else if st.toast_code == 4 { str(kui::tr(ui,"Timeline full. Remove a record to add another.","记录已满，请移除一条记录后再添加。")) }
            else { str(kui::tr(ui,"Created ","已创建客户 "),st.clients[st.clients.len-1].name) };
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.timer,msg));
    }
    root
}

var previews: ClientContextBlock[24] = [ClientContextBlock { id_str: "client-context", .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:client-context:session") { st = new(); }
    st.render(ui)
}
