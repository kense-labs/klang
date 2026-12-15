import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.ai_chat_spend;

fn spend_frame(
    s: kui_ai_chat_spend::AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_ai_chat_spend::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn push_mouse_event(
    ui: kui_ui::Ui&,
    kind: kui_ui::UiEventKind,
    x: f32,
    y: f32,
    button: i32 = 1,
) {
    ui.events.push(kui_ui::UiEvent {
        kind: kind,
        x: x,
        y: y,
        button: button,
        ..
    });
}

fn has_mounted_eid(ui: const kui_ui::Ui&, eid: u64) -> bool {
    for n in ui.nodes {
        if n.eid == eid { return true; }
    }
    false
}

// =========================================================================
// 1. Domain, Data & Formatting Parity (mirrors Rust unit tests 1:1)
// =========================================================================

fn test_domain_formatting_and_projection_parity() {
    // Parity with Rust `default_turns_and_formatters_work`
    let turns = kui_ai_chat_spend::sample_spend_turns();
    assert(turns.len == 2);

    var total: f64 = 0.0;
    var support_parts: i64 = 0;
    match turns[1] {
        Assistant a => {
            assert(a.id == "a-1");
            assert(a.kpis.len == 3);
            assert(a.kpis[0].value == "$48.2K");
            assert(a.sources.len == 2);
            assert(a.next.len == 3);
            match a.chart {
                Split sp => {
                    assert(sp.groups.len == 3);
                    assert(sp.alt_groups.len == 4);
                    for g in sp.groups {
                        total += kui_ai_chat_spend::group_total(g);
                    }
                    // Verify Support team has exact 2 segments (Haiku & mini + Sonnet 5.5)
                    for ag in sp.alt_groups {
                        if ag.name == "Support" {
                            support_parts = ag.parts.len;
                            assert(ag.parts[0].name == "Haiku & mini");
                            assert(ag.parts[1].name == "Sonnet 5.5");
                        }
                    }
                    let lbl, det, ok = kui_ai_chat_spend::compute_split_bar_focus(sp.groups, 0);
                    assert(ok);
                    assert(lbl == "Anthropic");
                    assert(det == "$37.3K · 77% of spend");
                },
                _ => { assert(false); },
            }
        },
        User _ => { assert(false); },
    }
    assert(abs(total - 48200.0) < 0.001);
    assert(support_parts == 2);

    // Formatters (1:1 parity with Rust `format_bar_top`, `format_spend_short`, `format_dollars_comma`)
    assert(kui_ai_chat_spend::format_bar_top(37300.0) == "$37k");
    assert(kui_ai_chat_spend::format_bar_top(7000.0) == "$7k");
    assert(kui_ai_chat_spend::format_bar_top(3900.0) == "$3.9k");
    assert(kui_ai_chat_spend::format_bar_top(420.0) == "$0.4k");

    assert(kui_ai_chat_spend::format_spend_short(37300.0) == "$37.3K");
    assert(kui_ai_chat_spend::format_spend_short(1250.0) == "$1.3K");
    assert(kui_ai_chat_spend::format_spend_short(850.0) == "$850");

    assert(kui_ai_chat_spend::format_dollars_comma(48200.0) == "$48,200");
    assert(kui_ai_chat_spend::format_dollars_comma(16300.0) == "$16,300");
    assert(kui_ai_chat_spend::format_dollars_comma(0.0) == "$0");

    assert(kui_ai_chat_spend::format_save_k_mo(16300.0, true) == "-$16.3K/mo");
    assert(kui_ai_chat_spend::format_save_k_mo(0.0, true) == "$0/mo");

    // Parity with Rust `plan_projection_tracks_levers_and_zeroes_to_baseline`
    let levers = kui_ai_chat_spend::sample_plan_levers();
    assert(levers.len == 3);
    let proj = kui_ai_chat_spend::compute_plan_projection(48200.0, 6, 0.08, levers);
    assert(abs(proj.monthly_save - 16300.0) < 1200.0);
    assert(proj.six_mo_save > 90000.0);
    assert(proj.baseline_k.len == 6 && proj.planned_k.len == 6);
    assert(proj.planned_k[5] < proj.baseline_k[5]);

    var zero_levers = levers;
    for i in 0..zero_levers.len { zero_levers[i].value = 0.0; }
    let flat = kui_ai_chat_spend::compute_plan_projection(48200.0, 6, 0.08, zero_levers);
    assert(abs(flat.monthly_save) < 0.001);
    assert(abs(flat.six_mo_save) < 0.001);
    for i in 0..6 {
        assert(abs(flat.baseline_k[i] - flat.planned_k[i]) < 0.001);
    }

    // Answer router coverage
    let ans_plan = kui_ai_chat_spend::build_spend_answer("Where can we save?");
    match ans_plan {
        Assistant a => {
            assert(a.id == "a-plan");
            match a.chart { Plan _ => {}, _ => { assert(false); } }
        },
        User _ => { assert(false); },
    }
    let ans_trend = kui_ai_chat_spend::build_spend_answer("Show the trend");
    match ans_trend {
        Assistant a => {
            assert(a.id == "a-trend");
            match a.chart { Trend tr => { assert(tr.labels.len == 8); }, _ => { assert(false); } }
        },
        User _ => { assert(false); },
    }
    let ans_teams = kui_ai_chat_spend::build_spend_answer("Which team spends most?");
    match ans_teams {
        Assistant a => {
            assert(a.id == "a-teams");
            match a.chart {
                Split sp => { assert(sp.alt_tab0 == "Teams" && sp.alt_tab1 == "Providers"); },
                _ => { assert(false); },
            }
        },
        User _ => { assert(false); },
    }
    let ans_rules = kui_ai_chat_spend::build_spend_answer("Turn this plan into routing rules");
    match ans_rules {
        Assistant a => {
            assert(a.id == "a-rules");
            assert(a.sources.len == 2 && a.sources[0] == "Usage API" && a.sources[1] == "Routing rules");
        },
        User _ => { assert(false); },
    }
}

// =========================================================================
// 2. Desktop (1280x760) & Mobile (390x760) Layout Parity
// =========================================================================

fn test_desktop_and_mobile_layout_parity() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_ai_chat_spend::new("ai-chat-spend");
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = kui_ai_chat_spend::key(base, "shell");

    // --- Desktop 1280x760 ---
    spend_frame(s, ui, dl, 1280.0, 760.0);

    // AppShellLayout.Inset with collapsed 48px left rail, NO flat top header bar, panel closed by default
    assert(s.shell.layout == kui::AppShellLayout.Inset);
    assert(s.shell.sidebar_collapsed);
    assert(!s.shell.panel_open);
    let flat_bar_b = ui.bounds_of(kui_ui::eid_child(shell_base, "flat-left-bar"));
    assert(flat_bar_b.size.width == 0.0 && flat_bar_b.size.height == 0.0);

    let page_b = ui.bounds_of(base);
    // Page starts directly after collapsed 48px rail (with ~8px Inset top margin, NOT 48px header!)
    assert(page_b.origin.x >= 46.0 && page_b.origin.x <= 60.0);
    assert(page_b.origin.y >= 4.0 && page_b.origin.y <= 14.0);
    assert(page_b.size.width > 1100.0);

    // Flush-left desktop output alignment: KPI row & pixel mark share X; prose starts +28px right of mark
    let mark_b = ui.bounds_of(kui_ai_chat_spend::turn_key(base, "pmark", "a-1"));
    let prose_b = ui.bounds_of(kui_ai_chat_spend::turn_key(base, "prose", "a-1"));
    let kpi0_b = ui.bounds_of(kui_ai_chat_spend::turn_idx_key(base, "kpi", "a-1", 0));
    let kpi1_b = ui.bounds_of(kui_ai_chat_spend::turn_idx_key(base, "kpi", "a-1", 1));
    let kpi2_b = ui.bounds_of(kui_ai_chat_spend::turn_idx_key(base, "kpi", "a-1", 2));
    assert(mark_b.size.width >= 15.0 && mark_b.size.height >= 15.0);
    assert(abs(kpi0_b.origin.x - mark_b.origin.x) < 1.5);
    assert(abs((prose_b.origin.x - mark_b.origin.x) - 28.0) < 1.5);

    // 3 KPIs laid out in 1 horizontal row on desktop
    assert(abs(kpi0_b.origin.y - kpi1_b.origin.y) < 1.0);
    assert(abs(kpi1_b.origin.y - kpi2_b.origin.y) < 1.0);
    assert(kpi1_b.origin.x > kpi0_b.origin.x + 100.0);
    assert(kpi2_b.origin.x > kpi1_b.origin.x + 100.0);

    // Initial copy & labels present on desktop
    assert(kui_ui::drawlist_has_text(dl, "Where does our AI spend go?"));
    assert(kui_ui::drawlist_has_text(dl, "$48.2K"));
    assert(kui_ui::drawlist_has_text(dl, "Anthropic"));
    assert(kui_ui::drawlist_has_text(dl, "Providers"));
    assert(kui_ui::drawlist_has_text(dl, "Teams"));

    // --- Mobile 390x760 ---
    spend_frame(s, ui, dl, 390.0, 760.0);
    let mob_page_b = ui.bounds_of(base);
    // Page fills full mobile width (no permanent desktop rail)
    assert(mob_page_b.origin.x <= 12.0);
    assert(mob_page_b.size.width >= 360.0);

    // Mobile drawer button present and opens drawer
    let mob_btn_id = kui_ui::eid_child(shell_base, "mobile-open");
    assert(ui.bounds_of(mob_btn_id).size.width > 0.0);

    // Pixel mark hidden on narrow mobile layout (not mounted in current frame's node tree)
    assert(!has_mounted_eid(ui, kui_ai_chat_spend::turn_key(base, "pmark", "a-1")));

    // 3 KPIs stacked 1 + 2 on mobile (card 0 full width above cards 1 & 2 side-by-side)
    let mk0 = ui.bounds_of(kui_ai_chat_spend::turn_idx_key(base, "kpi", "a-1", 0));
    let mk1 = ui.bounds_of(kui_ai_chat_spend::turn_idx_key(base, "kpi", "a-1", 1));
    let mk2 = ui.bounds_of(kui_ai_chat_spend::turn_idx_key(base, "kpi", "a-1", 2));
    assert(mk0.size.width > mk1.size.width * 1.5);
    assert(mk1.origin.y > mk0.origin.y + mk0.size.height - 1.0);
    assert(abs(mk1.origin.y - mk2.origin.y) < 1.0);
    assert(mk2.origin.x > mk1.origin.x + 80.0);

    // Provider name text labels hidden beside logos on mobile Split card
    assert(!kui_ui::drawlist_has_text(dl, "OpenAI"));
    assert(!kui_ui::drawlist_has_text(dl, "Google"));

    // Work panel stays hidden on <860px mobile even if panel_open = true
    s.open_artifact(kui_ai_chat_spend::SpendArtifactKind.UsageApi);
    spend_frame(s, ui, dl, 390.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Usage API · November"));

    // Clicking mobile drawer button opens mobile sidebar drawer with spend nav groups
    assert(kui_ui::click_eid(ui, mob_btn_id));
    spend_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "AI spend in November"));
    assert(kui_ui::drawlist_has_text(dl, "Q3 launch messaging"));
}

