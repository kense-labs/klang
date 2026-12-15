// PromptLibrary — Saved prompt template library with inline {variable} chips and live assembled preview.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/prompt_library.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_prompt_library;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_TEMPLATES: i64 = 16;
const MAX_SPECS_PER_TEMPLATE: i64 = 16;
const MAX_TEMPLATE_SPECS: i64 = 64;
const MAX_VAR_VALUES: i64 = 96;
const MAX_VAR_EDITORS: i64 = 48;
const MAX_USED_VARS: i64 = 16;
const MAX_EVENTS: i64 = 8;

// --- Deterministic ElementId Helpers ---

fn root_eid(id: const u8[:]) -> u64 { kui_ui::eid_hash(id) }
fn card_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-card") }
fn sidebar_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-sidebar") }
fn main_panel_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-main") }
fn footer_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-footer") }
fn search_box_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-search-box") }
fn search_editor_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-search-ed") }
fn tpl_list_surface_eid(base: u64) -> u64 { kui_ui::eid_child(base, "tpl-glide") }
fn panel_vtx_eid(base: u64) -> u64 { kui_ui::eid_child(base, "panel-vtx") }
fn fill_cnt_lbl_eid(base: u64) -> u64 { kui_ui::eid_child(base, "fill-cnt-lbl") }
fn preview_box_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-preview-box") }
fn tok_swap_eid(base: u64) -> u64 { kui_ui::eid_child(base, "tok-swap") }
fn foot_status_lbl_eid(base: u64) -> u64 { kui_ui::eid_child(base, "foot-status-lbl") }
fn copy_btn_eid(base: u64) -> u64 { kui_ui::eid_child(base, "foot-copy") }
fn foot_copy_chk_eid(base: u64) -> u64 { kui_ui::eid_child(base, "foot-copy-chk") }
fn foot_copy_lbl_eid(base: u64) -> u64 { kui_ui::eid_child(base, "foot-copy-lbl") }
fn use_btn_eid(base: u64) -> u64 { kui_ui::eid_child(base, "foot-use") }
fn empty_load_eid(base: u64) -> u64 { kui_ui::eid_child(base, "empty-load-tpl") }
fn toast_eid(base: u64) -> u64 { kui_ui::eid_child(base, "pl-toast") }

fn tpl_row_eid(base: u64, tid: const u8[:]) -> u64 {
    kui_ui::eid_child(base, str("tpl-opt-", tid))
}

fn var_pill_eid(base: u64, tid: const u8[:], vname: const u8[:]) -> u64 {
    kui_ui::eid_child(base, str("var-pill-", tid, "-", vname))
}

fn var_chk_eid(base: u64, tid: const u8[:], vname: const u8[:]) -> u64 {
    kui_ui::eid_child(base, str("var-chk-", tid, "-", vname))
}

fn var_chip_eid(base: u64, tid: const u8[:], vname: const u8[:], occ: i64) -> u64 {
    kui_ui::eid_child(base, str("var-chip-", tid, "-", vname, "-", occ))
}

fn var_editor_eid(base: u64, tid: const u8[:], vname: const u8[:], occ: i64) -> u64 {
    kui_ui::eid_child(base, str("var-ed-", tid, "-", vname, "-", occ))
}

fn preview_pill_eid(base: u64, tid: const u8[:], vname: const u8[:], occ: i64) -> u64 {
    kui_ui::eid_child(base, str("prev-pill-", tid, "-", vname, "-", occ))
}

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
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

