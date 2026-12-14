// WorkflowBuilder — Interactive node-graph workflow builder with dot-grid canvas, smooth cubic
// Bezier edges, floating Nodes palette, top path & Publish bar, right-hand Step Settings inspector,
// and 5-tab Test-Run drawer (Payload / Triggers / Errors / Timeline / Runs) inside AppShell.
// Faithful pure-K port of KUI registry/src/components/workflow_builder.rs.

namespace kui_workflow_builder;

import std;
import math;
import engine.motion;
import engine.text;
import primitives.editor;
import primitives.family;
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
import components.app_shell;

const SVG_ROCKET: const u8[:] = "<path d=\"M6.21875 11.618L3.31189 11.2378C2.71644 11.1606 2.31883 10.5841 2.58348 10.0458C3.42523 8.33365 5.6195 6.35437 9.73988 6.68079M6.21875 11.618C7.27445 9.85426 8.57175 8.00435 9.73988 6.68079M6.21875 11.618L11.882 17.2812M9.73988 6.68079C13.4105 2.58986 17.1745 1.728 19.5937 2.06685C20.5508 2.2009 21.2991 2.94917 21.4332 3.90626C21.772 6.32551 20.9101 10.0895 16.8192 13.7601M11.882 17.2812L12.2622 20.1881C12.3394 20.7836 12.9159 21.1812 13.4542 20.9165C15.1664 20.0748 17.1456 17.8805 16.8192 13.7601M11.882 17.2812C13.6457 16.2255 15.4956 14.9282 16.8192 13.7601\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17.5 8C17.5 6.89543 16.6046 6 15.5 6C14.3954 6 13.5 6.89543 13.5 8C13.5 9.10457 14.3954 10 15.5 10C16.6046 10 17.5 9.10457 17.5 8Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M4 22L8 18M4 17L5.5 15.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_USER_PLUS: const u8[:] = "<path d=\"M3 20.5002C3.28417 16.8058 6.3 13.7193 10.0008 13.5379C10.3134 13.5226 10.6446 13.5097 11 13.5L11.995 13.5663C12.6939 13.6129 13.3665 13.7543 14 13.9777\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M18 15.5V21.5M21 18.5L15 18.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"11\" cy=\"6.5\" r=\"4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle>";
const SVG_CLOUD_UPLOAD: const u8[:] = "<path d=\"M17.4776 9.01106C17.485 9.01102 17.4925 9.01101 17.5 9.01101C19.9853 9.01101 22 11.0294 22 13.5193C22 15.8398 20.25 17.7508 18 18M17.4776 9.01106C17.4924 8.84606 17.5 8.67896 17.5 8.51009C17.5 5.46695 15.0376 3 12 3C9.12324 3 6.76233 5.21267 6.52042 8.03192M17.4776 9.01106C17.3753 10.1476 16.9286 11.1846 16.2428 12.0165M6.52042 8.03192C3.98398 8.27373 2 10.4139 2 13.0183C2 15.4417 3.71776 17.4632 6 17.9273M6.52042 8.03192C6.67826 8.01687 6.83823 8.00917 7 8.00917C8.12582 8.00917 9.16474 8.38194 10.0005 9.01101\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 13L12 21M12 13C11.2998 13 9.99153 14.9943 9.5 15.5M12 13C12.7002 13 14.0085 14.9943 14.5 15.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_WEBHOOK: const u8[:] = "<path d=\"M5.062 13C3.83229 13.6824 3 14.994 3 16.5C3 18.7091 4.79086 20.5 7 20.5C9.20914 20.5 11 18.7091 11 16.5H17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 7.5L15.0571 13.0027C15.6323 12.6825 16.2949 12.5 17 12.5C19.2091 12.5 21 14.2909 21 16.5C21 18.7091 19.2091 20.5 17 20.5C16.0541 20.5 15.1848 20.1716 14.5 19.6227\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M16 7.5C16 5.29086 14.2091 3.5 12 3.5C9.79086 3.5 8 5.29086 8 7.5C8 9.004 8.83007 10.3141 10.0571 10.9973L7 16.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_BRAIN: const u8[:] = "<path d=\"M7 4.5C5.34315 4.5 4 5.84315 4 7.5C4 8.06866 4.15822 8.60037 4.43304 9.0535C3.04727 9.31855 2 10.537 2 12C2 13.463 3.04727 14.6814 4.43304 14.9465M7 4.5C7 3.11929 8.11929 2 9.5 2C10.8807 2 12 3.11929 12 4.5V19.5C12 20.8807 10.8807 22 9.5 22C8.11929 22 7 20.8807 7 19.5C5.34315 19.5 4 18.1569 4 16.5C4 15.9313 4.15822 15.3996 4.43304 14.9465\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19.4999C18.6569 19.4999 20 18.1567 20 16.4999C20 15.9312 19.8418 15.3995 19.567 14.9464C20.9527 14.6813 22 13.4629 22 11.9999C22 10.5369 20.9527 9.31843 19.567 9.05338M17 19.4999C17 20.8806 15.8807 21.9999 14.5 21.9999C13.1193 21.9999 12 20.8806 12 19.4999L12 4.49988C12 3.11917 13.1193 1.99988 14.5 1.99988C15.8807 1.99988 17 3.11917 17 4.49988C18.6569 4.49988 20 5.84302 20 7.49988C20 8.06854 19.8418 8.60024 19.567 9.05338\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_CALC: const u8[:] = "<path d=\"M5.5 3V8M8 5.5L3 5.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8 16L4 20M8 20L4 16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20 6L16 6M20 18.5L16 18.5M20 15.5L16 15.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M22 12L2 12M12 22L12 2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_SPLIT_BRANCH: const u8[:] = "<path d=\"M7 19H13C15.8284 19 17.2426 19 18.1213 18.1213C19 17.2426 19 15.8284 19 13V10M19 10C19.7002 10 21.0085 11.9943 21.5 12.5M19 10C18.2998 10 16.9915 11.9943 16.5 12.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5 7L5 17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"5\" cy=\"5\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><circle cx=\"19\" cy=\"5\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><circle cx=\"5\" cy=\"19\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle>";
const SVG_HOURGLASS: const u8[:] = "<path d=\"M4 3H20M4 21H20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.5 3V5.03C5.5 6.27 6.08 7.44 7.06 8.2L12 12L16.94 8.2C17.92 7.44 18.5 6.27 18.5 5.03V3\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.5 21V18.97C5.5 17.73 6.08 16.56 7.06 15.8L12 12L16.94 15.8C17.92 16.56 18.5 17.73 18.5 18.97V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_LOOP: const u8[:] = "<path d=\"M16.3884 3L17.3913 3.97574C17.8393 4.41165 18.0633 4.62961 17.9844 4.81481C17.9056 5 17.5888 5 16.9552 5H9.19422C5.22096 5 2 8.13401 2 12C2 13.4872 2.47668 14.8662 3.2895 16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.61156 21L6.60875 20.0243C6.16074 19.5883 5.93673 19.3704 6.01557 19.1852C6.09441 19 6.4112 19 7.04478 19H14.8058C18.779 19 22 15.866 22 12C22 10.5128 21.5233 9.13383 20.7105 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_STOP_END: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><rect x=\"8.5\" y=\"8.5\" width=\"7\" height=\"7\" rx=\"1.8\" stroke=\"currentColor\" stroke-width=\"1.9\"></rect>";
const SVG_CURSOR_SELECT: const u8[:] = "<path d=\"M5.10772 14.3857L5.58594 7.91256C5.61875 7.46854 5.64642 7.05187 5.67232 6.66186C5.85017 3.98379 5.94481 2.55876 7.04807 2.10979C8.15132 1.66082 9.2022 2.61969 11.1771 4.42168C11.4647 4.68413 11.772 4.96446 12.1018 5.26093L16.9102 9.58273C18.2626 10.7983 18.9389 11.4062 18.9934 11.9885C19.0309 12.3882 18.9067 12.7862 18.6489 13.0924C18.2733 13.5385 17.3734 13.6473 15.5737 13.8647C14.8156 13.9563 14.4365 14.0021 14.2073 14.2038C14.0479 14.344 13.9376 14.5321 13.8925 14.7404C13.8277 15.0399 13.9707 15.3964 14.2567 16.1095L15.7394 19.8058C15.9107 20.2328 15.9963 20.4464 15.995 20.6429C15.9932 20.9078 15.8865 21.1609 15.6986 21.3462C15.5591 21.4837 15.3471 21.57 14.9232 21.7425C14.4993 21.915 14.2873 22.0013 14.0921 22C13.8292 21.9982 13.5778 21.8907 13.3939 21.7015C13.2574 21.561 13.1717 21.3475 13.0004 20.9204L11.5177 17.2241C11.2317 16.5111 11.0887 16.1545 10.8355 15.9844C10.6595 15.8662 10.4503 15.8081 10.239 15.8187C9.935 15.834 9.63074 16.0663 9.02224 16.5308C7.57763 17.6337 6.85532 18.1851 6.27746 18.1269C5.88085 18.0871 5.51701 17.8877 5.26831 17.574C4.90595 17.1169 4.9732 16.2065 5.10772 14.3857Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_COMMENT_TOOL: const u8[:] = "<path d=\"M8 13.5H16M8 8.5H12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M6.09881 19C4.7987 18.8721 3.82475 18.4816 3.17157 17.8284C2 16.6569 2 14.7712 2 11V10.5C2 6.72876 2 4.84315 3.17157 3.67157C4.34315 2.5 6.22876 2.5 10 2.5H14C17.7712 2.5 19.6569 2.5 20.8284 3.67157C22 4.84315 22 6.72876 22 10.5V11C22 14.7712 22 16.6569 20.8284 17.8284C19.6569 19 17.7712 19 14 19C13.4395 19.0125 12.9931 19.0551 12.5546 19.155C11.3562 19.4309 10.2465 20.0441 9.14987 20.5789C7.58729 21.3408 6.806 21.7218 6.31569 21.3651C5.37769 20.6665 6.29454 18.5019 6.5 17.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_FIT_VIEW: const u8[:] = "<path d=\"M3 4V20M21 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M15.6216 9L16.5002 9.87868C17.5002 10.8787 18.0002 11.3787 18.0002 12C18.0002 12.6213 17.5002 13.1213 16.5002 14.1213L15.6216 15M8.37892 9L7.50024 9.87868C6.50024 10.8787 6.00024 11.3787 6.00024 12C6.00024 12.6213 6.50024 13.1213 7.50024 14.1213L8.37892 15M6.37892 12H17.6216\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_DOC_MINI: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
const SVG_CHECK_SM: const u8[:] = "<path d=\"M4.5 12.5l4 4 11-11\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2.3\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum WorkflowNodeKind {
    Trigger,
    Agent,
    Tool,
    Logic,
    Action,
}

enum WorkflowCanvasTool {
    Select,
    Comment,
}

enum WorkflowRunTab {
    Payload,
    Triggers,
    Errors,
    Timeline,
    Runs,
}

fn workspace_name(idx: i64) -> const u8[:] {
    match idx % 3 {
        1 => "Acme",
        2 => "Fieldwork",
        _ => "Northwind",
    }
}

fn project_name(idx: i64) -> const u8[:] {
    match idx % 4 {
        1 => "Invoice reconciliation",
        2 => "Lead enrichment",
        3 => "Weekly usage digest",
        _ => "Customer onboarding",
    }
}

fn branch_name(idx: i64) -> const u8[:] {
    if (idx & 1) == 0 { "Main" } else { "Draft" }
}

fn account_app(idx: i64) -> const u8[:] {
    match idx % 6 {
        1 => "google drive",
        2 => "stripe",
        3 => "gmail",
        4 => "hubspot",
        5 => "database",
        _ => "slack",
    }
}

fn account_label(idx: i64) -> const u8[:] {
    match idx % 6 {
        1 => "Google Drive · ops-shared",
        2 => "Stripe · live-billing",
        3 => "Gmail · support@northwind.co",
        4 => "HubSpot · crm-sync",
        5 => "Postgres · primary-db",
        _ => "Slack · northwind-prod",
    }
}

fn agent_model_name(idx: i64) -> const u8[:] {
    match idx % 3 {
        1 => "GPT-4o",
        2 => "Gemini 2.5 Pro",
        _ => "Auto (Claude 3.7 Sonnet)",
    }
}

fn agent_model_short(idx: i64) -> const u8[:] {
    match idx % 3 {
        1 => "GPT-4o",
        2 => "Gemini",
        _ => "Auto",
    }
}

fn agent_tool_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "CRM lookup",
        1 => "Web search",
        2 => "Billing API",
        _ => "Slack directory",
    }
}

fn kind_badge_label(ui: kui_ui::Ui&, k: WorkflowNodeKind) -> const u8[:] {
    match k {
        Trigger => kui::tr(ui, "TRIGGER", "触发器"),
        Agent => kui::tr(ui, "AGENT", "智能体"),
        Tool => kui::tr(ui, "TOOL", "工具"),
        Logic => kui::tr(ui, "LOGIC", "逻辑"),
        Action => kui::tr(ui, "ACTION", "动作"),
    }
}

