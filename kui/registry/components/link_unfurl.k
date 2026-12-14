// LinkUnfurl — Message composer with live URL detection, Slide-animated rich preview card, example chips, and send retry.
// Source-to-source pure-K port of KUI `registry/src/components/link_unfurl.rs` & `extra_story/link_unfurl.rs`.

namespace kui_link_unfurl;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.editor;

struct LinkSample {
    label: u8[..24] = [],
    text_en: u8[..96] = [],
    text_zh: u8[..96] = [],
    url: u8[..96] = [],
}

struct LinkPreview {
    site_en: u8[..32] = [],
    site_zh: u8[..32] = [],
    title_en: u8[..64] = [],
    title_zh: u8[..64] = [],
    desc_en: u8[..128] = [],
    desc_zh: u8[..128] = [],
    has_art: bool = false,
}

enum LinkUnfurlEvent {
    Resolve,
    Cancel,
    Send,
    Open,
    Changed,
}

struct LinkUnfurl {
    initialized: bool = false,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    last_text: u8[..256] = [],
    url: u8[..128] = [],
    has_url: bool = false,
    preview: LinkPreview = LinkPreview {},
    has_preview: bool = false,
    resolving: bool = false,
    resolve_started_at: f64 = 0.0,
    sending: bool = false,
    send_started_at: f64 = 0.0,
    fail_send_once: bool = true,
    has_error: bool = false,
    opened_notice: bool = false,
    open: bool = true,
    presence: kui_ui::Slide = kui_ui::Slide {},
    samples: LinkSample[..4] = [],
    simulated: bool = true,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 64) { dst.push(s[i]); } }
fn set_u8_96(dst: u8[..96]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 96) { dst.push(s[i]); } }
fn set_u8_128(dst: u8[..128]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 128) { dst.push(s[i]); } }
fn set_u8_256(dst: u8[..256]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 256) { dst.push(s[i]); } }

fn is_trim_punct(c: u8) -> bool {
    c == '(' || c == ')' || c == '[' || c == ']' || c == '<' || c == '>'
        || c == ',' || c == '.' || c == ';' || c == '!' || c == '"' || c == '\''
}

fn starts_with(s: const u8[:], pfx: const u8[:]) -> bool {
    if s.len < pfx.len { return false; }
    for i in 0..pfx.len { if s[i] != pfx[i] { return false; } }
    true
}

fn first_url(text: const u8[:], out: u8[..128]&) -> bool {
    out.resize(0);
    var i: i64 = 0;
    while i < text.len {
        while i < text.len && (text[i] == ' ' || text[i] == '\n' || text[i] == '\t' || text[i] == '\r') { i += 1; }
        let start = i;
        while i < text.len && text[i] != ' ' && text[i] != '\n' && text[i] != '\t' && text[i] != '\r' { i += 1; }
        var a = start;
        var b = i;
        while a < b && is_trim_punct(text[a]) { a += 1; }
        while b > a && is_trim_punct(text[b - 1]) { b -= 1; }
        let tok = text[a..b];
        var rest_start: i64 = -1;
        if starts_with(tok, "https://") { rest_start = 8; }
        else if starts_with(tok, "http://") { rest_start = 7; }
        if rest_start >= 0 && rest_start < tok.len {
            let c0 = tok[rest_start];
            if c0 != '/' && c0 != '?' {
                set_u8_128(out, tok);
                return true;
            }
        }
    }
    false
}

