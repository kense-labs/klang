// Folder — Project folder detail view (`Q3 Campaign`) with sticky breadcrumbs, miniature document/PDF/
// spreadsheet/image/code preview cards, floating More & Share popovers, inline rename, persistent
// project instructions & scoped multi-turn AI assistant panel inside full AppShell.
// 1:1 source-level pure-K port of KUI registry/src/components/folder.rs.

namespace kui_folder;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_FILES: i64 = 32;
const MAX_SOURCES: i64 = 8;
const MAX_THREADS: i64 = 12;
const MAX_THREAD_MSGS: i64 = 16;
const MAX_EVENTS: i64 = 16;

const FOLDER_MARK_SVG: const u8[:] = "<path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"></path><path d=\"M33.5 16.75l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5Zm0 0h-9.77\" stroke=\"#00A1FF\" stroke-width=\"4.19\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\" stroke=\"#3CC7FF\" stroke-width=\"4.19\"></path>";
const BACK_ARROW_SVG: const u8[:] = "<path d=\"M5.5 12.002H19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10.9999 18.002C10.9999 18.002 4.99998 13.583 4.99997 12.0019C4.99996 10.4208 11 6.00195 11 6.00195\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

// --- Key & Buffer Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn share_ws_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-share-ws-switch"))
}

fn share_src_switch_eid(id_str: const u8[:], si: i64) -> u64 {
    kui_ui::eid_hash(str(id_str, "-share-src-sw-", si))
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

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(s, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf80(s: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    let n = utf8_clip(s, 80);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf192(s: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(s, 192);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf320(s: const u8[:]) -> u8[..320] {
    var out: u8[..320] = [];
    let n = utf8_clip(s, 320);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf512(s: const u8[:]) -> u8[..512] {
    var out: u8[..512] = [];
    let n = utf8_clip(s, 512);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ws_cp(cp: u32) -> bool {
    cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r'
        || cp == 0x0B || cp == 0x0C || cp == 0x00A0
        || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A)
        || cp == 0x2028 || cp == 0x2029 || cp == 0x202F
        || cp == 0x205F || cp == 0x3000
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < s.len {
        let cp, nxt = kui_ui::utf8_next(s, lo);
        if !is_ws_cp(cp) { break; }
        if nxt <= lo { lo += 1; } else { lo = nxt; }
    }
    var hi: i64 = s.len;
    while hi > lo {
        var prev = hi - 1;
        while prev > lo && (s[prev] & 0xc0) == 0x80 { prev -= 1; }
        let cp, _ = kui_ui::utf8_next(s, prev);
        if !is_ws_cp(cp) { break; }
        hi = prev;
    }
    s[lo..hi]
}

fn in_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && x >= b.origin.x && x <= b.origin.x + b.size.width
        && y >= b.origin.y && y <= b.origin.y + b.size.height
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Document format of a file stored inside a FolderScreen.
enum FolderFileKind {
    Document,
    Pdf,
    Spreadsheet,
    Image,
    Code,
}

fn badge(k: FolderFileKind) -> const u8[:] {
    match k {
        Document => "DOC",
        Pdf => "PDF",
        Spreadsheet => "XLS",
        Image => "IMG",
        Code => "CODE",
    }
}

fn kind_badge(k: FolderFileKind) -> const u8[:] {
    badge(k)
}

fn label(k: FolderFileKind, ui: const kui_ui::Ui&) -> const u8[:] {
    match k {
        Document => kui::tr(ui, "Document", "文档"),
        Pdf => "PDF",
        Spreadsheet => kui::tr(ui, "Spreadsheet", "电子表格"),
        Image => kui::tr(ui, "Image", "图片"),
        Code => kui::tr(ui, "Code", "代码"),
    }
}

fn kind_label(ui: const kui_ui::Ui&, k: FolderFileKind) -> const u8[:] {
    label(k, ui)
}

fn tag_color(k: FolderFileKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Document => p.blue,
        Pdf => kui_ui::rgb(0xf04438),
        Spreadsheet => kui_ui::rgb(0x13b3a0),
        Image => p.amber,
        Code => p.purple,
    }
}

fn kind_color(k: FolderFileKind, p: kui::ProPalette) -> kgpui::Hsla {
    tag_color(k, p)
}

// One file card displayed inside FolderScreen.
struct FolderFileItem {
    id: u8[..48] = [],
    name: u8[..80] = [],
    kind: FolderFileKind = FolderFileKind.Document,
    modified: u8[..32] = [],
    size_kb: i64 = 420,
    owner: u8[..48] = [],
    excerpt: u8[..192] = [],
}

fn folder_file_new(
    id: const u8[:],
    name: const u8[:],
    kind: FolderFileKind,
    modified: const u8[:],
) -> FolderFileItem {
    FolderFileItem {
        id: buf48(id),
        name: buf80(name),
        kind: kind,
        modified: buf32(modified),
        size_kb: 420,
        owner: buf48("Alex Morgan"),
        excerpt: buf192("Project reference document synced with folder context."),
    }
}

fn with_details(item: FolderFileItem, size_kb: i64, owner: const u8[:]) -> FolderFileItem {
    var out = item;
    out.size_kb = size_kb;
    out.owner = buf48(owner);
    out
}

fn with_excerpt(item: FolderFileItem, excerpt: const u8[:]) -> FolderFileItem {
    var out = item;
    out.excerpt = buf192(excerpt);
    out
}

// External connector attached to the project folder context (Notion, Google Drive).
struct FolderConnectedSource {
    app: u8[..48] = [],
    scope: u8[..64] = [],
    connected: bool = true,
}

fn folder_source_new(app: const u8[:], scope: const u8[:], connected: bool = true) -> FolderConnectedSource {
    FolderConnectedSource {
        app: buf48(app),
        scope: buf64(scope),
        connected: connected,
    }
}

// One turn message inside a scoped folder conversation thread.
struct FolderChatMessage {
    is_user: bool = false,
    text: u8[..320] = [],
}

fn chat_msg(is_user: bool, text: const u8[:]) -> FolderChatMessage {
    FolderChatMessage {
        is_user: is_user,
        text: buf320(text),
    }
}

// Scoped conversation thread saved under the open project folder.
struct FolderChatThread {
    id: u8[..32] = [],
    title: u8[..80] = [],
    updated: u8[..32] = [],
    messages: FolderChatMessage[..16] = [],
}

// Events emitted by FolderScreen (all 10 variants matching folder.rs).
enum FolderEvent {
    Navigate { label: u8[..64] },
    BackToFiles,
    OpenFile { name: u8[..80] },
    UploadFile { name: u8[..80] },
    ShareFolder { name: u8[..80] },
    StartChat { text: u8[..256] },
    UpdateInstructions { text: u8[..512] },
    RenameFolder { name: u8[..80] },
    RenameFile { id: u8[..48], name: u8[..80] },
    DeleteFile { id: u8[..48] },
}

enum FolderPanelMode {
    None,
    FilePreview { id: u8[..48] },
    Workspace,
}

enum RenameTarget {
    None,
    Folder,
    File { id: u8[..48] },
}

// --- Preset Data & Pure Helpers (1:1 Rust Parity) ---

fn preset_files_for_folder(folder_name: const u8[:]) -> FolderFileItem[..32] {
    let trimmed = trim_slice(folder_name);
    var out: FolderFileItem[..32] = [];
    if trimmed == "Brand assets" {
        out.push(
            folder_file_new("logo-system", "Logo-System", FolderFileKind.Pdf, "Yesterday")
                .with_details(3240, "Jonas Weber")
                .with_excerpt("Primary wordmark geometry, monochrome lockups, and minimum clearspace ratios.")
        );
        out.push(
            folder_file_new("color-tokens", "Color-Tokens", FolderFileKind.Document, "3 days ago")
                .with_details(860, "Jonas Weber")
                .with_excerpt("Neutral surface roles, dark-mode contrast pairs, and semantic status tokens.")
        );
        out.push(
            folder_file_new("type-specimens", "Type-Specimens", FolderFileKind.Pdf, "Last week")
                .with_details(1920, "Alex Morgan")
                .with_excerpt("Display and body scale pairings with tabular figure rules for financial tables.")
        );
        return out;
    }
    if trimmed == "Hiring" {
        out.push(
            folder_file_new("role-scorecard", "Role-Scorecard", FolderFileKind.Document, "4 hours ago")
                .with_details(390, "Alex Morgan")
                .with_excerpt("Evaluation rubric for Senior Product Engineer across systems design and craft.")
        );
        out.push(
            folder_file_new("headcount-plan", "Headcount-Plan", FolderFileKind.Spreadsheet, "Yesterday")
                .with_details(540, "Alex Morgan")
                .with_excerpt("Approved Q3–Q4 engineering and design hiring plan by team.")
        );
        out.push(
            folder_file_new("interview-loop", "Interview-Loop", FolderFileKind.Document, "3 days ago")
                .with_details(310, "Alex Morgan")
                .with_excerpt("Structured 4-stage panel schedule with calibration prompts.")
        );
        out.push(
            folder_file_new("offer-bands", "Offer-Bands", FolderFileKind.Spreadsheet, "Last week")
                .with_details(400, "Jonas Weber")
                .with_excerpt("Compensation benchmarks and equity band ranges by level.")
        );
        return out;
    }
    if trimmed == "Research" {
        out.push(
            folder_file_new("user-interviews", "User-Interviews", FolderFileKind.Document, "Yesterday")
                .with_details(610, "Alex Morgan")
                .with_excerpt("Synthesis of 14 customer sessions on multi-folder context and template reuse.")
        );
        out.push(
            folder_file_new("survey-synthesis", "Survey-Synthesis", FolderFileKind.Spreadsheet, "5 days ago")
                .with_details(350, "Alex Morgan")
                .with_excerpt("Cohort retention and feature adoption scores across 320 teams.")
        );
        return out;
    }
    // Default: Q3 Campaign (5 files)
    out.push(
        folder_file_new("campaign-brief", "Campaign-Brief", FolderFileKind.Document, "2 hours ago")
            .with_details(680, "Alex Morgan")
            .with_excerpt("Positioning narrative, target enterprise personas, launch milestones, and channel KPIs for Q3.")
    );
    out.push(
        folder_file_new("launch-plan", "Launch-Plan", FolderFileKind.Pdf, "Yesterday")
            .with_details(1840, "Jonas Weber")
            .with_excerpt("Day-by-day rollout sequence across product blog, partner announcements, and customer webinars.")
    );
    out.push(
        folder_file_new("media-budget", "Media-Budget", FolderFileKind.Spreadsheet, "Yesterday")
            .with_details(520, "Jonas Weber")
            .with_excerpt("Committed Q3 paid, partner co-marketing, and developer benchmark spend ($53,150 of $54,500).")
    );
    out.push(
        folder_file_new("ad-copy", "Ad-Copy", FolderFileKind.Document, "3 days ago")
            .with_details(290, "Alex Morgan")
            .with_excerpt("Approved headline variants, social proof callouts, and landing page CTAs.")
    );
    out.push(
        folder_file_new("results-q2", "Results-Q2", FolderFileKind.Spreadsheet, "Last week")
            .with_details(740, "Alex Morgan")
            .with_excerpt("Baseline Q2 conversion funnel, CAC payback by channel, and attribution lift.")
    );
    out
}

fn default_sources() -> FolderConnectedSource[..8] {
    var out: FolderConnectedSource[..8] = [];
    out.push(folder_source_new("Notion", "Launch wiki", true));
    out.push(folder_source_new("Google Drive", "Creative assets", true));
    out
}

fn default_threads(folder_name: const u8[:]) -> FolderChatThread[..12] {
    var out: FolderChatThread[..12] = [];
    var th1 = FolderChatThread {
        id: buf32("thread-1"),
        title: buf80(str(folder_name, " budget vs brief")),
        updated: buf32("18m ago"),
        ..
    };
    th1.messages.push(chat_msg(true, "Summarize any budget variance against our launch milestones."));
    th1.messages.push(chat_msg(
        false,
        "Across Media-Budget and Campaign-Brief, $53,150 of the $54,500 cap is committed (-$1,350 under budget), with Thursday 09:00 UTC locked for launch.",
    ));
    out.push(th1);

    var th2 = FolderChatThread {
        id: buf32("thread-2"),
        title: buf80("Headline variants check"),
        updated: buf32("Yesterday"),
        ..
    };
    th2.messages.push(chat_msg(true, "Do the Ad-Copy headlines match the tone in Launch-Plan?"));
    th2.messages.push(chat_msg(
        false,
        "Yes — all three primary headlines emphasize fast setup and shared workspace governance without unverified claims.",
    ));
    out.push(th2);
    out
}

fn format_size_kb(kb: i64) -> u8[..24] {
    if kb >= 1024 {
        let tenths: i64 = ((kb * 10) + 512) / 1024;
        return buf24(str(tenths / 10, ".", tenths % 10, " MB"));
    }
    buf24(str(kb, " KB"))
}

fn append_prompt_to_thread(
    threads: FolderChatThread[..12]&,
    active_idx: i64,
    folder_name: const u8[:],
    file_count: i64,
    prompt: const u8[:],
) -> u8[..256], bool {
    let trimmed = trim_slice(prompt);
    if trimmed.len == 0 { return [], false; }
    if active_idx < 0 || active_idx >= threads.len { return [], false; }
    let th .= threads[active_idx];
    let user_msg = buf256(trimmed);
    let reply = buf320(str(
        "Checked ",
        file_count,
        " files in ",
        folder_name,
        ": aligned \"",
        trimmed,
        "\" with Campaign-Brief, Launch-Plan, and Media-Budget.",
    ));
    if th.messages.len + 2 > MAX_THREAD_MSGS {
        let shift = (th.messages.len + 2) - MAX_THREAD_MSGS;
        let keep = max(0, th.messages.len - shift);
        for mi in 0..keep {
            th.messages[mi] = th.messages[mi + shift];
        }
        th.messages.resize(keep);
    }
    th.messages.push(chat_msg(true, user_msg));
    th.messages.push(chat_msg(false, reply));
    th.updated = buf32("Just now");
    return user_msg, true;
}

fn folder_nav_idx(name: const u8[:]) -> i64 {
    let t = trim_slice(name);
    if t == "Q3 Campaign" || t == "Q3 推广活动" { return 3; }
    if t == "Brand assets" || t == "品牌资产" { return 4; }
    if t == "Hiring" || t == "团队招新" { return 5; }
    if t == "Research" || t == "研究" { return 6; }
    -1
}

fn canonical_folder_name(label: const u8[:]) -> const u8[:] {
    let t = trim_slice(label);
    if t == "Q3 Campaign" || t == "Q3 推广活动" { return "Q3 Campaign"; }
    if t == "Brand assets" || t == "品牌资产" { return "Brand assets"; }
    if t == "Hiring" || t == "团队招新" { return "Hiring"; }
    if t == "Research" || t == "研究" { return "Research"; }
    t
}

fn is_folders_nav_label(label: const u8[:]) -> bool {
    let t = trim_slice(label);
    t == "Folders" || t == "folders" || t == "文件夹"
}

// --- Screen State & Builders ---

struct FolderScreen {
    id_str: const u8[:] = "folder",
    shell: kui::AppShell = kui::AppShell { id_str: "folder-shell", .. },
    standalone: bool = false,
    folder: u8[..80] = [],
    workspace: u8[..48] = [],
    user_name: u8[..48] = [],
    user_email: u8[..64] = [],
    last_ws_idx: i64 = 0,
    shared: bool = true,
    loading: bool = false,
    empty: bool = false,
    files: FolderFileItem[..32] = [],
    instructions: u8[..512] = [],
    editing_instructions: bool = false,
    instructions_ed: kui::LongEditor = kui::LongEditor { id: 0, mode: kui::InputMode.Multi, .. },
    chat_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    sources: FolderConnectedSource[..8] = [],
    threads: FolderChatThread[..12] = [],
    active_thread: i64 = 0,
    selected_file: u8[..48] = [],
    panel_mode: FolderPanelMode = FolderPanelMode.None,
    last_panel_mode: FolderPanelMode = FolderPanelMode.None,
    more_menu_open: bool = false,
    share_menu_open: bool = false,
    renaming: RenameTarget = RenameTarget.None,
    rename_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    upload_seq: i64 = 0,
    measured_width: f32 = 684.0,
    last_vp_w: f32 = 0.0,
    boot_at: f64 = 0.0,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    events: FolderEvent[..16] = [],
}

type State = FolderScreen;

fn init_screen(s: FolderScreen&, id: const u8[:] = "folder") {
    let base = kui_ui::eid_hash(id);
    s.id_str = id;
    s.shell = kui::app_shell_new("folder-shell")
        .app_shell_with_preset(kui::AppShellPreset.Chat)
        .app_shell_with_active(3)
        .app_shell_with_side_cards(true)
        .app_shell_with_work_area(false, false)
        .app_shell_with_panel_width(364.0);
    s.standalone = false;
    s.folder = buf80("Q3 Campaign");
    s.workspace = buf48("Acme");
    s.user_name = buf48("Alex Morgan");
    s.user_email = buf64("alex@acme.ai");
    s.last_ws_idx = 0;
    s.shared = true;
    s.loading = false;
    s.empty = false;
    s.files = preset_files_for_folder("Q3 Campaign");
    s.instructions = buf512("Ground every answer in Q3 Campaign brief milestones, approved ad copy, and the $54,500 channel budget cap.");
    s.editing_instructions = false;
    s.instructions_ed = kui::LongEditor {
        id: key(base, "instructions-editor"),
        mode: kui::InputMode.Multi,
        placeholder: "Custom instructions for this folder…",
        ..
    };
    kui::long_set_text(s.instructions_ed, s.instructions);
    s.chat_ed = kui::Editor {
        id: key(base, "prompt-editor"),
        mode: kui::InputMode.InlineMulti,
        placeholder: "Ask anything in Q3 Campaign…",
        ..
    };
    s.sources = default_sources();
    s.threads = default_threads("Q3 Campaign");
    s.active_thread = 0;
    s.selected_file.resize(0);
    s.panel_mode = FolderPanelMode.None;
    s.last_panel_mode = FolderPanelMode.None;
    s.more_menu_open = false;
    s.share_menu_open = false;
    s.renaming = RenameTarget.None;
    s.rename_ed = kui::Editor {
        id: key(base, "rename-editor"),
        mode: kui::InputMode.Single,
        placeholder: "Rename",
        ..
    };
    s.upload_seq = 0;
    s.measured_width = 684.0;
    s.last_vp_w = 0.0;
    s.boot_at = kui_ui::now_secs();
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.events.resize(0);
}

fn new(id: const u8[:] = "folder") -> FolderScreen {
    var s = FolderScreen {};
    init_screen(s, id);
    s
}

fn standalone(s: FolderScreen, flag: bool) -> FolderScreen {
    var out = s;
    out.standalone = flag;
    out
}

fn with_standalone(s: FolderScreen, flag: bool) -> FolderScreen {
    standalone(s, flag)
}

fn folder(s: const FolderScreen&) -> const u8[:] {
    s.folder
}

fn workspace(s: const FolderScreen&) -> const u8[:] {
    s.workspace
}

fn is_loading(s: const FolderScreen&) -> bool {
    s.loading
}

fn is_empty(s: const FolderScreen&) -> bool {
    s.empty
}

fn with_folder(s: FolderScreen, name: const u8[:]) -> FolderScreen {
    var out = s;
    out.set_folder(name);
    out
}

fn set_folder(s: FolderScreen&, name: const u8[:]) {
    s.folder = buf80(name);
    s.files = preset_files_for_folder(name);
    s.threads = default_threads(name);
    s.active_thread = 0;
    s.selected_file.resize(0);
    s.upload_seq = 0;
    s.empty = false;
    s.more_menu_open = false;
    s.share_menu_open = false;
    s.renaming = RenameTarget.None;
    let is_prev = match s.panel_mode { FilePreview => true, _ => false };
    if is_prev {
        s.panel_mode = FolderPanelMode.None;
        s.shell.panel_open = false;
    }
    let nav_idx = folder_nav_idx(name);
    if nav_idx >= 0 {
        s.shell.active_nav = nav_idx;
    }
}

fn with_workspace(s: FolderScreen, ws: const u8[:]) -> FolderScreen {
    var out = s;
    out.workspace = buf48(ws);
    out.shell.workspace_idx = 0;
    out.shell.custom_workspace = "";
    out.last_ws_idx = 0;
    out
}

fn with_user(s: FolderScreen, name: const u8[:], email: const u8[:]) -> FolderScreen {
    var out = s;
    out.user_name = buf48(name);
    out.user_email = buf64(email);
    out
}

fn with_files(s: FolderScreen, files: const FolderFileItem[:]) -> FolderScreen {
    var out = s;
    out.files.resize(0);
    let n = min(files.len, MAX_FILES);
    for i in 0..n {
        out.files.push(files[i]);
    }
    out
}

fn with_instructions(s: FolderScreen, instr: const u8[:]) -> FolderScreen {
    var out = s;
    out.instructions = buf512(instr);
    kui::long_set_text(out.instructions_ed, out.instructions);
    out
}

fn with_loading(s: FolderScreen, loading: bool) -> FolderScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: FolderScreen, empty: bool) -> FolderScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_loading(s: FolderScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: FolderScreen&, empty: bool) {
    s.empty = empty;
}

fn shell(s: FolderScreen&) -> kui::AppShell& {
    s.shell
}

fn events(s: const FolderScreen&) -> const FolderEvent[:] {
    s.events
}

fn clear_events(s: FolderScreen&) {
    s.events.resize(0);
}

// --- Internal State Helpers ---

fn emit(s: FolderScreen&, ev: FolderEvent) {
    if s.events.len >= MAX_EVENTS {
        for i in 1..MAX_EVENTS {
            s.events[i - 1] = s.events[i];
        }
        s.events.resize(MAX_EVENTS - 1);
    }
    s.events.push(ev);
}

fn show_toast(s: FolderScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn find_file_idx(s: const FolderScreen&, fid: const u8[:]) -> i64 {
    if fid.len == 0 { return -1; }
    for i in 0..s.files.len {
        if s.files[i].id == fid { return i; }
    }
    -1
}

fn active_file_count(s: const FolderScreen&) -> i64 {
    if s.empty { return 0; }
    s.files.len
}

fn is_panel_none(m: const FolderPanelMode&) -> bool {
    match m { None => true, _ => false }
}

fn is_panel_workspace(m: const FolderPanelMode&) -> bool {
    match m { Workspace => true, _ => false }
}

fn is_panel_preview_of(m: const FolderPanelMode&, fid: const u8[:]) -> bool {
    match m {
        FilePreview fp => fp.id == fid,
        _ => false,
    }
}

fn is_renaming_none(r: const RenameTarget&) -> bool {
    match r { None => true, _ => false }
}

fn is_renaming_folder(r: const RenameTarget&) -> bool {
    match r { Folder => true, _ => false }
}

fn is_renaming_file(r: const RenameTarget&, fid: const u8[:]) -> bool {
    match r {
        File rf => rf.id == fid,
        _ => false,
    }
}

fn open_file_preview(s: FolderScreen&, fid: const u8[:], emit_open: bool) {
    let idx = s.find_file_idx(fid);
    if idx < 0 { return; }
    s.selected_file = buf48(fid);
    s.panel_mode = FolderPanelMode.FilePreview { id: buf48(fid) };
    s.last_panel_mode = s.panel_mode;
    s.shell.panel_open = true;
    if emit_open {
        s.emit(FolderEvent.OpenFile { name: s.files[idx].name });
    }
}

fn close_panel(s: FolderScreen&, ui: kui_ui::Ui&) {
    if !is_panel_none(s.panel_mode) {
        s.last_panel_mode = s.panel_mode;
    }
    s.panel_mode = FolderPanelMode.None;
    s.shell.panel_open = false;
    if ui.is_focused(s.chat_ed.id) || ui.is_focused(s.instructions_ed.id) {
        ui.clear_focus();
    }
}

fn open_workspace_chat(s: FolderScreen&, ui: kui_ui::Ui&, focus_prompt: bool = true) {
    s.panel_mode = FolderPanelMode.Workspace;
    s.last_panel_mode = FolderPanelMode.Workspace;
    s.shell.panel_open = true;
    if focus_prompt {
        ui.set_focus(s.chat_ed.id, false);
    }
    s.emit(FolderEvent.StartChat { text: buf256(s.folder) });
}

fn submit_prompt(s: FolderScreen&) {
    let sent, ok = append_prompt_to_thread(
        s.threads,
        s.active_thread,
        s.folder,
        s.active_file_count(),
        s.chat_ed.value,
    );
    if ok {
        kui::set_text(s.chat_ed, "");
        s.emit(FolderEvent.StartChat { text: sent });
    }
}

fn add_new_thread(s: FolderScreen&, ui: const kui_ui::Ui&) {
    if s.threads.len >= MAX_THREADS { return; }
    let idx = s.threads.len + 1;
    var th = FolderChatThread {
        id: buf32(str("thread-", idx)),
        title: buf80(str(s.folder, " #", idx)),
        updated: buf32(kui::tr(ui, "Just now", "刚刚")),
        ..
    };
    th.messages.push(chat_msg(
        false,
        str("Ready to work with ", s.active_file_count(), " files in ", s.folder, "."),
    ));
    s.threads.push(th);
    s.active_thread = s.threads.len - 1;
}

fn upload_file(s: FolderScreen&, ui: const kui_ui::Ui&) {
    if s.empty {
        s.files.resize(0);
        s.empty = false;
    }
    s.upload_seq += 1;
    let seq = s.upload_seq;
    let slot = (seq - 1) % 4;
    let base_name: const u8[:] = if slot == 0 {
        "Creative-Assets"
    } else if slot == 1 {
        "Partner-Tracker"
    } else if slot == 2 {
        "Messaging-FAQ"
    } else {
        "UTM-Matrix"
    };
    let kind = if slot == 0 {
        FolderFileKind.Pdf
    } else if slot == 2 {
        FolderFileKind.Document
    } else {
        FolderFileKind.Spreadsheet
    };
    let size_kb: i64 = if slot == 0 { 1420 } else if slot == 1 { 480 } else if slot == 2 { 310 } else { 260 };
    let name_buf = if seq <= 4 { buf80(base_name) } else { buf80(str(base_name, "-", seq)) };
    let id_buf = buf48(str("upload-", seq));
    let item = folder_file_new(id_buf, name_buf, kind, kui::tr(ui, "Just now", "刚刚"))
        .with_details(size_kb, s.user_name)
        .with_excerpt("Newly uploaded file indexed for project folder threads.");

    // Prepend at index 0 up to MAX_FILES (32)
    if s.files.len < MAX_FILES {
        s.files.push(item);
        var i = s.files.len - 1;
        while i > 0 {
            s.files[i] = s.files[i - 1];
            i -= 1;
        }
        s.files[0] = item;
    } else {
        var i = MAX_FILES - 1;
        while i > 0 {
            s.files[i] = s.files[i - 1];
            i -= 1;
        }
        s.files[0] = item;
    }
    s.selected_file = id_buf;
    s.emit(FolderEvent.UploadFile { name: name_buf });
    s.show_toast(str(kui::tr(ui, "Uploaded", "已上传"), " \"", name_buf, "\""));
}

fn start_rename(s: FolderScreen&, target: RenameTarget, current_name: const u8[:], ui: kui_ui::Ui&) {
    s.renaming = target;
    kui::set_text(s.rename_ed, current_name);
    s.rename_ed.select_all = true;
    ui.set_focus(s.rename_ed.id, false);
}

fn commit_rename(s: FolderScreen&, ui: kui_ui::Ui&) {
    if is_renaming_none(s.renaming) { return; }
    let target = s.renaming;
    s.renaming = RenameTarget.None;
    if ui.is_focused(s.rename_ed.id) {
        ui.clear_focus();
    }
    let next_slice = trim_slice(s.rename_ed.value);
    if next_slice.len == 0 { return; }
    let next_name = buf80(next_slice);
    match target {
        Folder => {
            s.folder = next_name;
            let nav_idx = folder_nav_idx(next_name);
            if nav_idx >= 0 { s.shell.active_nav = nav_idx; }
            s.emit(FolderEvent.RenameFolder { name: next_name });
            s.show_toast(str(kui::tr(ui, "Renamed folder to", "已重命名文件夹为"), " \"", next_name, "\""));
        },
        File rf => {
            let idx = s.find_file_idx(rf.id);
            if idx >= 0 {
                s.files[idx].name = next_name;
                s.emit(FolderEvent.RenameFile { id: rf.id, name: next_name });
                s.show_toast(str(kui::tr(ui, "Renamed to", "已重命名为"), " \"", next_name, "\""));
            }
        },
        None => {},
    }
}

fn delete_file(s: FolderScreen&, ui: kui_ui::Ui&, fid: const u8[:]) {
    let idx = s.find_file_idx(fid);
    if idx < 0 { return; }
    let deleted_id = s.files[idx].id;
    for i in (idx + 1)..s.files.len {
        s.files[i - 1] = s.files[i];
    }
    s.files.resize(s.files.len - 1);
    if s.selected_file == deleted_id {
        s.selected_file.resize(0);
    }
    if is_panel_preview_of(s.panel_mode, deleted_id) {
        s.close_panel(ui);
    }
    s.emit(FolderEvent.DeleteFile { id: deleted_id });
    s.show_toast(kui::tr(ui, "File removed from folder", "已从文件夹移除文件"));
}

fn step_selection(s: FolderScreen&, delta: i64) {
    if s.empty || s.files.len == 0 { return; }
    let cur_pos = s.find_file_idx(s.selected_file);
    let next_idx = if cur_pos >= 0 {
        ((cur_pos + delta) % s.files.len + s.files.len) % s.files.len
    } else if delta >= 0 {
        0
    } else {
        s.files.len - 1
    };
    let fid = s.files[next_idx].id;
    s.selected_file = fid;
    let is_prev = match s.panel_mode { FilePreview => true, _ => false };
    if is_prev {
        s.panel_mode = FolderPanelMode.FilePreview { id: fid };
        s.last_panel_mode = s.panel_mode;
    }
}

fn handle_shell_navigation(s: FolderScreen&, nav_label: const u8[:]) {
    if is_folders_nav_label(nav_label) {
        s.emit(FolderEvent.BackToFiles);
        s.emit(FolderEvent.Navigate { label: buf64(nav_label) });
        return;
    }
    let canon = canonical_folder_name(nav_label);
    if canon == "Q3 Campaign" || canon == "Brand assets" || canon == "Hiring" || canon == "Research" {
        s.set_folder(canon);
        s.emit(FolderEvent.Navigate { label: buf64(canon) });
        return;
    }
    s.emit(FolderEvent.Navigate { label: buf64(nav_label) });
}

// --- Frame Input Reconciliation ---

fn update(s: FolderScreen&, ui: kui_ui::Ui&, base: u64, shell_base: u64) -> bool {
    s.events.resize(0);

    // Ensure stable editor IDs bound to `base`
    let prompt_id = key(base, "prompt-editor");
    if s.chat_ed.id != prompt_id {
        s.chat_ed.id = prompt_id;
        s.chat_ed.mode = kui::InputMode.InlineMulti;
    }
    let instr_id = key(base, "instructions-editor");
    if s.instructions_ed.id != instr_id {
        s.instructions_ed.id = instr_id;
        s.instructions_ed.mode = kui::InputMode.Multi;
    }
    let ren_id = key(base, "rename-editor");
    if s.rename_ed.id != ren_id {
        s.rename_ed.id = ren_id;
        s.rename_ed.mode = kui::InputMode.Single;
    }

    // Track whether a shell overlay or editor already held focus before this frame's events
    let shell_overlay_open = s.shell.cmd_open || s.shell.ws_menu_open
        || s.shell.user_menu_open || s.shell.mobile_side_open;
    let editor_was_focused = ui.is_focused(s.rename_ed.id)
        || ui.is_focused(s.chat_ed.id)
        || ui.is_focused(s.instructions_ed.id)
        || ui.is_focused(s.shell.cmd_editor.id)
        || ui.is_focused(s.shell.url_editor.id);

    // Detect sidebar nav clicks upfront so folder changes render on the same frame
    var handled_nav_click = false;
    if !s.standalone {
        let nav_names: (const u8[:])[7] = [
            "New chat", "Folders", "Integrations",
            "Q3 Campaign", "Brand assets", "Hiring", "Research",
        ];
        for ni in 0..7 {
            if ui.was_clicked(kui_ui::eid_index(shell_base, 100 + ni)) {
                s.handle_shell_navigation(nav_names[ni]);
                handled_nav_click = true;
                break;
            }
        }
        // Inspector close button (`fold-panel`) inside AppShell::inspector_panel
        if ui.was_clicked(kui_ui::eid_child(shell_base, "fold-panel")) {
            s.close_panel(ui);
        }
    }

    // Click outside active rename editor commits rename (matches folder.rs:2611-2613)
    if !is_renaming_none(s.renaming) {
        let ren_b = ui.bounds_of(s.rename_ed.id);
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 && !in_bounds(ren_b, ev.x, ev.y) {
                s.commit_rename(ui);
                break;
            }
        }
    }

    // Process active editors first
    var esc_consumed = false;
    if !is_renaming_none(s.renaming) && ui.is_focused(s.rename_ed.id) {
        let r_ev = kui::edit_input(s.rename_ed, ui);
        if r_ev == kui::EditEvent.Submitted {
            s.commit_rename(ui);
        } else if r_ev == kui::EditEvent.Cancelled {
            s.renaming = RenameTarget.None;
            ui.clear_focus();
            esc_consumed = true;
        }
    }
    if is_panel_workspace(s.panel_mode) && ui.is_focused(s.chat_ed.id) {
        let c_ev = kui::edit_input(s.chat_ed, ui);
        if c_ev == kui::EditEvent.Submitted {
            s.submit_prompt();
        }
    }
    if is_panel_workspace(s.panel_mode) && s.editing_instructions && ui.is_focused(s.instructions_ed.id) {
        let i_ev = kui::long_edit_input(s.instructions_ed, ui, true);
        if i_ev == kui::EditEvent.Submitted {
            let trimmed = trim_slice(s.instructions_ed.value);
            if trimmed.len > 0 {
                s.instructions = buf512(trimmed);
                s.emit(FolderEvent.UpdateInstructions { text: s.instructions });
            }
            s.editing_instructions = false;
            ui.clear_focus();
        }
    }

    // Detect if Space/Return keyboard activation fired this frame on a file card
    var space_shortcut = false;
    var return_shortcut = false;
    if !shell_overlay_open && !editor_was_focused {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && !ev.meta && !ev.ctrl && !ev.alt {
                let k = ui.event_key_name(ev);
                if k == "Space" || k == " " || k == "space" {
                    space_shortcut = true;
                } else if k == "Return" || k == "Enter" || k == "enter" {
                    return_shortcut = true;
                }
            }
        }
    }

    // Clickable breadcrumb & Back button -> BackToFiles + Navigate("Files")
    if ui.was_clicked(key(base, "crumb-files")) || ui.was_clicked(key(base, "back-files")) {
        s.emit(FolderEvent.BackToFiles);
        s.emit(FolderEvent.Navigate { label: buf64("Files") });
    }

    // Popover triggers & outside-click scrims
    let more_btn_id = key(base, "folder-more-btn");
    let share_btn_id = key(base, "share-folder-btn");
    let more_scrim_id = key(base, "more-scrim");
    let share_scrim_id = key(base, "share-scrim");

    if ui.was_clicked(more_scrim_id) {
        s.more_menu_open = false;
        if in_bounds(ui.bounds_of(share_btn_id), ui.mouse_pos.x, ui.mouse_pos.y) {
            s.share_menu_open = true;
        }
    } else if ui.was_clicked(share_scrim_id) {
        s.share_menu_open = false;
        if in_bounds(ui.bounds_of(more_btn_id), ui.mouse_pos.x, ui.mouse_pos.y) {
            s.more_menu_open = true;
        }
    } else {
        if ui.was_clicked(more_btn_id) {
            s.more_menu_open = !s.more_menu_open;
            s.share_menu_open = false;
        }
        if ui.was_clicked(share_btn_id) {
            s.share_menu_open = !s.share_menu_open;
            s.more_menu_open = false;
        }
    }

    // Upload files button
    if ui.was_clicked(key(base, "upload-files-btn")) {
        s.more_menu_open = false;
        s.share_menu_open = false;
        s.upload_file(ui);
    }

    // More menu actions
    if s.more_menu_open {
        if ui.was_clicked(key(base, "menu-work-folder")) {
            s.more_menu_open = false;
            s.open_workspace_chat(ui, true);
        } else if ui.was_clicked(key(base, "menu-instructions")) {
            s.more_menu_open = false;
            s.editing_instructions = true;
            kui::long_set_text(s.instructions_ed, s.instructions);
            s.open_workspace_chat(ui, false);
            ui.set_focus(s.instructions_ed.id, false);
        } else if ui.was_clicked(key(base, "menu-rename-folder")) {
            s.more_menu_open = false;
            let cur_name = s.folder;
            s.start_rename(RenameTarget.Folder, cur_name, ui);
        } else if ui.was_clicked(key(base, "menu-toggle-empty")) {
            s.more_menu_open = false;
            if s.empty || s.files.len == 0 {
                s.empty = false;
                s.files = preset_files_for_folder(s.folder);
            } else {
                s.empty = true;
            }
        }
    }

    // Share popover actions
    if s.share_menu_open {
        if ui.was_clicked(share_ws_switch_eid(s.id_str)) {
            s.shared = !s.shared;
        }
        for si in 0..s.sources.len {
            if ui.was_clicked(share_src_switch_eid(s.id_str, si)) {
                s.sources[si].connected = !s.sources[si].connected;
            }
        }
        if ui.was_clicked(key(base, "copy-folder-link")) {
            s.share_menu_open = false;
            kui::clipboard_write(ui, str("https://app.acme.ai/folders/", s.folder));
            s.emit(FolderEvent.ShareFolder { name: s.folder });
            s.show_toast(kui::tr(ui, "Folder link copied", "已复制文件夹链接"));
        }
    }

    // Empty state CTA
    if ui.was_clicked(key(base, "empty-work-in-folder")) {
        s.open_workspace_chat(ui, true);
    }

    // File card clicks (skip when Space/Return keyboard shortcut activated a focused card)
    var card_clicked_by_return = false;
    if !s.loading && !s.empty {
        for fi in 0..s.files.len {
            let card_eid = key(base, str("file-card-", s.files[fi].id));
            if ui.was_clicked(card_eid) {
                if !space_shortcut {
                    let fid = s.files[fi].id;
                    s.open_file_preview(fid, true);
                    if return_shortcut { card_clicked_by_return = true; }
                }
                break;
            }
        }
    }

    // Inspector interactions
    if !is_panel_none(s.panel_mode) {
        if ui.was_clicked(key(base, "insp-tab-preview")) {
            let target_fid = if s.selected_file.len > 0 && s.find_file_idx(s.selected_file) >= 0 {
                s.selected_file
            } else if s.files.len > 0 {
                s.files[0].id
            } else {
                buf48("")
            };
            if target_fid.len > 0 {
                s.open_file_preview(target_fid, false);
            }
        } else if ui.was_clicked(key(base, "insp-tab-ws")) {
            s.open_workspace_chat(ui, true);
        }

        // File preview action buttons
        match s.panel_mode {
            FilePreview fp => {
                if ui.was_clicked(key(base, "ql-work-in-folder")) {
                    s.open_workspace_chat(ui, true);
                } else if ui.was_clicked(key(base, "ql-rn-file")) {
                    let idx = s.find_file_idx(fp.id);
                    if idx >= 0 {
                        let fname = s.files[idx].name;
                        s.start_rename(RenameTarget.File { id: fp.id }, fname, ui);
                    }
                } else if ui.was_clicked(key(base, "ql-del-file")) {
                    s.delete_file(ui, fp.id);
                }
            },
            Workspace => {
                if ui.was_clicked(key(base, "toggle-instr-edit")) {
                    if s.editing_instructions {
                        let trimmed = trim_slice(s.instructions_ed.value);
                        if trimmed.len > 0 {
                            s.instructions = buf512(trimmed);
                            s.emit(FolderEvent.UpdateInstructions { text: s.instructions });
                        }
                        s.editing_instructions = false;
                        if ui.is_focused(s.instructions_ed.id) { ui.clear_focus(); }
                    } else {
                        kui::long_set_text(s.instructions_ed, s.instructions);
                        s.editing_instructions = true;
                        ui.set_focus(s.instructions_ed.id, false);
                    }
                }
                for si in 0..s.sources.len {
                    if ui.was_clicked(key(base, str("src-chip-", si))) {
                        s.sources[si].connected = !s.sources[si].connected;
                    }
                }
                for ti in 0..s.threads.len {
                    if ui.was_clicked(key(base, str("fthread-", ti))) {
                        s.active_thread = ti;
                    }
                }
                if ui.was_clicked(key(base, "new-fthread")) {
                    s.add_new_thread(ui);
                }
                if ui.was_clicked(key(base, "send-folder-prompt")) {
                    s.submit_prompt();
                }
            },
            None => {},
        }
    }

    // Screen-level keyboard shortcuts (1:1 with folder.rs:941-1014)
    if !shell_overlay_open {
        for ev in ui.events {
            if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
            let k = ui.event_key_name(ev);
            if k == "Escape" || k == "escape" {
                if esc_consumed { continue; }
                if !is_renaming_none(s.renaming) {
                    s.renaming = RenameTarget.None;
                    if ui.is_focused(s.rename_ed.id) { ui.clear_focus(); }
                    esc_consumed = true;
                    continue;
                }
                if s.more_menu_open || s.share_menu_open {
                    s.more_menu_open = false;
                    s.share_menu_open = false;
                    esc_consumed = true;
                    continue;
                }
                if !is_panel_none(s.panel_mode) {
                    s.close_panel(ui);
                    esc_consumed = true;
                    continue;
                }
                continue;
            }
            if editor_was_focused || ev.meta || ev.ctrl || ev.alt {
                continue;
            }
            if k == "j" || k == "J" || k == "Down" || k == "Right" {
                s.step_selection(1);
            } else if k == "k" || k == "K" || k == "Up" || k == "Left" {
                s.step_selection(-1);
            } else if k == "Return" || k == "Enter" || k == "enter" {
                if !card_clicked_by_return && s.selected_file.len > 0 {
                    let fid = s.selected_file;
                    s.open_file_preview(fid, true);
                }
            } else if k == "Space" || k == " " || k == "space" {
                if s.selected_file.len > 0 && s.find_file_idx(s.selected_file) >= 0 {
                    let fid = s.selected_file;
                    if is_panel_preview_of(s.panel_mode, fid) {
                        s.close_panel(ui);
                    } else {
                        s.open_file_preview(fid, false);
                    }
                }
            } else if k == "Backspace" || k == "backspace" {
                s.emit(FolderEvent.BackToFiles);
                s.emit(FolderEvent.Navigate { label: buf64("Files") });
            } else if k == "c" || k == "C" {
                s.open_workspace_chat(ui, true);
            } else if k == "u" || k == "U" {
                s.upload_file(ui);
            } else if k == "r" || k == "R" {
                let idx = s.find_file_idx(s.selected_file);
                if idx >= 0 {
                    let fid = s.files[idx].id;
                    let fname = s.files[idx].name;
                    s.start_rename(RenameTarget.File { id: fid }, fname, ui);
                } else {
                    let cur_folder = s.folder;
                    s.start_rename(RenameTarget.Folder, cur_folder, ui);
                }
            }
        }
    }

    handled_nav_click
}

// --- Extracted UI Helpers (Compiler-Safe Loop Builders) ---

fn folder_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label_txt: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let h_px: f32 = if small { 28.0 } else { 32.0 };
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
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
        el = el.border_1().border_color(bc);
    }
    if has_icon {
        el = el.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    el.child(kui_ui::text_el(ui, label_txt).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn folder_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    size_px: f32,
    active: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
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

fn render_sheet_art_row(ui: kui_ui::Ui&, row_idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let cell_bg = if row_idx == 0 { p.ink.opacity(0.22) } else { p.ink.opacity(0.10) };
    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .gap(3.0)
        .child(kui_ui::div(ui).flex_1().h(2.0).rounded(1.0).bg(cell_bg))
        .child(kui_ui::div(ui).flex_1().h(2.0).rounded(1.0).bg(cell_bg))
        .child(kui_ui::div(ui).flex_1().h(2.0).rounded(1.0).bg(cell_bg))
}

fn render_doc_artwork(ui: kui_ui::Ui&, kind: FolderFileKind, p: kui::ProPalette) -> kui_ui::El {
    let tag_bg = tag_color(kind, p);
    var page = kui_ui::div(ui)
        .w(52.0)
        .pt(10.0)
        .px_pad(10.0)
        .pb(22.0)
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .flex_col()
        .gap(8.0);

    match kind {
        Pdf => {
            page = page
                .child(kui_ui::div(ui).w_full().h(14.0).rounded(2.0).bg(p.ink.opacity(0.07)))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(5.0)
                        .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                        .child(kui_ui::div(ui).w(26.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                        .child(kui_ui::div(ui).w(20.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11))),
                );
        },
        Image => {
            page = page
                .child(kui_ui::div(ui).w_full().h(14.0).rounded(2.0).bg(p.ink.opacity(0.07)))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(5.0)
                        .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                        .child(kui_ui::div(ui).w(26.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                        .child(kui_ui::div(ui).w(20.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11))),
                );
        },
        Spreadsheet => {
            var rows = kui_ui::div(ui).w_full().flex_col().gap(5.0);
            for r in 0..4 {
                rows = rows.child(render_sheet_art_row(ui, r, p));
            }
            page = page.child(rows);
        },
        _ => {
            page = page.child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(5.0)
                    .child(kui_ui::div(ui).w(20.0).h(2.5).rounded(1.0).bg(p.ink.opacity(0.18)))
                    .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                    .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                    .child(kui_ui::div(ui).w(26.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                    .child(kui_ui::div(ui).w(18.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11))),
            );
        },
    }

    kui_ui::div(ui)
        .relative()
        .w(52.0)
        .ml(8.0)
        .child(page)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(-8.0)
                .bottom(10.0)
                .px_pad(4.5)
                .py_pad(2.5)
                .rounded(3.0)
                .bg(tag_bg)
                .child(
                    kui_ui::text_el(ui, badge(kind))
                        .text_size(9.0)
                        .line_height(10.0)
                        .font_semibold()
                        .text_color(kui_ui::rgb(0xffffff))
                        .whitespace_nowrap(),
                ),
        )
}

fn render_file_card(
    s: const FolderScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    file: const FolderFileItem&,
    preview_h: f32,
    frame_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let card_eid = key(base, str("file-card-", file.id));
    let is_selected = s.selected_file == file.id || is_panel_preview_of(s.panel_mode, file.id);
    let is_renaming = is_renaming_file(s.renaming, file.id);
    let is_hovered = ui.is_hovered(card_eid);
    let border_c = if is_selected { p.focus } else if is_hovered { p.line_strong } else { p.line };

    let name_el = if is_renaming {
        kui_ui::div(ui)
            .mt(8.0)
            .h(22.0)
            .px_pad(4.0)
            .rounded(4.0)
            .bg(p.panel)
            .border_1()
            .border_color(p.focus)
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.rename_ed,
                "Rename",
                13.0,
                18.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ))
    } else {
        kui_ui::text_el(ui, file.name)
            .mt(8.0)
            .w_full()
            .min_w_0()
            .text_size(13.0)
            .line_height(20.0)
            .font_medium()
            .text_color(p.strong)
            .truncate()
    };

    let meta_txt = str(label(file.kind, ui), " · ", file.modified);

    kui_ui::div(ui)
        .id_u64(card_eid)
        .role(kgpui::Role.Button)
        .aria_label(file.name)
        .tab_index(0)
        .selected(is_selected)
        .flex_1()
        .min_w_0()
        .overflow_hidden()
        .flex_col()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(preview_h)
                .p(3.0)
                .rounded(12.0)
                .bg(frame_bg)
                .border_1()
                .border_color(border_c)
                .child(
                    kui_ui::div(ui)
                        .size_full()
                        .rounded(10.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line_soft)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_doc_artwork(ui, file.kind, p)),
                ),
        )
        .child(name_el)
        .child(
            kui_ui::text_el(ui, meta_txt)
                .w_full()
                .min_w_0()
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted)
                .truncate(),
        )
}