fn kind_bg(k: WorkflowNodeKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Trigger => p.accent_soft,
        Agent => p.purple.opacity(0.16),
        Tool => p.chip,
        Logic => p.orange.opacity(0.15),
        Action => p.green_soft,
    }
}

fn kind_fg(k: WorkflowNodeKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Trigger => p.blue,
        Agent => p.purple,
        Tool => p.muted,
        Logic => p.orange,
        Action => p.green_ink,
    }
}

fn render_node_glyph(ui: kui_ui::Ui&, node_type: const u8[:], size_px: f32, col: kgpui::Hsla) -> kui_ui::El {
    if node_type == "new-signup" { return kui::pro_svg(ui, SVG_USER_PLUS, size_px, 24.0, col); }
    if node_type == "document-upload" { return kui::pro_svg(ui, SVG_CLOUD_UPLOAD, size_px, 24.0, col); }
    if node_type == "schedule" { return kui::pro_icon(ui, kui::ProIcon.Calendar, size_px, col); }
    if node_type == "webhook-call" { return kui::pro_icon(ui,kui::ProIcon.Link,size_px,col); }
    if node_type == "webhook" { return kui::pro_svg(ui, SVG_WEBHOOK, size_px, 24.0, col); }
    if node_type == "ai-agent" { return kui::pro_svg(ui, SVG_BRAIN, size_px, 24.0, col); }
    if node_type == "http-request" { return kui::pro_icon(ui, kui::ProIcon.Globe, size_px, col); }
    if node_type == "calculation" { return kui::pro_svg(ui, SVG_CALC, size_px, 24.0, col); }
    if node_type == "file-parser" { return kui::pro_icon(ui, kui::ProIcon.PageDoc, size_px, col); }
    if node_type == "validation" { return kui::pro_icon(ui, kui::ProIcon.Shield, size_px, col); }
    if node_type == "merge" { return kui::pro_icon(ui,kui::ProIcon.GitBranch,size_px,col); }
    if node_type == "branch" { return kui::pro_svg(ui, SVG_SPLIT_BRANCH, size_px, 24.0, col); }
    if node_type == "wait" { return kui::pro_svg(ui, SVG_HOURGLASS, size_px, 24.0, col); }
    if node_type == "loop" { return kui::pro_svg(ui, SVG_LOOP, size_px, 24.0, col); }
    if node_type == "database" { return kui::pro_icon(ui, kui::ProIcon.Database, size_px, col); }
    if node_type == "notification" { return kui::pro_icon(ui, kui::ProIcon.Bell, size_px, col); }
    if node_type == "send-email" { return kui::pro_icon(ui, kui::ProIcon.Mail, size_px, col); }
    kui::pro_svg(ui, SVG_STOP_END, size_px, 24.0, col)
}

fn text(ui: kui_ui::Ui&, s: const u8[:], size: f32, ink: kgpui::Hsla) -> kui_ui::El {
    kui_ui::text_el(ui,s).text_size(size).text_color(ink).whitespace_nowrap()
}

fn button(ui: kui_ui::Ui&, id: u64, label: const u8[:], height: f32 = 28.0) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(label).tab_index(0).flex_none()
        .h(height).rounded(8.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
        .flex_row().items_center().justify_center().gap(6.0)
}

fn icon_btn(ui: kui_ui::Ui&, id: u64, label: const u8[:], icon: kui::ProIcon, size: f32 = 28.0) -> kui_ui::El {
    button(ui,id,label,size).w(size).child(kui::pro_icon(ui,icon,14.0,kui::pro_palette().muted))
}

fn edit_area(ui: kui_ui::Ui&, ed: const kui::Editor&, placeholder: const u8[:], fs: f32, h: f32,
             width: f32, title: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let focused = ui.is_focused(ed.id);
    let value: const u8[:] = if ed.value.len > 0 { ed.value } else { placeholder };
    let lh = fs*1.5;
    var field = kui_ui::div(ui).id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(placeholder).tab_index(0)
        .relative().cursor_text().w_full().min_h(h).flex_none().flex_col();
    let weight = if title { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular };
    if focused && ed.select_all { field = field.bg(p.accent_soft); }
    field = field.child(kui_ui::text_el(ui,value).w_full().flex_none().text_size(fs).font_weight(weight)
        .text_color(if ed.value.len > 0 { p.ink } else { p.muted }).line_height(lh));
    if focused && !ed.select_all {
        var x: f32 = 0.0;
        var y: f32 = 2.0;
        var at: i64 = 0;
        while at < min(ed.cursor,ed.value.len) {
            let cp,next = kui_ui::utf8_next(ed.value,at);
            let adv = kui_ui::char_advance_ratio(cp,kui_ui::FontFamily.Sans,weight)*fs;
            if cp == 10 || x+adv > width { x = 0.0; y += lh; }
            if cp != 10 { x += adv; }
            at = next;
        }
        field = field.child(kui_ui::div(ui).absolute().left(x).top(y).w(1.2).h(lh-4.0).bg(p.ink));
    }
    field
}

enum WorkflowPort { Out, Yes, No }
struct Template {
    node_type: const u8[:], label: const u8[:], kind: WorkflowNodeKind, sub: const u8[:], expr: const u8[:],
}
fn template_at(index: i64) -> Template {
    match index {
        0 => Template { node_type: "new-signup", label: "New signup", kind: WorkflowNodeKind.Trigger, sub: "When a user signs up", expr: "auth.user_created · Sign-up form" },
        1 => Template { node_type: "document-upload", label: "Document upload", kind: WorkflowNodeKind.Trigger, sub: "When a file is uploaded", expr: "drive.file_uploaded · .pdf, .docx" },
        2 => Template { node_type: "schedule", label: "Schedule", kind: WorkflowNodeKind.Trigger, sub: "Every weekday at 09:00 UTC", expr: "cron(0 9 * * 1-5)" },
        3 => Template { node_type: "webhook", label: "Webhook", kind: WorkflowNodeKind.Trigger, sub: "Incoming signed POST event", expr: "POST /hooks/customer-events" },
        4 => Template { node_type: "ai-agent", label: "AI Agent", kind: WorkflowNodeKind.Agent, sub: "Classifies and summarizes input", expr: "Classify customer tier and company size from signup context." },
        5 => Template { node_type: "http-request", label: "HTTP request", kind: WorkflowNodeKind.Tool, sub: "Fetch JSON from REST endpoint", expr: "GET https://api.clearbit.com/v2/companies/find" },
        6 => Template { node_type: "calculation", label: "Calculation", kind: WorkflowNodeKind.Tool, sub: "Compute derived score", expr: "seats * 24 + usage_tier" },
        7 => Template { node_type: "file-parser", label: "File parser", kind: WorkflowNodeKind.Tool, sub: "Extract structured sections", expr: "parse_document(file.url, format='markdown')" },
        8 => Template { node_type: "validation", label: "Validation", kind: WorkflowNodeKind.Tool, sub: "Verify required schema fields", expr: "require(user.email, company.domain)" },
        9 => Template { node_type: "branch", label: "Branch", kind: WorkflowNodeKind.Logic, sub: "plan = Pro", expr: "user.plan == \"Pro\"" },
        10 => Template { node_type: "merge", label: "Merge", kind: WorkflowNodeKind.Logic, sub: "Combine branch outputs", expr: "await_any(yes, no)" },
        11 => Template { node_type: "wait", label: "Wait", kind: WorkflowNodeKind.Logic, sub: "Pause for 15 minutes", expr: "sleep(15m)" },
        12 => Template { node_type: "loop", label: "Loop", kind: WorkflowNodeKind.Logic, sub: "For each item in batch", expr: "for item in payload.records" },
        13 => Template { node_type: "database", label: "Database", kind: WorkflowNodeKind.Action, sub: "Insert customer row", expr: "customers · insert" },
        14 => Template { node_type: "notification", label: "Notification", kind: WorkflowNodeKind.Action, sub: "#sales on Slack", expr: "New Pro signup: {{user.name}} from {{company.name}}" },
        15 => Template { node_type: "send-email", label: "Send email", kind: WorkflowNodeKind.Action, sub: "Welcome onboarding email", expr: "to: {{user.email}} · template: welcome-pro" },
        16 => Template { node_type: "webhook-call", label: "Webhook call", kind: WorkflowNodeKind.Action, sub: "Dispatch signed event", expr: "POST https://hooks.northwind.co/onboarding" },
        _ => Template { node_type: "end", label: "End", kind: WorkflowNodeKind.Action, sub: "Return workflow output", expr: "return { onboarded: true }" },
    }
}

struct WorkflowNode {
    id: u8[..64] = [],
    node_type: const u8[:] = "",
    kind: WorkflowNodeKind = WorkflowNodeKind.Trigger,
    title: u8[..256] = [],
    sub: const u8[:] = "",
    chip: const u8[:] = "Ready",
    app: const u8[:] = "",
    account: i64 = 0,
    model: i64 = 0,
    tools: i64[..4] = [],
    files: bool = false,
    expr: u8[..256] = [],
    sample_output: const u8[:] = "{\n  \"ok\": true\n}",
    enabled: bool = true,
    configured: bool = true,
    x: f32 = 0.0,
    y: f32 = 0.0,
}

fn node(id: const u8[:], tpl: Template, x: f32, y: f32) -> WorkflowNode {
    var n = WorkflowNode { node_type: tpl.node_type, kind: tpl.kind, sub: tpl.sub, x:x, y:y };
    n.id.append(id);
    n.title.append(tpl.label);
    n.expr.append(tpl.expr);
    if tpl.kind == WorkflowNodeKind.Agent { n.chip = "1 tool"; n.tools.push(0); }
    if tpl.kind == WorkflowNodeKind.Tool { n.chip = "GET"; }
    if tpl.node_type == "branch" { n.chip = "2 paths"; }
    if tpl.node_type == "notification" { n.app = "slack"; }
    if tpl.node_type == "send-email" { n.app = "gmail"; }
    if tpl.node_type == "document-upload" { n.app = "google drive"; }
    n
}

fn sample_nodes() -> WorkflowNode[..64] {
    var nodes: WorkflowNode[..64] = [];
    {
        var n = WorkflowNode { node_type: "new-signup", kind: WorkflowNodeKind.Trigger, x:0.0, y:0.0, sub: "When a user signs up", chip: "Ready",
            sample_output: "{\n  \"event\": \"auth.user_created\",\n  \"user\": { \"name\": \"Elena Rostova\", \"domain\": \"linear.app\" },\n  \"plan\": \"Pro\"\n}" };
        n.id.append("n1"); n.title.append("New signup");
        n.expr.append("auth.user_created · Sign-up form");
        nodes.push(n);
    }
    {
        var n = WorkflowNode { node_type: "document-upload", kind: WorkflowNodeKind.Trigger, x:320.0, y:0.0, sub: "Choose where events come from", chip: "Not configured",
            sample_output: "{\n  \"warning\": \"Select an upload bucket or Google Drive folder\"\n}" };
        n.id.append("n2"); n.title.append("Document upload");
        n.expr.append("drive.file_uploaded · .pdf, .docx");
        n.configured = false; n.files = true;
        nodes.push(n);
    }
    {
        var n = WorkflowNode { node_type: "ai-agent", kind: WorkflowNodeKind.Agent, x:0.0, y:150.0, sub: "Classifies plan and size", chip: "2 tools",
            sample_output: "{\n  \"segment\": \"Growth\",\n  \"seats_estimate\": 65,\n  \"plan\": \"Pro\",\n  \"confidence\": 0.96\n}" };
        n.id.append("n3"); n.title.append("Classify customer");
        n.expr.append("Classify {{user.domain}} into segment (Startup, Growth, Enterprise) and verify plan tier.");
        n.tools.push(0); n.tools.push(1);
        nodes.push(n);
    }
    {
        var n = WorkflowNode { node_type: "http-request", kind: WorkflowNodeKind.Tool, x:0.0, y:300.0, sub: "Looks the company up by its domain", chip: "GET",
            sample_output: "{\n  \"company\": { \"name\": \"Linear\", \"employees\": 80, \"country\": \"US\" }\n}" };
        n.id.append("n4"); n.title.append("Enrich company");
        n.expr.append("GET api.clearbit.com/v2/companies/find?domain={{user.domain}}");
        nodes.push(n);
    }
    {
        var n = WorkflowNode { node_type: "branch", kind: WorkflowNodeKind.Logic, x:0.0, y:450.0, sub: "plan = Pro", chip: "2 paths",
            sample_output: "{\n  \"matched\": true,\n  \"port\": \"yes\"\n}" };
        n.id.append("n5"); n.title.append("Branch");
        n.expr.append("Yes → Notify team · No → Create record");
        nodes.push(n);
    }
    {
        var n = WorkflowNode { node_type: "notification", kind: WorkflowNodeKind.Action, x:-160.0, y:600.0, sub: "#sales on Slack", chip: "Ready",
            sample_output: "{\n  \"channel\": \"#sales\",\n  \"ts\": \"1732349102.0042\",\n  \"delivered\": true\n}" };
        n.id.append("n6"); n.title.append("Notify team");
        n.expr.append("New Pro signup: {{user.name}} from {{company.name}}");
        n.app = "slack";
        nodes.push(n);
    }
    {
        var n = WorkflowNode { node_type: "database", kind: WorkflowNodeKind.Action, x:160.0, y:600.0, sub: "Adds the customer", chip: "Ready",
            sample_output: "{\n  \"table\": \"customers\",\n  \"inserted_id\": \"cus_94f81a\"\n}" };
        n.id.append("n7"); n.title.append("Create record");
        n.expr.append("customers · insert");
        n.account = 5;
        nodes.push(n);
    }
    nodes
}
fn trimmed(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi = s.len;
    while lo < hi && s[lo] <= 32 { lo += 1; }
    while hi > lo && s[hi-1] <= 32 { hi -= 1; }
    s[lo..hi]
}