fn resolve_preview_for(url: const u8[:]) -> LinkPreview {
    var pv = LinkPreview {};
    if url == "https://airbnb.com/rooms/482139" {
        set_u8_32(pv.site_en, "Airbnb"); set_u8_32(pv.site_zh, "Airbnb");
        set_u8_64(pv.title_en, "Rooftop loft in Alfama"); set_u8_64(pv.title_zh, "阿尔法玛屋顶公寓");
        set_u8_128(pv.desc_en, "A quiet house for the team · 4 bedrooms in Lisbon");
        set_u8_128(pv.desc_zh, "适合团队聚会的安静小屋 · 里斯本四居室");
        pv.has_art = true;
    } else if url == "https://figma.com/design/kui-workshop" {
        set_u8_32(pv.site_en, "Figma"); set_u8_32(pv.site_zh, "Figma");
        set_u8_64(pv.title_en, "KUI workshop"); set_u8_64(pv.title_zh, "KUI 工作坊");
        set_u8_128(pv.desc_en, "Design explorations and notes for review.");
        set_u8_128(pv.desc_zh, "供评审的设计探索与说明。");
    } else if url == "https://open.spotify.com/playlist/kui-studio" {
        set_u8_32(pv.site_en, "Spotify"); set_u8_32(pv.site_zh, "Spotify");
        set_u8_64(pv.title_en, "Studio listening"); set_u8_64(pv.title_zh, "工作室歌单");
        set_u8_128(pv.desc_en, "A shared playlist for focused work.");
        set_u8_128(pv.desc_zh, "一份适合专注工作的共享歌单。");
    } else {
        set_u8_32(pv.site_en, "Sample site"); set_u8_32(pv.site_zh, "样例网站");
        set_u8_64(pv.title_en, "A useful resource"); set_u8_64(pv.title_zh, "一份实用资料");
        set_u8_128(pv.desc_en, "An illustrative preview supplied by the host.");
        set_u8_128(pv.desc_zh, "由宿主提供的模拟链接预览。");
    }
    pv
}

fn make_sample(lbl: const u8[:], en: const u8[:], zh: const u8[:], url: const u8[:]) -> LinkSample {
    var s = LinkSample {};
    set_u8_24(s.label, lbl);
    set_u8_96(s.text_en, en);
    set_u8_96(s.text_zh, zh);
    set_u8_96(s.url, url);
    s
}

fn init_demo(st: LinkUnfurl&, chinese: bool) {
    if st.initialized { return; }
    st.initialized = true;
    st.samples.resize(0);
    st.samples.push(make_sample("Airbnb", "Found a place for the offsite, take a look", "找到了一处团建场地，来看看", "https://airbnb.com/rooms/482139"));
    st.samples.push(make_sample("Figma", "Here is the design for review", "这份设计稿可以评审了", "https://figma.com/design/kui-workshop"));
    st.samples.push(make_sample("Spotify", "A playlist for the studio", "工作室的歌单", "https://open.spotify.com/playlist/kui-studio"));

    st.editor = kui::editor_new("link-composer", kui::InputMode.Multi, "Message");
    let init_draft = if chinese {
        "找到了一处团建场地，来看看\nhttps://airbnb.com/rooms/482139"
    } else {
        "Found a place for the offsite, take a look\nhttps://airbnb.com/rooms/482139"
    };
    kui::set_text(st.editor, init_draft);
    set_u8_256(st.last_text, init_draft);
    st.has_url = first_url(init_draft, st.url);
    st.preview = resolve_preview_for(st.url);
    st.has_preview = true;
    st.open = true;
    st.presence.reset(1.0);
}

