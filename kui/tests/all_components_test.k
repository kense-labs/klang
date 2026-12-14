// Phase 4 All-397-Components Compile, Render, Layout & Interaction Verification Test.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.mod;

fn test_flagship_interactive_components() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    // 1. Switch (42x24 capsule exception!)
    var sw = kui_switch::new("sw1", "Weekly digest", false);
    ui.begin_frame(400.0, 120.0, 1.0);
    let sw_el, _ = sw.render(ui);
    kui_ui::finish_frame(ui, dl, sw_el.idx);
    ui.clear_events();
    assert(!sw.is_checked());

    kui_ui::click_id(ui, "sw1");
    kui_ui::dispatch_events(ui);
    ui.begin_frame(400.0, 120.0, 1.0);
    let sw_el2, ch = sw.render(ui);
    kui_ui::finish_frame(ui, dl, sw_el2.idx);
    ui.clear_events();
    assert(ch && sw.is_checked());

    // 2. BillingToggle (capsule exception!)
    var bt = kui_billing_toggle::new("bt1", kui_billing_toggle::BillingPeriod.Annual, "Save 20%");
    ui.begin_frame(400.0, 120.0, 1.0);
    let bt_el, _ = bt.render(ui);
    kui_ui::finish_frame(ui, dl, bt_el.idx);
    ui.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "Save 20%"));

    // 3. GlassSegmented (capsule exception!)
    var gs = kui_glass_segmented::new("gs1", 0, false);
    let labels: (const u8[:])[3] = ["One", "Two", "Three"];
    ui.begin_frame(400.0, 120.0, 1.0);
    let gs_el, _ = gs.render(ui, labels);
    kui_ui::finish_frame(ui, dl, gs_el.idx);
    ui.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "One"));

    // 4. SplitButton & HoldToConfirm & Select & RadioGroup & SegmentedControl
    var sb = kui_split_button::new("sb1", "Deploy");
    ui.begin_frame(400.0, 200.0, 1.0);
    let sb_el, _ = sb.render(ui);
    kui_ui::finish_frame(ui, dl, sb_el.idx);
    ui.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "Deploy"));

    var htc = kui_hold_to_confirm::new("htc1", "Hold to delete");
    ui.begin_frame(400.0, 120.0, 1.0);
    let htc_el, _ = htc.render(ui);
    kui_ui::finish_frame(ui, dl, htc_el.idx);
    ui.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "Hold to delete"));

    // 5. ActivityRings & SankeyFlow vector canvas rendering
    ui.begin_frame(640.0, 360.0, 1.0);
    let ar_el, ok1 = kui::render_component_demo("activity-rings", ui);
    assert(ok1);
    kui_ui::finish_frame(ui, dl, ar_el.idx);
    assert(dl.vertices.len > 150);

    ui.begin_frame(640.0, 360.0, 1.0);
    let sf_el, ok2 = kui::render_component_demo("sankey-flow", ui);
    assert(ok2);
    kui_ui::finish_frame(ui, dl, sf_el.idx);
    assert(dl.vertices.len > 150);

    // 6. Kanban & AgentChat Pro Screens (authentic upstream Acme / NOR-142 & Summer launch copy)
    ui.begin_frame(960.0, 600.0, 1.0);
    let kb_el, ok3 = kui::render_component_demo("kanban", ui);
    assert(ok3);
    kui_ui::finish_frame(ui, dl, kb_el.idx);
    // Rust shows keys in list and detail views, and just the title on the board.
    assert(kui_ui::drawlist_has_text(dl, "Reset password flow issue"));
    assert(kui_ui::click_eid(ui,kui_kanban::card_id(kui_ui::eid_hash("kanban-demo"),0)));
    kui_ui::dispatch_events(ui);
    ui.begin_frame(960.0,600.0,1.0);
    let detail,opened = kui::render_component_demo("kanban",ui);
    kui_ui::finish_frame(ui,dl,detail.idx);
    ui.clear_events();
    assert(opened && kui_ui::drawlist_has_text(dl,"NOR-142"));

    ui.begin_frame(960.0, 600.0, 1.0);
    let ac_el, ok4 = kui::render_component_demo("agent-chat", ui);
    assert(ok4);
    kui_ui::finish_frame(ui, dl, ac_el.idx);
    assert(kui_ui::drawlist_has_text(dl, "Acme"));
}

fn test_render_all_397_components_light_en_and_dark_zh() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    let ids = kui::all_component_ids();
    assert(ids.len == 397);

    // Light + English sweep (all 397)
    ui.chinese = false;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::sync_theme_to_ui(ui);
    for id in ids {
        ui.begin_frame(800.0, 500.0, 1.0);
        let el, ok = kui::render_component_demo(id, ui);
        assert(ok);
        kui_ui::finish_frame(ui, dl, el.idx);
        assert(dl.ops.len > 0);
        ui.clear_events();
    }

    // Dark + Chinese + Blue accent sweep (all 397)
    ui.chinese = true;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::theme_global_mut().set_accent(kui::accent_blue());
    kui::sync_theme_to_ui(ui);
    for id in ids {
        ui.begin_frame(800.0, 500.0, 1.0);
        let el, ok = kui::render_component_demo(id, ui);
        assert(ok);
        kui_ui::finish_frame(ui, dl, el.idx);
        assert(dl.ops.len > 0);
        ui.clear_events();
    }

    // Unknown ID returns false cleanly
    ui.begin_frame(400.0, 200.0, 1.0);
    let _, unknown_ok = kui::render_component_demo("does-not-exist", ui);
    assert(!unknown_ok);
    kui::reset_theme();
}
