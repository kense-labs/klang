// Top-of-dashboard KPI board with period switching, sparkline cards, comparison chart, and focus card.
// Reference: KUI registry/src/components/kpi_board.rs.

namespace kui_kpi_board;

import std;
import math;
import engine.motion;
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
import components.pro_chrome;
import components.pro_series;

let CUBE_FOCUS_SVG: const u8[:] = "<path d=\"M8 1.9 13.3 4.8v6.4L8 14.1 2.7 11.2V4.8L8 1.9Z\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linejoin=\"round\" fill=\"none\"></path><path d=\"M2.9 4.9 8 7.7l5.1-2.8M8 7.7V14\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linejoin=\"round\" fill=\"none\"></path>";
let SLIDERS_SETUP_SVG: const u8[:] = "<path d=\"M2 4.2h5.2M10.2 4.2H12M2 9.8h1.8M6.8 9.8H12\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" fill=\"none\"></path><circle cx=\"8.7\" cy=\"4.2\" r=\"1.5\" stroke=\"currentColor\" stroke-width=\"1.3\" fill=\"none\"></circle><circle cx=\"5.3\" cy=\"9.8\" r=\"1.5\" stroke=\"currentColor\" stroke-width=\"1.3\" fill=\"none\"></circle>";
let DELTA_UP_SVG: const u8[:] = "<path d=\"M4 1.2 7.2 6.4H.8L4 1.2Z\" fill=\"currentColor\"></path>";
let DELTA_DOWN_SVG: const u8[:] = "<path d=\"M4 6.8.8 1.6h6.4L4 6.8Z\" fill=\"currentColor\"></path>";

struct KpiStatCardSpec {
    id: u8[..32],
    label: u8[..64],
    series: f64[..64],
    previous_total: f64,
    average_mode: bool,
    display_divisor: f64,
    decimals: i64,
    prefix: u8[..16],
    suffix: u8[..16],
    lower_is_better: bool,
}

struct KpiOverviewSpec {
    label: u8[..64] = "Gross volume",
    current: f64[..64],
    previous: f64[..64],
    pro_current: f64 = 0.58,
    pro_previous: f64 = 0.56,
    team_current: f64 = 0.42,
    team_previous: f64 = 0.44,
}

struct KpiFocusSpec {
    product_name: u8[..64] = "Pro license",
    product_subtitle: u8[..64] = "One-time",
    metric_label: u8[..64] = "Licenses sold",
    unit_singular: u8[..32] = "license",
    unit_plural: u8[..32] = "licenses",
    current: f64[..64],
    previous: f64[..64],
}

struct KpiBoardData {
    period: u8[..32],
    dates: (u8[..32])[..64],
    stats: KpiStatCardSpec[3],
    overview: KpiOverviewSpec,
    focus: KpiFocusSpec,
}

fn translate(ui: const kui_ui::Ui&, raw: const u8[:]) -> const u8[:] {
    if raw == "Dashboard" { return kui::tr(ui, "Dashboard", "数据总览"); }
    if raw == "Net revenue" { return kui::tr(ui, "Net revenue", "净收入"); }
    if raw == "New customers" { return kui::tr(ui, "New customers", "新增客户"); }
    if raw == "Churn rate" { return kui::tr(ui, "Churn rate", "流失率"); }
    if raw == "Gross volume" { return kui::tr(ui, "Gross volume", "总交易额"); }
    if raw == "All plans" { return kui::tr(ui, "All plans", "全部方案"); }
    if raw == "Pro" { return kui::tr(ui, "Pro", "专业版"); }
    if raw == "Team" { return kui::tr(ui, "Team", "团队版"); }
    if raw == "Pro license" { return kui::tr(ui, "Pro license", "专业版授权"); }
    if raw == "One-time" { return kui::tr(ui, "One-time", "买断授权"); }
    if raw == "Licenses sold" { return kui::tr(ui, "Licenses sold", "已售授权数"); }
    if raw == "vs. last period" { return kui::tr(ui, "vs. last period", "较上周期"); }
    if raw == "This period" { return kui::tr(ui, "This period", "本周期"); }
    if raw == "Last period" { return kui::tr(ui, "Last period", "上周期"); }
    if raw == "Set up" { return kui::tr(ui, "Set up", "配置"); }
    if raw == "See full analytics" { return kui::tr(ui, "See full analytics", "查看完整分析"); }
    raw
}

