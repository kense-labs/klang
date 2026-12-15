// SettingsPreferences — Personal preferences screen for default chat & image models
// (workspace-filtered, including Auto with a continuous 5-slot cosine-projected Model Wheel),
// language with flags, appearance segmented control with sliding pill, autonomous app-action
// toggle, 3-column chat tools, pauseable 1,500-character custom instructions via LongEditor,
// and dynamic personal memory management inside AppShell (Settings preset) or standalone mode.
// Faithful 1:1 pure-K source-to-source port of KUI registry/src/components/settings_preferences.rs.

namespace kui_settings_preferences;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.brand_mark;
import primitives.control;
import primitives.editor;
import primitives.flyout;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_INSTRUCTION_CHARS: i64 = 1500;
const WHEEL_STEP_MS: f32 = 2200.0;
const WHEEL_GLIDE_MS: f32 = 560.0;

const CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";
const EXPAND_SVG: const u8[:] = "<path d=\"M16.5 3h4.5v4.5M21 3l-6 6M7.5 21H3v-4.5M3 21l6-6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"/>";
const COLLAPSE_SVG: const u8[:] = "<path d=\"M15 9h6M15 9V3M15 9l6-6M9 15H3M9 15v6M9 15l-6 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"/>";
const INFO_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const SYSTEM_MONITOR_SVG: const u8[:] = "<path d=\"M14 21H16M14 21C13.1716 21 12.5 20.3284 12.5 19.5V17L12 17M14 21H10M10 21H8M10 21C10.8284 21 11.5 20.3284 11.5 19.5V17L12 17M12 17V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M16 3H8C5.17157 3 3.75736 3 2.87868 3.87868C2 4.75736 2 6.17157 2 9V11C2 13.8284 2 15.2426 2.87868 16.1213C3.75736 17 5.17157 17 8 17H16C18.8284 17 20.2426 17 21.1213 16.1213C22 15.2426 22 13.8284 22 11V9C22 6.17157 22 4.75736 21.1213 3.87868C20.2426 3 18.8284 3 16 3Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const SUN_SVG: const u8[:] = "<path d=\"M17 12C17 14.7614 14.7614 17 12 17C9.23858 17 7 14.7614 7 12C7 9.23858 9.23858 7 12 7C14.7614 7 17 9.23858 17 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M12 2V3.5M12 20.5V22M19.0708 19.0713L18.0101 18.0106M5.98926 5.98926L4.9286 4.9286M22 12H20.5M3.5 12H2M19.0713 4.92871L18.0106 5.98937M5.98975 18.0107L4.92909 19.0714\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/>";
const MOON_SVG: const u8[:] = "<path d=\"M21.5 14.0784C20.3003 14.7189 18.9301 15.0821 17.4751 15.0821C12.7491 15.0821 8.91792 11.2509 8.91792 6.52485C8.91792 5.06986 9.28105 3.69968 9.92163 2.5C5.66765 3.49698 2.5 7.31513 2.5 11.8731C2.5 17.1899 6.8101 21.5 12.1269 21.5C16.6849 21.5 20.503 18.3324 21.5 14.0784Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const TOOL_WEB_SEARCH_SVG: const u8[:] = "<path d=\"M22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/><path d=\"M20 5.69899C19.0653 5.76636 17.8681 6.12824 17.0379 7.20277C15.5385 9.14361 14.039 9.30556 13.0394 8.65861C11.5399 7.6882 12.8 6.11636 11.0401 5.26215C9.89313 4.70542 9.73321 3.19045 10.3716 2\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M2 11C2.7625 11.6621 3.83046 12.2682 5.08874 12.2682C7.68843 12.2682 8.20837 12.7649 8.20837 14.7518C8.20837 16.7387 8.20837 16.7387 8.72831 18.2288C9.06651 19.1981 9.18472 20.1674 8.5106 21\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M19.8988 19.9288L22 22M21.1083 17.0459C21.1083 19.2805 19.2932 21.0919 17.0541 21.0919C14.8151 21.0919 13 19.2805 13 17.0459C13 14.8114 14.8151 13 17.0541 13C19.2932 13 21.1083 14.8114 21.1083 17.0459Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/>";
const TOOL_IMAGE_GEN_SVG: const u8[:] = "<circle cx=\"7.5\" cy=\"7.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M5 21C9.37246 15.775 14.2741 8.88406 21.4975 13.5424\" stroke=\"currentColor\" stroke-width=\"1.9\"/>";
const TOOL_MEMORY_SVG: const u8[:] = "<path d=\"M15.1449 5.20762C14.5031 4.46785 13.5562 4 12.5 4C11.0033 4 9.72595 4.93951 9.22564 6.26097C8.85144 6.09327 8.43661 6 8 6C6.34315 6 5 7.34315 5 9C5 9.01673 5.00014 9.03343 5.00041 9.05009M15.1449 5.20762C15.5725 5.07274 16.0278 5 16.5 5C18.9853 5 21 7.01472 21 9.5C21 10.1296 20.8707 10.729 20.6372 11.273M15.1449 5.20762C13.7981 5.63239 12.7249 6.67345 12.2561 8C12.1435 8.31841 12.0658 8.65327 12.0275 9M9.05001 14C9.28164 15.1411 10.2905 16 11.5 16C11.7548 16 11.8823 16 11.9998 16.014C12.5855 16.0835 13.1107 16.4081 13.4348 16.9009C13.4999 16.9997 13.5569 17.1137 13.6708 17.3416L15 20M9.05001 14C9.01722 13.8384 9 13.6712 9 13.5C9 12.6822 9.39267 11.9561 9.99976 11.5M9.05001 14H4.5C3.11929 14 2 12.8807 2 11.5C2 10.1193 3.11929 9 4.5 9C4.67138 9 4.83873 9.01724 5.00041 9.05009M20.6372 11.273C20.2961 11.0985 19.9095 11 19.5 11C18.2905 11 17.2816 11.8589 17.05 13M20.6372 11.273C21.4462 11.687 22 12.5288 22 13.5C22 14.8807 20.8807 16 19.5 16C18.2904 16 17.4531 17.2082 17.8778 18.3408L18.5 20M5.00041 9.05009C5.01267 9.7988 5.2992 10.4808 5.76389 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const FLAG_EN_SVG: const u8[:] = "<svg viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#012169\"/><path d=\"M0 0 20 14M20 0 0 14\" stroke=\"#ffffff\" stroke-width=\"2.8\"/><path d=\"M0 0 20 14M20 0 0 14\" stroke=\"#c8102e\" stroke-width=\"1\"/><path d=\"M10 0v14M0 7h20\" stroke=\"#ffffff\" stroke-width=\"4.2\"/><path d=\"M10 0v14M0 7h20\" stroke=\"#c8102e\" stroke-width=\"2.4\"/></svg>";
const FLAG_DE_SVG: const u8[:] = "<svg viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"4.67\" fill=\"#111111\"/><rect y=\"4.67\" width=\"20\" height=\"4.67\" fill=\"#dd0000\"/><rect y=\"9.33\" width=\"20\" height=\"4.67\" fill=\"#ffce00\"/></svg>";
const FLAG_FR_SVG: const u8[:] = "<svg viewBox=\"0 0 20 14\"><rect width=\"6.67\" height=\"14\" fill=\"#002395\"/><rect x=\"6.67\" width=\"6.67\" height=\"14\" fill=\"#ffffff\"/><rect x=\"13.33\" width=\"6.67\" height=\"14\" fill=\"#ed2939\"/></svg>";
const FLAG_ES_SVG: const u8[:] = "<svg viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"3.5\" fill=\"#aa151b\"/><rect y=\"3.5\" width=\"20\" height=\"7\" fill=\"#f1bf00\"/><rect y=\"10.5\" width=\"20\" height=\"3.5\" fill=\"#aa151b\"/></svg>";
const FLAG_JA_SVG: const u8[:] = "<svg viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#ffffff\"/><circle cx=\"10\" cy=\"7\" r=\"4.2\" fill=\"#bc002d\"/></svg>";
const FLAG_ZH_SVG: const u8[:] = "<svg viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#de2910\"/><circle cx=\"5.2\" cy=\"5.2\" r=\"2.2\" fill=\"#ffde00\"/><circle cx=\"9.5\" cy=\"2.6\" r=\"0.8\" fill=\"#ffde00\"/><circle cx=\"11.2\" cy=\"4.3\" r=\"0.8\" fill=\"#ffde00\"/><circle cx=\"11.0\" cy=\"6.6\" r=\"0.8\" fill=\"#ffde00\"/><circle cx=\"9.3\" cy=\"8.2\" r=\"0.8\" fill=\"#ffde00\"/></svg>";

const DEFAULT_ABOUT_TEXT: const u8[:] = "I lead product design at Acme, a 40-person B2B SaaS company. I mostly ask about UX copy, research synthesis and planning.";

// --- Public Data Types & Events (1:1 Rust Parity) ---

// Personal theme preference (`System` follows OS appearance).
enum AppearanceChoice {
    System,
    Light,
    Dark,
}

// Toggle states for personal chat tools.
struct ChatToolsConfig {
    web_search: bool = true,
    image_generation: bool = true,
    memory: bool = false,
}

// Custom system instructions prepended to every user chat message.
struct CustomInstructions {
    enabled: bool = true,
    about: u8[..4096] = [],
    style: u8[..4096] = [],
}

// Single personal memory item retained from past chats.
struct SavedMemory {
    id: u8[..64] = [],
    text: u8[..256] = [],
    saved_at: u8[..64] = [],
}

// Workspace-level model entry used to populate chat and image model pickers.
struct WorkspaceModelOption {
    id: u8[..64] = [],
    label: u8[..64] = [],
    provider: u8[..32] = [],
    is_image: bool = false,
    enabled: bool = true,
}

// Complete set of personal preferences edited by SettingsPreferencesScreen.
struct PreferenceValues {
    default_model: u8[..64] = [],
    image_model: u8[..64] = [],
    language: u8[..64] = [],
    appearance: AppearanceChoice = AppearanceChoice.System,
    auto_app_actions: bool = false,
    chat_tools: ChatToolsConfig = ChatToolsConfig {},
    instructions: CustomInstructions = CustomInstructions {},
    memories: SavedMemory[..16] = [],
}

// Account identity displayed at the bottom of the settings sidebar.
struct SettingsPreferencesUser {
    name: u8[..128] = [],
    email: u8[..128] = [],
}

// Events emitted by SettingsPreferencesScreen.
enum SettingsPreferencesEvent {
    Save { preferences: PreferenceValues },
    AppearanceChanged { choice: AppearanceChoice },
    MemoryForgotten { id: u8[..64] },
    MemoriesCleared,
    StartChat,
    Navigate { label: u8[..64] },
}

enum OpenPicker {
    None,
    DefaultModel,
    ImageModel,
    Language,
}

struct SettingsPreferencesScreen {
    id_str: const u8[:] = "settings-preferences",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-preferences-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 1,
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        back_label: "Settings",
        ..
    },
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    workspace: u8[..64] = [],
    user: SettingsPreferencesUser = SettingsPreferencesUser {},
    providers: WorkspaceModelOption[..24] = [],
    saved: PreferenceValues = PreferenceValues {},
    draft: PreferenceValues = PreferenceValues {},
    open_picker: OpenPicker = OpenPicker.None,
    last_picker: OpenPicker = OpenPicker.None,
    picker_highlight: i64 = 0,
    about_expanded: bool = false,
    style_expanded: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = -1.0,
    wheel_started_at: f64 = -1.0,
    page_width: f32 = 720.0,
    last_viewport_w: f32 = 0.0,
    about_ed: kui::LongEditor = kui::LongEditor { id: 0, mode: kui::InputMode.Multi, .. },
    style_ed: kui::LongEditor = kui::LongEditor { id: 0, mode: kui::InputMode.Multi, .. },
    events: SettingsPreferencesEvent[..12] = [],
}

