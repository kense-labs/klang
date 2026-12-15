// Collaborative and AI comment feed with filter pills, `/edit` commands, and `@mentions`.
// 1:1 source-level, visual, animation, editor, and interaction pure-K port of upstream KUI:
//   - registry/src/components/comments_panel.rs
//   - apps/story/src/extra_story/affect_pro.rs ("comments-panel")

namespace kui_comments_panel;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_COMMENTS: i64 = 36;
const MAX_REPLIES: i64 = 8;
const MAX_ENTERING: i64 = 32;
const MAX_FOLDING_OUT: i64 = 32;
const MAX_EVENTS: i64 = 16;

let SVG_SORT_LINES: const u8[:] = "<path d=\"M2.5 4.5h11M4.5 8h7M6.5 11.5h3\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\"></path>";
let SVG_SPIN_ARC: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"5.8\" stroke=\"currentColor\" stroke-opacity=\"0.22\" stroke-width=\"1.5\"></circle><path d=\"M8 2.2A5.8 5.8 0 0 1 13.8 8\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\"></path>";

let MENTION_HANDLES: (const u8[:])[4] = ["@Mara", "@Jonas", "@Lena", "@KenseAI"];

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:comments_panel:slot0",  "demo:comments_panel:slot1",
    "demo:comments_panel:slot2",  "demo:comments_panel:slot3",
    "demo:comments_panel:slot4",  "demo:comments_panel:slot5",
    "demo:comments_panel:slot6",  "demo:comments_panel:slot7",
    "demo:comments_panel:slot8",  "demo:comments_panel:slot9",
    "demo:comments_panel:slot10", "demo:comments_panel:slot11",
    "demo:comments_panel:slot12", "demo:comments_panel:slot13",
    "demo:comments_panel:slot14", "demo:comments_panel:slot15",
];

// --- Deterministic ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn root_eid(id: const u8[:]) -> u64 { kui_ui::eid_hash(id) }
fn measure_eid(base: u64) -> u64 { eid_key(base, "measure-probe") }
fn card_eid(base: u64) -> u64 { eid_key(base, "comments-card") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "loading-card") }
fn empty_card_eid(base: u64) -> u64 { eid_key(base, "empty-card") }
fn restore_comments_eid(base: u64) -> u64 { eid_key(base, "restore-comments") }
fn close_btn_eid(base: u64) -> u64 { eid_key(base, "close-comments-btn") }
fn tab_strip_eid(base: u64) -> u64 { eid_key(base, "filter-pill") }
fn tab_eid(base: u64, flt: CommentFilter) -> u64 { eid_key(base, str("tab-", flt.key())) }
fn tab_cnt_eid(base: u64, flt: CommentFilter) -> u64 { eid_key(base, str("tab-cnt-", flt.key())) }
fn sort_btn_eid(base: u64) -> u64 { eid_key(base, "sort-comments-btn") }
fn sort_pop_eid(base: u64) -> u64 { eid_key(base, "sort-pop") }
fn sort_pop_phase_eid(base: u64) -> u64 { eid_key(base, "sort-pop-phase") }
fn sort_opt_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("sort-opt-", idx)) }
fn sort_chk_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("sort-chk-", idx)) }
fn feed_vtx_eid(base: u64) -> u64 { eid_key(base, "feed-vtx") }
fn feed_scroll_eid(base: u64) -> u64 { eid_key(base, "comments-scroll") }
fn reply_btn_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("reply-btn-", cid)) }
fn resolve_btn_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("res-btn-", cid)) }
fn resolve_chk_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("res-chk-", cid)) }
fn run_edit_eid(base: u64, key_suffix: const u8[:]) -> u64 { eid_key(base, str("run-edit-", key_suffix)) }
fn undo_edit_eid(base: u64, key_suffix: const u8[:]) -> u64 { eid_key(base, str("undo-edit-", key_suffix)) }
fn edit_chk_eid(base: u64, key_suffix: const u8[:]) -> u64 { eid_key(base, str("edit-chk-", key_suffix)) }
fn edit_shim_eid(base: u64, key_suffix: const u8[:]) -> u64 { eid_key(base, str("edit-shim-", key_suffix)) }
fn cmt_fold_phase_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-fold-phase-", cid)) }
fn cmt_fold_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-fold-", cid)) }
fn rep_fold_phase_eid(base: u64, cid: const u8[:], rid: const u8[:]) -> u64 { eid_key(base, str("rep-fold-phase-", cid, "-", rid)) }
fn rep_fold_eid(base: u64, cid: const u8[:], rid: const u8[:]) -> u64 { eid_key(base, str("rep-fold-", cid, "-", rid)) }
fn reply_banner_phase_eid(base: u64) -> u64 { eid_key(base, "reply-target-phase") }
fn reply_banner_fold_eid(base: u64) -> u64 { eid_key(base, "reply-target-fold") }
fn cancel_reply_eid(base: u64) -> u64 { eid_key(base, "cancel-reply") }
fn mention_pop_eid(base: u64) -> u64 { eid_key(base, "mention-pop") }
fn mention_pop_phase_eid(base: u64) -> u64 { eid_key(base, "mention-pop-phase") }
fn pick_mention_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("pick-m-", idx)) }
fn editor_eid(base: u64) -> u64 { eid_key(base, "comment-editor") }
fn editor_hit_eid(base: u64) -> u64 { eid_key(base, "comment-input-hit") }
fn quick_at_eid(base: u64) -> u64 { eid_key(base, "quick-at-btn") }
fn quick_edit_eid(base: u64) -> u64 { eid_key(base, "quick-slash-edit") }
fn send_btn_eid(base: u64) -> u64 { eid_key(base, "send-comment-btn") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "comments-toast") }
fn strike_line_eid(base: u64, key_suffix: const u8[:], word_idx: i64) -> u64 { eid_key(base, str("strike-", key_suffix, "-", word_idx)) }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf24(src: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(src, 24);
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

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(src, 256);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

fn is_blank(raw: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < raw.len {
        if !is_ascii_ws(raw[idx]) { return false; }
        idx += 1;
    }
    true
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn trim_start_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < src.len && is_ascii_ws(src[lo]) { lo += 1; }
    src[lo..src.len]
}

fn eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var idx: i64 = 0;
    while idx < a.len {
        var ca = a[idx];
        var cb = b[idx];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
        idx += 1;
    }
    true
}

fn is_handle_byte(ch: u8) -> bool {
    (ch >= 'a' && ch <= 'z')
        || (ch >= 'A' && ch <= 'Z')
        || (ch >= '0' && ch <= '9')
        || ch == '_'
        || ch == '-'
}

// --- Public Enums, Data Model, Parsers, and Events (1:1 Rust Parity) ---

// Active status filter tab in `CommentsPanel`.
enum CommentFilter {
    Open,
    Resolved,
    All,
}

let FILTER_ALL: CommentFilter[3] = [
    CommentFilter.Open,
    CommentFilter.Resolved,
    CommentFilter.All,
];

fn key(flt: CommentFilter) -> const u8[:] {
    match flt {
        Open => "open",
        Resolved => "resolved",
        All => "all",
    }
}

fn label(flt: CommentFilter, ui: const kui_ui::Ui&) -> const u8[:] {
    match flt {
        Open => kui::tr(ui, "Open", "待处理"),
        Resolved => kui::tr(ui, "Resolved", "已解决"),
        All => kui::tr(ui, "All", "全部"),
    }
}

fn filter_idx(flt: CommentFilter) -> i64 {
    match flt {
        Open => 0,
        Resolved => 1,
        All => 2,
    }
}

fn filter_from_idx(idx: i64) -> CommentFilter {
    if idx == 1 { return CommentFilter.Resolved; }
    if idx == 2 { return CommentFilter.All; }
    CommentFilter.Open
}

// Ordering applied to visible threads in `CommentsPanel`.
enum CommentSort {
    Newest,
    Oldest,
    EditsFirst,
}

let SORT_ALL: CommentSort[3] = [
    CommentSort.Newest,
    CommentSort.Oldest,
    CommentSort.EditsFirst,
];

fn label(srt: CommentSort, ui: const kui_ui::Ui&) -> const u8[:] {
    match srt {
        Newest => kui::tr(ui, "Newest first", "最新优先"),
        Oldest => kui::tr(ui, "Oldest first", "最早优先"),
        EditsFirst => kui::tr(ui, "Runnable /edit first", "/edit 指令优先"),
    }
}

fn sort_idx(srt: CommentSort) -> i64 {
    match srt {
        Newest => 0,
        Oldest => 1,
        EditsFirst => 2,
    }
}

fn sort_from_idx(idx: i64) -> CommentSort {
    if idx == 1 { return CommentSort.Oldest; }
    if idx == 2 { return CommentSort.EditsFirst; }
    CommentSort.Newest
}

// Tokenized body segment used by `tokenize_comment_body`.
enum RichSpan {
    SlashEdit,
    Mention { handle: u8[..48] },
    Word { text: u8[..128] },
}

