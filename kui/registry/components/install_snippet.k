// InstallSnippet — Multi-framework quickstart guide with sliding framework tabs, package manager switcher, sample key generator, and copy feedback.
// Source-to-source pure-K port of KUI `registry/src/components/install_snippet.rs` & `extra_story/install_snippet.rs`.

namespace kui_install_snippet;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.clipboard;

struct InstallCommand {
    manager: u8[..24] = [],
    text: u8[..224] = [],
}

struct InstallStep {
    id: u8[..24] = [],
    title_en: u8[..48] = [],
    title_zh: u8[..48] = [],
    desc_en: u8[..96] = [],
    desc_zh: u8[..96] = [],
    filename: u8[..32] = [],
    snippets: InstallCommand[..3] = [],
    generate_key: bool = false,
}

struct InstallFramework {
    id: u8[..24] = [],
    label_en: u8[..24] = [],
    label_zh: u8[..24] = [],
    steps: InstallStep[..4] = [],
}

enum InstallSnippetEvent {
    KeyRequested,
    KeyCancelled,
    CopyFinished,
    ConfirmCancelled,
    ConfirmRequested,
}

struct InstallSnippet {
    initialized: bool = false,
    frameworks: InstallFramework[..6] = [],
    version: u8[..16] = [],
    key_placeholder: u8[..32] = [],
    selected: i64 = 0,
    manager: i64 = 0,
    framework_marker: kui_ui::Slide = kui_ui::Slide {},
    sequence: u64 = 0,
    key_pending: bool = false,
    key_started_at: f64 = 0.0,
    key_pending_fw: i64 = 0,
    key_pending_step: i64 = 0,
    has_key: bool = false,
    api_key: u8[..48] = [],
    done_mask: u64 = 0, // bit = fw * 4 + step
    has_copied: bool = false,
    copied_step: i64 = -1,
    copied_ok: bool = true,
    copied_at: f64 = 0.0,
}

fn set_u8_16(dst: u8[..16]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 16) { dst.push(s[i]); } }
fn set_u8_24(dst: u8[..24]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set_u8_96(dst: u8[..96]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 96) { dst.push(s[i]); } }
fn set_u8_224(dst: u8[..224]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 224) { dst.push(s[i]); } }

fn make_cmd(mgr: const u8[:], txt: const u8[:]) -> InstallCommand {
    var c = InstallCommand {};
    set_u8_24(c.manager, mgr);
    set_u8_224(c.text, txt);
    c
}

fn make_fw(
    id: const u8[:], l_en: const u8[:], l_zh: const u8[:],
    install_cmd: const u8[:], has_cli: bool,
    file: const u8[:], code_snippet: const u8[:],
) -> InstallFramework {
    var fw = InstallFramework {};
    set_u8_24(fw.id, id);
    set_u8_24(fw.label_en, l_en);
    set_u8_24(fw.label_zh, l_zh);

    var s0 = InstallStep {};
    set_u8_24(s0.id, "install");
    set_u8_48(s0.title_en, "Install"); set_u8_48(s0.title_zh, "安装");
    set_u8_96(s0.desc_en, "Add the dependency to your project.");
    set_u8_96(s0.desc_zh, "把依赖添加到你的项目。");
    if has_cli {
        s0.snippets.push(make_cmd("Cargo", install_cmd));
        s0.snippets.push(make_cmd("KUI CLI", "kui add button"));
    } else {
        s0.snippets.push(make_cmd("Terminal", install_cmd));
    }
    fw.steps.push(s0);

    var s1 = InstallStep { generate_key: true };
    set_u8_24(s1.id, "key");
    set_u8_48(s1.title_en, "Add a sample key"); set_u8_48(s1.title_zh, "添加样例密钥");
    set_u8_96(s1.desc_en, "The preview creates a sample key locally.");
    set_u8_96(s1.desc_zh, "此预览在本地生成样例密钥。");
    set_u8_32(s1.filename, ".env.example");
    s1.snippets.push(make_cmd("", "DEMO_API_KEY={{API_KEY}}"));
    fw.steps.push(s1);

    var s2 = InstallStep {};
    set_u8_24(s2.id, "code");
    set_u8_48(s2.title_en, "Start building"); set_u8_48(s2.title_zh, "开始开发");
    set_u8_32(s2.filename, file);
    s2.snippets.push(make_cmd("", code_snippet));
    fw.steps.push(s2);

    fw
}

