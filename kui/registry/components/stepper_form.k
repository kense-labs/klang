// StepperForm — Multi-step onboarding & setup wizard card with animated step checks,
// inline validation + shake, email invite chips, selectable plan cards, jump-back review, and completion screen.
// Source-to-source pure-K port of KUI registry/src/components/stepper_form.rs.

namespace kui_stepper_form;

import std;
import math;
import kgpui;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

/// Selectable plan option displayed on the plan step of `StepperForm`.
struct StepperPlanOption {
    id: u8[..32] = [],
    title: u8[..48] = [],
    title_zh: u8[..48] = [],
    price: u8[..32] = [],
    description: u8[..128] = [],
    description_zh: u8[..128] = [],
    has_badge: bool = false,
    badge: u8[..24] = [],
}

/// Shared values collected across all steps of `StepperForm`.
struct StepperValues {
    workspace_name: u8[..96] = [],
    workspace_slug: u8[..96] = [],
    invite_count: i64 = 0,
    invites: u8[..96][8] = [[]; 8],
    plan_id: u8[..32] = [],
}

/// Metadata for one step in the top progress bar of `StepperForm`.
struct StepperStepMeta {
    id: u8[..32] = [],
    title: u8[..32] = [],
    title_zh: u8[..32] = [],
    heading: u8[..64] = [],
    heading_zh: u8[..64] = [],
    description: u8[..128] = [],
    description_zh: u8[..128] = [],
}

/// Typed events emitted by `StepperForm`.
enum StepperFormEvent {
    None,
    StepChanged,
    ValuesChanged,
    Completed,
    Reset,
}

fn set_u8_24(dst: u8[..24]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 24);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_32(dst: u8[..32]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 32);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_48(dst: u8[..48]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 48);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_64(dst: u8[..64]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 64);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_96(dst: u8[..96]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 96);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_128(dst: u8[..128]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 128);
    for i in 0..n { dst.push(src[i]); }
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn is_trimmed_nonempty(s: const u8[:]) -> bool {
    for i in 0..s.len {
        if s[i] != ' ' && s[i] != '\t' && s[i] != '\n' { return true; }
    }
    false
}

/// Convert a workspace name into a clean lowercase URL slug (`"Lumen Studio!" -> "lumen-studio"`).
fn slugify_workspace(input: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    var prev_dash = false;
    for i in 0..input.len {
        let c = input[i];
        if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') {
            if out.len < 96 { out.push(c); }
            prev_dash = false;
        } else if c >= 'A' && c <= 'Z' {
            if out.len < 96 { out.push(c + 32); }
            prev_dash = false;
        } else if (c == ' ' || c == '\t' || c == '-' || c == '_') && out.len > 0 && !prev_dash {
            if out.len < 96 { out.push('-'); }
            prev_dash = true;
        }
    }
    while out.len > 0 && out[out.len - 1] == '-' {
        out.resize(out.len - 1);
    }
    out
}

fn is_valid_slug(slug: const u8[:]) -> bool {
    var s: i64 = 0;
    var e: i64 = slug.len;
    while s < e && (slug[s] == ' ' || slug[s] == '\t') { s += 1; }
    while e > s && (slug[e - 1] == ' ' || slug[e - 1] == '\t') { e -= 1; }
    if e - s < 2 { return false; }
    if slug[s] == '-' || slug[e - 1] == '-' { return false; }
    var prev_dash = false;
    for i in s..e {
        let c = slug[i];
        if c == '-' {
            if prev_dash { return false; }
            prev_dash = true;
        } else if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') {
            prev_dash = false;
        } else {
            return false;
        }
    }
    true
}

fn is_valid_email(raw: const u8[:]) -> bool {
    var s: i64 = 0;
    var e: i64 = raw.len;
    while s < e && (raw[s] == ' ' || raw[s] == '\t') { s += 1; }
    while e > s && (raw[e - 1] == ' ' || raw[e - 1] == '\t') { e -= 1; }
    var at_idx: i64 = -1;
    for i in s..e {
        if raw[i] == ' ' { return false; }
        if raw[i] == '@' {
            if at_idx >= 0 { return false; }
            at_idx = i;
        }
    }
    if at_idx <= s || at_idx + 1 >= e { return false; }
    var has_dot = false;
    if raw[at_idx + 1] == '.' || raw[e - 1] == '.' { return false; }
    for i in (at_idx + 1)..e {
        if raw[i] == '.' { has_dot = true; }
    }
    has_dot
}