// The source ranges deliberately use different sampling intervals.
fn board_data_for(range_idx: i64) -> KpiBoardData {
    if range_idx == 0 {
        return KpiBoardData {
            period: "7d",
            dates: ["Nov 18 AM", "Nov 18 PM", "Nov 19 AM", "Nov 19 PM", "Nov 20 AM", "Nov 20 PM", "Nov 21 AM", "Nov 21 PM", "Nov 22 AM", "Nov 22 PM", "Nov 23 AM", "Nov 23 PM", "Nov 24 AM", "Nov 24 PM"],
            stats: [
                KpiStatCardSpec {
                    id: "mrr", label: "Net revenue",
                    series: [780.0, 840.0, 810.0, 970.0, 830.0, 880.0, 990.0, 900.0, 1060.0, 980.0, 1120.0, 1040.0, 1130.0, 1180.0],
                    previous_total: 11640.0, average_mode: false, display_divisor: 1000.0,
                    decimals: 2, prefix: "$", suffix: "k", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "signups", label: "New customers",
                    series: [19.0, 23.0, 21.0, 25.0, 20.0, 24.0, 27.0, 24.0, 29.0, 26.0, 31.0, 27.0, 30.0, 32.0],
                    previous_total: 318.0, average_mode: false, display_divisor: 1.0,
                    decimals: 0, prefix: "", suffix: "", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "churn", label: "Churn rate",
                    series: [1.98, 1.86, 1.94, 1.82, 1.89, 1.79, 1.85, 1.76, 1.83, 1.74, 1.8, 1.71, 1.76, 1.69],
                    previous_total: 2.04, average_mode: true, display_divisor: 1.0,
                    decimals: 2, prefix: "", suffix: "%", lower_is_better: true,
                },
            ],
            overview: KpiOverviewSpec {
                current: [1980.0, 2140.0, 2060.0, 2420.0, 2110.0, 2280.0, 2490.0, 2370.0, 2610.0, 2510.0, 2740.0, 2600.0, 2810.0, 2880.0],
                previous: [1840.0, 1780.0, 1920.0, 1860.0, 2010.0, 1900.0, 1960.0, 2060.0, 2140.0, 2040.0, 2180.0, 2110.0, 2230.0, 2180.0],
                pro_current: 0.58, pro_previous: 0.56, team_current: 0.42, team_previous: 0.44,
            },
            focus: KpiFocusSpec {
                current: [5.0, 6.0, 6.0, 7.0, 5.0, 7.0, 8.0, 7.0, 9.0, 7.0, 10.0, 8.0, 9.0, 10.0],
                previous: [4.0, 5.0, 5.0, 5.0, 6.0, 5.0, 6.0, 6.0, 7.0, 6.0, 7.0, 7.0, 7.0, 8.0],
            },
        };
    }
    if range_idx == 1 {
        return KpiBoardData {
            period: "30d",
            dates: ["Oct 26", "Oct 27", "Oct 28", "Oct 29", "Oct 30", "Oct 31", "Nov 1", "Nov 2", "Nov 3", "Nov 4", "Nov 5", "Nov 6", "Nov 7", "Nov 8", "Nov 9", "Nov 10", "Nov 11", "Nov 12", "Nov 13", "Nov 14", "Nov 15", "Nov 16", "Nov 17", "Nov 18", "Nov 19", "Nov 20", "Nov 21", "Nov 22", "Nov 23", "Nov 24"],
            stats: [
                KpiStatCardSpec {
                    id: "mrr", label: "Net revenue",
                    series: [1280.0, 1540.0, 1360.0, 1490.0, 1680.0, 1390.0, 1310.0, 1620.0, 1790.0, 1530.0, 1840.0, 1690.0, 1460.0, 1410.0, 1760.0, 1920.0, 1670.0, 1990.0, 1810.0, 1580.0, 1520.0, 1890.0, 2080.0, 1780.0, 2140.0, 1930.0, 1710.0, 1840.0, 2180.0, 2330.0],
                    previous_total: 43520.0, average_mode: false, display_divisor: 1000.0,
                    decimals: 1, prefix: "$", suffix: "k", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "signups", label: "New customers",
                    series: [31.0, 39.0, 34.0, 46.0, 38.0, 33.0, 29.0, 44.0, 51.0, 41.0, 48.0, 43.0, 36.0, 35.0, 49.0, 42.0, 53.0, 45.0, 40.0, 37.0, 52.0, 46.0, 56.0, 44.0, 54.0, 47.0, 41.0, 55.0, 51.0, 59.0],
                    previous_total: 1186.0, average_mode: false, display_divisor: 1.0,
                    decimals: 0, prefix: "", suffix: "", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "churn", label: "Churn rate",
                    series: [2.16, 1.98, 2.24, 1.91, 2.09, 2.02, 1.86, 2.18, 1.94, 1.81, 2.08, 2.22, 1.88, 1.76, 1.99, 1.84, 2.05, 1.75, 1.92, 1.86, 1.7, 1.95, 1.79, 1.87, 1.72, 1.89, 1.74, 1.82, 1.69, 1.77],
                    previous_total: 2.18, average_mode: true, display_divisor: 1.0,
                    decimals: 2, prefix: "", suffix: "%", lower_is_better: true,
                },
            ],
            overview: KpiOverviewSpec {
                current: [3820.0, 4060.0, 3910.0, 4280.0, 4190.0, 4020.0, 4390.0, 4560.0, 4380.0, 4720.0, 4610.0, 4490.0, 4840.0, 5020.0, 4790.0, 5140.0, 4980.0, 5290.0, 5110.0, 5420.0, 5260.0, 5580.0, 5410.0, 5720.0, 5590.0, 5860.0, 5680.0, 5940.0, 6080.0, 6210.0],
                previous: [3540.0, 3480.0, 3690.0, 3610.0, 3780.0, 3920.0, 3740.0, 3660.0, 3890.0, 4040.0, 3880.0, 3790.0, 4010.0, 4180.0, 3960.0, 3880.0, 4120.0, 4290.0, 4080.0, 3990.0, 4240.0, 4380.0, 4190.0, 4110.0, 4340.0, 4490.0, 4310.0, 4260.0, 4480.0, 4590.0],
                pro_current: 0.58, pro_previous: 0.56, team_current: 0.42, team_previous: 0.44,
            },
            focus: KpiFocusSpec {
                current: [8.0, 10.0, 9.0, 12.0, 10.0, 8.0, 11.0, 13.0, 10.0, 12.0, 11.0, 9.0, 13.0, 11.0, 14.0, 12.0, 10.0, 13.0, 12.0, 15.0, 13.0, 11.0, 14.0, 13.0, 16.0, 14.0, 15.0, 17.0, 16.0, 18.0],
                previous: [7.0, 8.0, 7.0, 9.0, 8.0, 7.0, 9.0, 10.0, 8.0, 9.0, 9.0, 8.0, 10.0, 9.0, 11.0, 10.0, 9.0, 11.0, 10.0, 12.0, 11.0, 9.0, 12.0, 11.0, 13.0, 12.0, 12.0, 13.0, 13.0, 14.0],
            },
        };
    }
    if range_idx == 2 {
        return KpiBoardData {
            period: "90d",
            dates: ["Day 1", "Day 4", "Day 7", "Day 10", "Day 13", "Day 16", "Day 19", "Day 22", "Day 25", "Day 28", "Day 31", "Day 34", "Day 37", "Day 40", "Day 43", "Day 46", "Day 49", "Day 52", "Day 55", "Day 58", "Day 61", "Day 64", "Day 67", "Day 70", "Day 73", "Day 76"],
            stats: [
                KpiStatCardSpec {
                    id: "mrr", label: "Net revenue",
                    series: [4600.0, 5100.0, 4800.0, 5400.0, 5050.0, 5650.0, 5300.0, 5900.0, 5550.0, 6200.0, 5800.0, 6450.0, 6100.0, 6750.0, 6350.0, 7050.0, 6600.0, 7300.0, 6900.0, 7600.0, 7150.0, 7850.0, 7450.0, 8100.0, 7800.0, 8400.0],
                    previous_total: 136400.0, average_mode: false, display_divisor: 1000.0,
                    decimals: 1, prefix: "$", suffix: "k", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "signups", label: "New customers",
                    series: [114.0, 128.0, 119.0, 136.0, 124.0, 142.0, 131.0, 151.0, 138.0, 158.0, 144.0, 165.0, 152.0, 174.0, 159.0, 182.0, 168.0, 191.0, 176.0, 198.0, 184.0, 206.0, 192.0, 214.0, 202.0, 222.0],
                    previous_total: 3520.0, average_mode: false, display_divisor: 1.0,
                    decimals: 0, prefix: "", suffix: "", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "churn", label: "Churn rate",
                    series: [2.34, 2.18, 2.29, 2.12, 2.22, 2.08, 2.16, 2.01, 2.11, 1.96, 2.05, 1.91, 2.02, 1.88, 1.97, 1.84, 1.93, 1.81, 1.9, 1.78, 1.86, 1.75, 1.83, 1.72, 1.79, 1.71],
                    previous_total: 2.34, average_mode: true, display_divisor: 1.0,
                    decimals: 2, prefix: "", suffix: "%", lower_is_better: true,
                },
            ],
            overview: KpiOverviewSpec {
                current: [12800.0, 13600.0, 13100.0, 14300.0, 13900.0, 14800.0, 14200.0, 15400.0, 14900.0, 16100.0, 15600.0, 16900.0, 16300.0, 17600.0, 17100.0, 18400.0, 17800.0, 19200.0, 18600.0, 19900.0, 19400.0, 20800.0, 20100.0, 21600.0, 21200.0, 22400.0],
                previous: [11400.0, 11100.0, 11900.0, 11600.0, 12300.0, 12800.0, 12100.0, 12600.0, 13200.0, 12900.0, 13600.0, 13300.0, 14100.0, 13800.0, 14500.0, 14200.0, 14900.0, 14600.0, 15300.0, 14900.0, 15700.0, 15400.0, 16100.0, 15800.0, 16400.0, 16700.0],
                pro_current: 0.59, pro_previous: 0.57, team_current: 0.41, team_previous: 0.43,
            },
            focus: KpiFocusSpec {
                current: [30.0, 34.0, 31.0, 37.0, 34.0, 39.0, 36.0, 42.0, 38.0, 45.0, 41.0, 47.0, 43.0, 49.0, 45.0, 52.0, 48.0, 54.0, 50.0, 56.0, 53.0, 59.0, 55.0, 61.0, 58.0, 64.0],
                previous: [27.0, 29.0, 28.0, 31.0, 30.0, 33.0, 31.0, 35.0, 33.0, 37.0, 35.0, 39.0, 36.0, 41.0, 38.0, 43.0, 40.0, 44.0, 42.0, 46.0, 43.0, 48.0, 45.0, 49.0, 47.0, 51.0],
            },
        };
    }
        return KpiBoardData {
            period: "12m",
            dates: ["Dec 1", "Dec 15", "Jan 1", "Jan 15", "Feb 1", "Feb 15", "Mar 1", "Mar 15", "Apr 1", "Apr 15", "May 1", "May 15", "Jun 1", "Jun 15", "Jul 1", "Jul 15", "Aug 1", "Aug 15", "Sep 1", "Sep 15", "Oct 1", "Oct 15", "Nov 1", "Nov 15"],
            stats: [
                KpiStatCardSpec {
                    id: "mrr", label: "Net revenue",
                    series: [16400.0, 17800.0, 17100.0, 19000.0, 18300.0, 20100.0, 19500.0, 21400.0, 20800.0, 22400.0, 21700.0, 24100.0, 23300.0, 25300.0, 24600.0, 26800.0, 26100.0, 28100.0, 27400.0, 30200.0, 29300.0, 31900.0, 31100.0, 34300.0],
                    previous_total: 468000.0, average_mode: false, display_divisor: 1000.0,
                    decimals: 1, prefix: "$", suffix: "k", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "signups", label: "New customers",
                    series: [420.0, 470.0, 445.0, 495.0, 465.0, 515.0, 490.0, 550.0, 525.0, 585.0, 560.0, 620.0, 590.0, 650.0, 625.0, 685.0, 660.0, 730.0, 700.0, 760.0, 735.0, 805.0, 780.0, 860.0],
                    previous_total: 11980.0, average_mode: false, display_divisor: 1.0,
                    decimals: 0, prefix: "", suffix: "", lower_is_better: false,
                },
                KpiStatCardSpec {
                    id: "churn", label: "Churn rate",
                    series: [2.52, 2.38, 2.46, 2.32, 2.41, 2.28, 2.35, 2.21, 2.29, 2.15, 2.22, 2.09, 2.16, 2.03, 2.11, 1.97, 2.04, 1.91, 1.98, 1.86, 1.92, 1.8, 1.85, 1.73],
                    previous_total: 2.52, average_mode: true, display_divisor: 1.0,
                    decimals: 2, prefix: "", suffix: "%", lower_is_better: true,
                },
            ],
            overview: KpiOverviewSpec {
                current: [45200.0, 48800.0, 47100.0, 51400.0, 49800.0, 54400.0, 53200.0, 58600.0, 56900.0, 61500.0, 59800.0, 65100.0, 63400.0, 68200.0, 66500.0, 71700.0, 70200.0, 76300.0, 74600.0, 80200.0, 78900.0, 85000.0, 83600.0, 90600.0],
                previous: [37400.0, 38600.0, 39900.0, 39300.0, 41500.0, 40900.0, 43400.0, 42700.0, 45200.0, 44600.0, 47500.0, 46700.0, 49800.0, 48800.0, 52100.0, 51300.0, 54900.0, 54000.0, 57600.0, 56600.0, 60400.0, 59400.0, 63100.0, 63300.0],
                pro_current: 0.60, pro_previous: 0.57, team_current: 0.40, team_previous: 0.43,
            },
            focus: KpiFocusSpec {
                current: [104.0, 116.0, 110.0, 124.0, 118.0, 130.0, 125.0, 137.0, 132.0, 147.0, 141.0, 155.0, 149.0, 163.0, 157.0, 171.0, 166.0, 180.0, 175.0, 193.0, 187.0, 205.0, 199.0, 219.0],
                previous: [89.0, 96.0, 93.0, 99.0, 98.0, 106.0, 103.0, 112.0, 110.0, 118.0, 115.0, 124.0, 121.0, 130.0, 127.0, 137.0, 134.0, 144.0, 141.0, 151.0, 149.0, 159.0, 156.0, 168.0],
            },
        };
}

