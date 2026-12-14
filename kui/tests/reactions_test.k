import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.reactions;

fn reactions_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,520.0);
    let el = kui_reactions::demo(ui);
    let root = kui_ui::div(ui).flex_col().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_reactions_add_remove_and_wrap() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    let base = kui_ui::eid_hash("release-reactions");
    let picker = kui_ui::eid_child(base,"picker");
    let add = kui_ui::eid_child(base,"add");
    let ship = kui_ui::eid_index(kui_ui::eid_child(base,"pill"),5);
    reactions_frame(ui,dl);
    let y = ui.bounds_of(add).origin.y;
    assert(kui_ui::drawlist_has_text(dl,"26 reactions"));
    assert(kui_ui::click_eid(ui,add));
    reactions_frame(ui,dl);
    let popup = ui.bounds_of(picker);
    assert(ui.is_focused(picker) && abs(popup.origin.y-y+76.0)<0.2 && abs(popup.size.width-262.0)<0.2);
    assert(ui.bounds_of(add).origin.y == y);
    kui_ui::press_key(ui,"End");
    reactions_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Ship it"));
    kui_ui::press_key(ui,"Return");
    reactions_frame(ui,dl);
    assert(ui.is_focused(add) && kui_ui::drawlist_has_text(dl,"27 reactions"));
    assert(ui.bounds_of(add).origin.y > ui.bounds_of(ship).origin.y+37.0);
    assert(kui_ui::click_eid(ui,ship));
    reactions_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"26 reactions") && ui.bounds_of(add).origin.y == y);
    assert(ui.is_focused(add));
}

fn test_reactions_order_motion_and_changed_id() {
    var ui = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,1.0);
    let opts: kui_reactions::ReactionOption[..16] = [
        kui_reactions::ReactionOption {id:"a",label:"A",icon:kui::Glyph.Heart},
        kui_reactions::ReactionOption {id:"b",label:"B",icon:kui::Glyph.Like},
        kui_reactions::ReactionOption {id:"c",label:"C",icon:kui::Glyph.Rocket},
    ];
    let votes: kui_reactions::Reaction[..16] = [
        kui_reactions::Reaction {id:"b",count:4,reacted:true},
        kui_reactions::Reaction {id:"b",count:6,reacted:false},
        kui_reactions::Reaction {id:"d",count:1,reacted:true},
    ];
    var bar = kui_reactions::new("votes",opts,votes);
    let base = kui_ui::eid_hash("votes");
    let initial = bar.values();
    assert(initial.len == 1 && initial[0].count == 4);
    let change = bar.toggle(ui,base,2,false);
    assert(change.has_change && change.id == "c" && change.reacted && change.count == 1);
    kui_ui::advance_test_clock(0.06);
    let show,sliding = bar.pills[2].show.value(false);
    let kick,kicking = bar.pills[2].kick.value(false);
    assert(sliding && show > 0.0 && show < 1.0 && kicking && kick > 1.0);
    let _ = bar.toggle(ui,base,0,false);
    let current = bar.values();
    assert(current.len == 3 && current[1].id == "c" && current[2].id == "a");
    let remove = bar.toggle(ui,base,2,false);
    assert(!remove.reacted && remove.count == 0 && bar.values().len == 2);
    let again = bar.toggle(ui,base,2,false);
    assert(again.reacted && bar.values().len == 3 && bar.order.len == 3);
    kui_ui::set_test_clock(false);
}
