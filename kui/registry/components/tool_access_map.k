// ToolAccessMap — Multi-agent radial/hub tool access map with live elbow beams,
// failure badges, and per-tool call history & live replay inspector.
// Source-level 1:1 port of KUI registry/src/components/tool_access_map.rs.

namespace kui_tool_access_map;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let HUB_MARK_SVG: const u8[:] = "<path d=\"M8.4 12H4.2M15.6 12h4.2M12 8.4V4.5M12 15.6v3.9\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" opacity=\"0.5\"/><rect x=\"7.8\" y=\"7.8\" width=\"8.4\" height=\"8.4\" rx=\"2.2\" fill=\"currentColor\"/><circle cx=\"3.2\" cy=\"12\" r=\"2\" fill=\"currentColor\"/><circle cx=\"20.8\" cy=\"12\" r=\"2\" fill=\"currentColor\"/>";

enum AccessRunStatus {
    Queued,
    Running,
    Waiting,
    Done,
    Failed,
}

enum ToolStand {
    NoAccess,
    Idle,
    Used,
    ActiveNow,
    Failed,
}

struct AgentDef {
    name_en: const u8[:],
    name_zh: const u8[:],
    model: const u8[:],
    status: AccessRunStatus,
    task_en: const u8[:],
    task_zh: const u8[:],
}

struct ToolDef {
    id: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    desc: const u8[:],
}

struct CallRec {
    status: AccessRunStatus,
    input_compact: const u8[:],
    input_full: const u8[:],
    output_full: const u8[:],
    at: const u8[:],
    dur_lbl: const u8[:],
    replay: bool,
}

struct State {
    id_str: const u8[:],
    active_agent: i64 = 1,   // 0=Researcher, 1=Coder, 2=Writer, 3=Analyst
    open_tool: i64 = -1,     // -1=map view, 0..8=drawer open
    selected_call: i64 = 0,
    replay_count: i64 = 0,   // 0..3 replayed calls for current open tool
    replay_started: f64 = 0.0,
    toast_until: f64 = 0.0,
}

fn agent_def(a: i64) -> AgentDef {
    if a == 0 {
        return AgentDef {
            name_en: "Researcher", name_zh: "调研代理", model: "Claude Opus 4.6",
            status: AccessRunStatus.Done,
            task_en: "Audit checkout docs and collect Stripe Billing webhook edge cases",
            task_zh: "梳理结账文档并汇总 Stripe 订阅回调边界情况",
        };
    }
    if a == 1 {
        return AgentDef {
            name_en: "Coder", name_zh: "编码代理", model: "GPT-5.4",
            status: AccessRunStatus.Running,
            task_en: "Build the pricing page and wire up checkout",
            task_zh: "构建新定价页面并接入结账流程",
        };
    }
    if a == 2 {
        return AgentDef {
            name_en: "Writer", name_zh: "撰写代理", model: "Claude Sonnet 4.5",
            status: AccessRunStatus.Waiting,
            task_en: "Draft changelog and customer announcement for #launch-review",
            task_zh: "起草更新日志与客户发布公告并提交 #launch-review",
        };
    }
    AgentDef {
        name_en: "Analyst", name_zh: "分析代理", model: "Gemini 2.5 Pro",
        status: AccessRunStatus.Failed,
        task_en: "Join Stripe trial conversions with HubSpot enterprise deals",
        task_zh: "关联分析 Stripe 试用转化与 HubSpot 企业商机",
    }
}

fn tool_def(t: i64) -> ToolDef {
    if t == 0 { return ToolDef { id: "github", name_en: "GitHub", name_zh: "GitHub", desc: "Branches, pull requests, and repository commits" }; }
    if t == 1 { return ToolDef { id: "terminal", name_en: "Terminal", name_zh: "终端", desc: "Sandboxed workspace shell commands" }; }
    if t == 2 { return ToolDef { id: "stripe", name_en: "Stripe", name_zh: "Stripe", desc: "Prices, products, and checkout test sessions" }; }
    if t == 3 { return ToolDef { id: "figma", name_en: "Figma", name_zh: "Figma", desc: "Design tokens and component frame specs" }; }
    if t == 4 { return ToolDef { id: "database", name_en: "Database", name_zh: "数据库", desc: "Read-only staging SQL queries" }; }
    if t == 5 { return ToolDef { id: "web", name_en: "Web search", name_zh: "网页检索", desc: "Live documentation and package lookups" }; }
    if t == 6 { return ToolDef { id: "notion", name_en: "Notion", name_zh: "Notion", desc: "Product specs and launch checklists" }; }
    if t == 7 { return ToolDef { id: "slack", name_en: "Slack", name_zh: "Slack", desc: "Channel updates and review pings" }; }
    ToolDef { id: "hubspot", name_en: "HubSpot", name_zh: "HubSpot", desc: "Enterprise pipeline and account records" }
}

