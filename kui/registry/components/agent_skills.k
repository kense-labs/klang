// AgentSkills — Agent skills catalog & management screen with category/scope filters,
// live search, installed/discover grids, 14-day run chart, SKILL.md roundtrip, and 4-step creator modal.
// Direct 1:1 pure-K source-to-source port of upstream KUI `registry/src/components/agent_skills.rs`.

namespace kui_agent_skills;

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
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const INSTALL_RING_MS: f32 = 1400.0;
const INSTALL_DONE_HOLD_MS: f32 = 420.0;
const DRAFT_TWINKLE_MS: f32 = 650.0;
const FRESH_LANDED_MS: f32 = 1400.0;

const SVG_FEATHER: const u8[:] = "<path d=\"M5.07579 17C4.08939 4.54502 12.9123 1.0121 19.9734 2.22417C20.2585 6.35185 18.2389 7.89748 14.3926 8.61125C15.1353 9.38731 16.4477 10.3639 16.3061 11.5847C16.2054 12.4534 15.6154 12.8797 14.4355 13.7322C11.8497 15.6004 8.85421 16.7785 5.07579 17Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M4 22C4 15.5 7.84848 12.1818 10.5 10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_REPORT: const u8[:] = "<path d=\"M10.5 8H18.5M10.5 12H13M18.5 12H16M10.5 16H13M18.5 16H16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7 7.5H6C4.11438 7.5 3.17157 7.5 2.58579 8.08579C2 8.67157 2 9.61438 2 11.5V18C2 19.3807 3.11929 20.5 4.5 20.5C5.88071 20.5 7 19.3807 7 18V7.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M16 3.5H11C10.07 3.5 9.60504 3.5 9.22354 3.60222C8.18827 3.87962 7.37962 4.68827 7.10222 5.72354C7 6.10504 7 6.57003 7 7.5V18C7 19.3807 5.88071 20.5 4.5 20.5H16C18.8284 20.5 20.2426 20.5 21.1213 19.6213C22 18.7426 22 17.3284 22 14.5V9.5C22 6.67157 22 5.25736 21.1213 4.37868C20.2426 3.5 18.8284 3.5 16 3.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_GLOBE_SEARCH: const u8[:] = "<path d=\"M22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M20 5.69899C19.0653 5.76636 17.8681 6.12824 17.0379 7.20277C15.5385 9.14361 14.039 9.30556 13.0394 8.65861C11.5399 7.6882 12.8 6.11636 11.0401 5.26215C9.89313 4.70542 9.73321 3.19045 10.3716 2\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M2 11C2.7625 11.6621 3.83046 12.2682 5.08874 12.2682C7.68843 12.2682 8.20837 12.7649 8.20837 14.7518C8.20837 16.7387 8.20837 16.7387 8.72831 18.2288C9.06651 19.1981 9.18472 20.1674 8.5106 21\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M19.8988 19.9288L22 22M21.1083 17.0459C21.1083 19.2805 19.2932 21.0919 17.0541 21.0919C14.8151 21.0919 13 19.2805 13 17.0459C13 14.8114 14.8151 13 17.0541 13C19.2932 13 21.1083 14.8114 21.1083 17.0459Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
const SVG_PULL_REQUEST: const u8[:] = "<path d=\"M6 8L6 16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M18 16V12C18 9.17156 18 7.75735 17.1213 6.87867C16.2426 5.99999 14.8284 5.99999 12 5.99999L11 5.99999M11 5.99999C11 5.29976 12.9943 3.99152 13.5 3.49999M11 5.99999C11 6.70022 12.9943 8.00846 13.5 8.49999\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"6\" cy=\"18\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><circle cx=\"6\" cy=\"6\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><circle cx=\"18\" cy=\"18\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle>";
const SVG_CHART_NODES: const u8[:] = "<path d=\"M4 15L4 19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 9L12 19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M22 22L2 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20 13L20 19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.60009 8.79993C5.23521 8.31419 4.6543 8 4 8C2.89543 8 2 8.89543 2 10C2 11.1046 2.89543 12 4 12C5.10457 12 6 11.1046 6 10C6 9.54973 5.8512 9.13421 5.60009 8.79993ZM5.60009 8.79993L10.3999 5.20007M10.3999 5.20007C10.7648 5.68581 11.3457 6 12 6C12.783 6 13.4609 5.55006 13.7892 4.89462M10.3999 5.20007C10.1488 4.86579 10 4.45027 10 4C10 2.89543 10.8954 2 12 2C13.1046 2 14 2.89543 14 4C14 4.32158 13.9241 4.62543 13.7892 4.89462M13.7892 4.89462L18.2108 7.10538M18.2108 7.10538C18.0759 7.37457 18 7.67842 18 8C18 9.10457 18.8954 10 20 10C21.1046 10 22 9.10457 22 8C22 6.89543 21.1046 6 20 6C19.217 6 18.5391 6.44994 18.2108 7.10538Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const SVG_PDF: const u8[:] = "<path d=\"M20 13V10.6569C20 9.83935 20 9.4306 19.8478 9.06306C19.6955 8.69552 19.4065 8.40649 18.8284 7.82843L14.0919 3.09188C13.593 2.593 13.3436 2.34355 13.0345 2.19575C12.9702 2.165 12.9044 2.13772 12.8372 2.11401C12.5141 2 12.1614 2 11.4558 2C8.21082 2 6.58831 2 5.48933 2.88607C5.26731 3.06508 5.06508 3.26731 4.88607 3.48933C4 4.58831 4 6.21082 4 9.45584V13M13 2.5V3C13 5.82843 13 7.24264 13.8787 8.12132C14.7574 9 16.1716 9 19 9H19.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M19.75 16H17.25C16.6977 16 16.25 16.4477 16.25 17V19M16.25 19V22M16.25 19H19.25M4.25 22V19.5M4.25 19.5V16H6C6.9665 16 7.75 16.7835 7.75 17.75C7.75 18.7165 6.9665 19.5 6 19.5H4.25ZM10.25 16H11.75C12.8546 16 13.75 16.8954 13.75 18V20C13.75 21.1046 12.8546 22 11.75 22H10.25V16Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_TRANSLATE: const u8[:] = "<path d=\"M2 12C2 13.0519 2.18046 14.0616 2.51212 15M13.0137 8.99997H21.5015M11 15H2.51212M21.5015 8.99997C20.266 5.50439 16.9323 2.99997 13.0137 2.99997C14.6146 2.99997 15.9226 6.76197 16.0091 11.5M21.5015 8.99997C21.7803 9.78864 21.9522 10.6278 22 11.5M2.51212 15C3.74763 18.4956 7.08134 21 11 21C9.45582 21 8.18412 17.4999 8.01831 13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M2 5.29734C2 4.19897 2 3.64979 2.18738 3.22389C2.3861 2.77223 2.72861 2.40921 3.15476 2.1986C3.55661 2 4.07478 2 5.11111 2H6C7.88562 2 8.82843 2 9.41421 2.62085C10 3.2417 10 4.24095 10 6.23944V8.49851C10 9.37026 10 9.80613 9.73593 9.95592C9.47186 10.1057 9.12967 9.86392 8.4453 9.38036L8.34103 9.30669C7.84086 8.95329 7.59078 8.77658 7.30735 8.68563C7.02392 8.59468 6.72336 8.59468 6.12223 8.59468H5.11111C4.07478 8.59468 3.55661 8.59468 3.15476 8.39608C2.72861 8.18547 2.3861 7.82245 2.18738 7.37079C2 6.94489 2 6.39571 2 5.29734Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M22 17.2973C22 16.199 22 15.6498 21.8126 15.2239C21.6139 14.7722 21.2714 14.4092 20.8452 14.1986C20.4434 14 19.9252 14 18.8889 14H18C16.1144 14 15.1716 14 14.5858 14.6209C14 15.2417 14 16.2409 14 18.2394V20.4985C14 21.3703 14 21.8061 14.2641 21.9559C14.5281 22.1057 14.8703 21.8639 15.5547 21.3804L15.659 21.3067C16.1591 20.9533 16.4092 20.7766 16.6926 20.6856C16.9761 20.5947 17.2766 20.5947 17.8778 20.5947H18.8889C19.9252 20.5947 20.4434 20.5947 20.8452 20.3961C21.2714 20.1855 21.6139 19.8225 21.8126 19.3708C22 18.9449 22 18.3957 22 17.2973Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const SVG_SLIDES: const u8[:] = "<path d=\"M2.5 11C2.5 13.8284 2.5 15.2426 3.37868 16.1213C4.25736 17 5.67157 17 8.5 17H15.5C18.3284 17 19.7426 17 20.6213 16.1213C21.5 15.2426 21.5 13.8284 21.5 11V8C21.5 5.17157 21.5 3.75736 20.6213 2.87868C19.7426 2 18.3284 2 15.5 2H8.5C5.67157 2 4.25736 2 3.37868 2.87868C2.5 3.75736 2.5 5.17157 2.5 8V11Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7 22L12.0001 19L17 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 17V22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
const SVG_RECEIPT: const u8[:] = "<path d=\"M4 18.6458V8.05426C4 5.20025 4 3.77325 4.87868 2.88663C5.75736 2 7.17157 2 10 2H14C16.8284 2 18.2426 2 19.1213 2.88663C20 3.77325 20 5.20025 20 8.05426V18.6458C20 20.1575 20 20.9133 19.538 21.2108C18.7831 21.6971 17.6161 20.6774 17.0291 20.3073C16.5441 20.0014 16.3017 19.8485 16.0325 19.8397C15.7417 19.8301 15.4949 19.9768 14.9709 20.3073L13.06 21.5124C12.5445 21.8374 12.2868 22 12 22C11.7132 22 11.4555 21.8374 10.94 21.5124L9.02913 20.3073C8.54415 20.0014 8.30166 19.8485 8.03253 19.8397C7.74172 19.8301 7.49493 19.9768 6.97087 20.3073C6.38395 20.6774 5.21687 21.6971 4.46195 21.2108C4 20.9133 4 20.1575 4 18.6458Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 11H8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14 7L8 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_NOTEPAD: const u8[:] = "<path d=\"M16.5 2V5M7.5 2V5M12 2V5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M13 3.5H11C7.70017 3.5 6.05025 3.5 5.02513 4.52513C4 5.55025 4 7.20017 4 10.5V15C4 18.2998 4 19.9497 5.02513 20.9749C6.05025 22 7.70017 22 11 22H13C16.2998 22 17.9497 22 18.9749 20.9749C20 19.9497 20 18.2998 20 15V10.5C20 7.20017 20 5.55025 18.9749 4.52512C17.9497 3.5 16.2998 3.5 13 3.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8 15H12M8 11H16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const SAMPLE_UPLOADED_SKILL_MD: const u8[:] = "---\nname: Customer changelog\ndescription: Turns closed customer requests into personal follow-up notes\ncategory: Writing\n---\n\n## Triggers\n- Draft customer follow-ups for v2.9\n- Who asked for dark-mode exports?\n\n## Steps\n1. Matches shipped Linear issues to linked customer threads\n2. Drafts a short personal note per account\n3. Leaves drafts in Inbox for review\n";

// --- Domain Types (1:1 parity with `agent_skills.rs`) ---

enum SkillCategory {
    Writing,
    Research,
    Engineering,
    Data,
    Documents,
}

enum SkillFilterTab {
    All,
    Category { cat: SkillCategory },
}

enum SkillScopeTab {
    All,
    Installed,
    Discover,
}

enum SkillTone {
    Pink,
    Orange,
    Amber,
    Teal,
    Blue,
    Green,
    Purple,
}

enum SkillGlyph {
    Sparkles,
    Feather,
    Report,
    Mic,
    GlobeSearch,
    Search,
    PullRequest,
    Code,
    Filter,
    Chart,
    Pdf,
    Translate,
    Slides,
    Receipt,
    Users,
    Notes,
}

enum SkillSource {
    Builtin,
    Yours,
    Community { author: u8[..32] },
}

struct SkillRecentRun {
    task: u8[..64] = [],
    at: u8[..32] = [],
}

struct AgentSkill {
    id: u8[..48] = [],
    name: u8[..64] = [],
    description: u8[..160] = [],
    category: SkillCategory = SkillCategory.Writing,
    glyph: SkillGlyph = SkillGlyph.Sparkles,
    tone: SkillTone = SkillTone.Blue,
    source: SkillSource = SkillSource.Yours,
    version: u8[..16] = [],
    installed: bool = true,
    enabled: bool = true,
    weekly_uses: i32 = 0,
    has_installs: bool = false,
    community_installs: u8[..32] = [],
    daily_runs: i32[14] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    triggers: u8[..96][..6] = [],
    steps: u8[..128][..8] = [],
    needs: u8[..64][..4] = [],
    apps: u8[..32][..4] = [],
    used_in: SkillRecentRun[..4] = [],
}

enum AgentSkillsEventKind {
    Select,
    Toggle,
    Install,
    Remove,
    Create,
    Navigate,
}

struct AgentSkillsEvent {
    kind: AgentSkillsEventKind = AgentSkillsEventKind.Select,
    id: u8[..64] = [],
    enabled: bool = false,
    skill_name: u8[..64] = [],
    category: SkillCategory = SkillCategory.Writing,
}

enum NewSkillStep {
    Closed,
    ChooseWay,
    Describe,
    Drafting,
    Form,
    Upload,
}

struct AgentSkillsScreen {
    id_str: const u8[:] = "agent-skills",
    shell: kui::AppShell = kui::AppShell {
        id_str: "agent-skills-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Agent,
        active_nav: 4,
        side_cards: false,
        has_work_area: true,
        panel_open: true,
        panel_width: 360.0,
        sidebar_width: 248.0,
        ..
    },
    skills: AgentSkill[..24] = [],
    selected_id: u8[..48] = [],
    active_tab: SkillFilterTab = SkillFilterTab.All,
    scope_tab: SkillScopeTab = SkillScopeTab.All,
    search_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    describe_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Multi, .. },
    name_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    desc_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Multi, .. },
    editors_init: bool = false,
    installing_id: u8[..48] = [],
    installing_at: f64 = -10.0,
    fresh_landed_id: u8[..48] = [],
    fresh_landed_at: f64 = -10.0,
    modal_step: NewSkillStep = NewSkillStep.Closed,
    draft_started_at: f64 = -10.0,
    form_category: SkillCategory = SkillCategory.Writing,
    form_triggers: u8[..96][..6] = [],
    form_steps: u8[..128][..8] = [],
    show_skill_md: bool = false,
    loading: bool = false,
    empty: bool = false,
    standalone: bool = false,
    next_custom_seq: i64 = 16,
    boot_at: f64 = 0.0,
    measured_width: f32 = 752.0,
    events: AgentSkillsEvent[..8] = [],
}

