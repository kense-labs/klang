// SettingsPreferences — Personal preferences screen for default models (with Auto Model Wheel),
// language with flags, appearance segmented control, chat tools tiles, pauseable custom instructions,
// and personal memory management inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/settings_preferences.rs.

namespace kui_settings_preferences;

import std;
import math;
import engine.color;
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

let MAX_INSTRUCTION_CHARS: i64 = 1500;

let EXPAND_SVG: const u8[:] = "<path d=\"M16.5 3h4.5v4.5M21 3l-6 6M7.5 21H3v-4.5M3 21l6-6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"/>";
let COLLAPSE_SVG: const u8[:] = "<path d=\"M15 9h6M15 9V3M15 9l6-6M9 15H3M9 15v6M9 15l-6 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"/>";
let INFO_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let SYSTEM_MONITOR_SVG: const u8[:] = "<path d=\"M14 21H16M14 21C13.1716 21 12.5 20.3284 12.5 19.5V17L12 17M14 21H10M10 21H8M10 21C10.8284 21 11.5 20.3284 11.5 19.5V17L12 17M12 17V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M16 3H8C5.17157 3 3.75736 3 2.87868 3.87868C2 4.75736 2 6.17157 2 9V11C2 13.8284 2 15.2426 2.87868 16.1213C3.75736 17 5.17157 17 8 17H16C18.8284 17 20.2426 17 21.1213 16.1213C22 15.2426 22 13.8284 22 11V9C22 6.17157 22 4.75736 21.1213 3.87868C20.2426 3 18.8284 3 16 3Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let SUN_SVG: const u8[:] = "<path d=\"M17 12C17 14.7614 14.7614 17 12 17C9.23858 17 7 14.7614 7 12C7 9.23858 9.23858 7 12 7C14.7614 7 17 9.23858 17 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M12 2V3.5M12 20.5V22M19.0708 19.0713L18.0101 18.0106M5.98926 5.98926L4.9286 4.9286M22 12H20.5M3.5 12H2M19.0713 4.92871L18.0106 5.98937M5.98975 18.0107L4.92909 19.0714\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/>";
let MOON_SVG: const u8[:] = "<path d=\"M21.5 14.0784C20.3003 14.7189 18.9301 15.0821 17.4751 15.0821C12.7491 15.0821 8.91792 11.2509 8.91792 6.52485C8.91792 5.06986 9.28105 3.69968 9.92163 2.5C5.66765 3.49698 2.5 7.31513 2.5 11.8731C2.5 17.1899 6.8101 21.5 12.1269 21.5C16.6849 21.5 20.503 18.3324 21.5 14.0784Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let TOOL_WEB_SEARCH_SVG: const u8[:] = "<path d=\"M22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/><path d=\"M20 5.69899C19.0653 5.76636 17.8681 6.12824 17.0379 7.20277C15.5385 9.14361 14.039 9.30556 13.0394 8.65861C11.5399 7.6882 12.8 6.11636 11.0401 5.26215C9.89313 4.70542 9.73321 3.19045 10.3716 2\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M2 11C2.7625 11.6621 3.83046 12.2682 5.08874 12.2682C7.68843 12.2682 8.20837 12.7649 8.20837 14.7518C8.20837 16.7387 8.20837 16.7387 8.72831 18.2288C9.06651 19.1981 9.18472 20.1674 8.5106 21\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M19.8988 19.9288L22 22M21.1083 17.0459C21.1083 19.2805 19.2932 21.0919 17.0541 21.0919C14.8151 21.0919 13 19.2805 13 17.0459C13 14.8114 14.8151 13 17.0541 13C19.2932 13 21.1083 14.8114 21.1083 17.0459Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/>";
let TOOL_IMAGE_GEN_SVG: const u8[:] = "<circle cx=\"7.5\" cy=\"7.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M5 21C9.37246 15.775 14.2741 8.88406 21.4975 13.5424\" stroke=\"currentColor\" stroke-width=\"1.9\"/>";
let TOOL_MEMORY_SVG: const u8[:] = "<path d=\"M15.1449 5.20762C14.5031 4.46785 13.5562 4 12.5 4C11.0033 4 9.72595 4.93951 9.22564 6.26097C8.85144 6.09327 8.43661 6 8 6C6.34315 6 5 7.34315 5 9C5 9.01673 5.00014 9.03343 5.00041 9.05009M15.1449 5.20762C15.5725 5.07274 16.0278 5 16.5 5C18.9853 5 21 7.01472 21 9.5C21 10.1296 20.8707 10.729 20.6372 11.273M15.1449 5.20762C13.7981 5.63239 12.7249 6.67345 12.2561 8C12.1435 8.31841 12.0658 8.65327 12.0275 9M9.05001 14C9.28164 15.1411 10.2905 16 11.5 16C11.7548 16 11.8823 16 11.9998 16.014C12.5855 16.0835 13.1107 16.4081 13.4348 16.9009C13.4999 16.9997 13.5569 17.1137 13.6708 17.3416L15 20M9.05001 14C9.01722 13.8384 9 13.6712 9 13.5C9 12.6822 9.39267 11.9561 9.99976 11.5M9.05001 14H4.5C3.11929 14 2 12.8807 2 11.5C2 10.1193 3.11929 9 4.5 9C4.67138 9 4.83873 9.01724 5.00041 9.05009M20.6372 11.273C20.2961 11.0985 19.9095 11 19.5 11C18.2905 11 17.2816 11.8589 17.05 13M20.6372 11.273C21.4462 11.687 22 12.5288 22 13.5C22 14.8807 20.8807 16 19.5 16C18.2904 16 17.4531 17.2082 17.8778 18.3408L18.5 20M5.00041 9.05009C5.01267 9.7988 5.2992 10.4808 5.76389 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let DEFAULT_ABOUT_TEXT: const u8[:] = "I lead product design at Acme, a 40-person B2B SaaS company. I mostly ask about UX copy, research synthesis and planning.";

enum AppearanceChoice {
    System,
    Light,
    Dark,
}

enum OpenPicker {
    None,
    DefaultModel,
    ImageModel,
    Language,
}

struct ChatToolsConfig {
    web_search: bool = true,
    image_generation: bool = true,
    memory: bool = false,
}