enum KpiBoardEvent {
    None,
    RangeChanged,
    SegmentChanged,
    SetupClicked,
    ActionClicked,
    DayInspected,
}

struct KpiBoardBlock {
    id_str: const u8[:],
    title: const u8[:] = "Dashboard",
    compare_label: const u8[:] = "vs. last period",
    current_label: const u8[:] = "This period",
    previous_label: const u8[:] = "Last period",
    setup_label: const u8[:] = "Set up",
    action_label: const u8[:] = "See full analytics",
    boards: KpiBoardData[..8] = [],
    range_idx: i64 = 1,
    segment_idx: i64 = 0,
    selected_stat: i64 = -1,
    hover_stat: i64 = -1,
    hover_index: i64 = -1,
    inspect_day: i64 = -1,
    hover_focus: i64 = -1,
    pointer_target: i64 = -1,
    plots: kui_series::PlotState[6] = [kui_series::PlotState {}; 6],
    mounted: f64 = -10.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_kind: i64 = 0,
    event: KpiBoardEvent = KpiBoardEvent.None,
    event_target: i64 = -1,
    event_index: i64 = -1,
    loading: bool = false,
    empty: bool = false,
}

fn new(id: const u8[:] = "kpi-board") -> KpiBoardBlock {
    var st = KpiBoardBlock { id_str: id };
    for i in 0..4 { st.boards.push(board_data_for(i)); }
    for i in 0..6 {
        st.plots[i].alpha = kui_ui::slide_snappy(0.0);
        st.plots[i].position = kui_ui::slide_snappy(0.0);
    }
    st
}