fn stepper_values_default(v: StepperValues&) {
    set_u8_96(v.workspace_name, "Lumen Studio");
    set_u8_96(v.workspace_slug, "lumen-studio");
    v.invite_count = 1;
    set_u8_96(v.invites[0], "maya@kense.dev");
    set_u8_32(v.plan_id, "pro");
}

root struct StepperForm {
    initialized: bool = false,
    id_str: u8[..96] = [],
    steps: StepperStepMeta[>..] = [],
    plans: StepperPlanOption[>..] = [],
    values: StepperValues = StepperValues { .. },
    step: i64 = 0,
    completed: bool = false,
    copied_url_at: f64 = -10.0,
    slug_manually_edited: bool = false,
    name_error: u8[..96] = [],
    slug_error: u8[..96] = [],
    invite_error: u8[..96] = [],
    shake_field: i64 = -1, // 0=name, 1=slug, 2=invite
    shake_at: f64 = -10.0,
    name_editor: kui::Editor = kui::Editor { .. },
    slug_editor: kui::Editor = kui::Editor { .. },
    invite_editor: kui::Editor = kui::Editor { .. },
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..96] = [],
    toast_at: f64 = -10.0,
    last_event: StepperFormEvent = StepperFormEvent.None,
}

fn seed_default_steps_and_plans(st: StepperForm&) {
    st.steps.resize(0);
    var s0 = StepperStepMeta { .. };
    set_u8_32(s0.id, "workspace");
    set_u8_32(s0.title, "Workspace");
    set_u8_32(s0.title_zh, "工作区");
    set_u8_64(s0.heading, "Name your workspace");
    set_u8_64(s0.heading_zh, "命名你的工作区");
    set_u8_128(s0.description, "This is where your team's projects live.");
    set_u8_128(s0.description_zh, "团队的所有项目与组件都将汇聚于此。");
    st.steps.push(s0);

    var s1 = StepperStepMeta { .. };
    set_u8_32(s1.id, "team");
    set_u8_32(s1.title, "Team");
    set_u8_32(s1.title_zh, "团队");
    set_u8_64(s1.heading, "Invite teammates");
    set_u8_64(s1.heading_zh, "邀请团队成员");
    set_u8_128(s1.description, "Collaborate in real time — you can always invite more people later.");
    set_u8_128(s1.description_zh, "输入邮箱添加协作成员，也可以稍后再邀请。");
    st.steps.push(s1);

    var s2 = StepperStepMeta { .. };
    set_u8_32(s2.id, "plan");
    set_u8_32(s2.title, "Plan");
    set_u8_32(s2.title_zh, "方案");
    set_u8_64(s2.heading, "Select a plan");
    set_u8_64(s2.heading_zh, "选择订阅方案");
    set_u8_128(s2.description, "Start free or unlock unlimited workspaces and SSO.");
    set_u8_128(s2.description_zh, "按需选择方案，随时可在计费设置中变更。");
    st.steps.push(s2);

    var s3 = StepperStepMeta { .. };
    set_u8_32(s3.id, "review");
    set_u8_32(s3.title, "Review");
    set_u8_32(s3.title_zh, "确认");
    set_u8_64(s3.heading, "Review setup");
    set_u8_64(s3.heading_zh, "核对创建信息");
    set_u8_128(s3.description, "Confirm your workspace configuration before launching.");
    set_u8_128(s3.description_zh, "确认无误后点击创建即可立即启用工作区。");
    st.steps.push(s3);

    st.plans.resize(0);
    var p0 = StepperPlanOption { .. };
    set_u8_32(p0.id, "starter");
    set_u8_48(p0.title, "Starter");
    set_u8_48(p0.title_zh, "基础版");
    set_u8_32(p0.price, "$0 / mo");
    set_u8_128(p0.description, "Up to 3 members and 5 active projects.");
    set_u8_128(p0.description_zh, "最多支持 3 位成员与 5 个活跃项目。");
    st.plans.push(p0);

    var p1 = StepperPlanOption { .. };
    set_u8_32(p1.id, "pro");
    set_u8_48(p1.title, "Pro");
    set_u8_48(p1.title_zh, "专业版");
    set_u8_32(p1.price, "$29 / mo");
    set_u8_128(p1.description, "Unlimited projects, SSO, and priority builds.");
    set_u8_128(p1.description_zh, "无限项目、单点登录与高优构建队列。");
    p1.has_badge = true;
    set_u8_24(p1.badge, "Popular");
    st.plans.push(p1);

    var p2 = StepperPlanOption { .. };
    set_u8_32(p2.id, "enterprise");
    set_u8_48(p2.title, "Scale");
    set_u8_48(p2.title_zh, "企业版");
    set_u8_32(p2.price, "$99 / mo");
    set_u8_128(p2.description, "Audit logs, dedicated region, and custom SLA.");
    set_u8_128(p2.description_zh, "完整审计日志、专属区域与定制 SLA。");
    st.plans.push(p2);
}

