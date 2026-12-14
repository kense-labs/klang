// Rust KpiBoardBlock, KpiInteractiveSeries and ScrubReadoutOverlay reference cases.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.kpi_board;
import kui.components.pro_series;

fn draw_kpis(st: kui_kpi_board::KpiBoardBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, 1440.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_kpi_reference_series_totals_and_units() {
    let counts: i64[4] = [14,30,26,24];
    let volumes: f64[4] = [34000.0,149350.0,446000.0,1561000.0];
    let prev: f64[4] = [28210.0,120920.0,361200.0,1179000.0];
    let sales: f64[4] = [104.0,370.0,1201.0,3703.0];
    for i in 0..4 {
        let b = kui_kpi_board::board_data_for(i);
        assert(b.dates.len == counts[i] && b.overview.current.len == counts[i] && b.focus.current.len == counts[i]);
        for stat in b.stats { assert(stat.series.len == counts[i]); }
        assert(kui_kpi_board::sum_finite(b.overview.current) == volumes[i]);
        assert(kui_kpi_board::sum_finite(b.overview.previous) == prev[i]);
        assert(kui_kpi_board::sum_finite(b.focus.current) == sales[i]);
        assert(b.focus.unit_for_count(1.0) == "license" && b.focus.unit_for_count(2.0) == "licenses");
    }
    let data = kui_kpi_board::board_data_for(1);
    var metric = data.stats[2];
    assert(metric.average_mode && metric.lower_is_better);
    metric.series = [1.0,sqrt(-1.0),3.0];
    assert(metric.aggregate_value() == 2.0);
    metric.average_mode = false;
    assert(metric.aggregate_value() == 4.0);
    let pct, good, ok = kui_kpi_board::compute_delta(2.0,4.0,true);
    assert(ok && good && pct == -50.0);
    let _,_,valid = kui_kpi_board::compute_delta(2.0,0.0,true);
    assert(!valid);
}

fn test_kpi_geometry_and_breakpoints() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_kpi_board::new();
    let base = kui_ui::eid_hash(st.id_str);
    let first = kui_ui::eid_child(base,"mrr");
    let overview = kui_ui::eid_child(base,"overview");
    let focus = kui_ui::eid_child(base,"focus");
    draw_kpis(st,ui,dl);
    assert(ui.bounds_of(first).origin.x == 32.0 && ui.bounds_of(first).origin.y == 80.0);
    assert(ui.bounds_of(first).size.height == 196.0 && abs(ui.bounds_of(first).size.width-269.0) < 0.5);
    assert(ui.bounds_of(overview).origin.y == 288.0 && ui.bounds_of(overview).size.height == 317.0);
    assert(ui.bounds_of(focus).origin.x == 576.0 && ui.bounds_of(focus).size.width == 286.0);
    assert(kui_ui::drawlist_has_text(dl,"$149.3k") && kui_ui::drawlist_has_text(dl,"1,319") && kui_ui::drawlist_has_text(dl,"370 licenses"));
    draw_kpis(st,ui,dl,760.0);
    assert(ui.bounds_of(overview).size.width == 696.0 && ui.bounds_of(focus).origin.y == 617.0);
    draw_kpis(st,ui,dl,390.0);
    assert(ui.bounds_of(first).origin.y == 72.0 && ui.bounds_of(first).size.width == 358.0);
    assert(ui.bounds_of(overview).origin.y == 684.0 && ui.bounds_of(focus).origin.y > ui.bounds_of(overview).bottom());
    st.loading = true;
    draw_kpis(st,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Gross volume"));
    st.loading = false;
    st.with_data([]);
    draw_kpis(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"No KPI metrics yet"));
}

fn test_kpi_mouse_inspection_keyboard_and_segments() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_kpi_board::new();
    let base = kui_ui::eid_hash(st.id_str);
    draw_kpis(st,ui,dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 320.0, y: 487.0, .. }, "");
    draw_kpis(st,ui,dl);
    assert(st.inspect_day == 16 && kui_ui::drawlist_has_text(dl,"Nov 11"));
    assert(kui_ui::drawlist_has_text(dl,"$4,980") && kui_ui::drawlist_has_text(dl,"$4,120"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,30)));
    draw_kpis(st,ui,dl);
    assert(st.selected_stat == 0 && st.inspect_day == -1);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 91.0, y: 223.0, .. }, "");
    draw_kpis(st,ui,dl);
    assert(st.hover_stat == 0 && st.hover_index == 5 && kui_ui::drawlist_has_text(dl,"Oct 31"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,21)));
    draw_kpis(st,ui,dl);
    assert(st.event == kui_kpi_board::KpiBoardEvent.SegmentChanged && kui_ui::drawlist_has_text(dl,"$86.6k"));
    assert(kui_ui::drawlist_has_text(dl,"370 licenses"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,10)));
    draw_kpis(st,ui,dl);
    assert(st.event == kui_kpi_board::KpiBoardEvent.RangeChanged && st.hover_index == -1 && st.inspect_day == -1);
    assert(kui_ui::drawlist_has_text(dl,"$13.51k") && kui_ui::drawlist_has_text(dl,"$19.7k"));
    kui_ui::press_key(ui,"Left");
    draw_kpis(st,ui,dl);
    assert(st.event == kui_kpi_board::KpiBoardEvent.DayInspected && st.inspect_day == 13 && kui_ui::drawlist_has_text(dl,"$1,670"));
    kui_ui::press_key(ui,"Home");
    draw_kpis(st,ui,dl);
    assert(st.inspect_day == 0);
    kui_ui::press_key(ui,"Right");
    draw_kpis(st,ui,dl);
    assert(st.inspect_day == 1);
    kui_ui::press_key(ui,"Escape");
    draw_kpis(st,ui,dl);
    assert(st.inspect_day == -1);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"setup")));
    draw_kpis(st,ui,dl);
    assert(st.event == kui_kpi_board::KpiBoardEvent.SetupClicked);
    assert(kui_ui::click_id(ui,"kpi-board-action"));
    draw_kpis(st,ui,dl);
    assert(st.event == kui_kpi_board::KpiBoardEvent.ActionClicked && kui_ui::drawlist_has_text(dl,"Opening full license analytics"));
}

fn test_kpi_curve_morph_interruption_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,32.0);
    var st = kui_kpi_board::new();
    draw_kpis(st,ui,dl);
    let initial = dl.vertices.len;
    kui_ui::advance_test_clock(0.8);
    draw_kpis(st,ui,dl);
    assert(dl.vertices.len > initial);
    st.set_range(0);
    draw_kpis(st,ui,dl);
    assert(st.plots[3].source.len == 14 && st.plots[3].source[0] == 3820.0 && st.plots[3].source[13] == 6210.0);
    kui_ui::advance_test_clock(0.06);
    let midway = kui_series::morph(st.plots[3],ui,st.boards[0].overview.current);
    assert(midway[0] > 1980.0 && midway[0] < 3820.0);
    st.set_range(2);
    draw_kpis(st,ui,dl);
    assert(st.plots[3].source.len == 26 && abs(st.plots[3].source[0]-midway[0]) < 0.001);
    ui.reduced_motion = true;
    let immediate = kui_series::morph(st.plots[3],ui,st.boards[3].overview.current);
    assert(immediate.len == 24 && immediate[0] == 45200.0);
    kui_ui::set_test_clock(false);
}
