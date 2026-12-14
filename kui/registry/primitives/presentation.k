// Shared chart series palette, frames, titles, and numeric formatting helpers.
// Exact 1:1 port of KUI registry/src/primitives/presentation.rs.

namespace kui;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;

// Six distinct high-contrast data visualization series hues.
let CHART_SERIES_HEX: u32[6] = [0x245bc4, 0x08776d, 0x7142b6, 0xd97706, 0xb93c67, 0x16a34a];
let CHART_SERIES_DARK_HEX: u32[6] = [0x8bb4ff, 0x68d4c4, 0xbc9cff, 0xfbbf24, 0xff94b3, 0x4ade80];

fn series_color(index: i64) -> kgpui::Hsla {
    let dark = theme_global().mode == ThemeMode.Dark;
    let i = ((index % 6) + 6) % 6;
    if dark { kui_ui::rgb(CHART_SERIES_DARK_HEX[i]) } else { kui_ui::rgb(CHART_SERIES_HEX[i]) }
}

fn chart_frame(ui: kui_ui::Ui&, title: const u8[:], subtitle: const u8[:] = "") -> kui_ui::El {
    let p = paint_get();
    let r = surface_radius();
    kui_ui::div(ui)
        .flex_col()
        .gap(12.0)
        .p(16.0)
        .w_full()
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
                .when(subtitle.len > 0) {
                    it.child(kui_ui::text_el(ui, subtitle).text_size(12.0).text_color(p.faint))
                }
        )
}

fn format_compact_num(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let a = abs(v);
    if v < 0.0 { out.push('-'); }
    if a >= 1000000.0 {
        let m10 = round(a / 100000.0) as i64;
        format(out, m10 / 10, ".", m10 % 10, "M");
    } else if a >= 1000.0 {
        let k10 = round(a / 100.0) as i64;
        format(out, k10 / 10, ".", k10 % 10, "K");
    } else {
        let i = round(a) as i64;
        if abs(a - i) < 0.05 {
            format(out, i);
        } else {
            let d10 = round(a * 10.0) as i64;
            format(out, d10 / 10, ".", d10 % 10);
        }
    }
    return out;
}
