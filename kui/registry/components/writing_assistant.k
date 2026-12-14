// Floating AI writing companion with atmospheric glow, streaming replies, and dictation.
// Pure-K port of KUI registry/src/components/writing_assistant.rs.

namespace kui_writing_assistant;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

let ICON_MIC: const u8[:] = "<path d=\"M12 3.5a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0v-5a3 3 0 0 1 3-3ZM6 11.5a6 6 0 0 0 12 0M12 17.5v3\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let THINKING_SECS: f32 = 0.24;
let WORD_STEP_SECS: f32 = 0.034;
let DICTATION_WORD_SECS: f32 = 0.14;

enum WritingRole {
    User,
    Assistant,
}

enum SpeechMode {
    Simulate,
    Hidden,
}

struct WritingSuggestion {
    id: u8[..16] = [],
    label: u8[..32] = [],
    prompt: u8[..128] = [],
}

struct WritingMessage {
    role: WritingRole = WritingRole.User,
    text: u8[..256] = [],
    accepted: bool = false,
}

root struct WritingAssistant {
    initialized: bool = false,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    msg_count: i64 = 0,
    messages: WritingMessage[8] = [
        WritingMessage {}, WritingMessage {}, WritingMessage {}, WritingMessage {},
        WritingMessage {}, WritingMessage {}, WritingMessage {}, WritingMessage {},
    ],
    streaming_idx: i64 = -1,
    stream_started: f64 = 0.0,
    listening: bool = false,
    dict_started: f64 = 0.0,
    last_prompt: u8[..160] = [],
    last_attempt: i64 = 0,
    copied_idx: i64 = -1,
    copied_at: f64 = -10.0,
    glow_intensity: kui_ui::Slide = kui_ui::Slide {},
    started_at: f64 = 0.0,
}

var g_writer: WritingAssistant = WritingAssistant {};

fn c16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 16 { dst.push(b); } } }
fn c32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 32 { dst.push(b); } } }
fn c128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 128 { dst.push(b); } } }
fn c160(dst: u8[..160]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 160 { dst.push(b); } } }
fn c256(dst: u8[..256]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 256 { dst.push(b); } } }

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn default_suggestions(zh: bool) -> WritingSuggestion[..4] {
    var out: WritingSuggestion[..4] = [];
    if zh {
        let ids: (const u8[:])[4] = ["polish", "shorter", "tone", "reply"];
        let lbls: (const u8[:])[4] = ["润色邮件", "精简篇幅", "调整语气", "起草回复"];
        let prms: (const u8[:])[4] = [
            "帮我润色这段客户跟进邮件，让表达更清晰得体。",
            "把这段更新压缩到两句话以内，只保留核心结论。",
            "把这段项目延期说明改得更真诚温和，同时给出明确时间点。",
            "起草一段简短回复，确认周四下午三点评审设计稿。",
        ];
        for i in 0..4 {
            var s = WritingSuggestion {};
            c16(s.id, ids[i]); c32(s.label, lbls[i]); c128(s.prompt, prms[i]);
            out.push(s);
        }
    } else {
        let ids: (const u8[:])[4] = ["polish", "shorter", "tone", "reply"];
        let lbls: (const u8[:])[4] = ["Polish my email", "Make it shorter", "Fix the tone", "Draft a reply"];
        let prms: (const u8[:])[4] = [
            "Polish my follow-up email so it reads clearly and confidently.",
            "Shorten this status update to two crisp sentences.",
            "Make the tone warmer while keeping the timeline clear.",
            "Draft a concise reply confirming Thursday at 3 PM for the review.",
        ];
        for i in 0..4 {
            var s = WritingSuggestion {};
            c16(s.id, ids[i]); c32(s.label, lbls[i]); c128(s.prompt, prms[i]);
            out.push(s);
        }
    }
    out
}

