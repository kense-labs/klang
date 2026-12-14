// MemoryGraph — Radial agent memory and tool-reach graph with provenance cards, live pulses, and inspector panels.
// Direct pure-K port of upstream KUI `registry/src/components/memory_graph.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("memory-graph").

namespace kui_memory_graph;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let STAGE_W: f32 = 720.0;
let STAGE_H: f32 = 432.0;
let CARD_W: f32 = 194.0;
let CARD_H: f32 = 64.0;
let AGENT_W: f32 = 208.0;
let AGENT_H: f32 = 96.0;

enum MemoryArtifactKind {
    File,
    Chat,
    Email,
    Link,
}

struct MemoryArtifact {
    name: u8[..40],
    name_zh: u8[..40],
    kind: MemoryArtifactKind,
}

struct MemoryNode {
    id: u8[..24],
    text: u8[..64],
    text_zh: u8[..64],
    source: u8[..48],
    source_zh: u8[..48],
    tag: u8[..24],
    artifact: MemoryArtifact,
    via: u8[..24],
    learned: u8[..16],
    uses: i64,
    disabled: bool,
}

struct MemoryTool {
    id: u8[..24],
    name: u8[..32],
    app: u8[..24],
    access: u8[..24],
    access_zh: u8[..24],
    scope: u8[..32],
    note: u8[..48],
    note_zh: u8[..48],
    when: u8[..24],
    when_zh: u8[..24],
    calls: i64,
    disabled: bool,
}

struct MemoryAgent {
    id: u8[..24],
    name: u8[..32],
    subtitle: u8[..32],
}

enum MemoryNodeKind {
    Memory,
    Tool,
}

enum MemoryGraphOverlay {
    None,
    AddMenu,
    Memory,
    Tool,
}

enum MemoryGraphEvent {
    OverlayChanged,
    Toggled,
    MemoryForgotten,
    FileAdded,
    ToolConnected,
}

struct MemoryGraph {
    mem_disabled_mask: i64,
    mem_forgotten_mask: i64,
    added_files: i64,
    tool_disabled_mask: i64,
    connected_cat_mask: i64,
    overlay_kind: i64, // 0=None, 1=AddMenu, 2=Memory, 3=Tool
    overlay_idx: i64,
}