fn with_data(st: KpiBoardBlock&, data: const KpiBoardData[:]) {
    st.boards.clear();
    st.boards.append(data[0..min(data.len, 8)]);
    st.range_idx = 0;
    st.clear_inspection();
}

fn sum_finite(series: const f64[:]) -> f64 {
    var sum: f64 = 0.0;
    for v in series { if is_finite(v) { sum += v; } }
    sum
}

fn aggregate_value(spec: const KpiStatCardSpec&) -> f64 {
    let sum = sum_finite(spec.series);
    if !spec.average_mode { return sum; }
    var n: i64 = 0;
    for v in spec.series { if is_finite(v) { n += 1; } }
    if n > 0 { sum / n } else { 0.0 }
}

fn compute_delta(current: f64, previous: f64, lower: bool) -> f64, bool, bool {
    if !is_finite(current) || !is_finite(previous) || abs(previous) <= 1.0e-9 { return 0.0, false, false; }
    let pct = (current-previous) / abs(previous) * 100.0;
    return pct, if lower { pct <= 0.0 } else { pct >= 0.0 }, true;
}

fn unit_for_count(spec: const KpiFocusSpec&, count: f64) -> const u8[:] {
    if abs(round(count) - 1.0) < 0.000001 { spec.unit_singular } else { spec.unit_plural }
}

fn segment_values(spec: const KpiOverviewSpec&, segment: i64, previous: bool) -> f64[..64] {
    let data = if previous { spec.previous } else { spec.current };
    if segment != 1 && segment != 2 { return data; }
    let factor = if segment == 1 {
        if previous { spec.pro_previous } else { spec.pro_current }
    } else { if previous { spec.team_previous } else { spec.team_current } };
    var series: f64[..64] = [];
    for v in data { series.push(round(v * factor)); }
    series
}

fn clear_inspection(st: KpiBoardBlock&) {
    st.hover_stat = -1;
    st.hover_index = -1;
    st.inspect_day = -1;
    st.hover_focus = -1;
    st.pointer_target = -1;
}

fn set_range(st: KpiBoardBlock&, index: i64) {
    if index < 0 || index >= st.boards.len || st.range_idx == index { return; }
    st.range_idx = index;
    st.clear_inspection();
    st.event = KpiBoardEvent.RangeChanged;
}

fn set_segment(st: KpiBoardBlock&, index: i64) {
    if index < 0 || index >= 3 || index == st.segment_idx { return; }
    st.segment_idx = index;
    st.event = KpiBoardEvent.SegmentChanged;
}

