// AgentChat — Orchestrating AI agent chat screen with sub-agent status pills,
// collapsible reasoning steps, artifact chips, live composer, and tabbed Summer launch brief panel.
// Faithful pure-K source-to-source port of KUI registry/src/components/agent_chat.rs.

namespace kui_agent_chat;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let SVG_BRAIN_ORCH: const u8[:] = "<path d=\"M7 4.5C5.34315 4.5 4 5.84315 4 7.5C4 8.06866 4.15822 8.60037 4.43304 9.0535C3.04727 9.31855 2 10.537 2 12C2 13.463 3.04727 14.6814 4.43304 14.9465M7 4.5C7 3.11929 8.11929 2 9.5 2C10.8807 2 12 3.11929 12 4.5V19.5C12 20.8807 10.8807 22 9.5 22C8.11929 22 7 20.8807 7 19.5C5.34315 19.5 4 18.1569 4 16.5C4 15.9313 4.15822 15.3996 4.43304 14.9465\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19.5C18.6569 19.5 20 18.1567 20 16.5C20 15.9312 19.8418 15.3995 19.567 14.9464C20.9527 14.6813 22 13.4629 22 12C22 10.5369 20.9527 9.31843 19.567 9.05338M17 19.5C17 20.8806 15.8807 22 14.5 22C13.1193 22 12 20.8806 12 19.5V4.5C12 3.11917 13.1193 2 14.5 2C15.8807 2 17 3.11917 17 4.5C18.6569 4.5 20 5.84302 20 7.5C20 8.06854 19.8418 8.60024 19.567 9.05338\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_RADAR_BRAND: const u8[:] = "<path d=\"M17 12C17 14.7614 14.7614 17 12 17C9.23858 17 7 14.7614 7 12C7 9.23858 9.23858 7 12 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M14 2.2C13.35 2.07 12.68 2 12 2C6.48 2 2 6.48 2 12C2 17.52 6.48 22 12 22C17.52 22 22 17.52 22 12C22 11.32 21.93 10.65 21.8 10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 12L17 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
let SVG_PALETTE_PIPE: const u8[:] = "<path d=\"M22 12C22 6.477 17.523 2 12 2C6.477 2 2 6.477 2 12C2 17.523 6.477 22 12 22C12.84 22 14 22.12 14 21C14 20.39 13.68 19.92 13.37 19.45C12.91 18.77 12.45 18.1 13 17C13.67 15.67 14.78 15.67 16.48 15.67C17.33 15.67 18.33 15.67 19.5 15.5C21.6 15.2 22 13.91 22 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><circle cx=\"9.5\" cy=\"8.5\" r=\"1.5\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><circle cx=\"16.5\" cy=\"9.5\" r=\"1.5\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle>";
let SVG_HAND_APPROVAL: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_SHIRT_THUMB: const u8[:] = "<path d=\"M6 12V17.7C6 19.5 6 20.4 6.58 20.96C7.25 21.6 9.62 21.98 11.99 22C14.31 22.02 16.63 21.7 17.4 20.96C17.99 20.4 17.99 19.5 17.99 17.7V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.72 14.02C4.86 13.71 3.23 13.44 2.5 12.7C1.49 11.69 2.14 10.32 3.38 7.74C3.93 6.58 5 5.72 6.24 5.38L7.94 3.09C8.66 2.6 10.09 2 11.99 2C13.89 2 15.23 2.6 15.81 2.95L17.27 5.07C18.93 5.7 19.95 6.45 20.5 7.61C21.89 10.14 22.51 11.67 21.5 12.68C20.77 13.42 19.12 13.71 18.25 14.03\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M6.5 5.5L12 9.5L17.5 5.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_CH_INSTAGRAM: const u8[:] = "<path d=\"M3 12C3 7.76 3 5.64 4.32 4.32C5.64 3 7.76 3 12 3C16.24 3 18.36 3 19.68 4.32C21 5.64 21 7.76 21 12C21 16.24 21 18.36 19.68 19.68C18.36 21 16.24 21 12 21C7.76 21 5.64 21 4.32 19.68C3 18.36 3 16.24 3 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><circle cx=\"12\" cy=\"12\" r=\"4\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><circle cx=\"17.25\" cy=\"6.75\" r=\"0.9\" fill=\"currentColor\"></circle>";
let SVG_CH_TIKTOK: const u8[:] = "<path d=\"M2.5 12C2.5 7.52 2.5 5.28 3.89 3.89C5.28 2.5 7.52 2.5 12 2.5C16.48 2.5 18.72 2.5 20.11 3.89C21.5 5.28 21.5 7.52 21.5 12C21.5 16.48 21.5 18.72 20.11 20.11C18.72 21.5 16.48 21.5 12 21.5C7.52 21.5 5.28 21.5 3.89 20.11C2.5 18.72 2.5 16.48 2.5 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M10.5 11C8.8 10.8 7 12.1 7 14.5C7 16.4 8.5 18 10.5 18C12.5 18 13.5 16.6 13.5 14.5V6C14.1 8.1 15.6 9.3 17.5 9.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_CH_FACEBOOK: const u8[:] = "<path d=\"M2.5 12C2.5 7.52 2.5 5.28 3.89 3.89C5.28 2.5 7.52 2.5 12 2.5C16.48 2.5 18.72 2.5 20.11 3.89C21.5 5.28 21.5 7.52 21.5 12C21.5 16.48 21.5 18.72 20.11 20.11C18.72 21.5 16.48 21.5 12 21.5C7.52 21.5 5.28 21.5 3.89 20.11C2.5 18.72 2.5 16.48 2.5 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M16.5 8H14C12.9 8 12 8.9 12 10V21.4M10 14H15\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_MAP_PIN: const u8[:] = "<path d=\"M13.62 21.37C12.71 22.21 11.29 22.21 10.38 21.37C6.41 17.63 1.09 13.45 3.69 7.38C5.09 4.1 8.46 2 12 2C15.54 2 18.91 4.1 20.32 7.38C22.91 13.44 17.6 17.64 13.62 21.37Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><circle cx=\"12\" cy=\"11\" r=\"3.5\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle>";
let SVG_FILE_DOC: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let SVG_FILE_SHEET: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
let SVG_FILE_FOLDER: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"></path><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.45\"></path>";
let SVG_THUMB_UP: const u8[:] = "<path d=\"M7 11V19C7 19.55 6.55 20 6 20H4C3.45 20 3 19.55 3 19V12C3 11.45 3.45 11 4 11H7ZM7 11L10.6 4.7C11.1 3.8 12.3 3.6 13.1 4.2C13.7 4.7 13.9 5.5 13.7 6.3L12.8 10H18.4C19.8 10 20.8 11.3 20.4 12.7L18.9 18.2C18.6 19.3 17.6 20 16.5 20H9C7.9 20 7 19.1 7 18\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_THUMB_DOWN: const u8[:] = "<path d=\"M7 13V5C7 4.45 6.55 4 6 4H4C3.45 4 3 4.45 3 5V12C3 12.55 3.45 13 4 13H7ZM7 13L10.6 19.3C11.1 20.2 12.3 20.4 13.1 19.8C13.7 19.3 13.9 18.5 13.7 17.7L12.8 14H18.4C19.8 14 20.8 12.7 20.4 11.3L18.9 5.8C18.6 4.7 17.6 4 16.5 4H9C7.9 4 7 4.9 7 6\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum SellingAngle {
    DesireDriven,
    ProblemSolution,
    SocialProof,
}