fn tool_stand(agent_idx: i64, tool_idx: i64) -> ToolStand {
    // 0:GitHub 1:Terminal 2:Stripe 3:Figma 4:Database | 5:Web 6:Notion 7:Slack 8:HubSpot
    if agent_idx == 0 {
        if tool_idx == 5 || tool_idx == 6 { return ToolStand.Used; }
        if tool_idx == 0 || tool_idx == 3 { return ToolStand.Idle; }
        return ToolStand.NoAccess;
    }
    if agent_idx == 1 {
        if tool_idx == 1 { return ToolStand.ActiveNow; }
        if tool_idx == 4 { return ToolStand.Failed; }
        if tool_idx == 0 || tool_idx == 2 || tool_idx == 3 { return ToolStand.Used; }
        if tool_idx == 5 { return ToolStand.Idle; }
        return ToolStand.NoAccess;
    }
    if agent_idx == 2 {
        if tool_idx == 6 || tool_idx == 7 { return ToolStand.Used; }
        if tool_idx == 3 { return ToolStand.Idle; }
        return ToolStand.NoAccess;
    }
    if tool_idx == 4 { return ToolStand.Used; }
    if tool_idx == 8 { return ToolStand.Failed; }
    if tool_idx == 2 { return ToolStand.Idle; }
    ToolStand.NoAccess
}

fn base_call_count(agent_idx: i64, tool_idx: i64) -> i64 {
    if agent_idx == 0 {
        if tool_idx == 5 { return 2; }
        if tool_idx == 6 { return 1; }
        return 0;
    }
    if agent_idx == 1 {
        if tool_idx == 0 || tool_idx == 1 { return 2; }
        if tool_idx == 2 || tool_idx == 3 || tool_idx == 4 { return 1; }
        return 0;
    }
    if agent_idx == 2 {
        if tool_idx == 6 || tool_idx == 7 { return 1; }
        return 0;
    }
    if tool_idx == 4 || tool_idx == 8 { return 1; }
    0
}

fn base_call_rec(agent_idx: i64, tool_idx: i64, c_idx: i64) -> CallRec {
    if agent_idx == 0 && tool_idx == 5 && c_idx == 0 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"query\": \"stripe checkout session trial_period_days\" }",
            input_full: "{\n  \"query\": \"stripe checkout session subscription_data trial_period_days\"\n}",
            output_full: "{\n  \"hits\": 6,\n  \"top\": \"docs.stripe.com/api/checkout/sessions/create\"\n}",
            at: "0:08", dur_lbl: "410ms", replay: false,
        };
    }
    if agent_idx == 0 && tool_idx == 5 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"query\": \"idempotency keys webhook retry backoff\" }",
            input_full: "{\n  \"query\": \"idempotency keys webhook retry backoff\"\n}",
            output_full: "{\n  \"hits\": 4,\n  \"top\": \"docs.stripe.com/webhooks/best-practices\"\n}",
            at: "0:19", dur_lbl: "360ms", replay: false,
        };
    }
    if agent_idx == 0 && tool_idx == 6 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"page\": \"Q4 Pricing Launch Spec\" }",
            input_full: "{\n  \"page\": \"Q4 Pricing Launch Spec\"\n}",
            output_full: "{\n  \"sections\": [\"Tiers\", \"Annual discount\", \"Trial banner\"]\n}",
            at: "0:27", dur_lbl: "290ms", replay: false,
        };
    }
    if agent_idx == 1 && tool_idx == 0 && c_idx == 0 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"action\": \"create_branch\", \"branch\": \"feat/pricing-checkout\" }",
            input_full: "{\n  \"action\": \"create_branch\",\n  \"branch\": \"feat/pricing-checkout\"\n}",
            output_full: "{\n  \"ref\": \"refs/heads/feat/pricing-checkout\",\n  \"sha\": \"9c4b1e2\"\n}",
            at: "0:12", dur_lbl: "450ms", replay: false,
        };
    }
    if agent_idx == 1 && tool_idx == 0 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"action\": \"commit_files\", \"files\": [\"app/pricing/page.tsx\"] }",
            input_full: "{\n  \"action\": \"commit_files\",\n  \"files\": [\"app/pricing/page.tsx\", \"lib/stripe.ts\"]\n}",
            output_full: "{\n  \"commit\": \"a81d04f\",\n  \"changed\": 2\n}",
            at: "0:34", dur_lbl: "520ms", replay: false,
        };
    }
    if agent_idx == 1 && tool_idx == 1 && c_idx == 0 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"cmd\": \"pnpm typecheck\" }",
            input_full: "{\n  \"cmd\": \"pnpm typecheck\"\n}",
            output_full: "{\n  \"exit_code\": 0,\n  \"stdout\": \"Checked 84 files in 1.4s\"\n}",
            at: "0:41", dur_lbl: "1.4s", replay: false,
        };
    }
    if agent_idx == 1 && tool_idx == 1 {
        return CallRec {
            status: AccessRunStatus.Running,
            input_compact: "{ \"cmd\": \"pnpm test --filter checkout\" }",
            input_full: "{\n  \"cmd\": \"pnpm test --filter checkout\"\n}",
            output_full: "",
            at: "0:52", dur_lbl: "0:52", replay: false,
        };
    }
    if agent_idx == 1 && tool_idx == 2 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"action\": \"list_prices\", \"product\": \"prod_team_tier\" }",
            input_full: "{\n  \"action\": \"list_prices\",\n  \"product\": \"prod_team_tier\"\n}",
            output_full: "{\n  \"monthly\": \"price_1Q9m24\",\n  \"annual\": \"price_1Q9mYr\"\n}",
            at: "0:24", dur_lbl: "730ms", replay: false,
        };
    }
    if agent_idx == 1 && tool_idx == 3 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"node_id\": \"418:2091\", \"frame\": \"Pricing / Desktop\" }",
            input_full: "{\n  \"node_id\": \"418:2091\",\n  \"frame\": \"Pricing / Desktop\"\n}",
            output_full: "{\n  \"columns\": 3,\n  \"radius\": 8,\n  \"gap\": 16\n}",
            at: "0:06", dur_lbl: "1.2s", replay: false,
        };
    }
    if agent_idx == 1 && tool_idx == 4 {
        return CallRec {
            status: AccessRunStatus.Failed,
            input_compact: "{ \"sql\": \"ALTER TABLE subscriptions ADD COLUMN seat_cap INT\" }",
            input_full: "{\n  \"sql\": \"ALTER TABLE subscriptions ADD COLUMN seat_cap INT\"\n}",
            output_full: "ERROR 42501: permission denied — staging connection is read-only",
            at: "0:46", dur_lbl: "280ms", replay: false,
        };
    }
    if agent_idx == 2 && tool_idx == 6 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"action\": \"create_draft\", \"title\": \"Pricing 2.0 Changelog\" }",
            input_full: "{\n  \"action\": \"create_draft\",\n  \"title\": \"Pricing 2.0 Changelog\"\n}",
            output_full: "{\n  \"doc_id\": \"ntn_892a\",\n  \"words\": 410\n}",
            at: "1:04", dur_lbl: "610ms", replay: false,
        };
    }
    if agent_idx == 2 && tool_idx == 7 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"channel\": \"#launch-review\", \"preview_only\": true }",
            input_full: "{\n  \"channel\": \"#launch-review\",\n  \"preview_only\": true\n}",
            output_full: "{\n  \"queued_for_approval\": true\n}",
            at: "1:12", dur_lbl: "340ms", replay: false,
        };
    }
    if agent_idx == 3 && tool_idx == 4 {
        return CallRec {
            status: AccessRunStatus.Done,
            input_compact: "{ \"sql\": \"SELECT plan, COUNT(*) FROM trials GROUP BY 1\" }",
            input_full: "{\n  \"sql\": \"SELECT plan, COUNT(*) FROM trials GROUP BY 1\"\n}",
            output_full: "{\n  \"rows\": [[\"pro\", 312], [\"team\", 94]]\n}",
            at: "0:18", dur_lbl: "310ms", replay: false,
        };
    }
    CallRec {
        status: AccessRunStatus.Failed,
        input_compact: "{ \"endpoint\": \"/crm/v3/objects/deals/search\" }",
        input_full: "{\n  \"endpoint\": \"/crm/v3/objects/deals/search\"\n}",
        output_full: "HTTP 401: OAuth token expired for workspace lumen-prod",
        at: "0:29", dur_lbl: "490ms", replay: false,
    }
}