enum WorkflowBuilderEvent { Navigate, ProjectChanged, BranchChanged, Published, SelectNode, NodeAdded, NodeUpdated, NodeDeleted, RunStarted, RunFinished }
enum Menu { None, Org, Project, Branch, Account, Model }
struct Change {
    kind: WorkflowBuilderEvent,
    id: u8[..64] = [],
    value: i64 = 0,
    steps: i64 = 0,
}
struct WorkflowEdge {
    id: i64,
    src: i64,
    port: WorkflowPort = WorkflowPort.Out,
    dst: i64,
}
struct Step {
    id: u8[..64] = [],
    title: u8[..256] = [],
    kind: WorkflowNodeKind = WorkflowNodeKind.Trigger,
    incoming: i64 = -1,
    ms: i64 = 0,
    credits: i64 = 0,
}
struct Run {
    number: i64 = 0,
    steps: Step[..32] = [],
    total_ms: i64 = 0,
    total_credits: i64 = 0,
}
struct Pin { x: f32, y: f32, body: u8[..256] = [] }
struct Drag {
    target: i64 = -2,
    x: f32 = 0.0, y: f32 = 0.0,
    start_x: f32 = 0.0, start_y: f32 = 0.0,
    moved: bool = false,
}

struct WorkflowBuilderScreen {
    id_str: const u8[:],
    shell: kui::AppShell = kui::AppShell { id_str:"workflow-shell",preset:kui::AppShellPreset.Agent,active_nav:0,side_cards:false,sidebar_width:272.0,has_work_area:false,panel_open:false },
    active_nav: i64 = 0,
    workspace: const u8[:] = "Northwind",
    project: const u8[:] = "Customer onboarding",
    branch: const u8[:] = "Main",
    user_name: const u8[:] = "Alex Morgan",
    user_email: const u8[:] = "alex@northwind.co",
    standalone: bool = false,
    empty: bool = false,
    loading: bool = false,
    nodes: WorkflowNode[..64] = [],
    edges: WorkflowEdge[..128] = [],
    comments: Pin[..32] = [],
    selected_node: i64 = -1,
    last_node: i64 = -1,
    selected_edge: i64 = -1,
    open_comment: i64 = -1,
    picker: i64 = -1,
    last_picker: i64 = -1,
    port: WorkflowPort = WorkflowPort.Out,
    next_node: i64 = 8,
    next_edge: i64 = 6,
    menu: Menu = Menu.None,
    tool: WorkflowCanvasTool = WorkflowCanvasTool.Select,
    palette_open: bool = true,
    published: bool = false,
    toast: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    tested: i64 = -1,
    drag: Drag = Drag {},
    zoom: f32 = 0.94,
    pan_x: f32 = 402.16,
    pan_y: f32 = 76.0,
    cw: f32 = 880.0, ch: f32 = 560.0,
    run_panel_open: bool = false,
    run_tab: WorkflowRunTab = WorkflowRunTab.Runs,
    running: bool = false,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    order: Step[..32] = [],
    runs: Run[..12] = [],
    run_count: i64 = 0,
    events: Change[..32] = [],
    title: kui::Editor = kui::Editor {id:0},
    expr: kui::Editor = kui::Editor {id:0,mode:kui::InputMode.Multi},
    search: kui::Editor = kui::Editor {id:0,mode:kui::InputMode.Search},
    comment: kui::Editor = kui::Editor {id:0,mode:kui::InputMode.Multi},
}

fn act(base: u64, key: const u8[:], index: i64 = -1) -> u64 {
    let id = kui_ui::eid_child(base,key);
    if index < 0 { id } else { kui_ui::eid_index(id,index) }
}

fn new(id: const u8[:] = "workflow-builder") -> WorkflowBuilderScreen {
    var st = WorkflowBuilderScreen { id_str:id, nodes:sample_nodes() };
    let base = kui_ui::eid_hash(id);
    st.title.id = act(base,"title");
    st.expr.id = act(base,"expr");
    st.search.id = act(base,"query");
    st.comment.id = act(base,"comment-body");
    st.edges.push(WorkflowEdge { id:1,src:0,dst:2 });
    st.edges.push(WorkflowEdge { id:2,src:2,dst:3 });
    st.edges.push(WorkflowEdge { id:3,src:3,dst:4 });
    st.edges.push(WorkflowEdge { id:4,src:4,dst:5,port:WorkflowPort.Yes });
    st.edges.push(WorkflowEdge { id:5,src:4,dst:6,port:WorkflowPort.No });
    st
}

fn with_standalone(st: WorkflowBuilderScreen, v: bool) -> WorkflowBuilderScreen { WorkflowBuilderScreen {standalone:v,..st} }
fn with_workspace(st: WorkflowBuilderScreen, v: const u8[:]) -> WorkflowBuilderScreen { WorkflowBuilderScreen {workspace:v,..st} }
fn with_project(st: WorkflowBuilderScreen, v: const u8[:]) -> WorkflowBuilderScreen { WorkflowBuilderScreen {project:v,..st} }
fn with_branch(st: WorkflowBuilderScreen, v: const u8[:]) -> WorkflowBuilderScreen { WorkflowBuilderScreen {branch:v,..st} }
fn with_user(st: WorkflowBuilderScreen, name: const u8[:], email: const u8[:]) -> WorkflowBuilderScreen {
    WorkflowBuilderScreen {user_name:name,user_email:email,..st}
}
fn with_loading(st: WorkflowBuilderScreen, value: bool) -> WorkflowBuilderScreen { WorkflowBuilderScreen {loading:value,..st} }
fn with_empty(st: WorkflowBuilderScreen, value: bool) -> WorkflowBuilderScreen { WorkflowBuilderScreen {empty:value,..st} }

fn node_index(st: const WorkflowBuilderScreen&, id: const u8[:]) -> i64 {
    for j in 0..st.nodes.len { if st.nodes[j].id == id { return j; } }
    -1
}

fn emit(st: WorkflowBuilderScreen&, kind: WorkflowBuilderEvent, idx: i64 = -1, value: i64 = 0, steps: i64 = 0) {
    if st.events.len == 32 { return; }
    var event = Change { kind:kind,value:value,steps:steps };
    if idx >= 0 && idx < st.nodes.len { event.id = st.nodes[idx].id; }
    st.events.push(event);
}

fn select_node(st: WorkflowBuilderScreen&, i: i64) {
    if i < -1 || i >= st.nodes.len { return; }
    st.selected_node = i;
    st.selected_edge = -1;
    st.picker = -1;
    st.tested = -1;
    st.menu = Menu.None;
    if i < 0 { return; }
    st.last_node = i;
    st.title.set_text(st.nodes[i].title);
    st.expr.set_text(st.nodes[i].expr);
    st.emit(WorkflowBuilderEvent.SelectNode,i);
}

fn with_nodes(st: WorkflowBuilderScreen&, items: const WorkflowNode[:]) -> bool {
    if items.len > 64 { return false; }
    for i in 0..items.len {
        if items[i].id.len == 0 { return false; }
        for j in 0..i { if items[i].id == items[j].id { return false; } }
    }
    st.nodes.clear();
    st.nodes.append(items);
    st.edges.clear();
    st.next_node = items.len+1;
    st.select_node(-1);
    st.last_node = -1;
    st.last_picker = -1;
    st.drag = Drag {};
    true
}

fn with_edges(st: WorkflowBuilderScreen&, items: const WorkflowEdge[:]) -> bool {
    if items.len > 128 { return false; }
    for i in 0..items.len {
        let edge = items[i];
        if edge.src < 0 || edge.dst < 0 || edge.src >= st.nodes.len || edge.dst >= st.nodes.len || edge.id < 0 { return false; }
        for j in 0..i { if edge.id == items[j].id { return false; } }
    }
    st.edges.clear(); st.edges.append(items);
    for edge in items { st.next_edge = max(st.next_edge,edge.id+1); }
    st.selected_edge = -1;
    true
}

fn has_port(st: const WorkflowBuilderScreen&, idx: i64, port: WorkflowPort) -> bool {
    for edge in st.edges { if edge.src == idx && edge.port == port { return true; } }
    false
}

fn add_node_from_template(st: WorkflowBuilderScreen&, tpl: Template, after: i64 = -1, port: WorkflowPort = WorkflowPort.Out) -> i64 {
    if st.nodes.len >= 64 || after >= st.nodes.len { return -1; }
    let src = if after >= 0 { after } else { st.selected_node };
    let connect = after >= 0 || (src >= 0 && tpl.kind != WorkflowNodeKind.Trigger && !st.has_port(src,WorkflowPort.Out));
    if connect && st.edges.len == 128 { return -1; }
    var x: f32 = 0.0;
    var y: f32 = 0.0;
    if src >= 0 {
        x = st.nodes[src].x;
        y = st.nodes[src].y+150.0;
        if after >= 0 && port != WorkflowPort.Out { x += if port == WorkflowPort.Yes { -160.0 } else { 160.0 }; }
    } else {
        for n in st.nodes { y = max(y,n.y+150.0); }
    }
    while st.node_index(str("n",st.next_node)) >= 0 { st.next_node += 1; }
    let idx = st.nodes.len;
    st.nodes.push(node(str("n",st.next_node),tpl,x,y));
    st.next_node += 1;
    if connect {
        st.edges.push(WorkflowEdge { id:st.next_edge,src:src,port:port,dst:idx });
        st.next_edge += 1;
    }
    st.empty = false;
    st.select_node(idx);
    st.emit(WorkflowBuilderEvent.NodeAdded,idx);
    idx
}

fn remove_edge(st: WorkflowBuilderScreen&, i: i64) {
    if i < 0 || i >= st.edges.len { return; }
    for j in i+1..st.edges.len { st.edges[j-1] = st.edges[j]; }
    st.edges.pop();
    st.selected_edge = -1;
}

fn delete_node(st: WorkflowBuilderScreen&, idx: i64) -> bool {
    if idx < 0 || idx >= st.nodes.len { return false; }
    st.emit(WorkflowBuilderEvent.NodeDeleted,idx);
    for j in idx+1..st.nodes.len { st.nodes[j-1] = st.nodes[j]; }
    st.nodes.pop();
    var count: i64 = 0;
    for e in st.edges {
        if e.src == idx || e.dst == idx { continue; }
        st.edges[count] = e;
        if e.src > idx { st.edges[count].src -= 1; }
        if e.dst > idx { st.edges[count].dst -= 1; }
        count += 1;
    }
    while st.edges.len > count { st.edges.pop(); }
    let sel = st.selected_node;
    if idx == sel { st.select_node(-1); st.last_node = -1; }
    if idx < sel { st.selected_node -= 1; }
    st.last_node = st.selected_node;
    st.picker = -1; st.last_picker = -1; st.selected_edge = -1; st.drag = Drag {};
    true
}

// Follow the first configured trigger, keep routing through disabled steps,
// and stop on cycles. The Rust traversal visits at most 32 nodes.
fn build_execution_plan(st: const WorkflowBuilderScreen&) -> Step[..32] {
    var result: Step[..32] = [];
    if st.empty { return result; }
    var cur: i64 = -1;
    for i in 0..st.nodes.len {
        let n .= st.nodes[i];
        if !n.enabled { continue; }
        if cur < 0 { cur = i; }
        if n.kind == WorkflowNodeKind.Trigger && n.configured { cur = i; break; }
    }
    var seen: bool[64] = [false;64];
    var visited: i64 = 0;
    var incoming: i64 = -1;
    while cur >= 0 && cur < st.nodes.len && !seen[cur] && visited < 32 {
        seen[cur] = true;
        visited += 1;
        let n .= st.nodes[cur];
        if n.enabled {
            var step = Step {id:n.id,title:n.title,kind:n.kind,incoming:incoming};
            match n.kind {
                Trigger => { step.ms = 12; },
                Agent => { step.ms = 640; step.credits = 18; },
                Tool => { step.ms = 184; step.credits = 2; },
                Logic => { step.ms = 4; },
                Action => { step.ms = 92; step.credits = 1; },
            }
            result.push(step);
        }
        var next: i64 = -1;
        for edge in st.edges {
            if edge.src != cur { continue; }
            if next < 0 || edge.port != WorkflowPort.No {
                next = edge.dst;
                incoming = edge.id;
            }
            if edge.port != WorkflowPort.No { break; }
        }
        cur = next;
    }
    result
}