fn render_file_grid_row(
    s: const FolderScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    start_idx: i64,
    cols: i64,
    preview_h: f32,
    frame_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
    let end_idx = min(start_idx + cols, s.files.len);
    for fi in start_idx..end_idx {
        row = row.child(render_file_card(s, ui, base, s.files[fi], preview_h, frame_bg, p));
    }
    let count = end_idx - start_idx;
    if count < cols {
        for _ in count..cols {
            row = row.child(kui_ui::div(ui).flex_1().min_w_0());
        }
    }
    row
}

fn render_skel_card(
    ui: kui_ui::Ui&,
    idx: i64,
    preview_h: f32,
    frame_bg: kgpui::Hsla,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ph = phase + idx * 0.09;
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(preview_h)
                .p(3.0)
                .rounded(12.0)
                .bg(frame_bg)
                .border_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .size_full()
                        .rounded(10.0)
                        .bg(p.card)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_skeleton_bar_shimmer(ui, 52.0, 66.0, 6.0, ph)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .mt(8.0)
                .h(20.0)
                .flex_row()
                .items_center()
                .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 12.0, 4.0, ph)),
        )
        .child(
            kui_ui::div(ui)
                .h(16.0)
                .flex_row()
                .items_center()
                .child(kui::pro_skeleton_bar_shimmer(ui, 136.0, 10.0, 4.0, ph)),
        )
}