fn fmt_int(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n <= 0 { out.push('0'); return out; }
    var tmp: u8[..16] = [];
    var v = n;
    while v > 0 { tmp.push('0' + ((v % 10) as u8)); v /= 10; }
    var k = tmp.len - 1;
    while k >= 0 { out.push(tmp[k]); k -= 1; }
    out
}

fn fmt_str_concat(n: i64, sfx: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let a = fmt_int(n);
    for ch in a { out.push(ch); }
    for ch in sfx { out.push(ch); }
    out
}

fn make_eid(base: const u8[:], tag: const u8[:], idx: i64) -> u64 {
    var buf: u8[..96] = [];
    for ch in base { buf.push(ch); }
    buf.push('-');
    for ch in tag { buf.push(ch); }
    buf.push('-');
    let d = fmt_int(idx);
    for ch in d { buf.push(ch); }
    kui_ui::eid_hash(buf)
}

fn spinning_ring_el(ui: kui_ui::Ui&, side: f32, color: kgpui::Hsla, elapsed_s: f32, active: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let c = side * 0.5;
    let r = (side - 2.0) * 0.5;
    pb.add_circle(c, c, r, 20);
    pb.stroke_into(dl, 1.5, color.opacity(0.25), true);
    let ang: f32 = if active { (elapsed_s / 0.85) * 6.283185 } else { -1.570796 };
    pb.reset();
    pb.add_arc(c, c, r, ang, ang + 1.8, 12);
    pb.stroke_into(dl, 1.5, color, true);
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn tool_icon_el(ui: kui_ui::Ui&, td: ToolDef, fg: kgpui::Hsla) -> kui_ui::El {
    if td.id == "terminal" { return kui::pro_icon(ui, kui::ProIcon.Terminal, 13.0, fg); }
    if td.id == "database" { return kui::pro_icon(ui, kui::ProIcon.Database, 13.0, fg); }
    if td.id == "web" { return kui::pro_icon(ui, kui::ProIcon.Globe, 13.0, fg); }
    kui::pro_app_tile(ui, td.name_en, 20.0)
}

fn draw_dashed_seg(dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, col: kgpui::Hsla) {
    let dx = x1 - x0;
    let dy = y1 - y0;
    let dist = sqrt(dx * dx + dy * dy);
    if dist < 1.5 { return; }
    var pb = kui_ui::PathBuilder { .. };
    var d: f32 = 0.0;
    while d < dist {
        let t0 = d / dist;
        var t1 = (d + 3.2) / dist;
        if t1 > 1.0 { t1 = 1.0; }
        pb.reset();
        pb.move_to(kui_ui::point(x0 + dx * t0, y0 + dy * t0));
        pb.line_to(kui_ui::point(x0 + dx * t1, y0 + dy * t1));
        pb.stroke_into(dl, 1.25, col, false);
        d += 7.0;
    }
}

fn elbow_wires_canvas(
    ui: kui_ui::Ui&,
    is_left: bool,
    agent_idx: i64,
    w_px: f32,
    h_px: f32,
    pulse_t: f32,
    wire_used: kgpui::Hsla,
    wire_glint: kgpui::Hsla,
    wire_off: kgpui::Hsla,
    wire_red: kgpui::Hsla,
    card_bg: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let count: i64 = if is_left { 5 } else { 4 };
    let count_f: f32 = count;
    let hub_y = h_px * 0.5;
    let xm = w_px * 0.5;
    let x_tool: f32 = if is_left { 3.0 } else { w_px - 3.0 };
    let x_hub: f32 = if is_left { w_px - 3.0 } else { 3.0 };

    for i in 0..count {
        let tidx = if is_left { i } else { 5 + i };
        let stand = tool_stand(agent_idx, tidx);
        let idx_f: f32 = i;
        let ty = (idx_f + 0.5) * (h_px / count_f);

        let col = match stand {
            ActiveNow => wire_glint,
            Used => wire_used,
            Idle => wire_used.opacity(0.65),
            Failed => wire_red,
            NoAccess => wire_off,
        };

        if stand == ToolStand.NoAccess {
            draw_dashed_seg(dl, x_tool, ty, xm, ty, col);
            draw_dashed_seg(dl, xm, ty, xm, hub_y, col);
            draw_dashed_seg(dl, xm, hub_y, x_hub, hub_y, col);
        } else {
            pb.reset();
            pb.move_to(kui_ui::point(x_tool, ty));
            pb.line_to(kui_ui::point(xm, ty));
            pb.line_to(kui_ui::point(xm, hub_y));
            pb.line_to(kui_ui::point(x_hub, hub_y));
            pb.stroke_into(dl, if stand == ToolStand.ActiveNow { 1.8 } else { 1.35 }, col, false);

            // Joint circles at ends
            pb.reset();
            pb.add_circle(x_tool, ty, 2.8, 12);
            pb.fill_into(dl, card_bg);
            pb.stroke_into(dl, 1.4, col, true);

            if stand == ToolStand.ActiveNow {
                // Traveling pulse dot along orthogonal path
                let seg1 = abs(xm - x_tool);
                let seg2 = abs(hub_y - ty);
                let seg3 = abs(x_hub - xm);
                let tot = seg1 + seg2 + seg3;
                let dist = pulse_t * tot;
                var px_dot = x_tool;
                var py_dot = ty;
                if dist <= seg1 && seg1 > 0.1 {
                    let f = dist / seg1;
                    px_dot = x_tool + (xm - x_tool) * f;
                    py_dot = ty;
                } else if dist <= seg1 + seg2 && seg2 > 0.1 {
                    let f = (dist - seg1) / seg2;
                    px_dot = xm;
                    py_dot = ty + (hub_y - ty) * f;
                } else if seg3 > 0.1 {
                    let f = kui_ui::clamp01((dist - seg1 - seg2) / seg3);
                    px_dot = xm + (x_hub - xm) * f;
                    py_dot = hub_y;
                }
                pb.reset();
                pb.add_circle(px_dot, py_dot, 3.6, 12);
                pb.fill_into(dl, wire_glint);
            }
        }
    }

    pb.reset();
    pb.add_circle(x_hub, hub_y, 3.0, 12);
    pb.fill_into(dl, card_bg);
    pb.stroke_into(dl, 1.5, wire_used, true);

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn new(id: const u8[:] = "tool-access-map") -> State {
    State {
        id_str: id,
        active_agent: 1,
        open_tool: -1,
        selected_call: 0,
        replay_count: 0,
        replay_started: 0.0,
        toast_until: 0.0,
    }
}

fn render(m: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let elapsed_s: f32 = (now as f32) % 3600.0;

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.035) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.025) };
    let fill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.07) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) };
    let wire_used = if p.dark { kui_ui::rgb(0x0190fe) } else { kui_ui::rgb(0x83c7fe) };
    let wire_glint = if p.dark { kui_ui::rgb(0xb9e0ff) } else { kui_ui::rgb(0x0190fe) };
    let wire_off = if p.dark { kui_ui::rgb(0x3a3a3f) } else { kui_ui::rgb(0xd9d9dc) };
    let brand_bg = if p.dark { kgpui::hsla(212.0 / 360.0, 1.0, 0.50, 0.22) } else { kgpui::hsla(205.0 / 360.0, 1.0, 0.48, 0.10) };
    let brand_fg = if p.dark { kui_ui::rgb(0x70b8ff) } else { kui_ui::rgb(0x006dcb) };

    // Handle agent tab clicks
    for ai in 0..4 {
        if ui.was_clicked(make_eid(m.id_str, "atab", ai)) {
            if m.active_agent != ai {
                m.active_agent = ai;
                m.open_tool = -1;
                m.selected_call = 0;
                m.replay_count = 0;
            }
        }
    }

    // Handle tool node clicks & drawer buttons
    let back_eid = make_eid(m.id_str, "back", 0);
    let replay_eid = make_eid(m.id_str, "replay", 0);
    if m.open_tool < 0 {
        for ti in 0..9 {
            if ui.was_clicked(make_eid(m.id_str, "tool", ti)) {
                if tool_stand(m.active_agent, ti) != ToolStand.NoAccess {
                    m.open_tool = ti;
                    m.selected_call = 0;
                    m.replay_count = 0;
                }
            }
        }
    } else {
        if ui.was_clicked(back_eid) {
            m.open_tool = -1;
            m.selected_call = 0;
            m.replay_count = 0;
        } else if ui.was_clicked(replay_eid) {
            if m.replay_count < 3 { m.replay_count += 1; }
            let bc = base_call_count(m.active_agent, m.open_tool);
            m.selected_call = bc + m.replay_count - 1;
            m.replay_started = now;
            m.toast_until = now + 2.4;
        } else {
            let bc = base_call_count(m.active_agent, m.open_tool);
            let tot_c = bc + m.replay_count;
            for ci in 0..tot_c {
                if ui.was_clicked(make_eid(m.id_str, "crow", ci)) {
                    m.selected_call = ci;
                }
            }
        }
    }

    let ag = agent_def(m.active_agent);

    // Count accessible tools, total calls, running calls
    var acc_cnt: i64 = 0;
    var tot_calls: i64 = 0;
    var run_calls: i64 = 0;
    for ti in 0..9 {
        let st = tool_stand(m.active_agent, ti);
        if st != ToolStand.NoAccess { acc_cnt += 1; }
        let bc = base_call_count(m.active_agent, ti);
        tot_calls += bc;
        if st == ToolStand.ActiveNow { run_calls += 1; }
    }
    if m.open_tool >= 0 {
        tot_calls += m.replay_count;
    }
    let replay_pending = m.replay_count > 0 && (now - m.replay_started) < 0.85;
    if replay_pending { run_calls += 1; }

    if !rm && (run_calls > 0 || now < m.toast_until) {
        ui.request_animation_frame();
    }

    let pulse_t: f32 = if rm { 0.5 } else { (elapsed_s / 1.30) % 1.0 };

    // 1. Header bar
    let tools_lbl = fmt_str_concat(acc_cnt, kui::tr(ui, " / 9 tools", " / 9 个工具"));
    let calls_lbl = fmt_str_concat(tot_calls, kui::tr(ui, " calls", " 次调用"));
    var right_hdr = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    if run_calls > 0 {
        let run_lbl = fmt_str_concat(run_calls, kui::tr(ui, " running", " 项运行中"));
        right_hdr = right_hdr.child(
            kui_ui::div(ui)
                .h(20.0)
                .px_pad(6.0)
                .flex_none()
                .rounded(5.0)
                .bg(brand_bg)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(spinning_ring_el(ui, 10.0, brand_fg, elapsed_s, !rm))
                .child(kui_ui::text_el(ui, run_lbl).text_size(11.0).font_medium().text_color(brand_fg).whitespace_nowrap())
        );
    }
    right_hdr = right_hdr
        .child(kui_ui::text_el(ui, tools_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
        .child(kui_ui::text_el(ui, calls_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    let head_bar = kui_ui::div(ui)
        .w_full()
        .pb(10.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_svg(ui, HUB_MARK_SVG, 16.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Tool access", "工具访问图谱")).text_size(13.5).font_medium().text_color(p.strong).whitespace_nowrap())
        )
        .child(right_hdr);

    // 2. Agent tabs
    var tabs = kui_ui::div(ui)
        .w_full()
        .pb(10.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);
    for ai in 0..4 {
        let a = agent_def(ai);
        let sel = ai == m.active_agent;
        tabs = tabs.child(
            kui_ui::div(ui)
                .id_u64(make_eid(m.id_str, "atab", ai))
                .role(kgpui::Role.Tab)
                .aria_label(kui::tr(ui, a.name_en, a.name_zh))
                .tab_index(0)
                .h(28.0)
                .pl(5.0)
                .pr(10.0)
                .flex_none()
                .rounded(7.0)
                .bg(if sel { card_bg } else { fill_bg })
                .hover_bg(if sel { card_bg } else { p.chip_hover })
                .border_1()
                .border_color(if sel { p.line_strong } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .child(kui::pro_app_tile(ui, a.model, 18.0))
                .child(kui_ui::text_el(ui, kui::tr(ui, a.name_en, a.name_zh)).text_size(12.0).font_medium().text_color(if sel { p.strong } else { p.text }).whitespace_nowrap())
        );
    }

    var body = kui_ui::div(ui).w_full().flex_col();

    if m.open_tool < 0 {
        // MAP VIEW: Left 5 tools | Left wires | Center Agent Hub | Right wires | Right 4 tools
        var left_col = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(8.0);
        for ti in 0..5 {
            let td = tool_def(ti);
            let st = tool_stand(m.active_agent, ti);
            let bc = base_call_count(m.active_agent, ti);
            let allowed = st != ToolStand.NoAccess;
            let stand_lbl: const u8[:] = match st {
                ActiveNow => kui::tr(ui, "Active now", "正在调用"),
                Failed => kui::tr(ui, "Failed", "调用失败"),
                Idle => kui::tr(ui, "Not used yet", "尚未调用"),
                NoAccess => kui::tr(ui, "No access", "无访问权限"),
                Used => kui::tr(ui, "Used", "已调用"),
            };
            let bdr = match st {
                ActiveNow => brand_fg,
                Failed => p.red.opacity(0.55),
                NoAccess => p.line_soft,
                _ => p.line,
            };
            let stand_c = match st {
                ActiveNow => brand_fg,
                Failed => p.red_ink,
                NoAccess => p.faint,
                _ => p.muted,
            };
            var card = kui_ui::div(ui)
                .id_u64(make_eid(m.id_str, "tool", ti))
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .h(48.0)
                .px_pad(10.0)
                .rounded(9.0)
                .bg(if allowed { card_bg } else { well_bg })
                .when(allowed) { it.hover_bg(p.chip_hover).cursor_pointer() }
                .border_1()
                .border_color(bdr)
                .opacity(if allowed { 1.0 } else { 0.56 })
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(tool_icon_el(ui, td, if allowed { p.ink } else { p.muted }))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, td.name_en, td.name_zh)).text_size(12.0).font_medium().text_color(if allowed { p.ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, stand_lbl).text_size(10.5).text_color(stand_c))
                );
            if bc > 0 {
                let c_buf = fmt_int(bc);
                card = card.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .h(18.0)
                        .px_pad(5.5)
                        .rounded(5.0)
                        .bg(if st == ToolStand.Failed { p.red_soft } else if st == ToolStand.ActiveNow { brand_bg } else { p.chip })
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, c_buf).text_size(10.5).font_medium().text_color(if st == ToolStand.Failed { p.red_ink } else if st == ToolStand.ActiveNow { brand_fg } else { p.text }).whitespace_nowrap())
                );
            }
            left_col = left_col.child(card);
        }

        var right_col = kui_ui::div(ui).flex_1().min_w_0().flex_col().justify_between().gap(8.0);
        for ti in 5..9 {
            let td = tool_def(ti);
            let st = tool_stand(m.active_agent, ti);
            let bc = base_call_count(m.active_agent, ti);
            let allowed = st != ToolStand.NoAccess;
            let stand_lbl: const u8[:] = match st {
                ActiveNow => kui::tr(ui, "Active now", "正在调用"),
                Failed => kui::tr(ui, "Failed", "调用失败"),
                Idle => kui::tr(ui, "Not used yet", "尚未调用"),
                NoAccess => kui::tr(ui, "No access", "无访问权限"),
                Used => kui::tr(ui, "Used", "已调用"),
            };
            let bdr = match st {
                ActiveNow => brand_fg,
                Failed => p.red.opacity(0.55),
                NoAccess => p.line_soft,
                _ => p.line,
            };
            let stand_c = match st {
                ActiveNow => brand_fg,
                Failed => p.red_ink,
                NoAccess => p.faint,
                _ => p.muted,
            };
            var card = kui_ui::div(ui)
                .id_u64(make_eid(m.id_str, "tool", ti))
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .h(58.0)
                .px_pad(10.0)
                .rounded(9.0)
                .bg(if allowed { card_bg } else { well_bg })
                .when(allowed) { it.hover_bg(p.chip_hover).cursor_pointer() }
                .border_1()
                .border_color(bdr)
                .opacity(if allowed { 1.0 } else { 0.56 })
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(tool_icon_el(ui, td, if allowed { p.ink } else { p.muted }))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, td.name_en, td.name_zh)).text_size(12.0).font_medium().text_color(if allowed { p.ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, stand_lbl).text_size(10.5).text_color(stand_c))
                );
            if bc > 0 {
                let c_buf = fmt_int(bc);
                card = card.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .h(18.0)
                        .px_pad(5.5)
                        .rounded(5.0)
                        .bg(if st == ToolStand.Failed { p.red_soft } else { p.chip })
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, c_buf).text_size(10.5).font_medium().text_color(if st == ToolStand.Failed { p.red_ink } else { p.text }).whitespace_nowrap())
                );
            }
            right_col = right_col.child(card);
        }

        // Center Agent Hub Card
        let st_lbl: const u8[:] = match ag.status {
            Running => kui::tr(ui, "Running", "运行中"),
            Waiting => kui::tr(ui, "Needs you", "待确认"),
            Done => kui::tr(ui, "Done", "已完成"),
            Failed => kui::tr(ui, "Failed", "失败"),
            Queued => kui::tr(ui, "Queued", "排队中"),
        };
        let st_tone = match ag.status {
            Running => kui::ProTone.Blue,
            Waiting => kui::ProTone.Amber,
            Done => kui::ProTone.Green,
            Failed => kui::ProTone.Red,
            Queued => kui::ProTone.Neutral,
        };

        let hub_card = kui_ui::div(ui)
            .w(212.0)
            .flex_none()
            .p(12.0)
            .rounded(10.0)
            .bg(card_bg)
            .border_1()
            .border_color(p.line_strong)
            .when(!p.dark) { it.shadow_sm() }
            .flex_col()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::pro_app_tile(ui, ag.model, 24.0))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(kui_ui::text_el(ui, kui::tr(ui, ag.name_en, ag.name_zh)).text_size(13.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, ag.model).text_size(11.0).text_color(p.muted))
                    )
                    .child(kui::pro_badge(ui, st_lbl, st_tone, ag.status == AccessRunStatus.Running))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, ag.task_en, ag.task_zh)).text_size(12.0).text_color(p.text))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Click any connected tool to inspect & replay calls", "点击任意已授权工具即可查看记录并重放调用"))
                    .text_size(10.5)
                    .text_color(p.faint)
            );

        let wire_h: f32 = 272.0;
        body = body.child(
            kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .rounded(12.0)
                .bg(well_bg)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .child(left_col)
                .child(elbow_wires_canvas(ui, true, m.active_agent, 48.0, wire_h, pulse_t, wire_used, wire_glint, wire_off, p.red, card_bg))
                .child(hub_card)
                .child(elbow_wires_canvas(ui, false, m.active_agent, 48.0, wire_h, pulse_t, wire_used, wire_glint, wire_off, p.red, card_bg))
                .child(right_col)
        );
    } else {
        // CALL HISTORY & REPLAY DRAWER
        let td = tool_def(m.open_tool);
        let bc = base_call_count(m.active_agent, m.open_tool);
        let total_c = bc + m.replay_count;
        if m.selected_call >= total_c && total_c > 0 { m.selected_call = total_c - 1; }

        var calls_list = kui_ui::div(ui).w(232.0).flex_none().flex_col().gap(3.0);
        if total_c == 0 {
            calls_list = calls_list.child(
                kui_ui::div(ui)
                    .p(10.0)
                    .rounded(8.0)
                    .bg(well_bg)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Not called yet — press Replay on the right to run a probe.", "尚未产生调用——点击右侧“重放调用”直接试运行。")).text_size(11.5).text_color(p.muted))
            );
        } else {
            for ci in 0..total_c {
                let is_rep = ci >= bc;
                let rec = if !is_rep {
                    base_call_rec(m.active_agent, m.open_tool, ci)
                } else {
                    let is_last_pending = ci == total_c - 1 && replay_pending;
                    CallRec {
                        status: if is_last_pending { AccessRunStatus.Running } else { AccessRunStatus.Done },
                        input_compact: if bc > 0 { base_call_rec(m.active_agent, m.open_tool, 0).input_compact } else { "{ \"ping\": true }" },
                        input_full: if bc > 0 { base_call_rec(m.active_agent, m.open_tool, 0).input_full } else { "{\n  \"ping\": true\n}" },
                        output_full: if is_last_pending { "" } else { "{\n  \"replayed\": true,\n  \"status\": 200,\n  \"verified\": true\n}" },
                        at: "now",
                        dur_lbl: if is_last_pending { "now" } else { "340ms" },
                        replay: true,
                    }
                };
                let active = ci == m.selected_call;
                let st_ic = match rec.status {
                    Running => spinning_ring_el(ui, 11.0, brand_fg, elapsed_s, !rm),
                    Failed => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.5, p.red_ink),
                    _ => kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.green_ink),
                };
                var crow = kui_ui::div(ui)
                    .id_u64(make_eid(m.id_str, "crow", ci))
                    .role(kgpui::Role.ListBoxOption)
                    .tab_index(0)
                    .w_full()
                    .h(32.0)
                    .px_pad(7.0)
                    .rounded(7.0)
                    .bg(if active { fill_bg } else { kgpui::transparent_black() })
                    .hover_bg(well_bg)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(st_ic)
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, rec.input_compact).text_size(11.0).text_color(p.ink)));
                if rec.replay {
                    crow = crow.child(kui::pro_badge(ui, kui::tr(ui, "Replay", "重放"), kui::ProTone.Blue, false));
                }
                crow = crow.child(kui_ui::text_el(ui, rec.dur_lbl).text_size(10.5).text_color(p.muted).whitespace_nowrap());
                calls_list = calls_list.child(crow);
            }
        }

        // Selected call details
        let has_sel = total_c > 0;
        let sel_is_rep = has_sel && m.selected_call >= bc;
        let sel_pending = sel_is_rep && m.selected_call == total_c - 1 && replay_pending;
        let sel_rec = if !has_sel {
            CallRec {
                status: AccessRunStatus.Done,
                input_compact: "{ \"ping\": true }",
                input_full: "{\n  \"ping\": true\n}",
                output_full: "",
                at: "now", dur_lbl: "-", replay: false,
            }
        } else if !sel_is_rep {
            base_call_rec(m.active_agent, m.open_tool, m.selected_call)
        } else {
            let src = if bc > 0 { base_call_rec(m.active_agent, m.open_tool, 0).input_full } else { "{\n  \"ping\": true\n}" };
            CallRec {
                status: if sel_pending { AccessRunStatus.Running } else { AccessRunStatus.Done },
                input_compact: "",
                input_full: src,
                output_full: if sel_pending { "" } else { "{\n  \"replayed\": true,\n  \"status\": 200,\n  \"verified\": true\n}" },
                at: "now", dur_lbl: "340ms", replay: true,
            }
        };

        let out_hdr: const u8[:] = if sel_rec.status == AccessRunStatus.Failed {
            kui::tr(ui, "ERROR", "错误输出")
        } else {
            kui::tr(ui, "OUTPUT", "返回结果")
        };
        let out_txt: const u8[:] = if !has_sel {
            kui::tr(ui, "No output yet", "暂无输出")
        } else if sel_rec.status == AccessRunStatus.Running {
            kui::tr(ui, "Waiting for tool response…", "正在等待工具响应…")
        } else {
            sel_rec.output_full
        };

        let detail_col = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "INPUT (EDITABLE)", "输入参数（可编辑）")).text_size(10.5).font_medium().text_color(p.muted))
                    .child(kui_ui::text_el(ui, sel_rec.at).text_size(11.0).text_color(p.faint))
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .p(9.0)
                    .rounded(7.0)
                    .bg(well_bg)
                    .border_1()
                    .border_color(p.line_strong)
                    .child(kui_ui::text_el(ui, sel_rec.input_full).text_size(11.5).text_color(p.ink))
            )
            .child(kui_ui::text_el(ui, out_hdr).text_size(10.5).font_medium().text_color(p.muted))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .p(9.0)
                    .rounded(7.0)
                    .bg(well_bg)
                    .border_1()
                    .border_color(if sel_rec.status == AccessRunStatus.Failed { p.red.opacity(0.40) } else { p.line })
                    .child(kui_ui::text_el(ui, out_txt).text_size(11.5).text_color(if sel_rec.status == AccessRunStatus.Failed { p.red_ink } else if sel_rec.status == AccessRunStatus.Running { p.blue } else { p.ink }))
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .pt(2.0)
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::div(ui)
                            .id_u64(replay_eid)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .h(28.0)
                            .px_pad(10.0)
                            .rounded(7.0)
                            .bg(p.primary)
                            .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Play, 12.5, p.on_primary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重放调用")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                    )
            );

        let cnt_x = fmt_str_concat(total_c, " ×");
        body = body.child(
            kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .rounded(12.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line_strong)
                .shadow_sm()
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .pb(8.0)
                        .border_b_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(8.0)
                                .min_w_0()
                                .child(
                                    kui_ui::div(ui)
                                        .id_u64(back_eid)
                                        .role(kgpui::Role.Button)
                                        .aria_label(kui::tr(ui, "Back to map", "返回图谱"))
                                        .tab_index(0)
                                        .size(26.0)
                                        .flex_none()
                                        .rounded(6.0)
                                        .hover_bg(p.hover)
                                        .flex_row()
                                        .items_center()
                                        .justify_center()
                                        .cursor_pointer()
                                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowLeft, 13.0, p.ink))
                                )
                                .child(tool_icon_el(ui, td, p.ink))
                                .child(kui_ui::text_el(ui, kui::tr(ui, td.name_en, td.name_zh)).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, td.desc).text_size(11.5).text_color(p.muted)))
                        )
                        .child(kui_ui::text_el(ui, cnt_x).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(12.0)
                        .child(calls_list)
                        .child(detail_col)
                )
        );
    }

    var root = kui_ui::div(ui)
        .w_full()
        .max_w(780.0)
        .flex_col()
        .child(head_bar)
        .child(tabs)
        .child(body);

    if now < m.toast_until {
        root = root.child(
            kui_ui::div(ui)
                .w_full()
                .mt(8.0)
                .flex_row()
                .justify_end()
                .child(kui::pro_toast_banner(ui, kui::tr(ui, "Replayed tool call", "已重新执行该次工具调用"), p.blue))
        );
    }

    kui_ui::div(ui).w_full().flex_col().items_center().child(root)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let eid = kui_ui::eid_hash("tool-access-map-demo-root");
    var st = new("tool-access-map-demo");
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            // pack: active_agent(4b) | (open_tool+2)(4b) | selected_call(4b) | replay_count(4b)
            s.int_val = 1 | (1 << 4) | (0 << 8) | (0 << 12);
            s.clock.start_secs = 0.0;
            s.clock2.start_secs = 0.0;
        }
        st.active_agent = s.int_val & 15;
        st.open_tool = ((s.int_val >> 4) & 15) - 2;
        st.selected_call = (s.int_val >> 8) & 15;
        st.replay_count = (s.int_val >> 12) & 15;
        st.replay_started = s.clock.start_secs;
        st.toast_until = s.clock2.start_secs;
    }
    let el = render(st, ui);
    {
        let s .= ui.state_of(eid);
        s.int_val = (st.active_agent & 15)
            | (((st.open_tool + 2) & 15) << 4)
            | ((st.selected_call & 15) << 8)
            | ((st.replay_count & 15) << 12);
        s.clock.start_secs = st.replay_started;
        s.clock2.start_secs = st.toast_until;
    }
    el
}