// Extract the actionable instruction if `text` starts with `/edit`.
// Returns `(instruction, true)` when matched, else `([], false)`.
fn extract_slash_edit(text: const u8[:]) -> u8[..256], bool {
    let trimmed = trim_ws(text);
    if trimmed.len >= 5 && eq_ascii_ci(trimmed[0..5], "/edit") {
        let after = trimmed[5..trimmed.len];
        if after.len == 0 || is_ascii_ws(after[0]) {
            let clean = trim_ws(after);
            if clean.len == 0 {
                return buf256("Apply suggested edit"), true;
            }
            return buf256(clean), true;
        }
    }
    return [], false;
}

// Tokenize comment prose into `/edit` command badges, `@mention` pills, and plain words.
fn tokenize_comment_body(text: const u8[:]) -> RichSpan[>..] {
    var out: RichSpan[>..] = [];
    let trimmed = trim_ws(text);
    let _, is_edit = extract_slash_edit(trimmed);
    var pos: i64 = 0;
    if is_edit {
        out.push(RichSpan.SlashEdit);
        pos = 5;
        while pos < trimmed.len && is_ascii_ws(trimmed[pos]) {
            pos += 1;
        }
    }

    while pos < trimmed.len {
        while pos < trimmed.len && is_ascii_ws(trimmed[pos]) {
            pos += 1;
        }
        if pos >= trimmed.len { break; }
        let tok_start = pos;
        while pos < trimmed.len && !is_ascii_ws(trimmed[pos]) {
            pos += 1;
        }
        let tok_end = pos;

        if trimmed[tok_start] == '@' && tok_end > tok_start + 1 {
            var h_end = tok_start + 1;
            while h_end < tok_end && is_handle_byte(trimmed[h_end]) {
                h_end += 1;
            }
            if h_end > tok_start + 1 {
                out.push(RichSpan.Mention { handle: buf48(trimmed[tok_start..h_end]) });
                if h_end < tok_end {
                    out.push(RichSpan.Word { text: buf128(trimmed[h_end..tok_end]) });
                }
                continue;
            }
        }
        out.push(RichSpan.Word { text: buf128(trimmed[tok_start..tok_end]) });
    }
    out
}

// Reply nested inside a `PanelComment` thread, supporting `@mentions`, `/edit` commands,
// and independent applied / running execution state.
struct CommentReply {
    id: u8[..24] = [],
    author: u8[..48] = [],
    is_ai: bool = false,
    created_at: u8[..24] = [],
    text: u8[..256] = [],
    applied: bool = false,
    running: bool = false,
    run_started_at: f64 = -10.0,
}

fn reply_new(
    id: const u8[:],
    author: const u8[:],
    created_at: const u8[:],
    text: const u8[:],
) -> CommentReply {
    CommentReply {
        id: buf24(id),
        author: buf48(author),
        is_ai: false,
        created_at: buf24(created_at),
        text: buf256(text),
        applied: false,
        running: false,
        run_started_at: -10.0,
    }
}

fn with_ai(r: CommentReply, is_ai: bool) -> CommentReply {
    var out = r;
    out.is_ai = is_ai;
    out
}

fn with_applied(r: CommentReply, applied: bool) -> CommentReply {
    var out = r;
    out.applied = applied;
    out
}

fn has_slash_edit(r: const CommentReply&) -> bool {
    let _, ok = extract_slash_edit(r.text);
    ok
}

// Top-level collaborative or AI comment item in `CommentsPanel`.
struct PanelComment {
    id: u8[..24] = [],
    author: u8[..48] = [],
    is_ai: bool = false,
    created_at: u8[..24] = [],
    has_anchor: bool = false,
    anchor: u8[..48] = [],
    text: u8[..256] = [],
    resolved: bool = false,
    applied: bool = false,
    running: bool = false,
    run_started_at: f64 = -10.0,
    replies: CommentReply[..8] = [],
}

fn comment_new(
    id: const u8[:],
    author: const u8[:],
    created_at: const u8[:],
    text: const u8[:],
) -> PanelComment {
    PanelComment {
        id: buf24(id),
        author: buf48(author),
        is_ai: false,
        created_at: buf24(created_at),
        has_anchor: false,
        anchor: [],
        text: buf256(text),
        resolved: false,
        applied: false,
        running: false,
        run_started_at: -10.0,
        replies: [],
    }
}

fn with_ai(c: PanelComment, is_ai: bool) -> PanelComment {
    var out = c;
    out.is_ai = is_ai;
    out
}

fn with_anchor(c: PanelComment, anchor: const u8[:]) -> PanelComment {
    var out = c;
    out.has_anchor = anchor.len > 0;
    out.anchor = buf48(anchor);
    out
}

fn with_resolved(c: PanelComment, resolved: bool) -> PanelComment {
    var out = c;
    out.resolved = resolved;
    out
}

fn with_applied(c: PanelComment, applied: bool) -> PanelComment {
    var out = c;
    out.applied = applied;
    out
}

fn with_replies(c: PanelComment, replies: const CommentReply[:]) -> PanelComment {
    var out = c;
    out.replies.resize(0);
    let n = min(replies.len, MAX_REPLIES);
    var idx: i64 = 0;
    while idx < n {
        out.replies.push(replies[idx]);
        idx += 1;
    }
    out
}

fn has_slash_edit(c: const PanelComment&) -> bool {
    let _, self_edit = extract_slash_edit(c.text);
    if self_edit { return true; }
    var ri: i64 = 0;
    while ri < c.replies.len {
        let _, rep_edit = extract_slash_edit(c.replies[ri].text);
        if rep_edit { return true; }
        ri += 1;
    }
    false
}

fn has_running_reply(c: const PanelComment&) -> bool {
    var ri: i64 = 0;
    while ri < c.replies.len {
        if c.replies[ri].running { return true; }
        ri += 1;
    }
    false
}

// Seeded collaborative + AI default comments matching Rust `default_comments()`.
fn default_comments() -> PanelComment[..36] {
    var out: PanelComment[..36] = [];

    let r1_arr: CommentReply[1] = [
        reply_new(
            "r1",
            "Jonas Weber",
            "1m ago",
            "/edit Rename every \"customers\" to \"members\" across the pricing cards.",
        ),
    ];
    out.push(
        comment_new(
            "c1",
            "Mara Lindqvist",
            "2m ago",
            "Should we align the tier terminology for @Jonas before publishing?",
        )
        .with_anchor("Pricing hero")
        .with_replies(r1_arr)
    );

    out.push(
        comment_new(
            "c2",
            "Theo Brandt",
            "9m ago",
            "/edit Shorten every FAQ answer to two crisp sentences for @Lena.",
        )
        .with_anchor("FAQ section")
    );

    let r2_arr: CommentReply[1] = [
        reply_new(
            "r2",
            "Lena Hart",
            "11m ago",
            "/edit Upgrade secondary enterprise badge contrast to WCAG AA.",
        )
        .with_applied(true),
    ];
    out.push(
        comment_new(
            "c3",
            "Kense AI",
            "14m ago",
            "Spotted 2 badge contrast issues in the comparison table for @Mara.",
        )
        .with_ai(true)
        .with_anchor("Comparison matrix")
        .with_replies(r2_arr)
    );

    out.push(
        comment_new(
            "c4",
            "Sofia Marin",
            "26m ago",
            "The responsive illustrations look crisp on narrow viewports.",
        )
        .with_resolved(true)
    );

    out
}

// Typed events emitted by `CommentsPanel`.
enum CommentsPanelEvent {
    FilterChanged { filter: CommentFilter },
    SortChanged { sort: CommentSort },
    RunEdit {
        comment_id: u8[..24],
        has_reply_id: bool,
        reply_id: u8[..24],
        instruction: u8[..256],
    },
    UndoEdit {
        comment_id: u8[..24],
        has_reply_id: bool,
        reply_id: u8[..24],
    },
    ResolveChanged { id: u8[..24], resolved: bool },
    CommentAdded { id: u8[..24], text: u8[..256] },
    ReplyAdded { comment_id: u8[..24], reply_id: u8[..24], text: u8[..256] },
    CloseRequested,
}

// Motion transition bookkeeping entries.
struct EnteringEntry {
    key: u8[..64] = [],
    ready: bool = false,
}

struct FoldingOutEntry {
    id: u8[..24] = [],
    started_at: f64 = -10.0,
}

// --- CommentsPanel Stateful Reusable Component ---

struct CommentsPanel {
    id_buf: u8[..48] = [],
    has_custom_title: bool = false,
    title_buf: u8[..64] = [],
    current_user: u8[..48] = [],
    comments: PanelComment[..36] = [],
    entering: EnteringEntry[..32] = [],
    folding_out: FoldingOutEntry[..32] = [],
    filter: CommentFilter = CommentFilter.Open,
    sort: CommentSort = CommentSort.Newest,
    sort_menu_open: bool = false,
    sort_cursor: i64 = 0,
    show_close: bool = true,
    has_replying_to: bool = false,
    replying_to_id: u8[..24] = [],
    replying_to_author: u8[..48] = [],
    last_replying_author: u8[..48] = [],
    mention_picker_open: bool = false,
    editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    editor_focused: bool = false,
    next_seq: i64 = 10,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 420.0,
    boot_at: f64 = 0.0,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    events: CommentsPanelEvent[..16] = [],
}

