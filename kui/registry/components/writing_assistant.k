// Floating AI writing companion with atmospheric glow, streaming replies, and dictation.
// 1:1 source-level pure-K port of KUI registry/src/components/writing_assistant.rs.

namespace kui_writing_assistant;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.pro_icons;
import primitives.clipboard;
import components.pro_chrome;

const ICON_MIC: const u8[:] = "<path d=\"M12 3.5a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0v-5a3 3 0 0 1 3-3ZM6 11.5a6 6 0 0 0 12 0M12 17.5v3\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

const GLOW_W: i32 = 96;
const GLOW_H: i32 = 84;
const GLOW_PIXELS_LEN: i64 = 32256; // 96 * 84 * 4
const THINKING_SECS: f32 = 0.24;
const WORD_STEP_SECS: f32 = 0.034;
const DICTATION_WORD_SECS: f32 = 0.14;
const MAX_SUGGESTIONS: i64 = 12;
const MAX_MESSAGES: i64 = 32;
const MAX_EVENTS: i64 = 8;

// --- ElementId Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn key_idx(base: u64, suffix: const u8[:], idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, suffix), idx)
}

fn root_eid(id: const u8[:]) -> u64 { kui_ui::eid_hash(id) }
fn body_eid(base: u64) -> u64 { key(base, "body") }
fn editor_eid(base: u64) -> u64 { key(base, "editor") }
fn editor_hit_eid(base: u64) -> u64 { key(base, "editor-hit") }
fn new_chat_btn_eid(base: u64) -> u64 { key(base, "new-chat-btn") }
fn new_chat_pres_eid(base: u64) -> u64 { key(base, "new-chat-pres") }
fn stage_vtx_eid(base: u64) -> u64 { key(base, "stage-vtx") }
fn messages_scroll_eid(base: u64) -> u64 { key(base, "messages-scroll") }
fn messages_col_eid(base: u64) -> u64 { key(base, "messages-col") }
fn mic_btn_eid(base: u64) -> u64 { key(base, "mic-btn") }
fn send_btn_eid(base: u64) -> u64 { key(base, "send-btn") }
fn send_pres_eid(base: u64) -> u64 { key(base, "send-pres") }
fn chip_eid(base: u64, idx: i64) -> u64 { key_idx(base, "chip", idx) }
fn accept_btn_eid(base: u64, idx: i64) -> u64 { key_idx(base, "accept", idx) }
fn discard_btn_eid(base: u64, idx: i64) -> u64 { key_idx(base, "discard", idx) }
fn retry_btn_eid(base: u64, idx: i64) -> u64 { key_idx(base, "retry", idx) }
fn copy_btn_eid(base: u64, idx: i64) -> u64 { key_idx(base, "copy", idx) }
fn actions_fold_eid(base: u64, idx: i64) -> u64 { key_idx(base, "actions-fold", idx) }
fn actions_phase_eid(base: u64, idx: i64) -> u64 { key_idx(base, "actions-phase", idx) }
fn assist_vtx_eid(base: u64, idx: i64) -> u64 { key_idx(base, "assist-vtx", idx) }
fn think_shimmer_eid(base: u64, idx: i64) -> u64 { key_idx(base, "think", idx) }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(s, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf1024(s: const u8[:]) -> u8[..1024] {
    var out: u8[..1024] = [];
    let n = utf8_clip(s, 1024);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_unicode_ws(cp: u32) -> bool {
    if cp == 0x20 || cp == 0x09 || cp == 0x0a || cp == 0x0b || cp == 0x0c || cp == 0x0d { return true; }
    if cp == 0x85 || cp == 0xa0 || cp == 0x1680 { return true; }
    if cp >= 0x2000 && cp <= 0x200a { return true; }
    if cp == 0x2028 || cp == 0x2029 || cp == 0x202f || cp == 0x205f || cp == 0x3000 { return true; }
    false
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < s.len {
        let cp, nxt = kui_ui::utf8_next(s, lo);
        if !is_unicode_ws(cp) { break; }
        if nxt <= lo { lo += 1; } else { lo = nxt; }
    }
    var hi: i64 = s.len;
    while hi > lo {
        var prev = hi - 1;
        while prev > lo && (s[prev] & 0xc0) == 0x80 { prev -= 1; }
        let cp, _ = kui_ui::utf8_next(s, prev);
        if !is_unicode_ws(cp) { break; }
        hi = prev;
    }
    s[lo..hi]
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    var i: i64 = 0;
    let limit = hay.len - needle.len + 1;
    while i < limit {
        var ok = true;
        var j: i64 = 0;
        while j < needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
            j += 1;
        }
        if ok { return true; }
        i += 1;
    }
    false
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

enum WritingRole {
    User,
    Assistant,
}

enum SpeechMode {
    Simulate,
    Hidden,
}

struct WritingSuggestion {
    id: u8[..32] = [],
    label: u8[..64] = [],
    prompt: u8[..256] = [],
}

fn suggestion_new(id: const u8[:], label: const u8[:]) -> WritingSuggestion {
    WritingSuggestion {
        id: buf32(id),
        label: buf64(label),
        prompt: buf256(label),
    }
}

fn with_prompt(s: WritingSuggestion, prompt: const u8[:]) -> WritingSuggestion {
    var out = s;
    out.prompt = buf256(prompt);
    out
}

struct WritingMessage {
    role: WritingRole = WritingRole.User,
    text: u8[..1024] = [],
    accepted: bool = false,
}

fn message_user(text: const u8[:]) -> WritingMessage {
    WritingMessage {
        role: WritingRole.User,
        text: buf1024(text),
        accepted: false,
    }
}

fn message_assistant(text: const u8[:]) -> WritingMessage {
    WritingMessage {
        role: WritingRole.Assistant,
        text: buf1024(text),
        accepted: false,
    }
}

enum WritingAssistantEvent {
    Submitted { prompt: u8[..1024] },
    Accepted { text: u8[..1024] },
    Retried { prompt: u8[..1024], attempt: i64 },
    Copied { text: u8[..1024] },
    DictationToggled { listening: bool },
    NewChat,
}

struct StreamSpan {
    start: i64 = 0,
    end: i64 = 0,
}

// Split word tokens preserving trailing spaces, punctuation, and newlines identically to Rust `split_stream_words`.
fn split_stream_words(text: const u8[:]) -> StreamSpan[..256] {
    var out: StreamSpan[..256] = [];
    var start: i64 = 0;
    var seen_non_ws = false;
    var idx: i64 = 0;
    while idx < text.len {
        let cp, nxt = kui_ui::utf8_next(text, idx);
        if is_unicode_ws(cp) {
            seen_non_ws = false;
        } else {
            if !seen_non_ws && idx > start {
                if out.len < 255 {
                    out.push(StreamSpan { start: start, end: idx });
                    start = idx;
                }
            }
            seen_non_ws = true;
        }
        if nxt <= idx { idx += 1; } else { idx = nxt; }
    }
    if start < text.len {
        out.push(StreamSpan { start: start, end: text.len });
    }
    out
}

fn stream_prefix(text: const u8[:], spans: const StreamSpan[:], count: i64) -> const u8[:] {
    if count <= 0 || spans.len == 0 { return text[0..0]; }
    let capped = min(count, spans.len);
    let end_off = min(text.len, spans[capped - 1].end);
    text[0..end_off]
}

// --- Built-in Suggestions & Sample Responder (Exact Rust Parity) ---

fn default_suggestions(zh: bool) -> WritingSuggestion[..12] {
    var out: WritingSuggestion[..12] = [];
    if zh {
        out.push(suggestion_new("polish", "润色邮件").with_prompt("帮我润色这段客户跟进邮件，让表达更清晰得体。"));
        out.push(suggestion_new("shorter", "精简篇幅").with_prompt("把这段更新压缩到两句话以内，只保留核心结论。"));
        out.push(suggestion_new("tone", "调整语气").with_prompt("把这段项目延期说明改得更真诚温和，同时给出明确时间点。"));
        out.push(suggestion_new("reply", "起草回复").with_prompt("起草一段简短回复，确认周四下午三点评审设计稿。"));
    } else {
        out.push(suggestion_new("polish", "Polish my email").with_prompt("Polish my follow-up email so it reads clearly and confidently."));
        out.push(suggestion_new("shorter", "Make it shorter").with_prompt("Shorten this status update to two crisp sentences."));
        out.push(suggestion_new("tone", "Fix the tone").with_prompt("Make the tone warmer while keeping the timeline clear."));
        out.push(suggestion_new("reply", "Draft a reply").with_prompt("Draft a concise reply confirming Thursday at 3 PM for the review."));
    }
    out
}

fn sample_writing_response(prompt: const u8[:], attempt: i64, zh: bool) -> const u8[:] {
    let var_i = ((attempt % 3) + 3) % 3;
    if zh {
        if contains_ci(prompt, "润色") || contains_ci(prompt, "polish") {
            return match var_i {
                0 => "您好，想跟进一下我们上周同步的方案进展。如果您这边已经看完核心条款，我们可以约在周四下午用十五分钟对齐下一步安排。",
                1 => "感谢您抽空审阅提案。若目前方向符合预期，我很乐意在本周四前配合完成上线排期与细节确认。",
                _ => "跟进一下上周发您的合作草案——随时告诉我您的修改意见，我们当天即可更新定稿。",
            };
        }
        if contains_ci(prompt, "精简") || contains_ci(prompt, "short") {
            return match var_i {
                0 => "本周已完成核心接口联调与压测，预计周五按时灰度发布。唯一待定项是法务终审签字。",
                1 => "核心联调已全部通过，周五准时开启灰度；法务确认后即可全量上线。",
                _ => "接口与压测均已就绪，待法务签字后于周五正式发布。",
            };
        }
        if contains_ci(prompt, "温和") || contains_ci(prompt, "warm") || contains_ci(prompt, "tone") {
            return match var_i {
                0 => "非常感谢大家的耐心配合。为了让交付体验更稳妥，我们将发布时间顺延至周三上午十点，届时会第一时间同步最新进展。",
                1 => "感谢团队一路支持！我们正在打磨最后几处交互细节，定于周三上午十点正式上线，确保呈现最完整的效果。",
                _ => "想提前和您同步一下：我们多预留了一天做全链路验证，周三上午十点准时交付，感谢理解与支持。",
            };
        }
        if contains_ci(prompt, "翻译") || contains_ci(prompt, "translate") {
            return match var_i {
                0 => "English: \"Introducing live workspace sync — edits, comments, and approvals now update instantaneously across desktop and web.\"",
                1 => "English: \"Real-time workspace sync is here. Every edit and review stays effortlessly aligned across all your devices.\"",
                _ => "English: \"Ship faster together: instant cross-platform sync is now live for every workspace.\"",
            };
        }
        return match var_i {
            0 => "收到，周四下午 3:00 完全没问题。我已经把最新版设计稿链接附在日历邀请里，届时我们重点过一下交互细节。",
            1 => "周四下午三点见！我提前整理好了三处关键改动说明，方便我们高效对齐。",
            _ => "已确认周四 15:00 的评审会议，期待听取您的反馈意见。",
        };
    }

    if contains_ci(prompt, "polish") || contains_ci(prompt, "email") {
        return match var_i {
            0 => "Hi Maya — following up on the proposal we shared on Tuesday. If the scope looks right on your end, let's lock in 15 minutes on Thursday to align on rollout.",
            1 => "Hi Maya, thanks again for reviewing the draft proposal. Whenever you're ready, I'd love to confirm the timeline so our team can reserve next week's build slot.",
            _ => "Quick check-in on Tuesday's proposal — happy to adjust any milestones before we kick off on Thursday.",
        };
    }
    if contains_ci(prompt, "short") {
        return match var_i {
            0 => "Core API integration and load testing are complete, keeping Friday's rollout on track. Final legal sign-off is the only open item.",
            1 => "Integration passed load testing; we ship Friday pending final legal sign-off.",
            _ => "Ready for Friday release — engineering is green, awaiting legal approval.",
        };
    }
    if contains_ci(prompt, "warm") || contains_ci(prompt, "tone") {
        return match var_i {
            0 => "Thanks so much for bearing with us while we get the details right. We're moving launch to Wednesday at 10 AM so everything feels rock-solid from minute one.",
            1 => "Really appreciate everyone's patience — taking one extra day to polish edge cases means we'll ship a much smoother release Wednesday morning at 10 AM.",
            _ => "Grateful for your flexibility! We'll wrap final QA tomorrow and go live Wednesday at 10 AM sharp.",
        };
    }
    if contains_ci(prompt, "translate") {
        return match var_i {
            0 => "Japanese: 「リアルタイム同期を公開しました。デスクトップとWebの間で変更が即座に反映されます。」\nSpanish: «Sincronización en vivo disponible: cada cambio se actualiza al instante en escritorio y web.»",
            1 => "Japanese: 「すべての端末で瞬時に同期する新しいワークスペース体験をお届けします。」\nSpanish: «Presentamos la sincronización instantánea en todos tus dispositivos.»",
            _ => "Japanese: 「編集もレビューもリアルタイムに共有できるようになりました。」\nSpanish: «Ediciones y comentarios ahora se sincronizan en tiempo real.»",
        };
    }
    match var_i {
        0 => "Thursday at 3 PM works great — I've added the updated Figma frames to the calendar invite so we can walk through the key flows together.",
        1 => "Count me in for Thursday at 3 PM. I'll send a two-minute summary beforehand so we can jump straight into open decisions.",
        _ => "Confirmed for Thursday at 3 PM — looking forward to reviewing the final polish together.",
    }
}

// --- 96x84 Three-Lobe Drifting Atmospheric Glow Rasterizer (Exact Rust Parity) ---

struct GlowCache {
    valid: bool = false,
    dark: bool = false,
    dim_q: i64 = -1,
    phase_q: i64 = -1,
    pixels: u8[32256] = [0; 32256],
}

var glow_cache: GlowCache = GlowCache {};

fn ping_pong(t: f32, period: f32) -> f32 {
    let raw = t / period;
    var u = raw - floor(raw / 2.0) * 2.0;
    if u < 0.0 { u += 2.0; }
    let tri = if u <= 1.0 { u } else { 2.0 - u };
    tri * tri * (3.0 - 2.0 * tri)
}

fn eval_three_stop(u: f32, p0: f32[3], p50: f32[3], p100: f32[3]) -> f32[3] {
    if u <= 0.5 {
        let k = u * 2.0;
        let s = k * k * (3.0 - 2.0 * k);
        return [
            p0[0] + (p50[0] - p0[0]) * s,
            p0[1] + (p50[1] - p0[1]) * s,
            p0[2] + (p50[2] - p0[2]) * s,
        ];
    }
    let k = (u - 0.5) * 2.0;
    let s = k * k * (3.0 - 2.0 * k);
    [
        p50[0] + (p100[0] - p50[0]) * s,
        p50[1] + (p100[1] - p50[1]) * s,
        p50[2] + (p100[2] - p50[2]) * s,
    ]
}

// Rasterize the 96x84 RGBA8 three-lobe Gaussian glow directly into `raw` (>= 32256 bytes).
// Preserves pristine card background for `ny <= 0.36` and tints the lower half smoothly.
fn rasterize_glow(dark: bool, intensity: f32, t: f32, raw: u8[:]) {
    if raw.len < GLOW_PIXELS_LEN { return; }

    let bg_r: f32 = if dark { 28.0 / 255.0 } else { 1.0 };
    let bg_g: f32 = if dark { 28.0 / 255.0 } else { 1.0 };
    let bg_b: f32 = if dark { 30.0 / 255.0 } else { 1.0 };

    let rose_r: f32 = if dark { 236.0 / 255.0 } else { 230.0 / 255.0 };
    let rose_g: f32 = if dark { 106.0 / 255.0 } else { 82.0 / 255.0 };
    let rose_b: f32 = if dark { 184.0 / 255.0 } else { 168.0 / 255.0 };

    let lav_r: f32 = if dark { 180.0 / 255.0 } else { 157.0 / 255.0 };
    let lav_g: f32 = if dark { 130.0 / 255.0 } else { 92.0 / 255.0 };
    let lav_b: f32 = if dark { 244.0 / 255.0 } else { 242.0 / 255.0 };

    let ind_r: f32 = if dark { 86.0 / 255.0 } else { 92.0 / 255.0 };
    let ind_g: f32 = if dark { 168.0 / 255.0 } else { 164.0 / 255.0 };
    let ind_b: f32 = if dark { 254.0 / 255.0 } else { 252.0 / 255.0 };

    let base_alpha = (if dark { 0.19 } else { 0.135 }) * kui_ui::clamp01(intensity);

    let ua = ping_pong(t, 6.2);
    let ub = ping_pong(t, 7.4);
    let uc = ping_pong(t, 5.6);

    let da = eval_three_stop(ua, [0.0, 0.0, 1.0], [0.32, -0.14, 1.15], [0.12, 0.08, 0.92]);
    let db = eval_three_stop(ub, [0.0, 0.0, 1.0], [-0.30, 0.12, 0.92], [-0.14, -0.12, 1.16]);
    let dc = eval_three_stop(uc, [0.0, 0.0, 1.0], [-0.24, -0.16, 1.14], [0.22, -0.08, 0.94]);

    let cx0 = 0.34 + 0.36 * da[0];
    let cy0 = 0.78 + 0.28 * da[1];
    let rx0 = max(0.08, 0.34 * da[2]);
    let ry0 = max(0.08, 0.25 * da[2]);

    let cx1 = 0.62 + 0.34 * db[0];
    let cy1 = 0.75 + 0.28 * db[1];
    let rx1 = max(0.08, 0.36 * db[2]);
    let ry1 = max(0.08, 0.26 * db[2]);

    let cx2 = 0.50 + 0.38 * dc[0];
    let cy2 = 0.95 + 0.26 * dc[1];
    let rx2 = max(0.08, 0.40 * dc[2]);
    let ry2 = max(0.08, 0.25 * dc[2]);

    let bg_ru = round(bg_r * 255.0) as u8;
    let bg_gu = round(bg_g * 255.0) as u8;
    let bg_bu = round(bg_b * 255.0) as u8;

    var y: i64 = 0;
    while y < 84 {
        let ny: f32 = (y + 0.5) / 84.0;
        let v_mask = kui_ui::clamp01((ny - 0.36) / 0.34);
        let v_smooth = v_mask * v_mask * (3.0 - 2.0 * v_mask);
        let row_off = y * 96 * 4;
        if v_smooth <= 0.001 {
            var x0: i64 = 0;
            while x0 < 96 {
                let dst0 = row_off + x0 * 4;
                raw[dst0] = bg_ru;
                raw[dst0 + 1] = bg_gu;
                raw[dst0 + 2] = bg_bu;
                raw[dst0 + 3] = 255;
                x0 += 1;
            }
        } else {
            let eff_alpha = base_alpha * v_smooth;
            let dy0 = (ny - cy0) / ry0;
            let dy1 = (ny - cy1) / ry1;
            let dy2 = (ny - cy2) / ry2;
            let dy0_2 = dy0 * dy0;
            let dy1_2 = dy1 * dy1;
            let dy2_2 = dy2 * dy2;
            var x: i64 = 0;
            while x < 96 {
                let nx: f32 = (x + 0.5) / 96.0;
                var r = bg_r;
                var g = bg_g;
                var b = bg_b;

                let dx0 = (nx - cx0) / rx0;
                let d2_0 = dx0 * dx0 + dy0_2;
                if d2_0 < 4.5 {
                    let wt0 = exp(-1.12 * d2_0) * eff_alpha;
                    r = r * (1.0 - wt0) + rose_r * wt0;
                    g = g * (1.0 - wt0) + rose_g * wt0;
                    b = b * (1.0 - wt0) + rose_b * wt0;
                }

                let dx1 = (nx - cx1) / rx1;
                let d2_1 = dx1 * dx1 + dy1_2;
                if d2_1 < 4.5 {
                    let wt1 = exp(-1.12 * d2_1) * eff_alpha;
                    r = r * (1.0 - wt1) + lav_r * wt1;
                    g = g * (1.0 - wt1) + lav_g * wt1;
                    b = b * (1.0 - wt1) + lav_b * wt1;
                }

                let dx2 = (nx - cx2) / rx2;
                let d2_2 = dx2 * dx2 + dy2_2;
                if d2_2 < 4.5 {
                    let wt2 = exp(-1.12 * d2_2) * eff_alpha;
                    r = r * (1.0 - wt2) + ind_r * wt2;
                    g = g * (1.0 - wt2) + ind_g * wt2;
                    b = b * (1.0 - wt2) + ind_b * wt2;
                }

                let dst = row_off + x * 4;
                raw[dst] = round(kui_ui::clamp01(r) * 255.0) as u8;
                raw[dst + 1] = round(kui_ui::clamp01(g) * 255.0) as u8;
                raw[dst + 2] = round(kui_ui::clamp01(b) * 255.0) as u8;
                raw[dst + 3] = 255;
                x += 1;
            }
        }
        y += 1;
    }
}

fn render_atmospheric_glow(
    ui: kui_ui::Ui&,
    dark: bool,
    intensity: f32,
    elapsed: f32,
    static_pose: bool,
    gw: f32,
    gh: f32,
) -> kui_ui::El {
    let dim_q = round(kui_ui::clamp01(intensity) * 100.0) as i64;
    var rem = elapsed - floor(elapsed / 42.0) * 42.0;
    if rem < 0.0 { rem += 42.0; }
    let phase_q: i64 = if static_pose {
        -1
    } else {
        round((rem / 42.0) * 1260.0) as i64 // ~30 Hz quantized drift cache
    };
    if !glow_cache.valid
        || glow_cache.dark != dark
        || glow_cache.dim_q != dim_q
        || glow_cache.phase_q != phase_q
    {
        rasterize_glow(dark, intensity, if static_pose { 0.0 } else { elapsed }, glow_cache.pixels);
        glow_cache.valid = true;
        glow_cache.dark = dark;
        glow_cache.dim_q = dim_q;
        glow_cache.phase_q = phase_q;
    }
    // Bleed 2px inside overflow_hidden to prevent 1px bilinear edge seams (matches Rust lines 1164-1168).
    kui_ui::raster_el(ui, gw + 4.0, gh + 4.0, GLOW_W, GLOW_H, glow_cache.pixels)
        .absolute()
        .left(-2.0)
        .top(-2.0)
}

// --- Linear-Gradient Sparkle Mark (Exact Match with SPARK_LIGHT_SVG / SPARK_DARK_SVG) ---

fn eval_spark_gradient(x: f32, y: f32, dark: bool) -> f32[3] {
    let t = kui_ui::clamp01(((x - 2.0) + (y - 2.0)) / 24.0);
    let r0: f32 = if dark { 0xf0 / 255.0 } else { 0xee / 255.0 };
    let g0: f32 = if dark { 0x6d / 255.0 } else { 0x3e / 255.0 };
    let b0: f32 = if dark { 0xb5 / 255.0 } else { 0x9e / 255.0 };

    let r1: f32 = if dark { 0xb9 / 255.0 } else { 0xa6 / 255.0 };
    let g1: f32 = if dark { 0x8a / 255.0 } else { 0x51 / 255.0 };
    let b1: f32 = if dark { 0xf0 / 255.0 } else { 0xf0 / 255.0 };

    let r2: f32 = 0x4f / 255.0;
    let g2: f32 = 0xb0 / 255.0;
    let b2: f32 = 0xfe / 255.0;

    if t <= 0.5 {
        let k = t * 2.0;
        return [r0 + (r1 - r0) * k, g0 + (g1 - g0) * k, b0 + (b1 - b0) * k];
    }
    let k = (t - 0.5) * 2.0;
    [r1 + (r2 - r1) * k, g1 + (g2 - g1) * k, b1 + (b2 - b1) * k]
}

fn emit_gradient_star(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    cx: f32,
    cy: f32,
    dark: bool,
) {
    if pb.pts.len < 3 { return; }
    let cc = eval_spark_gradient(cx, cy, dark);
    let n = pb.pts.len;
    var i: i64 = 0;
    while i < n {
        let p0 = pb.pts[i];
        let p1 = pb.pts[(i + 1) % n];
        let c0 = eval_spark_gradient(p0.x, p0.y, dark);
        let c1 = eval_spark_gradient(p1.x, p1.y, dark);
        dl.vertices.push(kui_ui::PathVertex { x: cx, y: cy, r: cc[0], g: cc[1], b: cc[2], a: 1.0 });
        dl.vertices.push(kui_ui::PathVertex { x: p0.x, y: p0.y, r: c0[0], g: c0[1], b: c0[2], a: 1.0 });
        dl.vertices.push(kui_ui::PathVertex { x: p1.x, y: p1.y, r: c1[0], g: c1[1], b: c1[2], a: 1.0 });
        i += 1;
    }
}

fn render_spark_mark(ui: kui_ui::Ui&, dark: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    // Primary 4-point sparkle from SPARK_LIGHT_SVG / SPARK_DARK_SVG (viewBox 0 0 16 16)
    pb.move_to(kui_ui::point(8.0, 1.5));
    pb.cubic_to(kui_ui::point(8.3, 4.4), kui_ui::point(9.6, 5.7), kui_ui::point(12.5, 6.0));
    pb.cubic_to(kui_ui::point(9.6, 6.3), kui_ui::point(8.3, 7.6), kui_ui::point(8.0, 10.5));
    pb.cubic_to(kui_ui::point(7.7, 7.6), kui_ui::point(6.4, 6.3), kui_ui::point(3.5, 6.0));
    pb.cubic_to(kui_ui::point(6.4, 5.7), kui_ui::point(7.7, 4.4), kui_ui::point(8.0, 1.5));
    emit_gradient_star(dl, pb, 8.0, 6.0, dark);

    // Secondary companion sparkle
    pb.reset();
    pb.move_to(kui_ui::point(12.25, 10.0));
    pb.cubic_to(kui_ui::point(12.38, 11.3), kui_ui::point(12.95, 11.87), kui_ui::point(14.25, 12.0));
    pb.cubic_to(kui_ui::point(12.95, 12.13), kui_ui::point(12.38, 12.7), kui_ui::point(12.25, 14.0));
    pb.cubic_to(kui_ui::point(12.12, 12.7), kui_ui::point(11.55, 12.13), kui_ui::point(10.25, 12.0));
    pb.cubic_to(kui_ui::point(11.55, 11.87), kui_ui::point(12.12, 11.3), kui_ui::point(12.25, 10.0));
    emit_gradient_star(dl, pb, 12.25, 12.0, dark);

    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

// --- Component Struct, Constructors, Builders & Domain Methods ---

struct WritingAssistant {
    id_str: u8[..64] = [],
    has_name: bool = false,
    name: u8[..64] = [],
    has_tagline: bool = false,
    tagline: u8[..128] = [],
    has_greeting: bool = false,
    greeting: u8[..128] = [],
    has_placeholder: bool = false,
    placeholder: u8[..128] = [],
    has_custom_suggestions: bool = false,
    custom_suggestions: WritingSuggestion[..12] = [],
    has_dictation_sample: bool = false,
    dictation_sample: u8[..256] = [],
    speech_mode: SpeechMode = SpeechMode.Simulate,
    messages: WritingMessage[..32] = [],
    events: WritingAssistantEvent[..8] = [],
    streaming_idx: i64 = -1,
    stream_started: f64 = 0.0,
    listening: bool = false,
    dict_started: f64 = 0.0,
    dict_applied_words: i64 = 0,
    has_last_prompt: bool = false,
    last_prompt: u8[..1024] = [],
    last_attempt: i64 = 0,
    copied_idx: i64 = -1,
    copied_at: f64 = -10.0,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    editor_initialized: bool = false,
    editor_lang_zh: bool = false,
    glow_intensity: kui_ui::Slide = kui_ui::Slide {},
    glow_initialized: bool = false,
    started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    measured_body_w: f32 = 380.0,
    scroll_to_bottom: bool = false,
    scroll_clamp: bool = false,
}

fn new(id: const u8[:] = "writing-assistant") -> WritingAssistant {
    let id_b = buf64(id);
    let base = root_eid(id_b);
    var out = WritingAssistant {
        id_str: id_b,
        speech_mode: SpeechMode.Simulate,
        editor: kui::Editor {
            id: editor_eid(base),
            mode: kui::InputMode.InlineMulti,
            placeholder: "Ask anything…",
            ..
        },
        editor_initialized: true,
        started_at: kui_ui::now_secs(),
        ..
    };
    out.glow_intensity.reset(1.0);
    out.glow_initialized = true;
    out
}

fn with_name(w: WritingAssistant, name: const u8[:]) -> WritingAssistant {
    var out = w;
    out.has_name = true;
    out.name = buf64(name);
    out
}

fn with_tagline(w: WritingAssistant, tagline: const u8[:]) -> WritingAssistant {
    var out = w;
    out.has_tagline = true;
    out.tagline = buf128(tagline);
    out
}

fn with_greeting(w: WritingAssistant, greeting: const u8[:]) -> WritingAssistant {
    var out = w;
    out.has_greeting = true;
    out.greeting = buf128(greeting);
    out
}

fn with_placeholder(w: WritingAssistant, placeholder: const u8[:]) -> WritingAssistant {
    var out = w;
    out.has_placeholder = true;
    out.placeholder = buf128(placeholder);
    out
}

fn with_suggestions(w: WritingAssistant, suggestions: const WritingSuggestion[:]) -> WritingAssistant {
    var out = w;
    out.has_custom_suggestions = true;
    out.custom_suggestions.clear();
    var i: i64 = 0;
    while i < suggestions.len && out.custom_suggestions.len < MAX_SUGGESTIONS {
        out.custom_suggestions.push(suggestions[i]);
        i += 1;
    }
    out
}

fn with_dictation(w: WritingAssistant, sentence: const u8[:]) -> WritingAssistant {
    var out = w;
    out.has_dictation_sample = true;
    out.dictation_sample = buf256(sentence);
    out
}

fn with_speech_mode(w: WritingAssistant, mode: SpeechMode) -> WritingAssistant {
    var out = w;
    out.speech_mode = mode;
    out
}

fn with_messages(w: WritingAssistant, msgs: const WritingMessage[:]) -> WritingAssistant {
    var out = w;
    out.messages.clear();
    var i: i64 = 0;
    while i < msgs.len && out.messages.len < MAX_MESSAGES {
        out.messages.push(msgs[i]);
        i += 1;
    }
    let has_chat = out.messages.len > 0;
    out.glow_intensity.reset(if has_chat { 0.42 } else { 1.0 });
    out.glow_initialized = true;
    out
}

fn with_loading(w: WritingAssistant, loading: bool) -> WritingAssistant {
    var out = w;
    out.loading = loading;
    out
}

fn with_empty(w: WritingAssistant, empty: bool) -> WritingAssistant {
    var out = w;
    out.empty = empty;
    out
}

fn set_loading(w: WritingAssistant&, loading: bool) {
    w.loading = loading;
}

fn set_empty(w: WritingAssistant&, empty: bool) {
    w.empty = empty;
}

fn is_loading(w: const WritingAssistant&) -> bool {
    w.loading
}

fn is_empty(w: const WritingAssistant&) -> bool {
    w.empty
}

fn messages(w: const WritingAssistant&) -> const WritingMessage[:] {
    w.messages
}

fn is_listening(w: const WritingAssistant&) -> bool {
    w.listening
}

fn is_streaming(w: const WritingAssistant&) -> bool {
    w.streaming_idx >= 0 && w.streaming_idx < w.messages.len
}

fn clear_events(w: WritingAssistant&) {
    w.events.clear();
}

fn emit_event(w: WritingAssistant&, ev: WritingAssistantEvent) {
    if w.events.len >= MAX_EVENTS {
        var i: i64 = 0;
        while i + 1 < w.events.len {
            w.events[i] = w.events[i + 1];
            i += 1;
        }
        w.events.pop();
    }
    w.events.push(ev);
}

fn push_message_internal(w: WritingAssistant&, msg: WritingMessage) {
    if w.messages.len >= MAX_MESSAGES {
        var i: i64 = 0;
        while i + 2 < w.messages.len {
            w.messages[i] = w.messages[i + 2];
            i += 1;
        }
        w.messages.pop();
        w.messages.pop();
        if w.copied_idx >= 2 { w.copied_idx -= 2; }
        else { w.copied_idx = -1; }
    }
    w.messages.push(msg);
}

fn reset_chat(w: WritingAssistant&, rm: bool = false) {
    let reduced = rm || kui::disabled_motion();
    w.messages.clear();
    w.streaming_idx = -1;
    w.listening = false;
    w.dict_applied_words = 0;
    w.has_last_prompt = false;
    w.last_prompt.clear();
    w.last_attempt = 0;
    w.copied_idx = -1;
    w.copied_at = -10.0;
    if !w.glow_initialized {
        w.glow_intensity.reset(1.0);
        w.glow_initialized = true;
    } else {
        w.glow_intensity.duration(1.0, 0.55, reduced);
    }
    kui::set_text(w.editor, "");
    w.scroll_to_bottom = false;
    w.scroll_clamp = true;
    w.emit_event(WritingAssistantEvent.NewChat);
}

fn submit_prompt(w: WritingAssistant&, prompt: const u8[:], zh: bool = false, rm: bool = false) {
    let clean = trim_ws(prompt);
    if clean.len == 0 { return; }
    let clean_buf = buf1024(clean);
    let reduced = rm || kui::disabled_motion();
    w.listening = false;
    w.dict_applied_words = 0;
    kui::set_text(w.editor, "");
    if w.messages.len >= MAX_MESSAGES - 1 {
        var i: i64 = 0;
        while i + 2 < w.messages.len {
            w.messages[i] = w.messages[i + 2];
            i += 1;
        }
        w.messages.pop();
        w.messages.pop();
        if w.copied_idx >= 2 { w.copied_idx -= 2; }
        else { w.copied_idx = -1; }
    }
    w.messages.push(message_user(clean_buf));
    let reply = sample_writing_response(clean_buf, 0, zh);
    let msg_idx = w.messages.len;
    w.messages.push(message_assistant(reply));
    w.has_last_prompt = true;
    w.last_prompt = clean_buf;
    w.last_attempt = 0;
    if !w.glow_initialized {
        w.glow_intensity.reset(0.42);
        w.glow_initialized = true;
    } else {
        w.glow_intensity.duration(0.42, 0.55, reduced);
    }
    if reduced {
        w.streaming_idx = -1;
    } else {
        w.streaming_idx = msg_idx;
        w.stream_started = kui_ui::now_secs();
    }
    w.scroll_to_bottom = true;
    w.emit_event(WritingAssistantEvent.Submitted { prompt: clean_buf });
}

fn retry_last(w: WritingAssistant&, zh: bool = false, rm: bool = false) {
    if !w.has_last_prompt || w.last_prompt.len == 0 { return; }
    let reduced = rm || kui::disabled_motion();
    let attempt = w.last_attempt + 1;
    let prompt_copy = w.last_prompt;
    let reply = sample_writing_response(prompt_copy, attempt, zh);
    var target_idx: i64 = 0;
    if w.messages.len > 0 && w.messages[w.messages.len - 1].role == WritingRole.Assistant {
        target_idx = w.messages.len - 1;
        w.messages[target_idx].text = buf1024(reply);
        w.messages[target_idx].accepted = false;
    } else {
        target_idx = w.messages.len;
        push_message_internal(w, message_assistant(reply));
        target_idx = w.messages.len - 1;
    }
    w.last_attempt = attempt;
    if reduced {
        w.streaming_idx = -1;
    } else {
        w.streaming_idx = target_idx;
        w.stream_started = kui_ui::now_secs();
    }
    w.scroll_to_bottom = true;
    w.emit_event(WritingAssistantEvent.Retried { prompt: prompt_copy, attempt: attempt });
}

fn accept_message(w: WritingAssistant&, idx: i64) {
    if idx < 0 || idx >= w.messages.len { return; }
    if w.messages[idx].role != WritingRole.Assistant { return; }
    w.messages[idx].accepted = true;
    let text_copy = w.messages[idx].text;
    if w.streaming_idx == idx {
        w.streaming_idx = -1;
    }
    w.emit_event(WritingAssistantEvent.Accepted { text: text_copy });
}

fn copy_message(w: WritingAssistant&, ui: kui_ui::Ui&, idx: i64) {
    if idx < 0 || idx >= w.messages.len { return; }
    let text_copy = w.messages[idx].text;
    kui::clipboard_write(ui, text_copy);
    w.copied_idx = idx;
    w.copied_at = kui_ui::now_secs();
    w.emit_event(WritingAssistantEvent.Copied { text: text_copy });
}

fn remove_message_at(w: WritingAssistant&, idx: i64) {
    if idx < 0 || idx >= w.messages.len { return; }
    var i = idx;
    while i + 1 < w.messages.len {
        w.messages[i] = w.messages[i + 1];
        i += 1;
    }
    w.messages.pop();
    if w.copied_idx == idx { w.copied_idx = -1; }
    else if w.copied_idx > idx { w.copied_idx -= 1; }
}

fn discard_message(w: WritingAssistant&, idx: i64, rm: bool = false) {
    if w.messages.len <= 2 {
        w.reset_chat(rm);
        return;
    }
    if idx < 0 || idx >= w.messages.len { return; }
    remove_message_at(w, idx);
    if idx > 0 && idx - 1 < w.messages.len && w.messages[idx - 1].role == WritingRole.User {
        remove_message_at(w, idx - 1);
    }
    w.streaming_idx = -1;
    w.scroll_clamp = true;
    if w.messages.len == 0 {
        w.reset_chat(rm);
    }
}

fn resolved_dictation_buf(w: const WritingAssistant&, zh: bool) -> u8[..256] {
    if w.has_dictation_sample && w.dictation_sample.len > 0 {
        return w.dictation_sample;
    }
    if zh {
        return buf256("把这段客户说明改得更温和，并确认我们在周三上午正式发布。");
    }
    buf256("Make this customer note warmer and confirm we ship on Wednesday morning.")
}

fn toggle_dictation(w: WritingAssistant&, zh: bool = false, rm: bool = false) {
    if w.speech_mode == SpeechMode.Hidden { return; }
    let reduced = rm || kui::disabled_motion();
    if w.listening {
        w.listening = false;
        w.dict_applied_words = 0;
        w.emit_event(WritingAssistantEvent.DictationToggled { listening: false });
        let pending = trim_ws(kui::text_value(w.editor));
        if pending.len > 0 {
            let pending_copy = buf1024(pending);
            w.submit_prompt(pending_copy, zh, reduced);
        }
        return;
    }
    kui::set_text(w.editor, "");
    if reduced {
        let sample = resolved_dictation_buf(w, zh);
        w.submit_prompt(sample, zh, true);
        return;
    }
    w.listening = true;
    w.dict_started = kui_ui::now_secs();
    w.dict_applied_words = 0;
    w.emit_event(WritingAssistantEvent.DictationToggled { listening: true });
}

// --- Tactile Controls & Loop-Bearing UI Builders (`libtcc -O2` Safe) ---

fn tactile_box(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let hov = kui::pro_snappy(ui, key(eid, "t-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, key(eid, "t-down"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, key(eid, "t-sel"), selected, 0.20, 0.20);
    let bg_t = max(hov, sel_t * 0.65);
    let bdr_t = max(hov, sel_t);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, bg_t);
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, bdr_t);
    var box = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .relative()
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .hover_bg(hover_bg)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bdr_c.a > 0.001 {
        box = box.border_1().border_color(bdr_c);
    }
    box.child(kui_ui::div(ui).relative().top(0.5 * down).child(content))
}

fn tactile_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    size_px: f32,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let hov = kui::pro_snappy(ui, key(eid, "ib-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, key(eid, "ib-down"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov);
    let isz = max(13.0, size_px * 0.52) * (1.0 - 0.05 * down);
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(0.5 * down)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, isz, fg_c))
        )
}

fn build_suggestion_chips(
    ui: kui_ui::Ui&,
    base: u64,
    chips: const WritingSuggestion[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let chip_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.045) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.68) };
    let chip_hover_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.085) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.90) };
    let chip_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.085) } else { kgpui::hsla(240.0 / 360.0, 0.10, 0.15, 0.065) };
    let chip_hover_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.15) } else { kgpui::hsla(240.0 / 360.0, 0.10, 0.15, 0.13) };

    var row = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
    var idx: i64 = 0;
    while idx < chips.len {
        let chip = chips[idx];
        let inner = kui_ui::div(ui)
            .px_pad(10.0)
            .py_pad(4.0)
            .child(
                kui_ui::text_el(ui, chip.label)
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.text)
                    .whitespace_nowrap()
            );
        row = row.child(tactile_box(
            ui,
            chip_eid(base, idx),
            chip.label,
            6.0,
            chip_bg,
            chip_hover_bg,
            chip_border,
            chip_hover_border,
            false,
            inner,
        ));
        idx += 1;
    }
    row
}

