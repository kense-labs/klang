// AssistantHome — AI assistant start screen with greeting, tool composer, connected apps,
// and seven quick-action starter prompts that transition into an active conversation thread.
// Faithful pure-K source-to-source port of KUI registry/src/components/assistant_home.rs.

namespace kui_assistant_home;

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

let HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let SHIELD_ALERT_SVG: const u8[:] = "<path d=\"M33.2482 22.1795V33.27\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M33.5966 43.67H33.2501M33.9432 43.67C33.9432 44.0529 33.633 44.3631 33.2501 44.3631C32.8672 44.3631 32.5569 44.0529 32.5569 43.67C32.5569 43.2871 32.8672 42.9768 33.2501 42.9768C33.633 42.9768 33.9432 43.2871 33.9432 43.67Z\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M58.202 31.0087V22.9595C58.202 18.4124 58.202 16.1389 57.0816 14.6555C55.9612 13.1722 53.4278 12.452 48.3612 11.0118C44.8995 10.0278 41.848 8.84228 39.41 7.76002C36.0859 6.28445 34.4237 5.54666 33.2484 5.54666C32.0728 5.54666 30.4109 6.28445 27.0868 7.76002C24.6487 8.84228 21.5973 10.0278 18.1357 11.0118C13.069 12.452 10.5356 13.1722 9.4152 14.6555C8.29475 16.1389 8.29475 18.4124 8.29475 22.9595V31.0087C8.29475 46.605 22.3319 55.9626 29.3498 59.6666C31.0331 60.5549 31.8748 60.9991 33.2484 60.9991C34.622 60.9991 35.4635 60.5549 37.1467 59.6666C44.1648 55.9626 58.202 46.605 58.202 31.0087Z\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\"></path>";

let CHIP_KNOWLEDGE_SVG: const u8[:] = "<path d=\"M3 12C3 7.75736 3 5.63604 4.31802 4.31802C5.63604 3 7.75736 3 12 3C16.2426 3 18.364 3 19.682 4.31802C21 5.63604 21 7.75736 21 12C21 16.2426 21 18.364 19.682 19.682C18.364 21 16.2426 21 12 21C7.75736 21 5.63604 21 4.31802 19.682C3 18.364 3 16.2426 3 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 12H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 7.5L17 7.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 16.5L17 16.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let CHIP_DOCUMENT_SVG: const u8[:] = "<path d=\"M8 7L16 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8 11L12 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M13 21.5V21C13 18.1716 13 16.7574 13.8787 15.8787C14.7574 15 16.1716 15 19 15H19.5M20 13.3431V10C20 6.22876 20 4.34315 18.8284 3.17157C17.6569 2 15.7712 2 12 2C8.22877 2 6.34315 2 5.17157 3.17157C4 4.34314 4 6.22876 4 10L4 14.5442C4 17.7892 4 19.4117 4.88607 20.5107C5.06508 20.7327 5.26731 20.9349 5.48933 21.1139C6.58831 22 8.21082 22 11.4558 22C12.1614 22 12.5141 22 12.8372 21.886C13.3436 21.6564 13.593 21.407 14.0919 20.9081L18.8284 16.1716C19.4065 15.5935 19.6955 15.3045 19.8478 14.9369C20 14.5694 20 14.1606 20 13.3431Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let CHIP_PRESENTATION_SVG: const u8[:] = "<path d=\"M12 18V22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10 18L5 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14 18L19 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M2.5 12C2.5 14.8284 2.5 16.2426 3.37868 17.1213C4.25736 18 5.67157 18 8.5 18H15.5C18.3284 18 19.7426 18 20.6213 17.1213C21.5 16.2426 21.5 14.8284 21.5 12V8C21.5 5.17157 21.5 3.75736 20.6213 2.87868C19.7426 2 18.3284 2 15.5 2H8.5C5.67157 2 4.25736 2 3.37868 2.87868C2.5 3.75736 2.5 5.17157 2.5 8V12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M8 13V10M12 13V7M16 13V11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
let CHIP_TABLE_SVG: const u8[:] = "<path d=\"M20 10C20 10 22.375 11.8222 21.375 14.6667C20.375 17.5111 21.375 19.4074 22 20M20 10H4M20 10V4M4 10C4 10 1.625 11.8222 2.625 14.6667C3.625 17.5111 2.625 19.4074 2 20M4 10V4M22 4H20.75H20M2 4H3.25H4M4 4H20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 7H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let CHIP_IMAGE_SVG: const u8[:] = "<circle cx=\"7.5\" cy=\"7.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M5 21C9.37246 15.775 14.2741 8.88406 21.4975 13.5424\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
let CHIP_RESEARCH_SVG: const u8[:] = "<path d=\"M16.1995 2.62118C17.0064 2.153 17.4099 1.91892 17.8053 2.02539C18.2007 2.13186 18.4336 2.53732 18.8995 3.34823L20.3819 5.92852C20.8478 6.73943 21.0807 7.14489 20.9747 7.54225C20.8688 7.93961 20.4653 8.1737 19.6584 8.64188L16.235 10.6282C15.4281 11.0964 15.0247 11.3305 14.6293 11.224C14.2339 11.1175 14.0009 10.7121 13.5351 9.90115L12.0527 7.32085C11.5868 6.50994 11.3539 6.10449 11.4598 5.70713C11.5658 5.30977 11.9692 5.07568 12.7761 4.6075L16.1995 2.62118Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7.5 22L12 12L16.5 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let CHIP_VISUALIZE_SVG: const u8[:] = "<path d=\"M8 9V17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M13 5V17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M18 13V17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3 3V13C3 16.7712 3 18.6569 4.17157 19.8284C5.34315 21 7.22876 21 11 21H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let ART_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let ART_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";

