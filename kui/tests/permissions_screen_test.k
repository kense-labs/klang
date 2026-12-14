import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_permissions;

fn test_permission_presets() {
    var st = kui_agent_permissions::new();
    assert(st.apps.len == 7 && st.rules.len == 26);
    let counts = st.count_levels();
    assert(counts[0] == 14 && counts[1] == 6 && counts[2] == 6);
    assert(st.active_preset() == kui_agent_permissions::AutonomyPreset.Balanced);
    let risk, uniform = st.group(kui_agent_permissions::PermissionRuleKind.Risky);
    assert(risk.len == 2 && uniform == -1);
    var locked = 0;
    var recent = 0;
    for r in st.rules {
        if r.locked { locked += 1; }
        recent += r.recent.len;
    }
    assert(locked == 7 && recent == 12);
    kui_ui::set_test_clock(true,1.0);
    st.choose_preset(kui_agent_permissions::AutonomyPreset.Cautious);
    let careful = st.count_levels();
    assert(careful[0] == 8 && careful[2] == 6);
    assert(st.events.len == 7 && st.events[6].kind == kui_agent_permissions::AgentPermissionsEvent.Preset);
    let middle = st.bar_ratios(1.26,false);
    assert(middle[0] > 8.0/26.0 && middle[0] < 14.0/26.0);
    assert(abs(st.bar_ratios(1.26,true)[0]-8.0/26.0)<0.0001);
    st.choose_preset(kui_agent_permissions::AutonomyPreset.HandsOff);
    let free = st.count_levels();
    assert(free[0] == 19 && free[1] == 1 && free[2] == 6);
    for r in st.rules { if r.locked { assert(r.level != kui_agent_permissions::PermissionLevel.Allow); } }
    let custom = kui_agent_permissions::rule("archive","docs","Archive document",
        kui_agent_permissions::PermissionRuleKind.Risky,kui_agent_permissions::PermissionLevel.Allow).with_locked(true);
    var other = kui_agent_permissions::new("other").with_apps([kui_agent_permissions::app("docs","Docs")])
        .with_rules([custom]).with_default_app("docs");
    other.choose_preset(kui_agent_permissions::AutonomyPreset.HandsOff);
    assert(other.rules[0].level == kui_agent_permissions::PermissionLevel.Ask);
    assert(other.apps.len == 1 && other.app_index(other.selected_app) == 0);
    assert(other.events.len == 1 && other.events[0].kind == kui_agent_permissions::AgentPermissionsEvent.Preset);
    kui_ui::set_test_clock(false);
}

fn policy_frame(s:kui_agent_permissions::AgentPermissionsScreen&,ui:kui_ui::Ui&,dl:kui_ui::DrawList&,width:f32=1280.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    let el = s.render(ui);
    kui_ui::finish_frame(ui,dl,el.idx);
    ui.clear_events();
}

fn test_refund_editor() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_permissions::new();
    let base = kui_ui::eid_hash(s.id_str);
    let rid = kui_agent_permissions::rule_id(base,"stripe-issue-refunds");
    let edit = kui_ui::eid_child(rid,"limit");
    policy_frame(s,ui,dl);
    assert(kui_ui::click_eid(ui,edit));
    policy_frame(s,ui,dl);
    assert(s.editing_limit == 18 && ui.is_focused(kui_agent_permissions::editor_id(s.limit_editor)));
    kui_ui::type_text(ui,"73");
    policy_frame(s,ui,dl);
    kui_ui::press_key(ui,"Return");
    policy_frame(s,ui,dl);
    assert(s.editing_limit == -1 && s.rules[18].limit.value == 73);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_permissions::AgentPermissionsEvent.Change);
    assert(s.events[0].index == 18 && s.events[0].limit.value == 73);
    assert(kui_ui::click_eid(ui,edit));
    policy_frame(s,ui,dl);
    kui_ui::type_text(ui,"90");
    policy_frame(s,ui,dl);
    kui_ui::press_key(ui,"Escape");
    policy_frame(s,ui,dl);
    assert(s.editing_limit == -1 && s.rules[18].limit.value == 73 && s.events.len == 0);
    for n in 0..3 {
        let invalid = if n == 0 {"0"} else if n == 1 {""} else {"18446744073709551616"};
        assert(kui_ui::click_eid(ui,edit));
        policy_frame(s,ui,dl);
        if invalid.len > 0 { kui_ui::type_text(ui,invalid); }
        else { kui_ui::press_key(ui,"Backspace"); }
        policy_frame(s,ui,dl);
        assert(s.limit_editor.value() == invalid);
        kui_ui::press_key(ui,"Return");
        policy_frame(s,ui,dl);
        assert(s.editing_limit == -1 && s.rules[18].limit.value == 73 && s.events.len == 0);
    }
    assert(kui_agent_permissions::parse_limit("€1,234") == 1234);
    assert(kui_agent_permissions::parse_limit("18446744073709551616") == 0);
}