fn build_mic_waveform(
    ui: kui_ui::Ui&,
    elapsed_dic: f32,
    rm: bool,
    accent_fg: kgpui::Hsla,
) -> kui_ui::El {
    var wave = kui_ui::div(ui).relative().h(12.0).flex_row().items_center().gap(2.0);
    var bi: i64 = 0;
    while bi < 3 {
        let sc: f32 = if rm {
            0.70
        } else {
            let phase = ((elapsed_dic - bi * 0.35) / 1.1) * 6.2831853;
            0.35 + 0.65 * (0.5 + 0.5 * sin(phase))
        };
        wave = wave.child(
            kui_ui::div(ui)
                .w(2.0)
                .h(max(3.5, 12.0 * sc))
                .rounded(1.0)
                .bg(accent_fg)
        );
        bi += 1;
    }
    wave
}

fn build_assistant_actions(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    accepted: bool,
    is_copied: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let accept_eid = accept_btn_eid(base, idx);
    let discard_eid = discard_btn_eid(base, idx);
    let retry_eid = retry_btn_eid(base, idx);
    let copy_eid = copy_btn_eid(base, idx);

    let accept_lbl: const u8[:] = if accepted {
        kui::tr(ui, "Inserted", "已插入")
    } else {
        kui::tr(ui, "Accept", "采纳插入")
    };
    let discard_lbl: const u8[:] = kui::tr(ui, "Discard", "放弃");
    let retry_lbl: const u8[:] = kui::tr(ui, "Retry", "重写");
    let copy_lbl: const u8[:] = if is_copied {
        kui::tr(ui, "Copied", "已复制")
    } else {
        kui::tr(ui, "Copy", "复制")
    };

    var accept_icon = kui_ui::div(ui)
        .relative()
        .size(13.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if !accepted {
        accept_icon = accept_icon.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.on_primary));
    }
    var accept_chk_wrap = kui_ui::div(ui)
        .child(kui::pro_check_draw(ui, key(accept_eid, "chk"), accepted, 13.0, false, p.green));
    if !accepted {
        accept_chk_wrap = accept_chk_wrap.absolute().inset_0().opacity(0.0);
    }
    accept_icon = accept_icon.child(accept_chk_wrap);

    let accept_inner = kui_ui::div(ui)
        .h(24.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(accept_icon)
        .child(kui::pro_swap_label(
            ui,
            key(accept_eid, "lbl"),
            accept_lbl,
            11.5,
            if accepted { p.green_ink } else { p.on_primary },
            true,
        ));

    let discard_inner = kui_ui::div(ui)
        .h(24.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
        .child(
            kui_ui::text_el(ui, discard_lbl)
                .text_size(11.5)
                .font_medium()
                .text_color(p.text)
                .whitespace_nowrap()
        );

    let retry_inner = kui_ui::div(ui)
        .h(24.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.0, p.muted))
        .child(
            kui_ui::text_el(ui, retry_lbl)
                .text_size(11.5)
                .font_medium()
                .text_color(p.text)
                .whitespace_nowrap()
        );

    var copy_icon = kui_ui::div(ui)
        .relative()
        .size(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if !is_copied {
        copy_icon = copy_icon.child(kui::pro_icon(ui, kui::ProIcon.Copy, 12.0, p.muted));
    }
    var copy_chk_wrap = kui_ui::div(ui)
        .child(kui::pro_check_draw(ui, key(copy_eid, "chk"), is_copied, 12.0, false, p.green));
    if !is_copied {
        copy_chk_wrap = copy_chk_wrap.absolute().inset_0().opacity(0.0);
    }
    copy_icon = copy_icon.child(copy_chk_wrap);

    let copy_inner = kui_ui::div(ui)
        .h(24.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(copy_icon)
        .child(kui::pro_swap_label(
            ui,
            key(copy_eid, "lbl"),
            copy_lbl,
            11.5,
            if is_copied { p.green_ink } else { p.text },
            true,
        ));

    kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0)
        .child(tactile_box(
            ui,
            accept_eid,
            accept_lbl,
            6.0,
            if accepted { p.green_soft } else { p.primary },
            if accepted { p.green.opacity(0.22) } else { kui::pro_mix_color(p.primary, p.on_primary, 0.14) },
            kgpui::transparent_black(),
            if accepted { p.green.opacity(0.35) } else { kgpui::transparent_black() },
            accepted,
            accept_inner,
        ))
        .child(tactile_box(
            ui,
            discard_eid,
            discard_lbl,
            6.0,
            p.chip,
            p.chip_hover,
            p.line,
            p.line_strong,
            false,
            discard_inner,
        ))
        .child(tactile_box(
            ui,
            retry_eid,
            retry_lbl,
            6.0,
            p.chip,
            p.chip_hover,
            p.line,
            p.line_strong,
            false,
            retry_inner,
        ))
        .child(tactile_box(
            ui,
            copy_eid,
            copy_lbl,
            6.0,
            if is_copied { p.green_soft } else { p.chip },
            p.chip_hover,
            p.line,
            if is_copied { p.green.opacity(0.35) } else { p.line_strong },
            is_copied,
            copy_inner,
        ))
}

fn build_message_list(
    ui: kui_ui::Ui&,
    base: u64,
    msgs: const WritingMessage[:],
    last_assistant_idx: i64,
    last_attempt: i64,
    streaming_idx: i64,
    is_thinking: bool,
    is_streaming_words: bool,
    stream_shown_words: i64,
    tail_frac: f32,
    copied_recent_idx: i64,
    card_inner_w: f32,
    user_bubble_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let user_max_w = max(80.0, card_inner_w * 0.86);
    let assist_max_w = max(100.0, card_inner_w * 0.94);

    var col = kui_ui::div(ui)
        .id_u64(messages_col_eid(base))
        .w_full()
        .flex_none()
        .px_pad(16.0)
        .pt(16.0)
        .pb(12.0)
        .flex_col()
        .gap(12.0);

    var idx: i64 = 0;
    while idx < msgs.len {
        let msg = msgs[idx];
        if msg.role == WritingRole.User {
            col = col.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::div(ui)
                            .max_w(user_max_w)
                            .px_pad(10.0)
                            .py_pad(6.0)
                            .rounded(10.0)
                            .bg(user_bubble_bg)
                            .child(
                                kui_ui::text_el(ui, msg.text)
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .text_color(p.ink)
                            )
                    )
            );
        } else {
            let is_this_stream = streaming_idx == idx;
            let this_thinking = is_this_stream && is_thinking;
            let this_words = is_this_stream && is_streaming_words;
            let attempt_num = if last_assistant_idx == idx { last_attempt } else { 0 };

            let body_raw = if this_thinking {
                kui::pro_shimmer_text(
                    ui,
                    think_shimmer_eid(base, idx),
                    kui::tr(ui, "Drafting…", "正在起草…"),
                    p.muted,
                    if p.dark { kui_ui::rgb(0xffffff) } else { p.strong },
                    13.0,
                    20.0,
                )
            } else if this_words {
                let spans = split_stream_words(msg.text);
                let partial = stream_prefix(msg.text, spans, stream_shown_words);
                kui_ui::div(ui)
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, partial)
                            .text_size(13.0)
                            .line_height(20.0)
                            .text_color(p.ink)
                    )
                    .child(
                        kui_ui::div(ui)
                            .mt(3.0)
                            .size(5.0)
                            .rounded_full()
                            .bg(p.blue.opacity(0.35 + 0.65 * tail_frac))
                    )
            } else {
                kui_ui::div(ui)
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, msg.text)
                            .text_size(13.0)
                            .line_height(20.0)
                            .text_color(p.ink)
                    )
            };

            let draft_key = idx * 10000 + attempt_num;
            let body_el = kui::pro_view_transition(ui, assist_vtx_eid(base, idx), draft_key, body_raw);

            let show_actions = (last_assistant_idx == idx) && !this_thinking && !this_words;
            let fold_amt = kui::pro_phase(ui, actions_phase_eid(base, idx), show_actions, 0.24, 0.20);

            var msg_col = kui_ui::div(ui)
                .max_w(assist_max_w)
                .flex_col()
                .child(body_el);

            if fold_amt > 0.01 {
                let actions_row = build_assistant_actions(
                    ui,
                    base,
                    idx,
                    msg.accepted,
                    copied_recent_idx == idx,
                    p,
                );
                let folded = kui::pro_fold(ui, actions_fold_eid(base, idx), fold_amt, 28.0, actions_row);
                msg_col = msg_col.child(kui_ui::div(ui).w_full().mt(8.0 * fold_amt).child(folded));
            }
            col = col.child(msg_col);
        }
        idx += 1;
    }

    kui_ui::div(ui)
        .id_u64(messages_scroll_eid(base))
        .flex_1()
        .min_h(0.0)
        .overflow_y_scroll()
        .flex_col()
        .child(col)
}