fn init_stepper_form(st: StepperForm&, id: const u8[:]) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_96(st.id_str, id);
    seed_default_steps_and_plans(st);
    stepper_values_default(st.values);
    st.step = 0;
    st.completed = false;
    st.copied_url_at = -10.0;
    st.slug_manually_edited = false;
    st.name_error.resize(0);
    st.slug_error.resize(0);
    st.invite_error.resize(0);
    st.shake_field = -1;
    st.shake_at = -10.0;
    st.name_editor = kui::editor_new(str(id, "-ws-name"), kui::InputMode.Single, "Lumen Studio");
    st.name_editor.set_text(st.values.workspace_name);
    st.slug_editor = kui::editor_new(str(id, "-ws-slug"), kui::InputMode.Single, "lumen-studio");
    st.slug_editor.set_text(st.values.workspace_slug);
    st.invite_editor = kui::editor_new(str(id, "-ws-invite"), kui::InputMode.Single, "teammate@kense.dev");
    st.loading = false;
    st.empty = false;
    st.toast_msg.resize(0);
    st.toast_at = -10.0;
    st.last_event = StepperFormEvent.None;
}

fn add_invite_email(st: StepperForm&, raw: const u8[:], now: f64) -> bool {
    var clean: u8[..96] = [];
    for i in 0..raw.len {
        let c = raw[i];
        if c == ' ' || c == ',' || c == ';' || c == '\t' { continue; }
        let lc = if c >= 'A' && c <= 'Z' { c + 32 } else { c };
        if clean.len < 96 { clean.push(lc); }
    }
    if clean.len == 0 { return false; }
    if !is_valid_email(clean) {
        set_u8_96(st.invite_error, "Enter a valid email like alex@company.com");
        st.shake_field = 2;
        st.shake_at = now;
        return false;
    }
    for i in 0..st.values.invite_count {
        if bytes_eq(st.values.invites[i], clean) {
            st.invite_error.resize(0);
            st.invite_editor.set_text("");
            return true;
        }
    }
    if st.values.invite_count < 8 {
        set_u8_96(st.values.invites[st.values.invite_count], clean);
        st.values.invite_count += 1;
    }
    st.invite_error.resize(0);
    st.invite_editor.set_text("");
    st.last_event = StepperFormEvent.ValuesChanged;
    true
}

fn remove_invite_at(st: StepperForm&, idx: i64) {
    if idx < 0 || idx >= st.values.invite_count { return; }
    for i in idx..(st.values.invite_count - 1) {
        var tmp: u8[..96] = [];
        set_u8_96(tmp, st.values.invites[i + 1]);
        set_u8_96(st.values.invites[i], tmp);
    }
    st.values.invite_count -= 1;
    st.last_event = StepperFormEvent.ValuesChanged;
}

fn next_or_submit(st: StepperForm&, now: f64) -> bool {
    if st.completed { return false; }
    if st.step == 0 {
        let name_ok = is_trimmed_nonempty(st.values.workspace_name);
        let slug_ok = is_valid_slug(st.values.workspace_slug);
        if name_ok { st.name_error.resize(0); } else { set_u8_96(st.name_error, "Give your workspace a name"); }
        if slug_ok { st.slug_error.resize(0); } else { set_u8_96(st.slug_error, "Use at least 2 lowercase letters, digits, or single hyphens"); }
        if !name_ok {
            st.shake_field = 0;
            st.shake_at = now;
            return false;
        }
        if !slug_ok {
            st.shake_field = 1;
            st.shake_at = now;
            return false;
        }
    } else if st.step == 1 {
        let pending = st.invite_editor.text_value();
        if is_trimmed_nonempty(pending) {
            if !add_invite_email(st, pending, now) { return false; }
        }
        st.invite_error.resize(0);
    }
    if st.step + 1 < st.steps.len {
        st.step += 1;
        st.last_event = StepperFormEvent.StepChanged;
        return true;
    }
    st.completed = true;
    st.last_event = StepperFormEvent.Completed;
    true
}

fn reset_wizard(st: StepperForm&) {
    st.completed = false;
    st.step = 0;
    st.slug_manually_edited = false;
    stepper_values_default(st.values);
    st.name_error.resize(0);
    st.slug_error.resize(0);
    st.invite_error.resize(0);
    st.name_editor.set_text(st.values.workspace_name);
    st.slug_editor.set_text(st.values.workspace_slug);
    st.invite_editor.set_text("");
    st.last_event = StepperFormEvent.Reset;
}

