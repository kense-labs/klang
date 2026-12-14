// AgentSkills — Agent skills catalog & management screen with category/scope filters,
// installed/discover grids, 14-day run bar chart, SKILL.md toggle, and multi-step skill creator.
// Source-to-source pure-K port of KUI registry/src/components/agent_skills.rs.

namespace kui_agent_skills;

import std;
import kgpui;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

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

enum SkillCategory {
    Writing,
    Research,
    Engineering,
    Data,
    Documents,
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

struct RecentRun {
    task: const u8[:],
    at: const u8[:],
}

struct SkillMeta {
    id: const u8[:],
    name: const u8[:],
    desc: const u8[:],
    category: SkillCategory,
    glyph: SkillGlyph,
    tone: SkillTone,
    source_kind: i64, // 0=Built-in, 1=Yours, 2=Community
    source_author: const u8[:],
    version: const u8[:],
    weekly_uses: i64,
    installs: const u8[:],
    daily_runs: i64[14],
    trig_count: i64,
    triggers: (const u8[:])[3],
    step_count: i64,
    steps: (const u8[:])[4],
    need_count: i64,
    needs: (const u8[:])[2],
    run_count: i64,
    used_in: RecentRun[2],
}

struct State {
    id_str: const u8[:],
    selected_idx: i64 = 0, // 0 = Brand voice
    cat_tab: i64 = 0,      // 0=All, 1=Writing, 2=Research, 3=Engineering, 4=Data, 5=Documents
    scope_tab: i64 = 0,    // 0=All, 1=Installed, 2=Discover
    installed_mask: i64 = 511, // bits 0..8 installed initially
    enabled_mask: i64 = 507,   // bits 0..8 except bit 2 (meeting-notes) enabled initially
    show_skill_md: bool = false,
    modal_step: i64 = 0, // 0=closed, 1=ChooseWay, 2=Describe, 3=Upload, 4=Form
    draft_idea: i64 = 0, // 0=Support FAQ builder, 1=Contract clause check, 2=Payout reconciliation, 3=Customer changelog
    created_custom: bool = false,
    panel_open: bool = true,
    active_nav: i64 = 4, // Skills
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agent-skills") -> State {
    State { id_str: id }
}

fn empty_run() -> RecentRun { RecentRun { task: "", at: "" } }

fn default_skills() -> SkillMeta[15] {
    let er = empty_run();
    [
        // 0..8 Installed
        SkillMeta {
            id: "voice", name: "Brand voice", desc: "Writes in Fieldwork's tone – short, warm, no jargon",
            category: SkillCategory.Writing, glyph: SkillGlyph.Feather, tone: SkillTone.Pink,
            source_kind: 1, source_author: "", version: "v1.4", weekly_uses: 46, installs: "",
            daily_runs: [7, 3, 6, 7, 2, 2, 7, 3, 4, 6, 9, 9, 8, 5],
            trig_count: 3, triggers: ["Write this in our voice", "Draft an email to a client", "Make this sound like us"],
            step_count: 4, steps: ["Reads the brand guide in Drive", "Rewrites in short sentences, active voice", "Swaps jargon for plain words", "Checks British spelling"],
            need_count: 1, needs: ["Read files in Google Drive", ""],
            run_count: 2, used_in: [RecentRun { task: "Weekly update", at: "40 minutes ago" }, RecentRun { task: "Onboarding emails", at: "3 hours ago" }],
        },
        SkillMeta {
            id: "weekly-report", name: "Weekly report", desc: "Turns a week of work into a one-page update",
            category: SkillCategory.Writing, glyph: SkillGlyph.Report, tone: SkillTone.Orange,
            source_kind: 0, source_author: "", version: "v2.1", weekly_uses: 4, installs: "",
            daily_runs: [1, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 2, 1, 0],
            trig_count: 3, triggers: ["Write the Friday update", "Summarize what shipped this week", "Turn done tasks into a status memo"],
            step_count: 3, steps: ["Reads completed tasks, merged PRs and calendar milestones", "Groups highlights into Shipped, In progress and Risks", "Drafts a one-page memo in your workspace tone", ""],
            need_count: 2, needs: ["Read Linear issues", "Read Slack channels"],
            run_count: 2, used_in: [RecentRun { task: "Friday stakeholder memo", at: "2 days ago" }, RecentRun { task: "Product sync recap", at: "9 days ago" }],
        },
        SkillMeta {
            id: "meeting-notes", name: "Meeting notes", desc: "Notes and next steps from a call recording",
            category: SkillCategory.Documents, glyph: SkillGlyph.Mic, tone: SkillTone.Amber,
            source_kind: 0, source_author: "", version: "v1.8", weekly_uses: 0, installs: "",
            daily_runs: [2, 1, 3, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            trig_count: 2, triggers: ["Summarize this call recording", "Pull action items from today's meeting", ""],
            step_count: 3, steps: ["Transcribes speakers with timestamps", "Extracts decisions and owners", "Files notes into the project folder", ""],
            need_count: 2, needs: ["Read Google Calendar", "Write files in Google Drive"],
            run_count: 1, used_in: [RecentRun { task: "Northwind kickoff call", at: "8 days ago" }, er],
        },
        SkillMeta {
            id: "deep-research", name: "Deep research", desc: "Reads widely, checks sources, writes a cited brief",
            category: SkillCategory.Research, glyph: SkillGlyph.GlobeSearch, tone: SkillTone.Teal,
            source_kind: 0, source_author: "", version: "v3.0", weekly_uses: 12, installs: "",
            daily_runs: [2, 1, 3, 2, 1, 0, 1, 2, 1, 3, 2, 1, 2, 1],
            trig_count: 3, triggers: ["Research how competitors price seats", "Write a cited brief on EU AI rules", "Compare these three vendors"],
            step_count: 3, steps: ["Searches primary docs, filings and benchmarks", "Cross-checks claims across at least two sources", "Writes a structured brief with inline citations", ""],
            need_count: 2, needs: ["Browse public web", "Save briefs to Workspace"],
            run_count: 2, used_in: [RecentRun { task: "EU data residency brief", at: "Yesterday" }, RecentRun { task: "Pricing page teardown", at: "3 days ago" }],
        },
        SkillMeta {
            id: "competitor-watch", name: "Competitor watch", desc: "Spots price, product and campaign changes on rivals' sites",
            category: SkillCategory.Research, glyph: SkillGlyph.Search, tone: SkillTone.Blue,
            source_kind: 2, source_author: "@lena", version: "v1.2", weekly_uses: 6, installs: "",
            daily_runs: [1, 0, 1, 1, 0, 0, 1, 2, 0, 1, 1, 0, 1, 1],
            trig_count: 2, triggers: ["Check what changed on rival pricing pages", "Scan competitors since last Monday", ""],
            step_count: 3, steps: ["Captures pricing, changelog and hero copy snapshots", "Diffs against last week's baseline", "Highlights real product or price shifts, ignoring typos", ""],
            need_count: 1, needs: ["Browse public web", ""],
            run_count: 2, used_in: [RecentRun { task: "Competitor scan", at: "Yesterday" }, RecentRun { task: "Q4 positioning review", at: "6 days ago" }],
        },
        SkillMeta {
            id: "code-review", name: "Code review", desc: "Reviews a pull request for bugs, tests and naming",
            category: SkillCategory.Engineering, glyph: SkillGlyph.PullRequest, tone: SkillTone.Green,
            source_kind: 0, source_author: "", version: "v2.4", weekly_uses: 23, installs: "",
            daily_runs: [4, 3, 5, 2, 4, 0, 1, 5, 4, 3, 4, 5, 1, 1],
            trig_count: 3, triggers: ["Review PR #418", "Check this diff for edge cases", "Are tests missing here?"],
            step_count: 3, steps: ["Reads the PR diff and linked issue context", "Flags logic bugs, race conditions and missing tests", "Leaves concise inline comments on GitHub", ""],
            need_count: 1, needs: ["Read & comment on GitHub PRs", ""],
            run_count: 2, used_in: [RecentRun { task: "PR #418 · Webhook retry queue", at: "2 hours ago" }, RecentRun { task: "PR #415 · Billing currency rounding", at: "Yesterday" }],
        },
        SkillMeta {
            id: "release-notes", name: "Release notes", desc: "Writes release notes people outside engineering can read",
            category: SkillCategory.Engineering, glyph: SkillGlyph.Code, tone: SkillTone.Amber,
            source_kind: 1, source_author: "", version: "v1.1", weekly_uses: 2, installs: "",
            daily_runs: [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0],
            trig_count: 2, triggers: ["Draft release notes for v2.8", "Turn merged PRs since Tuesday into a changelog", ""],
            step_count: 3, steps: ["Groups merged PRs into New, Improved and Fixed", "Translates internal PR titles into customer outcomes", "Drops internal refactors and chore commits", ""],
            need_count: 1, needs: ["Read GitHub releases & PRs", ""],
            run_count: 1, used_in: [RecentRun { task: "Changelog v2.7.4", at: "4 days ago" }, er],
        },
        SkillMeta {
            id: "spreadsheet-analysis", name: "Spreadsheet analysis", desc: "Cleans a sheet, finds the trend and says it in a sentence",
            category: SkillCategory.Data, glyph: SkillGlyph.Filter, tone: SkillTone.Teal,
            source_kind: 0, source_author: "", version: "v2.0", weekly_uses: 9, installs: "",
            daily_runs: [1, 2, 0, 1, 2, 0, 0, 2, 1, 2, 1, 2, 0, 1],
            trig_count: 2, triggers: ["Clean up this CSV and find the trend", "Why did churn dip in October?", ""],
            step_count: 3, steps: ["Normalizes dates, currencies and blank rows", "Computes period-over-period deltas and outliers", "Writes a plain-English headline above the table", ""],
            need_count: 1, needs: ["Read & edit Google Sheets", ""],
            run_count: 2, used_in: [RecentRun { task: "Northwind numbers", at: "Today 07:45" }, RecentRun { task: "Q3 cohort retention", at: "5 days ago" }],
        },
        SkillMeta {
            id: "chart-maker", name: "Chart maker", desc: "Picks the right chart for the numbers and draws it",
            category: SkillCategory.Data, glyph: SkillGlyph.Chart, tone: SkillTone.Purple,
            source_kind: 2, source_author: "@mika", version: "v1.5", weekly_uses: 14, installs: "",
            daily_runs: [2, 1, 2, 3, 1, 0, 1, 2, 3, 2, 2, 3, 1, 1],
            trig_count: 2, triggers: ["Plot monthly revenue vs target", "Turn this table into a clean chart", ""],
            step_count: 3, steps: ["Chooses line, bar or stacked breakdown from the series shape", "Labels axes, units and key callouts", "Exports crisp SVG for docs or slides", ""],
            need_count: 1, needs: ["Read workspace sheets", ""],
            run_count: 2, used_in: [RecentRun { task: "Board deck revenue chart", at: "Yesterday" }, RecentRun { task: "Weekly usage digest", at: "4 days ago" }],
        },
        // 9..14 Discover
        SkillMeta {
            id: "pdf-forms", name: "PDF forms", desc: "Reads and fills in PDF forms from your documents",
            category: SkillCategory.Documents, glyph: SkillGlyph.Pdf, tone: SkillTone.Orange,
            source_kind: 2, source_author: "@sam", version: "v1.3", weekly_uses: 0, installs: "8.4K use it",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            trig_count: 2, triggers: ["Fill out this vendor onboarding PDF", "Extract fields from signed W-8BEN", ""],
            step_count: 3, steps: ["Detects fillable fields and checkboxes in the PDF", "Matches values from company profile and Drive docs", "Flags any missing signature or tax field before saving", ""],
            need_count: 1, needs: ["Read & write files in Google Drive", ""],
            run_count: 0, used_in: [er, er],
        },
        SkillMeta {
            id: "translate-localize", name: "Translate & localize", desc: "Translates and adapts copy for each market",
            category: SkillCategory.Writing, glyph: SkillGlyph.Translate, tone: SkillTone.Teal,
            source_kind: 0, source_author: "", version: "v1.9", weekly_uses: 0, installs: "12.9K use it",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            trig_count: 2, triggers: ["Localize this landing page for DACH and Japan", "Translate release notes keeping product terms", ""],
            step_count: 3, steps: ["Loads glossary terms that must stay untranslated", "Adapts idioms, currency and date formats per locale", "Flags strings that expand past UI button limits", ""],
            need_count: 1, needs: ["Read brand glossary in Drive", ""],
            run_count: 0, used_in: [er, er],
        },
        SkillMeta {
            id: "slide-deck", name: "Slide deck", desc: "Turns a brief into a short, clean deck",
            category: SkillCategory.Documents, glyph: SkillGlyph.Slides, tone: SkillTone.Purple,
            source_kind: 0, source_author: "", version: "v1.6", weekly_uses: 0, installs: "10.3K use it",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            trig_count: 2, triggers: ["Turn this memo into an 8-slide deck", "Make a customer review presentation", ""],
            step_count: 3, steps: ["Outlines one clear headline per slide", "Pairs claims with charts or concise 3-bullet evidence", "Exports clean slides in workspace typography", ""],
            need_count: 1, needs: ["Create presentations in Google Drive", ""],
            run_count: 0, used_in: [er, er],
        },
        SkillMeta {
            id: "invoice-extraction", name: "Invoice extraction", desc: "Pulls amounts, dates and vendors out of invoices",
            category: SkillCategory.Data, glyph: SkillGlyph.Receipt, tone: SkillTone.Amber,
            source_kind: 2, source_author: "@jo", version: "v1.4", weekly_uses: 0, installs: "3.4K use it",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            trig_count: 2, triggers: ["Extract line items from October PDF invoices", "Log this receipt to the finance sheet", ""],
            step_count: 3, steps: ["Reads vendor, invoice number, tax and due date", "Checks totals against line-item sums", "Appends a verified row to the finance ledger", ""],
            need_count: 2, needs: ["Read Gmail attachments", "Edit finance sheet"],
            run_count: 0, used_in: [er, er],
        },
        SkillMeta {
            id: "interview-synthesis", name: "Interview synthesis", desc: "Finds the patterns across customer interviews",
            category: SkillCategory.Research, glyph: SkillGlyph.Users, tone: SkillTone.Pink,
            source_kind: 2, source_author: "@nora", version: "v1.2", weekly_uses: 0, installs: "2K use it",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            trig_count: 2, triggers: ["What themes came up across these 6 user calls?", "Group onboarding friction quotes by topic", ""],
            step_count: 3, steps: ["Tags recurring pains, workflows and feature requests", "Links every theme to verbatim customer quotes", "Ranks opportunities by frequency and urgency", ""],
            need_count: 1, needs: ["Read call transcripts in Drive", ""],
            run_count: 0, used_in: [er, er],
        },
        SkillMeta {
            id: "notes-to-tasks", name: "Notes to tasks", desc: "Turns any notes into tasks with owners and dates",
            category: SkillCategory.Documents, glyph: SkillGlyph.Notes, tone: SkillTone.Blue,
            source_kind: 0, source_author: "", version: "v1.7", weekly_uses: 0, installs: "7.6K use it",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            trig_count: 2, triggers: ["Turn these workshop notes into Linear tasks", "Pull follow-ups with owners from my scratchpad", ""],
            step_count: 3, steps: ["Finds commitments, owners and target dates", "Deduplicates against open Linear issues", "Creates draft tasks ready for one-click confirm", ""],
            need_count: 1, needs: ["Create issues in Linear", ""],
            run_count: 0, used_in: [er, er],
        },
    ]
}

fn custom_skill_meta(idea: i64) -> SkillMeta {
    let er = empty_run();
    if idea == 1 {
        return SkillMeta {
            id: "custom-16", name: "Contract clause check", desc: "Flags non-standard liability, renewal and IP clauses before legal sign-off",
            category: SkillCategory.Documents, glyph: SkillGlyph.Sparkles, tone: SkillTone.Blue,
            source_kind: 1, source_author: "", version: "v1.0", weekly_uses: 1, installs: "",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
            trig_count: 2, triggers: ["Check this MSA for non-standard clauses", "Review vendor DPA before signing", ""],
            step_count: 2, steps: ["Compares liability cap and auto-renewal terms against playbook", "Quotes risky paragraphs with plain-language redlines", "", ""],
            need_count: 1, needs: ["Workspace files", ""], run_count: 0, used_in: [er, er],
        };
    }
    if idea == 2 {
        return SkillMeta {
            id: "custom-16", name: "Payout reconciliation", desc: "Reconciles daily Stripe payouts, fees and refunds into the finance sheet",
            category: SkillCategory.Data, glyph: SkillGlyph.Sparkles, tone: SkillTone.Blue,
            source_kind: 1, source_author: "", version: "v1.0", weekly_uses: 1, installs: "",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
            trig_count: 2, triggers: ["Summarize today's Stripe payout", "Why was net payout lower than gross?", ""],
            step_count: 2, steps: ["Groups charges, refunds and processing fees by currency", "Flags disputed charges and updates ledger totals", "", ""],
            need_count: 1, needs: ["Workspace files", ""], run_count: 0, used_in: [er, er],
        };
    }
    if idea == 3 {
        return SkillMeta {
            id: "custom-16", name: "Customer changelog", desc: "Turns closed customer requests into personal follow-up notes",
            category: SkillCategory.Writing, glyph: SkillGlyph.Sparkles, tone: SkillTone.Blue,
            source_kind: 1, source_author: "", version: "v1.0", weekly_uses: 1, installs: "",
            daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
            trig_count: 2, triggers: ["Draft customer follow-ups for v2.9", "Who asked for dark-mode exports?", ""],
            step_count: 3, steps: ["Matches shipped Linear issues to linked customer threads", "Drafts a short personal note per account", "Leaves drafts in Inbox for review", ""],
            need_count: 1, needs: ["Workspace files", ""], run_count: 0, used_in: [er, er],
        };
    }
    SkillMeta {
        id: "custom-16", name: "Support FAQ builder", desc: "Turns resolved support threads into clear, searchable help articles",
        category: SkillCategory.Writing, glyph: SkillGlyph.Sparkles, tone: SkillTone.Blue,
        source_kind: 1, source_author: "", version: "v1.0", weekly_uses: 1, installs: "",
        daily_runs: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
        trig_count: 2, triggers: ["Turn this ticket thread into an FAQ entry", "Draft a help doc from recent questions", ""],
        step_count: 2, steps: ["Strips customer-specific names and private tokens", "Writes a step-by-step answer in Fieldwork's brand voice", "", ""],
        need_count: 1, needs: ["Workspace files", ""], run_count: 0, used_in: [er, er],
    }
}

fn cat_idx_of(c: SkillCategory) -> i64 {
    match c { Writing => 1, Research => 2, Engineering => 3, Data => 4, Documents => 5 }
}

fn cat_name_en(c: SkillCategory) -> const u8[:] {
    match c { Writing => "Writing", Research => "Research", Engineering => "Engineering", Data => "Data", Documents => "Documents" }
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

fn source_label(ui: kui_ui::Ui&, s: SkillMeta) -> const u8[:] {
    if s.source_kind == 0 { return kui::tr(ui, "Built-in", "内置"); }
    if s.source_kind == 1 { return kui::tr(ui, "Yours", "自建"); }
    s.source_author
}

fn render_card(
    st: State&,
    ui: kui_ui::Ui&,
    s: SkillMeta,
    idx: i64,
    is_inst: bool,
    is_en: bool,
    is_sel: bool,
    p: kui::ProPalette,
    base: u64,
) -> kui_ui::El {
    let is_off = is_inst && !is_en;
    let tc = tone_resolve(s.tone, p);

    let mark = kui_ui::div(ui).size(20.0).flex_none().rounded(5.0)
        .bg(if is_off { p.chip } else { tc.opacity(0.14) })
        .flex_row().items_center().justify_center()
        .child(render_glyph(ui, s.glyph, 12.0, if is_off { p.faint } else { tc }));

    let cid = kui_ui::eid_index(base, 100 + idx);
    if ui.was_clicked(cid) {
        st.selected_idx = idx;
        st.panel_open = true;
        st.show_skill_md = false;
    }

    var foot = kui_ui::div(ui).mt(3.0).flex_row().items_center().justify_between().gap(6.0)
        .child(
            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.chip)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, source_label(ui, s)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        );
    if !is_inst && s.installs.len > 0 {
        foot = foot.child(kui_ui::text_el(ui, s.installs).text_size(11.0).text_color(p.faint).whitespace_nowrap());
    }

    let corner = if is_inst {
        var en_val = is_en;
        let sw, chg = kui::pro_switch(ui, str(st.id_str, "-sw-", idx), en_val, s.name);
        if chg { st.enabled_mask = st.enabled_mask ^ (1 << idx); }
        sw
    } else {
        let iid = kui_ui::eid_index(base, 140 + idx);
        if ui.was_clicked(iid) {
            st.installed_mask = st.installed_mask | (1 << idx);
            st.enabled_mask = st.enabled_mask | (1 << idx);
            st.selected_idx = idx;
        }
        kui_ui::div(ui).id_u64(iid).role(kgpui::Role.Button).tab_index(0)
            .size(24.0).rounded(6.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer().flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.5, p.muted))
    };

    kui_ui::div(ui)
        .flex_1().min_w_0().px_pad(12.0).py_pad(10.0).rounded(10.0)
        .bg(p.card).border_1().border_color(if is_sel { p.line_strong } else { p.line }).hover_bg(p.hover)
        .flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                .child(
                    kui_ui::div(ui).id_u64(cid).role(kgpui::Role.Button).tab_index(0).selected(is_sel)
                        .flex_1().min_w_0().flex_row().items_center().gap(7.0).cursor_pointer()
                        .child(mark)
                        .child(kui_ui::text_el(ui, s.name).text_size(12.5).font_medium().text_color(if is_off { p.faint } else { p.ink }).flex_1().min_w_0().truncate())
                )
                .child(corner)
        )
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 170 + idx)).role(kgpui::Role.Button).tab_index(-1).cursor_pointer()
                .flex_col().gap(5.0)
                .child(kui_ui::div(ui).h(34.0).overflow_hidden().child(kui_ui::text_el(ui, s.desc).text_size(12.0).line_height(17.0).text_color(if is_off { p.faint } else { p.muted })))
                .child(foot)
        )
}

