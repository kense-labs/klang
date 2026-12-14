// AiTranslate (MessageTranslation) — Stream a message translation in place and switch back to original text.
// Direct pure-K port of upstream KUI `registry/src/components/ai_translate.rs`
// and `apps/story/src/family_story/operations.rs` ("ai-translate").

namespace kui_ai_translate;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.pro_icons;
import primitives.ops_surface;
import components.pro_chrome;

struct TranslationRequest {
    ticket: i64,
    language_idx: i64,
}

struct Reading {
    language_idx: i64,  // -1 = none, 0..5 = English, Deutsch, Français, Español, 日本語, Português
    original: bool,
}

struct MessageTranslation {
    id_str: const u8[:],
    author: const u8[:],
    byline: const u8[:],
    detected: const u8[:],
    credit: const u8[:],
    reading: Reading,
    picker: bool = false,
    request_idx: i64 = -1,
    failed_idx: i64 = -1,
    fail_next: bool = false,
    stream_start: f64 = -1.0,
}

fn new(id: const u8[:] = "ai-translate") -> MessageTranslation {
    MessageTranslation {
        id_str: id,
        author: "Chloé Nguyen",
        byline: "",
        detected: "French",
        credit: "Claude Haiku 5.5",
        reading: Reading { language_idx: -1, original: true },
        picker: false,
        request_idx: -1,
        failed_idx: -1,
        fail_next: false,
        stream_start: -1.0,
    }
}

fn lang_code(idx: i64) -> const u8[:] {
    match idx {
        0 => "English",
        1 => "Deutsch",
        2 => "Français",
        3 => "Español",
        4 => "日本語",
        _ => "Português",
    }
}

fn language_name(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "English", "英语"),
        1 => kui::tr(ui, "German", "德语"),
        2 => kui::tr(ui, "French", "法语"),
        3 => kui::tr(ui, "Spanish", "西班牙语"),
        4 => kui::tr(ui, "Japanese", "日语"),
        _ => kui::tr(ui, "Portuguese", "葡萄牙语"),
    }
}

fn original_sentence(i: i64) -> const u8[:] {
    match i {
        0 => "Bonjour à toute l'équipe !",
        1 => "La version 4.2 de notre app est prête pour la revue, avec un mode hors ligne.",
        2 => "Les premiers essais montrent que la synchronisation prend trois secondes en moyenne.",
        3 => "Pouvez-vous vérifier les écrans de paiement avant jeudi ?",
        _ => "Merci pour ce sprint.",
    }
}

fn translated_sentence(lang_idx: i64, s_idx: i64) -> const u8[:] {
    if lang_idx == 1 {
        return match s_idx {
            0 => "Hallo zusammen!",
            1 => "Version 4.2 unserer App ist mit einem Offline-Modus zur Prüfung bereit.",
            2 => "Erste Tests zeigen eine durchschnittliche Synchronisierung von drei Sekunden.",
            3 => "Könnt ihr die Zahlungsansicht bis Donnerstag prüfen?",
            _ => "Danke für diesen Sprint.",
        };
    }
    if lang_idx == 3 {
        return match s_idx {
            0 => "¡Hola equipo!",
            1 => "La versión 4.2 está lista para revisión, con un modo sin conexión.",
            2 => "Las primeras pruebas muestran una sincronización media de tres segundos.",
            3 => "¿Podéis revisar las pantallas de pago antes del jueves?",
            _ => "Gracias por este sprint.",
        };
    }
    if lang_idx == 4 {
        return match s_idx {
            0 => "こんにちは。",
            1 => "オフラインモードを備えたバージョン4.2の審査準備ができました。",
            2 => "初回テストでは同期に平均3秒かかりました。",
            3 => "木曜日までに支払い画面を確認できますか？",
            _ => "今スプリントもありがとうございました。",
        };
    }
    if lang_idx == 5 {
        return match s_idx {
            0 => "Olá, equipe!",
            1 => "A versão 4.2 está pronta para revisão, com modo offline.",
            2 => "Os primeiros testes indicam três segundos de sincronização em média.",
            3 => "Podem rever os ecrãs de pagamento até quinta-feira?",
            _ => "Obrigado por este sprint.",
        };
    }
    match s_idx {
        0 => "Hello team!",
        1 => "Version 4.2 is ready for review, with an offline mode.",
        2 => "Early tests show that syncing takes three seconds on average.",
        3 => "Could you check the payment screens by Thursday?",
        _ => "Thanks for your work this sprint.",
    }
}