fn buf1024(src: const u8[:]) -> u8[..1024] {
    var out: u8[..1024] = [];
    let n = utf8_clip(src, 1024);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf1536(src: const u8[:]) -> u8[..1536] {
    var out: u8[..1536] = [];
    let n = utf8_clip(src, 1536);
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

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    let lim = hay.len - needle.len;
    var idx: i64 = 0;
    while idx <= lim {
        var matched = true;
        var j: i64 = 0;
        while j < needle.len {
            var ca = hay[idx + j];
            var cb = needle[j];
            if ca >= 'A' && ca <= 'Z' { ca += 32; }
            if cb >= 'A' && cb <= 'Z' { cb += 32; }
            if ca != cb {
                matched = false;
                break;
            }
            j += 1;
        }
        if matched { return true; }
        idx += 1;
    }
    false
}

fn is_var_char(ch: u8) -> bool {
    (ch >= 'a' && ch <= 'z')
        || (ch >= 'A' && ch <= 'Z')
        || (ch >= '0' && ch <= '9')
        || ch == '_'
        || ch == '-'
}

// --- Public Data Model, Parser & Events (1:1 Rust Parity) ---

// Color tone for a template category pill in `PromptLibrary`.
enum PromptCategoryTone {
    Blue,
    Violet,
    Amber,
    Green,
    Red,
    Gray,
}

fn tone_colors(tone: PromptCategoryTone, p: kui::ProPalette) -> kgpui::Hsla, kgpui::Hsla {
    match tone {
        Blue => { return p.accent_soft, p.blue; },
        Violet => { return p.purple.opacity(0.15), p.purple; },
        Amber => { return p.amber_soft, p.amber_ink; },
        Green => { return p.green_soft, p.green_ink; },
        Red => { return p.red_soft, p.red_ink; },
        Gray => { return p.chip, p.text; },
    }
}

fn tone_bg(tone: PromptCategoryTone, p: kui::ProPalette) -> kgpui::Hsla {
    let bg_c, _ = tone_colors(tone, p);
    bg_c
}

fn tone_fg(tone: PromptCategoryTone, p: kui::ProPalette) -> kgpui::Hsla {
    let _, fg_c = tone_colors(tone, p);
    fg_c
}

// Optional metadata and default value for one `{variable}` inside a `PromptTemplate`.
struct PromptVariableSpec {
    name: u8[..48] = [],
    has_description: bool = false,
    description: u8[..128] = [],
    has_default: bool = false,
    default_value: u8[..160] = [],
}

fn variable_spec_new(name: const u8[:] = "") -> PromptVariableSpec {
    PromptVariableSpec {
        name: buf48(name),
        has_description: false,
        description: [],
        has_default: false,
        default_value: [],
    }
}

// Create a variable specification with a pre-filled `default_value`.
fn variable_spec_with_default(default_value: const u8[:]) -> PromptVariableSpec {
    PromptVariableSpec {
        name: [],
        has_description: false,
        description: [],
        has_default: true,
        default_value: buf160(default_value),
    }
}

fn with_default(spec: PromptVariableSpec, default_value: const u8[:]) -> PromptVariableSpec {
    var out = spec;
    out.has_default = true;
    out.default_value = buf160(default_value);
    out
}

fn with_description(spec: PromptVariableSpec, description: const u8[:]) -> PromptVariableSpec {
    var out = spec;
    out.has_description = true;
    out.description = buf128(description);
    out
}

// Parsed segment of a `PromptTemplate` body.
enum PromptSegment {
    Literal { text: u8[..1024] },
    Variable { name: u8[..48] },
}

// Parse a template string into literal runs and `{variable}` slots (`[A-Za-z0-9_-]+`).
fn parse_prompt_segments(body: const u8[:]) -> PromptSegment[>..] {
    var out: PromptSegment[>..] = [];
    var lit: u8[..1024] = [];
    var idx: i64 = 0;

    while idx < body.len {
        if body[idx] == '{' {
            var close_idx: i64 = -1;
            var scan: i64 = idx + 1;
            while scan < body.len {
                if body[scan] == '}' {
                    close_idx = scan;
                    break;
                }
                scan += 1;
            }
            if close_idx > idx + 1 {
                var valid = true;
                var chk: i64 = idx + 1;
                while chk < close_idx {
                    if !is_var_char(body[chk]) {
                        valid = false;
                        break;
                    }
                    chk += 1;
                }
                if valid {
                    if lit.len > 0 {
                        out.push(PromptSegment.Literal { text: lit });
                        lit.resize(0);
                    }
                    out.push(PromptSegment.Variable { name: buf48(body[(idx + 1)..close_idx]) });
                    idx = close_idx + 1;
                    continue;
                }
            }
        }
        if lit.len >= 1024 {
            out.push(PromptSegment.Literal { text: lit });
            lit.resize(0);
        }
        lit.push(body[idx]);
        idx += 1;
    }

    if lit.len > 0 {
        out.push(PromptSegment.Literal { text: lit });
    }
    out
}

// Extract ordered unique `{variable}` names directly from a template body.
fn body_variable_names(body: const u8[:]) -> u8[..48][>..] {
    let segs = parse_prompt_segments(body);
    var out: u8[..48][>..] = [];
    var si: i64 = 0;
    while si < segs.len {
        match segs[si] {
            Variable v => {
                var exists = false;
                var oi: i64 = 0;
                while oi < out.len {
                    if bytes_eq(out[oi], v.name) {
                        exists = true;
                        break;
                    }
                    oi += 1;
                }
                if !exists {
                    out.push(v.name);
                }
            },
            Literal _ => {},
        }
        si += 1;
    }
    out
}

// Saved prompt template containing `{variable}` placeholders in `body`.
struct PromptTemplate {
    id: u8[..48] = [],
    title: u8[..96] = [],
    title_zh: u8[..96] = [],
    category: u8[..48] = [],
    category_zh: u8[..48] = [],
    tone: PromptCategoryTone = PromptCategoryTone.Blue,
    body: u8[..1024] = [],
    variables: PromptVariableSpec[..16] = [],
}

// Construct a new `PromptTemplate`.
fn prompt_template_new(
    id: const u8[:],
    title: const u8[:],
    category: const u8[:],
    tone: PromptCategoryTone,
    body: const u8[:],
) -> PromptTemplate {
    PromptTemplate {
        id: buf48(id),
        title: buf96(title),
        title_zh: buf96(title),
        category: buf48(category),
        category_zh: buf48(category),
        tone: tone,
        body: buf1024(body),
        variables: [],
    }
}

// Set localized Chinese title and category label.
fn with_zh(tpl: PromptTemplate, title_zh: const u8[:], category_zh: const u8[:]) -> PromptTemplate {
    var out = tpl;
    out.title_zh = buf96(title_zh);
    out.category_zh = buf48(category_zh);
    out
}

// Attach a `PromptVariableSpec` (with optional description and/or default value) for `name`.
fn with_var_spec(tpl: PromptTemplate, name: const u8[:], spec: PromptVariableSpec) -> PromptTemplate {
    var out = tpl;
    var entry = spec;
    entry.name = buf48(name);
    var idx: i64 = 0;
    while idx < out.variables.len {
        if bytes_eq(out.variables[idx].name, name) {
            out.variables[idx] = entry;
            return out;
        }
        idx += 1;
    }
    if out.variables.len < MAX_SPECS_PER_TEMPLATE {
        out.variables.push(entry);
    }
    out
}

// Pre-populate a `{variable}` with a default value.
fn with_default_var(tpl: PromptTemplate, name: const u8[:], default_value: const u8[:]) -> PromptTemplate {
    with_var_spec(tpl, name, variable_spec_with_default(default_value))
}

// Return ordered unique `{variable}` names referenced in `tpl.body`.
fn variable_names(tpl: const PromptTemplate&) -> u8[..48][>..] {
    body_variable_names(tpl.body)
}

// Name/value pair emitted inside `PromptLibraryEvent.Used`.
struct PromptVarPair {
    name: u8[..48] = [],
    value: u8[..160] = [],
}

// Typed events emitted by `PromptLibrary`.
enum PromptLibraryEvent {
    TemplateSelected {
        template_id: u8[..48],
    },
    VariableChanged {
        template_id: u8[..48],
        variable: u8[..48],
        value: u8[..256],
    },
    Copied {
        prompt: u8[..1536],
    },
    Used {
        template_id: u8[..48],
        prompt: u8[..1536],
        values: PromptVarPair[..16],
    },
}

// Built-in fallback sample values for common variable names.
fn sample_for_variable(name: const u8[:]) -> const u8[:] {
    if bytes_eq(name, "product") { return "KUI"; }
    if bytes_eq(name, "version") { return "v2.4"; }
    if bytes_eq(name, "audience") { return "design engineers"; }
    if bytes_eq(name, "tone") { return "clear and concise"; }
    if bytes_eq(name, "length") { return "150 words"; }
    if bytes_eq(name, "team") { return "platform team"; }
    if bytes_eq(name, "language") { return "Rust"; }
    if bytes_eq(name, "error") { return "borrowed value does not live long enough"; }
    if bytes_eq(name, "recipient_role") { return "VP of Engineering"; }
    if bytes_eq(name, "company") { return "Lumen Studio"; }
    if bytes_eq(name, "problem") { return "manual release handoffs"; }
    "example"
}

// Four default product/notes/debug/sales templates matching Rust 1:1.
fn default_prompt_templates() -> PromptTemplate[>..] {
    var out: PromptTemplate[>..] = [];
    out.push(
        prompt_template_new(
            "release",
            "Write release notes",
            "Product",
            PromptCategoryTone.Violet,
            "Write release notes for {product} {version} for {audience}. Keep the tone {tone} and group the changes into New, Improved and Fixed.",
        )
        .with_zh("撰写版本发布说明", "产品")
        .with_default_var("version", "v2.4")
        .with_default_var("tone", "clear and concise")
    );
    out.push(
        prompt_template_new(
            "meeting",
            "Summarize a meeting",
            "Notes",
            PromptCategoryTone.Blue,
            "Summarize the meeting transcript for {audience} in under {length}, ending with owned action items for {team}.",
        )
        .with_zh("总结会议纪要", "纪要")
        .with_default_var("length", "150 words")
    );
    out.push(
        prompt_template_new(
            "error",
            "Explain an error",
            "Debug",
            PromptCategoryTone.Amber,
            "Explain this {language} compiler or runtime error in plain words: {error}. Suggest the smallest safe patch.",
        )
        .with_zh("解析报错原因", "调试")
        .with_default_var("language", "Rust")
    );
    out.push(
        prompt_template_new(
            "outreach",
            "Draft a cold email",
            "Sales",
            PromptCategoryTone.Green,
            "Write a short email to {recipient_role} at {company} about {problem}, finishing with one low-friction question.",
        )
        .with_zh("起草客户触达邮件", "商务")
    );
    out
}

// --- Compact Internal Storage Records ---

struct TemplateRecord {
    id: u8[..48] = [],
    title: u8[..96] = [],
    title_zh: u8[..96] = [],
    category: u8[..48] = [],
    category_zh: u8[..48] = [],
    tone: PromptCategoryTone = PromptCategoryTone.Blue,
    body: u8[..1024] = [],
}

struct TemplateSpecEntry {
    template_id: u8[..48] = [],
    spec: PromptVariableSpec = PromptVariableSpec {},
}

struct VarValueEntry {
    template_id: u8[..48] = [],
    var_name: u8[..48] = [],
    value: u8[..256] = [],
}

struct VarEditorEntry {
    template_id: u8[..48] = [],
    var_name: u8[..48] = [],
    occurrence: i64 = 0,
    editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
}

struct VarOccCount {
    name: u8[..48] = [],
    count: i64 = 0,
}

// --- Main PromptLibrary State Struct & Public API ---

struct PromptLibrary {
    initialized: bool = false,
    id_buf: u8[..64] = [],
    title: u8[..96] = [],
    title_zh: u8[..96] = [],
    use_label: u8[..64] = [],
    use_label_zh: u8[..64] = [],
    templates: TemplateRecord[..16] = [],
    template_specs: TemplateSpecEntry[..64] = [],
    active_id: u8[..48] = [],
    values: VarValueEntry[..96] = [],
    search_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    var_editors: VarEditorEntry[..48] = [],
    has_flash: bool = false,
    flash_tid: u8[..48] = [],
    flash_var: u8[..48] = [],
    flash_at: f64 = -100.0,
    has_copied: bool = false,
    copied_at: f64 = -100.0,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 620.0,
    last_vp_w: f32 = 0.0,
    skeleton_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    skeleton_init: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    has_toast: bool = false,
    event_log: PromptLibraryEvent[..8] = [],
}

type State = PromptLibrary;

fn id_str(s: const PromptLibrary&) -> const u8[:] {
    if s.id_buf.len > 0 { return s.id_buf; }
    "prompt-library"
}

fn emit_event(s: PromptLibrary&, ev: PromptLibraryEvent) {
    if s.event_log.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < s.event_log.len {
            s.event_log[idx - 1] = s.event_log[idx];
            idx += 1;
        }
        s.event_log[s.event_log.len - 1] = ev;
        return;
    }
    s.event_log.push(ev);
}