// --- Fixed Buffer, Text, ElementId & Geometry Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn picker_opt_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "picker-opt"), idx)
}

fn appearance_eid(base: u64, choice: AppearanceChoice) -> u64 {
    match choice {
        System => key(base, "appearance-System"),
        Light => key(base, "appearance-Light"),
        Dark => key(base, "appearance-Dark"),
    }
}

fn forget_memory_eid(base: u64, mem_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "forget"), mem_id)
}

fn memory_row_eid(base: u64, mem_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "mem-row"), mem_id)
}

fn wheel_slot_eid(base: u64, slot_idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "wheel-slot"), slot_idx)
}

fn auto_app_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-auto-app-actions-switch"))
}

fn instructions_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-use-instructions-switch"))
}

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(s, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf4096(s: const u8[:]) -> u8[..4096] {
    var out: u8[..4096] = [];
    let n = utf8_clip(s, 4096);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\r' || s[lo] == '\n') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\r' || s[hi - 1] == '\n') { hi -= 1; }
    s[lo..hi]
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    true
}

fn pos_mod(a: i64, n: i64) -> i64 {
    if n <= 0 { return 0; }
    let r = a % n;
    if r < 0 { r + n } else { r }
}

fn format_char_count(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n < 1000 {
        let s = str(n);
        let k = min(s.len, 16);
        if k > 0 { out.append(s[0..k]); }
        return out;
    }
    let hi = n / 1000;
    let lo = n % 1000;
    let s = if lo < 10 {
        str(hi, ",00", lo)
    } else if lo < 100 {
        str(hi, ",0", lo)
    } else {
        str(hi, ",", lo)
    };
    let k = min(s.len, 16);
    if k > 0 { out.append(s[0..k]); }
    out
}

fn point_in_bounds(b: kui_ui::Bounds, pt: kgpui::Point) -> bool {
    b.size.width > 0.0
        && b.size.height > 0.0
        && pt.x >= b.origin.x
        && pt.x <= b.origin.x + b.size.width
        && pt.y >= b.origin.y
        && pt.y <= b.origin.y + b.size.height
}

// --- Language Catalog ---

fn language_count() -> i64 { 6 }

fn language_name(idx: i64) -> const u8[:] {
    if idx == 0 { return "English"; }
    if idx == 1 { return "Deutsch"; }
    if idx == 2 { return "Français"; }
    if idx == 3 { return "Español"; }
    if idx == 4 { return "日本語"; }
    "简体中文"
}

fn language_index_of(lang: const u8[:]) -> i64 {
    for i in 0..6 {
        if lang == language_name(i) { return i; }
    }
    -1
}

fn flag_svg_for_language(lang: const u8[:]) -> const u8[:] {
    if lang == "Deutsch" { return FLAG_DE_SVG; }
    if lang == "Français" { return FLAG_FR_SVG; }
    if lang == "Español" { return FLAG_ES_SVG; }
    if lang == "日本語" { return FLAG_JA_SVG; }
    if lang == "简体中文" { return FLAG_ZH_SVG; }
    FLAG_EN_SVG
}

// --- AppearanceChoice Helpers ---

fn appearance_all() -> AppearanceChoice[3] {
    [AppearanceChoice.System, AppearanceChoice.Light, AppearanceChoice.Dark]
}

fn label(choice: AppearanceChoice) -> const u8[:] {
    match choice {
        System => "System",
        Light => "Light",
        Dark => "Dark",
    }
}

fn label_tr(choice: AppearanceChoice, ui: const kui_ui::Ui&) -> const u8[:] {
    match choice {
        System => kui::tr(ui, "System", "跟随系统"),
        Light => kui::tr(ui, "Light", "浅色"),
        Dark => kui::tr(ui, "Dark", "深色"),
    }
}

fn appearance_icon_svg(choice: AppearanceChoice) -> const u8[:] {
    match choice {
        System => SYSTEM_MONITOR_SVG,
        Light => SUN_SVG,
        Dark => MOON_SVG,
    }
}

// --- Data Constructors, Builders & Equality ---

fn chat_tools_default() -> ChatToolsConfig {
    ChatToolsConfig {
        web_search: true,
        image_generation: true,
        memory: false,
    }
}

fn custom_instructions_default() -> CustomInstructions {
    CustomInstructions {
        enabled: true,
        about: buf4096(DEFAULT_ABOUT_TEXT),
        style: [],
    }
}

fn is_valid(ci: const CustomInstructions&) -> bool {
    kui::utf8_char_count(ci.about) <= MAX_INSTRUCTION_CHARS
        && kui::utf8_char_count(ci.style) <= MAX_INSTRUCTION_CHARS
}

fn saved_memory_new(id: const u8[:], text: const u8[:], saved_at: const u8[:]) -> SavedMemory {
    SavedMemory {
        id: buf64(id),
        text: buf256(text),
        saved_at: buf64(saved_at),
    }
}

fn workspace_model_chat(id: const u8[:], lbl: const u8[:], provider: const u8[:]) -> WorkspaceModelOption {
    WorkspaceModelOption {
        id: buf64(id),
        label: buf64(lbl),
        provider: buf32(provider),
        is_image: false,
        enabled: true,
    }
}

fn workspace_model_image(id: const u8[:], lbl: const u8[:], provider: const u8[:]) -> WorkspaceModelOption {
    WorkspaceModelOption {
        id: buf64(id),
        label: buf64(lbl),
        provider: buf32(provider),
        is_image: true,
        enabled: true,
    }
}

fn with_enabled(opt: WorkspaceModelOption, enabled: bool) -> WorkspaceModelOption {
    var out = opt;
    out.enabled = enabled;
    out
}

fn default_workspace_models() -> WorkspaceModelOption[..24] {
    var out: WorkspaceModelOption[..24] = [];
    out.push(workspace_model_chat("auto", "Auto", "auto"));
    out.push(workspace_model_chat("claude-sonnet-5-5", "Claude Sonnet 5.5", "claude"));
    out.push(workspace_model_chat("claude-opus-4-6", "Claude Opus 4.6", "claude"));
    out.push(workspace_model_chat("gpt-5-4", "GPT-5.4", "openai"));
    out.push(workspace_model_chat("gemini-2-5-pro", "Gemini 2.5 Pro", "gemini"));
    out.push(workspace_model_chat("deepseek-r2", "DeepSeek R2", "deepseek"));
    out.push(workspace_model_image("gpt-image-2", "GPT Image 2", "openai"));
    out.push(workspace_model_image("imagen-4", "Imagen 4", "gemini"));
    out.push(workspace_model_image("flux-1-1-pro", "Flux 1.1 Pro", "flux"));
    out
}

fn default_sample_memories() -> SavedMemory[..16] {
    var out: SavedMemory[..16] = [];
    out.push(saved_memory_new(
        "mem-1",
        "Prefers answers in English, but German examples for customer-facing copy",
        "Saved 2 days ago",
    ));
    out.push(saved_memory_new(
        "mem-2",
        "Works in Figma and Linear; the team ships every second Thursday",
        "Saved last week",
    ));
    out.push(saved_memory_new(
        "mem-3",
        "Likes short bullet points over long paragraphs",
        "Saved 3 weeks ago",
    ));
    out
}

fn preferences_default() -> PreferenceValues {
    PreferenceValues {
        default_model: buf64("Claude Sonnet 5.5"),
        image_model: buf64("GPT Image 2"),
        language: buf64("English"),
        appearance: AppearanceChoice.System,
        auto_app_actions: false,
        chat_tools: chat_tools_default(),
        instructions: custom_instructions_default(),
        memories: default_sample_memories(),
    }
}

fn user_default() -> SettingsPreferencesUser {
    SettingsPreferencesUser {
        name: buf128("Alex Morgan"),
        email: buf128("alex@acme.com"),
    }
}

fn user_new(name: const u8[:], email: const u8[:]) -> SettingsPreferencesUser {
    SettingsPreferencesUser {
        name: buf128(name),
        email: buf128(email),
    }
}

fn memories_eq(a: const SavedMemory[:], b: const SavedMemory[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i].id != b[i].id || a[i].text != b[i].text || a[i].saved_at != b[i].saved_at {
            return false;
        }
    }
    true
}

fn preferences_eq(a: const PreferenceValues&, b: const PreferenceValues&) -> bool {
    a.default_model == b.default_model
        && a.image_model == b.image_model
        && a.language == b.language
        && a.appearance == b.appearance
        && a.auto_app_actions == b.auto_app_actions
        && a.chat_tools.web_search == b.chat_tools.web_search
        && a.chat_tools.image_generation == b.chat_tools.image_generation
        && a.chat_tools.memory == b.chat_tools.memory
        && a.instructions.enabled == b.instructions.enabled
        && a.instructions.about == b.instructions.about
        && a.instructions.style == b.instructions.style
        && memories_eq(a.memories, b.memories)
}

// --- Screen Initialization, Builders & Runtime API ---

fn sync_editors_from_draft(s: SettingsPreferencesScreen&) {
    let paused = !s.draft.instructions.enabled;
    kui::long_set_text(s.about_ed, s.draft.instructions.about);
    s.about_ed.disabled = paused;
    s.about_ed.read_only = paused;
    kui::long_set_text(s.style_ed, s.draft.instructions.style);
    s.style_ed.disabled = paused;
    s.style_ed.read_only = paused;
}

fn init_screen(s: SettingsPreferencesScreen&, id: const u8[:]) {
    let base = kui_ui::eid_hash(id);
    var sh = kui::app_shell_new(id);
    kui::app_shell_apply_preset(sh, kui::AppShellPreset.Settings);
    sh = kui::app_shell_with_active(sh, 1);
    sh = kui::app_shell_with_work_area(sh, false, false);

    let init_prefs = preferences_default();
    s.id_str = id;
    s.shell = sh;
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.workspace = buf64("Acme");
    s.user = user_default();
    s.providers = default_workspace_models();
    s.saved = init_prefs;
    s.draft = init_prefs;
    s.open_picker = OpenPicker.None;
    s.last_picker = OpenPicker.None;
    s.picker_highlight = 0;
    s.about_expanded = false;
    s.style_expanded = false;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.wheel_started_at = -1.0;
    s.page_width = 720.0;
    s.last_viewport_w = 0.0;
    s.about_ed = kui::LongEditor {
        id: key(base, "about-ed"),
        mode: kui::InputMode.Multi,
        ..
    };
    s.style_ed = kui::LongEditor {
        id: key(base, "style-ed"),
        mode: kui::InputMode.Multi,
        ..
    };
    s.events.resize(0);
    s.sync_editors_from_draft();
}

fn new(id: const u8[:] = "settings-preferences") -> SettingsPreferencesScreen {
    var s = SettingsPreferencesScreen {};
    init_screen(s, id);
    s
}

fn with_preferences(s: SettingsPreferencesScreen, prefs: PreferenceValues) -> SettingsPreferencesScreen {
    var out = s;
    out.saved = prefs;
    out.draft = prefs;
    out.sync_editors_from_draft();
    out
}

fn with_providers(s: SettingsPreferencesScreen, providers: const WorkspaceModelOption[:]) -> SettingsPreferencesScreen {
    var out = s;
    out.providers.resize(0);
    let n = min(providers.len, 24);
    for i in 0..n {
        out.providers.push(providers[i]);
    }
    out
}