fn ends_with_ci(s: const u8[:], suf: const u8[:]) -> bool {
    if s.len < suf.len { return false; }
    let off = s.len - suf.len;
    for i in 0..suf.len {
        var c = s[off + i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        var sc = suf[i];
        if sc >= 'A' && sc <= 'Z' { sc = sc + 32; }
        if c != sc { return false; }
    }
    true
}

fn make_mem(
    id: const u8[:],
    text: const u8[:],
    text_zh: const u8[:],
    source: const u8[:],
    source_zh: const u8[:],
    tag: const u8[:],
    art_name: const u8[:],
    art_name_zh: const u8[:],
    art_kind: MemoryArtifactKind,
    via: const u8[:],
    learned: const u8[:],
    uses: i64,
    disabled: bool,
) -> MemoryNode {
    var b_id: u8[..24] = []; b_id.append(id);
    var b_tx: u8[..64] = []; b_tx.append(text);
    var b_tz: u8[..64] = []; b_tz.append(text_zh);
    var b_sr: u8[..48] = []; b_sr.append(source);
    var b_sz: u8[..48] = []; b_sz.append(source_zh);
    var b_tg: u8[..24] = []; b_tg.append(tag);
    var b_an: u8[..40] = []; b_an.append(art_name);
    var b_az: u8[..40] = []; b_az.append(art_name_zh);
    var b_vi: u8[..24] = []; b_vi.append(via);
    var b_lr: u8[..16] = []; b_lr.append(learned);
    MemoryNode {
        id: b_id, text: b_tx, text_zh: b_tz, source: b_sr, source_zh: b_sz,
        tag: b_tg, artifact: MemoryArtifact { name: b_an, name_zh: b_az, kind: art_kind },
        via: b_vi, learned: b_lr, uses: uses, disabled: disabled,
    }
}

fn make_tool(
    id: const u8[:],
    name: const u8[:],
    app: const u8[:],
    access: const u8[:],
    access_zh: const u8[:],
    scope: const u8[:],
    note: const u8[:],
    note_zh: const u8[:],
    when: const u8[:],
    when_zh: const u8[:],
    calls: i64,
    disabled: bool,
) -> MemoryTool {
    var b_id: u8[..24] = []; b_id.append(id);
    var b_nm: u8[..32] = []; b_nm.append(name);
    var b_ap: u8[..24] = []; b_ap.append(app);
    var b_ac: u8[..24] = []; b_ac.append(access);
    var b_az: u8[..24] = []; b_az.append(access_zh);
    var b_sc: u8[..32] = []; b_sc.append(scope);
    var b_nt: u8[..48] = []; b_nt.append(note);
    var b_nz: u8[..48] = []; b_nz.append(note_zh);
    var b_wh: u8[..24] = []; b_wh.append(when);
    var b_wz: u8[..24] = []; b_wz.append(when_zh);
    MemoryTool {
        id: b_id, name: b_nm, app: b_ap, access: b_ac, access_zh: b_az,
        scope: b_sc, note: b_nt, note_zh: b_nz, when: b_wh, when_zh: b_wz,
        calls: calls, disabled: disabled,
    }
}

fn build_memories(dis_mask: i64, fgt_mask: i64, added_files: i64) -> MemoryNode[..8] {
    var all: MemoryNode[..8] = [];
    if added_files >= 1 && (fgt_mask & (1 << 4)) == 0 {
        all.push(make_mem("m-learned-1", "Design system tokens freeze Nov 28", "设计系统令牌定于 11 月 28 日冻结", "Extracted from uploaded spec", "提取自上传规范文档", "Learned", "tokens-freeze.pdf", "tokens-freeze.pdf", MemoryArtifactKind.File, "", "Just now", 1, (dis_mask & (1 << 4)) != 0));
    }
    if added_files >= 2 && (fgt_mask & (1 << 5)) == 0 {
        all.push(make_mem("m-learned-2", "Enterprise SSO launches in Q1", "企业单点登录将于 Q1 发布", "From roadmap spreadsheet", "来自路线图表格", "Learned", "q1-roadmap.xlsx", "q1-roadmap.xlsx", MemoryArtifactKind.File, "", "Just now", 1, (dis_mask & (1 << 5)) != 0));
    }
    if (fgt_mask & 1) == 0 {
        all.push(make_mem("m1", "Prefers short answers", "偏好简短直接的回答", "You asked for it twice", "你曾在对话中两次提及", "Preference", "Chat · Feedback", "对话 · 反馈", MemoryArtifactKind.Chat, "", "Nov 08", 19, (dis_mask & 1) != 0));
    }
    if (fgt_mask & 2) == 0 {
        all.push(make_mem("m2", "Product designer at Lumen", "Lumen 产品设计师", "From your profile", "提取自个人履历", "Work", "maya-cv.pdf", "maya-cv.pdf", MemoryArtifactKind.File, "", "Oct 29", 14, (dis_mask & 2) != 0));
    }
    if (fgt_mask & 4) == 0 {
        all.push(make_mem("m3", "Redesign ships Dec 4", "改版定于 12 月 4 日上线", "From the kickoff notes", "来自项目启动纪要", "Project", "kickoff-notes.docx", "kickoff-notes.docx", MemoryArtifactKind.File, "notion", "Nov 12", 7, (dis_mask & 4) != 0));
    }
    if (fgt_mask & 8) == 0 {
        all.push(make_mem("m4", "Q4 design budget €48k", "Q4 设计预算为 €48k", "From the budget sheet", "来自季度预算表格", "Finance", "budget-q4.xlsx", "budget-q4.xlsx", MemoryArtifactKind.File, "", "Nov 11", 5, (dis_mask & 8) != 0));
    }
    all
}

fn build_tools(dis_mask: i64, cat_mask: i64) -> MemoryTool[..8] {
    var out: MemoryTool[..8] = [];
    out.push(make_tool("github", "GitHub", "github", "Read & write", "读写", "lumen/web", "Opened PR #482", "已创建 PR #482", "42m ago", "42分钟前", 24, (dis_mask & 1) != 0));
    out.push(make_tool("linear", "Linear", "linear", "Read", "只读", "Redesign", "Listed the redesign issues", "已列出改版任务单", "3h ago", "3小时前", 16, (dis_mask & 2) != 0));
    out.push(make_tool("notion", "Notion", "notion", "Read", "只读", "Design wiki", "Read the standup notes", "已读取站会纪要", "1d ago", "1天前", 11, (dis_mask & 4) != 0));
    out.push(make_tool("figma", "Figma", "figma", "Read", "只读", "Lumen files", "Looked at the latest drafts", "已查阅最新设计稿", "In use", "使用中", 9, (dis_mask & 8) != 0));
    out.push(make_tool("vercel", "Vercel", "vercel", "Deploy", "部署", "Previews", "Deployed a preview", "已部署预览环境", "2d ago", "2天前", 6, (dis_mask & 16) != 0));
    if (cat_mask & 1) != 0 {
        out.push(make_tool("slack", "Slack", "slack", "Read & post", "读取与发送", "#design-ops", "Connected just now", "刚刚连接", "Just now", "刚刚", 1, (dis_mask & 32) != 0));
    }
    if (cat_mask & 2) != 0 {
        out.push(make_tool("drive", "Google Drive", "drive", "Read", "只读", "Brand assets", "Indexed 38 files", "已索引 38 个文件", "Just now", "刚刚", 1, (dis_mask & 64) != 0));
    }
    if (cat_mask & 4) != 0 {
        out.push(make_tool("stripe", "Stripe", "stripe", "Read", "只读", "Subscriptions", "Synced MRR snapshot", "已同步 MRR 快照", "Just now", "刚刚", 1, (dis_mask & 128) != 0));
    }
    out
}

fn mem_bit_for(id: const u8[:]) -> i64 {
    if id.len >= 2 && id[0] == 'm' && id[1] == '1' { return 1; }
    if id.len >= 2 && id[0] == 'm' && id[1] == '2' { return 2; }
    if id.len >= 2 && id[0] == 'm' && id[1] == '3' { return 4; }
    if id.len >= 2 && id[0] == 'm' && id[1] == '4' { return 8; }
    if id.len >= 11 && id[10] == '1' { return 16; }
    32
}

fn render_artifact_badge(ui: kui_ui::Ui&, p: kui::ProPalette, art: MemoryArtifact) -> kui_ui::El {
    if art.kind == MemoryArtifactKind.Chat {
        return kui_ui::div(ui).size(15.0).flex_none().rounded(4.0).bg(kui_ui::rgb(0x00a1ff)).flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Thread, 9.5, kui_ui::rgb(0xffffff)));
    }
    if ends_with_ci(art.name, ".xlsx") || ends_with_ci(art.name, ".csv") {
        return kui_ui::div(ui).size(15.0).flex_none().rounded(3.5).bg(kui_ui::rgb(0x107c41)).flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, "X").text_size(9.0).font_bold().text_color(kui_ui::rgb(0xffffff)));
    }
    if ends_with_ci(art.name, ".docx") {
        return kui_ui::div(ui).size(15.0).flex_none().rounded(3.5).bg(kui_ui::rgb(0x185abd)).flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, "W").text_size(9.0).font_bold().text_color(kui_ui::rgb(0xffffff)));
    }
    if ends_with_ci(art.name, ".pdf") {
        return kui_ui::div(ui).size(15.0).flex_none().rounded(3.5).bg(kui_ui::rgb(0xb30b00)).flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, "P").text_size(9.0).font_bold().text_color(kui_ui::rgb(0xffffff)));
    }
    kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.muted)
}