fn finalize_run(st: WorkflowBuilderScreen&) {
    st.running = false;
    if st.order.len == 0 { return; }
    var record = Run {number:104+st.run_count};
    for step in st.order {
        let i = st.node_index(step.id);
        if i < 0 { continue; }
        record.steps.push(Step {title:st.nodes[i].title,..step});
        record.total_ms += step.ms;
        record.total_credits += step.credits;
    }
    if st.runs.len < 12 { st.runs.push(Run {}); }
    var at = st.runs.len-1;
    while at > 0 { st.runs[at] = st.runs[at-1]; at -= 1; }
    st.runs[0] = record;
    st.run_count += 1;
    st.emit(WorkflowBuilderEvent.RunFinished,-1,record.total_ms,record.steps.len);
}

fn start_test_run(st: WorkflowBuilderScreen&, reduced: bool = false) {
    if st.empty || st.loading { return; }
    let plan = st.build_execution_plan();
    if plan.len == 0 { return; }
    st.order = plan;
    st.run_panel_open = true;
    st.run_tab = WorkflowRunTab.Runs;
    st.menu = Menu.None;
    st.picker = -1;
    st.running = true;
    st.clock.restart(false);
    st.emit(WorkflowBuilderEvent.RunStarted);
    if reduced || kui::disabled_motion() { st.finalize_run(); }
}

fn fit_to_view(st: WorkflowBuilderScreen&) {
    if st.nodes.len == 0 { st.zoom = 1.0; st.pan_x = 320.0; st.pan_y = 80.0; return; }
    let left: f32 = if st.palette_open && st.cw > 640.0 { 236.0 } else { 24.0 };
    let right: f32 = if st.selected_node >= 0 && st.cw > 760.0 { 340.0 } else { 24.0 };
    let w = max(240.0,st.cw-left-right);
    let h = max(220.0,st.ch-128.0);
    var x = st.nodes[0].x;
    var y = st.nodes[0].y-20.0;
    var x2 = x+272.0;
    var y2 = y+154.0;
    for n in st.nodes {
        x = min(x,n.x); y = min(y,n.y-20.0);
        x2 = max(x2,n.x+272.0); y2 = max(y2,n.y+134.0);
    }
    st.zoom = round(100.0*kui_ui::clampf(min(w/(x2-x),h/(y2-y)),0.55,1.0))/100.0;
    st.pan_x = left+(w-(x2-x)*st.zoom)*0.5-x*st.zoom;
    st.pan_y = 64.0+(h-(y2-y)*st.zoom)*0.5-y*st.zoom;
}

fn set_loading(st: WorkflowBuilderScreen&, value: bool) {
    st.loading = value;
    if value { st.running = false; st.order.clear(); }
}
fn set_empty(st: WorkflowBuilderScreen&, value: bool) {
    st.empty = value;
    if value { st.select_node(-1); st.running = false; st.order.clear(); }
}
fn step_zoom(st: WorkflowBuilderScreen&, delta: f32) {
    st.zoom = round(100.0*kui_ui::clampf(st.zoom+delta,0.45,1.4))/100.0;
}

fn open_picker(st: WorkflowBuilderScreen&, ui: kui_ui::Ui&, idx: i64, port: WorkflowPort) {
    st.picker = idx;
    st.last_picker = idx;
    st.port = port;
    st.search.set_text("");
    ui.set_focus(st.search.id,true);
}

fn key_input(st: WorkflowBuilderScreen&, ui: kui_ui::Ui&) -> bool {
    let sel = st.selected_node;
    let editing = ui.is_focused(st.title.id) || ui.is_focused(st.expr.id) || ui.is_focused(st.search.id) || ui.is_focused(st.comment.id);
    for e in ui.events {
        if e.kind != kui_ui::UiEventKind.KeyDown && e.kind != kui_ui::UiEventKind.TextInput { continue; }
        let key = ui.event_key_name(e);
        if (e.ctrl || e.meta) && (key == "Return" || key == "Enter") { st.start_test_run(ui.reduced_motion); return true; }
        if key == "Escape" {
            if st.menu != Menu.None { st.menu = Menu.None; }
            else if st.picker >= 0 { st.picker = -1; ui.clear_focus(); }
            else if st.open_comment >= 0 { st.open_comment = -1; ui.clear_focus(); }
            else if sel >= 0 { st.select_node(-1); ui.clear_focus(); }
            else if st.run_panel_open { st.run_panel_open = false; }
            else { st.tool = WorkflowCanvasTool.Select; }
            return true;
        }
        if editing || e.ctrl || e.meta { continue; }
        if key == "v" || key == "V" { st.tool = WorkflowCanvasTool.Select; }
        else if key == "c" || key == "C" { st.tool = WorkflowCanvasTool.Comment; }
        else if key == "r" || key == "R" { st.start_test_run(ui.reduced_motion); }
        else if key == "=" || key == "+" { st.step_zoom(0.10); }
        else if key == "-" { st.step_zoom(-0.10); }
        else if key == "!" || (key == "1" && e.shift) { st.fit_to_view(); }
        else if (key == "a" || key == "A") && sel >= 0 {
            var port = WorkflowPort.Out;
            if st.nodes[sel].node_type == "branch" {
                port = if st.has_port(sel,WorkflowPort.Yes) { WorkflowPort.No } else { WorkflowPort.Yes };
            }
            st.open_picker(ui,sel,port);
        } else if key == "Delete" || key == "Backspace" {
            if sel >= 0 { let _ = st.delete_node(sel); } else { st.remove_edge(st.selected_edge); }
        } else if e.alt && sel >= 0 {
            let step: f32 = if e.shift { 50.0 } else { 10.0 };
            if key == "Left" { st.nodes[sel].x -= step; }
            if key == "Right" { st.nodes[sel].x += step; }
            if key == "Up" { st.nodes[sel].y -= step; }
            if key == "Down" { st.nodes[sel].y += step; }
        } else if key == "Up" || key == "Down" {
            if sel < 0 { st.select_node(0); }
            else {
                for edge in st.edges {
                    if key == "Down" && edge.src == sel { st.select_node(edge.dst); break; }
                    if key == "Up" && edge.dst == sel { st.select_node(edge.src); break; }
                }
            }
        } else { continue; }
        return true;
    }
    false
}

fn source_name(index: i64) -> const u8[:] {
    if index == 0 { "Google Drive" } else if index == 1 { "S3 Uploads" } else { "Portal Form" }
}

fn menu_for(i: i64) -> Menu {
    match i { 0 => Menu.Org, 1 => Menu.Project, 2 => Menu.Branch, 3 => Menu.Account, _ => Menu.Model }
}

fn update_fields(st: WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64) {
    let idx = st.selected_node;
    if st.picker >= 0 { let _ = kui::edit_input(st.search,ui); }
    if st.open_comment >= 0 {
        let j = st.open_comment;
        if kui::edit_input(st.comment,ui,false,true) == kui::EditEvent.Changed { st.comments[j].body = st.comment.value; }
        if ui.was_clicked(act(base,"resolve")) {
            for i in j+1..st.comments.len { st.comments[i-1] = st.comments[i]; }
            st.comments.pop();
            st.open_comment = -1;
        }
        if ui.was_clicked(act(base,"pin-close")) { st.open_comment = -1; }
    }
    for i in 0..5 {
        if ui.was_clicked(act(base,"menu",i)) {
            let next = menu_for(i);
            st.menu = if st.menu == next { Menu.None } else { next };
            return;
        }
    }
    if st.menu != Menu.None {
        for j in 0..6 {
            if !ui.was_clicked(act(base,"option",j)) { continue; }
            if st.menu == Menu.Org { st.workspace = workspace_name(j); st.shell.workspace_idx = 0; }
            if st.menu == Menu.Project { st.project = project_name(j); st.emit(WorkflowBuilderEvent.ProjectChanged,-1,j); }
            if st.menu == Menu.Branch { st.branch = branch_name(j); st.emit(WorkflowBuilderEvent.BranchChanged,-1,j); }
            if idx >= 0 && (st.menu == Menu.Account || st.menu == Menu.Model) {
                let n .= st.nodes[idx];
                if st.menu == Menu.Model { n.model = j; }
                else {
                    n.account = j;
                    n.app = if j == 5 { "" } else { account_app(j) };
                    n.configured = true;
                    if n.chip == "Not configured" { n.chip = "Ready"; }
                }
                st.emit(WorkflowBuilderEvent.NodeUpdated,idx);
            }
            st.menu = Menu.None;
            return;
        }
        if ui.clicked_eid != 0 { st.menu = Menu.None; }
    }
    if idx < 0 { return; }
    if ui.was_clicked(act(base,"inspect-close")) { st.select_node(-1); return; }
    if ui.was_clicked(act(base,"trash")) || ui.was_clicked(act(base,"delete")) { let _ = st.delete_node(idx); return; }
    for i in 0..st.edges.len {
        if ui.was_clicked(act(base,"unlink",i)) { st.remove_edge(i); return; }
    }
    if ui.was_clicked(act(base,"test")) { st.tested = idx; }
    var changed = false;
    let n .= st.nodes[idx];
    if kui::edit_input(st.title,ui) == kui::EditEvent.Changed {
        let value = trimmed(st.title.value);
        if value.len > 0 { n.title.clear(); n.title.append(value); changed = true; }
    }
    if kui::edit_input(st.expr,ui,false,true) == kui::EditEvent.Changed { n.expr = st.expr.value; changed = true; }
    if ui.was_clicked(act(base,"enable")) { n.enabled = !n.enabled; changed = true; }
    for j in 0..3 {
        if ui.was_clicked(act(base,"source",j)) {
            n.configured = true;
            n.chip = "Ready";
            n.sub = if j == 0 { "From Google Drive" } else if j == 1 { "From S3 Uploads" } else { "From Portal Form" };
            n.app = "google drive";
            changed = true;
        }
    }
    for j in 0..4 {
        if ui.was_clicked(act(base,"agent-tool",j)) {
            var pos: i64 = -1;
            for k in 0..n.tools.len { if n.tools[k] == j { pos = k; } }
            if pos < 0 { n.tools.push(j); }
            else {
                for k in pos+1..n.tools.len { n.tools[k-1] = n.tools[k]; }
                n.tools.pop();
            }
            n.chip = match n.tools.len { 0 => "0 tools", 1 => "1 tools", 2 => "2 tools", 3 => "3 tools", _ => "4 tools" };
            changed = true;
        }
    }
    if changed { st.emit(WorkflowBuilderEvent.NodeUpdated,idx); }
}

fn set_comment(st: WorkflowBuilderScreen&, ui: kui_ui::Ui&, index: i64) {
    st.open_comment = index;
    if index < 0 { return; }
    st.comment.set_text(st.comments[index].body);
    ui.set_focus(st.comment.id);
}

fn pointer_input(st: WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64) {
    let canvas = act(base,"canvas");
    let b = ui.bounds_of(canvas);
    var down = false;
    for e in ui.events {
        if e.kind == kui_ui::UiEventKind.MouseDown && e.button == 1 { down = true; }
        if e.kind == kui_ui::UiEventKind.MouseWheel && b.contains(ui.mouse_pos) {
            if ui.bounds_of(act(base,"palette")).contains(ui.mouse_pos) || ui.bounds_of(act(base,"inspector")).contains(ui.mouse_pos)
                || ui.bounds_of(act(base,"picker")).contains(ui.mouse_pos) { continue; }
            if e.ctrl || e.meta { st.step_zoom(e.dy*0.036); }
            else { st.pan_x += e.dx*18.0; st.pan_y += e.dy*18.0; }
        }
    }
    for j in 0..st.comments.len {
        if ui.was_clicked(act(base,"pin",j)) { st.set_comment(ui,if st.open_comment == j { -1 } else { j }); return; }
    }
    if down && (ui.is_pressed(canvas) || ui.was_clicked(canvas)) {
        st.menu = Menu.None;
        st.picker = -1;
        if st.tool == WorkflowCanvasTool.Comment {
            if st.comments.len < 32 {
                var pin = Pin {x:(ui.mouse_pos.x-b.origin.x-st.pan_x)/st.zoom,y:(ui.mouse_pos.y-b.origin.y-st.pan_y)/st.zoom};
                pin.body.append("Check retry policy before going live");
                st.comments.push(pin);
                st.set_comment(ui,st.comments.len-1);
                st.tool = WorkflowCanvasTool.Select;
            }
            return;
        }
        st.open_comment = -1;
        if ui.mouse_down_left {
            st.drag = Drag {target:-1,x:st.pan_x,y:st.pan_y,start_x:ui.drag_start.x,start_y:ui.drag_start.y};
        }
    }
    for i in 0..st.nodes.len {
        let id = act(base,"node",i);
        let n .= st.nodes[i];
        if down && ui.is_pressed(id) {
            st.drag = Drag {target:i,x:n.x,y:n.y,start_x:ui.drag_start.x,start_y:ui.drag_start.y};
        } else if ui.was_clicked(id) && st.drag.target == -2 { st.select_node(i); }
        for k in 0..3 {
            if ui.was_clicked(act(base,"add-port",i*3+k)) {
                st.open_picker(ui,i,if k == 0 { WorkflowPort.Out } else if k == 1 { WorkflowPort.Yes } else { WorkflowPort.No });
                return;
            }
        }
    }
    if st.drag.target == -2 { return; }
    let d .= st.drag;
    let dx = ui.mouse_pos.x-d.start_x;
    let dy = ui.mouse_pos.y-d.start_y;
    if d.target == -1 { st.pan_x = d.x+dx; st.pan_y = d.y+dy; }
    else if d.moved || dx*dx+dy*dy > 16.0 {
        d.moved = true;
        st.nodes[d.target].x = d.x+dx/st.zoom;
        st.nodes[d.target].y = d.y+dy/st.zoom;
    }
    if !ui.mouse_down_left {
        if d.target >= 0 && !d.moved { st.select_node(d.target); }
        st.drag = Drag {};
    }
}