fn new(id: const u8[:] = "comments-panel") -> CommentsPanel {
    let clean_id: const u8[:] = if id.len > 0 { id } else { "comments-panel" };
    let base = root_eid(clean_id);
    CommentsPanel {
        id_buf: buf48(clean_id),
        has_custom_title: false,
        title_buf: buf64("Comments"),
        current_user: buf48("Lena Hart"),
        comments: default_comments(),
        entering: [],
        folding_out: [],
        filter: CommentFilter.Open,
        sort: CommentSort.Newest,
        sort_menu_open: false,
        sort_cursor: 0,
        show_close: true,
        has_replying_to: false,
        replying_to_id: [],
        replying_to_author: [],
        last_replying_author: [],
        mention_picker_open: false,
        editor: kui::Editor {
            id: editor_eid(base),
            mode: kui::InputMode.Single,
            placeholder: "Add a comment, @mention, or /edit…",
            ..
        },
        editor_focused: false,
        next_seq: 10,
        loading: false,
        empty: false,
        measured_width: 420.0,
        boot_at: kui_ui::now_secs(),
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        events: [],
    }
}

fn with_title(cp: CommentsPanel, title: const u8[:]) -> CommentsPanel {
    var out = cp;
    out.has_custom_title = true;
    out.title_buf = buf64(title);
    out
}

fn with_current_user(cp: CommentsPanel, user: const u8[:]) -> CommentsPanel {
    var out = cp;
    out.current_user = buf48(user);
    out
}

fn with_comments(cp: CommentsPanel, items: const PanelComment[:]) -> CommentsPanel {
    var out = cp;
    out.comments.resize(0);
    let n = min(items.len, MAX_COMMENTS);
    var idx: i64 = 0;
    while idx < n {
        out.comments.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_filter(cp: CommentsPanel, flt: CommentFilter) -> CommentsPanel {
    var out = cp;
    out.filter = flt;
    out
}

fn with_sort(cp: CommentsPanel, srt: CommentSort) -> CommentsPanel {
    var out = cp;
    out.sort = srt;
    out.sort_cursor = sort_idx(srt);
    out
}

fn with_close_button(cp: CommentsPanel, show: bool) -> CommentsPanel {
    var out = cp;
    out.show_close = show;
    out
}

fn with_loading(cp: CommentsPanel, loading: bool) -> CommentsPanel {
    var out = cp;
    out.loading = loading;
    out
}

fn with_empty(cp: CommentsPanel, empty: bool) -> CommentsPanel {
    var out = cp;
    out.empty = empty;
    out
}

// --- Event Log & Toast Helpers ---

fn push_event(cp: CommentsPanel&, ev: CommentsPanelEvent) {
    if cp.events.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < cp.events.len {
            cp.events[idx - 1] = cp.events[idx];
            idx += 1;
        }
        cp.events.resize(cp.events.len - 1);
    }
    cp.events.push(ev);
}

fn clear_events(cp: CommentsPanel&) {
    cp.events.resize(0);
}

fn show_toast(cp: CommentsPanel&, msg: const u8[:]) {
    cp.toast_msg = buf96(msg);
    cp.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Domain Queries & Mutations ---

// Return `(open_count, resolved_count, total_count)` across all threads.
fn counts(cp: const CommentsPanel&) -> i64, i64, i64 {
    var resolved: i64 = 0;
    var idx: i64 = 0;
    while idx < cp.comments.len {
        if cp.comments[idx].resolved { resolved += 1; }
        idx += 1;
    }
    let total = cp.comments.len;
    return max(0, total - resolved), resolved, total;
}

fn find_comment_idx(cp: const CommentsPanel&, id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < cp.comments.len {
        if bytes_eq(cp.comments[idx].id, id) { return idx; }
        idx += 1;
    }
    -1
}

fn find_reply_idx(c: const PanelComment&, rid: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < c.replies.len {
        if bytes_eq(c.replies[idx].id, rid) { return idx; }
        idx += 1;
    }
    -1
}

fn remove_folding_out(cp: CommentsPanel&, id: const u8[:]) {
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < cp.folding_out.len {
        if !bytes_eq(cp.folding_out[src].id, id) {
            if dst != src { cp.folding_out[dst] = cp.folding_out[src]; }
            dst += 1;
        }
        src += 1;
    }
    cp.folding_out.resize(dst);
}

fn is_folding_out_id(entries: const FoldingOutEntry[:], id: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < entries.len {
        if bytes_eq(entries[idx].id, id) { return true; }
        idx += 1;
    }
    false
}

fn is_entering_closed(keys: const u8[..64][:], target: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < keys.len {
        if bytes_eq(keys[idx], target) { return true; }
        idx += 1;
    }
    false
}

fn record_entering(cp: CommentsPanel&, key_str: const u8[:]) {
    if cp.entering.len >= MAX_ENTERING {
        var idx: i64 = 1;
        while idx < cp.entering.len {
            cp.entering[idx - 1] = cp.entering[idx];
            idx += 1;
        }
        cp.entering.resize(cp.entering.len - 1);
    }
    cp.entering.push(EnteringEntry { key: buf64(key_str), ready: false });
}

// Switch the active filter tab (`Open`, `Resolved`, `All`).
fn set_filter(cp: CommentsPanel&, flt: CommentFilter) {
    if cp.filter != flt {
        cp.filter = flt;
        cp.folding_out.resize(0);
        cp.push_event(CommentsPanelEvent.FilterChanged { filter: flt });
    }
}

// Switch the active sort mode (`Newest`, `Oldest`, `EditsFirst`).
fn set_sort(cp: CommentsPanel&, srt: CommentSort) {
    cp.sort_menu_open = false;
    cp.sort_cursor = sort_idx(srt);
    if cp.sort != srt {
        cp.sort = srt;
        cp.push_event(CommentsPanelEvent.SortChanged { sort: srt });
    }
}

// Toggle the resolved state of a comment thread by id.
fn toggle_resolve(cp: CommentsPanel&, id: const u8[:], reduced: bool = false, zh: bool = false) {
    let ci = cp.find_comment_idx(id);
    if ci < 0 { return; }
    let next_res = !cp.comments[ci].resolved;
    cp.comments[ci].resolved = next_res;
    let cid = cp.comments[ci].id;

    let leaves_filter = (next_res && cp.filter == CommentFilter.Open)
        || (!next_res && cp.filter == CommentFilter.Resolved);
    cp.remove_folding_out(cid);
    if leaves_filter && !reduced && cp.folding_out.len < MAX_FOLDING_OUT {
        cp.folding_out.push(FoldingOutEntry { id: cid, started_at: kui_ui::now_secs() });
    }

    if next_res {
        cp.show_toast(if zh { "已标记为已解决" } else { "Marked thread resolved" });
    } else {
        cp.show_toast(if zh { "已重新打开评论" } else { "Reopened thread" });
    }
    cp.push_event(CommentsPanelEvent.ResolveChanged { id: cid, resolved: next_res });
}

fn mark_edit_applied(cp: CommentsPanel&, comment_id: const u8[:], reply_id: const u8[:], applied: bool) {
    let ci = cp.find_comment_idx(comment_id);
    if ci < 0 { return; }
    if reply_id.len > 0 {
        let ri = find_reply_idx(cp.comments[ci], reply_id);
        if ri >= 0 {
            cp.comments[ci].replies[ri].applied = applied;
            cp.comments[ci].replies[ri].running = false;
        }
    } else {
        cp.comments[ci].applied = applied;
        cp.comments[ci].running = false;
    }
}

// Trigger a runnable `/edit` command on a comment (`reply_id == ""`) or reply (`reply_id != ""`).
fn run_slash_edit(
    cp: CommentsPanel&,
    comment_id: const u8[:],
    reply_id: const u8[:],
    instruction: const u8[:],
    reduced: bool = false,
) {
    let ci = cp.find_comment_idx(comment_id);
    if ci >= 0 {
        if reply_id.len > 0 {
            let ri = find_reply_idx(cp.comments[ci], reply_id);
            if ri >= 0 {
                if reduced {
                    cp.comments[ci].replies[ri].running = false;
                    cp.comments[ci].replies[ri].applied = true;
                } else if !cp.comments[ci].replies[ri].running {
                    cp.comments[ci].replies[ri].running = true;
                    cp.comments[ci].replies[ri].run_started_at = kui_ui::now_secs();
                }
            }
        } else {
            if reduced {
                cp.comments[ci].running = false;
                cp.comments[ci].applied = true;
            } else if !cp.comments[ci].running {
                cp.comments[ci].running = true;
                cp.comments[ci].run_started_at = kui_ui::now_secs();
            }
        }
    }
    cp.push_event(CommentsPanelEvent.RunEdit {
        comment_id: buf24(comment_id),
        has_reply_id: reply_id.len > 0,
        reply_id: buf24(reply_id),
        instruction: buf256(instruction),
    });
}

// Revert an applied `/edit` command back to runnable `Idle` state.
fn undo_slash_edit(cp: CommentsPanel&, comment_id: const u8[:], reply_id: const u8[:]) {
    cp.mark_edit_applied(comment_id, reply_id, false);
    cp.push_event(CommentsPanelEvent.UndoEdit {
        comment_id: buf24(comment_id),
        has_reply_id: reply_id.len > 0,
        reply_id: buf24(reply_id),
    });
}

// Insert a new top-level comment at TOP (index 0). Switches from `Resolved` to `Open` when needed.
fn add_comment(
    cp: CommentsPanel&,
    text: const u8[:],
    reduced: bool = false,
    zh: bool = false,
) -> u8[..24], bool {
    let clean = trim_ws(text);
    if clean.len == 0 { return [], false; }

    let cid = buf24(str("c", cp.next_seq));
    cp.next_seq += 1;

    let created = if zh { "刚刚" } else { "Just now" };
    let item = comment_new(cid, cp.current_user, created, clean);

    // Insert at index 0 (newest at top), preserving capacity >= 32.
    if cp.comments.len >= MAX_COMMENTS {
        cp.comments.resize(MAX_COMMENTS - 1);
    }
    cp.comments.push(item);
    var shift = cp.comments.len - 1;
    while shift > 0 {
        cp.comments[shift] = cp.comments[shift - 1];
        shift -= 1;
    }
    cp.comments[0] = item;

    if !reduced {
        cp.record_entering(cid);
    }
    if cp.filter == CommentFilter.Resolved {
        cp.filter = CommentFilter.Open;
        cp.folding_out.resize(0);
    }
    cp.push_event(CommentsPanelEvent.CommentAdded { id: cid, text: buf256(clean) });
    return cid, true;
}

// Append a new reply to an existing comment thread. Reopens the thread if it was resolved.
fn add_reply(
    cp: CommentsPanel&,
    comment_id: const u8[:],
    text: const u8[:],
    reduced: bool = false,
    zh: bool = false,
) -> u8[..24], bool {
    let clean = trim_ws(text);
    if clean.len == 0 { return [], false; }
    let ci = cp.find_comment_idx(comment_id);
    if ci < 0 { return [], false; }
    if cp.comments[ci].replies.len >= MAX_REPLIES { return [], false; }

    let rid = buf24(str("r", cp.next_seq));
    cp.next_seq += 1;

    let created = if zh { "刚刚" } else { "Just now" };
    cp.comments[ci].replies.push(reply_new(rid, cp.current_user, created, clean));

    if cp.comments[ci].resolved {
        cp.comments[ci].resolved = false;
        cp.remove_folding_out(comment_id);
    }
    if !reduced {
        cp.record_entering(str("rep-", comment_id, "-", rid));
    }
    cp.push_event(CommentsPanelEvent.ReplyAdded {
        comment_id: buf24(comment_id),
        reply_id: rid,
        text: buf256(clean),
    });
    return rid, true;
}

// Insert `@mention` (append cleanly) or `/edit` (deduplicated prefix) into persistent composer and focus editor.
fn insert_composer_prefix(cp: CommentsPanel&, token: const u8[:], ui: kui_ui::Ui&) {
    let cur = kui::text_value(cp.editor);
    var next: u8[..256] = [];
    if bytes_eq(token, "/edit") {
        let _, already_edit = extract_slash_edit(cur);
        if already_edit {
            next = buf256(cur);
        } else if is_blank(cur) {
            next = buf256("/edit ");
        } else {
            next = buf256(str("/edit ", trim_start_ws(cur)));
        }
    } else {
        if cur.len == 0 || cur[cur.len - 1] == ' ' {
            next = buf256(str(cur, token, " "));
        } else {
            next = buf256(str(cur, " ", token, " "));
        }
    }
    kui::set_text(cp.editor, next);
    ui.set_focus(cp.editor.id, false);
    cp.editor_focused = true;
    cp.mention_picker_open = false;
    cp.sort_menu_open = false;
}

fn submit_composer(cp: CommentsPanel&, ui: kui_ui::Ui&, reduced: bool) {
    let raw = trim_ws(kui::text_value(cp.editor));
    if raw.len == 0 { return; }
    let text_copy = buf256(raw);
    kui::set_text(cp.editor, "");
    cp.mention_picker_open = false;
    cp.sort_menu_open = false;

    if cp.has_replying_to {
        let target_cid = cp.replying_to_id;
        cp.has_replying_to = false;
        cp.replying_to_id.resize(0);
        cp.replying_to_author.resize(0);
        let _, ok = cp.add_reply(target_cid, text_copy, reduced, ui.chinese);
        if ok { return; }
    }

    let _, _ = cp.add_comment(text_copy, reduced, ui.chinese);
}

fn settle_running_edits(cp: CommentsPanel&, ui: kui_ui::Ui&, now: f64, reduced: bool) {
    var any_running = false;
    var any_finished = false;
    var ci: i64 = 0;
    while ci < cp.comments.len {
        if cp.comments[ci].running {
            if reduced || (now - cp.comments[ci].run_started_at) >= 0.68 {
                cp.comments[ci].running = false;
                cp.comments[ci].applied = true;
                any_finished = true;
            } else {
                any_running = true;
            }
        }
        var ri: i64 = 0;
        while ri < cp.comments[ci].replies.len {
            if cp.comments[ci].replies[ri].running {
                if reduced || (now - cp.comments[ci].replies[ri].run_started_at) >= 0.68 {
                    cp.comments[ci].replies[ri].running = false;
                    cp.comments[ci].replies[ri].applied = true;
                    any_finished = true;
                } else {
                    any_running = true;
                }
            }
            ri += 1;
        }
        ci += 1;
    }
    if any_finished {
        cp.show_toast(kui::tr(ui, "Applied /edit change", "已成功执行 /edit 修改"));
    }
    if any_running && !reduced {
        ui.request_animation_frame();
    }
}

fn prune_folding_out(cp: CommentsPanel&, ui: kui_ui::Ui&, now: f64, reduced: bool) {
    if reduced {
        cp.folding_out.resize(0);
        return;
    }
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < cp.folding_out.len {
        if (now - cp.folding_out[src].started_at) < 0.28 {
            if dst != src { cp.folding_out[dst] = cp.folding_out[src]; }
            dst += 1;
        }
        src += 1;
    }
    cp.folding_out.resize(dst);
    if cp.folding_out.len > 0 {
        ui.request_animation_frame();
    }
}

fn build_visible_indices(
    comments: const PanelComment[:],
    folding_out: const FoldingOutEntry[:],
    flt: CommentFilter,
    srt: CommentSort,
) -> i64[..36] {
    var vis: i64[..36] = [];
    var ci: i64 = 0;
    while ci < comments.len {
        let in_flt = match flt {
            Open => !comments[ci].resolved,
            Resolved => comments[ci].resolved,
            All => true,
        };
        if in_flt || is_folding_out_id(folding_out, comments[ci].id) {
            vis.push(ci);
        }
        ci += 1;
    }

    match srt {
        Newest => {},
        Oldest => {
            var lo: i64 = 0;
            var hi: i64 = vis.len - 1;
            while lo < hi {
                let tmp = vis[lo];
                vis[lo] = vis[hi];
                vis[hi] = tmp;
                lo += 1;
                hi -= 1;
            }
        },
        EditsFirst => {
            var ordered: i64[..36] = [];
            var pass: i64 = 0;
            while pass < 2 {
                var vi: i64 = 0;
                while vi < vis.len {
                    let idx = vis[vi];
                    let has_ed = comments[idx].has_slash_edit();
                    if (pass == 0 && has_ed) || (pass == 1 && !has_ed) {
                        ordered.push(idx);
                    }
                    vi += 1;
                }
                pass += 1;
            }
            vis = ordered;
        },
    }
    vis
}

// --- Shared Visual & Tactile Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn shadow_xs_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.24), kui_ui::point(0.0, 1.0), 2.0, 0.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.06), kui_ui::point(0.0, 1.0), 2.0, 0.0)
}

fn build_tactile_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .child(content);

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_tactile_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov);
    let icon_sz = max(13.0, side * 0.52) * (if rm { 1.0 } else { 1.0 - 0.05 * prs });
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(side)
        .flex_none()
        .rounded(6.0)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .child(kui::pro_icon(ui, icon, icon_sz, fg_c))
        )
}

