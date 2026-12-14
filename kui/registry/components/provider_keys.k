// CredentialPanel — Manage masked provider keys, connection tests, timed reveal,
// copy feedback, inline rotate/add validation, and reversible 5-second removal.
// Pure-K port of KUI registry/src/components/provider_keys.rs + family_story/operations/keys.rs.

namespace kui_provider_keys;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.clipboard;

struct Provider {
    id: const u8[:],
    name: const u8[:],
    prefix: const u8[:],
    console_host: const u8[:],
    brand: kui::BrandMark = kui::BrandMark.Claude,
    masked: u8[..48],
    secret: u8[..96],
    last_used_en: const u8[:],
    last_used_zh: const u8[:],
    valid: bool = false,
}

enum KeyAction {
    Test,
    Reveal,
    Copy,
    Remove,
    Restore,
}

struct RetestKey {
    provider_idx: i64 = -1,
    finish_at: f64 = 0.0,
}

struct Controls {
    idx: i64 = 0,
}

struct Removal {
    active: bool = false,
    mask: u8[..48],
    secret: u8[..96],
    valid: bool = false,
    expires_at: f64 = 0.0,
}

struct Form {
    active: bool = false,
    provider_idx: i64 = -1,
    pending_until: f64 = 0.0,
    error_en: const u8[:] = "",
    error_zh: const u8[:] = "",
    has_error: bool = false,
    tried: bool = false,
}

struct CredentialPanel {
    id_str: const u8[:],
    providers: Provider[5],
    editor: kui::Editor,
    form: Form,
    retesting: f64[5],
    removed: Removal[5],
    revealed_idx: i64 = -1,
    revealed_until: f64 = 0.0,
    copied_idx: i64 = -1,
    copied_ok: bool = true,
    copied_until: f64 = 0.0,
    notice_en: const u8[:] = "",
    notice_zh: const u8[:] = "",
    has_notice: bool = false,
    demo_mode: bool = true,
    max_width: f32 = 522.0,
}

fn copy48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    for i in 0..min(s.len, 48) { out.push(s[i]); }
    out
}

fn copy96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    for i in 0..min(s.len, 96) { out.push(s[i]); }
    out
}

fn clone_str(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for i in 0..s.len { out.push(s[i]); }
    out
}

fn starts_with(s: const u8[:], pre: const u8[:]) -> bool {
    if pre.len == 0 { return true; }
    if s.len < pre.len { return false; }
    for i in 0..pre.len {
        if s[i] != pre[i] { return false; }
    }
    true
}