fn with_workspace(s: SettingsPreferencesScreen, workspace: const u8[:]) -> SettingsPreferencesScreen {
    var out = s;
    out.workspace = buf64(workspace);
    out.shell = kui::app_shell_with_workspace(out.shell, workspace);
    out
}

fn with_user(s: SettingsPreferencesScreen, user: SettingsPreferencesUser) -> SettingsPreferencesScreen {
    var out = s;
    out.user = user;
    out
}

fn with_loading(s: SettingsPreferencesScreen, loading: bool) -> SettingsPreferencesScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: SettingsPreferencesScreen, empty: bool) -> SettingsPreferencesScreen {
    var out = s;
    out.empty = empty;
    if empty {
        out.saved.instructions.about.resize(0);
        out.saved.instructions.style.resize(0);
        out.saved.memories.resize(0);
        out.draft = out.saved;
        out.sync_editors_from_draft();
    }
    out
}

fn with_standalone(s: SettingsPreferencesScreen, standalone: bool) -> SettingsPreferencesScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn preferences(s: const SettingsPreferencesScreen&) -> PreferenceValues {
    s.saved
}

fn workspace(s: const SettingsPreferencesScreen&) -> const u8[:] {
    s.workspace
}

fn user(s: const SettingsPreferencesScreen&) -> SettingsPreferencesUser {
    s.user
}

fn draft(s: const SettingsPreferencesScreen&) -> PreferenceValues {
    s.draft
}

fn is_dirty(s: const SettingsPreferencesScreen&) -> bool {
    !preferences_eq(s.draft, s.saved)
}

fn is_loading(s: const SettingsPreferencesScreen&) -> bool {
    s.loading
}

fn set_loading(s: SettingsPreferencesScreen&, loading: bool) {
    s.loading = loading;
}

fn is_empty(s: const SettingsPreferencesScreen&) -> bool {
    s.empty
}

fn set_empty(s: SettingsPreferencesScreen&, empty: bool) {
    s.empty = empty;
    if empty {
        s.saved.instructions.about.resize(0);
        s.saved.instructions.style.resize(0);
        s.saved.memories.resize(0);
        s.draft = s.saved;
        s.sync_editors_from_draft();
    }
}

fn clear_events(s: SettingsPreferencesScreen&) {
    s.events.resize(0);
}

fn emit(s: SettingsPreferencesScreen&, ev: SettingsPreferencesEvent) {
    if s.events.len >= 12 {
        var next: SettingsPreferencesEvent[..12] = [];
        for i in 1..s.events.len { next.push(s.events[i]); }
        s.events = next;
    }
    s.events.push(ev);
}