// --- Fixed-capacity string buffer & text helpers ---

fn set16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 16) { dst.push(s[i]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set64(dst: u8[..64]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 64) { dst.push(s[i]); } }
fn set96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 96) { dst.push(s[i]); } }
fn set128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 128) { dst.push(s[i]); } }
fn set160(dst: u8[..160]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 160) { dst.push(s[i]); } }

fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }
fn buf64(s: const u8[:]) -> u8[..64] { var b: u8[..64] = []; set64(b, s); b }
fn buf96(s: const u8[:]) -> u8[..96] { var b: u8[..96] = []; set96(b, s); b }
fn buf128(s: const u8[:]) -> u8[..128] { var b: u8[..128] = []; set128(b, s); b }

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b -= 1; }
    s[a..b]
}

fn trim_quotes(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && s[a] == '"' { a += 1; }
    while b > a && s[b - 1] == '"' { b -= 1; }
    s[a..b]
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

fn starts_with(s: const u8[:], pref: const u8[:]) -> bool {
    if pref.len > s.len { return false; }
    for i in 0..pref.len {
        if s[i] != pref[i] { return false; }
    }
    true
}

// --- ElementId helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64, skill_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "card"), skill_id)
}

fn switch_eid(screen_id: const u8[:], skill_id: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(screen_id, "-sw-", skill_id))
}

fn install_eid(base: u64, skill_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "inst"), skill_id)
}

fn cat_tab_eid(base: u64, tab: SkillFilterTab) -> u64 {
    kui_ui::eid_child(key(base, "cat"), tab_key(tab))
}

fn scope_tab_eid(base: u64, sc: SkillScopeTab) -> u64 {
    kui_ui::eid_child(key(base, "scope"), scope_key(sc))
}

fn form_cat_eid(base: u64, c: SkillCategory) -> u64 {
    kui_ui::eid_child(key(base, "form-cat"), category_key(c))
}

// --- Enum Methods ---

fn all_categories() -> SkillCategory[5] {
    [
        SkillCategory.Writing,
        SkillCategory.Research,
        SkillCategory.Engineering,
        SkillCategory.Data,
        SkillCategory.Documents,
    ]
}

fn label(c: SkillCategory, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Writing => kui::tr(ui, "Writing", "写作"),
        Research => kui::tr(ui, "Research", "研究"),
        Engineering => kui::tr(ui, "Engineering", "工程"),
        Data => kui::tr(ui, "Data", "数据"),
        Documents => kui::tr(ui, "Documents", "文档"),
    }
}

fn category_en(c: SkillCategory) -> const u8[:] {
    match c {
        Writing => "Writing",
        Research => "Research",
        Engineering => "Engineering",
        Data => "Data",
        Documents => "Documents",
    }
}

fn category_key(c: SkillCategory) -> const u8[:] {
    match c {
        Writing => "writing",
        Research => "research",
        Engineering => "engineering",
        Data => "data",
        Documents => "documents",
    }
}

fn filter_category(c: SkillCategory) -> SkillFilterTab {
    SkillFilterTab.Category { cat: c }
}

fn tab_key(t: SkillFilterTab) -> const u8[:] {
    match t {
        All => "all",
        Category c => category_key(c.cat),
    }
}

fn tab_code(t: SkillFilterTab) -> i64 {
    match t {
        All => 0,
        Category c => match c.cat {
            Writing => 1,
            Research => 2,
            Engineering => 3,
            Data => 4,
            Documents => 5,
        },
    }
}

fn tab_eq(a: SkillFilterTab, b: SkillFilterTab) -> bool {
    tab_code(a) == tab_code(b)
}

fn scope_key(sc: SkillScopeTab) -> const u8[:] {
    match sc {
        All => "all",
        Installed => "installed",
        Discover => "discover",
    }
}

fn scope_code(sc: SkillScopeTab) -> i64 {
    match sc {
        All => 0,
        Installed => 1,
        Discover => 2,
    }
}

fn tone_resolve(t: SkillTone, p: kui::ProPalette) -> kgpui::Hsla {
    match t {
        Pink => p.pink,
        Orange => p.orange,
        Amber => p.amber,
        Teal => p.teal,
        Blue => p.blue,
        Green => p.green,
        Purple => p.purple,
    }
}

fn render_glyph(ui: kui_ui::Ui&, g: SkillGlyph, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    match g {
        Sparkles => kui::pro_icon(ui, kui::ProIcon.Sparkles, side, col),
        Feather => kui_ui::svg_el(ui, SVG_FEATHER, side, 24.0, col),
        Report => kui_ui::svg_el(ui, SVG_REPORT, side, 24.0, col),
        Mic => kui::pro_icon(ui, kui::ProIcon.Mic, side, col),
        GlobeSearch => kui_ui::svg_el(ui, SVG_GLOBE_SEARCH, side, 24.0, col),
        Search => kui::pro_icon(ui, kui::ProIcon.Search, side, col),
        PullRequest => kui_ui::svg_el(ui, SVG_PULL_REQUEST, side, 24.0, col),
        Code => kui::pro_icon(ui, kui::ProIcon.Code, side, col),
        Filter => kui::pro_icon(ui, kui::ProIcon.Filter, side, col),
        Chart => kui_ui::svg_el(ui, SVG_CHART_NODES, side, 24.0, col),
        Pdf => kui_ui::svg_el(ui, SVG_PDF, side, 24.0, col),
        Translate => kui_ui::svg_el(ui, SVG_TRANSLATE, side, 24.0, col),
        Slides => kui_ui::svg_el(ui, SVG_SLIDES, side, 24.0, col),
        Receipt => kui_ui::svg_el(ui, SVG_RECEIPT, side, 24.0, col),
        Users => kui::pro_icon(ui, kui::ProIcon.Users, side, col),
        Notes => kui_ui::svg_el(ui, SVG_NOTEPAD, side, 24.0, col),
    }
}

fn tab_icon(g: SkillGlyph) -> kui::ProIcon {
    match g {
        Mic => kui::ProIcon.Mic,
        Search => kui::ProIcon.Search,
        GlobeSearch => kui::ProIcon.Search,
        PullRequest => kui::ProIcon.GitBranch,
        Code => kui::ProIcon.Code,
        Filter => kui::ProIcon.Filter,
        Chart => kui::ProIcon.UsageChart,
        Users => kui::ProIcon.Users,
        Pdf => kui::ProIcon.PageDoc,
        Report => kui::ProIcon.PageDoc,
        Receipt => kui::ProIcon.PageDoc,
        Notes => kui::ProIcon.Note,
        _ => kui::ProIcon.Sparkles,
    }
}

fn community_source(author: const u8[:]) -> SkillSource {
    SkillSource.Community { author: buf32(author) }
}

fn badge_label(src: SkillSource, ui: const kui_ui::Ui&) -> u8[..32] {
    match src {
        Builtin => buf32(kui::tr(ui, "Built-in", "内置")),
        Yours => buf32(kui::tr(ui, "Yours", "自建")),
        Community c => c.author,
    }
}

fn is_removable(src: SkillSource) -> bool {
    match src {
        Builtin => false,
        _ => true,
    }
}

fn is_yours(src: SkillSource) -> bool {
    match src {
        Yours => true,
        _ => false,
    }
}

fn step_index(step: NewSkillStep) -> i64 {
    match step {
        Closed => -1,
        ChooseWay => 0,
        Describe => 1,
        Upload => 1,
        Drafting => 2,
        Form => 3,
    }
}

// --- Skill Constructors & Builders ---

fn recent_run(task: const u8[:], at: const u8[:]) -> SkillRecentRun {
    var r = SkillRecentRun { .. };
    set64(r.task, task);
    set32(r.at, at);
    r
}

fn skill_new(id: const u8[:], name: const u8[:], description: const u8[:], category: SkillCategory) -> AgentSkill {
    var sk = AgentSkill {
        category: category,
        glyph: SkillGlyph.Sparkles,
        tone: SkillTone.Blue,
        source: SkillSource.Yours,
        installed: true,
        enabled: true,
        weekly_uses: 0,
        ..
    };
    set48(sk.id, id);
    set64(sk.name, name);
    set160(sk.description, description);
    set16(sk.version, "v1.0");
    sk
}

fn with_visual(sk: AgentSkill, glyph: SkillGlyph, tone: SkillTone) -> AgentSkill {
    var out = sk;
    out.glyph = glyph;
    out.tone = tone;
    out
}

fn with_source(sk: AgentSkill, source: SkillSource, version: const u8[:]) -> AgentSkill {
    var out = sk;
    out.source = source;
    set16(out.version, version);
    out
}

fn with_state(sk: AgentSkill, installed: bool, enabled: bool) -> AgentSkill {
    var out = sk;
    out.installed = installed;
    out.enabled = enabled;
    out
}

fn with_runs(sk: AgentSkill, weekly_uses: i32, daily_runs: i32[14]) -> AgentSkill {
    var out = sk;
    out.weekly_uses = weekly_uses;
    out.daily_runs = daily_runs;
    out
}

fn with_installs(sk: AgentSkill, installs: const u8[:]) -> AgentSkill {
    var out = sk;
    out.has_installs = true;
    set32(out.community_installs, installs);
    out
}

fn with_triggers(sk: AgentSkill, items: const (const u8[:])[:]) -> AgentSkill {
    var out = sk;
    out.triggers.clear();
    for item in items {
        if out.triggers.len < 6 { out.triggers.push(buf96(item)); }
    }
    out
}

fn with_steps(sk: AgentSkill, items: const (const u8[:])[:]) -> AgentSkill {
    var out = sk;
    out.steps.clear();
    for item in items {
        if out.steps.len < 8 { out.steps.push(buf128(item)); }
    }
    out
}

fn with_needs(sk: AgentSkill, items: const (const u8[:])[:]) -> AgentSkill {
    var out = sk;
    out.needs.clear();
    for item in items {
        if out.needs.len < 4 { out.needs.push(buf64(item)); }
    }
    out
}

fn with_apps(sk: AgentSkill, items: const (const u8[:])[:]) -> AgentSkill {
    var out = sk;
    out.apps.clear();
    for item in items {
        if out.apps.len < 4 { out.apps.push(buf32(item)); }
    }
    out
}

fn with_used_in(sk: AgentSkill, runs: const SkillRecentRun[:]) -> AgentSkill {
    var out = sk;
    out.used_in.clear();
    for r in runs {
        if out.used_in.len < 4 { out.used_in.push(r); }
    }
    out
}

// Format this skill as a canonical `SKILL.md` document with full YAML frontmatter, triggers, and all steps.
fn to_skill_markdown(sk: const AgentSkill&) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("---\nname: ");
    out.append(sk.name);
    out.append("\ndescription: ");
    out.append(sk.description);
    out.append("\ncategory: ");
    out.append(category_en(sk.category));
    out.append("\nversion: ");
    out.append(sk.version);
    out.append("\n---\n");
    if sk.triggers.len > 0 {
        out.append("\n## Triggers\n");
        for i in 0..sk.triggers.len {
            out.append("- ");
            out.append(sk.triggers[i]);
            out.append("\n");
        }
    }
    if sk.steps.len > 0 {
        out.append("\n## Steps\n");
        for i in 0..sk.steps.len {
            out.append(str(i + 1, ". "));
            out.append(sk.steps[i]);
            out.append("\n");
        }
    }
    out
}

// Parse a `SKILL.md` document into a custom `AgentSkill` (exact parity with `agent_skills.rs:416-541`).
fn parse_skill_markdown(markdown: const u8[:]) -> AgentSkill, bool {
    var name: u8[..64] = [];
    var description: u8[..160] = [];
    var category = SkillCategory.Writing;
    var triggers: u8[..96][..6] = [];
    var steps: u8[..128][..8] = [];

    // 0=Body, 1=Frontmatter, 2=Triggers, 3=Steps
    var sec: i32 = 0;
    var seen_open = false;

    var pos: i64 = 0;
    while pos <= markdown.len {
        var end = pos;
        while end < markdown.len && markdown[end] != '\n' { end += 1; }
        let raw = markdown[pos..end];
        let line = trim_ws(raw);
        let at_eof = end >= markdown.len;
        pos = end + 1;

        if line == "---" {
            if !seen_open {
                seen_open = true;
                sec = 1;
            } else if sec == 1 {
                sec = 0;
            }
            if at_eof { break; }
            continue;
        }

        if sec == 1 {
            var colon: i64 = -1;
            for ci in 0..line.len {
                if line[ci] == ':' { colon = ci; break; }
            }
            if colon >= 0 {
                let k = trim_ws(line[0..colon]);
                let v = trim_quotes(trim_ws(line[(colon + 1)..line.len]));
                if eq_ci(k, "name") {
                    set64(name, v);
                } else if eq_ci(k, "description") {
                    set160(description, v);
                } else if eq_ci(k, "category") {
                    if eq_ci(v, "research") { category = SkillCategory.Research; }
                    else if eq_ci(v, "engineering") { category = SkillCategory.Engineering; }
                    else if eq_ci(v, "data") { category = SkillCategory.Data; }
                    else if eq_ci(v, "documents") { category = SkillCategory.Documents; }
                    else { category = SkillCategory.Writing; }
                }
            }
            if at_eof { break; }
            continue;
        }

        if starts_with(line, "## ") {
            let h = trim_ws(line[3..line.len]);
            if kui::contains_ci(h, "trigger") || kui::contains_ci(h, "when") {
                sec = 2;
            } else if kui::contains_ci(h, "step") || kui::contains_ci(h, "what") {
                sec = 3;
            } else {
                sec = 0;
            }
            if at_eof { break; }
            continue;
        }

        if line.len == 0 {
            if at_eof { break; }
            continue;
        }

        if sec == 2 {
            var s_off: i64 = 0;
            while s_off < line.len {
                if line[s_off] == '-' || line[s_off] == '*' {
                    s_off += 1;
                } else if s_off + 2 < line.len && line[s_off] == 0xE2 && line[s_off + 1] == 0x80 && line[s_off + 2] == 0xA2 {
                    s_off += 3;
                } else {
                    break;
                }
            }
            let item = trim_ws(line[s_off..line.len]);
            if item.len > 0 && triggers.len < 6 {
                triggers.push(buf96(item));
            }
        } else if sec == 3 {
            var s_off: i64 = 0;
            while s_off < line.len {
                let c = line[s_off];
                if (c >= '0' && c <= '9') || c == '.' || c == '-' { s_off += 1; }
                else { break; }
            }
            let cleaned = trim_ws(line[s_off..line.len]);
            if cleaned.len > 0 && steps.len < 8 {
                steps.push(buf128(cleaned));
            }
        } else {
            if name.len == 0 && starts_with(line, "# ") {
                set64(name, trim_ws(line[2..line.len]));
            } else if description.len == 0 && line[0] != '#' {
                set160(description, line);
            }
        }

        if at_eof { break; }
    }

    let trimmed_name = trim_ws(name);
    if trimmed_name.len == 0 {
        return AgentSkill {}, false;
    }
    if description.len == 0 {
        set160(description, "Custom agent workflow imported from SKILL.md");
    }

    // Build slug matching Rust `parse_skill_markdown`
    var raw_slug: u8[..48] = [];
    var ni: i64 = 0;
    while ni < trimmed_name.len && raw_slug.len < 48 {
        let cp, nxt = kui_ui::utf8_next(trimmed_name, ni);
        ni = nxt;
        if (cp >= 'a' && cp <= 'z') || (cp >= '0' && cp <= '9') {
            raw_slug.push(cp as u8);
        } else if cp >= 'A' && cp <= 'Z' {
            raw_slug.push((cp + 32) as u8);
        } else {
            raw_slug.push('-');
        }
    }
    var sa: i64 = 0;
    var sb: i64 = raw_slug.len;
    while sa < sb && raw_slug[sa] == '-' { sa += 1; }
    while sb > sa && raw_slug[sb - 1] == '-' { sb -= 1; }
    let slug_slice: const u8[:] = if sa < sb { raw_slug[sa..sb] } else { "custom-skill" };

    var sk = skill_new(slug_slice, trimmed_name, description, category)
        .with_visual(SkillGlyph.Sparkles, SkillTone.Blue)
        .with_source(SkillSource.Yours, "v1.0");
    sk.triggers = triggers;
    sk.steps = steps;
    return sk, true;
}

