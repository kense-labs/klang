// AccessEditor (ShareAccess) — Invite collaborators by validated email, edit per-person
// permissions with inline role menus, remove + undo removal, toggle general link access, and copy link.
// Source-to-source pure-K port of KUI registry/src/components/share_access.rs
// and apps/story/src/family_story/operations.rs.

namespace kui_share_access;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;
import primitives.clipboard;
import primitives.pro_icons;

enum AccessRole {
    Owner,
    Edit,
    Comment,
    View,
}

struct Person {
    name: const u8[:],
    email: const u8[:],
    role: AccessRole,
    active: bool = true,
}

enum AccessEventKind {
    None,
    Invite,
    RoleChanged,
    Remove,
    Undo,
    LinkAccess,
}

struct AccessEvent {
    kind: AccessEventKind = AccessEventKind.None,
}

struct AccessEditor {
    id_str: const u8[:],
    document: const u8[:],
    url: const u8[:],
    open: bool = true,
    public_link: bool = false,
    open_menu_idx: i64 = -1,
    removed_idx: i64 = -1,
    invite_error: bool = false,
    copied: bool = false,
    has_invited: bool = false,
    invited_role: AccessRole = AccessRole.View,
    editor: kui::Editor,
}

fn role_to_i64(r: AccessRole) -> i64 {
    match r {
        Owner => 0,
        Edit => 1,
        Comment => 2,
        View => 3,
    }
}

fn role_from_i64(v: i64) -> AccessRole {
    if v == 0 { return AccessRole.Owner; }
    if v == 1 { return AccessRole.Edit; }
    if v == 2 { return AccessRole.Comment; }
    AccessRole.View
}

fn role_label(ui: const kui_ui::Ui&, r: AccessRole) -> const u8[:] {
    match r {
        Owner => kui::tr(ui, "Owner", "所有者"),
        Edit => kui::tr(ui, "Can edit", "可编辑"),
        Comment => kui::tr(ui, "Can comment", "可评论"),
        View => kui::tr(ui, "Can view", "可查看"),
    }
}

fn is_valid_email(s: const u8[:]) -> bool {
    var at_pos: i64 = -1;
    for i in 0..s.len {
        let b = s[i];
        if b == ' ' || b == '\t' || b == '\n' || b == '\r' { return false; }
        if b == '@' {
            if at_pos >= 0 { return false; }
            at_pos = i;
        }
    }
    if at_pos <= 0 || at_pos + 3 >= s.len { return false; }
    var has_dot = false;
    for i in (at_pos + 1)..s.len {
        if s[i] == '.' && i > at_pos + 1 && i + 1 < s.len {
            has_dot = true;
            break;
        }
    }
    has_dot
}

fn new(
    id: const u8[:] = "share-access",
    document: const u8[:] = "Q3 launch plan",
    url: const u8[:] = "https://workspace.example/q3-launch",
    ph: const u8[:] = "Add people by email…",
) -> AccessEditor {
    let ed_id = str(id, "-email");
    let ed = kui::editor_new(ed_id, kui::InputMode.Single, ph);
    AccessEditor {
        id_str: id,
        document: document,
        url: url,
        open: true,
        public_link: false,
        open_menu_idx: -1,
        removed_idx: -1,
        invite_error: false,
        copied: false,
        has_invited: false,
        invited_role: AccessRole.View,
        editor: ed,
    }
}