fn events(s: const PromptLibrary&) -> const PromptLibraryEvent[:] {
    s.event_log
}

fn clear_events(s: PromptLibrary&) {
    s.event_log.resize(0);
}

fn find_template_idx(s: const PromptLibrary&, tid: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < s.templates.len {
        if bytes_eq(s.templates[idx].id, tid) { return idx; }
        idx += 1;
    }
    -1
}

fn active_template_idx(s: const PromptLibrary&) -> i64 {
    if s.templates.len == 0 { return -1; }
    let idx = find_template_idx(s, s.active_id);
    if idx >= 0 { return idx; }
    0
}

fn find_value_idx(s: const PromptLibrary&, tid: const u8[:], vname: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < s.values.len {
        if bytes_eq(s.values[idx].template_id, tid) && bytes_eq(s.values[idx].var_name, vname) {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn set_value_raw(s: PromptLibrary&, tid: const u8[:], vname: const u8[:], val: const u8[:]) {
    let idx = find_value_idx(s, tid, vname);
    if idx >= 0 {
        s.values[idx].value = buf256(val);
        return;
    }
    if s.values.len < MAX_VAR_VALUES {
        s.values.push(VarValueEntry {
            template_id: buf48(tid),
            var_name: buf48(vname),
            value: buf256(val),
        });
    }
}

fn find_var_spec(s: const PromptLibrary&, tid: const u8[:], vname: const u8[:]) -> PromptVariableSpec, bool {
    var idx: i64 = 0;
    while idx < s.template_specs.len {
        if bytes_eq(s.template_specs[idx].template_id, tid)
            && bytes_eq(s.template_specs[idx].spec.name, vname)
        {
            return s.template_specs[idx].spec, true;
        }
        idx += 1;
    }
    return PromptVariableSpec {}, false;
}

fn find_var_editor_idx(s: const PromptLibrary&, tid: const u8[:], vname: const u8[:], occ: i64) -> i64 {
    var idx: i64 = 0;
    while idx < s.var_editors.len {
        if bytes_eq(s.var_editors[idx].template_id, tid)
            && bytes_eq(s.var_editors[idx].var_name, vname)
            && s.var_editors[idx].occurrence == occ
        {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn count_and_bump_occ(occs: VarOccCount[>..]&, vname: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < occs.len {
        if bytes_eq(occs[idx].name, vname) {
            let cur = occs[idx].count;
            occs[idx].count = cur + 1;
            return cur;
        }
        idx += 1;
    }
    occs.push(VarOccCount { name: buf48(vname), count: 1 });
    0
}

fn evict_inactive_editor(s: PromptLibrary&, active_tid: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < s.var_editors.len {
        if !bytes_eq(s.var_editors[idx].template_id, active_tid) {
            var k: i64 = idx + 1;
            while k < s.var_editors.len {
                s.var_editors[k - 1] = s.var_editors[k];
                k += 1;
            }
            s.var_editors.resize(s.var_editors.len - 1);
            return true;
        }
        idx += 1;
    }
    false
}

fn ensure_editors(s: PromptLibrary&, base: u64) {
    let search_id = search_editor_eid(base);
    if s.search_editor.id != search_id {
        s.search_editor.id = search_id;
        s.search_editor.mode = kui::InputMode.Search;
    }
    let ti = active_template_idx(s);
    if ti < 0 { return; }
    let tid = s.templates[ti].id;
    let segs = parse_prompt_segments(s.templates[ti].body);
    var occs: VarOccCount[>..] = [];

    var si: i64 = 0;
    while si < segs.len {
        match segs[si] {
            Variable v => {
                let occ = count_and_bump_occ(occs, v.name);
                let ei = find_var_editor_idx(s, tid, v.name, occ);
                let target_eid = var_editor_eid(base, tid, v.name, occ);
                if ei >= 0 {
                    if s.var_editors[ei].editor.id != target_eid {
                        s.var_editors[ei].editor.id = target_eid;
                    }
                } else {
                    if s.var_editors.len >= MAX_VAR_EDITORS {
                        let _ = evict_inactive_editor(s, tid);
                    }
                    if s.var_editors.len < MAX_VAR_EDITORS {
                        var ed = kui::Editor {
                            id: target_eid,
                            mode: kui::InputMode.Single,
                            ..
                        };
                        let init_val = variable_value(s, tid, v.name);
                        if init_val.len > 0 {
                            kui::set_text(ed, init_val);
                        }
                        s.var_editors.push(VarEditorEntry {
                            template_id: tid,
                            var_name: v.name,
                            occurrence: occ,
                            editor: ed,
                        });
                    }
                }
            },
            Literal _ => {},
        }
        si += 1;
    }
}

fn load_templates(s: PromptLibrary&, list: const PromptTemplate[:]) {
    s.templates.resize(0);
    s.template_specs.resize(0);
    s.values.resize(0);
    s.var_editors.resize(0);

    var ti: i64 = 0;
    while ti < list.len && s.templates.len < MAX_TEMPLATES {
        let tpl = list[ti];
        s.templates.push(TemplateRecord {
            id: tpl.id,
            title: tpl.title,
            title_zh: tpl.title_zh,
            category: tpl.category,
            category_zh: tpl.category_zh,
            tone: tpl.tone,
            body: tpl.body,
        });
        var vi: i64 = 0;
        while vi < tpl.variables.len {
            let spec = tpl.variables[vi];
            if s.template_specs.len < MAX_TEMPLATE_SPECS {
                s.template_specs.push(TemplateSpecEntry {
                    template_id: tpl.id,
                    spec: spec,
                });
            }
            if spec.has_default {
                set_value_raw(s, tpl.id, spec.name, spec.default_value);
            }
            vi += 1;
        }
        ti += 1;
    }

    if s.templates.len > 0 {
        s.active_id = s.templates[0].id;
    } else {
        s.active_id.resize(0);
    }
    let base = kui_ui::eid_hash(s.id_str());
    ensure_editors(s, base);
}

fn init_prompt_library(s: PromptLibrary&, id: const u8[:] = "prompt-library") {
    let id_b = buf64(id);
    let eff_id: const u8[:] = if id_b.len > 0 { id_b } else { "prompt-library" };
    let base = kui_ui::eid_hash(eff_id);
    s.initialized = true;
    s.id_buf = id_b;
    s.title = buf96("Prompts");
    s.title_zh = buf96("提示词模板库");
    s.use_label = buf64("Use prompt");
    s.use_label_zh = buf64("使用提示词");
    s.search_editor = kui::Editor {
        id: search_editor_eid(base),
        mode: kui::InputMode.Search,
        ..
    };
    s.has_flash = false;
    s.flash_tid.resize(0);
    s.flash_var.resize(0);
    s.flash_at = -100.0;
    s.has_copied = false;
    s.copied_at = -100.0;
    s.loading = false;
    s.empty = false;
    s.measured_width = 620.0;
    s.last_vp_w = 0.0;
    s.skeleton_clock = kui_ui::PhaseClock {};
    s.skeleton_init = false;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.has_toast = false;
    s.event_log.resize(0);

    let defaults = default_prompt_templates();
    load_templates(s, defaults);
}

// Construct a `PromptLibrary` preloaded with 4 realistic product/notes/debug/sales templates.
fn new(id: const u8[:] = "prompt-library") -> PromptLibrary {
    var out = PromptLibrary {};
    init_prompt_library(out, id);
    out
}

// Customize the sidebar heading.
fn with_title(s: PromptLibrary, title: const u8[:]) -> PromptLibrary {
    var out = s;
    out.title = buf96(title);
    out.title_zh = buf96(title);
    out
}

// Customize the primary action button label (default `"Use prompt"`).
fn with_use_label(s: PromptLibrary, label: const u8[:]) -> PromptLibrary {
    var out = s;
    out.use_label = buf64(label);
    out.use_label_zh = buf64(label);
    out
}

// Supply custom `PromptTemplate` entries.
fn with_templates(s: PromptLibrary, templates: const PromptTemplate[:]) -> PromptLibrary {
    var out = s;
    load_templates(out, templates);
    out
}

// Set the initially selected template id.
fn with_default_template(s: PromptLibrary, template_id: const u8[:]) -> PromptLibrary {
    var out = s;
    let idx = find_template_idx(out, template_id);
    if idx >= 0 {
        out.active_id = out.templates[idx].id;
        ensure_editors(out, kui_ui::eid_hash(out.id_str()));
    }
    out
}

// Toggle skeleton loading preview state.
fn with_loading(s: PromptLibrary, loading: bool) -> PromptLibrary {
    var out = s;
    out.loading = loading;
    out
}

// Toggle forced empty state.
fn with_empty(s: PromptLibrary, empty: bool) -> PromptLibrary {
    var out = s;
    out.empty = empty;
    out
}

// Return the currently selected template id.
fn active_template_id(s: const PromptLibrary&) -> const u8[:] {
    s.active_id
}

// Return the currently selected `PromptTemplate` (and whether one exists).
fn active_template(s: const PromptLibrary&) -> PromptTemplate, bool {
    let idx = active_template_idx(s);
    if idx < 0 {
        return PromptTemplate {}, false;
    }
    let rec = s.templates[idx];
    var out = PromptTemplate {
        id: rec.id,
        title: rec.title,
        title_zh: rec.title_zh,
        category: rec.category,
        category_zh: rec.category_zh,
        tone: rec.tone,
        body: rec.body,
        variables: [],
    };
    var si: i64 = 0;
    while si < s.template_specs.len {
        if bytes_eq(s.template_specs[si].template_id, rec.id)
            && out.variables.len < MAX_SPECS_PER_TEMPLATE
        {
            out.variables.push(s.template_specs[si].spec);
        }
        si += 1;
    }
    return out, true;
}

// Select another template by id, preserving any values typed in previous templates.
fn select_template(s: PromptLibrary&, template_id: const u8[:]) -> bool {
    let idx = find_template_idx(s, template_id);
    if idx < 0 { return false; }
    let found_id = s.templates[idx].id;
    if bytes_eq(s.active_id, found_id) {
        return true;
    }
    s.active_id = found_id;
    ensure_editors(s, kui_ui::eid_hash(s.id_str()));
    emit_event(s, PromptLibraryEvent.TemplateSelected { template_id: found_id });
    true
}

// Read the current value for `variable` on `template_id`.
fn variable_value(s: const PromptLibrary&, template_id: const u8[:], variable: const u8[:]) -> const u8[:] {
    let idx = find_value_idx(s, template_id, variable);
    if idx >= 0 {
        return s.values[idx].value;
    }
    ""
}

// Programmatically set a variable's value on the active (or specified) template and sync all occurrence editors.
fn set_variable(s: PromptLibrary&, template_id: const u8[:], variable: const u8[:], value: const u8[:]) {
    let val_b = buf256(value);
    let tid_b = buf48(template_id);
    let var_b = buf48(variable);
    set_value_raw(s, tid_b, var_b, val_b);

    s.has_flash = true;
    s.flash_tid = tid_b;
    s.flash_var = var_b;
    s.flash_at = kui_ui::now_secs();

    var ei: i64 = 0;
    while ei < s.var_editors.len {
        if bytes_eq(s.var_editors[ei].template_id, tid_b)
            && bytes_eq(s.var_editors[ei].var_name, var_b)
        {
            if !bytes_eq(kui::text_value(s.var_editors[ei].editor), val_b) {
                kui::set_text(s.var_editors[ei].editor, val_b);
            }
        }
        ei += 1;
    }

    emit_event(s, PromptLibraryEvent.VariableChanged {
        template_id: tid_b,
        variable: var_b,
        value: val_b,
    });
}

// Return `(filled_count, total_unique_variables)` for the active template.
fn active_fill_progress(s: const PromptLibrary&) -> i64, i64 {
    let ti = active_template_idx(s);
    if ti < 0 { return 0, 0; }
    let tid = s.templates[ti].id;
    let vars = body_variable_names(s.templates[ti].body);
    let total = vars.len;
    var filled: i64 = 0;
    var vi: i64 = 0;
    while vi < total {
        let cur = variable_value(s, tid, vars[vi]);
        if trim_ws(cur).len > 0 {
            filled += 1;
        }
        vi += 1;
    }
    return filled, total;
}

// Return whether every `{variable}` in the active template has a non-empty trimmed value.
fn is_ready(s: const PromptLibrary&) -> bool {
    let filled, total = active_fill_progress(s);
    filled >= total
}

// Assemble the current prompt string for the active template (`{var}` left intact when unfilled, values trimmed).
fn assembled_prompt(s: const PromptLibrary&) -> u8[>..] {
    var out: u8[>..] = [];
    let ti = active_template_idx(s);
    if ti < 0 { return out; }
    let tid = s.templates[ti].id;
    let segs = parse_prompt_segments(s.templates[ti].body);
    var si: i64 = 0;
    while si < segs.len {
        match segs[si] {
            Literal lit => {
                out.append(lit.text);
            },
            Variable v => {
                let val = trim_ws(variable_value(s, tid, v.name));
                if val.len == 0 {
                    out.push('{');
                    out.append(v.name);
                    out.push('}');
                } else {
                    out.append(val);
                }
            },
        }
        si += 1;
    }
    out
}

// Estimate token count (`~4` Unicode characters per token, minimum `1`).
fn estimated_tokens(s: const PromptLibrary&) -> i64 {
    let assembled = assembled_prompt(s);
    let chars = kui::utf8_char_count(assembled);
    max(1, (chars + 3) / 4)
}

fn push_toast(s: PromptLibrary&, msg: const u8[:]) {
    let now = kui_ui::now_secs();
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: now,
        paused: 0.0,
        hover_start: -1.0,
    };
    s.has_toast = true;
}

// Copy the assembled prompt to the clipboard and emit `Copied`.
fn copy_prompt(s: PromptLibrary&, ui: kui_ui::Ui&) -> u8[>..] {
    let prompt = assembled_prompt(s);
    let _ = kui::clipboard_write(ui, prompt);
    s.has_copied = true;
    s.copied_at = kui_ui::now_secs();
    push_toast(s, kui::tr(ui, "Prompt copied to clipboard", "提示词已复制到剪贴板"));
    emit_event(s, PromptLibraryEvent.Copied { prompt: buf1536(prompt) });
    prompt
}

// Headless `copy_prompt` overload without a `Ui` handle.
fn copy_prompt(s: PromptLibrary&) -> u8[>..] {
    let prompt = assembled_prompt(s);
    s.has_copied = true;
    s.copied_at = kui_ui::now_secs();
    push_toast(s, kui::tr("Prompt copied to clipboard", "提示词已复制到剪贴板"));
    emit_event(s, PromptLibraryEvent.Copied { prompt: buf1536(prompt) });
    prompt
}

fn dispatch_use_prompt(s: PromptLibrary&, toast_text: const u8[:]) -> bool {
    if !is_ready(s) { return false; }
    let ti = active_template_idx(s);
    if ti < 0 { return false; }
    let tid = s.templates[ti].id;
    let vars = body_variable_names(s.templates[ti].body);
    var pairs: PromptVarPair[..16] = [];
    var vi: i64 = 0;
    while vi < vars.len && pairs.len < MAX_USED_VARS {
        let vname = vars[vi];
        let trimmed = trim_ws(variable_value(s, tid, vname));
        pairs.push(PromptVarPair {
            name: vname,
            value: buf160(trimmed),
        });
        vi += 1;
    }
    let prompt = assembled_prompt(s);
    push_toast(s, toast_text);
    emit_event(s, PromptLibraryEvent.Used {
        template_id: tid,
        prompt: buf1536(prompt),
        values: pairs,
    });
    true
}

// Dispatch the assembled prompt if all variables are filled (uses active UI language for toast).
fn use_prompt(s: PromptLibrary&, ui: kui_ui::Ui&) -> bool {
    dispatch_use_prompt(s, kui::tr(ui, "Prompt ready and sent", "提示词已填充并发送"))
}

// Dispatch the assembled prompt if all variables are filled (headless overload).
fn use_prompt(s: PromptLibrary&) -> bool {
    dispatch_use_prompt(s, kui::tr("Prompt ready and sent", "提示词已填充并发送"))
}

// --- Focus & Keyboard Flow Helpers ---

fn focus_or_fill_variable(s: PromptLibrary&, ui: kui_ui::Ui&, base: u64, vname: const u8[:]) {
    let ti = active_template_idx(s);
    if ti < 0 { return; }
    let tid = s.templates[ti].id;
    if trim_ws(variable_value(s, tid, vname)).len == 0 {
        let spec, has_spec = find_var_spec(s, tid, vname);
        if has_spec && spec.has_default {
            set_variable(s, tid, vname, spec.default_value);
        } else {
            set_variable(s, tid, vname, sample_for_variable(vname));
        }
    }
    ensure_editors(s, base);
    let ei = find_var_editor_idx(s, tid, vname, 0);
    if ei >= 0 {
        ui.set_focus(s.var_editors[ei].editor.id, false);
    }
}

fn focus_next_unfilled_or_use(s: PromptLibrary&, ui: kui_ui::Ui&, base: u64) {
    let ti = active_template_idx(s);
    if ti < 0 { return; }
    let tid = s.templates[ti].id;
    let vars = body_variable_names(s.templates[ti].body);
    ensure_editors(s, base);
    var vi: i64 = 0;
    while vi < vars.len {
        let vname = vars[vi];
        if trim_ws(variable_value(s, tid, vname)).len == 0 {
            let ei = find_var_editor_idx(s, tid, vname, 0);
            if ei >= 0 {
                ui.set_focus(s.var_editors[ei].editor.id, true);
                return;
            }
        }
        vi += 1;
    }
    let _ = use_prompt(s, ui);
}

// --- Pre-Render Interaction Pass (Zero 1-Frame Stale Bugs) ---

fn update(s: PromptLibrary&, ui: kui_ui::Ui&, base: u64) {
    if !s.initialized {
        init_prompt_library(s, s.id_str());
    }
    if s.loading {
        return;
    }
    if s.empty || s.templates.len == 0 {
        if ui.was_clicked(empty_load_eid(base)) {
            s.empty = false;
            if s.templates.len == 0 {
                let defaults = default_prompt_templates();
                load_templates(s, defaults);
            } else {
                ensure_editors(s, base);
            }
        }
        return;
    }

    ensure_editors(s, base);

    // 1. Search editor focus & keyboard handling (Escape clears query & unfocuses BEFORE filtering).
    if ui.was_clicked(search_box_eid(base)) || ui.was_clicked(s.search_editor.id) {
        ui.set_focus(s.search_editor.id, false);
    }
    let search_ev = s.search_editor.handle_input(ui);
    if search_ev == kui::EditEvent.Cancelled {
        kui::set_text(s.search_editor, "");
        ui.set_focus(base, false);
    }

    // 2. Sidebar template selection clicks.
    var ti: i64 = 0;
    while ti < s.templates.len {
        let tid = s.templates[ti].id;
        if ui.was_clicked(tpl_row_eid(base, tid)) {
            let _ = select_template(s, tid);
            break;
        }
        ti += 1;
    }

    // 3. Quick-fill {{var}} pill clicks for active template.
    let active_ti = active_template_idx(s);
    if active_ti >= 0 {
        let active_tid = s.templates[active_ti].id;
        let vars = body_variable_names(s.templates[active_ti].body);
        var vi: i64 = 0;
        while vi < vars.len {
            let vname = vars[vi];
            if ui.was_clicked(var_pill_eid(base, active_tid, vname)) {
                focus_or_fill_variable(s, ui, base, vname);
            }
            vi += 1;
        }

        // 4. Inline variable chip clicks & editor events (Changed / Submitted / Cancelled).
        ensure_editors(s, base);
        var ei: i64 = 0;
        while ei < s.var_editors.len {
            if bytes_eq(s.var_editors[ei].template_id, active_tid) {
                let vname = s.var_editors[ei].var_name;
                let occ = s.var_editors[ei].occurrence;
                let chip_id = var_chip_eid(base, active_tid, vname, occ);
                let ed_id = s.var_editors[ei].editor.id;
                if ui.was_clicked(chip_id) || ui.was_clicked(ed_id) {
                    ui.set_focus(ed_id, false);
                }
            }
            ei += 1;
        }

        var submitted = false;
        var cancelled = false;
        ei = 0;
        while ei < s.var_editors.len {
            if bytes_eq(s.var_editors[ei].template_id, active_tid) {
                let ev = s.var_editors[ei].editor.handle_input(ui);
                if ev == kui::EditEvent.Changed {
                    let vname = s.var_editors[ei].var_name;
                    let next_val = buf256(kui::text_value(s.var_editors[ei].editor));
                    set_variable(s, active_tid, vname, next_val);
                } else if ev == kui::EditEvent.Submitted {
                    let vname = s.var_editors[ei].var_name;
                    let next_val = buf256(kui::text_value(s.var_editors[ei].editor));
                    if !bytes_eq(next_val, variable_value(s, active_tid, vname)) {
                        set_variable(s, active_tid, vname, next_val);
                    }
                    submitted = true;
                } else if ev == kui::EditEvent.Cancelled {
                    cancelled = true;
                }
            }
            ei += 1;
        }
        if submitted {
            focus_next_unfilled_or_use(s, ui, base);
        } else if cancelled {
            ui.set_focus(base, false);
        }
    }

    // 5. Footer Copy & Use prompt buttons.
    if ui.was_clicked(copy_btn_eid(base)) {
        let _ = copy_prompt(s, ui);
    }
    if ui.was_clicked(use_btn_eid(base)) {
        let _ = use_prompt(s, ui);
    }
}

// --- Visual Sub-Components (Extracted Helpers for libtcc -O2 Safety) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

// Tactile interactive button/pill matching Rust `pro_tactile` (Slide::snappy hover/press + selection blend).
fn pl_tactile(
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
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "t-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "t-prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, kui_ui::eid_child(eid, "t-sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    var box = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .relative()
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bdr_c.a > 0.001 {
        box = box.border_1().border_color(bdr_c);
    }
    box.child(kui_ui::div(ui).relative().top(0.5 * down).child(content))
}

fn template_matches_query(tpl: const TemplateRecord&, q: const u8[:]) -> bool {
    if q.len == 0 { return true; }
    contains_ci(tpl.title, q)
        || contains_ci(tpl.title_zh, q)
        || contains_ci(tpl.category, q)
        || contains_ci(tpl.category_zh, q)
}

fn render_sidebar_list(
    ui: kui_ui::Ui&,
    base: u64,
    templates: const TemplateRecord[:],
    active_id: const u8[:],
    query: const u8[:],
    zh: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let surface = tpl_list_surface_eid(base);
    var active_in_filtered = false;
    var match_count: i64 = 0;
    var scan: i64 = 0;
    while scan < templates.len {
        if template_matches_query(templates[scan], query) {
            match_count += 1;
            if bytes_eq(templates[scan].id, active_id) {
                active_in_filtered = true;
            }
        }
        scan += 1;
    }

    let active_rid = tpl_row_eid(base, active_id);
    let surf_b = ui.bounds_of(surface);
    let act_b = ui.bounds_of(active_rid);
    let pill_ready = active_in_filtered && surf_b.size.width >= 1.0 && act_b.size.height >= 1.0;

    var tpl_list = kui_ui::div(ui)
        .id_u64(surface)
        .mt(8.0)
        .w_full()
        .relative()
        .flex_col()
        .gap(2.0);

    if active_in_filtered {
        tpl_list = tpl_list.child(kui::pro_pill_indicator(
            ui,
            surface,
            active_rid,
            6.0,
            p.select,
            kgpui::transparent_black(),
            false,
        ));
    }

    if match_count == 0 {
        return tpl_list.child(
            kui_ui::div(ui)
                .h(32.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No matching prompts", "未找到匹配模板"))
                        .text_size(12.0)
                        .text_color(p.muted)
                )
        );
    }

    var idx: i64 = 0;
    while idx < templates.len {
        let tpl = templates[idx];
        if template_matches_query(tpl, query) {
            let is_sel = bytes_eq(tpl.id, active_id);
            let rid = tpl_row_eid(base, tpl.id);
            let tag_bg, tag_fg = tone_colors(tpl.tone, p);
            let row_title: const u8[:] = if zh { tpl.title_zh } else { tpl.title };
            let row_cat: const u8[:] = if zh { tpl.category_zh } else { tpl.category };

            var title_el = kui_ui::text_el(ui, row_title)
                .text_size(12.5)
                .text_color(if is_sel { p.ink } else { p.text })
                .truncate()
                .whitespace_nowrap();
            if is_sel {
                title_el = title_el.font_medium();
            }

            var row = kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.Button)
                .aria_label(row_title)
                .selected(is_sel)
                .tab_index(0)
                .w_full()
                .h(32.0)
                .pl(8.0)
                .pr(6.0)
                .relative()
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .cursor_pointer()
                .focus_ring(p.focus);

            if is_sel && !pill_ready {
                row = row.bg(p.select);
            } else if !is_sel {
                row = row.hover_bg(p.hover.opacity(0.45));
            }
            if ui.control_pressed(rid) {
                row = row.top(1.0);
            }

            row = row
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .overflow_hidden()
                        .child(title_el)
                )
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .flex_none()
                        .rounded(5.0)
                        .bg(tag_bg)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, row_cat)
                                .text_size(10.5)
                                .font_medium()
                                .text_color(tag_fg)
                                .whitespace_nowrap()
                        )
                );

            tpl_list = tpl_list.child(row);
        }
        idx += 1;
    }
    tpl_list
}

fn render_mini_bars(
    ui: kui_ui::Ui&,
    s: const PromptLibrary&,
    tid: const u8[:],
    unique_vars: const u8[..48][:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui).flex_row().items_center().gap(2.5);
    var idx: i64 = 0;
    while idx < unique_vars.len {
        let is_on = trim_ws(variable_value(s, tid, unique_vars[idx])).len > 0;
        row = row.child(
            kui_ui::div(ui)
                .size(6.0)
                .flex_none()
                .rounded(1.5)
                .bg(if is_on { p.blue } else { p.chip_hover })
        );
        idx += 1;
    }
    row
}

fn render_var_pills(
    ui: kui_ui::Ui&,
    s: const PromptLibrary&,
    base: u64,
    tid: const u8[:],
    unique_vars: const u8[..48][:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .mt(8.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);
    var idx: i64 = 0;
    while idx < unique_vars.len {
        let vname = unique_vars[idx];
        let is_on = trim_ws(variable_value(s, tid, vname)).len > 0;
        let pill_lbl = str("{{", vname, "}}");
        let content = kui_ui::div(ui)
            .h(21.0)
            .px_pad(6.5)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui::pro_check_draw(ui, var_chk_eid(base, tid, vname), is_on, 11.5, false, p.blue))
            .child(
                kui_ui::text_el(ui, pill_lbl)
                    .text_size(11.0)
                    .font_medium()
                    .text_color(if is_on { p.blue } else { p.text })
                    .whitespace_nowrap()
            );
        row = row.child(pl_tactile(
            ui,
            var_pill_eid(base, tid, vname),
            pill_lbl,
            5.0,
            if is_on { p.accent_soft } else { p.chip },
            if is_on { p.blue.opacity(0.20) } else { p.chip_hover },
            if is_on { p.blue.opacity(0.38) } else { p.line_strong },
            p.line_strong,
            is_on,
            content,
            p,
        ));
        idx += 1;
    }
    row
}

fn append_literal_words(
    ui: kui_ui::Ui&,
    flow_in: kui_ui::El,
    literal: const u8[:],
    font_size: f32,
    line_h: f32,
    color: kgpui::Hsla,
) -> kui_ui::El {
    var flow = flow_in;
    var pos: i64 = 0;
    while pos < literal.len {
        while pos < literal.len && is_ascii_ws(literal[pos]) {
            pos += 1;
        }
        let start = pos;
        while pos < literal.len && !is_ascii_ws(literal[pos]) {
            pos += 1;
        }
        if pos > start {
            flow = flow.child(
                kui_ui::text_el(ui, literal[start..pos])
                    .text_size(font_size)
                    .line_height(line_h)
                    .text_color(color)
                    .whitespace_nowrap()
            );
        }
    }
    flow
}

fn render_sentence_and_preview(
    ui: kui_ui::Ui&,
    s: const PromptLibrary&,
    base: u64,
    tid: const u8[:],
    segments: const PromptSegment[:],
    flash_alpha: f32,
    unfilled_bg: kgpui::Hsla,
    unfilled_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El, kui_ui::El {
    var sentence_flow = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(4.0)
        .gap_y(6.0);

    var preview_flow = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(4.0)
        .gap_y(4.0);

    var occs: VarOccCount[>..] = [];
    var si: i64 = 0;
    while si < segments.len {
        match segments[si] {
            Literal lit => {
                sentence_flow = append_literal_words(ui, sentence_flow, lit.text, 13.0, 22.0, p.ink);
                preview_flow = append_literal_words(ui, preview_flow, lit.text, 12.5, 19.0, p.text);
            },
            Variable v => {
                let occ = count_and_bump_occ(occs, v.name);
                let cur_val = variable_value(s, tid, v.name);
                let trimmed_val = trim_ws(cur_val);
                let is_filled = trimmed_val.len > 0;
                let is_flashing = s.has_flash
                    && bytes_eq(s.flash_tid, tid)
                    && bytes_eq(s.flash_var, v.name)
                    && flash_alpha > 0.02;

                let char_len = if is_filled {
                    kui::utf8_char_count(cur_val)
                } else {
                    kui::utf8_char_count(v.name)
                };
                let chip_w = min(224.0, max(58.0, (char_len as f32) * 7.4 + 18.0));

                let base_bg = if is_filled { p.accent_soft } else { unfilled_bg };
                let chip_bg = if is_flashing {
                    kui::pro_mix_color(base_bg, p.blue.opacity(0.30), flash_alpha)
                } else {
                    base_bg
                };
                let chip_border = if is_filled {
                    p.blue.opacity(0.42)
                } else {
                    unfilled_border
                };

                let ei = find_var_editor_idx(s, tid, v.name, occ);
                let chip_id = var_chip_eid(base, tid, v.name, occ);
                var chip = kui_ui::div(ui)
                    .id_u64(chip_id)
                    .w(chip_w)
                    .h(23.0)
                    .px_pad(6.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(chip_bg)
                    .border_1()
                    .border_color(chip_border)
                    .flex_row()
                    .items_center()
                    .cursor_text();

                if ei >= 0 {
                    chip = chip.child(kui::input_line(
                        ui,
                        s.var_editors[ei].editor,
                        v.name,
                        13.0,
                        21.0,
                        p.ink,
                        p.muted,
                        p.accent_soft,
                    ));
                }
                sentence_flow = sentence_flow.child(chip);

                let pp_id = preview_pill_eid(base, tid, v.name, occ);
                if is_filled {
                    let prev_bg = if is_flashing {
                        kui::pro_mix_color(p.accent_soft, p.blue.opacity(0.28), flash_alpha)
                    } else {
                        p.accent_soft
                    };
                    preview_flow = preview_flow.child(
                        kui_ui::div(ui)
                            .id_u64(pp_id)
                            .px_pad(5.0)
                            .py_pad(0.5)
                            .flex_none()
                            .rounded(4.0)
                            .bg(prev_bg)
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, trimmed_val)
                                    .text_size(12.5)
                                    .line_height(18.0)
                                    .font_medium()
                                    .text_color(if p.dark { p.strong } else { p.blue })
                                    .whitespace_nowrap()
                            )
                    );
                } else {
                    preview_flow = preview_flow.child(
                        kui_ui::div(ui)
                            .id_u64(pp_id)
                            .px_pad(5.0)
                            .py_pad(0.5)
                            .flex_none()
                            .rounded(4.0)
                            .bg(unfilled_bg)
                            .border_1()
                            .border_color(p.line_strong)
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, str("{{", v.name, "}}"))
                                    .text_size(11.5)
                                    .line_height(17.0)
                                    .font_medium()
                                    .text_color(p.muted)
                                    .whitespace_nowrap()
                            )
                    );
                }
            },
        }
        si += 1;
    }

    return sentence_flow, preview_flow;
}