fn paint_alfama_art(ui: kui_ui::Ui&, w: f32, h: f32, dark: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Warm Lisbon sunset sky
    pb.add_rect(0.0, 0.0, w, h);
    pb.fill_into(dl, if dark { kui_ui::rgb(0x2d354a) } else { kui_ui::rgb(0xe8d9c8) });

    // Sun glow
    pb.reset();
    pb.add_circle(w * 0.74, h * 0.28, 34.0, 24);
    pb.fill_into(dl, kui_ui::rgb(0xf4c082).opacity(0.45));
    pb.reset();
    pb.add_circle(w * 0.74, h * 0.28, 17.0, 20);
    pb.fill_into(dl, kui_ui::rgb(0xfce3b8).opacity(0.85));

    // Tagus river horizon band
    pb.reset();
    pb.add_rect(0.0, h * 0.56, w, h * 0.18);
    pb.fill_into(dl, if dark { kui_ui::rgb(0x3a526e) } else { kui_ui::rgb(0x88adc4) });

    // Terracotta roofs & plaster facades of Alfama
    let roof1 = kui_ui::rgb(0xc66447);
    let roof2 = kui_ui::rgb(0xa94e36);
    let wall1 = if dark { kui_ui::rgb(0xd8c8b6) } else { kui_ui::rgb(0xf7efe4) };
    let wall2 = if dark { kui_ui::rgb(0xc7b199) } else { kui_ui::rgb(0xebd8be) };

    // Left building
    pb.reset(); pb.add_rect(14.0, h * 0.44, 118.0, h * 0.56); pb.fill_into(dl, wall1);
    pb.reset();
    pb.move_to(kui_ui::point(8.0, h * 0.44));
    pb.line_to(kui_ui::point(73.0, h * 0.27));
    pb.line_to(kui_ui::point(138.0, h * 0.44));
    pb.close();
    pb.fill_into(dl, roof1);

    // Center loft terrace
    pb.reset(); pb.add_rect(148.0, h * 0.50, 156.0, h * 0.50); pb.fill_into(dl, wall2);
    pb.reset();
    pb.move_to(kui_ui::point(140.0, h * 0.50));
    pb.line_to(kui_ui::point(226.0, h * 0.34));
    pb.line_to(kui_ui::point(312.0, h * 0.50));
    pb.close();
    pb.fill_into(dl, roof2);

    // Right hillside house
    pb.reset(); pb.add_rect(316.0, h * 0.40, w - 324.0, h * 0.60); pb.fill_into(dl, wall1);
    pb.reset();
    pb.move_to(kui_ui::point(310.0, h * 0.40));
    pb.line_to(kui_ui::point(378.0, h * 0.24));
    pb.line_to(kui_ui::point(w - 2.0, h * 0.40));
    pb.close();
    pb.fill_into(dl, roof1);

    // Arched windows
    let win_col = if dark { kui_ui::rgb(0x232a3a) } else { kui_ui::rgb(0x4a5b6c) };
    let wx: f32[5] = [36.0, 82.0, 178.0, 236.0, 348.0];
    for wi in 0..5 {
        pb.reset();
        pb.add_rounded_rect(wx[wi], h * 0.60, 20.0, 30.0, 10.0, 10.0);
        pb.fill_into(dl, win_col);
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn site_dot(ui: kui_ui::Ui&, site: const u8[:], p: kui::Paint) -> kui_ui::El {
    if site == "Figma" {
        return kui::brand_mark_el(ui, kui::BrandMark.Figma, 13.0, p.ink);
    }
    let col = if site == "Airbnb" {
        kui_ui::rgb(0xff5a5f)
    } else if site == "Spotify" {
        kui_ui::rgb(0x1db954)
    } else {
        p.bright
    };
    kui_ui::div(ui).w(10.0).h(10.0).rounded(5.0).bg(col).flex_none()
}

fn render(st: LinkUnfurl&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_demo(st, ui.chinese);

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let now = kui_ui::now_secs();

    // Handle async simulated resolve & send timers
    if st.resolving {
        if now - st.resolve_started_at >= 0.32 {
            st.resolving = false;
            st.preview = resolve_preview_for(st.url);
            st.has_preview = true;
            st.open = true;
            st.presence.duration(1.0, 0.42, ui.reduced_motion);
        } else {
            ui.request_animation_frame();
        }
    }
    if st.sending {
        if now - st.send_started_at >= 0.45 {
            st.sending = false;
            if st.fail_send_once {
                st.fail_send_once = false;
                st.has_error = true;
            } else {
                st.has_error = false;
                kui::set_text(st.editor, "");
                set_u8_256(st.last_text, "");
                st.has_url = false;
                st.has_preview = false;
                st.open = false;
                st.presence.reset(0.0);
            }
        } else {
            ui.request_animation_frame();
        }
    }

    st.editor.placeholder = kui::tr(ui, "Message", "消息");
    let ed_el, _ = kui::render_editor(st.editor, ui);
    let cur_text = kui::text_value(st.editor);
    if cur_text != st.last_text {
        set_u8_256(st.last_text, cur_text);
        var next_url: u8[..128] = [];
        let found = first_url(cur_text, next_url);
        if found != st.has_url || (found && next_url != st.url) {
            st.has_url = found;
            set_u8_128(st.url, next_url);
            st.has_preview = false;
            st.has_error = false;
            st.open = false;
            st.presence.reset(0.0);
            if found {
                st.resolving = true;
                st.resolve_started_at = now;
                ui.request_animation_frame();
            } else {
                st.resolving = false;
            }
        }
    }

    let pres_val, _, pres_act = st.presence.sample(now);
    if pres_act { ui.request_animation_frame(); }
    let progress = kui_ui::clamp01(pres_val);

    var panel = kui_ui::div(ui).id("link-unfurl")
        .w_full().max_w(576.0).pt(16.0).px_pad(18.0).pb(12.0).rounded(rad)
        .bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col().gap(10.0)
        .child(ed_el);

    if st.has_url {
        var controls = kui_ui::div(ui).w_full().flex().items_center().gap(8.0).flex_wrap();
        if st.resolving {
            controls = controls.child(kui_ui::text_el(ui, kui::tr(ui, "Loading preview…", "正在加载预览…")).text_size(12.0).text_color(p.secondary));
        } else if st.has_preview {
            let tog_id = kui_ui::eid_hash("link-toggle");
            if ui.was_clicked(tog_id) {
                st.open = !st.open;
                st.presence.duration(if st.open { 1.0 } else { 0.0 }, if st.open { 0.42 } else { 0.18 }, ui.reduced_motion);
            }
            let pv_title = kui::tr(ui, st.preview.title_en, st.preview.title_zh);
            controls = controls.child(
                kui_ui::div(ui).id_u64(tog_id).h(26.0).pl(8.0).pr(10.0).rounded(13.0)
                    .bg(if st.open { p.bright.opacity(0.11) } else { p.tray })
                    .border_1().border_color(if st.open { p.bright.opacity(0.34) } else { p.line })
                    .flex().items_center().gap(6.0).cursor_pointer().flex_none()
                    .child(site_dot(ui, st.preview.site_en, p))
                    .child(kui_ui::text_el(ui, pv_title).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        } else {
            let retry_id = kui_ui::eid_hash("link-retry");
            if ui.was_clicked(retry_id) {
                st.resolving = true;
                st.resolve_started_at = now;
            }
            controls = controls
                .child(kui_ui::text_el(ui, st.url).text_size(12.0).text_color(p.secondary))
                .child(
                    kui_ui::div(ui).id_u64(retry_id).h(26.0).px_pad(8.0).rounded(rad).bg(p.stage).border_1().border_color(p.line)
                        .flex().items_center().cursor_pointer().flex_none()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Try preview", "重试预览")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                );
        }

        let rem_id = kui_ui::eid_hash("link-remove");
        if ui.was_clicked(rem_id) {
            st.has_url = false;
            st.has_preview = false;
            st.resolving = false;
            st.open = false;
            st.presence.reset(0.0);
            kui::set_text(st.editor, kui::tr(ui, "Found a place for the offsite, take a look", "找到了一处团建场地，来看看"));
            set_u8_256(st.last_text, kui::text_value(st.editor));
        }
        controls = controls.child(
            kui_ui::div(ui).id_u64(rem_id).w(26.0).h(26.0).rounded(13.0)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, "×").text_size(13.0).text_color(p.secondary).whitespace_nowrap())
        );
        panel = panel.child(controls);

        if st.has_preview && (st.open || progress > 0.02) {
            let open_id = kui_ui::eid_hash("link-open");
            if ui.was_clicked(open_id) { st.opened_notice = !st.opened_notice; }
            let pv_site = kui::tr(ui, st.preview.site_en, st.preview.site_zh);
            let pv_title = kui::tr(ui, st.preview.title_en, st.preview.title_zh);
            let pv_desc = kui::tr(ui, st.preview.desc_en, st.preview.desc_zh);

            var card = kui_ui::div(ui).w_full().max_w(460.0).p(12.0).rounded(rad)
                .bg(p.panel).border_1().border_color(p.line).shadow_sm()
                .flex().flex_col().gap(4.0)
                .child(
                    kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex().items_center().gap(6.0)
                                .child(site_dot(ui, st.preview.site_en, p))
                                .child(kui_ui::text_el(ui, pv_site).text_size(12.0).font_medium().text_color(p.secondary).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(open_id).h(26.0).px_pad(8.0).rounded(rad)
                                .bg(p.stage).border_1().border_color(p.line)
                                .flex().items_center().cursor_pointer().flex_none()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Open link", "打开链接")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        )
                )
                .child(kui_ui::text_el(ui, pv_title).text_size(15.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, pv_desc).text_size(13.0).text_color(p.secondary));

            if st.preview.has_art {
                let art_w = min(434.0, max(280.0, ui.viewport_w - 140.0));
                card = card.child(
                    kui_ui::div(ui).mt(6.0).w(art_w).h(156.0).rounded(6.0).overflow_hidden()
                        .child(paint_alfama_art(ui, art_w, 156.0, ui.dark_mode))
                );
            }
            panel = panel.child(card.opacity(max(0.15, progress)));
        }
    }

    if st.has_error {
        panel = panel.child(
            kui_ui::text_el(ui, kui::tr(ui, "Simulated send failed; draft kept.", "模拟发送失败，草稿已保留。"))
                .text_size(12.5).text_color(p.danger)
        );
    }

    // Bottom bar: example chips + Send button
    var examples = kui_ui::div(ui).flex().items_center().gap(6.0).flex_wrap().flex_1().min_w(0.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Try", "试试")).text_size(12.0).text_color(p.secondary).whitespace_nowrap());
    for si in 0..st.samples.len {
        let sid = kui_ui::eid_hash(str("link-example-", si));
        if ui.was_clicked(sid) {
            let txt = kui::tr(ui, st.samples[si].text_en, st.samples[si].text_zh);
            let combined = str(txt, "\n", st.samples[si].url);
            kui::set_text(st.editor, combined);
            set_u8_256(st.last_text, combined);
            set_u8_128(st.url, st.samples[si].url);
            st.has_url = true;
            st.has_preview = false;
            st.has_error = false;
            st.open = false;
            st.presence.reset(0.0);
            st.resolving = true;
            st.resolve_started_at = now;
        }
        examples = examples.child(
            kui_ui::div(ui).id_u64(sid).h(28.0).px_pad(8.0).rounded(14.0)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().gap(5.0).cursor_pointer().flex_none()
                .child(site_dot(ui, st.samples[si].label, p))
                .child(kui_ui::text_el(ui, st.samples[si].label).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        );
    }

    let send_id = kui_ui::eid_hash("link-send");
    if ui.was_clicked(send_id) && !st.sending && kui::text_value(st.editor).len > 0 {
        st.sending = true;
        st.send_started_at = now;
        st.has_error = false;
    }
    let send_btn = kui_ui::div(ui).id_u64(send_id).w(36.0).h(36.0).rounded(18.0)
        .bg(p.bright).flex().items_center().justify_center().cursor_pointer().flex_none()
        .opacity(if st.sending { 0.6 } else { 1.0 })
        .child(kui::glyph_icon(ui, kui::Glyph.ArrowUp, 16.0, p.inverse));

    panel = panel.child(
        kui_ui::div(ui).w_full().pt(4.0).flex().items_center().justify_between().gap(8.0)
            .child(examples)
            .child(send_btn)
    );

    if st.simulated {
        panel = panel.child(
            kui_ui::text_el(ui, kui::tr(ui, "Simulated previews and sending", "模拟预览和发送"))
                .text_size(11.5).text_color(p.faint)
        );
    }

    kui_ui::div(ui).w_full().flex().flex_col().items_center().p(16.0).bg(p.stage).rounded(rad)
        .child(panel)
}

var preview_states: LinkUnfurl[24] = [LinkUnfurl {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:link_unfurl:session", true) {
        g_demo = LinkUnfurl {};
    }
    render(g_demo, ui)
}