fn render_skel_grid_row(
    ui: kui_ui::Ui&,
    start_idx: i64,
    total: i64,
    cols: i64,
    preview_h: f32,
    frame_bg: kgpui::Hsla,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
    let end_idx = min(start_idx + cols, total);
    for idx in start_idx..end_idx {
        row = row.child(render_skel_card(ui, idx, preview_h, frame_bg, phase, p));
    }
    let count = end_idx - start_idx;
    if count < cols {
        for _ in count..cols {
            row = row.child(kui_ui::div(ui).flex_1().min_w_0());
        }
    }
    row
}

fn render_channel_row(ui: kui_ui::Ui&, ch: const u8[:], plan: const u8[:], act: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .h(28.0)
        .px_pad(8.0)
        .border_t_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, ch).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.ink))
        .child(kui_ui::text_el(ui, plan).w(64.0).flex_none().text_size(12.0).text_color(p.text))
        .child(kui_ui::text_el(ui, act).w(64.0).flex_none().text_size(12.0).text_color(p.text))
}

fn render_checklist_row(ui: kui_ui::Ui&, lbl: const u8[:], done: bool, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, if done { kui::ProIcon.Check } else { kui::ProIcon.Clock }, 12.0, if done { p.green } else { p.faint }))
        .child(kui_ui::text_el(ui, lbl).text_size(12.0).text_color(if done { p.muted } else { p.ink }))
}