// =========================================================================
// 3. Split Chart: Providers/Teams Toggle, Hover Tooltip, Click-to-Ask
// =========================================================================

fn test_split_providers_teams_hover_and_pick_ask() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_ai_chat_spend::new("ai-chat-spend").with_standalone(true);
    let base = kui_ui::eid_hash(s.id_str);
    spend_frame(s, ui, dl, 1100.0, 900.0);

    // Initially Providers tab on a-1
    assert(kui_ui::drawlist_has_text(dl, "Anthropic"));
    assert(!kui_ui::drawlist_has_text(dl, "Platform"));

    // Switch Turn a-1 to Teams via segmented pill tab 1
    let tab1 = kui_ai_chat_spend::turn_idx_key(base, "sp-tab", "a-1", 1);
    assert(kui_ui::click_eid(ui, tab1));
    spend_frame(s, ui, dl, 1100.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Platform"));
    assert(kui_ui::drawlist_has_text(dl, "Product"));
    assert(kui_ui::drawlist_has_text(dl, "Growth"));
    assert(kui_ui::drawlist_has_text(dl, "Support"));

    // Hover bar 0 ("Platform") -> opens rich floating tooltip with model rows + comma Total
    let bar0 = kui_ai_chat_spend::turn_idx_key(base, "pbar", "a-1", 0);
    assert(kui_ui::hover_eid(ui, bar0));
    spend_frame(s, ui, dl, 1100.0, 900.0);
    assert(s.has_hovered_point && s.hovered_idx == 0);
    assert(kui_ui::drawlist_has_text(dl, "Opus 5.5"));
    assert(kui_ui::drawlist_has_text(dl, "$13.8K"));
    assert(kui_ui::drawlist_has_text(dl, "Total"));
    assert(kui_ui::drawlist_has_text(dl, "$19,400"));

    // Switch back to Providers (tab 0) -> per-turn independence test
    let tab0 = kui_ai_chat_spend::turn_idx_key(base, "sp-tab", "a-1", 0);
    assert(kui_ui::click_eid(ui, tab0));
    spend_frame(s, ui, dl, 1100.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Anthropic"));

    // Click bar 0 ("Anthropic") -> opens inline pick ask box + emits SelectChartPart
    assert(kui_ui::click_eid(ui, bar0));
    spend_frame(s, ui, dl, 1100.0, 900.0);
    assert(s.active_pick.active && s.active_pick.ask_open && s.active_pick.is_bar);
    assert(s.events.len == 1);
    match s.events[0] {
        SelectChartPart sp => {
            assert(sp.focus.label == "Anthropic");
            assert(sp.focus.detail == "$37.3K · 77% of spend");
        },
        _ => { assert(false); },
    }
    assert(ui.is_focused(s.pick_editor.id));
    assert(kui_ui::drawlist_has_text(dl, "$37.3K · 77% of spend"));

    // Type question into inline pick box and submit via Return
    kui_ui::type_text(ui, "Why is Opus so high?");
    spend_frame(s, ui, dl, 1100.0, 900.0);
    assert(s.pick_editor.value == "Why is Opus so high?");
    kui_ui::press_key(ui, "Return");
    spend_frame(s, ui, dl, 1100.0, 900.0);

    assert(!s.active_pick.active);
    assert(s.turns.len == 4);
    assert(s.events.len == 1);
    match s.events[0] {
        Ask ak => {
            assert(ak.question == "Why is Opus so high?");
            assert(ak.has_focus && ak.focus.label == "Anthropic");
        },
        _ => { assert(false); },
    }
    // Verify quoted user turn + focused assistant response
    match s.turns[2] {
        User u => { assert(u.has_quote && u.quote == "Anthropic · $37.3K · 77% of spend"); },
        Assistant _ => { assert(false); },
    }
    match s.turns[3] {
        Assistant a => { assert(kui::contains_ci(a.id, "focus")); },
        User _ => { assert(false); },
    }
}

// =========================================================================
// 4. Plan Card: Real Slider Drag & Keyboard, Switch, Rolling Value, Apply
// =========================================================================

fn test_plan_sliders_drag_keyboard_switch_and_apply() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_ai_chat_spend::new("ai-chat-spend").with_standalone(true);
    let _ = s.ask("Where can we save?", true);
    let base = kui_ui::eid_hash(s.id_str);

    // Tall viewport so Plan card is in bounds without needing scroll
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    assert(s.turns.len == 4);
    let plan_tid: u8[..24] = match s.turns[3] { Assistant a => a.id, User _ => [] };
    // Two Role.Slider controls for the two Range levers
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Slider) == 2);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Switch) == 1);
    assert(kui_ui::drawlist_has_text(dl, "$16.3K/mo"));
    assert(kui_ui::drawlist_has_text(dl, "$103K"));
    // Vertical gradient forecast chart emits path vertices
    assert(dl.vertices.len > 0);

    // --- Real pointer drag on slider 0 ("Route routine steps to Sonnet 5.5") ---
    let s0_id = kui_ai_chat_spend::slider_eid(base, plan_tid, 0);
    let s0_b = ui.bounds_of(s0_id);
    assert(s0_b.size.width > 120.0);

    // MouseDown at 25% of slider track (max_pct=80 => 20%)
    let cy = s0_b.origin.y + s0_b.size.height * 0.5;
    let x_25 = s0_b.origin.x + s0_b.size.width * 0.25;
    push_mouse_event(ui, kui_ui::UiEventKind.MouseDown, x_25, cy, 1);
    ui.mouse_down_left = true;
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(s.dragging_slider && s.dragging_slider_idx == 0);
    assert(s.events.len >= 1);
    match s.events[0] {
        AdjustLever al => { assert(al.id == "sonnet-routing" && abs(al.value - 20.0) < 0.01); },
        _ => { assert(false); },
    }

    // Continuous MouseMove drag to 75% (max_pct=80 => 60%) and MouseUp
    let x_75 = s0_b.origin.x + s0_b.size.width * 0.75;
    push_mouse_event(ui, kui_ui::UiEventKind.MouseMove, x_75, cy, 1);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    push_mouse_event(ui, kui_ui::UiEventKind.MouseUp, x_75, cy, 1);
    ui.mouse_down_left = false;
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(!s.dragging_slider);

    // Verify lever 0 updated to 60%
    match s.turns[3] {
        Assistant a => {
            match a.chart {
                Plan pl => { assert(abs(pl.levers[0].value - 60.0) < 0.01); },
                _ => { assert(false); },
            }
        },
        User _ => { assert(false); },
    }

    // --- Keyboard Left/Right/Home/End on focused Role.Slider ---
    assert(ui.is_focused(s0_id));
    kui_ui::press_key(ui, "Right");
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    match s.turns[3] {
        Assistant a => {
            match a.chart {
                Plan pl => { assert(abs(pl.levers[0].value - 65.0) < 0.01); },
                _ => { assert(false); },
            }
        },
        User _ => { assert(false); },
    }

    kui_ui::press_key(ui, "Left");
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    match s.turns[3] {
        Assistant a => {
            match a.chart {
                Plan pl => { assert(abs(pl.levers[0].value - 60.0) < 0.01); },
                _ => { assert(false); },
            }
        },
        User _ => { assert(false); },
    }

    kui_ui::press_key(ui, "End");
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    match s.turns[3] {
        Assistant a => {
            match a.chart {
                Plan pl => { assert(abs(pl.levers[0].value - 80.0) < 0.01); },
                _ => { assert(false); },
            }
        },
        User _ => { assert(false); },
    }

    // Zero all 3 levers -> verifies "$0/mo" (never "-$0.0K/mo") and "$0" 6-mo savings
    kui_ui::press_key(ui, "Home");
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    let s1_id = kui_ai_chat_spend::slider_eid(base, plan_tid, 1);
    ui.set_focus(s1_id, true);
    kui_ui::press_key(ui, "Home");
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    let sw_id = kui_ai_chat_spend::switch_eid(base, plan_tid, 2);
    assert(kui_ui::click_eid(ui, sw_id));
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    assert(kui_ui::drawlist_has_text(dl, "$0/mo"));
    assert(!kui_ui::drawlist_has_text(dl, "-$0.0K/mo"));

    // Re-enable switch and restore slider 0 to End (80%) then click "Turn into rules"
    assert(kui_ui::click_eid(ui, sw_id));
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    ui.set_focus(s0_id, true);
    kui_ui::press_key(ui, "End");
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    let apply_id = kui_ai_chat_spend::turn_key(base, "apply-plan", plan_tid);
    assert(kui_ui::click_eid(ui, apply_id));
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    // Plan turn preserved, plus quoted user turn + a-rules assistant turn appended
    assert(s.turns.len == 6);
    assert(s.shell.panel_open && s.has_artifact && s.artifact_kind == kui_ai_chat_spend::SpendArtifactKind.RoutingRules);
    assert(s.toast_msg == "Staged 3 routing rules in model-routing.toml");

    var saw_apply = false;
    var saw_ask = false;
    for ev in s.events {
        match ev {
            ApplyPlan ap => { saw_apply = true; assert(ap.monthly_savings > 12000.0); },
            Ask ak => { saw_ask = true; assert(ak.question == "Turn this plan into routing rules"); },
            _ => {},
        }
    }
    assert(saw_apply && saw_ask);

    match s.turns[4] {
        User u => { assert(u.has_quote); },
        Assistant _ => { assert(false); },
    }
    match s.turns[5] {
        Assistant a => { assert(kui::contains_ci(a.id, "rules") && a.sources.len == 2 && a.sources[1] == "Routing rules"); },
        User _ => { assert(false); },
    }
}