fn tab_at(i: i64) -> WorkflowRunTab {
    match i { 0 => WorkflowRunTab.Payload, 1 => WorkflowRunTab.Triggers, 2 => WorkflowRunTab.Errors, 3 => WorkflowRunTab.Timeline, _ => WorkflowRunTab.Runs }
}

fn update(st: WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64) {
    if st.key_input(ui) { return; }
    st.update_fields(ui,base);
    if ui.was_clicked(act(base,"new-trigger")) { let _ = st.add_node_from_template(template_at(0)); return; }
    if ui.was_clicked(act(base,"publish")) {
        st.published = !st.published;
        st.toast.restart(false);
        st.emit(WorkflowBuilderEvent.Published,-1,if st.published { 1 } else { 0 });
    }
    if ui.was_clicked(act(base,"toggle")) || ui.was_clicked(act(base,"palette-close")) { st.palette_open = !st.palette_open; }
    if ui.was_clicked(act(base,"select")) { st.tool = WorkflowCanvasTool.Select; }
    if ui.was_clicked(act(base,"comment")) { st.tool = WorkflowCanvasTool.Comment; }
    if ui.was_clicked(act(base,"fit")) { st.fit_to_view(); }
    if ui.was_clicked(act(base,"minus")) { st.step_zoom(-0.10); }
    if ui.was_clicked(act(base,"reset")) { st.zoom = 1.0; }
    if ui.was_clicked(act(base,"plus")) { st.step_zoom(0.10); }
    if ui.was_clicked(act(base,"start")) || ui.was_clicked(act(base,"run")) || ui.was_clicked(act(base,"rerun")) { st.start_test_run(ui.reduced_motion); }
    if ui.was_clicked(act(base,"close-run")) { st.run_panel_open = false; }
    for i in 0..5 { if ui.was_clicked(act(base,"tab",i)) { st.run_tab = tab_at(i); } }
    for j in 0..18 {
        let from_picker = st.picker >= 0 && ui.was_clicked(act(base,"pick",j));
        if from_picker || ui.was_clicked(act(base,"template",j)) {
            let _ = st.add_node_from_template(template_at(j),if from_picker { st.picker } else { -1 },if from_picker { st.port } else { WorkflowPort.Out });
            ui.clear_focus();
            return;
        }
    }
    for i in 0..st.nodes.len { if ui.was_clicked(act(base,"run-row",i)) { st.select_node(i); return; } }
    if !st.loading { st.pointer_input(ui,base); }
}
fn port_x(port: WorkflowPort) -> f32 {
    match port { Out => 136.0, Yes => 80.0, No => 192.0 }
}

struct Wire {
    x: f32, y: f32, tx: f32, ty: f32, bend: f32,
}

fn wire(st: const WorkflowBuilderScreen&, e: WorkflowEdge) -> Wire {
    let a .= st.nodes[e.src];
    let b .= st.nodes[e.dst];
    let y = st.pan_y+(a.y+110.0)*st.zoom;
    let ty = st.pan_y+b.y*st.zoom;
    Wire { x:st.pan_x+(a.x+port_x(e.port))*st.zoom,y:y,tx:st.pan_x+(b.x+136.0)*st.zoom,ty:ty,bend:max(abs(ty-y)*0.5,22.0*st.zoom) }
}

fn point_at(c: Wire, t: f32) -> kgpui::Point {
    let u = 1.0-t;
    let f = t*t*(3.0-2.0*t);
    kui_ui::point(c.x+(c.tx-c.x)*f,c.y+(c.ty-c.y)*f+3.0*u*t*(u-t)*c.bend)
}

fn trace(c: Wire, dl: kui_ui::DrawList&, a: f32, b: f32, color: kgpui::Hsla, width: f32, pulse: bool) {
    var pb = kui_ui::PathBuilder { .. };
    let steps: i64 = if pulse { 12 } else { 24 };
    pb.move_to(c.point_at(a));
    for j in 1..steps+1 { pb.line_to(c.point_at(a+(b-a)*j/steps)); }
    pb.stroke_into(dl,width,color,true);
    if pulse {
        let pt = c.point_at(b);
        pb.reset();
        pb.add_circle(pt.x,pt.y,3.5,16);
        pb.fill_into(dl,color);
    }
}

fn backdrop(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, stage: i64, frac: f32, p: kui::ProPalette) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let dot = if p.dark { kui_ui::rgb(0xffffff).opacity(0.12) } else { kui_ui::rgb(0).opacity(0.15) };
    let rest = if p.dark { kui_ui::rgb(0xffffff).opacity(0.22) } else { kui_ui::rgb(0).opacity(0.20) };
    let step = kui_ui::clampf(20.0*st.zoom,11.0,32.0);
    var x = st.pan_x-floor(st.pan_x/step)*step;
    while x < st.cw {
        var y = st.pan_y-floor(st.pan_y/step)*step;
        while y < st.ch {
            pb.reset();
            pb.add_rect(x,y,1.5,1.5); pb.fill_into(dl,dot);
            y += step;
        }
        x += step;
    }
    if !st.empty {
        for e in st.edges {
            let c = st.wire(e);
            let ink = kind_fg(st.nodes[e.src].kind,p);
            var finished = false;
            var active = false;
            for j in 0..st.order.len {
                if st.order[j].incoming != e.id { continue; }
                finished = j < stage;
                active = j == stage;
            }
            let color = if st.loading { rest.opacity(0.12) } else if finished { ink.opacity(0.75) } else { rest };
            c.trace(dl,0.0,1.0,color,if finished { 1.7 } else { 1.3 },false);
            if active && !st.loading && !ui.reduced_motion && !kui::disabled_motion() {
                let head = min(1.0,frac*1.35);
                if head > 0.02 { c.trace(dl,max(0.0,head-0.35),head,ink,2.4,true); }
            }
        }
    }
    kui_ui::canvas_el(ui,st.cw,st.ch,dl.vertices).absolute().inset_0()
}

fn tag(ui: kui_ui::Ui&, s: const u8[:], fs: f32, ink: kgpui::Hsla, bg: kgpui::Hsla, height: f32 = 19.0) -> kui_ui::El {
    kui_ui::div(ui).flex_none().h(height).px_pad(6.0).rounded(5.0).bg(bg).flex_row().items_center()
        .child(text(ui,s,fs,ink).font_medium())
}

fn tile(ui: kui_ui::Ui&, n: const WorkflowNode&, side: f32, p: kui::ProPalette, active: bool = false) -> kui_ui::El {
    let tile = kui_ui::div(ui).size(side).flex_none().rounded(7.0).flex_row().items_center().justify_center();
    if !n.configured { return tile.bg(p.red_soft).child(kui::pro_icon(ui,kui::ProIcon.AlertTriangle,side*0.58,p.red)); }
    if n.kind == WorkflowNodeKind.Agent {
        return kui::agent_avatar(ui,n.title,side,p.purple,active);
    }
    if n.app.len > 0 { return kui::pro_app_tile(ui,n.app,side); }
    tile.bg(p.chip).child(render_node_glyph(ui,n.node_type,round(side*0.58),p.text))
}

fn port_dot(ui: kui_ui::Ui&, x: f32, y: f32, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui).absolute().left(x-4.0).top(y-4.0).rounded_full().size(8.0).bg(p.card).border_1().border_color(p.line_strong)
}

fn well(ui: kui_ui::Ui&, n: const WorkflowNode&, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().h(32.0).rounded(7.0).bg(p.chip).px_pad(8.0).flex_row().items_center().gap(4.0).overflow_hidden();
    if n.files {
        for j in 0..2 {
            row = row.child(kui_ui::div(ui).flex_none().h(22.0).rounded(5.0).bg(p.card).px_pad(7.0).flex_row().items_center().gap(4.0)
                .child(kui::pro_svg(ui,SVG_DOC_MINI,11.0,12.0,p.muted)).child(text(ui,if j == 0 { ".pdf" } else { ".docx" },11.0,p.text)));
        }
    } else if n.kind == WorkflowNodeKind.Agent && n.tools.len > 0 {
        row = row.child(kui_ui::div(ui).h(22.0).flex_none().rounded(6.0).bg(p.purple.opacity(0.15)).px_pad(6.0).flex_row().items_center().gap(3.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Sparkles,11.0,p.purple)).child(text(ui,agent_model_short(n.model),11.0,p.purple)));
        for tool in n.tools { row = row.child(tag(ui,agent_tool_name(tool),11.0,p.text,p.card,22.0)); }
    } else { row = row.child(text(ui,n.expr,10.5,p.muted).flex_1().min_w(0.0).truncate()); }
    row
}

fn graph(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, stage: i64, frac: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var area = kui_ui::div(ui).id_u64(act(base,"canvas")).relative().w_full().h(st.ch).flex_none().bg(p.panel).overflow_hidden()
        .child(st.backdrop(ui,stage,frac,p));
    if st.tool == WorkflowCanvasTool.Comment { area = area.cursor_pointer(); }
    if st.empty && !st.loading {
        return area.flex_col().items_center().justify_center().child(
            kui_ui::div(ui).w(min(st.cw-32.0,360.0)).bg(p.card).rounded(8.0).flex_col().items_center().p(20.0).gap(12.0)
                .child(kui::pro_empty_state(ui,kui::ProIcon.Bolt,kui::tr(ui,"Add a trigger","添加触发器"),
                    kui::tr(ui,"Start this workflow with a signup, document upload, schedule, or incoming webhook.","选择用户注册、文档上传、定时计划或 Webhook 作为工作流起点。")))
                .child(button(ui,act(base,"new-trigger"),"Add trigger").bg(p.primary).px_pad(10.0)
                    .child(text(ui,kui::tr(ui,"Add trigger","添加触发器"),13.0,p.on_primary))));
    }
    for e in st.edges {
        if e.port == WorkflowPort.Out { continue; }
        let c = st.wire(e);
        let label = if e.port == WorkflowPort.Yes { kui::tr(ui,"YES","是") } else { kui::tr(ui,"NO","否") };
        area = area.child(tag(ui,label,9.5,p.muted,p.card,18.0).absolute().left((c.x+c.tx)*0.5-15.0)
            .top((c.y+c.ty)*0.5-9.0).border_1().border_color(p.line));
    }
    let z = st.zoom;
    let w = round(272.0*z);
    let h = round(110.0*z);
    for i in 0..st.nodes.len {
        let n .= st.nodes[i];
        let x = st.pan_x+n.x*z;
        let y = st.pan_y+n.y*z;
        if x+w < 0.0 || x > st.cw || y+h+26.0 < 0.0 || y > st.ch+20.0 { continue; }
        if st.loading {
            let age: f32 = (kui_ui::now_ms() % 1100)*0.001;
            let pulse: f32 = if ui.reduced_motion || kui::disabled_motion() { 0.35 } else { 0.5-0.5*cos(age*5.712) };
            area = area.child(kui_ui::div(ui).absolute().left(x).top(y).w(w).h(h).p(12.0*z).rounded(8.0).flex_col().justify_between()
                .bg(p.card).opacity(0.55+0.44*pulse).child(kui::pro_skeleton_bar(ui,w*0.6,16.0*z))
                .child(kui::pro_skeleton_bar(ui,w*0.8,12.0*z)).child(kui::pro_skeleton_bar(ui,w*0.88,28.0*z)));
            continue;
        }
        let fg = kind_fg(n.kind,p);
        let badge = kind_badge_label(ui,n.kind);
        area = area.child(tag(ui,badge,9.5,fg,kind_bg(n.kind,p),17.0).absolute().left(x).top(y-20.0));
        var active = false;
        var ms: i64 = 0;
        for j in 0..st.order.len {
            if st.order[j].id != n.id { continue; }
            active = stage == j;
            if j < stage { ms = st.order[j].ms; }
        }
        let id = act(base,"node",i);
        let selected = st.selected_node == i;
        let border = if active { fg } else if selected { p.blue } else if ui.is_hovered(id) { p.line_strong } else { p.line };
        var chip = tag(ui,if n.configured { n.chip } else { kui::tr(ui,"Not configured","未配置") },10.5,if n.configured { p.muted } else { p.red },if n.configured { p.chip } else { p.red_soft });
        if active { chip = tag(ui,kui::tr(ui,"Running","运行中"),10.5,p.blue,p.accent_soft); }
        else if ms > 0 {
            chip = kui_ui::div(ui).h(19.0).flex_none().px_pad(6.0).rounded(5.0).bg(p.green_soft).flex_row().items_center().gap(3.0)
                .child(kui::pro_svg(ui,SVG_CHECK_SM,10.0,24.0,p.green_ink)).child(text(ui,str(ms,"ms"),10.5,p.green_ink));
        }
        var header = kui_ui::div(ui).w_full().h(24.0).flex_none().flex_row().items_center().gap(8.0)
            .child(tile(ui,n,22.0,p,active)).child(text(ui,n.title,12.5,p.strong).font_medium().flex_1().min_w(0.0).truncate());
        if w >= 178.0 { header = header.child(chip); }
        var card = kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(str(n.title,", ",badge)).tab_index(0)
            .absolute().left(x).top(y).w(w).h(h).pt(if h < 82.0 { 4.0 } else { 10.0 }).pb(6.0).px_pad(11.0).rounded(8.0)
            .cursor_pointer().bg(p.card).border_1().border_color(border).focus_ring(p.focus).opacity(if n.enabled { 1.0 } else { 0.55 })
            .flex_col().justify_between().child(header)
            .child(kui_ui::div(ui).w_full().pl(if w < 175.0 { 0.0 } else { 30.0 })
                .child(text(ui,n.sub,12.0,if n.configured { p.text } else { p.red }).w_full().truncate()));
        if h >= 82.0 { card = card.child(well(ui,n,p)); }
        if n.kind != WorkflowNodeKind.Trigger { card = card.child(port_dot(ui,w*0.5,0.0,p)); }
        if n.node_type != "end" {
            let branch = n.node_type == "branch";
            let count: i64 = if branch { 2 } else { 1 };
            for j in 0..count {
                let port = if !branch { WorkflowPort.Out } else if j == 0 { WorkflowPort.Yes } else { WorkflowPort.No };
                let offset = port_x(port)*z;
                card = card.child(port_dot(ui,offset,h,p));
                if !st.has_port(i,port) {
                    let slot = i*3+(if branch { j+1 } else { 0 });
                    area = area.child(button(ui,act(base,"add-port",slot),str("Add node after ",n.title),16.0).w(16.0)
                        .absolute().left(x+offset-8.0).top(y+h+8.0).bg(p.blue).rounded_full()
                        .child(kui::pro_icon(ui,kui::ProIcon.Plus,10.0,kui_ui::rgb(0xffffff))));
                }
            }
        }
        area = area.child(card);
    }
    area
}
fn panel(ui: kui_ui::Ui&, id: u64, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui).absolute().id_u64(id).flex_col().rounded(8.0).bg(p.card).border_1().border_color(p.line).shadow_md()
}