// Filter `(installed_indices, discover_indices)` matching category tab and case-insensitive search query.
fn filter_skills_catalog(
    skills: const AgentSkill[:],
    tab: SkillFilterTab,
    query: const u8[:],
) -> i64[..24], i64[..24] {
    let q = trim_ws(query);
    var installed: i64[..24] = [];
    var discover: i64[..24] = [];

    for idx in 0..skills.len {
        let sk .= skills[idx];
        var cat_ok = true;
        match tab {
            All => {},
            Category c => { if sk.category != c.cat { cat_ok = false; } },
        }
        if !cat_ok { continue; }

        if q.len > 0 {
            var hit = kui::contains_ci(sk.name, q) || kui::contains_ci(sk.description, q);
            if !hit {
                for ti in 0..sk.triggers.len {
                    if kui::contains_ci(sk.triggers[ti], q) { hit = true; break; }
                }
            }
            if !hit { continue; }
        }

        if sk.installed {
            if installed.len < 24 { installed.push(idx); }
        } else {
            if discover.len < 24 { discover.push(idx); }
        }
    }
    return installed, discover;
}

// Canonical 15 sample skills (9 installed, 6 discoverable) for `Fieldwork`.
fn default_skills() -> AgentSkill[..24] {
    var list: AgentSkill[..24] = [];

    // Installed (9)
    list.push(
        skill_new("voice", "Brand voice", "Writes in Fieldwork's tone – short, warm, no jargon", SkillCategory.Writing)
            .with_visual(SkillGlyph.Feather, SkillTone.Pink)
            .with_source(SkillSource.Yours, "v1.4")
            .with_state(true, true)
            .with_runs(46, [7, 3, 6, 7, 2, 2, 7, 3, 4, 6, 9, 9, 8, 5])
            .with_triggers(["Write this in our voice", "Draft an email to a client", "Make this sound like us"])
            .with_steps(["Reads the brand guide in Drive", "Rewrites in short sentences, active voice", "Swaps jargon for plain words", "Checks British spelling"])
            .with_needs(["Read files in Google Drive"])
            .with_used_in([recent_run("Weekly update", "40 minutes ago"), recent_run("Onboarding emails", "3 hours ago")])
    );

    list.push(
        skill_new("weekly-report", "Weekly report", "Turns a week of work into a one-page update", SkillCategory.Writing)
            .with_visual(SkillGlyph.Report, SkillTone.Orange)
            .with_source(SkillSource.Builtin, "v2.1")
            .with_state(true, true)
            .with_runs(4, [1, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 2, 1, 0])
            .with_triggers(["Write the Friday update", "Summarize what shipped this week", "Turn done tasks into a status memo"])
            .with_steps(["Reads completed tasks, merged PRs and calendar milestones", "Groups highlights into Shipped, In progress and Risks", "Drafts a one-page memo in your workspace tone"])
            .with_needs(["Read Linear issues", "Read Slack channels"])
            .with_used_in([recent_run("Friday stakeholder memo", "2 days ago"), recent_run("Product sync recap", "9 days ago")])
    );

    list.push(
        skill_new("meeting-notes", "Meeting notes", "Notes and next steps from a call recording", SkillCategory.Documents)
            .with_visual(SkillGlyph.Mic, SkillTone.Amber)
            .with_source(SkillSource.Builtin, "v1.8")
            .with_state(true, false)
            .with_runs(0, [2, 1, 3, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0])
            .with_triggers(["Summarize this call recording", "Pull action items from today's meeting"])
            .with_steps(["Transcribes speakers with timestamps", "Extracts decisions and owners", "Files notes into the project folder"])
            .with_needs(["Read Google Calendar", "Write files in Google Drive"])
            .with_used_in([recent_run("Northwind kickoff call", "8 days ago")])
    );

    list.push(
        skill_new("deep-research", "Deep research", "Reads widely, checks sources, writes a cited brief", SkillCategory.Research)
            .with_visual(SkillGlyph.GlobeSearch, SkillTone.Teal)
            .with_source(SkillSource.Builtin, "v3.0")
            .with_state(true, true)
            .with_runs(12, [2, 1, 3, 2, 1, 0, 1, 2, 1, 3, 2, 1, 2, 1])
            .with_triggers(["Research how competitors price seats", "Write a cited brief on EU AI rules", "Compare these three vendors"])
            .with_steps(["Searches primary docs, filings and benchmarks", "Cross-checks claims across at least two sources", "Writes a structured brief with inline citations"])
            .with_needs(["Browse public web", "Save briefs to Workspace"])
            .with_used_in([recent_run("EU data residency brief", "Yesterday"), recent_run("Pricing page teardown", "3 days ago")])
    );

    list.push(
        skill_new("competitor-watch", "Competitor watch", "Spots price, product and campaign changes on rivals' sites", SkillCategory.Research)
            .with_visual(SkillGlyph.Search, SkillTone.Blue)
            .with_source(community_source("@lena"), "v1.2")
            .with_state(true, true)
            .with_runs(6, [1, 0, 1, 1, 0, 0, 1, 2, 0, 1, 1, 0, 1, 1])
            .with_triggers(["Check what changed on rival pricing pages", "Scan competitors since last Monday"])
            .with_steps(["Captures pricing, changelog and hero copy snapshots", "Diffs against last week's baseline", "Highlights real product or price shifts, ignoring typos"])
            .with_needs(["Browse public web"])
            .with_used_in([recent_run("Competitor scan", "Yesterday"), recent_run("Q4 positioning review", "6 days ago")])
    );

    list.push(
        skill_new("code-review", "Code review", "Reviews a pull request for bugs, tests and naming", SkillCategory.Engineering)
            .with_visual(SkillGlyph.PullRequest, SkillTone.Green)
            .with_source(SkillSource.Builtin, "v2.4")
            .with_state(true, true)
            .with_runs(23, [4, 3, 5, 2, 4, 0, 1, 5, 4, 3, 4, 5, 1, 1])
            .with_triggers(["Review PR #418", "Check this diff for edge cases", "Are tests missing here?"])
            .with_steps(["Reads the PR diff and linked issue context", "Flags logic bugs, race conditions and missing tests", "Leaves concise inline comments on GitHub"])
            .with_needs(["Read & comment on GitHub PRs"])
            .with_used_in([recent_run("PR #418 · Webhook retry queue", "2 hours ago"), recent_run("PR #415 · Billing currency rounding", "Yesterday")])
    );

    list.push(
        skill_new("release-notes", "Release notes", "Writes release notes people outside engineering can read", SkillCategory.Engineering)
            .with_visual(SkillGlyph.Code, SkillTone.Amber)
            .with_source(SkillSource.Yours, "v1.1")
            .with_state(true, true)
            .with_runs(2, [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0])
            .with_triggers(["Draft release notes for v2.8", "Turn merged PRs since Tuesday into a changelog"])
            .with_steps(["Groups merged PRs into New, Improved and Fixed", "Translates internal PR titles into customer outcomes", "Drops internal refactors and chore commits"])
            .with_needs(["Read GitHub releases & PRs"])
            .with_used_in([recent_run("Changelog v2.7.4", "4 days ago")])
    );

    list.push(
        skill_new("spreadsheet-analysis", "Spreadsheet analysis", "Cleans a sheet, finds the trend and says it in a sentence", SkillCategory.Data)
            .with_visual(SkillGlyph.Filter, SkillTone.Teal)
            .with_source(SkillSource.Builtin, "v2.0")
            .with_state(true, true)
            .with_runs(9, [1, 2, 0, 1, 2, 0, 0, 2, 1, 2, 1, 2, 0, 1])
            .with_triggers(["Clean up this CSV and find the trend", "Why did churn dip in October?"])
            .with_steps(["Normalizes dates, currencies and blank rows", "Computes period-over-period deltas and outliers", "Writes a plain-English headline above the table"])
            .with_needs(["Read & edit Google Sheets"])
            .with_used_in([recent_run("Northwind numbers", "Today 07:45"), recent_run("Q3 cohort retention", "5 days ago")])
    );

    list.push(
        skill_new("chart-maker", "Chart maker", "Picks the right chart for the numbers and draws it", SkillCategory.Data)
            .with_visual(SkillGlyph.Chart, SkillTone.Purple)
            .with_source(community_source("@mika"), "v1.5")
            .with_state(true, true)
            .with_runs(14, [2, 1, 2, 3, 1, 0, 1, 2, 3, 2, 2, 3, 1, 1])
            .with_triggers(["Plot monthly revenue vs target", "Turn this table into a clean chart"])
            .with_steps(["Chooses line, bar or stacked breakdown from the series shape", "Labels axes, units and key callouts", "Exports crisp SVG for docs or slides"])
            .with_needs(["Read workspace sheets"])
            .with_used_in([recent_run("Board deck revenue chart", "Yesterday"), recent_run("Weekly usage digest", "4 days ago")])
    );

    // Discover (6)
    list.push(
        skill_new("pdf-forms", "PDF forms", "Reads and fills in PDF forms from your documents", SkillCategory.Documents)
            .with_visual(SkillGlyph.Pdf, SkillTone.Orange)
            .with_source(community_source("@sam"), "v1.3")
            .with_state(false, false)
            .with_installs("8.4K use it")
            .with_triggers(["Fill out this vendor onboarding PDF", "Extract fields from signed W-8BEN"])
            .with_steps(["Detects fillable fields and checkboxes in the PDF", "Matches values from company profile and Drive docs", "Flags any missing signature or tax field before saving"])
            .with_needs(["Read & write files in Google Drive"])
    );

    list.push(
        skill_new("translate-localize", "Translate & localize", "Translates and adapts copy for each market", SkillCategory.Writing)
            .with_visual(SkillGlyph.Translate, SkillTone.Teal)
            .with_source(SkillSource.Builtin, "v1.9")
            .with_state(false, false)
            .with_installs("12.9K use it")
            .with_triggers(["Localize this landing page for DACH and Japan", "Translate release notes keeping product terms"])
            .with_steps(["Loads glossary terms that must stay untranslated", "Adapts idioms, currency and date formats per locale", "Flags strings that expand past UI button limits"])
            .with_needs(["Read brand glossary in Drive"])
    );

    list.push(
        skill_new("slide-deck", "Slide deck", "Turns a brief into a short, clean deck", SkillCategory.Documents)
            .with_visual(SkillGlyph.Slides, SkillTone.Purple)
            .with_source(SkillSource.Builtin, "v1.6")
            .with_state(false, false)
            .with_installs("10.3K use it")
            .with_triggers(["Turn this memo into an 8-slide deck", "Make a customer review presentation"])
            .with_steps(["Outlines one clear headline per slide", "Pairs claims with charts or concise 3-bullet evidence", "Exports clean slides in workspace typography"])
            .with_needs(["Create presentations in Google Drive"])
    );

    list.push(
        skill_new("invoice-extraction", "Invoice extraction", "Pulls amounts, dates and vendors out of invoices", SkillCategory.Data)
            .with_visual(SkillGlyph.Receipt, SkillTone.Amber)
            .with_source(community_source("@jo"), "v1.4")
            .with_state(false, false)
            .with_installs("3.4K use it")
            .with_triggers(["Extract line items from October PDF invoices", "Log this receipt to the finance sheet"])
            .with_steps(["Reads vendor, invoice number, tax and due date", "Checks totals against line-item sums", "Appends a verified row to the finance ledger"])
            .with_needs(["Read Gmail attachments", "Edit finance sheet"])
    );

    list.push(
        skill_new("interview-synthesis", "Interview synthesis", "Finds the patterns across customer interviews", SkillCategory.Research)
            .with_visual(SkillGlyph.Users, SkillTone.Pink)
            .with_source(community_source("@nora"), "v1.2")
            .with_state(false, false)
            .with_installs("2K use it")
            .with_triggers(["What themes came up across these 6 user calls?", "Group onboarding friction quotes by topic"])
            .with_steps(["Tags recurring pains, workflows and feature requests", "Links every theme to verbatim customer quotes", "Ranks opportunities by frequency and urgency"])
            .with_needs(["Read call transcripts in Drive"])
    );

    list.push(
        skill_new("notes-to-tasks", "Notes to tasks", "Turns any notes into tasks with owners and dates", SkillCategory.Documents)
            .with_visual(SkillGlyph.Notes, SkillTone.Blue)
            .with_source(SkillSource.Builtin, "v1.7")
            .with_state(false, false)
            .with_installs("7.6K use it")
            .with_triggers(["Turn these workshop notes into Linear tasks", "Pull follow-ups with owners from my scratchpad"])
            .with_steps(["Finds commitments, owners and target dates", "Deduplicates against open Linear issues", "Creates draft tasks ready for one-click confirm"])
            .with_needs(["Create issues in Linear"])
    );

    list
}