// --- Loop-Bearing Slice Render Helpers (libtcc -O2 Safe) ---

fn render_rich_spans(
    ui: kui_ui::Ui&,
    base: u64,
    key_suffix: const u8[:],
    spans: const RichSpan[:],
    resolved: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var wrap = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(3.5)
        .gap_y(2.0);

    var idx: i64 = 0;
    while idx < spans.len {
        match spans[idx] {
            SlashEdit => {
                wrap = wrap.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .h(18.0)
                        .px_pad(5.5)
                        .rounded(4.0)
                        .bg(p.purple.opacity(0.14))
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, "/edit")
                                .text_size(11.0)
                                .font_semibold()
                                .text_color(p.purple)
                                .whitespace_nowrap()
                        )
                );
            },
            Mention m => {
                wrap = wrap.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .h(18.0)
                        .px_pad(5.0)
                        .rounded(4.0)
                        .bg(p.accent_soft)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, m.handle)
                                .text_size(11.5)
                                .font_medium()
                                .text_color(p.blue)
                                .whitespace_nowrap()
                        )
                );
            },
            Word w => {
                if resolved {
                    wrap = wrap.child(
                        kui_ui::div(ui)
                            .relative()
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, w.text)
                                    .text_size(13.0)
                                    .line_height(19.5)
                                    .text_color(p.muted)
                                    .whitespace_nowrap()
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(strike_line_eid(base, key_suffix, idx))
                                    .absolute()
                                    .left(0.0)
                                    .right(0.0)
                                    .top(9.5)
                                    .h(1.0)
                                    .bg(p.muted.opacity(0.85))
                            )
                    );
                } else {
                    wrap = wrap.child(
                        kui_ui::text_el(ui, w.text)
                            .flex_none()
                            .text_size(13.0)
                            .line_height(19.5)
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    );
                }
            },
        }
        idx += 1;
    }
    wrap
}