fn render_source_chip(
    ui: kui_ui::Ui&,
    base: u64,
    si: i64,
    src: const FolderConnectedSource&,
    p: kui::ProPalette,
) -> kui_ui::El {
    let on = src.connected;
    kui_ui::div(ui)
        .id_u64(key(base, str("src-chip-", si)))
        .role(kgpui::Role.Button)
        .aria_label(src.app)
        .tab_index(0)
        .h(26.0)
        .pl(5.0)
        .pr(8.0)
        .rounded(7.0)
        .bg(if on { p.card } else { p.chip })
        .border_1()
        .border_color(if on { p.line_strong } else { p.line })
        .opacity(if on { 1.0 } else { 0.55 })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_app_tile(ui, src.app, 18.0))
        .child(kui_ui::text_el(ui, src.app).text_size(11.5).text_color(p.ink).whitespace_nowrap())
}

fn render_thread_tab(
    ui: kui_ui::Ui&,
    base: u64,
    ti: i64,
    th: const FolderChatThread&,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var tab = kui_ui::div(ui)
        .id_u64(key(base, str("fthread-", ti)))
        .role(kgpui::Role.Tab)
        .aria_label(th.title)
        .selected(active)
        .tab_index(0)
        .relative()
        .h(26.0)
        .px_pad(8.0)
        .max_w(150.0)
        .rounded(6.0)
        .bg(if active && !pill_ready { p.select } else if active { kgpui::transparent_black() } else { p.card })
        .border_1()
        .border_color(if active && !pill_ready { p.line_strong } else if active { kgpui::transparent_black() } else { p.line })
        .flex_row()
        .items_center()
        .cursor_pointer()
        .focus_ring(p.focus);
    if !active {
        tab = tab.hover_bg(p.hover);
    }
    var lbl = kui_ui::text_el(ui, th.title)
        .text_size(11.5)
        .text_color(if active { p.ink } else { p.muted })
        .truncate();
    if active { lbl = lbl.font_medium(); }
    tab.child(lbl)
}

