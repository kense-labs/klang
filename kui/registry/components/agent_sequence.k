// AgentSequence — Interactive UML sequence diagram of an autonomous multi-agent run.
// 1:1 source-level, visual, layout, motion, keyboard, responsive, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_sequence.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_sequence;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.kense_mark;
import primitives.ops_surface;
import components.pro_chrome;

// --- Capacity & Layout Metric Constants (1:1 with agent_sequence.rs) ---

const MAX_PARTICIPANTS: i64 = 24;
const MAX_MESSAGES: i64 = 48;
const MAX_FRAMES: i64 = 32;
const MAX_ACTIVATIONS: i64 = 48;
const MAX_EVENTS: i64 = 16;

let GUTTER_W: f32 = 42.0;
let MSG_ROW_H: f32 = 38.0;
let SELF_ROW_H: f32 = 44.0;
let FRAME_TOP_PAD: f32 = 18.0;
let FRAME_BOT_PAD: f32 = 6.0;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_sequence:slot0",  "demo:agent_sequence:slot1",
    "demo:agent_sequence:slot2",  "demo:agent_sequence:slot3",
    "demo:agent_sequence:slot4",  "demo:agent_sequence:slot5",
    "demo:agent_sequence:slot6",  "demo:agent_sequence:slot7",
    "demo:agent_sequence:slot8",  "demo:agent_sequence:slot9",
    "demo:agent_sequence:slot10", "demo:agent_sequence:slot11",
    "demo:agent_sequence:slot12", "demo:agent_sequence:slot13",
    "demo:agent_sequence:slot14", "demo:agent_sequence:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_sequence.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "asq-card") }
fn body_eid(base: u64) -> u64 { eid_key(base, "seq-body") }
fn msg_cnt_eid(base: u64) -> u64 { eid_key(base, "asq-msg-cnt") }
fn replay_btn_eid(base: u64) -> u64 { eid_key(base, "asq-replay") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "asq-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "asq-empty") }
fn head_eid(base: u64, pid: const u8[:]) -> u64 { eid_key(base, str("seq-head-", pid)) }
fn head_op_eid(base: u64, pid: const u8[:]) -> u64 { eid_key(base, str("seq-hop-", pid)) }
fn msg_row_eid(base: u64, mid: const u8[:]) -> u64 { eid_key(base, str("seq-msg-", mid)) }
fn msg_tag_eid(base: u64, mid: const u8[:]) -> u64 { eid_key(base, str("seq-tag-", mid)) }
fn msg_op_eid(base: u64, mid: const u8[:]) -> u64 { eid_key(base, str("seq-mop-", mid)) }
fn msg_chk_eid(base: u64, mid: const u8[:]) -> u64 { eid_key(base, str("seq-chk-", mid)) }
fn pop_pres_eid(base: u64) -> u64 { eid_key(base, "seq-pop-pres") }
fn pop_vtx_eid(base: u64) -> u64 { eid_key(base, "seq-pop-vtx") }
fn part_dialog_eid(base: u64) -> u64 { eid_key(base, "seq-participant-dialog") }
fn msg_dialog_eid(base: u64) -> u64 { eid_key(base, "seq-message-dialog") }
fn pcard_close_eid(base: u64) -> u64 { eid_key(base, "seq-pcard-close") }
fn mcard_close_eid(base: u64) -> u64 { eid_key(base, "seq-mcard-close") }
fn sent_cnt_eid(base: u64) -> u64 { eid_key(base, "seq-sent-cnt") }
fn recv_cnt_eid(base: u64) -> u64 { eid_key(base, "seq-recv-cnt") }
fn det_fold_eid(base: u64) -> u64 { eid_key(base, "seq-det-fold") }
fn det_fold_phase_eid(base: u64) -> u64 { eid_key(base, "seq-det-fold-phase") }

// --- UTF-8 Safe Bounded Buffer & ASCII Case Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_clip(src, 160);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(src, 256);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn bytes_eq_ci(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        var a = lhs[idx];
        var b = rhs[idx];
        if a >= 'A' && a <= 'Z' { a += 32; }
        if b >= 'A' && b <= 'Z' { b += 32; }
        if a != b { return false; }
        idx += 1;
    }
    true
}

fn upper_buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    var idx: i64 = 0;
    while idx < n {
        var b = src[idx];
        if b >= 'a' && b <= 'z' { b -= 32; }
        out.push(b);
        idx += 1;
    }
    out
}

fn count_lines(src: const u8[:]) -> i64 {
    if src.len == 0 { return 1; }
    var cnt: i64 = 1;
    var idx: i64 = 0;
    while idx < src.len {
        if src[idx] == '\n' { cnt += 1; }
        idx += 1;
    }
    cnt
}

// --- Public Types & Builders (1:1 Rust Parity) ---

enum SeqParticipantKind {
    Person,
    Agent,
    Tool,
}

struct SeqParticipant {
    id: u8[..48] = [],
    name: u8[..64] = [],
    has_name_zh: bool = false,
    name_zh: u8[..64] = [],
    kind: SeqParticipantKind = SeqParticipantKind.Agent,
    has_logo: bool = false,
    logo: u8[..48] = [],
    has_model: bool = false,
    model: u8[..64] = [],
    has_description: bool = false,
    description: u8[..160] = [],
    has_description_zh: bool = false,
    description_zh: u8[..160] = [],
    has_color_hex: bool = false,
    color_hex: u32 = 0,
}

fn person(id: const u8[:], name: const u8[:]) -> SeqParticipant {
    SeqParticipant {
        id: buf48(id),
        name: buf64(name),
        has_name_zh: false,
        name_zh: [],
        kind: SeqParticipantKind.Person,
        has_logo: false,
        logo: [],
        has_model: false,
        model: [],
        has_description: false,
        description: [],
        has_description_zh: false,
        description_zh: [],
        has_color_hex: false,
        color_hex: 0,
    }
}

fn agent(id: const u8[:], name: const u8[:]) -> SeqParticipant {
    SeqParticipant {
        id: buf48(id),
        name: buf64(name),
        has_name_zh: false,
        name_zh: [],
        kind: SeqParticipantKind.Agent,
        has_logo: false,
        logo: [],
        has_model: false,
        model: [],
        has_description: false,
        description: [],
        has_description_zh: false,
        description_zh: [],
        has_color_hex: false,
        color_hex: 0,
    }
}

fn tool(id: const u8[:], name: const u8[:], logo: const u8[:]) -> SeqParticipant {
    SeqParticipant {
        id: buf48(id),
        name: buf64(name),
        has_name_zh: false,
        name_zh: [],
        kind: SeqParticipantKind.Tool,
        has_logo: logo.len > 0,
        logo: buf48(logo),
        has_model: false,
        model: [],
        has_description: false,
        description: [],
        has_description_zh: false,
        description_zh: [],
        has_color_hex: false,
        color_hex: 0,
    }
}

fn with_name_zh(pt: SeqParticipant, zh: const u8[:]) -> SeqParticipant {
    var out = pt;
    out.has_name_zh = zh.len > 0;
    out.name_zh = buf64(zh);
    out
}

fn with_model(pt: SeqParticipant, model: const u8[:]) -> SeqParticipant {
    var out = pt;
    out.has_model = model.len > 0;
    out.model = buf64(model);
    out
}

fn with_description(pt: SeqParticipant, desc: const u8[:]) -> SeqParticipant {
    var out = pt;
    out.has_description = desc.len > 0;
    out.description = buf160(desc);
    out
}

fn with_description_zh(pt: SeqParticipant, zh: const u8[:]) -> SeqParticipant {
    var out = pt;
    out.has_description_zh = zh.len > 0;
    out.description_zh = buf160(zh);
    out
}

fn with_color_hex(pt: SeqParticipant, hex: u32) -> SeqParticipant {
    var out = pt;
    out.has_color_hex = true;
    out.color_hex = hex;
    out
}

fn participant_display_name(pt: const SeqParticipant&, zh: bool) -> const u8[:] {
    if zh && pt.has_name_zh { return pt.name_zh; }
    pt.name
}

fn participant_display_description(pt: const SeqParticipant&, zh: bool) -> const u8[:], bool {
    if pt.has_description {
        if zh && pt.has_description_zh { return pt.description_zh, true; }
        return pt.description, true;
    }
    return "", false;
}

enum SeqMessageKind {
    Call,
    Reply,
}

enum SeqMessageStatus {
    Failed,
    Waiting,
}

struct SeqMessage {
    id: u8[..48] = [],
    from: u8[..48] = [],
    to: u8[..48] = [],
    label: u8[..128] = [],
    has_label_zh: bool = false,
    label_zh: u8[..128] = [],
    kind: SeqMessageKind = SeqMessageKind.Call,
    has_reply_to: bool = false,
    reply_to: u8[..48] = [],
    has_status: bool = false,
    status: SeqMessageStatus = SeqMessageStatus.Failed,
    has_at_ms: bool = false,
    at_ms: i64 = 0,
    has_frame: bool = false,
    frame: u8[..48] = [],
    has_detail: bool = false,
    detail: u8[..256] = [],
}

fn call(id: const u8[:], from: const u8[:], to: const u8[:], label: const u8[:]) -> SeqMessage {
    SeqMessage {
        id: buf48(id),
        from: buf48(from),
        to: buf48(to),
        label: buf128(label),
        has_label_zh: false,
        label_zh: [],
        kind: SeqMessageKind.Call,
        has_reply_to: false,
        reply_to: [],
        has_status: false,
        status: SeqMessageStatus.Failed,
        has_at_ms: false,
        at_ms: 0,
        has_frame: false,
        frame: [],
        has_detail: false,
        detail: [],
    }
}

fn reply(
    id: const u8[:],
    from: const u8[:],
    to: const u8[:],
    reply_to: const u8[:],
    label: const u8[:],
) -> SeqMessage {
    SeqMessage {
        id: buf48(id),
        from: buf48(from),
        to: buf48(to),
        label: buf128(label),
        has_label_zh: false,
        label_zh: [],
        kind: SeqMessageKind.Reply,
        has_reply_to: reply_to.len > 0,
        reply_to: buf48(reply_to),
        has_status: false,
        status: SeqMessageStatus.Failed,
        has_at_ms: false,
        at_ms: 0,
        has_frame: false,
        frame: [],
        has_detail: false,
        detail: [],
    }
}

fn with_label_zh(msg: SeqMessage, zh: const u8[:]) -> SeqMessage {
    var out = msg;
    out.has_label_zh = zh.len > 0;
    out.label_zh = buf128(zh);
    out
}

fn with_status(msg: SeqMessage, status: SeqMessageStatus) -> SeqMessage {
    var out = msg;
    out.has_status = true;
    out.status = status;
    out
}

fn with_at_ms(msg: SeqMessage, at_ms: i64) -> SeqMessage {
    var out = msg;
    out.has_at_ms = true;
    out.at_ms = max(0, at_ms);
    out
}

fn with_frame(msg: SeqMessage, frame: const u8[:]) -> SeqMessage {
    var out = msg;
    out.has_frame = frame.len > 0;
    out.frame = buf48(frame);
    out
}

fn with_detail(msg: SeqMessage, detail: const u8[:]) -> SeqMessage {
    var out = msg;
    out.has_detail = detail.len > 0;
    out.detail = buf256(detail);
    out
}

fn message_display_label(msg: const SeqMessage&, zh: bool) -> const u8[:] {
    if zh && msg.has_label_zh { return msg.label_zh; }
    msg.label
}

enum SequenceSelection {
    None,
    Participant { id: u8[..48] },
    Message { id: u8[..48] },
}

fn sel_none() -> SequenceSelection {
    SequenceSelection.None
}

fn sel_participant(id: const u8[:]) -> SequenceSelection {
    SequenceSelection.Participant { id: buf48(id) }
}

