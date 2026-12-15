// CommandMenu — Search-and-run ⌘K command palette with brand logos, shortcut keycaps,
// live Editor filtering, substring match highlighting, gliding selection pill, tactile row press,
// and execution confirmation in the footer tray.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/command_menu.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_command_menu;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.svg;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.editor;
import components.pro_chrome;

const MAX_GROUPS: i64 = 16;
const MAX_GROUP_ITEMS: i64 = 32;
const MAX_TOTAL_ITEMS: i64 = 64;
const MAX_KEYS_PER_ITEM: i64 = 4;
const MAX_KEYWORDS_PER_ITEM: i64 = 8;
const MAX_EVENTS: i64 = 16;

let ICON_RETURN: const u8[:] = "<path d=\"M18 6v4.5a2.5 2.5 0 0 1-2.5 2.5H6m3.5-3.5L6 13l3.5 3.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_HELP: const u8[:] = "<path d=\"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6v.6M12 17h.01\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let AI_SPARK_PATH: const u8[:] = "M12 2.5c.6 3.9 2.1 6.4 4.4 7.6 1.1.6 2.4.9 4.1 1.1v1.6c-4.6.6-7.3 3-8.5 8.7h-1.6c-.6-3.9-2.1-6.4-4.4-7.6-1.1-.6-2.4-.9-4.1-1.1v-1.6c4.6-.6 7.3-3 8.5-8.7z";

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "cmd-card") }
fn search_row_eid(base: u64) -> u64 { eid_key(base, "search-row") }
fn search_editor_eid(base: u64) -> u64 { eid_key(base, "search-editor") }
fn clear_btn_eid(base: u64) -> u64 { eid_key(base, "clear-q") }
fn scroll_eid(base: u64) -> u64 { eid_key(base, "cmd-scroll") }
fn rows_surface_eid(base: u64) -> u64 { eid_key(base, "rows-surface") }
fn footer_eid(base: u64) -> u64 { eid_key(base, "cmd-footer") }
fn footer_vtx_eid(base: u64) -> u64 { eid_key(base, "foot-vtx") }
fn footer_chk_eid(base: u64) -> u64 { eid_key(base, "foot-ran-chk") }
fn footer_lbl_eid(base: u64) -> u64 { eid_key(base, "foot-ran-lbl") }

fn row_eid(base: u64, vis_idx: i64, item_id: const u8[:]) -> u64 {
    eid_key(base, str("cmd-row-", vis_idx, "-", item_id))
}

fn row_press_eid(rid: u64) -> u64 {
    kui_ui::eid_child(rid, "press")
}

// --- UTF-8 Buffer, Case-Folding & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf16(src: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_clip(src, 16);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf24(src: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(src, 24);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(src, 32);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf80(src: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    let n = utf8_clip(src, 80);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_clip(src, 160);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(src, 256);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn lower_codepoint(cp: u32) -> u32 {
    if cp >= 0x41 && cp <= 0x5A { return cp + 32; }
    if (cp >= 0xC0 && cp <= 0xD6) || (cp >= 0xD8 && cp <= 0xDE) { return cp + 32; }
    if cp >= 0x0100 && cp <= 0x017E && (cp & 1) == 0 {
        if cp != 0x0130 && cp != 0x0138 && cp != 0x0149 { return cp + 1; }
    }
    if cp >= 0x0391 && cp <= 0x03AB && cp != 0x03A2 { return cp + 32; }
    if cp >= 0x0410 && cp <= 0x042F { return cp + 32; }
    if cp >= 0xFF21 && cp <= 0xFF3A { return cp + 32; }
    cp
}

fn upper_codepoint(cp: u32) -> u32 {
    if cp >= 0x61 && cp <= 0x7A { return cp - 32; }
    if (cp >= 0xE0 && cp <= 0xF6) || (cp >= 0xF8 && cp <= 0xFE) { return cp - 32; }
    if cp >= 0x03B1 && cp <= 0x03CB && cp != 0x03C2 { return cp - 32; }
    if cp >= 0x0430 && cp <= 0x044F { return cp - 32; }
    if cp >= 0xFF41 && cp <= 0xFF5A { return cp - 32; }
    cp
}

fn push_utf8_cp(dst: u8[>..]&, cp: u32) {
    if cp < 0x80 {
        dst.push(cp as u8);
    } else if cp < 0x800 {
        dst.push((0xC0 | (cp >> 6)) as u8);
        dst.push((0x80 | (cp & 0x3F)) as u8);
    } else if cp < 0x10000 {
        dst.push((0xE0 | (cp >> 12)) as u8);
        dst.push((0x80 | ((cp >> 6) & 0x3F)) as u8);
        dst.push((0x80 | (cp & 0x3F)) as u8);
    } else {
        dst.push((0xF0 | (cp >> 18)) as u8);
        dst.push((0x80 | ((cp >> 12) & 0x3F)) as u8);
        dst.push((0x80 | ((cp >> 6) & 0x3F)) as u8);
        dst.push((0x80 | (cp & 0x3F)) as u8);
    }
}

fn to_upper_utf8(src: const u8[:], dst: u8[>..]&) {
    var off: i64 = 0;
    while off < src.len {
        let cp, nxt = kui_ui::utf8_next(src, off);
        push_utf8_cp(dst, upper_codepoint(cp));
        off = if nxt > off { nxt } else { off + 1 };
    }
}

fn eq_ascii_ci(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        var ca = lhs[idx];
        var cb = rhs[idx];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
        idx += 1;
    }
    true
}

fn decode_lower_cps(src: const u8[:]) -> u32[>..] {
    var out: u32[>..] = [];
    var off: i64 = 0;
    while off < src.len {
        let cp, nxt = kui_ui::utf8_next(src, off);
        out.push(lower_codepoint(cp));
        off = if nxt > off { nxt } else { off + 1 };
    }
    out
}

fn contains_ci_utf8(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if hay.len == 0 { return false; }
    let hay_cps = decode_lower_cps(hay);
    let ndl_cps = decode_lower_cps(needle);
    if ndl_cps.len == 0 { return true; }
    if ndl_cps.len > hay_cps.len { return false; }
    var i: i64 = 0;
    let lim = hay_cps.len - ndl_cps.len;
    while i <= lim {
        var matched = true;
        var j: i64 = 0;
        while j < ndl_cps.len {
            if hay_cps[i + j] != ndl_cps[j] {
                matched = false;
                break;
            }
            j += 1;
        }
        if matched { return true; }
        i += 1;
    }
    false
}

// Native K engine key names + lowercase/web aliases
fn key_is_up(kn: const u8[:]) -> bool { kn == "Up" || kn == "ArrowUp" || kn == "up" }
fn key_is_down(kn: const u8[:]) -> bool { kn == "Down" || kn == "ArrowDown" || kn == "down" }
fn key_is_return(kn: const u8[:]) -> bool { kn == "Return" || kn == "Enter" || kn == "enter" || kn == "return" }
fn key_is_tab(kn: const u8[:]) -> bool { kn == "Tab" || kn == "tab" }
fn key_is_home(kn: const u8[:]) -> bool { kn == "Home" || kn == "home" }
fn key_is_end(kn: const u8[:]) -> bool { kn == "End" || kn == "end" }
fn key_is_escape(kn: const u8[:]) -> bool { kn == "Escape" || kn == "escape" }

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Leading visual mark for a CommandItem.
enum CommandVisual {
    App { app_name: u8[..32] },
    Icon { icon: kui::ProIcon },
    AiSpark,
    HelpCircle,
}

fn visual_app(app_name: const u8[:]) -> CommandVisual {
    CommandVisual.App { app_name: buf32(app_name) }
}

fn visual_icon(icon: kui::ProIcon) -> CommandVisual {
    CommandVisual.Icon { icon: icon }
}