// =========================================================================
// 5. Trend Chart: Gradient Area, Week-Range Drag Brush, Zoom, Keyboard
// =========================================================================

fn test_trend_week_range_brush_zoom_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_ai_chat_spend::new("ai-chat-spend").with_standalone(true);
    let _ = s.ask("Show the trend", true);
    let base = kui_ui::eid_hash(s.id_str);
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    assert(kui_ui::drawlist_has_text(dl, "All 8W"));
    assert(kui_ui::drawlist_has_text(dl, "Last 4W"));
    assert(dl.vertices.len > 0);

    let trend_tid: u8[..24] = match s.turns[3] { Assistant a => a.id, User _ => [] };
    // Drag across Trend plot from W43 (col 3) to W46 (col 6)
    let plot_id = kui_ai_chat_spend::turn_key(base, "sp-tr-plot", trend_tid);
    let pb = ui.bounds_of(plot_id);
    assert(pb.size.width > 200.0 && pb.size.height >= 150.0);

    let y_mid = pb.origin.y + pb.size.height * 0.5;
    let x_col3 = pb.origin.x + pb.size.width * (3.0 / 7.0);
    let x_col6 = pb.origin.x + pb.size.width * (6.0 / 7.0);

    push_mouse_event(ui, kui_ui::UiEventKind.MouseDown, x_col3, y_mid, 1);
    ui.mouse_down_left = true;
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(s.dragging_pick && s.active_pick.active && !s.active_pick.ask_open);
    assert(s.active_pick.from_idx == 3 && s.active_pick.to_idx == 3);

    push_mouse_event(ui, kui_ui::UiEventKind.MouseMove, x_col6, y_mid, 1);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(s.active_pick.from_idx == 3 && s.active_pick.to_idx == 6);

    push_mouse_event(ui, kui_ui::UiEventKind.MouseUp, x_col6, y_mid, 1);
    ui.mouse_down_left = false;
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(!s.dragging_pick && s.active_pick.active && s.active_pick.ask_open);
    assert(s.events.len == 1);
    match s.events[0] {
        SelectChartPart sp => {
            assert(sp.focus.from_idx == 3 && sp.focus.to_idx == 6);
            assert(sp.focus.label == "W43 – W46");
        },
        _ => { assert(false); },
    }
    assert(kui_ui::drawlist_has_text(dl, "W43 – W46"));

    // Click inline pick submit button (with empty input -> uses default focus question)
    let sub_btn = kui_ai_chat_spend::key(base, "pick-ask-submit");
    assert(kui_ui::click_eid(ui, sub_btn));
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(!s.active_pick.active);
    assert(s.turns.len == 6);
    match s.turns[4] {
        User u => { assert(u.has_quote && u.text == "What drives W43 – W46 spend?"); },
        Assistant _ => { assert(false); },
    }

    // Test All 8W -> Last 4W switch on Trend turn
    let r1 = kui_ai_chat_spend::turn_idx_key(base, "sp-rng", trend_tid, 1);
    assert(kui_ui::click_eid(ui, r1));
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(kui_ui::drawlist_has_text(dl, "W44"));
    assert(!kui_ui::drawlist_has_text(dl, "W40"));

    // Mobile narrow hides All 8W / Last 4W switcher
    spend_frame(s, ui, dl, 390.0, 1800.0);
    assert(!kui_ui::drawlist_has_text(dl, "All 8W"));

    // Keyboard range selection on latest Trend chart
    var s2 = kui_ai_chat_spend::new("ai-chat-spend-kb").with_standalone(true);
    let _ = s2.ask("Show the trend", true);
    spend_frame(s2, ui, dl, 1100.0, 1800.0);
    ui.clear_focus();
    s2.keyboard_point = 2;
    kui_ui::press_key(ui, "Return");
    spend_frame(s2, ui, dl, 1100.0, 1800.0);
    assert(s2.active_pick.active && !s2.active_pick.ask_open && s2.active_pick.anchor == 2);
    kui_ui::press_key(ui, "Right");
    spend_frame(s2, ui, dl, 1100.0, 1800.0);
    assert(s2.active_pick.from_idx == 2 && s2.active_pick.to_idx == 3);
    kui_ui::press_key(ui, "Return");
    spend_frame(s2, ui, dl, 1100.0, 1800.0);
    assert(s2.active_pick.ask_open && ui.is_focused(s2.pick_editor.id));
}