enum BriefSection {
    Brief,
    Assets,
    Activity,
}

enum ApprovalMode {
    RequestApproval,
    ApproveEdits,
    AutoRun,
}

enum AgentArtifactKind {
    Doc,
    Sheet,
    Folder,
}

enum WorkTabSlot {
    Brief,
    BrandGuide,
    LaunchBudget,
    ProductPhotos,
}

struct State {
    id_str: const u8[:],
    active_nav: i64 = 7,         // Generate on-brand creative
    sidebar_open: bool = true,
    panel_open: bool = true,
    reasoning_open: bool = false,
    active_worker: i64 = 0,      // 0..4
    feedback: i64 = 0,           // 0=none, 1=up, 2=down
    copied: bool = false,
    composer_menu: i64 = 0,      // 0=none, 1=Add, 2=Approval, 3=Model
    active_model: i64 = 0,       // 0=Auto, 1=Claude Sonnet 4.5, 2=GPT-5, 3=Gemini 2.5 Pro
    approval_mode: i64 = 0,      // 0=Request approval, 1=Approve safe edits, 2=Auto-run in sandbox
    attach_mask: i64 = 0,        // bits 0..2
    dictating: bool = false,
    brief_section: i64 = 0,      // 0=Brief, 1=Assets, 2=Activity
    selling_angle: i64 = 0,      // 0=DesireDriven, 1=ProblemSolution, 2=SocialProof
    audience_mask: i64 = 15,     // bits 0..3 all on
    channels_mask: i64 = 3,      // Instagram(1), TikTok(2), Facebook(0)
    ads_generated: bool = false,
    active_work_tab: i64 = 0,    // 0=Summer launch, 1=brand-guide.md, 2=launch-budget.csv, 3=product-photos
    doc_checks: i64 = 3,         // bits 0..2: [true, true, false]
    budget_r: i64 = 0,
    budget_c: i64 = 0,
    folder_selected: i64 = 0,
    quick_look_open: bool = false,
    extra_sent: bool = false,
}

fn new(id: const u8[:] = "agent-chat") -> State {
    State {
        id_str: id,
        active_nav: 7,
        sidebar_open: true,
        panel_open: true,
        reasoning_open: false,
        active_worker: 0,
        feedback: 0,
        copied: false,
        composer_menu: 0,
        active_model: 0,
        approval_mode: 0,
        attach_mask: 0,
        dictating: false,
        brief_section: 0,
        selling_angle: 0,
        audience_mask: 15,
        channels_mask: 3,
        ads_generated: false,
        active_work_tab: 0,
        doc_checks: 3,
        budget_r: 0,
        budget_c: 0,
        folder_selected: 0,
        quick_look_open: false,
        extra_sent: false,
    }
}

fn angle_label(idx: i64) -> const u8[:] {
    match idx {
        1 => "Problem–solution",
        2 => "Social proof",
        _ => "Desire-driven",
    }
}

fn angle_subtitle(idx: i64) -> const u8[:] {
    match idx {
        1 => "Heat, itchy fabrics",
        2 => "412 sold, top reviews",
        _ => "The first warm evening",
    }
}

fn approval_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        1 => kui::tr(ui, "Approve safe edits", "自动批准安全编辑"),
        2 => kui::tr(ui, "Auto-run in sandbox", "沙盒内自动执行"),
        _ => kui::tr(ui, "Request approval", "请求审批"),
    }
}

fn model_name(idx: i64) -> const u8[:] {
    match idx {
        1 => "Claude Sonnet 4.5",
        2 => "GPT-5",
        3 => "Gemini 2.5 Pro",
        _ => "Auto",
    }
}

fn model_desc(idx: i64) -> const u8[:] {
    match idx {
        1 => "Best for copy & briefs",
        2 => "Deep reasoning",
        3 => "Long multimodal context",
        _ => "Routes per sub-agent",
    }
}

fn planned_ad_count(channels_mask: i64) -> i64 {
    var cnt: i64 = 0;
    for i in 0..3 {
        if ((channels_mask >> i) & 1) == 1 { cnt += 1; }
    }
    cnt * 3
}

fn render_blue_pixel_mark(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    let dot_c = if p.dark { p.blue.opacity(0.86) } else { kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.77) };
    let pattern: bool[9] = [true, true, true, true, false, true, true, true, false];
    var col = kui_ui::div(ui).size(15.0).flex_none().flex_col().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().justify_center().gap(1.5);
        for c in 0..3 {
            let on = pattern[r * 3 + c];
            row = row.child(kui_ui::div(ui).size(3.0).rounded(0.8).bg(if on { dot_c } else { dot_c.opacity(0.28) }));
        }
        col = col.child(row);
    }
    col
}

fn render_worker_glyph(ui: kui_ui::Ui&, idx: i64, color: kgpui::Hsla) -> kui_ui::El {
    match idx {
        0 => kui::pro_icon(ui, kui::ProIcon.Megaphone, 13.5, color),
        1 => kui_ui::svg_el(ui, SVG_RADAR_BRAND, 13.5, 24.0, color),
        2 => kui_ui::svg_el(ui, SVG_PALETTE_PIPE, 13.5, 24.0, color),
        3 => kui::pro_icon(ui, kui::ProIcon.Users, 13.5, color),
        _ => kui_ui::svg_el(ui, SVG_BRAIN_ORCH, 13.5, 24.0, color),
    }
}

fn render_artifact_glyph(ui: kui_ui::Ui&, kind: AgentArtifactKind, sz: f32, p: kui::ProPalette) -> kui_ui::El {
    match kind {
        Doc => kui_ui::svg_el(ui, SVG_FILE_DOC, sz, 12.0, p.blue),
        Sheet => kui_ui::svg_el(ui, SVG_FILE_SHEET, sz, 12.0, p.green),
        Folder => kui_ui::svg_el(ui, SVG_FILE_FOLDER, sz, 12.0, p.amber),
    }
}