// Single executable action row inside a CommandGroup.
struct CommandItem {
    id: u8[..48] = [],
    label: u8[..80] = [],
    has_hint: bool = false,
    hint: u8[..80] = [],
    visual: CommandVisual = CommandVisual.Icon { icon: kui::ProIcon.Terminal },
    keys: u8[..16][..4] = [],
    keywords: u8[..24][..8] = [],
}

// Construct a CommandItem with a semantic ProIcon.
fn command_item_new(id: const u8[:], label: const u8[:], icon: kui::ProIcon) -> CommandItem {
    CommandItem {
        id: buf48(id),
        label: buf80(label),
        has_hint: false,
        hint: [],
        visual: CommandVisual.Icon { icon: icon },
        keys: [],
        keywords: [],
    }
}

// Construct a CommandItem showing a brand logo tile ("gmail", "linear", "github", "slack", "notion", etc.).
fn command_item_app(id: const u8[:], label: const u8[:], app_name: const u8[:]) -> CommandItem {
    CommandItem {
        id: buf48(id),
        label: buf80(label),
        has_hint: false,
        hint: [],
        visual: CommandVisual.App { app_name: buf32(app_name) },
        keys: [],
        keywords: [],
    }
}

// Attach a muted secondary hint beside the command label.
fn with_hint(item: CommandItem, hint: const u8[:]) -> CommandItem {
    var out = item;
    out.has_hint = true;
    out.hint = buf80(hint);
    out
}

// Override the leading visual variant.
fn with_visual(item: CommandItem, visual: CommandVisual) -> CommandItem {
    var out = item;
    out.visual = visual;
    out
}

// Attach right-aligned shortcut keycap labels (e.g. ["⌘", "1"] or ["G", "I"]).
fn with_keys(item: CommandItem, keys: const u8[:][:]) -> CommandItem {
    var out = item;
    out.keys.resize(0);
    var idx: i64 = 0;
    while idx < keys.len && idx < MAX_KEYS_PER_ITEM {
        if keys[idx].len > 0 {
            out.keys.push(buf16(keys[idx]));
        }
        idx += 1;
    }
    out
}

// Attach hidden search keywords matched during live filtering.
fn with_keywords(item: CommandItem, keywords: const u8[:][:]) -> CommandItem {
    var out = item;
    out.keywords.resize(0);
    var idx: i64 = 0;
    while idx < keywords.len && idx < MAX_KEYWORDS_PER_ITEM {
        if keywords[idx].len > 0 {
            out.keywords.push(buf24(keywords[idx]));
        }
        idx += 1;
    }
    out
}

// Named section of CommandItems inside CommandMenu.
struct CommandGroup {
    id: u8[..48] = [],
    label: u8[..64] = [],
    commands: CommandItem[..32] = [],
}

// Construct a CommandGroup with a section heading and item list.
fn command_group_new(id: const u8[:], label: const u8[:], commands: const CommandItem[:]) -> CommandGroup {
    var out = CommandGroup {
        id: buf48(id),
        label: buf64(label),
        commands: [],
    };
    var idx: i64 = 0;
    while idx < commands.len && idx < MAX_GROUP_ITEMS {
        out.commands.push(commands[idx]);
        idx += 1;
    }
    out
}

// Typed events emitted by CommandMenu.
enum CommandMenuEvent {
    Run {
        id: u8[..48],
        label: u8[..80],
        query: u8[..256],
    },
    QueryChanged {
        query: u8[..256],
    },
    Highlighted {
        id: u8[..48],
    },
    Closed,
}

// One filtered row in the flattened visible list.
struct VisibleEntry {
    group_idx: i64 = 0,
    group_label: u8[..64] = [],
    item: CommandItem = CommandItem {},
    is_fallback: bool = false,
}

// One contiguous highlight segment returned by split_highlight_segments.
struct HighlightSegment {
    text: u8[..256] = [],
    highlighted: bool = false,
}

// Compact internal metadata for custom groups stored inside CommandMenu.
struct CommandGroupMeta {
    id: u8[..48] = [],
    label: u8[..64] = [],
    start_idx: i64 = 0,
    count: i64 = 0,
}

// --- Default Catalog, Filtering & Highlight Segmentation (1:1 Rust Parity) ---