// =========================================================================
// 6. Composer: Multiline, Floating Popovers (Zero Shift), Attachments, Voice
// =========================================================================

fn test_composer_multiline_popovers_attachments_voice_and_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_ai_chat_spend::new("ai-chat-spend").with_standalone(true);
    let base = kui_ui::eid_hash(s.id_str);
    let comp_card_id = kui_ai_chat_spend::key(base, "spc-composer-card");
    spend_frame(s, ui, dl, 1100.0, 760.0);

    let y_base = ui.bounds_of(comp_card_id).origin.y;
    assert(y_base > 500.0);

    // '/' focuses persistent multiline composer
    kui_ui::press_key(ui, "/");
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(ui.is_focused(s.composer_editor.id));

    // Shift+Return inserts newline WITHOUT submitting
    kui_ui::type_text(ui, "Line 1");
    spend_frame(s, ui, dl, 1100.0, 760.0);
    kui_ui::press_key(ui, "Return", true);
    spend_frame(s, ui, dl, 1100.0, 760.0);
    kui_ui::type_text(ui, "Line 2");
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.turns.len == 2);
    assert(s.composer_editor.value == "Line 1\nLine 2");

    // Bare Return submits, appends turns, clears composer, emits Ask
    kui_ui::press_key(ui, "Return");
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.turns.len == 4);
    assert(s.composer_editor.value.len == 0);
    assert(s.events.len == 1);
    match s.events[0] {
        Ask ak => { assert(ak.question == "Line 1\nLine 2"); },
        _ => { assert(false); },
    }

    // Floating Add popover NEVER shifts composer card Y coordinate
    let y_before_pop = ui.bounds_of(comp_card_id).origin.y;
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "spc-plus-btn")));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.open_menu == kui_ai_chat_spend::ComposerMenu.Add);
    assert(abs(ui.bounds_of(comp_card_id).origin.y - y_before_pop) < 0.5);

    // Attach Claude then OpenAI -> preserves insertion order
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_spend::key(base, "spc-add"), 0)));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "spc-plus-btn")));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_spend::key(base, "spc-add"), 1)));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.attachments.len == 2 && s.attachments[0] == "Claude" && s.attachments[1] == "OpenAI");

    // Remove first attachment -> only OpenAI remains
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_spend::key(base, "spc-att-rm"), 0)));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.attachments.len == 1 && s.attachments[0] == "OpenAI");

    // Approval popover: floats without shifting composer, switches to Full autonomy
    let y_att = ui.bounds_of(comp_card_id).origin.y;
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "spc-approval-btn")));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.open_menu == kui_ai_chat_spend::ComposerMenu.Approval);
    assert(abs(ui.bounds_of(comp_card_id).origin.y - y_att) < 0.5);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_spend::key(base, "spc-pol"), 2)));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.approval_mode == kui_ai_chat_spend::SpendApprovalMode.FullAutonomy);
    assert(kui_ui::drawlist_has_text(dl, "Full autonomy"));

    // Model popover: switches to Claude Opus 4.7
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "spc-model-btn")));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.open_menu == kui_ai_chat_spend::ComposerMenu.Model);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_spend::key(base, "spc-mdl"), 2)));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.selected_model == 2);
    assert(kui_ui::drawlist_has_text(dl, "Claude Opus 4.7"));

    // Voice dictation: live timer advances 0:00 -> 0:02, Done inserts transcript
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "spc-mic-btn")));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.recording && kui_ui::drawlist_has_text(dl, "0:00"));
    kui_ui::set_test_clock(true, 102.3);
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "0:02"));
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "spc-rec-done")));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(!s.recording && s.composer_editor.value == "Where can we save on Opus runs?");

    // Escape closes open composer menu
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "spc-plus-btn")));
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.open_menu == kui_ai_chat_spend::ComposerMenu.Add);
    ui.clear_focus();
    kui_ui::press_key(ui, "Escape");
    spend_frame(s, ui, dl, 1100.0, 760.0);
    assert(s.open_menu == kui_ai_chat_spend::ComposerMenu.None);
}