fn render_msg_bubble(
    ui: kui_ui::Ui&,
    user_name: const u8[:],
    msg: const FolderChatMessage&,
    p: kui::ProPalette,
) -> kui_ui::El {
    let avatar = if msg.is_user {
        kui::pro_person_avatar(ui, user_name, 22.0)
    } else {
        kui::pro_agent_avatar(ui, "folder-assistant", 22.0)
    };
    kui_ui::div(ui)
        .w_full()
        .p(9.0)
        .rounded(9.0)
        .bg(if msg.is_user { p.chip } else { p.card })
        .border_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_start()
        .gap(8.0)
        .child(avatar)
        .child(
            kui_ui::text_el(ui, msg.text)
                .flex_1()
                .min_w_0()
                .text_size(12.5)
                .line_height(18.5)
                .text_color(p.ink),
        )
}

fn render_share_source_row(
    s: const FolderScreen&,
    ui: kui_ui::Ui&,
    si: i64,
    src: const FolderConnectedSource&,
    p: kui::ProPalette,
) -> kui_ui::El {
    let sw_id_s = str(s.id_str, "-share-src-sw-", si);
    let sw_eid = kui_ui::eid_hash(sw_id_s);
    let sw_in = if ui.was_clicked(sw_eid) { !src.connected } else { src.connected };
    let sw_el, _ = kui::pro_switch_aria(ui, sw_id_s, sw_in, src.app, 34.0, 20.0, false);

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(kui::pro_app_tile(ui, src.app, 20.0))
                .child(
                    kui_ui::text_el(ui, str(src.app, " · ", src.scope))
                        .flex_1()
                        .min_w_0()
                        .text_size(12.5)
                        .text_color(p.ink)
                        .truncate(),
                ),
        )
        .child(sw_el)
}

