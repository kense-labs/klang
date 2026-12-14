// AgentSchedules — Recurring agent schedules screen with around-now vector activity timeline,
// interactive schedule list with switches, cadence picker, create modal, and run inspector.
// Source-to-source pure-K port of KUI registry/src/components/agent_schedules.rs.

namespace kui_agent_schedules;

import std;
import kgpui;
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

const SVG_REPEAT: const u8[:] = "<path d=\"M16.3884 3L17.3913 3.97574C17.8393 4.41165 18.0633 4.62961 17.9844 4.81481C17.9056 5 17.5888 5 16.9552 5H9.19422C5.22096 5 2 8.13401 2 12C2 13.4872 2.47668 14.8662 3.2895 16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.61156 21L6.60875 20.0243C6.16074 19.5883 5.93673 19.3704 6.01557 19.1852C6.09441 19 6.4112 19 7.04478 19H14.8058C18.779 19 22 15.866 22 12C22 10.5128 21.5233 9.13383 20.7105 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const CHART_VB_W: f32 = 680.0;
const CHART_PLOT_H: f32 = 114.0;
const BASE_SCHED_COUNT: i64 = 7;

enum ScheduleTone {
    Orange,
    Purple,
    Teal,
    Blue,
    Green,
    Gray,
}

enum ScheduleOutcome {
    Done,
    NeedsYou,
    Failed,
}

enum ScheduleFilter {
    All,
    Active,
    Paused,
}

struct UpcomingSlot {
    when: const u8[:],
    rel: const u8[:],
}

struct RunHistoryRow {
    at: const u8[:],
    outcome: ScheduleOutcome,
    summary: const u8[:],
    cost_cents: i64,
}

struct ScheduleMeta {
    id: const u8[:],
    name: const u8[:],
    project: const u8[:],
    tone: ScheduleTone,
    cadence: const u8[:],
    prompt: const u8[:],
    next_when: const u8[:],
    next_time_short: const u8[:],
    next_rel: const u8[:],
    last_outcome: ScheduleOutcome,
    cost_cents: i64,
    up_count: i64,
    upcoming: UpcomingSlot[4],
    hist_count: i64,
    history: RunHistoryRow[3],
}

struct MarkerMeta {
    sched_idx: i64,
    x_frac: f32,
    is_next: bool,
    tone: ScheduleTone,
}

struct State {
    id_str: const u8[:],
    selected_idx: i64 = 0, // 0 = Competitor scan
    filter: ScheduleFilter = ScheduleFilter.All,
    paused_mask: i64 = 64, // bit 6 = evals starts paused
    ran_mask: i64 = 0,     // schedules manually triggered via Run now
    skipped_mask: i64 = 0, // bit = sched_idx*4 + up_idx (up to 32 bits)
    cadence_override_idx: i64 = -1, // 0..4 overrides selected schedule's cadence
    cadence_override_sched: i64 = -1,
    cadence_pop_open: bool = false,
    create_modal_open: bool = false,
    created_custom: bool = false,
    draft_preset: i64 = 0,
    draft_cadence: i64 = 0,
    draft_tone: i64 = 0, // 0=Blue, 1=Orange, 2=Purple, 3=Teal, 4=Green
    panel_open: bool = true,
    active_nav: i64 = 4, // Schedules
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agent-schedules") -> State {
    State { id_str: id }
}

fn empty_slot() -> UpcomingSlot { UpcomingSlot { when: "", rel: "" } }
fn empty_hist() -> RunHistoryRow { RunHistoryRow { at: "", outcome: ScheduleOutcome.Done, summary: "", cost_cents: 0 } }

