// AskYourData — Host-driven question-to-SQL workflow with syntax-colored SQL drawer,
// GPU vector Bars / Lines / Table switcher, interactive readout, and AI insight.
// Direct pure-K port of upstream KUI `registry/src/components/ask_your_data.rs`
// and `apps/story/src/extra_story/inputs.rs` ("ask-your-data").

namespace kui_ask_your_data;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

struct AskDataSeries {
    name: const u8[:],
    count: i64,
    values: f32[12],
}

struct AskDataResult {
    title: const u8[:],
    subtitle: const u8[:],
    category_label: const u8[:],
    cat_count: i64,
    series_count: i64,
    row_count: i64,
    duration_ms: i64,
    insight: const u8[:],
}

enum AskDataStatus {
    Idle,
    WritingSql,
    RunningQuery,
    Ready,
    Stopped,
    Failed,
}

enum AskDataView {
    Bars,
    Lines,
    Table,
}

enum AskDataLegend {
    Auto,
    Sum,
    Last,
    None,
}

struct AskDataPresentation {
    view: AskDataView,
    legend: AskDataLegend,
    stacked: bool,
    fmt_kind: i64, // 0=int, 1=$Xk, 2=X.X%
}

enum AskDataEvent {
    GenerateSql,
    RunQuery,
    Cancelled,
}

enum AskSample {
    Signups,
    Revenue,
    Churn,
}

struct AskYourData {
    id_str: const u8[:],
    source: const u8[:],
    dialect: const u8[:],
    sample: AskSample = AskSample.Signups,
    status: AskDataStatus = AskDataStatus.Ready,
    view: AskDataView = AskDataView.Bars,
    stacked: bool = true,
    sql_open: bool = false,
    selected: i64 = 11,
    inspecting: bool = true,
    copied: bool = false,
    fail_next: bool = false,
    run_start: f64 = -1.0,
    sql_reveal: kui_ui::Slide,
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn eid_ci(p: u64, name: const u8[:], i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(p, name), i)
}

fn bmark(ui: kui_ui::Ui&, name: const u8[:], sz: f32, col: kgpui::Hsla) -> kui_ui::El {
    let m, _ = kui::infer_app_brand(name);
    kui::brand_mark_el(ui, m, sz, col)
}

fn ui_btn(ui: kui_ui::Ui&, id_v: u64, label: const u8[:], style_kind: kui::ProBtnStyle, h_px: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let pad_x = if h_px <= 29.0 { 9.0 } else { 12.0 };
    let fs = if h_px <= 29.0 { 12.0 } else { 13.0 };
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
        .id_u64(id_v)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(h_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap());
    if bc.a > 0.001 {
        el = el.border_1().border_color(bc);
    }
    el
}

fn new(id_str: const u8[:]) -> AskYourData {
    AskYourData {
        id_str: id_str,
        source: "analytics",
        dialect: "PostgreSQL",
        sample: AskSample.Signups,
        status: AskDataStatus.Ready,
        view: AskDataView.Bars,
        stacked: true,
        sql_open: false,
        selected: 11,
        inspecting: true,
        copied: false,
        fail_next: false,
        run_start: -1.0,
        sql_reveal: kui_ui::slide_new(0.0),
    }
}

fn sample_to_i64(s: AskSample) -> i64 {
    match s {
        Signups => 0,
        Revenue => 1,
        Churn => 2,
    }
}

fn sample_from_i64(v: i64) -> AskSample {
    match v {
        1 => AskSample.Revenue,
        2 => AskSample.Churn,
        _ => AskSample.Signups,
    }
}

fn status_to_i64(s: AskDataStatus) -> i64 {
    match s {
        Idle => 0,
        WritingSql => 1,
        RunningQuery => 2,
        Ready => 3,
        Stopped => 4,
        Failed => 5,
    }
}

fn status_from_i64(v: i64) -> AskDataStatus {
    match v {
        0 => AskDataStatus.Idle,
        1 => AskDataStatus.WritingSql,
        2 => AskDataStatus.RunningQuery,
        4 => AskDataStatus.Stopped,
        5 => AskDataStatus.Failed,
        _ => AskDataStatus.Ready,
    }
}

fn view_to_i64(v: AskDataView) -> i64 {
    match v {
        Bars => 0,
        Lines => 1,
        Table => 2,
    }
}

fn view_from_i64(v: i64) -> AskDataView {
    match v {
        1 => AskDataView.Lines,
        2 => AskDataView.Table,
        _ => AskDataView.Bars,
    }
}

fn sample_question(ui: kui_ui::Ui&, s: i64) -> const u8[:] {
    match s {
        1 => kui::tr(ui, "Monthly recurring revenue by region in 2026", "2026 年各地区每月经常性收入"),
        2 => kui::tr(ui, "Monthly churn rate by plan since May", "五月以来各套餐的每月流失率"),
        _ => kui::tr(ui, "Weekly signups by plan since August", "八月以来每周各套餐的注册量"),
    }
}

fn sample_title(ui: kui_ui::Ui&, s: i64) -> const u8[:] {
    match s {
        1 => kui::tr(ui, "Monthly recurring revenue by region", "各地区每月经常性收入"),
        2 => kui::tr(ui, "Monthly churn rate by plan", "各套餐每月流失率"),
        _ => kui::tr(ui, "Weekly signups by plan", "每周各套餐的注册量"),
    }
}

fn sample_subtitle(ui: kui_ui::Ui&, s: i64) -> const u8[:] {
    match s {
        1 => kui::tr(ui, "Jan to Sep 2026 · monthly revenue", "2026 年 1 至 9 月 · 月度收入"),
        2 => kui::tr(ui, "May to Sep 2026 · paid plans", "2026 年 5 至 9 月 · 付费套餐"),
        _ => kui::tr(ui, "Aug 3 to Oct 25 · 1,284 signups", "8月3日至10月25日 · 1,284 次注册"),
    }
}