// --- Screen Constructors, Builders & Mutators ---

fn new(id: const u8[:] = "agent-skills") -> AgentSkillsScreen {
    var sh = kui::AppShell {
        id_str: "agent-skills-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Agent,
        active_nav: 4, // Skills
        side_cards: false,
        has_work_area: true,
        panel_open: true,
        panel_width: 360.0,
        sidebar_width: 248.0,
        ..
    };
    var s = AgentSkillsScreen {
        id_str: id,
        shell: sh,
        skills: default_skills(),
        active_tab: SkillFilterTab.All,
        scope_tab: SkillScopeTab.All,
        next_custom_seq: 16,
        boot_at: kui_ui::now_secs(),
        ..
    };
    set48(s.selected_id, "voice");
    s
}

fn find_skill_idx(s: const AgentSkillsScreen&, id: const u8[:]) -> i64 {
    for i in 0..s.skills.len {
        if s.skills[i].id == id { return i; }
    }
    -1
}

fn with_skills(s: AgentSkillsScreen, skills: AgentSkill[..24]) -> AgentSkillsScreen {
    var out = s;
    out.skills = skills;
    out.next_custom_seq = out.skills.len + 1;
    if out.selected_id.len == 0 || out.find_skill_idx(out.selected_id) < 0 {
        out.selected_id.clear();
        if out.skills.len > 0 { set48(out.selected_id, out.skills[0].id); }
    }
    out
}

fn with_selected(s: AgentSkillsScreen, selected: const u8[:]) -> AgentSkillsScreen {
    var out = s;
    out.selected_id.clear();
    if selected.len > 0 { set48(out.selected_id, selected); }
    out
}

fn with_tab(s: AgentSkillsScreen, tab: SkillFilterTab) -> AgentSkillsScreen {
    AgentSkillsScreen { active_tab: tab, ..s }
}

fn with_loading(s: AgentSkillsScreen, loading: bool) -> AgentSkillsScreen {
    AgentSkillsScreen { loading: loading, ..s }
}

fn set_loading(s: AgentSkillsScreen&, loading: bool) {
    s.loading = loading;
}

fn with_empty(s: AgentSkillsScreen, empty: bool) -> AgentSkillsScreen {
    AgentSkillsScreen { empty: empty, ..s }
}

fn set_empty(s: AgentSkillsScreen&, empty: bool) {
    s.empty = empty;
}

fn with_standalone(s: AgentSkillsScreen, standalone: bool) -> AgentSkillsScreen {
    AgentSkillsScreen { standalone: standalone, ..s }
}

fn emit(
    s: AgentSkillsScreen&,
    kind: AgentSkillsEventKind,
    id: const u8[:] = "",
    enabled: bool = false,
    skill_name: const u8[:] = "",
    category: SkillCategory = SkillCategory.Writing,
) {
    if s.events.len >= 8 { return; }
    var ev = AgentSkillsEvent { kind: kind, enabled: enabled, category: category, .. };
    set64(ev.id, id);
    set64(ev.skill_name, skill_name);
    s.events.push(ev);
}

fn select_skill(s: AgentSkillsScreen&, id: const u8[:]) {
    if id.len == 0 { return; }
    if s.selected_id != id {
        s.show_skill_md = false;
    }
    set48(s.selected_id, id);
    s.shell.panel_open = true;
    s.emit(AgentSkillsEventKind.Select, id);
}

fn toggle_skill(s: AgentSkillsScreen&, id: const u8[:]) {
    let idx = s.find_skill_idx(id);
    if idx < 0 || !s.skills[idx].installed { return; }
    s.skills[idx].enabled = !s.skills[idx].enabled;
    let en = s.skills[idx].enabled;
    let sid = s.skills[idx].id;
    s.emit(AgentSkillsEventKind.Toggle, sid, en);
}

fn finalize_install(s: AgentSkillsScreen&, id: const u8[:]) {
    let idx = s.find_skill_idx(id);
    if idx < 0 { return; }
    s.skills[idx].installed = true;
    s.skills[idx].enabled = true;
    let sid = s.skills[idx].id;
    set48(s.fresh_landed_id, sid);
    s.fresh_landed_at = kui_ui::now_secs();
    s.emit(AgentSkillsEventKind.Install, sid);
}

fn install_skill(s: AgentSkillsScreen&, id: const u8[:], reduced_motion: bool = false) {
    let idx = s.find_skill_idx(id);
    if idx < 0 || s.skills[idx].installed { return; }
    if s.installing_id.len > 0 && s.installing_id == id { return; }
    let sid = s.skills[idx].id;
    if reduced_motion || kui::disabled_motion() {
        s.finalize_install(sid);
    } else {
        set48(s.installing_id, sid);
        s.installing_at = kui_ui::now_secs();
    }
}

fn remove_skill(s: AgentSkillsScreen&, id: const u8[:]) {
    let pos = s.find_skill_idx(id);
    if pos < 0 { return; }
    let src = s.skills[pos].source;
    if !src.is_removable() { return; }
    let sid = s.skills[pos].id;
    if is_yours(src) {
        var kept: AgentSkill[..24] = [];
        for i in 0..s.skills.len {
            if i != pos { kept.push(s.skills[i]); }
        }
        s.skills = kept;
        if s.selected_id == sid {
            s.selected_id.clear();
            if s.skills.len > 0 { set48(s.selected_id, s.skills[0].id); }
            s.show_skill_md = false;
        }
    } else {
        s.skills[pos].installed = false;
        s.skills[pos].enabled = false;
    }
    s.emit(AgentSkillsEventKind.Remove, sid);
}

// --- Modal Drafting & Submission Logic ---

fn ensure_editors(s: AgentSkillsScreen&, base: u64) {
    if s.editors_init { return; }
    s.editors_init = true;
    s.search_editor = kui::Editor { id: key(base, "search-input"), mode: kui::InputMode.Search, .. };
    s.describe_editor = kui::Editor { id: key(base, "describe-input"), mode: kui::InputMode.Multi, .. };
    s.name_editor = kui::Editor { id: key(base, "name-input"), mode: kui::InputMode.Single, .. };
    s.desc_editor = kui::Editor { id: key(base, "desc-input"), mode: kui::InputMode.Multi, .. };
}

fn populate_drafted_skill(s: AgentSkillsScreen&) {
    let prompt_txt = trim_ws(s.describe_editor.value);
    s.form_triggers.clear();
    s.form_steps.clear();
    if kui::contains_ci(prompt_txt, "contract") {
        s.form_category = SkillCategory.Documents;
        s.name_editor.set_text("Contract clause check");
        s.desc_editor.set_text("Flags non-standard liability, renewal and IP clauses before legal sign-off");
        s.form_triggers.push(buf96("Check this MSA for non-standard clauses"));
        s.form_triggers.push(buf96("Review vendor DPA before signing"));
        s.form_steps.push(buf128("Compares liability cap and auto-renewal terms against playbook"));
        s.form_steps.push(buf128("Quotes risky paragraphs with plain-language redlines"));
    } else if kui::contains_ci(prompt_txt, "stripe") || kui::contains_ci(prompt_txt, "payout") {
        s.form_category = SkillCategory.Data;
        s.name_editor.set_text("Payout reconciliation");
        s.desc_editor.set_text("Reconciles daily Stripe payouts, fees and refunds into the finance sheet");
        s.form_triggers.push(buf96("Summarize today's Stripe payout"));
        s.form_triggers.push(buf96("Why was net payout lower than gross?"));
        s.form_steps.push(buf128("Groups charges, refunds and processing fees by currency"));
        s.form_steps.push(buf128("Flags disputed charges and updates ledger totals"));
    } else {
        s.form_category = SkillCategory.Writing;
        s.name_editor.set_text("Support FAQ builder");
        s.desc_editor.set_text("Turns resolved support threads into clear, searchable help articles");
        s.form_triggers.push(buf96("Turn this ticket thread into an FAQ entry"));
        s.form_triggers.push(buf96("Draft a help doc from recent questions"));
        s.form_steps.push(buf128("Strips customer-specific names and private tokens"));
        s.form_steps.push(buf128("Writes a step-by-step answer in Fieldwork's brand voice"));
    }
}

fn commit_form_skill(s: AgentSkillsScreen&) -> bool {
    let raw_name = trim_ws(s.name_editor.value);
    if raw_name.len == 0 || s.skills.len >= 24 { return false; }

    let desc_trim = trim_ws(s.desc_editor.value);
    let raw_desc: const u8[:] = if desc_trim.len > 0 { desc_trim } else { "Custom workflow authored in Fieldwork" };

    var seq = max(s.next_custom_seq, s.skills.len + 1);
    var id_buf: u8[..48] = [];
    while true {
        set48(id_buf, str("custom-", seq));
        seq += 1;
        if s.find_skill_idx(id_buf) < 0 { break; }
    }
    s.next_custom_seq = seq;

    var sk = skill_new(id_buf, raw_name, raw_desc, s.form_category)
        .with_visual(SkillGlyph.Sparkles, SkillTone.Blue)
        .with_source(SkillSource.Yours, "v1.0")
        .with_state(true, true)
        .with_needs(["Workspace files"]);
    if s.form_triggers.len == 0 {
        sk.triggers.push(buf96(str("Run ", raw_name)));
    } else {
        sk.triggers = s.form_triggers;
    }
    if s.form_steps.len == 0 {
        sk.steps.push(buf128("Reads current conversation and workspace context"));
        sk.steps.push(buf128(raw_desc));
    } else {
        sk.steps = s.form_steps;
    }

    // Insert newly created skill at index 0
    var next_list: AgentSkill[..24] = [];
    next_list.push(sk);
    for i in 0..s.skills.len {
        if next_list.len < 24 { next_list.push(s.skills[i]); }
    }
    s.skills = next_list;

    set48(s.selected_id, id_buf);
    set48(s.fresh_landed_id, id_buf);
    s.fresh_landed_at = kui_ui::now_secs();
    s.modal_step = NewSkillStep.Closed;
    s.draft_started_at = -10.0;
    s.empty = false;
    s.show_skill_md = false;
    s.shell.panel_open = true;

    s.name_editor.set_text("");
    s.desc_editor.set_text("");
    s.describe_editor.set_text("");
    s.form_triggers.clear();
    s.form_steps.clear();

    s.emit(AgentSkillsEventKind.Create, id_buf, true, sk.name, sk.category);
    true
}

fn ordered_visible_indices(s: const AgentSkillsScreen&) -> i64[..24] {
    var out: i64[..24] = [];
    if s.empty { return out; }
    let inst, disc = filter_skills_catalog(s.skills, s.active_tab, s.search_editor.value);
    match s.scope_tab {
        All => {
            for idx in inst { if out.len < 24 { out.push(idx); } }
            for idx in disc { if out.len < 24 { out.push(idx); } }
        },
        Installed => {
            for idx in inst { if out.len < 24 { out.push(idx); } }
        },
        Discover => {
            for idx in disc { if out.len < 24 { out.push(idx); } }
        },
    }
    out
}

fn step_selection(s: AgentSkillsScreen&, delta: i64) {
    let order = s.ordered_visible_indices();
    if order.len == 0 { return; }
    var cur: i64 = 0;
    for i in 0..order.len {
        if s.skills[order[i]].id == s.selected_id { cur = i; break; }
    }
    let next = max(0, min(order.len - 1, cur + delta));
    let next_id = s.skills[order[next]].id;
    if s.selected_id != next_id {
        s.show_skill_md = false;
        set48(s.selected_id, next_id);
        s.emit(AgentSkillsEventKind.Select, next_id);
    }
}

fn sync_animations(s: AgentSkillsScreen&, ui: kui_ui::Ui&) {
    let now = kui_ui::now_secs();
    let rm = ui.reduced_motion || kui::disabled_motion();

    if s.installing_id.len > 0 {
        let elapsed_ms = (now - s.installing_at) as f32 * 1000.0;
        if rm || elapsed_ms >= INSTALL_RING_MS + INSTALL_DONE_HOLD_MS {
            let sid = s.installing_id;
            s.installing_id.clear();
            s.installing_at = -10.0;
            s.finalize_install(sid);
        }
        ui.request_animation_frame();
    }

    if s.fresh_landed_id.len > 0 {
        let elapsed_ms = (now - s.fresh_landed_at) as f32 * 1000.0;
        if elapsed_ms >= FRESH_LANDED_MS {
            s.fresh_landed_id.clear();
            s.fresh_landed_at = -10.0;
        } else if !rm {
            ui.request_animation_frame();
        }
    }

    if s.modal_step == NewSkillStep.Drafting {
        let elapsed_ms = (now - s.draft_started_at) as f32 * 1000.0;
        if rm || elapsed_ms >= DRAFT_TWINKLE_MS {
            s.draft_started_at = -10.0;
            s.populate_drafted_skill();
            s.modal_step = NewSkillStep.Form;
        }
        ui.request_animation_frame();
    }
}

// --- Frame Event & Interaction Update ---