struct CustomInstructions {
    enabled: bool = true,
    about: u8[..256] = [],
    style: u8[..256] = [],
}

struct SavedMemory {
    id: const u8[:],
    text: const u8[:],
    saved_at: const u8[:],
}

struct WorkspaceModelOption {
    id: const u8[:],
    label: const u8[:],
    provider: const u8[:],
    is_image: bool,
    enabled: bool,
}

struct PreferenceValues {
    default_model_idx: i64 = 1, // 0=Auto, 1=Claude Sonnet 5.5, 2=Claude Opus 4.6, 3=GPT-5.4, 4=Gemini 2.5 Pro, 5=DeepSeek R2
    image_model_idx: i64 = 0,   // 0=GPT Image 2, 1=Imagen 4, 2=Flux 1.1 Pro
    language_idx: i64 = 0,      // 0=English, 1=Deutsch, 2=Français, 3=Español, 4=日本語, 5=简体中文
    appearance: AppearanceChoice = AppearanceChoice.System,
    auto_app_actions: bool = false,
    chat_tools: ChatToolsConfig = ChatToolsConfig {},
    instructions: CustomInstructions = CustomInstructions {},
    memory_mask: i64 = 7, // bitmask for the 3 sample memories (bits 0..2)
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    saved: PreferenceValues = PreferenceValues {},
    draft: PreferenceValues = PreferenceValues {},
    open_picker: OpenPicker = OpenPicker.None,
    about_expanded: bool = false,
    style_expanded: bool = false,
    wheel_step: i64 = 0,
    toast_kind: i64 = 0, // 0=none, 1=saved, 2=default_model, 3=image_model, 4=lang, 5=mem_forgot, 6=mem_cleared
    active_nav: i64 = 1, // 1=Preferences
    sidebar_open: bool = true,
}