fn inspect(st: KpiBoardBlock&, target: i64, index: i64, emit: bool) {
    if target >= 0 && target < 3 { st.hover_stat = target; st.hover_index = index; }
    if target == 3 { st.inspect_day = index; }
    if target == 4 { st.hover_focus = index; }
    if emit {
        st.event = KpiBoardEvent.DayInspected;
        st.event_target = target;
        st.event_index = index;
    }
}

fn plot_id(base: u64, i: i64) -> u64 { kui_ui::eid_index(kui_ui::eid_child(base, "plot"), i) }

fn update(st: KpiBoardBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = KpiBoardEvent.None;
    st.event_target = -1;
    st.event_index = -1;
    for i in 0..st.boards.len {
        if ui.was_clicked(kui_ui::eid_index(base, 10+i)) { st.set_range(i); return; }
    }
    if st.loading || st.empty || st.boards.len == 0 { return; }
    for i in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 20+i)) { st.set_segment(i); }
        if ui.was_clicked(kui_ui::eid_index(base, 30+i)) { st.selected_stat = if st.selected_stat == i { -1 } else { i }; }
    }
    if ui.was_clicked(kui_ui::eid_child(base, "setup")) || ui.was_clicked(kui_ui::eid_hash(str(st.id_str, "-action"))) {
        let setup = ui.was_clicked(kui_ui::eid_child(base, "setup"));
        st.toast_kind = if setup { 1 } else { 2 };
        st.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs() };
        st.event = if setup { KpiBoardEvent.SetupClicked } else { KpiBoardEvent.ActionClicked };
    }
    if ui.has_mouse_move() || ui.clicked_eid != 0 {
        var target: i64 = -1;
        for i in 0..5 {
            let id = plot_id(base, i);
            if ui.is_hovered(id) || ui.was_clicked(id) { target = i; }
        }
        if st.pointer_target >= 0 && st.pointer_target != target { st.inspect(st.pointer_target, -1, false); }
        st.pointer_target = target;
        if target >= 0 {
            let id = plot_id(base, target);
            let rect = ui.bounds_of(id);
            let len = if target < 3 { st.boards[st.range_idx].stats[target].series.len }
                else if target == 3 { st.boards[st.range_idx].overview.current.len } else { st.boards[st.range_idx].focus.current.len };
            let fraction = kui_ui::clamp01((ui.mouse_pos.x-rect.origin.x) / max(1.0, rect.size.width));
            if len > 0 { st.inspect(target, min(len-1, (fraction*len) as i64), ui.was_clicked(id)); }
        }
    }
    let last = st.boards[st.range_idx].overview.current.len - 1;
    if last < 0 { return; }
    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown || ev.ctrl || ev.meta { continue; }
        let key = ui.event_key_name(ev);
        if key == "Left" { st.inspect(3, if st.inspect_day < 0 { last } else { max(0, st.inspect_day-1) }, true); }
        if key == "Right" { st.inspect(3, min(last, st.inspect_day+1), true); }
        if key == "Home" { st.inspect(3, 0, true); }
        if key == "End" { st.inspect(3, last, true); }
        if key == "Escape" {
            st.clear_inspection();
            st.inspect(3, -1, true);
        }
    }
}

fn comparison_row(ui: kui_ui::Ui&, label: const u8[:], value: f64, current: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0)
            .child(kui_ui::div(ui).w(8.0).h(if current { 8.0 } else { 2.0 }).rounded(2.0).bg(if current { p.blue } else { p.blue.opacity(0.45) }))
            .child(kui_ui::text_el(ui, label).text_size(12.0).line_height(19.0).text_color(p.text)))
        .child(kui_ui::text_el(ui, str("$",kui_series::number(value,0))).text_size(12.0).font_medium().text_color(p.strong))
}

