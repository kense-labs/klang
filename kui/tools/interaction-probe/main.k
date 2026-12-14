// Exercise the same story host as the site, with no OS events or external actions.
// A changed frame is an observation, never an assertion of Rust parity.
import std;
import os;
import kgpui from "../../vendor/kgpui";
import kgpui.browser;
import kui from "../../registry";
import kui.components.mod;
import kui.engine.wasm_bridge;
import kui_story from "../../apps/story";
import kui_story.gallery;
import kui_story.host;

fn frame(host: kui_story::StoryHost&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32, h: f32) {
    ui.begin_frame(w,h,1.0);
    let root = host.render_story(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    assert(dl.ops.len > 0);
}

fn fingerprint(dl: const kui_ui::DrawList&) -> u64 {
    var buf: u8[>..] = [];
    kui_ui::drawlist_to_json(dl,buf);
    kui_ui::eid_hash(buf)
}

// Prefer explicit controls over containers. Skip covered and clipped centres.
fn candidates(ui: const kui_ui::Ui&) -> i64, u64 {
    var n = 0;
    var best = -1;
    var chosen: u64 = 0;
    for node in ui.nodes {
        if node.eid == 0 || node.style.disabled || node.tree_idx < 0 { continue; }
        let hand = node.style.cursor == kgpui::CursorStyle.PointingHand;
        let tab = node.style.tab_index >= 0;
        if !hand && !tab { continue; }
        let b = node.layout_bounds;
        if b.size.width < 1.0 || b.size.height < 1.0 { continue; }
        let c = kui_ui::center(b);
        if c.x < 0.0 || c.y < 0.0 || c.x >= ui.viewport_w || c.y >= ui.viewport_h { continue; }
        let hit = kui_ui::kg_tree.hit_target(c);
        if hit != node.kg_id { continue; }
        n += 1;
        var score = if hand {2} else {0};
        if tab { score += 1; }
        if node.style.role == kgpui::Role.Button { score += 2; }
        if score > best { best = score; chosen = node.eid; }
    }
    return n,chosen;
}

fn probe(id: const u8[:], w: f32, h: f32) {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,10.0);
    defer kui_ui::set_test_clock(false);
    var host = kui_story::story_host_new(id,false);
    for _ in 3 { frame(host,ui,dl,w,h); }
    let initial = fingerprint(dl);
    kui_ui::advance_test_clock(1.125);
    frame(host,ui,dl,w,h);
    let timed = initial != fingerprint(dl);

    // Freeze decorative motion so hover and click can be compared separately.
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);
    for _ in 2 { frame(host,ui,dl,w,h); }
    let n,chosen = candidates(ui);
    // KGPUI builds the tab traversal order lazily on keyboard input.
    var tabs = 0;
    for t in kui_ui::kg_tree.targets {
        if t.enabled && t.focusable && t.tab_stop { tabs += 1; }
    }
    let before = fingerprint(dl);
    var hovered = false;
    var activated = false;
    var changed = false;
    if chosen != 0 && kui_ui::hover_eid(ui,chosen) {
        kui_ui::dispatch_events(ui);
        frame(host,ui,dl,w,h);
        let over = fingerprint(dl);
        hovered = before != over;
        if kui_ui::click_eid(ui,chosen) {
            kui_ui::dispatch_events(ui);
            activated = ui.clicked_eid == chosen;
            for _ in 2 { frame(host,ui,dl,w,h); }
            changed = over != fingerprint(dl);
        }
    }
    kui_ui::press_key(ui,"Tab");
    kui_ui::dispatch_events(ui);
    let focused = ui.focused_eid != 0 && ui.focus_visible;
    frame(host,ui,dl,w,h);
    kui_ui::press_key(ui,"Escape");
    kui_ui::dispatch_events(ui);
    frame(host,ui,dl,w,h);
    write_stdout(str(id,"\t",w as i64,"\t",n,"\t",tabs,"\t",timed,"\t",hovered,"\t",activated,"\t",changed,"\t",focused,"\n"));
}

fn main() {
    let argv = args();
    let ids = kui::all_component_ids();
    write_stdout("id\twidth\tvisible_centres\ttab_stops\ttime_changed\thover_changed\tclick_delivered\tclick_changed\ttab_focus\n");
    for id in ids {
        if id == "kui-foundation" { continue; }
        if argv.len > 1 && id != argv[1] { continue; }
        probe(id,1280.0,760.0);
        probe(id,390.0,760.0);
    }
}