// Default four-section command catalog (Suggestions, Share, General, Go to — 16 items).
fn default_command_groups(zh: bool) -> CommandGroup[>..] {
    var out: CommandGroup[>..] = [];
    if zh {
        let k_cmd1: const u8[:][2] = ["⌘", "1"];
        let k_cmd2: const u8[:][2] = ["⌘", "2"];
        let k_cmd3: const u8[:][2] = ["⌘", "3"];
        let k_cmd4: const u8[:][2] = ["⌘", "4"];
        let k_cmd5: const u8[:][2] = ["⌘", "5"];
        let k_n: const u8[:][1] = ["N"];
        let k_i: const u8[:][1] = ["I"];
        let k_u: const u8[:][1] = ["U"];
        let k_cmdj: const u8[:][2] = ["⌘", "J"];
        let k_gh: const u8[:][2] = ["G", "H"];
        let k_gi: const u8[:][2] = ["G", "I"];
        let k_ga: const u8[:][2] = ["G", "A"];
        let k_gs: const u8[:][2] = ["G", "S"];
        let k_q: const u8[:][1] = ["?"];

        let kw_mail: const u8[:][3] = ["mail", "compose", "email"];
        let kw_issue: const u8[:][4] = ["bug", "ticket", "task", "linear"];
        let kw_pr: const u8[:][4] = ["pull request", "branch", "repo", "code"];
        let kw_update: const u8[:][4] = ["slack", "message", "channel", "status"];
        let kw_page: const u8[:][4] = ["doc", "wiki", "notes", "spec"];
        let kw_meet: const u8[:][3] = ["calendar", "invite", "call"];
        let kw_crm: const u8[:][3] = ["crm", "lead", "account"];
        let kw_doc: const u8[:][2] = ["document", "draft"];
        let kw_inv: const u8[:][3] = ["teammate", "share", "access"];
        let kw_imp: const u8[:][3] = ["upload", "csv", "pdf"];
        let kw_thm: const u8[:][3] = ["dark", "light", "appearance"];
        let kw_home: const u8[:][2] = ["dashboard", "overview"];
        let kw_inb: const u8[:][2] = ["notifications", "messages"];
        let kw_ana: const u8[:][3] = ["metrics", "charts", "usage"];
        let kw_set: const u8[:][2] = ["preferences", "account"];
        let kw_hlp: const u8[:][3] = ["docs", "shortcuts", "support"];

        let g0_items: CommandItem[5] = [
            command_item_app("write-email", "撰写邮件", "gmail")
                .with_hint("Gmail").with_keys(k_cmd1).with_keywords(kw_mail),
            command_item_app("create-issue", "新建工作项", "linear")
                .with_hint("Linear").with_keys(k_cmd2).with_keywords(kw_issue),
            command_item_app("open-pr", "创建合并请求", "github")
                .with_hint("GitHub").with_keys(k_cmd3).with_keywords(kw_pr),
            command_item_app("post-update", "同步团队进展", "slack")
                .with_hint("#team-updates").with_keys(k_cmd4).with_keywords(kw_update),
            command_item_app("create-page", "新建知识库文档", "notion")
                .with_hint("Notion").with_keys(k_cmd5).with_keywords(kw_page),
        ];
        let g1_items: CommandItem[2] = [
            command_item_app("schedule-meeting", "预约评审日历", "google calendar")
                .with_hint("Google Calendar").with_keywords(kw_meet),
            command_item_app("add-crm", "添加客户联系人", "hubspot")
                .with_hint("HubSpot").with_keywords(kw_crm),
        ];
        let g2_items: CommandItem[4] = [
            command_item_new("new-doc", "新建空白文稿", kui::ProIcon.PageDoc)
                .with_keys(k_n).with_keywords(kw_doc),
            command_item_new("invite-member", "邀请团队成员", kui::ProIcon.Users)
                .with_keys(k_i).with_keywords(kw_inv),
            command_item_new("import-files", "导入本地文件", kui::ProIcon.Upload)
                .with_keys(k_u).with_keywords(kw_imp),
            command_item_new("toggle-theme", "切换深浅外观", kui::ProIcon.Sparkles)
                .with_keys(k_cmdj).with_keywords(kw_thm),
        ];
        let g3_items: CommandItem[5] = [
            command_item_new("go-home", "工作台首页", kui::ProIcon.Home)
                .with_keys(k_gh).with_keywords(kw_home),
            command_item_new("go-inbox", "收件箱", kui::ProIcon.Inbox)
                .with_keys(k_gi).with_keywords(kw_inb),
            command_item_new("go-analytics", "数据洞察", kui::ProIcon.UsageChart)
                .with_keys(k_ga).with_keywords(kw_ana),
            command_item_new("go-settings", "系统设置", kui::ProIcon.Settings)
                .with_keys(k_gs).with_keywords(kw_set),
            command_item_new("go-help", "帮助与快捷键", kui::ProIcon.Globe)
                .with_visual(CommandVisual.HelpCircle).with_keys(k_q).with_keywords(kw_hlp),
        ];
        out.push(command_group_new("suggestions", "快捷建议", g0_items));
        out.push(command_group_new("share", "协作流转", g1_items));
        out.push(command_group_new("general", "常用操作", g2_items));
        out.push(command_group_new("goto", "前往页面", g3_items));
        return out;
    }

    let k_cmd1: const u8[:][2] = ["⌘", "1"];
    let k_cmd2: const u8[:][2] = ["⌘", "2"];
    let k_cmd3: const u8[:][2] = ["⌘", "3"];
    let k_cmd4: const u8[:][2] = ["⌘", "4"];
    let k_cmd5: const u8[:][2] = ["⌘", "5"];
    let k_n: const u8[:][1] = ["N"];
    let k_i: const u8[:][1] = ["I"];
    let k_u: const u8[:][1] = ["U"];
    let k_cmdj: const u8[:][2] = ["⌘", "J"];
    let k_gh: const u8[:][2] = ["G", "H"];
    let k_gi: const u8[:][2] = ["G", "I"];
    let k_ga: const u8[:][2] = ["G", "A"];
    let k_gs: const u8[:][2] = ["G", "S"];
    let k_q: const u8[:][1] = ["?"];

    let kw_mail: const u8[:][3] = ["mail", "compose", "draft"];
    let kw_issue: const u8[:][3] = ["bug", "ticket", "task"];
    let kw_pr: const u8[:][4] = ["branch", "merge", "code", "repo"];
    let kw_update: const u8[:][3] = ["slack", "channel", "message"];
    let kw_page: const u8[:][3] = ["wiki", "notes", "doc"];
    let kw_meet: const u8[:][3] = ["calendar", "invite", "sync"];
    let kw_crm: const u8[:][3] = ["lead", "deal", "customer"];
    let kw_doc: const u8[:][3] = ["create", "blank", "file"];
    let kw_inv: const u8[:][3] = ["member", "share", "team"];
    let kw_imp: const u8[:][3] = ["upload", "csv", "pdf"];
    let kw_thm: const u8[:][3] = ["dark", "light", "mode"];
    let kw_home: const u8[:][2] = ["dashboard", "start"];
    let kw_inb: const u8[:][2] = ["messages", "unread"];
    let kw_ana: const u8[:][3] = ["metrics", "reports", "usage"];
    let kw_set: const u8[:][2] = ["preferences", "workspace"];
    let kw_hlp: const u8[:][2] = ["documentation", "support"];

    let g0_items: CommandItem[5] = [
        command_item_app("write-email", "Write an email", "gmail")
            .with_hint("Gmail").with_keys(k_cmd1).with_keywords(kw_mail),
        command_item_app("create-issue", "Create an issue", "linear")
            .with_hint("Linear").with_keys(k_cmd2).with_keywords(kw_issue),
        command_item_app("open-pr", "Open pull request", "github")
            .with_hint("GitHub").with_keys(k_cmd3).with_keywords(kw_pr),
        command_item_app("post-update", "Post an update", "slack")
            .with_hint("#team-updates").with_keys(k_cmd4).with_keywords(kw_update),
        command_item_app("create-page", "Create a spec page", "notion")
            .with_hint("Notion").with_keys(k_cmd5).with_keywords(kw_page),
    ];
    let g1_items: CommandItem[2] = [
        command_item_app("schedule-meeting", "Schedule a meeting", "google calendar")
            .with_hint("Google Calendar").with_keywords(kw_meet),
        command_item_app("add-crm", "Add contact to CRM", "hubspot")
            .with_hint("HubSpot").with_keywords(kw_crm),
    ];
    let g2_items: CommandItem[4] = [
        command_item_new("new-doc", "New document", kui::ProIcon.PageDoc)
            .with_keys(k_n).with_keywords(kw_doc),
        command_item_new("invite-member", "Invite teammate", kui::ProIcon.Users)
            .with_keys(k_i).with_keywords(kw_inv),
        command_item_new("import-files", "Import files", kui::ProIcon.Upload)
            .with_keys(k_u).with_keywords(kw_imp),
        command_item_new("toggle-theme", "Switch theme", kui::ProIcon.Sparkles)
            .with_keys(k_cmdj).with_keywords(kw_thm),
    ];
    let g3_items: CommandItem[5] = [
        command_item_new("go-home", "Home", kui::ProIcon.Home)
            .with_keys(k_gh).with_keywords(kw_home),
        command_item_new("go-inbox", "Inbox", kui::ProIcon.Inbox)
            .with_keys(k_gi).with_keywords(kw_inb),
        command_item_new("go-analytics", "Analytics", kui::ProIcon.UsageChart)
            .with_keys(k_ga).with_keywords(kw_ana),
        command_item_new("go-settings", "Settings", kui::ProIcon.Settings)
            .with_keys(k_gs).with_keywords(kw_set),
        command_item_new("go-help", "Help & shortcuts", kui::ProIcon.Globe)
            .with_visual(CommandVisual.HelpCircle).with_keys(k_q).with_keywords(kw_hlp),
    ];
    out.push(command_group_new("suggestions", "Suggestions", g0_items));
    out.push(command_group_new("share", "Share", g1_items));
    out.push(command_group_new("general", "General", g2_items));
    out.push(command_group_new("goto", "Go to", g3_items));
    out
}

fn item_matches_query(item: const CommandItem&, group_matched: bool, q: const u8[:]) -> bool {
    if q.len == 0 || group_matched { return true; }
    if contains_ci_utf8(item.label, q) { return true; }
    if item.has_hint && contains_ci_utf8(item.hint, q) { return true; }
    var ki: i64 = 0;
    while ki < item.keywords.len {
        if contains_ci_utf8(item.keywords[ki], q) { return true; }
        ki += 1;
    }
    false
}

