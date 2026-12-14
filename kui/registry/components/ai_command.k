// AiCommand (CommandDesk) — Choose and run workspace commands or switch to Ask AI mode.
// Direct pure-K port of upstream KUI `registry/src/components/ai_command.rs`
// and `apps/story/src/family_story/operations.rs` ("ai-command").

namespace kui_ai_command;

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
import primitives.ops_surface;
import components.pro_chrome;

struct Command {
    id: const u8[:],
    label: const u8[:],
    section: const u8[:],
    hint: const u8[:],
}

enum CommandEvent {
    Open,
    Ask,
    Cancel,
}

struct CommandDesk {
    id_str: const u8[:],
    model: const u8[:],
    ai: bool = false,
    cursor: i64 = 0,
    waiting: bool = false,
    failed: bool = false,
    fail_next: bool = false,
    answered: bool = false,
    selected_cmd: i64 = -1,
    ask_start: f64 = -1.0,
}

fn new(id: const u8[:] = "ai-command") -> CommandDesk {
    CommandDesk {
        id_str: id,
        model: "Claude Sonnet 5.5",
        ai: false,
        cursor: 0,
        waiting: false,
        failed: false,
        fail_next: false,
        answered: false,
        selected_cmd: -1,
        ask_start: -1.0,
    }
}

