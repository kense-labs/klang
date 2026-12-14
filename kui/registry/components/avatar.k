// Avatar — Square portrait cropped to a circle with a readable initials fallback and live presence dot.
// Source-to-source pure-K port of KUI registry/src/components/avatar.rs & family_story/insights.rs.

namespace kui_avatar;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.pro_icons;

enum AvatarStatus {
    None,
    Online,
    Offline,
}

struct Person {
    name: const u8[:],
    has_gradient: bool = false,
    grad_a: u32 = 0x7c53b1,
    grad_b: u32 = 0xe26094,
    grad_c: u32 = 0xffc46a,
}

fn person_new(name: const u8[:]) -> Person {
    Person { name: name, has_gradient: false, grad_a: 0x7c53b1, grad_b: 0xe26094, grad_c: 0xffc46a }
}

fn person_with_art(name: const u8[:], a: u32, b: u32, c: u32) -> Person {
    Person { name: name, has_gradient: true, grad_a: a, grad_b: b, grad_c: c }
}

struct Avatar {
    person: Person,
    size_px: f32 = 36.0,
    status: AvatarStatus = AvatarStatus.None,
}

fn new(person: Person, size_px: f32 = 36.0) -> Avatar {
    Avatar { person: person, size_px: max(16.0, size_px), status: AvatarStatus.None }
}

fn with_status(av: Avatar, st: AvatarStatus) -> Avatar {
    Avatar { status: st, ..av }
}

// Render circular portrait (gradient artwork or crisp initials fallback).
fn portrait(ui: kui_ui::Ui&, person: Person, size_px: f32, id_suffix: const u8[:] = "") -> kui_ui::El {
    let p = kui::paint_get();
    let initials = kui::person_initials(person.name);
    let sz = max(16.0, size_px);

    var face = kui_ui::div(ui)
        .role(kgpui::Role.Image)
        .aria_label(person.name)
        .relative().flex_none()
        .size(sz).rounded_full().overflow_hidden()
        .bg(p.hover)
        .flex_row().items_center().justify_center();

    if id_suffix.len > 0 {
        face = face.id(str("av:", person.name, ":", id_suffix));
    }

    if person.has_gradient {
        let start_c = kui_ui::rgb(person.grad_a);
        let mid_c = kui_ui::rgb(person.grad_b);
        let end_c = kui_ui::rgb(person.grad_c);
        face = face
            .bg_gradient(start_c, end_c, 0.85)
            .child(
                kui_ui::div(ui).absolute().inset_0().rounded_full()
                    .bg_gradient(mid_c.opacity(0.45), end_c.opacity(0.35), 2.1)
            );
    } else {
        face = face.child(
            kui_ui::text_el(ui, initials)
                .text_size(sz * 0.35).font_medium().text_color(p.ink).whitespace_nowrap()
        );
    }
    face
}

fn render(av: Avatar, ui: kui_ui::Ui&, id_suffix: const u8[:] = "") -> kui_ui::El {
    let p = kui::paint_get();
    let sz = max(16.0, av.size_px);
    var root = kui_ui::div(ui)
        .relative().flex_none().size(sz)
        .child(portrait(ui, av.person, sz, id_suffix));

    if av.status != AvatarStatus.None {
        let dot_sz = max(7.0, sz * 0.26);
        let dot_bg = if av.status == AvatarStatus.Online { p.success } else { p.secondary };
        root = root.child(
            kui_ui::div(ui)
                .absolute().right(0.0).bottom(0.0)
                .size(dot_sz).rounded_full()
                .border_1().border_color(p.stage)
                .bg(dot_bg)
        );
    }
    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();

    // Exact upstream 3-portrait showcase from family_story/insights.rs lines 669-688
    let emma = person_with_art("Emma Collins", 0x7c53b1, 0xe26094, 0xffc46a);
    let marcus = person_with_art("Marcus Johnson", 0x62b39c, 0x65d1c2, 0xf281ba);
    let ava = person_with_art("Ava Mitchell", 0xfa9d6b, 0xe8c956, 0xb8d686);

    let av0 = new(emma, 28.0).with_status(AvatarStatus.Online).render(ui, "sm");
    let av1 = new(marcus, 36.0).with_status(AvatarStatus.Offline).render(ui, "md");
    let av2 = new(ava, 48.0).render(ui, "lg");

    let c0 = kui_ui::div(ui).w(132.0).flex_col().items_center().gap(6.0)
        .child(kui_ui::div(ui).h(48.0).flex_row().items_center().justify_center().child(av0))
        .child(kui_ui::text_el(ui, "Emma Collins").text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, kui::tr(ui, "Small", "小")).text_size(12.0).text_color(p.faint).whitespace_nowrap());

    let c1 = kui_ui::div(ui).w(132.0).flex_col().items_center().gap(6.0)
        .child(kui_ui::div(ui).h(48.0).flex_row().items_center().justify_center().child(av1))
        .child(kui_ui::text_el(ui, "Marcus Johnson").text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, kui::tr(ui, "Medium", "中")).text_size(12.0).text_color(p.faint).whitespace_nowrap());

    let c2 = kui_ui::div(ui).w(132.0).flex_col().items_center().gap(6.0)
        .child(kui_ui::div(ui).h(48.0).flex_row().items_center().justify_center().child(av2))
        .child(kui_ui::text_el(ui, "Ava Mitchell").text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, kui::tr(ui, "Large", "大")).text_size(12.0).text_color(p.faint).whitespace_nowrap());

    kui_ui::div(ui)
        .flex_row().flex_wrap().items_end().justify_center().gap(12.0)
        .child(c0).child(c1).child(c2)
}