fn ends_with_invalid(s: const u8[:]) -> bool {
    let suf = "invalid";
    if s.len < suf.len { return false; }
    let off = s.len - suf.len;
    for i in 0..suf.len {
        var c = s[off + i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        if c != suf[i] { return false; }
    }
    true
}

fn has_whitespace(s: const u8[:]) -> bool {
    for i in 0..s.len {
        if s[i] == ' ' || s[i] == '\t' || s[i] == '\n' { return true; }
    }
    false
}

fn make_masked(prefix: const u8[:], secret: const u8[:]) -> u8[..48] {
    let tail_start = max(0, secret.len - 4);
    let s = str(prefix, "••••", secret[tail_start..]);
    copy48(s)
}

fn paint_rotate_mark(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let starts: f32[2] = [0.45, PI + 0.45];
    for s in 0..2 {
        pb.reset();
        for i in 0..21 {
            let a: f32 = starts[s] + 2.52 * i / 20.0;
            let q = kui_ui::point(8.0 + 5.7 * cos(a), 8.0 + 5.7 * sin(a));
            if i == 0 { pb.move_to(q); } else { pb.line_to(q); }
        }
        pb.stroke_into(dl, 1.35, ink);
    }
    pb.reset();
    pb.move_to(kui_ui::point(2.0, 3.0));
    pb.line_to(kui_ui::point(2.0, 7.2));
    pb.line_to(kui_ui::point(6.0, 7.2));
    pb.move_to(kui_ui::point(14.0, 13.0));
    pb.line_to(kui_ui::point(14.0, 8.8));
    pb.line_to(kui_ui::point(10.0, 8.8));
    pb.stroke_into(dl, 1.35, ink);
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn paint_unset_ring(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..9 {
        pb.reset();
        for step in 0..4 {
            let a: f32 = (2.0 * PI) * (i + 0.55 * step / 3.0) / 9.0;
            let q = kui_ui::point(6.5 + 5.4 * cos(a), 6.5 + 5.4 * sin(a));
            if step == 0 { pb.move_to(q); } else { pb.line_to(q); }
        }
        pb.stroke_into(dl, 1.0, ink);
    }
    kui_ui::canvas_el(ui, 13.0, 13.0, dl.vertices)
}

fn paint_countdown_ring(ui: kui_ui::Ui&, frac: f32, size_px: f32, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = size_px * 0.5;
    let cy = size_px * 0.5;
    let rad = size_px * 0.42;
    let f = clamp(frac, 0.0, 1.0);
    if f > 0.01 {
        pb.reset();
        let segs: i64 = 18;
        for i in 0..(segs + 1) {
            let a = -PI * 0.5 + (2.0 * PI * f) * i / segs;
            let pt = kui_ui::point(cx + rad * cos(a), cy + rad * sin(a));
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, 1.3, ink);
    }
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn new(id: const u8[:] = "provider-keys") -> CredentialPanel {
    let base = kui_ui::eid_hash(id);
    // Exact upstream 5 providers from family_story/operations/keys.rs
    CredentialPanel {
        id_str: id,
        providers: [
            Provider {
                id: "anthropic",
                name: "Anthropic",
                prefix: "sk-ant-",
                console_host: "console.anthropic.com",
                brand: kui::BrandMark.Claude,
                masked: copy48("sk-ant-••••4f2a"),
                secret: copy96("sk-ant-sample-workspace-4f2a"),
                last_used_en: "Used 2 min ago",
                last_used_zh: "2 分钟前使用",
                valid: true,
            },
            Provider {
                id: "openai",
                name: "OpenAI",
                prefix: "sk-proj-",
                console_host: "platform.openai.com",
                brand: kui::BrandMark.OpenAi,
                masked: copy48("sk-proj-••••9c1e"),
                secret: copy96("sk-proj-sample-workspace-9c1e"),
                last_used_en: "Used 14 min ago",
                last_used_zh: "14 分钟前使用",
                valid: true,
            },
            Provider {
                id: "google",
                name: "Google AI",
                prefix: "AIza",
                console_host: "aistudio.google.com",
                brand: kui::BrandMark.Gemini,
                masked: copy48("AIza••••Qk7w"),
                secret: copy96("AIzasample-workspace-Qk7w"),
                last_used_en: "Used yesterday",
                last_used_zh: "昨天使用",
                valid: true,
            },
            Provider {
                id: "mistral",
                name: "Mistral",
                prefix: "",
                console_host: "console.mistral.ai",
                brand: kui::BrandMark.Mistral,
                masked: copy48("••••h7Qd"),
                secret: copy96("sample-workspace-h7Qd"),
                last_used_en: "Rejected 3 days ago",
                last_used_zh: "3 天前被拒绝",
                valid: false,
            },
            Provider {
                id: "xai",
                name: "xAI",
                prefix: "xai-",
                console_host: "console.x.ai",
                brand: kui::BrandMark.XAi,
                masked: [],
                secret: [],
                last_used_en: "",
                last_used_zh: "",
                valid: false,
            },
        ],
        editor: kui::editor_new("provider-key-editor", kui::InputMode.Single, "sk-…"),
        form: Form { active: false, provider_idx: -1, pending_until: 0.0, error_en: "", error_zh: "", has_error: false, tried: false },
        retesting: [0.0, 0.0, 0.0, 0.0, 0.0],
        removed: [
            Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
            Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
            Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
            Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
            Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
        ],
        revealed_idx: -1,
        revealed_until: 0.0,
        copied_idx: -1,
        copied_ok: true,
        copied_until: 0.0,
        notice_en: "",
        notice_zh: "",
        has_notice: false,
        demo_mode: true,
        max_width: 522.0,
    }
}

fn open_form(cp: CredentialPanel&, idx: i64, ui: kui_ui::Ui&) {
    if idx < 0 || idx >= 5 || cp.removed[idx].active { return; }
    if cp.form.active && cp.form.provider_idx == idx {
        cp.form.active = false;
        cp.editor.set_text("");
        return;
    }
    cp.revealed_idx = -1;
    cp.has_notice = false;
    cp.form.active = true;
    cp.form.provider_idx = idx;
    cp.form.pending_until = 0.0;
    cp.form.has_error = false;
    cp.form.tried = false;
    cp.editor.set_text("");
    ui.set_focus(cp.editor.id);
}

fn submit_form(cp: CredentialPanel&, now: f64) {
    if !cp.form.active || cp.form.pending_until > 0.0 { return; }
    let idx = cp.form.provider_idx;
    if idx < 0 || idx >= 5 { return; }
    let raw = cp.editor.text_value();
    let pre = cp.providers[idx].prefix;
    if pre.len > 0 && !starts_with(raw, pre) {
        cp.form.tried = true;
        cp.form.has_error = true;
        cp.form.error_en = "Check the required key prefix.";
        cp.form.error_zh = "请检查提供商密钥前缀。";
        return;
    }
    if raw.len < 8 || has_whitespace(raw) {
        cp.form.tried = true;
        cp.form.has_error = true;
        cp.form.error_en = "Use at least 8 characters, without spaces.";
        cp.form.error_zh = "请输入至少 8 个字符，不能包含空格。";
        return;
    }
    cp.form.has_error = false;
    cp.form.pending_until = now + 0.65;
}

fn render_inline_editor(ed: kui::Editor&, ui: kui_ui::Ui&, size_px: f32, ink: kgpui::Hsla, faint: kgpui::Hsla) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let empty = ed.value.len == 0;
    let display = if empty { ed.placeholder } else { ed.value[..] };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .aria_label(if ed.placeholder.len > 0 { ed.placeholder } else { "Provider key" })
        .tab_index(0)
        .w_full()
        .h_full()
        .flex_row()
        .items_center()
        .cursor_text()
        .child(
            kui_ui::text_el(ui, display)
                .text_size(size_px)
                .text_color(if empty { faint } else { ink })
                .truncate()
        );
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(size_px + 2.0).ml(1.0).bg(ink));
    }
    box
}