fn sel_message(id: const u8[:]) -> SequenceSelection {
    SequenceSelection.Message { id: buf48(id) }
}

fn selection_is_some(sel: SequenceSelection) -> bool {
    match sel {
        None => false,
        _ => true,
    }
}

fn selection_eq(lhs: SequenceSelection, rhs: SequenceSelection) -> bool {
    match lhs {
        None => match rhs {
            None => true,
            _ => false,
        },
        Participant lp => match rhs {
            Participant rp => bytes_eq(lp.id, rp.id),
            _ => false,
        },
        Message lm => match rhs {
            Message rm => bytes_eq(lm.id, rm.id),
            _ => false,
        },
    }
}

fn selection_key_hash(sel: SequenceSelection) -> i64 {
    match sel {
        None => 0,
        Participant sp => kui_ui::eid_hash(str("part:", sp.id)) as i64,
        Message sm => kui_ui::eid_hash(str("msg:", sm.id)) as i64,
    }
}

enum AgentSequenceEvent {
    SelectionChanged { selection: SequenceSelection },
    ReplayStarted,
}

// --- Computed Layout Structures & Pure Layout Engine (1:1 Rust Parity) ---

struct ComputedSeqRow {
    msg_idx: i64 = 0,
    from_col: i64 = 0,
    to_col: i64 = 0,
    top_y: f32 = 0.0,
    height: f32 = 38.0,
    arrow_y: f32 = 24.5,
}

struct ComputedSeqFrame {
    label: u8[..48] = [],
    min_col: i64 = 0,
    max_col: i64 = 0,
    top_y: f32 = 0.0,
    height: f32 = 0.0,
}

struct ComputedActivationBar {
    col: i64 = 0,
    top_y: f32 = 0.0,
    bottom_y: f32 = 0.0,
    open: bool = false,
}

struct ComputedSequenceLayout {
    rows: ComputedSeqRow[..48] = [],
    frames: ComputedSeqFrame[..32] = [],
    activations: ComputedActivationBar[..48] = [],
    total_h: f32 = 96.0,
}