// --- Inspector Renderer (FilePreview & Workspace) ---

fn render_inspector_body(
    s: const FolderScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mode: const FolderPanelMode&,
    p: kui::ProPalette,
) -> kui_ui::El, u8[..80], kui::ProIcon, bool {
    let is_ws = is_panel_workspace(mode);

    // Inspector mode switcher with sliding pro_pill_indicator
    let mode_strip_id = key(base, "insp-mode-strip");
    let tab_prev_id = key(base, "insp-tab-preview");
    let tab_ws_id = key(base, "insp-tab-ws");
    let active_mode_id = if is_ws { tab_ws_id } else { tab_prev_id };
    let mode_pill_ready = ui.bounds_of(mode_strip_id).size.width >= 1.0
        && ui.bounds_of(active_mode_id).size.height >= 1.0;

    var tab_prev = kui_ui::div(ui)
        .id_u64(tab_prev_id)
        .role(kgpui::Role.Tab)
        .aria_label(kui::tr(ui, "Preview", "文件预览"))
        .selected(!is_ws)
        .tab_index(0)
        .relative()
        .h(26.0)
        .px_pad(9.0)
        .rounded(6.0)
        .bg(if !is_ws && !mode_pill_ready { p.select } else { kgpui::transparent_black() })
        .border_1()
        .border_color(if !is_ws && !mode_pill_ready { p.line_strong } else if !is_ws { kgpui::transparent_black() } else { p.line })
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.Eye, 12.0, if !is_ws { p.ink } else { p.muted }));
    if is_ws { tab_prev = tab_prev.hover_bg(p.hover); }
    var prev_lbl = kui_ui::text_el(ui, kui::tr(ui, "Preview", "文件预览"))
        .text_size(12.0)
        .text_color(if !is_ws { p.ink } else { p.muted })
        .whitespace_nowrap();
    if !is_ws { prev_lbl = prev_lbl.font_medium(); }
    tab_prev = tab_prev.child(prev_lbl);

    var tab_ws = kui_ui::div(ui)
        .id_u64(tab_ws_id)
        .role(kgpui::Role.Tab)
        .aria_label(kui::tr(ui, "Folder assistant", "文件夹助手"))
        .selected(is_ws)
        .tab_index(0)
        .relative()
        .h(26.0)
        .px_pad(9.0)
        .rounded(6.0)
        .bg(if is_ws && !mode_pill_ready { p.select } else { kgpui::transparent_black() })
        .border_1()
        .border_color(if is_ws && !mode_pill_ready { p.line_strong } else if is_ws { kgpui::transparent_black() } else { p.line })
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.0, if is_ws { p.ink } else { p.muted }));
    if !is_ws { tab_ws = tab_ws.hover_bg(p.hover); }
    var ws_lbl = kui_ui::text_el(ui, kui::tr(ui, "Folder assistant", "文件夹助手"))
        .text_size(12.0)
        .text_color(if is_ws { p.ink } else { p.muted })
        .whitespace_nowrap();
    if is_ws { ws_lbl = ws_lbl.font_medium(); }
    tab_ws = tab_ws.child(ws_lbl);

    let mode_bar = kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .pt(4.0)
        .pb(8.0)
        .border_b_1()
        .border_color(p.line_soft)
        .child(
            kui_ui::div(ui)
                .id_u64(mode_strip_id)
                .relative()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_pill_indicator(ui, mode_strip_id, active_mode_id, 6.0, p.select, p.line_strong, false))
                .child(tab_prev)
                .child(tab_ws),
        );

    match mode {
        FilePreview fp => {
            let fidx = s.find_file_idx(fp.id);
            if fidx < 0 {
                return kui_ui::div(ui), buf80(""), kui::ProIcon.PageDoc, false;
            }
            let file = s.files[fidx];
            var total_kb: i64 = 0;
            for i in 0..s.files.len { total_kb += s.files[i].size_kb; }
            let denom = max(1, total_kb);
            let file_share = max(0.05, min(1.0, (file.size_kb * 1.0 / denom) as f32));

            let artifact = if file.kind == FolderFileKind.Spreadsheet {
                kui_ui::div(ui)
                    .w_full()
                    .rounded(9.0)
                    .border_1()
                    .border_color(p.line)
                    .overflow_hidden()
                    .flex_col()
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .h(26.0)
                            .px_pad(8.0)
                            .bg(p.chip)
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, "Channel").flex_1().min_w_0().text_size(11.0).font_medium().text_color(p.muted))
                            .child(kui_ui::text_el(ui, "Planned").w(64.0).flex_none().text_size(11.0).font_medium().text_color(p.muted))
                            .child(kui_ui::text_el(ui, "Actual").w(64.0).flex_none().text_size(11.0).font_medium().text_color(p.muted)),
                    )
                    .child(render_channel_row(ui, "Launch video", "$18,000", "$17,400", p))
                    .child(render_channel_row(ui, "Partner co-mktg", "$24,500", "$24,500", p))
                    .child(render_channel_row(ui, "Benchmarks", "$12,000", "$11,250", p))
                    .child(render_channel_row(ui, "Total", "$54,500", "$53,150", p))
            } else {
                kui_ui::div(ui)
                    .w_full()
                    .p(12.0)
                    .rounded(9.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, file.excerpt).text_size(12.5).line_height(19.0).text_color(p.text))
                    .child(
                        kui_ui::div(ui)
                            .pt(6.0)
                            .border_t_1()
                            .border_color(p.line_soft)
                            .flex_col()
                            .gap(5.0)
                            .child(render_checklist_row(ui, kui::tr(ui, "Approved messaging & positioning", "已审定核心传播口径"), true, p))
                            .child(render_checklist_row(ui, kui::tr(ui, "Partner quote sign-off", "合作方引言确认"), true, p))
                            .child(render_checklist_row(ui, kui::tr(ui, "Final Thursday 09:00 UTC publish", "周四 09:00 UTC 正式发布"), false, p)),
                    )
            };

            let sz_str = format_size_kb(file.size_kb);
            let preview_body = kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .flex_col()
                .gap(14.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(132.0)
                        .rounded(10.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_doc_artwork(ui, file.kind, p)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, file.name).text_size(14.0).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::text_el(ui, str(label(file.kind, ui), " · ", sz_str, " · ", file.modified))
                                .text_size(12.0)
                                .text_color(p.muted),
                        ),
                )
                .child(artifact)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .rounded(10.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .p(10.0)
                        .flex_col()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Owner", "所有者")).text_size(12.0).text_color(p.muted))
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(6.0)
                                        .child(kui::pro_person_avatar(ui, file.owner, 18.0))
                                        .child(kui_ui::text_el(ui, file.owner).text_size(12.0).text_color(p.ink)),
                                ),
                        )
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Folder", "所属文件夹")).text_size(12.0).text_color(p.muted))
                                .child(kui_ui::text_el(ui, s.folder).text_size(12.0).text_color(p.ink)),
                        )
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_col()
                                .gap(5.0)
                                .child(
                                    kui_ui::div(ui)
                                        .w_full()
                                        .flex_row()
                                        .items_center()
                                        .justify_between()
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Folder size share", "文件夹容量占比")).text_size(12.0).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, sz_str).text_size(12.0).text_color(p.ink)),
                                )
                                .child(kui::pro_spring_bar_keyed(
                                    ui,
                                    key(base, str("fshare-", file.id)),
                                    file_share,
                                    tag_color(file.kind, p),
                                    p.chip,
                                    4.0,
                                    2.0,
                                )),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(6.0)
                        .child(folder_btn(
                            ui,
                            key(base, "ql-work-in-folder"),
                            kui::tr(ui, "Work in folder", "在文件夹中协作"),
                            true,
                            kui::ProIcon.NewChat,
                            kui::ProBtnStyle.Primary,
                            true,
                        ))
                        .child(folder_btn(
                            ui,
                            key(base, "ql-rn-file"),
                            kui::tr(ui, "Rename", "重命名"),
                            false,
                            kui::ProIcon.PageDoc,
                            kui::ProBtnStyle.Secondary,
                            true,
                        ))
                        .child(folder_btn(
                            ui,
                            key(base, "ql-del-file"),
                            kui::tr(ui, "Delete", "删除"),
                            true,
                            kui::ProIcon.Trash,
                            kui::ProBtnStyle.Danger,
                            true,
                        )),
                );

            let vtx_key = kui_ui::eid_child(kui_ui::eid_hash("preview"), file.id) as i64;
            let content = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(mode_bar)
                .child(kui::pro_view_transition(ui, key(base, "folder-insp-vtx"), vtx_key, preview_body));
            return content, file.name, kui::ProIcon.PageDoc, true;
        },
        Workspace => {
            let file_count = s.active_file_count();

            // Project instructions card with Edit/Save toggle & pro_fold LongEditor
            let instr_amt = kui::pro_phase(ui, key(base, "instr-edit-phase"), s.editing_instructions, 0.22, 0.16);
            var instr_card = kui_ui::div(ui)
                .w_full()
                .p(10.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Note, 13.0, p.muted))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Project instructions", "项目专属指令")).text_size(11.5).font_medium().text_color(p.ink)),
                        )
                        .child(folder_btn(
                            ui,
                            key(base, "toggle-instr-edit"),
                            if s.editing_instructions { kui::tr(ui, "Save", "保存") } else { kui::tr(ui, "Edit", "编辑") },
                            false,
                            kui::ProIcon.Note,
                            kui::ProBtnStyle.Ghost,
                            true,
                        )),
                );
            if !s.editing_instructions {
                instr_card = instr_card.child(
                    kui_ui::text_el(ui, s.instructions)
                        .text_size(12.0)
                        .line_height(18.0)
                        .text_color(p.muted),
                );
            }
            if s.editing_instructions || instr_amt > 0.001 {
                let instr_ph = kui::tr(ui, "Custom instructions for this folder…", "此文件夹的专属指令…");
                let ed_box = kui_ui::div(ui)
                    .w_full()
                    .h(68.0)
                    .p(8.0)
                    .rounded(7.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.focus)
                    .child(kui::long_input_multi(
                        ui,
                        s.instructions_ed,
                        instr_ph,
                        12.5,
                        17.5,
                        50.0,
                        52.0,
                        p.ink,
                        p.faint,
                        p.accent_soft,
                    ));
                instr_card = instr_card.child(kui::pro_fold(
                    ui,
                    key(base, "instr-edit-fold"),
                    instr_amt,
                    72.0,
                    ed_box,
                ));
            }

            // Connected knowledge sources row
            var sources_row = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .h(26.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .bg(p.chip)
                        .border_1()
                        .border_color(p.line)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Folder, 12.0, p.blue))
                        .child(
                            kui_ui::text_el(ui, str(file_count, " ", kui::tr(ui, "folder files", "个文件夹文档")))
                                .text_size(11.5)
                                .text_color(p.ink)
                                .whitespace_nowrap(),
                        ),
                );
            for si in 0..s.sources.len {
                sources_row = sources_row.child(render_source_chip(ui, base, si, s.sources[si], p));
            }

            // Threads switcher with sliding pro_pill_indicator + `+` button
            let th_strip_id = key(base, "fthread-strip");
            let active_th_id = key(base, str("fthread-", s.active_thread));
            let th_pill_ready = s.threads.len > 0
                && ui.bounds_of(th_strip_id).size.width >= 1.0
                && ui.bounds_of(active_th_id).size.height >= 1.0;

            var thread_tabs = kui_ui::div(ui)
                .id_u64(th_strip_id)
                .relative()
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(5.0);
            if s.threads.len > 0 {
                thread_tabs = thread_tabs.child(kui::pro_pill_indicator(
                    ui,
                    th_strip_id,
                    active_th_id,
                    6.0,
                    p.select,
                    p.line_strong,
                    false,
                ));
            }
            for ti in 0..s.threads.len {
                thread_tabs = thread_tabs.child(render_thread_tab(
                    ui,
                    base,
                    ti,
                    s.threads[ti],
                    ti == s.active_thread,
                    th_pill_ready,
                    p,
                ));
            }
            thread_tabs = thread_tabs.child(folder_icon_btn(
                ui,
                key(base, "new-fthread"),
                kui::tr(ui, "New folder thread", "新建文件夹对话"),
                kui::ProIcon.Plus,
                26.0,
                false,
            ));

            // Thread messages wrapped in pro_view_transition
            var msg_col = kui_ui::div(ui).w_full().flex_col().gap(8.0);
            if s.active_thread >= 0 && s.active_thread < s.threads.len {
                let th = s.threads[s.active_thread];
                for mi in 0..th.messages.len {
                    msg_col = msg_col.child(render_msg_bubble(ui, s.user_name, th.messages[mi], p));
                }
            }
            let th_vtx_key = (kui_ui::eid_hash(s.folder) as i64) * 16 + s.active_thread;
            let msg_vtx = kui::pro_view_transition(ui, key(base, "thread-msg-vtx"), th_vtx_key, msg_col);

            // Real persistent InlineMulti composer
            let chat_focused = ui.is_focused(s.chat_ed.id);
            let chat_ph = str(kui::tr(ui, "Ask anything in ", "在此文件夹提问："), s.folder, "…");
            let composer = kui_ui::div(ui)
                .w_full()
                .p(8.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(if chat_focused { p.focus } else { p.line_strong })
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .child(kui::input_multi(
                            ui,
                            s.chat_ed,
                            chat_ph,
                            13.0,
                            18.0,
                            22.0,
                            72.0,
                            p.ink,
                            p.faint,
                            p.accent_soft,
                        )),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "send-folder-prompt"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Send prompt", "发送提问"))
                        .tab_index(0)
                        .size(26.0)
                        .flex_none()
                        .rounded_full()
                        .bg(p.primary)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 13.0, p.on_primary)),
                );

            let ws_inner = kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .flex_col()
                .gap(12.0)
                .child(instr_card)
                .child(sources_row)
                .child(thread_tabs)
                .child(msg_vtx)
                .child(composer);

            let ws_vtx_key = kui_ui::eid_child(kui_ui::eid_hash("ws"), s.folder) as i64;
            let ws_body = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(mode_bar)
                .child(kui::pro_view_transition(ui, key(base, "folder-insp-vtx"), ws_vtx_key, ws_inner));
            return ws_body, s.folder, kui::ProIcon.ProjectFolder, true;
        },
        None => {
            return kui_ui::div(ui), buf80(""), kui::ProIcon.ProjectFolder, false;
        },
    }
}