fn render(cp: CredentialPanel&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(cp.id_str);
    let now = kui_ui::now_secs();

    // Expire reveal & undo timers + resolve pending tests
    if cp.revealed_idx >= 0 && now >= cp.revealed_until {
        cp.revealed_idx = -1;
    }
    if cp.copied_idx >= 0 && now >= cp.copied_until {
        cp.copied_idx = -1;
    }
    for i in 0..5 {
        if cp.removed[i].active && now >= cp.removed[i].expires_at {
            cp.removed[i].active = false;
            cp.removed[i].mask.clear();
            cp.removed[i].secret.clear();
        }
        if cp.retesting[i] > 0.0 && now >= cp.retesting[i] {
            cp.retesting[i] = 0.0;
            // Match upstream operations/keys.rs: mistral initial key fails retest
            let ok = cp.providers[i].secret.len > 0 && !(i == 3 && cp.providers[i].secret.len == 21);
            cp.providers[i].valid = ok;
            if ok {
                cp.providers[i].last_used_en = "Tested just now";
                cp.providers[i].last_used_zh = "刚刚验证";
                cp.notice_en = "Tested just now";
                cp.notice_zh = "刚刚验证";
            } else {
                cp.providers[i].last_used_en = "Rejected just now";
                cp.providers[i].last_used_zh = "刚刚被拒绝";
                cp.notice_en = "Rejected just now";
                cp.notice_zh = "刚刚被拒绝";
            }
            cp.has_notice = true;
        }
    }
    if cp.form.active && cp.form.pending_until > 0.0 && now >= cp.form.pending_until {
        cp.form.pending_until = 0.0;
        let idx = cp.form.provider_idx;
        let key = cp.editor.text_value();
        if ends_with_invalid(key) {
            cp.form.has_error = true;
            cp.form.error_en = "Connection rejected. Check the key and retry.";
            cp.form.error_zh = "验证失败。请检查密钥后重试。";
        } else {
            cp.providers[idx].secret = copy96(key);
            cp.providers[idx].masked = make_masked(cp.providers[idx].prefix, key);
            cp.providers[idx].valid = true;
            cp.providers[idx].last_used_en = "Tested just now";
            cp.providers[idx].last_used_zh = "刚刚验证";
            cp.notice_en = "Key connected and saved.";
            cp.notice_zh = "密钥已验证并保存。";
            cp.has_notice = true;
            cp.form.active = false;
            cp.editor.set_text("");
        }
    }

    // Handle active editor events
    if cp.form.active {
        let idx = cp.form.provider_idx;
        cp.editor.placeholder = match idx {
            0 => "sk-ant-api03-…",
            1 => "sk-proj-…",
            2 => "AIza…",
            3 => kui::tr(ui, "Paste a key", "粘贴密钥"),
            _ => "xai-…",
        };
        let ev = cp.editor.handle_input(ui);
        match ev {
            Changed => {
                cp.form.has_error = false;
                cp.form.tried = false;
                cp.form.pending_until = 0.0;
            },
            Submitted => submit_form(cp, now),
            Cancelled => {
                cp.form.active = false;
                cp.editor.set_text("");
            },
            _ => {},
        }
    }

    // Find first unset provider for header Add key button
    var first_unset: i64 = -1;
    for i in 0..5 {
        if cp.providers[i].masked.len == 0 && !cp.removed[i].active {
            first_unset = i;
            break;
        }
    }

    let hdr_add_id = kui_ui::eid_child(base, "header-add");
    if first_unset >= 0 && ui.was_clicked(hdr_add_id) {
        open_form(cp, first_unset, ui);
    }

    // Row action clicks
    for i in 0..5 {
        let status_id = kui_ui::eid_index(kui_ui::eid_child(base, "status"), i);
        let add_id = kui_ui::eid_index(kui_ui::eid_child(base, "add"), i);
        let reveal_id = kui_ui::eid_index(kui_ui::eid_child(base, "reveal"), i);
        let copy_id = kui_ui::eid_index(kui_ui::eid_child(base, "copy"), i);
        let rotate_id = kui_ui::eid_index(kui_ui::eid_child(base, "rotate"), i);
        let remove_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), i);
        let undo_id = kui_ui::eid_index(kui_ui::eid_child(base, "undo"), i);
        let cancel_id = kui_ui::eid_index(kui_ui::eid_child(base, "cancel"), i);
        let test_id = kui_ui::eid_index(kui_ui::eid_child(base, "test"), i);
        let sample_id = kui_ui::eid_index(kui_ui::eid_child(base, "sample"), i);

        if ui.was_clicked(status_id) && cp.providers[i].masked.len > 0 && cp.retesting[i] <= 0.0 {
            cp.retesting[i] = now + 0.65;
        }
        if ui.was_clicked(add_id) || ui.was_clicked(rotate_id) {
            open_form(cp, i, ui);
        }
        if ui.was_clicked(reveal_id) {
            if cp.revealed_idx == i {
                cp.revealed_idx = -1;
            } else {
                cp.revealed_idx = i;
                cp.revealed_until = now + 5.0;
            }
        }
        if ui.was_clicked(copy_id) && cp.providers[i].secret.len > 0 {
            let ok = kui::clipboard_write(ui, cp.providers[i].secret[..]);
            cp.copied_idx = i;
            cp.copied_ok = ok;
            cp.copied_until = now + 1.5;
            cp.has_notice = true;
            if ok {
                cp.notice_en = "Key copied.";
                cp.notice_zh = "密钥已复制。";
            } else {
                cp.notice_en = "Clipboard unavailable.";
                cp.notice_zh = "剪贴板不可用。";
            }
        }
        if ui.was_clicked(remove_id) && cp.providers[i].masked.len > 0 {
            cp.removed[i].active = true;
            cp.removed[i].mask = copy48(cp.providers[i].masked[..]);
            cp.removed[i].secret = copy96(cp.providers[i].secret[..]);
            cp.removed[i].valid = cp.providers[i].valid;
            cp.removed[i].expires_at = now + 5.0;
            cp.providers[i].masked.clear();
            cp.providers[i].secret.clear();
            if cp.form.active && cp.form.provider_idx == i { cp.form.active = false; }
            if cp.revealed_idx == i { cp.revealed_idx = -1; }
            cp.retesting[i] = 0.0;
            cp.has_notice = true;
            cp.notice_en = "Key removed. Undo for five seconds.";
            cp.notice_zh = "密钥已移除，可在五秒内撤销。";
        }
        if ui.was_clicked(undo_id) && cp.removed[i].active {
            cp.providers[i].masked = copy48(cp.removed[i].mask[..]);
            cp.providers[i].secret = copy96(cp.removed[i].secret[..]);
            cp.providers[i].valid = cp.removed[i].valid;
            cp.removed[i].active = false;
            cp.has_notice = true;
            cp.notice_en = "Key restored.";
            cp.notice_zh = "密钥已恢复。";
        }
        if ui.was_clicked(cancel_id) {
            cp.form.active = false;
            cp.editor.set_text("");
        }
        if ui.was_clicked(test_id) {
            submit_form(cp, now);
        }
        if ui.was_clicked(sample_id) {
            let samp = str(cp.providers[i].prefix, "sample-workspace-7a2b");
            cp.editor.set_text(samp[..]);
            cp.form.has_error = false;
            ui.set_focus(cp.editor.id);
        }
    }

    let fit_w: f32 = min(cp.max_width, max(300.0, ui.viewport_w - 40.0));
    let small = fit_w < 500.0;

    // Header
    let head = kui_ui::div(ui)
        .w_full()
        .p(20.0)
        .gap(12.0)
        .flex_row()
        .items_start()
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Provider keys", "提供商密钥"))
                        .text_size(15.0)
                        .font_semibold()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Sample keys for this workspace. Connection tests run locally.",
                            "此工作区使用示例密钥，连接测试仅在本地运行。"
                        )
                    )
                        .text_size(13.0)
                        .text_color(p.secondary)
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(hdr_add_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Add a provider key", "添加提供商密钥"))
                .tab_index(if first_unset >= 0 { 0 } else { -1 })
                .flex_none()
                .h(36.0)
                .px_pad(11.0)
                .rounded(r)
                .border_1()
                .border_color(p.line)
                .opacity(if first_unset >= 0 { 1.0 } else { 0.45 })
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Plus, 15.0, p.ink))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Add key", "添加密钥"))
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );

    // Provider rows
    var list = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "provider-list"))
        .role(kgpui::Role.List)
        .w_full()
        .flex_col();

    for i in 0..5 {
        let prov = cp.providers[i];
        let is_unset = prov.masked.len == 0;
        let is_removed = cp.removed[i].active;
        let is_retesting = cp.retesting[i] > 0.0;
        let is_revealed = cp.revealed_idx == i;

        let mark = kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::brand_mark_el(ui, prov.brand, 20.0, p.ink));

        let key_str: u8[>..] = if is_revealed {
            clone_str(prov.secret[..])
        } else if is_unset {
            str(kui::tr(ui, "Get one at ", "获取密钥："), prov.console_host)
        } else {
            clone_str(prov.masked[..])
        };

        var key_el = kui_ui::text_el(ui, key_str[..])
            .text_size(13.0)
            .text_color(p.secondary)
            .truncate();
        if !is_unset { key_el = key_el.font_mono(); }

        // Status indicator
        let status_id = kui_ui::eid_index(kui_ui::eid_child(base, "status"), i);
        let status_txt = if is_retesting {
            kui::tr(ui, "Testing…", "验证中…")
        } else if is_unset {
            kui::tr(ui, "Not set", "未设置")
        } else if prov.valid {
            kui::tr(ui, "Connected", "已连接")
        } else {
            kui::tr(ui, "Invalid", "无效")
        };

        let status_icon = if is_retesting {
            kui::glyph_spinner(ui, (now * 1.1) as f32, 13.0, p.secondary)
        } else if is_unset {
            paint_unset_ring(ui, p.faint)
        } else if prov.valid {
            kui_ui::div(ui)
                .size(13.0)
                .flex_none()
                .rounded_full()
                .border_1()
                .border_color(p.success)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Check, 9.0, p.success))
        } else {
            kui_ui::div(ui)
                .size(13.0)
                .flex_none()
                .rounded_full()
                .border_1()
                .border_color(p.danger)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Alert, 9.0, p.danger))
        };

        var status_el = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(5.0)
            .h(22.0)
            .px_pad(4.0)
            .rounded(r)
            .child(status_icon)
            .child(kui_ui::text_el(ui, status_txt).text_size(12.5).text_color(p.secondary).whitespace_nowrap());
        if !is_unset {
            status_el = status_el
                .id_u64(status_id)
                .role(kgpui::Role.Button)
                .aria_label(str(kui::tr(ui, "Test connection · ", "测试连接 · "), prov.name))
                .tab_index(0)
                .cursor_pointer()
                .hover_bg(p.hover);
        }

        let meta_txt = if is_removed {
            kui::tr(ui, "Removed just now", "刚刚移除")
        } else if is_unset {
            ""
        } else {
            kui::tr(ui, prov.last_used_en, prov.last_used_zh)
        };

        // Actions
        let actions = if is_removed {
            let undo_id = kui_ui::eid_index(kui_ui::eid_child(base, "undo"), i);
            kui_ui::div(ui)
                .flex_none()
                .child(
                    kui_ui::div(ui)
                        .id_u64(undo_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Undo removal", "撤销移除"))
                        .tab_index(0)
                        .h(30.0)
                        .px_pad(10.0)
                        .rounded(r)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                )
        } else if is_unset {
            let add_id = kui_ui::eid_index(kui_ui::eid_child(base, "add"), i);
            kui_ui::div(ui)
                .flex_none()
                .child(
                    kui_ui::div(ui)
                        .id_u64(add_id)
                        .role(kgpui::Role.Button)
                        .aria_label(str(kui::tr(ui, "Add key · ", "添加密钥 · "), prov.name))
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(9.0)
                        .rounded(r)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(kui::glyph_icon(ui, kui::Glyph.Plus, 14.0, p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add key", "添加密钥")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                )
        } else {
            let reveal_id = kui_ui::eid_index(kui_ui::eid_child(base, "reveal"), i);
            let copy_id = kui_ui::eid_index(kui_ui::eid_child(base, "copy"), i);
            let rotate_id = kui_ui::eid_index(kui_ui::eid_child(base, "rotate"), i);
            let remove_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), i);
            let is_cp = cp.copied_idx == i;

            var rev_btn = kui_ui::div(ui)
                .id_u64(reveal_id)
                .role(kgpui::Role.Button)
                .aria_label(if is_revealed { kui::tr(ui, "Hide key", "隐藏密钥") } else { kui::tr(ui, "Reveal key", "显示密钥") })
                .tab_index(0)
                .relative()
                .size(30.0)
                .rounded(r)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Eye, 15.0, p.secondary));
            if is_revealed {
                let frac = clamp(((cp.revealed_until - now) / 5.0) as f32, 0.0, 1.0);
                rev_btn = rev_btn.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(1.0)
                        .right(1.0)
                        .child(paint_countdown_ring(ui, frac, 10.0, p.secondary))
                );
            }

            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(rev_btn)
                .child(
                    kui_ui::div(ui)
                        .id_u64(copy_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Copy key", "复制密钥"))
                        .tab_index(0)
                        .size(30.0)
                        .rounded(r)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(kui::glyph_icon(
                            ui,
                            if is_cp { if cp.copied_ok { kui::Glyph.Check } else { kui::Glyph.Alert } } else { kui::Glyph.Copy },
                            15.0,
                            if is_cp { if cp.copied_ok { p.success } else { p.danger } } else { p.secondary }
                        ))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(rotate_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Rotate key", "更换密钥"))
                        .tab_index(0)
                        .size(30.0)
                        .rounded(r)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(paint_rotate_mark(ui, p.secondary))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(remove_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Remove key", "移除密钥"))
                        .tab_index(0)
                        .size(30.0)
                        .rounded(r)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(kui::glyph_icon(ui, kui::Glyph.Trash, 15.0, p.secondary))
                )
        };

        let main_row = if small {
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(mark)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .child(kui_ui::text_el(ui, prov.name).text_size(14.0).font_medium().text_color(p.ink).truncate())
                        )
                        .child(status_el)
                )
                .child(kui_ui::div(ui).pl(30.0).child(key_el))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .pl(30.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, meta_txt).text_size(12.0).text_color(p.secondary).truncate())
                        .child(actions)
                )
        } else {
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(mark)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, prov.name).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(key_el)
                )
                .child(
                    kui_ui::div(ui)
                        .w(116.0)
                        .flex_none()
                        .flex_col()
                        .gap(1.0)
                        .child(status_el)
                        .child(kui_ui::text_el(ui, meta_txt).text_size(11.5).text_color(p.secondary).truncate())
                )
                .child(actions)
        };

        var row_wrap = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(kui_ui::eid_child(base, "provider-row"), i))
            .role(kgpui::Role.ListItem)
            .w_full()
            .px_pad(20.0)
            .py_pad(12.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .child(main_row);

        // Inline add/rotate form when active for this provider
        if cp.form.active && cp.form.provider_idx == i {
            let pending = cp.form.pending_until > 0.0;
            let form_lbl: u8[>..] = if is_unset {
                str(prov.name, " API ", kui::tr(ui, "key", "密钥"))
            } else {
                str(kui::tr(ui, "New ", "新 "), prov.name, " ", kui::tr(ui, "key", "密钥"))
            };
            let helper: u8[>..] = if pending {
                clone_str(kui::tr(ui, "Testing connection…", "正在测试连接…"))
            } else if cp.form.has_error {
                clone_str(kui::tr(ui, cp.form.error_en, cp.form.error_zh))
            } else if is_unset {
                str(kui::tr(ui, "Create a key at ", "创建密钥："), prov.console_host)
            } else {
                str(kui::tr(ui, "Keeps the current key until verified: ", "验证通过前保留原密钥："), prov.masked[..])
            };
            let save_lbl = if pending {
                kui::tr(ui, "Testing…", "验证中…")
            } else if is_unset {
                kui::tr(ui, "Save key", "保存密钥")
            } else {
                kui::tr(ui, "Rotate", "更换")
            };

            let cancel_id = kui_ui::eid_index(kui_ui::eid_child(base, "cancel"), i);
            let test_id = kui_ui::eid_index(kui_ui::eid_child(base, "test"), i);
            let sample_id = kui_ui::eid_index(kui_ui::eid_child(base, "sample"), i);

            let input_row = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .h(34.0)
                        .px_pad(10.0)
                        .rounded(r)
                        .bg(p.stage)
                        .border_1()
                        .border_color(if cp.form.has_error { p.danger } else { p.line })
                        .flex_row()
                        .items_center()
                        .child(render_inline_editor(cp.editor, ui, 13.0, p.ink, p.faint))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(cancel_id)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .flex_none()
                        .h(34.0)
                        .px_pad(10.0)
                        .rounded(r)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(test_id)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .flex_none()
                        .h(34.0)
                        .px_pad(12.0)
                        .rounded(r)
                        .bg(p.bright)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, save_lbl).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
                );

            row_wrap = row_wrap.child(
                kui_ui::div(ui)
                    .w_full()
                    .pt(10.0)
                    .flex_col()
                    .gap(6.0)
                    .child(kui_ui::text_el(ui, form_lbl[..]).text_size(12.5).font_medium().text_color(p.ink))
                    .child(input_row)
                    .child(
                        kui_ui::text_el(ui, helper[..])
                            .text_size(12.0)
                            .text_color(if cp.form.has_error { p.danger } else { p.secondary })
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(sample_id)
                                    .role(kgpui::Role.Button)
                                    .tab_index(0)
                                    .h(24.0)
                                    .px_pad(6.0)
                                    .rounded(r)
                                    .flex_row()
                                    .items_center()
                                    .cursor_pointer()
                                    .hover_bg(p.hover)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Use sample key", "使用示例密钥")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                            )
                    )
            );
        }

        list = list.child(row_wrap);
    }

    let footer_txt = if cp.has_notice {
        kui::tr(ui, cp.notice_en, cp.notice_zh)
    } else {
        kui::tr(
            ui,
            "Demo keys stay in memory. Nothing is sent or logged.",
            "示例密钥仅存于内存，不会发送或记录。"
        )
    };

    kui_ui::div(ui)
        .id_u64(base)
        .w(fit_w)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(head)
        .child(list)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(18.0)
                .py_pad(10.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Lock, 14.0, p.faint))
                .child(
                    kui_ui::text_el(ui, footer_txt)
                        .text_size(12.0)
                        .text_color(p.secondary)
                )
        )
}