fn find_participant_col(participants: const SeqParticipant[:], pid: const u8[:]) -> i64 {
    if pid.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < participants.len {
        if bytes_eq(participants[idx].id, pid) {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn find_message_idx(messages: const SeqMessage[:], mid: const u8[:]) -> i64 {
    if mid.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < messages.len {
        if bytes_eq(messages[idx].id, mid) {
            return idx;
        }
        idx += 1;
    }
    -1
}

// Compute vertical row coordinates, `par`/`retry` frame boxes, and lifeline activation bars!
// Exact 1:1 port of Rust `compute_sequence_layout` (agent_sequence.rs:351-489):
//   - Defensively filters out messages referencing unknown participants
//   - Closed activation bar min height = 10.0; open activation bar min height = 14.0
//   - Merges overlapping bars with the LAST matching activation bar on the same column (`rfind`)
fn compute_sequence_layout(
    participants: const SeqParticipant[:],
    messages: const SeqMessage[:],
    visible_count: i64,
) -> ComputedSequenceLayout {
    var layout = ComputedSequenceLayout {
        rows: [],
        frames: [],
        activations: [],
        total_h: 96.0,
    };

    let take_n = min(max(0, visible_count), min(messages.len, MAX_MESSAGES));
    var valid_mi: i64[..48] = [];
    var valid_fc: i64[..48] = [];
    var valid_tc: i64[..48] = [];

    var vi: i64 = 0;
    while vi < take_n {
        let m = messages[vi];
        let fc = find_participant_col(participants, m.from);
        let tc = find_participant_col(participants, m.to);
        if fc >= 0 && tc >= 0 && valid_mi.len < MAX_MESSAGES {
            valid_mi.push(vi);
            valid_fc.push(fc);
            valid_tc.push(tc);
        }
        vi += 1;
    }

    var y: f32 = 8.0;
    var idx: i64 = 0;
    while idx < valid_mi.len {
        let first_m = messages[valid_mi[idx]];
        if first_m.has_frame && first_m.frame.len > 0 {
            let ftag = first_m.frame;
            let frame_start_y = y;
            y += FRAME_TOP_PAD;
            var min_c = min(valid_fc[idx], valid_tc[idx]);
            var max_c = max(valid_fc[idx], valid_tc[idx]);
            while idx < valid_mi.len
                && messages[valid_mi[idx]].has_frame
                && bytes_eq(messages[valid_mi[idx]].frame, ftag)
            {
                let mi = valid_mi[idx];
                let fc = valid_fc[idx];
                let tc = valid_tc[idx];
                min_c = min(min_c, min(fc, tc));
                max_c = max(max_c, max(fc, tc));
                let is_self = fc == tc;
                let rh = if is_self { SELF_ROW_H } else { MSG_ROW_H };
                let arrow_y = y + (if is_self { 16.0 } else { 24.5 });
                layout.rows.push(ComputedSeqRow {
                    msg_idx: mi,
                    from_col: fc,
                    to_col: tc,
                    top_y: y,
                    height: rh,
                    arrow_y: arrow_y,
                });
                y += rh;
                idx += 1;
            }
            y += FRAME_BOT_PAD;
            if layout.frames.len < MAX_FRAMES {
                layout.frames.push(ComputedSeqFrame {
                    label: ftag,
                    min_col: min_c,
                    max_col: max_c,
                    top_y: frame_start_y,
                    height: y - frame_start_y,
                });
            }
            y += 6.0;
        } else {
            let mi = valid_mi[idx];
            let fc = valid_fc[idx];
            let tc = valid_tc[idx];
            let is_self = fc == tc;
            let rh = if is_self { SELF_ROW_H } else { MSG_ROW_H };
            let arrow_y = y + (if is_self { 16.0 } else { 24.5 });
            layout.rows.push(ComputedSeqRow {
                msg_idx: mi,
                from_col: fc,
                to_col: tc,
                top_y: y,
                height: rh,
                arrow_y: arrow_y,
            });
            y += rh;
            idx += 1;
        }
    }

    layout.total_h = max(96.0, y + 10.0);

    // Build activation bars: each non-failed cross-column `Call` opens a bar on `to_col`
    // until a matching `Reply` arrives (`min height 10.0`), or stays open until `total_h - 6.0` (`min height 14.0`).
    var raw_bars: ComputedActivationBar[..48] = [];
    let rn = layout.rows.len;
    var ri: i64 = 0;
    while ri < rn {
        let row = layout.rows[ri];
        let msg = messages[row.msg_idx];
        let is_failed = msg.has_status && msg.status == SeqMessageStatus.Failed;
        if msg.kind == SeqMessageKind.Call && row.from_col != row.to_col && !is_failed {
            var found_reply = false;
            var reply_y: f32 = 0.0;
            var rj: i64 = 0;
            while rj < rn {
                let r2 = layout.rows[rj];
                let m2 = messages[r2.msg_idx];
                if m2.kind == SeqMessageKind.Reply
                    && m2.has_reply_to
                    && bytes_eq(m2.reply_to, msg.id)
                {
                    found_reply = true;
                    reply_y = r2.arrow_y;
                    break;
                }
                rj += 1;
            }
            if raw_bars.len < MAX_ACTIVATIONS {
                if found_reply {
                    raw_bars.push(ComputedActivationBar {
                        col: row.to_col,
                        top_y: row.arrow_y,
                        bottom_y: max(reply_y, row.arrow_y + 10.0),
                        open: false,
                    });
                } else {
                    raw_bars.push(ComputedActivationBar {
                        col: row.to_col,
                        top_y: row.arrow_y,
                        bottom_y: max(layout.total_h - 6.0, row.arrow_y + 14.0),
                        open: true,
                    });
                }
            }
        }
        ri += 1;
    }

    // Merge overlapping activation bars on the same column searching backwards (`rfind`)
    var bi: i64 = 0;
    while bi < raw_bars.len {
        let bar = raw_bars[bi];
        var merged = false;
        var k = layout.activations.len - 1;
        while k >= 0 {
            if layout.activations[k].col == bar.col && bar.top_y <= layout.activations[k].bottom_y + 2.0 {
                layout.activations[k].bottom_y = max(layout.activations[k].bottom_y, bar.bottom_y);
                if bar.open { layout.activations[k].open = true; }
                merged = true;
                break;
            }
            k -= 1;
        }
        if !merged && layout.activations.len < MAX_ACTIVATIONS {
            layout.activations.push(bar);
        }
        bi += 1;
    }

    layout
}

// --- Time & Latency Formatters (1:1 Rust Parity, incl. h:mm:ss) ---

fn format_seq_ms(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let safe = max(0, ms);
    let total_secs = safe / 1000;
    let h = total_secs / 3600;
    let m = (total_secs % 3600) / 60;
    let s = total_secs % 60;
    if h > 0 {
        out.append(str(h, ":"));
        if m < 10 { out.append(str("0", m, ":")); } else { out.append(str(m, ":")); }
        if s < 10 { out.append(str("0", s)); } else { out.append(str(s)); }
    } else {
        if s < 10 { out.append(str(m, ":0", s)); } else { out.append(str(m, ":", s)); }
    }
    out
}

fn format_latency_s(lat_ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let tenths = (max(0, lat_ms) + 50) / 100;
    out.append(str(tenths / 10, ".", tenths % 10, "s"));
    out
}

// --- Participant Color & Artwork Helpers (1:1 Rust Parity) ---

fn participant_seq_color(agent_ord: i64, part: const SeqParticipant&, p: kui::ProPalette) -> kgpui::Hsla {
    if part.has_color_hex {
        return kui_ui::rgb(part.color_hex);
    }
    match part.kind {
        Person => p.ink,
        Tool => p.muted,
        Agent => {
            let m = if agent_ord >= 0 { agent_ord % 6 } else { 0 };
            if m == 0 { return p.blue; }
            if m == 1 { return p.purple; }
            if m == 2 { return p.teal; }
            if m == 3 { return p.green; }
            if m == 4 { return p.pink; }
            p.orange
        },
    }
}

fn has_bare_app_artwork(name: const u8[:]) -> bool {
    if name.len == 0 { return false; }
    if kui::pro_app_artwork(name).len > 0 { return true; }
    let _, has_bm = kui::infer_app_brand(name);
    has_bm
}

fn render_bare_app_artwork(ui: kui_ui::Ui&, name: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    let art = kui::pro_app_artwork(name);
    if art.len > 0 {
        return kui_ui::svg_el(ui, art, side, 24.0, p.ink).flex_none();
    }
    let bm, has_bm = kui::infer_app_brand(name);
    if has_bm {
        return kui::brand_mark_el(ui, bm, side, p.ink).flex_none();
    }
    kui_ui::div(ui).flex_none()
}

fn render_seq_chip_icon(
    ui: kui_ui::Ui&,
    part: const SeqParticipant&,
    color: kgpui::Hsla,
    busy: bool,
    wall_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if part.kind == SeqParticipantKind.Tool && part.has_logo && has_bare_app_artwork(part.logo) {
        return kui_ui::div(ui)
            .size(16.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(render_bare_app_artwork(ui, part.logo, 14.0, p));
    }

    let cells = if part.kind == SeqParticipantKind.Person {
        [true, true, true, true, true, true, true, true, true]
    } else {
        kui::agent_pixel_cells(part.id)
    };

    var grid = kui_ui::div(ui)
        .size(16.0)
        .flex_none()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(1.5);
    var r: i64 = 0;
    while r < 3 {
        var row = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        var c: i64 = 0;
        while c < 3 {
            let idx = r * 3 + c;
            let on = cells[idx];
            var alpha: f32 = if on { 1.0 } else { 0.0 };
            if busy && !reduced && part.kind == SeqParticipantKind.Agent {
                let ph = ((wall_ms + kui::AGENT_WAVE_MS[idx]) / 1200.0) * TAU;
                let wave = 0.55 + 0.45 * (cos(ph as f64) as f32);
                alpha = if on { wave } else { 0.16 * wave };
            }
            row = row.child(kui_ui::div(ui).size(3.0).flex_none().rounded(0.8).bg(color.opacity(alpha)));
            c += 1;
        }
        grid = grid.child(row);
        r += 1;
    }
    grid
}

// --- Default Checkout Crash Dataset (1:1 with agent_sequence.rs:572-652) ---

fn default_seq_participants() -> SeqParticipant[..24] {
    var out: SeqParticipant[..24] = [];
    out.push(
        person("you", "You")
            .with_name_zh("您")
            .with_description("Prompt author & final reviewer")
            .with_description_zh("发起修复请求并进行最终确认"),
    );
    out.push(
        agent("lead", "Lead")
            .with_name_zh("主控")
            .with_model("Claude Opus")
            .with_description("Coordinates root-cause lookup, patch, and preview")
            .with_description_zh("统筹根因排查、分支补丁与预览部署"),
    );
    out.push(
        agent("research", "Researcher")
            .with_name_zh("检索")
            .with_model("Claude Sonnet")
            .with_description("Searches repository symbols and stack traces")
            .with_description_zh("检索代码符号引用与崩溃调用栈"),
    );
    out.push(
        agent("coder", "Coder")
            .with_name_zh("编码")
            .with_model("GPT-6 Sol")
            .with_description("Applies empty-cart guard and triggers preview deploys")
            .with_description_zh("编写空购物车守卫代码并触发预览部署"),
    );
    out.push(
        tool("github", "GitHub", "github")
            .with_description("Code search & pull request API")
            .with_description_zh("代码检索与合并请求接口"),
    );
    out.push(
        tool("vercel", "Vercel", "vercel")
            .with_description("Ephemeral branch preview builder")
            .with_description_zh("分支预览环境自动构建服务"),
    );
    out
}

fn default_seq_messages() -> SeqMessage[..48] {
    var out: SeqMessage[..48] = [];
    out.push(
        call("m1", "you", "lead", "Fix the checkout crash")
            .with_label_zh("修复结算页崩溃")
            .with_at_ms(0)
            .with_detail("POST /runs\n{\"issue\": \"TypeError: null.subtotal on /checkout\"}"),
    );
    out.push(
        call("m2", "lead", "lead", "Plan: find, patch, preview")
            .with_label_zh("规划：定位、修补、预览")
            .with_at_ms(2000)
            .with_detail("1. Locate unguarded cart subtotal\n2. Patch & test on branch\n3. Deploy preview"),
    );
    out.push(
        call("m3", "lead", "research", "Find the cause")
            .with_label_zh("定位崩溃根因")
            .with_at_ms(3000)
            .with_frame("par")
            .with_detail("delegated_task(target=\"checkout/cart.ts\")"),
    );
    out.push(
        call("m4", "lead", "coder", "Prepare hotfix branch")
            .with_label_zh("准备热修复分支")
            .with_at_ms(3400)
            .with_frame("par")
            .with_detail("git checkout -b fix/empty-cart-crash"),
    );
    out.push(
        call("m5", "research", "github", "search_code(\"emptyCart\")")
            .with_at_ms(5000)
            .with_frame("par")
            .with_detail("GET /search/code?q=emptyCart+repo:acme/storefront"),
    );
    out.push(
        reply("m6", "github", "research", "m5", "3 matches in cart.ts")
            .with_label_zh("cart.ts 中匹配 3 处")
            .with_at_ms(6400)
            .with_frame("par")
            .with_detail("src/checkout/cart.ts:42, :142, :209"),
    );
    out.push(
        reply("m7", "research", "lead", "m3", "Null total at cart.ts:142")
            .with_label_zh("cart.ts:142 存在空指针")
            .with_at_ms(9600)
            .with_detail("cart.items.reduce(...) called when cart === null"),
    );
    out.push(
        call("m8", "coder", "vercel", "deploy_preview(\"fix/cart\")")
            .with_status(SeqMessageStatus.Failed)
            .with_at_ms(13000)
            .with_frame("retry")
            .with_detail("Error 422: Missing STRIPE_WEBHOOK_SECRET in preview target"),
    );
    out.push(
        call("m9", "coder", "vercel", "deploy_preview(\"fix/cart\", --env)")
            .with_at_ms(16000)
            .with_frame("retry")
            .with_detail("POST /v13/deployments (with preview secret bindings)"),
    );
    out
}

// --- AgentSequence Component State, Builders & Programmatic Mutators ---

struct AgentSequence {
    id_buf: u8[..48] = [],
    has_title: bool = true,
    title_buf: u8[..96] = [],
    participants: SeqParticipant[..24] = [],
    messages: SeqMessage[..48] = [],
    running: bool = true,
    show_times: bool = true,
    replay_mode: bool = false,
    selection: SequenceSelection = SequenceSelection.None,
    last_selection: SequenceSelection = SequenceSelection.None,
    has_hovered_msg: bool = false,
    hovered_msg_id: u8[..48] = [],
    has_hovered_part: bool = false,
    hovered_part_id: u8[..48] = [],
    has_focused_msg: bool = false,
    focused_msg_idx: i64 = 0,
    started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    measured_w: f32 = 726.0,
    event_log: AgentSequenceEvent[..16] = [],
}

fn new(id: const u8[:]) -> AgentSequence {
    let safe_id: const u8[:] = if id.len > 0 { id } else { "agent-sequence" };
    AgentSequence {
        id_buf: buf48(safe_id),
        has_title: true,
        title_buf: buf96("Fix the checkout crash"),
        participants: default_seq_participants(),
        messages: default_seq_messages(),
        running: true,
        show_times: true,
        replay_mode: false,
        selection: SequenceSelection.None,
        last_selection: SequenceSelection.None,
        has_hovered_msg: false,
        hovered_msg_id: [],
        has_hovered_part: false,
        hovered_part_id: [],
        has_focused_msg: false,
        focused_msg_idx: 0,
        started_at: kui_ui::now_secs(),
        loading: false,
        empty: false,
        measured_w: 726.0,
        event_log: [],
    }
}

fn id_str(asq: const AgentSequence&) -> const u8[:] {
    if asq.id_buf.len > 0 { return asq.id_buf; }
    "agent-sequence"
}

fn with_title(asq: AgentSequence, title: const u8[:]) -> AgentSequence {
    var out = asq;
    out.has_title = title.len > 0;
    out.title_buf = buf96(title);
    out
}

fn with_participants(asq: AgentSequence, participants: const SeqParticipant[:]) -> AgentSequence {
    var out = asq;
    out.participants.resize(0);
    var idx: i64 = 0;
    while idx < participants.len && out.participants.len < MAX_PARTICIPANTS {
        out.participants.push(participants[idx]);
        idx += 1;
    }
    out
}

fn with_messages(asq: AgentSequence, messages: const SeqMessage[:]) -> AgentSequence {
    var out = asq;
    out.messages.resize(0);
    var idx: i64 = 0;
    while idx < messages.len && out.messages.len < MAX_MESSAGES {
        out.messages.push(messages[idx]);
        idx += 1;
    }
    out
}

fn with_running(asq: AgentSequence, running: bool) -> AgentSequence {
    var out = asq;
    out.running = running;
    out
}

fn with_times(asq: AgentSequence, show_times: bool) -> AgentSequence {
    var out = asq;
    out.show_times = show_times;
    out
}

fn with_loading(asq: AgentSequence, loading: bool) -> AgentSequence {
    var out = asq;
    out.loading = loading;
    out
}

fn with_empty(asq: AgentSequence, empty: bool) -> AgentSequence {
    var out = asq;
    out.empty = empty;
    out
}

fn push_event(asq: AgentSequence&, ev: AgentSequenceEvent) {
    if asq.event_log.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < asq.event_log.len {
            asq.event_log[idx - 1] = asq.event_log[idx];
            idx += 1;
        }
        asq.event_log.resize(MAX_EVENTS - 1);
    }
    asq.event_log.push(ev);
}

fn clear_events(asq: AgentSequence&) {
    asq.event_log.resize(0);
}

fn set_selection(asq: AgentSequence&, next: SequenceSelection) {
    if !selection_eq(asq.selection, next) {
        asq.selection = next;
        if selection_is_some(next) {
            asq.last_selection = next;
        }
        push_event(asq, AgentSequenceEvent.SelectionChanged { selection: next });
    }
}

fn replay(asq: AgentSequence&) {
    asq.replay_mode = true;
    asq.selection = SequenceSelection.None;
    asq.started_at = kui_ui::now_secs();
    push_event(asq, AgentSequenceEvent.ReplayStarted);
}

fn set_loading(asq: AgentSequence&, loading: bool) {
    asq.loading = loading;
}

fn is_loading(asq: const AgentSequence&) -> bool {
    asq.loading
}

fn set_empty(asq: AgentSequence&, empty: bool) {
    asq.empty = empty;
}

fn is_empty(asq: const AgentSequence&) -> bool {
    asq.empty
}

// --- Shared Visual Tokens & Tactile Controls ---

fn shadow_xs_token(dark: bool) -> kgpui::BoxShadow {
    kgpui::BoxShadow {
        offset: kgpui::Point { x: 0.0, y: 1.0 },
        blur_radius: 2.0,
        spread_radius: 0.0,
        ink: kgpui::gray(0),
        opacity: if dark { 0.24 } else { 0.05 },
        inset: false,
    }
}

fn dl_fill_rounded_rect(
    dl: kui_ui::DrawList&,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    col: kgpui::Hsla,
) {
    if w <= 0.0 || h <= 0.0 || col.a <= 0.001 { return; }
    var pb = kui_ui::PathBuilder { .. };
    pb.add_rounded_rect(x, y, w, h, radius, radius);
    pb.fill_into(dl, col);
}

fn dl_stroke_rounded_rect(
    dl: kui_ui::DrawList&,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    col: kgpui::Hsla,
    sw: f32,
) {
    if w <= 0.0 || h <= 0.0 || col.a <= 0.001 { return; }
    var pb = kui_ui::PathBuilder { .. };
    pb.add_rounded_rect(x, y, w, h, radius, radius);
    pb.stroke_into(dl, sw, col, true);
}

fn build_seq_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    ico: kui::ProIcon,
    size_px: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, ico, max(12.0, size_px * 0.54), fg_c)),
        )
}

fn build_tactile_chip(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    hovered: bool,
    pressed: bool,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), hovered);
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), pressed);
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.55));
    let bdr_c = if selected {
        rest_border
    } else {
        kui::pro_mix_color(rest_border, hover_border, hov)
    };
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .min_w_0()
        .overflow_hidden()
        .rounded(radius)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .flex_shrink(1.0)
                .min_w_0()
                .overflow_hidden()
                .flex_row()
                .items_center()
                .child(content),
        )
}

// --- Pre-Render Interaction & Keyboard Handler (Zero 1-Frame Lag) ---

fn is_sequence_descendant_focused(
    asq: const AgentSequence&,
    ui: const kui_ui::Ui&,
    base: u64,
) -> bool {
    let feid = ui.focused_eid;
    if feid == 0 { return false; }
    if feid == base
        || feid == card_eid(base)
        || feid == body_eid(base)
        || feid == replay_btn_eid(base)
        || feid == pcard_close_eid(base)
        || feid == mcard_close_eid(base)
        || feid == part_dialog_eid(base)
        || feid == msg_dialog_eid(base)
    {
        return true;
    }
    var pi: i64 = 0;
    while pi < asq.participants.len {
        if feid == head_eid(base, asq.participants[pi].id) { return true; }
        pi += 1;
    }
    var mi: i64 = 0;
    while mi < asq.messages.len {
        let mid = asq.messages[mi].id;
        if feid == msg_row_eid(base, mid) || feid == msg_tag_eid(base, mid) { return true; }
        mi += 1;
    }
    false
}