// Filter command groups against `query` and append the AI assistant fallback when non-empty.
fn filter_command_entries(groups: const CommandGroup[:], query: const u8[:], zh: bool) -> VisibleEntry[>..] {
    let q = trim_ws(query);
    var out: VisibleEntry[>..] = [];

    var g_idx: i64 = 0;
    while g_idx < groups.len {
        let grp = groups[g_idx];
        let g_match = q.len > 0 && contains_ci_utf8(grp.label, q);
        var ci: i64 = 0;
        while ci < grp.commands.len {
            let item = grp.commands[ci];
            if item_matches_query(item, g_match, q) {
                out.push(VisibleEntry {
                    group_idx: g_idx,
                    group_label: grp.label,
                    item: item,
                    is_fallback: false,
                });
            }
            ci += 1;
        }
        g_idx += 1;
    }

    if q.len > 0 {
        let ask_label: const u8[:] = if zh { "询问 AI 助手" } else { "Ask assistant" };
        let ai_group: const u8[:] = if zh { "智能助手" } else { "Assistant" };
        let ret_key: const u8[:][1] = ["↵"];
        let fallback_item = CommandItem {
            id: buf48("ask"),
            label: buf80(ask_label),
            has_hint: true,
            hint: buf80(str("“", q, "”")),
            visual: CommandVisual.AiSpark,
            keys: [],
            keywords: [],
        }.with_keys(ret_key);
        out.push(VisibleEntry {
            group_idx: groups.len,
            group_label: buf64(ai_group),
            item: fallback_item,
            is_fallback: true,
        });
    }
    out
}

// Split `text` into contiguous `(text, highlighted)` segments for case-insensitive `query`.
fn split_highlight_segments(text: const u8[:], query: const u8[:]) -> HighlightSegment[>..] {
    var out: HighlightSegment[>..] = [];
    let q = trim_ws(query);
    if q.len == 0 || text.len == 0 {
        out.push(HighlightSegment { text: buf256(text), highlighted: false });
        return out;
    }

    var char_starts: i64[>..] = [];
    var char_ends: i64[>..] = [];
    var text_lower: u32[>..] = [];
    var off: i64 = 0;
    while off < text.len {
        let cp, nxt = kui_ui::utf8_next(text, off);
        let end_off = if nxt > off { nxt } else { off + 1 };
        char_starts.push(off);
        char_ends.push(end_off);
        text_lower.push(lower_codepoint(cp));
        off = end_off;
    }

    let q_lower = decode_lower_cps(q);
    if q_lower.len == 0 || q_lower.len > text_lower.len {
        out.push(HighlightSegment { text: buf256(text), highlighted: false });
        return out;
    }

    var match_mask: bool[>..] = [];
    match_mask.resize(text_lower.len, false);

    var i: i64 = 0;
    while i + q_lower.len <= text_lower.len {
        var hit = true;
        var j: i64 = 0;
        while j < q_lower.len {
            if text_lower[i + j] != q_lower[j] {
                hit = false;
                break;
            }
            j += 1;
        }
        if hit {
            var k: i64 = 0;
            while k < q_lower.len {
                match_mask[i + k] = true;
                k += 1;
            }
            i += q_lower.len;
        } else {
            i += 1;
        }
    }

    var seg_idx: i64 = 0;
    while seg_idx < char_starts.len {
        let is_hit = match_mask[seg_idx];
        let byte_start = char_starts[seg_idx];
        var byte_end = char_ends[seg_idx];
        seg_idx += 1;
        while seg_idx < char_starts.len && match_mask[seg_idx] == is_hit {
            byte_end = char_ends[seg_idx];
            seg_idx += 1;
        }
        out.push(HighlightSegment {
            text: buf256(text[byte_start..byte_end]),
            highlighted: is_hit,
        });
    }
    out
}

// --- CommandMenu State Struct & Public API (1:1 Rust Parity) ---

struct CommandMenu {
    id_buf: u8[..64] = [],
    has_custom_groups: bool = false,
    custom_group_meta: CommandGroupMeta[..16] = [],
    custom_items: CommandItem[..64] = [],
    has_placeholder: bool = false,
    placeholder_buf: u8[..128] = [],
    auto_focus: bool = false,
    did_auto_focus: bool = false,
    active_idx: i64 = 0,
    pressed_cmd: u8[..48] = [],
    has_last_ran: bool = false,
    last_ran_id: u8[..48] = [],
    last_ran_label: u8[..160] = [],
    last_ran_at: f64 = -100.0,
    editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    editor_was_focused: bool = false,
    menu_was_focused: bool = false,
    measured_width: f32 = 600.0,
    last_vp_w: f32 = 0.0,
    skeleton_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    skeleton_init: bool = false,
    loading: bool = false,
    empty: bool = false,
    events: CommandMenuEvent[..16] = [],
}

type State = CommandMenu;

fn id_str(s: const CommandMenu&) -> const u8[:] {
    if s.id_buf.len > 0 { return s.id_buf; }
    "command-menu"
}

fn init_menu(s: CommandMenu&, id: const u8[:]) {
    let id_b = buf64(id);
    let base = kui_ui::eid_hash(if id_b.len > 0 { id_b } else { "command-menu" });
    s.id_buf = id_b;
    s.has_custom_groups = false;
    s.custom_group_meta.resize(0);
    s.custom_items.resize(0);
    s.has_placeholder = false;
    s.placeholder_buf.resize(0);
    s.auto_focus = false;
    s.did_auto_focus = false;
    s.active_idx = 0;
    s.pressed_cmd.resize(0);
    s.has_last_ran = false;
    s.last_ran_id.resize(0);
    s.last_ran_label.resize(0);
    s.last_ran_at = -100.0;
    s.editor = kui::Editor { id: search_editor_eid(base), mode: kui::InputMode.Search, .. };
    s.editor_was_focused = false;
    s.menu_was_focused = false;
    s.measured_width = 600.0;
    s.last_vp_w = 0.0;
    s.skeleton_clock = kui_ui::PhaseClock {};
    s.skeleton_init = false;
    s.loading = false;
    s.empty = false;
    s.events.resize(0);
}

// Construct a CommandMenu with default Suggestions, Share, General, and Go to groups.
fn new(id: const u8[:] = "command-menu") -> CommandMenu {
    var out = CommandMenu {};
    init_menu(out, id);
    out
}

// Replace the command groups rendered in the palette.
fn with_groups(s: CommandMenu, groups: const CommandGroup[:]) -> CommandMenu {
    var out = s;
    out.has_custom_groups = true;
    out.custom_group_meta.resize(0);
    out.custom_items.resize(0);
    var gi: i64 = 0;
    while gi < groups.len && gi < MAX_GROUPS {
        let grp = groups[gi];
        let start = out.custom_items.len;
        var count: i64 = 0;
        var ci: i64 = 0;
        while ci < grp.commands.len && out.custom_items.len < MAX_TOTAL_ITEMS {
            out.custom_items.push(grp.commands[ci]);
            count += 1;
            ci += 1;
        }
        out.custom_group_meta.push(CommandGroupMeta {
            id: grp.id,
            label: grp.label,
            start_idx: start,
            count: count,
        });
        gi += 1;
    }
    out
}

// Override the search input placeholder string.
fn with_placeholder(s: CommandMenu, placeholder: const u8[:]) -> CommandMenu {
    var out = s;
    out.has_placeholder = true;
    out.placeholder_buf = buf128(placeholder);
    out
}

// Focus the search input automatically on first render.
fn with_auto_focus(s: CommandMenu, auto_focus: bool) -> CommandMenu {
    var out = s;
    out.auto_focus = auto_focus;
    out
}

// Set the initially highlighted row index.
fn with_selected(s: CommandMenu, index: i64) -> CommandMenu {
    var out = s;
    out.active_idx = max(0, index);
    out
}

// Enable or disable the loading skeleton state.
fn with_loading(s: CommandMenu, loading: bool) -> CommandMenu {
    var out = s;
    out.loading = loading;
    out
}

// Enable or disable the empty state override.
fn with_empty(s: CommandMenu, empty: bool) -> CommandMenu {
    var out = s;
    out.empty = empty;
    out
}

// --- Queries & Domain Methods (1:1 Rust Parity) ---