// --- Floating More & Share Popover Builders ---

fn render_more_popover(
    s: const FolderScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    pad_x: f32,
    amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_empty_now = s.empty || s.files.len == 0;
    let pop_w: f32 = 208.0;
    let page_b = ui.bounds_of(key(base, "folder-page-root"));
    let trig_b = ui.bounds_of(key(base, "folder-more-btn"));

    var pop_top: f32 = 128.0 - 4.0 * (1.0 - amt);
    var pop_left: f32 = max(8.0, page_w - pop_w - pad_x);
    if trig_b.size.width > 1.0 && page_b.size.width > 1.0 {
        pop_top = (trig_b.origin.y - page_b.origin.y) + trig_b.size.height + 4.0 - 4.0 * (1.0 - amt);
        let raw_left = (trig_b.origin.x + trig_b.size.width - page_b.origin.x) - pop_w;
        pop_left = min(max(8.0, raw_left), max(8.0, page_w - pop_w - 8.0));
    }

    var menu = kui_ui::div(ui)
        .role(kgpui::Role.Menu)
        .absolute()
        .top(pop_top)
        .left(pop_left)
        .w(pop_w)
        .p(4.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .opacity(amt)
        .flex_col()
        .gap(1.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "menu-work-folder"))
                .role(kgpui::Role.MenuItem)
                .aria_label(kui::tr(ui, "Work in folder", "在文件夹中协作"))
                .tab_index(0)
                .w_full()
                .h(32.0)
                .px_pad(10.0)
                .rounded(8.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(9.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::pro_icon(ui, kui::ProIcon.NewChat, 15.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Work in folder", "在文件夹中协作")).text_size(13.0).text_color(p.text)),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "menu-instructions"))
                .role(kgpui::Role.MenuItem)
                .aria_label(kui::tr(ui, "Project instructions", "项目专属指令"))
                .tab_index(0)
                .w_full()
                .h(32.0)
                .px_pad(10.0)
                .rounded(8.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(9.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::pro_icon(ui, kui::ProIcon.Note, 15.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Project instructions", "项目专属指令")).text_size(13.0).text_color(p.text)),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "menu-rename-folder"))
                .role(kgpui::Role.MenuItem)
                .aria_label(kui::tr(ui, "Rename folder", "重命名文件夹"))
                .tab_index(0)
                .w_full()
                .h(32.0)
                .px_pad(10.0)
                .rounded(8.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(9.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 15.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Rename folder", "重命名文件夹")).text_size(13.0).text_color(p.text)),
        )
        .child(kui_ui::div(ui).h(1.0).mt(3.0).mb(3.0).ml(6.0).mr(6.0).bg(p.line))
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "menu-toggle-empty"))
                .role(kgpui::Role.MenuItem)
                .aria_label(if is_empty_now { kui::tr(ui, "Restore sample files", "恢复示例文件") } else { kui::tr(ui, "Clear folder files", "清空文件夹") })
                .tab_index(0)
                .w_full()
                .h(32.0)
                .px_pad(10.0)
                .rounded(8.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(9.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::pro_icon(
                    ui,
                    if is_empty_now { kui::ProIcon.Refresh } else { kui::ProIcon.Trash },
                    15.0,
                    if is_empty_now { p.muted } else { p.red },
                ))
                .child(
                    kui_ui::text_el(
                        ui,
                        if is_empty_now { kui::tr(ui, "Restore sample files", "恢复示例文件") } else { kui::tr(ui, "Clear folder files", "清空文件夹") },
                    )
                    .text_size(13.0)
                    .text_color(if is_empty_now { p.ink } else { p.red }),
                ),
        );

    if s.more_menu_open {
        menu = menu.id_u64(key(base, "folder-more-menu"));
    }

    var scrim = kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(24)
        .inset_0()
        .child(menu);
    if s.more_menu_open {
        scrim = scrim.id_u64(key(base, "more-scrim"));
    }
    scrim
}

fn render_share_popover(
    s: const FolderScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    pad_x: f32,
    amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let pop_w: f32 = 268.0;
    let page_b = ui.bounds_of(key(base, "folder-page-root"));
    let trig_b = ui.bounds_of(key(base, "share-folder-btn"));

    var pop_top: f32 = 128.0 - 4.0 * (1.0 - amt);
    var pop_left: f32 = max(8.0, page_w - pop_w - pad_x);
    if trig_b.size.width > 1.0 && page_b.size.width > 1.0 {
        pop_top = (trig_b.origin.y - page_b.origin.y) + trig_b.size.height + 4.0 - 4.0 * (1.0 - amt);
        let raw_left = (trig_b.origin.x + trig_b.size.width - page_b.origin.x) - pop_w;
        pop_left = min(max(8.0, raw_left), max(8.0, page_w - pop_w - 8.0));
    }

    // Monochrome switch without duplicate visible label (use_blue: false)
    let ws_sw_str = str(s.id_str, "-share-ws-switch");
    let ws_sw_eid = kui_ui::eid_hash(ws_sw_str);
    let ws_sw_in = if ui.was_clicked(ws_sw_eid) { !s.shared } else { s.shared };
    let sw_ws, _ = kui::pro_switch_aria(
        ui,
        ws_sw_str,
        ws_sw_in,
        kui::tr(ui, "Share with workspace", "与工作区共享"),
        34.0,
        20.0,
        false,
    );

    var src_col = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "CONNECTED SOURCES", "已连接数据源"))
                .text_size(11.0)
                .font_medium()
                .text_color(p.faint),
        );
    for si in 0..s.sources.len {
        src_col = src_col.child(render_share_source_row(s, ui, si, s.sources[si], p));
    }

    var pop = kui_ui::div(ui)
        .role(kgpui::Role.Dialog)
        .absolute()
        .top(pop_top)
        .left(pop_left)
        .w(pop_w)
        .p(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .opacity(amt)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, str(kui::tr(ui, "Share with ", "共享给 "), s.workspace))
                                .text_size(13.0)
                                .font_medium()
                                .text_color(p.ink),
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Members can view & chat with files", "工作区成员可查看并引用文件"))
                                .text_size(11.5)
                                .text_color(p.muted),
                        ),
                )
                .child(sw_ws),
        )
        .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
        .child(src_col)
        .child(
            kui_ui::div(ui).flex_row().child(folder_btn(
                ui,
                key(base, "copy-folder-link"),
                kui::tr(ui, "Copy folder link", "复制文件夹链接"),
                true,
                kui::ProIcon.Link,
                kui::ProBtnStyle.Secondary,
                true,
            )),
        );

    if s.share_menu_open {
        pop = pop.id_u64(key(base, "share-popover"));
    }

    var scrim = kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(24)
        .inset_0()
        .child(pop);
    if s.share_menu_open {
        scrim = scrim.id_u64(key(base, "share-scrim"));
    }
    scrim
}