fn sample_cat_head(ui: kui_ui::Ui&, s: i64) -> const u8[:] {
    match s {
        0 => kui::tr(ui, "Week", "周"),
        _ => kui::tr(ui, "Month", "月"),
    }
}

fn sample_insight(ui: kui_ui::Ui&, s: i64) -> const u8[:] {
    match s {
        1 => kui::tr(
            ui,
            "Asia Pacific grew from $31k to $71k. September MRR was $475k, 54% above January.",
            "亚太收入由 3.1 万美元增至 7.1 万美元。九月经常性收入为 47.5 万美元，较一月增长 54%。",
        ),
        2 => kui::tr(
            ui,
            "Churn fell across all paid plans. In September Pro reached 3.9% and Team reached 2.3%.",
            "付费套餐的流失率均下降。九月 Pro 降至 3.9%，团队套餐降至 2.3%。",
        ),
        _ => kui::tr(
            ui,
            "Pro grew 67%, from 24 to 40 weekly signups, and Team more than doubled. Free hovered near 60 except for a dip around Labor Day.",
            "Pro 每周注册量从 24 增至 40，增长 67%，团队套餐则增加了一倍多。免费套餐保持在 60 左右，劳动节前后一度回落。",
        ),
    }
}

fn sample_cat_count(s: i64) -> i64 {
    match s {
        1 => 9,
        2 => 5,
        _ => 12,
    }
}

fn sample_series_count(s: i64) -> i64 {
    match s {
        0 => 4,
        _ => 3,
    }
}

fn sample_duration_ms(s: i64) -> i64 {
    match s {
        1 => 386,
        2 => 172,
        _ => 214,
    }
}

fn sample_cat_label(ui: kui_ui::Ui&, s: i64, i: i64) -> const u8[:] {
    if s == 1 {
        return match i {
            0 => kui::tr(ui, "Jan", "一月"),
            1 => kui::tr(ui, "Feb", "二月"),
            2 => kui::tr(ui, "Mar", "三月"),
            3 => kui::tr(ui, "Apr", "四月"),
            4 => kui::tr(ui, "May", "五月"),
            5 => kui::tr(ui, "Jun", "六月"),
            6 => kui::tr(ui, "Jul", "七月"),
            7 => kui::tr(ui, "Aug", "八月"),
            _ => kui::tr(ui, "Sep", "九月"),
        };
    }
    if s == 2 {
        return match i {
            0 => kui::tr(ui, "May", "五月"),
            1 => kui::tr(ui, "Jun", "六月"),
            2 => kui::tr(ui, "Jul", "七月"),
            3 => kui::tr(ui, "Aug", "八月"),
            _ => kui::tr(ui, "Sep", "九月"),
        };
    }
    match i {
        0 => kui::tr(ui, "Aug 3", "8月3日"),
        1 => kui::tr(ui, "Aug 10", "8月10日"),
        2 => kui::tr(ui, "Aug 17", "8月17日"),
        3 => kui::tr(ui, "Aug 24", "8月24日"),
        4 => kui::tr(ui, "Aug 31", "8月31日"),
        5 => kui::tr(ui, "Sep 7", "9月7日"),
        6 => kui::tr(ui, "Sep 14", "9月14日"),
        7 => kui::tr(ui, "Sep 21", "9月21日"),
        8 => kui::tr(ui, "Sep 28", "9月28日"),
        9 => kui::tr(ui, "Oct 5", "10月5日"),
        10 => kui::tr(ui, "Oct 12", "10月12日"),
        _ => kui::tr(ui, "Oct 19", "10月19日"),
    }
}

fn sample_series_name(ui: kui_ui::Ui&, s: i64, j: i64) -> const u8[:] {
    if s == 1 {
        return match j {
            0 => kui::tr(ui, "North America", "北美"),
            1 => kui::tr(ui, "Europe", "欧洲"),
            _ => kui::tr(ui, "Asia Pacific", "亚太"),
        };
    }
    if s == 2 {
        return match j {
            0 => "Pro",
            1 => kui::tr(ui, "Team", "团队"),
            _ => kui::tr(ui, "Enterprise", "企业"),
        };
    }
    match j {
        0 => kui::tr(ui, "Free", "免费"),
        1 => "Pro",
        2 => kui::tr(ui, "Team", "团队"),
        _ => kui::tr(ui, "Enterprise", "企业"),
    }
}

fn sample_val(s: i64, j: i64, i: i64) -> f32 {
    if s == 1 {
        if j == 0 {
            let a: f32[9] = [182.0, 189.0, 197.0, 204.0, 215.0, 223.0, 236.0, 244.0, 258.0];
            return a[i];
        }
        if j == 1 {
            let a: f32[9] = [96.0, 101.0, 104.0, 111.0, 117.0, 124.0, 129.0, 138.0, 146.0];
            return a[i];
        }
        let a: f32[9] = [31.0, 34.0, 38.0, 41.0, 47.0, 52.0, 58.0, 63.0, 71.0];
        return a[i];
    }
    if s == 2 {
        if j == 0 {
            let a: f32[5] = [4.8, 4.6, 4.9, 4.2, 3.9];
            return a[i];
        }
        if j == 1 {
            let a: f32[5] = [3.1, 2.9, 2.7, 2.6, 2.3];
            return a[i];
        }
        let a: f32[5] = [1.2, 0.9, 1.1, 0.8, 0.7];
        return a[i];
    }
    if j == 0 {
        let a: f32[12] = [58.0, 61.0, 55.0, 63.0, 45.0, 60.0, 64.0, 59.0, 62.0, 57.0, 61.0, 56.0];
        return a[i];
    }
    if j == 1 {
        let a: f32[12] = [24.0, 26.0, 27.0, 29.0, 25.0, 31.0, 33.0, 34.0, 36.0, 35.0, 38.0, 40.0];
        return a[i];
    }
    if j == 2 {
        let a: f32[12] = [9.0, 10.0, 11.0, 11.0, 12.0, 13.0, 14.0, 15.0, 16.0, 17.0, 18.0, 19.0];
        return a[i];
    }
    let a: f32[12] = [2.0, 2.0, 3.0, 2.0, 3.0, 3.0, 4.0, 3.0, 4.0, 4.0, 5.0, 5.0];
    a[i]
}