fn readout(st: const KpiBoardBlock&, ui: kui_ui::Ui&, target: i64, day: i64, cur: const f64[:], prev: const f64[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let board = st.boards[st.range_idx];
    let date = if day < board.dates.len { str(board.dates[day]) } else { str("Day ", day+1) };
    let v = cur[day];
    if target == 3 {
        return kui_ui::div(ui).w(164.0).px_pad(10.0).py_pad(8.0).rounded(8.0).bg(kui_ui::rgb(if p.dark { 0x252528 } else { 0xffffff }))
            .border_1().border_color(p.line_strong).shadow_md().flex_col().gap(5.0)
            .child(kui_ui::text_el(ui, date).text_size(12.5).line_height(19.0).font_medium().text_color(p.strong).pb(4.0).border_b_1().border_color(p.line))
            .child(comparison_row(ui, translate(ui,st.current_label),v,true))
            .child(comparison_row(ui, translate(ui,st.previous_label),if day < prev.len { prev[day] } else { 0.0 },false));
    }
    let text = if target == 4 { str(kui_series::number(v,0)," ",board.focus.unit_for_count(v)) }
        else {
            let spec = board.stats[target];
            str(spec.prefix,kui_series::number(v,spec.decimals,spec.prefix == "$" && spec.decimals == 0),spec.suffix)
        };
    let fg = kui_ui::rgb(if p.dark { 0x111113 } else { 0xfafafa });
    kui_ui::div(ui).px_pad(7.0).py_pad(2.0).rounded(5.0).bg(kui_ui::rgb(if p.dark { 0xf4f4f5 } else { 0x18181b })).flex_row().gap(5.0).items_center()
        .child(kui_ui::text_el(ui,text).text_size(11.0).line_height(18.0).font_medium().text_color(fg).whitespace_nowrap())
        .child(kui_ui::text_el(ui,date).text_size(11.0).text_color(fg.opacity(0.68)).whitespace_nowrap())
}

fn chart(st: KpiBoardBlock&, ui: kui_ui::Ui&, base: u64, target: i64, cur: const f64[:], prev: const f64[:], fallback: f32) -> kui_ui::El {
    let id = plot_id(base,target);
    let bounds = ui.bounds_of(id);
    let w = if bounds.size.width > 1.0 { bounds.size.width } else { fallback };
    let h: f32 = if target == 3 { 152.0 } else if target == 4 { 58.0 } else { 48.0 };
    let day = if target == 3 { st.inspect_day } else if target == 4 { st.hover_focus } else if target == st.hover_stat { st.hover_index } else { -1 };
    let ratio, alpha = kui_series::scrub(st.plots[target],ui,day,cur.len);
    let visible = kui_series::morph(st.plots[target],ui,cur);
    var compare: f64[..64] = [];
    if target == 3 { compare = kui_series::morph(st.plots[5],ui,prev); }
    let reveal = if kui::disabled_motion() || ui.reduced_motion { 1.0 } else {
        kui::pro_ease(((kui_ui::now_secs()-st.mounted)/0.56) as f32)
    };
    if reveal < 0.999 || bounds.size.width <= 1.0 { ui.request_animation_frame(); }
    var view = kui_ui::div(ui).id_u64(id).relative().w_full().h(h).flex_none().cursor_pointer()
        .child(kui_series::series_canvas(ui,w,h,visible,compare,target == 3,reveal,ratio,alpha).absolute().left(0.0).top(0.0));
    let last = min(st.plots[target].last,cur.len-1);
    if alpha > 0.01 && last >= 0 {
        let pill: f32 = if target == 3 { 174.0 } else if target == 4 { 112.0 } else { 108.0 };
        let x = max(4.0, min(w-pill-4.0, ratio*w-pill*0.5));
        let y = (if target == 3 { 6.0 } else { 2.0 }) + 4.0*(1.0-alpha);
        view = view.child(kui_ui::div(ui).absolute().left(x).top(y).opacity(alpha).child(st.readout(ui,target,last,cur,prev)));
    }
    view
}

fn badge(ui: kui_ui::Ui&, pct: f64, good: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let fg = if good { p.green_ink } else { p.red_ink };
    let glyph = if pct >= 0.0 { DELTA_UP_SVG } else { DELTA_DOWN_SVG };
    kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(if good { p.green_soft } else { p.red_soft }).flex_none()
        .flex_row().items_center().gap(4.0)
        .child(kui_ui::svg_el(ui,glyph,6.5,8.0,fg))
        .child(kui_ui::text_el(ui,str(kui_series::number(abs(pct),1,false),"%")).text_size(12.0).font_medium().text_color(fg).whitespace_nowrap())
}

fn delta(st: const KpiBoardBlock&, ui: kui_ui::Ui&, current: f64, previous: f64, lower: bool, gap: f32) -> kui_ui::El {
    let pct, good, ok = compute_delta(current,previous,lower);
    var line = kui_ui::div(ui).min_h(20.0).flex_row().items_center().gap(gap);
    if ok {
        line = line.child(badge(ui,pct,good))
            .child(kui_ui::text_el(ui,translate(ui,st.compare_label)).text_size(12.0).text_color(kui::pro_palette().muted).truncate());
    }
    line
}

fn options(st: const KpiBoardBlock&, ui: kui_ui::Ui&, base: u64, ranges: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let surface = kui_ui::eid_child(base,if ranges { "range" } else { "segment" });
    let start: i64 = if ranges { 10 } else { 20 };
    let selected = if ranges { st.range_idx } else { st.segment_idx };
    let n: i64 = if ranges { st.boards.len } else { 3 };
    let labels: const u8[:][3] = ["All plans","Pro","Team"];
    var track = kui_ui::div(ui).id_u64(surface).relative().p(2.0).rounded(8.0).bg(p.chip).flex_none().flex_row().gap(2.0);
    if n > 0 {
        track = track.child(kui::pro_pill_indicator(ui,surface,kui_ui::eid_index(base,start+selected),6.0,
            if p.dark { kui_ui::rgb(0x2a2a2e) } else { kgpui::white() },p.line,true));
    }
    for i in 0..n {
        let active = i == selected;
        let label = if ranges { str(st.boards[i].period) } else { str(translate(ui,labels[i])) };
        var text = kui_ui::text_el(ui,label).text_size(if ranges { 12.5 } else { 12.0 }).whitespace_nowrap()
            .text_color(if active { p.strong } else { p.text });
        if active { text = text.font_medium(); }
        track = track.child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base,start+i)).role(kgpui::Role.Tab).tab_index(0)
            .selected(active).aria_label(label).cursor_pointer().focus_ring(p.focus).flex_none().h(24.0)
            .px_pad(if ranges { 10.0 } else { 9.0 }).rounded(6.0).flex_row().items_center().justify_center()
            .hover_bg(if active { kgpui::transparent_black() } else { p.hover }).child(text));
    }
    track
}

fn date_axis(ui: kui_ui::Ui&, board: const KpiBoardData&, overview: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var row = kui_ui::div(ui).w_full().flex_row().justify_between().items_center().h(if overview { 18.0 } else { 17.0 });
    if board.dates.len == 0 { return row; }
    for i in 0..3 {
        if i == 1 && !overview { continue; }
        let index = if i == 0 { 0 } else if i == 1 { board.dates.len/2 } else { board.dates.len-1 };
        row = row.child(kui_ui::text_el(ui,board.dates[index]).text_size(if overview { 11.0 } else { 10.5 }).text_color(p.muted).whitespace_nowrap());
    }
    row
}