fn render_rich_body(
    ui: kui_ui::Ui&,
    base: u64,
    key_suffix: const u8[:],
    text: const u8[:],
    resolved: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let spans = tokenize_comment_body(text);
    render_rich_spans(ui, base, key_suffix, spans, resolved, p)
}

fn render_slash_action_row(
    ui: kui_ui::Ui&,
    base: u64,
    key_suffix: const u8[:],
    is_running: bool,
    applied: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .mt(7.0)
        .flex_row()
        .items_center()
        .gap(8.0);

    if is_running {
        row = row.child(
            kui_ui::div(ui)
                .h(26.0)
                .px_pad(9.0)
                .rounded(6.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_svg(ui, SVG_SPIN_ARC, 13.0, 16.0, p.blue))
                .child(kui::pro_shimmer_text(
                    ui,
                    edit_shim_eid(base, key_suffix),
                    kui::tr(ui, "Applying edit…", "正在应用修改…"),
                    p.muted,
                    p.strong,
                    12.0,
                    16.0,
                ))
        );
    } else if applied {
        let applied_pill = kui_ui::div(ui)
            .h(26.0)
            .px_pad(9.0)
            .rounded(6.0)
            .bg(p.green_soft)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_check_draw(ui, edit_chk_eid(base, key_suffix), true, 13.0, false, p.green))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Edit applied", "已应用修改"))
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.green_ink)
                    .whitespace_nowrap()
            );

        let undo_btn = build_tactile_btn(
            ui,
            undo_edit_eid(base, key_suffix),
            kui::tr(ui, "Undo edit", "撤销修改"),
            5.0,
            kgpui::transparent_black(),
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .h(24.0)
                .px_pad(6.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销"))
                        .text_size(12.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        );

        row = row.child(applied_pill).child(undo_btn);
    } else {
        let run_btn = build_tactile_btn(
            ui,
            run_edit_eid(base, key_suffix),
            kui::tr(ui, "Run edit", "执行修改"),
            6.0,
            p.card,
            p.hover,
            p.line_strong,
            p.line_strong,
            false,
            kui_ui::div(ui)
                .h(27.0)
                .pl(8.0)
                .pr(10.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Play, 12.0, p.blue))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Run edit", "执行 /edit"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        )
        .shadow(shadow_xs_token(p.dark));

        row = row.child(run_btn);
    }
    row
}

fn render_filter_tabs(
    ui: kui_ui::Ui&,
    base: u64,
    active_filter: CommentFilter,
    tab_counts: const i64[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let surf_id = tab_strip_eid(base);
    let sel_id = tab_eid(base, active_filter);
    let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

    var strip = kui_ui::div(ui)
        .id_u64(surf_id)
        .role(kgpui::Role.TabList)
        .aria_label(kui::tr(ui, "Filter comments", "筛选评论"))
        .relative()
        .p(3.0)
        .rounded(8.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            surf_id,
            sel_id,
            6.0,
            p.card,
            p.line,
            true,
        ));

    var fi: i64 = 0;
    while fi < 3 {
        let flt = FILTER_ALL[fi];
        let teid = tab_eid(base, flt);
        let sel = active_filter == flt;
        let hov = ui.is_hovered(teid);
        let lbl = flt.label(ui);
        let cnt = if fi < tab_counts.len { tab_counts[fi] } else { 0 };
        let cnt_str = buf24(str(cnt));
        let aria = buf64(str(lbl, " (", cnt, ")"));
        let press_dy: f32 = if !rm && ui.control_pressed(teid) { 0.75 } else { 0.0 };

        let badge = kui_ui::div(ui)
            .min_w(16.0)
            .h(16.0)
            .px_pad(4.0)
            .rounded(4.0)
            .bg(if sel { p.chip } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_swap_label(
                ui,
                tab_cnt_eid(base, flt),
                cnt_str,
                10.5,
                if sel { p.ink } else { p.faint },
                true,
            ));

        var tab = kui_ui::div(ui)
            .id_u64(teid)
            .role(kgpui::Role.Tab)
            .aria_label(aria)
            .selected(sel)
            .tab_index(0)
            .relative()
            .top(press_dy)
            .flex_none()
            .h(26.0)
            .px_pad(9.0)
            .rounded(6.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(
                kui_ui::text_el(ui, lbl)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(if sel { p.strong } else if hov { p.ink } else { p.text })
                    .whitespace_nowrap()
            )
            .child(badge);

        if sel && !pill_ready {
            tab = tab.bg(p.card).border_1().border_color(p.line).shadow_sm();
        }
        strip = strip.child(tab);
        fi += 1;
    }
    strip
}

fn render_sort_popover(
    ui: kui_ui::Ui&,
    base: u64,
    active_sort: CommentSort,
    sort_cursor: i64,
    pop_amt: f32,
    card_w: f32,
    interactive: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let menu_w = min(220.0, max(184.0, card_w - 28.0));
    let dy = 5.0 * (1.0 - pop_amt);
    var menu = kui_ui::div(ui)
        .role(kgpui::Role.ListBox)
        .aria_label(kui::tr(ui, "Sort comments", "评论排序"))
        .overlay()
        .absolute()
        .z_index(28)
        .top(46.0 + dy)
        .right(14.0)
        .w(menu_w)
        .opacity(pop_amt)
        .p(4.0)
        .rounded(8.0)
        .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(2.0);
    if interactive {
        menu = menu.id_u64(sort_pop_eid(base));
    }

    var si: i64 = 0;
    while si < 3 {
        let opt = SORT_ALL[si];
        let opt_id = sort_opt_eid(base, si);
        let opt_lbl = opt.label(ui);
        let active = opt == active_sort;
        let hov = interactive && (ui.is_hovered(opt_id) || (sort_cursor == si && ui.is_focused(opt_id)));

        var row = kui_ui::div(ui)
            .role(kgpui::Role.ListBoxOption)
            .aria_label(opt_lbl)
            .selected(active)
            .w_full()
            .h(28.0)
            .px_pad(8.0)
            .rounded(6.0)
            .bg(if hov { p.hover } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, opt_lbl)
                    .text_size(12.5)
                    .text_color(p.ink)
                    .whitespace_nowrap()
            )
            .child(kui::pro_check_draw(ui, sort_chk_eid(base, si), active, 13.0, false, p.blue));

        if interactive {
            row = row.id_u64(opt_id).tab_index(0).hover_bg(p.hover).cursor_pointer().focus_ring(p.focus);
        }

        menu = menu.child(row);
        si += 1;
    }
    menu
}

fn render_mention_popover(
    ui: kui_ui::Ui&,
    base: u64,
    handles: const u8[:][:],
    pop_amt: f32,
    card_w: f32,
    interactive: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let pop_w = max(210.0, card_w - 24.0);
    let dy = 5.0 * (1.0 - pop_amt);
    var row = kui_ui::div(ui)
        .role(kgpui::Role.ListBox)
        .aria_label(kui::tr(ui, "Insert @mention", "插入 @提及"))
        .overlay()
        .absolute()
        .z_index(28)
        .bottom(46.0 - dy)
        .left(12.0)
        .w(pop_w)
        .opacity(pop_amt)
        .px_pad(10.0)
        .py_pad(7.0)
        .rounded(8.0)
        .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);
    if interactive {
        row = row.id_u64(mention_pop_eid(base));
    }

    var hi: i64 = 0;
    while hi < handles.len {
        let h = handles[hi];
        let heid = pick_mention_eid(base, hi);
        let hov = interactive && ui.is_hovered(heid);
        let press_dy: f32 = if interactive && !rm && ui.control_pressed(heid) { 0.75 } else { 0.0 };
        var chip = kui_ui::div(ui)
            .role(kgpui::Role.Button)
            .aria_label(h)
            .relative()
            .top(press_dy)
            .flex_none()
            .h(22.0)
            .px_pad(7.0)
            .rounded(5.0)
            .bg(if hov { p.blue.opacity(0.20) } else { p.accent_soft })
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, h)
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.blue)
                    .whitespace_nowrap()
            );
        if interactive {
            chip = chip.id_u64(heid).tab_index(0).cursor_pointer().focus_ring(p.focus);
        }
        row = row.child(chip);
        hi += 1;
    }
    row
}