var g_cp: CredentialPanel = CredentialPanel {
    id_str: "demo-provider-keys",
    providers: [
        Provider { id: "", name: "", prefix: "", console_host: "", brand: kui::BrandMark.Claude, masked: [], secret: [], last_used_en: "", last_used_zh: "", valid: false },
        Provider { id: "", name: "", prefix: "", console_host: "", brand: kui::BrandMark.OpenAi, masked: [], secret: [], last_used_en: "", last_used_zh: "", valid: false },
        Provider { id: "", name: "", prefix: "", console_host: "", brand: kui::BrandMark.Gemini, masked: [], secret: [], last_used_en: "", last_used_zh: "", valid: false },
        Provider { id: "", name: "", prefix: "", console_host: "", brand: kui::BrandMark.Mistral, masked: [], secret: [], last_used_en: "", last_used_zh: "", valid: false },
        Provider { id: "", name: "", prefix: "", console_host: "", brand: kui::BrandMark.XAi, masked: [], secret: [], last_used_en: "", last_used_zh: "", valid: false },
    ],
    editor: kui::Editor { id: 0, .. },
    form: Form { active: false, provider_idx: -1, pending_until: 0.0, error_en: "", error_zh: "", has_error: false, tried: false },
    retesting: [0.0, 0.0, 0.0, 0.0, 0.0],
    removed: [
        Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
        Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
        Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
        Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
        Removal { active: false, mask: [], secret: [], valid: false, expires_at: 0.0 },
    ],
    revealed_idx: -1,
    revealed_until: 0.0,
    copied_idx: -1,
    copied_ok: true,
    copied_until: 0.0,
    notice_en: "",
    notice_zh: "",
    has_notice: false,
    demo_mode: true,
    max_width: 522.0,
};
var g_cp_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_cp_init {
        g_cp = new("demo-provider-keys");
        g_cp_init = true;
    }
    render(g_cp, ui)
}