fn slot_x(side_right: bool, slot: i64) -> f32 {
    let inset: f32 = if slot <= 1 { 4.0 } else if slot <= 3 { 18.0 } else { 42.0 };
    if side_right { STAGE_W - CARD_W - inset } else { inset }
}

fn slot_y(slot: i64) -> f32 {
    if slot == 0 { return 144.0; }
    if slot == 1 { return 220.0; }
    if slot == 2 { return 72.0; }
    if slot == 3 { return 292.0; }
    if slot == 4 { return 4.0; }
    364.0
}

fn paint_radial_wire(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    vert_first: bool,
    hot: bool,
    disabled: bool,
    wire_col: kgpui::Hsla,
    light_blue: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    pulse_t: f32,
    rm: bool,
) {
    if disabled {
        let dx = x1 - x0; let dy = y1 - y0;
        let len = max(1.0, sqrt(dx * dx + dy * dy));
        var d: f32 = 0.0;
        while d < len {
            let d1 = min(len, d + 3.5);
            pb.reset();
            pb.move_to(kui_ui::point(x0 + dx * (d / len), y0 + dy * (d / len)));
            pb.line_to(kui_ui::point(x0 + dx * (d1 / len), y0 + dy * (d1 / len)));
            pb.stroke_into(dl, 1.3, wire_col.opacity(0.30), true);
            d += 8.0;
        }
    } else {
        let col = if hot { light_blue.opacity(0.88) } else { wire_col };
        let sw: f32 = if hot { 1.75 } else { 1.4 };
        pb.reset();
        pb.move_to(kui_ui::point(x0, y0));
        if vert_first {
            pb.line_to(kui_ui::point(x0, y1));
            pb.line_to(kui_ui::point(x1, y1));
        } else {
            let xm = (x0 + x1) * 0.5;
            pb.line_to(kui_ui::point(xm, y0));
            pb.line_to(kui_ui::point(xm, y1));
            pb.line_to(kui_ui::point(x1, y1));
        }
        pb.stroke_into(dl, sw, col, true);

        if hot && !rm {
            var px = x0;
            var py = y0;
            if vert_first {
                let l1 = abs(y1 - y0);
                let l2 = abs(x1 - x0);
                let tot = max(1.0, l1 + l2);
                let dist = pulse_t * tot;
                if dist <= l1 {
                    px = x0;
                    py = y0 + (y1 - y0) * (if l1 > 0.1 { dist / l1 } else { 0.0 });
                } else {
                    px = x0 + (x1 - x0) * (if l2 > 0.1 { (dist - l1) / l2 } else { 0.0 });
                    py = y1;
                }
            } else {
                let xm = (x0 + x1) * 0.5;
                let l1 = abs(xm - x0);
                let l2 = abs(y1 - y0);
                let l3 = abs(x1 - xm);
                let tot = max(1.0, l1 + l2 + l3);
                let dist = pulse_t * tot;
                if dist <= l1 {
                    px = x0 + (xm - x0) * (if l1 > 0.1 { dist / l1 } else { 0.0 });
                    py = y0;
                } else if dist <= l1 + l2 {
                    px = xm;
                    py = y0 + (y1 - y0) * (if l2 > 0.1 { (dist - l1) / l2 } else { 0.0 });
                } else {
                    px = xm + (x1 - xm) * (if l3 > 0.1 { (dist - l1 - l2) / l3 } else { 0.0 });
                    py = y1;
                }
            }
            pb.reset();
            pb.add_circle(px, py, 3.0, 10);
            pb.fill_into(dl, light_blue);
        }
    }

    // Hollow ring port on agent edge
    pb.reset();
    pb.add_circle(x0, y0, 3.0, 10);
    pb.fill_into(dl, card_bg);
    pb.reset();
    pb.add_circle(x0, y0, 3.0, 10);
    pb.stroke_into(dl, 1.5, if hot { light_blue } else { wire_col }, true);
}