fn default_schedules() -> ScheduleMeta[7] {
    let es = empty_slot();
    let eh = empty_hist();
    [
        ScheduleMeta {
            id: "scan", name: "Competitor scan", project: "Northwind", tone: ScheduleTone.Orange,
            cadence: "Every Monday at 09:10",
            prompt: "Check the nine makers' sites and shops for new prices, models and campaigns – and tell me what changed since last week.",
            next_when: "Today 09:10", next_time_short: "09:10", next_rel: "in a moment",
            last_outcome: ScheduleOutcome.Done, cost_cents: 310,
            up_count: 2,
            upcoming: [UpcomingSlot { when: "Today 09:10", rel: "in a moment" }, UpcomingSlot { when: "Nov 30 09:10", rel: "in 7 days" }, es, es],
            hist_count: 3,
            history: [
                RunHistoryRow { at: "Nov 16 09:10", outcome: ScheduleOutcome.Done, summary: "2 makers cut prices, 1 new model", cost_cents: 342 },
                RunHistoryRow { at: "Nov 9 09:10", outcome: ScheduleOutcome.Done, summary: "Nothing changed", cost_cents: 280 },
                RunHistoryRow { at: "Nov 2 09:10", outcome: ScheduleOutcome.Failed, summary: "Three shops blocked the browser", cost_cents: 120 },
            ],
        },
        ScheduleMeta {
            id: "triage", name: "Inbox triage", project: "Fieldwork", tone: ScheduleTone.Purple,
            cadence: "Every 2 hours, 8:00 – 20:00",
            prompt: "Sort new mail into Needs reply, Waiting and FYI, draft short replies in our voice for routine questions, and flag anything urgent from active clients.",
            next_when: "Today 10:00", next_time_short: "10:00", next_rel: "in 50 min",
            last_outcome: ScheduleOutcome.Done, cost_cents: 18,
            up_count: 4,
            upcoming: [
                UpcomingSlot { when: "Today 10:00", rel: "in 50 min" },
                UpcomingSlot { when: "Today 12:00", rel: "in 3 h" },
                UpcomingSlot { when: "Today 14:00", rel: "in 5 h" },
                UpcomingSlot { when: "Today 16:00", rel: "in 7 h" },
            ],
            hist_count: 3,
            history: [
                RunHistoryRow { at: "Today 08:00", outcome: ScheduleOutcome.Done, summary: "Archived 14 newsletters, drafted 3 replies", cost_cents: 19 },
                RunHistoryRow { at: "Yesterday 20:00", outcome: ScheduleOutcome.Done, summary: "Flagged contract addendum from Northwind", cost_cents: 21 },
                RunHistoryRow { at: "Yesterday 18:00", outcome: ScheduleOutcome.Done, summary: "Quiet window – 4 FYI threads filed", cost_cents: 14 },
            ],
        },
        ScheduleMeta {
            id: "standup", name: "Standup notes", project: "Fieldwork", tone: ScheduleTone.Purple,
            cadence: "Every weekday at 16:30",
            prompt: "Collect merged pull requests, closed issues and Slack updates since yesterday afternoon, then post a calm five-line summary in #team-daily.",
            next_when: "Today 16:30", next_time_short: "16:30", next_rel: "in 7 h",
            last_outcome: ScheduleOutcome.Done, cost_cents: 26,
            up_count: 3,
            upcoming: [
                UpcomingSlot { when: "Today 16:30", rel: "in 7 h" },
                UpcomingSlot { when: "Tomorrow 16:30", rel: "in 31 h" },
                UpcomingSlot { when: "Wed 16:30", rel: "in 2 days" },
                es,
            ],
            hist_count: 2,
            history: [
                RunHistoryRow { at: "Fri 16:30", outcome: ScheduleOutcome.Done, summary: "Posted summary: 6 PRs merged, 2 blockers", cost_cents: 28 },
                RunHistoryRow { at: "Thu 16:30", outcome: ScheduleOutcome.Done, summary: "Posted summary: Q4 pricing QA green", cost_cents: 24 },
                eh,
            ],
        },
        ScheduleMeta {
            id: "numbers", name: "Northwind numbers", project: "Northwind", tone: ScheduleTone.Orange,
            cadence: "Every weekday at 7:45",
            prompt: "Pull yesterday's orders, refunds and trial conversions from Stripe and Postgres, update the Northwind KPI sheet, and note any metric off by more than 15%.",
            next_when: "Tomorrow 07:45", next_time_short: "07:45", next_rel: "in 23 h",
            last_outcome: ScheduleOutcome.Done, cost_cents: 42,
            up_count: 3,
            upcoming: [
                UpcomingSlot { when: "Tomorrow 07:45", rel: "in 23 h" },
                UpcomingSlot { when: "Wed 07:45", rel: "in 2 days" },
                UpcomingSlot { when: "Thu 07:45", rel: "in 3 days" },
                es,
            ],
            hist_count: 2,
            history: [
                RunHistoryRow { at: "Today 07:45", outcome: ScheduleOutcome.Done, summary: "MRR +€1,420 · net retention steady at 104%", cost_cents: 41 },
                RunHistoryRow { at: "Fri 07:45", outcome: ScheduleOutcome.Done, summary: "Updated KPI sheet · 0 anomalies", cost_cents: 44 },
                eh,
            ],
        },
        ScheduleMeta {
            id: "weekly", name: "Weekly update", project: "Fieldwork", tone: ScheduleTone.Orange,
            cadence: "Every Friday at 16:00",
            prompt: "Draft the Friday stakeholder memo from completed tasks, revenue highlights and open risks, then leave it in Inbox for approval before sending.",
            next_when: "Fri 16:00", next_time_short: "16:00", next_rel: "in 4 days",
            last_outcome: ScheduleOutcome.NeedsYou, cost_cents: 55,
            up_count: 2,
            upcoming: [
                UpcomingSlot { when: "Fri 16:00", rel: "in 4 days" },
                UpcomingSlot { when: "Dec 4 16:00", rel: "in 11 days" },
                es, es,
            ],
            hist_count: 2,
            history: [
                RunHistoryRow { at: "Nov 20 16:00", outcome: ScheduleOutcome.NeedsYou, summary: "Draft ready – waiting on Q4 hiring line", cost_cents: 58 },
                RunHistoryRow { at: "Nov 13 16:00", outcome: ScheduleOutcome.Done, summary: "Sent to 8 recipients after approval", cost_cents: 52 },
                eh,
            ],
        },
        ScheduleMeta {
            id: "invoices", name: "Invoice reminders", project: "Finance", tone: ScheduleTone.Gray,
            cadence: "On the 1st of every month",
            prompt: "Check Stripe for invoices more than 7 days past due and prepare polite follow-up drafts in Gmail for each billing contact.",
            next_when: "Dec 1 09:00", next_time_short: "09:00", next_rel: "in 8 days",
            last_outcome: ScheduleOutcome.Failed, cost_cents: 30,
            up_count: 2,
            upcoming: [
                UpcomingSlot { when: "Dec 1 09:00", rel: "in 8 days" },
                UpcomingSlot { when: "Jan 1 09:00", rel: "in 39 days" },
                es, es,
            ],
            hist_count: 2,
            history: [
                RunHistoryRow { at: "Nov 1 09:00", outcome: ScheduleOutcome.Failed, summary: "Stripe token expired – reconnect in Permissions", cost_cents: 8 },
                RunHistoryRow { at: "Oct 1 09:00", outcome: ScheduleOutcome.Done, summary: "Prepared 3 reminder drafts, all paid within 48h", cost_cents: 31 },
                eh,
            ],
        },
        ScheduleMeta {
            id: "evals", name: "Nightly evals", project: "Engineering", tone: ScheduleTone.Teal,
            cadence: "Every night at 2:00",
            prompt: "Run the 120-case regression suite against staging prompts, compare accuracy and latency against last night's baseline, and file an issue if pass rate drops below 97%.",
            next_when: "Tomorrow 02:00", next_time_short: "02:00", next_rel: "in 17 h",
            last_outcome: ScheduleOutcome.Done, cost_cents: 480,
            up_count: 2,
            upcoming: [
                UpcomingSlot { when: "Tomorrow 02:00", rel: "in 17 h" },
                UpcomingSlot { when: "Wed 02:00", rel: "in 41 h" },
                es, es,
            ],
            hist_count: 2,
            history: [
                RunHistoryRow { at: "Nov 18 02:00", outcome: ScheduleOutcome.Done, summary: "118 / 120 passed (98.3%) · p95 1.8s", cost_cents: 480 },
                RunHistoryRow { at: "Nov 17 02:00", outcome: ScheduleOutcome.Done, summary: "119 / 120 passed (99.2%) · p95 1.7s", cost_cents: 474 },
                eh,
            ],
        },
    ]
}