fn emit(s: CommandMenu&, ev: CommandMenuEvent) {
    if s.events.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < s.events.len {
            s.events[idx - 1] = s.events[idx];
            idx += 1;
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const CommandMenu&) -> const CommandMenuEvent[:] {
    s.events
}

fn clear_events(s: CommandMenu&) {
    s.events.resize(0);
}

// Return the currently highlighted flattened command index.
fn active_index(s: const CommandMenu&) -> i64 {
    s.active_idx
}

// Return the current search query string.
fn query(s: const CommandMenu&) -> const u8[:] {
    kui::text_value(s.editor)
}

// Programmatically set the search query string, reset highlight to 0, and emit QueryChanged.
fn set_query(s: CommandMenu&, text: const u8[:]) {
    kui::set_text(s.editor, text);
    s.active_idx = 0;
    s.emit(CommandMenuEvent.QueryChanged { query: buf256(kui::text_value(s.editor)) });
}

// Return the most recently executed `(id, label, has_value)` command if any.
fn last_executed(s: const CommandMenu&) -> const u8[:], const u8[:], bool {
    if s.has_last_ran {
        return s.last_ran_id, s.last_ran_label, true;
    }
    return "", "", false;
}

fn resolved_groups(s: const CommandMenu&, zh: bool = false) -> CommandGroup[>..] {
    if s.has_custom_groups {
        var out: CommandGroup[>..] = [];
        var gi: i64 = 0;
        while gi < s.custom_group_meta.len {
            let meta = s.custom_group_meta[gi];
            var grp = CommandGroup {
                id: meta.id,
                label: meta.label,
                commands: [],
            };
            var ci: i64 = 0;
            while ci < meta.count && (meta.start_idx + ci) < s.custom_items.len && grp.commands.len < MAX_GROUP_ITEMS {
                grp.commands.push(s.custom_items[meta.start_idx + ci]);
                ci += 1;
            }
            out.push(grp);
            gi += 1;
        }
        return out;
    }
    let use_zh = zh || kui::ui_language() == kui::UiLanguage.Chinese;
    default_command_groups(use_zh)
}

fn visible_entries(s: const CommandMenu&, zh: bool = false) -> VisibleEntry[>..] {
    let use_zh = zh || kui::ui_language() == kui::UiLanguage.Chinese;
    let groups = s.resolved_groups(use_zh);
    filter_command_entries(groups, s.query(), use_zh)
}

fn record_last_ran(
    s: CommandMenu&,
    id: const u8[:],
    label: const u8[:],
    has_hint: bool,
    hint: const u8[:],
    is_fallback: bool,
    q_trimmed: const u8[:],
) {
    s.has_last_ran = true;
    s.last_ran_at = kui_ui::now_secs();
    s.last_ran_id = buf48(id);
    if is_fallback {
        s.last_ran_label = buf160(str(label, ": “", q_trimmed, "”"));
    } else if has_hint && hint.len > 0 {
        s.last_ran_label = buf160(str(label, " · ", hint));
    } else {
        s.last_ran_label = buf160(label);
    }
}

fn move_selection(s: CommandMenu&, delta: i64, zh: bool = false) {
    let entries = s.visible_entries(zh);
    if entries.len == 0 {
        s.active_idx = 0;
        return;
    }
    let cur = min(max(0, s.active_idx), entries.len - 1);
    var nxt = (cur + delta) % entries.len;
    if nxt < 0 { nxt += entries.len; }
    s.active_idx = nxt;
    s.emit(CommandMenuEvent.Highlighted { id: entries[nxt].item.id });
}

fn jump_edge(s: CommandMenu&, to_end: bool, zh: bool = false) {
    let entries = s.visible_entries(zh);
    if entries.len == 0 { return; }
    s.active_idx = if to_end { entries.len - 1 } else { 0 };
    s.emit(CommandMenuEvent.Highlighted { id: entries[s.active_idx].item.id });
}

fn jump_section(s: CommandMenu&, backwards: bool, zh: bool = false) {
    let entries = s.visible_entries(zh);
    if entries.len == 0 { return; }
    let cur = min(max(0, s.active_idx), entries.len - 1);
    let cur_group = entries[cur].group_idx;

    var group_ids: i64[>..] = [];
    var group_starts: i64[>..] = [];
    var vi: i64 = 0;
    while vi < entries.len {
        let g = entries[vi].group_idx;
        if group_ids.len == 0 || group_ids[group_ids.len - 1] != g {
            group_ids.push(g);
            group_starts.push(vi);
        }
        vi += 1;
    }
    if group_starts.len <= 1 { return; }

    var pos: i64 = 0;
    var gi: i64 = 0;
    while gi < group_ids.len {
        if group_ids[gi] == cur_group {
            pos = gi;
            break;
        }
        gi += 1;
    }
    let next_pos = if backwards {
        (pos + group_starts.len - 1) % group_starts.len
    } else {
        (pos + 1) % group_starts.len
    };
    s.active_idx = group_starts[next_pos];
    s.emit(CommandMenuEvent.Highlighted { id: entries[s.active_idx].item.id });
}

// Execute the command at `visible_idx` inside the current filtered list.
fn run_visible_index(s: CommandMenu&, visible_idx: i64, zh: bool = false) {
    let entries = s.visible_entries(zh);
    if visible_idx < 0 || visible_idx >= entries.len { return; }
    s.active_idx = visible_idx;
    let entry = entries[visible_idx];
    let q_copy = buf256(s.query());
    let q_trimmed = trim_ws(q_copy);
    record_last_ran(s, entry.item.id, entry.item.label, entry.item.has_hint, entry.item.hint, entry.is_fallback, q_trimmed);
    s.emit(CommandMenuEvent.Run {
        id: entry.item.id,
        label: entry.item.label,
        query: buf256(q_trimmed),
    });
}

// Execute shortcut slot `0..=4` (Cmd+1..Cmd+5) from the `"suggestions"` group (or first group).
fn run_suggestion_shortcut(s: CommandMenu&, slot: i64, zh: bool = false) -> bool {
    if slot < 0 { return false; }
    let groups = s.resolved_groups(zh);
    if groups.len == 0 { return false; }

    var sug_idx: i64 = 0;
    var gi: i64 = 0;
    while gi < groups.len {
        if groups[gi].id == "suggestions" {
            sug_idx = gi;
            break;
        }
        gi += 1;
    }
    let sug = groups[sug_idx];
    if slot >= sug.commands.len { return false; }

    let cmd = sug.commands[slot];
    let entries = s.visible_entries(zh);
    var vi: i64 = 0;
    while vi < entries.len {
        if entries[vi].item.id == cmd.id {
            s.active_idx = vi;
            break;
        }
        vi += 1;
    }
    let q_copy = buf256(s.query());
    let q_trimmed = trim_ws(q_copy);
    record_last_ran(s, cmd.id, cmd.label, cmd.has_hint, cmd.hint, false, q_trimmed);
    s.emit(CommandMenuEvent.Run {
        id: cmd.id,
        label: cmd.label,
        query: buf256(q_trimmed),
    });
    true
}

fn handle_escape(s: CommandMenu&) {
    if s.query().len > 0 {
        kui::set_text(s.editor, "");
        s.active_idx = 0;
        s.emit(CommandMenuEvent.QueryChanged { query: [] });
    } else {
        s.emit(CommandMenuEvent.Closed);
    }
}

// --- Pre-Render Interaction & Keyboard Processing (Zero 1-Frame Stale Render) ---

fn focus_in_menu(
    ui: const kui_ui::Ui&,
    base: u64,
    entries: const VisibleEntry[:],
) -> bool {
    let fid = ui.focused_eid;
    if fid == 0 { return true; }
    if fid == base { return true; }
    if fid == card_eid(base) { return true; }
    if fid == search_row_eid(base) { return true; }
    if fid == search_editor_eid(base) { return true; }
    if fid == clear_btn_eid(base) { return true; }
    if fid == scroll_eid(base) { return true; }
    if fid == rows_surface_eid(base) { return true; }
    if fid == footer_eid(base) { return true; }
    var vi: i64 = 0;
    while vi < entries.len {
        if fid == row_eid(base, vi, entries[vi].item.id) { return true; }
        vi += 1;
    }
    false
}

fn update(s: CommandMenu&, ui: kui_ui::Ui&, base: u64, zh: bool) {
    let ed_eid = search_editor_eid(base);
    s.editor.id = ed_eid;
    s.editor.mode = kui::InputMode.Search;
    if s.loading || s.empty { return; }

    let ph: const u8[:] = if s.has_placeholder {
        s.placeholder_buf
    } else {
        kui::tr(ui, "Type a command or search…", "输入命令或搜索…")
    };
    s.editor.placeholder = ph;

    if s.auto_focus && !s.did_auto_focus {
        s.did_auto_focus = true;
        ui.set_focus(ed_eid, false);
    }

    let pre_entries = s.visible_entries(zh);
    let s_row_id = search_row_eid(base);
    let clr_id = clear_btn_eid(base);

    // 1. Handle clicks (clear button, search bar focus, row execution) BEFORE building UI.
    var consumed_activate = false;
    if ui.was_clicked(clr_id) {
        kui::set_text(s.editor, "");
        s.active_idx = 0;
        ui.set_focus(ed_eid, false);
        s.emit(CommandMenuEvent.QueryChanged { query: [] });
        consumed_activate = true;
    } else if ui.was_clicked(s_row_id) {
        ui.set_focus(ed_eid, false);
    } else {
        var vi: i64 = 0;
        while vi < pre_entries.len {
            let rid = row_eid(base, vi, pre_entries[vi].item.id);
            if ui.was_clicked(rid) {
                s.pressed_cmd.resize(0);
                s.run_visible_index(vi, zh);
                consumed_activate = true;
                break;
            }
            vi += 1;
        }
    }

    // 2. Track tactile mouse-down depression on command rows (including AI fallback row).
    if ui.mouse_down_left {
        var found_press = false;
        var vi: i64 = 0;
        while vi < pre_entries.len {
            let rid = row_eid(base, vi, pre_entries[vi].item.id);
            if ui.is_pressed(rid) {
                s.pressed_cmd = pre_entries[vi].item.id;
                found_press = true;
                break;
            }
            vi += 1;
        }
        if !found_press { s.pressed_cmd.resize(0); }
    } else if s.pressed_cmd.len > 0 {
        s.pressed_cmd.resize(0);
    }

    // 3. Pointer hover updates active row ONLY on real MouseMove (never fighting keyboard nav).
    if ui.has_mouse_move() {
        var vi: i64 = 0;
        while vi < pre_entries.len {
            let rid = row_eid(base, vi, pre_entries[vi].item.id);
            if ui.is_hovered(rid) {
                if s.active_idx != vi {
                    s.active_idx = vi;
                }
                break;
            }
            vi += 1;
        }
    }

    // 4. Process search Editor typing/deletion/caret movement.
    let ed_focused_now = ui.is_focused(ed_eid);
    if !consumed_activate && ed_focused_now {
        let prev_q = buf256(s.query());
        let _ = kui::edit_input(s.editor, ui);
        let cur_q = s.query();
        if cur_q != prev_q {
            s.active_idx = 0;
            s.emit(CommandMenuEvent.QueryChanged { query: buf256(cur_q) });
        }
    }

    // 5. Process keyboard shortcuts & navigation (Cmd+1..5, Cmd+K, Tab, Escape, Up, Down, Home, End, Return).
    let active_focus = focus_in_menu(ui, base, pre_entries) || s.menu_was_focused || s.editor_was_focused;
    if active_focus {
        var ev_i: i64 = 0;
        while ev_i < ui.events.len {
            let ev = ui.events[ev_i];
            ev_i += 1;
            if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
            let kn = ui.event_key_name(ev);
            let cmd = ev.meta || ev.ctrl;

            if cmd && !ev.alt && !ev.shift {
                var slot: i64 = -1;
                if kn == "1" { slot = 0; }
                else if kn == "2" { slot = 1; }
                else if kn == "3" { slot = 2; }
                else if kn == "4" { slot = 3; }
                else if kn == "5" { slot = 4; }
                if slot >= 0 {
                    let _ = s.run_suggestion_shortcut(slot, zh);
                    continue;
                }
                if kn == "k" || kn == "K" {
                    ui.set_focus(ed_eid, false);
                    continue;
                }
            }

            if key_is_tab(kn) && !cmd && !ev.alt {
                s.jump_section(ev.shift, zh);
                if s.editor_was_focused {
                    ui.set_focus(ed_eid, true);
                }
            } else if key_is_escape(kn) {
                s.handle_escape();
            } else if key_is_up(kn) {
                s.move_selection(-1, zh);
            } else if key_is_down(kn) {
                s.move_selection(1, zh);
            } else if key_is_home(kn) {
                if !ed_focused_now || s.query().len == 0 {
                    s.jump_edge(false, zh);
                }
            } else if key_is_end(kn) {
                if !ed_focused_now || s.query().len == 0 {
                    s.jump_edge(true, zh);
                }
            } else if key_is_return(kn) && !consumed_activate {
                s.run_visible_index(s.active_idx, zh);
                consumed_activate = true;
            }
        }
    }

    s.editor_was_focused = ui.is_focused(ed_eid);
    s.menu_was_focused = focus_in_menu(ui, base, pre_entries);
}

// --- Extracted Visual & Loop-Bearing UI Helpers (libtcc -O2 Safe) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

// Render the 4-point AI spark glyph with exact Rust #7C5CFF -> #2F9BFF diagonal gradient.
fn render_ai_spark(ui: kui_ui::Ui&, size_px: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let scale = size_px / 24.0;
    pb.parse_svg_path_d(AI_SPARK_PATH, 0.0, 0.0, scale, scale);
    pb.fill_into(dl, kui_ui::rgb(0x7C5CFF));

    let x1 = 2.0 * scale;
    let y1 = 2.0 * scale;
    let dx = 20.0 * scale;
    let dy = 20.0 * scale;
    let denom = dx * dx + dy * dy;
    let r0: f32 = 124.0 / 255.0;
    let g0: f32 = 92.0 / 255.0;
    let b0: f32 = 255.0 / 255.0;
    let r1: f32 = 47.0 / 255.0;
    let g1: f32 = 155.0 / 255.0;
    let b1: f32 = 255.0 / 255.0;

    var vi: i64 = 0;
    while vi < dl.vertices.len {
        let vx = dl.vertices[vi].x;
        let vy = dl.vertices[vi].y;
        let t = kui_ui::clamp01(((vx - x1) * dx + (vy - y1) * dy) / denom);
        dl.vertices[vi].r = r0 + (r1 - r0) * t;
        dl.vertices[vi].g = g0 + (g1 - g0) * t;
        dl.vertices[vi].b = b0 + (b1 - b0) * t;
        dl.vertices[vi].a = 1.0;
        vi += 1;
    }
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn render_highlight_row(
    ui: kui_ui::Ui&,
    segs: const HighlightSegment[:],
    fg: kgpui::Hsla,
    mark_bg: kgpui::Hsla,
) -> kui_ui::El {
    var row = kui_ui::div(ui).flex_row().items_center().overflow_hidden();
    var idx: i64 = 0;
    while idx < segs.len {
        let seg = segs[idx];
        if seg.highlighted {
            row = row.child(
                kui_ui::div(ui)
                    .px_pad(1.5)
                    .rounded(3.0)
                    .bg(mark_bg)
                    .flex_none()
                    .child(
                        kui_ui::text_el(ui, seg.text)
                            .text_size(13.0)
                            .line_height(20.0)
                            .text_color(fg)
                            .whitespace_nowrap()
                    )
            );
        } else {
            row = row.child(
                kui_ui::text_el(ui, seg.text)
                    .flex_none()
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(fg)
                    .whitespace_nowrap()
            );
        }
        idx += 1;
    }
    row
}

fn render_highlighted_text(
    ui: kui_ui::Ui&,
    text: const u8[:],
    query_str: const u8[:],
    fg: kgpui::Hsla,
    mark_bg: kgpui::Hsla,
) -> kui_ui::El {
    let segs = split_highlight_segments(text, query_str);
    if segs.len == 1 && !segs[0].highlighted {
        return kui_ui::text_el(ui, text)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(fg)
            .truncate();
    }
    render_highlight_row(ui, segs, fg, mark_bg)
}

fn render_keycap(ui: kui_ui::Ui&, label: const u8[:], active: bool, p: kui::ProPalette) -> kui_ui::El {
    let fg = if active { p.text } else { p.muted };
    let is_ret = label == "↵" || eq_ascii_ci(label, "enter") || eq_ascii_ci(label, "return");
    var box = kui_ui::div(ui)
        .min_w(20.0)
        .h(20.0)
        .px_pad(5.0)
        .flex_none()
        .rounded(5.0)
        .bg(p.chip)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .justify_center();
    if is_ret {
        box = box.child(kui::pro_svg(ui, ICON_RETURN, 12.0, 24.0, fg));
    } else {
        box = box.child(
            kui_ui::text_el(ui, label)
                .text_size(11.0)
                .line_height(16.0)
                .font_medium()
                .text_color(fg)
                .whitespace_nowrap()
        );
    }
    box
}

fn render_keys_row(ui: kui_ui::Ui&, item: const CommandItem&, active: bool, p: kui::ProPalette) -> kui_ui::El {
    var krow = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0);
    var ki: i64 = 0;
    while ki < item.keys.len {
        krow = krow.child(render_keycap(ui, item.keys[ki], active, p));
        ki += 1;
    }
    krow
}

fn render_lead_visual(ui: kui_ui::Ui&, visual: const CommandVisual&, is_active: bool, p: kui::ProPalette) -> kui_ui::El {
    let icon_fg = if is_active { p.ink } else { p.muted };
    match visual {
        App a => kui::pro_app_tile(ui, a.app_name, 20.0),
        Icon ic => kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, ic.icon, 16.0, icon_fg)),
        AiSpark => {
            let spark_bdr = if p.dark {
                kgpui::hsla(0.0, 0.0, 1.0, 0.09)
            } else {
                kgpui::hsla(0.0, 0.0, 0.0, 0.08)
            };
            kui_ui::div(ui)
                .size(20.0)
                .flex_none()
                .rounded(5.0)
                .bg(p.logo_tile)
                .border_1()
                .border_color(spark_bdr)
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_ai_spark(ui, 13.0))
        },
        HelpCircle => kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_svg(ui, ICON_HELP, 16.0, 24.0, icon_fg)),
    }
}