fn handle_interactions(asq: AgentSequence&, ui: kui_ui::Ui&, base: u64) {
    // 1. Replay icon button click (also works during empty/loading if visible)
    if ui.was_clicked(replay_btn_eid(base)) {
        asq.replay();
        return;
    }

    if asq.loading || asq.empty || asq.participants.len == 0 {
        asq.has_hovered_msg = false;
        asq.has_hovered_part = false;
        return;
    }

    // 2. Popover close buttons
    if ui.was_clicked(pcard_close_eid(base)) || ui.was_clicked(mcard_close_eid(base)) {
        asq.set_selection(sel_none());
    }

    // 3. Participant header chip clicks
    var pi: i64 = 0;
    while pi < asq.participants.len {
        let pid = asq.participants[pi].id;
        if ui.was_clicked(head_eid(base, pid)) {
            let target = sel_participant(pid);
            let next = if selection_eq(asq.selection, target) { sel_none() } else { target };
            asq.set_selection(next);
            break;
        }
        pi += 1;
    }

    // 4. Message row OR tag pill clicks (entire message row is interactive!)
    var mi: i64 = 0;
    while mi < asq.messages.len {
        let mid = asq.messages[mi].id;
        if ui.was_clicked(msg_row_eid(base, mid)) || ui.was_clicked(msg_tag_eid(base, mid)) {
            asq.has_focused_msg = true;
            asq.focused_msg_idx = mi;
            let target = sel_message(mid);
            let next = if selection_eq(asq.selection, target) { sel_none() } else { target };
            asq.set_selection(next);
            break;
        }
        mi += 1;
    }

    // 5. Full native keyboard navigation (`Up`/`Down`/`Home`/`End`/`Return`/`Space`/`Escape`)
    let key_down = ui.key_pressed_named("Down")
        || ui.key_pressed_named("ArrowDown")
        || ui.key_pressed_named("down")
        || ui.key_pressed_named("arrowdown");
    let key_up = ui.key_pressed_named("Up")
        || ui.key_pressed_named("ArrowUp")
        || ui.key_pressed_named("up")
        || ui.key_pressed_named("arrowup");
    let key_home = ui.key_pressed_named("Home") || ui.key_pressed_named("home");
    let key_end = ui.key_pressed_named("End") || ui.key_pressed_named("end");
    let key_activate = ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("enter")
        || ui.key_pressed_named("Space")
        || ui.key_pressed_named(" ")
        || ui.key_pressed_named("space");
    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");

    let body_focused = ui.is_focused(body_eid(base));
    let seq_focused = body_focused || is_sequence_descendant_focused(asq, ui, base);

    if key_escape && selection_is_some(asq.selection) {
        asq.set_selection(sel_none());
    } else if asq.messages.len > 0 && seq_focused {
        let max_i = asq.messages.len - 1;
        let cur = if asq.has_focused_msg { clamp(asq.focused_msg_idx, 0, max_i) } else { 0 };
        if key_down {
            let next_i = min(cur + 1, max_i);
            asq.has_focused_msg = true;
            asq.focused_msg_idx = next_i;
            let mid = asq.messages[next_i].id;
            asq.set_selection(sel_message(mid));
        } else if key_up {
            let next_i = max(0, cur - 1);
            asq.has_focused_msg = true;
            asq.focused_msg_idx = next_i;
            let mid = asq.messages[next_i].id;
            asq.set_selection(sel_message(mid));
        } else if key_home {
            asq.has_focused_msg = true;
            asq.focused_msg_idx = 0;
            let mid = asq.messages[0].id;
            asq.set_selection(sel_message(mid));
        } else if key_end {
            asq.has_focused_msg = true;
            asq.focused_msg_idx = max_i;
            let mid = asq.messages[max_i].id;
            asq.set_selection(sel_message(mid));
        } else if key_activate && body_focused {
            let mid = asq.messages[cur].id;
            let target = sel_message(mid);
            let next = if selection_eq(asq.selection, target) { sel_none() } else { target };
            asq.set_selection(next);
        }
    }

    // 6. Live hover detection across participant chips and full message rows/pills
    asq.has_hovered_part = false;
    asq.hovered_part_id.resize(0);
    var hp: i64 = 0;
    while hp < asq.participants.len {
        let pid = asq.participants[hp].id;
        if ui.is_hovered(head_eid(base, pid)) {
            asq.has_hovered_part = true;
            asq.hovered_part_id = pid;
            break;
        }
        hp += 1;
    }

    asq.has_hovered_msg = false;
    asq.hovered_msg_id.resize(0);
    var hm: i64 = 0;
    while hm < asq.messages.len {
        let mid = asq.messages[hm].id;
        if ui.is_hovered(msg_row_eid(base, mid)) || ui.is_hovered(msg_tag_eid(base, mid)) {
            asq.has_hovered_msg = true;
            asq.hovered_msg_id = mid;
            break;
        }
        hm += 1;
    }
}

// --- Modular Loop-Bearing Helpers (libtcc -O2 Safe) ---

fn compute_col_colors(
    participants: const SeqParticipant[:],
    p: kui::ProPalette,
) -> kgpui::Hsla[..24] {
    var out: kgpui::Hsla[..24] = [];
    var agent_ord: i64 = 0;
    var idx: i64 = 0;
    while idx < participants.len && out.len < MAX_PARTICIPANTS {
        let pt = participants[idx];
        out.push(participant_seq_color(agent_ord, pt, p));
        if pt.kind == SeqParticipantKind.Agent {
            agent_ord += 1;
        }
        idx += 1;
    }
    out
}

fn count_working_cols(
    n_cols: i64,
    activations: const ComputedActivationBar[:],
    running: bool,
) -> i64 {
    if !running { return 0; }
    var working: i64 = 0;
    var c: i64 = 0;
    while c < n_cols {
        var open_here = false;
        var a: i64 = 0;
        while a < activations.len {
            if activations[a].col == c && activations[a].open {
                open_here = true;
                break;
            }
            a += 1;
        }
        if open_here { working += 1; }
        c += 1;
    }
    working
}

fn col_has_open_activation(col: i64, activations: const ComputedActivationBar[:]) -> bool {
    var a: i64 = 0;
    while a < activations.len {
        if activations[a].col == col && activations[a].open { return true; }
        a += 1;
    }
    false
}

fn compute_header_metrics(messages: const SeqMessage[:], visible_msgs: i64) -> i64, i64 {
    let take_n = min(max(0, visible_msgs), messages.len);
    var failed_cnt: i64 = 0;
    var max_at_ms: i64 = 0;
    var idx: i64 = 0;
    while idx < take_n {
        let m = messages[idx];
        if m.has_status && m.status == SeqMessageStatus.Failed {
            failed_cnt += 1;
        }
        if m.has_at_ms && m.at_ms > max_at_ms {
            max_at_ms = m.at_ms;
        }
        idx += 1;
    }
    return failed_cnt, max_at_ms;
}

struct SpotlightSets {
    active: bool = false,
    lit_parts: bool[24] = [false; 24],
    lit_msgs: bool[48] = [false; 48],
}

fn mark_part_lit(
    sets: SpotlightSets&,
    participants: const SeqParticipant[:],
    pid: const u8[:],
) {
    let c = find_participant_col(participants, pid);
    if c >= 0 && c < MAX_PARTICIPANTS {
        sets.lit_parts[c] = true;
    }
}

fn mark_msg_lit(
    sets: SpotlightSets&,
    messages: const SeqMessage[:],
    mid: const u8[:],
) {
    let idx = find_message_idx(messages, mid);
    if idx >= 0 && idx < MAX_MESSAGES {
        sets.lit_msgs[idx] = true;
    }
}

// Compute connected call/reply/retry spotlight sets (1:1 with agent_sequence.rs:1058-1111).
// Spotlighting a `Reply` also highlights the replied-to call AND that call's `from`/`to` participants!
fn compute_spotlight(
    asq: const AgentSequence&,
    visible_msgs: i64,
) -> SpotlightSets {
    var sets = SpotlightSets { .. };

    var has_fmsg = false;
    var fmsg_buf: u8[..48] = [];
    if asq.has_hovered_msg {
        has_fmsg = true;
        fmsg_buf = asq.hovered_msg_id;
    } else {
        match asq.selection {
            Message sm => {
                has_fmsg = true;
                fmsg_buf = sm.id;
            },
            _ => {},
        }
    }

    var has_fpart = false;
    var fpart_buf: u8[..48] = [];
    if asq.has_hovered_part {
        has_fpart = true;
        fpart_buf = asq.hovered_part_id;
    } else {
        match asq.selection {
            Participant sp => {
                has_fpart = true;
                fpart_buf = sp.id;
            },
            _ => {},
        }
    }

    if has_fmsg {
        sets.active = true;
        mark_msg_lit(sets, asq.messages, fmsg_buf);
        let fm_idx = find_message_idx(asq.messages, fmsg_buf);
        if fm_idx >= 0 {
            let fm = asq.messages[fm_idx];
            mark_part_lit(sets, asq.participants, fm.from);
            mark_part_lit(sets, asq.participants, fm.to);
            if fm.has_reply_to {
                mark_msg_lit(sets, asq.messages, fm.reply_to);
                let cm_idx = find_message_idx(asq.messages, fm.reply_to);
                if cm_idx >= 0 {
                    let cm = asq.messages[cm_idx];
                    mark_part_lit(sets, asq.participants, cm.from);
                    mark_part_lit(sets, asq.participants, cm.to);
                }
            }
            let fm_is_retry = fm.has_frame && bytes_eq_ci(fm.frame, "retry");
            var idx: i64 = 0;
            while idx < asq.messages.len {
                let m = asq.messages[idx];
                if m.has_reply_to && bytes_eq(m.reply_to, fmsg_buf) {
                    sets.lit_msgs[idx] = true;
                }
                if fm_is_retry && m.has_frame && bytes_eq_ci(m.frame, fm.frame) {
                    sets.lit_msgs[idx] = true;
                }
                idx += 1;
            }
        }
    } else if has_fpart {
        sets.active = true;
        mark_part_lit(sets, asq.participants, fpart_buf);
        let take_n = min(max(0, visible_msgs), asq.messages.len);
        var idx: i64 = 0;
        while idx < take_n {
            let m = asq.messages[idx];
            if bytes_eq(m.from, fpart_buf) || bytes_eq(m.to, fpart_buf) {
                sets.lit_msgs[idx] = true;
                mark_part_lit(sets, asq.participants, m.from);
                mark_part_lit(sets, asq.participants, m.to);
            }
            idx += 1;
        }
    }

    sets
}

fn compute_head_opacities(
    ui: kui_ui::Ui&,
    base: u64,
    participants: const SeqParticipant[:],
    spot: const SpotlightSets&,
) -> f32[..24] {
    var out: f32[..24] = [];
    var idx: i64 = 0;
    while idx < participants.len && out.len < MAX_PARTICIPANTS {
        let target_op: f32 = if spot.active {
            if spot.lit_parts[idx] { 1.0 } else { 0.42 }
        } else {
            1.0
        };
        let hop = kui::pro_spring_f32(ui, head_op_eid(base, participants[idx].id), target_op, 0.22);
        out.push(hop);
        idx += 1;
    }
    out
}