fn show_toast(s: SettingsPreferencesScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn available_chat_models(s: const SettingsPreferencesScreen&) -> WorkspaceModelOption[..24] {
    var out: WorkspaceModelOption[..24] = [];
    for m in s.providers {
        if !m.is_image && m.enabled {
            out.push(m);
        }
    }
    out
}

fn available_image_models(s: const SettingsPreferencesScreen&) -> WorkspaceModelOption[..24] {
    var out: WorkspaceModelOption[..24] = [];
    for m in s.providers {
        if m.is_image && m.enabled {
            out.push(m);
        }
    }
    out
}

fn select_default_model(s: SettingsPreferencesScreen&, model_label: const u8[:], chinese: bool = false) -> bool {
    s.open_picker = OpenPicker.None;
    let avail = s.available_chat_models();
    var allowed = false;
    for m in avail {
        if m.label == model_label {
            allowed = true;
            break;
        }
    }
    if !allowed {
        return false;
    }
    let next_lbl = buf64(model_label);
    if s.draft.default_model != next_lbl {
        s.draft.default_model = next_lbl;
        s.saved.default_model = next_lbl;
        if model_label == "Auto" {
            s.wheel_started_at = kui_ui::now_secs();
        }
        s.show_toast(if chinese { "默认模型已更新" } else { "Default model updated" });
        s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
    }
    true
}

fn switch_to_auto(s: SettingsPreferencesScreen&, chinese: bool = false) {
    let _ = s.select_default_model("Auto", chinese);
}

fn select_image_model(s: SettingsPreferencesScreen&, model_label: const u8[:], chinese: bool = false) -> bool {
    s.open_picker = OpenPicker.None;
    let avail = s.available_image_models();
    var allowed = false;
    for m in avail {
        if m.label == model_label {
            allowed = true;
            break;
        }
    }
    if !allowed {
        return false;
    }
    let next_lbl = buf64(model_label);
    if s.draft.image_model != next_lbl {
        s.draft.image_model = next_lbl;
        s.saved.image_model = next_lbl;
        s.show_toast(if chinese { "图像模型已更新" } else { "Image model updated" });
        s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
    }
    true
}

fn select_language(s: SettingsPreferencesScreen&, language: const u8[:], chinese: bool = false) {
    s.open_picker = OpenPicker.None;
    let next_lang = buf64(language);
    if s.draft.language != next_lang {
        s.draft.language = next_lang;
        s.saved.language = next_lang;
        s.show_toast(if chinese { "语言偏好已更新" } else { "Language updated" });
        s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
    }
}

fn select_appearance(s: SettingsPreferencesScreen&, choice: AppearanceChoice) {
    if s.draft.appearance != choice {
        s.draft.appearance = choice;
        s.saved.appearance = choice;
        s.emit(SettingsPreferencesEvent.AppearanceChanged { choice: choice });
        s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
    }
}

fn toggle_auto_app_actions(s: SettingsPreferencesScreen&) {
    let next = !s.draft.auto_app_actions;
    s.draft.auto_app_actions = next;
    s.saved.auto_app_actions = next;
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
}

fn toggle_web_search(s: SettingsPreferencesScreen&) {
    let next = !s.draft.chat_tools.web_search;
    s.draft.chat_tools.web_search = next;
    s.saved.chat_tools.web_search = next;
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
}

fn toggle_image_generation(s: SettingsPreferencesScreen&) {
    let next = !s.draft.chat_tools.image_generation;
    s.draft.chat_tools.image_generation = next;
    s.saved.chat_tools.image_generation = next;
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
}

fn toggle_memory_tool(s: SettingsPreferencesScreen&) {
    let next = !s.draft.chat_tools.memory;
    s.draft.chat_tools.memory = next;
    s.saved.chat_tools.memory = next;
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
}

fn toggle_instructions_enabled(s: SettingsPreferencesScreen&) {
    let next = !s.draft.instructions.enabled;
    s.draft.instructions.enabled = next;
    s.saved.instructions.enabled = next;
    s.about_ed.disabled = !next;
    s.about_ed.read_only = !next;
    s.style_ed.disabled = !next;
    s.style_ed.read_only = !next;
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
}

fn set_draft_instructions(s: SettingsPreferencesScreen&, about: const u8[:], style: const u8[:]) {
    s.draft.instructions.about = buf4096(about);
    s.draft.instructions.style = buf4096(style);
    kui::long_set_text(s.about_ed, s.draft.instructions.about);
    kui::long_set_text(s.style_ed, s.draft.instructions.style);
}

fn commit_save(s: SettingsPreferencesScreen&, chinese: bool = false) -> bool {
    if !s.draft.instructions.is_valid() || preferences_eq(s.draft, s.saved) {
        return false;
    }
    s.saved = s.draft;
    s.show_toast(if chinese { "偏好设置已保存" } else { "Preferences saved" });
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
    true
}

fn discard_changes(s: SettingsPreferencesScreen&) {
    s.draft = s.saved;
    s.sync_editors_from_draft();
}

fn forget_memory(s: SettingsPreferencesScreen&, id: const u8[:], chinese: bool = false) -> bool {
    var next: SavedMemory[..16] = [];
    var removed = false;
    for m in s.draft.memories {
        if m.id == id {
            removed = true;
        } else {
            next.push(m);
        }
    }
    if !removed {
        return false;
    }
    s.draft.memories = next;
    s.saved.memories = next;
    s.show_toast(if chinese { "已移除该条记忆" } else { "Memory forgotten" });
    s.emit(SettingsPreferencesEvent.MemoryForgotten { id: buf64(id) });
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
    true
}

fn clear_memories(s: SettingsPreferencesScreen&, chinese: bool = false) {
    if s.draft.memories.len == 0 {
        return;
    }
    s.draft.memories.resize(0);
    s.saved.memories.resize(0);
    s.show_toast(if chinese { "已清空全部记忆" } else { "All memories cleared" });
    s.emit(SettingsPreferencesEvent.MemoriesCleared);
    s.emit(SettingsPreferencesEvent.Save { preferences: s.saved });
}

// --- Picker & Wheel Data Helpers ---

fn picker_len(s: const SettingsPreferencesScreen&, which: OpenPicker) -> i64 {
    match which {
        DefaultModel => s.available_chat_models().len,
        ImageModel => s.available_image_models().len,
        Language => language_count(),
        None => 0,
    }
}

fn picker_key_id(which: OpenPicker) -> i64 {
    match which {
        DefaultModel => 1,
        ImageModel => 2,
        Language => 3,
        None => 0,
    }
}

fn toggle_picker(s: SettingsPreferencesScreen&, which: OpenPicker) {
    if s.open_picker == which {
        s.open_picker = OpenPicker.None;
        return;
    }
    s.open_picker = which;
    s.last_picker = which;
    match which {
        DefaultModel => {
            let avail = s.available_chat_models();
            var idx: i64 = 0;
            for i in 0..avail.len {
                if avail[i].label == s.draft.default_model { idx = i; break; }
            }
            s.picker_highlight = idx;
        },
        ImageModel => {
            let avail = s.available_image_models();
            var idx: i64 = 0;
            for i in 0..avail.len {
                if avail[i].label == s.draft.image_model { idx = i; break; }
            }
            s.picker_highlight = idx;
        },
        Language => {
            let idx = language_index_of(s.draft.language);
            s.picker_highlight = if idx >= 0 { idx } else { 0 };
        },
        None => {
            s.picker_highlight = 0;
        },
    }
}

fn confirm_picker_choice(s: SettingsPreferencesScreen&, which: OpenPicker, idx: i64, chinese: bool) {
    match which {
        DefaultModel => {
            let avail = s.available_chat_models();
            if idx >= 0 && idx < avail.len {
                let _ = s.select_default_model(avail[idx].label, chinese);
            }
        },
        ImageModel => {
            let avail = s.available_image_models();
            if idx >= 0 && idx < avail.len {
                let _ = s.select_image_model(avail[idx].label, chinese);
            }
        },
        Language => {
            if idx >= 0 && idx < language_count() {
                s.select_language(language_name(idx), chinese);
            }
        },
        None => {},
    }
}

fn provider_for_model(s: const SettingsPreferencesScreen&, model_label: const u8[:], is_image: bool) -> u8[..32] {
    for m in s.providers {
        if m.is_image == is_image && m.label == model_label {
            return m.provider;
        }
    }
    if eq_ci(model_label, "auto") {
        return buf32("auto");
    }
    if is_image {
        return buf32("openai");
    }
    buf32("claude")
}

// Enabled non-Auto chat models shown on the Auto Model Wheel.
// Strictly excludes disabled workspace models (only falls back if zero enabled non-Auto models exist).
fn wheel_models(s: const SettingsPreferencesScreen&) -> WorkspaceModelOption[..24] {
    var list: WorkspaceModelOption[..24] = [];
    let avail = s.available_chat_models();
    for m in avail {
        if m.label != "Auto" {
            list.push(m);
        }
    }
    if list.len == 0 {
        list.push(workspace_model_chat("claude-sonnet-5-5", "Claude Sonnet 5.5", "claude"));
        list.push(workspace_model_chat("gpt-5-4", "GPT-5.4", "openai"));
        list.push(workspace_model_chat("gemini-2-5-pro", "Gemini 2.5 Pro", "gemini"));
        list.push(workspace_model_chat("claude-opus-4-6", "Claude Opus 4.6", "claude"));
        list.push(workspace_model_chat("deepseek-r2", "DeepSeek R2", "deepseek"));
    }
    list
}

fn wheel_phase(wheel_started_at: f64, now_s: f64, n: i64, reduced: bool) -> i64, f32 {
    if reduced || n <= 0 {
        return 0, 0.0;
    }
    let elapsed_ms: f32 = max(0.0, ((now_s - wheel_started_at) * 1000.0) as f32);
    let step: i64 = (floor((elapsed_ms / WHEEL_STEP_MS) as f64)) as i64;
    let rem: f32 = elapsed_ms - step * WHEEL_STEP_MS;
    let hold: f32 = WHEEL_STEP_MS - WHEEL_GLIDE_MS;
    let frac: f32 = if rem <= hold {
        0.0
    } else {
        kui::pro_ease((rem - hold) / WHEEL_GLIDE_MS)
    };
    return pos_mod(step, n), frac;
}

// --- Per-Frame Input & Event Processing ---

fn ensure_editor_ids(s: SettingsPreferencesScreen&, base: u64) {
    let ab_id = key(base, "about-ed");
    if s.about_ed.id != ab_id {
        s.about_ed.id = ab_id;
        s.about_ed.mode = kui::InputMode.Multi;
        kui::long_set_text(s.about_ed, s.draft.instructions.about);
    }
    let st_id = key(base, "style-ed");
    if s.style_ed.id != st_id {
        s.style_ed.id = st_id;
        s.style_ed.mode = kui::InputMode.Multi;
        kui::long_set_text(s.style_ed, s.draft.instructions.style);
    }
    let paused = !s.draft.instructions.enabled;
    s.about_ed.disabled = paused;
    s.about_ed.read_only = paused;
    s.style_ed.disabled = paused;
    s.style_ed.read_only = paused;
}

fn update(s: SettingsPreferencesScreen&, ui: kui_ui::Ui&, base: u64) {
    let now_s = kui_ui::now_secs();
    if s.started_at < 0.0 { s.started_at = now_s; }
    if s.wheel_started_at < 0.0 { s.wheel_started_at = now_s; }
    s.ensure_editor_ids(base);

    if s.loading {
        return;
    }

    let shell_overlay_open = s.shell.cmd_open || s.shell.ws_menu_open || s.shell.user_menu_open || s.shell.mobile_side_open;
    var picker_key_handled = false;
    var esc_consumed = false;

    // 1. Process persistent multiline instruction editors (only when no combobox picker is open)
    if s.open_picker == OpenPicker.None {
        let ab_ev = kui::long_edit_input(s.about_ed, ui, true);
        if ab_ev == kui::EditEvent.Changed && s.draft.instructions.enabled {
            s.draft.instructions.about = buf4096(s.about_ed.value);
        } else if ab_ev == kui::EditEvent.Submitted && s.draft.instructions.enabled {
            s.draft.instructions.about = buf4096(s.about_ed.value);
            let _ = s.commit_save(ui.chinese);
        } else if ab_ev == kui::EditEvent.Cancelled && !shell_overlay_open && s.is_dirty() {
            s.discard_changes();
            esc_consumed = true;
        }

        let st_ev = kui::long_edit_input(s.style_ed, ui, true);
        if st_ev == kui::EditEvent.Changed && s.draft.instructions.enabled {
            s.draft.instructions.style = buf4096(s.style_ed.value);
        } else if st_ev == kui::EditEvent.Submitted && s.draft.instructions.enabled {
            s.draft.instructions.style = buf4096(s.style_ed.value);
            let _ = s.commit_save(ui.chinese);
        } else if st_ev == kui::EditEvent.Cancelled && !shell_overlay_open && s.is_dirty() {
            s.discard_changes();
            esc_consumed = true;
        }
    }

    // 2. Keyboard shortcuts: picker Up/Down/j/k/Return/Escape, Escape discard dirty, Cmd/Ctrl+S save
    for i in 0..ui.events.len {
        let ev = ui.events[i];
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            let cmd = ev.meta || ev.ctrl;
            if s.open_picker != OpenPicker.None {
                let cnt = s.picker_len(s.open_picker);
                if k == "Escape" {
                    s.open_picker = OpenPicker.None;
                    picker_key_handled = true;
                    esc_consumed = true;
                } else if cnt > 0 && (k == "Down" || k == "ArrowDown" || k == "j" || k == "J") {
                    s.picker_highlight = (s.picker_highlight + 1) % cnt;
                    picker_key_handled = true;
                } else if cnt > 0 && (k == "Up" || k == "ArrowUp" || k == "k" || k == "K") {
                    s.picker_highlight = (s.picker_highlight + cnt - 1) % cnt;
                    picker_key_handled = true;
                } else if k == "Return" || k == "Enter" {
                    s.confirm_picker_choice(s.open_picker, s.picker_highlight, ui.chinese);
                    picker_key_handled = true;
                }
            } else if !shell_overlay_open {
                if k == "Escape" && !esc_consumed && s.is_dirty() {
                    s.discard_changes();
                    esc_consumed = true;
                } else if cmd && (k == "s" || k == "S") {
                    let _ = s.commit_save(ui.chinese);
                }
            }
        }
    }

    // 3. Picker option hover/click, click-outside scrim, and trigger toggle
    let chat_trg_eid = key(base, "default-model-trigger");
    let img_trg_eid = key(base, "image-model-trigger");
    let lang_trg_eid = key(base, "language-trigger");
    let scrim_eid = key(base, "picker-scrim");

    if s.open_picker != OpenPicker.None {
        let cnt = s.picker_len(s.open_picker);
        let moved = ui.has_mouse_move();
        for idx in 0..cnt {
            let oid = picker_opt_eid(base, idx);
            if moved && ui.is_hovered(oid) {
                s.picker_highlight = idx;
            }
            if ui.was_clicked(oid) {
                s.confirm_picker_choice(s.open_picker, idx, ui.chinese);
                picker_key_handled = true;
                break;
            }
        }
        if !picker_key_handled && ui.was_clicked(scrim_eid) {
            let chat_b = ui.bounds_of(chat_trg_eid);
            let img_b = ui.bounds_of(img_trg_eid);
            let lang_b = ui.bounds_of(lang_trg_eid);
            if point_in_bounds(chat_b, ui.mouse_pos) && s.open_picker != OpenPicker.DefaultModel {
                s.toggle_picker(OpenPicker.DefaultModel);
            } else if point_in_bounds(img_b, ui.mouse_pos) && s.open_picker != OpenPicker.ImageModel {
                s.toggle_picker(OpenPicker.ImageModel);
            } else if point_in_bounds(lang_b, ui.mouse_pos) && s.open_picker != OpenPicker.Language {
                s.toggle_picker(OpenPicker.Language);
            } else {
                s.open_picker = OpenPicker.None;
            }
            picker_key_handled = true;
        }
    }

    if !picker_key_handled {
        if ui.was_clicked(chat_trg_eid) {
            s.toggle_picker(OpenPicker.DefaultModel);
        } else if ui.was_clicked(img_trg_eid) {
            s.toggle_picker(OpenPicker.ImageModel);
        } else if ui.was_clicked(lang_trg_eid) {
            s.toggle_picker(OpenPicker.Language);
        }
    }

    // 4. Switch to Auto nudge CTA
    if ui.was_clicked(key(base, "switch-to-auto")) {
        s.switch_to_auto(ui.chinese);
    }

    // 5. Appearance segmented control radios
    let choices = appearance_all();
    for ci in 0..3 {
        if ui.was_clicked(appearance_eid(base, choices[ci])) {
            s.select_appearance(choices[ci]);
        }
    }

    // 6. Chat tools 3-column checkboxes
    if ui.was_clicked(key(base, "tool-web-search")) {
        s.toggle_web_search();
    }
    if ui.was_clicked(key(base, "tool-image-gen")) {
        s.toggle_image_generation();
    }
    if ui.was_clicked(key(base, "tool-memory")) {
        s.toggle_memory_tool();
    }

    // 7. Instruction textarea expand/collapse & box-padding focus clicks
    let exp_about_eid = key(base, "expand-about");
    let exp_style_eid = key(base, "expand-style");
    if ui.was_clicked(exp_about_eid) {
        s.about_expanded = !s.about_expanded;
    } else if s.draft.instructions.enabled && ui.was_clicked(key(base, "about-box")) {
        ui.set_focus(s.about_ed.id, false);
    }
    if ui.was_clicked(exp_style_eid) {
        s.style_expanded = !s.style_expanded;
    } else if s.draft.instructions.enabled && ui.was_clicked(key(base, "style-box")) {
        ui.set_focus(s.style_ed.id, false);
    }

    // 8. Memory per-row Forget, Clear all, and empty-state CTA
    for mi in 0..s.draft.memories.len {
        let fid = forget_memory_eid(base, s.draft.memories[mi].id);
        if ui.was_clicked(fid) {
            let target_id = s.draft.memories[mi].id;
            let _ = s.forget_memory(target_id, ui.chinese);
            break;
        }
    }
    if ui.was_clicked(key(base, "clear-all-memories")) {
        s.clear_memories(ui.chinese);
    }
    if ui.was_clicked(key(base, "empty-memories-cta")) {
        if s.draft.chat_tools.memory {
            s.emit(SettingsPreferencesEvent.StartChat);
            s.emit(SettingsPreferencesEvent.Navigate { label: buf64("New chat") });
        } else {
            s.toggle_memory_tool();
        }
    }

    // 9. Dirty bar Discard & Save changes
    if ui.was_clicked(key(base, "discard-btn")) {
        s.discard_changes();
    }
    if ui.was_clicked(key(base, "save-btn")) {
        let _ = s.commit_save(ui.chinese);
    }
}

// --- Shared Visual Helpers (Compiler-Safe Extracted Builders) ---

fn render_language_flag(ui: kui_ui::Ui&, lang: const u8[:]) -> kui_ui::El {
    let svg = flag_svg_for_language(lang);
    kui_ui::div(ui)
        .w(16.0)
        .h(11.0)
        .flex_none()
        .rounded(2.5)
        .overflow_hidden()
        .border_1()
        .border_color(kgpui::hsla(0.0, 0.0, 0.0, 0.14))
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::svg_el(ui, svg, 16.0, 20.0, kgpui::white()))
}

fn render_model_mark(
    ui: kui_ui::Ui&,
    provider: const u8[:],
    model_label: const u8[:],
    side: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let prov = trim_ws(provider);
    let lbl = trim_ws(model_label);
    if eq_ci(prov, "auto") || eq_ci(lbl, "auto") {
        return kui::pro_icon(ui, kui::ProIcon.Sparkles, side, p.strong);
    }
    let bm_p, ok_p = kui::infer_app_brand(prov);
    if ok_p {
        return kui::brand_mark_el(ui, bm_p, side, p.ink);
    }
    let bm_l, ok_l = kui::infer_app_brand(lbl);
    if ok_l {
        return kui::brand_mark_el(ui, bm_l, side, p.ink);
    }
    let art_p = kui::pro_app_artwork(prov);
    if art_p.len > 0 {
        return kui_ui::svg_el(ui, art_p, side, 24.0, p.ink);
    }
    let art_l = kui::pro_app_artwork(lbl);
    if art_l.len > 0 {
        return kui_ui::svg_el(ui, art_l, side, 24.0, p.ink);
    }
    kui::pro_icon(ui, kui::ProIcon.Bolt, side, p.muted)
}