fn start_translation(st: MessageTranslation&, target: i64, rm: bool) {
    if target == 2 {
        // Source language (Français) -> show original
        st.request_idx = -1;
        st.failed_idx = -1;
        st.reading.original = true;
        st.stream_start = -1.0;
        return;
    }
    st.failed_idx = -1;
    if st.fail_next {
        st.fail_next = false;
        st.failed_idx = target;
        st.request_idx = -1;
        st.stream_start = -1.0;
        return;
    }
    if rm {
        st.reading.language_idx = target;
        st.reading.original = false;
        st.request_idx = -1;
        st.stream_start = -1.0;
    } else {
        st.request_idx = target;
        st.stream_start = kui_ui::now_secs();
    }
}

fn render(st: MessageTranslation&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pp = kui::pro_palette();
    let rm = kui::disabled_motion();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let compact = ui.viewport_w < 500.0;
    let tight = ui.viewport_w < 408.0;
    let inset: f32 = if compact { 16.0 } else { 20.0 };

    // Handle interactions
    let trigger_id = kui_ui::eid_index(base, 1);
    let toggle_orig_id = kui_ui::eid_index(base, 2);
    let retry_id = kui_ui::eid_index(base, 3);
    let fail_next_id = kui_ui::eid_index(base, 4);

    if ui.was_clicked(trigger_id) {
        st.picker = !st.picker;
    }
    for li in 0..6 {
        let lid = kui_ui::eid_index(base, 20 + li);
        if ui.was_clicked(lid) {
            st.picker = false;
            st.start_translation(li, rm);
        }
    }
    if ui.was_clicked(toggle_orig_id) && st.reading.language_idx >= 0 {
        st.picker = false;
        if st.reading.original {
            st.start_translation(st.reading.language_idx, rm);
        } else {
            st.request_idx = -1;
            st.failed_idx = -1;
            st.reading.original = true;
            st.stream_start = -1.0;
        }
    }
    if ui.was_clicked(retry_id) && st.failed_idx >= 0 {
        let target = st.failed_idx;
        st.failed_idx = -1;
        st.start_translation(target, rm);
    }
    if ui.was_clicked(fail_next_id) {
        st.fail_next = !st.fail_next;
    }

    // Advance in-place sentence streaming animation
    let stream_dur: f32 = 0.85;
    var streamed_count: i64 = 5;
    var stream_frac: f32 = 1.0;
    if st.request_idx >= 0 {
        let dt = (kui_ui::now_secs() - st.stream_start) as f32;
        if dt >= stream_dur || rm {
            st.reading.language_idx = st.request_idx;
            st.reading.original = false;
            st.request_idx = -1;
            st.stream_start = -1.0;
            streamed_count = 5;
            stream_frac = 1.0;
        } else {
            ui.request_animation_frame();
            stream_frac = kui_ui::clamp01(dt / stream_dur);
            streamed_count = max(1, min(5, floor(stream_frac * 5.0) as i64 + 1));
        }
    }

    let loading = st.request_idx >= 0;
    let has_result = st.reading.language_idx >= 0;

    // Build message text (with in-place progressive replacement during streaming)
    var msg_box = kui_ui::div(ui).w_full().flex_col().gap(3.0);
    if loading {
        var new_buf: u8[..512] = [];
        for si in 0..streamed_count {
            if si > 0 { new_buf.append(" "); }
            new_buf.append(translated_sentence(st.request_idx, si));
        }
        msg_box = msg_box.child(
            kui_ui::text_el(ui, new_buf)
                .text_size(14.5)
                .line_height(22.5)
                .text_color(p.ink)
        );
        if streamed_count < 5 {
            var old_buf: u8[..512] = [];
            for si in streamed_count..5 {
                if si > streamed_count { old_buf.append(" "); }
                if st.reading.original || st.reading.language_idx < 0 {
                    old_buf.append(original_sentence(si));
                } else {
                    old_buf.append(translated_sentence(st.reading.language_idx, si));
                }
            }
            let dim = 0.45 + 0.30 * (1.0 - stream_frac);
            msg_box = msg_box.child(
                kui_ui::text_el(ui, old_buf)
                    .text_size(14.5)
                    .line_height(22.5)
                    .text_color(p.ink.opacity(dim))
            );
        }
    } else {
        var full_buf: u8[..512] = [];
        for si in 0..5 {
            if si > 0 { full_buf.append(" "); }
            if st.reading.original || st.reading.language_idx < 0 {
                full_buf.append(original_sentence(si));
            } else {
                full_buf.append(translated_sentence(st.reading.language_idx, si));
            }
        }
        msg_box = msg_box.child(
            kui_ui::text_el(ui, full_buf)
                .text_size(14.5)
                .line_height(22.5)
                .text_color(p.ink)
        );
    }

    // Trigger label
    let trigger_label: const u8[:] = if loading {
        lang_code(st.request_idx)
    } else if !st.reading.original && st.reading.language_idx >= 0 {
        lang_code(st.reading.language_idx)
    } else {
        kui::tr(ui, "Translate", "翻译")
    };

    let trigger = kui_ui::div(ui)
        .id_u64(trigger_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Translate", "翻译"))
        .expanded(st.picker)
        .tab_index(0)
        .w(128.0)
        .h(32.0)
        .px_pad(9.0)
        .flex_none()
        .rounded(radius)
        .bg(if st.picker { p.hover } else { p.panel })
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::glyph_icon(ui, kui::Glyph.Globe, 14.0, p.secondary))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .child(kui_ui::text_el(ui, trigger_label).text_size(13.0).font_medium().text_color(p.ink).truncate())
        )
        .child(kui::glyph_icon(ui, if st.picker { kui::Glyph.Up } else { kui::Glyph.Down }, 12.0, p.secondary));

    var controls = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0).child(trigger);
    if has_result && !loading {
        let toggle_lbl = if st.reading.original {
            kui::tr(ui, "Show translation", "查看译文")
        } else {
            kui::tr(ui, "Show original", "查看原文")
        };
        controls = controls.child(
            kui_ui::div(ui)
                .id_u64(toggle_orig_id)
                .role(kgpui::Role.Button)
                .aria_label(toggle_lbl)
                .tab_index(0)
                .min_w(120.0)
                .h(32.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(radius)
                .bg(p.panel)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, toggle_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    // Status row
    var status_buf: u8[..128] = [];
    if loading {
        status_buf.append(kui::tr(ui, "Translating to", "正在翻译成"));
        status_buf.append(" ");
        status_buf.append(language_name(ui, st.request_idx));
    } else if st.failed_idx >= 0 {
        status_buf.append(kui::tr(ui, "Couldn't translate", "翻译失败"));
    } else if !st.reading.original && st.reading.language_idx >= 0 {
        status_buf.append(kui::tr(ui, "Translated from", "译自"));
        status_buf.append(" ");
        status_buf.append(language_name(ui, 2));
    } else if has_result {
        status_buf.append(kui::tr(ui, "Showing original", "正在查看原文"));
    } else {
        status_buf.append(st.credit);
    }

    var status_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    if st.failed_idx >= 0 {
        status_row = status_row.child(kui::glyph_icon(ui, kui::Glyph.Alert, 14.0, p.danger));
    } else {
        let bm, has_bm = kui::infer_app_brand(st.credit);
        if has_bm {
            status_row = status_row.child(kui::brand_mark_el(ui, bm, 15.0, p.ink));
        }
    }
    status_row = status_row.child(
        kui_ui::text_el(ui, status_buf)
            .text_size(12.0)
            .text_color(if st.failed_idx >= 0 { p.danger } else { p.secondary })
            .whitespace_nowrap()
    );
    if st.failed_idx >= 0 {
        status_row = status_row.child(
            kui_ui::div(ui)
                .id_u64(retry_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Retry", "重试"))
                .tab_index(0)
                .h(26.0)
                .px_pad(9.0)
                .flex_none()
                .rounded(radius)
                .bg(p.stage)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    // Detected language badge
    var det_buf: u8[..64] = [];
    if !tight {
        det_buf.append(kui::tr(ui, "Detected", "检测到"));
        det_buf.append(" ");
    }
    det_buf.append(language_name(ui, 2));

    let byline_str: const u8[:] = if st.byline.len > 0 {
        st.byline
    } else {
        kui::tr(ui, "Mobile lead, Lyon · Oct 27, 09:14", "移动端负责人，里昂 · 10 月 27 日 09:14")
    };

    var card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(st.author)
        .w_full()
        .max_w(620.0)
        .p(inset)
        .flex_col()
        .gap(14.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(11.0)
                .child(kui::pro_person_avatar(ui, st.author, 34.0, false, kui::ProPresence.Online))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, st.author).text_size(14.0).font_semibold().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, byline_str).text_size(12.0).text_color(p.secondary).truncate())
                )
                .child(
                    kui_ui::div(ui)
                        .h(22.0)
                        .px_pad(8.0)
                        .flex_none()
                        .rounded(radius)
                        .bg(p.panel)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, det_buf).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                )
        )
        .child(msg_box)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(controls)
                .child(status_row)
        );

    // Language menu popover (inline dropdown panel when picker is open)
    if st.picker {
        var menu = kui_ui::div(ui)
            .w(232.0)
            .p(5.0)
            .flex_col()
            .gap(2.0)
            .rounded(radius)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_md()
            .child(
                kui_ui::div(ui)
                    .px_pad(8.0)
                    .py_pad(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Translate to", "翻译成")).text_size(11.5).text_color(p.secondary))
            );
        for li in 0..6 {
            let lid = kui_ui::eid_index(base, 20 + li);
            let is_orig = li == 2;
            let is_sel = if st.reading.original { is_orig } else { st.reading.language_idx == li };
            let sub_lbl = if is_orig {
                kui::tr(ui, "Original", "原文")
            } else {
                language_name(ui, li)
            };
            var check_box = kui_ui::div(ui).size(14.0).flex_none().flex_row().items_center().justify_center();
            if is_sel {
                check_box = check_box.child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.ink));
            }
            menu = menu.child(
                kui_ui::div(ui)
                    .id_u64(lid)
                    .role(kgpui::Role.MenuItem)
                    .aria_label(lang_code(li))
                    .tab_index(0)
                    .w_full()
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .bg(if is_sel { pp.select } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(check_box)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .child(kui_ui::text_el(ui, lang_code(li)).text_size(13.0).text_color(p.ink).truncate())
                    )
                    .child(kui_ui::text_el(ui, sub_lbl).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
            );
        }
        card = card.child(menu);
    }

    // Story option button below card: "Fail next translation"
    let fail_lbl = kui::tr(ui, "Fail next translation", "模拟下次翻译失败");
    let opt_bar = kui_ui::div(ui)
        .w_full()
        .max_w(620.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(fail_next_id)
                .role(kgpui::Role.Button)
                .aria_label(fail_lbl)
                .tab_index(0)
                .h(30.0)
                .px_pad(12.0)
                .flex_none()
                .rounded(radius)
                .bg(if st.fail_next { pp.red_soft } else { p.panel })
                .hover_bg(p.hover)
                .border_1()
                .border_color(if st.fail_next { p.danger.opacity(0.45) } else { p.line })
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, fail_lbl).text_size(12.0).font_medium().text_color(if st.fail_next { pp.red_ink } else { p.ink }).whitespace_nowrap())
        );

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card)
        .child(opt_bar)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:ai-translate");
    let sid_t = kui_ui::eid_child(sid, "time");
    var lang_idx: i64 = -1;
    var orig: bool = true;
    var picker: bool = false;
    var req_idx: i64 = -1;
    var fail_idx: i64 = -1;
    var fail_next: bool = false;
    var s_start: f64 = -1.0;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0; // packed: (lang_idx+1) + (req_idx+1)*10 + (fail_idx+1)*100 + picker*1000 + orig*2000 + fail_next*4000
            r.int_val = 2000; // orig=true, others -1/false
        }
        let v = r.int_val;
        lang_idx = (v % 10) - 1;
        req_idx = ((v / 10) % 10) - 1;
        fail_idx = ((v / 100) % 10) - 1;
        let flags = v / 1000;
        picker = (flags & 1) != 0;
        orig = (flags & 2) != 0;
        fail_next = (flags & 4) != 0;
    }
    {
        let rt .= ui.state_of(sid_t);
        if !rt.initialized {
            rt.initialized = true;
            rt.clock.start_secs = -1.0;
        }
        s_start = rt.clock.start_secs;
    }
    var st = MessageTranslation {
        id_str: "ai-translate",
        author: "Chloé Nguyen",
        byline: "",
        detected: "French",
        credit: "Claude Haiku 5.5",
        reading: Reading { language_idx: lang_idx, original: orig },
        picker: picker,
        request_idx: req_idx,
        failed_idx: fail_idx,
        fail_next: fail_next,
        stream_start: s_start,
    };
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        var flags: i64 = 0;
        if st.picker { flags |= 1; }
        if st.reading.original { flags |= 2; }
        if st.fail_next { flags |= 4; }
        r.int_val = (st.reading.language_idx + 1) + (st.request_idx + 1) * 10 + (st.failed_idx + 1) * 100 + flags * 1000;
    }
    {
        let rt .= ui.state_of(sid_t);
        rt.clock.start_secs = st.stream_start;
    }
    el
}