// =========================================================================
// 7. Motion: Streaming Lifecycle, Regenerate, Rolling Value, Reduced Motion, Toast
// =========================================================================

fn test_streaming_motion_reduced_motion_and_toast_lifecycle() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_ai_chat_spend::new("ai-chat-spend").with_standalone(true);
    let base = kui_ui::eid_hash(s.id_str);
    spend_frame(s, ui, dl, 1100.0, 1200.0);

    // Ask with motion enabled -> starts streaming in thinking phase (<260ms)
    let _ = s.ask("Where can we save?", false);
    spend_frame(s, ui, dl, 1100.0, 1200.0);
    assert(s.streaming_active);
    assert(ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Reading your usage…"));

    // Mid-stream (~550ms) -> partial prose with caret "▍"
    kui_ui::set_test_clock(true, 10.55);
    spend_frame(s, ui, dl, 1100.0, 1200.0);
    assert(s.streaming_active);
    assert(kui_ui::drawlist_has_text(dl, "▍"));

    // Finish stream (>=1.2s) -> streaming completes and Plan card mounts
    kui_ui::set_test_clock(true, 11.35);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(!s.streaming_active);
    assert(kui_ui::drawlist_has_text(dl, "Turn into rules"));

    // Pro rolling value animates when lever changes, then settles cleanly
    let plan_tid: u8[..24] = match s.turns[3] { Assistant a => a.id, User _ => [] };
    let _ = s.set_lever_value(plan_tid, 0, 20.0);
    kui_ui::set_test_clock(true, 11.40);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(ui.needs_redraw);
    kui_ui::set_test_clock(true, 13.5);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    // Re-frame after settling
    kui_ui::set_test_clock(true, 13.6);
    spend_frame(s, ui, dl, 1100.0, 1800.0);

    // Regenerate on a-1 re-streams (does NOT emit fake toast) and emits Regenerate
    let regen_id = kui_ai_chat_spend::turn_key(base, "act-regen", "a-1");
    assert(kui_ui::click_eid(ui, regen_id));
    kui_ui::set_test_clock(true, 13.65);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(s.streaming_active && s.stream_turn_id == "a-1");
    assert(s.toast_msg.len == 0);
    assert(s.events.len == 1);
    match s.events[0] {
        Regenerate rg => { assert(rg.turn_id == "a-1"); },
        _ => { assert(false); },
    }
    kui_ui::set_test_clock(true, 15.0);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(!s.streaming_active);

    // Timed toast fades in on Copy and auto-dismisses after 2.6s
    let copy_id = kui_ai_chat_spend::turn_key(base, "act-copy", "a-1");
    assert(kui_ui::click_eid(ui, copy_id));
    kui_ui::set_test_clock(true, 15.05);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(s.toast_msg == "Copied summary to clipboard");
    kui_ui::set_test_clock(true, 15.30);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(kui_ui::drawlist_has_text(dl, "Copied summary to clipboard"));
    kui_ui::set_test_clock(true, 18.5);
    spend_frame(s, ui, dl, 1100.0, 1800.0);
    assert(!kui_ui::drawlist_has_text(dl, "Copied summary to clipboard"));

    // Reduced-motion mode completes streaming immediately on ask
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 20.0);
    let _ = s.ask("Show the trend", true);
    spend_frame(s, ui, dl, 1100.0, 2200.0);
    assert(!s.streaming_active);
    assert(kui_ui::drawlist_has_text(dl, "All 8W"));
}