let TRAY_FOLDER_SVG: const u8[:] = "<path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"></path><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\"></path>";
let CLICKUP_MARK_SVG: const u8[:] = "<path d=\"M0 45.9002L9.1618 38.8247C14.0602 45.1745 19.2307 48.1679 24.9455 48.1679C30.6603 48.1679 35.7401 45.2652 40.3663 38.9154L49.7096 45.8094C42.997 54.8805 34.6516 59.6882 24.9455 59.6882C15.3301 59.6882 6.89403 54.8805 0 45.9002Z\" fill=\"#8930FD\"></path><path d=\"M24.9535 15.3301L8.62558 29.3903L1.09657 20.5914L25.0442 0L48.8105 20.5914L41.1908 29.2996L24.9535 15.3301Z\" fill=\"#FF02F0\"></path>";

enum AssistantApprovalMode {
    RequestApproval,
    AutoApproveSafe,
    FullAccess,
}

enum StarterChipKind {
    CompanyKnowledge,
    CreateDocument,
    CreatePresentation,
    CreateTable,
    GenerateImage,
    DeepResearch,
    VisualizeData,
}

enum OpenMenu {
    None,
    Add,
    Approval,
    Model,
    Folder,
    Apps,
}

struct AssistantModelOption {
    id: const u8[:],
    name: const u8[:],
    provider: const u8[:],
    summary: const u8[:],
}

struct StarterPromptChip {
    id: const u8[:],
    label: const u8[:],
    prompt: const u8[:],
    kind: StarterChipKind,
}

struct State {
    id_str: const u8[:],
    approval_mode: i64 = 0,     // 0=RequestApproval, 1=AutoApproveSafe, 2=FullAccess
    selected_model: i64 = 0,    // 0..6
    open_menu: i64 = 0,         // 0=None, 1=Add, 2=Approval, 3=Model, 4=Folder, 5=Apps
    active_folder: i64 = -1,    // -1=None, 0..3
    apps_mask: i64 = 7,         // bits 0..4: Gmail(1), Slack(1), ClickUp(1), Linear(0), Notion(0)
    attach_mask: i64 = 0,       // bit 0: q3-campaign-brief.pdf, bit 1: Artifacts canvas, bit 2: Workspace pages
    web_search_enabled: bool = true,
    extended_thinking: bool = false,
    recording: bool = false,
    has_conversation: bool = false,
    reply_kind: i64 = 0,        // 0=launch-plan, 1=budget, 2=research
    trace_expanded: bool = false,
    artifact_opened: bool = false,
    active_nav: i64 = 0,
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "assistant-home") -> State {
    State {
        id_str: id,
        approval_mode: 0,
        selected_model: 0,
        open_menu: 0,
        active_folder: -1,
        apps_mask: 7,
        attach_mask: 0,
        web_search_enabled: true,
        extended_thinking: false,
        recording: false,
        has_conversation: false,
        reply_kind: 0,
        trace_expanded: false,
        artifact_opened: false,
        active_nav: 0,
        sidebar_open: true,
    }
}

fn approval_label(ui: kui_ui::Ui&, mode: i64) -> const u8[:] {
    match mode {
        1 => kui::tr(ui, "Auto-approve safe", "只读自动批准"),
        2 => kui::tr(ui, "Full access", "完全自动执行"),
        _ => kui::tr(ui, "Request approval", "请求审批"),
    }
}

fn approval_desc(ui: kui_ui::Ui&, mode: i64) -> const u8[:] {
    match mode {
        1 => kui::tr(ui, "Read workspace docs without pausing", "安全读取文档无需暂停"),
        2 => kui::tr(ui, "Execute actions without confirmation", "无需确认直接执行"),
        _ => kui::tr(ui, "Ask before writes or external actions", "写入或外部操作前询问"),
    }
}

fn model_option(idx: i64) -> AssistantModelOption {
    match idx {
        1 => AssistantModelOption { id: "claude-sonnet-4-5", name: "Claude Sonnet 4.5", provider: "Claude", summary: "Everyday writing & code" },
        2 => AssistantModelOption { id: "claude-opus-4-1", name: "Claude Opus 4.1", provider: "Claude", summary: "Deep reasoning & synthesis" },
        3 => AssistantModelOption { id: "gpt-5", name: "GPT-5", provider: "OpenAI", summary: "Fast multimodal reasoning" },
        4 => AssistantModelOption { id: "o3", name: "o3", provider: "OpenAI", summary: "Step-by-step analysis" },
        5 => AssistantModelOption { id: "gemini-2-5-pro", name: "Gemini 2.5 Pro", provider: "Gemini", summary: "Long context & workspace docs" },
        6 => AssistantModelOption { id: "deepseek-r1", name: "DeepSeek R1", provider: "DeepSeek", summary: "Structured verification" },
        _ => AssistantModelOption { id: "auto", name: "Auto", provider: "", summary: "Best model for each task" },
    }
}

fn folder_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Q3 Campaign",
        1 => "Brand assets",
        2 => "Hiring",
        _ => "Research",
    }
}

fn app_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Gmail",
        1 => "Slack",
        2 => "ClickUp",
        3 => "Linear",
        _ => "Notion",
    }
}

fn attach_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "q3-campaign-brief.pdf",
        1 => "Artifacts canvas",
        _ => "Workspace pages",
    }
}

