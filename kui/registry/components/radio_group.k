// RadioGroup — Selectable options using stable host keys with descriptions.
// Source-to-source pure-K port of KUI registry/src/components/radio_group.rs & family_story/forms.rs.

namespace kui_radio_group;

import std;
import engine.state;
import engine.element;
import primitives.control;
import primitives.form_choices;

struct FormOption {
    key: const u8[:],
    label: const u8[:],
    detail: const u8[:] = "",
    disabled: bool = false,
}

struct SelectionChanged {
    key: const u8[:],
    index: i64,
}

struct RadioGroup {
    id_str: const u8[:],
    title: const u8[:] = "",
    selected: i64 = 0,
}

fn new(id: const u8[:], selected: i64 = 0) -> RadioGroup {
    RadioGroup { id_str: id, title: "", selected: selected }
}

fn with_title(rg: RadioGroup, title: const u8[:]) -> RadioGroup {
    RadioGroup { title: title, ..rg }
}

fn render(rg: RadioGroup&, ui: kui_ui::Ui&, labels: const (const u8[:])[:], descs: const (const u8[:])[:]) -> kui_ui::El, bool {
    var options: kui::FormOption[>..] = [];
    for i in 0..labels.len {
        let detail: const u8[:] = if i < descs.len { descs[i] } else { "" };
        options.push(kui::FormOption { value: labels[i], label: labels[i], description: detail });
    }
    let el, changed = kui::render_radio_group(ui, rg.id_str, options, rg.selected, rg.title);
    return kui_ui::El { idx: el.idx, ui: ui }, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:radio-group");
    var init_sel: i64 = 0;
    {
        let st .= ui.state_of(sid);
        init_sel = st.int_val;
    }
    var rg = new("radio-group", init_sel)
        .with_title(kui::tr(ui, "Review mode", "评审模式"));
    let labels: (const u8[:])[3] = [
        kui::tr(ui, "Focused review", "专注评审"),
        kui::tr(ui, "Open review", "开放评审"),
        kui::tr(ui, "Async review", "异步评审"),
    ];
    let descs: (const u8[:])[3] = [
        kui::tr(ui, "One reviewer at a time.", "一次由一人评审。"),
        kui::tr(ui, "Everyone can comment together.", "所有人都能一起评论。"),
        kui::tr(ui, "Reviewers leave notes when they can.", "成员可在方便时留下意见。"),
    ];
    let el, _ = rg.render(ui, labels, descs);
    {
        let st2 .= ui.state_of(sid);
        st2.int_val = rg.selected;
    }
    el
}
