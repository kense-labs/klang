// StarterPrompts (PromptShelf) — Curated conversation starters with category filter, shuffle & live composer.
// Direct pure-K port of upstream KUI `registry/src/components/starter_prompts.rs`
// and `apps/story/src/family_story/operations.rs` ("starter-prompts").

namespace kui_starter_prompts;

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

struct Prompt {
    group: const u8[:],
    app: const u8[:],
    title: const u8[:],
    detail: const u8[:],
    text: const u8[:],
}

struct PromptSent {
    text: u8[..256],
}

struct PromptShelf {
    id_str: const u8[:],
    greeting: const u8[:],
    model: const u8[:],
    filter: i64 = 0,     // 0=All, 1=Write, 2=Code, 3=Analyze, 4=Plan
    offset: i64 = 0,
    selected: i64 = -1,
    sent: bool = false,
}

fn new(id: const u8[:] = "starter-prompts") -> PromptShelf {
    PromptShelf {
        id_str: id,
        greeting: "",
        model: "Claude Opus 5.5",
        filter: 0,
        offset: 0,
        selected: -1,
        sent: false,
    }
}

fn prompt_brand(app: const u8[:]) -> kui::BrandMark, bool {
    kui::infer_app_brand(app)
}

fn render(st: PromptShelf&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pp = kui::pro_palette();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_eid = kui_ui::eid_child(base, "draft");
    let sent_eid = kui_ui::eid_child(base, "sent-text");

    let g_write = kui::tr(ui, "Write", "写作");
    let g_code = kui::tr(ui, "Code", "代码");
    let g_analyze = kui::tr(ui, "Analyze", "分析");
    let g_plan = kui::tr(ui, "Plan", "计划");

    let prompts: Prompt[5] = [
        Prompt {
            group: g_write,
            app: "Gmail",
            title: kui::tr(ui, "Reply to the launch thread", "回复发布邮件"),
            detail: kui::tr(ui, "Confirm the new launch date", "确认新的发布日期"),
            text: kui::tr(ui, "Reply to the launch thread. Confirm the new launch date.", "回复发布邮件。确认新的发布日期。"),
        },
        Prompt {
            group: g_code,
            app: "GitHub",
            title: kui::tr(ui, "Review the latest PR", "评审最近的 PR"),
            detail: kui::tr(ui, "Find risky changes and missing tests", "查找风险改动和遗漏测试"),
            text: kui::tr(ui, "Review the latest PR. Find risky changes and missing tests.", "评审最近的 PR。查找风险改动和遗漏测试。"),
        },
        Prompt {
            group: g_analyze,
            app: "Notion",
            title: kui::tr(ui, "Find interview themes", "梳理访谈主题"),
            detail: kui::tr(ui, "Summarize the research notes", "总结研究笔记"),
            text: kui::tr(ui, "Find interview themes. Summarize the research notes.", "梳理访谈主题。总结研究笔记。"),
        },
        Prompt {
            group: g_plan,
            app: "Linear",
            title: kui::tr(ui, "Plan the next sprint", "规划下个迭代"),
            detail: kui::tr(ui, "Fit the backlog into capacity", "按团队容量分配待办"),
            text: kui::tr(ui, "Plan the next sprint. Fit the backlog into capacity.", "规划下个迭代。按团队容量分配待办。"),
        },
        Prompt {
            group: g_write,
            app: "Google Meet",
            title: kui::tr(ui, "Prepare meeting notes", "准备会议记录"),
            detail: kui::tr(ui, "Draft an agenda with decisions", "拟定包含决策事项的议程"),
            text: kui::tr(ui, "Prepare meeting notes. Draft an agenda with decisions.", "准备会议记录。拟定包含决策事项的议程。"),
        },
    ];
    let p_groups: i64[5] = [1, 2, 3, 4, 1];

    // Group filter buttons + Shuffle
    let group_labels: const u8[:][5] = [
        kui::tr(ui, "All", "全部"),
        g_write,
        g_code,
        g_analyze,
        g_plan,
    ];
    var controls_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
    for gi in 0..5 {
        let gid = kui_ui::eid_index(base, 10 + gi);
        if ui.was_clicked(gid) && st.filter != gi {
            st.filter = gi;
            st.offset = 0;
        }
        let act = st.filter == gi;
        controls_row = controls_row.child(
            kui_ui::div(ui)
                .id_u64(gid)
                .role(kgpui::Role.Button)
                .aria_label(group_labels[gi])
                .tab_index(0)
                .h(30.0)
                .px_pad(11.0)
                .flex_none()
                .rounded(r)
                .bg(if act { p.bright } else { p.stage })
                .border_1()
                .border_color(if act { p.bright } else { p.line })
                .when(!act) { it.hover_bg(p.hover) }
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, group_labels[gi])
                        .text_size(12.5)
                        .font_medium()
                        .text_color(if act { p.inverse } else { p.ink })
                        .whitespace_nowrap()
                )
        );
    }

    let shuf_id = kui_ui::eid_index(base, 18);
    if ui.was_clicked(shuf_id) {
        st.offset = (st.offset + 1) % 5;
    }
    controls_row = controls_row.child(
        kui_ui::div(ui)
            .id_u64(shuf_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Shuffle", "换一组"))
            .tab_index(0)
            .h(30.0)
            .px_pad(11.0)
            .flex_none()
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .hover_bg(p.hover)
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.5, p.secondary))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Shuffle", "换一组"))
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            )
    );

    // Collect filtered prompt indices, rotated by offset (up to 4 shown)
    var matched: i64[5] = [0, 1, 2, 3, 4];
    var matched_n: i64 = 0;
    for i in 0..5 {
        if st.filter == 0 || p_groups[i] == st.filter {
            matched[matched_n] = i;
            matched_n += 1;
        }
    }
    let shown_n: i64 = min(4, matched_n);
    var ordered: i64[4] = [0, 0, 0, 0];
    if matched_n > 0 {
        for i in 0..shown_n {
            ordered[i] = matched[(i + st.offset) % matched_n];
        }
    }

    let available = max(280.0, min(640.0, ui.viewport_w - 80.0));
    let cols: i64 = if available > 500.0 { 2 } else { 1 };
    let num_rows: i64 = (shown_n + cols - 1) / cols;

    var grid = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    for ri in 0..num_rows {
        var row_el = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0);
        for ci in 0..cols {
            let slot: i64 = ri * cols + ci;
            if slot < shown_n {
                let pi = ordered[slot];
                let pr = prompts[pi];
                let cid = kui_ui::eid_index(base, 30 + pi);
                if ui.was_clicked(cid) {
                    st.selected = pi;
                    st.sent = false;
                    ui.write_text_state(draft_eid, pr.text);
                }
                let is_sel = st.selected == pi;
                let bm, has_bm = prompt_brand(pr.app);

                var header = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0);
                if has_bm {
                    header = header.child(kui::brand_mark_el(ui, bm, 15.0, p.ink));
                }
                header = header
                    .child(kui::pro_badge(ui, pr.group, kui::ProTone.Neutral, false))
                    .child(
                        kui_ui::text_el(ui, pr.app)
                            .text_size(12.0)
                            .text_color(p.secondary)
                            .whitespace_nowrap()
                    );

                row_el = row_el.child(
                    kui_ui::div(ui)
                        .id_u64(cid)
                        .role(kgpui::Role.Button)
                        .aria_label(pr.title)
                        .tab_index(0)
                        .flex_1()
                        .min_w(0.0)
                        .p(12.0)
                        .rounded(r)
                        .bg(if is_sel { pp.select } else { p.panel })
                        .hover_bg(p.hover)
                        .border_1()
                        .border_color(if is_sel { p.bright } else { p.line })
                        .flex_col()
                        .items_start()
                        .gap(5.0)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(header)
                        .child(
                            kui_ui::text_el(ui, pr.title)
                                .text_size(13.5)
                                .font_semibold()
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(ui, pr.detail)
                                .text_size(12.0)
                                .text_color(p.secondary)
                        )
                );
            }
        }
        grid = grid.child(row_el);
    }

    // Handle keyboard text input when draft box is focused
    var draft_buf = ui.read_text_state(draft_eid, "");
    if ui.was_clicked(draft_eid) {
        ui.set_focus(draft_eid, false);
    }
    if ui.is_focused(draft_eid) {
        var changed = false;
        for ev in ui.events {
            match ev.kind {
                TextInput => {
                    if ev.codepoint >= 32 && ev.codepoint < 127 && draft_buf.len < 240 {
                        draft_buf.push(ev.codepoint as u8);
                        changed = true;
                    }
                },
                KeyDown => {
                    let kname = ui.event_key_name(ev);
                    if kname == "backspace" && draft_buf.len > 0 {
                        draft_buf.resize(draft_buf.len - 1);
                        changed = true;
                    } else if kname == "enter" && draft_buf.len > 0 {
                        ui.write_text_state(sent_eid, draft_buf);
                        draft_buf.resize(0);
                        st.sent = true;
                        st.selected = -1;
                        changed = true;
                    }
                },
                _ => {},
            }
        }
        if changed {
            ui.write_text_state(draft_eid, draft_buf);
        }
    }

    let send_id = kui_ui::eid_index(base, 60);
    if ui.was_clicked(send_id) && draft_buf.len > 0 {
        ui.write_text_state(sent_eid, draft_buf);
        draft_buf.resize(0);
        ui.write_text_state(draft_eid, draft_buf);
        st.sent = true;
        st.selected = -1;
    }

    let has_draft = draft_buf.len > 0;
    let placeholder = kui::tr(ui, "Write your own prompt", "输入你的问题");
    let shown_draft: const u8[:] = if has_draft { draft_buf } else { placeholder };

    let composer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(draft_eid)
                .role(kgpui::Role.TextInput)
                .aria_label(placeholder)
                .tab_index(0)
                .flex_1()
                .min_w(0.0)
                .min_h(38.0)
                .px_pad(12.0)
                .py_pad(8.0)
                .rounded(r)
                .bg(p.stage)
                .border_1()
                .border_color(if ui.is_focused(draft_eid) || has_draft { p.bright.opacity(0.65) } else { p.line })
                .flex_row()
                .items_center()
                .cursor_text()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, shown_draft)
                        .text_size(13.0)
                        .text_color(if has_draft { p.ink } else { p.faint })
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(send_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Send", "发送"))
                .tab_index(0)
                .h(38.0)
                .px_pad(14.0)
                .flex_none()
                .rounded(r)
                .bg(if has_draft { p.bright } else { pp.chip })
                .flex_row()
                .items_center()
                .justify_center()
                .gap(5.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.ArrowUp, 13.0, if has_draft { p.inverse } else { p.faint }))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Send", "发送"))
                        .text_size(12.5)
                        .font_medium()
                        .text_color(if has_draft { p.inverse } else { p.faint })
                        .whitespace_nowrap()
                )
        );

    let greeting_text: const u8[:] = if st.greeting.len > 0 {
        st.greeting
    } else {
        kui::tr(ui, "What are we working on, Maya?", "Maya，今天想做些什么？")
    };

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(available)
        .p(20.0)
        .flex_col()
        .gap(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(4.0)
                .child(kui_ui::text_el(ui, greeting_text).text_size(20.0).font_semibold().text_color(p.ink))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Choose a starter or write your own.", "选一个起点，或自己输入问题。"))
                        .text_size(12.5)
                        .text_color(p.secondary)
                )
        )
        .child(controls_row)
        .child(grid)
        .child(composer);

    if st.model.len > 0 {
        let mbm, has_mbm = kui::infer_app_brand(st.model);
        var model_row = kui_ui::div(ui).flex_row().items_center().gap(6.0);
        if has_mbm {
            model_row = model_row.child(kui::brand_mark_el(ui, mbm, 14.0, p.ink));
        }
        model_row = model_row.child(kui_ui::text_el(ui, st.model).text_size(12.0).text_color(p.secondary));
        card = card.child(model_row);
    }

    let sent_buf = ui.read_text_state(sent_eid, "");
    if st.sent && sent_buf.len > 0 {
        var note_buf: u8[..256] = [];
        note_buf.append(kui::tr(ui, "Sent", "已发送"));
        note_buf.append(" · ");
        let rem = 250 - note_buf.len;
        let copy_n = min(rem, sent_buf.len);
        if copy_n > 0 { note_buf.append(sent_buf[0..copy_n]); }
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .px_pad(10.0)
                .py_pad(6.0)
                .rounded(r)
                .bg(pp.green_soft)
                .child(kui::glyph_icon(ui, kui::Glyph.Check, 12.0, pp.green_ink))
                .child(kui_ui::text_el(ui, note_buf).text_size(12.0).text_color(pp.green_ink))
        );
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:starter-prompts");
    var filt: i64 = 0;
    var off: i64 = 0;
    var sel: i64 = -1;
    var sent: bool = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.bool_val = false;
        }
        filt = r.int_val % 10;
        off = (r.int_val / 10) % 10;
        sel = ((r.int_val / 100) % 10) - 1;
        sent = r.bool_val;
    }
    var st = PromptShelf {
        id_str: "starter-prompts",
        greeting: "",
        model: "Claude Opus 5.5",
        filter: filt,
        offset: off,
        selected: sel,
        sent: sent,
    };
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.int_val = (st.selected + 1) * 100 + st.offset * 10 + st.filter;
        r.bool_val = st.sent;
    }
    el
}
