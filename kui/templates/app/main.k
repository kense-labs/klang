// Minimal KUI Starter Application (K Language).
// Run `kui init && kui add button switch` in this directory, then:
//   k run main.k

import std;
import os;
import kgpui from "../../vendor/kgpui";
import kgpui.browser;
import kui from "../../registry";
import kui.components.button.button;
import kui.components.switch;

fn main() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    var sw = kui_switch::new("alerts", "Release alerts", true);
    ui.begin_frame(640.0, 360.0, 1.0);
    let btn, _ = kui::button("launch").primary().label("Launch KUI").render(ui);
    let sw_el, _ = sw.render(ui);
    let root = kui_ui::div(ui)
        .size_full().p(24.0).flex_col().gap(16.0)
        .bg(kui::theme_global().tokens.colors.background)
        .child(kui_ui::text_el(ui, "KUI Starter").text_size(20.0).font_semibold().text_color(kui::theme_global().tokens.colors.foreground))
        .child(btn)
        .child(sw_el);
    kui_ui::finish_frame(ui, dl, root.idx);
    write_stdout(str("KUI starter rendered ", dl.ops.len, " draw ops cleanly.\n"));
}