fn template_row(ui: kui_ui::Ui&, base: u64, index: i64, picker: bool, p: kui::ProPalette) -> kui_ui::El {
    let tpl = template_at(index);
    button(ui,act(base,if picker { "pick" } else { "template" },index),tpl.label,30.0).w_full()
        .px_pad(8.0).gap(8.0).justify_start()
        .child(kui_ui::div(ui).w(18.0).flex_row().items_center().justify_center().child(render_node_glyph(ui,tpl.node_type,15.0,p.muted)))
        .child(text(ui,tpl.label,13.0,p.ink).flex_1().min_w(0.0).truncate())
}

fn palette(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, compact: bool, f: f32, p: kui::ProPalette) -> kui_ui::El {
    let w = if compact { st.cw-16.0 } else if st.cw < 760.0 { 196.0 } else { 216.0 };
    let h = if compact { min(340.0,st.ch-108.0) } else { st.ch-64.0 };
    let x: f32 = if compact { 8.0 } else { 10.0-14.0*(1.0-f) };
    let y: f32 = if compact { st.ch-h-54.0+12.0*(1.0-f) } else { 54.0 };
    var list = kui_ui::div(ui).id_u64(act(base,"palette-list")).overflow_y_scroll().px_pad(6.0).pb(6.0).flex_col().flex_1().min_h(0.0);
    for i in 0..18 {
        if i == 0 || i == 4 || i == 9 || i == 13 {
            let label = match i {0 => "TRIGGERS", 4 => "TOOLS", 9 => "LOGIC", _ => "ACTIONS"};
            let count = if i == 0 || i == 9 { "4" } else { "5" };
            if i > 0 { list = list.child(kui_ui::div(ui).flex_none().w_full().h(1.0).mt(6.0).mb(6.0).bg(p.line)); }
            list = list.child(kui_ui::div(ui).w_full().h(26.0).flex_none().px_pad(8.0).flex_row().items_center().gap(5.0)
                .child(text(ui,label,10.0,p.muted).font_medium()).child(text(ui,count,10.0,p.faint)));
        }
        list = list.child(template_row(ui,base,i,false,p));
    }
    panel(ui,act(base,"palette"),p).w(w).h(max(50.0,h)).left(x).top(y).opacity(f).overflow_hidden()
        .child(kui_ui::div(ui).w_full().flex_none().h(40.0).pl(14.0).pr(6.0).flex_row().items_center().justify_between()
            .child(text(ui,kui::tr(ui,"Nodes","节点库"),13.0,p.strong).font_medium())
            .child(icon_btn(ui,act(base,"palette-close"),kui::tr(ui,"Close nodes","收起节点库"),kui::ProIcon.Close)))
        .child(list)
}

fn picker(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, f: f32, p: kui::ProPalette) -> kui_ui::El {
    let n .= st.nodes[st.last_picker];
    let q = trimmed(st.search.value);
    var list = kui_ui::div(ui).id_u64(act(base,"picker-list")).overflow_y_scroll().flex_col().flex_1().min_h(0.0).p(5.0).gap(1.0);
    var count: i64 = 0;
    for j in 4..18 {
        if q.len == 0 || kui::contains_ci(template_at(j).label,q) {
            list = list.child(template_row(ui,base,j,true,p));
            count += 1;
        }
    }
    let h = min(min(300.0,st.ch-66.0),50.0+31.0*count);
    let x = max(12.0,min(st.cw-252.0,st.pan_x+(n.x+port_x(st.port))*st.zoom-120.0));
    let y = max(52.0,min(st.ch-h-12.0,st.pan_y+(n.y+138.0)*st.zoom));
    panel(ui,act(base,"picker"),p).left(x).top(y-5.0*(1.0-f)).w(240.0).h(h).opacity(f).overlay()
        .child(kui_ui::div(ui).w_full().h(38.0).flex_none().flex_row().items_center().gap(8.0).px_pad(10.0).border_b_1().border_color(p.line)
            .child(kui::pro_icon(ui,kui::ProIcon.Search,14.0,p.faint))
            .child(kui::input_line(ui,st.search,kui::tr(ui,"Search nodes…","搜索节点类型…"),13.0,30.0,p.ink,p.muted,p.accent_soft)))
        .child(list)
}

fn menu_label(i: i64, j: i64) -> const u8[:] {
    match i { 0 => workspace_name(j), 1 => project_name(j), 2 => branch_name(j), 3 => account_label(j), _ => agent_model_name(j) }
}

fn dropdown(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, i: i64, label: const u8[:], el: kui_ui::El, p: kui::ProPalette) -> kui_ui::El {
    let open = st.menu == menu_for(i);
    let f = kui::pro_phase(ui,act(base,"menu-motion",i),open,0.16,0.11);
    var trigger = el.relative().child(kui::pro_icon(ui,kui::ProIcon.ChevronDown,12.0,p.faint));
    if !open { return trigger; }
    let count = match i { 0 => 3, 1 => 4, 2 => 2, 3 => 6, _ => 3 };
    let width: f32 = match i { 0,2 => 196.0, 1 => 224.0, _ => 262.0 };
    let left: f32 = if i == 2 { -122.0 } else { 0.0 };
    let top: f32 = if i == 3 { 38.0 } else if i == 4 { 36.0 } else { 34.0 };
    var list = panel(ui,act(base,"menu-body"),p).overlay().w(width).left(left).top(top-4.0*(1.0-f)).p(4.0).opacity(f);
    for j in 0..count {
        let value = menu_label(i,j);
        var row = button(ui,act(base,"option",j),value,30.0).w_full().px_pad(8.0).justify_start();
        if i == 3 { row = row.child(kui::pro_app_tile(ui,account_app(j),16.0)); }
        row = row.child(text(ui,value,12.5,p.text).flex_1().truncate());
        if value == label { row = row.child(kui::pro_icon(ui,kui::ProIcon.Check,14.0,p.blue)); }
        list = list.child(row);
    }
    trigger.child(list)
}

fn path_bar(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, compact: bool, p: kui::ProPalette) -> kui_ui::El {
    let tight = compact || st.cw < 635.0;
    var path = kui_ui::div(ui).flex_none().h(36.0).px_pad(4.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
        .flex_row().items_center().gap(2.0);
    for j in 0..3 {
        if compact && j == 0 { continue; }
        let label = if j == 0 { st.workspace } else if j == 1 { st.project } else { st.branch };
        var crumb = button(ui,act(base,"menu",j),label).px_pad(6.0);
        if j == 0 {
            let end = if label.len == 0 { 0 } else { kui::following_char(label,0) };
            crumb = crumb.child(tag(ui,label[0..end],10.0,p.panel,p.ink,18.0).w(18.0).px_pad(0.0).justify_center());
        }
        var title = text(ui,label,13.0,p.ink).font_medium();
        if j == 1 && tight { title = title.max_w(max(48.0,st.cw-(if compact { 221.0 } else { 370.0 }))).truncate(); }
        crumb = crumb.child(title);
        if !tight && j == 0 { crumb = crumb.child(tag(ui,"TEAM",10.0,p.blue,p.accent_soft,16.0)); }
        if !tight && j == 2 {
            let badge = if st.branch == "Main" { kui::tr(ui,"PRODUCTION","生产") } else { kui::tr(ui,"STAGING","预发") };
            crumb = crumb.child(tag(ui,badge,10.0,p.muted,p.chip,16.0));
        }
        if j == 2 || (j == 1 && !compact) { path = path.child(text(ui,"/",13.0,p.faint).px_pad(3.0)); }
        path = path.child(st.dropdown(ui,base,j,label,crumb,p));
    }
    let title = if st.published { kui::tr(ui,"Published","已发布") } else { kui::tr(ui,"Publish","发布") };
    let ink = if st.published { p.green_ink } else { p.on_primary };
    var publish = button(ui,act(base,"publish"),title,36.0).px_pad(12.0).bg(if st.published { p.green_soft } else { p.primary })
        .hover_bg(if st.published { p.green_soft } else { p.primary.opacity(0.9) })
        .child(kui::pro_svg(ui,if st.published { SVG_CHECK_SM } else { SVG_ROCKET },14.0,24.0,ink));
    if !compact { publish = publish.child(text(ui,title,13.0,ink).font_medium()); }
    kui_ui::div(ui).absolute().top(8.0).left(if compact { 48.0 } else { 10.0 }).flex_row().items_center().gap(8.0).child(path).child(publish)
}

fn divider(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui).w(1.0).h(16.0).flex_none().ml(3.0).mr(3.0).bg(p.line_strong)
}

fn toolbar(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, compact: bool, p: kui::ProPalette) -> kui_ui::El {
    let shift: f32 = if compact { 0.0 } else { (if st.palette_open { 108.0 } else { 0.0 })-(if st.selected_node >= 0 { 160.0 } else { 0.0 }) };
    let w: f32 = if compact { 210.0 } else { 278.0 };
    let target = kui_ui::clampf((st.cw-w)*0.5+shift,12.0,max(12.0,st.cw-w-12.0));
    let x = kui::control_width(ui,act(base,"tb-x"),target,0.24,ui.reduced_motion || kui::disabled_motion());
    let selecting = st.tool == WorkflowCanvasTool.Select;
    var bar = panel(ui,act(base,"toolbar"),p).bottom(14.0).left(x).h(38.0).p(4.0).flex_row().items_center().gap(2.0)
        .child(icon_btn(ui,act(base,"toggle"),kui::tr(ui,"Add node","添加节点"),kui::ProIcon.Plus)
            .bg(if st.palette_open { p.accent_soft } else { p.card }))
        .child(divider(ui,p))
        .child(button(ui,act(base,"select"),kui::tr(ui,"Select (V)","选择工具 (V)")).w(28.0).bg(if selecting { p.chip } else { p.card })
            .child(kui::pro_svg(ui,SVG_CURSOR_SELECT,14.0,24.0,p.ink)));
    if !compact {
        bar = bar.child(button(ui,act(base,"comment"),kui::tr(ui,"Comment (C)","批注工具 (C)")).w(28.0)
            .bg(if !selecting { p.chip } else { p.card }).child(kui::pro_svg(ui,SVG_COMMENT_TOOL,14.0,24.0,p.text)));
    }
    bar = bar.child(divider(ui,p))
        .child(button(ui,act(base,"fit"),kui::tr(ui,"Fit to view","适应画布")).w(28.0).child(kui::pro_svg(ui,SVG_FIT_VIEW,15.0,24.0,p.text)))
        .child(icon_btn(ui,act(base,"minus"),kui::tr(ui,"Zoom out","缩小"),kui::ProIcon.Minus));
    if !compact { bar = bar.child(button(ui,act(base,"reset"),"100%").w(44.0)
        .child(text(ui,str(round(st.zoom*100.0) as i64,"%"),12.0,p.text))); }
    bar.child(icon_btn(ui,act(base,"plus"),kui::tr(ui,"Zoom in","放大"),kui::ProIcon.Plus))
        .child(divider(ui,p))
        .child(button(ui,act(base,"run"),kui::tr(ui,"Run workflow","运行测试工作流")).disabled(st.loading || st.empty).opacity(if st.loading || st.empty { 0.45 } else { 1.0 }).w(28.0).bg(p.blue).hover_bg(p.blue.opacity(0.9))
            .child(kui::pro_icon(ui,if st.running { kui::ProIcon.Refresh } else { kui::ProIcon.Play },13.5,kui_ui::rgb(0xffffff))))
}