fn stat_card(st: KpiBoardBlock&, ui: kui_ui::Ui&, base: u64, board: const KpiBoardData&, i: i64, stacked: bool, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let spec = board.stats[i];
    let id = kui_ui::eid_index(base,30+i);
    let selected = st.selected_stat == i;
    let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),st.selected_stat >= 0 && !selected,0.22,0.22);
    let active = kui::pro_phase(ui,kui_ui::eid_child(id,"selected"),selected,0.22,0.22);
    let sum = spec.aggregate_value();
    let divisor = if abs(spec.display_divisor) > 1.0e-9 { spec.display_divisor } else { 1.0 };
    let head = kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().selected(selected).focus_ring(p.focus)
        .w_full().p(6.0).rounded(8.0).bg(p.hover.opacity(active * p.hover.a)).hover_bg(p.hover).flex_col().gap(2.0)
        .child(kui_ui::text_el(ui,translate(ui,spec.label)).text_size(13.0).line_height(21.0).text_color(p.text))
        .child(kui_series::roll(ui,kui_ui::eid_child(id,"value"),sum/divisor,spec.decimals,spec.prefix,spec.suffix,24.0,39.0))
        .child(st.delta(ui,sum,spec.previous_total,spec.lower_is_better,6.0).mt(2.0));
    var card = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,spec.id)).min_w_0().rounded(8.0).bg(p.card)
        .border_1().border_color(kui::pro_mix_color(p.line,p.blue.opacity(0.65),active)).opacity(1.0-0.28*dim)
        .shadow_sm().p(9.0).flex_col().gap(4.0);
    if stacked { card = card.w_full().flex_none(); } else { card = card.flex_1(); }
    card.child(head).child(kui_ui::div(ui).w_full().px_pad(6.0).pb(4.0).flex_col().gap(5.0)
        .child(st.chart(ui,base,i,spec.series,[],width-32.0)).child(date_axis(ui,board,false)))
}

fn overview_card(st: KpiBoardBlock&, ui: kui_ui::Ui&, base: u64, board: const KpiBoardData&, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let spec = board.overview;
    let cur = spec.segment_values(st.segment_idx,false);
    let prev = spec.segment_values(st.segment_idx,true);
    let sum = sum_finite(cur);
    let old = sum_finite(prev);
    let header = kui_ui::div(ui).w_full().flex_row().items_center().flex_wrap().justify_between().gap(8.0)
        .child(kui_ui::text_el(ui,translate(ui,spec.label)).text_size(13.0).text_color(p.text))
        .child(st.options(ui,base,false));
    var legend = kui_ui::div(ui).ml(6.0).flex_none().flex_row().gap(10.0);
    for i in 0..2 {
        legend = legend.child(kui_ui::div(ui).flex_row().items_center().gap(5.0)
            .child(kui_ui::div(ui).w(10.0).h(2.0).rounded(1.0).bg(if i == 0 { p.blue } else { p.blue.opacity(0.38) }))
            .child(kui_ui::text_el(ui,translate(ui,if i == 0 { st.current_label } else { st.previous_label })).text_size(11.5).text_color(p.muted).whitespace_nowrap()));
    }
    let compare = kui_ui::div(ui).w_full().mt(2.0).flex_row().items_center().flex_wrap().gap(8.0)
        .child(st.delta(ui,sum,old,false,8.0).flex_none()).child(legend);
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"overview")).w_full().rounded(8.0).p(16.0)
        .border_1().border_color(p.line).shadow_sm().bg(p.card).flex_col().gap(14.0)
        .child(kui_ui::div(ui).w_full().flex_col().gap(2.0).child(header)
            .child(kui_series::roll(ui,kui_ui::eid_child(base,"ov-total"),sum/1000.0,1,"$","k",24.0,39.0)).child(compare))
        .child(kui_ui::div(ui).w_full().flex_col().gap(6.0)
            .child(st.chart(ui,base,3,cur,prev,width-34.0)).child(date_axis(ui,board,true)))
}

fn focus_card(st: KpiBoardBlock&, ui: kui_ui::Ui&, base: u64, spec: const KpiFocusSpec&, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let cur = sum_finite(spec.current);
    let prev = sum_finite(spec.previous);
    let day = st.hover_focus;
    let current = if day >= 0 && day < spec.current.len { spec.current[day] } else { cur };
    let previous = if day >= 0 && day < spec.previous.len { spec.previous[day] } else { prev };
    var bar = kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
        .child(kui_ui::div(ui).size(32.0).flex_none().rounded(8.0).border_1().border_color(p.line)
            .flex_row().items_center().justify_center().child(kui_ui::svg_el(ui,CUBE_FOCUS_SVG,16.0,16.0,p.muted)))
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
            .child(kui_ui::text_el(ui,translate(ui,spec.product_name)).text_size(13.0).line_height(21.0).font_medium().text_color(p.strong).truncate())
            .child(kui_ui::text_el(ui,translate(ui,spec.product_subtitle)).text_size(12.0).line_height(19.0).text_color(p.muted).truncate()));
    if st.setup_label.len > 0 {
        bar = bar.child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"setup")).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
            .h(28.0).px_pad(8.0).rounded(8.0).border_1().border_color(p.line_strong).hover_bg(p.chip_hover).focus_ring(p.focus)
            .flex_row().items_center().gap(5.0).child(kui_ui::svg_el(ui,SLIDERS_SETUP_SVG,13.0,14.0,p.muted))
            .child(kui_ui::text_el(ui,translate(ui,st.setup_label)).text_size(12.5).font_medium().text_color(p.ink)));
    }
    let pct,good,ok = compute_delta(cur,prev,false);
    var sales = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(8.0)
        .child(kui_series::roll(ui,kui_ui::eid_child(base,"sales"),cur,0,"",str(" ",spec.unit_for_count(cur)),20.0,32.0));
    if ok {
        sales = sales.child(badge(ui,pct,good))
            .child(kui_ui::text_el(ui,translate(ui,st.compare_label)).text_size(12.0).line_height(20.0).text_color(p.muted).whitespace_nowrap());
    }
    var legend = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(12.0);
    for i in 0..2 {
        legend = legend.child(kui_ui::div(ui).flex_row().items_center().gap(5.0)
            .child(kui_ui::text_el(ui,translate(ui,if i == 0 { st.previous_label } else { st.current_label })).text_size(12.0).text_color(p.muted))
            .child(kui_series::roll(ui,kui_ui::eid_index(base,50+i),if i == 0 { previous } else { current },0,"","",12.0,19.0)));
    }
    var card = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"focus")).w_full().p(16.0).rounded(8.0)
        .bg(p.card).border_1().border_color(p.line).shadow_sm().flex_col().gap(14.0)
        .child(bar)
        .child(kui_ui::div(ui).w_full().flex_col().gap(2.0)
            .child(kui_ui::text_el(ui,translate(ui,spec.metric_label)).text_size(12.0).line_height(20.0).text_color(p.muted)).child(sales))
        .child(kui_ui::div(ui).w_full().flex_col().gap(10.0).child(st.chart(ui,base,4,spec.current,[],width-34.0)).child(legend));
    if st.action_label.len > 0 {
        let button,_ = kui::pro_btn(ui,str(st.id_str,"-action"),translate(ui,st.action_label),kui::ProBtnStyle.Secondary,32.0);
        card = card.child(button.w_full().justify_center());
    }
    card
}