fn fmt_metric(s: i64, val: f32) -> u8[..24] {
    var out: u8[..24] = [];
    if s == 1 {
        out.push('$');
        let n = int_to_str((val + 0.5) as i64);
        for b in n { out.push(b); }
        out.push('k');
        return out;
    }
    if s == 2 {
        let tenths = ((val * 10.0) + 0.5) as i64;
        let whole = tenths / 10;
        let frac = tenths - whole * 10;
        let wb = int_to_str(whole);
        for b in wb { out.push(b); }
        out.push('.');
        out.push('0' + (frac as u8));
        out.push('%');
        return out;
    }
    let n = int_to_str((val + 0.5) as i64);
    for b in n { out.push(b); }
    out
}

fn sql_line_count(s: i64) -> i64 {
    match s {
        0 => 12,
        1 => 10,
        _ => 11,
    }
}

fn sql_line_text(s: i64, line: i64) -> const u8[:] {
    if s == 1 {
        return match line {
            0 => "-- Monthly recurring revenue by region",
            1 => "SELECT",
            2 => "  date_trunc('month', recorded_at)::date AS month,",
            3 => "  region,",
            4 => "  sum(monthly_amount) AS recurring_revenue",
            5 => "FROM sample_revenue",
            6 => "WHERE recorded_at >= DATE '2026-01-01'",
            7 => "  AND recorded_at < DATE '2026-10-01'",
            8 => "GROUP BY month, region",
            _ => "ORDER BY month, region;",
        };
    }
    if s == 2 {
        return match line {
            0 => "-- Monthly churn rate by plan",
            1 => "SELECT",
            2 => "  date_trunc('month', recorded_at)::date AS month,",
            3 => "  plan,",
            4 => "  avg(churn_pct) AS churn_rate",
            5 => "FROM sample_churn",
            6 => "WHERE recorded_at >= DATE '2026-05-01'",
            7 => "  AND recorded_at < DATE '2026-10-01'",
            8 => "  AND plan IN ('Pro', 'Team', 'Enterprise')",
            9 => "GROUP BY month, plan",
            _ => "ORDER BY month, plan;",
        };
    }
    match line {
        0 => "-- Weekly signups for completed weeks",
        1 => "SELECT",
        2 => "  date_trunc('week', u.created_at)::date AS week,",
        3 => "  p.name AS plan,",
        4 => "  count(*) AS signups",
        5 => "FROM sample_users u",
        6 => "JOIN sample_subscriptions s ON u.id = s.user_id",
        7 => "JOIN sample_plans p ON p.id = s.plan_id",
        8 => "WHERE u.created_at >= DATE '2026-08-03'",
        9 => "  AND u.created_at < DATE '2026-10-26'",
        10 => "GROUP BY week, plan",
        _ => "ORDER BY week, plan;",
    }
}

fn series_color(dark: bool, j: i64) -> kgpui::Hsla {
    if dark {
        return match j % 4 {
            0 => kui_ui::rgb(0x53a9ef),
            1 => kui_ui::rgb(0xb783e7),
            2 => kui_ui::rgb(0xf0ad46),
            _ => kui_ui::rgb(0x35c2a7),
        };
    }
    match j % 4 {
        0 => kui_ui::rgb(0x197ac2),
        1 => kui_ui::rgb(0x7027a7),
        2 => kui_ui::rgb(0xe69414),
        _ => kui_ui::rgb(0x099786),
    }
}