fn buf_from(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = min(s.len, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn app_from_int(v: i64) -> AppearanceChoice {
    if v == 1 { return AppearanceChoice.Light; }
    if v == 2 { return AppearanceChoice.Dark; }
    AppearanceChoice.System
}

fn app_to_int(a: AppearanceChoice) -> i64 {
    match a {
        System => 0,
        Light => 1,
        Dark => 2,
    }
}

fn render_model_glyph(ui: kui_ui::Ui&, provider: const u8[:], size_px: f32, p: kui::ProPalette) -> kui_ui::El {
    if provider == "auto" { return kui::pro_icon(ui, kui::ProIcon.Sparkles, size_px, p.strong); }
    if provider == "claude" { return kui::brand_mark_el(ui, kui::BrandMark.Claude, size_px, p.ink); }
    if provider == "openai" { return kui::brand_mark_el(ui, kui::BrandMark.OpenAi, size_px, p.ink); }
    if provider == "gemini" { return kui::brand_mark_el(ui, kui::BrandMark.Gemini, size_px, p.ink); }
    if provider == "deepseek" { return kui::brand_mark_el(ui, kui::BrandMark.DeepSeek, size_px, p.ink); }
    kui::pro_icon(ui, kui::ProIcon.Bolt, size_px, p.muted)
}

fn render_lang_flag(ui: kui_ui::Ui&, idx: i64) -> kui_ui::El {
    let flags: const u8[:][6] = [
        "<rect width=\"20\" height=\"14\" fill=\"#012169\"/><path d=\"M0 0 20 14M20 0 0 14\" stroke=\"#ffffff\" stroke-width=\"2.8\"/><path d=\"M10 0v14M0 7h20\" stroke=\"#ffffff\" stroke-width=\"4.2\"/><path d=\"M10 0v14M0 7h20\" stroke=\"#c8102e\" stroke-width=\"2.4\"/>",
        "<rect width=\"20\" height=\"4.67\" fill=\"#111111\"/><rect y=\"4.67\" width=\"20\" height=\"4.67\" fill=\"#dd0000\"/><rect y=\"9.33\" width=\"20\" height=\"4.67\" fill=\"#ffce00\"/>",
        "<rect width=\"6.67\" height=\"14\" fill=\"#002395\"/><rect x=\"6.67\" width=\"6.67\" height=\"14\" fill=\"#ffffff\"/><rect x=\"13.33\" width=\"6.67\" height=\"14\" fill=\"#ed2939\"/>",
        "<rect width=\"20\" height=\"3.5\" fill=\"#aa151b\"/><rect y=\"3.5\" width=\"20\" height=\"7\" fill=\"#f1bf00\"/><rect y=\"10.5\" width=\"20\" height=\"3.5\" fill=\"#aa151b\"/>",
        "<rect width=\"20\" height=\"14\" fill=\"#ffffff\"/><circle cx=\"10\" cy=\"7\" r=\"4.2\" fill=\"#bc002d\"/>",
        "<rect width=\"20\" height=\"14\" fill=\"#de2910\"/><circle cx=\"5.2\" cy=\"5.2\" r=\"2.2\" fill=\"#ffde00\"/>",
    ];
    kui_ui::div(ui)
        .w(16.0).h(11.0).flex_none().rounded(2.5).overflow_hidden()
        .border_1().border_color(kgpui::hsla(0.0, 0.0, 0.0, 0.14))
        .flex_row().items_center().justify_center()
        .child(kui_ui::svg_el(ui, flags[clamp(idx, 0, 5)], 16.0, 20.0, kgpui::white()))
}

fn new(id: const u8[:] = "settings-preferences") -> State {
    let init = PreferenceValues {
        default_model_idx: 1,
        image_model_idx: 0,
        language_idx: 0,
        appearance: AppearanceChoice.System,
        auto_app_actions: false,
        chat_tools: ChatToolsConfig { web_search: true, image_generation: true, memory: false },
        instructions: CustomInstructions {
            enabled: true,
            about: buf_from(DEFAULT_ABOUT_TEXT),
            style: [],
        },
        memory_mask: 7,
    };
    State {
        id_str: id,
        workspace: "Acme",
        saved: init,
        draft: init,
        open_picker: OpenPicker.None,
        about_expanded: false,
        style_expanded: false,
        wheel_step: 0,
        toast_kind: 0,
        active_nav: 1,
        sidebar_open: true,
    }
}

fn render_multi_field(
    ui: kui_ui::Ui&,
    eid: u64,
    buf: u8[..256]&,
    placeholder: const u8[:],
    paused: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kui::Editor {
        id: eid,
        mode: kui::InputMode.Multi,
        placeholder: placeholder,
        value: buf,
        cursor: buf.len,
        disabled: paused,
        read_only: paused,
        ..
    };
    let _ = ed.handle_input(ui);
    buf = ed.value;
    let empty = buf.len == 0;
    let shown: const u8[:] = if empty { placeholder } else { buf };
    var box = kui_ui::div(ui)
        .id_u64(eid).role(kgpui::Role.TextInput).aria_label(placeholder)
        .tab_index(if paused { -1 } else { 0 })
        .flex_1().min_w(0.0).h_full().overflow_hidden()
        .child(kui_ui::text_el(ui, shown).text_size(12.5).text_color(if empty { p.faint } else { p.ink }));
    if !paused { box = box.cursor_text(); }
    box
}

fn settings_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[9] {
    [
        kui::ShellNavItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), icon: kui::ProIcon.User, badge: "" },
        kui::ShellNavItem { id: "preferences", label: kui::tr(ui, "Preferences", "偏好设置"), icon: kui::ProIcon.Sliders, badge: "" },
        kui::ShellNavItem { id: "notifications", label: kui::tr(ui, "Notifications", "通知"), icon: kui::ProIcon.Bell, badge: "" },
        kui::ShellNavItem { id: "privacy", label: kui::tr(ui, "Privacy", "隐私"), icon: kui::ProIcon.Shield, badge: "" },
        kui::ShellNavItem { id: "general", label: kui::tr(ui, "General", "常规"), icon: kui::ProIcon.Settings, badge: "" },
        kui::ShellNavItem { id: "members", label: kui::tr(ui, "Members", "成员与团队"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "models", label: kui::tr(ui, "Models", "模型"), icon: kui::ProIcon.Building, badge: "" },
        kui::ShellNavItem { id: "security", label: kui::tr(ui, "Security", "安全"), icon: kui::ProIcon.KeyLock, badge: "" },
        kui::ShellNavItem { id: "billing", label: kui::tr(ui, "Billing", "账单与订阅"), icon: kui::ProIcon.CreditCard, badge: "" },
    ]
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;

    let chat_models: WorkspaceModelOption[6] = [
        WorkspaceModelOption { id: "auto", label: "Auto", provider: "auto", is_image: false, enabled: true },
        WorkspaceModelOption { id: "claude-sonnet-5-5", label: "Claude Sonnet 5.5", provider: "claude", is_image: false, enabled: true },
        WorkspaceModelOption { id: "claude-opus-4-6", label: "Claude Opus 4.6", provider: "claude", is_image: false, enabled: true },
        WorkspaceModelOption { id: "gpt-5-4", label: "GPT-5.4", provider: "openai", is_image: false, enabled: true },
        WorkspaceModelOption { id: "gemini-2-5-pro", label: "Gemini 2.5 Pro", provider: "gemini", is_image: false, enabled: true },
        WorkspaceModelOption { id: "deepseek-r2", label: "DeepSeek R2", provider: "deepseek", is_image: false, enabled: true },
    ];
    let img_models: WorkspaceModelOption[3] = [
        WorkspaceModelOption { id: "gpt-image-2", label: "GPT Image 2", provider: "openai", is_image: true, enabled: true },
        WorkspaceModelOption { id: "imagen-4", label: "Imagen 4", provider: "gemini", is_image: true, enabled: true },
        WorkspaceModelOption { id: "flux-1-1-pro", label: "Flux 1.1 Pro", provider: "flux", is_image: true, enabled: true },
    ];
    let langs: const u8[:][6] = ["English", "Deutsch", "Français", "Español", "日本語", "简体中文"];
    let memories: SavedMemory[3] = [
        SavedMemory { id: "mem-1", text: "Prefers answers in English, but German examples for customer-facing copy", saved_at: "Saved 2 days ago" },
        SavedMemory { id: "mem-2", text: "Works in Figma and Linear; the team ships every second Thursday", saved_at: "Saved last week" },
        SavedMemory { id: "mem-3", text: "Likes short bullet points over long paragraphs", saved_at: "Saved 3 weeks ago" },
    ];

    let chat_trg_eid = kui_ui::eid_child(base, "default-model-trg");
    let img_trg_eid = kui_ui::eid_child(base, "image-model-trg");
    let lang_trg_eid = kui_ui::eid_child(base, "language-trg");
    let web_eid = kui_ui::eid_child(base, "tool-web-search");
    let img_tool_eid = kui_ui::eid_child(base, "tool-image-gen");
    let mem_tool_eid = kui_ui::eid_child(base, "tool-memory");
    let exp_about_eid = kui_ui::eid_child(base, "expand-about");
    let exp_style_eid = kui_ui::eid_child(base, "expand-style");
    let about_ed_eid = kui_ui::eid_child(base, "about-ed");
    let style_ed_eid = kui_ui::eid_child(base, "style-ed");
    let wheel_next_eid = kui_ui::eid_child(base, "wheel-step");

    if ui.was_clicked(chat_trg_eid) {
        st.open_picker = if st.open_picker == OpenPicker.DefaultModel { OpenPicker.None } else { OpenPicker.DefaultModel };
    }
    if ui.was_clicked(img_trg_eid) {
        st.open_picker = if st.open_picker == OpenPicker.ImageModel { OpenPicker.None } else { OpenPicker.ImageModel };
    }
    if ui.was_clicked(lang_trg_eid) {
        st.open_picker = if st.open_picker == OpenPicker.Language { OpenPicker.None } else { OpenPicker.Language };
    }
    if ui.was_clicked(wheel_next_eid) {
        st.wheel_step = (st.wheel_step + 1) % 5;
    }

    if st.open_picker == OpenPicker.DefaultModel {
        for i in 0..6 {
            if ui.was_clicked(kui_ui::eid_index(base, 100 + i)) {
                st.draft.default_model_idx = i;
                st.saved.default_model_idx = i;
                st.open_picker = OpenPicker.None;
                st.toast_kind = 2;
            }
        }
    } else if st.open_picker == OpenPicker.ImageModel {
        for i in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(base, 200 + i)) {
                st.draft.image_model_idx = i;
                st.saved.image_model_idx = i;
                st.open_picker = OpenPicker.None;
                st.toast_kind = 3;
            }
        }
    } else if st.open_picker == OpenPicker.Language {
        for i in 0..6 {
            if ui.was_clicked(kui_ui::eid_index(base, 300 + i)) {
                st.draft.language_idx = i;
                st.saved.language_idx = i;
                st.open_picker = OpenPicker.None;
                st.toast_kind = 4;
            }
        }
    }

    // Appearance radio clicks
    for ai in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 400 + ai)) {
            let ch = app_from_int(ai);
            st.draft.appearance = ch;
            st.saved.appearance = ch;
        }
    }

    // Chat tool tiles clicks
    if ui.was_clicked(web_eid) {
        st.draft.chat_tools.web_search = !st.draft.chat_tools.web_search;
        st.saved.chat_tools.web_search = st.draft.chat_tools.web_search;
    }
    if ui.was_clicked(img_tool_eid) {
        st.draft.chat_tools.image_generation = !st.draft.chat_tools.image_generation;
        st.saved.chat_tools.image_generation = st.draft.chat_tools.image_generation;
    }
    if ui.was_clicked(mem_tool_eid) {
        st.draft.chat_tools.memory = !st.draft.chat_tools.memory;
        st.saved.chat_tools.memory = st.draft.chat_tools.memory;
    }
    if ui.was_clicked(exp_about_eid) { st.about_expanded = !st.about_expanded; }
    if ui.was_clicked(exp_style_eid) { st.style_expanded = !st.style_expanded; }

    // Memory forget clicks
    for mi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 500 + mi)) {
            st.draft.memory_mask = st.draft.memory_mask & ~(1 << mi);
            st.saved.memory_mask = st.draft.memory_mask;
            st.toast_kind = 5;
        }
    }

    let auto_app_sw, auto_app_hit = kui::pro_switch(ui, str(st.id_str, "-auto-app"), st.draft.auto_app_actions, "");
    if auto_app_hit { st.saved.auto_app_actions = st.draft.auto_app_actions; }

    let instr_sw, instr_hit = kui::pro_switch(ui, str(st.id_str, "-use-instr"), st.draft.instructions.enabled, "");
    if instr_hit { st.saved.instructions.enabled = st.draft.instructions.enabled; }

    let switch_auto_btn, switch_auto_hit = kui::pro_btn(ui, str(st.id_str, "-switch-auto"), kui::tr(ui, "Switch to Auto", "切换为自动"), kui::ProBtnStyle.Primary, 28.0);
    if switch_auto_hit {
        st.draft.default_model_idx = 0;
        st.saved.default_model_idx = 0;
        st.toast_kind = 2;
    }

    let clear_mem_btn, clear_mem_hit = kui::pro_btn(ui, str(st.id_str, "-clear-mem"), kui::tr(ui, "Clear all", "全部清空"), kui::ProBtnStyle.Secondary, 26.0);
    if clear_mem_hit && st.draft.memory_mask != 0 {
        st.draft.memory_mask = 0;
        st.saved.memory_mask = 0;
        st.toast_kind = 6;
    }

    let empty_cta_btn, empty_cta_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-empty-mem-cta"),
        if st.draft.chat_tools.memory { kui::tr(ui, "Start a chat", "开始新对话") } else { kui::tr(ui, "Turn on memory", "开启记忆") },
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if empty_cta_hit && !st.draft.chat_tools.memory {
        st.draft.chat_tools.memory = true;
        st.saved.chat_tools.memory = true;
    }

    let paused = !st.draft.instructions.enabled;
    let about_el = render_multi_field(
        ui,
        about_ed_eid,
        st.draft.instructions.about,
        kui::tr(ui, "What should the model know about you to answer better?", "告诉模型你的职责、行业背景或常处理的问题，以便提供更贴合的回答。"),
        paused,
    );
    let style_el = render_multi_field(
        ui,
        style_ed_eid,
        st.draft.instructions.style,
        kui::tr(ui, "E.g. Short and direct. Bullet points for lists. Say when you're unsure.", "例如：简短直接。列表使用要点符号。不确定时请明确说明。"),
        paused,
    );

    let dirty = st.draft.instructions.about != st.saved.instructions.about
        || st.draft.instructions.style != st.saved.instructions.style;
    let discard_btn, discard_hit = kui::pro_btn(ui, str(st.id_str, "-discard"), kui::tr(ui, "Discard", "放弃修改"), kui::ProBtnStyle.Secondary, 28.0);
    let save_btn, save_hit = kui::pro_btn(ui, str(st.id_str, "-save"), kui::tr(ui, "Save changes", "保存更改"), kui::ProBtnStyle.Primary, 28.0);
    if discard_hit {
        st.draft.instructions.about = st.saved.instructions.about;
        st.draft.instructions.style = st.saved.instructions.style;
    }
    if save_hit && dirty {
        st.saved.instructions.about = st.draft.instructions.about;
        st.saved.instructions.style = st.draft.instructions.style;
        st.toast_kind = 1;
    }

    let input_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let cur_chat = chat_models[clamp(st.draft.default_model_idx, 0, 5)];
    let cur_img = img_models[clamp(st.draft.image_model_idx, 0, 2)];
    let cur_lang = langs[clamp(st.draft.language_idx, 0, 5)];
    let is_auto = st.draft.default_model_idx == 0;

    // Default chat model picker
    let chat_open = st.open_picker == OpenPicker.DefaultModel;
    var chat_col = kui_ui::div(ui).w(if narrow { 185.0 } else { 205.0 }).flex_none().flex_col().gap(4.0)
        .child(
            kui_ui::div(ui).id_u64(chat_trg_eid).role(kgpui::Role.ComboBox).tab_index(0).expanded(chat_open)
                .w_full().h(32.0).pl(10.0).pr(8.0).rounded(7.0).bg(input_bg).border_1().border_color(if chat_open { p.focus } else { p.line_strong })
                .flex_row().items_center().gap(8.0).cursor_pointer()
                .child(render_model_glyph(ui, cur_chat.provider, 15.0, p))
                .child(kui_ui::text_el(ui, cur_chat.label).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate())
                .child(kui::pro_icon(ui, if chat_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted))
        );
    if chat_open {
        var ml = kui_ui::div(ui).w_full().p(4.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for i in 0..6 {
            let m = chat_models[i];
            let sel = st.draft.default_model_idx == i;
            var opt = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 100 + i)).role(kgpui::Role.ListBoxOption).selected(sel)
                .h(28.0).px_pad(8.0).rounded(6.0).bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(render_model_glyph(ui, m.provider, 14.0, p))
                .child(kui_ui::text_el(ui, m.label).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate());
            if sel { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            ml = ml.child(opt);
        }
        chat_col = chat_col.child(ml);
    }

    // Image model picker
    let img_open = st.open_picker == OpenPicker.ImageModel;
    var img_col = kui_ui::div(ui).w(if narrow { 185.0 } else { 205.0 }).flex_none().flex_col().gap(4.0)
        .child(
            kui_ui::div(ui).id_u64(img_trg_eid).role(kgpui::Role.ComboBox).tab_index(0).expanded(img_open)
                .w_full().h(32.0).pl(10.0).pr(8.0).rounded(7.0).bg(input_bg).border_1().border_color(if img_open { p.focus } else { p.line_strong })
                .flex_row().items_center().gap(8.0).cursor_pointer()
                .child(render_model_glyph(ui, cur_img.provider, 15.0, p))
                .child(kui_ui::text_el(ui, cur_img.label).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate())
                .child(kui::pro_icon(ui, if img_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted))
        );
    if img_open {
        var il = kui_ui::div(ui).w_full().p(4.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for i in 0..3 {
            let m = img_models[i];
            let sel = st.draft.image_model_idx == i;
            var opt = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 200 + i)).role(kgpui::Role.ListBoxOption).selected(sel)
                .h(28.0).px_pad(8.0).rounded(6.0).bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(render_model_glyph(ui, m.provider, 14.0, p))
                .child(kui_ui::text_el(ui, m.label).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate());
            if sel { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            il = il.child(opt);
        }
        img_col = img_col.child(il);
    }

    // Auto banner: either interactive Model Wheel (when Auto) or Switch to Auto nudge
    var auto_banner = kui_ui::div(ui);
    if is_auto {
        let w_idx = st.wheel_step % 5;
        let prev_m = chat_models[1 + ((w_idx + 4) % 5)];
        let cur_m = chat_models[1 + w_idx];
        let next_m = chat_models[1 + ((w_idx + 1) % 5)];
        let drum = kui_ui::div(ui)
            .id_u64(wheel_next_eid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
            .w(210.0).flex_none().py_pad(6.0).px_pad(8.0).rounded(10.0)
            .flex_col().items_center().gap(4.0)
            .child(
                kui_ui::div(ui).h(26.0).px_pad(10.0).opacity(0.45).flex_row().items_center().gap(7.0)
                    .child(render_model_glyph(ui, prev_m.provider, 13.0, p))
                    .child(kui_ui::text_el(ui, prev_m.label).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w_full().h(34.0).px_pad(10.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong)
                    .flex_row().items_center().justify_center().gap(8.0)
                    .child(render_model_glyph(ui, cur_m.provider, 15.0, p))
                    .child(kui_ui::text_el(ui, cur_m.label).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).h(26.0).px_pad(10.0).opacity(0.45).flex_row().items_center().gap(7.0)
                    .child(render_model_glyph(ui, next_m.provider, 13.0, p))
                    .child(kui_ui::text_el(ui, next_m.label).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
        auto_banner = kui_ui::div(ui)
            .ml(16.0).mr(12.0).mb(12.0).px_pad(16.0).py_pad(14.0).rounded(10.0).bg(p.page)
            .flex_row().items_center().gap(18.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "How Auto works", "自动模式工作原理")).text_size(13.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Auto picks the model and how long it thinks for each message – the strongest one for hard questions, a fast one for quick replies.", "自动模式会为每条消息选择最合适的模型与思考时长——复杂问题调用最强模型，快速问答即时响应。")).text_size(12.0).text_color(p.muted).mb(6.0))
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "The best answer for what it costs", "平衡回答质量与额度成本")).text_size(12.0).text_color(p.ink))
                    )
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Only models you've turned on, hosted in the EU first", "仅使用工作区已启用的模型，优先合规区域托管")).text_size(12.0).text_color(p.ink))
                    )
            )
            .child(drum);
    } else {
        auto_banner = kui_ui::div(ui)
            .ml(16.0).mr(12.0).mb(12.0).py_pad(12.0).pl(14.0).pr(12.0).rounded(10.0).bg(p.page)
            .flex_row().items_center().gap(12.0)
            .child(
                kui_ui::div(ui).size(32.0).flex_none().rounded(9.0).bg(p.card).border_1().border_color(p.line)
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 16.0, p.strong))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Get more out of your plan with Auto", "开启自动模式，让套餐额度更耐用")).text_size(13.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "It picks the right model for each message, so quick questions don't use up your credits.", "为每条消息自动挑选合适模型，简单提问不再消耗高阶模型额度。")).text_size(12.0).text_color(p.muted))
            )
            .child(switch_auto_btn);
    }

    let models_card = kui_ui::div(ui)
        .w_full().mt(10.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).flex_row().items_start().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Default model", "默认模型")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Picked whenever you start a new chat", "每次发起新对话时默认选中")).text_size(12.0).text_color(p.muted))
                )
                .child(chat_col)
        )
        .child(auto_banner)
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line).flex_row().items_start().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Image model", "图像模型")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Used when you ask for a picture", "在你需要生成图片时使用")).text_size(12.0).text_color(p.muted))
                )
                .child(img_col)
        );

    // Language & Appearance card
    let lang_open = st.open_picker == OpenPicker.Language;
    var lang_col = kui_ui::div(ui).w(160.0).flex_none().flex_col().gap(4.0)
        .child(
            kui_ui::div(ui).id_u64(lang_trg_eid).role(kgpui::Role.ComboBox).tab_index(0).expanded(lang_open)
                .w_full().h(32.0).pl(10.0).pr(8.0).rounded(7.0).bg(input_bg).border_1().border_color(if lang_open { p.focus } else { p.line_strong })
                .flex_row().items_center().gap(8.0).cursor_pointer()
                .child(render_lang_flag(ui, st.draft.language_idx))
                .child(kui_ui::text_el(ui, cur_lang).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate())
                .child(kui::pro_icon(ui, if lang_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted))
        );
    if lang_open {
        var ll = kui_ui::div(ui).w_full().p(4.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for i in 0..6 {
            let sel = st.draft.language_idx == i;
            var opt = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 300 + i)).role(kgpui::Role.ListBoxOption).selected(sel)
                .h(28.0).px_pad(8.0).rounded(6.0).bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(render_lang_flag(ui, i))
                .child(kui_ui::text_el(ui, langs[i]).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate());
            if sel { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            ll = ll.child(opt);
        }
        lang_col = lang_col.child(ll);
    }

    let app_labels: const u8[:][3] = [
        kui::tr(ui, "System", "跟随系统"),
        kui::tr(ui, "Light", "浅色"),
        kui::tr(ui, "Dark", "深色"),
    ];
    let app_svgs: const u8[:][3] = [SYSTEM_MONITOR_SVG, SUN_SVG, MOON_SVG];
    var app_seg = kui_ui::div(ui)
        .h(30.0).p(2.0).rounded(8.0).bg(p.chip).flex_none()
        .flex_row().items_center().gap(2.0);
    for ai in 0..3 {
        let act = app_to_int(st.draft.appearance) == ai;
        var seg_btn = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(base, 400 + ai)).role(kgpui::Role.RadioButton).tab_index(0).selected(act)
            .h(26.0).px_pad(9.0).rounded(6.0).cursor_pointer()
            .bg(if act { p.card } else { kgpui::transparent_black() })
            .hover_bg(if act { p.card } else { p.hover })
            .flex_row().items_center().gap(5.0)
            .child(kui_ui::svg_el(ui, app_svgs[ai], 13.5, 24.0, if act { p.ink } else { p.muted }))
            .child(kui_ui::text_el(ui, app_labels[ai]).text_size(12.0).font_medium().text_color(if act { p.ink } else { p.text }).whitespace_nowrap());
        if act { seg_btn = seg_btn.border_1().border_color(p.line); }
        app_seg = app_seg.child(seg_btn);
    }

    let lang_app_card = kui_ui::div(ui)
        .w_full().mt(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).flex_row().items_start().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Language", "语言")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "For menus and the assistant's answers", "用于界面菜单与助手的默认回复语言")).text_size(12.0).text_color(p.muted))
                )
                .child(lang_col)
        )
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Appearance", "外观")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "System follows your device", "跟随系统会自动匹配你的设备主题")).text_size(12.0).text_color(p.muted))
                )
                .child(app_seg)
        );

    // Find app actions card
    let app_actions_card = kui_ui::div(ui)
        .w_full().mt(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0)
        .flex_row().items_center().justify_between().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Find app actions on its own", "自动发现可用应用操作")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui::pro_badge(ui, "Beta", kui::ProTone.Neutral, false))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "The chat can use connected apps without you tagging them first", "无需先用 @ 提及，对话可自动调用已连接的应用工具")).text_size(12.0).text_color(p.muted))
        )
        .child(auto_app_sw);

    // Chat tools 3-column tiles
    let tool_eids: u64[3] = [web_eid, img_tool_eid, mem_tool_eid];
    let tool_svgs: const u8[:][3] = [TOOL_WEB_SEARCH_SVG, TOOL_IMAGE_GEN_SVG, TOOL_MEMORY_SVG];
    let tool_titles: const u8[:][3] = [
        kui::tr(ui, "Web search", "网页搜索"),
        kui::tr(ui, "Image generation", "图像生成"),
        kui::tr(ui, "Memory", "跨对话记忆"),
    ];
    let tool_caps: const u8[:][3] = [
        kui::tr(ui, "Looks things up when it needs fresh facts", "需要最新信息时自动检索网页"),
        kui::tr(ui, "Draws pictures when you ask for one", "按你的描述绘制配图与插画"),
        kui::tr(ui, "Remembers things you tell it across chats", "在不同对话间记住你交代的偏好与事实"),
    ];
    let tool_on: bool[3] = [st.draft.chat_tools.web_search, st.draft.chat_tools.image_generation, st.draft.chat_tools.memory];
    let check_fill = if p.dark { p.blue } else { kui_ui::rgb(0x171717) };

    var tools_row = kui_ui::div(ui).w_full().mt(10.0).flex_row().gap(8.0);
    for ti in 0..3 {
        let on = tool_on[ti];
        var chk = kui_ui::div(ui).size(16.0).flex_none().rounded(5.0).flex_row().items_center().justify_center();
        if on {
            chk = chk.bg(check_fill).child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, kgpui::white()));
        } else {
            chk = chk.border_1().border_color(p.line_strong);
        }
        tools_row = tools_row.child(
            kui_ui::div(ui)
                .id_u64(tool_eids[ti]).role(kgpui::Role.CheckBox).tab_index(0).checked(on)
                .flex_1().min_w(0.0).pt(12.0).pb(14.0).px_pad(13.0).rounded(12.0)
                .bg(p.card).border_1().border_color(if on { p.line_strong } else { p.line })
                .cursor_pointer().flex_col().gap(3.0)
                .child(
                    kui_ui::div(ui).w_full().mb(6.0).flex_row().items_center().justify_between()
                        .child(kui_ui::svg_el(ui, tool_svgs[ti], 16.0, 24.0, if on { p.strong } else { p.muted }))
                        .child(chk)
                )
                .child(kui_ui::text_el(ui, tool_titles[ti]).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, tool_caps[ti]).text_size(11.5).text_color(p.muted))
        );
    }

    // Custom instructions card
    let about_h: f32 = if st.about_expanded { 128.0 } else { 68.0 };
    let style_h: f32 = if st.style_expanded { 128.0 } else { 68.0 };
    let instr_body = kui_ui::div(ui)
        .w_full().border_t_1().border_color(p.line).pt(12.0).pb(14.0).px_pad(16.0)
        .opacity(if paused { 0.45 } else { 1.0 })
        .flex_col().gap(12.0)
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(5.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "About you", "关于你")).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::div(ui).relative().w_full().h(about_h).py_pad(7.0).pl(10.0).pr(34.0)
                        .rounded(8.0).bg(if paused { p.subtle } else { input_bg }).border_1().border_color(p.line_strong)
                        .flex_row().items_start().child(about_el)
                        .child(
                            kui_ui::div(ui).id_u64(exp_about_eid).role(kgpui::Role.Button).tab_index(0)
                                .absolute().top(4.0).right(4.0).size(24.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui_ui::svg_el(ui, if st.about_expanded { COLLAPSE_SVG } else { EXPAND_SVG }, 14.0, 24.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().justify_end()
                        .child(kui_ui::text_el(ui, str(st.draft.instructions.about.len, " / 1,500")).text_size(11.5).font_mono().text_color(p.faint))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(5.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "How it should answer", "回答风格与要求")).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::div(ui).relative().w_full().h(style_h).py_pad(7.0).pl(10.0).pr(34.0)
                        .rounded(8.0).bg(if paused { p.subtle } else { input_bg }).border_1().border_color(p.line_strong)
                        .flex_row().items_start().child(style_el)
                        .child(
                            kui_ui::div(ui).id_u64(exp_style_eid).role(kgpui::Role.Button).tab_index(0)
                                .absolute().top(4.0).right(4.0).size(24.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui_ui::svg_el(ui, if st.style_expanded { COLLAPSE_SVG } else { EXPAND_SVG }, 14.0, 24.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().justify_end()
                        .child(kui_ui::text_el(ui, str(st.draft.instructions.style.len, " / 1,500")).text_size(11.5).font_mono().text_color(p.faint))
                )
        );

    let instr_card = kui_ui::div(ui)
        .w_full().mt(10.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).flex_row().items_center().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Use my instructions", "启用我的自定义指令")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Turn them off for a while without losing them", "可暂时关闭指令而不丢失已填写内容")).text_size(12.0).text_color(p.muted))
                )
                .child(instr_sw)
        )
        .child(instr_body);

    // Memory section
    let has_mem = (st.draft.memory_mask & 7) != 0;
    var mem_head = kui_ui::div(ui).w_full().mt(24.0).flex_row().items_end().justify_between().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Memory", "记忆库")).text_size(14.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "What the assistant has kept from your chats. Only you can see it.", "助手从过往对话中保留的偏好记录，仅你自己可见。")).text_size(12.5).text_color(p.muted))
        );
    if has_mem { mem_head = mem_head.child(clear_mem_btn); }

    var mem_sec = kui_ui::div(ui).w_full().flex_col().child(mem_head);
    if !st.draft.chat_tools.memory && has_mem {
        mem_sec = mem_sec.child(
            kui_ui::div(ui).w_full().mt(10.0).py_pad(9.0).px_pad(12.0).rounded(10.0).bg(p.page)
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::svg_el(ui, INFO_CIRCLE_SVG, 15.0, 24.0, p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Memory is off, so nothing new is kept. Turn it on under Chat tools.", "跨对话记忆当前已关闭，不会保存新内容。可在上方「对话工具」中开启。")).flex_1().min_w(0.0).text_size(12.0).text_color(p.muted))
        );
    }
    if has_mem {
        var mcard = kui_ui::div(ui).w_full().mt(10.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col();
        var shown_idx: i64 = 0;
        for mi in 0..3 {
            if ((st.draft.memory_mask >> mi) & 1) == 0 { continue; }
            let m = memories[mi];
            var row = kui_ui::div(ui)
                .min_h(50.0).py_pad(9.0).pl(16.0).pr(12.0)
                .flex_row().items_center().justify_between().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, m.text).text_size(12.5).text_color(p.ink))
                        .child(kui_ui::text_el(ui, m.saved_at).text_size(11.5).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 500 + mi)).role(kgpui::Role.Button).tab_index(0)
                        .size(28.0).flex_none().rounded(8.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted))
                );
            if shown_idx > 0 { row = row.border_t_1().border_color(p.line); }
            mcard = mcard.child(row);
            shown_idx += 1;
        }
        mem_sec = mem_sec.child(mcard);
    } else {
        let cap = if st.draft.chat_tools.memory {
            kui::tr(ui, "Facts and preferences the assistant keeps from your chats will show up here.", "助手从对话中记住的事实与偏好会显示在这里。")
        } else {
            kui::tr(ui, "Turn on memory so the assistant can keep helpful details across chats.", "开启跨对话记忆后，助手会在不同对话间记住有用的信息。")
        };
        mem_sec = mem_sec.child(
            kui_ui::div(ui).w_full().mt(10.0).flex_col().items_center().gap(8.0)
                .child(kui::pro_empty_state(ui, kui::ProIcon.Memory, kui::tr(ui, "No memories yet", "暂无已存记忆"), cap))
                .child(empty_cta_btn)
        );
    }

    let scroll_col = kui_ui::div(ui)
        .w_full().max_w(720.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Preferences", "偏好设置")).text_size(22.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Make the assistant work the way you do.", "让助手按照你的工作习惯协作。")).text_size(13.0).text_color(p.text).mt(3.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Models", "模型默认项")).text_size(14.0).font_medium().text_color(p.strong).mt(22.0))
        .child(models_card)
        .child(lang_app_card)
        .child(app_actions_card)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Chat tools", "对话工具")).text_size(14.0).font_medium().text_color(p.strong).mt(24.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Extra tools for your own chats. Agents bring their own.", "适用于你个人对话的扩展工具。智能体会自带其专属工具。")).text_size(12.5).text_color(p.muted).mt(2.0))
        .child(tools_row)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Custom instructions", "自定义指令")).text_size(14.0).font_medium().text_color(p.strong).mt(24.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Added to every message you send, so you don't have to repeat yourself.", "会自动附带在你发送的每条消息中，免去重复说明。")).text_size(12.5).text_color(p.muted).mt(2.0))
        .child(instr_card)
        .child(mem_sec);

    var page = kui_ui::div(ui)
        .relative().size_full().bg(p.panel).overflow_hidden()
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "scroll"))
                .size_full().overflow_y_scroll()
                .pt(22.0).pb(if dirty { 76.0 } else { 32.0 }).px_pad(if narrow { 18.0 } else { 28.0 })
                .flex_col().items_center()
                .child(scroll_col)
        );

    if dirty {
        page = page.child(
            kui_ui::div(ui).absolute().bottom(14.0).left(0.0).right(0.0).flex_row().justify_center().px_pad(16.0)
                .child(
                    kui_ui::div(ui).h(42.0).pl(14.0).pr(8.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
                        .flex_row().items_center().gap(12.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Unsaved changes", "有未保存的更改")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(discard_btn).child(save_btn))
                )
        );
    }

    if st.toast_kind != 0 {
        let tmsg = if st.toast_kind == 1 { kui::tr(ui, "Preferences saved", "偏好设置已保存") }
            else if st.toast_kind == 2 { kui::tr(ui, "Default model updated", "默认模型已更新") }
            else if st.toast_kind == 3 { kui::tr(ui, "Image model updated", "图像模型已更新") }
            else if st.toast_kind == 4 { kui::tr(ui, "Language updated", "语言偏好已更新") }
            else if st.toast_kind == 5 { kui::tr(ui, "Memory forgotten", "已移除该条记忆") }
            else { kui::tr(ui, "All memories cleared", "已清空全部记忆") };
        page = page.child(kui_ui::div(ui).absolute().top(12.0).right(14.0).child(kui::pro_toast_banner(ui, tmsg, p.green)));
    }

    let navs = settings_nav_items(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), st.workspace, navs, st.active_nav, st.sidebar_open, page, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:settings-preferences");
    let sid2 = kui_ui::eid_child(sid, "meta");
    let s_ab_s = kui_ui::eid_child(sid, "sab");
    let s_st_s = kui_ui::eid_child(sid, "sst");
    let s_ab_d = kui_ui::eid_child(sid, "dab");
    let s_st_d = kui_ui::eid_child(sid, "dst");

    var b1: i64 = 0;
    var b2: i64 = 0;
    var side_closed = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // default_model=1 (Claude Sonnet 5.5), img=0, lang=0, app=0, auto_app=0, web=1, img_gen=1, mem=0, instr_en=1, mem_mask=7
            r.int_val = 1 | (1 << 11) | (1 << 12) | (1 << 14) | (7 << 15);
        }
        b1 = r.int_val;
        side_closed = r.bool_val;
    }
    {
        let r2 .= ui.state_of(sid2);
        b2 = r2.int_val;
    }

    let vals = PreferenceValues {
        default_model_idx: b1 & 7,
        image_model_idx: (b1 >> 3) & 3,
        language_idx: (b1 >> 5) & 7,
        appearance: app_from_int((b1 >> 8) & 3),
        auto_app_actions: ((b1 >> 10) & 1) != 0,
        chat_tools: ChatToolsConfig {
            web_search: ((b1 >> 11) & 1) != 0,
            image_generation: ((b1 >> 12) & 1) != 0,
            memory: ((b1 >> 13) & 1) != 0,
        },
        instructions: CustomInstructions {
            enabled: ((b1 >> 14) & 1) != 0,
            about: ui.read_text_state(s_ab_s, DEFAULT_ABOUT_TEXT),
            style: ui.read_text_state(s_st_s, ""),
        },
        memory_mask: (b1 >> 15) & 7,
    };
    var draft_vals = vals;
    draft_vals.instructions.about = ui.read_text_state(s_ab_d, DEFAULT_ABOUT_TEXT);
    draft_vals.instructions.style = ui.read_text_state(s_st_d, "");

    let op_v = b2 & 3;
    let open_picker = if op_v == 1 { OpenPicker.DefaultModel } else if op_v == 2 { OpenPicker.ImageModel } else if op_v == 3 { OpenPicker.Language } else { OpenPicker.None };

    var st = State {
        id_str: "settings-preferences",
        workspace: "Acme",
        saved: vals,
        draft: draft_vals,
        open_picker: open_picker,
        about_expanded: ((b2 >> 2) & 1) != 0,
        style_expanded: ((b2 >> 3) & 1) != 0,
        wheel_step: (b2 >> 4) & 7,
        toast_kind: (b2 >> 7) & 7,
        active_nav: 1,
        sidebar_open: !side_closed,
    };

    let el = st.render(ui);

    ui.write_text_state(s_ab_s, st.saved.instructions.about);
    ui.write_text_state(s_st_s, st.saved.instructions.style);
    ui.write_text_state(s_ab_d, st.draft.instructions.about);
    ui.write_text_state(s_st_d, st.draft.instructions.style);

    let op_out = match st.open_picker { None => 0, DefaultModel => 1, ImageModel => 2, Language => 3 };
    {
        let rw .= ui.state_of(sid);
        rw.int_val = (st.saved.default_model_idx & 7)
            | ((st.saved.image_model_idx & 3) << 3)
            | ((st.saved.language_idx & 7) << 5)
            | ((app_to_int(st.saved.appearance) & 3) << 8)
            | (if st.saved.auto_app_actions { 1 << 10 } else { 0 })
            | (if st.saved.chat_tools.web_search { 1 << 11 } else { 0 })
            | (if st.saved.chat_tools.image_generation { 1 << 12 } else { 0 })
            | (if st.saved.chat_tools.memory { 1 << 13 } else { 0 })
            | (if st.saved.instructions.enabled { 1 << 14 } else { 0 })
            | ((st.saved.memory_mask & 7) << 15);
        rw.bool_val = !st.sidebar_open;
    }
    {
        let rw2 .= ui.state_of(sid2);
        rw2.int_val = (op_out & 3)
            | (if st.about_expanded { 1 << 2 } else { 0 })
            | (if st.style_expanded { 1 << 3 } else { 0 })
            | ((st.wheel_step & 7) << 4)
            | ((st.toast_kind & 7) << 7);
    }
    el
}