fn pref_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label_txt: const u8[:],
    style_kind: kui::ProBtnStyle,
    p: kui::ProPalette,
    enabled: bool = true,
) -> kui_ui::El {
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
    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label_txt)
        .tab_index(if enabled { 0 } else { -1 })
        .h(28.0)
        .px_pad(11.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(bg_c);
    if bc.a > 0.001 {
        el = el.border_1().border_color(bc);
    }
    if enabled {
        el = el.cursor_pointer().hover_bg(hov_c).focus_ring(p.focus);
    } else {
        el = el.opacity(0.4);
    }
    el.child(
        kui_ui::text_el(ui, label_txt)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    )
}

fn card_row_container(ui: kui_ui::Ui&, narrow: bool, border_top: bool, items_start_narrow: bool, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 });
    if border_top {
        row = row.border_t_1().border_color(p.line);
    }
    if narrow {
        if items_start_narrow {
            row.flex_col().items_start().gap(10.0)
        } else {
            row.flex_col().items_stretch().gap(10.0)
        }
    } else {
        row.flex_row().items_center().justify_between().gap(24.0)
    }
}

fn render_picker_trigger(
    s: const SettingsPreferencesScreen&,
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    leading: kui_ui::El,
    value_label: const u8[:],
    desktop_w: f32,
    narrow: bool,
    which: OpenPicker,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_open = s.open_picker == which;
    let hov = ui.is_hovered(eid);
    let input_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let border_col = if is_open {
        p.ink.opacity(0.32)
    } else if hov {
        p.ink.opacity(0.24)
    } else {
        p.line_strong
    };
    let chevron = if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown };

    var trig = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.ComboBox)
        .aria_label(aria)
        .expanded(is_open)
        .tab_index(0)
        .relative()
        .h(32.0)
        .pl(10.0)
        .pr(8.0)
        .rounded(7.0)
        .bg(input_bg)
        .border_1()
        .border_color(border_col)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .size(16.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(leading),
        )
        .child(
            kui_ui::text_el(ui, value_label)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(kui::pro_icon(ui, chevron, 14.0, p.muted));

    if narrow {
        trig = trig.w_full();
    } else {
        trig = trig.w(desktop_w).flex_none();
    }
    trig
}

fn render_model_picker_option(
    ui: kui_ui::Ui&,
    oid: u64,
    interactive: bool,
    opt: WorkspaceModelOption,
    selected: bool,
    highlighted: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(opt.label)
        .selected(selected)
        .min_h(32.0)
        .px_pad(8.0)
        .py_pad(5.0)
        .rounded(6.0)
        .bg(if highlighted { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .size(16.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_model_mark(ui, opt.provider, opt.label, 14.0, p)),
        )
        .child(
            kui_ui::text_el(ui, opt.label)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    if interactive {
        row = row.id_u64(oid);
    }
    if selected {
        row = row.child(kui_ui::svg_el(ui, CHECK_SVG, 14.0, 24.0, p.ink));
    }
    row
}

fn render_lang_picker_option(
    ui: kui_ui::Ui&,
    oid: u64,
    interactive: bool,
    lang: const u8[:],
    selected: bool,
    highlighted: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(lang)
        .selected(selected)
        .min_h(32.0)
        .px_pad(8.0)
        .py_pad(5.0)
        .rounded(6.0)
        .bg(if highlighted { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(render_language_flag(ui, lang))
        .child(
            kui_ui::text_el(ui, lang)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    if interactive {
        row = row.id_u64(oid);
    }
    if selected {
        row = row.child(kui_ui::svg_el(ui, CHECK_SVG, 14.0, 24.0, p.ink));
    }
    row
}

fn render_open_picker_overlay(
    s: const SettingsPreferencesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    which: OpenPicker,
    interactive: bool,
    pop_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let trg_eid = match which {
        DefaultModel => key(base, "default-model-trigger"),
        ImageModel => key(base, "image-model-trigger"),
        Language => key(base, "language-trigger"),
        None => key(base, "default-model-trigger"),
    };
    let anchor = ui.bounds_of(trg_eid);
    let menu_w = max(188.0, anchor.size.width);
    let items_count = s.picker_len(which);
    let est_h: f32 = min(300.0, items_count * 33.0 + 10.0);
    let pos = kui::place_flyout(
        anchor,
        menu_w,
        est_h,
        ui.viewport_w,
        ui.viewport_h,
        kui::FlyoutSide.Bottom,
        kui::FlyoutAlign.Start,
        4.0,
        10.0,
    );
    let page_b = ui.bounds_of(key(base, "page-root"));
    let local_x = if page_b.size.width > 0.0 { pos.x - page_b.origin.x } else { pos.x };
    let local_y = if page_b.size.height > 0.0 { pos.y - page_b.origin.y } else { pos.y };
    let menu_bg = if p.dark { kui_ui::rgb(0x1f1f22) } else { kui_ui::rgb(0xffffff) };

    var list = kui_ui::div(ui)
        .role(kgpui::Role.ListBox)
        .max_h(296.0)
        .overflow_y_scroll()
        .p(4.0)
        .flex_col()
        .gap(1.0);
    if interactive {
        list = list.id_u64(key(base, "picker-menu"));
    }

    match which {
        DefaultModel => {
            let avail = s.available_chat_models();
            for idx in 0..avail.len {
                let opt = avail[idx];
                let sel = s.draft.default_model == opt.label;
                list = list.child(render_model_picker_option(
                    ui,
                    picker_opt_eid(base, idx),
                    interactive,
                    opt,
                    sel,
                    s.picker_highlight == idx,
                    p,
                ));
            }
        },
        ImageModel => {
            let avail = s.available_image_models();
            for idx in 0..avail.len {
                let opt = avail[idx];
                let sel = s.draft.image_model == opt.label;
                list = list.child(render_model_picker_option(
                    ui,
                    picker_opt_eid(base, idx),
                    interactive,
                    opt,
                    sel,
                    s.picker_highlight == idx,
                    p,
                ));
            }
        },
        Language => {
            for idx in 0..6 {
                let lang = language_name(idx);
                let sel = s.draft.language == lang;
                list = list.child(render_lang_picker_option(
                    ui,
                    picker_opt_eid(base, idx),
                    interactive,
                    lang,
                    sel,
                    s.picker_highlight == idx,
                    p,
                ));
            }
        },
        None => {},
    }

    var panel = kui_ui::div(ui)
        .w(menu_w)
        .rounded(10.0)
        .bg(menu_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .child(kui::pro_view_transition(
            ui,
            key(base, "picker-menu-vtx"),
            picker_key_id(which),
            list,
        ));
    if interactive {
        panel = panel.id_u64(key(base, "picker-popover"));
    }

    kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(22)
        .left(local_x)
        .top(local_y - 4.0 * (1.0 - pop_amt))
        .opacity(pop_amt)
        .child(panel)
}

// --- Continuous Time-Driven 5-Slot Cosine-Projected Auto Model Wheel ---

fn render_wheel_slot(
    ui: kui_ui::Ui&,
    eid: u64,
    opt: WorkspaceModelOption,
    y: f32,
    inset_x: f32,
    alpha: f32,
    is_center: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let fg = if is_center { p.strong } else { p.muted.opacity(alpha) };
    let mark = render_model_mark(ui, opt.provider, opt.label, if is_center { 15.5 } else { 14.0 }, p);
    kui_ui::div(ui)
        .id_u64(eid)
        .absolute()
        .top(y)
        .left(inset_x)
        .right(inset_x)
        .h(38.0)
        .px_pad(12.0)
        .opacity(alpha)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(8.0)
        .child(mark)
        .child(
            kui_ui::text_el(ui, opt.label)
                .truncate()
                .text_size(if is_center { 13.5 } else { 12.5 })
                .font_weight(if is_center { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(fg)
                .whitespace_nowrap(),
        )
}

fn render_model_wheel(
    s: const SettingsPreferencesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let models = s.wheel_models();
    let n = max(1, models.len);
    let base_idx, frac = wheel_phase(s.wheel_started_at, kui_ui::now_secs(), n, reduced);
    let pill_bg = if p.dark { kui_ui::rgb(0x26262a) } else { p.card };

    var drum = kui_ui::div(ui)
        .id_u64(key(base, "model-wheel"))
        .relative()
        .h(176.0)
        .overflow_hidden();
    if narrow {
        drum = drum.w_full();
    } else {
        drum = drum.w(240.0).flex_none();
    }
    drum = drum.child(
        kui_ui::div(ui)
            .absolute()
            .left(10.0)
            .right(10.0)
            .top(69.0)
            .h(38.0)
            .rounded(9.0)
            .bg(pill_bg)
            .border_1()
            .border_color(p.line_strong),
    );

    for oi in 0..5 {
        let offset = oi - 2;
        let rel: f32 = offset - frac;
        let angle: f32 = clamp(rel * 0.62, -1.45, 1.45);
        let cos_a: f32 = max(0.0, cos(angle as f64) as f32);
        if cos_a <= 0.05 { continue; }
        let idx = pos_mod(base_idx + offset, n);
        let y: f32 = 69.0 + rel * 34.0;
        let inset_x: f32 = 12.0 + (1.0 - cos_a) * 16.0;
        let alpha: f32 = clamp(pow(cos_a as f64, 1.45) as f32, 0.14, 1.0);
        let is_center = abs(rel) < 0.45;
        drum = drum.child(render_wheel_slot(
            ui,
            wheel_slot_eid(base, oi),
            models[idx],
            y,
            inset_x,
            alpha,
            is_center,
            p,
        ));
    }

    drum
}

// --- Appearance Segmented Control with Animated pro_pill_indicator ---

fn render_appearance_option(
    ui: kui_ui::Ui&,
    eid: u64,
    choice: AppearanceChoice,
    active: bool,
    pill_ready: bool,
    pill_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = choice.label_tr(ui);
    let fg = if active { p.ink } else { p.text };
    let icon_col = if active { p.ink } else { p.muted };
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.RadioButton)
        .aria_label(lbl)
        .selected(active)
        .tab_index(0)
        .relative()
        .h(24.0)
        .px_pad(9.0)
        .rounded(6.0)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.5)
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, appearance_icon_svg(choice), 14.0, 24.0, icon_col))
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.5)
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(fg)
                .whitespace_nowrap(),
        );
    if active && !pill_ready {
        btn = btn.bg(pill_bg).border_1().border_color(p.line);
    } else if !active {
        btn = btn.hover_bg(p.hover);
    }
    btn
}

fn render_appearance_segmented(
    s: const SettingsPreferencesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let track_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.05) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.045) };
    let pill_bg = if p.dark { kui_ui::rgb(0x2c2c2f) } else { kui_ui::rgb(0xffffff) };
    let seg_surface = key(base, "appearance-pill");
    let active_eid = appearance_eid(base, s.draft.appearance);
    let pill_ready = ui.bounds_of(seg_surface).size.width >= 1.0 && ui.bounds_of(active_eid).size.height >= 1.0;

    var row = kui_ui::div(ui)
        .id_u64(seg_surface)
        .relative()
        .h(28.0)
        .p(2.0)
        .rounded(8.0)
        .bg(track_bg)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, seg_surface, active_eid, 6.0, pill_bg, p.line, true));

    let choices = appearance_all();
    for ci in 0..3 {
        let ch = choices[ci];
        row = row.child(render_appearance_option(
            ui,
            appearance_eid(base, ch),
            ch,
            s.draft.appearance == ch,
            pill_ready,
            pill_bg,
            p,
        ));
    }
    row
}