fn pins(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, viewport: kui_ui::El, p: kui::ProPalette) -> kui_ui::El {
    var area = viewport;
    for i in 0..st.comments.len {
        let pin .= st.comments[i];
        let x = st.pan_x+pin.x*st.zoom;
        let y = st.pan_y+pin.y*st.zoom;
        area = area.child(button(ui,act(base,"pin",i),st.user_name,26.0).w(26.0).absolute().left(x).top(y-28.0)
            .rounded_full().bg(p.card).border_1().border_color(p.blue).child(kui::pro_person_avatar(ui,st.user_name,20.0)));
        if i != st.open_comment { continue; }
        let header = kui_ui::div(ui).w_full().h(34.0).px_pad(8.0).flex_row().items_center().gap(2.0).border_b_1().border_color(p.line)
            .child(text(ui,st.user_name,12.0,p.strong).flex_1().font_medium())
            .child(icon_btn(ui,act(base,"resolve"),kui::tr(ui,"Resolve","解决"),kui::ProIcon.Trash,24.0))
            .child(icon_btn(ui,act(base,"pin-close"),kui::tr(ui,"Close","关闭"),kui::ProIcon.Close,24.0));
        area = area.child(panel(ui,act(base,"pin-box"),p).w(232.0).top(max(0.0,min(st.ch-112.0,y+2.0))).left(max(0.0,min(x,st.cw-236.0)))
            .child(header).child(kui_ui::div(ui).w_full().p(8.0).child(edit_area(ui,st.comment,"Comment",12.5,48.0,214.0))));
    }
    area
}

fn section(ui: kui_ui::Ui&, name: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui).w_full().flex_none().flex_col().gap(6.0).child(text(ui,name,12.0,p.text).font_medium())
}
fn box(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui).w_full().flex_none().rounded(8.0).bg(p.subtle).border_1().border_color(p.line_strong)
}
fn json_panel(ui: kui_ui::Ui&, payload: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    box(ui,p).p(10.0).child(kui_ui::text_el(ui,payload).w_full().font_mono().text_size(11.5).text_color(p.text).line_height(17.0))
}
fn field_label(ui: kui_ui::Ui&, kind: WorkflowNodeKind) -> const u8[:] {
    match kind {
        Trigger => kui::tr(ui,"Event filter & source","事件筛选与来源"),
        Agent => kui::tr(ui,"System prompt & instructions","提示词与指令"),
        Tool => kui::tr(ui,"Endpoint & query mapping","接口地址与参数映射"),
        Logic => kui::tr(ui,"Branch condition","分支判断条件"),
        Action => kui::tr(ui,"Field mapping / payload","字段映射与消息模板"),
    }
}

fn inspector(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, compact: bool, f: f32, p: kui::ProPalette) -> kui_ui::El {
    let idx = st.last_node;
    let n .= st.nodes[idx];
    let width = if compact { st.cw-16.0 } else { 320.0 };
    let bottom = kui::control_width(ui,act(base,"inspect-y"),if st.run_panel_open { 232.0 } else { 10.0 },0.24,kui::disabled_motion() || ui.reduced_motion);
    var outer = panel(ui,act(base,"inspector"),p).w(width).opacity(f);
    if compact { outer = outer.left(8.0).bottom(8.0-12.0*(1.0-f)).h(min(ui.viewport_h-32.0,390.0)); }
    else { outer = outer.right(10.0-14.0*(1.0-f)).top(10.0).bottom(bottom); }
    let status = if !n.configured { kui::tr(ui,"Not configured","未配置") } else if !n.enabled { kui::tr(ui,"Disabled","已禁用") } else { kui::tr(ui,"Active","已就绪") };
    let title = kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
        .child(text(ui,n.title,13.0,p.strong).truncate().font_medium())
        .child(text(ui,str(kind_badge_label(ui,n.kind)," · ",status),11.5,p.muted).truncate());
    let id = act(base,"enable");
    let pos = kui::pro_phase(ui,act(id,"pos"),n.enabled,0.28,0.28);
    let tint = kui::pro_phase(ui,act(id,"tint"),n.enabled,0.22,0.22);
    let toggle = kui_ui::div(ui).id_u64(id).role(kgpui::Role.Switch).tab_index(0).aria_label(kui::tr(ui,"Enable step","启用步骤"))
        .relative().w(34.0).h(20.0).flex_none().rounded_full().cursor_pointer().checked(n.enabled).focus_ring(p.focus)
        .bg(kui::pro_mix_color(p.line_strong,p.primary,tint))
        .child(kui_ui::div(ui).absolute().left(2.0+14.0*pos).top(2.0).size(16.0).rounded_full().bg(kui::pro_mix_color(kgpui::white(),p.on_primary,tint)));
    let del = kui::tr(ui,"Delete step","删除步骤");
    let head = kui_ui::div(ui).w_full().h(52.0).pl(12.0).pr(8.0).flex_none().flex_row().items_center().gap(8.0).border_b_1().border_color(p.line)
        .child(tile(ui,n,28.0,p)).child(title).child(toggle)
        .child(icon_btn(ui,act(base,"trash"),del,kui::ProIcon.Trash,24.0))
        .child(icon_btn(ui,act(base,"inspect-close"),kui::tr(ui,"Close settings","关闭设置"),kui::ProIcon.Close,24.0));
    var body = kui_ui::div(ui).w_full().flex_none().p(14.0).flex_col().gap(14.0);
    if !n.configured {
        var sources = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for i in 0..3 {
            let source = source_name(i);
            sources = sources.child(button(ui,act(base,"source",i),source,24.0).px_pad(8.0).bg(p.card).child(text(ui,source,11.5,p.text)));
        }
        body = body.child(kui_ui::div(ui).w_full().flex_none().flex_col().p(10.0).gap(8.0).rounded(8.0).bg(p.red_soft)
            .child(kui_ui::text_el(ui,kui::tr(ui,"Choose where document events come from before publishing.","发布前请选择文档上传事件的触发来源。"))
                .w_full().text_size(12.0).text_color(p.red)).child(sources));
    }
    let name = kui::tr(ui,"Step name","步骤名称");
    body = body.child(section(ui,name,p).child(box(ui,p).h(34.0).px_pad(9.0).flex_row().items_center()
        .child(kui::input_line(ui,st.title,name,13.0,28.0,p.ink,p.muted,p.accent_soft))));
    for j in 3..5 {
        if j == 4 && n.kind != WorkflowNodeKind.Agent { continue; }
        let value = if j == 3 { account_label(n.account) } else { agent_model_name(n.model) };
        let heading = if j == 3 { kui::tr(ui,"Connected account","关联应用账号") } else { kui::tr(ui,"Model","模型选择") };
        var field = button(ui,act(base,"menu",j),value,34.0).w_full().justify_start().px_pad(8.0).bg(p.subtle).border_1().border_color(p.line_strong);
        if j == 3 { field = field.child(kui::pro_app_tile(ui,account_app(n.account),18.0)); }
        else { field = field.child(kui::pro_icon(ui,kui::ProIcon.Sparkles,14.0,p.purple)); }
        field = field.child(text(ui,value,12.5,p.ink).flex_1().truncate());
        body = body.child(section(ui,heading,p).child(st.dropdown(ui,base,j,value,field,p)));
    }
    if n.kind == WorkflowNodeKind.Agent {
        var tools = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for j in 0..4 {
            var on = false;
            for t in n.tools { if j == t { on = true; } }
            let label = agent_tool_name(j);
            tools = tools.child(button(ui,act(base,"agent-tool",j),label,26.0).selected(on).px_pad(8.0)
                .bg(if on { p.accent_soft } else { p.chip }).child(text(ui,label,12.0,if on { p.blue } else { p.text })));
        }
        body = body.child(section(ui,kui::tr(ui,"Agent tools","智能体工具"),p).child(tools));
    }
    let heading = field_label(ui,n.kind);
    body = body.child(section(ui,heading,p).child(box(ui,p).p(9.0).child(edit_area(ui,st.expr,heading,12.5,56.0,width-50.0))));
    var links = section(ui,kui::tr(ui,"Next steps","后续连接"),p).pt(12.0).border_t_1().border_color(p.line_soft);
    var outgoing = false;
    for i in 0..st.edges.len {
        let e = st.edges[i];
        if e.src != idx { continue; }
        outgoing = true;
        let prefix = match e.port { Out => "", Yes => "Yes → ", No => "No → " };
        links = links.child(box(ui,p).h(32.0).pl(8.0).pr(4.0).flex_row().items_center().gap(6.0)
            .child(text(ui,str(prefix,st.nodes[e.dst].title),12.5,p.ink).flex_1().truncate())
            .child(icon_btn(ui,act(base,"unlink",i),kui::tr(ui,"Remove connection","移除连接"),kui::ProIcon.Close,22.0)));
    }
    if outgoing { body = body.child(links); }
    let test = kui::tr(ui,"Test step","测试此步");
    var output = kui_ui::div(ui).w_full().flex_none().flex_col().gap(8.0).pt(12.0).border_t_1().border_color(p.line_soft).child(
        kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
            .child(text(ui,kui::tr(ui,"STEP OUTPUT JSON","单步测试输出 JSON"),10.5,p.muted).font_medium())
            .child(button(ui,act(base,"test"),test).border_1().border_color(p.line_strong).px_pad(9.0)
                .child(kui::pro_icon(ui,kui::ProIcon.Play,12.0,p.text)).child(text(ui,test,12.0,p.ink))));
    if idx == st.tested { output = output.child(tag(ui,"200 OK · 84ms",11.5,p.green_ink,p.green_soft,25.0)); }
    body = body.child(output.child(json_panel(ui,n.sample_output,p)))
        .child(kui_ui::div(ui).w_full().flex_none().flex_row().justify_end().child(button(ui,act(base,"delete"),del).bg(p.red_soft).px_pad(10.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Trash,13.0,p.red)).child(text(ui,del,12.0,p.red))));
    outer.child(head).child(kui_ui::div(ui).id_u64(act(base,"inspect-scroll",idx)).flex_1().min_h(0.0).w_full().overflow_y_scroll().flex_col()
        .child(kui::pro_view_transition(ui,act(base,"inspect-view"),idx,body).flex_none()))
}

fn tab_name(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui,"Payload","测试载荷"),
        1 => kui::tr(ui,"Triggers","触发器"),
        2 => kui::tr(ui,"Errors","告警"),
        3 => kui::tr(ui,"Timeline","耗时时间线"),
        _ => kui::tr(ui,"Runs","运行记录"),
    }
}

fn run_summary(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, stage: i64, frac: f32, p: kui::ProPalette) -> kui_ui::El {
    var list = kui_ui::div(ui).w_full().flex_none().flex_col().gap(if st.running { 4.0 } else { 2.0 });
    if !st.running && st.runs.len == 0 {
        return list.items_center().p(12.0).gap(8.0)
            .child(text(ui,kui::tr(ui,"No runs yet","暂无运行记录"),13.0,p.ink).font_medium())
            .child(kui_ui::text_el(ui,kui::tr(ui,"Press Run to test the workflow with the sample payload.","点击运行测试以使用示例载荷验证工作流。"))
                .w_full().text_size(12.0).text_color(p.muted).text_center())
            .child(button(ui,act(base,"start"),"Start test run").px_pad(10.0).bg(p.primary)
                .child(text(ui,kui::tr(ui,"Start test run","启动测试运行"),12.5,p.on_primary)));
    }
    var plan: Step[..32] = [];
    if st.running {
        let progress = kui_ui::clampf((stage+frac)/max(1,st.order.len),0.04,1.0);
        let bar = kui::control_width(ui,act(base,"run-progress",st.run_count),progress,0.16,ui.reduced_motion || kui::disabled_motion());
        list = list.child(kui_ui::div(ui).w_full().px_pad(8.0).pb(2.0).flex_none().child(kui::pro_spring_bar(ui,bar,p.blue,4.0)));
        plan = st.order;
    } else {
        let record .= st.runs[0];
        plan = record.steps;
        list = list.child(kui_ui::div(ui).w_full().h(30.0).flex_none().px_pad(10.0).flex_row().items_center().gap(8.0)
            .child(text(ui,str("Test run #",record.number),12.5,p.strong).font_medium())
            .child(text(ui,"Just now",12.0,p.faint).flex_1().truncate())
            .child(text(ui,str(record.total_ms,"ms · ",record.total_credits," credits"),12.0,p.muted)));
    }
    for j in 0..plan.len {
        if st.running && j > stage { break; }
        let step .= plan[j];
        let idx = st.node_index(step.id);
        if st.running && idx < 0 { continue; }
        let done = !st.running || j < stage;
        var row = kui_ui::div(ui).h(30.0).flex_none();
        if !st.running && idx >= 0 { row = button(ui,act(base,"run-row",idx),step.title,30.0); }
        row = row.w_full().pl(if st.running { 10.0 } else { 22.0 }).pr(10.0).flex_row().items_center().justify_start().gap(8.0);
        if done {
            row = row.child(kui_ui::div(ui).size(16.0).flex_none().rounded_full().bg(p.green_soft).flex_row().items_center().justify_center()
                .child(kui::pro_svg(ui,SVG_CHECK_SM,10.0,24.0,p.green_ink)));
        } else { row = row.child(kui::pro_icon(ui,kui::ProIcon.Play,13.0,p.blue)); }
        let label: const u8[:] = if st.running { st.nodes[idx].title } else { step.title };
        row = row.child(text(ui,label,12.5,p.ink).font_medium().max_w(max(78.0,st.cw-280.0)).truncate());
        if st.cw > 430.0 { row = row.child(tag(ui,kind_badge_label(ui,step.kind),10.0,p.muted,p.chip,17.0)); }
        row = row.child(kui_ui::div(ui).flex_1());
        if done { row = row.child(text(ui,str(step.ms,"ms"),12.0,p.muted)); }
        else { row = row.child(text(ui,kui::tr(ui,"Running…","执行中…"),12.0,p.muted)); }
        list = list.child(row.child(text(ui,str(step.credits," cr"),12.0,p.faint).w(if st.cw < 430.0 { 40.0 } else { 68.0 }).text_right()));
    }
    list
}