fn compute_row_opacities(
    ui: kui_ui::Ui&,
    base: u64,
    messages: const SeqMessage[:],
    rows: const ComputedSeqRow[:],
    spot: const SpotlightSets&,
) -> f32[..48] {
    var out: f32[..48] = [];
    var idx: i64 = 0;
    while idx < rows.len && out.len < MAX_MESSAGES {
        let mi = rows[idx].msg_idx;
        let target_op: f32 = if spot.active {
            if mi >= 0 && mi < MAX_MESSAGES && spot.lit_msgs[mi] { 1.0 } else { 0.28 }
        } else {
            1.0
        };
        let mop = kui::pro_spring_f32(ui, msg_op_eid(base, messages[mi].id), target_op, 0.22);
        out.push(mop);
        idx += 1;
    }
    out
}

fn is_call_answered(messages: const SeqMessage[:], visible_msgs: i64, call_id: const u8[:]) -> bool {
    let take_n = min(max(0, visible_msgs), messages.len);
    var idx: i64 = 0;
    while idx < take_n {
        let m = messages[idx];
        if m.kind == SeqMessageKind.Reply
            && !m.has_status
            && m.has_reply_to
            && bytes_eq(m.reply_to, call_id)
        {
            return true;
        }
        idx += 1;
    }
    false
}

// --- Header, Loading Skeleton & Empty State Builders ---