fn starter_chip(idx: i64) -> StarterPromptChip {
    match idx {
        0 => StarterPromptChip {
            id: "company-knowledge",
            label: "Company knowledge",
            prompt: "Summarize our Q3 launch messaging and approved positioning across connected docs.",
            kind: StarterChipKind.CompanyKnowledge,
        },
        1 => StarterPromptChip {
            id: "create-document",
            label: "Create document",
            prompt: "Draft a crisp Q3 launch plan with owners, rollout milestones, and success metrics.",
            kind: StarterChipKind.CreateDocument,
        },
        2 => StarterPromptChip {
            id: "create-presentation",
            label: "Create presentation",
            prompt: "Outline an 8-slide Q3 campaign kickoff deck for marketing and product leads.",
            kind: StarterChipKind.CreatePresentation,
        },
        3 => StarterPromptChip {
            id: "create-table",
            label: "Create table",
            prompt: "Build a channel budget table comparing planned vs. committed Q3 spend.",
            kind: StarterChipKind.CreateTable,
        },
        4 => StarterPromptChip {
            id: "generate-image",
            label: "Generate image",
            prompt: "Create three clean hero visual directions for the autumn linen overshirt campaign.",
            kind: StarterChipKind.GenerateImage,
        },
        5 => StarterPromptChip {
            id: "deep-research",
            label: "Deep research",
            prompt: "Research competitor pricing tiers and enterprise packaging changes over the past quarter.",
            kind: StarterChipKind.DeepResearch,
        },
        _ => StarterPromptChip {
            id: "visualize-data",
            label: "Visualize data",
            prompt: "Chart weekly conversion lift across paid social, search, and partner co-marketing.",
            kind: StarterChipKind.VisualizeData,
        },
    }
}

fn chip_svg(kind: StarterChipKind) -> const u8[:] {
    match kind {
        CompanyKnowledge => CHIP_KNOWLEDGE_SVG,
        CreateDocument => CHIP_DOCUMENT_SVG,
        CreatePresentation => CHIP_PRESENTATION_SVG,
        CreateTable => CHIP_TABLE_SVG,
        GenerateImage => CHIP_IMAGE_SVG,
        DeepResearch => CHIP_RESEARCH_SVG,
        VisualizeData => CHIP_VISUALIZE_SVG,
    }
}

fn classify_prompt(prompt: const u8[:]) -> i64 {
    if kui::contains_ci(prompt, "table") || kui::contains_ci(prompt, "budget") || kui::contains_ci(prompt, "spend") {
        return 1;
    }
    if kui::contains_ci(prompt, "research") || kui::contains_ci(prompt, "competitor") {
        return 2;
    }
    0
}