fn update(s: AgentSkillsScreen&, ui: kui_ui::Ui&, base: u64) {
    s.ensure_editors(base);
    s.events.clear();
    if s.boot_at <= 0.0 { s.boot_at = kui_ui::now_secs(); }
    s.sync_animations(ui);

    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        return;
    }

    // 1. Modal interactions & keyboard shortcuts (modal consumes all input while open)
    if s.modal_step != NewSkillStep.Closed {
        let rm = ui.reduced_motion || kui::disabled_motion();

        // Modal keyboard shortcuts: Escape closes, Cmd/Ctrl+Enter commits Form
        for ev in ui.events {
            if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
            let k = ui.event_key_name(ev);
            if k == "Escape" {
                s.modal_step = NewSkillStep.Closed;
                s.draft_started_at = -10.0;
                ui.set_focus(base, true);
                return;
            }
            if (k == "Return" || k == "Enter") && (ev.meta || ev.ctrl) && s.modal_step == NewSkillStep.Form {
                let _ = s.commit_form_skill();
                ui.set_focus(base, true);
                return;
            }
        }

        // Modal scrim backdrop click or close button closes modal
        if ui.was_clicked(key(base, "modal-scrim")) || ui.was_clicked(key(base, "modal-close")) {
            s.modal_step = NewSkillStep.Closed;
            s.draft_started_at = -10.0;
            return;
        }
        if ui.was_clicked(key(base, "modal-back")) {
            s.modal_step = NewSkillStep.ChooseWay;
            s.draft_started_at = -10.0;
            return;
        }

        match s.modal_step {
            ChooseWay => {
                if ui.was_clicked(key(base, "way-describe")) {
                    s.modal_step = NewSkillStep.Describe;
                    ui.set_focus(s.describe_editor.id, false);
                    return;
                }
                if ui.was_clicked(key(base, "way-write")) {
                    s.modal_step = NewSkillStep.Form;
                    ui.set_focus(s.name_editor.id, false);
                    return;
                }
                if ui.was_clicked(key(base, "way-upload")) {
                    s.modal_step = NewSkillStep.Upload;
                    return;
                }
                if ui.was_clicked(key(base, "way-browse")) {
                    s.modal_step = NewSkillStep.Closed;
                    s.active_tab = SkillFilterTab.All;
                    s.scope_tab = SkillScopeTab.Discover;
                    return;
                }
            },
            Describe => {
                if ui.was_clicked(key(base, "describe-well")) {
                    ui.set_focus(s.describe_editor.id, false);
                }
                if ui.was_clicked(key(base, "desc-cancel")) {
                    s.modal_step = NewSkillStep.Closed;
                    return;
                }
                let ideas: (const u8[:])[3] = [
                    "Turn resolved support threads into FAQ articles",
                    "Check vendor contracts for non-standard clauses",
                    "Reconcile daily Stripe payouts into the ledger",
                ];
                for ii in 0..3 {
                    if ui.was_clicked(kui_ui::eid_child(base, str("idea-", ii))) {
                        s.describe_editor.set_text(ideas[ii]);
                        ui.set_focus(s.describe_editor.id, false);
                        return;
                    }
                }
                if ui.was_clicked(key(base, "desc-draft")) {
                    if rm {
                        s.populate_drafted_skill();
                        s.modal_step = NewSkillStep.Form;
                    } else {
                        s.draft_started_at = kui_ui::now_secs();
                        s.modal_step = NewSkillStep.Drafting;
                        ui.request_animation_frame();
                    }
                    return;
                }
                let _ = s.describe_editor.edit_input(ui, false, false);
            },
            Upload => {
                if ui.was_clicked(key(base, "upload-dropzone")) {
                    let parsed, ok = parse_skill_markdown(SAMPLE_UPLOADED_SKILL_MD);
                    if ok {
                        s.form_category = parsed.category;
                        s.form_triggers = parsed.triggers;
                        s.form_steps = parsed.steps;
                        s.name_editor.set_text(parsed.name);
                        s.desc_editor.set_text(parsed.description);
                        s.modal_step = NewSkillStep.Form;
                    }
                    return;
                }
            },
            Form => {
                if ui.was_clicked(key(base, "name-well")) {
                    ui.set_focus(s.name_editor.id, false);
                }
                if ui.was_clicked(key(base, "desc-well")) {
                    ui.set_focus(s.desc_editor.id, false);
                }
                if ui.was_clicked(key(base, "form-cancel")) {
                    s.modal_step = NewSkillStep.Closed;
                    return;
                }
                if ui.was_clicked(key(base, "form-create")) {
                    let _ = s.commit_form_skill();
                    return;
                }
                for cat in all_categories() {
                    if ui.was_clicked(form_cat_eid(base, cat)) {
                        s.form_category = cat;
                        return;
                    }
                }
                let nev = s.name_editor.edit_input(ui, false, true);
                if nev == kui::EditEvent.Submitted {
                    let _ = s.commit_form_skill();
                    return;
                }
                let dev = s.desc_editor.edit_input(ui, false, true);
                if dev == kui::EditEvent.Submitted {
                    let _ = s.commit_form_skill();
                    return;
                }
            },
            _ => {},
        }
        return;
    }

    // 2. Search box clicks & focused search editor input
    if ui.was_clicked(key(base, "clear-search")) {
        s.search_editor.set_text("");
        ui.set_focus(base, false);
        return;
    }
    if ui.was_clicked(key(base, "search-box")) {
        ui.set_focus(s.search_editor.id, false);
        return;
    }
    if ui.is_focused(s.search_editor.id) {
        for ev in ui.events {
            if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
            let k = ui.event_key_name(ev);
            if k == "Down" || k == "ArrowDown" {
                ui.set_focus(base, true);
                s.step_selection(0);
                return;
            }
            if k == "Escape" {
                s.search_editor.set_text("");
                return;
            }
        }
        let sev = s.search_editor.edit_input(ui, false, false);
        if sev == kui::EditEvent.Cancelled {
            s.search_editor.set_text("");
        }
        return;
    }

    // 3. Header & filter strip clicks
    if ui.was_clicked(key(base, "new-skill")) || ui.was_clicked(key(base, "empty-new-skill")) {
        s.modal_step = NewSkillStep.ChooseWay;
        return;
    }
    if ui.was_clicked(key(base, "reset-filters")) {
        s.active_tab = SkillFilterTab.All;
        s.scope_tab = SkillScopeTab.All;
        s.search_editor.set_text("");
        return;
    }
    if ui.was_clicked(cat_tab_eid(base, SkillFilterTab.All)) {
        s.active_tab = SkillFilterTab.All;
        return;
    }
    for cat in all_categories() {
        let tab = filter_category(cat);
        if ui.was_clicked(cat_tab_eid(base, tab)) {
            s.active_tab = tab;
            return;
        }
    }
    let scopes: SkillScopeTab[3] = [SkillScopeTab.All, SkillScopeTab.Installed, SkillScopeTab.Discover];
    for sc in scopes {
        if ui.was_clicked(scope_tab_eid(base, sc)) {
            s.scope_tab = sc;
            return;
        }
    }

    if s.loading { return; }

    // 4. Inspector action clicks
    if ui.was_clicked(key(base, "panel-toggle-skill")) && s.selected_id.len > 0 {
        let sel = s.selected_id;
        s.toggle_skill(sel);
        return;
    }
    if ui.was_clicked(key(base, "panel-remove-skill")) && s.selected_id.len > 0 {
        let sel = s.selected_id;
        s.remove_skill(sel);
        return;
    }
    if ui.was_clicked(key(base, "panel-install-skill")) && s.selected_id.len > 0 {
        let sel = s.selected_id;
        s.install_skill(sel, ui.reduced_motion);
        if s.installing_id.len > 0 { ui.request_animation_frame(); }
        return;
    }
    if ui.was_clicked(key(base, "toggle-skill-md")) {
        s.show_skill_md = !s.show_skill_md;
        return;
    }
    if ui.was_clicked(key(base, "panel-permissions-link")) {
        s.shell.active_nav = 8; // Permissions
        s.emit(AgentSkillsEventKind.Navigate, "Permissions");
        return;
    }

    // 5. Card corner control clicks (switch toggle / install button) — stop-propagation over card
    if !s.empty {
        for i in 0..s.skills.len {
            let sid = s.skills[i].id;
            if s.skills[i].installed {
                if ui.was_clicked(switch_eid(s.id_str, sid)) {
                    s.toggle_skill(sid);
                    return;
                }
            } else {
                if ui.was_clicked(install_eid(base, sid)) {
                    s.install_skill(sid, ui.reduced_motion);
                    if s.installing_id.len > 0 { ui.request_animation_frame(); }
                    return;
                }
            }
        }
    }

    // 6. Page keyboard shortcuts (handled before card click so Space toggles instead of re-selecting)
    var committed_text = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput { committed_text = true; }
    }
    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        let k = ui.event_key_name(ev);
        if committed_text && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 { continue; }
        let cp = ev.codepoint;

        if k == "/" || cp == 47 {
            ui.set_focus(s.search_editor.id, true);
            return;
        }
        if k == "j" || k == "J" || cp == 106 || cp == 74
            || k == "Right" || k == "ArrowRight" || k == "Down" || k == "ArrowDown"
        {
            s.step_selection(1);
            return;
        }
        if k == "k" || k == "K" || cp == 107 || cp == 75
            || k == "Left" || k == "ArrowLeft" || k == "Up" || k == "ArrowUp"
        {
            s.step_selection(-1);
            return;
        }
        if k == "Return" || k == "Enter" {
            if s.selected_id.len > 0 {
                let sel = s.selected_id;
                s.select_skill(sel);
            }
            return;
        }
        if k == " " || k == "Space" || cp == 32 {
            if s.selected_id.len > 0 {
                let sel = s.selected_id;
                s.toggle_skill(sel);
            }
            return;
        }
        if k == "Escape" {
            if s.search_editor.value.len > 0 {
                s.search_editor.set_text("");
            } else if s.shell.panel_open {
                s.shell.panel_open = false;
            }
            return;
        }
    }

    // 7. Card body clicks
    if !s.empty {
        for i in 0..s.skills.len {
            let sid = s.skills[i].id;
            if ui.was_clicked(card_eid(base, sid)) {
                s.select_skill(sid);
                return;
            }
        }
    }
}

// --- Visual Helpers ---

fn skel_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, r: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let wave = 0.5 + 0.5 * sin(phase * TAU);
    let alpha: f32 = if p.dark { 0.05 + 0.04 * wave } else { 0.04 + 0.04 * wave };
    let col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, alpha) } else { kgpui::hsla(0.0, 0.0, 0.0, alpha) };
    kui_ui::div(ui).w(w_px).h(h_px).rounded(r).bg(col).flex_none()
}

fn render_empty_state(
    ui: kui_ui::Ui&,
    icon: kui::ProIcon,
    title: const u8[:],
    desc: const u8[:],
    has_cta: bool,
    cta_id: u64,
    cta_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var box = kui_ui::div(ui)
        .w_full()
        .py_pad(40.0)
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
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, 18.0, p.muted))
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc).max_w(320.0).text_size(12.5).line_height(18.0).text_color(p.muted).text_center());
    if has_cta {
        box = box.child(
            kui_ui::div(ui)
                .id_u64(cta_id)
                .role(kgpui::Role.Button)
                .aria_label(cta_label)
                .tab_index(0)
                .mt(4.0)
                .h(30.0)
                .px_pad(12.0)
                .rounded(7.0)
                .bg(p.primary)
                .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, cta_label).text_size(13.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
        );
    }
    box
}

fn modal_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    lbl: const u8[:],
    primary: bool,
    has_icon: bool,
    icon: kui::ProIcon,
    is_disabled: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bg_c = if primary { p.primary } else { kgpui::transparent_black() };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.hover };
    let fg_c = if primary { p.on_primary } else { p.text };
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(lbl)
        .tab_index(0)
        .disabled(is_disabled)
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .cursor_pointer();
    if is_disabled { btn = btn.opacity(0.45); }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, 13.0, fg_c));
    }
    btn.child(kui_ui::text_el(ui, lbl).text_size(13.0).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn render_multi_editor(
    ui: kui_ui::Ui&,
    ed: const kui::Editor&,
    placeholder: const u8[:],
    min_h_px: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let empty = ed.value.len == 0;
    var col = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .aria_label(placeholder)
        .tab_index(0)
        .w_full()
        .min_h(min_h_px)
        .cursor_text()
        .flex_col()
        .gap(2.0);
    if focused && ed.select_all && !empty {
        col = col.bg(p.accent_soft).rounded(4.0);
    }
    if empty {
        var ph_row = kui_ui::div(ui).w_full().flex_row().items_start().gap(1.0);
        if focused {
            ph_row = ph_row.child(kui_ui::div(ui).mt(2.0).w(1.2).h(15.0).flex_none().bg(p.ink));
        }
        ph_row = ph_row.child(
            kui_ui::text_el(ui, placeholder)
                .flex_1().min_w_0().text_size(13.0).line_height(19.0).text_color(p.muted)
        );
        return col.child(ph_row);
    }

    var pos: i64 = 0;
    while pos <= ed.value.len {
        var end = pos;
        while end < ed.value.len && ed.value[end] != '\n' { end += 1; }
        let at_last = end >= ed.value.len;
        let seg = ed.value[pos..end];
        var line_row = kui_ui::div(ui).w_full().min_h(19.0).flex_row().items_center();
        if seg.len > 0 {
            line_row = line_row.child(
                kui_ui::text_el(ui, seg).text_size(13.0).line_height(19.0).text_color(p.ink)
            );
        }
        if at_last && focused && !ed.select_all {
            line_row = line_row.child(kui_ui::div(ui).ml(1.0).w(1.2).h(15.0).flex_none().bg(p.ink));
        }
        col = col.child(line_row);
        if at_last { break; }
        pos = end + 1;
    }
    col
}

fn render_multiline_mono(ui: kui_ui::Ui&, md: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col();
    var pos: i64 = 0;
    while pos <= md.len {
        var end = pos;
        while end < md.len && md[end] != '\n' { end += 1; }
        let at_last = end >= md.len;
        let line = md[pos..end];
        if line.len == 0 {
            if !at_last {
                col = col.child(kui_ui::div(ui).h(9.0).w_full());
            }
        } else {
            col = col.child(
                kui_ui::text_el(ui, line)
                    .font_mono()
                    .text_size(11.5)
                    .line_height(18.0)
                    .text_color(p.ink)
            );
        }
        if at_last { break; }
        pos = end + 1;
    }
    col
}

// --- Sub-Renderers ---

fn render_header(s: const AgentSkillsScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32, compact: bool, p: kui::ProPalette) -> kui_ui::El {
    let panel_open = s.standalone || s.shell.panel_open;
    let query_non_empty = s.search_editor.value.len > 0;
    let search_focused = ui.is_focused(s.search_editor.id);
    let search_active = search_focused || query_non_empty;

    let mobile_clearance = !s.standalone && (compact || ui.viewport_w < 680.0);
    let right_clearance = !s.standalone && !panel_open;
    let reserved_w: f32 = (if mobile_clearance { 46.0 } else { 20.0 }) + (if right_clearance { 52.0 } else { 12.0 }) + 84.0;
    let max_expanded = min(220.0, max(128.0, page_w - reserved_w));
    let search_w: f32 = if compact && !search_active { 128.0 } else { if compact { max_expanded } else { 220.0 } };

    var search_box = kui_ui::div(ui)
        .id_u64(key(base, "search-box"))
        .w(search_w)
        .h(28.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if search_active { p.card } else { p.chip })
        .when(search_active) { it.border_1().border_color(p.line_strong) }
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_text()
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.faint).flex_none())
        .child(
            kui::input_line(
                ui,
                s.search_editor,
                kui::tr(ui, "Search skills", "搜索技能"),
                13.0,
                26.0,
                p.ink,
                p.muted,
                p.accent_soft,
            )
        );
    if query_non_empty {
        search_box = search_box.child(
            kui_ui::div(ui)
                .id_u64(key(base, "clear-search"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear search", "清空搜索"))
                .tab_index(0)
                .size(16.0)
                .flex_none()
                .rounded(4.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.faint))
        );
    }

    let new_lbl = kui::tr(ui, "New skill", "新建技能");
    let new_btn = if compact {
        kui_ui::div(ui)
            .id_u64(key(base, "new-skill"))
            .role(kgpui::Role.Button)
            .aria_label(new_lbl)
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(6.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "new-skill"))
            .role(kgpui::Role.Button)
            .aria_label(new_lbl)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .flex_none()
            .rounded(6.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(6.0)
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
            .child(kui_ui::text_el(ui, new_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
    };

    kui_ui::div(ui)
        .id_u64(key(base, "header"))
        .h(48.0)
        .w_full()
        .flex_none()
        .pl(if mobile_clearance { 46.0 } else { 20.0 })
        .pr(if right_clearance { 52.0 } else { 12.0 })
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(if compact { 8.0 } else { 12.0 })
        .child(kui_ui::text_el(ui, kui::tr(ui, "Skills", "技能")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::div(ui).flex_1().min_w_0())
        .child(search_box)
        .child(new_btn)
}

fn render_category_chips(s: const AgentSkillsScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let cat_strip_id = key(base, "cat-chips");
    let cat_sel_eid = cat_tab_eid(base, s.active_tab);

    var cat_row = kui_ui::div(ui)
        .id_u64(cat_strip_id)
        .role(kgpui::Role.TabList)
        .aria_label(kui::tr(ui, "Categories", "技能分类"))
        .relative()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(ui, cat_strip_id, cat_sel_eid, 6.0, p.chip, kgpui::transparent_black(), false));

    let tabs: SkillFilterTab[6] = [
        SkillFilterTab.All,
        filter_category(SkillCategory.Writing),
        filter_category(SkillCategory.Research),
        filter_category(SkillCategory.Engineering),
        filter_category(SkillCategory.Data),
        filter_category(SkillCategory.Documents),
    ];
    for tab in tabs {
        let sel = tab_eq(s.active_tab, tab);
        let lbl: const u8[:] = match tab {
            All => kui::tr(ui, "All", "全部"),
            Category c => c.cat.label(ui),
        };
        var t_el = kui_ui::text_el(ui, lbl)
            .text_size(13.0)
            .text_color(if sel { p.ink } else { p.muted })
            .whitespace_nowrap();
        if sel { t_el = t_el.font_medium(); }

        var chip = kui_ui::div(ui)
            .id_u64(cat_tab_eid(base, tab))
            .role(kgpui::Role.Tab)
            .aria_label(lbl)
            .tab_index(0)
            .selected(sel)
            .relative()
            .h(28.0)
            .px_pad(8.0)
            .rounded(6.0)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(t_el);
        if !sel { chip = chip.hover_bg(p.hover); }
        cat_row = cat_row.child(chip);
    }

    let scope_strip_id = key(base, "scope-tabs");
    let scope_sel_eid = scope_tab_eid(base, s.scope_tab);
    var scope_strip = kui_ui::div(ui)
        .id_u64(scope_strip_id)
        .role(kgpui::Role.TabList)
        .relative()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, scope_strip_id, scope_sel_eid, 6.0, p.card, p.line, true));

    let scope_vals: SkillScopeTab[3] = [SkillScopeTab.All, SkillScopeTab.Installed, SkillScopeTab.Discover];
    let scope_lbls: (const u8[:])[3] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Installed", "已安装"),
        kui::tr(ui, "Discover", "发现"),
    ];
    for si in 0..3 {
        let sc = scope_vals[si];
        let slbl = scope_lbls[si];
        let sel = s.scope_tab == sc;
        var st_el = kui_ui::text_el(ui, slbl)
            .text_size(12.0)
            .text_color(if sel { p.ink } else { p.muted })
            .whitespace_nowrap();
        if sel { st_el = st_el.font_medium(); }

        scope_strip = scope_strip.child(
            kui_ui::div(ui)
                .id_u64(scope_tab_eid(base, sc))
                .role(kgpui::Role.Tab)
                .aria_label(slbl)
                .tab_index(0)
                .selected(sel)
                .relative()
                .h(24.0)
                .px_pad(8.0)
                .rounded(6.0)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(st_el)
        );
    }

    kui_ui::div(ui)
        .mb(-10.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(cat_row)
        .child(scope_strip)
}