fn build_header(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    working_cols: i64,
    failed_cnt: i64,
    row_count: i64,
    max_at_ms: i64,
    zh: bool,
    blue_fg: kgpui::Hsla,
    red_c: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let msg_sfx: const u8[:] = if zh {
        " 条消息"
    } else if row_count == 1 {
        " message"
    } else {
        " messages"
    };

    let shown_cnt, cnt_dy = kui::pro_rolling_value(ui, msg_cnt_eid(base), row_count);
    let cnt_int: i64 = max(0, floor(shown_cnt + 0.5) as i64);

    var right_bar = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(10.0);

    if working_cols > 0 {
        let w_txt = if zh { str(working_cols, " 个执行中") } else { str(working_cols, " working") };
        right_bar = right_bar.child(
            kui_ui::text_el(ui, w_txt)
                .text_size(12.0)
                .text_color(blue_fg)
                .whitespace_nowrap(),
        );
    }
    if failed_cnt > 0 {
        let f_txt = if zh { str(failed_cnt, " 次失败") } else { str(failed_cnt, " failed") };
        right_bar = right_bar.child(
            kui_ui::text_el(ui, f_txt)
                .text_size(12.0)
                .text_color(red_c)
                .whitespace_nowrap(),
        );
    }

    right_bar = right_bar
        .child(
            kui_ui::text_el(ui, str(cnt_int, msg_sfx))
                .relative()
                .top(cnt_dy)
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, format_seq_ms(max_at_ms))
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        )
        .child(build_seq_icon_btn(
            ui,
            replay_btn_eid(base),
            kui::tr(ui, "Replay sequence diagram", "重放序列图"),
            kui::ProIcon.Refresh,
            22.0,
            p,
            rm,
        ));

    kui_ui::div(ui)
        .w_full()
        .mb(14.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, title_str)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(right_bar)
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    header: kui_ui::El,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    elapsed_s: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let phase: f32 = if rm {
        0.5
    } else {
        let raw = elapsed_s * 0.9;
        raw - floor(raw)
    };

    let widths: f32[5] = [72.0, 78.0, 92.0, 76.0, 80.0];
    var skel_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(6.0);
    var idx: i64 = 0;
    while idx < 5 {
        let fi = idx as f32;
        let bar = kui::pro_skeleton_bar_shimmer(ui, widths[idx], 26.0, 7.0, phase + fi * 0.1)
            .flex_shrink(1.0)
            .min_w_0();
        skel_row = skel_row.child(bar);
        idx += 1;
    }

    let body_skel = kui::pro_skeleton_bar_shimmer(ui, 700.0, 180.0, 8.0, phase + 0.15)
        .w_full()
        .max_w(700.0);

    let card = kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .w_full()
        .max_w(760.0)
        .min_w_0()
        .p(16.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .when(!p.dark) { it.shadow_sm() }
        .flex_col()
        .gap(12.0)
        .child(header)
        .child(skel_row)
        .child(body_skel);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    header: kui_ui::El,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_box = kui::pro_empty_state(
        ui,
        kui::ProIcon.Thread,
        kui::tr(ui, "No sequence messages", "暂无交互消息"),
        kui::tr(
            ui,
            "Calls, replies, and parallel frames between agents and tools appear here.",
            "人类用户、智能体与外部工具之间的调用、返回及并行片段将在此绘制。",
        ),
    )
    .id_u64(empty_eid(base));

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(760.0)
        .min_w_0()
        .p(16.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .when(!p.dark) { it.shadow_sm() }
        .flex_col()
        .child(header)
        .child(empty_box);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Participant Header Row Builder (`ui-asqc__heads`) ---

fn build_heads_row(
    ui: kui_ui::Ui&,
    base: u64,
    participants: const SeqParticipant[:],
    col_colors: const kgpui::Hsla[:],
    head_opacities: const f32[:],
    activations: const ComputedActivationBar[:],
    selection: SequenceSelection,
    running: bool,
    gutter: f32,
    col_w: f32,
    wall_ms: f32,
    zh: bool,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var heads = kui_ui::div(ui)
        .w_full()
        .pl(gutter)
        .h(28.0)
        .mb(8.0)
        .flex_row()
        .items_center();

    let max_chip_w = max(36.0, col_w - 2.0);
    var c_idx: i64 = 0;
    while c_idx < participants.len {
        let pt = participants[c_idx];
        let heid = head_eid(base, pt.id);
        let is_busy = running && col_has_open_activation(c_idx, activations);
        let is_selected = selection_eq(selection, sel_participant(pt.id));
        let hop: f32 = if c_idx < head_opacities.len { head_opacities[c_idx] } else { 1.0 };
        let pcol = if c_idx < col_colors.len { col_colors[c_idx] } else { p.muted };
        let pname = participant_display_name(pt, zh);
        let icon_el = render_seq_chip_icon(ui, pt, pcol, is_busy, wall_ms, rm, p);

        let chip_inner = kui_ui::div(ui)
            .h(28.0)
            .pl(6.0)
            .pr(9.0)
            .flex_shrink(1.0)
            .min_w_0()
            .overflow_hidden()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(icon_el)
            .child(
                kui_ui::text_el(ui, pname)
                    .flex_shrink(1.0)
                    .min_w_0()
                    .truncate()
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.ink),
            );

        let chip = build_tactile_chip(
            ui,
            heid,
            pname,
            7.0,
            card_bg,
            p.hover,
            if is_selected { p.focus } else { p.line_strong },
            p.line_strong,
            ui.is_hovered(heid),
            ui.control_pressed(heid),
            is_selected,
            chip_inner,
            p,
            rm,
        )
        .h(28.0)
        .max_w(max_chip_w)
        .opacity(hop)
        .when(!p.dark) { it.shadow(shadow_xs_token(false)) };

        heads = heads.child(
            kui_ui::div(ui)
                .w(col_w)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(chip),
        );
        c_idx += 1;
    }

    heads
}

// --- Vector Diagram Canvas Builder (Frames, Lifelines, Activation Bars, Arrows, Tip Light, Ripples) ---

fn build_sequence_canvas(
    ui: kui_ui::Ui&,
    body_w: f32,
    diag_h: f32,
    gutter: f32,
    n_cols: i64,
    messages: const SeqMessage[:],
    rows: const ComputedSeqRow[:],
    frames: const ComputedSeqFrame[:],
    activations: const ComputedActivationBar[:],
    col_colors: const kgpui::Hsla[:],
    row_opacities: const f32[:],
    latest_draw_progress: f32,
    running: bool,
    sweep_phase: f32,
    reduced: bool,
    card_bg: kgpui::Hsla,
    frame_border_c: kgpui::Hsla,
    life_c: kgpui::Hsla,
    red_c: kgpui::Hsla,
    amber_c: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let plot_w = max(20.0, body_w - gutter);
    if n_cols <= 0 || diag_h <= 4.0 {
        return kui_ui::canvas_el(ui, body_w, diag_h, dl.vertices).absolute().top(0.0).left(0.0);
    }
    let col_w = plot_w / n_cols;

    // 1) Combined fragment frames (`par`, `retry`) with rounded 8px corners
    var fi: i64 = 0;
    while fi < frames.len {
        let fr = frames[fi];
        let fx0 = max(gutter + 2.0, gutter + (fr.min_col + 0.5) * col_w - col_w * 0.36);
        let fx1 = min(gutter + plot_w - 2.0, gutter + (fr.max_col + 0.5) * col_w + col_w * 0.36);
        let fw = max(24.0, fx1 - fx0);
        dl_fill_rounded_rect(dl, fx0, fr.top_y, fw, fr.height, 8.0, card_bg);
        dl_stroke_rounded_rect(dl, fx0, fr.top_y, fw, fr.height, 8.0, frame_border_c, 1.0);
        fi += 1;
    }

    // 2) Vertical dashed lifelines
    let nd = max(1, ceil(diag_h / 7.0) as i64);
    var c: i64 = 0;
    while c < n_cols {
        let lx = gutter + (c + 0.5) * col_w;
        var d: i64 = 0;
        while d < nd {
            let y0 = (d as f32) * 7.0;
            let y1 = min(diag_h, y0 + 3.0);
            if y1 > y0 {
                var dash_pb = kui_ui::PathBuilder { .. };
                dash_pb.move_to(kui_ui::point(lx, y0));
                dash_pb.line_to(kui_ui::point(lx, y1));
                dash_pb.stroke_into(dl, 1.0, life_c, true);
            }
            d += 1;
        }
        c += 1;
    }

    // 3) Lifeline activation bars (6px wide, 3px radius) + vertical shimmer sweep (2px radius)
    var ai: i64 = 0;
    while ai < activations.len {
        let act = activations[ai];
        if act.col >= 0 && act.col < col_colors.len {
            let cx_bar = gutter + (act.col + 0.5) * col_w;
            let c_col = col_colors[act.col];
            let bar_h = max(8.0, act.bottom_y - act.top_y);
            dl_fill_rounded_rect(
                dl,
                cx_bar - 3.0,
                act.top_y,
                6.0,
                bar_h,
                3.0,
                kui::pro_mix_color(card_bg, c_col, 0.16),
            );
            dl_stroke_rounded_rect(
                dl,
                cx_bar - 3.0,
                act.top_y,
                6.0,
                bar_h,
                3.0,
                c_col.opacity(0.55),
                1.0,
            );
            if act.open && running && !reduced {
                let glint_y = act.top_y + sweep_phase * max(0.0, bar_h - 14.0);
                let glint_h = min(14.0, bar_h);
                dl_fill_rounded_rect(
                    dl,
                    cx_bar - 2.0,
                    glint_y,
                    4.0,
                    glint_h,
                    2.0,
                    c_col.opacity(0.45),
                );
            }
        }
        ai += 1;
    }

    // 4) Message arrows, self-call loops, animated tip lights, arrowheads / failed X, and landing ripples
    let n_rows = rows.len;
    var r_pos: i64 = 0;
    while r_pos < n_rows {
        let row = rows[r_pos];
        let msg = messages[row.msg_idx];
        let is_last_row = (r_pos + 1) == n_rows;
        let draw_prog: f32 = if is_last_row { kui::pro_ease(latest_draw_progress) } else { 1.0 };
        let dim_mul: f32 = if r_pos < row_opacities.len { row_opacities[r_pos] } else { 1.0 };

        let base_col = if msg.has_status && msg.status == SeqMessageStatus.Failed {
            red_c
        } else if msg.has_status && msg.status == SeqMessageStatus.Waiting {
            amber_c
        } else if row.from_col >= 0 && row.from_col < col_colors.len {
            col_colors[row.from_col]
        } else {
            life_c
        };

        if row.from_col == row.to_col {
            // Self-call loop (`from == to`) — flips LEFT on last column!
            let lx = gutter + (row.from_col + 0.5) * col_w;
            let dir_sign: f32 = if (row.from_col + 1 == n_cols) && n_cols > 1 { -1.0 } else { 1.0 };
            let x_start = lx + dir_sign * 3.5;
            let x_loop = lx + dir_sign * 19.0;
            let y_top = row.arrow_y;
            let y_bot = y_top + 15.0;

            var loop_pb = kui_ui::PathBuilder { .. };
            loop_pb.move_to(kui_ui::point(x_start, y_top));
            loop_pb.line_to(kui_ui::point(x_loop, y_top));
            loop_pb.line_to(kui_ui::point(x_loop, y_bot));
            loop_pb.line_to(kui_ui::point(x_start, y_bot));
            loop_pb.stroke_into(dl, 1.25, base_col.opacity(0.80 * dim_mul), true);

            var head_pb = kui_ui::PathBuilder { .. };
            head_pb.move_to(kui_ui::point(x_start, y_bot));
            head_pb.line_to(kui_ui::point(x_start + dir_sign * 5.0, y_bot - 3.0));
            head_pb.line_to(kui_ui::point(x_start + dir_sign * 5.0, y_bot + 3.0));
            head_pb.close();
            head_pb.fill_into(dl, base_col.opacity(0.85 * dim_mul));
        } else {
            let x_from_raw = gutter + (row.from_col + 0.5) * col_w;
            let x_to_raw = gutter + (row.to_col + 0.5) * col_w;
            let dir: f32 = if x_to_raw >= x_from_raw { 1.0 } else { -1.0 };
            let x0 = x_from_raw + dir * 4.0;
            let is_failed = msg.has_status && msg.status == SeqMessageStatus.Failed;
            let x1_target = x_to_raw - dir * (if is_failed { 11.0 } else { 4.5 });
            let x_cur = x0 + (x1_target - x0) * draw_prog;
            let ay = row.arrow_y;

            // Directional gradient-faded arrow shaft (faint at origin -> full at destination)
            var seg_i: i64 = 0;
            while seg_i < 18 {
                if !(msg.kind == SeqMessageKind.Reply && (seg_i % 2) == 1) {
                    let u0 = (seg_i as f32) / 18.0;
                    let u1 = ((seg_i + 1) as f32) / 18.0;
                    let sx0 = x0 + (x_cur - x0) * u0;
                    let sx1 = x0 + (x_cur - x0) * u1;
                    let grad_alpha = (0.20 + 0.72 * u1) * dim_mul;
                    var seg_pb = kui_ui::PathBuilder { .. };
                    seg_pb.move_to(kui_ui::point(sx0, ay));
                    seg_pb.line_to(kui_ui::point(sx1, ay));
                    seg_pb.stroke_into(dl, 1.3, base_col.opacity(grad_alpha), true);
                }
                seg_i += 1;
            }

            // Animated glowing rounded tip light (2px radius) while drawing across
            if is_last_row && latest_draw_progress < 0.98 && !reduced {
                let tip_w = min(24.0, abs(x_cur - x0));
                let tx_left = if dir > 0.0 { x_cur - tip_w } else { x_cur };
                dl_fill_rounded_rect(
                    dl,
                    tx_left,
                    ay - 2.0,
                    max(2.0, tip_w),
                    4.0,
                    2.0,
                    base_col.opacity(0.55),
                );
            }

            // Arrowhead or Failed `×` cross once tip reaches target
            if draw_prog >= 0.85 {
                if is_failed {
                    let cx_cross = x_to_raw - dir * 6.5;
                    var c1 = kui_ui::PathBuilder { .. };
                    c1.move_to(kui_ui::point(cx_cross - 3.2, ay - 3.2));
                    c1.line_to(kui_ui::point(cx_cross + 3.2, ay + 3.2));
                    c1.stroke_into(dl, 1.45, red_c.opacity(dim_mul), true);

                    var c2 = kui_ui::PathBuilder { .. };
                    c2.move_to(kui_ui::point(cx_cross + 3.2, ay - 3.2));
                    c2.line_to(kui_ui::point(cx_cross - 3.2, ay + 3.2));
                    c2.stroke_into(dl, 1.45, red_c.opacity(dim_mul), true);
                } else if msg.kind == SeqMessageKind.Reply {
                    var ch_pb = kui_ui::PathBuilder { .. };
                    ch_pb.move_to(kui_ui::point(x1_target - dir * 5.2, ay - 3.2));
                    ch_pb.line_to(kui_ui::point(x1_target, ay));
                    ch_pb.line_to(kui_ui::point(x1_target - dir * 5.2, ay + 3.2));
                    ch_pb.stroke_into(dl, 1.35, base_col.opacity(0.90 * dim_mul), true);
                } else {
                    var tri_pb = kui_ui::PathBuilder { .. };
                    tri_pb.move_to(kui_ui::point(x1_target, ay));
                    tri_pb.line_to(kui_ui::point(x1_target - dir * 5.8, ay - 3.3));
                    tri_pb.line_to(kui_ui::point(x1_target - dir * 5.8, ay + 3.3));
                    tri_pb.close();
                    tri_pb.fill_into(dl, base_col.opacity(0.92 * dim_mul));
                }
            }

            // Landing ripple right when the arrow lands (`0.70..0.995`)
            if is_last_row
                && latest_draw_progress >= 0.70
                && latest_draw_progress < 0.995
                && !reduced
            {
                let rt = (latest_draw_progress - 0.70) / 0.30;
                let rr = 2.5 + 7.5 * kui::pro_ease(rt);
                let ra = (1.0 - rt) * 0.45;
                var ring_pb = kui_ui::PathBuilder { .. };
                ring_pb.add_circle(x1_target, ay, rr, 18);
                ring_pb.stroke_into(dl, 1.3, base_col.opacity(ra), true);
            }
        }
        r_pos += 1;
    }

    kui_ui::canvas_el(ui, body_w, diag_h, dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0)
}

// --- Frame Corner Badges & Interactive Message Row Builders ---

fn append_frame_badges(
    body_in: kui_ui::El,
    ui: kui_ui::Ui&,
    frames: const ComputedSeqFrame[:],
    n_cols: i64,
    gutter: f32,
    plot_w: f32,
    card_bg: kgpui::Hsla,
    frame_border_c: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var body = body_in;
    if n_cols <= 0 { return body; }
    let n_cols_f = n_cols as f32;
    var fi: i64 = 0;
    while fi < frames.len {
        let fr = frames[fi];
        let left_frac = kui_ui::clampf((fr.min_col + 0.14) / n_cols_f, 0.0, 0.90);
        let badge_left = gutter + left_frac * plot_w + 6.0;
        let upper_lbl = upper_buf48(fr.label);
        body = body.child(
            kui_ui::div(ui)
                .absolute()
                .top(fr.top_y + 4.0)
                .left(badge_left)
                .h(15.0)
                .px_pad(5.0)
                .rounded(4.0)
                .bg(card_bg)
                .border_1()
                .border_color(frame_border_c)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, upper_lbl)
                        .text_size(10.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );
        fi += 1;
    }
    body
}

fn append_message_rows(
    body_in: kui_ui::El,
    ui: kui_ui::Ui&,
    base: u64,
    participants: const SeqParticipant[:],
    messages: const SeqMessage[:],
    visible_msgs: i64,
    rows: const ComputedSeqRow[:],
    col_colors: const kgpui::Hsla[:],
    row_opacities: const f32[:],
    selection: SequenceSelection,
    show_times: bool,
    gutter: f32,
    plot_w: f32,
    zh: bool,
    card_bg: kgpui::Hsla,
    red_c: kgpui::Hsla,
    amber_c: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var body = body_in;
    let n_cols = participants.len;
    if n_cols <= 0 { return body; }
    let n_cols_f = n_cols as f32;
    let max_pill_w = min(230.0, max(96.0, plot_w - 8.0));

    var r_pos: i64 = 0;
    while r_pos < rows.len {
        let row = rows[r_pos];
        let msg = messages[row.msg_idx];
        let r_eid = msg_row_eid(base, msg.id);
        let t_eid = msg_tag_eid(base, msg.id);
        let is_open = selection_eq(selection, sel_message(msg.id));
        let mop: f32 = if r_pos < row_opacities.len { row_opacities[r_pos] } else { 1.0 };
        let show_done_chk = !msg.has_status
            && (msg.kind == SeqMessageKind.Reply || is_call_answered(messages, visible_msgs, msg.id));

        let tag_tint = if msg.has_status && msg.status == SeqMessageStatus.Failed {
            red_c
        } else if msg.has_status && msg.status == SeqMessageStatus.Waiting {
            amber_c
        } else if row.from_col >= 0 && row.from_col < col_colors.len {
            col_colors[row.from_col]
        } else {
            p.muted
        };
        let tag_bg = kui::pro_mix_color(card_bg, tag_tint, if p.dark { 0.16 } else { 0.12 });
        let tag_hover_bg = kui::pro_mix_color(card_bg, tag_tint, if p.dark { 0.24 } else { 0.18 });
        let tag_fg = kui::pro_mix_color(tag_tint, p.strong, 0.22);

        let lbl_str = message_display_label(msg, zh);
        let is_self = row.from_col == row.to_col;
        let from_name = participant_display_name(participants[row.from_col], zh);
        let to_name = participant_display_name(participants[row.to_col], zh);
        let row_aria = str(from_name, " → ", to_name, ": ", lbl_str);

        var pill_inner = kui_ui::div(ui)
            .h(19.0)
            .px_pad(6.0)
            .max_w(max_pill_w)
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(4.0);
        if show_done_chk {
            pill_inner = pill_inner.child(kui::pro_check_draw(
                ui,
                msg_chk_eid(base, msg.id),
                true,
                12.0,
                false,
                tag_fg,
            ));
        }
        pill_inner = pill_inner.child(
            kui_ui::text_el(ui, lbl_str)
                .min_w_0()
                .truncate()
                .text_size(11.5)
                .line_height(18.0)
                .font_medium()
                .text_color(tag_fg),
        );
        if msg.has_status && msg.status == SeqMessageStatus.Failed {
            pill_inner = pill_inner.child(
                kui_ui::text_el(ui, str("· ", kui::tr(ui, "Failed", "失败")))
                    .flex_none()
                    .text_size(10.5)
                    .text_color(red_c)
                    .whitespace_nowrap(),
            );
        }

        let row_hov = ui.is_hovered(t_eid) || ui.is_hovered(r_eid);
        let row_prs = ui.control_pressed(t_eid) || ui.control_pressed(r_eid);
        let tag_pill = build_tactile_chip(
            ui,
            t_eid,
            row_aria,
            5.0,
            tag_bg,
            tag_hover_bg,
            if is_open { tag_tint.opacity(0.55) } else { kgpui::transparent_black() },
            tag_tint.opacity(0.45),
            row_hov,
            row_prs,
            is_open,
            pill_inner,
            p,
            rm,
        )
        .h(19.0)
        .flex_none();

        var lane_area = kui_ui::div(ui).flex_1().h_full().relative();
        if is_self {
            let on_last = (row.from_col + 1 == n_cols) && (n_cols > 1);
            let anchor_frac = (row.from_col + 0.5) / n_cols_f;
            if on_last {
                // Flip LEFT on last column so pill never overflows right!
                let right_px = kui_ui::clampf(1.0 - anchor_frac + 0.03, 0.0, 0.92) * plot_w;
                lane_area = lane_area.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(11.0)
                        .right(right_px)
                        .child(tag_pill),
                );
            } else {
                let left_px = kui_ui::clampf(anchor_frac + 0.03, 0.0, 0.85) * plot_w;
                lane_area = lane_area.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(11.0)
                        .left(left_px)
                        .child(tag_pill),
                );
            }
        } else {
            let c_min = min(row.from_col, row.to_col);
            let c_max = max(row.from_col, row.to_col);
            let left_f = kui_ui::clampf((c_min + 0.5) / n_cols_f, 0.0, 0.95);
            let span_f = kui_ui::clampf((c_max - c_min) / n_cols_f, 0.08, 1.0 - left_f);
            lane_area = lane_area.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(2.0)
                    .left(left_f * plot_w)
                    .w(span_f * plot_w)
                    .flex_row()
                    .justify_center()
                    .child(tag_pill),
            );
        }

        var row_el = kui_ui::div(ui)
            .id_u64(r_eid)
            .role(kgpui::Role.ListItem)
            .aria_label(row_aria)
            .absolute()
            .left(0.0)
            .right(0.0)
            .top(row.top_y)
            .h(row.height)
            .opacity(mop)
            .flex_row()
            .items_start()
            .cursor_pointer();

        if show_times {
            let time_txt: u8[..24] = if msg.has_at_ms { format_seq_ms(msg.at_ms) } else { [] };
            row_el = row_el.child(
                kui_ui::div(ui)
                    .w(gutter - 8.0)
                    .mr(8.0)
                    .pt(if is_self { 12.0 } else { 16.0 })
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, time_txt)
                            .text_size(11.0)
                            .line_height(15.0)
                            .text_color(p.faint)
                            .whitespace_nowrap(),
                    ),
            );
        }

        row_el = row_el.child(lane_area);
        body = body.child(row_el);
        r_pos += 1;
    }

    body
}