fn init_demo(st: InstallSnippet&) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_16(st.version, "v0.1.0");
    set_u8_32(st.key_placeholder, "YOUR_SAMPLE_KEY");
    st.frameworks.resize(0);
    st.frameworks.push(make_fw(
        "desktop", "Desktop", "桌面",
        "cargo add kense-kui --rename kui", true,
        "src/main.rs",
        "use kui::components::button::Button;\n\nfn save_button() -> Button {\n    Button::new(\"save\")\n        .primary()\n        .label(\"Save changes\")\n}"
    ));
    st.frameworks.push(make_fw(
        "web", "Web", "网页",
        "rustup target add wasm32-unknown-unknown", false,
        "src/lib.rs",
        "use gpui::App;\n\nfn configure_preview(cx: &mut App) {\n    kui::init(cx);\n}"
    ));
    st.frameworks.push(make_fw(
        "library", "Library", "组件库",
        "cargo add kense-kui --rename kui --no-default-features", true,
        "src/lib.rs",
        "use kui::components::button::Button;\n\nfn cancel_button() -> Button {\n    Button::new(\"cancel\")\n        .secondary()\n        .label(\"Cancel\")\n}"
    ));
    st.frameworks.push(make_fw(
        "cli", "CLI", "CLI",
        "cargo install --path tools/cli", false,
        "Terminal",
        "kui init\nkui add button"
    ));
    st.selected = 0;
    st.manager = 0;
    st.framework_marker.reset(0.0);
}

fn done_bit(fw: i64, step: i64) -> u64 {
    1 << ((fw * 4 + step) as u64)
}

fn resolve_snippet(st: const InstallSnippet&, step_idx: i64, out: u8[..256]&) {
    out.resize(0);
    if st.selected >= st.frameworks.len { return; }
    let fw = st.frameworks[st.selected];
    if step_idx >= fw.steps.len { return; }
    let step = fw.steps[step_idx];
    if step.snippets.len == 0 { return; }
    let mi = if st.manager < step.snippets.len { st.manager } else { 0 };
    let raw = step.snippets[mi].text;
    let key_val: const u8[:] = if st.has_key { st.api_key } else { st.key_placeholder };
    let needle = "{{API_KEY}}";
    var i: i64 = 0;
    while i < raw.len && out.len < 256 {
        var matched = false;
        if i + needle.len <= raw.len {
            matched = true;
            for j in 0..needle.len {
                if raw[i + j] != needle[j] { matched = false; break; }
            }
        }
        if matched {
            for k in 0..key_val.len { if out.len < 256 { out.push(key_val[k]); } }
            i += needle.len;
        } else {
            out.push(raw[i]);
            i += 1;
        }
    }
}

fn format_sample_key(seq: u64) -> u8[..48] {
    var out: u8[..48] = [];
    let pfx = "sample_kui_";
    for i in 0..pfx.len { out.push(pfx[i]); }
    let d = str(seq);
    for _ in 0..max(0, 4 - d.len) { out.push('0'); }
    for i in 0..d.len { if out.len < 48 { out.push(d[i]); } }
    out
}