// 1:1 port of Rust `CmdRowTactile`: 0.11s Slide::snappy press depression + subtle flash.
fn render_cmd_row_tactile(
    ui: kui_ui::Ui&,
    rid: u64,
    pressed: bool,
    dark: bool,
    content: kui_ui::El,
) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let target: f32 = if pressed { 1.0 } else { 0.0 };
    let pid = row_press_eid(rid);
    var amt: f32 = target;
    var moving = false;
    {
        let ps .= ui.state_of(pid);
        if !ps.initialized {
            ps.initialized = true;
            ps.bool_val = pressed;
            ps.primary_slide = kui_ui::slide_snappy(target);
        } else if ps.bool_val != pressed {
            ps.bool_val = pressed;
            if rm {
                ps.primary_slide.reset(target);
            } else {
                ps.primary_slide.duration(target, 0.11, rm);
            }
        }
        if !rm {
            let v, mv = ps.primary_slide.value(rm);
            amt = kui_ui::clamp01(v);
            moving = mv;
        }
    }
    if moving { ui.request_animation_frame(); }

    let flash_bg = if amt > 0.01 {
        if dark {
            kgpui::hsla(0.0, 0.0, 1.0, 0.06 * amt)
        } else {
            kgpui::hsla(0.0, 0.0, 0.0, 0.05 * amt)
        }
    } else {
        kgpui::transparent_black()
    };

    kui_ui::div(ui)
        .size_full()
        .rounded(6.0)
        .bg(flash_bg)
        .relative()
        .top(1.25 * amt)
        .px_pad(8.0 + 2.0 * amt)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(content)
}