fn render_replies_col(
    ui: kui_ui::Ui&,
    base: u64,
    cid: const u8[:],
    parent_resolved: bool,
    replies: const CommentReply[:],
    entering_closed: const u8[..64][:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let bdr_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.12) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.10) };
    var col = kui_ui::div(ui)
        .ml(11.0)
        .mt(7.0)
        .pl(19.0)
        .border_l_1()
        .border_color(bdr_c)
        .flex_col()
        .gap(8.0);

    var ri: i64 = 0;
    while ri < replies.len {
        let rep = replies[ri];
        let rep_key = buf64(str("rep-", cid, "-", rep.id));
        let suffix = buf64(str(cid, "-", rep.id));
        let rep_open = !is_entering_closed(entering_closed, rep_key);
        let rep_amt = kui::pro_phase(ui, rep_fold_phase_eid(base, cid, rep.id), rep_open, 0.26, 0.24);

        let rep_av = if rep.is_ai {
            kui::agent_avatar(ui, "claude", 18.0, p.blue, rep.running)
        } else {
            kui::pro_person_avatar(ui, rep.author, 18.0)
        };

        var rbody = kui_ui::div(ui)
            .pl(24.0)
            .mt(2.0)
            .flex_col()
            .child(render_rich_body(ui, base, suffix, rep.text, parent_resolved, p));

        let _, has_ed = extract_slash_edit(rep.text);
        if has_ed {
            rbody = rbody.child(render_slash_action_row(ui, base, suffix, rep.running, rep.applied, p, rm));
        }

        let rep_node = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(rep_av)
                    .child(
                        kui_ui::text_el(ui, rep.author)
                            .min_w_0()
                            .flex_shrink(1.0)
                            .truncate()
                            .whitespace_nowrap()
                            .text_size(12.0)
                            .font_semibold()
                            .text_color(p.strong)
                    )
                    .child(kui_ui::div(ui).flex_1().min_w_0())
                    .child(
                        kui_ui::text_el(ui, rep.created_at)
                            .flex_none()
                            .text_size(11.0)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
            )
            .child(rbody);

        col = col.child(kui::pro_fold(ui, rep_fold_eid(base, cid, rep.id), rep_amt, 60.0, rep_node));
        ri += 1;
    }
    col
}

fn render_feed_items(
    ui: kui_ui::Ui&,
    base: u64,
    comments: const PanelComment[:],
    vis_indices: const i64[:],
    folding_out: const FoldingOutEntry[:],
    entering_closed: const u8[..64][:],
    compact: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var list = kui_ui::div(ui)
        .id_u64(feed_scroll_eid(base))
        .role(kgpui::Role.Feed)
        .aria_label(kui::tr(ui, "Comment threads", "评论列表"))
        .w_full()
        .max_h(296.0)
        .overflow_y_scroll()
        .flex_col();

    var vi: i64 = 0;
    while vi < vis_indices.len {
        let ci = vis_indices[vi];
        let item = comments[ci];
        let cid = item.id;
        let item_working = item.running || has_running_reply(item);

        let av = if item.is_ai {
            kui::agent_avatar(ui, "claude", 22.0, p.blue, item_working)
        } else {
            kui::pro_person_avatar(ui, item.author, 22.0)
        };

        var left_meta = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(av)
            .child(
                kui_ui::text_el(ui, item.author)
                    .min_w_0()
                    .flex_shrink(1.0)
                    .truncate()
                    .whitespace_nowrap()
                    .text_size(12.5)
                    .font_semibold()
                    .text_color(p.strong)
            );

        if item.has_anchor && item.anchor.len > 0 {
            left_meta = left_meta.child(
                kui_ui::div(ui)
                    .flex_none()
                    .h(18.0)
                    .px_pad(5.5)
                    .rounded(4.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, item.anchor)
                            .text_size(10.5)
                            .text_color(p.text)
                            .whitespace_nowrap()
                    )
            );
        }

        let rep_btn = build_tactile_btn(
            ui,
            reply_btn_eid(base, cid),
            kui::tr(ui, "Reply", "回复"),
            4.0,
            kgpui::transparent_black(),
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .h(20.0)
                .px_pad(5.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Reply", "回复"))
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        );

        let res_aria = if item.resolved {
            kui::tr(ui, "Reopen comment", "重新打开评论")
        } else {
            kui::tr(ui, "Resolve comment", "标记评论为已解决")
        };

        let res_btn = build_tactile_btn(
            ui,
            resolve_btn_eid(base, cid),
            res_aria,
            6.0,
            if item.resolved { p.green_soft } else { kgpui::transparent_black() },
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            item.resolved,
            kui_ui::div(ui)
                .size(22.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_check_draw(ui, resolve_chk_eid(base, cid), item.resolved, 14.0, false, p.green)),
            p,
            rm,
        );

        let right_meta = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(rep_btn)
            .child(
                kui_ui::text_el(ui, item.created_at)
                    .flex_none()
                    .text_size(11.5)
                    .text_color(p.muted)
                    .whitespace_nowrap()
            )
            .child(kui_ui::div(ui).w(4.0).flex_none())
            .child(res_btn);

        let top_row = kui_ui::div(ui)
            .w_full()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(left_meta)
            .child(right_meta);

        var body_col = kui_ui::div(ui)
            .pl(30.0)
            .mt(3.0)
            .flex_col()
            .child(render_rich_body(ui, base, cid, item.text, item.resolved, p));

        let _, has_ed = extract_slash_edit(item.text);
        if has_ed {
            body_col = body_col.child(render_slash_action_row(ui, base, cid, item.running, item.applied, p, rm));
        }

        var thread_card = kui_ui::div(ui)
            .role(kgpui::Role.Article)
            .aria_label(item.author)
            .w_full()
            .px_pad(if compact { 12.0 } else { 15.0 })
            .py_pad(10.0)
            .opacity(if item.resolved { 0.76 } else { 1.0 })
            .flex_col()
            .child(top_row)
            .child(body_col);

        if vi > 0 {
            thread_card = thread_card.border_t_1().border_color(p.line);
        }

        if item.replies.len > 0 {
            thread_card = thread_card.child(render_replies_col(
                ui,
                base,
                cid,
                item.resolved,
                item.replies,
                entering_closed,
                p,
                rm,
            ));
        }

        let leaving = is_folding_out_id(folding_out, cid);
        let cmt_open = if leaving {
            false
        } else {
            !is_entering_closed(entering_closed, cid)
        };
        let cmt_amt = kui::pro_phase(ui, cmt_fold_phase_eid(base, cid), cmt_open, 0.28, 0.28);
        list = list.child(kui::pro_fold(ui, cmt_fold_eid(base, cid), cmt_amt, 96.0, thread_card));

        vi += 1;
    }
    list
}

// --- Pre-Render Interaction Pass (Zero Stale-Frame Mutations) ---