fn render_brief_tab(st: State&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();

    // Segmented control: Brief | Assets | Activity
    let seg_labels: const u8[:][3] = [
        kui::tr(ui, "Brief", "简报"),
        kui::tr(ui, "Assets", "素材"),
        kui::tr(ui, "Activity", "动态"),
    ];
    var seg = kui_ui::div(ui).w_full().p(3.0).rounded(10.0).bg(p.chip).flex_row().items_center().gap(2.0);
    for si in 0..3 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(base, "bseg"), si);
        if ui.was_clicked(sid) { st.brief_section = si; }
        let sel = st.brief_section == si;
        var tab = kui_ui::div(ui).id_u64(sid).role(kgpui::Role.Tab).selected(sel).tab_index(0)
            .flex_1().h(26.0).rounded(7.0).cursor_pointer()
            .bg(if sel { p.card } else { kgpui::transparent_black() })
            .flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, seg_labels[si]).text_size(12.5).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap());
        if sel { tab = tab.border_1().border_color(p.line_soft); }
        seg = seg.child(tab);
    }

    var body = kui_ui::div(ui).w_full().flex_col().gap(14.0);

    if st.brief_section == 0 {
        // Product card
        let thumb_bg = if p.dark { kui_ui::rgb(0x3a3329) } else { kui_ui::rgb(0xefeada) };
        let thumb_fg = if p.dark { kui_ui::rgb(0xd9cda5) } else { kui_ui::rgb(0xb25e00) };
        let product_card = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong)
            .py_pad(9.0).px_pad(11.0).flex_row().items_center().gap(10.0)
            .child(
                kui_ui::div(ui).size(36.0).flex_none().rounded(9.0).bg(thumb_bg)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::svg_el(ui, SVG_SHIRT_THUMB, 17.0, 24.0, thumb_fg))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, "Linen Overshirt").text_size(13.0).font_medium().text_color(p.strong).truncate())
                    .child(kui_ui::text_el(ui, "$89 · 412 sold this month").text_size(11.5).text_color(p.muted).truncate())
            )
            .child(kui::pro_badge(ui, "Bestseller", kui::ProTone.Green, false));

        // Selling angle radio card
        let off_bar = if p.dark { kui_ui::rgb(0x3a3a3f) } else { kui_ui::rgb(0xd9d9d9) };
        var angle_card = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).p(4.0).flex_col().gap(2.0);
        for ai in 0..3 {
            let aid = kui_ui::eid_index(kui_ui::eid_child(base, "angle"), ai);
            if ui.was_clicked(aid) { st.selling_angle = ai; }
            let checked = st.selling_angle == ai;
            let bars_on = 3 - ai;
            var signal = kui_ui::div(ui).h(11.0).flex_none().flex_row().items_end().gap(2.0);
            let bhs: f32[3] = [5.0, 8.0, 11.0];
            for bi in 0..3 {
                signal = signal.child(kui_ui::div(ui).w(3.0).h(bhs[bi]).rounded(1.0).bg(if bi < bars_on { p.green_ink } else { off_bar }));
            }
            let radio = if checked {
                kui_ui::div(ui).size(14.0).flex_none().rounded_full().bg(p.ink)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.card))
            } else {
                kui_ui::div(ui).size(14.0).flex_none().rounded_full().border_1().border_color(p.line_strong)
            };
            angle_card = angle_card.child(
                kui_ui::div(ui).id_u64(aid).role(kgpui::Role.RadioButton).checked(checked).tab_index(0)
                    .min_h(44.0).px_pad(8.0).rounded(10.0).cursor_pointer()
                    .bg(if checked { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                    .flex_row().items_center().gap(9.0)
                    .child(radio)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, angle_label(ai)).text_size(12.5).font_medium().text_color(if checked { p.ink } else { p.text }).truncate())
                            .child(kui_ui::text_el(ui, angle_subtitle(ai)).text_size(11.5).text_color(p.faint).truncate())
                    )
                    .child(signal)
            );
        }

        // Audience pills
        let audiences: const u8[:][4] = ["Women 25–34", "Urban", "Warm climates", "Linen & natural fabrics"];
        var aud_wrap = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for i in 0..4 {
            let pid = kui_ui::eid_index(kui_ui::eid_child(base, "aud"), i);
            if ui.was_clicked(pid) { st.audience_mask = st.audience_mask ^ (1 << i); }
            let on = ((st.audience_mask >> i) & 1) == 1;
            var pill = kui_ui::div(ui).id_u64(pid).role(kgpui::Role.Button).tab_index(0)
                .px_pad(9.0).py_pad(4.0).rounded_full().border_1().border_color(if on { p.line_strong } else { p.line })
                .hover_bg(p.hover).cursor_pointer()
                .child(kui_ui::text_el(ui, audiences[i]).text_size(12.0).text_color(if on { p.text } else { p.faint }).whitespace_nowrap());
            if !on { pill = pill.opacity(0.55); }
            aud_wrap = aud_wrap.child(pill);
        }

        // Go bar ("6 ads" · "~2 min" · Generate ads)
        let ad_count = planned_ad_count(st.channels_mask);
        let gen_lbl = if st.ads_generated { kui::tr(ui, "View assets", "查看素材") } else { kui::tr(ui, "Generate ads", "生成广告") };
        let gen_btn, gen_hit = kui::pro_btn(ui, str(st.id_str, "-gen-ads"), gen_lbl, kui::ProBtnStyle.Primary, 28.0);
        if gen_hit {
            st.ads_generated = true;
            st.brief_section = 1;
        }
        let go_bar = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong)
            .py_pad(8.0).pl(10.0).pr(8.0).flex_row().flex_wrap().items_center().justify_between().gap(6.0)
            .child(
                kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                    .child(
                        kui_ui::div(ui).flex_none().px_pad(7.0).py_pad(3.0).rounded_full().border_1().border_color(p.line_strong)
                            .child(kui_ui::text_el(ui, str(ad_count, " ", kui::tr(ui, "ads", "组广告"))).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).flex_none().px_pad(7.0).py_pad(3.0).rounded_full().border_1().border_color(p.line_strong)
                            .child(kui_ui::text_el(ui, "~2 min").text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                    )
            )
            .child(gen_btn.flex_none());

        // Channels card
        let ch_names: const u8[:][3] = ["Instagram", "TikTok", "Facebook"];
        let ch_subs: const u8[:][3] = ["Feed and Story", "Story format only", "Feed and Banner"];
        let ch_svgs: const u8[:][3] = [SVG_CH_INSTAGRAM, SVG_CH_TIKTOK, SVG_CH_FACEBOOK];
        var ch_card = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).py_pad(4.0).px_pad(11.0).flex_col();
        for ci in 0..3 {
            var en = ((st.channels_mask >> ci) & 1) == 1;
            let sw_raw, tog = kui::pro_switch(ui, str(st.id_str, "-ch-sw-", ci), en, "");
            let sw = sw_raw.aria_label(ch_names[ci]).flex_none();
            if tog { st.channels_mask = st.channels_mask ^ (1 << ci); }
            var crow = kui_ui::div(ui).min_h(44.0).flex_row().items_center().gap(10.0)
                .child(kui_ui::svg_el(ui, ch_svgs[ci], 15.0, 24.0, p.muted))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, ch_names[ci]).text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, ch_subs[ci]).text_size(11.5).text_color(p.muted))
                )
                .child(sw);
            if ci > 0 { crow = crow.border_t_1().border_color(p.line_soft); }
            ch_card = ch_card.child(crow);
        }

        // Palette & Formats card
        let sw_names: const u8[:][4] = ["Sand", "Olive", "Off-white", "Ink"];
        let sw_cols: kgpui::Hsla[4] = [kui_ui::rgb(0xe7dec8), kui_ui::rgb(0xe5ad19), kui_ui::rgb(0xf5f4ee), kui_ui::rgb(0x1f1f23)];
        var sw_row = kui_ui::div(ui).flex_row().flex_wrap().gap(12.0);
        for i in 0..4 {
            sw_row = sw_row.child(
                kui_ui::div(ui).flex_col().items_center().gap(5.0)
                    .child(kui_ui::div(ui).size(20.0).rounded_full().bg(sw_cols[i]).border_1().border_color(p.line_strong))
                    .child(kui_ui::text_el(ui, sw_names[i]).text_size(11.0).text_color(p.muted))
            );
        }
        let palette_card = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).p(11.0).flex_col().gap(14.0)
            .child(
                kui_ui::div(ui).flex_col().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Palette", "配色")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(sw_row)
            )
            .child(
                kui_ui::div(ui).flex_col().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Formats", "版式规格")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(
                        kui_ui::div(ui).flex_row().items_end().gap(16.0)
                            .child(kui_ui::div(ui).flex_col().items_center().gap(5.0).child(kui_ui::div(ui).w(20.0).h(20.0).rounded(4.0).border_1().border_color(p.faint)).child(kui_ui::text_el(ui, "Feed").text_size(11.0).text_color(p.muted)))
                            .child(kui_ui::div(ui).flex_col().items_center().gap(5.0).child(kui_ui::div(ui).w(14.0).h(24.0).rounded(4.0).border_1().border_color(p.faint)).child(kui_ui::text_el(ui, "Story").text_size(11.0).text_color(p.muted)))
                            .child(kui_ui::div(ui).flex_col().items_center().gap(5.0).child(kui_ui::div(ui).w(28.0).h(16.0).rounded(4.0).border_1().border_color(p.faint)).child(kui_ui::text_el(ui, "Banner").text_size(11.0).text_color(p.muted)))
                    )
            );

        // Details card
        let details_card = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).p(11.0).flex_col().gap(9.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::div(ui).flex_row().items_center().gap(7.0).child(kui::pro_icon(ui, kui::ProIcon.Calendar, 13.5, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Launch window", "投放周期")).text_size(12.0).text_color(p.muted)))
                    .child(kui_ui::text_el(ui, "May 12 – Jun 9").text_size(12.0).font_medium().text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::div(ui).flex_row().items_center().gap(7.0).child(kui::pro_icon(ui, kui::ProIcon.Coins, 13.5, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Daily budget", "日预算")).text_size(12.0).text_color(p.muted)))
                    .child(kui_ui::text_el(ui, "$450 / day").text_size(12.0).font_medium().text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::div(ui).flex_row().items_center().gap(7.0).child(kui_ui::svg_el(ui, SVG_MAP_PIN, 13.5, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Markets", "目标市场")).text_size(12.0).text_color(p.muted)))
                    .child(kui_ui::text_el(ui, "US, UK, AU").text_size(12.0).font_medium().text_color(p.ink))
            );

        body = body
            .child(product_card)
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Selling angle", "核心卖点切入角")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(angle_card)
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Audience", "目标用户")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).p(10.0).child(aud_wrap))
            )
            .child(go_bar)
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Channels", "投放渠道")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(ch_card)
            )
            .child(palette_card)
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Details", "投放详情")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(details_card)
            );
    } else if st.brief_section == 1 {
        // Assets grid reacting to SellingAngle
        let h0 = match st.selling_angle { 1 => "Zero itch. Pure airflow above 80°F.", 2 => "412 sold this month · 4.9★ rated.", _ => "The first warm evening, dressed." };
        let h1 = match st.selling_angle { 1 => "Ditch heavy twill for washed linen.", 2 => "\"The only summer layer I pack.\"", _ => "Airy 170 gsm linen that catches the breeze." };
        let h2 = match st.selling_angle { 1 => "Stays cool on the commute.", 2 => "Back in Sand & Olive — #1 bestseller.", _ => "Unbuttoned at 7 PM — Linen Overshirt." };
        let h3 = match st.selling_angle { 1 => "Pre-washed weave, soft from day one.", 2 => "Verified summer staple across 400+ orders.", _ => "Cut relaxed for golden-hour layering." };
        let heads: const u8[:][4] = [h0, h1, h2, h3];
        let chs: const u8[:][4] = ["IG Feed", "TikTok", "IG Story", "Feed"];
        let rats: const u8[:][4] = ["1:1", "9:16", "9:16", "4:5"];
        let bgs: kgpui::Hsla[4] = [kui_ui::rgb(0xe7dec8), kui_ui::rgb(0x2c2820), kui_ui::rgb(0xdccaa5), kui_ui::rgb(0x3b3526)];
        let fgs: kgpui::Hsla[4] = [kui_ui::rgb(0x1e1b16), kui_ui::rgb(0xf5f0e2), kui_ui::rgb(0x1c1914), kui_ui::rgb(0xf2ebd9)];
        for ri in 0..2 {
            var row = kui_ui::div(ui).w_full().flex_row().gap(9.0);
            for ci in 0..2 {
                let idx = ri * 2 + ci;
                row = row.child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(5.0)
                        .child(
                            kui_ui::div(ui).h(108.0).p(10.0).rounded(11.0).bg(bgs[idx]).border_1().border_color(p.line)
                                .flex_col().justify_between()
                                .child(kui_ui::text_el(ui, heads[idx]).text_size(12.5).font_medium().text_color(fgs[idx]))
                                .child(kui_ui::text_el(ui, "Acme · $89").text_size(10.5).text_color(fgs[idx].opacity(0.7)))
                        )
                        .child(
                            kui_ui::div(ui).flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, chs[idx]).text_size(11.5).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, rats[idx]).text_size(11.0).text_color(p.muted))
                        )
                );
            }
            body = body.child(row);
        }
    } else {
        // Activity timeline
        let ev_icons: kui::ProIcon[4] = [kui::ProIcon.Megaphone, kui::ProIcon.Sparkles, kui::ProIcon.Users, kui::ProIcon.Database];
        let ev_txts: const u8[:][4] = [
            "Campaign manager drafted brief from Linen Overshirt",
            "Creative direction aligned Sand & Olive swatches",
            "Audience research matched warm-climate segment",
            "Shopify sync imported 412 orders for Q3 launch",
        ];
        let ev_when: const u8[:][4] = ["Just now", "1m ago", "2m ago", "3m ago"];
        var card = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).p(12.0).flex_col().gap(12.0);
        for ei in 0..4 {
            card = card.child(
                kui_ui::div(ui).flex_row().items_start().gap(10.0)
                    .child(
                        kui_ui::div(ui).size(26.0).flex_none().rounded_full().border_1().border_color(p.line_strong)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, ev_icons[ei], 12.5, p.muted))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, ev_txts[ei]).text_size(12.0).text_color(p.ink))
                            .child(kui_ui::text_el(ui, ev_when[ei]).text_size(11.0).text_color(p.faint))
                    )
            );
        }
        body = body.child(card);
    }

    kui_ui::div(ui).w_full().p(12.0).flex_col().gap(14.0).child(seg).child(body)
}