fn custom_schedule(st: State) -> ScheduleMeta {
    let es = empty_slot();
    let eh = empty_hist();
    let names: (const u8[:])[3] = ["Morning digest", "PR & CI watch", "Revenue pulse"];
    let projs: (const u8[:])[3] = ["Fieldwork", "Engineering", "Finance"];
    let prompts: (const u8[:])[3] = [
        "Summarize overnight customer replies and open blockers into a short morning brief.",
        "Check open pull requests with failing checks or stale reviews and post a digest in #eng.",
        "Compare daily trials, upgrades and failed charges against the 14-day baseline.",
    ];
    let costs: i64[3] = [24, 31, 28];
    let cads: (const u8[:])[3] = ["Every weekday at 08:30", "Every 2 hours, 8:00 – 20:00", "Every Monday at 09:00"];
    let nexts: (const u8[:])[3] = ["Tomorrow 08:30", "Today 10:00", "Mon 09:00"];
    let shorts: (const u8[:])[3] = ["08:30", "10:00", "09:00"];
    let tones: ScheduleTone[5] = [ScheduleTone.Blue, ScheduleTone.Orange, ScheduleTone.Purple, ScheduleTone.Teal, ScheduleTone.Green];
    let pi = if st.draft_preset >= 0 && st.draft_preset < 3 { st.draft_preset } else { 0 };
    let ci = if st.draft_cadence >= 0 && st.draft_cadence < 3 { st.draft_cadence } else { 0 };
    let ti = if st.draft_tone >= 0 && st.draft_tone < 5 { st.draft_tone } else { 0 };
    ScheduleMeta {
        id: "custom-8", name: names[pi], project: projs[pi], tone: tones[ti],
        cadence: cads[ci], prompt: prompts[pi],
        next_when: nexts[ci], next_time_short: shorts[ci], next_rel: "in 23 h",
        last_outcome: ScheduleOutcome.Done, cost_cents: costs[pi],
        up_count: 2,
        upcoming: [UpcomingSlot { when: nexts[ci], rel: "in 23 h" }, UpcomingSlot { when: "Next week", rel: "in 7 days" }, es, es],
        hist_count: 0,
        history: [eh, eh, eh],
    }
}

fn default_markers() -> MarkerMeta[8] {
    [
        MarkerMeta { sched_idx: 3, x_frac: 146.342 / CHART_VB_W, is_next: false, tone: ScheduleTone.Orange },
        MarkerMeta { sched_idx: 1, x_frac: 160.509 / CHART_VB_W, is_next: false, tone: ScheduleTone.Purple },
        MarkerMeta { sched_idx: 0, x_frac: 226.735 / CHART_VB_W, is_next: true, tone: ScheduleTone.Orange },
        MarkerMeta { sched_idx: 1, x_frac: 273.842 / CHART_VB_W, is_next: true, tone: ScheduleTone.Purple },
        MarkerMeta { sched_idx: 1, x_frac: 387.175 / CHART_VB_W, is_next: true, tone: ScheduleTone.Purple },
        MarkerMeta { sched_idx: 1, x_frac: 500.509 / CHART_VB_W, is_next: true, tone: ScheduleTone.Purple },
        MarkerMeta { sched_idx: 1, x_frac: 613.842 / CHART_VB_W, is_next: true, tone: ScheduleTone.Purple },
        MarkerMeta { sched_idx: 2, x_frac: 642.175 / CHART_VB_W, is_next: true, tone: ScheduleTone.Purple },
    ]
}

fn tone_color(t: ScheduleTone, p: kui::ProPalette) -> kgpui::Hsla {
    match t {
        Orange => p.orange,
        Purple => p.purple,
        Teal => p.teal,
        Blue => p.blue,
        Green => p.green,
        Gray => if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.32) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.30) },
    }
}

fn fmt_eur(cents: i64) -> u8[>..] {
    let d = cents / 100;
    let c = cents % 100;
    if c < 10 { return str("€", d, ".0", c); }
    str("€", d, ".", c)
}

fn render_tone_mark(ui: kui_ui::Ui&, col: kgpui::Hsla, paused: bool) -> kui_ui::El {
    if paused {
        return kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).border_1().border_color(col);
    }
    kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(col)
}

fn render_outcome_badge(ui: kui_ui::Ui&, out: ScheduleOutcome, p: kui::ProPalette) -> kui_ui::El {
    let lbl = match out {
        Done => kui::tr(ui, "Done", "已完成"),
        NeedsYou => kui::tr(ui, "Needs you", "待确认"),
        Failed => kui::tr(ui, "Failed", "失败"),
    };
    let bg = match out {
        Done => p.chip,
        NeedsYou => kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.14),
        Failed => p.red_soft,
    };
    let fg = match out {
        Done => p.muted,
        NeedsYou => p.amber_ink,
        Failed => p.red_ink,
    };
    kui_ui::div(ui).h(18.0).px_pad(6.0).flex_none().rounded(4.0).bg(bg)
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, lbl).text_size(10.5).font_medium().text_color(fg).whitespace_nowrap())
}