// --- Loading & Empty Card States (Exact Rust Parity) ---

fn render_loading_card(w: const WritingAssistant&, ui: kui_ui::Ui&, base: u64, now: f64, rm: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    if !rm { ui.request_animation_frame(); }
    let raw_p = ((now - w.started_at) / 1.4) as f32;
    let phase = raw_p - floor(raw_p);
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_w = min(380.0, max(200.0, ui.viewport_w - 32.0));
    let bar_w = min(340.0, max(120.0, card_w - 32.0));

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(380.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .pl(16.0)
                .pr(12.0)
                .py_pad(12.0)
                .border_b_1()
                .border_color(p.line)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 14.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 148.0, 11.0, 4.0, phase + 0.12))
        )
        .child(
            kui_ui::div(ui)
                .h(340.0)
                .p(16.0)
                .flex_col()
                .justify_end()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, min(188.0, bar_w), 16.0, 5.0, phase + 0.20))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .flex_wrap()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 106.0, 28.0, 6.0, phase + 0.25))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 98.0, 28.0, 6.0, phase + 0.32))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 88.0, 28.0, 6.0, phase + 0.38))
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 28.0, 6.0, phase + 0.45))
        );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading writing assistant", "正在加载写作助手"))
        .w_full()
        .min_w_0()
        .flex_row()
        .justify_center()
        .child(card)
}