fn render_inspector_panel(st: State&, ui: kui_ui::Ui&, base: u64, panel_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let tab_labels: const u8[:][4] = ["Summer launch", "brand-guide.md", "launch-budget.csv", "product-photos"];

    // Tab strip
    var strip = kui_ui::div(ui).w_full().px_pad(8.0).py_pad(6.0).border_b_1().border_color(p.line_soft)
        .flex_row().items_center().flex_wrap().gap(4.0);
    for ti in 0..4 {
        let tid = kui_ui::eid_index(kui_ui::eid_child(base, "ptab"), ti);
        if ui.was_clicked(tid) { st.active_work_tab = ti; }
        let sel = st.active_work_tab == ti;
        strip = strip.child(
            kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Tab).selected(sel).tab_index(0)
                .h(25.0).px_pad(7.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, tab_labels[ti]).text_size(11.5).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap())
        );
    }

    var content = kui_ui::div(ui).w_full();
    if st.active_work_tab == 0 {
        content = render_brief_tab(st, ui, base);
    } else if st.active_work_tab == 1 {
        // brand-guide.md
        let checks: const u8[:][3] = [
            "Lead with tactile coolness & natural drape",
            "Keep headlines <= 7 words in sentence case",
            "Pair Sand (#E7DEC8) backgrounds with Ink typography",
        ];
        var chk_list = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        for ci in 0..3 {
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "doc-chk"), ci);
            if ui.was_clicked(cid) { st.doc_checks = st.doc_checks ^ (1 << ci); }
            let done = ((st.doc_checks >> ci) & 1) == 1;
            var box = kui_ui::div(ui).size(14.0).flex_none().rounded(4.0).border_1()
                .border_color(if done { p.ink } else { p.line_strong })
                .bg(if done { p.ink } else { p.card })
                .flex_row().items_center().justify_center();
            if done { box = box.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.card)); }
            chk_list = chk_list.child(
                kui_ui::div(ui).id_u64(cid).role(kgpui::Role.CheckBox).checked(done).tab_index(0)
                    .py_pad(3.0).px_pad(4.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(box)
                    .child(kui_ui::text_el(ui, checks[ci]).text_size(12.0).text_color(if done { p.muted } else { p.ink }))
            );
        }
        content = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(12.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(p.chip).flex_row().items_center().justify_center().child(render_artifact_glyph(ui, AgentArtifactKind.Doc, 13.0, p)))
                    .child(
                        kui_ui::div(ui).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, "brand-guide.md").text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "Brand assets · Updated 12m ago").text_size(11.5).text_color(p.muted))
                    )
            )
            .child(
                kui_ui::div(ui).pt(10.0).border_t_1().border_color(p.line_soft).flex_col().gap(10.0)
                    .child(kui_ui::text_el(ui, "Summer Linen — Voice & Palette").text_size(14.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, "Write like a friend recommending one well-made piece before a weekend trip. Avoid urgency countdowns or exclamation marks.").text_size(12.0).line_height(18.5).text_color(p.text))
                    .child(chk_list)
            );
    } else if st.active_work_tab == 2 {
        // launch-budget.csv
        let cells: const u8[:][16] = [
            "Instagram", "$210", "52%", "3.4x",
            "TikTok", "$150", "33%", "3.1x",
            "Facebook", "$90", "15%", "2.6x",
            "Total", "$450", "100%", "3.2x",
        ];
        let col_letters: const u8[:][4] = ["A", "B", "C", "D"];
        let cbase = kui_ui::eid_child(base, "bcell");
        for ri in 0..4 {
            for ci in 0..4 {
                if ui.was_clicked(kui_ui::eid_index(cbase, ri * 4 + ci)) {
                    st.budget_r = ri;
                    st.budget_c = ci;
                }
            }
        }
        let ref_str = str(col_letters[st.budget_c & 3], st.budget_r + 2);
        let val_str = cells[(st.budget_r & 3) * 4 + (st.budget_c & 3)];

        var table = kui_ui::div(ui).w_full().rounded(8.0).border_1().border_color(p.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).h(26.0).bg(p.chip).px_pad(8.0).flex_row().items_center()
                    .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Channel").text_size(11.0).font_medium().text_color(p.muted)))
                    .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Daily").text_size(11.0).font_medium().text_color(p.muted)))
                    .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Share").text_size(11.0).font_medium().text_color(p.muted)))
                    .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "ROAS").text_size(11.0).font_medium().text_color(p.muted)))
            );
        for ri in 0..4 {
            var trow = kui_ui::div(ui).h(28.0).border_t_1().border_color(p.line_soft).flex_row().items_center();
            for ci in 0..4 {
                let is_sel = st.budget_r == ri && st.budget_c == ci;
                var cell = kui_ui::div(ui).id_u64(kui_ui::eid_index(cbase, ri * 4 + ci)).role(kgpui::Role.Button).tab_index(0)
                    .flex_1().h_full().px_pad(8.0).cursor_pointer().flex_row().items_center()
                    .child(kui_ui::text_el(ui, cells[ri * 4 + ci]).text_size(11.5).text_color(p.ink).truncate());
                if is_sel { cell = cell.bg(p.accent_soft).border_1().border_color(p.blue); }
                trow = trow.child(cell);
            }
            table = table.child(trow);
        }

        content = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(12.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(p.chip).flex_row().items_center().justify_center().child(render_artifact_glyph(ui, AgentArtifactKind.Sheet, 13.0, p)))
                    .child(
                        kui_ui::div(ui).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, "launch-budget.csv").text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "Q3 Campaign · Just now").text_size(11.5).text_color(p.muted))
                    )
            )
            .child(
                kui_ui::div(ui).h(28.0).rounded(6.0).border_1().border_color(p.line_strong).flex_row().items_center()
                    .child(kui_ui::div(ui).w(44.0).h_full().border_r_1().border_color(p.line_strong).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, ref_str).text_size(11.5).font_mono().text_color(p.ink)))
                    .child(kui_ui::div(ui).w(24.0).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, "fx").text_size(11.5).text_color(p.faint)))
                    .child(kui_ui::div(ui).px_pad(6.0).child(kui_ui::text_el(ui, val_str).text_size(12.0).text_color(p.ink)))
            )
            .child(table);
    } else {
        // product-photos
        let fnames: const u8[:][4] = ["overshirt-sand-front.jpg", "overshirt-olive-detail.jpg", "collar-weave-macro.png", "lookbook-warm-evening.jpg"];
        let fsizes: const u8[:][4] = ["4.2 MB", "3.8 MB", "5.1 MB", "3.4 MB"];
        let fmods: const u8[:][4] = ["Today", "Today", "Yesterday", "May 4"];
        let ql_btn, ql_hit = kui::pro_btn_icon(ui, str(st.id_str, "-ql-btn"), kui::ProIcon.Eye, kui::tr(ui, "Quick Look", "快速预览"), kui::ProBtnStyle.Secondary, 26.0);
        if ql_hit { st.quick_look_open = !st.quick_look_open; }

        let sel = st.folder_selected & 3;
        var flist = kui_ui::div(ui).w_full().rounded(8.0).border_1().border_color(p.line).overflow_hidden().flex_col();
        for fi in 0..4 {
            let rid = kui_ui::eid_index(kui_ui::eid_child(base, "fd-row"), fi);
            if ui.was_clicked(rid) { st.folder_selected = fi; }
            let is_sel = fi == sel;
            var r = kui_ui::div(ui).id_u64(rid).role(kgpui::Role.Button).tab_index(0)
                .h(32.0).px_pad(9.0).cursor_pointer()
                .bg(if is_sel { p.accent_soft } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().gap(7.0)
                .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.pink))
                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, fnames[fi]).text_size(12.0).text_color(p.ink).truncate()))
                .child(kui_ui::text_el(ui, str(fsizes[fi], " · ", fmods[fi])).text_size(11.0).text_color(p.muted).whitespace_nowrap());
            if fi > 0 { r = r.border_t_1().border_color(p.line_soft); }
            flist = flist.child(r);
        }

        var col = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(12.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(9.0)
                            .child(kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(p.chip).flex_row().items_center().justify_center().child(render_artifact_glyph(ui, AgentArtifactKind.Folder, 13.0, p)))
                            .child(
                                kui_ui::div(ui).flex_col().gap(1.0)
                                    .child(kui_ui::text_el(ui, "product-photos").text_size(13.0).font_medium().text_color(p.ink))
                                    .child(kui_ui::text_el(ui, "4 items · 16.5 MB").text_size(11.0).text_color(p.muted))
                            )
                    )
                    .child(ql_btn)
            );
        if st.quick_look_open {
            col = col.child(
                kui_ui::div(ui).w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).p(10.0).flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).h(88.0).rounded(8.0).bg(kui_ui::rgb(0xe7dec8)).flex_row().items_center().justify_center()
                            .child(kui_ui::svg_el(ui, SVG_SHIRT_THUMB, 32.0, 24.0, kui_ui::rgb(0x4a3d28)))
                    )
                    .child(
                        kui_ui::div(ui).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, fnames[sel]).text_size(11.5).text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, fsizes[sel]).text_size(11.0).text_color(p.muted))
                    )
            );
        }
        content = col.child(flist);
    }

    kui_ui::div(ui)
        .w(panel_w).h_full().flex_none().border_l_1().border_color(p.line).bg(p.subtle)
        .flex_col().overflow_hidden()
        .child(strip)
        .child(kui_ui::div(ui).flex_1().min_h_0().w_full().overflow_y_scroll().child(content))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_id = kui_ui::eid_child(base, "ac-draft");
    let extra_msg_id = kui_ui::eid_child(base, "ac-extra");

    let compact = ui.viewport_w < 860.0;
    let panel_w: f32 = if compact { 268.0 } else { 326.0 };

    // Top bar interactions
    let tog_panel_id = kui_ui::eid_child(base, "tog-work-area");
    if ui.was_clicked(tog_panel_id) { st.panel_open = !st.panel_open; }

    // Worked toggle & sub-agents & artifacts & feedback
    let worked_id = kui_ui::eid_child(base, "worked-0");
    if ui.was_clicked(worked_id) { st.reasoning_open = !st.reasoning_open; }
    for wi in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(base, "worker"), wi)) {
            st.active_worker = wi;
            st.panel_open = true;
        }
    }
    for ai in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(base, "msg-art"), ai)) {
            st.active_work_tab = ai + 1;
            st.panel_open = true;
        }
    }
    let copy_id = kui_ui::eid_child(base, "act-copy");
    let regen_id = kui_ui::eid_child(base, "act-regen");
    let up_id = kui_ui::eid_child(base, "act-up");
    let down_id = kui_ui::eid_child(base, "act-down");
    if ui.was_clicked(copy_id) { st.copied = !st.copied; }
    if ui.was_clicked(regen_id) { st.reasoning_open = false; }
    if ui.was_clicked(up_id) { st.feedback = if st.feedback == 1 { 0 } else { 1 }; }
    if ui.was_clicked(down_id) { st.feedback = if st.feedback == 2 { 0 } else { 2 }; }

    // Top bar
    let top_bar = kui_ui::div(ui)
        .h(44.0).flex_none().px_pad(16.0).border_b_1().border_color(p.line_soft)
        .flex_row().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0)
                .child(kui::pro_icon(ui, kui::ProIcon.NewChat, 14.0, p.muted).flex_none())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Home", "首页")).text_size(12.5).text_color(p.muted).flex_none().whitespace_nowrap())
                .child(kui_ui::text_el(ui, "/").text_size(12.5).text_color(p.faint).flex_none().whitespace_nowrap())
                .child(kui_ui::text_el(ui, "Generate on-brand creative").flex_1().min_w_0().text_size(13.0).font_medium().text_color(p.ink).truncate())
        )
        .child(
            kui_ui::div(ui).id_u64(tog_panel_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if st.panel_open { p.select } else { kgpui::transparent_black() }).border_1().border_color(p.line).hover_bg(p.hover)
                .flex_row().items_center().gap(5.0).flex_none()
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 13.0, if st.panel_open { p.ink } else { p.muted }))
                .child(kui_ui::text_el(ui, "Summer launch").text_size(11.5).font_medium().text_color(if st.panel_open { p.ink } else { p.muted }).whitespace_nowrap())
        );

    // Reasoning steps
    var worked_box = kui_ui::div(ui).w_full().flex_col().items_start().gap(4.0)
        .child(
            kui_ui::div(ui).id_u64(worked_id).role(kgpui::Role.Button).expanded(st.reasoning_open).tab_index(0)
                .h(28.0).px_pad(6.0).ml(-6.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(render_blue_pixel_mark(ui, p))
                .child(kui_ui::text_el(ui, "Worked for 3m 38s").text_size(12.0).font_medium().text_color(p.ink))
                .child(kui::pro_icon(ui, if st.reasoning_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.faint))
        );
    if st.reasoning_open {
        let step_lbls: const u8[:][4] = [
            "Synced Shopify catalog · 412 orders this month",
            "Ranked Linen Overshirt ($89) as provisional #1 bestseller",
            "Extracted Sand / Olive palette & voice rules from brand-guide.md",
            "Prepared 3 selling angles and channel aspect specs",
        ];
        let step_durs: const u8[:][4] = ["48s", "32s", "1m 14s", "1m 04s"];
        var slist = kui_ui::div(ui).ml(7.0).pl(12.0).border_l_1().border_color(p.line).flex_col().gap(4.0).w_full();
        for si in 0..4 {
            slist = slist.child(
                kui_ui::div(ui).min_h(22.0).w_full().flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green))
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, step_lbls[si]).text_size(12.0).text_color(p.text).truncate()))
                    .child(kui_ui::text_el(ui, step_durs[si]).text_size(11.0).text_color(p.faint).whitespace_nowrap())
            );
        }
        worked_box = worked_box.child(slist);
    }

    // Sub-agent worker pills
    let worker_names: const u8[:][5] = ["Campaign manager", "Brand research", "Creative pipeline", "Audience research", "Creative direction"];
    var worker_pills = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
    for wi in 0..5 {
        let is_act = st.active_worker == wi;
        var pill = kui_ui::div(ui).id_u64(kui_ui::eid_index(kui_ui::eid_child(base, "worker"), wi))
            .role(kgpui::Role.Button).tab_index(0)
            .h(28.0).pl(9.0).pr(11.0).rounded_full().cursor_pointer()
            .bg(if is_act { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
            .flex_row().items_center().gap(6.0)
            .child(render_worker_glyph(ui, wi, if is_act { p.ink } else { p.muted }))
            .child(kui_ui::text_el(ui, worker_names[wi]).text_size(12.0).text_color(if is_act { p.ink } else { p.text }).whitespace_nowrap());
        if !is_act { pill = pill.border_1().border_color(p.line_strong); }
        worker_pills = worker_pills.child(pill);
    }

    // Artifact chips
    let art_names: const u8[:][3] = ["brand-guide.md", "launch-budget.csv", "product-photos"];
    let art_kinds: AgentArtifactKind[3] = [AgentArtifactKind.Doc, AgentArtifactKind.Sheet, AgentArtifactKind.Folder];
    var art_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
    for ai in 0..3 {
        art_row = art_row.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(kui_ui::eid_child(base, "msg-art"), ai))
                .role(kgpui::Role.Button).tab_index(0)
                .h(26.0).pl(7.0).pr(9.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).cursor_pointer()
                .flex_row().items_center().gap(6.0)
                .child(render_artifact_glyph(ui, art_kinds[ai], 12.0, p))
                .child(kui_ui::text_el(ui, art_names[ai]).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        );
    }

    // Feedback action bar
    let act_bar = kui_ui::div(ui).flex_row().items_center().gap(2.0)
        .child(
            kui_ui::div(ui).id_u64(copy_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Copy response", "复制回复")).tab_index(0)
                .size(26.0).rounded(7.0).bg(if st.copied { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, if st.copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 13.5, if st.copied { p.ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui).id_u64(regen_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Regenerate response", "重新生成")).tab_index(0)
                .size(26.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 13.5, p.muted))
        )
        .child(
            kui_ui::div(ui).id_u64(up_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Helpful response", "有帮助")).tab_index(0)
                .size(26.0).rounded(7.0).bg(if st.feedback == 1 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::svg_el(ui, SVG_THUMB_UP, 13.5, 24.0, if st.feedback == 1 { p.green_ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui).id_u64(down_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Unhelpful response", "无帮助")).tab_index(0)
                .size(26.0).rounded(7.0).bg(if st.feedback == 2 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::svg_el(ui, SVG_THUMB_DOWN, 13.5, 24.0, if st.feedback == 2 { p.red_ink } else { p.muted }))
        );

    var thread = kui_ui::div(ui).w_full().max_w(640.0).flex_col().gap(18.0)
        // User bubble reflects selected SellingAngle
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(
                    kui_ui::div(ui).px_pad(14.0).py_pad(8.0).rounded(12.0).bg(p.chip)
                        .child(kui_ui::text_el(ui, angle_label(st.selling_angle)).text_size(13.5).text_color(p.ink))
                )
        )
        // Main assistant turn
        .child(
            kui_ui::div(ui).w_full().flex_col().items_start().gap(12.0)
                .child(kui_ui::text_el(ui, "I'll pull your bestseller first, then line up the creative generation.").text_size(13.5).line_height(21.0).text_color(p.ink))
                .child(worked_box)
                .child(kui_ui::text_el(ui, "Your bestseller is the Linen Overshirt (the only product synced so far – Shopify is still importing, so treat that ranking as provisional).").text_size(13.5).line_height(21.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, "Before I brief and generate the ads, I need one thing I can't infer, because it drives the whole copy structure: how should we sell this shirt?").text_size(13.5).line_height(21.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agents working", "协作中的智能体")).text_size(12.0).text_color(p.muted))
                .child(worker_pills)
                .child(art_row)
                .child(act_bar)
        );

    if st.extra_sent {
        let user_extra = ui.read_text_state(extra_msg_id, "Focus the Story hook on breathable linen for warm summer evenings");
        let ad_cnt = max(3, planned_ad_count(st.channels_mask));
        thread = thread
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end()
                    .child(kui_ui::div(ui).max_w(440.0).px_pad(14.0).py_pad(8.0).rounded(12.0).bg(p.chip).child(kui_ui::text_el(ui, user_extra).text_size(13.5).text_color(p.ink)))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(8.0)
                    .child(kui_ui::text_el(ui, str("Updated the ", angle_label(st.selling_angle), " brief for Linen Overshirt using ", model_name(st.active_model), " routing.")).text_size(13.5).line_height(21.0).text_color(p.ink))
                    .child(kui_ui::text_el(ui, str(ad_cnt, " ad creatives are queued across the enabled channels — review Brief or click Generate ads when ready.")).text_size(13.5).line_height(21.0).text_color(p.ink))
            );
    }

    // Composer
    let ph = kui::tr(ui, "Ask anything or @ to add context", "输入问题，或输入 @ 添加上下文");
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-ed"), kui::InputMode.InlineSingle, ph);
    ed.set_text(draft_buf);
    let ev = ed.handle_input(ui);
    if ev == kui::EditEvent.Changed {
        ui.write_text_state(draft_id, ed.text_value());
    } else if ev == kui::EditEvent.Submitted {
        let txt = ed.text_value();
        if txt.len > 0 || st.attach_mask != 0 {
            ui.write_text_state(extra_msg_id, if txt.len > 0 { txt } else { "Attached workspace file" });
            ui.write_text_state(draft_id, "");
            st.extra_sent = true;
            st.composer_menu = 0;
            ed.set_text("");
        }
    }
    let cur_draft = ed.text_value();
    let can_send = cur_draft.len > 0 || st.attach_mask != 0;

    let add_btn_id = kui_ui::eid_child(base, "cmp-plus");
    let appr_btn_id = kui_ui::eid_child(base, "cmp-approval");
    let mdl_btn_id = kui_ui::eid_child(base, "cmp-model");
    let mic_btn_id = kui_ui::eid_child(base, "cmp-mic");
    let send_btn_id = kui_ui::eid_child(base, "cmp-send");
    let v_cancel_id = kui_ui::eid_child(base, "voice-cancel");
    let v_commit_id = kui_ui::eid_child(base, "voice-commit");

    if ui.was_clicked(add_btn_id) { st.composer_menu = if st.composer_menu == 1 { 0 } else { 1 }; }
    if ui.was_clicked(appr_btn_id) { st.composer_menu = if st.composer_menu == 2 { 0 } else { 2 }; }
    if ui.was_clicked(mdl_btn_id) { st.composer_menu = if st.composer_menu == 3 { 0 } else { 3 }; }
    if ui.was_clicked(mic_btn_id) { st.dictating = true; st.composer_menu = 0; }
    if ui.was_clicked(v_cancel_id) { st.dictating = false; }
    if ui.was_clicked(v_commit_id) {
        st.dictating = false;
        ui.write_text_state(draft_id, "Focus the Story hook on breathable linen for warm summer evenings");
    }
    if ui.was_clicked(send_btn_id) && can_send {
        ui.write_text_state(extra_msg_id, if cur_draft.len > 0 { cur_draft } else { "Attached workspace file" });
        ui.write_text_state(draft_id, "");
        st.extra_sent = true;
        st.composer_menu = 0;
    }

    var comp_wrap = kui_ui::div(ui).w_full().max_w(640.0).flex_col().gap(7.0)
        // Route line: Orchestrator · Routes each request
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                .child(
                    kui_ui::div(ui).size(20.0).flex_none().rounded_full().bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, SVG_BRAIN_ORCH, 11.5, 24.0, p.ink))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "Orchestrator", "编排器")).text_size(12.5).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Routes each request", "按需路由每条请求")).text_size(12.0).text_color(p.muted))
        );

    // Popover menu above composer
    if st.composer_menu == 1 {
        let add_lbls: const u8[:][3] = ["Attach brand-guide.md", "Attach launch-budget.csv", "Upload product photo"];
        let add_ics: kui::ProIcon[3] = [kui::ProIcon.Paperclip, kui::ProIcon.ClipboardDoc, kui::ProIcon.Upload];
        var pop = kui_ui::div(ui).w(236.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).text_size(11.5).text_color(p.faint)));
        for i in 0..3 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "add-item"), i);
            if ui.was_clicked(oid) { st.attach_mask = st.attach_mask | (1 << i); st.composer_menu = 0; }
            pop = pop.child(
                kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, add_ics[i], 13.5, p.muted))
                    .child(kui_ui::text_el(ui, add_lbls[i]).text_size(12.5).text_color(p.ink))
            );
        }
        comp_wrap = comp_wrap.child(pop);
    } else if st.composer_menu == 2 {
        var pop = kui_ui::div(ui).w(244.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "操作审批策略")).text_size(11.5).text_color(p.faint)));
        for i in 0..3 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "appr-opt"), i);
            if ui.was_clicked(oid) { st.approval_mode = i; st.composer_menu = 0; }
            let sel = st.approval_mode == i;
            var r = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(8.0).rounded(7.0).bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, approval_label(ui, i)).text_size(12.5).text_color(p.ink));
            if sel { r = r.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            pop = pop.child(r);
        }
        comp_wrap = comp_wrap.child(pop);
    } else if st.composer_menu == 3 {
        var pop = kui_ui::div(ui).w(250.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "Select a model", "选择模型")).text_size(11.5).text_color(p.faint)));
        for i in 0..4 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "mdl-opt"), i);
            if ui.was_clicked(oid) { st.active_model = i; st.composer_menu = 0; }
            let sel = st.active_model == i;
            var r = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .py_pad(6.0).px_pad(8.0).rounded(7.0).bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, model_name(i)).text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, model_desc(i)).text_size(11.0).text_color(p.muted))
                );
            if sel { r = r.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            pop = pop.child(r);
        }
        comp_wrap = comp_wrap.child(kui_ui::div(ui).w_full().flex_row().justify_end().child(pop));
    }

    let focused = ui.is_focused(ed.id);
    let disp_txt = if cur_draft.len > 0 { cur_draft } else { ph };
    var ed_box = kui_ui::div(ui).id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(ph).tab_index(0)
        .w_full().min_h(34.0).px_pad(4.0).cursor_text().flex_row().items_center()
        .child(kui_ui::text_el(ui, disp_txt).text_size(13.0).text_color(if cur_draft.len > 0 { p.ink } else { p.faint }));
    if focused { ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).bg(p.primary)); }

    var appr_btn = kui_ui::div(ui).id_u64(appr_btn_id).role(kgpui::Role.Button).tab_index(0)
        .h(26.0).px_pad(7.0).rounded(7.0).bg(if st.composer_menu == 2 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().gap(5.0)
        .child(kui_ui::svg_el(ui, SVG_HAND_APPROVAL, 14.0, 68.155, p.muted));
    if !compact {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, approval_label(ui, st.approval_mode)).text_size(12.0).text_color(p.muted).whitespace_nowrap());
    }

    var right_tools = kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none();
    if st.dictating {
        right_tools = right_tools
            .child(kui_ui::div(ui).id_u64(v_cancel_id).role(kgpui::Role.Button).tab_index(0).size(26.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.ink)))
            .child(kui_ui::div(ui).id_u64(v_commit_id).role(kgpui::Role.Button).tab_index(0).size(26.0).rounded(7.0).bg(p.primary).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.on_primary)));
    } else {
        right_tools = right_tools
            .child(
                kui_ui::div(ui).id_u64(mdl_btn_id).role(kgpui::Role.Button).tab_index(0)
                    .h(26.0).pl(7.0).pr(5.0).rounded(7.0).bg(if st.composer_menu == 3 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, model_name(st.active_model)).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted))
            )
            .child(
                kui_ui::div(ui).id_u64(mic_btn_id).role(kgpui::Role.Button).tab_index(0)
                    .size(26.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Mic, 14.0, p.muted))
            )
            .child(
                kui_ui::div(ui).id_u64(send_btn_id).role(kgpui::Role.Button).tab_index(0)
                    .size(26.0).rounded(7.0).bg(if can_send { p.primary } else { p.chip }).when(can_send) { it.cursor_pointer() }
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.5, if can_send { p.on_primary } else { p.faint }))
            );
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };
    let composer_card = kui_ui::div(ui).w_full().rounded(14.0).bg(card_bg).border_1().border_color(p.line)
        .pt(10.0).px_pad(10.0).pb(8.0).flex_col().gap(10.0)
        .child(ed_box)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(
                            kui_ui::div(ui).id_u64(add_btn_id).role(kgpui::Role.Button).tab_index(0)
                                .size(26.0).rounded(7.0).bg(if st.composer_menu == 1 { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
                        )
                        .child(appr_btn)
                )
                .child(right_tools)
        );
    comp_wrap = comp_wrap.child(composer_card);

    let chat_col = kui_ui::div(ui).flex_1().min_w_0().h_full().bg(p.panel).flex_col().overflow_hidden()
        .child(top_bar)
        .child(
            kui_ui::div(ui).flex_1().min_h_0().w_full().overflow_y_scroll()
                .px_pad(if compact { 14.0 } else { 24.0 }).py_pad(16.0)
                .flex_col().items_center()
                .child(thread)
        )
        .child(
            kui_ui::div(ui).w_full().flex_none().px_pad(if compact { 12.0 } else { 24.0 }).pb(12.0).pt(6.0)
                .flex_row().justify_center()
                .child(comp_wrap)
        );

    var split = kui_ui::div(ui).size_full().flex_row().overflow_hidden().child(chat_col);
    if st.panel_open {
        split = split.child(render_inspector_panel(st, ui, base, panel_w));
    }

    let navs: kui::ShellNavItem[10] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "q3-messaging", label: "Q3 launch messaging", icon: kui::ProIcon.Pin, badge: "" },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "ad-hooks", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, badge: "1" },
        kui::ShellNavItem { id: "q3-budget", label: "Q3 budget split by channel", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "generate-creative", label: "Generate on-brand creative", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "onboarding-email", label: "Onboarding email draft", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "august-calendar", label: "August content calendar", icon: kui::ProIcon.Thread, badge: "" },
    ];
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, split, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:agent-chat:s1");
    let sid2 = kui_ui::eid_hash("demo:agent-chat:s2");
    let sid3 = kui_ui::eid_hash("demo:agent-chat:s3");
    var st = new("agent-chat");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.active_nav = v1 & 15;
            st.active_worker = (v1 >> 4) & 7;
            st.feedback = (v1 >> 7) & 3;
            st.composer_menu = (v1 >> 9) & 3;
            st.active_model = (v1 >> 11) & 3;
            st.approval_mode = (v1 >> 13) & 3;
            st.attach_mask = (v1 >> 15) & 7;
            st.sidebar_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            let v2 = r2.int_val;
            st.brief_section = v2 & 3;
            st.selling_angle = (v2 >> 2) & 3;
            st.audience_mask = (v2 >> 4) & 15;
            st.channels_mask = (v2 >> 8) & 7;
            st.active_work_tab = (v2 >> 11) & 3;
            st.doc_checks = (v2 >> 13) & 7;
            st.budget_r = (v2 >> 16) & 3;
            st.budget_c = (v2 >> 18) & 3;
            st.folder_selected = (v2 >> 20) & 3;
            st.panel_open = !r2.bool_val;
        }
    }
    {
        let r3 .= ui.state_of(sid3);
        if r3.initialized {
            let f = r3.int_val;
            st.reasoning_open = (f & 1) == 1;
            st.copied = ((f >> 1) & 1) == 1;
            st.dictating = ((f >> 2) & 1) == 1;
            st.ads_generated = ((f >> 3) & 1) == 1;
            st.quick_look_open = ((f >> 4) & 1) == 1;
            st.extra_sent = ((f >> 5) & 1) == 1;
        }
    }
    let el = st.render(ui);
    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        w1.int_val = (st.active_nav & 15)
            | ((st.active_worker & 7) << 4)
            | ((st.feedback & 3) << 7)
            | ((st.composer_menu & 3) << 9)
            | ((st.active_model & 3) << 11)
            | ((st.approval_mode & 3) << 13)
            | ((st.attach_mask & 7) << 15);
        w1.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = (st.brief_section & 3)
            | ((st.selling_angle & 3) << 2)
            | ((st.audience_mask & 15) << 4)
            | ((st.channels_mask & 7) << 8)
            | ((st.active_work_tab & 3) << 11)
            | ((st.doc_checks & 7) << 13)
            | ((st.budget_r & 3) << 16)
            | ((st.budget_c & 3) << 18)
            | ((st.folder_selected & 3) << 20);
        w2.bool_val = !st.panel_open;
    }
    {
        let w3 .= ui.state_of(sid3);
        w3.initialized = true;
        w3.int_val = (if st.reasoning_open { 1 } else { 0 })
            | ((if st.copied { 1 } else { 0 }) << 1)
            | ((if st.dictating { 1 } else { 0 }) << 2)
            | ((if st.ads_generated { 1 } else { 0 }) << 3)
            | ((if st.quick_look_open { 1 } else { 0 }) << 4)
            | ((if st.extra_sent { 1 } else { 0 }) << 5);
    }
    el
}