fn shake_dx(st: const StepperForm&, field_id: i64, now: f64) -> f32 {
    if st.shake_field != field_id { return 0.0; }
    let age = (now - st.shake_at) as f32;
    if age < 0.0 || age >= 0.38 { return 0.0; }
    let u = age / 0.38;
    (sin((u * 12.56637) as f64) as f32) * 3.5 * (1.0 - u)
}

fn render_inline_ed(
    ed: kui::Editor&,
    ui: kui_ui::Ui&,
    text_size: f32,
    ink: kgpui::Hsla,
    placeholder_c: kgpui::Hsla,
) -> kui_ui::El, kui::EditEvent {
    let ev = ed.handle_input(ui);
    let focused = ui.is_focused(ed.id);
    if ui.was_clicked(ed.id) { ui.set_focus(ed.id); }
    let has_val = ed.value.len > 0;
    let disp = if has_val { ed.value } else { ed.placeholder };
    let col = if has_val { ink } else { placeholder_c };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h(22.0)
        .flex_row()
        .items_center()
        .overflow_hidden()
        .cursor_text()
        .child(kui_ui::text_el(ui, disp).text_size(text_size).text_color(col).whitespace_nowrap());
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(14.0).ml(1.0).bg(ink));
    }
    return box, ev;
}

