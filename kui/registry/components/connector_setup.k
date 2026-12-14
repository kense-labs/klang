// ConnectionWizard — Connect external services, animate multi-stage authorization
// and sync progress, inspect scopes, and confirm disconnection.
// Pure-K port of KUI registry/src/components/connector_setup.rs + family_story/operations.rs.

namespace kui_connector_setup;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.brand_mark;

enum ConnectionState {
    Offline,
    Authorizing,
    Syncing,
    Connected,
    Failed,
}

struct Service {
    id: const u8[:],
    name: const u8[:],
    desc_en: const u8[:],
    desc_zh: const u8[:],
    scopes: const u8[:],
    brand: kui::BrandMark = kui::BrandMark.Slack,
    state: ConnectionState = ConnectionState.Offline,
    sync_progress: f32 = 0.0,
    started_at: f64 = 0.0,
    will_fail: bool = false,
}

enum ConnectionAction {
    Connect,
    Disconnect,
}

struct ConnectionWizard {
    id_str: const u8[:],
    services: Service[6],
    open: i64 = -1,
    confirm: i64 = -1,
    fail_next: bool = false,
}

fn new(id: const u8[:] = "connector-setup") -> ConnectionWizard {
    // Exact upstream 6 services from family_story/operations.rs (GitHub & Google Drive Connected)
    ConnectionWizard {
        id_str: id,
        services: [
            Service {
                id: "Slack",
                name: "Slack",
                desc_en: "Search channels and threads",
                desc_zh: "搜索频道与会话",
                scopes: "read:content · read:profile",
                brand: kui::BrandMark.Slack,
                state: ConnectionState.Offline,
                sync_progress: 0.0,
                started_at: 0.0,
                will_fail: false,
            },
            Service {
                id: "GitHub",
                name: "GitHub",
                desc_en: "Search repositories and pull requests",
                desc_zh: "搜索仓库和拉取请求",
                scopes: "read:content · read:profile",
                brand: kui::BrandMark.GitHub,
                state: ConnectionState.Connected,
                sync_progress: 1.0,
                started_at: 0.0,
                will_fail: false,
            },
            Service {
                id: "Notion",
                name: "Notion",
                desc_en: "Search pages and databases",
                desc_zh: "搜索页面和数据库",
                scopes: "read:content · read:profile",
                brand: kui::BrandMark.Notion,
                state: ConnectionState.Offline,
                sync_progress: 0.0,
                started_at: 0.0,
                will_fail: false,
            },
            Service {
                id: "Google Drive",
                name: "Google Drive",
                desc_en: "Search shared documents",
                desc_zh: "搜索共享文档",
                scopes: "read:content · read:profile",
                brand: kui::BrandMark.Drive,
                state: ConnectionState.Connected,
                sync_progress: 1.0,
                started_at: 0.0,
                will_fail: false,
            },
            Service {
                id: "Linear",
                name: "Linear",
                desc_en: "Create and update issues",
                desc_zh: "创建和更新问题",
                scopes: "read:content · read:profile",
                brand: kui::BrandMark.Linear,
                state: ConnectionState.Offline,
                sync_progress: 0.0,
                started_at: 0.0,
                will_fail: false,
            },
            Service {
                id: "Jira",
                name: "Jira",
                desc_en: "Track tickets and releases",
                desc_zh: "跟踪任务和发布",
                scopes: "read:content · read:profile",
                brand: kui::BrandMark.Jira,
                state: ConnectionState.Offline,
                sync_progress: 0.0,
                started_at: 0.0,
                will_fail: false,
            },
        ],
        open: -1,
        confirm: -1,
        fail_next: false,
    }
}