// =========================================================================
// 8. Clipboard, SQL Fold, Like, Work Panel, Empty/Loading, Chinese & Session Isolation
// =========================================================================

fn test_clipboard_sql_like_panel_empty_loading_localization_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_ai_chat_spend::new("ai-chat-spend");
    let base = kui_ui::eid_hash(s.id_str);
    spend_frame(s, ui, dl, 1280.0, 1200.0);

    // Copy answer writes prose to clipboard and emits CopyAnswer
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::turn_key(base, "act-copy", "a-1")));
    spend_frame(s, ui, dl, 1280.0, 1200.0);
    assert(ui.clipboard_buf.len > 20);
    assert(s.events.len == 1);
    match s.events[0] {
        CopyAnswer ca => { assert(ca.turn_id == "a-1"); },
        _ => { assert(false); },
    }

    // Expand SQL & methodology fold and copy SQL
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::turn_key(base, "sql-btn", "a-1")));
    spend_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui_ui::drawlist_has_text(dl, "Usage telemetry query · billed input/cache/output rates"));
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::turn_key(base, "copy-sql", "a-1")));
    spend_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui::contains_ci(ui.clipboard_buf, "SELECT provider"));

    // Like toggles liked flag and emits Feedback
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::turn_key(base, "act-like", "a-1")));
    spend_frame(s, ui, dl, 1280.0, 1200.0);
    match s.turns[1] {
        Assistant a => { assert(a.liked); },
        User _ => { assert(false); },
    }
    assert(s.events.len == 1);
    match s.events[0] {
        Feedback fb => { assert(fb.turn_id == "a-1" && fb.liked); },
        _ => { assert(false); },
    }

    // Source pill 1 ("Billing") opens inspector on BillingInvoice and emits OpenSource
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::turn_idx_key(base, "src", "a-1", 1)));
    spend_frame(s, ui, dl, 1280.0, 1200.0);
    assert(s.shell.panel_open && s.artifact_kind == kui_ai_chat_spend::SpendArtifactKind.BillingInvoice);
    assert(kui_ui::drawlist_has_text(dl, "Anthropic Enterprise"));
    assert(kui_ui::drawlist_has_text(dl, "Due Dec 1"));
    assert(s.events.len == 1);
    match s.events[0] {
        OpenSource os => { assert(os.source == "Billing"); },
        _ => { assert(false); },
    }

    // Work panel Copy CSV writes CSV to clipboard
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::key(base, "sp-art-copy")));
    spend_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui::contains_ci(ui.clipboard_buf, "Anthropic,37300"));

    // Download ledger opens UsageApi and emits ExportLedger
    assert(kui_ui::click_eid(ui, kui_ai_chat_spend::turn_key(base, "act-dl", "a-1")));
    spend_frame(s, ui, dl, 1280.0, 1200.0);
    assert(s.artifact_kind == kui_ai_chat_spend::SpendArtifactKind.UsageApi);
    assert(kui_ui::drawlist_has_text(dl, "Usage API · November"));
    assert(s.events.len == 1);
    match s.events[0] {
        ExportLedger el => { assert(el.turn_id == "a-1"); },
        _ => { assert(false); },
    }

    // Empty starter state & clicking starter chip starts conversation
    s.set_empty(true);
    spend_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Ask about spend, models or teams"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_spend::key(base, "starter"), 1)));
    spend_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.empty && s.turns.len == 4);

    // Loading skeleton state
    s.set_loading(true);
    spend_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "$48.2K"));
    s.set_loading(false);

    // Chinese localization
    ui.chinese = true;
    spend_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "询问 AI 成本、模型占比或团队用量…"));
    ui.chinese = false;

    // Session isolation via demo(ui) across preview_slot 0 and preview_slot 1
    var ui0 = kui_ui::Ui { reduced_motion: true, preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { reduced_motion: true, preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);
    demo_frame(ui0, dl0, 1280.0, 900.0);
    demo_frame(ui1, dl1, 1280.0, 900.0);

    // Switch slot 0 to Teams tab; slot 1 must remain on Providers!
    let demo_base = kui_ui::eid_hash("ai-chat-spend");
    assert(kui_ui::click_eid(ui0, kui_ai_chat_spend::turn_idx_key(demo_base, "sp-tab", "a-1", 1)));
    demo_frame(ui0, dl0, 1280.0, 900.0);
    demo_frame(ui1, dl1, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl0, "Platform"));
    assert(!kui_ui::drawlist_has_text(dl1, "Platform"));
    assert(kui_ui::drawlist_has_text(dl1, "Anthropic"));
}