fn render_loading_state(
    ui: kui_ui::Ui&,
    base: u64,
    width: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let inner_w = max(120.0, min(640.0, width) - 28.0);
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
                .max_w(640.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .p(14.0)
                .flex_col()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, min(220.0, inner_w), 16.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(600.0, inner_w), 140.0, 8.0, phase + 0.14))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(600.0, inner_w), 36.0, 6.0, phase + 0.28))
        )
}

fn render_empty_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let cta_lbl = kui::tr(ui, "Load starter prompts", "加载示例模板");
    let cta_btn = pl_tactile(
        ui,
        empty_load_eid(base),
        cta_lbl,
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
            .justify_center()
            .child(
                kui_ui::text_el(ui, cta_lbl)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            ),
        p,
    );

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(card_eid(base))
                .w_full()
                .max_w(640.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .p(28.0)
                .flex_col()
                .items_center()
                .justify_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .size(40.0)
                        .rounded(kui::surface_radius())
                        .bg(p.subtle)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 20.0, p.muted))
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No saved prompt templates", "暂无已保存的提示词模板"))
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Create reusable prompt templates with {variable} slots for your team.",
                            "创建带 {variable} 占位符的可复用提示词模板。",
                        ),
                    )
                    .max_w(320.0)
                    .text_size(13.0)
                    .line_height(19.0)
                    .text_color(p.muted)
                    .text_center()
                )
                .child(kui_ui::div(ui).pt(4.0).child(cta_btn))
        )
}