fn test_policy_group_and_reset() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_permissions::new();
    let base = kui_ui::eid_hash(s.id_str);
    let group = kui_agent_permissions::group_id(base,"stripe",kui_agent_permissions::PermissionRuleKind.Risky);
    policy_frame(s,ui,dl);
    let refund = kui_agent_permissions::rule_id(base,"stripe-issue-refunds");
    let original = ui.bounds_of(refund).origin.y;
    // The group menu pushes the transaction rules down as it unfolds.
    kui_ui::set_test_clock(true,1.0);
    ui.reduced_motion = false;
    assert(kui_ui::click_eid(ui,group));
    policy_frame(s,ui,dl);
    kui_ui::advance_test_clock(0.06);
    policy_frame(s,ui,dl);
    let midway = ui.bounds_of(refund).origin.y;
    kui_ui::advance_test_clock(0.25);
    policy_frame(s,ui,dl);
    assert(original < midway && midway < ui.bounds_of(refund).origin.y);
    ui.reduced_motion = true;
    kui_ui::press_key(ui,"Escape");
    policy_frame(s,ui,dl);
    assert(s.menu == kui_agent_permissions::Menu.None && ui.bounds_of(refund).origin.y == original);
    kui_ui::set_test_clock(false);
    for n in [2,1] {
        assert(kui_ui::click_eid(ui,group));
        policy_frame(s,ui,dl);
        assert(s.menu == kui_agent_permissions::Menu.Group);
        assert(kui_ui::click_eid(ui,kui_ui::eid_index(group,n)));
        policy_frame(s,ui,dl);
        assert(s.menu == kui_agent_permissions::Menu.None);
        if n == 2 { assert(s.events.len == 2 && s.rules[18].level == kui_agent_permissions::PermissionLevel.Ask); }
        else { assert(s.events.len == 1 && s.rules[18].level == kui_agent_permissions::PermissionLevel.Allow); }
        assert(s.rules[19].level == kui_agent_permissions::PermissionLevel.Ask);
    }
    let price = kui_agent_permissions::rule_id(base,"stripe-change-prices");
    assert(kui_ui::click_eid(ui,price));
    policy_frame(s,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(price,"reset")));
    policy_frame(s,ui,dl);
    assert(s.rules[19].level == kui_agent_permissions::PermissionLevel.Never);
}

fn test_permission_keys_and_empty() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_permissions::new();
    policy_frame(s,ui,dl);
    kui_ui::type_text(ui,"/");
    policy_frame(s,ui,dl);
    assert(s.search_open);
    kui_ui::type_text(ui,"refund");
    policy_frame(s,ui,dl);
    assert(s.app_matches(s.apps[4]) && !s.app_matches(s.apps[0]));
    kui_ui::press_key(ui,"Escape");
    policy_frame(s,ui,dl);
    assert(!s.search_open && s.app_matches(s.apps[0]));
    kui_ui::type_text(ui,"j");
    policy_frame(s,ui,dl);
    assert(s.selected_app == "calendar");
    kui_ui::press_key(ui,"Left");
    policy_frame(s,ui,dl);
    assert(s.active_preset() == kui_agent_permissions::AutonomyPreset.Cautious);
    s.set_empty(true);
    policy_frame(s,ui,dl,390.0);
    let box = ui.bounds_of(kui_ui::eid_child(kui_ui::eid_hash(s.id_str),"connect-app")); print(box.origin.x," ",box.origin.y);
    let base = kui_ui::eid_hash(s.id_str);
    let scroll = kui_ui::eid_child(base,"scroll");
    let connect = kui_ui::eid_child(base,"connect-app");
    let before = ui.bounds_of(scroll);
    kui_ui::wheel_at(ui,170.0,500.0,-6.0);
    policy_frame(s,ui,dl,390.0);
    assert(ui.state_of(scroll).scroll_y > 0.0 && ui.bounds_of(scroll).origin.y == before.origin.y);
    assert(ui.bounds_of(connect).origin.y < 730.0 && kui_ui::click_eid(ui,connect));
    policy_frame(s,ui,dl,390.0);
    print("events ",s.events.len);
    assert(s.events.len == 2 && s.events[0].kind == kui_agent_permissions::AgentPermissionsEvent.Connect);
    assert(s.events[1].id == "Integrations");
}
