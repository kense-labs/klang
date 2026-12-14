// SegmentedControl — Selectable options in a rectangular 8px segmented bar with sliding indicator.
// Source-to-source pure-K port of KUI registry/src/components/segmented_control.rs & family_story/forms.rs.

namespace kui_segmented_control;

import std;
import engine.state;
import engine.element;
import primitives.control;
import primitives.form_choices;

struct FormOption {
    key: const u8[:],
    label: const u8[:],
    disabled: bool = false,
}

struct SegmentedControl {
    id_str: const u8[:],
    title: const u8[:] = "",
    selected: i64 = 0,
}

fn new(id: const u8[:], selected: i64 = 0) -> SegmentedControl {
    SegmentedControl { id_str: id, title: "", selected: selected }
}

fn with_title(sc: SegmentedControl, title: const u8[:]) -> SegmentedControl {
    SegmentedControl { title: title, ..sc }
}

fn render(sc: SegmentedControl&, ui: kui_ui::Ui&, items: const (const u8[:])[:]) -> kui_ui::El, bool {
    var options: kui::FormOption[>..] = [];
    for item in items { options.push(kui::FormOption { value: item, label: item }); }
    let el, changed = kui::render_segmented_control(ui, sc.id_str, options, sc.selected, false, sc.title);
    return kui_ui::El { idx: el.idx, ui: ui }, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:segmented-control");
    var init_sel: i64 = 0;
    {
        let st .= ui.state_of(sid);
        init_sel = st.int_val;
    }
    var sc = new("segmented-control", init_sel)
        .with_title(kui::tr(ui, "Project view", "项目视图"));
    let opts: (const u8[:])[3] = [
        kui::tr(ui, "Review", "评审"),
        kui::tr(ui, "Activity", "动态"),
        kui::tr(ui, "Files", "文件"),
    ];
    let el, _ = sc.render(ui, opts);
    {
        let st2 .= ui.state_of(sid);
        st2.int_val = sc.selected;
    }
    el
}