fn draw_around_now_canvas(
    ui: kui_ui::Ui&,
    st: State,
    markers: MarkerMeta[8],
    plot_w: f32,
    plot_h: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1. Subtle horizontal grid lines + solid baseline
    let grid_ys: f32[3] = [36.0, 62.0, 88.0];
    for gi in 0..3 {
        let y = (grid_ys[gi] / CHART_PLOT_H) * plot_h;
        pb.reset();
        pb.move_to(kui_ui::point(0.0, y));
        pb.line_to(kui_ui::point(plot_w, y));
        pb.stroke_into(dl, 1.0, p.line.opacity(0.42), false);
    }
    let base_y = plot_h - 0.5;
    pb.reset();
    pb.move_to(kui_ui::point(0.0, base_y));
    pb.line_to(kui_ui::point(plot_w, base_y));
    pb.stroke_into(dl, 1.0, p.line, false);

    // 2. Vertical run markers (stems + top glyphs)
    let top_y = (32.0 / CHART_PLOT_H) * plot_h;
    for mi in 0..8 {
        let m = markers[mi];
        let is_paused = ((st.paused_mask >> m.sched_idx) & 1) != 0;
        if m.is_next && is_paused { continue; }
        let mx = m.x_frac * plot_w;
        let tc = tone_color(m.tone, p);
        if m.is_next {
            // Dashed vertical stem
            var dy = top_y + 4.0;
            while dy < base_y {
                let d1 = min(base_y, dy + 3.0);
                pb.reset();
                pb.move_to(kui_ui::point(mx, dy));
                pb.line_to(kui_ui::point(mx, d1));
                pb.stroke_into(dl, 1.0, tc.opacity(0.48), false);
                dy += 6.0;
            }
            pb.reset();
            pb.add_circle(mx, top_y, 3.6, 12);
            pb.fill_into(dl, p.card);
            pb.reset();
            pb.add_circle(mx, top_y, 3.0, 12);
            pb.stroke_into(dl, 1.5, tc, false);
        } else {
            pb.reset();
            pb.move_to(kui_ui::point(mx, top_y));
            pb.line_to(kui_ui::point(mx, base_y));
            pb.stroke_into(dl, 1.0, tc.opacity(0.55), false);
            pb.reset();
            pb.add_rect(mx - 2.5, top_y - 2.5, 5.0, 5.0);
            pb.fill_into(dl, tc);
        }
    }

    // 3. Exact 24-point activity curve up to `now`
    let cx_pts: f32[24] = [
        9.4, 18.8, 28.3, 37.7, 47.2, 56.6, 66.1, 75.5, 85.0, 94.4, 103.8, 113.3,
        122.7, 132.2, 141.6, 151.1, 160.5, 170.0, 179.4, 188.8, 198.3, 207.7, 217.2, 226.7,
    ];
    let cy_pts: f32[24] = [
        101.5, 100.8, 102.1, 98.7, 100.1, 106.2, 106.3, 105.0, 107.2, 104.7, 99.4, 99.8,
        101.4, 100.6, 103.4, 89.9, 78.0, 78.8, 88.4, 101.8, 98.6, 99.8, 102.8, 103.8,
    ];
    let lift: f32 = if st.ran_mask != 0 { 16.0 } else { 0.0 };

    // Translucent area under curve
    pb.reset();
    let x0 = (cx_pts[0] / CHART_VB_W) * plot_w;
    let y0 = (cy_pts[0] / CHART_PLOT_H) * plot_h;
    pb.move_to(kui_ui::point(x0, base_y));
    pb.line_to(kui_ui::point(x0, y0));
    var last_x = x0;
    var last_y = y0;
    for i in 1..24 {
        let vx = (cx_pts[i] / CHART_VB_W) * plot_w;
        var raw_y = cy_pts[i];
        if i >= 19 && lift > 0.0 {
            let wt = ((i - 18) as f32) / 5.0;
            raw_y -= lift * wt * wt;
        }
        let vy = (raw_y / CHART_PLOT_H) * plot_h;
        pb.line_to(kui_ui::point(vx, vy));
        last_x = vx;
        last_y = vy;
    }
    pb.line_to(kui_ui::point(last_x, base_y));
    pb.close();
    pb.fill_into(dl, p.blue.opacity(0.11));

    // Blue activity line stroke
    pb.reset();
    pb.move_to(kui_ui::point(x0, y0));
    for i in 1..24 {
        let vx = (cx_pts[i] / CHART_VB_W) * plot_w;
        var raw_y = cy_pts[i];
        if i >= 19 && lift > 0.0 {
            let wt = ((i - 18) as f32) / 5.0;
            raw_y -= lift * wt * wt;
        }
        let vy = (raw_y / CHART_PLOT_H) * plot_h;
        pb.line_to(kui_ui::point(vx, vy));
    }
    pb.stroke_into(dl, 1.75, p.blue, true);

    // Glowing `now` head dot
    pb.reset();
    pb.add_circle(last_x, last_y, 7.5, 14);
    pb.fill_into(dl, p.blue.opacity(0.18));
    pb.reset();
    pb.add_circle(last_x, last_y, 4.6, 12);
    pb.fill_into(dl, p.card);
    pb.reset();
    pb.add_circle(last_x, last_y, 3.2, 12);
    pb.fill_into(dl, p.blue);

    kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let base_scheds = default_schedules();
    let custom_s = custom_schedule(st);
    let markers = default_markers();
    let total_n: i64 = if st.created_custom { 8 } else { 7 };

    let side_w: f32 = if st.sidebar_open && ui.viewport_w >= 680.0 { 220.0 } else { 0.0 };
    let avail_w = max(380.0, ui.viewport_w - side_w);
    let show_insp = st.panel_open && avail_w >= 540.0;
    let insp_w: f32 = if avail_w >= 860.0 { 332.0 } else { 286.0 };
    let left_w = if show_insp { avail_w - insp_w } else { avail_w };
    let narrow = left_w <= 540.0;

    // Count active schedules
    var active_n: i64 = 0;
    var first_active: i64 = -1;
    for i in 0..total_n {
        let is_p = ((st.paused_mask >> i) & 1) != 0;
        if !is_p {
            active_n += 1;
            if first_active < 0 { first_active = i; }
        }
    }

    // ── Header ──
    let head = kui_ui::div(ui)
        .h(46.0).w_full().flex_none().pl(20.0).pr(14.0).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Schedules", "定时计划")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, str(active_n, " / ", total_n)).text_size(12.5).text_color(p.faint))
        );

    // ── Around now activity timeline card ──
    let plot_w = max(240.0, min(680.0, left_w - (if narrow { 56.0 } else { 76.0 })));
    let plot_h: f32 = 90.0;
    let rate_num: i64 = if st.ran_mask != 0 { 4 } else { 1 };
    let rate_unit = if rate_num == 1 {
        kui::tr(ui, "action / 10 min", "次动作 / 10 分钟")
    } else {
        kui::tr(ui, "actions / 10 min", "次动作 / 10 分钟")
    };

    var plot_wrap = kui_ui::div(ui).relative().w(plot_w).h(plot_h)
        .child(draw_around_now_canvas(ui, st, markers, plot_w, plot_h, p));

    // Interactive click targets on markers
    let marker_y = (32.0 / CHART_PLOT_H) * plot_h - 9.0;
    for mi in 0..8 {
        let m = markers[mi];
        let is_p = ((st.paused_mask >> m.sched_idx) & 1) != 0;
        if m.is_next && is_p { continue; }
        let mid = kui_ui::eid_index(base, 40 + mi);
        if ui.was_clicked(mid) {
            st.selected_idx = m.sched_idx;
            st.panel_open = true;
            st.cadence_pop_open = false;
        }
        plot_wrap = plot_wrap.child(
            kui_ui::div(ui).id_u64(mid).role(kgpui::Role.Button).tab_index(0)
                .absolute().left(m.x_frac * plot_w - 9.0).top(max(0.0, marker_y)).size(18.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
        );
    }

    let ticks: (const u8[:])[6] = ["06:00", "08:00", "10:00", "12:00", "14:00", "16:00"];
    var ticks_row = kui_ui::div(ui).w(plot_w).mt(3.0).flex_row().items_center().justify_between();
    for ti in 0..6 {
        ticks_row = ticks_row.child(kui_ui::text_el(ui, ticks[ti]).text_size(10.5).text_color(p.faint));
    }

    let status_row = if first_active >= 0 {
        let ns = if first_active < 7 { base_scheds[first_active] } else { custom_s };
        kui_ui::div(ui).flex_row().items_center().gap(5.0).min_w_0()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Next:", "下次运行：")).text_size(12.5).font_medium().text_color(p.ink).flex_none().whitespace_nowrap())
            .child(kui_ui::text_el(ui, ns.name).text_size(12.5).text_color(p.text).min_w_0().truncate())
            .child(kui_ui::text_el(ui, str("· ", ns.next_time_short, ", ", ns.next_rel)).text_size(12.0).text_color(p.faint).flex_none().whitespace_nowrap())
    } else {
        kui_ui::text_el(ui, kui::tr(ui, "All schedules paused", "所有定时计划均已暂停")).text_size(12.5).text_color(p.faint)
    };

    let around_now = kui_ui::div(ui).flex_col().gap(7.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Around now", "当前时段")).text_size(12.0).font_medium().text_color(p.muted))
        .child(
            kui_ui::div(ui).rounded(10.0).bg(p.card).border_1().border_color(p.line).px_pad(14.0).py_pad(12.0)
                .flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Agent activity", "智能体活动")).text_size(12.0).text_color(p.muted))
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, str(rate_num)).text_size(12.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, rate_unit).text_size(12.0).text_color(p.muted))
                        )
                )
                .child(kui_ui::div(ui).flex_col().child(plot_wrap).child(ticks_row))
                .child(status_row)
        );

    // ── Filter pills & New schedule button ──
    let flt_lbls: (const u8[:])[3] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Active", "启用中"),
        kui::tr(ui, "Paused", "已暂停"),
    ];
    let flt_vals: ScheduleFilter[3] = [ScheduleFilter.All, ScheduleFilter.Active, ScheduleFilter.Paused];
    var flt_bar = kui_ui::div(ui).flex_row().items_center().gap(3.0);
    for fi in 0..3 {
        let fid = kui_ui::eid_index(base, 60 + fi);
        let sel = match st.filter { All => fi == 0, Active => fi == 1, Paused => fi == 2 };
        if ui.was_clicked(fid) { st.filter = flt_vals[fi]; }
        flt_bar = flt_bar.child(
            kui_ui::div(ui).id_u64(fid).role(kgpui::Role.Tab).tab_index(0).selected(sel)
                .h(25.0).px_pad(8.0).rounded(6.0).cursor_pointer().flex_none()
                .bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, flt_lbls[fi]).text_size(12.0).text_color(if sel { p.ink } else { p.muted }).when(sel) { it.font_medium() }.whitespace_nowrap())
        );
    }

    let new_btn, new_hit = kui::pro_btn_icon(ui, str(st.id_str, "-new-sched"), kui::ProIcon.Plus, kui::tr(ui, "New", "新建"), kui::ProBtnStyle.Secondary, 26.0);
    if new_hit { st.create_modal_open = true; st.cadence_pop_open = false; }

    // ── Schedules rows list ──
    let cad_presets: (const u8[:])[5] = [
        "Every Monday at 09:10",
        "Every weekday at 08:30",
        "Every 2 hours, 8:00 – 20:00",
        "Every Friday at 16:00",
        "Every night at 02:00",
    ];
    var list_col = kui_ui::div(ui).flex_col().gap(2.0);
    var shown_rows: i64 = 0;
    for i in 0..total_n {
        let is_paused = ((st.paused_mask >> i) & 1) != 0;
        let keep = match st.filter { All => true, Active => !is_paused, Paused => is_paused };
        if !keep { continue; }
        shown_rows += 1;

        let s = if i < 7 { base_scheds[i] } else { custom_s };
        let eff_cad = if st.cadence_override_sched == i && st.cadence_override_idx >= 0 { cad_presets[st.cadence_override_idx] } else { s.cadence };
        let eff_out = if ((st.ran_mask >> i) & 1) != 0 { ScheduleOutcome.Done } else { s.last_outcome };
        let is_sel = st.selected_idx == i && show_insp;
        let tc = tone_color(s.tone, p);

        let rid = kui_ui::eid_index(base, 100 + i);
        if ui.was_clicked(rid) {
            st.selected_idx = i;
            st.panel_open = true;
            st.cadence_pop_open = false;
        }

        var enabled = !is_paused;
        let sw_raw, sw_chg = kui::pro_switch(ui, str(st.id_str, "-sw-", i), enabled, "");
        let sw_el = sw_raw.aria_label(s.name).flex_none();
        if sw_chg {
            st.paused_mask = st.paused_mask ^ (1 << i);
        }

        var row_main = kui_ui::div(ui).id_u64(rid).role(kgpui::Role.Button).tab_index(0).selected(is_sel)
            .flex_1().min_w_0().min_h(44.0).py_pad(5.0).pl(10.0).pr(6.0).rounded(8.0).cursor_pointer()
            .flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(10.0)
                    .child(render_tone_mark(ui, tc, is_paused))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, s.name).text_size(12.5).font_medium().text_color(if is_paused { p.text } else { p.ink }).w_full().truncate())
                            .child(kui_ui::text_el(ui, eff_cad).text_size(11.5).text_color(p.muted).w_full().truncate())
                    )
            );

        if is_paused {
            row_main = row_main.child(kui_ui::text_el(ui, kui::tr(ui, "Paused", "已暂停")).text_size(12.0).text_color(p.faint).flex_none().whitespace_nowrap());
        } else {
            var next_box = kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, s.next_when).text_size(12.5).text_color(p.ink).flex_none().whitespace_nowrap());
            if !narrow {
                next_box = next_box.child(kui_ui::text_el(ui, s.next_rel).text_size(11.5).text_color(p.faint).flex_none().whitespace_nowrap());
            }
            row_main = row_main.child(next_box);
        }
        if !narrow {
            row_main = row_main
                .child(kui_ui::div(ui).w(72.0).flex_none().flex_row().justify_end().child(render_outcome_badge(ui, eff_out, p)))
                .child(kui_ui::div(ui).w(48.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_eur(s.cost_cents)).text_size(11.5).text_color(p.muted).whitespace_nowrap()));
        }

        let row_bg = if is_sel {
            if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.05) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.04) }
        } else {
            kgpui::transparent_black()
        };
        list_col = list_col.child(
            kui_ui::div(ui).pr(8.0).rounded(9.0).bg(row_bg).hover_bg(if is_sel { row_bg } else { p.hover })
                .flex_row().items_center().gap(6.0)
                .child(row_main)
                .child(sw_el)
        );
    }
    if shown_rows == 0 {
        list_col = list_col.child(kui_ui::text_el(ui, kui::tr(ui, "No schedules match this filter.", "当前筛选条件下暂无定时计划。")).py_pad(16.0).px_pad(10.0).text_size(12.5).text_color(p.muted));
    }

    let list_section = kui_ui::div(ui).flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Schedules", "计划列表")).text_size(12.0).font_medium().text_color(p.muted))
                .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(flt_bar).child(new_btn))
        )
        .child(list_col);

    var left_col = kui_ui::div(ui)
        .relative().flex_1().min_w_0().h_full().bg(p.panel).flex_col().overflow_hidden()
        .child(head)
        .child(
            kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll()
                .child(
                    kui_ui::div(ui).w_full().max_w(760.0).px_pad(if narrow { 14.0 } else { 22.0 }).pt(18.0).pb(32.0)
                        .flex_col().gap(22.0)
                        .child(around_now)
                        .child(list_section)
                )
        );

    // ── Create Schedule Modal ──
    if st.create_modal_open {
        let m_close, m_close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-m-close"), kui::ProIcon.Close, kui::tr(ui, "Close", "关闭"), 26.0, false);
        if m_close_hit { st.create_modal_open = false; }
        let m_cancel, m_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-m-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
        if m_cancel_hit { st.create_modal_open = false; }
        let m_create, m_create_hit = kui::pro_btn_icon(ui, str(st.id_str, "-m-create"), kui::ProIcon.Check, kui::tr(ui, "Create schedule", "创建计划"), kui::ProBtnStyle.Primary, 28.0);
        if m_create_hit {
            st.created_custom = true;
            st.selected_idx = 7;
            st.create_modal_open = false;
            st.panel_open = true;
        }

        let p_lbls: (const u8[:])[3] = [
            kui::tr(ui, "Morning digest", "晨间简报"),
            kui::tr(ui, "PR & CI watch", "PR 与构建巡检"),
            kui::tr(ui, "Revenue pulse", "营收异动监控"),
        ];
        let c_lbls: (const u8[:])[3] = [
            kui::tr(ui, "Weekdays 08:30", "工作日 08:30"),
            kui::tr(ui, "Every 2 hours", "每 2 小时"),
            kui::tr(ui, "Mondays 09:00", "每周一 09:00"),
        ];
        let p_prompts: (const u8[:])[3] = [
            "Summarize overnight customer replies and open blockers into a short morning brief.",
            "Check open pull requests with failing checks or stale reviews and post a digest in #eng.",
            "Compare daily trials, upgrades and failed charges against the 14-day baseline.",
        ];
        let tone_cols: kgpui::Hsla[5] = [p.blue, p.orange, p.purple, p.teal, p.green];

        var ptabs = kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_row().gap(2.0);
        for pi in 0..3 {
            let pid = kui_ui::eid_index(base, 300 + pi);
            let sel = st.draft_preset == pi;
            if ui.was_clicked(pid) { st.draft_preset = pi; }
            ptabs = ptabs.child(
                kui_ui::div(ui).id_u64(pid).role(kgpui::Role.Tab).tab_index(0).selected(sel)
                    .flex_1().h(26.0).px_pad(6.0).rounded(6.0).cursor_pointer()
                    .bg(if sel { p.card } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, p_lbls[pi]).text_size(11.5).text_color(if sel { p.ink } else { p.muted }).when(sel) { it.font_medium() }.truncate())
            );
        }
        var ctabs = kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_row().gap(2.0);
        for ci in 0..3 {
            let cid = kui_ui::eid_index(base, 310 + ci);
            let sel = st.draft_cadence == ci;
            if ui.was_clicked(cid) { st.draft_cadence = ci; }
            ctabs = ctabs.child(
                kui_ui::div(ui).id_u64(cid).role(kgpui::Role.Tab).tab_index(0).selected(sel)
                    .flex_1().h(26.0).px_pad(6.0).rounded(6.0).cursor_pointer()
                    .bg(if sel { p.card } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, c_lbls[ci]).text_size(11.5).text_color(if sel { p.ink } else { p.muted }).when(sel) { it.font_medium() }.truncate())
            );
        }
        var trow = kui_ui::div(ui).flex_row().items_center().gap(6.0);
        for ti in 0..5 {
            let tid = kui_ui::eid_index(base, 320 + ti);
            let act = st.draft_tone == ti;
            if ui.was_clicked(tid) { st.draft_tone = ti; }
            var sw = kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Button).tab_index(0)
                .size(22.0).rounded_full().cursor_pointer().flex_row().items_center().justify_center()
                .child(kui_ui::div(ui).size(12.0).rounded_full().bg(tone_cols[ti]));
            if act { sw = sw.border_2().border_color(tone_cols[ti]); }
            trow = trow.child(sw);
        }

        let dlg = kui_ui::div(ui).w_full().max_w(420.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
            .overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).px_pad(16.0).pt(12.0).pb(10.0).border_b_1().border_color(p.line)
                    .flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "New schedule", "新建定时计划")).text_size(13.5).font_medium().text_color(p.ink))
                    .child(m_close)
            )
            .child(
                kui_ui::div(ui).p(14.0).flex_col().gap(12.0)
                    .child(kui_ui::div(ui).flex_col().gap(5.0).child(kui_ui::text_el(ui, kui::tr(ui, "Workflow template", "工作流模板")).text_size(11.5).font_medium().text_color(p.muted)).child(ptabs))
                    .child(kui_ui::div(ui).flex_col().gap(5.0).child(kui_ui::text_el(ui, kui::tr(ui, "Cadence", "执行频率")).text_size(11.5).font_medium().text_color(p.muted)).child(ctabs))
                    .child(kui_ui::div(ui).p(10.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line).child(kui_ui::text_el(ui, p_prompts[st.draft_preset]).text_size(12.0).line_height(17.5).text_color(p.text)))
                    .child(kui_ui::div(ui).flex_row().items_center().justify_between().child(kui_ui::text_el(ui, kui::tr(ui, "Accent color", "标记颜色")).text_size(11.5).font_medium().text_color(p.muted)).child(trow))
            )
            .child(
                kui_ui::div(ui).px_pad(14.0).py_pad(10.0).border_t_1().border_color(p.line)
                    .flex_row().justify_end().gap(8.0).child(m_cancel).child(m_create)
            );
        left_col = left_col.child(
            kui_ui::div(ui).absolute().inset_0().p(16.0)
                .bg(kgpui::hsla(0.0, 0.0, 0.0, if p.dark { 0.48 } else { 0.20 }))
                .flex_row().items_center().justify_center()
                .child(dlg)
        );
    }

    var split = kui_ui::div(ui).size_full().flex_row().overflow_hidden().child(left_col);

    // ── Right-Hand Schedule Inspector ──
    if show_insp {
        let sel_i = if st.selected_idx >= total_n { 0 } else { st.selected_idx };
        let s = if sel_i < 7 { base_scheds[sel_i] } else { custom_s };
        let is_paused = ((st.paused_mask >> sel_i) & 1) != 0;
        let has_ran = ((st.ran_mask >> sel_i) & 1) != 0;
        let eff_cad = if st.cadence_override_sched == sel_i && st.cadence_override_idx >= 0 { cad_presets[st.cadence_override_idx] } else { s.cadence };
        let tc = tone_color(s.tone, p);

        let close_btn, close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-insp-close"), kui::ProIcon.Close, kui::tr(ui, "Close", "关闭"), 26.0, false);
        if close_hit { st.panel_open = false; }

        let insp_head = kui_ui::div(ui)
            .h(46.0).px_pad(14.0).flex_none().border_b_1().border_color(p.line)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0).min_w_0()
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 13.5, p.muted))
                    .child(kui_ui::text_el(ui, s.name).text_size(12.5).font_medium().text_color(p.ink).truncate())
            )
            .child(close_btn);

        let cad_btn_id = kui_ui::eid_index(base, 200);
        if ui.was_clicked(cad_btn_id) { st.cadence_pop_open = !st.cadence_pop_open; }

        let run_btn, run_hit = kui::pro_btn_icon(ui, str(st.id_str, "-run-now"), kui::ProIcon.Play, kui::tr(ui, "Run now", "立即运行"), kui::ProBtnStyle.Primary, 28.0);
        if run_hit { st.ran_mask = st.ran_mask | (1 << sel_i); }

        let pause_btn, pause_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-pause-btn"),
            if is_paused { kui::ProIcon.Play } else { kui::ProIcon.Pause },
            if is_paused { kui::tr(ui, "Resume", "恢复") } else { kui::tr(ui, "Pause", "暂停") },
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        if pause_hit { st.paused_mask = st.paused_mask ^ (1 << sel_i); }

        var insp_body = kui_ui::div(ui).p(14.0).pb(26.0).flex_col().gap(16.0)
            .child(
                kui_ui::div(ui).flex_row().items_start().gap(9.0)
                    .child(kui_ui::div(ui).mt(6.0).child(render_tone_mark(ui, tc, is_paused)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, s.name).text_size(14.5).font_medium().text_color(p.ink).truncate())
                            .child(
                                kui_ui::div(ui).id_u64(cad_btn_id).role(kgpui::Role.Button).tab_index(0)
                                    .px_pad(4.0).h(20.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                    .flex_row().items_center().gap(5.0)
                                    .child(kui_ui::svg_el(ui, SVG_REPEAT, 11.5, 24.0, p.muted))
                                    .child(kui_ui::text_el(ui, str(eff_cad, " · ", s.project)).text_size(11.5).text_color(p.muted).flex_1().min_w_0().truncate())
                                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.5, p.faint))
                            )
                    )
            );

        if st.cadence_pop_open {
            var cpop = kui_ui::div(ui).p(4.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_sm().flex_col().gap(1.0);
            for ci in 0..5 {
                let cid = kui_ui::eid_index(base, 210 + ci);
                let is_cur = eff_cad == cad_presets[ci];
                if ui.was_clicked(cid) {
                    st.cadence_override_sched = sel_i;
                    st.cadence_override_idx = ci;
                    st.cadence_pop_open = false;
                }
                var crow = kui_ui::div(ui).id_u64(cid).role(kgpui::Role.Button).tab_index(0)
                    .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_between().gap(6.0)
                    .child(kui_ui::text_el(ui, cad_presets[ci]).text_size(11.5).text_color(if is_cur { p.ink } else { p.text }).truncate());
                if is_cur { crow = crow.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.ink)); }
                cpop = cpop.child(crow);
            }
            insp_body = insp_body.child(cpop);
        }

        // Action buttons + cost per run
        insp_body = insp_body.child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_between().gap(6.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(run_btn).child(pause_btn))
                .child(kui_ui::text_el(ui, str(fmt_eur(s.cost_cents), " ", kui::tr(ui, "per run", "每次"))).text_size(11.5).text_color(p.faint).whitespace_nowrap())
        );

        // Prompt section (`What it does`)
        insp_body = insp_body.child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What it does", "执行说明")).text_size(11.5).font_medium().text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_row().gap(9.0)
                        .child(kui_ui::div(ui).w(2.0).flex_none().rounded(1.0).bg(p.line_strong))
                        .child(kui_ui::text_el(ui, s.prompt).text_size(12.5).line_height(18.5).text_color(p.text).flex_1().min_w_0())
                )
        );

        // Next runs section
        var next_sec = kui_ui::div(ui).flex_col().gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Next runs", "后续运行")).text_size(11.5).font_medium().text_color(p.muted));
        if is_paused {
            next_sec = next_sec.child(kui_ui::text_el(ui, kui::tr(ui, "Paused – resume to schedule upcoming runs.", "已暂停——恢复后将继续安排后续运行。")).text_size(12.0).text_color(p.faint));
        } else {
            var ncard = kui_ui::div(ui).rounded(9.0).bg(p.card).border_1().border_color(p.line).px_pad(10.0).py_pad(2.0).flex_col();
            for ui_idx in 0..s.up_count {
                let slot = s.upcoming[ui_idx];
                let bit_i = sel_i * 4 + ui_idx;
                let skipped = ((st.skipped_mask >> bit_i) & 1) != 0;
                let skid = kui_ui::eid_index(base, 240 + ui_idx);
                if ui.was_clicked(skid) { st.skipped_mask = st.skipped_mask ^ (1 << bit_i); }

                var nrow = kui_ui::div(ui).min_h(36.0).flex_row().items_center().gap(8.0)
                    .child(kui_ui::text_el(ui, slot.when).text_size(12.0).text_color(if skipped { p.faint } else { p.ink }).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, if skipped { kui::tr(ui, "Skipped", "已跳过") } else { slot.rel }).text_size(11.5).text_color(p.faint).flex_1().min_w_0().truncate())
                    .child(
                        kui_ui::div(ui).id_u64(skid).role(kgpui::Role.Button).tab_index(0)
                            .h(24.0).px_pad(7.0).rounded(5.0).hover_bg(p.chip).cursor_pointer().flex_none()
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, if skipped { kui::tr(ui, "Restore", "恢复") } else { kui::tr(ui, "Skip", "跳过") }).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    );
                if ui_idx > 0 { nrow = nrow.border_t_1().border_color(p.line_soft); }
                ncard = ncard.child(nrow);
            }
            next_sec = next_sec.child(ncard);
        }
        insp_body = insp_body.child(next_sec);

        // Last runs history section
        var hist_sec = kui_ui::div(ui).flex_col().gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Last runs", "历史记录")).text_size(11.5).font_medium().text_color(p.muted));
        if s.hist_count == 0 && !has_ran {
            hist_sec = hist_sec.child(kui_ui::text_el(ui, kui::tr(ui, "No past runs yet", "暂无历史运行记录")).text_size(12.0).text_color(p.faint));
        } else {
            var hcard = kui_ui::div(ui).rounded(9.0).bg(p.card).border_1().border_color(p.line).px_pad(10.0).py_pad(2.0).flex_col();
            var hseen: i64 = 0;
            if has_ran {
                hcard = hcard.child(
                    kui_ui::div(ui).py_pad(7.0).flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Completed manual run", "已完成手动运行")).text_size(12.0).text_color(p.ink).truncate())
                                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Just now", "刚刚"), " · ", fmt_eur(s.cost_cents))).text_size(11.0).text_color(p.faint).truncate())
                        )
                        .child(render_outcome_badge(ui, ScheduleOutcome.Done, p))
                );
                hseen += 1;
            }
            for hi in 0..s.hist_count {
                let rec = s.history[hi];
                var hrow = kui_ui::div(ui).py_pad(7.0).flex_row().items_center().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, rec.summary).text_size(12.0).text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, str(rec.at, " · ", fmt_eur(rec.cost_cents))).text_size(11.0).text_color(p.faint).truncate())
                    )
                    .child(render_outcome_badge(ui, rec.outcome, p));
                if hseen > 0 { hrow = hrow.border_t_1().border_color(p.line_soft); }
                hcard = hcard.child(hrow);
                hseen += 1;
            }
            hist_sec = hist_sec.child(hcard);
        }
        insp_body = insp_body.child(hist_sec);

        split = split.child(
            kui_ui::div(ui).w(insp_w).flex_none().h_full().bg(p.panel).border_l_1().border_color(p.line)
                .flex_col().overflow_hidden()
                .child(insp_head)
                .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(insp_body))
        );
    }

    let navs: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "会话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "5" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks, badge: "" },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory, badge: "" },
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
    let sid1 = kui_ui::eid_hash("demo:agent-schedules:1");
    let sid2 = kui_ui::eid_hash("demo:agent-schedules:2");
    var st = new("demo-agent-schedules");
    {
        let r .= ui.state_of(sid1);
        if r.initialized {
            let v = r.int_val;
            st.selected_idx = v & 15;
            let f = (v >> 4) & 3;
            if f == 1 { st.filter = ScheduleFilter.Active; }
            else if f == 2 { st.filter = ScheduleFilter.Paused; }
            st.paused_mask = (v >> 6) & 255;
            st.ran_mask = (v >> 14) & 255;
            st.draft_preset = (v >> 22) & 3;
            st.draft_cadence = (v >> 24) & 3;
            st.draft_tone = (v >> 26) & 7;
            st.active_nav = (v >> 29) & 15;
            st.cadence_pop_open = ((v >> 33) & 1) != 0;
            st.create_modal_open = ((v >> 34) & 1) != 0;
            st.created_custom = ((v >> 35) & 1) != 0;
            st.panel_open = ((v >> 36) & 1) != 0;
            st.sidebar_open = !r.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.skipped_mask = r2.int_val & 0xFFFFFFFF;
            let co = (r2.int_val >> 32) & 15;
            st.cadence_override_idx = if co == 0 { -1 } else { co - 1 };
            let cs = (r2.int_val >> 36) & 15;
            st.cadence_override_sched = if cs == 0 { -1 } else { cs - 1 };
        }
    }
    let out = st.render(ui);
    {
        let w .= ui.state_of(sid1);
        w.initialized = true;
        let f = match st.filter { All => 0, Active => 1, Paused => 2 };
        w.int_val = (st.selected_idx & 15)
            | ((f & 3) << 4)
            | ((st.paused_mask & 255) << 6)
            | ((st.ran_mask & 255) << 14)
            | ((st.draft_preset & 3) << 22)
            | ((st.draft_cadence & 3) << 24)
            | ((st.draft_tone & 7) << 26)
            | ((st.active_nav & 15) << 29)
            | ((if st.cadence_pop_open { 1 } else { 0 }) << 33)
            | ((if st.create_modal_open { 1 } else { 0 }) << 34)
            | ((if st.created_custom { 1 } else { 0 }) << 35)
            | ((if st.panel_open { 1 } else { 0 }) << 36);
        w.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        let co = if st.cadence_override_idx < 0 { 0 } else { st.cadence_override_idx + 1 };
        let cs = if st.cadence_override_sched < 0 { 0 } else { st.cadence_override_sched + 1 };
        w2.int_val = (st.skipped_mask & 0xFFFFFFFF) | ((co & 15) << 32) | ((cs & 15) << 36);
    }
    out
}