fn render(st: CommandDesk&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pp = kui::pro_palette();
    let rm = kui::disabled_motion();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let query_eid = kui_ui::eid_child(base, "query");

    let s_pages = kui::tr(ui, "Pages", "页面");
    let s_actions = kui::tr(ui, "Actions", "操作");
    let s_apps = kui::tr(ui, "Connected apps", "已连接应用");

    let commands: Command[7] = [
        Command { id: "dashboard", label: kui::tr(ui, "Dashboard", "仪表盘"),              section: s_pages,   hint: "G D" },
        Command { id: "invoices",  label: kui::tr(ui, "Invoices", "发票"),                 section: s_pages,   hint: "G I" },
        Command { id: "customers", label: kui::tr(ui, "Customers", "客户"),                section: s_pages,   hint: "G C" },
        Command { id: "create",    label: kui::tr(ui, "Create invoice", "创建发票"),       section: s_actions, hint: "C" },
        Command { id: "invite",    label: kui::tr(ui, "Invite teammate", "邀请成员"),      section: s_actions, hint: "⌘ ⇧ I" },
        Command { id: "linear",    label: kui::tr(ui, "Search Linear issues", "搜索 Linear 问题"), section: s_apps, hint: "Linear" },
        Command { id: "notion",    label: kui::tr(ui, "Open the wiki", "打开团队文档"),     section: s_apps,    hint: "Notion" },
    ];

    let search_btn_id = kui_ui::eid_index(base, 1);
    let ai_btn_id = kui_ui::eid_index(base, 2);
    let ask_btn_id = kui_ui::eid_index(base, 3);
    let fail_opt_id = kui_ui::eid_index(base, 4);

    if ui.was_clicked(search_btn_id) {
        st.ai = false;
        st.waiting = false;
    }
    if ui.was_clicked(ai_btn_id) {
        st.ai = true;
    }
    if ui.was_clicked(fail_opt_id) {
        st.fail_next = !st.fail_next;
    }

    // Handle editable search/prompt query
    var query_buf = ui.read_text_state(query_eid, "");
    if ui.was_clicked(query_eid) {
        ui.set_focus(query_eid, false);
    }
    if ui.is_focused(query_eid) {
        var changed = false;
        for ev in ui.events {
            match ev.kind {
                TextInput => {
                    if ev.codepoint >= 32 && ev.codepoint < 127 && query_buf.len < 160 {
                        query_buf.push(ev.codepoint as u8);
                        changed = true;
                    }
                },
                KeyDown => {
                    let kn = ui.event_key_name(ev);
                    if kn == "backspace" && query_buf.len > 0 {
                        query_buf.resize(query_buf.len - 1);
                        changed = true;
                    } else if kn == "tab" {
                        st.ai = !st.ai;
                    } else if kn == "down" {
                        st.cursor = min(6, st.cursor + 1);
                    } else if kn == "up" {
                        st.cursor = max(0, st.cursor - 1);
                    } else if kn == "enter" && st.ai {
                        if st.fail_next {
                            st.fail_next = false;
                            st.failed = true;
                            st.waiting = false;
                        } else {
                            st.failed = false;
                            st.waiting = !rm;
                            st.answered = rm;
                            st.ask_start = kui_ui::now_secs();
                        }
                    }
                },
                _ => {},
            }
        }
        if changed {
            st.cursor = 0;
            ui.write_text_state(query_eid, query_buf);
        }
    }

    if ui.was_clicked(ask_btn_id) {
        if query_buf.len == 0 {
            query_buf.append(kui::tr(ui, "Q4 invoice status", "第四季度发票状态"));
            ui.write_text_state(query_eid, query_buf);
        }
        if st.fail_next {
            st.fail_next = false;
            st.failed = true;
            st.waiting = false;
            st.answered = false;
        } else {
            st.failed = false;
            st.waiting = !rm;
            st.answered = rm;
            st.ask_start = kui_ui::now_secs();
        }
    }

    // Advance AI answer streaming simulation
    var stream_frac: f32 = 1.0;
    if st.waiting {
        if rm || st.ask_start < 0.0 {
            st.waiting = false;
            st.answered = true;
        } else {
            let dt = max(0.0, (kui_ui::now_secs() - st.ask_start) as f32);
            stream_frac = kui_ui::clamp01(dt / 0.65);
            if dt >= 0.65 {
                st.waiting = false;
                st.answered = true;
            } else {
                ui.request_animation_frame();
            }
        }
    }

    // Filter commands
    var filtered: i64[7] = [0, 1, 2, 3, 4, 5, 6];
    var filt_n: i64 = 0;
    for i in 0..7 {
        let c = commands[i];
        if query_buf.len == 0 || kui::contains_ci(c.label, query_buf) || kui::contains_ci(c.section, query_buf) || kui::contains_ci(c.id, query_buf) {
            filtered[filt_n] = i;
            filt_n += 1;
        }
    }

    for pos in 0..filt_n {
        let ci = filtered[pos];
        let cid = kui_ui::eid_index(base, 20 + ci);
        if ui.was_clicked(cid) {
            st.cursor = pos;
            st.selected_cmd = ci;
        }
    }

    // Header search/ask bar
    let placeholder = kui::tr(ui, "Search or ask a question…", "搜索或提问…");
    let shown_q: const u8[:] = if query_buf.len > 0 { query_buf } else { placeholder };

    let top_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(kui::glyph_icon(ui, kui::Glyph.Search, 16.0, p.secondary))
        .child(
            kui_ui::div(ui)
                .id_u64(query_eid)
                .role(kgpui::Role.TextInput)
                .aria_label(placeholder)
                .tab_index(0)
                .flex_1()
                .min_w(140.0)
                .h(34.0)
                .px_pad(10.0)
                .rounded(radius)
                .bg(p.stage)
                .border_1()
                .border_color(if ui.is_focused(query_eid) { p.bright.opacity(0.65) } else { p.line })
                .flex_row()
                .items_center()
                .cursor_text()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, shown_q).text_size(13.0).text_color(if query_buf.len > 0 { p.ink } else { p.faint }).truncate())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(search_btn_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Search", "搜索")).tab_index(0)
                .h(30.0).px_pad(10.0).flex_none().rounded(radius)
                .bg(if !st.ai { p.bright } else { p.panel })
                .when(st.ai) { it.hover_bg(p.hover) }
                .border_1().border_color(if !st.ai { p.bright } else { p.line })
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Search", "搜索")).text_size(12.0).font_medium().text_color(if !st.ai { p.inverse } else { p.ink }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(ai_btn_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Ask AI", "向 AI 提问")).tab_index(0)
                .h(30.0).px_pad(10.0).flex_none().rounded(radius)
                .bg(if st.ai { p.bright } else { p.panel })
                .when(!st.ai) { it.hover_bg(p.hover) }
                .border_1().border_color(if st.ai { p.bright } else { p.line })
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Ask AI", "向 AI 提问")).text_size(12.0).font_medium().text_color(if st.ai { p.inverse } else { p.ink }).whitespace_nowrap())
        );

    // Body pane: Search commands list OR Ask AI pane
    var body = kui_ui::div(ui).w_full().min_h(260.0).flex_col().gap(4.0);
    if st.ai {
        let status_lbl = if st.failed {
            kui::tr(ui, "Request failed", "请求失败")
        } else if st.waiting {
            kui::tr(ui, "Generating…", "生成中…")
        } else {
            kui::tr(ui, "Ask about your workspace", "询问工作区相关问题")
        };
        body = body.child(kui_ui::text_el(ui, status_lbl).text_size(12.0).text_color(if st.failed { p.danger } else { p.secondary }));

        if st.answered || st.waiting {
            var ans_buf: u8[..256] = [];
            ans_buf.append(kui::tr(ui, "Sample workspace summary for", "工作区样例摘要"));
            ans_buf.append(" “");
            if query_buf.len > 0 {
                let copy_n = min(140, query_buf.len);
                ans_buf.append(query_buf[0..copy_n]);
            } else {
                ans_buf.append(kui::tr(ui, "Q4 invoice status", "第四季度发票状态"));
            }
            ans_buf.append("”.");
            let show_len = if st.waiting { max(1, round(ans_buf.len * stream_frac) as i64) } else { ans_buf.len };
            body = body.child(
                kui_ui::div(ui)
                    .w_full()
                    .p(12.0)
                    .rounded(radius)
                    .bg(p.stage)
                    .child(kui_ui::text_el(ui, ans_buf[0..min(ans_buf.len, show_len)]).text_size(13.5).line_height(21.0).text_color(p.ink))
            );
        }

        let ask_lbl = if st.failed { kui::tr(ui, "Retry", "重试") } else { kui::tr(ui, "Ask", "提问") };
        body = body.child(
            kui_ui::div(ui)
                .pt(6.0)
                .flex_row()
                .child(
                    kui_ui::div(ui)
                        .id_u64(ask_btn_id).role(kgpui::Role.Button).aria_label(ask_lbl).tab_index(0)
                        .h(32.0).px_pad(14.0).flex_none().rounded(radius).bg(p.bright)
                        .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, ask_lbl).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
                )
        );
    } else {
        if filt_n == 0 {
            body = body.child(kui_ui::text_el(ui, kui::tr(ui, "No commands found", "未找到命令")).text_size(12.5).text_color(p.secondary));
        } else {
            var last_sec: const u8[:] = "";
            for pos in 0..filt_n {
                let ci = filtered[pos];
                let c = commands[ci];
                if c.section != last_sec {
                    last_sec = c.section;
                    body = body.child(
                        kui_ui::div(ui)
                            .pt(if pos == 0 { 0.0 } else { 6.0 })
                            .pb(2.0)
                            .px_pad(6.0)
                            .child(kui_ui::text_el(ui, c.section).text_size(11.5).font_medium().text_color(p.secondary))
                    );
                }
                let cid = kui_ui::eid_index(base, 20 + ci);
                let is_cur = st.cursor == pos;
                body = body.child(
                    kui_ui::div(ui)
                        .id_u64(cid)
                        .role(kgpui::Role.MenuItem)
                        .aria_label(c.label)
                        .tab_index(0)
                        .w_full()
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .bg(if is_cur { p.stage } else { kgpui::transparent_black() })
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, c.label).text_size(13.0).text_color(p.ink).truncate()))
                        .child(kui_ui::text_el(ui, c.hint).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                );
            }
        }
    }

    // Footer bar
    let mbm, has_mbm = kui::infer_app_brand(st.model);
    var m_foot = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if has_mbm {
        m_foot = m_foot.child(kui::brand_mark_el(ui, mbm, 14.0, p.ink));
    }
    m_foot = m_foot.child(kui_ui::text_el(ui, st.model).text_size(11.5).text_color(p.secondary).whitespace_nowrap());

    let footer = kui_ui::div(ui)
        .w_full()
        .pt(6.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(m_foot)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "↑↓ Navigate · ↵ Open · Tab Ask AI", "↑↓ 选择 · ↵ 打开 · Tab 切换 AI"))
                .text_size(11.5)
                .text_color(p.secondary)
                .whitespace_nowrap()
        );

    let card = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(540.0)
        .p(16.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(10.0)
        .child(top_bar)
        .child(kui::ops_divider(ui))
        .child(body)
        .child(footer);

    var wrap = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(fail_opt_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Fail next request", "模拟请求失败"))
                .tab_index(0)
                .h(30.0)
                .px_pad(11.0)
                .rounded(radius)
                .bg(if st.fail_next { pp.red_soft } else { p.panel })
                .hover_bg(p.hover)
                .border_1()
                .border_color(if st.fail_next { p.danger.opacity(0.45) } else { p.line })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Fail next request", "模拟请求失败")).text_size(12.0).font_medium().text_color(if st.fail_next { pp.red_ink } else { p.ink }).whitespace_nowrap())
        );

    if st.selected_cmd >= 0 && st.selected_cmd < 7 {
        var sel_buf: u8[..64] = [];
        sel_buf.append(kui::tr(ui, "Selected action", "已选操作"));
        sel_buf.append(" · ");
        sel_buf.append(commands[st.selected_cmd].id);
        wrap = wrap.child(kui_ui::text_el(ui, sel_buf).text_size(12.0).text_color(p.secondary));
    }
    wrap
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:ai-command");
    let sid_clk = kui_ui::eid_child(sid, "clk");
    var ai: bool = false;
    var cur: i64 = 0;
    var wait: bool = false;
    var fail: bool = false;
    var fail_next: bool = false;
    var ans: bool = false;
    var sel_cmd: i64 = -1;
    var a_start: f64 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        cur = v % 10;
        sel_cmd = ((v / 10) % 10) - 1;
        let flags = v / 100;
        ai = (flags & 1) != 0;
        wait = (flags & 2) != 0;
        fail = (flags & 4) != 0;
        fail_next = (flags & 8) != 0;
        ans = (flags & 16) != 0;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized { rc.initialized = true; rc.clock.start_secs = -1.0; }
        a_start = rc.clock.start_secs;
    }

    var st = CommandDesk {
        id_str: "ai-command",
        model: "Claude Sonnet 5.5",
        ai: ai,
        cursor: cur,
        waiting: wait,
        failed: fail,
        fail_next: fail_next,
        answered: ans,
        selected_cmd: sel_cmd,
        ask_start: a_start,
    };
    let el = st.render(ui);

    {
        let r .= ui.state_of(sid);
        var flags: i64 = 0;
        if st.ai { flags |= 1; }
        if st.waiting { flags |= 2; }
        if st.failed { flags |= 4; }
        if st.fail_next { flags |= 8; }
        if st.answered { flags |= 16; }
        r.int_val = st.cursor + (st.selected_cmd + 1) * 10 + flags * 100;
    }
    {
        let rc .= ui.state_of(sid_clk);
        rc.clock.start_secs = st.ask_start;
    }
    el
}