fn sample_writing_response(prompt: const u8[:], attempt: i64, zh: bool) -> const u8[:] {
    let v = attempt % 3;
    if zh {
        if contains_ci(prompt, "润色") || contains_ci(prompt, "polish") {
            return match v {
                0 => "您好，想跟进一下我们上周同步的方案进展。如果您这边已经看完核心条款，我们可以约在周四下午用十五分钟对齐下一步安排。",
                1 => "感谢您抽空审阅提案。若目前方向符合预期，我很乐意在本周四前配合完成上线排期与细节确认。",
                _ => "跟进一下上周发您的合作草案——随时告诉我您的修改意见，我们当天即可更新定稿。",
            };
        }
        if contains_ci(prompt, "精简") || contains_ci(prompt, "short") {
            return match v {
                0 => "本周已完成核心接口联调与压测，预计周五按时灰度发布。唯一待定项是法务终审签字。",
                1 => "核心联调已全部通过，周五准时开启灰度；法务确认后即可全量上线。",
                _ => "接口与压测均已就绪，待法务签字后于周五正式发布。",
            };
        }
        if contains_ci(prompt, "温和") || contains_ci(prompt, "warm") || contains_ci(prompt, "tone") {
            return match v {
                0 => "非常感谢大家的耐心配合。为了让交付体验更稳妥，我们将发布时间顺延至周三上午十点，届时会第一时间同步最新进展。",
                1 => "感谢团队一路支持！我们正在打磨最后几处交互细节，定于周三上午十点正式上线，确保呈现最完整的效果。",
                _ => "想提前和您同步一下：我们多预留了一天做全链路验证，周三上午十点准时交付，感谢理解与支持。",
            };
        }
        if contains_ci(prompt, "翻译") || contains_ci(prompt, "translate") {
            return match v {
                0 => "English: \"Introducing live workspace sync — edits, comments, and approvals now update instantaneously across desktop and web.\"",
                1 => "English: \"Real-time workspace sync is here. Every edit and review stays effortlessly aligned across all your devices.\"",
                _ => "English: \"Ship faster together: instant cross-platform sync is now live for every workspace.\"",
            };
        }
        return match v {
            0 => "收到，周四下午 3:00 完全没问题。我已经把最新版设计稿链接附在日历邀请里，届时我们重点过一下交互细节。",
            1 => "周四下午三点见！我提前整理好了三处关键改动说明，方便我们高效对齐。",
            _ => "已确认周四 15:00 的评审会议，期待听取您的反馈意见。",
        };
    }

    if contains_ci(prompt, "polish") || contains_ci(prompt, "email") {
        return match v {
            0 => "Hi Maya — following up on the proposal we shared on Tuesday. If the scope looks right on your end, let's lock in 15 minutes on Thursday to align on rollout.",
            1 => "Hi Maya, thanks again for reviewing the draft proposal. Whenever you're ready, I'd love to confirm the timeline so our team can reserve next week's build slot.",
            _ => "Quick check-in on Tuesday's proposal — happy to adjust any milestones before we kick off on Thursday.",
        };
    }
    if contains_ci(prompt, "short") {
        return match v {
            0 => "Core API integration and load testing are complete, keeping Friday's rollout on track. Final legal sign-off is the only open item.",
            1 => "Integration passed load testing; we ship Friday pending final legal sign-off.",
            _ => "Ready for Friday release — engineering is green, awaiting legal approval.",
        };
    }
    if contains_ci(prompt, "warm") || contains_ci(prompt, "tone") {
        return match v {
            0 => "Thanks so much for bearing with us while we get the details right. We're moving launch to Wednesday at 10 AM so everything feels rock-solid from minute one.",
            1 => "Really appreciate everyone's patience — taking one extra day to polish edge cases means we'll ship a much smoother release Wednesday morning at 10 AM.",
            _ => "Grateful for your flexibility! We'll wrap final QA tomorrow and go live Wednesday at 10 AM sharp.",
        };
    }
    if contains_ci(prompt, "translate") {
        return match v {
            0 => "Japanese: 「リアルタイム同期を公開しました。デスクトップとWebの間で変更が即座に反映されます。」",
            1 => "Spanish: «Sincronización en vivo disponible: cada cambio se actualiza al instante en escritorio y web.»",
            _ => "Spanish: «Ediciones y comentarios ahora se sincronizan en tiempo real.»",
        };
    }
    match v {
        0 => "Thursday at 3 PM works great — I've added the updated Figma frames to the calendar invite so we can walk through the key flows together.",
        1 => "Count me in for Thursday at 3 PM. I'll send a two-minute summary beforehand so we can jump straight into open decisions.",
        _ => "Confirmed for Thursday at 3 PM — looking forward to reviewing the final polish together.",
    }
}