fn render(
    ae: AccessEditor&,
    ui: kui_ui::Ui&,
    roles: AccessRole[4]&,
    active_mask: u64&,
    invited_email: u8[..256]&,
) -> kui_ui::El, AccessEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(ae.id_str);
    let share_id = kui_ui::eid_child(base, "share");
    let invite_id = kui_ui::eid_child(base, "invite");
    let undo_id = kui_ui::eid_child(base, "undo");
    let access_id = kui_ui::eid_child(base, "access");
    let copy_id = kui_ui::eid_child(base, "copy");
    let done_id = kui_ui::eid_child(base, "done");

    var ev = AccessEvent {};

    if ui.was_clicked(share_id) {
        ae.open = !ae.open;
    }
    if ui.was_clicked(done_id) {
        ae.open = false;
    }

    let names: const u8[:][4] = ["Jasmine Brooks", "Nathan Cole", "Chloe Nguyen", "Daniel Kim"];
    let emails: const u8[:][4] = [
        "jasmine@workspace.example",
        "nathan@workspace.example",
        "chloe@workspace.example",
        "daniel@workspace.example",
    ];
    let colors: u32[6] = [0x725784, 0x547890, 0x8f6f47, 0x547260, 0xad666f, 0x606d93];

    if ae.open {
        let ed_ev = ae.editor.handle_input(ui);
        if ui.was_clicked(invite_id) || ed_ev == kui::EditEvent.Submitted {
            let trimmed = trim(ae.editor.text_value());
            var dup = false;
            for i in 0..4 {
                if ((active_mask >> (i as u64)) & 1) != 0 && emails[i] == trimmed {
                    dup = true;
                }
            }
            if ae.has_invited && invited_email == trimmed { dup = true; }
            if !is_valid_email(trimmed) || dup {
                ae.invite_error = true;
            } else {
                ae.invite_error = false;
                invited_email.resize(0);
                let n = min(trimmed.len, 256);
                if n > 0 { invited_email.append(trimmed[0..n]); }
                ae.has_invited = true;
                ae.invited_role = AccessRole.View;
                ae.editor.set_text("");
                ev = AccessEvent { kind: AccessEventKind.Invite };
            }
        }

        if ae.removed_idx >= 0 && ui.was_clicked(undo_id) {
            if ae.removed_idx < 4 {
                active_mask |= (1 << (ae.removed_idx as u64));
            } else {
                ae.has_invited = true;
            }
            ae.removed_idx = -1;
            ev = AccessEvent { kind: AccessEventKind.Undo };
        }

        if ui.was_clicked(access_id) {
            ae.public_link = !ae.public_link;
            ev = AccessEvent { kind: AccessEventKind.LinkAccess };
        }

        if ui.was_clicked(copy_id) {
            kui::clipboard_write(ui, ae.url);
            ae.copied = true;
        }

        // Handle per-person role menu buttons
        let total_slots: i64 = if ae.has_invited { 5 } else { 4 };
        for i in 0..total_slots {
            let is_present = if i < 4 { ((active_mask >> (i as u64)) & 1) != 0 } else { ae.has_invited };
            if !is_present { continue; }
            let cur_role = if i < 4 { roles[i] } else { ae.invited_role };
            if cur_role == AccessRole.Owner { continue; }

            let role_btn_id = kui_ui::eid_index(kui_ui::eid_child(base, "role"), i);
            if ui.was_clicked(role_btn_id) {
                ae.open_menu_idx = if ae.open_menu_idx == i { -1 } else { i };
            }
            if ae.open_menu_idx == i {
                let choices: AccessRole[3] = [AccessRole.View, AccessRole.Comment, AccessRole.Edit];
                for j in 0..3 {
                    let set_id = kui_ui::eid_index(kui_ui::eid_child(base, str("set-", i)), j);
                    if ui.was_clicked(set_id) {
                        if i < 4 { roles[i] = choices[j]; } else { ae.invited_role = choices[j]; }
                        ae.open_menu_idx = -1;
                        ev = AccessEvent { kind: AccessEventKind.RoleChanged };
                    }
                }
                let rem_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), i);
                if ui.was_clicked(rem_id) {
                    if i < 4 { active_mask &= ~(1 << (i as u64)); } else { ae.has_invited = false; }
                    ae.removed_idx = i;
                    ae.open_menu_idx = -1;
                    ev = AccessEvent { kind: AccessEventKind.Remove };
                }
            }
        }
    }

    let w_cap = min(520.0, max(300.0, ui.viewport_w - 32.0));
    let share_lbl = kui::tr(ui, "Share", "分享");

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(w_cap).max_w(520.0).p(18.0)
        .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_sm()
        .flex_col().gap(12.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(10.0)
                .child(kui_ui::text_el(ui, ae.document).text_size(15.0).font_semibold().text_color(p.ink).flex_1().min_w(0.0).truncate())
                .child(
                    kui_ui::div(ui)
                        .id_u64(share_id).role(kgpui::Role.Button).aria_label(share_lbl).expanded(ae.open).tab_index(0)
                        .h(34.0).px_pad(12.0).flex_none().rounded(r).bg(p.panel).hover_bg(p.hover)
                        .border_1().border_color(p.line)
                        .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, share_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        );

    if !ae.open {
        return root, ev;
    }

    let focused = ui.is_focused(ae.editor.id);
    let q_val = ae.editor.text_value();
    var email_box = kui_ui::div(ui)
        .id_u64(ae.editor.id)
        .role(kgpui::Role.TextInput)
        .aria_label(ae.editor.placeholder)
        .tab_index(0)
        .flex_1().min_w(0.0).h(36.0).px_pad(10.0).overflow_hidden()
        .rounded(r).bg(p.stage)
        .border_1().border_color(if ae.invite_error { p.danger } else if focused { p.ink } else { p.line })
        .flex_row().items_center().cursor_text().focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, if q_val.len > 0 { q_val } else { ae.editor.placeholder })
                .text_size(13.0).text_color(if q_val.len > 0 { p.ink } else { p.faint }).whitespace_nowrap()
        );
    if focused {
        email_box = email_box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).bg(p.bright));
    }

    let invite_lbl = kui::tr(ui, "Invite", "邀请");
    let invite_btn = kui_ui::div(ui)
        .id_u64(invite_id).role(kgpui::Role.Button).aria_label(invite_lbl).tab_index(0)
        .h(36.0).px_pad(14.0).flex_none().rounded(r).bg(p.bright).hover_bg(p.primary_hover(0.14))
        .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, invite_lbl).text_size(13.0).font_medium().text_color(p.inverse).whitespace_nowrap());

    var active_count: i64 = 0;
    for i in 0..4 {
        if ((active_mask >> (i as u64)) & 1) != 0 { active_count += 1; }
    }
    if ae.has_invited { active_count += 1; }

    var body = kui_ui::div(ui)
        .w_full().flex_col().gap(10.0)
        .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
        .child(
            kui_ui::text_el(ui, str(share_lbl, " “", ae.document, "”"))
                .text_size(14.0).font_semibold().text_color(p.ink)
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(email_box)
                .child(invite_btn)
        );

    if ae.invite_error {
        body = body.child(
            kui_ui::text_el(ui, kui::tr(ui, "Enter a new, valid email address.", "请输入尚未加入的有效邮箱。"))
                .text_size(12.0).text_color(p.danger)
        );
    }

    body = body.child(
        kui_ui::text_el(ui, str(kui::tr(ui, "People with access", "拥有访问权限的成员"), " · ", active_count))
            .text_size(12.0).text_color(p.secondary)
    );

    let total_slots: i64 = if ae.has_invited { 5 } else { 4 };
    for i in 0..total_slots {
        let is_present = if i < 4 { ((active_mask >> (i as u64)) & 1) != 0 } else { ae.has_invited };
        if !is_present { continue; }
        let nm: const u8[:] = if i < 4 { names[i] } else { invited_email };
        let em: const u8[:] = if i < 4 { emails[i] } else { invited_email };
        let cur_role = if i < 4 { roles[i] } else { ae.invited_role };
        let inits = kui::person_initials(nm);

        var row = kui_ui::div(ui)
            .w_full().py_pad(4.0)
            .flex_row().items_center().gap(10.0)
            .child(
                kui_ui::div(ui).size(30.0).flex_none().rounded_full().bg(kui_ui::rgb(colors[i % 6]))
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, inits).text_size(11.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, nm).text_size(13.0).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, em).text_size(12.0).text_color(p.secondary).truncate())
            );

        if cur_role == AccessRole.Owner {
            row = row.child(
                kui_ui::div(ui).flex_none().h(26.0).px_pad(8.0).rounded(r).bg(p.stage)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, role_label(ui, cur_role)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
            );
        } else {
            let role_btn_id = kui_ui::eid_index(kui_ui::eid_child(base, "role"), i);
            let rlbl = role_label(ui, cur_role);
            row = row.child(
                kui_ui::div(ui)
                    .id_u64(role_btn_id).role(kgpui::Role.Button).aria_label(rlbl).expanded(ae.open_menu_idx == i).tab_index(0)
                    .h(30.0).px_pad(10.0).flex_none().rounded(r).bg(p.panel).hover_bg(p.hover)
                    .border_1().border_color(if ae.open_menu_idx == i { p.faint } else { p.line })
                    .flex_row().items_center().gap(6.0).cursor_pointer().focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, rlbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(kui::glyph_icon(ui, if ae.open_menu_idx == i { kui::Glyph.Up } else { kui::Glyph.Down }, 12.0, p.secondary))
            );
        }
        body = body.child(row);

        if ae.open_menu_idx == i && cur_role != AccessRole.Owner {
            let choices: AccessRole[3] = [AccessRole.View, AccessRole.Comment, AccessRole.Edit];
            var sub_row = kui_ui::div(ui)
                .w_full().pl(40.0).pb(4.0)
                .flex_row().flex_wrap().items_center().gap(6.0);
            for j in 0..3 {
                let set_id = kui_ui::eid_index(kui_ui::eid_child(base, str("set-", i)), j);
                let is_cur = cur_role == choices[j];
                let clbl = role_label(ui, choices[j]);
                sub_row = sub_row.child(
                    kui_ui::div(ui)
                        .id_u64(set_id).role(kgpui::Role.Button).aria_label(clbl).tab_index(0)
                        .h(28.0).px_pad(10.0).flex_none().rounded(r)
                        .bg(if is_cur { p.bright } else { p.stage }).hover_bg(if is_cur { p.bright } else { p.hover })
                        .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, clbl).text_size(12.0).font_medium().text_color(if is_cur { p.inverse } else { p.ink }).whitespace_nowrap())
                );
            }
            let rem_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), i);
            sub_row = sub_row.child(
                kui_ui::div(ui)
                    .id_u64(rem_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Remove", "移除")).tab_index(0)
                    .size(28.0).flex_none().rounded(r).bg(p.panel).hover_bg(p.hover)
                    .border_1().border_color(p.line)
                    .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Trash, 13.0, p.danger))
            );
            body = body.child(sub_row);
        }
    }

    body = body.child(kui_ui::div(ui).w_full().h(1.0).bg(p.line));

    if ae.removed_idx >= 0 {
        let undo_lbl = kui::tr(ui, "Undo removal", "撤销移除");
        body = body.child(
            kui_ui::div(ui).w_full().flex_row().items_center()
                .child(
                    kui_ui::div(ui)
                        .id_u64(undo_id).role(kgpui::Role.Button).aria_label(undo_lbl).tab_index(0)
                        .h(30.0).px_pad(10.0).flex_none().rounded(r).bg(p.stage).hover_bg(p.hover)
                        .border_1().border_color(p.line)
                        .flex_row().items_center().gap(6.0).cursor_pointer().focus_ring(p.focus)
                        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 13.0, p.ink))
                        .child(kui_ui::text_el(ui, undo_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        );
    }

    let access_lbl = if ae.public_link {
        kui::tr(ui, "Anyone with the link", "获得链接的任何人")
    } else {
        kui::tr(ui, "Restricted", "访问受限")
    };

    body = body.child(
        kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "General access", "链接权限")).text_size(12.0).text_color(p.secondary))
            .child(
                kui_ui::div(ui)
                    .id_u64(access_id).role(kgpui::Role.Button).aria_label(access_lbl).tab_index(0)
                    .h(32.0).px_pad(10.0).flex_none().rounded(r).bg(p.panel).hover_bg(p.hover)
                    .border_1().border_color(p.line)
                    .flex_row().items_center().gap(6.0).cursor_pointer().focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, if ae.public_link { kui::Glyph.Globe } else { kui::Glyph.Lock }, 13.0, p.secondary))
                    .child(kui_ui::text_el(ui, access_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
    );

    let copy_lbl = if ae.copied {
        kui::tr(ui, "Copied", "已复制")
    } else {
        kui::tr(ui, "Copy link", "复制链接")
    };
    let done_lbl = kui::tr(ui, "Done", "完成");

    body = body.child(
        kui_ui::div(ui).w_full().pt(2.0).flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(copy_id).role(kgpui::Role.Button).aria_label(copy_lbl).tab_index(0)
                    .h(34.0).px_pad(12.0).flex_none().rounded(r).bg(p.panel).hover_bg(p.hover)
                    .border_1().border_color(p.line)
                    .flex_row().items_center().gap(6.0).cursor_pointer().focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, if ae.copied { kui::Glyph.Check } else { kui::Glyph.Link }, 13.0, if ae.copied { p.success } else { p.secondary }))
                    .child(kui_ui::text_el(ui, copy_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(done_id).role(kgpui::Role.Button).aria_label(done_lbl).tab_index(0)
                    .h(34.0).px_pad(16.0).flex_none().rounded(r).bg(p.bright).hover_bg(p.primary_hover(0.14))
                    .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, done_lbl).text_size(13.0).font_medium().text_color(p.inverse).whitespace_nowrap())
            )
    );

    root = root.child(body);
    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:share-access");
    let roles_sid = kui_ui::eid_child(sid, "roles");
    let inv_email_sid = kui_ui::eid_child(sid, "invited-email");

    var ae = new(
        "share-access",
        kui::tr(ui, "Q3 launch plan", "第三季度发布计划"),
        "https://workspace.example/q3-launch",
        kui::tr(ui, "Add people by email…", "输入邀请邮箱…"),
    );
    ae.editor.set_text(ui.read_text_state(sid, ""));
    var invited_email = ui.read_text_state(inv_email_sid, "");

    var roles: AccessRole[4] = [AccessRole.Owner, AccessRole.Edit, AccessRole.Comment, AccessRole.View];
    var active_mask: u64 = 0xF;
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            ae.open = rs.bool_val;
            ae.public_link = (rs.int_val & 1) != 0;
            ae.invite_error = (rs.int_val & 2) != 0;
            ae.copied = (rs.int_val & 4) != 0;
            ae.has_invited = (rs.int_val & 8) != 0;
            ae.open_menu_idx = ((rs.int_val >> 4) & 0xF) - 1;
            ae.removed_idx = ((rs.int_val >> 8) & 0xF) - 1;
            ae.invited_role = role_from_i64((rs.int_val >> 12) & 0x3);
        } else {
            rs.initialized = true;
            rs.bool_val = true;
        }
    }
    {
        let r2 .= ui.state_of(roles_sid);
        if r2.initialized {
            active_mask = (r2.int_val & 0xF) as u64;
            roles[1] = role_from_i64((r2.int_val >> 4) & 0x3);
            roles[2] = role_from_i64((r2.int_val >> 6) & 0x3);
            roles[3] = role_from_i64((r2.int_val >> 8) & 0x3);
        } else {
            r2.initialized = true;
            r2.int_val = 0xF | (1 << 4) | (2 << 6) | (3 << 8);
        }
    }

    let el, _ = ae.render(ui, roles, active_mask, invited_email);

    ui.write_text_state(sid, ae.editor.text_value());
    ui.write_text_state(inv_email_sid, invited_email);
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = ae.open;
        rs.int_val = (if ae.public_link { 1 } else { 0 })
            | (if ae.invite_error { 2 } else { 0 })
            | (if ae.copied { 4 } else { 0 })
            | (if ae.has_invited { 8 } else { 0 })
            | (((ae.open_menu_idx + 1) & 0xF) << 4)
            | (((ae.removed_idx + 1) & 0xF) << 8)
            | ((role_to_i64(ae.invited_role) & 0x3) << 12);
    }
    {
        let r2 .= ui.state_of(roles_sid);
        r2.int_val = ((active_mask & 0xF) as i64)
            | ((role_to_i64(roles[1]) & 0x3) << 4)
            | ((role_to_i64(roles[2]) & 0x3) << 6)
            | ((role_to_i64(roles[3]) & 0x3) << 8);
    }
    el
}