fn render(st: InstallSnippet&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_demo(st);

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let now = kui_ui::now_secs();
    let compact = ui.viewport_w < 480.0;

    // Settle simulated 320ms key generation
    if st.key_pending {
        if now - st.key_started_at >= 0.32 {
            st.key_pending = false;
            st.has_key = true;
            let k = format_sample_key(st.sequence);
            set_u8_48(st.api_key, k);
            st.done_mask = st.done_mask | done_bit(st.key_pending_fw, st.key_pending_step);
            st.has_copied = false;
        } else {
            ui.request_animation_frame();
        }
    }

    // Clear copy feedback after 1.8s
    if st.has_copied {
        if now - st.copied_at >= 1.8 {
            st.has_copied = false;
        } else {
            ui.request_animation_frame();
        }
    }

    let m_val, _, m_act = st.framework_marker.sample(now);
    if m_act { ui.request_animation_frame(); }

    let fw_count = st.frameworks.len;
    let tabs_w: f32 = min(472.0, max(300.0, ui.viewport_w - 84.0));
    let cell_w: f32 = (tabs_w - 6.0 - 2.0 * (fw_count - 1)) / fw_count;

    // Framework tab bar with sliding indicator pill
    var tabs = kui_ui::div(ui).id("install-frameworks").w(tabs_w).relative()
        .p(3.0).rounded(rad).bg(p.stage)
        .flex().items_center().gap(2.0)
        .child(
            kui_ui::div(ui).absolute().top(3.0).left(3.0 + m_val * (cell_w + 2.0))
                .w(cell_w).h(34.0).rounded(rad).bg(p.panel).border_1().border_color(p.line)
        );

    for fi in 0..fw_count {
        let fid = kui_ui::eid_hash(str("install-fw-", fi));
        if ui.was_clicked(fid) && st.selected != fi {
            st.selected = fi;
            st.key_pending = false;
            st.framework_marker.duration(fi, 0.24, ui.reduced_motion);
            let mc = if st.frameworks[fi].steps.len > 0 { st.frameworks[fi].steps[0].snippets.len } else { 0 };
            if st.manager >= mc { st.manager = max(0, mc - 1); }
            st.has_copied = false;
        }
        let lbl = kui::tr(ui, st.frameworks[fi].label_en, st.frameworks[fi].label_zh);
        let fw_id_str = st.frameworks[fi].id;
        let glyph = if fw_id_str == "desktop" { kui::Glyph.Folder }
            else if fw_id_str == "web" { kui::Glyph.Globe }
            else if fw_id_str == "library" { kui::Glyph.FileText }
            else { kui::Glyph.Arrow };

        var tbtn = kui_ui::div(ui).id_u64(fid).flex_1().min_w(0.0).h(34.0).px_pad(4.0).rounded(rad)
            .flex().items_center().justify_center().gap(6.0).cursor_pointer();
        if !compact {
            tbtn = tbtn.child(kui::glyph_icon(ui, glyph, 13.5, if st.selected == fi { p.ink } else { p.secondary }));
        }
        tbtn = tbtn.child(kui_ui::text_el(ui, lbl).text_size(12.5).font_medium().text_color(if st.selected == fi { p.ink } else { p.secondary }).whitespace_nowrap());
        tabs = tabs.child(tbtn);
    }

    // Steps list
    var step_list = kui_ui::div(ui).w_full().flex().flex_col().gap(18.0);
    let cur_fw = st.frameworks[st.selected];
    for si in 0..cur_fw.steps.len {
        let step = cur_fw.steps[si];
        let done = (st.done_mask & done_bit(st.selected, si)) != 0;

        var snip_buf: u8[..256] = [];
        resolve_snippet(st, si, snip_buf);

        // Copy button
        let copy_id = kui_ui::eid_hash(str("install-copy-", si));
        if ui.was_clicked(copy_id) {
            let ok = kui::clipboard_write(ui, snip_buf);
            st.has_copied = true;
            st.copied_step = si;
            st.copied_ok = ok;
            st.copied_at = now;
            if ok { st.done_mask = st.done_mask | done_bit(st.selected, si); }
        }
        let is_copied = st.has_copied && st.copied_step == si && st.copied_ok;
        let copy_btn = kui_ui::div(ui).id_u64(copy_id).h(28.0).px_pad(8.0).rounded(rad)
            .flex().items_center().gap(4.0).cursor_pointer().flex_none()
            .child(kui::glyph_icon(ui, if is_copied { kui::Glyph.Check } else { kui::Glyph.Copy }, 13.5, if is_copied { p.success } else { p.secondary }))
            .child(kui_ui::text_el(ui, if is_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") }).text_size(11.5).text_color(p.secondary).whitespace_nowrap());

        // Step header row (+ optional Generate key button)
        var step_hdr = kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, step.title_en, step.title_zh)).text_size(13.5).font_medium().text_color(p.ink))
                    .child(
                        if step.desc_en.len > 0 {
                            kui_ui::text_el(ui, kui::tr(ui, step.desc_en, step.desc_zh)).text_size(12.5).text_color(p.secondary)
                        } else {
                            kui_ui::div(ui).h(0.0)
                        }
                    )
            );

        if step.generate_key {
            let key_id = kui_ui::eid_hash(str("install-key-", si));
            let pending_here = st.key_pending && st.key_pending_fw == st.selected && st.key_pending_step == si;
            if ui.was_clicked(key_id) {
                if pending_here {
                    st.key_pending = false;
                } else {
                    st.sequence += 1;
                    st.key_pending = true;
                    st.key_started_at = now;
                    st.key_pending_fw = st.selected;
                    st.key_pending_step = si;
                }
            }
            let klbl = if pending_here {
                kui::tr(ui, "Cancel", "取消")
            } else if st.has_key {
                kui::tr(ui, "Generate another key", "重新生成密钥")
            } else {
                kui::tr(ui, "Generate key", "生成密钥")
            };
            step_hdr = step_hdr.child(
                kui_ui::div(ui).id_u64(key_id).h(30.0).px_pad(10.0).rounded(rad)
                    .bg(if pending_here { p.stage } else { p.bright })
                    .border_1().border_color(if pending_here { p.line } else { p.bright })
                    .flex().items_center().justify_center().cursor_pointer().flex_none()
                    .child(kui_ui::text_el(ui, klbl).text_size(12.0).font_medium().text_color(if pending_here { p.ink } else { p.inverse }).whitespace_nowrap())
            );
        }

        // Code box top bar (manager tabs or filename + copy button)
        var top_bar = kui_ui::div(ui).w_full().min_h(34.0).px_pad(8.0).py_pad(3.0)
            .border_b_1().border_color(p.line)
            .flex().items_center().justify_between().gap(6.0);

        if si == 0 && step.snippets.len > 1 {
            var mgr_row = kui_ui::div(ui).flex().items_center().gap(4.0);
            for mi in 0..step.snippets.len {
                let mid = kui_ui::eid_hash(str("install-mgr-", mi));
                if ui.was_clicked(mid) {
                    st.manager = mi;
                    st.has_copied = false;
                }
                let active_m = st.manager == mi;
                mgr_row = mgr_row.child(
                    kui_ui::div(ui).id_u64(mid).h(26.0).px_pad(8.0).rounded(rad)
                        .bg(if active_m { p.hover } else { kui_ui::transparent_black() })
                        .flex().items_center().cursor_pointer().flex_none()
                        .child(kui_ui::text_el(ui, step.snippets[mi].manager).text_size(12.0).font_medium().text_color(if active_m { p.ink } else { p.secondary }).whitespace_nowrap())
                );
            }
            top_bar = top_bar.child(mgr_row);
        } else if step.filename.len > 0 {
            top_bar = top_bar.child(kui_ui::text_el(ui, step.filename).text_size(12.0).text_color(p.secondary).whitespace_nowrap());
        } else if step.snippets.len > 0 {
            top_bar = top_bar.child(kui_ui::text_el(ui, step.snippets[0].manager).text_size(12.0).text_color(p.secondary).whitespace_nowrap());
        } else {
            top_bar = top_bar.child(kui_ui::div(ui).w(1.0));
        }
        top_bar = top_bar.child(copy_btn);

        // Code lines rendering
        var code_lines = kui_ui::div(ui).w_full().px_pad(10.0).py_pad(9.0).flex().flex_col().gap(2.0);
        var line_start: i64 = 0;
        var line_no: i64 = 1;
        while line_start <= snip_buf.len {
            var line_end = line_start;
            while line_end < snip_buf.len && snip_buf[line_end] != '\n' { line_end += 1; }
            let lslice = snip_buf[line_start..line_end];

            var lrow = kui_ui::div(ui).w_full().flex().items_center().gap(8.0);
            if si == 2 {
                lrow = lrow.child(
                    kui_ui::div(ui).w(16.0).flex().justify_end().flex_none()
                        .child(kui_ui::text_el(ui, str(line_no)).text_size(12.0).font_mono().text_color(p.faint).whitespace_nowrap())
                );
            }
            if si == 0 && lslice.len > 0 {
                var verb_end: i64 = 0;
                while verb_end < lslice.len && lslice[verb_end] != ' ' { verb_end += 1; }
                let verb = lslice[0..verb_end];
                let rest = lslice[verb_end..lslice.len];
                lrow = lrow
                    .child(kui_ui::text_el(ui, verb).text_size(12.5).font_mono().text_color(p.bright).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, rest).text_size(12.5).font_mono().text_color(p.ink));
            } else {
                let disp: const u8[:] = if lslice.len == 0 { " " } else { lslice };
                lrow = lrow.child(kui_ui::text_el(ui, disp).text_size(12.5).font_mono().text_color(p.ink));
            }
            code_lines = code_lines.child(lrow);
            if line_end >= snip_buf.len { break; }
            line_start = line_end + 1;
            line_no += 1;
        }

        let badge = kui_ui::div(ui).w(24.0).h(24.0).rounded(12.0).border_1().border_color(p.line)
            .bg(if done { p.success.opacity(0.14) } else { p.panel })
            .flex().items_center().justify_center().flex_none()
            .child(
                if done {
                    kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.success)
                } else {
                    kui_ui::text_el(ui, str(si + 1)).text_size(11.5).font_medium().text_color(p.secondary).whitespace_nowrap()
                }
            );

        let code_box = kui_ui::div(ui).w_full().rounded(rad).border_1().border_color(p.line).bg(p.stage)
            .flex().flex_col()
            .child(top_bar)
            .child(code_lines);

        step_list = step_list.child(
            kui_ui::div(ui).w_full().flex().items_start().gap(10.0)
                .child(badge)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(8.0)
                        .child(step_hdr)
                        .child(code_box)
                )
        );
    }

    let card = kui_ui::div(ui).id("install-snippet")
        .w_full().max_w(512.0).p(20.0).rounded(rad)
        .bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col().gap(16.0)
        .child(
            kui_ui::div(ui).w_full().flex().items_start().justify_between().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Get started in 30 seconds", "30 秒快速开始")).text_size(16.0).font_semibold().text_color(p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Three steps to your first component.", "三步接入你的第一个组件。")).text_size(13.5).text_color(p.secondary))
                )
                .child(kui_ui::text_el(ui, st.version).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(tabs)
        .child(step_list);

    kui_ui::div(ui).w_full().flex().flex_col().items_center().p(16.0).bg(p.stage).rounded(rad)
        .child(card)
}

var preview_states: InstallSnippet[24] = [InstallSnippet {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:install_snippet:session") {
        g_demo = InstallSnippet {};
    }
    render(g_demo, ui)
}