fn render_skill_card(s: const AgentSkillsScreen&, ui: kui_ui::Ui&, base: u64, sk: const AgentSkill&, p: kui::ProPalette) -> kui_ui::El {
    let selected = s.selected_id == sk.id;
    let is_off = sk.installed && !sk.enabled;
    let is_fresh = s.fresh_landed_id.len > 0 && s.fresh_landed_id == sk.id;
    let tone_c = tone_resolve(sk.tone, p);

    let mark_el = kui_ui::div(ui)
        .size(20.0)
        .flex_none()
        .rounded(5.0)
        .bg(if is_off { p.chip } else { tone_c.opacity(0.14) })
        .flex_row()
        .items_center()
        .justify_center()
        .child(render_glyph(ui, sk.glyph, 12.0, if is_off { p.faint } else { tone_c }));

    let src_badge = sk.source.badge_label(ui);
    let aria_card: u8[>..] = if sk.installed {
        if sk.enabled {
            str(sk.name, ": ", sk.description, ". ", src_badge, ", ", sk.weekly_uses, "× this week")
        } else {
            str(sk.name, ": ", sk.description, ". ", src_badge, ", Off")
        }
    } else {
        str(sk.name, ": ", sk.description, ". ", src_badge)
    };

    var foot = kui_ui::div(ui)
        .mt(4.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .min_w_0()
        .child(
            kui_ui::div(ui)
                .h(18.0)
                .px_pad(6.0)
                .rounded(5.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, src_badge).text_size(11.5).text_color(p.muted).truncate())
        );

    let app_lim = min(2, sk.apps.len);
    for ai in 0..app_lim {
        foot = foot.child(kui::pro_app_tile(ui, sk.apps[ai], 16.0));
    }

    if !sk.installed && sk.has_installs && sk.community_installs.len > 0 {
        foot = foot
            .child(kui_ui::div(ui).flex_1().min_w_0())
            .child(kui_ui::text_el(ui, sk.community_installs).text_size(11.5).text_color(p.faint).whitespace_nowrap());
    }

    let main_btn = kui_ui::div(ui)
        .id_u64(card_eid(base, sk.id))
        .role(kgpui::Role.Button)
        .aria_label(aria_card)
        .tab_index(0)
        .selected(selected)
        .flex_1()
        .min_w_0()
        .px_pad(14.0)
        .py_pad(12.0)
        .rounded(10.0)
        .flex_col()
        .gap(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .h(24.0)
                .pr(36.0)
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(mark_el)
                .child(
                    kui_ui::text_el(ui, sk.name)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(13.0)
                        .font_medium()
                        .text_color(if is_off { p.faint } else { p.ink })
                )
        )
        .child(
            kui_ui::div(ui)
                .h(36.0)
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, sk.description)
                        .text_size(12.5)
                        .line_height(18.0)
                        .text_color(if is_off { p.faint } else { p.muted })
                )
        )
        .child(foot);

    let corner_el = if sk.installed {
        let sw_id_str = str(s.id_str, "-sw-", sk.id);
        let sw_eid = kui_ui::eid_hash(sw_id_str);
        // `update()` already flipped `sk.enabled` if `sw_eid` was clicked this frame;
        // pass the pre-click value so `pro_switch_aria` flips once to the exact current `sk.enabled`.
        let pre_checked = if ui.was_clicked(sw_eid) { !sk.enabled } else { sk.enabled };
        let sw_aria = str(sk.name, ": ", if sk.enabled { kui::tr(ui, "Turn off", "关闭") } else { kui::tr(ui, "Turn on", "开启") });
        let sw_el, _ = kui::pro_switch_aria(ui, sw_id_str, pre_checked, sw_aria, 26.0, 16.0, true);
        sw_el
    } else if s.installing_id.len > 0 && s.installing_id == sk.id {
        let elapsed_ms = (kui_ui::now_secs() - s.installing_at) as f32 * 1000.0;
        if elapsed_ms < INSTALL_RING_MS {
            let pct = kui_ui::clampf(elapsed_ms / INSTALL_RING_MS, 0.05, 1.0);
            kui_ui::div(ui)
                .id_u64(install_eid(base, sk.id))
                .size(24.0)
                .rounded(6.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_progress_ring(ui, pct, 13.0, p.blue, 1.8))
        } else {
            kui_ui::div(ui)
                .id_u64(install_eid(base, sk.id))
                .size(24.0)
                .rounded(6.0)
                .bg(p.accent_soft)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.blue))
        }
    } else {
        kui_ui::div(ui)
            .id_u64(install_eid(base, sk.id))
            .role(kgpui::Role.Button)
            .aria_label(str(kui::tr(ui, "Install", "安装"), " ", sk.name))
            .tab_index(0)
            .size(24.0)
            .rounded(6.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 13.0, p.muted))
    };

    let border_c = if is_fresh {
        p.blue.opacity(0.55)
    } else if selected {
        p.line_strong
    } else {
        p.line
    };
    let card_hover = if p.dark { kui_ui::rgb(0x202024) } else { kui_ui::rgb(0xfcfcfd) };

    kui_ui::div(ui)
        .relative()
        .flex_1()
        .min_w_0()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(border_c)
        .hover_bg(card_hover)
        .flex_row()
        .child(main_btn)
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(12.0)
                .right(12.0)
                .h(24.0)
                .flex_row()
                .items_center()
                .child(corner_el)
        )
}

fn render_skill_grid(s: const AgentSkillsScreen&, ui: kui_ui::Ui&, base: u64, indices: const i64[:], cols_in: i64, p: kui::ProPalette) -> kui_ui::El {
    let cols = max(1, cols_in);
    var grid = kui_ui::div(ui).w_full().flex_col().gap(10.0);
    var pos: i64 = 0;
    while pos < indices.len {
        var row = kui_ui::div(ui).w_full().flex_row().gap(10.0);
        for c in 0..cols {
            if pos + c < indices.len {
                let idx = indices[pos + c];
                row = row.child(s.render_skill_card(ui, base, s.skills[idx], p));
            } else {
                row = row.child(kui_ui::div(ui).flex_1().min_w_0());
            }
        }
        grid = grid.child(row);
        pos += cols;
    }
    grid
}

fn render_loading_body(ui: kui_ui::Ui&, cols_in: i64, ph: f32, p: kui::ProPalette) -> kui_ui::El {
    let cols = max(1, cols_in);
    var grid = kui_ui::div(ui).w_full().flex_col().gap(10.0);
    for r in 0..2 {
        var row = kui_ui::div(ui).w_full().flex_row().gap(10.0);
        for c in 0..cols {
            let phase = ph + (r * 3 + c) * 0.08;
            row = row.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .rounded(10.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .px_pad(14.0)
                    .py_pad(12.0)
                    .flex_col()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(8.0)
                                    .child(skel_bar(ui, 20.0, 20.0, 5.0, phase, p))
                                    .child(skel_bar(ui, 92.0, 12.0, 4.0, phase, p))
                            )
                            .child(skel_bar(ui, 26.0, 16.0, 8.0, phase + 0.1, p))
                    )
                    .child(skel_bar(ui, 168.0, 11.0, 4.0, phase + 0.12, p))
                    .child(skel_bar(ui, 124.0, 11.0, 4.0, phase + 0.16, p))
                    .child(skel_bar(ui, 48.0, 18.0, 5.0, phase + 0.2, p))
            );
        }
        grid = grid.child(row);
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(24.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(skel_bar(ui, 36.0, 24.0, 6.0, ph, p))
                .child(skel_bar(ui, 56.0, 24.0, 6.0, ph + 0.08, p))
                .child(skel_bar(ui, 66.0, 24.0, 6.0, ph + 0.16, p))
                .child(skel_bar(ui, 76.0, 24.0, 6.0, ph + 0.24, p))
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(10.0)
                .child(skel_bar(ui, 82.0, 13.0, 4.0, ph, p))
                .child(grid)
        )
}