fn render_skill_grid(
    st: State&,
    ui: kui_ui::Ui&,
    skills: SkillMeta[15],
    custom: SkillMeta,
    idxs: i64[16],
    cnt: i64,
    cols: i64,
    show_insp: bool,
    p: kui::ProPalette,
    base: u64,
) -> kui_ui::El {
    var grid = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    var pos: i64 = 0;
    while pos < cnt {
        var row = kui_ui::div(ui).w_full().flex_row().gap(8.0);
        for c in 0..cols {
            if pos + c < cnt {
                let idx = idxs[pos + c];
                let s = if idx < 15 { skills[idx] } else { custom };
                let is_inst = ((st.installed_mask >> idx) & 1) != 0;
                let is_en = ((st.enabled_mask >> idx) & 1) != 0;
                let is_sel = st.selected_idx == idx && show_insp;
                if ui.was_clicked(kui_ui::eid_index(base, 170 + idx)) {
                    st.selected_idx = idx;
                    st.panel_open = true;
                    st.show_skill_md = false;
                }
                row = row.child(render_card(st, ui, s, idx, is_inst, is_en, is_sel, p, base));
            } else {
                row = row.child(kui_ui::div(ui).flex_1().min_w_0());
            }
        }
        grid = grid.child(row);
        pos += cols;
    }
    grid
}