fn render(cw: ConnectionWizard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(cw.id_str);
    let now = kui_ui::now_secs();

    // Advance timed connection steps (Authorizing -> Syncing 25/50/75% -> Connected / Failed)
    for i in 0..6 {
        let is_anim = match cw.services[i].state {
            Authorizing => true,
            Syncing => true,
            _ => false,
        };
        if is_anim {
            let elapsed = now - cw.services[i].started_at;
            if cw.services[i].will_fail && elapsed >= 0.22 {
                cw.services[i].state = ConnectionState.Failed;
                cw.services[i].sync_progress = 0.0;
            } else if elapsed >= 0.88 {
                cw.services[i].state = ConnectionState.Connected;
                cw.services[i].sync_progress = 1.0;
            } else if elapsed >= 0.22 {
                cw.services[i].state = ConnectionState.Syncing;
                cw.services[i].sync_progress = clamp(((elapsed - 0.22) / 0.66) as f32, 0.25, 0.95);
            }
        }
    }

    // Handle clicks
    for i in 0..6 {
        let con_id = kui_ui::eid_index(kui_ui::eid_child(base, "connect"), i);
        let disc_id = kui_ui::eid_index(kui_ui::eid_child(base, "disconnect"), i);
        let can_id = kui_ui::eid_index(kui_ui::eid_child(base, "cancel"), i);

        if ui.was_clicked(con_id) {
            match cw.services[i].state {
                Connected => {
                    cw.open = if cw.open == i { -1 } else { i };
                    cw.confirm = -1;
                },
                Offline => {
                    cw.services[i].state = ConnectionState.Authorizing;
                    cw.services[i].started_at = now;
                    cw.services[i].sync_progress = 0.0;
                    cw.services[i].will_fail = cw.fail_next;
                    cw.fail_next = false;
                },
                Failed => {
                    cw.services[i].state = ConnectionState.Authorizing;
                    cw.services[i].started_at = now;
                    cw.services[i].sync_progress = 0.0;
                    cw.services[i].will_fail = cw.fail_next;
                    cw.fail_next = false;
                },
                _ => {},
            }
        }
        if ui.was_clicked(disc_id) {
            if cw.confirm == i {
                cw.services[i].state = ConnectionState.Offline;
                cw.services[i].sync_progress = 0.0;
                cw.open = -1;
                cw.confirm = -1;
            } else {
                cw.confirm = i;
            }
        }
        if ui.was_clicked(can_id) {
            cw.confirm = -1;
        }
    }

    let fail_btn_id = kui_ui::eid_child(base, "fail-next");
    if ui.was_clicked(fail_btn_id) {
        cw.fail_next = !cw.fail_next;
    }

    var connected_n: i64 = 0;
    for i in 0..6 {
        let is_c = match cw.services[i].state { Connected => true, _ => false };
        if is_c { connected_n += 1; }
    }

    let fit_w: f32 = min(522.0, max(300.0, ui.viewport_w - 40.0));
    let bar_w = fit_w - 32.0;
    let fill_w: f32 = bar_w * (connected_n / 6.0);

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w(fit_w)
        .p(16.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Connect your tools", "连接你的工具"))
                .text_size(15.0)
                .font_semibold()
                .text_color(p.ink)
        )
        .child(
            kui_ui::text_el(ui, str(connected_n, " / 6 · ", kui::tr(ui, "connected", "已连接")))
                .text_size(12.5)
                .text_color(p.secondary)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(4.0)
                .rounded_full()
                .bg(p.stage)
                .overflow_hidden()
                .child(kui_ui::div(ui).w(fill_w).h_full().rounded_full().bg(p.success))
        );

    for i in 0..6 {
        let s = cw.services[i];
        let btn_lbl = match s.state {
            Offline => kui::tr(ui, "Connect", "连接"),
            Connected => kui::tr(ui, "Connected", "已连接"),
            Authorizing => kui::tr(ui, "Authorizing…", "授权中…"),
            Syncing => kui::tr(ui, "Syncing…", "同步中…"),
            Failed => kui::tr(ui, "Retry", "重试"),
        };
        let is_conn = match s.state { Connected => true, _ => false };
        let is_sync = match s.state { Syncing => true, _ => false };
        let is_fail = match s.state { Failed => true, _ => false };
        let con_id = kui_ui::eid_index(kui_ui::eid_child(base, "connect"), i);

        card = card
            .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .size(24.0)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::brand_mark_el(ui, s.brand, 20.0, p.ink))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_col()
                            .gap(1.0)
                            .child(kui_ui::text_el(ui, s.name).text_size(13.5).font_medium().text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, kui::tr(ui, s.desc_en, s.desc_zh)).text_size(12.0).text_color(p.secondary).truncate())
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(con_id)
                            .role(kgpui::Role.Button)
                            .aria_label(btn_lbl)
                            .tab_index(0)
                            .flex_none()
                            .h(30.0)
                            .px_pad(11.0)
                            .rounded(r)
                            .bg(if is_conn { p.stage } else { p.panel })
                            .border_1()
                            .border_color(if is_fail { p.danger } else { p.line })
                            .flex_row()
                            .items_center()
                            .cursor_pointer()
                            .hover_bg(p.hover)
                            .focus_ring(p.focus)
                            .child(
                                kui_ui::text_el(ui, btn_lbl)
                                    .text_size(12.5)
                                    .text_color(if is_fail { p.danger } else if is_conn { p.success } else { p.ink })
                                    .whitespace_nowrap()
                            )
                    )
            );

        if is_sync {
            card = card.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(2.0)
                    .rounded_full()
                    .bg(p.stage)
                    .overflow_hidden()
                    .child(kui_ui::div(ui).w(bar_w * s.sync_progress).h_full().bg(p.success))
            );
        }

        if cw.open == i && is_conn {
            let disc_id = kui_ui::eid_index(kui_ui::eid_child(base, "disconnect"), i);
            let can_id = kui_ui::eid_index(kui_ui::eid_child(base, "cancel"), i);
            let confirming = cw.confirm == i;
            let disc_lbl = if confirming {
                kui::tr(ui, "Confirm disconnect", "确认断开")
            } else {
                kui::tr(ui, "Disconnect", "断开连接")
            };
            var act_row = kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(disc_id)
                        .role(kgpui::Role.Button)
                        .aria_label(disc_lbl)
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(10.0)
                        .rounded(r)
                        .border_1()
                        .border_color(if confirming { p.danger } else { p.line })
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .child(
                            kui_ui::text_el(ui, disc_lbl)
                                .text_size(12.0)
                                .text_color(if confirming { p.danger } else { p.ink })
                                .whitespace_nowrap()
                        )
                );
            if confirming {
                act_row = act_row.child(
                    kui_ui::div(ui)
                        .id_u64(can_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Cancel", "取消"))
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(10.0)
                        .rounded(r)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消"))
                                .text_size(12.0)
                                .text_color(p.secondary)
                                .whitespace_nowrap()
                        )
                );
            }
            card = card.child(
                kui_ui::div(ui)
                    .w_full()
                    .pl(34.0)
                    .pb(4.0)
                    .flex_col()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, s.scopes).text_size(12.0).font_mono().text_color(p.secondary))
                    .child(act_row)
            );
        }
    }

    // Story demo control below card ("Fail next connection" / "模拟连接失败")
    let fail_lbl = kui::tr(ui, "Fail next connection", "模拟连接失败");
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(fail_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(fail_lbl)
                .tab_index(0)
                .h(32.0)
                .px_pad(12.0)
                .rounded(r)
                .bg(if cw.fail_next { p.danger.opacity(0.14) } else { p.panel })
                .border_1()
                .border_color(if cw.fail_next { p.danger } else { p.line })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, fail_lbl)
                        .text_size(12.5)
                        .text_color(if cw.fail_next { p.danger } else { p.ink })
                        .whitespace_nowrap()
                )
        )
}