fn render_new_skill_modal(s: const AgentSkillsScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El, bool {
    let appear_id = key(base, "new-skill-appear");
    let is_open = s.modal_step != NewSkillStep.Closed;
    if !is_open {
        let st .= ui.state_of(appear_id);
        st.initialized = true;
        st.primary_slide.reset(0.0);
        return kui_ui::div(ui), false;
    }
    let modal_t = kui::pro_phase(ui, appear_id, true, 0.22, 0.16);
    let step = s.modal_step;
    let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.032) };

    let title: const u8[:] = match step {
        ChooseWay => kui::tr(ui, "New skill", "新建技能"),
        Describe => kui::tr(ui, "Describe it", "自然语言描述"),
        Drafting => kui::tr(ui, "Describe it", "自然语言描述"),
        Form => kui::tr(ui, "Write skill", "编辑技能"),
        Upload => kui::tr(ui, "Upload a file", "上传文件"),
        Closed => kui::tr(ui, "New skill", "新建技能"),
    };
    let subtitle: const u8[:] = match step {
        ChooseWay => kui::tr(ui, "Teach your agent a repeatable workflow", "为智能体添加可复用的工作流技能"),
        Describe => kui::tr(ui, "Tell the agent what to do – it drafts triggers and steps", "说明希望完成的事项——智能体会自动起草触发词与步骤"),
        Drafting => kui::tr(ui, "Tell the agent what to do – it drafts triggers and steps", "说明希望完成的事项——智能体会自动起草触发词与步骤"),
        Form => kui::tr(ui, "Name, category and instructions saved as SKILL.md", "填写名称、分类与说明（以 SKILL.md 结构保存）"),
        Upload => kui::tr(ui, "Import an existing SKILL.md file", "导入现有的 SKILL.md 技能说明文件"),
        Closed => "",
    };
    let show_back = step != NewSkillStep.ChooseWay && step != NewSkillStep.Closed;

    var modal_head = kui_ui::div(ui)
        .pt(16.0)
        .pb(6.0)
        .pl(if show_back { 12.0 } else { 20.0 })
        .pr(12.0)
        .flex_row()
        .items_start()
        .gap(8.0);
    if show_back {
        modal_head = modal_head.child(
            kui_ui::div(ui)
                .id_u64(key(base, "modal-back"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Back", "返回"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(7.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 15.0, p.muted))
        );
    }
    modal_head = modal_head
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, title).text_size(15.0).line_height(22.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, subtitle).text_size(12.5).line_height(18.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "modal-close"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Close", "关闭"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(7.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted))
        );

    let body_and_foot = match step {
        ChooseWay => {
            let w_keys: (const u8[:])[4] = ["way-describe", "way-write", "way-upload", "way-browse"];
            let w_ics: kui::ProIcon[4] = [kui::ProIcon.Sparkles, kui::ProIcon.Code, kui::ProIcon.Upload, kui::ProIcon.Search];
            let w_titles: (const u8[:])[4] = [
                kui::tr(ui, "Describe it", "描述生成"),
                kui::tr(ui, "Write it yourself", "手动编写"),
                kui::tr(ui, "Upload a file", "上传 SKILL.md"),
                kui::tr(ui, "Browse skills", "浏览技能库"),
            ];
            let w_subs: (const u8[:])[4] = [
                kui::tr(ui, "Tell the agent how you work – it drafts triggers and steps", "向智能体描述你的做法，自动生成触发语句与执行步骤"),
                kui::tr(ui, "Fill in the name, category and workflow instructions", "自行填写技能名称、分类与工作流步骤"),
                kui::tr(ui, "Read triggers and steps from a SKILL.md file", "从 SKILL.md 文件读取触发词与步骤"),
                kui::tr(ui, "Add ready-to-use community and built-in skills from Discover", "从下方发现区直接添加社区与内置技能"),
            ];
            var list = kui_ui::div(ui).px_pad(12.0).pt(10.0).pb(16.0).flex_col().gap(4.0);
            for wi in 0..4 {
                list = list.child(
                    kui_ui::div(ui)
                        .id_u64(key(base, w_keys[wi]))
                        .role(kgpui::Role.Button)
                        .aria_label(w_titles[wi])
                        .tab_index(0)
                        .p(10.0)
                        .rounded(10.0)
                        .hover_bg(well_bg)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .cursor_pointer()
                        .child(
                            kui_ui::div(ui)
                                .size(36.0)
                                .flex_none()
                                .rounded(9.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line_strong)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, w_ics[wi], 16.0, p.ink))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .gap(1.0)
                                .child(kui_ui::text_el(ui, w_titles[wi]).text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, w_subs[wi]).text_size(12.5).text_color(p.muted))
                        )
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 14.0, p.faint))
                );
            }
            list
        },
        Describe => {
            let ideas: (const u8[:])[3] = [
                "Turn resolved support threads into FAQ articles",
                "Check vendor contracts for non-standard clauses",
                "Reconcile daily Stripe payouts into the ledger",
            ];
            var idea_row = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
            for ii in 0..3 {
                idea_row = idea_row.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_child(base, str("idea-", ii)))
                        .role(kgpui::Role.Button)
                        .aria_label(ideas[ii])
                        .tab_index(0)
                        .px_pad(10.0)
                        .py_pad(4.0)
                        .rounded(8.0)
                        .border_1()
                        .border_color(p.line_strong)
                        .hover_bg(well_bg)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, ideas[ii]).text_size(12.0).text_color(p.text))
                );
            }
            let ph = kui::tr(
                ui,
                "e.g. Every time I paste customer feedback, tag the theme and link matching Linear issues…",
                "例如：每次粘贴客户反馈时，自动归类主题并关联对应的 Linear 问题…",
            );
            kui_ui::div(ui)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .px_pad(20.0)
                        .py_pad(14.0)
                        .flex_col()
                        .gap(12.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "describe-well"))
                                .min_h(84.0)
                                .p(10.0)
                                .rounded(8.0)
                                .bg(well_bg)
                                .border_1()
                                .border_color(if ui.is_focused(s.describe_editor.id) { p.line_strong } else { p.line })
                                .cursor_text()
                                .child(render_multi_editor(ui, s.describe_editor, ph, 64.0, p))
                        )
                        .child(idea_row)
                )
                .child(
                    kui_ui::div(ui)
                        .px_pad(16.0)
                        .py_pad(12.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .justify_end()
                        .gap(8.0)
                        .child(modal_action_btn(ui, key(base, "desc-cancel"), kui::tr(ui, "Cancel", "取消"), false, false, kui::ProIcon.Close, false, p))
                        .child(modal_action_btn(ui, key(base, "desc-draft"), kui::tr(ui, "Draft skill", "生成草稿"), true, true, kui::ProIcon.Sparkles, false, p))
                )
        },
        Drafting => {
            kui_ui::div(ui)
                .py_pad(40.0)
                .px_pad(24.0)
                .flex_col()
                .items_center()
                .gap(12.0)
                .child(kui::agent_avatar(ui, "skills-author", 34.0, p.blue, true))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Drafting triggers and steps…", "正在起草触发词与执行步骤…"))
                        .text_size(13.0)
                        .text_color(p.muted)
                )
        },
        Upload => {
            kui_ui::div(ui)
                .px_pad(20.0)
                .pt(12.0)
                .pb(20.0)
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "upload-dropzone"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Import sample SKILL.md", "导入示例 SKILL.md"))
                        .tab_index(0)
                        .py_pad(30.0)
                        .px_pad(16.0)
                        .rounded(12.0)
                        .bg(well_bg)
                        .border_1()
                        .border_color(p.line_strong)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_col()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .child(
                            kui_ui::div(ui)
                                .size(40.0)
                                .mb(4.0)
                                .rounded(10.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line_strong)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Upload, 18.0, p.ink))
                        )
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Import sample SKILL.md", "导入示例 SKILL.md")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "Customer changelog · YAML frontmatter + steps").text_size(12.0).text_color(p.muted))
                )
        },
        Form => {
            let form_cat_strip_id = key(base, "form-cat-strip");
            let active_fc_eid = form_cat_eid(base, s.form_category);
            var cat_chips = kui_ui::div(ui)
                .id_u64(form_cat_strip_id)
                .relative()
                .flex_row()
                .flex_wrap()
                .gap(4.0)
                .child(kui::pro_pill_indicator(ui, form_cat_strip_id, active_fc_eid, 6.0, p.chip, kgpui::transparent_black(), false));

            for cat in all_categories() {
                let on = s.form_category == cat;
                let lbl = cat.label(ui);
                var lbl_el = kui_ui::text_el(ui, lbl)
                    .text_size(12.5)
                    .text_color(if on { p.ink } else { p.muted })
                    .whitespace_nowrap();
                if on { lbl_el = lbl_el.font_medium(); }

                var chip = kui_ui::div(ui)
                    .id_u64(form_cat_eid(base, cat))
                    .role(kgpui::Role.RadioButton)
                    .aria_label(lbl)
                    .checked(on)
                    .tab_index(0)
                    .relative()
                    .h(26.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(lbl_el);
                if !on { chip = chip.hover_bg(p.hover); }
                cat_chips = cat_chips.child(chip);
            }

            let has_name = trim_ws(s.name_editor.value).len > 0;
            let name_ph = kui::tr(ui, "Skill name", "技能名称");
            let desc_ph = kui::tr(ui, "Short summary of what this skill does", "简要说明此技能的用途");

            kui_ui::div(ui)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .px_pad(20.0)
                        .py_pad(14.0)
                        .flex_col()
                        .gap(14.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(5.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "名称")).text_size(12.0).font_medium().text_color(p.muted))
                                .child(
                                    kui_ui::div(ui)
                                        .id_u64(key(base, "name-well"))
                                        .h(34.0)
                                        .px_pad(10.0)
                                        .rounded(8.0)
                                        .bg(well_bg)
                                        .border_1()
                                        .border_color(if ui.is_focused(s.name_editor.id) { p.line_strong } else { p.line })
                                        .flex_row()
                                        .items_center()
                                        .cursor_text()
                                        .child(kui::input_line(ui, s.name_editor, name_ph, 13.0, 30.0, p.ink, p.muted, p.accent_soft))
                                )
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(5.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Category", "分类")).text_size(12.0).font_medium().text_color(p.muted))
                                .child(cat_chips)
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(5.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "What it does", "说明")).text_size(12.0).font_medium().text_color(p.muted))
                                .child(
                                    kui_ui::div(ui)
                                        .id_u64(key(base, "desc-well"))
                                        .min_h(64.0)
                                        .p(10.0)
                                        .rounded(8.0)
                                        .bg(well_bg)
                                        .border_1()
                                        .border_color(if ui.is_focused(s.desc_editor.id) { p.line_strong } else { p.line })
                                        .cursor_text()
                                        .child(render_multi_editor(ui, s.desc_editor, desc_ph, 44.0, p))
                                )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .px_pad(16.0)
                        .py_pad(12.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .justify_end()
                        .gap(8.0)
                        .child(modal_action_btn(ui, key(base, "form-cancel"), kui::tr(ui, "Cancel", "取消"), false, false, kui::ProIcon.Close, false, p))
                        .child(modal_action_btn(ui, key(base, "form-create"), kui::tr(ui, "Add skill", "添加技能"), true, false, kui::ProIcon.Plus, !has_name, p))
                )
        },
        Closed => kui_ui::div(ui),
    };

    let ease_t = kui::pro_ease(modal_t);
    let dialog_card = kui_ui::div(ui)
        .id_u64(key(base, "modal-card"))
        .w_full()
        .max_w(460.0)
        .rounded(16.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .overflow_hidden()
        .opacity(modal_t)
        .mt(8.0 * (1.0 - ease_t))
        .flex_col()
        .child(modal_head)
        .child(kui::pro_step_transition(ui, key(base, "new-skill-step-vtx"), step_index(step), body_and_foot));

    let scrim_alpha: f32 = if p.dark { 0.42 } else { 0.16 };
    let modal_overlay = kui_ui::div(ui)
        .id_u64(key(base, "modal-scrim"))
        .absolute()
        .overlay()
        .z_index(30)
        .inset_0()
        .p(16.0)
        .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_alpha * modal_t))
        .flex_row()
        .items_center()
        .justify_center()
        .child(dialog_card);

    return modal_overlay, true;
}

fn render_runs_chart(ui: kui_ui::Ui&, base: u64, sk: const AgentSkill&, p: kui::ProPalette) -> kui_ui::El {
    let tone_c = tone_resolve(sk.tone, p);
    var max_val: i32 = 6;
    for di in 0..14 {
        if sk.daily_runs[di] > max_val { max_val = sk.daily_runs[di]; }
    }
    let top_tick: i32 = if max_val <= 6 { 6 } else if max_val <= 10 { 10 } else { ((max_val + 3) / 4) * 4 };
    let mid_tick = top_tick / 2;
    let plot_h: f32 = 72.0;

    var bars_row = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .px_pad(4.0)
        .flex_row()
        .items_end()
        .justify_between();

    for di in 0..14 {
        let count = sk.daily_runs[di];
        let frac = kui_ui::clamp01((count as f32) / top_tick);
        let target_h: f32 = if !sk.enabled || count <= 0 { 2.0 } else { max(4.0, frac * plot_h) };
        let bar_h = kui_ui::clampf(
            kui::pro_spring_f32(ui, kui_ui::eid_index(key(base, "skill-run-bar"), di), target_h, 0.28),
            2.0,
            plot_h,
        );
        let bar_color = if !sk.enabled {
            p.ink.opacity(0.12)
        } else if di >= 7 {
            tone_c.opacity(0.74)
        } else {
            tone_c.opacity(0.22)
        };
        bars_row = bars_row.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "run-bar-el"), di))
                .w(9.0)
                .h(bar_h)
                .flex_none()
                .rounded_tl(3.0)
                .rounded_tr(3.0)
                .rounded_bl(1.0)
                .rounded_br(1.0)
                .bg(bar_color)
        );
    }

    let runs_right: u8[>..] = if !sk.enabled {
        str(kui::tr(ui, "Off", "已关闭"))
    } else {
        str(sk.weekly_uses, "× ", kui::tr(ui, "this week", "本周"))
    };

    kui_ui::div(ui)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Runs", "运行频次")).text_size(12.0).font_medium().text_color(p.muted))
                .child(kui_ui::text_el(ui, runs_right).text_size(12.0).text_color(p.faint))
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .h(plot_h)
                                .w(16.0)
                                .flex_none()
                                .flex_col()
                                .justify_between()
                                .items_end()
                                .child(kui_ui::text_el(ui, str(top_tick)).text_size(11.0).text_color(p.faint))
                                .child(kui_ui::text_el(ui, str(mid_tick)).text_size(11.0).text_color(p.faint))
                                .child(kui_ui::text_el(ui, "0").text_size(11.0).text_color(p.faint))
                        )
                        .child(
                            kui_ui::div(ui)
                                .relative()
                                .flex_1()
                                .min_w_0()
                                .h(plot_h)
                                .child(kui_ui::div(ui).id_u64(key(base, "chart-grid-top")).absolute().top(0.0).left(0.0).right(0.0).h(1.0).bg(p.line_soft))
                                .child(kui_ui::div(ui).id_u64(key(base, "chart-grid-mid")).absolute().top(plot_h * 0.5).left(0.0).right(0.0).h(1.0).bg(p.line_soft))
                                .child(kui_ui::div(ui).id_u64(key(base, "chart-grid-base")).absolute().bottom(0.0).left(0.0).right(0.0).h(1.0).bg(p.line))
                                .child(bars_row)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .pl(26.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "2 weeks ago", "两周前")).text_size(11.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).text_size(11.0).text_color(p.faint))
                )
        )
}