// --- Inner Folder Page Renderer ---

fn render_page(s: FolderScreen&, ui: kui_ui::Ui&, base: u64, main_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion() || ui.reduced_motion;

    let phase: f32 = if s.loading && !reduced {
        ui.request_animation_frame();
        let elapsed = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
        let cyc = elapsed * 0.75;
        cyc - floor(cyc as f64) as f32
    } else {
        0.25
    };

    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };

    // Top sticky breadcrumb bar (.ui-as-crumbs)
    let crumbs_pl: f32 = if main_w < 460.0 { 50.0 } else { 20.0 };
    let crumb_files_id = key(base, "crumb-files");
    let crumb_hov = ui.is_hovered(crumb_files_id);
    let crumbs = kui_ui::div(ui)
        .id_u64(key(base, "folder-crumbs"))
        .w_full()
        .h(48.0)
        .flex_none()
        .pl(crumbs_pl)
        .pr(16.0)
        .bg(p.panel)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(crumb_files_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Files", "文件"))
                .tab_index(0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Files", "文件"))
                        .text_size(13.0)
                        .text_color(if crumb_hov { p.ink } else { p.muted })
                        .whitespace_nowrap(),
                ),
        )
        .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
        .child(
            kui_ui::text_el(ui, s.folder)
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink),
        );

    // Back button (.ui-as-back)
    let back_id = key(base, "back-files");
    let back_hov = ui.is_hovered(back_id);
    let back_btn = kui_ui::div(ui)
        .id_u64(back_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Files", "文件"))
        .tab_index(0)
        .w(64.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_svg(ui, BACK_ARROW_SVG, 14.0, 24.0, if back_hov { p.ink } else { p.muted }))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Files", "文件"))
                .text_size(13.0)
                .text_color(if back_hov { p.ink } else { p.muted })
                .whitespace_nowrap(),
        );

    // Folder header title (or inline rename Editor)
    let title_el = if is_renaming_folder(s.renaming) {
        kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .max_w(340.0)
            .h(32.0)
            .px_pad(8.0)
            .rounded(6.0)
            .bg(p.card)
            .border_1()
            .border_color(p.focus)
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.rename_ed,
                "Rename",
                18.0,
                26.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ))
    } else {
        kui_ui::text_el(ui, s.folder)
            .flex_1()
            .min_w_0()
            .text_size(if main_w < 600.0 { 20.0 } else { 24.0 })
            .line_height(if main_w < 600.0 { 26.0 } else { 32.0 })
            .font_medium()
            .text_color(p.strong)
            .truncate()
    };

    let more_btn = folder_icon_btn(
        ui,
        key(base, "folder-more-btn"),
        kui::tr(ui, "More", "更多操作"),
        kui::ProIcon.MoreHorizontal,
        28.0,
        s.more_menu_open,
    );
    let share_btn = folder_btn(
        ui,
        key(base, "share-folder-btn"),
        kui::tr(ui, "Share", "共享"),
        true,
        kui::ProIcon.Users,
        kui::ProBtnStyle.Secondary,
        true,
    );
    let upload_btn = folder_btn(
        ui,
        key(base, "upload-files-btn"),
        kui::tr(ui, "Upload files", "上传文件"),
        true,
        kui::ProIcon.Upload,
        kui::ProBtnStyle.Primary,
        true,
    );

    let folder_head = kui_ui::div(ui)
        .w_full()
        .mt(if main_w < 600.0 { 18.0 } else { 22.0 })
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(12.0)
        .child(kui::pro_svg(ui, FOLDER_MARK_SVG, 26.0, 67.0, kui_ui::rgb(0xffffff)))
        .child(title_el)
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(more_btn)
                .child(share_btn)
                .child(upload_btn),
        );

    // Responsive grid breakpoints (1:1 with folder.rs:2476-2483, 2583-2591)
    let cols: i64 = if main_w < 460.0 { 1 } else if main_w < 580.0 { 2 } else { 4 };
    let preview_h: f32 = if main_w < 600.0 { 128.0 } else { 148.0 };
    let pad_x: f32 = if main_w < 600.0 { 16.0 } else if main_w < 840.0 { 20.0 } else { 32.0 };
    let pad_top: f32 = if main_w < 900.0 { 8.0 } else { 12.0 };
    let pad_bot: f32 = if main_w < 600.0 { 40.0 } else { 56.0 };

    let is_empty_now = s.empty || s.files.len == 0;
    var content_body = kui_ui::div(ui);
    if s.loading {
        var skel_grid = kui_ui::div(ui).w_full().mt(20.0).flex_col().gap(16.0);
        var start_i: i64 = 0;
        while start_i < 5 {
            skel_grid = skel_grid.child(render_skel_grid_row(ui, start_i, 5, cols, preview_h, frame_bg, phase, p));
            start_i += cols;
        }
        content_body = skel_grid;
    } else if is_empty_now {
        content_body = kui_ui::div(ui)
            .w_full()
            .mt(20.0)
            .rounded(12.0)
            .border_1()
            .border_color(p.line)
            .bg(p.card.opacity(0.5))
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
                    .child(kui::pro_icon(ui, kui::ProIcon.Folder, 20.0, p.muted)),
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "No files yet", "暂无文件")).text_size(14.0).font_medium().text_color(p.ink))
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(ui, "Upload documents or spreadsheets, or start a chat scoped to this folder.", "上传文档或表格，或在此文件夹内发起对话。"),
                )
                .max_w(360.0)
                .text_size(13.0)
                .text_color(p.muted)
                .text_center(),
            )
            .child(
                kui_ui::div(ui).mt(4.0).child(folder_btn(
                    ui,
                    key(base, "empty-work-in-folder"),
                    kui::tr(ui, "Work in folder", "在文件夹中协作"),
                    true,
                    kui::ProIcon.NewChat,
                    kui::ProBtnStyle.Secondary,
                    true,
                )),
            );
    } else {
        var grid = kui_ui::div(ui).w_full().mt(20.0).flex_col().gap(16.0);
        var row_start: i64 = 0;
        while row_start < s.files.len {
            grid = grid.child(render_file_grid_row(s, ui, base, row_start, cols, preview_h, frame_bg, p));
            row_start += cols;
        }
        content_body = grid;
    }

    let files_vtx_key = (kui_ui::eid_hash(s.folder) as i64) * 4
        + (if s.loading { 2 } else { 0 })
        + (if is_empty_now { 1 } else { 0 });
    let files_vtx = kui::pro_view_transition(ui, key(base, "folder-files-vtx"), files_vtx_key, content_body);

    var page = kui_ui::div(ui)
        .id_u64(key(base, "folder-page-root"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(crumbs)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "folder-scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .pt(pad_top)
                .px_pad(pad_x)
                .pb(pad_bot)
                .flex_col()
                .child(back_btn)
                .child(folder_head)
                .child(files_vtx),
        );

    // Floating More popover (pro_phase presence + click-outside scrim)
    let more_amt = kui::pro_phase(ui, key(base, "more-menu-pres"), s.more_menu_open, 0.18, 0.12);
    if s.more_menu_open || more_amt > 0.001 {
        page = page.child(render_more_popover(s, ui, base, main_w, pad_x, more_amt, p));
    }

    // Floating Share popover (pro_phase presence + click-outside scrim)
    let share_amt = kui::pro_phase(ui, key(base, "share-menu-pres"), s.share_menu_open, 0.18, 0.12);
    if s.share_menu_open || share_amt > 0.001 {
        page = page.child(render_share_popover(s, ui, base, main_w, pad_x, share_amt, p));
    }

    // Bottom-right timed toast overlay (auto-dismisses at 2.60s)
    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "folder-toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Chat Preset + Resizable Inspector + Standalone Mode) ---

fn render(s: FolderScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    let handled_nav_click = s.update(ui, base, shell_base);

    // Synchronize panel open state with AppShell (keep has_work_area = false so no reopen icon appears when closed)
    s.shell.has_work_area = false;
    s.shell.panel_open = !is_panel_none(s.panel_mode);

    let side_w: f32 = if s.standalone { 0.0 } else { s.shell.page_sidebar_width(ui, shell_base) };
    let insp_w: f32 = if s.standalone { 0.0 } else { s.shell.page_panel_width(ui, shell_base) };

    let fallback_w: f32 = if s.standalone {
        ui.viewport_w
    } else {
        let inset: f32 = if side_w == 0.0 { 18.0 } else if insp_w > 1.0 && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
        max(1.0, ui.viewport_w - side_w - insp_w - inset)
    };
    let measured = ui.bounds_of(key(base, "folder-page-root")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    let main_w = if measured > 10.0 && !vp_changed && abs(measured - fallback_w) < 40.0 {
        measured
    } else {
        fallback_w
    };
    s.measured_width = main_w;

    let page = s.render_page(ui, base, main_w);
    if s.standalone {
        return page;
    }

    // Render right-hand inspector via AppShell::inspector_panel when open or sliding closed on >=860px
    var panel_idx: i32 = -1;
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let active_mode = if !is_panel_none(s.panel_mode) { s.panel_mode } else { s.last_panel_mode };
        let insp_body, insp_title, insp_icon, ok = render_inspector_body(s, ui, base, active_mode, p);
        if ok {
            let panel_el = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body);
            panel_idx = panel_el.idx;
        }
    }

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
        [],
        [],
        panel_idx,
        insp_w,
    );

    // Sync workspace changes from AppShell workspace switcher popover
    if s.shell.workspace_idx != s.last_ws_idx {
        s.last_ws_idx = s.shell.workspace_idx;
        s.workspace = buf48(kui::workspace_name(s.shell.workspace_idx));
    }

    // Handle AppShell navigation events triggered outside direct sidebar clicks (e.g. Cmd+K palette / user menu)
    if s.shell.last_event == kui::AppShellEvent.Navigate && !handled_nav_click {
        let arg = buf64(s.shell.last_event_arg);
        s.handle_shell_navigation(arg);
        ui.request_animation_frame();
    } else if s.shell.last_event == kui::AppShellEvent.PanelOpen && !s.shell.panel_open {
        s.close_panel(ui);
    }

    root
}

// --- Session-Isolated Preview Demo ---

var previews: FolderScreen[16] = [FolderScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("folder:preview") {
        init_screen(s, "folder");
    }
    s.render(ui)
}