fn handle_interactions(cp: CommentsPanel&, ui: kui_ui::Ui&, base: u64, rm: bool) {
    // 1. Empty state CTA
    if cp.empty {
        if ui.was_clicked(restore_comments_eid(base)) {
            cp.empty = false;
        }
        return;
    }
    if cp.loading { return; }

    // 2. Ensure persistent editor ID matches this panel instance
    let ed_id = editor_eid(base);
    if cp.editor.id != ed_id {
        cp.editor.id = ed_id;
    }

    // 3. Header close button
    if cp.show_close && ui.was_clicked(close_btn_eid(base)) {
        cp.show_toast(kui::tr(ui, "Close requested", "已触发关闭事件"));
        cp.push_event(CommentsPanelEvent.CloseRequested);
    }

    // 4. Filter tab clicks & keyboard arrow navigation (Left / Right / Home / End)
    var fi: i64 = 0;
    while fi < 3 {
        let flt = FILTER_ALL[fi];
        let teid = tab_eid(base, flt);
        if ui.was_clicked(teid) {
            cp.set_filter(flt);
            cp.sort_menu_open = false;
        }
        if ui.is_focused(teid) {
            if ui.key_pressed_named("Right") || ui.key_pressed_named("ArrowRight") {
                let nxt = filter_from_idx((fi + 1) % 3);
                cp.set_filter(nxt);
                ui.set_focus(tab_eid(base, nxt), true);
                break;
            } else if ui.key_pressed_named("Left") || ui.key_pressed_named("ArrowLeft") {
                let prv = filter_from_idx((fi + 2) % 3);
                cp.set_filter(prv);
                ui.set_focus(tab_eid(base, prv), true);
                break;
            } else if ui.key_pressed_named("Home") {
                cp.set_filter(CommentFilter.Open);
                ui.set_focus(tab_eid(base, CommentFilter.Open), true);
                break;
            } else if ui.key_pressed_named("End") {
                cp.set_filter(CommentFilter.All);
                ui.set_focus(tab_eid(base, CommentFilter.All), true);
                break;
            }
        }
        fi += 1;
    }

    // 5. Sort menu trigger & option clicks & keyboard navigation
    if ui.was_clicked(sort_btn_eid(base)) {
        cp.sort_menu_open = !cp.sort_menu_open;
        if cp.sort_menu_open {
            cp.mention_picker_open = false;
            cp.sort_cursor = sort_idx(cp.sort);
        }
    }
    var si: i64 = 0;
    while si < 3 {
        let soid = sort_opt_eid(base, si);
        if ui.was_clicked(soid) {
            cp.set_sort(SORT_ALL[si]);
        }
        si += 1;
    }
    if cp.sort_menu_open {
        if ui.key_pressed_named("Down") || ui.key_pressed_named("ArrowDown") {
            cp.sort_cursor = (cp.sort_cursor + 1) % 3;
            ui.set_focus(sort_opt_eid(base, cp.sort_cursor), true);
        } else if ui.key_pressed_named("Up") || ui.key_pressed_named("ArrowUp") {
            cp.sort_cursor = (cp.sort_cursor + 2) % 3;
            ui.set_focus(sort_opt_eid(base, cp.sort_cursor), true);
        }
    }

    // 6. Reply banner cancel & mention picker trigger
    if ui.was_clicked(cancel_reply_eid(base)) {
        cp.has_replying_to = false;
        cp.replying_to_id.resize(0);
        cp.replying_to_author.resize(0);
    }
    if ui.was_clicked(quick_at_eid(base)) {
        cp.mention_picker_open = !cp.mention_picker_open;
        if cp.mention_picker_open {
            cp.sort_menu_open = false;
        }
    }

    var just_focused_by_btn = false;

    // 7. Per-comment & per-reply buttons (Reply, Resolve, Run edit, Undo edit)
    var ci: i64 = 0;
    while ci < cp.comments.len {
        let cid = cp.comments[ci].id;
        let author_copy = cp.comments[ci].author;
        if ui.was_clicked(reply_btn_eid(base, cid)) {
            cp.has_replying_to = true;
            cp.replying_to_id = cid;
            cp.replying_to_author = author_copy;
            cp.last_replying_author = author_copy;
            cp.sort_menu_open = false;
            ui.set_focus(cp.editor.id, false);
            cp.editor_focused = true;
            just_focused_by_btn = true;
        }
        if ui.was_clicked(resolve_btn_eid(base, cid)) {
            cp.toggle_resolve(cid, rm, ui.chinese);
        }
        let c_instr, c_has_edit = extract_slash_edit(cp.comments[ci].text);
        if c_has_edit {
            if ui.was_clicked(run_edit_eid(base, cid)) {
                cp.run_slash_edit(cid, "", c_instr, rm);
            }
            if ui.was_clicked(undo_edit_eid(base, cid)) {
                cp.undo_slash_edit(cid, "");
            }
        }
        var ri: i64 = 0;
        while ri < cp.comments[ci].replies.len {
            let rid = cp.comments[ci].replies[ri].id;
            let suffix = buf64(str(cid, "-", rid));
            let r_instr, r_has_edit = extract_slash_edit(cp.comments[ci].replies[ri].text);
            if r_has_edit {
                if ui.was_clicked(run_edit_eid(base, suffix)) {
                    cp.run_slash_edit(cid, rid, r_instr, rm);
                }
                if ui.was_clicked(undo_edit_eid(base, suffix)) {
                    cp.undo_slash_edit(cid, rid);
                }
            }
            ri += 1;
        }
        ci += 1;
    }

    // 8. Mention picker item clicks & `/edit` quick insert
    var hi: i64 = 0;
    while hi < 4 {
        if ui.was_clicked(pick_mention_eid(base, hi)) {
            cp.insert_composer_prefix(MENTION_HANDLES[hi], ui);
            just_focused_by_btn = true;
        }
        hi += 1;
    }
    if ui.was_clicked(quick_edit_eid(base)) {
        cp.insert_composer_prefix("/edit", ui);
        just_focused_by_btn = true;
    }

    // 9. Clicking composer input hit area focuses the persistent inline editor
    if ui.was_clicked(editor_hit_eid(base)) {
        ui.set_focus(cp.editor.id, false);
        just_focused_by_btn = true;
    }

    // 10. Focus transition tracking + Persistent Editor keyboard input (`kui::edit_input`)
    let was_focused = cp.editor_focused;
    let now_focused = ui.is_focused(cp.editor.id);
    if !was_focused && now_focused {
        cp.sort_menu_open = false;
    }
    cp.editor_focused = now_focused;

    let edit_ev = if just_focused_by_btn {
        kui::EditEvent.None
    } else {
        kui::edit_input(cp.editor, ui)
    };
    match edit_ev {
        Submitted => {
            cp.submit_composer(ui, rm);
        },
        Cancelled => {
            if cp.sort_menu_open {
                cp.sort_menu_open = false;
            } else if cp.mention_picker_open {
                cp.mention_picker_open = false;
            } else if cp.has_replying_to {
                cp.has_replying_to = false;
                cp.replying_to_id.resize(0);
                cp.replying_to_author.resize(0);
            } else {
                ui.set_focus(base, true);
                cp.editor_focused = false;
            }
        },
        _ => {},
    }

    // Escape when editor is not focused closes popovers or clears reply target
    if !now_focused && ui.key_pressed_named("Escape") {
        if cp.sort_menu_open {
            cp.sort_menu_open = false;
        } else if cp.mention_picker_open {
            cp.mention_picker_open = false;
        } else if cp.has_replying_to {
            cp.has_replying_to = false;
            cp.replying_to_id.resize(0);
            cp.replying_to_author.resize(0);
        }
    }

    // 11. Send button click
    if ui.was_clicked(send_btn_eid(base)) && !is_blank(kui::text_value(cp.editor)) {
        cp.submit_composer(ui, rm);
    }
}

// --- Main Render Entry Point ---