// --- Main Render ---

fn render(s: PromptLibrary&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(s.id_str());

    // 1. Process ALL interactions BEFORE constructing UI (zero 1-frame stale state).
    update(s, ui, base);

    // 2. Measure own container width with Rust responsive breakpoint (< 540.0).
    let measured = ui.bounds_of(base).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if measured <= 1.0 && !rm {
        ui.request_animation_frame();
    }
    let width: f32 = if measured > 10.0 && !vp_changed {
        measured
    } else if ui.viewport_w > 10.0 {
        ui.viewport_w
    } else {
        s.measured_width
    };
    s.measured_width = width;
    let narrow = width < 540.0;

    if s.loading {
        if !s.skeleton_init {
            s.skeleton_init = true;
            s.skeleton_clock.restart(rm);
        }
        let phase: f32 = if rm {
            0.3
        } else {
            ui.request_animation_frame();
            let raw_age = s.skeleton_clock.age(rm);
            let cycles = raw_age / 1.4;
            cycles - floor(cycles)
        };
        return render_loading_state(ui, base, width, phase, p);
    }

    if s.empty || s.templates.len == 0 {
        return render_empty_state(ui, base, p);
    }

    // 3. Exact palette tokens from Rust prompt_library.rs.
    let split_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let side_bg = if p.dark { kui_ui::rgb(0x17171a) } else { kui_ui::rgb(0xfafafb) };
    let search_bg = if p.dark { kui_ui::rgb(0x202024) } else { kui_ui::rgb(0xffffff) };
    let preview_bg = if p.dark { kui_ui::rgb(0x151518) } else { kui_ui::rgb(0xf7f7f9) };
    let card_shell_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let card_shell_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.075) };
    let unfilled_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.065) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.045) };
    let unfilled_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.16) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.13) };

    // 4. Quadratic 0.85s blue flash & 1.8s copied state (strictly gated on !rm).
    let now = kui_ui::now_secs();
    var flash_alpha: f32 = 0.0;
    if !rm && s.has_flash {
        let age = (now - s.flash_at) as f32;
        if age >= 0.0 && age < 0.85 {
            ui.request_animation_frame();
            let rem = 1.0 - age / 0.85;
            flash_alpha = rem * rem;
        }
    }
    let copied_age = (now - s.copied_at) as f32;
    let recently_copied = s.has_copied && copied_age >= 0.0 && copied_age < 1.8;
    if recently_copied && !rm {
        ui.request_animation_frame();
    }

    // 5. Sidebar (220px desktop / full width narrow) with search input_line & gliding pro_pill_indicator.
    let search_ph = kui::tr(ui, "Search templates", "搜索模板");
    let query_trimmed = trim_ws(kui::text_value(s.search_editor));
    let search_box = kui_ui::div(ui)
        .id_u64(search_box_eid(base))
        .mt(10.0)
        .w_full()
        .h(28.0)
        .pl(7.0)
        .pr(8.0)
        .rounded(6.0)
        .bg(search_bg)
        .border_1()
        .border_color(split_border)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 13.5, p.muted))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .h(20.0)
                .flex_row()
                .items_center()
                .child(kui::input_line(ui, s.search_editor, search_ph, 12.5, 20.0, p.ink, p.muted, p.accent_soft))
        );

    let side_heading: const u8[:] = if zh { s.title_zh } else { s.title };
    let tpl_list = render_sidebar_list(ui, base, s.templates, s.active_id, query_trimmed, zh, p);

    var sidebar = kui_ui::div(ui)
        .id_u64(sidebar_eid(base))
        .bg(side_bg)
        .pt(12.0)
        .px_pad(8.0)
        .pb(10.0)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .px_pad(8.0)
                .h(20.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::text_el(ui, side_heading)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::text_el(ui, str(s.templates.len))
                        .text_size(12.0)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                )
        )
        .child(search_box)
        .child(tpl_list);

    if narrow {
        sidebar = sidebar.w_full().border_b_1().border_color(split_border);
    } else {
        sidebar = sidebar.w(220.0).flex_none().border_r_1().border_color(split_border);
    }

    // 6. Active template right-hand editor & preview panel wrapped in pro_view_transition.
    let active_ti = active_template_idx(s);
    let filled_cnt, total_cnt = active_fill_progress(s);
    let main_panel = if active_ti >= 0 {
        let tpl = s.templates[active_ti];
        let tid = tpl.id;
        let tag_bg, tag_fg = tone_colors(tpl.tone, p);
        let panel_title: const u8[:] = if zh { tpl.title_zh } else { tpl.title };
        let panel_cat: const u8[:] = if zh { tpl.category_zh } else { tpl.category };
        let unique_vars = body_variable_names(tpl.body);
        let mini_bars = render_mini_bars(ui, s, tid, unique_vars, p);

        let count_text = if zh {
            str("已填 ", filled_cnt, " / ", total_cnt)
        } else {
            str(filled_cnt, " of ", total_cnt, " filled")
        };

        let panel_head = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(
                        kui_ui::text_el(ui, panel_title)
                            .text_size(13.5)
                            .font_medium()
                            .text_color(p.strong)
                            .whitespace_nowrap()
                    )
                    .child(
                        kui_ui::div(ui)
                            .h(18.0)
                            .px_pad(6.0)
                            .flex_none()
                            .rounded(5.0)
                            .bg(tag_bg)
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, panel_cat)
                                    .text_size(10.5)
                                    .font_medium()
                                    .text_color(tag_fg)
                                    .whitespace_nowrap()
                            )
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(mini_bars)
                    .child(kui::pro_swap_label(ui, fill_cnt_lbl_eid(base), count_text, 12.0, p.muted, false))
            );

        let segments = parse_prompt_segments(tpl.body);
        let sentence_flow, preview_flow = render_sentence_and_preview(
            ui,
            s,
            base,
            tid,
            segments,
            flash_alpha,
            unfilled_bg,
            unfilled_border,
            p,
        );

        var inner = kui_ui::div(ui)
            .w_full()
            .pt(12.0)
            .px_pad(16.0)
            .pb(16.0)
            .flex_col()
            .child(panel_head);

        if unique_vars.len > 0 {
            inner = inner.child(render_var_pills(ui, s, base, tid, unique_vars, p));
        }

        inner = inner
            .child(sentence_flow)
            .child(
                kui_ui::div(ui)
                    .mt(14.0)
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "PREVIEW", "实时预览"))
                            .text_size(10.5)
                            .font_medium()
                            .text_color(p.muted)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(preview_box_eid(base))
                    .mt(5.0)
                    .w_full()
                    .py_pad(9.0)
                    .px_pad(12.0)
                    .rounded(8.0)
                    .bg(preview_bg)
                    .border_1()
                    .border_color(split_border)
                    .child(preview_flow)
            );

        kui_ui::div(ui)
            .id_u64(main_panel_eid(base))
            .flex_1()
            .min_w_0()
            .child(kui::pro_view_transition(
                ui,
                panel_vtx_eid(base),
                kui_ui::eid_hash(tid) as i64,
                inner,
            ))
    } else {
        kui_ui::div(ui).id_u64(main_panel_eid(base)).flex_1().min_w_0()
    };

    // 7. Footer: Unicode-char token estimate, status note, tactile Copy (with pro_check_draw) & Use prompt.
    let missing = max(0, total_cnt - filled_cnt);
    let ready = missing == 0;
    let est_tokens = estimated_tokens(s);
    let tok_text = str("~ ", est_tokens, " tokens");

    let status_str = if ready {
        str(kui::tr(ui, "All variables filled", "变量已全部填妥"))
    } else if zh {
        str("还差 ", missing, " 个变量待填写")
    } else if missing == 1 {
        str("1 variable missing")
    } else {
        str(missing, " variables missing")
    };
    let status_note = kui::pro_swap_label(
        ui,
        foot_status_lbl_eid(base),
        status_str,
        12.0,
        if ready { p.green_ink } else { p.muted },
        false,
    );

    let copy_lbl = if recently_copied {
        kui::tr(ui, "Copied", "已复制")
    } else {
        kui::tr(ui, "Copy", "复制")
    };
    let copy_icon_slot = kui_ui::div(ui)
        .relative()
        .size(14.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .opacity(if recently_copied { 0.0 } else { 1.0 })
                .child(kui::pro_icon(ui, kui::ProIcon.Copy, 13.5, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .opacity(if recently_copied { 1.0 } else { 0.0 })
                .child(kui::pro_check_draw(ui, foot_copy_chk_eid(base), recently_copied, 14.0, false, p.green))
        );

    let copy_btn = pl_tactile(
        ui,
        copy_btn_eid(base),
        kui::tr(ui, "Copy prompt", "复制提示词"),
        6.0,
        if recently_copied { p.green_soft } else { p.card },
        p.hover,
        if recently_copied { p.green.opacity(0.38) } else { p.line },
        p.line_strong,
        recently_copied,
        kui_ui::div(ui)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(copy_icon_slot)
            .child(kui::pro_swap_label(
                ui,
                foot_copy_lbl_eid(base),
                copy_lbl,
                12.5,
                if recently_copied { p.green_ink } else { p.strong },
                true,
            )),
        p,
    );

    let use_text: const u8[:] = if zh { s.use_label_zh } else { s.use_label };
    let use_btn = if ready {
        pl_tactile(
            ui,
            use_btn_eid(base),
            use_text,
            6.0,
            p.primary,
            if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.88) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.84) },
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .h(28.0)
                .pl(10.0)
                .pr(8.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::text_el(ui, use_text)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.on_primary)
                        .whitespace_nowrap()
                )
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.5, p.on_primary)),
            p,
        )
    } else {
        kui_ui::div(ui)
            .id_u64(use_btn_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(use_text)
            .disabled(true)
            .tab_index(-1)
            .h(28.0)
            .pl(10.0)
            .pr(8.0)
            .flex_none()
            .rounded(6.0)
            .bg(p.chip)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(
                kui_ui::text_el(ui, use_text)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.muted)
                    .whitespace_nowrap()
            )
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.5, p.muted))
    };

    var footer = kui_ui::div(ui)
        .id_u64(footer_eid(base))
        .w_full()
        .pl(16.0)
        .pr(8.0)
        .bg(side_bg)
        .border_t_1()
        .border_color(split_border)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0);
    if narrow {
        footer = footer.min_h(44.0).py_pad(6.0).flex_wrap();
    } else {
        footer = footer.h(44.0);
    }
    footer = footer
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_swap_label(ui, tok_swap_eid(base), tok_text, 12.0, p.muted, false))
                .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
                .child(status_note)
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(copy_btn)
                .child(use_btn)
        );

    var split = kui_ui::div(ui).w_full();
    if narrow {
        split = split.flex_col().child(sidebar).child(main_panel);
    } else {
        split = split.flex_row().child(sidebar).child(main_panel);
    }

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(640.0)
        .rounded(10.0)
        .bg(card_shell_bg)
        .border_1()
        .border_color(card_shell_border)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(split)
        .child(footer);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .relative()
        .flex_row()
        .justify_center()
        .child(card);

    if s.has_toast && s.toast_msg.len > 0 {
        let prev_redraw = ui.needs_redraw;
        let toast_el = kui::pro_timed_toast(ui, toast_eid(base), s.toast_timer, s.toast_msg).overlay();
        if rm {
            ui.needs_redraw = prev_redraw;
        }
        root = root.child(toast_el);
    }
    root
}

// --- Session-Isolated Preview Demo (previews[16] + per-slot unique editor IDs) ---

var previews: PromptLibrary[16] = [PromptLibrary {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("prompt-library"); }
    buf48(str("prompt-library-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let lib .= previews[slot];
    if kui_ui::begin_demo(ui, str("demo:prompt_library:session:", slot)) {
        let sid = preview_slot_id(slot);
        init_prompt_library(lib, sid);
    }
    lib.render(ui)
}