var g_cw: ConnectionWizard = ConnectionWizard {
    id_str: "demo-connector-setup",
    services: [
        Service { id: "", name: "", desc_en: "", desc_zh: "", scopes: "", brand: kui::BrandMark.Slack, state: ConnectionState.Offline, sync_progress: 0.0, started_at: 0.0, will_fail: false },
        Service { id: "", name: "", desc_en: "", desc_zh: "", scopes: "", brand: kui::BrandMark.GitHub, state: ConnectionState.Offline, sync_progress: 0.0, started_at: 0.0, will_fail: false },
        Service { id: "", name: "", desc_en: "", desc_zh: "", scopes: "", brand: kui::BrandMark.Notion, state: ConnectionState.Offline, sync_progress: 0.0, started_at: 0.0, will_fail: false },
        Service { id: "", name: "", desc_en: "", desc_zh: "", scopes: "", brand: kui::BrandMark.Drive, state: ConnectionState.Offline, sync_progress: 0.0, started_at: 0.0, will_fail: false },
        Service { id: "", name: "", desc_en: "", desc_zh: "", scopes: "", brand: kui::BrandMark.Linear, state: ConnectionState.Offline, sync_progress: 0.0, started_at: 0.0, will_fail: false },
        Service { id: "", name: "", desc_en: "", desc_zh: "", scopes: "", brand: kui::BrandMark.Jira, state: ConnectionState.Offline, sync_progress: 0.0, started_at: 0.0, will_fail: false },
    ],
    open: -1,
    confirm: -1,
    fail_next: false,
};
var g_cw_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_cw_init {
        g_cw = new("demo-connector-setup");
        g_cw_init = true;
    }
    render(g_cw, ui)
}