fn database_mark(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx: f32 = 8.0;
    let cy: f32 = 8.0;
    let tau: f32 = 6.2831853;

    // Top oval
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..25 {
        let a = i * tau / 24.0;
        let x = cx + 5.5 * cos(a);
        let y = cy - 4.0 + 2.1 * sin(a);
        if i == 0 { pb.move_to(kgpui::Point { x: x, y: y }); } else { pb.line_to(kgpui::Point { x: x, y: y }); }
    }
    pb.stroke_into(dl, 1.2, ink, true);

    // Mid and bottom arcs
    for row in 0..2 {
        let ry: f32 = if row == 0 { 0.0 } else { 4.0 };
        var arc = kui_ui::PathBuilder { .. };
        for i in 0..13 {
            let a = i * tau / 24.0;
            let x = cx + 5.5 * cos(a);
            let y = cy + ry + 2.1 * sin(a);
            if i == 0 { arc.move_to(kgpui::Point { x: x, y: y }); } else { arc.line_to(kgpui::Point { x: x, y: y }); }
        }
        arc.stroke_into(dl, 1.2, ink, true);
    }

    // Sides
    var s1 = kui_ui::PathBuilder { .. };
    s1.move_to(kgpui::Point { x: cx - 5.5, y: cy - 4.0 });
    s1.line_to(kgpui::Point { x: cx - 5.5, y: cy + 4.0 });
    s1.stroke_into(dl, 1.2, ink, true);

    var s2 = kui_ui::PathBuilder { .. };
    s2.move_to(kgpui::Point { x: cx + 5.5, y: cy - 4.0 });
    s2.line_to(kgpui::Point { x: cx + 5.5, y: cy + 4.0 });
    s2.stroke_into(dl, 1.2, ink, true);

    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn sparkle_mark(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var star = kui_ui::PathBuilder { .. };
    star.move_to(kgpui::Point { x: 5.0, y: 3.0 });
    star.line_to(kgpui::Point { x: 6.1, y: 6.0 });
    star.line_to(kgpui::Point { x: 9.0, y: 7.2 });
    star.line_to(kgpui::Point { x: 6.1, y: 8.4 });
    star.line_to(kgpui::Point { x: 5.0, y: 11.5 });
    star.line_to(kgpui::Point { x: 3.8, y: 8.4 });
    star.line_to(kgpui::Point { x: 1.0, y: 7.2 });
    star.line_to(kgpui::Point { x: 3.8, y: 6.0 });
    star.line_to(kgpui::Point { x: 5.0, y: 3.0 });
    star.stroke_into(dl, 1.1, ink, true);

    var p1 = kui_ui::PathBuilder { .. };
    p1.move_to(kgpui::Point { x: 10.9, y: 1.5 });
    p1.line_to(kgpui::Point { x: 10.9, y: 5.8 });
    p1.stroke_into(dl, 1.1, ink, true);

    var p2 = kui_ui::PathBuilder { .. };
    p2.move_to(kgpui::Point { x: 8.8, y: 3.6 });
    p2.line_to(kgpui::Point { x: 13.0, y: 3.6 });
    p2.stroke_into(dl, 1.1, ink, true);

    kui_ui::canvas_el(ui, 14.0, 14.0, dl.vertices)
}

fn render_chart_canvas(
    ui: kui_ui::Ui&,
    s: i64,
    is_bars: bool,
    stacked: bool,
    selected: i64,
    dark: bool,
    line_c: kgpui::Hsla,
    faint_c: kgpui::Hsla,
    panel_c: kgpui::Hsla,
) -> kui_ui::El {
    let cw: f32 = 486.0;
    let ch: f32 = 178.0;
    let pad_l: f32 = 12.0;
    let pad_r: f32 = 10.0;
    let pad_t: f32 = 12.0;
    let pad_b: f32 = 12.0;
    let pw = cw - pad_l - pad_r;
    let ph = ch - pad_t - pad_b;
    let count = sample_cat_count(s);
    let scount = sample_series_count(s);

    // Compute max value
    var max_v: f32 = 1.0;
    for i in 0..count {
        if is_bars && stacked {
            var sum: f32 = 0.0;
            for j in 0..scount {
                sum = sum + sample_val(s, j, i);
            }
            if sum > max_v { max_v = sum; }
        } else {
            for j in 0..scount {
                let v = sample_val(s, j, i);
                if v > max_v { max_v = v; }
            }
        }
    }
    max_v = max_v * 1.12;

    var dl = kui_ui::DrawList { .. };

    // 4 horizontal gridlines
    for g in 0..4 {
        let gy = pad_t + ph * g / 3.0;
        var gl = kui_ui::PathBuilder { .. };
        gl.move_to(kgpui::Point { x: pad_l, y: gy });
        gl.line_to(kgpui::Point { x: pad_l + pw, y: gy });
        gl.stroke_into(dl, 1.0, line_c.opacity(0.7), false);
    }

    let pitch = pw / count;

    // Selected inspection vertical guide
    if selected >= 0 && selected < count {
        let sx = pad_l + (selected + 0.5) * pitch;
        var vl = kui_ui::PathBuilder { .. };
        vl.move_to(kgpui::Point { x: sx, y: pad_t });
        vl.line_to(kgpui::Point { x: sx, y: pad_t + ph });
        vl.stroke_into(dl, 1.2, faint_c.opacity(0.45), false);
    }

    if is_bars {
        let group_w = pitch * 0.66;
        for i in 0..count {
            var acc: f32 = 0.0;
            for j in 0..scount {
                let v = sample_val(s, j, i);
                let col_c = series_color(dark, j);
                if stacked {
                    let y0 = pad_t + ph - (acc / max_v) * ph;
                    acc = acc + v;
                    let y1 = pad_t + ph - (acc / max_v) * ph;
                    let bh = y0 - y1;
                    if bh > 0.5 {
                        let bx = pad_l + i * pitch + pitch * 0.17;
                        let seam: f32 = if j > 0 && bh > 2.0 { 1.0 } else { 0.0 };
                        let r: f32 = if j == scount - 1 { 3.0 } else { 0.0 };
                        var bar = kui_ui::PathBuilder { .. };
                        bar.add_rounded_rect(bx, y1, group_w, bh - seam, r, r);
                        bar.fill_into(dl, col_c);
                    }
                } else {
                    let sub_w = (group_w / scount) - 1.2;
                    let bx = pad_l + i * pitch + pitch * 0.17 + j * (group_w / scount);
                    let bh = (v / max_v) * ph;
                    let y1 = pad_t + ph - bh;
                    if bh > 0.5 {
                        var bar = kui_ui::PathBuilder { .. };
                        bar.add_rounded_rect(bx, y1, if sub_w > 2.0 { sub_w } else { 2.0 }, bh, 2.5, 2.5);
                        bar.fill_into(dl, col_c);
                    }
                }
            }
        }
    } else {
        // Lines view: smooth stroked polyline + point halos
        for j in 0..scount {
            let col_c = series_color(dark, j);
            var lp = kui_ui::PathBuilder { .. };
            for i in 0..count {
                let v = sample_val(s, j, i);
                let px = pad_l + (i + 0.5) * pitch;
                let py = pad_t + ph - (v / max_v) * ph;
                if i == 0 { lp.move_to(kgpui::Point { x: px, y: py }); } else { lp.line_to(kgpui::Point { x: px, y: py }); }
            }
            lp.stroke_into(dl, 2.2, col_c, true);

            // Highlight selected point marker
            if selected >= 0 && selected < count {
                let sv = sample_val(s, j, selected);
                let spx = pad_l + (selected + 0.5) * pitch;
                let spy = pad_t + ph - (sv / max_v) * ph;
                var outer = kui_ui::PathBuilder { .. };
                outer.add_circle(spx, spy, 4.5, 16);
                outer.fill_into(dl, panel_c);
                var inner = kui_ui::PathBuilder { .. };
                inner.add_circle(spx, spy, 3.0, 14);
                inner.fill_into(dl, col_c);
            }
        }
    }

    kui_ui::canvas_el(ui, cw, ch, dl.vertices)
}

fn start_query(d: AskYourData&, s: AskSample, now: f64) {
    d.sample = s;
    d.status = AskDataStatus.WritingSql;
    d.run_start = now;
    d.sql_open = true;
    d.copied = false;
    let si = sample_to_i64(s);
    d.stacked = si != 2;
    d.view = if si == 0 { AskDataView.Bars } else { AskDataView.Lines };
    d.selected = sample_cat_count(si) - 1;
}

fn render(d: AskYourData&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pal = kui::pro_palette();
    let dark = pal.dark;
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(d.id_str);
    let now = kui_ui::now_secs();

    // Advance WritingSql (0.55s) -> RunningQuery (0.65s) -> Ready/Failed
    var sql_lines_shown: i64 = sql_line_count(sample_to_i64(d.sample));
    var scan_pct: i64 = 100;
    if (d.status == AskDataStatus.WritingSql || d.status == AskDataStatus.RunningQuery) && d.run_start >= 0.0 {
        let elapsed = now - d.run_start;
        if elapsed < 0.55 {
            d.status = AskDataStatus.WritingSql;
            let total_l = sql_line_count(sample_to_i64(d.sample));
            sql_lines_shown = ((elapsed / 0.55) * total_l) as i64 + 1;
            if sql_lines_shown > total_l { sql_lines_shown = total_l; }
        } else if elapsed < 1.20 {
            if d.status == AskDataStatus.WritingSql {
                d.status = AskDataStatus.RunningQuery;
                d.sql_open = false;
            }
            scan_pct = (((elapsed - 0.55) / 0.65) * 100.0) as i64;
            if scan_pct > 100 { scan_pct = 100; }
        } else {
            d.run_start = -1.0;
            if d.fail_next {
                d.fail_next = false;
                d.status = AskDataStatus.Failed;
            } else {
                d.status = AskDataStatus.Ready;
                d.inspecting = true;
            }
        }
    }

    // Action IDs
    let action_id = kui_ui::eid_child(sid, "ask-data-action");
    let sql_btn_id = kui_ui::eid_child(sid, "ask-data-sql");
    let copy_id = kui_ui::eid_child(sid, "ask-data-copy");
    let retry_id = kui_ui::eid_child(sid, "ask-data-retry");
    let fail_id = kui_ui::eid_child(sid, "ask-example-fail");
    let stack_id = kui_ui::eid_child(sid, "ask-data-stack");

    let busy = d.status == AskDataStatus.WritingSql || d.status == AskDataStatus.RunningQuery;

    if ui.was_clicked(action_id) {
        if busy {
            d.status = AskDataStatus.Stopped;
            d.run_start = -1.0;
        } else {
            start_query(d, d.sample, now);
        }
    }
    if ui.was_clicked(sql_btn_id) {
        d.sql_open = !d.sql_open;
    }
    if ui.was_clicked(copy_id) {
        d.copied = true;
    }
    if ui.was_clicked(retry_id) {
        start_query(d, d.sample, now);
    }
    if ui.was_clicked(fail_id) {
        d.fail_next = !d.fail_next;
    }
    if ui.was_clicked(stack_id) {
        d.stacked = !d.stacked;
    }

    // Suggestion chip clicks
    for i in 0..3 {
        let sug_id = eid_ci(sid, "ask-data-suggestion", i);
        if ui.was_clicked(sug_id) {
            start_query(d, sample_from_i64(i), now);
        }
    }

    // View tab clicks
    for i in 0..3 {
        let vid = eid_ci(sid, "ask-data-view", i);
        if ui.was_clicked(vid) {
            d.view = view_from_i64(i);
        }
    }

    // Category scrubber pill clicks
    let s_idx = sample_to_i64(d.sample);
    let cat_count = sample_cat_count(s_idx);
    let ser_count = sample_series_count(s_idx);
    if d.selected >= cat_count { d.selected = cat_count - 1; }
    if d.selected < 0 { d.selected = 0; }

    for i in 0..cat_count {
        let cid = eid_ci(sid, "ask-data-cat", i);
        if ui.was_clicked(cid) {
            d.selected = i;
            d.inspecting = true;
        }
    }

    let is_busy = d.status == AskDataStatus.WritingSql || d.status == AskDataStatus.RunningQuery;
    d.sql_reveal.duration(if d.sql_open { 1.0 } else { 0.0 }, 0.30, false);
    let sql_raw, _, _ = d.sql_reveal.sample(now);
    let sql_frac = kui_ui::clamp01(sql_raw);

    // Top question bar
    let question_bar = kui_ui::div(ui)
        .p(12.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .h(44.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .pl(12.0)
                .pr(6.0)
                .rounded(rad)
                .border(1.0)
                .border_color(p.line)
                .bg(p.stage)
                .child(database_mark(ui, p.secondary))
                .child(kui_ui::div(ui).h(20.0).w(1.0).flex_none().bg(p.line))
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_child(sid, "ask-data-question"))
                        .role(kgpui::Role.TextInput)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(13.0)
                        .text_color(p.ink)
                        .truncate()
                        .child(kui_ui::text_el(ui, sample_question(ui, s_idx)))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(action_id)
                        .role(kgpui::Role.Button)
                        .size(32.0)
                        .flex_none()
                        .rounded(rad)
                        .bg(p.bright)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(
                            if is_busy {
                                kui_ui::div(ui).size(10.0).rounded(2.0).bg(p.inverse)
                            } else {
                                kui::glyph_icon(ui, kui::Glyph.ArrowUp, 15.0, p.inverse)
                            }
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .gap(6.0)
                .child(
                    ui_btn(
                        ui,
                        eid_ci(sid, "ask-data-suggestion", 0),
                        kui::tr(ui, "Signups", "注册量"),
                        if s_idx == 0 { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary },
                        26.0,
                    )
                )
                .child(
                    ui_btn(
                        ui,
                        eid_ci(sid, "ask-data-suggestion", 1),
                        kui::tr(ui, "Revenue", "经常性收入"),
                        if s_idx == 1 { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary },
                        26.0,
                    )
                )
                .child(
                    ui_btn(
                        ui,
                        eid_ci(sid, "ask-data-suggestion", 2),
                        kui::tr(ui, "Churn rate", "流失率"),
                        if s_idx == 2 { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary },
                        26.0,
                    )
                )
        );

    // Generated SQL row header
    let row_cnt = cat_count * ser_count;
    let dur_ms = sample_duration_ms(s_idx);
    var detail_buf: u8[..64] = [];
    let rc_b = int_to_str(row_cnt);
    for b in rc_b { detail_buf.push(b); }
    detail_buf.push(' ');
    let rw = kui::tr(ui, "rows", "行");
    for b in rw { detail_buf.push(b); }
    detail_buf.push(' '); detail_buf.push(0xC2); detail_buf.push(0xB7); detail_buf.push(' ');
    let dm_b = int_to_str(dur_ms);
    for b in dm_b { detail_buf.push(b); }
    detail_buf.push('m'); detail_buf.push('s');

    let status_icon = match d.status {
        Ready => kui::glyph_icon(ui, kui::Glyph.Check, 14.0, pal.green_ink),
        Failed => kui::glyph_icon(ui, kui::Glyph.Alert, 14.0, p.danger),
        Stopped => kui::glyph_icon(ui, kui::Glyph.Pause, 14.0, p.secondary),
        _ => kui::glyph_icon(ui, kui::Glyph.Clock, 14.0, pal.blue),
    };

    let sql_detail_str: const u8[:] = if d.status == AskDataStatus.Ready { detail_buf } else { d.source };
    let sql_header = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .px_pad(12.0)
        .h(44.0)
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .id_u64(sql_btn_id)
                .role(kgpui::Role.Button)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(bmark(ui, d.dialect, 16.0, p.ink))
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Generated SQL", "生成的查询")))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(12.0)
                        .text_color(p.faint)
                        .truncate()
                        .child(kui_ui::text_el(ui, sql_detail_str))
                )
        )
        .child(kui_ui::div(ui).flex_none().child(status_icon))
        .child(
            ui_btn(
                ui,
                copy_id,
                if d.copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy SQL", "复制查询") },
                kui::ProBtnStyle.Ghost,
                26.0,
            )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, if d.sql_open { "▴" } else { "▾" }))
        );

    var card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "ask-your-data"))
        .role(kgpui::Role.Group)
        .w_full()
        .max_w(540.0)
        .rounded(rad)
        .border(1.0)
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .child(question_bar)
        .child(sql_header);

    // Collapsible syntax-colored SQL panel
    if sql_frac > 0.02 || d.status == AskDataStatus.WritingSql {
        let total_l = sql_line_count(s_idx);
        let show_l = if d.status == AskDataStatus.WritingSql { sql_lines_shown } else { total_l };
        let kw_col = kui_ui::rgb(if dark { 0xcb9cf0 } else { 0x7950a4 });
        let fn_col = kui_ui::rgb(if dark { 0x88bafa } else { 0x387ba9 });
        let lit_col = kui_ui::rgb(if dark { 0x86d6b9 } else { 0x237b65 });

        var sql_lines = kui_ui::div(ui)
            .ml(12.0).mr(12.0)
            .mb(10.0)
            .p(10.0)
            .rounded(rad)
            .border(1.0)
            .border_color(p.line)
            .bg(p.stage)
            .flex_col()
            .gap(2.0);

        for li in 0..show_l {
            let line_str = sql_line_text(s_idx, li);
            let lnum = int_to_str(li + 1);
            let line_color = if li == 0 {
                p.faint
            } else if li == 1 || li == 5 || li == 6 || li == 8 || li == 10 || li == 11 {
                kw_col
            } else if li == 2 || li == 4 {
                fn_col
            } else {
                lit_col
            };
            sql_lines = sql_lines.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .text_size(11.0)
                    .child(
                        kui_ui::div(ui)
                            .w(18.0)
                            .flex_none()
                            .text_color(p.faint)
                            .child(kui_ui::text_el(ui, lnum))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .text_color(line_color)
                            .truncate()
                            .child(kui_ui::text_el(ui, line_str))
                    )
            );
        }
        card = card.child(sql_lines);
    }

    // Error banner
    if d.status == AskDataStatus.Failed {
        card = card.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "ask-data-error"))
                .role(kgpui::Role.Alert)
                .ml(12.0).mr(12.0)
                .mb(12.0)
                .px_pad(12.0)
                .py_pad(10.0)
                .rounded(rad)
                .border(1.0)
                .border_color(p.danger.opacity(0.30))
                .bg(p.danger.opacity(0.06))
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(13.0)
                        .text_color(p.danger)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Sample query failed. Try again.", "样例查询失败，请重试。")))
                )
                .child(ui_btn(ui, retry_id, kui::tr(ui, "Try again", "重试"), kui::ProBtnStyle.Ghost, 28.0))
        );
    }

    // Loading state with animated bar skeleton
    if is_busy {
        let state_str = if d.status == AskDataStatus.WritingSql {
            kui::tr(ui, "Writing SQL", "正在生成查询")
        } else {
            kui::tr(ui, "Running query", "正在查询")
        };
        let sub_str = if d.status == AskDataStatus.WritingSql {
            kui::tr(ui, "Reading the schema", "正在读取数据库结构")
        } else {
            kui::tr(ui, "Scanning rows…", "正在扫描数据行…")
        };
        let heights: f32[12] = [0.40, 0.54, 0.48, 0.62, 0.44, 0.67, 0.72, 0.63, 0.81, 0.71, 0.90, 0.84];
        var skel = kui_ui::div(ui)
            .h(140.0)
            .pt(16.0)
            .flex_row()
            .items_end()
            .gap(6.0)
            .border_b_1()
            .border_color(p.line);
        for i in 0..12 {
            let op: f32 = 0.55 + 0.35 * (cos(now * 2.8 - i * 0.28) as f32);
            skel = skel.child(
                kui_ui::div(ui)
                    .flex_1()
                    .h(116.0 * heights[i])
                    .rounded(4.0)
                    .bg(p.stage.opacity(op))
            );
        }
        let _ = scan_pct;
        card = card.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "ask-data-chart-loading"))
                .border_t_1()
                .border_color(p.line)
                .px_pad(16.0)
                .py_pad(14.0)
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::div(ui).text_size(14.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, state_str)))
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, sub_str)))
                )
                .child(skel)
        );
    }

    // Ready state: Chart / Table + Legend + Readout + Insight
    if d.status == AskDataStatus.Ready {
        // Title + View segmented switcher
        let cur_v = view_to_i64(d.view);
        var switcher = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(2.0)
            .p(3.0)
            .rounded(rad)
            .bg(p.stage)
            .border(1.0)
            .border_color(p.line.opacity(0.5));
        for vi in 0..3 {
            let v_lbl: const u8[:] = match vi {
                0 => kui::tr(ui, "Bar", "柱状图"),
                1 => kui::tr(ui, "Line", "折线图"),
                _ => kui::tr(ui, "Table", "表格"),
            };
            let active = cur_v == vi;
            switcher = switcher.child(
                kui_ui::div(ui)
                    .id_u64(eid_ci(sid, "ask-data-view", vi))
                    .role(kgpui::Role.Tab)
                    .h(30.0)
                    .px_pad(12.0)
                    .rounded(4.0)
                    .border(1.0)
                    .border_color(if active { p.line.opacity(0.7) } else { p.line.opacity(0.0) })
                    .bg(if active { p.panel } else { p.panel.opacity(0.0) })
                    .flex_row()
                    .items_center()
                    .text_size(13.0)
                    .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if active { p.ink } else { p.secondary })
                    .cursor_pointer()
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, v_lbl))
            );
        }

        // Controls row (switcher + stacked toggle for bars)
        var switch_bar = kui_ui::div(ui)
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(switcher);
        if d.view == AskDataView.Bars {
            switch_bar = switch_bar.child(
                ui_btn(
                    ui,
                    stack_id,
                    if d.stacked { kui::tr(ui, "Stacked", "堆叠") } else { kui::tr(ui, "Grouped", "分组") },
                    kui::ProBtnStyle.Ghost,
                    28.0,
                )
            );
        }

        // Legend with totals/latest values
        var legend = kui_ui::div(ui)
            .px_pad(12.0)
            .pt(10.0)
            .pb(6.0)
            .flex_row()
            .flex_wrap()
            .gap(14.0);
        for j in 0..ser_count {
            var acc_val: f32 = 0.0;
            if s_idx == 1 {
                acc_val = sample_val(s_idx, j, cat_count - 1);
            } else {
                for i in 0..cat_count {
                    acc_val = acc_val + sample_val(s_idx, j, i);
                }
            }
            let mv = fmt_metric(s_idx, if s_idx == 2 { sample_val(s_idx, j, cat_count - 1) } else { acc_val });
            legend = legend.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.5).bg(series_color(dark, j)))
                    .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, sample_series_name(ui, s_idx, j))))
                    .child(kui_ui::div(ui).text_size(12.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, mv)))
            );
        }

        card = card
            .child(
                kui_ui::div(ui)
                    .px_pad(12.0)
                    .pt(14.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .gap(2.0)
                            .child(kui_ui::div(ui).text_size(14.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, sample_title(ui, s_idx))))
                            .child(kui_ui::div(ui).text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, sample_subtitle(ui, s_idx))))
                    )
                    .child(switch_bar)
            )
            .child(legend);

        if d.view == AskDataView.Table {
            // Data table view
            var head_row = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "ask-data-head"))
                .role(kgpui::Role.Row)
                .flex_row()
                .items_center()
                .h(30.0)
                .px_pad(10.0)
                .border_b_1()
                .border_color(p.line)
                .text_size(12.0)
                .text_color(p.faint)
                .child(kui_ui::div(ui).w(74.0).flex_none().child(kui_ui::text_el(ui, sample_cat_head(ui, s_idx))));
            for j in 0..ser_count {
                head_row = head_row.child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .justify_end()
                        .child(kui_ui::text_el(ui, sample_series_name(ui, s_idx, j)))
                );
            }
            if d.stacked {
                head_row = head_row.child(
                    kui_ui::div(ui)
                        .w(66.0)
                        .flex_none()
                        .flex_row()
                        .justify_end()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "合计")))
                );
            }

            var table_el = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "ask-data-table"))
                .role(kgpui::Role.Table)
                .ml(12.0).mr(12.0)
                .rounded(rad)
                .border(1.0)
                .border_color(p.line)
                .bg(p.stage)
                .flex_col()
                .child(head_row);

            let max_rows = if cat_count > 7 { 7 } else { cat_count };
            for r in 0..max_rows {
                var row_el = kui_ui::div(ui)
                    .id_u64(eid_ci(sid, "ask-data-row", r))
                    .role(kgpui::Role.Row)
                    .flex_row()
                    .items_center()
                    .h(28.0)
                    .px_pad(10.0)
                    .border_b_1()
                    .border_color(p.line.opacity(0.6))
                    .text_size(12.0)
                    .child(
                        kui_ui::div(ui)
                            .w(74.0)
                            .flex_none()
                            .text_color(p.secondary)
                            .child(kui_ui::text_el(ui, sample_cat_label(ui, s_idx, r)))
                    );
                var row_sum: f32 = 0.0;
                for j in 0..ser_count {
                    let v = sample_val(s_idx, j, r);
                    row_sum = row_sum + v;
                    let mb = fmt_metric(s_idx, v);
                    row_el = row_el.child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_row()
                            .justify_end()
                            .text_color(p.ink)
                            .child(kui_ui::text_el(ui, mb))
                    );
                }
                if d.stacked {
                    let sb = fmt_metric(s_idx, row_sum);
                    row_el = row_el.child(
                        kui_ui::div(ui)
                            .w(66.0)
                            .flex_none()
                            .flex_row()
                            .justify_end()
                            .font_medium()
                            .text_color(p.ink)
                            .child(kui_ui::text_el(ui, sb))
                    );
                }
                table_el = table_el.child(row_el);
            }
            card = card.child(table_el);
        } else {
            // Vector chart canvas + interactive X-axis pills + selected readout
            let is_bars = d.view == AskDataView.Bars;
            let chart_canvas = render_chart_canvas(ui, s_idx, is_bars, d.stacked, d.selected, dark, p.line, p.faint, p.panel);

            // Selected point readout strip
            var readout_row = kui_ui::div(ui)
                .ml(12.0).mr(12.0)
                .px_pad(10.0)
                .py_pad(6.0)
                .rounded(rad)
                .border(1.0)
                .border_color(p.line)
                .bg(p.stage)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(10.0)
                .text_size(12.0)
                .child(
                    kui_ui::div(ui)
                        .font_semibold()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, sample_cat_label(ui, s_idx, d.selected)))
                );
            var sel_total: f32 = 0.0;
            for j in 0..ser_count {
                let v = sample_val(s_idx, j, d.selected);
                sel_total = sel_total + v;
                let mb = fmt_metric(s_idx, v);
                readout_row = readout_row.child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(series_color(dark, j)))
                        .child(kui_ui::div(ui).text_color(p.secondary).child(kui_ui::text_el(ui, sample_series_name(ui, s_idx, j))))
                        .child(kui_ui::div(ui).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, mb)))
                );
            }
            if d.stacked {
                let tb = fmt_metric(s_idx, sel_total);
                readout_row = readout_row.child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui_ui::div(ui).text_color(p.faint).child(kui_ui::text_el(ui, kui::tr(ui, "Total", "合计"))))
                        .child(kui_ui::div(ui).font_semibold().text_color(p.ink).child(kui_ui::text_el(ui, tb)))
                );
            }

            // Clickable category axis pills
            var axis_row = kui_ui::div(ui)
                .ml(12.0).mr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(2.0);
            for i in 0..cat_count {
                let is_sel = i == d.selected;
                let step = if cat_count > 9 { 2 } else { 1 };
                let show_lbl = is_sel || (i % step == 0) || i == cat_count - 1;
                axis_row = axis_row.child(
                    kui_ui::div(ui)
                        .id_u64(eid_ci(sid, "ask-data-cat", i))
                        .role(kgpui::Role.Button)
                        .flex_1()
                        .min_w(0.0)
                        .py_pad(3.0)
                        .rounded(4.0)
                        .bg(if is_sel { p.bright.opacity(0.12) } else { p.panel.opacity(0.0) })
                        .flex_row()
                        .justify_center()
                        .cursor_pointer()
                        .text_size(10.0)
                        .font_weight(if is_sel { kui_ui::FontWeight.SemiBold } else { kui_ui::FontWeight.Regular })
                        .text_color(if is_sel { p.ink } else { p.faint })
                        .child(kui_ui::text_el(ui, if show_lbl { sample_cat_label(ui, s_idx, i) } else { "·" }))
                );
            }

            card = card
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_child(sid, "ask-data-chart"))
                        .role(kgpui::Role.Group)
                        .ml(12.0).mr(12.0)
                        .flex_col()
                        .gap(4.0)
                        .child(chart_canvas)
                )
                .child(axis_row)
                .child(readout_row);
        }

        // AI takeaway insight row
        card = card.child(
            kui_ui::div(ui)
                .mt(8.0)
                .px_pad(12.0)
                .pb(14.0)
                .flex_row()
                .items_start()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_none().mt(3.0).child(sparkle_mark(ui, p.secondary)))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.secondary)
                        .child(kui_ui::text_el(ui, sample_insight(ui, s_idx)))
                )
        );
    }

    let fail_lbl = if d.fail_next {
        kui::tr(ui, "Next sample query will fail", "下次样例查询将失败")
    } else {
        kui::tr(ui, "Simulate a failed query", "模拟一次查询失败")
    };

    kui_ui::div(ui)
        .w_full()
        .max_w(540.0)
        .flex_col()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(fail_id)
                .role(kgpui::Role.Button)
                .cursor_pointer()
                .text_size(12.0)
                .text_color(if d.fail_next { p.danger } else { p.secondary })
                .child(kui_ui::text_el(ui, fail_lbl))
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("ask-your-data-demo");
    let aux = kui_ui::eid_child(sid, "aux");
    var a = new("ask-your-data-demo");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 3; // status = Ready
            st.bool_val = false; // sql_open
            st.clock.start_secs = -1.0; // run_start
            st.float_val = 0.0; // sample = Signups
            st.float_val2 = 0.0; // view = Bars
        } else {
            a.status = status_from_i64(st.int_val);
            a.sql_open = st.bool_val;
            a.run_start = st.clock.start_secs;
            a.sample = sample_from_i64(st.float_val as i64);
            a.view = view_from_i64(st.float_val2 as i64);
        }
    }
    {
        let st2 .= ui.state_of(aux);
        if !st2.initialized {
            st2.initialized = true;
            st2.int_val = 11; // selected
            st2.bool_val = true; // stacked
            st2.primary_slide = kui_ui::slide_new(0.0);
            st2.float_val2 = 0.0; // bit0=copied, bit1=fail_next
        } else {
            a.selected = st2.int_val;
            a.stacked = st2.bool_val;
            a.sql_reveal = st2.primary_slide;
            let f = st2.float_val2 as i64;
            a.copied = (f & 1) != 0;
            a.fail_next = (f & 2) != 0;
        }
    }

    let out = render(a, ui);

    {
        let st .= ui.state_of(sid);
        st.int_val = status_to_i64(a.status);
        st.bool_val = a.sql_open;
        st.clock.start_secs = a.run_start;
        st.float_val = sample_to_i64(a.sample);
        st.float_val2 = view_to_i64(a.view);
    }
    {
        let st2 .= ui.state_of(aux);
        st2.int_val = a.selected;
        st2.bool_val = a.stacked;
        st2.primary_slide = a.sql_reveal;
        var f: i64 = 0;
        if a.copied { f = f | 1; }
        if a.fail_next { f = f | 2; }
        st2.float_val2 = f;
    }

    out
}