// --- Chat Tool Tile ---

fn render_tool_tile(
    ui: kui_ui::Ui&,
    eid: u64,
    icon_svg: const u8[:],
    title: const u8[:],
    caption: const u8[:],
    checked: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let check_fill = if p.dark { p.blue } else { kui_ui::rgb(0x171717) };
    let icon_color = if checked { p.strong } else { p.muted };
    let hov = ui.is_hovered(eid);

    var check_box = kui_ui::div(ui)
        .size(16.0)
        .flex_none()
        .rounded(5.0)
        .flex_row()
        .items_center()
        .justify_center();
    if checked {
        check_box = check_box
            .bg(check_fill)
            .child(kui_ui::svg_el(ui, CHECK_SVG, 11.0, 24.0, kgpui::white()));
    } else {
        check_box = check_box.border_1().border_color(p.line_strong);
    }

    var tile = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.CheckBox)
        .aria_label(title)
        .checked(checked)
        .tab_index(0)
        .pt(12.0)
        .pb(14.0)
        .px_pad(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(if hov { p.line_strong } else { p.line })
        .focus_ring(p.focus)
        .flex_col()
        .gap(2.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .w_full()
                .mb(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::svg_el(ui, icon_svg, 16.0, 24.0, icon_color))
                .child(check_box),
        )
        .child(
            kui_ui::text_el(ui, title)
                .text_size(13.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::text_el(ui, caption)
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted),
        );

    if narrow {
        tile = tile.w_full();
    } else {
        tile = tile.flex_1().min_w_0();
    }
    tile
}

// --- Custom Instruction Textarea Field (LongEditor + 1,500-char Validation) ---

fn render_instruction_field(
    ui: kui_ui::Ui&,
    box_eid: u64,
    expand_eid: u64,
    label_txt: const u8[:],
    placeholder: const u8[:],
    ed: const kui::LongEditor&,
    char_count: i64,
    expanded: bool,
    box_h: f32,
    paused: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let over = char_count > MAX_INSTRUCTION_CHARS;
    let focused = ui.is_focused(ed.id) && !paused;
    let input_bg = if paused {
        p.subtle
    } else if p.dark {
        kui_ui::rgb(0x1c1c1e)
    } else {
        kui_ui::rgb(0xffffff)
    };
    let border_col = if over {
        p.red.opacity(0.65)
    } else if focused {
        p.focus
    } else {
        p.line_strong
    };
    let count_col = if over {
        p.red_ink
    } else if char_count >= MAX_INSTRUCTION_CHARS {
        p.muted
    } else {
        p.faint
    };
    let expand_aria = if expanded {
        kui::tr(ui, "Less room", "收起输入框")
    } else {
        kui::tr(ui, "More room", "展开输入框")
    };
    let expand_svg = if expanded { COLLAPSE_SVG } else { EXPAND_SVG };

    let exp_btn = kui_ui::div(ui)
        .id_u64(expand_eid)
        .role(kgpui::Role.Button)
        .aria_label(expand_aria)
        .tab_index(0)
        .absolute()
        .top(4.0)
        .right(4.0)
        .size(26.0)
        .rounded(5.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, expand_svg, 15.0, 24.0, p.muted));
    ui.nodes[exp_btn.idx].style.stop_propagation = true;

    let inner_h = max(24.0, box_h - 16.0);
    let ed_el = kui::long_input_multi(
        ui,
        ed,
        placeholder,
        13.0,
        19.0,
        inner_h,
        inner_h,
        p.ink,
        p.faint,
        p.accent_soft,
    );

    var err_col = kui_ui::div(ui).flex_1().min_w_0();
    if over {
        err_col = err_col.child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Keep instructions under 1,500 characters.",
                    "请将自定义指令控制在 1,500 个字符以内。",
                ),
            )
            .text_size(12.0)
            .line_height(16.0)
            .text_color(p.red_ink),
        );
    }

    let count_txt = str(format_char_count(char_count), " / ", format_char_count(MAX_INSTRUCTION_CHARS));

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, label_txt)
                .text_size(13.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(box_eid)
                .relative()
                .w_full()
                .h(box_h)
                .py_pad(7.0)
                .pl(10.0)
                .pr(36.0)
                .rounded(8.0)
                .bg(input_bg)
                .border_1()
                .border_color(border_col)
                .flex_row()
                .items_start()
                .child(kui_ui::div(ui).flex_1().min_w_0().h_full().child(ed_el))
                .child(exp_btn),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(err_col)
                .child(
                    kui_ui::text_el(ui, count_txt)
                        .flex_none()
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(count_col)
                        .whitespace_nowrap(),
                ),
        )
}

// --- Memory Row Builder ---

fn render_memory_row(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    mem: SavedMemory,
    p: kui::ProPalette,
) -> kui_ui::El {
    let forget_aria = str(kui::tr(ui, "Forget", "遗忘"), ": ", mem.text);
    var row = kui_ui::div(ui)
        .id_u64(memory_row_eid(base, mem.id))
        .min_h(52.0)
        .py_pad(10.0)
        .pl(16.0)
        .pr(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, mem.text)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.ink),
                )
                .child(
                    kui_ui::text_el(ui, mem.saved_at)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                ),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(forget_memory_eid(base, mem.id))
                .role(kgpui::Role.Button)
                .aria_label(forget_aria)
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(8.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted)),
        );
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

// --- Loading Skeleton (Exact 1:1 Port of settings_preferences.rs:1839-2144) ---

fn render_skel_tool_tile(ui: kui_ui::Ui&, idx: i64, narrow: bool, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let off = phase + 0.88 + idx * 0.06;
    var card = kui_ui::div(ui)
        .p(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, off))
                .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 5.0, off + 0.02)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 12.0, 4.0, off + 0.03))
        .child(kui::pro_skeleton_bar_shimmer(ui, 148.0, 10.0, 4.0, off + 0.04));
    if narrow { card = card.w_full(); } else { card = card.flex_1().min_w_0(); }
    card
}

fn render_skel_memory_row(ui: kui_ui::Ui&, idx: i64, narrow: bool, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let off = phase + 1.44 + idx * 0.06;
    var row = kui_ui::div(ui)
        .min_h(52.0)
        .px_pad(16.0)
        .py_pad(10.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 200.0 } else { 290.0 }, 12.0, 4.0, off))
                .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 10.0, 4.0, off + 0.03)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 24.0, 24.0, 6.0, off + 0.04));
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_loading_skeleton(ui: kui_ui::Ui&, base: u64, narrow: bool, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let model_w: f32 = if narrow { 160.0 } else { 200.0 };
    let lang_w: f32 = if narrow { 130.0 } else { 160.0 };

    var tools_skel = kui_ui::div(ui).w_full().mt(12.0).gap(8.0);
    if narrow { tools_skel = tools_skel.flex_col(); } else { tools_skel = tools_skel.flex_row(); }
    for ti in 0..3 {
        tools_skel = tools_skel.child(render_skel_tool_tile(ui, ti, narrow, phase, p));
    }

    var mem_skel = kui_ui::div(ui)
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for mi in 0..3 {
        mem_skel = mem_skel.child(render_skel_memory_row(ui, mi, narrow, phase, p));
    }

    var auto_nudge_skel = kui_ui::div(ui)
        .ml(16.0)
        .mr(12.0)
        .mb(12.0)
        .p(14.0)
        .rounded(10.0)
        .bg(p.page)
        .gap(14.0);
    if narrow {
        auto_nudge_skel = auto_nudge_skel.flex_col().items_start();
    } else {
        auto_nudge_skel = auto_nudge_skel.flex_row().items_center();
    }
    auto_nudge_skel = auto_nudge_skel
        .child(kui::pro_skeleton_bar_shimmer(ui, 32.0, 32.0, 9.0, phase + 0.16))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 170.0 } else { 210.0 }, 12.0, 4.0, phase + 0.20))
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 220.0 } else { 280.0 }, 10.0, 4.0, phase + 0.24)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 24.0, 6.0, phase + 0.28));

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Preferences", "偏好设置"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "Make the assistant work the way you do.", "让助手按照你的工作习惯协作。"),
            )
            .mt(4.0)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(p.text),
        )
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 64.0, 14.0, 4.0, phase)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(12.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .child(
                    card_row_container(ui, narrow, false, false, p)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 12.0, 4.0, phase + 0.04))
                                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 160.0 } else { 188.0 }, 10.0, 4.0, phase + 0.08)),
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, model_w, 32.0, 7.0, phase + 0.12)),
                )
                .child(auto_nudge_skel)
                .child(
                    card_row_container(ui, narrow, true, false, p)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 86.0, 12.0, 4.0, phase + 0.32))
                                .child(kui::pro_skeleton_bar_shimmer(ui, 164.0, 10.0, 4.0, phase + 0.36)),
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, model_w, 32.0, 7.0, phase + 0.40)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(12.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .child(
                    card_row_container(ui, narrow, false, false, p)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 12.0, 4.0, phase + 0.44))
                                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 150.0 } else { 182.0 }, 10.0, 4.0, phase + 0.48)),
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, lang_w, 32.0, 7.0, phase + 0.52)),
                )
                .child(
                    card_row_container(ui, narrow, true, true, p)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 84.0, 12.0, 4.0, phase + 0.56))
                                .child(kui::pro_skeleton_bar_shimmer(ui, 148.0, 10.0, 4.0, phase + 0.60)),
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, 186.0, 28.0, 8.0, phase + 0.64)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(12.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .min_h(60.0)
                .py_pad(10.0)
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 150.0 } else { 186.0 }, 12.0, 4.0, phase + 0.68))
                        .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 200.0 } else { 270.0 }, 10.0, 4.0, phase + 0.72)),
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, phase + 0.76)),
        )
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 78.0, 14.0, 4.0, phase + 0.80))
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 210.0 } else { 264.0 }, 12.0, 4.0, phase + 0.84)),
        )
        .child(tools_skel)
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 136.0, 14.0, 4.0, phase + 1.08))
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 220.0 } else { 310.0 }, 12.0, 4.0, phase + 1.12)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(12.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .p(16.0)
                .flex_col()
                .gap(14.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui::pro_skeleton_bar_shimmer(ui, 142.0, 12.0, 4.0, phase + 1.16))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, phase + 1.20)),
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 340.0, 72.0, 8.0, phase + 1.24).w_full())
                .child(kui::pro_skeleton_bar_shimmer(ui, 340.0, 72.0, 8.0, phase + 1.28).w_full()),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(36.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 14.0, 4.0, phase + 1.32))
                        .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 180.0 } else { 290.0 }, 12.0, 4.0, phase + 1.36)),
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 24.0, 6.0, phase + 1.40)),
        )
        .child(mem_skel)
}

// --- Page Renderer ---