fn render(st: KpiBoardBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    let p = kui::pro_palette();
    st.update(ui,base);
    let compact = ui.viewport_w < 600.0;
    let stack = ui.viewport_w < 820.0;
    let gap: f32 = if compact { 8.0 } else { 12.0 };
    let inset: f32 = if compact { 16.0 } else { 32.0 };
    let w = ui.viewport_w-2.0*inset;
    let header = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
        .child(kui_ui::text_el(ui,translate(ui,st.title)).text_size(15.0).font_medium().text_color(p.strong).truncate())
        .child(st.options(ui,base,true));
    var root = kui_ui::div(ui).id_u64(base).w_full().flex_none().relative().px_pad(inset).pt(if compact { 20.0 } else { 28.0 }).pb(if compact { 32.0 } else { 40.0 })
        .flex_col().gap(12.0).child(kui_ui::div(ui).w_full().h(0.0)).child(header);
    if st.loading {
        st.mounted = -10.0;
        var skeletons = kui_ui::div(ui).w_full().flex_col().gap(12.0);
        if !ui.reduced_motion && !kui::disabled_motion() { ui.request_animation_frame(); }
        let phase = ((kui_ui::now_secs()*0.9)%1.0) as f32;
        for i in 0..2 {
            let h: f32 = if i == 0 { 148.0 } else { 248.0 };
            var row = kui_ui::div(ui).w_full().gap(12.0);
            let vertical = if i == 0 { compact } else { stack };
            if vertical { row = row.flex_col(); } else { row = row.flex_row(); }
            for j in 0..(3-i) {
                var card = kui_ui::div(ui).rounded(8.0).bg(p.card).border_1().border_color(p.line).p(16.0).flex_col().justify_between().h(h);
                if vertical { card = card.w_full(); } else if i == 1 && j == 1 { card = card.w(284.0); } else { card = card.flex_1(); }
                if !ui.reduced_motion && !kui::disabled_motion() { card = card.opacity(0.8+0.2*cos((phase+0.12*j)*6.2831853)); }
                row = row.child(card.child(kui::pro_skeleton_bar(ui,84.0,12.0)).child(kui::pro_skeleton_bar(ui,112.0,24.0))
                    .child(kui::pro_skeleton_bar(ui,140.0,40.0)));
            }
            skeletons = skeletons.child(row);
        }
        return root.child(skeletons);
    }
    if st.empty || st.boards.len == 0 {
        st.mounted = -10.0;
        return root.child(kui::pro_empty_state(ui,kui::ProIcon.UsageChart,kui::tr(ui,"No KPI metrics yet","暂无关键指标数据"),
            kui::tr(ui,"Connect your billing or telemetry source to populate headline trends and period comparisons.","连接账单或遥测数据源后，此处将展示核心趋势与周期对比。")).bg(p.card).rounded(8.0));
    }
    if st.mounted < 0.0 { st.mounted = kui_ui::now_secs(); }
    let board = st.boards[st.range_idx];
    var stats = kui_ui::div(ui).w_full().gap(gap);
    if compact { stats = stats.flex_col(); } else { stats = stats.flex_row(); }
    for i in 0..3 {
        stats = stats.child(st.stat_card(ui,base,board,i,compact,if compact { w } else { (w-2.0*gap)/3.0 }));
    }
    var lower = kui_ui::div(ui).w_full().gap(gap);
    let overview = st.overview_card(ui,base,board,if stack { w } else { w-gap-286.0 });
    let focus = st.focus_card(ui,base,board.focus,if stack { w } else { 286.0 });
    if stack { lower = lower.flex_col().child(overview).child(focus); }
    else {
        lower = lower.flex_row().items_stretch()
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_row().child(overview))
            .child(kui_ui::div(ui).w(286.0).flex_none().flex_row().child(focus));
    }
    root = root.child(kui::pro_view_transition(ui,kui_ui::eid_child(base,"ready"),0,
        kui_ui::div(ui).w_full().flex_col().gap(gap).child(stats).child(lower)));
    if st.toast_kind != 0 {
        let msg = if st.toast_kind == 1 { kui::tr(ui,"Opened Pro license setup","已打开专业版授权设置") }
            else { kui::tr(ui,"Opening full license analytics","正在打开完整授权分析") };
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.toast_timer,msg));
    }
    root
}

var previews: KpiBoardBlock[24] = [KpiBoardBlock { id_str: "kpi-board" }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:kpi-board:session") { st = new(); }
    st.render(ui)
}