fn render_rows_col(
    ui: kui_ui::Ui&,
    base: u64,
    entries: const VisibleEntry[:],
    clamped_active: i64,
    query_str: const u8[:],
    compact: bool,
    pressed_cmd: const u8[:],
    has_last_ran: bool,
    last_ran_id: const u8[:],
    recent_age: f32,
    pill_fill: kgpui::Hsla,
    mark_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let surface = rows_surface_eid(base);
    let active_rid: u64 = if entries.len > 0 {
        row_eid(base, clamped_active, entries[clamped_active].item.id)
    } else {
        0
    };
    let pill_ready = active_rid != 0
        && ui.bounds_of(surface).size.width >= 1.0
        && ui.bounds_of(active_rid).size.height >= 1.0;

    var inner_col = kui_ui::div(ui)
        .id_u64(surface)
        .relative()
        .w_full()
        .flex_col();

    if active_rid != 0 {
        inner_col = inner_col.child(
            kui::pro_pill_indicator(
                ui,
                surface,
                active_rid,
                6.0,
                pill_fill,
                kgpui::transparent_black(),
                false,
            )
        );
    }

    var cur_g: i64 = -1;
    var vi: i64 = 0;
    while vi < entries.len {
        let entry = entries[vi];
        if entry.group_idx != cur_g {
            cur_g = entry.group_idx;
            var head_buf: u8[>..] = [];
            to_upper_utf8(entry.group_label, head_buf);
            inner_col = inner_col.child(
                kui_ui::div(ui)
                    .w_full()
                    .pt(10.0)
                    .pb(4.0)
                    .px_pad(8.0)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, head_buf)
                            .text_size(10.5)
                            .line_height(16.0)
                            .font_medium()
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
            );
        }

        let is_active = vi == clamped_active;
        let rid = row_eid(base, vi, entry.item.id);
        let lead = render_lead_visual(ui, entry.item.visual, is_active, p);
        let name_el = render_highlighted_text(ui, entry.item.label, query_str, p.ink, mark_bg);

        var mid = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(name_el);

        if !compact && entry.item.has_hint && entry.item.hint.len > 0 {
            if entry.is_fallback {
                mid = mid.child(
                    kui_ui::text_el(ui, entry.item.hint)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.muted)
                        .truncate()
                );
            } else {
                mid = mid.child(render_highlighted_text(ui, entry.item.hint, query_str, p.muted, mark_bg));
            }
        }

        var row_inner = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(lead)
            .child(mid);

        if !compact && entry.item.keys.len > 0 {
            row_inner = row_inner.child(render_keys_row(ui, entry.item, is_active, p));
        }

        let exec_flash = has_last_ran
            && last_ran_id == entry.item.id
            && recent_age >= 0.0
            && recent_age < 0.14;
        let is_pressed = (pressed_cmd.len > 0 && pressed_cmd == entry.item.id)
            || ui.is_pressed(rid)
            || exec_flash;

        var row_el = kui_ui::div(ui)
            .id_u64(rid)
            .role(kgpui::Role.ListItem)
            .aria_label(entry.item.label)
            .selected(is_active)
            .relative()
            .w_full()
            .h(36.0)
            .rounded(6.0)
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(render_cmd_row_tactile(ui, rid, is_pressed, p.dark, row_inner));

        if is_active && !pill_ready {
            row_el = row_el.bg(pill_fill);
        }

        inner_col = inner_col.child(row_el);
        vi += 1;
    }
    inner_col
}