fn render_page(s: SettingsPreferencesScreen&, ui: kui_ui::Ui&, base: u64, fallback_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let page_root_eid = key(base, "page-root");

    let measured_w = ui.bounds_of(page_root_eid).size.width;
    let viewport_changed = abs(ui.viewport_w - s.last_viewport_w) > 0.5;
    let page_w: f32 = if !viewport_changed && measured_w > 1.0 { measured_w } else { fallback_w };
    s.page_width = page_w;
    s.last_viewport_w = ui.viewport_w;

    let narrow = page_w < 600.0;
    let pad_x: f32 = if page_w < 640.0 { 20.0 } else { 32.0 };
    let is_auto = s.draft.default_model == "Auto";

    if (s.loading || is_auto) && !reduced {
        ui.request_animation_frame();
    }

    let elapsed_s: f32 = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
    let raw_phase = elapsed_s * 0.9;
    let phase: f32 = if reduced { 0.25 } else { raw_phase - (raw_phase as i64) };

    if s.loading {
        return kui_ui::div(ui)
            .id_u64(page_root_eid)
            .relative()
            .size_full()
            .min_h_0()
            .bg(p.panel)
            .overflow_hidden()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "scroll-loading"))
                    .size_full()
                    .min_h_0()
                    .overflow_y_scroll()
                    .pt(46.0)
                    .pb(56.0)
                    .px_pad(pad_x)
                    .flex_col()
                    .items_center()
                    .child(render_loading_skeleton(ui, base, narrow, phase, p).flex_none()),
            );
    }

    // Monochrome capsule switches (use_blue: false, zero duplicate labels)
    let app_actions_sw, next_auto_app = kui::pro_switch_aria(
        ui,
        str(s.id_str, "-auto-app-actions-switch"),
        s.draft.auto_app_actions,
        kui::tr(ui, "Find app actions on its own", "自动发现应用操作"),
        34.0,
        20.0,
        false,
    );
    if next_auto_app != s.draft.auto_app_actions {
        s.toggle_auto_app_actions();
    }

    let instructions_sw, next_instr_en = kui::pro_switch_aria(
        ui,
        str(s.id_str, "-use-instructions-switch"),
        s.draft.instructions.enabled,
        kui::tr(ui, "Use my instructions", "启用我的自定义指令"),
        34.0,
        20.0,
        false,
    );
    if next_instr_en != s.draft.instructions.enabled {
        s.toggle_instructions_enabled();
    }

    let dirty = s.is_dirty();
    let valid = s.draft.instructions.is_valid();
    let paused = !s.draft.instructions.enabled;
    let about_count = kui::utf8_char_count(s.draft.instructions.about);
    let style_count = kui::utf8_char_count(s.draft.instructions.style);

    let about_box_h = kui::pro_spring_f32(
        ui,
        key(base, "about-box-h"),
        if s.about_expanded { 148.0 } else { 72.0 },
        0.24,
    );
    let style_box_h = kui::pro_spring_f32(
        ui,
        key(base, "style-box-h"),
        if s.style_expanded { 148.0 } else { 72.0 },
        0.24,
    );
    let instr_alpha = kui::pro_spring_f32(
        ui,
        key(base, "instr-alpha"),
        if paused { 0.45 } else { 1.0 },
        0.20,
    );
    let scroll_pb = kui::pro_spring_f32(
        ui,
        key(base, "scroll-pb"),
        if dirty { 104.0 } else { 56.0 },
        0.22,
    );

    // Picker triggers
    let chat_provider = s.provider_for_model(s.draft.default_model, false);
    let chat_mark = render_model_mark(ui, chat_provider, s.draft.default_model, 15.0, p);
    let chat_trigger = render_picker_trigger(
        s,
        ui,
        key(base, "default-model-trigger"),
        kui::tr(ui, "Default model", "默认模型"),
        chat_mark,
        s.draft.default_model,
        200.0,
        narrow,
        OpenPicker.DefaultModel,
        p,
    );

    let img_provider = s.provider_for_model(s.draft.image_model, true);
    let img_mark = render_model_mark(ui, img_provider, s.draft.image_model, 15.0, p);
    let img_trigger = render_picker_trigger(
        s,
        ui,
        key(base, "image-model-trigger"),
        kui::tr(ui, "Image model", "图像模型"),
        img_mark,
        s.draft.image_model,
        200.0,
        narrow,
        OpenPicker.ImageModel,
        p,
    );

    let lang_flag = render_language_flag(ui, s.draft.language);
    let lang_trigger = render_picker_trigger(
        s,
        ui,
        key(base, "language-trigger"),
        kui::tr(ui, "Language", "语言"),
        lang_flag,
        s.draft.language,
        160.0,
        narrow,
        OpenPicker.Language,
        p,
    );

    // Auto banner: either How Auto works + continuous 5-slot Model Wheel OR Switch to Auto nudge
    let auto_banner = if is_auto {
        var box_el = kui_ui::div(ui)
            .ml(if narrow { 14.0 } else { 16.0 })
            .mr(if narrow { 14.0 } else { 12.0 })
            .mb(12.0)
            .px_pad(20.0)
            .py_pad(18.0)
            .rounded(10.0)
            .bg(p.page);
        if narrow {
            box_el = box_el.flex_col().items_stretch().gap(16.0);
        } else {
            box_el = box_el.flex_row().items_center().gap(32.0);
        }
        box_el
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "How Auto works", "自动模式工作原理"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Auto picks the model and how long it thinks for each message – the strongest one for hard questions, a fast one for quick replies.",
                                "自动模式会为每条消息选择最合适的模型与思考时长——复杂问题调用最强模型，快速问答即时响应。",
                            ),
                        )
                        .mt(2.0)
                        .mb(10.0)
                        .max_w(400.0)
                        .text_size(12.5)
                        .line_height(18.0)
                        .text_color(p.muted),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .gap(4.0)
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(8.0)
                                    .child(kui_ui::svg_el(ui, CHECK_SVG, 14.0, 24.0, p.muted))
                                    .child(
                                        kui_ui::text_el(
                                            ui,
                                            kui::tr(ui, "The best answer for what it costs", "平衡回答质量与额度成本"),
                                        )
                                        .flex_1()
                                        .min_w_0()
                                        .text_size(12.5)
                                        .line_height(18.0)
                                        .text_color(p.ink),
                                    ),
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(8.0)
                                    .child(kui_ui::svg_el(ui, CHECK_SVG, 14.0, 24.0, p.muted))
                                    .child(
                                        kui_ui::text_el(
                                            ui,
                                            kui::tr(
                                                ui,
                                                "Only models you've turned on, hosted in the EU first",
                                                "仅使用工作区已启用的模型，优先合规区域托管",
                                            ),
                                        )
                                        .flex_1()
                                        .min_w_0()
                                        .text_size(12.5)
                                        .line_height(18.0)
                                        .text_color(p.ink),
                                    ),
                            ),
                    ),
            )
            .child(render_model_wheel(s, ui, base, narrow, reduced, p))
    } else {
        let switch_btn = pref_btn(
            ui,
            key(base, "switch-to-auto"),
            kui::tr(ui, "Switch to Auto", "切换为自动"),
            kui::ProBtnStyle.Primary,
            p,
        );
        var nudge = kui_ui::div(ui)
            .ml(if narrow { 14.0 } else { 16.0 })
            .mr(if narrow { 14.0 } else { 12.0 })
            .mb(12.0)
            .py_pad(14.0)
            .pl(16.0)
            .pr(14.0)
            .rounded(10.0)
            .bg(p.page)
            .gap(14.0);
        if narrow {
            nudge = nudge.flex_col().items_start();
        } else {
            nudge = nudge.flex_row().items_center();
        }
        nudge
            .child(
                kui_ui::div(ui)
                    .size(32.0)
                    .flex_none()
                    .rounded(9.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 16.0, p.strong)),
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(1.0)
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(ui, "Get more out of your plan with Auto", "开启自动模式，让套餐额度更耐用"),
                        )
                        .text_size(13.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "It picks the right model for each message, so quick questions don't use up your credits.",
                                "为每条消息自动挑选合适模型，简单提问不再消耗高阶模型额度。",
                            ),
                        )
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                    ),
            )
            .child(switch_btn)
    };

    // Card 1: Models
    let models_card = kui_ui::div(ui)
        .id_u64(key(base, "models-card"))
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Models", "模型默认项"))
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            card_row_container(ui, narrow, false, false, p)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Default model", "默认模型"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(ui, "Picked whenever you start a new chat", "每次发起新对话时默认选中"),
                            )
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted),
                        ),
                )
                .child(chat_trigger),
        )
        .child(kui::pro_view_transition(
            ui,
            key(base, "auto-banner-vtx"),
            if is_auto { 1 } else { 2 },
            auto_banner,
        ))
        .child(
            card_row_container(ui, narrow, true, false, p)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Image model", "图像模型"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(ui, "Used when you ask for a picture", "在你需要生成图片时使用"),
                            )
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted),
                        ),
                )
                .child(img_trigger),
        );

    // Card 2: Language & Appearance
    let appearance_seg = render_appearance_segmented(s, ui, base, p);
    let lang_app_card = kui_ui::div(ui)
        .id_u64(key(base, "lang-app-card"))
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            card_row_container(ui, narrow, false, false, p)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Language", "语言"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(ui, "For menus and the assistant's answers", "用于界面菜单与助手的默认回复语言"),
                            )
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted),
                        ),
                )
                .child(lang_trigger),
        )
        .child(
            card_row_container(ui, narrow, true, true, p)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Appearance", "外观"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(ui, "System follows your device", "跟随系统会自动匹配你的设备主题"),
                            )
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted),
                        ),
                )
                .child(appearance_seg),
        );

    // Card 3: Find app actions on its own
    let app_actions_card = kui_ui::div(ui)
        .id_u64(key(base, "app-actions-card"))
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(if narrow { 14.0 } else { 24.0 })
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(1.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(ui, "Find app actions on its own", "自动发现可用应用操作"),
                            )
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                        )
                        .child(
                            kui_ui::div(ui)
                                .px_pad(7.0)
                                .py_pad(1.0)
                                .rounded_full()
                                .bg(p.chip)
                                .flex_none()
                                .child(
                                    kui_ui::text_el(ui, "Beta")
                                        .text_size(11.0)
                                        .line_height(16.0)
                                        .font_medium()
                                        .text_color(p.muted)
                                        .whitespace_nowrap(),
                                ),
                        ),
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "The chat can use connected apps without you tagging them first",
                            "无需先用 @ 提及，对话可自动调用已连接的应用工具",
                        ),
                    )
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(p.muted),
                ),
        )
        .child(app_actions_sw);

    // Section: Chat tools (3-col grid on desktop, stacked column when narrow)
    let web_tile = render_tool_tile(
        ui,
        key(base, "tool-web-search"),
        TOOL_WEB_SEARCH_SVG,
        kui::tr(ui, "Web search", "网页搜索"),
        kui::tr(ui, "Looks things up when it needs fresh facts", "需要最新信息时自动检索网页"),
        s.draft.chat_tools.web_search,
        narrow,
        p,
    );
    let img_tile = render_tool_tile(
        ui,
        key(base, "tool-image-gen"),
        TOOL_IMAGE_GEN_SVG,
        kui::tr(ui, "Image generation", "图像生成"),
        kui::tr(ui, "Draws pictures when you ask for one", "按你的描述绘制配图与插画"),
        s.draft.chat_tools.image_generation,
        narrow,
        p,
    );
    let mem_tile = render_tool_tile(
        ui,
        key(base, "tool-memory"),
        TOOL_MEMORY_SVG,
        kui::tr(ui, "Memory", "跨对话记忆"),
        kui::tr(ui, "Remembers things you tell it across chats", "在不同对话间记住你交代的偏好与事实"),
        s.draft.chat_tools.memory,
        narrow,
        p,
    );
    var tools_grid = kui_ui::div(ui).id_u64(key(base, "chat-tools-grid")).w_full().mt(12.0).gap(8.0);
    if narrow {
        tools_grid = tools_grid.flex_col();
    } else {
        tools_grid = tools_grid.flex_row();
    }
    tools_grid = tools_grid.child(web_tile).child(img_tile).child(mem_tile);

    // Section: Custom instructions (LongEditor + springs + 1,500-char limit)
    let about_field = render_instruction_field(
        ui,
        key(base, "about-box"),
        key(base, "expand-about"),
        kui::tr(ui, "About you", "关于你"),
        kui::tr(
            ui,
            "What should the model know about you to answer better?",
            "告诉模型你的职责、行业背景或常处理的问题，以便提供更贴合的回答。",
        ),
        s.about_ed,
        about_count,
        s.about_expanded,
        about_box_h,
        paused,
        p,
    );
    let style_field = render_instruction_field(
        ui,
        key(base, "style-box"),
        key(base, "expand-style"),
        kui::tr(ui, "How it should answer", "回答风格与要求"),
        kui::tr(
            ui,
            "E.g. Short and direct. Bullet points for lists. Say when you're unsure.",
            "例如：简短直接。列表使用要点符号。不确定时请明确说明。",
        ),
        s.style_ed,
        style_count,
        s.style_expanded,
        style_box_h,
        paused,
        p,
    );

    let instr_card = kui_ui::div(ui)
        .id_u64(key(base, "instructions-card"))
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .min_h(60.0)
                .py_pad(10.0)
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .flex_row()
                .items_center()
                .justify_between()
                .gap(if narrow { 14.0 } else { 24.0 })
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Use my instructions", "启用我的自定义指令"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "Turn them off for a while without losing them",
                                    "可暂时关闭指令而不丢失已填写内容",
                                ),
                            )
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted),
                        ),
                )
                .child(instructions_sw),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .border_t_1()
                .border_color(p.line)
                .pt(12.0)
                .pb(14.0)
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .opacity(instr_alpha)
                .flex_col()
                .gap(14.0)
                .child(about_field)
                .child(style_field),
        );

    // Section: Memory (dynamic SavedMemory list up to 16 entries + pro_fold notice + pro_view_transition)
    let has_memories = !s.empty && s.draft.memories.len > 0;
    var mem_head = kui_ui::div(ui).id_u64(key(base, "memory-header")).w_full().mt(36.0);
    if narrow {
        mem_head = mem_head.flex_col().items_start().gap(10.0);
    } else {
        mem_head = mem_head.flex_row().items_end().justify_between().gap(24.0);
    }
    mem_head = mem_head.child(
        kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Memory", "记忆库"))
                    .text_size(14.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong),
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "What the assistant has kept from your chats. Only you can see it.",
                        "助手从过往对话中保留的偏好记录，仅你自己可见。",
                    ),
                )
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted),
            ),
    );
    if has_memories {
        mem_head = mem_head.child(pref_btn(
            ui,
            key(base, "clear-all-memories"),
            kui::tr(ui, "Clear all", "全部清空"),
            kui::ProBtnStyle.Secondary,
            p,
        ));
    }

    var memory_section = kui_ui::div(ui).w_full().flex_col().child(mem_head);

    let mem_off_show = !s.draft.chat_tools.memory && has_memories;
    let mem_off_amt = kui::pro_phase(ui, key(base, "mem-off-note-phase"), mem_off_show, 0.24, 0.18);
    if mem_off_amt > 0.001 {
        let note_inner = kui_ui::div(ui)
            .w_full()
            .pt(12.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .py_pad(10.0)
                    .px_pad(12.0)
                    .rounded(10.0)
                    .bg(p.page)
                    .flex_row()
                    .items_start()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .mt(1.5)
                            .flex_none()
                            .child(kui_ui::svg_el(ui, INFO_CIRCLE_SVG, 15.0, 24.0, p.faint)),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Memory is off, so nothing new is kept. Turn it on under Chat tools.",
                                "跨对话记忆当前已关闭，不会保存新内容。可在上方「对话工具」中开启。",
                            ),
                        )
                        .flex_1()
                        .min_w_0()
                        .text_size(12.5)
                        .line_height(18.0)
                        .text_color(p.muted),
                    ),
            );
        memory_section = memory_section.child(kui::pro_fold(
            ui,
            key(base, "mem-off-note-fold"),
            mem_off_amt,
            54.0,
            note_inner,
        ));
    }

    let mem_state_key: i64 = if has_memories {
        1
    } else if s.draft.chat_tools.memory {
        2
    } else {
        3
    };
    let mem_body = if has_memories {
        var mcard = kui_ui::div(ui)
            .id_u64(key(base, "memories-card"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();
        for idx in 0..s.draft.memories.len {
            mcard = mcard.child(render_memory_row(ui, base, idx, s.draft.memories[idx], p));
        }
        mcard
    } else {
        let mem_on = s.draft.chat_tools.memory;
        let cap = if mem_on {
            kui::tr(
                ui,
                "Facts and preferences the assistant keeps from your chats will show up here.",
                "助手从对话中记住的事实与偏好会显示在这里。",
            )
        } else {
            kui::tr(
                ui,
                "Turn on memory so the assistant can keep helpful details across chats.",
                "开启跨对话记忆后，助手会在不同对话间记住有用的信息。",
            )
        };
        let cta_lbl = if mem_on {
            kui::tr(ui, "Start a chat", "开始新对话")
        } else {
            kui::tr(ui, "Turn on memory", "开启记忆")
        };
        kui_ui::div(ui)
            .id_u64(key(base, "memories-empty-card"))
            .w_full()
            .mt(12.0)
            .p(28.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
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
                    .child(kui::pro_icon(ui, kui::ProIcon.Memory, 20.0, p.muted)),
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "No memories yet", "暂无已存记忆"))
                    .text_size(14.0)
                    .font_medium()
                    .text_color(p.ink),
            )
            .child(
                kui_ui::text_el(ui, cap)
                    .max_w(360.0)
                    .text_size(13.0)
                    .text_color(p.muted)
                    .text_center(),
            )
            .child(
                kui_ui::div(ui)
                    .mt(4.0)
                    .child(pref_btn(ui, key(base, "empty-memories-cta"), cta_lbl, kui::ProBtnStyle.Secondary, p)),
            )
    };
    memory_section = memory_section.child(kui::pro_view_transition(
        ui,
        key(base, "memories-vtx"),
        mem_state_key,
        mem_body,
    ));

    // Main content column (max_w 760)
    let scroll_col = kui_ui::div(ui)
        .w_full()
        .max_w(760.0)
        .flex_none()
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Preferences", "偏好设置"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "Make the assistant work the way you do.", "让助手按照你的工作习惯协作。"),
            )
            .mt(4.0)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(p.text),
        )
        // Models section
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Models", "模型默认项"))
                .mt(36.0)
                .text_size(14.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(models_card)
        .child(lang_app_card)
        .child(app_actions_card)
        // Chat tools section
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Chat tools", "对话工具"))
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Extra tools for your own chats. Agents bring their own.",
                            "适用于你个人对话的扩展工具。智能体会自带其专属工具。",
                        ),
                    )
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.muted),
                ),
        )
        .child(tools_grid)
        // Custom instructions section
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Custom instructions", "自定义指令"))
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Added to every message you send, so you don't have to repeat yourself.",
                            "会自动附带在你发送的每条消息中，免去重复说明。",
                        ),
                    )
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.muted),
                ),
        )
        .child(instr_card)
        // Memory section
        .child(memory_section);

    var page = kui_ui::div(ui)
        .id_u64(page_root_eid)
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .size_full()
                .min_h_0()
                .overflow_y_scroll()
                .pt(46.0)
                .pb(scroll_pb)
                .px_pad(pad_x)
                .flex_col()
                .items_center()
                .child(scroll_col),
        );

    // Full-width max_w(760) floating dirty save bar (pro_phase presence)
    let dirty_amt = kui::pro_phase(ui, key(base, "dirty-bar-pres"), dirty, 0.22, 0.18);
    if dirty_amt > 0.005 {
        let discard_btn = pref_btn(
            ui,
            key(base, "discard-btn"),
            kui::tr(ui, "Discard", "放弃修改"),
            kui::ProBtnStyle.Secondary,
            p,
        );
        let save_btn = pref_btn(
            ui,
            key(base, "save-btn"),
            kui::tr(ui, "Save changes", "保存更改"),
            kui::ProBtnStyle.Primary,
            p,
            valid,
        );
        let dirty_inner = kui_ui::div(ui)
            .id_u64(key(base, "dirty-bar-card"))
            .w_full()
            .max_w(760.0)
            .px_pad(14.0)
            .py_pad(10.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_lg()
            .flex_row()
            .items_center()
            .justify_between()
            .gap(12.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Unsaved changes", "有未保存的更改"))
                    .text_size(13.0)
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(discard_btn)
                    .child(save_btn),
            );
        page = page.child(
            kui_ui::div(ui)
                .id_u64(key(base, "dirty-bar"))
                .role(kgpui::Role.Region)
                .aria_label(kui::tr(ui, "Unsaved changes", "未保存更改"))
                .absolute()
                .left(pad_x)
                .right(pad_x)
                .bottom(16.0 - 10.0 * (1.0 - dirty_amt))
                .opacity(dirty_amt)
                .flex_row()
                .justify_center()
                .child(dirty_inner),
        );
    }

    // Anchored floating combobox popover (scrim before popover so popover sits above scrim)
    let picker_open = s.open_picker != OpenPicker.None;
    let pop_amt = kui::pro_phase(ui, key(base, "picker-menu-pres"), picker_open, 0.18, 0.14);
    let shown_picker = if picker_open { s.open_picker } else { s.last_picker };
    if shown_picker != OpenPicker.None && (picker_open || pop_amt > 0.005) {
        if picker_open {
            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "picker-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }
        page = page.child(render_open_picker_overlay(s, ui, base, shown_picker, picker_open, pop_amt, p));
    }

    // Bottom-right auto-dismiss toast (2.60s + hover pause)
    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsPreferencesScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let inset: f32 = if side_w == 0.0 { 16.0 } else { 8.0 };
    let fallback_w = max(1.0, ui.viewport_w - side_w - inset);
    let page = s.render_page(ui, base, fallback_w);

    let items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), icon: kui::ProIcon.User },
        kui::ShellNavItem { id: "preferences", label: kui::tr(ui, "Preferences", "偏好设置"), icon: kui::ProIcon.Sliders },
        kui::ShellNavItem { id: "notifications", label: kui::tr(ui, "Notifications", "通知"), icon: kui::ProIcon.Bell },
        kui::ShellNavItem { id: "privacy", label: kui::tr(ui, "Privacy", "隐私"), icon: kui::ProIcon.Shield },
        kui::ShellNavItem { id: "general", label: kui::tr(ui, "General", "常规"), icon: kui::ProIcon.Settings },
        kui::ShellNavItem { id: "members", label: kui::tr(ui, "Members", "成员与团队"), icon: kui::ProIcon.Users },
        kui::ShellNavItem { id: "models", label: kui::tr(ui, "Models", "模型"), icon: kui::ProIcon.Building },
        kui::ShellNavItem { id: "security", label: kui::tr(ui, "Security", "安全"), icon: kui::ProIcon.KeyLock },
        kui::ShellNavItem { id: "billing", label: kui::tr(ui, "Billing", "账单与订阅"), icon: kui::ProIcon.CreditCard },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: kui::tr(ui, "Personal", "个人"), start_idx: 0, count: 4 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 4, count: 5 },
    ];

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let user_name: const u8[:] = if s.user.name.len > 0 { s.user.name } else { "Alex Morgan" };
    let user_email: const u8[:] = if s.user.email.len > 0 { s.user.email } else { "alex@acme.com" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        user_name,
        user_email,
        items,
        groups,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(SettingsPreferencesEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsPreferencesEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsPreferencesScreen[16] = [SettingsPreferencesScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-preferences:preview") {
        init_screen(s, "settings-preferences");
    }
    s.render(ui)
}