fn render_popover_menu(st: State&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let card_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };

    if st.open_menu == 1 {
        // OpenMenu::Add
        let add_file_id = kui_ui::eid_child(base, "add-opt-file");
        let add_folder_id = kui_ui::eid_child(base, "add-opt-folder");
        let add_web_id = kui_ui::eid_child(base, "add-opt-web");
        let add_think_id = kui_ui::eid_child(base, "add-opt-think");
        let add_pl0_id = kui_ui::eid_child(base, "add-plugin-0");
        let add_pl1_id = kui_ui::eid_child(base, "add-plugin-1");
        if ui.was_clicked(add_file_id) { st.attach_mask = st.attach_mask | 1; st.open_menu = 0; }
        if ui.was_clicked(add_folder_id) { st.active_folder = 0; st.open_menu = 0; }
        if ui.was_clicked(add_web_id) { st.web_search_enabled = !st.web_search_enabled; }
        if ui.was_clicked(add_think_id) { st.extended_thinking = !st.extended_thinking; }
        if ui.was_clicked(add_pl0_id) { st.attach_mask = st.attach_mask | 2; st.open_menu = 0; }
        if ui.was_clicked(add_pl1_id) { st.attach_mask = st.attach_mask | 4; st.open_menu = 0; }

        var web_row = kui_ui::div(ui)
            .id_u64(add_web_id).role(kgpui::Role.CheckBox).tab_index(0)
            .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(10.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted))
            .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, kui::tr(ui, "Web search", "联网搜索")).text_size(13.0).text_color(p.ink)));
        if st.web_search_enabled {
            web_row = web_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
        }

        var think_row = kui_ui::div(ui)
            .id_u64(add_think_id).role(kgpui::Role.CheckBox).tab_index(0)
            .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(10.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted))
            .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, kui::tr(ui, "Extended thinking", "深度思考")).text_size(13.0).text_color(p.ink)));
        if st.extended_thinking {
            think_row = think_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
        }

        return kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "menu-add"))
            .w(256.0).p(4.0).rounded(12.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0)
            .child(kui_ui::div(ui).px_pad(8.0).pt(5.0).pb(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Add", "添加")).text_size(12.0).text_color(p.muted)))
            .child(
                kui_ui::div(ui).id_u64(add_file_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 15.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Attach files or photos", "上传文件或图片")).text_size(13.0).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).id_u64(add_folder_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Folder, 15.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Add project folder", "关联项目文件夹")).text_size(13.0).text_color(p.ink))
            )
            .child(web_row)
            .child(think_row)
            .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
            .child(kui_ui::div(ui).px_pad(8.0).pt(3.0).pb(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Plugins", "插件")).text_size(12.0).text_color(p.muted)))
            .child(
                kui_ui::div(ui).id_u64(add_pl0_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_app_tile(ui, "Claude", 16.0))
                    .child(kui_ui::text_el(ui, "Artifacts canvas").text_size(13.0).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).id_u64(add_pl1_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_app_tile(ui, "Notion", 16.0))
                    .child(kui_ui::text_el(ui, "Workspace pages").text_size(13.0).text_color(p.ink))
            );
    }

    if st.open_menu == 2 {
        // OpenMenu::Approval
        var panel = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "menu-approval"))
            .w(264.0).p(4.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0)
            .child(
                kui_ui::div(ui).px_pad(8.0).pt(5.0).pb(4.0).flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？")).text_size(12.0).text_color(p.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
        for ai in 0..3 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "appr-opt"), ai);
            if ui.was_clicked(oid) {
                st.approval_mode = ai;
                st.open_menu = 0;
            }
            let sel = st.approval_mode == ai;
            let is_alert = ai == 2;
            let fg = if is_alert { p.red_ink } else { p.ink };
            let ic = if is_alert {
                kui_ui::svg_el(ui, SHIELD_ALERT_SVG, 15.0, 66.543, p.red_ink)
            } else if ai == 0 {
                kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, p.muted)
            } else {
                kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.muted)
            };
            var row = kui_ui::div(ui)
                .id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .px_pad(8.0).py_pad(6.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row().items_start().gap(10.0)
                .child(kui_ui::div(ui).mt(2.0).flex_none().child(ic))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, approval_label(ui, ai)).text_size(13.0).font_medium().text_color(fg))
                        .child(kui_ui::text_el(ui, approval_desc(ui, ai)).text_size(12.0).text_color(p.muted))
                );
            if sel {
                row = row.child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink)));
            }
            panel = panel.child(row);
        }
        return panel;
    }

    if st.open_menu == 3 {
        // OpenMenu::Model
        var panel = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "menu-model"))
            .w(260.0).p(4.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0);
        for mi in 0..7 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "mdl-opt"), mi);
            if ui.was_clicked(oid) {
                st.selected_model = mi;
                st.open_menu = 0;
            }
            let mdl = model_option(mi);
            let sel = st.selected_model == mi;
            let lead = if mdl.provider.len > 0 {
                let bm, has_bm = kui::infer_app_brand(mdl.provider);
                if has_bm { kui::brand_mark_el(ui, bm, 15.0, p.ink) } else { kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted) }
            } else {
                kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted)
            };
            var row = kui_ui::div(ui)
                .id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .px_pad(8.0).py_pad(6.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row().items_start().gap(10.0)
                .child(kui_ui::div(ui).mt(2.0).flex_none().child(lead))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, mdl.name).text_size(13.0).font_medium().text_color(if sel { p.strong } else { p.ink }).truncate())
                        .child(kui_ui::text_el(ui, mdl.summary).text_size(12.0).text_color(p.muted).truncate())
                );
            if sel {
                row = row.child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink)));
            }
            panel = panel.child(row);
        }
        return panel;
    }

    if st.open_menu == 4 {
        // OpenMenu::Folder
        var panel = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "menu-folder"))
            .w(224.0).p(4.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0)
            .child(kui_ui::div(ui).px_pad(8.0).pt(5.0).pb(3.0).child(kui_ui::text_el(ui, kui::tr(ui, "Project folders", "项目文件夹")).text_size(12.0).text_color(p.muted)));
        for fi in 0..4 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "fld-opt"), fi);
            if ui.was_clicked(oid) {
                st.active_folder = if st.active_folder == fi { -1 } else { fi };
                st.open_menu = 0;
            }
            let chosen = st.active_folder == fi;
            var row = kui_ui::div(ui)
                .id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .h(32.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if chosen { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::svg_el(ui, TRAY_FOLDER_SVG, 15.0, 67.0, p.blue))
                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, folder_name(fi)).text_size(13.0).text_color(p.ink).truncate()));
            if chosen {
                row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
            }
            panel = panel.child(row);
        }
        return panel;
    }

    // OpenMenu::Apps
    var panel = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "menu-apps"))
        .w(244.0).p(5.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
        .flex_col().gap(2.0)
        .child(kui_ui::div(ui).px_pad(8.0).pt(4.0).pb(3.0).child(kui_ui::text_el(ui, kui::tr(ui, "Connected apps", "已连接应用")).text_size(12.0).text_color(p.muted)));
    for ai in 0..5 {
        let aname = app_name(ai);
        var enabled = ((st.apps_mask >> ai) & 1) == 1;
        let sw_el, toggled = kui::pro_switch(ui, str(st.id_str, "-app-sw-", ai), enabled, aname);
        if toggled {
            st.apps_mask = st.apps_mask ^ (1 << ai);
        }
        let lead = if ai == 2 {
            kui_ui::div(ui)
                .size(18.0).flex_none().rounded(5.0)
                .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
                .border_1().border_color(p.line)
                .flex_row().items_center().justify_center()
                .child(kui_ui::svg_el(ui, CLICKUP_MARK_SVG, 12.0, 59.6884, p.purple))
        } else {
            kui::pro_app_tile(ui, aname, 18.0)
        };
        panel = panel.child(
            kui_ui::div(ui).h(34.0).px_pad(8.0).rounded(6.0)
                .flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(lead)
                        .child(kui_ui::text_el(ui, aname).text_size(13.0).text_color(p.ink))
                )
                .child(sw_el)
        );
    }
    let mng_id = kui_ui::eid_child(base, "apps-manage");
    if ui.was_clicked(mng_id) {
        st.open_menu = 0;
        st.active_nav = 2;
    }
    panel = panel
        .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
        .child(
            kui_ui::div(ui).id_u64(mng_id).role(kgpui::Role.Button).tab_index(0)
                .h(30.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Manage integrations", "管理全部集成")).text_size(12.5).text_color(p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.0, p.faint))
        );
    panel
}