fn ping_pong(t: f32, period: f32) -> f32 {
    let raw = t / period;
    let cycles = (raw / 2.0) as i64;
    var u = raw - cycles * 2.0;
    if u < 0.0 { u += 2.0; }
    let tri = if u <= 1.0 { u } else { 2.0 - u };
    tri * tri * (3.0 - 2.0 * tri)
}

fn render_spark_mark(ui: kui_ui::Ui&, dark: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let c_main = if dark { kui_ui::rgb(0xb98af0) } else { kui_ui::rgb(0xa651f0) };
    let c_rose = if dark { kui_ui::rgb(0xf06db5) } else { kui_ui::rgb(0xee3e9e) };
    let c_blue = kui_ui::rgb(0x4fb0fe);
    // Main 4-point star centered at (7.5, 6.2)
    pb.move_to(kui_ui::point(7.5, 1.5));
    pb.cubic_to(kui_ui::point(7.8, 4.4), kui_ui::point(9.1, 5.7), kui_ui::point(12.0, 6.0));
    pb.cubic_to(kui_ui::point(9.1, 6.3), kui_ui::point(7.8, 7.6), kui_ui::point(7.5, 10.5));
    pb.cubic_to(kui_ui::point(7.2, 7.6), kui_ui::point(5.9, 6.3), kui_ui::point(3.0, 6.0));
    pb.cubic_to(kui_ui::point(5.9, 5.7), kui_ui::point(7.2, 4.4), kui_ui::point(7.5, 1.5));
    pb.fill_into(dl, c_main);
    // Subtle rose upper highlight & blue companion sparkle
    pb.reset();
    pb.add_circle(6.8, 4.8, 1.4, 12);
    pb.fill_into(dl, c_rose.opacity(0.65));
    pb.reset();
    pb.move_to(kui_ui::point(12.3, 10.0));
    pb.cubic_to(kui_ui::point(12.45, 11.3), kui_ui::point(13.0, 11.85), kui_ui::point(14.3, 12.0));
    pb.cubic_to(kui_ui::point(13.0, 12.15), kui_ui::point(12.45, 12.7), kui_ui::point(12.3, 14.0));
    pb.cubic_to(kui_ui::point(12.15, 12.7), kui_ui::point(11.6, 12.15), kui_ui::point(10.3, 12.0));
    pb.cubic_to(kui_ui::point(11.6, 11.85), kui_ui::point(12.15, 11.3), kui_ui::point(12.3, 10.0));
    pb.fill_into(dl, c_blue);
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn render_atmospheric_glow(ui: kui_ui::Ui&, dark: bool, intensity: f32, elapsed: f32) -> kui_ui::El {
    let w: f32 = 380.0;
    let h: f32 = 340.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let rose = if dark { kui_ui::rgb(0xec6ab8) } else { kui_ui::rgb(0xe652a8) };
    let lav = if dark { kui_ui::rgb(0xb482f4) } else { kui_ui::rgb(0x9d5cf2) };
    let ind = if dark { kui_ui::rgb(0x56a8fe) } else { kui_ui::rgb(0x5ca4fc) };
    let base_a = (if dark { 0.16 } else { 0.11 }) * kui_ui::clamp01(intensity);

    let ua = ping_pong(elapsed, 6.2);
    let ub = ping_pong(elapsed, 7.4);
    let uc = ping_pong(elapsed, 5.6);

    let cx0 = w * (0.30 + 0.14 * ua);
    let cy0 = h * (0.80 - 0.05 * ua);
    let cx1 = w * (0.64 - 0.12 * ub);
    let cy1 = h * (0.78 + 0.04 * ub);
    let cx2 = w * (0.50 + 0.10 * (uc - 0.5));
    let cy2 = h * (0.94 - 0.05 * uc);

    // Paint multi-ring soft Gaussian-like ellipses for each lobe.
    let scales: f32[4] = [1.0, 0.72, 0.48, 0.28];
    let alphas: f32[4] = [0.22, 0.28, 0.34, 0.30];
    for si in 0..4 {
        let sc = scales[si];
        let a = base_a * alphas[si];
        pb.reset();
        pb.add_ellipse(cx0, cy0, 145.0 * sc, 92.0 * sc, 28);
        pb.fill_into(dl, rose.opacity(a));

        pb.reset();
        pb.add_ellipse(cx1, cy1, 155.0 * sc, 96.0 * sc, 28);
        pb.fill_into(dl, lav.opacity(a));

        pb.reset();
        pb.add_ellipse(cx2, cy2, 170.0 * sc, 88.0 * sc, 28);
        pb.fill_into(dl, ind.opacity(a));
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn push_message(role: WritingRole, text: const u8[:]) {
    if g_writer.msg_count >= 8 {
        // Drop oldest pair to keep room cleanly.
        for i in 0..6 { g_writer.messages[i] = g_writer.messages[i + 2]; }
        g_writer.msg_count = 6;
    }
    let idx = g_writer.msg_count;
    g_writer.messages[idx].role = role;
    g_writer.messages[idx].accepted = false;
    c256(g_writer.messages[idx].text, text);
    g_writer.msg_count += 1;
}

fn submit_prompt_now(prompt: const u8[:], now: f64, zh: bool, rm: bool) {
    if prompt.len == 0 { return; }
    g_writer.listening = false;
    kui::set_text(g_writer.editor, "");
    push_message(WritingRole.User, prompt);
    let reply = sample_writing_response(prompt, 0, zh);
    let m_idx = g_writer.msg_count;
    push_message(WritingRole.Assistant, reply);
    c160(g_writer.last_prompt, prompt);
    g_writer.last_attempt = 0;
    g_writer.glow_intensity.duration(0.42, 0.55, rm);
    if rm {
        g_writer.streaming_idx = -1;
    } else {
        g_writer.streaming_idx = m_idx;
        g_writer.stream_started = now;
    }
}

fn slice_first_n_words(text: const u8[:], max_words: i64) -> const u8[:] {
    if max_words <= 0 { return text[0..0]; }
    var words: i64 = 0;
    var i: i64 = 0;
    let n = text.len;
    while i < n {
        while i < n && text[i] == ' ' { i += 1; }
        if i >= n { break; }
        // Handle CJK multi-byte chunks by advancing up to 2 UTF-8 chars per step when no spaces.
        if text[i] >= 0x80 {
            var step: i64 = 0;
            while i < n && step < 2 && text[i] != ' ' {
                let b = text[i];
                var clen: i64 = 1;
                if (b & 0xE0) == 0xC0 { clen = 2; }
                else if (b & 0xF0) == 0xE0 { clen = 3; }
                else if (b & 0xF8) == 0xF0 { clen = 4; }
                i += clen;
                if i > n { i = n; }
                step += 1;
            }
        } else {
            while i < n && text[i] != ' ' { i += 1; }
        }
        words += 1;
        if words >= max_words { return text[0..i]; }
    }
    text
}

fn count_stream_units(text: const u8[:]) -> i64 {
    var words: i64 = 0;
    var i: i64 = 0;
    let n = text.len;
    while i < n {
        while i < n && text[i] == ' ' { i += 1; }
        if i >= n { break; }
        if text[i] >= 0x80 {
            var step: i64 = 0;
            while i < n && step < 2 && text[i] != ' ' {
                let b = text[i];
                var clen: i64 = 1;
                if (b & 0xE0) == 0xC0 { clen = 2; }
                else if (b & 0xF0) == 0xE0 { clen = 3; }
                else if (b & 0xF8) == 0xF0 { clen = 4; }
                i += clen;
                if i > n { i = n; }
                step += 1;
            }
        } else {
            while i < n && text[i] != ' ' { i += 1; }
        }
        words += 1;
    }
    if words < 1 { return 1; }
    words
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese;
    let suggestions = default_suggestions(zh);

    let base_eid = kui_ui::eid_hash("writing_assistant_root");
    let new_chat_eid = kui_ui::eid_child(base_eid, "new_chat");
    let chip_base = kui_ui::eid_child(base_eid, "chip");
    let accept_eid = kui_ui::eid_child(base_eid, "accept");
    let discard_eid = kui_ui::eid_child(base_eid, "discard");
    let retry_eid = kui_ui::eid_child(base_eid, "retry");
    let copy_eid = kui_ui::eid_child(base_eid, "copy");
    let mic_eid = kui_ui::eid_child(base_eid, "mic");
    let send_eid = kui_ui::eid_child(base_eid, "send");

    if !g_writer.initialized {
        g_writer.initialized = true;
        g_writer.started_at = now;
        g_writer.glow_intensity.reset(1.0);
        g_writer.editor = kui::editor_new("writing_assistant_editor", kui::InputMode.InlineMulti, "Ask anything…");
    }
    g_writer.editor.placeholder = kui::tr(ui, "Ask anything…", "输入写作需求…");

    // 1. Render Editor.
    let ed_el, ed_ev = kui::render_editor(g_writer.editor, ui);
    let dict_sample: const u8[:] = kui::tr(
        ui,
        "Make this customer note warmer and confirm we ship on Wednesday morning.",
        "把这段客户说明改得更温和，并确认我们在周三上午正式发布。"
    );

    // 2. Process interactions.
    if ui.was_clicked(new_chat_eid) {
        g_writer.msg_count = 0;
        g_writer.streaming_idx = -1;
        g_writer.listening = false;
        g_writer.last_prompt.clear();
        g_writer.copied_idx = -1;
        g_writer.glow_intensity.duration(1.0, 0.55, rm);
        kui::set_text(g_writer.editor, "");
    }

    if g_writer.msg_count == 0 {
        for ci in 0..suggestions.len {
            if ui.was_clicked(kui_ui::eid_index(chip_base, ci)) {
                submit_prompt_now(suggestions[ci].prompt, now, zh, rm);
            }
        }
    }

    // Last assistant actions
    var last_assistant_idx: i64 = -1;
    for mi in 0..g_writer.msg_count {
        if g_writer.messages[mi].role == WritingRole.Assistant { last_assistant_idx = mi; }
    }
    if last_assistant_idx >= 0 {
        if ui.was_clicked(accept_eid) {
            g_writer.messages[last_assistant_idx].accepted = true;
            if g_writer.streaming_idx == last_assistant_idx { g_writer.streaming_idx = -1; }
        }
        if ui.was_clicked(discard_eid) {
            if g_writer.msg_count <= 2 {
                g_writer.msg_count = 0;
                g_writer.streaming_idx = -1;
                g_writer.glow_intensity.duration(1.0, 0.55, rm);
            } else {
                g_writer.msg_count -= 2;
                g_writer.streaming_idx = -1;
            }
        }
        if ui.was_clicked(retry_eid) && g_writer.last_prompt.len > 0 {
            g_writer.last_attempt += 1;
            let alt = sample_writing_response(g_writer.last_prompt, g_writer.last_attempt, zh);
            c256(g_writer.messages[last_assistant_idx].text, alt);
            g_writer.messages[last_assistant_idx].accepted = false;
            if rm {
                g_writer.streaming_idx = -1;
            } else {
                g_writer.streaming_idx = last_assistant_idx;
                g_writer.stream_started = now;
            }
        }
        if ui.was_clicked(copy_eid) {
            g_writer.copied_idx = last_assistant_idx;
            g_writer.copied_at = now;
        }
    }

    // Mic dictation toggle & live progression.
    if ui.was_clicked(mic_eid) {
        if g_writer.listening {
            g_writer.listening = false;
            let cur = kui::text_value(g_writer.editor);
            if cur.len > 0 { submit_prompt_now(cur, now, zh, rm); }
        } else {
            kui::set_text(g_writer.editor, "");
            if rm {
                submit_prompt_now(dict_sample, now, zh, rm);
            } else {
                g_writer.listening = true;
                g_writer.dict_started = now;
            }
        }
    }
    if g_writer.listening {
        let elapsed = (now - g_writer.dict_started) as f32;
        let total = count_stream_units(dict_sample);
        var count = ((elapsed / DICTATION_WORD_SECS) as i64) + 1;
        if count > total { count = total; }
        kui::set_text(g_writer.editor, slice_first_n_words(dict_sample, count));
        if elapsed >= total * DICTATION_WORD_SECS + 0.42 {
            g_writer.listening = false;
            submit_prompt_now(dict_sample, now, zh, rm);
        } else if !rm {
            ui.request_animation_frame();
        }
    }

    let cur_input = kui::text_value(g_writer.editor);
    var has_input_text = false;
    for b in cur_input {
        if b != ' ' && b != '\t' && b != '\n' { has_input_text = true; break; }
    }
    if (ui.was_clicked(send_eid) || ed_ev == kui::EditEvent.Submitted) && has_input_text && !g_writer.listening {
        submit_prompt_now(cur_input, now, zh, rm);
        has_input_text = false;
    }

    // Advance assistant streaming timer.
    var is_thinking = false;
    var is_streaming_words = false;
    var stream_shown_words: i64 = 0;
    var tail_pulse: f32 = 1.0;
    if g_writer.streaming_idx >= 0 && g_writer.streaming_idx < g_writer.msg_count {
        let elapsed = (now - g_writer.stream_started) as f32;
        if rm {
            g_writer.streaming_idx = -1;
        } else if elapsed < THINKING_SECS {
            is_thinking = true;
            ui.request_animation_frame();
        } else {
            let total = count_stream_units(g_writer.messages[g_writer.streaming_idx].text);
            let raw_pos = (elapsed - THINKING_SECS) / WORD_STEP_SECS;
            var shown = (raw_pos as i64) + 1;
            if shown > total { shown = total; }
            if shown >= total && raw_pos >= total {
                g_writer.streaming_idx = -1;
            } else {
                is_streaming_words = true;
                stream_shown_words = shown;
                tail_pulse = (0.35 + 0.65 * (sin(elapsed * 9.0) * 0.5 + 0.5)) as f32;
                ui.request_animation_frame();
            }
        }
    }

    let glow_v, glow_a = g_writer.glow_intensity.value(rm);
    let glow_level = kui_ui::clamp01(glow_v);
    if glow_a || !rm { ui.request_animation_frame(); }

    let has_chat = g_writer.msg_count > 0;
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let user_bubble_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    // 3. Card Header.
    var header = kui_ui::div(ui)
        .pl(16.0).pr(12.0).py_pad(12.0).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(render_spark_mark(ui, p.dark))
                        .child(kui_ui::text_el(ui, "Quill").text_size(13.0).line_height(20.0).font_medium().text_color(p.strong))
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Your writing companion.", "你的随身写作搭档。"))
                        .text_size(12.0).line_height(16.0).text_color(p.text).truncate()
                )
        );
    if has_chat {
        header = header.child(
            kui_ui::div(ui)
                .id_u64(new_chat_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "New chat", "新建对话")).tab_index(0)
                .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.5, p.muted))
        );
    }

    // 4. Main stage: Welcome chips OR Conversation turns.
    let main_stage = if !has_chat {
        let chip_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.045) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.68) };
        let chip_hov = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.085) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.90) };
        let chip_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.085) } else { kgpui::hsla(240.0 / 360.0, 0.10, 0.15, 0.065) };

        var chip_row = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
        for ci in 0..suggestions.len {
            chip_row = chip_row.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(chip_base, ci))
                    .role(kgpui::Role.Button)
                    .aria_label(suggestions[ci].label)
                    .tab_index(0)
                    .px_pad(10.0)
                    .py_pad(4.0)
                    .flex_none()
                    .rounded(6.0)
                    .bg(chip_bg)
                    .hover_bg(chip_hov)
                    .border_1()
                    .border_color(chip_bdr)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(
                        kui_ui::text_el(ui, suggestions[ci].label)
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.text)
                            .whitespace_nowrap()
                    )
            );
        }

        kui_ui::div(ui)
            .p(16.0)
            .flex_col()
            .gap(12.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "What should we write?", "今天想写点什么？"))
                    .text_size(15.0)
                    .line_height(24.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(chip_row)
    } else {
        // Re-scan last assistant idx in case discard changed count.
        var last_a: i64 = -1;
        for mi in 0..g_writer.msg_count {
            if g_writer.messages[mi].role == WritingRole.Assistant { last_a = mi; }
        }
        let copied_recent = (now - g_writer.copied_at) < 1.8 && g_writer.copied_at > 0.0;
        if copied_recent && !rm { ui.request_animation_frame(); }

        var list = kui_ui::div(ui).flex_1().min_h(0.0).px_pad(16.0).pt(16.0).pb(12.0).flex_col().gap(12.0);
        for mi in 0..g_writer.msg_count {
            let msg = g_writer.messages[mi];
            if msg.role == WritingRole.User {
                list = list.child(
                    kui_ui::div(ui).w_full().flex_row().justify_end().child(
                        kui_ui::div(ui)
                            .max_w(300.0).px_pad(10.0).py_pad(6.0).rounded(10.0).bg(user_bubble_bg)
                            .child(kui_ui::text_el(ui, msg.text).text_size(13.0).line_height(20.0).text_color(p.ink))
                    )
                );
            } else {
                let is_this_stream = g_writer.streaming_idx == mi;
                var msg_col = kui_ui::div(ui).max_w(330.0).flex_col().gap(8.0);
                if is_this_stream && is_thinking {
                    msg_col = msg_col.child(
                        kui_ui::text_el(ui, kui::tr(ui, "Drafting…", "正在起草…"))
                            .text_size(13.0).line_height(20.0).text_color(p.muted)
                    );
                } else if is_this_stream && is_streaming_words {
                    let partial = slice_first_n_words(msg.text, stream_shown_words);
                    msg_col = msg_col
                        .child(kui_ui::text_el(ui, partial).text_size(13.0).line_height(20.0).text_color(p.ink))
                        .child(kui_ui::div(ui).size(5.0).rounded_full().bg(p.blue.opacity(tail_pulse)));
                } else {
                    msg_col = msg_col.child(kui_ui::text_el(ui, msg.text).text_size(13.0).line_height(20.0).text_color(p.ink));
                }

                if mi == last_a && !is_this_stream {
                    let acc = msg.accepted;
                    let is_cp = copied_recent && g_writer.copied_idx == mi;
                    let acc_lbl: const u8[:] = if acc { kui::tr(ui, "Inserted", "已插入") } else { kui::tr(ui, "Accept", "采纳插入") };
                    let cp_lbl: const u8[:] = if is_cp { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") };

                    msg_col = msg_col.child(
                        kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0)
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(accept_eid).role(kgpui::Role.Button).aria_label(acc_lbl).tab_index(0)
                                    .h(24.0).px_pad(8.0).flex_none().rounded(6.0)
                                    .bg(if acc { p.green_soft } else { p.primary }).cursor_pointer()
                                    .flex_row().items_center().gap(4.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, if acc { p.green } else { p.on_primary }))
                                    .child(kui_ui::text_el(ui, acc_lbl).text_size(11.5).font_medium().text_color(if acc { p.green_ink } else { p.on_primary }).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(discard_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Discard", "放弃")).tab_index(0)
                                    .h(24.0).px_pad(8.0).flex_none().rounded(6.0)
                                    .bg(p.chip).hover_bg(p.chip_hover).border_1().border_color(p.line).cursor_pointer()
                                    .flex_row().items_center().gap(4.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Discard", "放弃")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(retry_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Retry", "重写")).tab_index(0)
                                    .h(24.0).px_pad(8.0).flex_none().rounded(6.0)
                                    .bg(p.chip).hover_bg(p.chip_hover).border_1().border_color(p.line).cursor_pointer()
                                    .flex_row().items_center().gap(4.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.0, p.muted))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重写")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(copy_eid).role(kgpui::Role.Button).aria_label(cp_lbl).tab_index(0)
                                    .h(24.0).px_pad(8.0).flex_none().rounded(6.0)
                                    .bg(if is_cp { p.green_soft } else { p.chip }).hover_bg(p.chip_hover)
                                    .border_1().border_color(if is_cp { p.green.opacity(0.35) } else { p.line }).cursor_pointer()
                                    .flex_row().items_center().gap(4.0)
                                    .child(kui::pro_icon(ui, if is_cp { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 12.0, if is_cp { p.green } else { p.muted }))
                                    .child(kui_ui::text_el(ui, cp_lbl).text_size(11.5).font_medium().text_color(if is_cp { p.green_ink } else { p.text }).whitespace_nowrap())
                            )
                    );
                }
                list = list.child(msg_col);
            }
        }
        list
    };

    // 5. Bottom composer row: Editor + Mic button + Send button.
    let accent_fg = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0060e2) };
    let accent_wash = if p.dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.16) } else { kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.09) };

    let mic_inner = if g_writer.listening {
        let elapsed_dic = (now - g_writer.dict_started) as f32;
        var wave = kui_ui::div(ui).h(12.0).flex_row().items_center().gap(2.0);
        for bi in 0..3 {
            let sc: f32 = if rm {
                0.70
            } else {
                let phase = ((elapsed_dic - bi * 0.35) / 1.1) * 6.2831853;
                (0.35 + 0.65 * (0.5 + 0.5 * sin(phase))) as f32
            };
            wave = wave.child(kui_ui::div(ui).w(2.0).h(max(3.5, 12.0 * sc)).rounded(1.0).bg(accent_fg));
        }
        wave
    } else {
        kui::pro_svg(ui, ICON_MIC, 16.0, 24.0, p.muted)
    };

    let mic_btn = kui_ui::div(ui)
        .id_u64(mic_eid)
        .role(kgpui::Role.Button)
        .aria_label(if g_writer.listening { kui::tr(ui, "Stop dictation", "结束语音输入") } else { kui::tr(ui, "Dictate", "语音输入") })
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(6.0)
        .bg(if g_writer.listening { accent_wash } else { kgpui::transparent_black() })
        .hover_bg(if g_writer.listening { accent_wash } else { p.hover })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(mic_inner);

    var composer_row = kui_ui::div(ui)
        .flex_none()
        .pl(16.0).pr(10.0).pt(6.0).pb(10.0)
        .flex_row().items_center().gap(4.0)
        .child(kui_ui::div(ui).flex_1().min_w(0.0).min_h(28.0).mr(4.0).flex_row().items_center().child(ed_el))
        .child(mic_btn);
    if has_chat {
        composer_row = composer_row.border_t_1().border_color(p.line_soft);
    }
    if has_input_text && !g_writer.listening {
        composer_row = composer_row.child(
            kui_ui::div(ui)
                .id_u64(send_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Send message", "发送")).tab_index(0)
                .size(28.0).flex_none().rounded(6.0).bg(p.primary).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, p.on_primary))
        );
    }

    let elapsed_glow = if rm { 0.0 } else { (now - g_writer.started_at) as f32 };
    let glow_layer = kui_ui::div(ui)
        .absolute().inset_0()
        .child(render_atmospheric_glow(ui, p.dark, glow_level, elapsed_glow));

    let body = kui_ui::div(ui)
        .relative()
        .h(340.0)
        .overflow_hidden()
        .flex_col()
        .child(glow_layer)
        .child(
            kui_ui::div(ui)
                .relative()
                .flex_1()
                .min_h(0.0)
                .flex_col()
                .justify_end()
                .overflow_hidden()
                .child(main_stage)
        )
        .child(composer_row);

    kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label("Quill")
        .w_full()
        .min_w(0.0)
        .p(16.0)
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(380.0)
                .rounded(10.0)
                .bg(card_bg)
                .border_1()
                .border_color(card_border)
                .shadow_md()
                .overflow_hidden()
                .flex_col()
                .child(header)
                .child(body)
        )
}