fn render_inspector_body(
    s: const AgentSkillsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El, u8[..64], kui::ProIcon, bool {
    if s.loading {
        let ph = skel_phase;
        let skel = kui_ui::div(ui)
            .p(14.0)
            .flex_col()
            .gap(22.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(12.0)
                    .child(skel_bar(ui, 40.0, 40.0, 9.0, ph, p))
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .gap(6.0)
                            .child(skel_bar(ui, 108.0, 15.0, 4.0, ph, p))
                            .child(skel_bar(ui, 72.0, 11.0, 4.0, ph + 0.1, p))
                    )
            )
            .child(skel_bar(ui, 230.0, 14.0, 4.0, ph + 0.1, p))
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .gap(8.0)
                    .child(skel_bar(ui, 84.0, 28.0, 6.0, ph + 0.15, p))
                    .child(skel_bar(ui, 76.0, 28.0, 6.0, ph + 0.2, p))
            )
            .child(skel_bar(ui, 240.0, 88.0, 8.0, ph + 0.25, p))
            .child(skel_bar(ui, 240.0, 96.0, 10.0, ph + 0.3, p));
        return skel, buf64(kui::tr(ui, "Skill", "技能")), kui::ProIcon.Sparkles, true;
    }

    if s.empty || s.skills.len == 0 {
        let empty_panel = kui_ui::div(ui)
            .min_h(240.0)
            .p(16.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing open", "未打开任何技能")).text_size(13.0).text_color(p.faint));
        return empty_panel, buf64(kui::tr(ui, "Skill", "技能")), kui::ProIcon.Sparkles, true;
    }

    let sel_idx = s.find_skill_idx(s.selected_id);
    if sel_idx < 0 {
        return kui_ui::div(ui), buf64(""), kui::ProIcon.Sparkles, false;
    }

    let sk = s.skills[sel_idx];
    let tone_c = tone_resolve(sk.tone, p);
    let is_off = sk.installed && !sk.enabled;
    let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.038) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.032) };

    var actions_row = kui_ui::div(ui)
        .mt(-10.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0);

    if sk.installed {
        let toggle_txt = if sk.enabled { kui::tr(ui, "Turn off", "关闭") } else { kui::tr(ui, "Turn on", "开启") };
        actions_row = actions_row.child(
            kui_ui::div(ui)
                .id_u64(key(base, "panel-toggle-skill"))
                .role(kgpui::Role.Button)
                .aria_label(toggle_txt)
                .tab_index(0)
                .h(28.0)
                .px_pad(10.0)
                .rounded(6.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).size(7.0).rounded_full().bg(if sk.enabled { p.blue } else { p.faint }))
                .child(kui_ui::text_el(ui, toggle_txt).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
        if sk.source.is_removable() {
            let rm_lbl = kui::tr(ui, "Remove", "移除");
            actions_row = actions_row.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "panel-remove-skill"))
                    .role(kgpui::Role.Button)
                    .aria_label(rm_lbl)
                    .tab_index(0)
                    .h(28.0)
                    .pl(8.0)
                    .pr(10.0)
                    .rounded(6.0)
                    .hover_bg(p.chip)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, rm_lbl).text_size(13.0).font_medium().text_color(p.text).whitespace_nowrap())
            );
        }
    } else {
        let inst_btn = if s.installing_id.len > 0 && s.installing_id == sk.id {
            let elapsed_ms = (kui_ui::now_secs() - s.installing_at) as f32 * 1000.0;
            if elapsed_ms < INSTALL_RING_MS {
                let pct = kui_ui::clampf(elapsed_ms / INSTALL_RING_MS, 0.05, 1.0);
                kui_ui::div(ui)
                    .min_w(116.0)
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(6.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .gap(6.0)
                    .child(kui::pro_progress_ring(ui, pct, 13.0, p.blue, 1.8))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Installing…", "安装中…")).text_size(13.0).font_medium().text_color(p.blue).whitespace_nowrap())
            } else {
                kui_ui::div(ui)
                    .min_w(104.0)
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(6.0)
                    .bg(p.accent_soft)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.blue))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Installed", "已安装")).text_size(13.0).font_medium().text_color(p.blue).whitespace_nowrap())
            }
        } else {
            let inst_lbl = kui::tr(ui, "Install", "安装");
            kui_ui::div(ui)
                .id_u64(key(base, "panel-install-skill"))
                .role(kgpui::Role.Button)
                .aria_label(inst_lbl)
                .tab_index(0)
                .min_w(96.0)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .rounded(6.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(6.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 13.0, p.muted))
                .child(kui_ui::text_el(ui, inst_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        };
        actions_row = actions_row.child(inst_btn);
        if sk.has_installs && sk.community_installs.len > 0 {
            actions_row = actions_row
                .child(kui_ui::div(ui).flex_1().min_w_0())
                .child(kui_ui::text_el(ui, sk.community_installs).text_size(12.0).text_color(p.faint).whitespace_nowrap());
        }
    }

    var panel = kui_ui::div(ui)
        .p(14.0)
        .pb(24.0)
        .flex_col()
        .gap(24.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "insp-icon-tile"))
                        .size(40.0)
                        .flex_none()
                        .rounded(8.0)
                        .bg(if is_off { p.chip } else { tone_c.opacity(0.14) })
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_glyph(ui, sk.glyph, 22.0, if is_off { p.faint } else { tone_c }))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, sk.name).truncate().text_size(15.0).line_height(22.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str(sk.source.badge_label(ui), " · ", sk.version)).truncate().text_size(12.0).line_height(16.0).text_color(p.muted))
                )
        )
        .child(
            kui_ui::text_el(ui, sk.description)
                .mt(-10.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text)
        )
        .child(actions_row);

    if sk.installed {
        panel = panel.child(render_runs_chart(ui, base, sk, p));
    }

    if sk.triggers.len > 0 {
        var trig_box = kui_ui::div(ui)
            .rounded(10.0)
            .bg(well_bg)
            .px_pad(14.0)
            .py_pad(12.0)
            .flex_col()
            .gap(8.0);
        for ti in 0..sk.triggers.len {
            trig_box = trig_box.child(
                kui_ui::text_el(ui, str("“", sk.triggers[ti], "”"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.text)
            );
        }
        panel = panel.child(
            kui_ui::div(ui)
                .flex_col()
                .gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Steps in when you say", "触发语句示例")).text_size(12.0).font_medium().text_color(p.muted))
                .child(trig_box)
        );
    }

    if sk.steps.len > 0 {
        let what_body = if s.show_skill_md {
            let md_txt = sk.to_skill_markdown();
            kui_ui::div(ui)
                .rounded(10.0)
                .bg(well_bg)
                .px_pad(14.0)
                .py_pad(12.0)
                .child(render_multiline_mono(ui, md_txt, p))
        } else {
            var steps_box = kui_ui::div(ui)
                .rounded(10.0)
                .bg(well_bg)
                .px_pad(14.0)
                .py_pad(12.0)
                .flex_col()
                .gap(8.0);
            for si in 0..sk.steps.len {
                steps_box = steps_box.child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .mt(1.0)
                                .size(18.0)
                                .flex_none()
                                .rounded_full()
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::text_el(ui, str(si + 1)).text_size(11.0).font_medium().text_color(p.muted))
                        )
                        .child(
                            kui_ui::text_el(ui, sk.steps[si])
                                .flex_1()
                                .min_w_0()
                                .text_size(13.0)
                                .line_height(20.0)
                                .text_color(p.text)
                        )
                );
            }
            steps_box
        };

        panel = panel.child(
            kui_ui::div(ui)
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "What it does", "执行步骤")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "toggle-skill-md"))
                                .role(kgpui::Role.Button)
                                .aria_label("SKILL.md")
                                .tab_index(0)
                                .h(20.0)
                                .px_pad(6.0)
                                .rounded(5.0)
                                .bg(if s.show_skill_md { p.chip } else { kgpui::transparent_black() })
                                .hover_bg(p.chip)
                                .focus_ring(p.focus)
                                .flex_row()
                                .items_center()
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, "SKILL.md").text_size(11.0).text_color(if s.show_skill_md { p.ink } else { p.faint }).whitespace_nowrap())
                        )
                )
                .child(kui::pro_view_transition(ui, key(base, "skill-md-vtx"), if s.show_skill_md { 1 } else { 0 }, what_body))
        );
    }

    if sk.needs.len > 0 {
        var needs_wrap = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
        for ni in 0..sk.needs.len {
            needs_wrap = needs_wrap.child(
                kui_ui::div(ui)
                    .px_pad(8.0)
                    .py_pad(3.0)
                    .rounded(8.0)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Shield, 12.0, p.muted))
                    .child(kui_ui::text_el(ui, sk.needs[ni]).text_size(12.5).text_color(p.text))
            );
        }
        needs_wrap = needs_wrap
            .child(kui_ui::div(ui).flex_1().min_w_0())
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "panel-permissions-link"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Permissions", "权限设置"))
                .tab_index(0)
                .h(24.0)
                .px_pad(6.0)
                .rounded(6.0)
                .hover_bg(p.chip)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(2.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Permissions", "权限设置")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.muted))
        );
        panel = panel.child(
            kui_ui::div(ui)
                .flex_col()
                .gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What it needs", "所需权限")).text_size(12.0).font_medium().text_color(p.muted))
                .child(needs_wrap)
        );
    }

    if sk.used_in.len > 0 {
        var used_col = kui_ui::div(ui).flex_col().gap(8.0);
        for ri in 0..sk.used_in.len {
            let rec = sk.used_in[ri];
            used_col = used_col.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(12.0)
                    .child(kui_ui::text_el(ui, rec.task).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text))
                    .child(kui_ui::text_el(ui, rec.at).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap())
            );
        }
        panel = panel.child(
            kui_ui::div(ui)
                .flex_col()
                .gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Ran lately", "最近调用")).text_size(12.0).font_medium().text_color(p.muted))
                .child(used_col)
        );
    }

    return panel, sk.name, sk.glyph.tab_icon(), true;
}

fn render_page(s: AgentSkillsScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32, skel_phase: f32, p: kui::ProPalette) -> kui_ui::El {
    s.measured_width = page_w;
    let compact = page_w <= 560.0;
    let body_w = min(720.0, page_w - (if compact { 24.0 } else { 32.0 }));
    let cols: i64 = if compact || body_w < 448.0 { 1 } else if body_w < 680.0 { 2 } else { 3 };

    let header = s.render_header(ui, base, page_w, compact, p);

    let body_el = if s.loading {
        render_loading_body(ui, cols, skel_phase, p)
    } else if s.empty || s.skills.len == 0 {
        render_empty_state(
            ui,
            kui::ProIcon.Sparkles,
            kui::tr(ui, "No skills yet", "暂无技能"),
            kui::tr(
                ui,
                "Add a skill from the catalog or describe how your team works so your agent can step in.",
                "从目录添加技能，或描述团队的工作方式，让智能体自动代劳。",
            ),
            true,
            key(base, "empty-new-skill"),
            kui::tr(ui, "New skill", "新建技能"),
            p,
        )
    } else {
        let raw_inst, raw_disc = filter_skills_catalog(s.skills, s.active_tab, s.search_editor.value);
        let show_inst = s.scope_tab == SkillScopeTab.All || s.scope_tab == SkillScopeTab.Installed;
        let show_disc = s.scope_tab == SkillScopeTab.All || s.scope_tab == SkillScopeTab.Discover;
        var inst_idx: i64[..24] = [];
        var disc_idx: i64[..24] = [];
        if show_inst { inst_idx = raw_inst; }
        if show_disc { disc_idx = raw_disc; }

        var grid_sections = kui_ui::div(ui).flex_col().gap(28.0);
        if inst_idx.len == 0 && disc_idx.len == 0 {
            grid_sections = grid_sections.child(
                render_empty_state(
                    ui,
                    kui::ProIcon.Search,
                    kui::tr(ui, "No matching skills", "未找到匹配的技能"),
                    kui::tr(
                        ui,
                        "Try another search phrase or switch back to All categories.",
                        "请改用其他搜索词，或切回全部分类。",
                    ),
                    true,
                    key(base, "reset-filters"),
                    kui::tr(ui, "Show all skills", "显示全部技能"),
                    p,
                )
            );
        } else {
            if inst_idx.len > 0 {
                grid_sections = grid_sections.child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(7.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Installed", "已安装")).text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, str(inst_idx.len)).text_size(12.0).text_color(p.faint))
                        )
                        .child(s.render_skill_grid(ui, base, inst_idx, cols, p))
                );
            }
            if disc_idx.len > 0 {
                grid_sections = grid_sections.child(
                    kui_ui::div(ui)
                        .flex_col()
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(7.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Discover", "发现更多")).text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, str(disc_idx.len)).text_size(12.0).text_color(p.faint))
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "Skills others use – add one and your agent can do it right away",
                                    "其他人正在使用的技能——添加后智能体即可立即掌握",
                                ),
                            )
                            .mt(2.0)
                            .mb(12.0)
                            .text_size(12.5)
                            .text_color(p.muted)
                        )
                        .child(s.render_skill_grid(ui, base, disc_idx, cols, p))
                );
            }
        }

        let grid_key = tab_code(s.active_tab) * 10 + scope_code(s.scope_tab);
        kui_ui::div(ui)
            .flex_col()
            .gap(28.0)
            .child(s.render_category_chips(ui, base, p))
            .child(kui::pro_view_transition(ui, key(base, "skills-grid-vtx"), grid_key, grid_sections))
    };

    var page = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(header)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .justify_center()
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .max_w(752.0)
                                .px_pad(if compact { 12.0 } else { 16.0 })
                                .pt(if compact { 12.0 } else { 20.0 })
                                .pb(if compact { 32.0 } else { 40.0 })
                                .child(body_el)
                        )
                )
        );

    let modal_el, has_modal = s.render_new_skill_modal(ui, base, p);
    if has_modal {
        page = page.child(modal_el);
    }
    page
}

fn render(s: AgentSkillsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let skel_phase: f32 = if reduced { 0.22 } else { max(0.0, (kui_ui::now_secs() - s.boot_at) as f32) * 0.75 };
    if s.loading && !reduced { ui.request_animation_frame(); }

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w, skel_phase, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = true;
    let was_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if was_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    var panel = kui_ui::div(ui);
    var eff_insp_w: f32 = 0.0;
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let insp_body, insp_title, insp_icon, has_insp = s.render_inspector_body(ui, base, skel_phase, p);
        if has_insp {
            panel = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body);
            eff_insp_w = insp_w;
        }
    }

    let inset: f32 = if side_w == 0.0 { 18.0 } else if eff_insp_w > 1.0 && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let page_w = max(1.0, ui.viewport_w - side_w - eff_insp_w - inset);
    let page = s.render_page(ui, base, page_w, skel_phase, p);

    let items: kui::ShellNavItem[10] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "会话"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "5" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory },
        kui::ShellNavItem { id: "skills", label: kui::tr(ui, "Skills", "技能"), icon: kui::ProIcon.Sparkles },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时计划"), icon: kui::ProIcon.Calendar },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "活动记录"), icon: kui::ProIcon.Activity },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量统计"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限策略"), icon: kui::ProIcon.Shield },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 5, count: 5 },
    ];

    let prev_nav = s.shell.active_nav;
    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, "Fieldwork", "Alex Morgan", "alex@fieldwork.co",
        items, groups, panel.idx, eff_insp_w,
    );
    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        let names: (const u8[:])[10] = [
            "Thread", "Inbox", "Tasks", "Memory", "Skills",
            "Schedules", "Activity", "Usage", "Permissions", "Settings",
        ];
        if nav >= 0 && nav < names.len {
            s.emit(AgentSkillsEventKind.Navigate, names[nav]);
        }
    }
    root
}

var previews: AgentSkillsScreen[24] = [AgentSkillsScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-skills:preview") {
        s = new("agent-skills");
    }
    s.render(ui)
}