// --- Multi-Line Monospace Detail Builder (Preserves `\n` with `line_height(15.5)`) ---

fn build_detail_lines(
    ui: kui_ui::Ui&,
    detail: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var box = kui_ui::div(ui)
        .w_full()
        .px_pad(8.0)
        .py_pad(6.0)
        .rounded(6.0)
        .bg(p.hover)
        .flex_col();

    var start: i64 = 0;
    var idx: i64 = 0;
    while idx <= detail.len {
        let is_end = idx == detail.len;
        let is_nl = !is_end && detail[idx] == '\n';
        if is_end || is_nl {
            let line_slice = detail[start..idx];
            box = box.child(
                kui_ui::text_el(ui, line_slice)
                    .w_full()
                    .font_mono()
                    .text_size(10.5)
                    .line_height(15.5)
                    .text_color(p.ink),
            );
            start = idx + 1;
        }
        idx += 1;
    }
    box
}

// --- Participant & Message Inspection Popover Cards (1:1 Rust Parity) ---

fn compute_participant_counts(
    messages: const SeqMessage[:],
    visible_msgs: i64,
    pid: const u8[:],
) -> i64, i64 {
    let take_n = min(max(0, visible_msgs), messages.len);
    var sent_n: i64 = 0;
    var recv_n: i64 = 0;
    var idx: i64 = 0;
    while idx < take_n {
        let m = messages[idx];
        let not_self = !bytes_eq(m.from, m.to);
        if not_self && bytes_eq(m.from, pid) { sent_n += 1; }
        if not_self && bytes_eq(m.to, pid) { recv_n += 1; }
        idx += 1;
    }
    return sent_n, recv_n;
}

fn compute_message_latency(messages: const SeqMessage[:], msg: const SeqMessage&) -> i64, bool {
    if !msg.has_at_ms { return 0, false; }
    if msg.kind == SeqMessageKind.Call {
        var idx: i64 = 0;
        while idx < messages.len {
            let rep = messages[idx];
            if rep.has_reply_to && bytes_eq(rep.reply_to, msg.id) && rep.has_at_ms {
                return max(0, rep.at_ms - msg.at_ms), true;
            }
            idx += 1;
        }
    } else if msg.has_reply_to {
        let c_idx = find_message_idx(messages, msg.reply_to);
        if c_idx >= 0 && messages[c_idx].has_at_ms {
            return max(0, msg.at_ms - messages[c_idx].at_ms), true;
        }
    }
    return 0, false;
}

fn build_popover_card(
    ui: kui_ui::Ui&,
    base: u64,
    asq: const AgentSequence&,
    visible_msgs: i64,
    rows: const ComputedSeqRow[:],
    activations: const ComputedActivationBar[:],
    col_colors: const kgpui::Hsla[:],
    total_h: f32,
    body_w: f32,
    gutter: f32,
    zh: bool,
    card_bg: kgpui::Hsla,
    blue_fg: kgpui::Hsla,
    red_c: kgpui::Hsla,
    amber_c: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, bool {
    let is_pop_open = selection_is_some(asq.selection);
    let pop_amt = kui::pro_phase(ui, pop_pres_eid(base), is_pop_open, 0.16, 0.12);
    let det_amt_raw = kui::pro_phase(ui, det_fold_phase_eid(base), is_pop_open, 0.20, 0.14);

    if !is_pop_open && pop_amt <= 0.003 {
        return kui_ui::div(ui), false;
    }

    let shown_sel = if is_pop_open { asq.selection } else { asq.last_selection };
    if !selection_is_some(shown_sel) {
        return kui_ui::div(ui), false;
    }

    let vis_alpha: f32 = if is_pop_open && pop_amt < 0.02 { 0.02 } else { pop_amt };
    let det_amt: f32 = if is_pop_open && det_amt_raw < 0.05 { 0.05 } else { det_amt_raw };
    let vtx_key = selection_key_hash(shown_sel);
    let n_cols = asq.participants.len;

    match shown_sel {
        Participant sp => {
            let c_idx = find_participant_col(asq.participants, sp.id);
            if c_idx < 0 { return kui_ui::div(ui), false; }
            let pt = asq.participants[c_idx];
            let pname = participant_display_name(pt, zh);
            let pdesc, has_desc = participant_display_description(pt, zh);
            let sent_n, recv_n = compute_participant_counts(asq.messages, visible_msgs, pt.id);
            let is_busy_now = asq.running && col_has_open_activation(c_idx, activations);

            let kind_tag: const u8[:] = match pt.kind {
                Person => kui::tr(ui, "Person", "用户"),
                Agent => kui::tr(ui, "Agent", "智能体"),
                Tool => kui::tr(ui, "Tool", "工具"),
            };

            let shown_sent, sent_dy = kui::pro_rolling_value(ui, sent_cnt_eid(base), sent_n);
            let sent_int: i64 = max(0, floor(shown_sent + 0.5) as i64);
            let shown_recv, recv_dy = kui::pro_rolling_value(ui, recv_cnt_eid(base), recv_n);
            let recv_int: i64 = max(0, floor(shown_recv + 0.5) as i64);

            var chips = kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(5.0)
                        .bg(p.chip)
                        .child(
                            kui_ui::text_el(ui, kind_tag)
                                .text_size(11.0)
                                .text_color(p.text)
                                .whitespace_nowrap(),
                        ),
                );
            if pt.has_model {
                chips = chips.child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(5.0)
                        .bg(p.chip)
                        .child(
                            kui_ui::text_el(ui, pt.model)
                                .text_size(11.0)
                                .text_color(p.text)
                                .whitespace_nowrap(),
                        ),
                );
            }
            if is_busy_now {
                chips = chips.child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(5.0)
                        .bg(blue_fg.opacity(0.14))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Working", "执行中"))
                                .text_size(11.0)
                                .text_color(blue_fg)
                                .whitespace_nowrap(),
                        ),
                );
            }

            let close_btn = build_seq_icon_btn(
                ui,
                pcard_close_eid(base),
                kui::tr(ui, "Close card", "关闭卡片"),
                kui::ProIcon.Close,
                22.0,
                p,
                rm,
            );

            let dlg_w = min(244.0, max(180.0, body_w - 16.0));
            var dlg = kui_ui::div(ui)
                .id_u64(part_dialog_eid(base))
                .role(kgpui::Role.Dialog)
                .aria_label(pname)
                .w(dlg_w)
                .p(10.0)
                .rounded(9.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, pname)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(13.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(close_btn),
                )
                .child(chips);

            if has_desc {
                dlg = dlg.child(
                    kui_ui::text_el(ui, pdesc)
                        .w_full()
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.text),
                );
            }

            dlg = dlg.child(
                kui_ui::div(ui)
                    .w_full()
                    .pt(7.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(18.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Sent", "发送"))
                                    .text_size(11.0)
                                    .text_color(p.muted)
                                    .whitespace_nowrap(),
                            )
                            .child(
                                kui_ui::text_el(ui, str(sent_int))
                                    .relative()
                                    .top(sent_dy)
                                    .text_size(12.5)
                                    .font_medium()
                                    .text_color(p.ink)
                                    .whitespace_nowrap(),
                            ),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Received", "接收"))
                                    .text_size(11.0)
                                    .text_color(p.muted)
                                    .whitespace_nowrap(),
                            )
                            .child(
                                kui_ui::text_el(ui, str(recv_int))
                                    .relative()
                                    .top(recv_dy)
                                    .text_size(12.5)
                                    .font_medium()
                                    .text_color(p.ink)
                                    .whitespace_nowrap(),
                            ),
                    ),
            );

            let card_vtx = kui::pro_view_transition(ui, pop_vtx_eid(base), vtx_key, dlg);
            let align_right = (c_idx * 2) >= n_cols;
            let col_frac = kui_ui::clampf(
                (c_idx + 0.5) / max(1, n_cols),
                0.02,
                0.55,
            );

            var wrap = kui_ui::div(ui)
                .overlay()
                .absolute()
                .top(2.0 + 3.0 * (1.0 - pop_amt))
                .opacity(vis_alpha)
                .child(card_vtx);
            if align_right {
                wrap = wrap.right(8.0);
            } else {
                let left_px = min(col_frac * body_w, max(8.0, body_w - dlg_w - 8.0));
                wrap = wrap.left(left_px);
            }
            return wrap, true;
        },
        Message sm => {
            var found_ri: i64 = -1;
            var ri: i64 = 0;
            while ri < rows.len {
                if bytes_eq(asq.messages[rows[ri].msg_idx].id, sm.id) {
                    found_ri = ri;
                    break;
                }
                ri += 1;
            }
            if found_ri < 0 { return kui_ui::div(ui), false; }
            let row = rows[found_ri];
            let msg = asq.messages[row.msg_idx];
            let from_name = participant_display_name(asq.participants[row.from_col], zh);
            let to_name = participant_display_name(asq.participants[row.to_col], zh);
            let is_self_call = row.from_col == row.to_col;

            var route_buf: u8[..128] = [];
            if is_self_call {
                route_buf.append(from_name);
            } else {
                route_buf.append(str(from_name, " → ", to_name));
            }

            let lbl_txt = message_display_label(msg, zh);
            let tint = if msg.has_status && msg.status == SeqMessageStatus.Failed {
                red_c
            } else if msg.has_status && msg.status == SeqMessageStatus.Waiting {
                amber_c
            } else if row.from_col >= 0 && row.from_col < col_colors.len {
                col_colors[row.from_col]
            } else {
                p.muted
            };

            let kind_chip: const u8[:] = match msg.kind {
                Call => kui::tr(ui, "Call", "调用"),
                Reply => kui::tr(ui, "Reply", "返回"),
            };

            var mchips = kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(5.0)
                        .bg(tint.opacity(0.13))
                        .child(
                            kui_ui::text_el(ui, kind_chip)
                                .text_size(11.0)
                                .text_color(tint)
                                .whitespace_nowrap(),
                        ),
                );
            if msg.has_frame && msg.frame.len > 0 {
                let f_up = upper_buf48(msg.frame);
                mchips = mchips.child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(5.0)
                        .bg(p.chip)
                        .child(
                            kui_ui::text_el(ui, f_up)
                                .text_size(10.0)
                                .font_medium()
                                .text_color(p.text)
                                .whitespace_nowrap(),
                        ),
                );
            }
            if msg.has_status {
                let st_lbl: const u8[:] = match msg.status {
                    Failed => kui::tr(ui, "Failed", "失败"),
                    Waiting => kui::tr(ui, "Waiting", "待确认"),
                };
                let st_c = match msg.status {
                    Failed => red_c,
                    Waiting => amber_c,
                };
                mchips = mchips.child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(5.0)
                        .bg(st_c.opacity(0.14))
                        .child(
                            kui_ui::text_el(ui, st_lbl)
                                .text_size(11.0)
                                .font_medium()
                                .text_color(st_c)
                                .whitespace_nowrap(),
                        ),
                );
            }

            let lat_ms, has_lat = compute_message_latency(asq.messages, msg);
            var meta_buf: u8[..96] = [];
            if msg.has_at_ms {
                meta_buf.append(str(kui::tr(ui, "Sent", "发送于"), " ", format_seq_ms(msg.at_ms)));
            }
            if has_lat {
                if meta_buf.len > 0 { meta_buf.append(" · "); }
                meta_buf.append(str(kui::tr(ui, "Took", "耗时"), " ", format_latency_s(lat_ms)));
            }

            var route_row = kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, route_buf)
                        .min_w_0()
                        .truncate()
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.ink),
                );
            if is_self_call {
                route_row = route_row.child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.5, p.muted).flex_none());
            }

            let close_btn = build_seq_icon_btn(
                ui,
                mcard_close_eid(base),
                kui::tr(ui, "Close message card", "关闭消息卡片"),
                kui::ProIcon.Close,
                22.0,
                p,
                rm,
            );

            let dlg_w = min(256.0, max(180.0, body_w - 16.0));
            var dlg = kui_ui::div(ui)
                .id_u64(msg_dialog_eid(base))
                .role(kgpui::Role.Dialog)
                .aria_label(lbl_txt)
                .w(dlg_w)
                .p(10.0)
                .rounded(9.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(route_row)
                        .child(close_btn),
                )
                .child(
                    kui_ui::text_el(ui, lbl_txt)
                        .w_full()
                        .text_size(12.5)
                        .line_height(17.0)
                        .font_medium()
                        .text_color(kui::pro_mix_color(tint, p.strong, 0.25)),
                )
                .child(mchips);

            if msg.has_detail && msg.detail.len > 0 {
                let line_cnt = count_lines(msg.detail) as f32;
                let det_box = build_detail_lines(ui, msg.detail, p);
                let det_fold = kui::pro_fold(
                    ui,
                    det_fold_eid(base),
                    det_amt,
                    14.0 + line_cnt * 16.0,
                    det_box,
                );
                dlg = dlg.child(det_fold);
            }

            if meta_buf.len > 0 {
                dlg = dlg.child(
                    kui_ui::text_el(ui, meta_buf)
                        .text_size(11.5)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                );
            }

            let card_vtx = kui::pro_view_transition(ui, pop_vtx_eid(base), vtx_key, dlg);
            let top_y = min(row.top_y + 26.0, max(6.0, total_h - 130.0));
            let align_right = (row.from_col + row.to_col) >= n_cols;

            var wrap = kui_ui::div(ui)
                .overlay()
                .absolute()
                .top(top_y + 3.0 * (1.0 - pop_amt))
                .opacity(vis_alpha)
                .child(card_vtx);
            if align_right {
                wrap = wrap.right(8.0);
            } else {
                let left_px = min(gutter + 8.0, max(8.0, body_w - dlg_w - 8.0));
                wrap = wrap.left(left_px);
            }
            return wrap, true;
        },
        None => {
            return kui_ui::div(ui), false;
        },
    }
}