fn render(cp: CommentsPanel&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    let id_str: const u8[:] = if cp.id_buf.len > 0 { cp.id_buf } else { "comments-panel" };
    let base = root_eid(id_str);

    // Measure available inner width for responsive `compact < 380px` layout
    let probed_w = ui.bounds_of(measure_eid(base)).size.width;
    if probed_w > 10.0 {
        if abs(cp.measured_width - probed_w) > 1.0 {
            cp.measured_width = probed_w;
            ui.request_animation_frame();
        }
    } else if ui.viewport_w > 10.0 {
        let est_w = ui.viewport_w - 32.0;
        if est_w > 10.0 {
            cp.measured_width = est_w;
        }
    }
    let compact = cp.measured_width < 380.0;
    let outer_pad: f32 = if compact { 12.0 } else { 16.0 };
    let measured_card_w = ui.bounds_of(card_eid(base)).size.width;
    let card_w = if measured_card_w > 40.0 {
        measured_card_w
    } else {
        min(396.0, max(240.0, cp.measured_width))
    };

    // Pre-render interaction & async timer settlement (zero 1-frame stale UI)
    cp.handle_interactions(ui, base, rm);
    cp.settle_running_edits(ui, now, rm);
    cp.prune_folding_out(ui, now, rm);

    let title_str: const u8[:] = if cp.has_custom_title {
        cp.title_buf
    } else {
        kui::tr(ui, "Comments", "评论")
    };

    // Loading skeleton view
    if cp.loading {
        let phase_base: f32 = if rm {
            0.0
        } else {
            ui.request_animation_frame();
            let cyc = now * 0.72;
            (cyc - floor(cyc)) as f32
        };
        let wide_bar = min(360.0, max(160.0, cp.measured_width - 32.0));
        let skel_card = kui_ui::div(ui)
            .id_u64(loading_card_eid(base))
            .w_full()
            .max_w(420.0)
            .p(16.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .shadow(pro_card_shadow_token(p.dark))
            .flex_col()
            .gap(12.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 140.0, 18.0, 5.0, phase_base + 0.2))
            .child(kui::pro_skeleton_bar_shimmer(ui, min(260.0, wide_bar), 28.0, 6.0, phase_base + 0.4))
            .child(kui::pro_skeleton_bar_shimmer(ui, wide_bar, 68.0, 8.0, phase_base + 0.6))
            .child(kui::pro_skeleton_bar_shimmer(ui, wide_bar, 54.0, 8.0, phase_base + 0.8));

        return kui_ui::div(ui)
            .id_u64(base)
            .role(kgpui::Role.Region)
            .aria_label(title_str)
            .busy(true)
            .w_full()
            .p(outer_pad)
            .flex_col()
            .items_center()
            .child(kui_ui::div(ui).id_u64(measure_eid(base)).w_full().h(0.0))
            .child(skel_card);
    }

    // Empty state override
    if cp.empty {
        let restore_lbl = kui::tr(ui, "Load sample feed", "加载示例评论");
        let restore_btn = build_tactile_btn(
            ui,
            restore_comments_eid(base),
            restore_lbl,
            7.0,
            p.card,
            p.chip_hover,
            p.line_strong,
            p.line_strong,
            false,
            kui_ui::div(ui)
                .h(28.0)
                .px_pad(10.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, restore_lbl)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        );

        let empty_box = kui_ui::div(ui)
            .w_full()
            .py_pad(48.0)
            .px_pad(24.0)
            .flex_col()
            .items_center()
            .justify_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .size(40.0)
                    .rounded(10.0)
                    .bg(p.chip)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Thread, 18.0, p.muted))
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "No comments yet", "暂无协作评论"))
                    .text_size(14.0)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Highlight any section or type /edit to suggest an AI-assisted revision.",
                        "在下方评论框输入建议、@提及成员，或以 /edit 触发智能修改。",
                    ),
                )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center()
            )
            .child(kui_ui::div(ui).pt(4.0).child(restore_btn));

        let empty_card = kui_ui::div(ui)
            .id_u64(empty_card_eid(base))
            .w_full()
            .max_w(420.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .shadow(pro_card_shadow_token(p.dark))
            .child(empty_box);

        return kui_ui::div(ui)
            .id_u64(base)
            .role(kgpui::Role.Region)
            .aria_label(title_str)
            .w_full()
            .p(outer_pad)
            .flex_col()
            .items_center()
            .child(kui_ui::div(ui).id_u64(measure_eid(base)).w_full().h(0.0))
            .child(empty_card);
    }

    // Snapshot newly entering comment/reply keys that start folded on frame 0 (`!rm`)
    var entering_closed: u8[..64][..32] = [];
    if rm {
        cp.entering.resize(0);
    } else if cp.entering.len > 0 {
        var ei: i64 = 0;
        while ei < cp.entering.len {
            if !cp.entering[ei].ready && entering_closed.len < MAX_ENTERING {
                entering_closed.push(cp.entering[ei].key);
            }
            ei += 1;
        }
        cp.entering.resize(0);
        if entering_closed.len > 0 {
            ui.request_animation_frame();
        }
    }

    // 1. Header
    var header = kui_ui::div(ui)
        .w_full()
        .px_pad(15.0)
        .pt(11.0)
        .pb(2.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, title_str)
                .text_size(14.5)
                .font_semibold()
                .text_color(p.strong)
        );
    if cp.show_close {
        header = header.child(build_tactile_icon_btn(
            ui,
            close_btn_eid(base),
            kui::tr(ui, "Close comments", "关闭评论面板"),
            kui::ProIcon.Close,
            26.0,
            p,
            rm,
        ));
    }

    // 2. Filter bar + Sort button + Floating Sort Popover
    let open_n, resolved_n, all_n = cp.counts();
    let tab_counts: i64[3] = [open_n, resolved_n, all_n];
    let tab_strip = render_filter_tabs(ui, base, cp.filter, tab_counts, p, rm);

    let sort_btn = build_tactile_btn(
        ui,
        sort_btn_eid(base),
        kui::tr(ui, "Sort comments", "评论排序"),
        6.0,
        if cp.sort_menu_open { p.hover } else { kgpui::transparent_black() },
        p.hover,
        kgpui::transparent_black(),
        kgpui::transparent_black(),
        cp.sort_menu_open,
        kui_ui::div(ui)
            .size(28.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_svg(ui, SVG_SORT_LINES, 15.0, 16.0, p.muted)),
        p,
        rm,
    )
    .expanded(cp.sort_menu_open);

    var filter_bar = kui_ui::div(ui)
        .relative()
        .w_full()
        .px_pad(15.0)
        .py_pad(8.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(tab_strip)
        .child(sort_btn);

    let sort_pop_amt = kui::pro_phase(ui, sort_pop_phase_eid(base), cp.sort_menu_open, 0.20, 0.15);
    if cp.sort_menu_open || sort_pop_amt > 0.001 {
        filter_bar = filter_bar.child(render_sort_popover(ui, base, cp.sort, cp.sort_cursor, sort_pop_amt, card_w, cp.sort_menu_open, p));
    }

    // 3. Visible feed list wrapped in `pro_view_transition`
    let vis_indices = build_visible_indices(cp.comments, cp.folding_out, cp.filter, cp.sort);
    let feed_content = if vis_indices.len == 0 {
        let empty_msg = match cp.filter {
            Open => kui::tr(ui, "All threads resolved", "所有待处理评论均已解决"),
            Resolved => kui::tr(ui, "No resolved comments yet", "暂无已解决的评论"),
            All => kui::tr(ui, "No comments yet", "暂无评论"),
        };
        kui_ui::div(ui)
            .id_u64(feed_scroll_eid(base))
            .w_full()
            .max_h(296.0)
            .overflow_y_scroll()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .py_pad(28.0)
                    .px_pad(16.0)
                    .flex_row()
                    .justify_center()
                    .child(
                        kui_ui::text_el(ui, empty_msg)
                            .text_size(12.5)
                            .text_color(p.muted)
                            .text_center()
                    )
            )
    } else {
        render_feed_items(ui, base, cp.comments, vis_indices, cp.folding_out, entering_closed, compact, p, rm)
    };

    let feed_vtx_key = filter_idx(cp.filter) * 10 + sort_idx(cp.sort);
    let feed_vtx = kui::pro_view_transition(ui, feed_vtx_eid(base), feed_vtx_key, feed_content);

    // 4. Optional `"Replying to ..."` banner with `pro_fold`
    let rep_banner_amt = kui::pro_phase(ui, reply_banner_phase_eid(base), cp.has_replying_to, 0.22, 0.20);
    let has_rep_banner = (cp.has_replying_to || rep_banner_amt > 0.001)
        && (cp.replying_to_author.len > 0 || cp.last_replying_author.len > 0);
    var rep_banner_el = kui_ui::div(ui);
    if has_rep_banner {
        let shown_name: const u8[:] = if cp.has_replying_to && cp.replying_to_author.len > 0 {
            cp.replying_to_author
        } else {
            cp.last_replying_author
        };
        let rep_lbl = buf96(str(kui::tr(ui, "Replying to", "回复"), " ", shown_name));
        let cancel_btn = kui_ui::div(ui)
            .id_u64(cancel_reply_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Cancel reply", "取消回复"))
            .tab_index(0)
            .size(18.0)
            .flex_none()
            .rounded(4.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted));

        let banner_inner = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .py_pad(5.0)
            .bg(p.subtle)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, rep_lbl)
                    .min_w_0()
                    .truncate()
                    .text_size(11.5)
                    .text_color(p.muted)
            )
            .child(cancel_btn);

        rep_banner_el = kui::pro_fold(ui, reply_banner_fold_eid(base), rep_banner_amt, 28.0, banner_inner);
    }

    // 5. Composer row with frameless persistent `kui::input_line`, `@` / `/edit` chips, Send button, & floating `@mention` popover
    let can_send = !is_blank(kui::text_value(cp.editor));
    let send_aria = kui::tr(ui, "Send comment", "发送评论");
    let send_btn = if can_send {
        build_tactile_btn(
            ui,
            send_btn_eid(base),
            send_aria,
            6.0,
            p.primary,
            if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.88) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.84) },
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .size(28.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.0, p.on_primary)),
            p,
            rm,
        )
    } else {
        kui_ui::div(ui)
            .id_u64(send_btn_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(send_aria)
            .tab_index(-1)
            .disabled(true)
            .size(28.0)
            .flex_none()
            .rounded(6.0)
            .bg(p.chip)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.0, p.faint))
    };

    let quick_at_btn = build_tactile_btn(
        ui,
        quick_at_eid(base),
        kui::tr(ui, "Insert @mention", "插入 @提及"),
        5.0,
        if cp.mention_picker_open { p.accent_soft } else { p.chip },
        p.chip_hover,
        kgpui::transparent_black(),
        p.line_strong,
        cp.mention_picker_open,
        kui_ui::div(ui)
            .h(22.0)
            .px_pad(5.5)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, "@")
                    .text_size(11.0)
                    .font_medium()
                    .text_color(if cp.mention_picker_open { p.blue } else { p.muted })
                    .whitespace_nowrap()
            ),
        p,
        rm,
    )
    .expanded(cp.mention_picker_open);

    let quick_edit_btn = build_tactile_btn(
        ui,
        quick_edit_eid(base),
        kui::tr(ui, "Insert /edit command", "插入 /edit 指令"),
        5.0,
        p.chip,
        p.chip_hover,
        kgpui::transparent_black(),
        p.line_strong,
        false,
        kui_ui::div(ui)
            .h(22.0)
            .px_pad(6.0)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, "/edit")
                    .text_size(10.5)
                    .font_medium()
                    .text_color(p.purple)
                    .whitespace_nowrap()
            ),
        p,
        rm,
    );

    let placeholder_str = kui::tr(
        ui,
        "Add a comment, @mention, or /edit…",
        "添加评论、@提及 或输入 /edit…",
    );
    let inline_editor = kui::input_line(
        ui,
        cp.editor,
        placeholder_str,
        13.0,
        22.0,
        p.ink,
        p.muted,
        p.accent_soft,
    );

    let input_hit = kui_ui::div(ui)
        .id_u64(editor_hit_eid(base))
        .flex_1()
        .min_w_0()
        .min_h(26.0)
        .flex_row()
        .items_center()
        .cursor_text()
        .child(inline_editor);

    var composer_row = kui_ui::div(ui)
        .relative()
        .w_full()
        .px_pad(12.0)
        .py_pad(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_person_avatar(ui, cp.current_user, 20.0))
        .child(input_hit)
        .child(quick_at_btn)
        .child(quick_edit_btn)
        .child(send_btn);

    let mention_pop_amt = kui::pro_phase(ui, mention_pop_phase_eid(base), cp.mention_picker_open, 0.20, 0.15);
    if cp.mention_picker_open || mention_pop_amt > 0.001 {
        composer_row = composer_row.child(render_mention_popover(ui, base, MENTION_HANDLES, mention_pop_amt, card_w, cp.mention_picker_open, p, rm));
    }

    // 6. Main card assembly
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .relative()
        .w_full()
        .max_w(396.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(header)
        .child(filter_bar)
        .child(feed_vtx);

    if has_rep_banner {
        card = card.child(rep_banner_el);
    }
    card = card.child(composer_row);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .tab_index(-1)
        .relative()
        .w_full()
        .min_w_0()
        .p(outer_pad)
        .flex_col()
        .items_center()
        .child(kui_ui::div(ui).id_u64(measure_eid(base)).w_full().h(0.0))
        .child(card);

    if cp.toast_msg.len > 0 && cp.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), cp.toast_timer, cp.toast_msg).overlay());
    }

    root
}

// --- Session-Isolated Preview Demo (previews[16] + per-slot unique editor ID) ---

var previews: CommentsPanel[16] = [CommentsPanel {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("comments-panel"); }
    buf48(str("comments-panel-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let cp .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        cp = new(sid);
    }
    cp.render(ui)
}