fn render_runs_chart(ui: kui_ui::Ui&, s: SkillMeta, enabled: bool, p: kui::ProPalette) -> kui_ui::El {
    let tc = tone_resolve(s.tone, p);
    var max_v: i64 = 6;
    for di in 0..14 {
        if s.daily_runs[di] > max_v { max_v = s.daily_runs[di]; }
    }
    let top_tick: i64 = if max_v <= 6 { 6 } else if max_v <= 10 { 10 } else { ((max_v + 3) / 4) * 4 };
    let mid_tick = top_tick / 2;
    let plot_h: f32 = 66.0;

    var bars = kui_ui::div(ui).flex_1().min_w_0().h(plot_h).px_pad(4.0).border_b_1().border_color(p.line)
        .flex_row().items_end().justify_between().gap(3.0);
    for di in 0..14 {
        let v = s.daily_runs[di];
        let bh: f32 = if !enabled || v <= 0 { 2.0 } else { max(4.0, (v as f32) / top_tick * plot_h) };
        let bcol = if !enabled { p.ink.opacity(0.12) } else if di >= 7 { tc.opacity(0.76) } else { tc.opacity(0.24) };
        bars = bars.child(kui_ui::div(ui).flex_1().h(bh).rounded_tl(3.0).rounded_tr(3.0).rounded_bl(1.0).rounded_br(1.0).bg(bcol));
    }

    let right_lbl: u8[>..] = if !enabled {
        str(kui::tr(ui, "Off", "已关闭"))
    } else {
        str(s.weekly_uses, "× ", kui::tr(ui, "this week", "本周"))
    };

    kui_ui::div(ui).flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Runs", "运行频次")).text_size(11.5).font_medium().text_color(p.muted))
                .child(kui_ui::text_el(ui, right_lbl).text_size(11.5).text_color(p.faint))
        )
        .child(
            kui_ui::div(ui).flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui).h(plot_h).w(16.0).flex_none().flex_col().justify_between().items_end()
                                .child(kui_ui::text_el(ui, str(top_tick)).text_size(10.5).text_color(p.faint))
                                .child(kui_ui::text_el(ui, str(mid_tick)).text_size(10.5).text_color(p.faint))
                                .child(kui_ui::text_el(ui, "0").text_size(10.5).text_color(p.faint))
                        )
                        .child(bars)
                )
                .child(
                    kui_ui::div(ui).pl(24.0).flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "2 weeks ago", "两周前")).text_size(10.5).text_color(p.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).text_size(10.5).text_color(p.faint))
                )
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let skills = default_skills();
    let custom = custom_skill_meta(st.draft_idea);
    let total_skills: i64 = if st.created_custom { 16 } else { 15 };

    let side_w: f32 = if st.sidebar_open && ui.viewport_w >= 680.0 { 220.0 } else { 0.0 };
    let avail_w = max(380.0, ui.viewport_w - side_w);
    let show_insp = st.panel_open && avail_w >= 540.0;
    let insp_w: f32 = if avail_w >= 860.0 { 332.0 } else { 286.0 };
    let left_w = if show_insp { avail_w - insp_w } else { avail_w };
    let cols: i64 = if left_w < 430.0 { 1 } else if left_w < 680.0 { 2 } else { 3 };

    // ── Header ──
    let new_btn, new_hit = kui::pro_btn_icon(ui, str(st.id_str, "-new-sk"), kui::ProIcon.Plus, kui::tr(ui, "New skill", "新建技能"), kui::ProBtnStyle.Secondary, 27.0);
    if new_hit { st.modal_step = 1; }

    let head = kui_ui::div(ui)
        .h(46.0).w_full().flex_none().pl(20.0).pr(14.0).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(10.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Skills", "技能")).text_size(13.0).font_medium().text_color(p.ink))
        .child(new_btn);

    // ── Category chips + Scope tabs ──
    let cat_lbls: (const u8[:])[6] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Writing", "写作"),
        kui::tr(ui, "Research", "研究"),
        kui::tr(ui, "Engineering", "工程"),
        kui::tr(ui, "Data", "数据"),
        kui::tr(ui, "Documents", "文档"),
    ];
    var cat_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(3.0);
    for ci in 0..6 {
        let cid = kui_ui::eid_index(base, 20 + ci);
        let sel = st.cat_tab == ci;
        if ui.was_clicked(cid) { st.cat_tab = ci; }
        cat_row = cat_row.child(
            kui_ui::div(ui).id_u64(cid).role(kgpui::Role.Tab).tab_index(0).selected(sel)
                .h(26.0).px_pad(8.0).rounded(6.0).cursor_pointer().flex_none()
                .bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, cat_lbls[ci]).text_size(12.5).text_color(if sel { p.ink } else { p.muted }).when(sel) { it.font_medium() }.whitespace_nowrap())
        );
    }

    let scope_lbls: (const u8[:])[3] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Installed", "已安装"),
        kui::tr(ui, "Discover", "发现"),
    ];
    var scope_row = kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0).flex_none();
    for si in 0..3 {
        let sid = kui_ui::eid_index(base, 30 + si);
        let sel = st.scope_tab == si;
        if ui.was_clicked(sid) { st.scope_tab = si; }
        scope_row = scope_row.child(
            kui_ui::div(ui).id_u64(sid).role(kgpui::Role.Tab).tab_index(0).selected(sel)
                .h(23.0).px_pad(8.0).rounded(6.0).cursor_pointer().flex_none()
                .bg(if sel { p.card } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, scope_lbls[si]).text_size(11.5).text_color(if sel { p.ink } else { p.muted }).when(sel) { it.font_medium() }.whitespace_nowrap())
        );
    }

    let filter_bar = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(cat_row)
        .child(scope_row);

    // Filter installed & discover buckets
    var inst_idxs: i64[16] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    var inst_cnt: i64 = 0;
    var disc_idxs: i64[16] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    var disc_cnt: i64 = 0;

    // Put custom skill first if created
    if st.created_custom {
        let c_cat = cat_idx_of(custom.category);
        if st.cat_tab == 0 || st.cat_tab == c_cat {
            if ((st.installed_mask >> 15) & 1) != 0 {
                inst_idxs[inst_cnt] = 15;
                inst_cnt += 1;
            }
        }
    }
    for i in 0..15 {
        let s = skills[i];
        if st.cat_tab > 0 && cat_idx_of(s.category) != st.cat_tab { continue; }
        if ((st.installed_mask >> i) & 1) != 0 {
            inst_idxs[inst_cnt] = i;
            inst_cnt += 1;
        } else {
            disc_idxs[disc_cnt] = i;
            disc_cnt += 1;
        }
    }

    var sections = kui_ui::div(ui).flex_col().gap(22.0).child(filter_bar);
    let show_inst = st.scope_tab == 0 || st.scope_tab == 1;
    let show_disc = st.scope_tab == 0 || st.scope_tab == 2;

    if show_inst && inst_cnt > 0 {
        sections = sections.child(
            kui_ui::div(ui).flex_col().gap(9.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Installed", "已安装")).text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str(inst_cnt)).text_size(11.5).text_color(p.faint))
                )
                .child(render_skill_grid(st, ui, skills, custom, inst_idxs, inst_cnt, cols, show_insp, p, base))
        );
    }
    if show_disc && disc_cnt > 0 {
        sections = sections.child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Discover", "发现更多")).text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str(disc_cnt)).text_size(11.5).text_color(p.faint))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "Skills others use – add one and your agent can do it right away", "其他人正在使用的技能——添加后智能体即可立即掌握")).text_size(12.0).text_color(p.muted).mb(4.0))
                .child(render_skill_grid(st, ui, skills, custom, disc_idxs, disc_cnt, cols, show_insp, p, base))
        );
    }

    var left_col = kui_ui::div(ui)
        .relative().flex_1().min_w_0().h_full().bg(p.panel).flex_col().overflow_hidden()
        .child(head)
        .child(
            kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll()
                .child(kui_ui::div(ui).w_full().max_w(752.0).px_pad(16.0).pt(16.0).pb(32.0).child(sections))
        );

    // ── Multi-step New Skill Modal ──
    if st.modal_step > 0 {
        let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.032) };
        let m_close, m_close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-m-cls"), kui::ProIcon.Close, kui::tr(ui, "Close", "关闭"), 26.0, false);
        if m_close_hit { st.modal_step = 0; }
        let m_back, m_back_hit = kui::pro_icon_btn(ui, str(st.id_str, "-m-bck"), kui::ProIcon.ChevronLeft, kui::tr(ui, "Back", "返回"), 26.0, false);
        if m_back_hit { st.modal_step = 1; }

        let m_title = if st.modal_step == 1 { kui::tr(ui, "New skill", "新建技能") }
            else if st.modal_step == 2 { kui::tr(ui, "Describe it", "自然语言描述") }
            else if st.modal_step == 3 { kui::tr(ui, "Upload a file", "上传文件") }
            else { kui::tr(ui, "Write skill", "编辑技能") };
        let m_sub = if st.modal_step == 1 { kui::tr(ui, "Teach your agent a repeatable workflow", "为智能体添加可复用的工作流技能") }
            else if st.modal_step == 2 { kui::tr(ui, "Tell the agent what to do – it drafts triggers and steps", "说明希望完成的事项——智能体会自动起草触发词与步骤") }
            else if st.modal_step == 3 { kui::tr(ui, "Import an existing SKILL.md file", "导入现有的 SKILL.md 技能说明文件") }
            else { kui::tr(ui, "Name, category and instructions saved as SKILL.md", "填写名称、分类与说明（以 SKILL.md 结构保存）") };

        var mhead = kui_ui::div(ui).pt(14.0).pb(8.0).px_pad(16.0).flex_row().items_start().gap(8.0);
        if st.modal_step > 1 { mhead = mhead.child(m_back); }
        mhead = mhead
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, m_title).text_size(14.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, m_sub).text_size(12.0).text_color(p.muted))
            )
            .child(m_close);

        var mbody = kui_ui::div(ui).flex_col();
        if st.modal_step == 1 {
            let way_titles: (const u8[:])[4] = [
                kui::tr(ui, "Describe it", "描述生成"),
                kui::tr(ui, "Write it yourself", "手动编写"),
                kui::tr(ui, "Upload a file", "上传 SKILL.md"),
                kui::tr(ui, "Browse skills", "浏览技能库"),
            ];
            let way_subs: (const u8[:])[4] = [
                kui::tr(ui, "Tell the agent how you work – it drafts triggers and steps", "向智能体描述你的做法，自动生成触发语句与执行步骤"),
                kui::tr(ui, "Fill in the name, category and workflow instructions", "自行填写技能名称、分类与工作流步骤"),
                kui::tr(ui, "Read triggers and steps from a SKILL.md file", "从 SKILL.md 文件读取触发词与步骤"),
                kui::tr(ui, "Add ready-to-use community and built-in skills from Discover", "从下方发现区直接添加社区与内置技能"),
            ];
            let way_ics: kui::ProIcon[4] = [kui::ProIcon.Sparkles, kui::ProIcon.Code, kui::ProIcon.Upload, kui::ProIcon.Search];
            var wlist = kui_ui::div(ui).px_pad(12.0).pt(6.0).pb(14.0).flex_col().gap(4.0);
            for wi in 0..4 {
                let wid = kui_ui::eid_index(base, 400 + wi);
                if ui.was_clicked(wid) {
                    if wi == 0 { st.modal_step = 2; }
                    else if wi == 1 { st.modal_step = 4; }
                    else if wi == 2 { st.modal_step = 3; }
                    else { st.modal_step = 0; st.cat_tab = 0; st.scope_tab = 2; }
                }
                wlist = wlist.child(
                    kui_ui::div(ui).id_u64(wid).role(kgpui::Role.Button).tab_index(0)
                        .p(9.0).rounded(9.0).hover_bg(well_bg).cursor_pointer()
                        .flex_row().items_center().gap(10.0)
                        .child(
                            kui_ui::div(ui).size(34.0).flex_none().rounded(8.0).bg(p.card).border_1().border_color(p.line_strong)
                                .flex_row().items_center().justify_center().child(kui::pro_icon(ui, way_ics[wi], 15.0, p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                                .child(kui_ui::text_el(ui, way_titles[wi]).text_size(12.5).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, way_subs[wi]).text_size(11.5).text_color(p.muted).truncate())
                        )
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.5, p.faint))
                );
            }
            mbody = mbody.child(wlist);
        } else if st.modal_step == 2 {
            let ideas: (const u8[:])[3] = [
                "Turn resolved support threads into FAQ articles",
                "Check vendor contracts for non-standard clauses",
                "Reconcile daily Stripe payouts into the ledger",
            ];
            var irow = kui_ui::div(ui).flex_row().flex_wrap().gap(5.0);
            for ii in 0..3 {
                let iid = kui_ui::eid_index(base, 410 + ii);
                let act = st.draft_idea == ii;
                if ui.was_clicked(iid) { st.draft_idea = ii; }
                irow = irow.child(
                    kui_ui::div(ui).id_u64(iid).role(kgpui::Role.Button).tab_index(0)
                        .px_pad(9.0).py_pad(4.0).rounded(7.0).border_1().border_color(if act { p.blue } else { p.line_strong })
                        .bg(if act { p.accent_soft } else { kgpui::transparent_black() }).hover_bg(well_bg).cursor_pointer()
                        .child(kui_ui::text_el(ui, ideas[ii]).text_size(11.5).text_color(if act { p.ink } else { p.text }))
                );
            }
            let d_cancel, d_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-dc"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
            if d_cancel_hit { st.modal_step = 0; }
            let d_draft, d_draft_hit = kui::pro_btn_icon(ui, str(st.id_str, "-dd"), kui::ProIcon.Sparkles, kui::tr(ui, "Draft skill", "生成草稿"), kui::ProBtnStyle.Primary, 28.0);
            if d_draft_hit { st.modal_step = 4; }
            let cur_i = if st.draft_idea < 3 { st.draft_idea } else { 0 };
            mbody = mbody
                .child(
                    kui_ui::div(ui).px_pad(16.0).py_pad(12.0).flex_col().gap(10.0)
                        .child(kui_ui::div(ui).min_h(56.0).p(10.0).rounded(8.0).bg(well_bg).border_1().border_color(p.line).child(kui_ui::text_el(ui, ideas[cur_i]).text_size(12.5).text_color(p.ink)))
                        .child(irow)
                )
                .child(kui_ui::div(ui).px_pad(16.0).py_pad(10.0).border_t_1().border_color(p.line).flex_row().justify_end().gap(8.0).child(d_cancel).child(d_draft));
        } else if st.modal_step == 3 {
            let up_id = kui_ui::eid_index(base, 420);
            if ui.was_clicked(up_id) {
                st.draft_idea = 3;
                st.modal_step = 4;
            }
            mbody = mbody.child(
                kui_ui::div(ui).px_pad(16.0).pt(8.0).pb(16.0)
                    .child(
                        kui_ui::div(ui).id_u64(up_id).role(kgpui::Role.Button).tab_index(0)
                            .py_pad(24.0).px_pad(14.0).rounded(10.0).bg(well_bg).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                            .flex_col().items_center().gap(6.0)
                            .child(kui_ui::div(ui).size(36.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Upload, 16.0, p.ink)))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Import sample SKILL.md", "导入示例 SKILL.md")).text_size(12.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "Customer changelog · YAML frontmatter + steps").text_size(11.5).text_color(p.muted))
                    )
            );
        } else {
            let preview = custom_skill_meta(st.draft_idea);
            let f_cancel, f_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-fc"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
            if f_cancel_hit { st.modal_step = 0; }
            let f_add, f_add_hit = kui::pro_btn(ui, str(st.id_str, "-fa"), kui::tr(ui, "Add skill", "添加技能"), kui::ProBtnStyle.Primary, 28.0);
            if f_add_hit {
                st.created_custom = true;
                st.installed_mask = st.installed_mask | (1 << 15);
                st.enabled_mask = st.enabled_mask | (1 << 15);
                st.selected_idx = 15;
                st.modal_step = 0;
                st.panel_open = true;
            }
            mbody = mbody
                .child(
                    kui_ui::div(ui).px_pad(16.0).py_pad(12.0).flex_col().gap(10.0)
                        .child(
                            kui_ui::div(ui).flex_col().gap(4.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "名称")).text_size(11.5).font_medium().text_color(p.muted))
                                .child(kui_ui::div(ui).h(32.0).px_pad(10.0).rounded(7.0).bg(well_bg).border_1().border_color(p.line).flex_row().items_center().child(kui_ui::text_el(ui, preview.name).text_size(12.5).text_color(p.ink)))
                        )
                        .child(
                            kui_ui::div(ui).flex_col().gap(4.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "What it does", "说明")).text_size(11.5).font_medium().text_color(p.muted))
                                .child(kui_ui::div(ui).p(10.0).rounded(7.0).bg(well_bg).border_1().border_color(p.line).child(kui_ui::text_el(ui, preview.desc).text_size(12.0).line_height(17.5).text_color(p.text)))
                        )
                )
                .child(kui_ui::div(ui).px_pad(16.0).py_pad(10.0).border_t_1().border_color(p.line).flex_row().justify_end().gap(8.0).child(f_cancel).child(f_add));
        }

        left_col = left_col.child(
            kui_ui::div(ui).absolute().inset_0().p(16.0)
                .bg(kgpui::hsla(0.0, 0.0, 0.0, if p.dark { 0.46 } else { 0.18 }))
                .flex_row().items_center().justify_center()
                .child(kui_ui::div(ui).w_full().max_w(440.0).rounded(14.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().overflow_hidden().flex_col().child(mhead).child(mbody))
        );
    }

    var split = kui_ui::div(ui).size_full().flex_row().overflow_hidden().child(left_col);

    // ── Right-Hand Skill Inspector ──
    if show_insp {
        let sel_i = if st.selected_idx >= total_skills { 0 } else { st.selected_idx };
        let s = if sel_i < 15 { skills[sel_i] } else { custom };
        let is_inst = ((st.installed_mask >> sel_i) & 1) != 0;
        let is_en = ((st.enabled_mask >> sel_i) & 1) != 0;
        let tc = tone_resolve(s.tone, p);
        let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.038) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.032) };

        let close_btn, close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-insp-close"), kui::ProIcon.Close, kui::tr(ui, "Close", "关闭"), 26.0, false);
        if close_hit { st.panel_open = false; }

        let insp_head = kui_ui::div(ui)
            .h(46.0).px_pad(14.0).flex_none().border_b_1().border_color(p.line)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0).min_w_0()
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 13.5, p.muted))
                    .child(kui_ui::text_el(ui, s.name).text_size(12.5).font_medium().text_color(p.ink).truncate())
            )
            .child(close_btn);

        // Action bar
        var act_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(7.0);
        if is_inst {
            let tid = kui_ui::eid_index(base, 250);
            if ui.was_clicked(tid) { st.enabled_mask = st.enabled_mask ^ (1 << sel_i); }
            act_row = act_row.child(
                kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Button).tab_index(0)
                    .h(27.0).px_pad(10.0).rounded(6.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(6.0)
                    .child(kui_ui::div(ui).size(7.0).rounded_full().bg(if is_en { p.blue } else { p.faint }))
                    .child(kui_ui::text_el(ui, if is_en { kui::tr(ui, "Turn off", "关闭") } else { kui::tr(ui, "Turn on", "开启") }).text_size(12.5).font_medium().text_color(p.ink))
            );
            if s.source_kind != 0 {
                let rmid = kui_ui::eid_index(base, 251);
                if ui.was_clicked(rmid) {
                    st.installed_mask = st.installed_mask & (~(1 << sel_i));
                    st.enabled_mask = st.enabled_mask & (~(1 << sel_i));
                }
                act_row = act_row.child(
                    kui_ui::div(ui).id_u64(rmid).role(kgpui::Role.Button).tab_index(0)
                        .h(27.0).px_pad(9.0).rounded(6.0).hover_bg(p.chip).cursor_pointer()
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Trash, 13.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Remove", "移除")).text_size(12.5).font_medium().text_color(p.text))
                );
            }
        } else {
            let inst_btn, inst_hit = kui::pro_btn_icon(ui, str(st.id_str, "-p-inst"), kui::ProIcon.Plus, kui::tr(ui, "Install", "安装"), kui::ProBtnStyle.Secondary, 27.0);
            if inst_hit {
                st.installed_mask = st.installed_mask | (1 << sel_i);
                st.enabled_mask = st.enabled_mask | (1 << sel_i);
            }
            act_row = act_row.child(inst_btn);
            if s.installs.len > 0 {
                act_row = act_row.child(kui_ui::text_el(ui, s.installs).text_size(11.5).text_color(p.faint));
            }
        }

        var insp_body = kui_ui::div(ui).p(14.0).pb(26.0).flex_col().gap(18.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(11.0)
                    .child(
                        kui_ui::div(ui).size(38.0).flex_none().rounded(8.0)
                            .bg(if is_inst && !is_en { p.chip } else { tc.opacity(0.14) })
                            .flex_row().items_center().justify_center()
                            .child(render_glyph(ui, s.glyph, 20.0, if is_inst && !is_en { p.faint } else { tc }))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, s.name).text_size(14.5).font_medium().text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, str(source_label(ui, s), " · ", s.version)).text_size(11.5).text_color(p.muted).truncate())
                    )
            )
            .child(kui_ui::text_el(ui, s.desc).text_size(12.5).line_height(19.0).text_color(p.text))
            .child(act_row);

        if is_inst {
            insp_body = insp_body.child(render_runs_chart(ui, s, is_en, p));
        }

        // Triggers
        if s.trig_count > 0 {
            var tbox = kui_ui::div(ui).rounded(9.0).bg(well_bg).px_pad(12.0).py_pad(10.0).flex_col().gap(6.0);
            for ti in 0..s.trig_count {
                tbox = tbox.child(kui_ui::text_el(ui, str("“", s.triggers[ti], "”")).text_size(12.5).line_height(18.5).text_color(p.text));
            }
            insp_body = insp_body.child(
                kui_ui::div(ui).flex_col().gap(7.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Steps in when you say", "触发语句示例")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(tbox)
            );
        }

        // Steps / SKILL.md toggle
        if s.step_count > 0 {
            let md_id = kui_ui::eid_index(base, 252);
            if ui.was_clicked(md_id) { st.show_skill_md = !st.show_skill_md; }
            let what_body = if st.show_skill_md {
                let md_txt = str("---\nname: ", s.name, "\ndescription: ", s.desc, "\ncategory: ", cat_name_en(s.category), "\nversion: ", s.version, "\n---\n\n## Steps\n1. ", s.steps[0], "\n2. ", s.steps[1]);
                kui_ui::div(ui).rounded(9.0).bg(well_bg).px_pad(12.0).py_pad(10.0)
                    .child(kui_ui::text_el(ui, md_txt).font_mono().text_size(11.0).line_height(17.0).text_color(p.ink))
            } else {
                var sbox = kui_ui::div(ui).rounded(9.0).bg(well_bg).px_pad(12.0).py_pad(10.0).flex_col().gap(7.0);
                for si in 0..s.step_count {
                    sbox = sbox.child(
                        kui_ui::div(ui).flex_row().items_start().gap(9.0)
                            .child(
                                kui_ui::div(ui).mt(1.0).size(17.0).flex_none().rounded_full().bg(p.card).border_1().border_color(p.line)
                                    .flex_row().items_center().justify_center()
                                    .child(kui_ui::text_el(ui, str(si + 1)).text_size(10.5).font_medium().text_color(p.muted))
                            )
                            .child(kui_ui::text_el(ui, s.steps[si]).text_size(12.5).line_height(18.5).text_color(p.text).flex_1().min_w_0())
                    );
                }
                sbox
            };
            insp_body = insp_body.child(
                kui_ui::div(ui).flex_col().gap(7.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "What it does", "执行步骤")).text_size(11.5).font_medium().text_color(p.muted))
                            .child(
                                kui_ui::div(ui).id_u64(md_id).role(kgpui::Role.Button).tab_index(0)
                                    .h(20.0).px_pad(6.0).rounded(5.0).bg(if st.show_skill_md { p.chip } else { kgpui::transparent_black() }).hover_bg(p.chip).cursor_pointer()
                                    .flex_row().items_center()
                                    .child(kui_ui::text_el(ui, "SKILL.md").text_size(10.5).text_color(if st.show_skill_md { p.ink } else { p.faint }))
                            )
                    )
                    .child(what_body)
            );
        }

        // Needs
        if s.need_count > 0 {
            var nwrap = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
            for ni in 0..s.need_count {
                nwrap = nwrap.child(
                    kui_ui::div(ui).px_pad(8.0).py_pad(3.0).rounded(7.0).border_1().border_color(p.line)
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Shield, 11.5, p.muted))
                        .child(kui_ui::text_el(ui, s.needs[ni]).text_size(12.0).text_color(p.text))
                );
            }
            insp_body = insp_body.child(
                kui_ui::div(ui).flex_col().gap(7.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "What it needs", "所需权限")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(nwrap)
            );
        }

        // Ran lately
        if s.run_count > 0 {
            var rcol = kui_ui::div(ui).flex_col().gap(6.0);
            for ri in 0..s.run_count {
                let rec = s.used_in[ri];
                rcol = rcol.child(
                    kui_ui::div(ui).flex_row().items_center().justify_between().gap(10.0)
                        .child(kui_ui::text_el(ui, rec.task).text_size(12.5).text_color(p.text).flex_1().min_w_0().truncate())
                        .child(kui_ui::text_el(ui, rec.at).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                );
            }
            insp_body = insp_body.child(
                kui_ui::div(ui).flex_col().gap(7.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Ran lately", "最近调用")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(rcol)
            );
        }

        split = split.child(
            kui_ui::div(ui).w(insp_w).flex_none().h_full().bg(p.panel).border_l_1().border_color(p.line)
                .flex_col().overflow_hidden()
                .child(insp_head)
                .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(insp_body))
        );
    }

    let navs: kui::ShellNavItem[10] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "会话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "5" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks, badge: "" },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory, badge: "" },
        kui::ShellNavItem { id: "skills", label: kui::tr(ui, "Skills", "技能"), icon: kui::ProIcon.Sparkles, badge: "" },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时计划"), icon: kui::ProIcon.Calendar, badge: "" },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "活动记录"), icon: kui::ProIcon.Activity, badge: "" },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量统计"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限策略"), icon: kui::ProIcon.Shield, badge: "" },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings, badge: "" },
    ];
    let el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Fieldwork",
        navs,
        st.active_nav,
        st.sidebar_open,
        split,
        false,
    );
    el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:agent-skills:1");
    let sid2 = kui_ui::eid_hash("demo:agent-skills:2");
    var st = new("demo-agent-skills");
    {
        let r .= ui.state_of(sid1);
        if r.initialized {
            let v = r.int_val;
            st.selected_idx = v & 31;
            st.cat_tab = (v >> 5) & 7;
            st.scope_tab = (v >> 8) & 3;
            st.modal_step = (v >> 10) & 7;
            st.draft_idea = (v >> 13) & 3;
            st.active_nav = (v >> 15) & 15;
            st.show_skill_md = ((v >> 19) & 1) != 0;
            st.created_custom = ((v >> 20) & 1) != 0;
            st.panel_open = ((v >> 21) & 1) != 0;
            st.sidebar_open = !r.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.installed_mask = r2.int_val & 0xFFFF;
            st.enabled_mask = (r2.int_val >> 16) & 0xFFFF;
        }
    }
    let out = st.render(ui);
    {
        let w .= ui.state_of(sid1);
        w.initialized = true;
        w.int_val = (st.selected_idx & 31)
            | ((st.cat_tab & 7) << 5)
            | ((st.scope_tab & 3) << 8)
            | ((st.modal_step & 7) << 10)
            | ((st.draft_idea & 3) << 13)
            | ((st.active_nav & 15) << 15)
            | ((if st.show_skill_md { 1 } else { 0 }) << 19)
            | ((if st.created_custom { 1 } else { 0 }) << 20)
            | ((if st.panel_open { 1 } else { 0 }) << 21);
        w.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = (st.installed_mask & 0xFFFF) | ((st.enabled_mask & 0xFFFF) << 16);
    }
    out
}