fn render_empty_card(ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let title: const u8[:] = kui::tr(ui, "Assistant unavailable", "写作助手暂不可用");
    let desc: const u8[:] = kui::tr(
        ui,
        "Connect a writing model to draft, polish, and translate inline.",
        "连接写作模型后即可进行行内润色、精简与多语翻译。",
    );
    let card = kui_ui::div(ui)
        .w_full()
        .max_w(380.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(28.0)
                .flex_col()
                .items_center()
                .justify_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .size(40.0)
                        .rounded(kui::surface_radius())
                        .bg(p.subtle)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 20.0, p.muted))
                )
                .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, desc).text_size(13.0).text_color(p.muted).text_center())
        );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title)
        .w_full()
        .min_w_0()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Main Render Method ---

fn render(w: WritingAssistant&, ui: kui_ui::Ui&) -> kui_ui::El {
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese;

    if w.id_str.len == 0 {
        w.id_str = buf64("writing-assistant");
    }
    let base = root_eid(w.id_str);
    let ed_id = editor_eid(base);
    if !w.glow_initialized {
        w.started_at = now;
        w.glow_intensity.reset(if w.messages.len > 0 { 0.42 } else { 1.0 });
        w.glow_initialized = true;
    }

    if w.loading {
        return render_loading_card(w, ui, base, now, rm);
    }
    if w.empty {
        return render_empty_card(ui, base);
    }

    let ph: const u8[:] = if w.has_placeholder {
        w.placeholder
    } else {
        kui::tr(ui, "Ask anything…", "输入写作需求…")
    };
    if !w.editor_initialized {
        w.editor = kui::Editor {
            id: ed_id,
            mode: kui::InputMode.InlineMulti,
            placeholder: ph,
            ..
        };
        w.editor_initialized = true;
        w.editor_lang_zh = zh;
    } else {
        w.editor.id = ed_id;
        w.editor.mode = kui::InputMode.InlineMulti;
        w.editor.placeholder = ph;
        w.editor_lang_zh = zh;
    }

    // 1. Focus composer when hit wrapper clicked; process frameless inline editor input (`Return` submits, `Shift+Return` newline, `Escape` cancels dictation).
    if ui.was_clicked(editor_hit_eid(base)) && !ui.is_focused(ed_id) {
        ui.set_focus(ed_id, false);
    }
    let ed_ev = kui::edit_input(w.editor, ui, false, true);

    // Cancel dictation on Escape (either from editor `Cancelled` or widget-level Escape while listening).
    var esc_pressed = ed_ev == kui::EditEvent.Cancelled;
    if !esc_pressed && w.listening {
        var ev_i: i64 = 0;
        while ev_i < ui.events.len {
            let ev = ui.events[ev_i];
            if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Escape" {
                esc_pressed = true;
                break;
            }
            ev_i += 1;
        }
    }
    if esc_pressed && w.listening {
        w.listening = false;
        w.dict_applied_words = 0;
        w.emit_event(WritingAssistantEvent.DictationToggled { listening: false });
    }

    // 2. Process Header, Welcome Chip, Assistant Action, Mic, and Send interactions.
    if ui.was_clicked(new_chat_btn_eid(base)) {
        w.reset_chat(rm);
    }

    let suggestions = if w.has_custom_suggestions {
        w.custom_suggestions
    } else {
        default_suggestions(zh)
    };
    if w.messages.len == 0 {
        var ci: i64 = 0;
        while ci < suggestions.len {
            if ui.was_clicked(chip_eid(base, ci)) {
                let chip_prompt = buf1024(suggestions[ci].prompt);
                w.submit_prompt(chip_prompt, zh, rm);
                break;
            }
            ci += 1;
        }
    }

    // Assistant action clicks (indexed by message index, matching Rust).
    var last_a_scan: i64 = -1;
    var scan_i: i64 = 0;
    while scan_i < w.messages.len {
        if w.messages[scan_i].role == WritingRole.Assistant {
            last_a_scan = scan_i;
        }
        scan_i += 1;
    }
    if last_a_scan >= 0 {
        if ui.was_clicked(accept_btn_eid(base, last_a_scan)) {
            w.accept_message(last_a_scan);
        } else if ui.was_clicked(discard_btn_eid(base, last_a_scan)) {
            w.discard_message(last_a_scan, rm);
        } else if ui.was_clicked(retry_btn_eid(base, last_a_scan)) {
            w.retry_last(zh, rm);
        } else if ui.was_clicked(copy_btn_eid(base, last_a_scan)) {
            w.copy_message(ui, last_a_scan);
        }
    }

    // Mic button click or Return/Space when focused (honoring SpeechMode.Hidden).
    let mic_eid = mic_btn_eid(base);
    if w.speech_mode == SpeechMode.Simulate {
        var mic_triggered = ui.was_clicked(mic_eid);
        if !mic_triggered && ui.is_focused(mic_eid) {
            var ki: i64 = 0;
            while ki < ui.events.len {
                let ev = ui.events[ki];
                if ev.kind == kui_ui::UiEventKind.KeyDown {
                    let kname = ui.event_key_name(ev);
                    if kname == "Return" || kname == "Enter" || kname == "Space" || kname == " " {
                        mic_triggered = true;
                        break;
                    }
                }
                ki += 1;
            }
        }
        if mic_triggered {
            w.toggle_dictation(zh, rm);
        }
    }

    // Advance live dictation (only updating editor when applied_words advances!).
    if w.listening {
        let sample = resolved_dictation_buf(w, zh);
        let spans = split_stream_words(sample);
        let total = max(1, spans.len);
        let elapsed_d = max(0.0, (now - w.dict_started) as f32);
        var count = (floor(elapsed_d / DICTATION_WORD_SECS) as i64) + 1;
        if count > total { count = total; }
        if count > w.dict_applied_words {
            let partial = stream_prefix(sample, spans, count);
            kui::set_text(w.editor, partial);
            w.dict_applied_words = count;
        }
        if elapsed_d >= total * DICTATION_WORD_SECS + 0.42 {
            w.listening = false;
            w.dict_applied_words = 0;
            w.emit_event(WritingAssistantEvent.DictationToggled { listening: false });
            w.submit_prompt(sample, zh, rm);
        } else if !rm {
            ui.request_animation_frame();
        }
    }

    // Submit via Send button or Return / Cmd+Return from editor.
    let cur_trimmed = trim_ws(kui::text_value(w.editor));
    var has_input_text = cur_trimmed.len > 0;
    let send_eid = send_btn_eid(base);
    if (ui.was_clicked(send_eid) || ed_ev == kui::EditEvent.Submitted) && has_input_text && !w.listening {
        let prompt_copy = buf1024(cur_trimmed);
        w.submit_prompt(prompt_copy, zh, rm);
        has_input_text = false;
    }

    // 3. Advance assistant streaming timer (exact THINKING_SECS + WORD_STEP_SECS + pro_ease tail).
    var is_thinking = false;
    var is_streaming_words = false;
    var stream_shown_words: i64 = 0;
    var tail_frac: f32 = 1.0;
    if w.streaming_idx >= 0 && w.streaming_idx < w.messages.len {
        let elapsed_s = max(0.0, (now - w.stream_started) as f32);
        if rm {
            w.streaming_idx = -1;
        } else {
            ui.request_animation_frame();
            if elapsed_s < THINKING_SECS {
                is_thinking = true;
            } else {
                let spans = split_stream_words(w.messages[w.streaming_idx].text);
                let total = spans.len;
                let raw_pos = (elapsed_s - THINKING_SECS) / WORD_STEP_SECS;
                var shown = (floor(raw_pos) as i64) + 1;
                if shown > total { shown = total; }
                let frac = raw_pos - floor(raw_pos);
                tail_frac = kui::pro_ease(frac);
                if shown >= total && raw_pos >= total {
                    w.streaming_idx = -1;
                } else {
                    is_streaming_words = true;
                    stream_shown_words = shown;
                }
            }
        }
    } else if w.streaming_idx >= w.messages.len {
        w.streaming_idx = -1;
    }

    // Re-scan last assistant index after any submit/discard/reset.
    var last_assistant_idx: i64 = -1;
    var li: i64 = 0;
    while li < w.messages.len {
        if w.messages[li].role == WritingRole.Assistant {
            last_assistant_idx = li;
        }
        li += 1;
    }

    let copied_elapsed = (now - w.copied_at) as f32;
    let copied_recent_idx: i64 = if w.copied_idx >= 0 && w.copied_at >= 0.0 && copied_elapsed >= 0.0 && copied_elapsed < 1.8 {
        w.copied_idx
    } else {
        -1
    };
    if copied_recent_idx >= 0 && !rm {
        ui.request_animation_frame();
    }

    let glow_v, glow_moving = w.glow_intensity.value(rm);
    let glow_level = kui_ui::clamp01(glow_v);
    if glow_moving || !rm {
        ui.request_animation_frame();
    }

    // 4. Palette, persona text, and responsive body width measurement.
    let p = kui::pro_palette();
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let user_bubble_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    let name_str: const u8[:] = if w.has_name { w.name } else { "Quill" };
    let tagline_str: const u8[:] = if w.has_tagline {
        w.tagline
    } else {
        kui::tr(ui, "Your writing companion.", "你的随身写作搭档。")
    };
    let greeting_str: const u8[:] = if w.has_greeting {
        w.greeting
    } else {
        kui::tr(ui, "What should we write?", "今天想写点什么？")
    };

    let has_chat = w.messages.len > 0;
    let scroll_eid = messages_scroll_eid(base);
    if !has_chat {
        ui.state_of(scroll_eid).scroll_y = 0.0;
        w.scroll_to_bottom = false;
        w.scroll_clamp = false;
    } else if w.scroll_to_bottom {
        w.scroll_to_bottom = false;
        w.scroll_clamp = true;
        ui.state_of(scroll_eid).scroll_y = 100000.0;
    } else if w.scroll_clamp {
        w.scroll_clamp = false;
        let col_h = ui.bounds_of(messages_col_eid(base)).size.height;
        let view_h = ui.bounds_of(scroll_eid).size.height;
        if col_h > 0.0 && view_h > 0.0 {
            let max_s = max(0.0, col_h - view_h);
            let rst .= ui.state_of(scroll_eid);
            if rst.scroll_y > max_s { rst.scroll_y = max_s; }
        }
    }
    let body_b = ui.bounds_of(body_eid(base));
    let card_w: f32 = if body_b.size.width > 40.0 {
        body_b.size.width
    } else {
        min(380.0, max(200.0, ui.viewport_w - 32.0))
    };
    let card_h: f32 = if body_b.size.height > 40.0 { body_b.size.height } else { 340.0 };
    w.measured_body_w = card_w;
    let card_inner_w = max(120.0, card_w - 32.0);

    // 5. Header with multicolor gradient sparkle + reserved 28x28 New Chat presence slot.
    let new_chat_amt = kui::pro_phase(ui, new_chat_pres_eid(base), has_chat, 0.24, 0.18);
    var new_chat_slot = kui_ui::div(ui).size(28.0).flex_none();
    if new_chat_amt > 0.01 {
        let new_btn = tactile_icon_btn(
            ui,
            new_chat_btn_eid(base),
            kui::tr(ui, "New chat", "新建对话"),
            kui::ProIcon.Plus,
            28.0,
        );
        new_chat_slot = new_chat_slot.child(kui_ui::div(ui).opacity(new_chat_amt).child(new_btn));
    }

    let header = kui_ui::div(ui)
        .pl(16.0)
        .pr(12.0)
        .py_pad(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(render_spark_mark(ui, p.dark))
                        .child(
                            kui_ui::text_el(ui, name_str)
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate()
                        )
                )
                .child(
                    kui_ui::text_el(ui, tagline_str)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.text)
                        .truncate()
                )
        )
        .child(new_chat_slot);

    // 6. Main stage: Welcome view OR scrollable Conversation list wrapped in `pro_view_transition`.
    let main_stage = if !has_chat {
        let chip_row = build_suggestion_chips(ui, base, suggestions, p);
        let welcome_box = kui_ui::div(ui)
            .p(16.0)
            .flex_col()
            .gap(12.0)
            .child(
                kui_ui::text_el(ui, greeting_str)
                    .text_size(15.0)
                    .line_height(24.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(chip_row);
        kui::pro_view_transition(ui, stage_vtx_eid(base), 0, welcome_box)
    } else {
        let msg_list = build_message_list(
            ui,
            base,
            w.messages,
            last_assistant_idx,
            w.last_attempt,
            w.streaming_idx,
            is_thinking,
            is_streaming_words,
            stream_shown_words,
            tail_frac,
            copied_recent_idx,
            card_inner_w,
            user_bubble_bg,
            p,
        );
        kui::pro_view_transition(ui, stage_vtx_eid(base), 1, msg_list).flex_1().min_h(0.0)
    };

    // 7. Bottom composer row: frameless InlineMulti editor + Mic (optional per SpeechMode) + Send presence.
    let editor_el = kui::input_multi(
        ui,
        w.editor,
        ph,
        13.0,
        20.0,
        20.0,
        84.0,
        p.ink,
        p.muted,
        p.accent_soft,
    );

    let editor_slot = kui_ui::div(ui)
        .id_u64(editor_hit_eid(base))
        .flex_1()
        .min_w_0()
        .min_h(28.0)
        .py_pad(2.0)
        .mr(4.0)
        .flex_row()
        .items_center()
        .cursor_text()
        .child(editor_el);

    var composer_row = kui_ui::div(ui)
        .relative()
        .flex_none()
        .pl(16.0)
        .pr(10.0)
        .pt(6.0)
        .pb(10.0)
        .flex_row()
        .items_end()
        .gap(4.0);
    if has_chat {
        composer_row = composer_row.border_t_1().border_color(p.line_soft);
    }
    composer_row = composer_row.child(editor_slot);

    if w.speech_mode == SpeechMode.Simulate {
        let mic_aria: const u8[:] = if w.listening {
            kui::tr(ui, "Stop dictation", "结束语音输入")
        } else {
            kui::tr(ui, "Dictate", "语音输入")
        };
        let accent_fg = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgba(0x0060e2c4) };
        let accent_wash = if p.dark {
            kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.16)
        } else {
            kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.09)
        };
        let ring_color = if p.dark {
            kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.34)
        } else {
            kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.24)
        };
        let elapsed_dic = if w.listening { max(0.0, (now - w.dict_started) as f32) } else { 0.0 };

        let mic_inner = if w.listening {
            build_mic_waveform(ui, elapsed_dic, rm, accent_fg)
        } else {
            kui::pro_svg(ui, ICON_MIC, 16.0, 24.0, p.muted)
        };

        var mic_btn = kui_ui::div(ui)
            .id_u64(mic_eid)
            .role(kgpui::Role.Button)
            .aria_label(mic_aria)
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .relative()
            .rounded(6.0)
            .bg(if w.listening { accent_wash } else { kgpui::transparent_black() })
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center();
        if !w.listening {
            mic_btn = mic_btn.hover_bg(p.hover);
        }
        if w.listening && !rm {
            let cyc = elapsed_dic / 1.6;
            let u = cyc - floor(cyc);
            let spread = 6.5 * (1.0 - (1.0 - u) * (1.0 - u));
            let alpha = kui_ui::clamp01(1.0 - u);
            mic_btn = mic_btn.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(-spread)
                    .top(-spread)
                    .w(28.0 + 2.0 * spread)
                    .h(28.0 + 2.0 * spread)
                    .rounded(6.0 + spread * 0.6)
                    .border(1.5)
                    .border_color(ring_color.opacity(alpha))
            );
        }
        mic_btn = mic_btn.child(mic_inner);
        composer_row = composer_row.child(mic_btn);
    }

    let send_show = has_input_text && !w.listening;
    let send_amt = kui::pro_phase(ui, send_pres_eid(base), send_show, 0.20, 0.15);
    if send_amt > 0.01 {
        let send_inner = kui_ui::div(ui)
            .size(28.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, p.on_primary));
        let send_btn = tactile_box(
            ui,
            send_eid,
            kui::tr(ui, "Send message", "发送"),
            6.0,
            p.primary,
            kui::pro_mix_color(p.primary, p.on_primary, 0.14),
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            send_inner,
        );
        composer_row = composer_row.child(
            kui_ui::div(ui)
                .relative()
                .top(3.0 * (1.0 - send_amt))
                .opacity(send_amt)
                .flex_none()
                .child(send_btn)
        );
    }

    // 8. Card Body with 96x84 rasterized atmospheric glow + Stage + Composer.
    let elapsed_glow = if rm { 0.0 } else { max(0.0, (now - w.started_at) as f32) };
    let glow_el = render_atmospheric_glow(ui, p.dark, glow_level, elapsed_glow, rm, card_w, card_h);

    let body = kui_ui::div(ui)
        .id_u64(body_eid(base))
        .relative()
        .h(340.0)
        .overflow_hidden()
        .flex_col()
        .child(glow_el)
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
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(name_str)
        .w_full()
        .min_w_0()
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

// --- Session-Isolated Preview Demo (previews[16] + unique per-slot editor IDs) ---

var previews: WritingAssistant[16] = [WritingAssistant {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("writing-assistant"); }
    buf48(str("writing-assistant-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let writer .= previews[slot];
    if kui_ui::begin_demo(ui, str("demo:writing_assistant:session:", slot)) {
        let sid = preview_slot_id(slot);
        writer = new(sid);
    }
    writer.render(ui)
}