// --- Main Render Entry Point (1:1 Rust Parity) ---

fn render(asq: AgentSequence&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(asq.id_str());

    // Process clicks, replay, popover close, keyboard navigation, and hover BEFORE layout/paint!
    handle_interactions(asq, ui, base);

    let now_s = kui_ui::now_secs();
    if asq.started_at <= 0.0 {
        asq.started_at = now_s;
    }
    let elapsed_s = max(0.0, (now_s - asq.started_at) as f32);
    let wall_ms = elapsed_s * 1000.0;

    let total_msgs = asq.messages.len;
    var visible_msgs = total_msgs;
    var latest_draw_progress: f32 = 1.0;

    if asq.replay_mode && !rm && total_msgs > 0 {
        let step_dur: f32 = 0.58;
        let raw = elapsed_s / step_dur;
        let raw_fl = floor(raw);
        let raw_fr = raw - raw_fl;
        let cnt = clamp((raw_fl as i64) + 1, 1, total_msgs);
        let prog = kui_ui::clamp01(raw_fr / 0.78);
        if raw >= ((total_msgs - 1) + 0.95) {
            asq.replay_mode = false;
            visible_msgs = total_msgs;
            latest_draw_progress = 1.0;
        } else {
            visible_msgs = cnt;
            latest_draw_progress = prog;
        }
    } else if asq.replay_mode && rm {
        // Reduced motion snaps replay directly to complete!
        asq.replay_mode = false;
        visible_msgs = total_msgs;
        latest_draw_progress = 1.0;
    } else if !rm && elapsed_s < 0.75 && total_msgs > 0 {
        // Animate the final message drawing in with tip light on initial mount!
        visible_msgs = total_msgs;
        latest_draw_progress = kui_ui::clampf(elapsed_s / 0.65, 0.08, 1.0);
    }

    if (((asq.running || asq.replay_mode || latest_draw_progress < 0.999) && !rm)
        || (asq.loading && !rm))
    {
        ui.request_animation_frame();
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark {
        kui_ui::hsla(0.0, 0.0, 1.0, 0.09)
    } else {
        kui_ui::hsla(0.0, 0.0, 0.0, 0.065)
    };
    let life_c = if p.dark {
        kui_ui::hsla(0.0, 0.0, 1.0, 0.16)
    } else {
        kui_ui::hsla(0.0, 0.0, 0.0, 0.14)
    };
    let amber_c = if p.dark { kui_ui::rgb(0xffb35c) } else { kui_ui::rgb(0xe08a00) };
    let red_c = p.red;
    let blue_fg = if p.dark { kui_ui::rgb(0x6cbcff) } else { kui_ui::rgba(0x006dcbf2) };
    let frame_border_c = if p.dark {
        kui_ui::hsla(0.0, 0.0, 1.0, 0.14)
    } else {
        kui_ui::hsla(0.0, 0.0, 0.0, 0.12)
    };

    let layout = compute_sequence_layout(asq.participants, asq.messages, visible_msgs);
    let working_cols = count_working_cols(asq.participants.len, layout.activations, asq.running);
    let failed_cnt, max_at_ms = compute_header_metrics(asq.messages, visible_msgs);

    let title_str: const u8[:] = if !asq.has_title {
        kui::tr(ui, "Agent sequence", "智能体序列图")
    } else if bytes_eq(asq.title_buf, "Fix the checkout crash") {
        kui::tr(ui, "Fix the checkout crash", "修复结算页崩溃")
    } else {
        asq.title_buf
    };

    if selection_is_some(asq.selection) {
        asq.last_selection = asq.selection;
    }

    let header = build_header(
        ui,
        base,
        title_str,
        working_cols,
        failed_cnt,
        layout.rows.len,
        max_at_ms,
        zh,
        blue_fg,
        red_c,
        p,
        rm,
    );

    if asq.loading {
        return build_loading_view(ui, base, header, card_bg, card_border, elapsed_s, p, rm);
    }

    if asq.empty || asq.participants.len == 0 {
        return build_empty_view(ui, base, header, card_bg, card_border, p);
    }

    // Measure responsive body width directly from laid-out `body_eid` (no hardcoded 560px floor!)
    let b_eid = body_eid(base);
    let measured_body = ui.bounds_of(b_eid).size.width;
    var body_w: f32 = 726.0;
    if measured_body > 20.0 {
        if abs(asq.measured_w - measured_body) > 0.5 {
            asq.measured_w = measured_body;
            ui.request_animation_frame();
        }
        body_w = measured_body;
    } else {
        let est_card = if ui.viewport_w > 40.0 { min(760.0, ui.viewport_w) } else { 760.0 };
        body_w = max(120.0, est_card - 34.0);
        asq.measured_w = body_w;
    }

    let n_cols = asq.participants.len;
    let gutter: f32 = if asq.show_times { GUTTER_W } else { 8.0 };
    let plot_w = max(20.0, body_w - gutter);
    let col_w = plot_w / max(1, n_cols);

    let col_colors = compute_col_colors(asq.participants, p);
    let spot = compute_spotlight(asq, visible_msgs);
    let head_opacities = compute_head_opacities(ui, base, asq.participants, spot);
    let row_opacities = compute_row_opacities(ui, base, asq.messages, layout.rows, spot);

    let heads_row = build_heads_row(
        ui,
        base,
        asq.participants,
        col_colors,
        head_opacities,
        layout.activations,
        asq.selection,
        asq.running,
        gutter,
        col_w,
        wall_ms,
        zh,
        card_bg,
        p,
        rm,
    );

    let sweep_raw = elapsed_s / 1.40;
    let sweep_phase: f32 = if rm { 0.0 } else { sweep_raw - floor(sweep_raw) };

    let diagram_canvas = build_sequence_canvas(
        ui,
        body_w,
        layout.total_h,
        gutter,
        n_cols,
        asq.messages,
        layout.rows,
        layout.frames,
        layout.activations,
        col_colors,
        row_opacities,
        latest_draw_progress,
        asq.running,
        sweep_phase,
        rm,
        card_bg,
        frame_border_c,
        life_c,
        red_c,
        amber_c,
    );

    var body_box = kui_ui::div(ui)
        .id_u64(b_eid)
        .role(kgpui::Role.List)
        .aria_label(kui::tr(
            ui,
            "Sequence messages; use Up and Down arrow keys to walk messages and Enter to inspect",
            "序列图交互消息列表；使用上下方向键切换并按 Enter 打开详情卡片",
        ))
        .tab_index(0)
        .w_full()
        .h(layout.total_h)
        .relative()
        .focus_ring(p.focus)
        .child(diagram_canvas);

    body_box = append_frame_badges(
        body_box,
        ui,
        layout.frames,
        n_cols,
        gutter,
        plot_w,
        card_bg,
        frame_border_c,
        p,
    );

    body_box = append_message_rows(
        body_box,
        ui,
        base,
        asq.participants,
        asq.messages,
        visible_msgs,
        layout.rows,
        col_colors,
        row_opacities,
        asq.selection,
        asq.show_times,
        gutter,
        plot_w,
        zh,
        card_bg,
        red_c,
        amber_c,
        p,
        rm,
    );

    let pop_el, has_pop = build_popover_card(
        ui,
        base,
        asq,
        visible_msgs,
        layout.rows,
        layout.activations,
        col_colors,
        layout.total_h,
        body_w,
        gutter,
        zh,
        card_bg,
        blue_fg,
        red_c,
        amber_c,
        p,
        rm,
    );
    if has_pop {
        body_box = body_box.child(pop_el);
    }

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(760.0)
        .min_w_0()
        .p(16.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .when(!p.dark) { it.shadow_sm() }
        .flex_col()
        .child(header)
        .child(heads_row)
        .child(body_box);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: AgentSequence[16] = [AgentSequence {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-sequence"); }
    buf48(str("agent-sequence-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let asq .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        asq = new(sid);
    }
    asq.render(ui)
}