fn render_loading_state(
    ui: kui_ui::Ui&,
    base: u64,
    width: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let bar_w = min(560.0, max(120.0, width - 24.0));
    let head_w = min(210.0, max(80.0, width - 64.0));
    kui_ui::div(ui)
        .id_u64(base)
        .busy(true)
        .w_full()
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(card_eid(base))
                .w_full()
                .max_w(600.0)
                .rounded(12.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .shadow(pro_card_shadow_token(p.dark))
                .overflow_hidden()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(48.0)
                        .px_pad(14.0)
                        .border_b_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, head_w, 14.0, 5.0, phase + 0.10))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .p(12.0)
                        .flex_col()
                        .gap(10.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 84.0, 10.0, 4.0, phase + 0.16))
                        .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 32.0, 6.0, phase + 0.22))
                        .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 32.0, 6.0, phase + 0.28))
                        .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 32.0, 6.0, phase + 0.34))
                        .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 32.0, 6.0, phase + 0.40))
                )
        )
}

fn render_empty_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(card_eid(base))
                .w_full()
                .max_w(600.0)
                .rounded(12.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .shadow(pro_card_shadow_token(p.dark))
                .overflow_hidden()
                .child(
                    kui::pro_empty_state(
                        ui,
                        kui::ProIcon.Terminal,
                        kui::tr(ui, "No commands registered", "暂无可用命令"),
                        kui::tr(
                            ui,
                            "Register workspace or integration commands to search and launch them from one bar.",
                            "注册工作区或集成应用命令后即可在此快速检索执行。",
                        ),
                    )
                )
        )
}

// --- Main Render ---

fn render(s: CommandMenu&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let cid = s.id_str();
    let base = kui_ui::eid_hash(cid);
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    // 1. Handle ALL clicks, pointer hover/press, editor input, and keyboard shortcuts BEFORE building UI.
    s.update(ui, base, zh);

    // 2. Measure own card width via ui.bounds_of(...) with Rust compact breakpoint (< 480.0).
    let measured = ui.bounds_of(card_eid(base)).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if measured <= 1.0 {
        ui.request_animation_frame();
    }
    let width: f32 = if measured > 10.0 && !vp_changed {
        measured
    } else if ui.viewport_w > 10.0 {
        min(600.0, ui.viewport_w)
    } else {
        s.measured_width
    };
    s.measured_width = width;
    let compact = width < 480.0;

    if s.loading {
        if !s.skeleton_init {
            s.skeleton_init = true;
            s.skeleton_clock.restart(rm);
        }
        if !rm { ui.request_animation_frame(); }
        let raw_age = if rm { 0.0 } else { s.skeleton_clock.age(rm) };
        let cycles = raw_age / 1.4;
        let phase = cycles - floor(cycles);
        return render_loading_state(ui, base, width, phase, p);
    }

    if s.empty {
        return render_empty_state(ui, base, p);
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let pill_fill = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let mark_bg = if p.dark {
        kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.25)
    } else {
        kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.13)
    };

    // 3. Build post-mutation visible list and clamp active index.
    let query_buf = buf256(s.query());
    let entries = s.visible_entries(zh);
    let clamped_active: i64 = if entries.len == 0 {
        0
    } else {
        min(max(0, s.active_idx), entries.len - 1)
    };
    s.active_idx = clamped_active;

    // 4. Recent execution confirmation window (2.5s) & 0.14s exec flash.
    let now = kui_ui::now_secs();
    let recent_age = (now - s.last_ran_at) as f32;
    let has_recent_done = s.has_last_ran && recent_age >= 0.0 && recent_age < 2.5;
    if has_recent_done && !rm {
        ui.request_animation_frame();
    }

    // 5. Search bar (48px) with real kui::input_line (measured caret, selection highlight, horizontal scroll).
    let ph: const u8[:] = if s.has_placeholder {
        s.placeholder_buf
    } else {
        kui::tr(ui, "Type a command or search…", "输入命令或搜索…")
    };
    let ed_el = kui::input_line(ui, s.editor, ph, 13.0, 22.0, p.ink, p.muted, p.accent_soft);

    var search_bar = kui_ui::div(ui)
        .id_u64(search_row_eid(base))
        .w_full()
        .h(48.0)
        .pl(14.0)
        .pr(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 16.0, p.muted))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .h(22.0)
                .flex_row()
                .items_center()
                .child(ed_el)
        );

    if query_buf.len > 0 {
        search_bar = search_bar.child(
            kui_ui::div(ui)
                .id_u64(clear_btn_eid(base))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear search", "清空搜索"))
                .tab_index(0)
                .size(22.0)
                .flex_none()
                .rounded(7.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
        );
    }
    if !compact {
        search_bar = search_bar.child(
            kui_ui::div(ui)
                .w(22.0)
                .h(20.0)
                .flex_none()
                .rounded(5.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_svg(ui, ICON_RETURN, 12.0, 24.0, p.muted))
        );
    }

    // 6. Scrollable grouped command list (max_h 360px) with pro_pill_indicator & tactile rows.
    let inner_col = render_rows_col(
        ui,
        base,
        entries,
        clamped_active,
        query_buf,
        compact,
        s.pressed_cmd,
        s.has_last_ran,
        s.last_ran_id,
        recent_age,
        pill_fill,
        mark_bg,
        p,
    );
    let list_area = kui_ui::div(ui)
        .id_u64(scroll_eid(base))
        .w_full()
        .max_h(360.0)
        .px_pad(4.0)
        .pb(4.0)
        .overflow_y_scroll()
        .child(inner_col);

    // 7. Footer tray: pro_check_draw(15) + pro_view_transition + pro_swap_label.
    let done_chk = kui::pro_check_draw(ui, footer_chk_eid(base), has_recent_done, 15.0, false, p.green);
    let footer_left = if has_recent_done {
        let full_done = str(kui::tr(ui, "Ran", "已执行"), " ", s.last_ran_label);
        kui::pro_view_transition(
            ui,
            footer_vtx_eid(base),
            1,
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .min_w_0()
                .child(done_chk)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .overflow_hidden()
                        .child(kui::pro_swap_label(ui, footer_lbl_eid(base), full_done, 12.0, p.ink, true))
                )
        )
    } else if !compact {
        kui::pro_view_transition(
            ui,
            footer_vtx_eid(base),
            0,
            kui_ui::div(ui)
                .relative()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .size(0.0)
                        .overflow_hidden()
                        .opacity(0.0)
                        .child(done_chk)
                )
                .child(render_keycap(ui, "Tab", false, p))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "to jump between sections", "跨分组跳转"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        )
    } else {
        kui_ui::div(ui)
            .size(0.0)
            .overflow_hidden()
            .opacity(0.0)
            .child(done_chk)
    };

    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(600.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(search_bar)
        .child(list_area);

    let show_footer = !compact || s.has_last_ran;
    if show_footer {
        var footer = kui_ui::div(ui)
            .id_u64(footer_eid(base))
            .w_full()
            .h(40.0)
            .px_pad(12.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(12.0)
            .child(kui_ui::div(ui).min_w_0().flex_1().child(footer_left));

        if !compact {
            footer = footer.child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(2.0)
                            .child(render_keycap(ui, "⌘", false, p))
                            .child(render_keycap(ui, "K", false, p))
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "to open", "随时唤起"))
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
            );
        }
        card = card.child(footer);
    }

    // Outer container matches Rust `.w_full().flex().justify_center()` with NO extra outer padding.
    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (previews[16] + per-slot unique editor ID) ---

var previews: CommandMenu[16] = [CommandMenu {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("command-menu"); }
    buf48(str("command-menu-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let menu .= previews[slot];
    if kui_ui::begin_demo(ui, str("demo:command_menu:session:", slot)) {
        let sid = preview_slot_id(slot);
        init_menu(menu, sid);
    }
    menu.render(ui)
}