fn render_composer(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    draft_id: u64,
    last_prompt_id: u64,
    compact_composer: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let tray_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf5f5f5) };
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };

    let ph = kui::tr(ui, "Help me brainstorm ideas for…", "帮我构思关于…的想法");
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-composer-ed"), kui::InputMode.InlineSingle, ph);
    ed.set_text(draft_buf);
    let ev = ed.handle_input(ui);
    if ev == kui::EditEvent.Changed {
        ui.write_text_state(draft_id, ed.text_value());
    } else if ev == kui::EditEvent.Submitted {
        let txt = ed.text_value();
        if txt.len > 0 || st.attach_mask != 0 {
            let final_txt = if txt.len > 0 { txt } else { "Review attached workspace files." };
            ui.write_text_state(last_prompt_id, final_txt);
            ui.write_text_state(draft_id, "");
            st.reply_kind = classify_prompt(final_txt);
            st.has_conversation = true;
            st.open_menu = 0;
            st.trace_expanded = false;
            ed.set_text("");
        }
    }

    let cur_draft = ed.text_value();
    let can_send = cur_draft.len > 0 || st.attach_mask != 0;
    let is_alert = st.approval_mode == 2;
    let appr_fg = if is_alert { p.red_ink } else { p.muted };
    let cur_mdl = model_option(st.selected_model);

    let add_id = kui_ui::eid_child(base, "composer-add");
    let appr_id = kui_ui::eid_child(base, "composer-approval");
    let mdl_id = kui_ui::eid_child(base, "composer-model");
    let mic_id = kui_ui::eid_child(base, "composer-mic");
    let send_id = kui_ui::eid_child(base, "composer-send");
    let rec_cancel_id = kui_ui::eid_child(base, "rec-cancel");
    let rec_commit_id = kui_ui::eid_child(base, "rec-commit");
    let tray_folder_id = kui_ui::eid_child(base, "tray-folder");
    let tray_apps_id = kui_ui::eid_child(base, "tray-apps");

    if ui.was_clicked(add_id) { st.open_menu = if st.open_menu == 1 { 0 } else { 1 }; }
    if ui.was_clicked(appr_id) { st.open_menu = if st.open_menu == 2 { 0 } else { 2 }; }
    if ui.was_clicked(mdl_id) { st.open_menu = if st.open_menu == 3 { 0 } else { 3 }; }
    if ui.was_clicked(tray_folder_id) { st.open_menu = if st.open_menu == 4 { 0 } else { 4 }; }
    if ui.was_clicked(tray_apps_id) { st.open_menu = if st.open_menu == 5 { 0 } else { 5 }; }
    if ui.was_clicked(mic_id) { st.recording = true; st.open_menu = 0; }
    if ui.was_clicked(rec_cancel_id) { st.recording = false; }
    if ui.was_clicked(rec_commit_id) {
        st.recording = false;
        ui.write_text_state(draft_id, "Draft a Q3 launch checklist with channel owners and dates");
    }
    if ui.was_clicked(send_id) && can_send {
        let final_txt = if cur_draft.len > 0 { cur_draft } else { "Review attached workspace files." };
        ui.write_text_state(last_prompt_id, final_txt);
        ui.write_text_state(draft_id, "");
        st.reply_kind = classify_prompt(final_txt);
        st.has_conversation = true;
        st.open_menu = 0;
        st.trace_expanded = false;
    }

    for ai in 0..3 {
        let rm_id = kui_ui::eid_index(kui_ui::eid_child(base, "rm-att"), ai);
        if ui.was_clicked(rm_id) {
            st.attach_mask = st.attach_mask & ~(1 << ai);
        }
    }

    // Right toolbar controls
    var right_bar = kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none();
    if st.recording {
        var bars = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(3.0);
        let t_ms = (kui_ui::now_secs() * 1000.0) as f32;
        let rm = kui::disabled_motion();
        if !rm { ui.request_animation_frame(); }
        for bi in 0..9 {
            let bh: f32 = if rm { 8.0 } else { 4.0 + 12.0 * abs(sin(t_ms / 170.0 + bi * 0.65)) };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        right_bar = right_bar
            .child(bars)
            .child(kui_ui::text_el(ui, "0:03").text_size(12.0).font_mono().text_color(p.muted))
            .child(
                kui_ui::div(ui).id_u64(rec_cancel_id).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).rounded(8.0).bg(card_bg).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.ink))
            )
            .child(
                kui_ui::div(ui).id_u64(rec_commit_id).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).rounded(8.0).bg(p.primary).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary))
            );
    } else {
        var mdl_btn = kui_ui::div(ui)
            .id_u64(mdl_id).role(kgpui::Role.Button).tab_index(0)
            .h(28.0).pl(8.0).pr(6.0).rounded(8.0)
            .bg(if st.open_menu == 3 { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(5.0);
        if cur_mdl.provider.len > 0 {
            let bm, has_bm = kui::infer_app_brand(cur_mdl.provider);
            if has_bm {
                mdl_btn = mdl_btn.child(kui::brand_mark_el(ui, bm, 14.0, p.ink));
            }
        }
        mdl_btn = mdl_btn
            .child(kui_ui::text_el(ui, cur_mdl.name).text_size(13.0).text_color(p.ink).whitespace_nowrap())
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

        let send_bg = if can_send { p.primary } else if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
        let send_fg = if can_send { p.on_primary } else { p.faint };
        right_bar = right_bar
            .child(mdl_btn)
            .child(
                kui_ui::div(ui).id_u64(mic_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Voice dictation", "语音输入")).tab_index(0)
                    .size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Mic, 14.5, p.muted))
            )
            .child(
                kui_ui::div(ui).id_u64(send_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Send message", "发送消息")).tab_index(0)
                    .size(28.0).ml(2.0).rounded(8.0).bg(send_bg)
                    .when(can_send) { it.cursor_pointer() }
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, send_fg))
            );
    }

    // Write card
    let focused = ui.is_focused(ed.id);
    var write_card = kui_ui::div(ui)
        .w_full().pt(12.0).px_pad(10.0).pb(10.0).rounded(15.0).bg(card_bg)
        .border_1().border_color(if focused { p.line_strong } else { p.line })
        .flex_col();

    if st.attach_mask != 0 {
        var att_strip = kui_ui::div(ui).px_pad(4.0).pb(8.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..3 {
            if ((st.attach_mask >> ai) & 1) == 1 {
                let rm_id = kui_ui::eid_index(kui_ui::eid_child(base, "rm-att"), ai);
                att_strip = att_strip.child(
                    kui_ui::div(ui).h(26.0).pl(9.0).pr(4.0).rounded(8.0).bg(p.chip)
                        .flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 12.5, p.muted))
                        .child(kui_ui::text_el(ui, attach_name(ai)).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui).id_u64(rm_id).role(kgpui::Role.Button).tab_index(0)
                                .size(20.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                        )
                );
            }
        }
        write_card = write_card.child(att_strip);
    }

    if st.recording {
        write_card = write_card.child(
            kui_ui::div(ui).px_pad(4.0).h(38.0).flex_row().items_start()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Listening… Draft a Q3 launch checklist with channel owners…", "正在聆听… 起草一份包含渠道负责人与时间节点的 Q3 发布清单…")).text_size(13.0).text_color(p.muted))
        );
    } else {
        let display_txt = if cur_draft.len > 0 { cur_draft } else { ph };
        var ed_box = kui_ui::div(ui)
            .id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(ph).tab_index(0)
            .w_full().min_h(36.0).px_pad(4.0).py_pad(2.0).cursor_text()
            .flex_row().items_center()
            .child(kui_ui::text_el(ui, display_txt).text_size(13.0).text_color(if cur_draft.len > 0 { p.ink } else { p.faint }));
        if focused {
            ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).bg(p.primary));
        }
        write_card = write_card.child(ed_box);
    }

    var appr_btn = kui_ui::div(ui)
        .id_u64(appr_id).role(kgpui::Role.Button).aria_label(approval_label(ui, st.approval_mode)).tab_index(0)
        .h(28.0).px_pad(if compact_composer { 6.0 } else { 8.0 }).rounded(8.0)
        .bg(if st.open_menu == 2 { if is_alert { p.red_soft } else { p.hover } } else { kgpui::transparent_black() })
        .hover_bg(if is_alert { p.red_soft } else { p.hover }).cursor_pointer()
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, appr_fg));
    if !compact_composer {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, approval_label(ui, st.approval_mode)).text_size(13.0).text_color(appr_fg).whitespace_nowrap());
    }

    write_card = write_card.child(
        kui_ui::div(ui).mt(10.0).h(28.0).w_full().flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(4.0)
                    .child(
                        kui_ui::div(ui).id_u64(add_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Add", "添加")).tab_index(0)
                            .size(28.0).rounded(7.0)
                            .bg(if st.open_menu == 1 { p.select } else { kgpui::transparent_black() })
                            .hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 15.0, if st.open_menu == 1 { p.ink } else { p.muted }))
                    )
                    .child(appr_btn)
            )
            .child(right_bar)
    );

    // Bottom tray row ("Work in a folder" + "Connect apps")
    let has_folder = st.active_folder >= 0 && st.active_folder < 4;
    let folder_lbl = if has_folder { folder_name(st.active_folder) } else { kui::tr(ui, "Work in a folder", "在文件夹中协作") };
    let tray_row = kui_ui::div(ui)
        .h(36.0).px_pad(6.0).w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).id_u64(tray_folder_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).pl(7.0).pr(9.0).rounded_full()
                .bg(if st.open_menu == 4 { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(7.0)
                .child(kui_ui::svg_el(ui, TRAY_FOLDER_SVG, 16.0, 67.0, p.blue))
                .child(kui_ui::text_el(ui, folder_lbl).text_size(12.0).text_color(if has_folder { p.ink } else { p.muted }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(tray_apps_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).pl(9.0).pr(7.0).rounded_full()
                .bg(if st.open_menu == 5 { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Connect apps", "连接应用")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Gmail, 13.0, p.red))
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Slack, 13.0, p.ink))
                        .child(kui_ui::svg_el(ui, CLICKUP_MARK_SVG, 13.0, 59.6884, p.purple))
                )
        );

    let align_end = st.open_menu == 3 || st.open_menu == 5;
    var wrap = kui_ui::div(ui).relative().w_full().flex_col().gap(6.0);
    if st.has_conversation && st.open_menu != 0 {
        let pop = render_popover_menu(st, ui, base);
        var pop_row = kui_ui::div(ui).w_full().flex_row();
        if align_end { pop_row = pop_row.justify_end(); }
        wrap = wrap.child(pop_row.child(pop));
    }
    wrap = wrap.child(
        kui_ui::div(ui).w_full().rounded(16.0).bg(tray_bg).border_1().border_color(p.line)
            .flex_col()
            .child(write_card)
            .child(tray_row)
    );
    if !st.has_conversation && st.open_menu != 0 {
        let pop = render_popover_menu(st, ui, base);
        var pop_row = kui_ui::div(ui).w_full().flex_row();
        if align_end { pop_row = pop_row.justify_end(); }
        wrap = wrap.child(pop_row.child(pop));
    }
    wrap
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_id = kui_ui::eid_child(base, "draft-text");
    let last_prompt_id = kui_ui::eid_child(base, "last-prompt");

    let narrow = ui.viewport_w < 840.0;
    let compact_composer = ui.viewport_w < 680.0;

    // Handle starter chip clicks
    for ci in 0..7 {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "chip"), ci);
        if ui.was_clicked(cid) {
            let chip = starter_chip(ci);
            ui.write_text_state(last_prompt_id, chip.prompt);
            st.reply_kind = classify_prompt(chip.prompt);
            st.has_conversation = true;
            st.open_menu = 0;
            st.trace_expanded = false;
            st.artifact_opened = false;
        }
    }

    var page = kui_ui::div(ui)
        .size_full().bg(p.panel).flex_col().overflow_hidden();

    if !st.has_conversation {
        let greeting = kui::tr(ui, "Good morning! What's next on your list?", "早上好！今天想先推进哪件事？");
        let composer = render_composer(st, ui, base, draft_id, last_prompt_id, compact_composer);

        // Starter chips (Row 1: 4 chips, Row 2: 3 chips)
        var row1 = kui_ui::div(ui).w_full().flex_row().flex_wrap().justify_center().gap(6.0);
        var row2 = kui_ui::div(ui).w_full().flex_row().flex_wrap().justify_center().gap(6.0);
        for ci in 0..7 {
            let chip = starter_chip(ci);
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "chip"), ci);
            let chip_el = kui_ui::div(ui)
                .id_u64(cid).role(kgpui::Role.Button).tab_index(0)
                .h(30.0).pl(10.0).pr(11.0).rounded(15.0)
                .bg(kgpui::transparent_black()).hover_bg(p.hover)
                .border_1().border_color(p.line_soft)
                .cursor_pointer()
                .flex_row().items_center().gap(6.0)
                .child(kui_ui::svg_el(ui, chip_svg(chip.kind), 14.0, 24.0, p.text))
                .child(kui_ui::text_el(ui, chip.label).text_size(12.0).text_color(p.text).whitespace_nowrap());
            if ci < 4 { row1 = row1.child(chip_el); } else { row2 = row2.child(chip_el); }
        }

        let start_body = kui_ui::div(ui)
            .flex_1().min_h_0().w_full().overflow_y_scroll()
            .flex_col().items_center().justify_center()
            .px_pad(if narrow { 16.0 } else { 28.0 }).py_pad(24.0)
            .child(
                kui_ui::div(ui).w_full().max_w(640.0).flex_col().items_center()
                    .child(
                        kui_ui::text_el(ui, greeting)
                            .text_size(if narrow { 22.0 } else { 26.0 })
                            .font_medium().text_color(p.ink).text_center()
                    )
                    .child(kui_ui::div(ui).mt(if narrow { 18.0 } else { 26.0 }).w_full().child(composer))
                    .child(
                        kui_ui::div(ui).mt(16.0).w_full().flex_col().items_center().gap(6.0)
                            .child(row1)
                            .child(row2)
                    )
            );
        page = page.child(start_body);
    } else {
        // Active conversation view
        let back_btn, back_hit = kui::pro_btn_icon(ui, str(st.id_str, "-back-start"), kui::ProIcon.NewChat, kui::tr(ui, "New chat", "新建对话"), kui::ProBtnStyle.Ghost, 28.0);
        if back_hit {
            st.has_conversation = false;
            st.open_menu = 0;
            st.trace_expanded = false;
            st.artifact_opened = false;
        }
        let trace_id = kui_ui::eid_child(base, "trace-toggle");
        if ui.was_clicked(trace_id) { st.trace_expanded = !st.trace_expanded; }
        let art_id = kui_ui::eid_child(base, "art-open");
        if ui.was_clicked(art_id) { st.artifact_opened = !st.artifact_opened; }

        let user_prompt = ui.read_text_state(last_prompt_id, "Draft a crisp Q3 launch plan with owners, rollout milestones, and success metrics.");
        let trace_summary = match st.reply_kind {
            1 => "Checked 3 workspace sheets · 1.1s",
            2 => "Searched 6 sources & workspace notes · 1.8s",
            _ => "Searched 4 workspace docs · 1.2s",
        };
        let step0 = match st.reply_kind {
            1 => "Read Q3 budget split by channel in Q3 Campaign",
            2 => "Reviewed Research folder benchmarks",
            _ => "Read Q3 launch messaging and Brand assets",
        };
        let step1 = match st.reply_kind {
            1 => "Reconciled committed vendor quotes from Slack #finance",
            2 => "Compared seat-based vs. usage-credit tiers across 5 peers",
            _ => "Pulled timeline owners from Linear launch checklist",
        };
        let step2 = match st.reply_kind {
            1 => "Generated budget-by-channel.csv with formula totals",
            2 => "Compiled competitor-pricing.csv matrix",
            _ => "Drafted q3-launch-plan.md",
        };
        let reply_text = match st.reply_kind {
            1 => "Here is the reconciled Q3 channel spend breakdown. Paid social and partner co-marketing stay within target, leaving $1,350 unallocated buffer for launch week.",
            2 => "Across five benchmarked workspaces, hybrid seat + pooled credit plans grew adoption fastest while keeping predictable monthly caps for teams.",
            _ => "I put together a structured first draft aligned with your Q3 launch messaging: Thursday 09:00 UTC target window, verified webhook retry gates, and partner co-marketing sign-off.",
        };
        let art_name = match st.reply_kind {
            1 => "budget-by-channel.csv",
            2 => "competitor-pricing.csv",
            _ => "q3-launch-plan.md",
        };
        let art_is_sheet = st.reply_kind == 1 || st.reply_kind == 2;

        // User turn
        var user_turn = kui_ui::div(ui).w_full().flex_col().items_end().gap(6.0);
        if st.active_folder >= 0 && st.active_folder < 4 {
            user_turn = user_turn.child(
                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                    .child(kui_ui::svg_el(ui, TRAY_FOLDER_SVG, 13.0, 67.0, p.blue))
                    .child(kui_ui::text_el(ui, folder_name(st.active_folder)).text_size(11.5).text_color(p.muted))
            );
        }
        user_turn = user_turn.child(
            kui_ui::div(ui).max_w(480.0).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                .child(kui_ui::text_el(ui, user_prompt).text_size(13.5).line_height(21.0).text_color(p.ink))
        );

        // Assistant turn
        var asst_col = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(8.0)
            .child(
                kui_ui::div(ui).id_u64(trace_id).role(kgpui::Role.Button).tab_index(0)
                    .h(24.0).px_pad(6.0).ml(-6.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, if st.trace_expanded { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.faint))
                    .child(kui_ui::text_el(ui, trace_summary).text_size(12.0).text_color(p.muted))
            );
        if st.trace_expanded {
            asst_col = asst_col.child(
                kui_ui::div(ui).pl(10.0).border_l_1().border_color(p.line).flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, step0).text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, step1).text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, step2).text_size(12.0).text_color(p.muted))
            );
        }
        asst_col = asst_col
            .child(kui_ui::text_el(ui, reply_text).text_size(13.5).line_height(21.0).text_color(p.ink))
            .child(
                kui_ui::div(ui).pt(2.0).flex_row().items_center().gap(8.0)
                    .child(
                        kui_ui::div(ui).id_u64(art_id).role(kgpui::Role.Button).tab_index(0)
                            .h(28.0).pl(8.0).pr(10.0).rounded(7.0).bg(p.chip).hover_bg(p.chip_hover).cursor_pointer()
                            .flex_row().items_center().gap(6.0)
                            .child(kui_ui::svg_el(ui, if art_is_sheet { ART_SHEET_SVG } else { ART_DOC_SVG }, 12.0, 12.0, if art_is_sheet { p.green } else { p.blue }))
                            .child(kui_ui::text_el(ui, art_name).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                    )
            );
        if st.artifact_opened {
            asst_col = asst_col.child(
                kui_ui::div(ui).p(10.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line).flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, art_name).text_size(12.0).font_semibold().text_color(p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Preview ready · Synced to Q3 Campaign workspace folder", "预览已就绪 · 已同步至 Q3 Campaign 工作区文件夹")).text_size(11.5).text_color(p.muted))
            );
        }

        let asst_turn = kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0)
            .child(kui::pro_agent_avatar(ui, "kui-assistant", 24.0))
            .child(asst_col);

        let composer = render_composer(st, ui, base, draft_id, last_prompt_id, compact_composer);

        page = page
            .child(
                kui_ui::div(ui).h(42.0).px_pad(16.0).flex_none().flex_row().items_center().justify_between().border_b_1().border_color(p.line_soft)
                    .child(back_btn)
                    .child(kui::pro_badge(ui, model_option(st.selected_model).name, kui::ProTone.Neutral, false))
            )
            .child(
                kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll()
                    .px_pad(if narrow { 16.0 } else { 28.0 }).py_pad(16.0)
                    .flex_col().items_center()
                    .child(
                        kui_ui::div(ui).w_full().max_w(640.0).flex_col().gap(18.0)
                            .child(user_turn)
                            .child(asst_turn)
                    )
            )
            .child(
                kui_ui::div(ui).w_full().flex_none().px_pad(if narrow { 10.0 } else { 28.0 }).pb(14.0)
                    .flex_row().justify_center()
                    .child(kui_ui::div(ui).w_full().max_w(640.0).child(composer))
            );
    }

    let navs: kui::ShellNavItem[10] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "pinned-q3", label: "Q3 launch messaging", icon: kui::ProIcon.Pin, badge: "" },
        kui::ShellNavItem { id: "q3", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "q3-hooks", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, badge: "1" },
        kui::ShellNavItem { id: "q3-budget", label: "Q3 budget split by channel", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "brand", label: "Brand assets", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "chat-onboarding", label: "Onboarding email draft", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "chat-calendar", label: "August content calendar", icon: kui::ProIcon.Thread, badge: "" },
    ];
    let shell, clicked_nav = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, page, false);
    if clicked_nav == 0 {
        st.has_conversation = false;
        st.open_menu = 0;
        st.trace_expanded = false;
    }
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:assistant-home:s1");
    let sid2 = kui_ui::eid_hash("demo:assistant-home:s2");
    var st = new("assistant-home");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.approval_mode = v1 & 3;
            st.selected_model = (v1 >> 2) & 7;
            st.open_menu = (v1 >> 5) & 7;
            st.active_folder = ((v1 >> 8) & 7) - 1;
            st.apps_mask = (v1 >> 11) & 31;
            st.attach_mask = (v1 >> 16) & 7;
            st.reply_kind = (v1 >> 19) & 3;
            st.sidebar_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            let f = r2.int_val;
            st.web_search_enabled = (f & 1) == 1;
            st.extended_thinking = ((f >> 1) & 1) == 1;
            st.recording = ((f >> 2) & 1) == 1;
            st.has_conversation = ((f >> 3) & 1) == 1;
            st.trace_expanded = ((f >> 4) & 1) == 1;
            st.artifact_opened = ((f >> 5) & 1) == 1;
            st.active_nav = (f >> 6) & 15;
        }
    }
    let el = st.render(ui);
    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        w1.int_val = (st.approval_mode & 3)
            | ((st.selected_model & 7) << 2)
            | ((st.open_menu & 7) << 5)
            | (((st.active_folder + 1) & 7) << 8)
            | ((st.apps_mask & 31) << 11)
            | ((st.attach_mask & 7) << 16)
            | ((st.reply_kind & 3) << 19);
        w1.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = (if st.web_search_enabled { 1 } else { 0 })
            | ((if st.extended_thinking { 1 } else { 0 }) << 1)
            | ((if st.recording { 1 } else { 0 }) << 2)
            | ((if st.has_conversation { 1 } else { 0 }) << 3)
            | ((if st.trace_expanded { 1 } else { 0 }) << 4)
            | ((if st.artifact_opened { 1 } else { 0 }) << 5)
            | ((st.active_nav & 15) << 6);
    }
    el
}