fn render_memory_graph(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_s1 = kui_ui::eid_child(base, "mg-s1");
    let eid_s2 = kui_ui::eid_child(base, "mg-s2");
    let eid_agent = kui_ui::eid_child(base, "mg-agent");
    let eid_close = kui_ui::eid_child(base, "mg-close");
    let eid_add_file = kui_ui::eid_child(base, "mg-add-file");
    let eid_forget = kui_ui::eid_child(base, "mg-forget");
    let eid_mem_base = kui_ui::eid_child(base, "mg-mem");
    let eid_tool_base = kui_ui::eid_child(base, "mg-tool");
    let eid_cat_base = kui_ui::eid_child(base, "mg-cat");

    let now_t = kui_ui::now_secs();

    // State 1: int_val = mem_dis_mask + (mem_fgt_mask << 8) + (added_files << 16), float_val = overlay_kind (0..3), float_val2 = overlay_idx
    // State 2: int_val = tool_dis_mask + (cat_mask << 10)
    var mem_dis_mask: i64 = 0;
    var mem_fgt_mask: i64 = 0;
    var added_files: i64 = 0;
    var overlay_kind: i64 = 0;
    var overlay_idx: i64 = -1;
    var tool_dis_mask: i64 = 0;
    var cat_mask: i64 = 0;
    {
        let s1 .= ui.state_of(eid_s1);
        if !s1.initialized {
            s1.initialized = true;
            s1.int_val = 0;
            s1.float_val = 0.0;
            s1.float_val2 = -1.0;
        }
        mem_dis_mask = s1.int_val & 0xff;
        mem_fgt_mask = (s1.int_val >> 8) & 0xff;
        added_files = (s1.int_val >> 16) & 0xff;
        overlay_kind = s1.float_val as i64;
        overlay_idx = s1.float_val2 as i64;
    }
    {
        let s2 .= ui.state_of(eid_s2);
        if !s2.initialized {
            s2.initialized = true;
            s2.int_val = 0;
        }
        tool_dis_mask = s2.int_val & 0x3ff;
        cat_mask = (s2.int_val >> 10) & 0x3f;
    }

    let pre_mems = build_memories(mem_dis_mask, mem_fgt_mask, added_files);
    let pre_tools = build_tools(tool_dis_mask, cat_mask);

    // Handle interactions
    if ui.was_clicked(eid_close) {
        overlay_kind = 0;
        overlay_idx = -1;
    }
    if ui.was_clicked(eid_agent) {
        overlay_kind = if overlay_kind == 1 { 0 } else { 1 };
        overlay_idx = -1;
    }
    for mi in 0..pre_mems.len {
        if ui.was_clicked(kui_ui::eid_index(eid_mem_base, mi)) {
            if overlay_kind == 2 && overlay_idx == mi {
                overlay_kind = 0; overlay_idx = -1;
            } else {
                overlay_kind = 2; overlay_idx = mi;
            }
        }
    }
    for ti in 0..pre_tools.len {
        if ui.was_clicked(kui_ui::eid_index(eid_tool_base, ti)) {
            if overlay_kind == 3 && overlay_idx == ti {
                overlay_kind = 0; overlay_idx = -1;
            } else {
                overlay_kind = 3; overlay_idx = ti;
            }
        }
    }
    if ui.was_clicked(eid_add_file) && added_files < 2 {
        added_files += 1;
        overlay_kind = 0;
        overlay_idx = -1;
    }
    for ci in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(eid_cat_base, ci)) {
            cat_mask = cat_mask | (1 << ci);
            overlay_kind = 0;
            overlay_idx = -1;
        }
    }
    if ui.was_clicked(eid_forget) && overlay_kind == 2 && overlay_idx >= 0 && overlay_idx < pre_mems.len {
        let bit = mem_bit_for(pre_mems[overlay_idx].id);
        mem_fgt_mask = mem_fgt_mask | bit;
        overlay_kind = 0;
        overlay_idx = -1;
    }

    // Live recall / tool-use cycle
    let cycle_step: i64 = ((now_t / 3.4) as i64) % 3;
    if !rm {
        ui.request_animation_frame();
    }
    let pulse_raw = (now_t / 1.45) as f32;
    let pulse_t = pulse_raw - floor(pulse_raw);

    let mems = build_memories(mem_dis_mask, mem_fgt_mask, added_files);
    let tools = build_tools(tool_dis_mask, cat_mask);
    if overlay_kind == 2 && overlay_idx >= mems.len { overlay_kind = 0; overlay_idx = -1; }
    if overlay_kind == 3 && overlay_idx >= tools.len { overlay_kind = 0; overlay_idx = -1; }

    let active_mem_idx: i64 = if mems.len == 0 { -1 } else if cycle_step == 0 { 0 } else if cycle_step == 1 { min(1, mems.len - 1) } else { min(2, mems.len - 1) };
    let active_tool_idx: i64 = if tools.len == 0 { -1 } else if cycle_step == 0 { min(3, tools.len - 1) } else if cycle_step == 1 { min(1, tools.len - 1) } else { min(2, tools.len - 1) };

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let light_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };
    let wire_col = if p.dark { light_blue.opacity(0.55) } else { kui_ui::rgb(0x83c7fe) };
    let hot_bg = kui::pro_mix_color(card_bg, light_blue, if p.dark { 0.09 } else { 0.065 });
    let hot_border = light_blue.opacity(0.55);

    // 1. Header bar
    var mem_cnt_s: u8[..24] = [];
    if ui.chinese {
        format(mem_cnt_s, mems.len, " 条记忆");
    } else if mems.len == 1 {
        mem_cnt_s.append("1 memory");
    } else {
        format(mem_cnt_s, mems.len, " memories");
    }
    var tool_cnt_s: u8[..24] = [];
    if ui.chinese {
        format(tool_cnt_s, tools.len, " 个工具");
    } else if tools.len == 1 {
        tool_cnt_s.append("1 tool");
    } else {
        format(tool_cnt_s, tools.len, " tools");
    }

    let top_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "What Assistant knows and can reach", "智能助手的记忆与可触达工具"))
                .text_size(13.0).font_medium().text_color(p.strong).truncate()
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, mem_cnt_s).text_size(12.0).font_mono().text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, tool_cnt_s).text_size(12.0).font_mono().text_color(p.muted).whitespace_nowrap())
        );

    // 2. Central Agent Card + Mini Tool Dock
    let agent_x = (STAGE_W - AGENT_W) * 0.5;
    let agent_y = (STAGE_H - AGENT_H) * 0.5;

    var status_line: u8[..48] = [];
    if active_tool_idx >= 0 && !tools[active_tool_idx].disabled {
        if ui.chinese {
            format(status_line, "正在调用 ", tools[active_tool_idx].name);
        } else {
            format(status_line, "Using ", tools[active_tool_idx].name);
        }
    } else {
        status_line.append(kui::tr(ui, "Personal assistant", "个人工作助手"));
    }

    var mini_dock = kui_ui::div(ui).flex_row().items_center().gap(5.0);
    let dock_n = min(5, tools.len);
    for ti in 0..dock_n {
        let on = ti == active_tool_idx && !tools[ti].disabled;
        let op: f32 = if tools[ti].disabled { 0.16 } else if on { 1.0 } else { 0.42 };
        mini_dock = mini_dock.child(
            kui_ui::div(ui).opacity(op).child(kui::pro_app_tile(ui, tools[ti].app, 22.0))
        );
    }
    if tools.len > 5 {
        var extra_s: u8[..8] = [];
        format(extra_s, "+", tools.len - 5);
        mini_dock = mini_dock.child(
            kui_ui::div(ui).h(22.0).px_pad(5.0).rounded(6.0).bg(p.chip).flex_row().items_center()
                .child(kui_ui::text_el(ui, extra_s).text_size(10.0).font_medium().text_color(p.muted))
        );
    }

    let agent_btn = kui_ui::div(ui)
        .id_u64(eid_agent)
        .cursor_pointer()
        .absolute()
        .left(agent_x)
        .top(agent_y)
        .w(AGENT_W)
        .h(AGENT_H)
        .p(12.0)
        .rounded(9.0)
        .bg(card_bg)
        .hover_bg(kui::pro_mix_color(card_bg, light_blue, 0.05))
        .border_1()
        .border_color(if overlay_kind == 1 { hot_border } else { p.line_strong })
        .flex_col()
        .justify_between()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(kui::pro_agent_avatar(ui, "claude", 28.0))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Assistant", "智能助手")).text_size(13.0).font_medium().text_color(p.strong).truncate())
                        .child(kui_ui::text_el(ui, status_line).text_size(11.5).text_color(light_blue).truncate())
                )
        )
        .child(mini_dock);

    // 3. Vector Wires & Hollow Ports Canvas
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    let show_mems = min(6, mems.len);
    for slot in 0..show_mems {
        let sx = slot_x(false, slot);
        let sy = slot_y(slot);
        let hot = (slot == active_mem_idx || (overlay_kind == 2 && overlay_idx == slot)) && !mems[slot].disabled;
        var px = agent_x;
        var py = agent_y + AGENT_H * 0.38;
        var vf = false;
        if slot == 1 { py = agent_y + AGENT_H * 0.62; }
        else if slot == 2 { py = agent_y + AGENT_H * 0.18; }
        else if slot == 3 { py = agent_y + AGENT_H * 0.82; }
        else if slot == 4 { px = agent_x + AGENT_W * 0.28; py = agent_y; vf = true; }
        else if slot >= 5 { px = agent_x + AGENT_W * 0.28; py = agent_y + AGENT_H; vf = true; }
        paint_radial_wire(dl, pb, px, py, sx + CARD_W, sy + CARD_H * 0.5, vf, hot, mems[slot].disabled, wire_col, light_blue, card_bg, pulse_t, rm);
    }

    let show_tools = min(6, tools.len);
    for slot in 0..show_tools {
        let sx = slot_x(true, slot);
        let sy = slot_y(slot);
        let hot = (slot == active_tool_idx || (overlay_kind == 3 && overlay_idx == slot)) && !tools[slot].disabled;
        var px = agent_x + AGENT_W;
        var py = agent_y + AGENT_H * 0.38;
        var vf = false;
        if slot == 1 { py = agent_y + AGENT_H * 0.62; }
        else if slot == 2 { py = agent_y + AGENT_H * 0.18; }
        else if slot == 3 { py = agent_y + AGENT_H * 0.82; }
        else if slot == 4 { px = agent_x + AGENT_W * 0.72; py = agent_y; vf = true; }
        else if slot >= 5 { px = agent_x + AGENT_W * 0.72; py = agent_y + AGENT_H; vf = true; }
        paint_radial_wire(dl, pb, px, py, sx, sy + CARD_H * 0.5, vf, hot, tools[slot].disabled, wire_col, light_blue, card_bg, pulse_t, rm);
    }

    var stage = kui_ui::div(ui)
        .relative()
        .w(STAGE_W)
        .h(STAGE_H)
        .child(kui_ui::div(ui).absolute().inset_0().child(kui_ui::canvas_el(ui, STAGE_W, STAGE_H, dl.vertices)))
        .child(agent_btn);

    // Left arc memory cards
    for slot in 0..show_mems {
        let m = mems[slot];
        let meid = kui_ui::eid_index(eid_mem_base, slot);
        let hot = slot == active_mem_idx && !m.disabled;
        let open = overlay_kind == 2 && overlay_idx == slot;
        let m_txt: const u8[:] = if ui.chinese { m.text_zh } else { m.text };
        let m_src: const u8[:] = if ui.chinese { m.source_zh } else { m.source };
        let m_art: const u8[:] = if ui.chinese { m.artifact.name_zh } else { m.artifact.name };

        stage = stage.child(
            kui_ui::div(ui)
                .id_u64(meid)
                .cursor_pointer()
                .absolute()
                .left(slot_x(false, slot))
                .top(slot_y(slot))
                .w(CARD_W)
                .h(CARD_H)
                .px_pad(10.0)
                .rounded(8.0)
                .bg(if hot { hot_bg } else { card_bg })
                .hover_bg(kui::pro_mix_color(card_bg, light_blue, 0.05))
                .border_1()
                .border_color(if hot || open { hot_border } else { p.line })
                .opacity(if m.disabled { 0.42 } else { 1.0 })
                .flex_col()
                .justify_center()
                .gap(2.0)
                .child(kui_ui::text_el(ui, m_txt).text_size(12.0).font_medium().text_color(p.strong).truncate())
                .child(kui_ui::text_el(ui, m_src).text_size(10.5).text_color(p.muted).truncate())
                .child(
                    kui_ui::div(ui).mt(1.0).flex_row().items_center().gap(5.0)
                        .child(render_artifact_badge(ui, p, m.artifact))
                        .child(kui_ui::text_el(ui, m_art).text_size(10.5).text_color(p.text).truncate())
                )
        );
    }

    // Right arc tool cards
    for slot in 0..show_tools {
        let t = tools[slot];
        let teid = kui_ui::eid_index(eid_tool_base, slot);
        let hot = slot == active_tool_idx && !t.disabled;
        let open = overlay_kind == 3 && overlay_idx == slot;
        let t_acc: const u8[:] = if ui.chinese { t.access_zh } else { t.access };
        let t_note: const u8[:] = if ui.chinese { t.note_zh } else { t.note };
        let t_when: const u8[:] = if t.disabled {
            kui::tr(ui, "Off", "已停用")
        } else if hot {
            kui::tr(ui, "In use", "使用中")
        } else if ui.chinese {
            t.when_zh
        } else {
            t.when
        };

        var acc_scope: u8[..64] = [];
        format(acc_scope, t_acc, " · ", t.scope);

        stage = stage.child(
            kui_ui::div(ui)
                .id_u64(teid)
                .cursor_pointer()
                .absolute()
                .left(slot_x(true, slot))
                .top(slot_y(slot))
                .w(CARD_W)
                .h(CARD_H)
                .px_pad(10.0)
                .rounded(8.0)
                .bg(if hot { hot_bg } else { card_bg })
                .hover_bg(kui::pro_mix_color(card_bg, light_blue, 0.05))
                .border_1()
                .border_color(if hot || open { hot_border } else { p.line })
                .opacity(if t.disabled { 0.42 } else { 1.0 })
                .flex_col()
                .justify_center()
                .gap(2.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                        .child(kui::pro_app_tile(ui, t.app, 16.0))
                        .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, t.name).text_size(12.0).font_medium().text_color(p.strong).truncate()))
                        .child(kui_ui::text_el(ui, t_when).text_size(10.0).text_color(if hot { light_blue } else { p.muted }).whitespace_nowrap().flex_none())
                )
                .child(kui_ui::text_el(ui, acc_scope).text_size(10.5).text_color(p.text).truncate())
                .child(kui_ui::text_el(ui, t_note).text_size(10.5).text_color(p.muted).truncate())
        );
    }

    var outer = kui_ui::div(ui)
        .w_full()
        .max_w(STAGE_W)
        .flex_col()
        .gap(8.0)
        .child(top_bar)
        .child(stage);

    // 4. Contextual Detail / Add Panel below stage when a card or central Agent is clicked
    if overlay_kind == 1 {
        let cat_names: const u8[:][3] = ["Slack", "Google Drive", "Stripe"];
        let cat_scopes: const u8[:][3] = ["Read & post · #design-ops", "Read · Brand assets", "Read · Subscriptions"];
        let cat_apps: const u8[:][3] = ["slack", "drive", "stripe"];

        var cat_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        var any_cat = false;
        for ci in 0..3 {
            if (cat_mask & (1 << ci)) != 0 { continue; }
            any_cat = true;
            let ceid = kui_ui::eid_index(eid_cat_base, ci);
            cat_row = cat_row.child(
                kui_ui::div(ui)
                    .id_u64(ceid).cursor_pointer().px_pad(9.0).py_pad(6.0).rounded(7.0)
                    .bg(p.chip).hover_bg(p.hover).border_1().border_color(p.line)
                    .flex_none().flex_row().items_center().gap(7.0)
                    .child(kui::pro_app_tile(ui, cat_apps[ci], 22.0))
                    .child(
                        kui_ui::div(ui).flex_col()
                            .child(kui_ui::text_el(ui, cat_names[ci]).text_size(11.5).font_medium().text_color(p.strong).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, cat_scopes[ci]).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                    )
                    .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.0, p.muted))
            );
        }
        if !any_cat {
            cat_row = cat_row.child(kui_ui::text_el(ui, kui::tr(ui, "All catalog tools connected", "目录工具已全部连接")).text_size(11.5).text_color(p.muted));
        }

        outer = outer.child(
            kui_ui::div(ui)
                .w_full().p(11.0).rounded(10.0).bg(card_bg).border_1().border_color(p.line_strong)
                .flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add to Assistant", "为智能助手添加知识或工具")).text_size(12.5).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::div(ui).id_u64(eid_close).cursor_pointer().size(22.0).rounded(5.0).hover_bg(p.hover)
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_add_file).cursor_pointer().w_full().p(9.0).rounded(8.0)
                        .bg(p.chip).hover_bg(p.hover).border_1().border_color(p.line_strong)
                        .flex_row().items_center().gap(9.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Upload, 14.0, light_blue))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Drop a file to learn from", "添加文档提取新记忆")).text_size(12.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Browse sample document →", "选择示例文档导入 →")).text_size(11.5).text_color(light_blue))
                )
                .child(cat_row)
        );
    } else if overlay_kind == 2 && overlay_idx >= 0 && overlay_idx < mems.len {
        let m = mems[overlay_idx];
        let bit = mem_bit_for(m.id);
        var enabled = !m.disabled;
        let sw_el, sw_changed = kui::pro_switch(ui, "mg-mem-sw", enabled, kui::tr(ui, "Use this memory", "启用该条记忆"));
        if sw_changed {
            mem_dis_mask = mem_dis_mask ^ bit;
        }
        let m_txt: const u8[:] = if ui.chinese { m.text_zh } else { m.text };
        let m_src: const u8[:] = if ui.chinese { m.source_zh } else { m.source };
        var stats_s: u8[..48] = [];
        if ui.chinese {
            format(stats_s, "学习于 ", m.learned, " · 已使用 ", m.uses, " 次");
        } else {
            format(stats_s, "Learned ", m.learned, " · ", m.uses, " uses");
        }

        outer = outer.child(
            kui_ui::div(ui)
                .w_full().p(11.0).rounded(10.0).bg(card_bg).border_1().border_color(p.line_strong)
                .flex_col().gap(7.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                .child(kui::pro_badge(ui, m.tag, kui::ProTone.Neutral, false))
                                .child(kui_ui::text_el(ui, m_txt).text_size(12.5).font_medium().text_color(p.strong))
                        )
                        .child(
                            kui_ui::div(ui).id_u64(eid_close).cursor_pointer().size(22.0).rounded(5.0).hover_bg(p.hover)
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(render_artifact_badge(ui, p, m.artifact))
                                .child(kui_ui::text_el(ui, m_src).text_size(11.5).text_color(p.text))
                                .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                                .child(kui_ui::text_el(ui, stats_s).text_size(11.0).text_color(p.muted))
                        )
                        .child(
                            kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0)
                                .child(sw_el)
                                .child(
                                    kui_ui::div(ui).id_u64(eid_forget).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.5)
                                        .bg(p.red_soft).hover_bg(p.red.opacity(0.24)).border_1().border_color(p.red.opacity(0.30))
                                        .flex_none().flex_row().items_center().gap(4.0)
                                        .child(kui::pro_icon(ui, kui::ProIcon.Trash, 11.5, p.red_ink))
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Forget", "遗忘")).text_size(11.5).font_medium().text_color(p.red_ink).whitespace_nowrap())
                                )
                        )
                )
        );
    } else if overlay_kind == 3 && overlay_idx >= 0 && overlay_idx < tools.len {
        let t = tools[overlay_idx];
        var enabled = !t.disabled;
        let sw_el, sw_changed = kui::pro_switch(ui, "mg-tool-sw", enabled, kui::tr(ui, "Allow tool access", "允许访问此工具"));
        if sw_changed {
            tool_dis_mask = tool_dis_mask ^ (1 << overlay_idx);
        }
        let t_acc: const u8[:] = if ui.chinese { t.access_zh } else { t.access };
        let t_note: const u8[:] = if ui.chinese { t.note_zh } else { t.note };
        var calls_s: u8[..48] = [];
        if ui.chinese {
            format(calls_s, "累计调用 ", t.calls, " 次 · ", t.when_zh);
        } else {
            format(calls_s, t.calls, " calls · ", t.when);
        }

        outer = outer.child(
            kui_ui::div(ui)
                .w_full().p(11.0).rounded(10.0).bg(card_bg).border_1().border_color(p.line_strong)
                .flex_col().gap(7.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                                .child(kui::pro_app_tile(ui, t.app, 22.0))
                                .child(kui_ui::text_el(ui, t.name).text_size(12.5).font_medium().text_color(p.strong))
                                .child(kui_ui::text_el(ui, t_acc).text_size(11.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, t.scope).text_size(11.5).font_mono().text_color(p.text))
                        )
                        .child(
                            kui_ui::div(ui).id_u64(eid_close).cursor_pointer().size(22.0).rounded(5.0).hover_bg(p.hover)
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(kui_ui::text_el(ui, t_note).text_size(11.5).text_color(p.text))
                                .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                                .child(kui_ui::text_el(ui, calls_s).text_size(11.0).text_color(p.muted))
                        )
                        .child(sw_el)
                )
        );
    }

    // Save retained state
    {
        let s1 .= ui.state_of(eid_s1);
        s1.int_val = (mem_dis_mask & 0xff) | ((mem_fgt_mask & 0xff) << 8) | ((added_files & 0xff) << 16);
        s1.float_val = overlay_kind;
        s1.float_val2 = overlay_idx;
    }
    {
        let s2 .= ui.state_of(eid_s2);
        s2.int_val = (tool_dis_mask & 0x3ff) | ((cat_mask & 0x3f) << 10);
    }

    kui_ui::div(ui)
        .w_full()
        .max_h(486.0)
        .overflow_y_scroll()
        .flex_row()
        .justify_center()
        .child(outer)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_memory_graph(ui, "story-memory-graph")
}