fn run_body(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, stage: i64, frac: f32, p: kui::ProPalette) -> kui_ui::El {
    if st.run_tab == WorkflowRunTab.Payload {
        return json_panel(ui,"{\n  \"event\": \"auth.user_created\",\n  \"user\": { \"name\": \"Elena Rostova\", \"email\": \"elena@linear.app\", \"domain\": \"linear.app\" },\n  \"plan\": \"Pro\"\n}",p);
    }
    if st.run_tab == WorkflowRunTab.Runs { return st.run_summary(ui,base,stage,frac,p); }
    var list = kui_ui::div(ui).w_full().flex_none().flex_col().gap(4.0);
    if st.run_tab == WorkflowRunTab.Timeline {
        var plan: Step[..32] = [];
        if st.runs.len > 0 { plan = st.runs[0].steps; } else { plan = st.build_execution_plan(); }
        var total: f32 = 0.0;
        for step in plan { total += step.ms; }
        var offset: f32 = 0.0;
        for step in plan {
            let share = step.ms/max(total,1.0);
            let ratio = min(max(share,0.06),max(0.02,1.0-offset));
            let track = kui_ui::div(ui).relative().flex_1().h(8.0).rounded(4.0).bg(p.subtle).overflow_hidden().flex_row()
                .child(kui_ui::div(ui).flex_none().w_pct(offset)).child(kui_ui::div(ui).flex_none().w_pct(ratio).h(8.0).rounded(4.0).bg(p.blue));
            list = list.child(kui_ui::div(ui).w_full().h(28.0).flex_none().px_pad(8.0).flex_row().items_center().gap(12.0)
                .child(text(ui,step.title,12.5,p.ink).w(148.0).truncate()).child(track).child(text(ui,str(step.ms,"ms"),12.0,p.muted)));
            offset = min(0.94,offset+share);
        }
        return list;
    }
    let errors = st.run_tab == WorkflowRunTab.Errors;
    var count: i64 = 0;
    for i in 0..st.nodes.len {
        let n .= st.nodes[i];
        if st.empty || (errors && n.configured) || (!errors && n.kind != WorkflowNodeKind.Trigger) { continue; }
        var row = button(ui,act(base,"run-row",i),n.title,if errors { 34.0 } else { 32.0 }).w_full().px_pad(10.0).gap(8.0);
        if errors { row = row.bg(p.red_soft).child(kui::pro_icon(ui,kui::ProIcon.AlertTriangle,14.0,p.red)); }
        else { row = row.child(tile(ui,n,20.0,p)); }
        row = row.child(text(ui,n.title,13.0,p.ink).flex_1().truncate());
        if errors { row = row.child(text(ui,kui::tr(ui,"Configure →","去配置 →"),12.0,p.red)); }
        else if n.configured { row = row.child(tag(ui,kui::tr(ui,"Active","已配置"),11.0,p.green_ink,p.green_soft)); }
        else { row = row.child(tag(ui,kui::tr(ui,"Not configured","未配置"),11.0,p.red,p.red_soft)); }
        list = list.child(row);
        count += 1;
    }
    if errors && count == 0 {
        list = list.child(kui_ui::text_el(ui,kui::tr(ui,"No warnings or errors — all triggers and actions are configured.","没有任何错误或未配置项。"))
            .w_full().text_size(13.0).text_color(p.muted).p(12.0));
    }
    list
}

fn run_drawer(st: const WorkflowBuilderScreen&, ui: kui_ui::Ui&, base: u64, stage: i64, frac: f32, p: kui::ProPalette) -> kui_ui::El {
    let icons: kui::ProIcon[5] = [kui::ProIcon.Code,kui::ProIcon.Bolt,kui::ProIcon.AlertTriangle,kui::ProIcon.Clock,kui::ProIcon.Play];
    var errors: i64 = 0;
    for n in st.nodes { if !st.empty && !n.configured { errors += 1; } }
    var selected: i64 = 4;
    for j in 0..5 { if tab_at(j) == st.run_tab { selected = j; } }
    let bar_id = act(base,"run-tabs");
    let tight = st.cw < 624.0;
    var tabs = kui_ui::div(ui).id_u64(bar_id).relative().flex_row().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(ui,bar_id,act(base,"tab",selected),6.0,p.chip,kgpui::transparent_black(),false));
    for j in 0..5 {
        let ink = if j == selected { p.ink } else { p.muted };
        let label = tab_name(ui,j);
        var tab = button(ui,act(base,"tab",j),label).selected(j == selected).px_pad(8.0)
            .child(kui::pro_icon(ui,icons[j],13.0,ink));
        if !tight || (st.cw >= 360.0 && j == selected) { tab = tab.child(text(ui,label,12.5,ink)); }
        if j == 2 && errors > 0 { tab = tab.child(tag(ui,str(errors),11.0,p.red,p.red_soft,18.0)); }
        tabs = tabs.child(tab);
    }
    let label = kui::tr(ui,"Test run","运行测试");
    var btn = button(ui,act(base,"rerun"),label).px_pad(9.0).border_1().border_color(p.line_strong).child(kui::pro_icon(ui,kui::ProIcon.Play,12.0,p.text));
    if !tight { btn = btn.child(text(ui,label,12.5,p.ink)); }
    let header = kui_ui::div(ui).w_full().h(42.0).flex_none().flex_row().px_pad(10.0).items_center().gap(6.0).border_b_1().border_color(p.line)
        .child(tabs).child(kui_ui::div(ui).flex_1()).child(btn)
        .child(icon_btn(ui,act(base,"close-run"),kui::tr(ui,"Close run panel","关闭运行面板"),kui::ProIcon.Close));
    let body = st.run_body(ui,base,stage,frac,p);
    kui_ui::div(ui).w_full().h(220.0).flex_none().flex_col().bg(p.panel).border_t_1().border_color(p.line).child(header)
        .child(kui_ui::div(ui).w_full().id_u64(act(base,"run-scroll",selected)).flex_1().min_h(0.0).overflow_y_scroll().p(8.0).flex_col()
            .child(kui::pro_view_transition(ui,act(base,"run-view"),selected,body).flex_none()))
}
fn render(st: WorkflowBuilderScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    let sid = act(base,"shell");
    let p = kui::pro_palette();
    let rm = ui.reduced_motion || kui::disabled_motion();
    st.events.clear();
    if !st.shell.cmd_open && !st.shell.mobile_side_open { st.update(ui,base); }
    if ui.key_pressed_named("Escape") { st.shell.cmd_open = false; }
    let side = if st.standalone { 0.0 } else { st.shell.page_sidebar_width(ui,sid) };
    st.cw = if st.standalone { ui.viewport_w } else { ui.viewport_w-side-(if side == 0.0 { 18.0 } else { 10.0 }) };
    let height = if st.standalone { ui.viewport_h } else { ui.viewport_h-18.0 };
    let compact = st.cw < (if st.standalone { 680.0 } else { 460.0 });
    let drawer = kui::pro_phase(ui,act(base,"drawer-motion"),st.run_panel_open,0.28,0.22);
    st.ch = max(80.0,height-220.0*drawer);
    let elapsed = st.clock.age(false);
    if st.running && (rm || elapsed >= st.order.len*0.56) { st.finalize_run(); }
    let stage = if st.running { floor(elapsed/0.56) as i64 } else { st.order.len };
    let frac = if st.running { elapsed/0.56-stage } else { 0.0 };
    if st.running || (st.loading && !rm) { ui.request_animation_frame(); }
    var area = st.graph(ui,base,stage,frac);
    area = st.pins(ui,base,area,p).child(st.path_bar(ui,base,compact,p));
    let pal = kui::pro_phase(ui,act(base,"palette-motion"),st.palette_open,0.22,0.15);
    if pal > 0.001 { area = area.child(st.palette(ui,base,compact,pal,p)); }
    let pick = kui::pro_phase(ui,act(base,"insert-motion"),st.picker >= 0,0.18,0.12);
    if pick > 0.001 && st.last_picker >= 0 { area = area.child(st.picker(ui,base,pick,p)); }
    area = area.child(st.toolbar(ui,base,compact,p));
    let age = st.toast.age(false);
    if age < 2.45 {
        let message = if st.published { kui::tr(ui,"Workflow published to Production","工作流已发布至生产环境") }
            else { kui::tr(ui,"Switched back to draft","已切回草稿模式") };
        area = area.child(kui_ui::div(ui).absolute().bottom(64.0).left(0.0).w_full().flex_row().justify_center()
            .child(kui::pro_toast_banner(ui,message,p.green)));
        ui.request_animation_frame();
    }
    var page = kui_ui::div(ui).relative().w_full().flex_1().min_h(0.0).flex_col().bg(p.panel).overflow_hidden().child(area);
    if drawer > 0.001 { page = page.child(kui::pro_fold(ui,act(base,"run-body"),drawer,220.0,st.run_drawer(ui,base,stage,frac,p))); }
    let insp = kui::pro_phase(ui,act(base,"inspect-motion"),st.selected_node >= 0,0.22,0.15);
    if insp > 0.001 && st.last_node >= 0 { page = page.child(st.inspector(ui,base,compact,insp,p)); }
    if st.standalone { return page; }
    let count = str(max(3,st.run_count));
    let items: kui::ShellNavItem[8] = [
        kui::ShellNavItem {id:"workflows",label:kui::tr(ui,"Workflows","工作流"),icon:kui::ProIcon.GitBranch},
        kui::ShellNavItem {id:"runs",label:kui::tr(ui,"Runs","运行记录"),icon:kui::ProIcon.Play,badge:count},
        kui::ShellNavItem {id:"templates",label:kui::tr(ui,"Templates","模板库"),icon:kui::ProIcon.Grid},
        kui::ShellNavItem {id:"integrations",label:kui::tr(ui,"Integrations","应用集成"),icon:kui::ProIcon.Bolt},
        kui::ShellNavItem {id:"variables",label:kui::tr(ui,"Variables","环境变量"),icon:kui::ProIcon.Code},
        kui::ShellNavItem {id:"data-tables",label:kui::tr(ui,"Data tables","数据表"),icon:kui::ProIcon.Database},
        kui::ShellNavItem {id:"knowledge",label:kui::tr(ui,"Knowledge","知识库"),icon:kui::ProIcon.PageDoc},
        kui::ShellNavItem {id:"settings",label:kui::tr(ui,"Settings","设置"),icon:kui::ProIcon.Settings},
    ];
    let groups: kui::ShellNavGroup[2] = [kui::ShellNavGroup {count:6},kui::ShellNavGroup {heading:kui::tr(ui,"Workspace","工作区"),start_idx:6,count:2}];
    let root = st.shell.app_shell_page(ui,page,true,sid,st.workspace,st.user_name,st.user_email,items,groups);
    let nav = st.shell.active_nav;
    if nav != st.active_nav || ui.was_clicked(kui_ui::eid_index(sid,100+nav)) {
        if nav == 1 { st.run_panel_open = true; st.run_tab = WorkflowRunTab.Runs; }
        st.active_nav = nav;
        st.emit(WorkflowBuilderEvent.Navigate,-1,nav);
        ui.request_animation_frame();
    }
    for j in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(sid,220+j)) {
            st.workspace = kui::workspace_name(j);
            st.shell.workspace_idx = 0;
            ui.request_animation_frame();
        }
    }
    root
}

var previews: WorkflowBuilderScreen[24] = [WorkflowBuilderScreen {id_str:"wf-demo"};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if ui.begin_demo("workflow-builder:state") { st = new("wf-demo"); }
    st.render(ui)
}