fn render(st: StepperForm&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_stepper_form(st, "stepper-form");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let en = !ui.chinese;
    let narrow = ui.viewport_w < 460.0;
    let base = kui_ui::eid_hash(st.id_str);

    if (now - st.shake_at) < 0.42 || (now - st.copied_url_at) < 1.8 || (now - st.toast_at) < 2.2 {
        ui.request_animation_frame();
    }

    if st.loading {
        return kui_ui::div(ui)
            .w_full()
            .max_w(500.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .p(20.0)
            .flex_col()
            .gap(14.0)
            .child(kui::pro_skeleton_bar(ui, 440.0, 18.0))
            .child(kui::pro_skeleton_bar(ui, 220.0, 16.0))
            .child(kui::pro_skeleton_bar(ui, 440.0, 36.0))
            .child(kui::pro_skeleton_bar(ui, 440.0, 36.0));
    }

    if st.empty || st.steps.len == 0 {
        let rest_btn, rest_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-empty-restore"),
            kui::tr(ui, "Load 4-step wizard", "加载默认四步向导"),
            kui::ProBtnStyle.Primary,
            30.0,
        );
        if rest_hit {
            st.empty = false;
            if st.steps.len == 0 { seed_default_steps_and_plans(st); }
        }
        return kui_ui::div(ui)
            .w_full()
            .max_w(500.0)
            .flex_col()
            .items_center()
            .gap(12.0)
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Tasks,
                kui::tr(ui, "No wizard steps configured", "尚未配置向导步骤"),
                kui::tr(ui, "Provide onboarding steps to guide users through setup.", "请添加步骤以引导用户完成初始化设置。"),
            ))
            .child(rest_btn);
    }

    // Keyboard Left/Right on Plan step
    if !st.completed && st.step == 2 && st.plans.len > 0 {
        var cur_pi: i64 = 0;
        for i in 0..st.plans.len {
            if bytes_eq(st.plans[i].id, st.values.plan_id) { cur_pi = i; break; }
        }
        if ui.key_pressed_named("ArrowLeft") {
            let prev = (cur_pi + st.plans.len - 1) % st.plans.len;
            set_u8_32(st.values.plan_id, st.plans[prev].id);
            st.last_event = StepperFormEvent.ValuesChanged;
        } else if ui.key_pressed_named("ArrowRight") {
            let nxt = (cur_pi + 1) % st.plans.len;
            set_u8_32(st.values.plan_id, st.plans[nxt].id);
            st.last_event = StepperFormEvent.ValuesChanged;
        }
    }

    // Top step indicator bar
    let total_steps = st.steps.len;
    var step_strip = kui_ui::div(ui)
        .w_full()
        .pt(16.0)
        .px_pad(20.0)
        .flex_row()
        .items_center()
        .gap(8.0);

    for idx in 0..total_steps {
        let is_done = st.completed || idx < st.step;
        let is_current = !st.completed && idx == st.step;
        let fill_f: f32 = if is_done || is_current { 1.0 } else { 0.0 };
        let stitle = if en { st.steps[idx].title } else { st.steps[idx].title_zh };

        let mark = kui_ui::div(ui)
            .size(16.0)
            .flex_none()
            .rounded_full()
            .bg(if is_done { p.accent_soft } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                if is_done {
                    kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.blue)
                } else {
                    kui_ui::text_el(ui, str(idx + 1))
                        .text_size(10.0)
                        .font_semibold()
                        .text_color(if is_current { p.blue } else { p.muted })
                }
            );

        let step_col = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(kui::pro_spring_bar(ui, fill_f, p.blue, 2.5))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .min_w(0.0)
                    .child(mark)
                    .child(
                        kui_ui::text_el(ui, stitle)
                            .text_size(10.5)
                            .font_semibold()
                            .text_color(if is_current { p.strong } else if is_done { p.text } else { p.muted })
                            .whitespace_nowrap()
                    )
            );

        let clickable_back = !st.completed && idx < st.step;
        if clickable_back {
            let jid = kui_ui::eid_index(base, 10 + idx);
            if ui.was_clicked(jid) {
                st.step = idx;
                st.last_event = StepperFormEvent.StepChanged;
            }
            step_strip = step_strip.child(
                kui_ui::div(ui)
                    .id_u64(jid)
                    .role(kgpui::Role.Button)
                    .aria_label(str("Jump back to ", stitle))
                    .tab_index(0)
                    .flex_1()
                    .min_w(0.0)
                    .p(3.0)
                    .rounded(6.0)
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .child(step_col)
            );
        } else {
            step_strip = step_strip.child(
                kui_ui::div(ui).flex_1().min_w(0.0).p(3.0).child(step_col)
            );
        }
    }

    // Active step pane or completion screen
    var pane = kui_ui::div(ui).w_full();
    if st.completed {
        var plan_title: u8[..48] = [];
        set_u8_48(plan_title, "Pro");
        for i in 0..st.plans.len {
            if bytes_eq(st.plans[i].id, st.values.plan_id) {
                set_u8_48(plan_title, if en { st.plans[i].title } else { st.plans[i].title_zh });
                break;
            }
        }
        let recently_copied = (now - st.copied_url_at) < 1.8;
        let copy_url_id = kui_ui::eid_index(base, 150);
        if ui.was_clicked(copy_url_id) {
            kui::clipboard_write(ui, str("https://kense.app/", st.values.workspace_slug));
            st.copied_url_at = now;
            set_u8_96(st.toast_msg, kui::tr(ui, "Workspace URL copied", "工作区链接已复制"));
            st.toast_at = now;
        }
        let copy_lbl = if recently_copied { kui::tr(ui, "Copied URL", "已复制链接") } else { kui::tr(ui, "Copy URL", "复制链接") };
        let copy_url_btn = kui_ui::div(ui)
            .id_u64(copy_url_id)
            .role(kgpui::Role.Button)
            .aria_label(copy_lbl)
            .tab_index(0)
            .h(28.0)
            .px_pad(10.0)
            .flex_none()
            .rounded(6.0)
            .bg(if recently_copied { p.green_soft } else { p.card })
            .hover_bg(if recently_copied { p.green_soft } else { p.hover })
            .border_1()
            .border_color(if recently_copied { p.green.opacity(0.38) } else { p.line_strong })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_icon(ui, if recently_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 13.5, if recently_copied { p.green } else { p.muted }))
            .child(kui_ui::text_el(ui, copy_lbl).text_size(12.5).font_medium().text_color(if recently_copied { p.green_ink } else { p.strong }).whitespace_nowrap());

        let reset_btn, reset_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-reset-wizard"),
            kui::ProIcon.Refresh,
            kui::tr(ui, "Reset", "重新开始"),
            kui::ProBtnStyle.Primary,
            28.0,
        );
        if reset_hit { reset_wizard(st); }

        pane = kui_ui::div(ui)
            .w_full()
            .py_pad(26.0)
            .px_pad(20.0)
            .flex_col()
            .items_center()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .size(40.0)
                    .mb(4.0)
                    .rounded_full()
                    .bg(p.green_soft)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 22.0, p.green))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace created", "工作区已创建就绪")).text_size(15.5).font_medium().text_color(p.strong))
            .child(
                kui_ui::text_el(ui, str(st.values.workspace_name, " · ", plan_title, " · kense.app/", st.values.workspace_slug))
                    .text_size(13.0)
                    .text_color(p.text)
            )
            .child(
                kui_ui::div(ui)
                    .mt(10.0)
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .justify_center()
                    .gap(8.0)
                    .child(copy_url_btn)
                    .child(reset_btn)
            );
    } else {
        let cur = if st.step >= 0 && st.step < total_steps { st.step } else { 0 };
        let heading = if en { st.steps[cur].heading } else { st.steps[cur].heading_zh };
        let desc = if en { st.steps[cur].description } else { st.steps[cur].description_zh };

        var body = kui_ui::div(ui).w_full();
        if cur == 0 {
            let name_ed, name_ev = render_inline_ed(st.name_editor, ui, 13.0, p.ink, p.faint);
            if name_ev == kui::EditEvent.Changed {
                set_u8_96(st.values.workspace_name, st.name_editor.text_value());
                if is_trimmed_nonempty(st.values.workspace_name) { st.name_error.resize(0); }
                if !st.slug_manually_edited {
                    let sl = slugify_workspace(st.values.workspace_name);
                    if sl.len > 0 {
                        set_u8_96(st.values.workspace_slug, sl);
                        st.slug_editor.set_text(sl);
                        st.slug_error.resize(0);
                    }
                }
                st.last_event = StepperFormEvent.ValuesChanged;
            } else if name_ev == kui::EditEvent.Submitted {
                next_or_submit(st, now);
            }

            let slug_ed, slug_ev = render_inline_ed(st.slug_editor, ui, 13.0, p.ink, p.faint);
            if slug_ev == kui::EditEvent.Changed {
                st.slug_manually_edited = true;
                set_u8_96(st.values.workspace_slug, st.slug_editor.text_value());
                if is_valid_slug(st.values.workspace_slug) { st.slug_error.resize(0); }
                st.last_event = StepperFormEvent.ValuesChanged;
            } else if slug_ev == kui::EditEvent.Submitted {
                next_or_submit(st, now);
            }

            let name_invalid = st.name_error.len > 0;
            let slug_invalid = st.slug_error.len > 0;
            let ndx = shake_dx(st, 0, now);
            let sdx = shake_dx(st, 1, now);

            var name_grp = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称")).text_size(12.0).font_medium().text_color(p.text).mb(6.0))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(38.0)
                        .px_pad(12.0)
                        .relative()
                        .left(ndx)
                        .rounded(8.0)
                        .bg(if name_invalid { p.red_soft } else if p.dark { p.subtle } else { p.card })
                        .border_1()
                        .border_color(if name_invalid { p.red.opacity(0.55) } else { p.line_strong })
                        .flex_row()
                        .items_center()
                        .child(name_ed)
                );
            if name_invalid {
                name_grp = name_grp.child(kui_ui::text_el(ui, st.name_error).text_size(12.0).text_color(p.red_ink).pt(5.0));
            }

            var slug_grp = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace URL", "工作区访问路径")).text_size(12.0).font_medium().text_color(p.text).mb(6.0))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(38.0)
                        .px_pad(12.0)
                        .relative()
                        .left(sdx)
                        .rounded(8.0)
                        .bg(if slug_invalid { p.red_soft } else if p.dark { p.subtle } else { p.card })
                        .border_1()
                        .border_color(if slug_invalid { p.red.opacity(0.55) } else { p.line_strong })
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, "kense.app/").text_size(13.0).text_color(p.muted).flex_none().whitespace_nowrap())
                        .child(slug_ed)
                );
            if slug_invalid {
                slug_grp = slug_grp.child(kui_ui::text_el(ui, st.slug_error).text_size(12.0).text_color(p.red_ink).pt(5.0));
            } else {
                slug_grp = slug_grp.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Lowercase letters, numbers, and single hyphens.", "支持小写字母、数字与单个连字符。"))
                        .text_size(12.0)
                        .text_color(p.muted)
                        .pt(5.0)
                );
            }

            body = kui_ui::div(ui).w_full().flex_col().gap(14.0).child(name_grp).child(slug_grp);
        } else if cur == 1 {
            let inv_ed, inv_ev = render_inline_ed(st.invite_editor, ui, 12.5, p.ink, p.faint);
            if inv_ev == kui::EditEvent.Changed {
                st.invite_error.resize(0);
                let txt = st.invite_editor.text_value();
                if txt.len > 0 && (txt[txt.len - 1] == ',' || txt[txt.len - 1] == ' ') {
                    add_invite_email(st, txt, now);
                }
            } else if inv_ev == kui::EditEvent.Submitted {
                let txt = st.invite_editor.text_value();
                if !is_trimmed_nonempty(txt) {
                    next_or_submit(st, now);
                } else {
                    add_invite_email(st, txt, now);
                }
            }

            let inv_invalid = st.invite_error.len > 0;
            let idx_dx = shake_dx(st, 2, now);
            var rm_idx: i64 = -1;

            var chips_wrap = kui_ui::div(ui)
                .w_full()
                .min_h(38.0)
                .p(5.0)
                .relative()
                .left(idx_dx)
                .rounded(8.0)
                .bg(if inv_invalid { p.red_soft } else { p.card })
                .border_1()
                .border_color(if inv_invalid { p.red.opacity(0.55) } else { p.line_strong })
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(5.0);

            for ii in 0..st.values.invite_count {
                let rm_b, rm_h = kui::pro_icon_btn(
                    ui,
                    str(st.id_str, "-rm-inv-", ii),
                    kui::ProIcon.Close,
                    "Remove",
                    18.0,
                    false,
                );
                if rm_h { rm_idx = ii; }
                chips_wrap = chips_wrap.child(
                    kui_ui::div(ui)
                        .h(24.0)
                        .pl(8.0)
                        .pr(4.0)
                        .flex_none()
                        .rounded(6.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui_ui::text_el(ui, st.values.invites[ii]).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(rm_b)
                );
            }
            if rm_idx >= 0 { remove_invite_at(st, rm_idx); }
            chips_wrap = chips_wrap.child(kui_ui::div(ui).flex_1().min_w(140.0).h(24.0).px_pad(4.0).flex_row().items_center().child(inv_ed));

            var team_grp = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .mb(6.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Email addresses", "成员邮箱地址")).text_size(12.0).font_medium().text_color(p.text))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Optional", "选填")).text_size(11.5).text_color(p.muted))
                )
                .child(chips_wrap);
            if inv_invalid {
                team_grp = team_grp.child(kui_ui::text_el(ui, st.invite_error).text_size(12.0).text_color(p.red_ink).pt(5.0));
            }
            team_grp = team_grp.child(
                kui_ui::text_el(ui, kui::tr(ui, "Type an email and press Enter or comma to add a chip.", "输入邮箱后按 Enter 或逗号生成标签，留空可直接继续。"))
                    .text_size(12.0)
                    .text_color(p.muted)
                    .pt(6.0)
            );
            body = team_grp;
        } else if cur == 2 {
            var choices = kui_ui::div(ui).w_full().gap(8.0);
            if narrow { choices = choices.flex_col(); } else { choices = choices.flex_row(); }

            for pi in 0..st.plans.len {
                let pl = st.plans[pi];
                let selected = bytes_eq(pl.id, st.values.plan_id);
                let pid = kui_ui::eid_index(base, 50 + pi);
                if ui.was_clicked(pid) {
                    set_u8_32(st.values.plan_id, pl.id);
                    st.last_event = StepperFormEvent.ValuesChanged;
                }
                let ptitle = if en { pl.title } else { pl.title_zh };
                let pdesc = if en { pl.description } else { pl.description_zh };

                var radio = kui_ui::div(ui)
                    .size(14.0)
                    .flex_none()
                    .rounded_full()
                    .border_1()
                    .border_color(if selected { p.blue } else { p.line_strong })
                    .flex_row()
                    .items_center()
                    .justify_center();
                if selected {
                    radio = radio.child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.blue));
                }

                var head_row = kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(6.0);
                var left_t = kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui_ui::text_el(ui, ptitle).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap());
                if pl.has_badge {
                    left_t = left_t.child(
                        kui_ui::div(ui)
                            .h(16.0)
                            .px_pad(5.0)
                            .flex_none()
                            .rounded(4.0)
                            .bg(p.accent_soft)
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, pl.badge).text_size(10.0).font_medium().text_color(p.blue).whitespace_nowrap())
                    );
                }
                head_row = head_row.child(left_t).child(radio);

                choices = choices.child(
                    kui_ui::div(ui)
                        .id_u64(pid)
                        .role(kgpui::Role.Button)
                        .aria_label(str(ptitle, " ", pl.price))
                        .tab_index(0)
                        .flex_1()
                        .min_w(0.0)
                        .p(12.0)
                        .rounded(8.0)
                        .bg(if selected { p.accent_soft } else { p.card })
                        .hover_bg(if selected { p.accent_soft } else { p.hover })
                        .border_1()
                        .border_color(if selected { p.blue.opacity(0.55) } else { p.line })
                        .cursor_pointer()
                        .flex_col()
                        .gap(4.0)
                        .child(head_row)
                        .child(kui_ui::text_el(ui, pl.price).text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, pdesc).text_size(11.5).text_color(p.text))
                );
            }
            body = choices;
        } else {
            // Review step
            var plan_sum: u8[..96] = [];
            set_u8_96(plan_sum, st.values.plan_id);
            for pi in 0..st.plans.len {
                if bytes_eq(st.plans[pi].id, st.values.plan_id) {
                    set_u8_96(plan_sum, str(if en { st.plans[pi].title } else { st.plans[pi].title_zh }, " · ", st.plans[pi].price));
                    break;
                }
            }
            var team_sum: u8[..128] = [];
            if st.values.invite_count == 0 {
                set_u8_128(team_sum, kui::tr(ui, "Just you for now", "暂不邀请其他成员"));
            } else {
                for ii in 0..st.values.invite_count {
                    if ii > 0 && team_sum.len + 2 < 128 {
                        team_sum.push(',');
                        team_sum.push(' ');
                    }
                    for k in 0..st.values.invites[ii].len {
                        if team_sum.len < 128 { team_sum.push(st.values.invites[ii][k]); }
                    }
                }
            }

            let r_labels: const u8[:][3] = [
                kui::tr(ui, "Workspace", "工作区"),
                kui::tr(ui, "Team", "团队成员"),
                kui::tr(ui, "Plan", "订阅方案"),
            ];
            let ws_val = str(st.values.workspace_name, " (kense.app/", st.values.workspace_slug, ")");

            var rev_box = kui_ui::div(ui)
                .w_full()
                .rounded(8.0)
                .border_1()
                .border_color(p.line)
                .bg(p.subtle)
                .flex_col();

            for ri in 0..3 {
                let eid_btn = kui_ui::eid_index(base, 80 + ri);
                if ui.was_clicked(eid_btn) {
                    st.step = ri;
                    st.last_event = StepperFormEvent.StepChanged;
                }
                let val_txt: const u8[:] = if ri == 0 { ws_val } else if ri == 1 { team_sum } else { plan_sum };
                var row = kui_ui::div(ui)
                    .w_full()
                    .py_pad(10.0)
                    .pl(12.0)
                    .pr(8.0)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(kui_ui::text_el(ui, r_labels[ri]).w(84.0).flex_none().text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, val_txt).flex_1().min_w(0.0).text_size(12.5).font_medium().text_color(p.ink))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_btn)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Edit step", "返回修改"))
                            .tab_index(0)
                            .h(24.0)
                            .px_pad(8.0)
                            .flex_none()
                            .rounded(5.0)
                            .hover_bg(p.hover)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Edit", "修改")).text_size(12.0).font_medium().text_color(p.blue).whitespace_nowrap())
                    );
                if ri > 0 { row = row.border_t_1().border_color(p.line); }
                rev_box = rev_box.child(row);
            }
            body = rev_box;
        }

        pane = kui_ui::div(ui)
            .w_full()
            .p(20.0)
            .flex_col()
            .child(kui_ui::text_el(ui, heading).text_size(15.0).font_medium().text_color(p.strong))
            .child(kui_ui::text_el(ui, desc).mt(2.0).text_size(13.0).text_color(p.text))
            .child(kui_ui::div(ui).mt(16.0).w_full().child(body));
    }

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(500.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(step_strip)
        .child(pane);

    if !st.completed {
        let is_last = st.step + 1 >= total_steps;
        let step_valid = if st.step == 0 {
            is_trimmed_nonempty(st.values.workspace_name) && is_valid_slug(st.values.workspace_slug)
        } else {
            true
        };
        let next_lbl = if is_last {
            kui::tr(ui, "Create workspace", "创建工作区")
        } else {
            kui::tr(ui, "Continue", "下一步")
        };

        var back_slot = kui_ui::div(ui);
        if st.step > 0 {
            let bb, bh = kui::pro_btn_icon(
                ui,
                str(st.id_str, "-foot-back"),
                kui::ProIcon.ChevronLeft,
                kui::tr(ui, "Back", "上一步"),
                kui::ProBtnStyle.Secondary,
                28.0,
            );
            if bh {
                st.step -= 1;
                st.last_event = StepperFormEvent.StepChanged;
            }
            back_slot = bb;
        }

        let next_btn, next_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-foot-next"),
            next_lbl,
            kui::ProBtnStyle.Primary,
            28.0,
        );
        if next_hit { next_or_submit(st, now); }

        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .h(52.0)
                .px_pad(20.0)
                .border_t_1()
                .border_color(p.line_soft)
                .flex_row()
                .items_center()
                .justify_between()
                .child(back_slot)
                .child(kui_ui::div(ui).opacity(if step_valid { 1.0 } else { 0.45 }).child(next_btn))
        );
    }

    var root_box = kui_ui::div(ui)
        .w_full()
        .relative()
        .flex_col()
        .gap(8.0)
        .child(card);

    if st.toast_msg.len > 0 && (now - st.toast_at) < 2.2 {
        root_box = root_box.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .child(kui::pro_toast_banner(ui, st.toast_msg, p.green))
        );
    }
    root_box
}

var g_demo: StepperForm = StepperForm { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_stepper_form(g_demo, "story-stepper-form");
    render(g_demo, ui)
}
