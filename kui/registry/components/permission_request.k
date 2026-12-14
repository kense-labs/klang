// PermissionRequest — Granular agent scope request card with expandable impact rows,
// duration scope selector (Once / 1 hour / Always), Allow / Deny controls, and
// folded status line with live draining timer bar and one-click Revoke.
// Source-level 1:1 port of KUI registry/src/components/permission_request.rs.

namespace kui_permission_request;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

let CIRCLE_CROSS_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.5\"></circle><path d=\"m8.8 8.8 6.4 6.4M15.2 8.8l-6.4 6.4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.5\"></path>";
let WARN_MINI_SVG: const u8[:] = "<path d=\"M13.92 21H10.08C5.44 21 3.13 21 2.28 19.49C1.42 17.99 2.61 15.99 4.98 12L6.9 8.75C9.18 4.92 10.31 3 12 3C13.69 3 14.82 4.92 17.1 8.75L19.02 12C21.39 15.99 22.58 17.99 21.72 19.49C20.87 21 18.56 21 13.92 21Z\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M12 9V13\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\"></path><circle cx=\"12\" cy=\"16.7\" r=\"1\" fill=\"currentColor\"></circle>";
let ENTER_MINI_SVG: const u8[:] = "<path d=\"M19 5V11C19 12.6569 17.6569 14 16 14H5M5 14L9 10M5 14L9 18\" stroke=\"currentColor\" stroke-width=\"2.1\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

struct PreviewItem {
    id: const u8[:],
    label: const u8[:],
    label_zh: const u8[:],
    meta_a: const u8[:],
    meta_b: const u8[:],
    is_diff: bool,
    icon: kui::ProIcon,
}

fn default_preview() -> PreviewItem[..3] {
    var items: PreviewItem[..3] = [];
    items.push(PreviewItem {
        id: "cart",
        label: "src/checkout/cart.ts",
        label_zh: "src/checkout/cart.ts",
        meta_a: "+12",
        meta_b: "−4",
        is_diff: true,
        icon: kui::ProIcon.Code,
    });
    items.push(PreviewItem {
        id: "spec",
        label: "tests/checkout.spec.ts",
        label_zh: "tests/checkout.spec.ts",
        meta_a: "+28",
        meta_b: "−2",
        is_diff: true,
        icon: kui::ProIcon.Code,
    });
    items.push(PreviewItem {
        id: "deploy",
        label: "Deploys to production after the merge",
        label_zh: "合并后自动触发生产环境部署",
        meta_a: "us-east-1",
        meta_b: "",
        is_diff: false,
        icon: kui::ProIcon.Bolt,
    });
    items
}

fn scope_pill_label(ui: kui_ui::Ui&, scope_idx: i64) -> const u8[:] {
    if scope_idx == 0 { return kui::tr(ui, "Once", "仅此次"); }
    if scope_idx == 1 { return kui::tr(ui, "1 hour", "1 小时"); }
    kui::tr(ui, "Always", "始终允许")
}

fn scope_btn_label(ui: kui_ui::Ui&, scope_idx: i64) -> const u8[:] {
    if scope_idx == 0 { return kui::tr(ui, "Allow once", "允许一次"); }
    if scope_idx == 1 { return kui::tr(ui, "Allow for 1 hour", "允许 1 小时"); }
    kui::tr(ui, "Always allow", "始终允许")
}

fn scope_hint_label(ui: kui_ui::Ui&, scope_idx: i64) -> const u8[:] {
    if scope_idx == 0 {
        return kui::tr(ui, "Applies to this single action only.", "仅对本次请求生效，下次仍将询问。");
    }
    if scope_idx == 1 {
        return kui::tr(ui, "Expires automatically in 60 minutes — revocable anytime.", "授权将在 60 分钟后自动到期，期间可随时撤销。");
    }
    kui::tr(ui, "Saved for future runs until you revoke it.", "后续运行自动放行，直到你手动撤销。")
}

fn fmt_remaining_grant(rem_secs: i64, zh: bool) -> u8[..40] {
    var rem = rem_secs;
    if rem < 0 { rem = 0; }
    let mins = rem / 60;
    let secs = rem % 60;
    var out: u8[..40] = [];
    if mins > 0 {
        if zh {
            out.append("剩余 ");
            out.append(str(mins));
            out.append(" 分 ");
            if secs < 10 { out.append("0"); }
            out.append(str(secs));
            out.append(" 秒");
        } else {
            out.append(str(mins));
            out.append(" min ");
            if secs < 10 { out.append("0"); }
            out.append(str(secs));
            out.append("s left");
        }
    } else {
        if zh {
            out.append("剩余 ");
            out.append(str(secs));
            out.append(" 秒");
        } else {
            out.append(str(secs));
            out.append("s left");
        }
    }
    out
}

fn render_permission_request(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();
    let total_grant_secs: i64 = 3600;

    // State layout:
    // st.int_val = packed (scope_idx in bits 0..2, decision in bits 2..4: 0=pending, 1=allowed, 2=denied, 3=expired, expanded_mask in bits 4..7)
    // st.clock.start_secs = granted_at (f64)
    // st.clock2.start_secs = toast_at (f64)
    // st.bool_val = has_toast
    var scope_idx: i64 = 1;
    var dec_state: i64 = 0;
    var exp_mask: i64 = 0;
    var granted_at: f64 = 0.0;
    var toast_at: f64 = 0.0;
    var has_toast = false;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 1; // scope=Timed(1), decision=Pending(0), expanded=0
            st.bool_val = false;
            st.clock.start_secs = now_t;
            st.clock2.start_secs = 0.0;
        }
        let packed = st.int_val;
        scope_idx = packed & 3;
        dec_state = (packed >> 2) & 3;
        exp_mask = (packed >> 4) & 7;
        granted_at = st.clock.start_secs;
        toast_at = st.clock2.start_secs;
        has_toast = st.bool_val;
    }

    // Handle interactions
    for s in 0..3 {
        let sc_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "scope"), s);
        if ui.was_clicked(sc_eid) {
            scope_idx = s;
        }
    }
    for i in 0..3 {
        let it_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "prev-item"), i);
        if ui.was_clicked(it_eid) {
            let bit = 1 << i;
            if (exp_mask & bit) != 0 {
                exp_mask = exp_mask - bit;
            } else {
                exp_mask = exp_mask + bit;
            }
        }
    }

    let allow_eid = kui_ui::eid_child(base_eid, "allow");
    let deny_eid = kui_ui::eid_child(base_eid, "deny");
    let revoke_eid = kui_ui::eid_child(base_eid, "revoke");

    if ui.was_clicked(allow_eid) {
        dec_state = 1;
        granted_at = now_t;
        toast_at = now_t;
        has_toast = true;
    }
    if ui.was_clicked(deny_eid) {
        dec_state = 2;
        has_toast = false;
    }
    if ui.was_clicked(revoke_eid) {
        dec_state = 0;
        has_toast = false;
    }

    // Tick timed grant countdown
    var rem_secs: i64 = total_grant_secs;
    var drain_ratio: f32 = 1.0;
    let is_timed_active = dec_state == 1 && scope_idx == 1;
    if is_timed_active {
        let elapsed_s = (now_t - granted_at) as f32;
        let tot_f: f32 = total_grant_secs;
        if elapsed_s >= tot_f {
            dec_state = 3;
            rem_secs = 0;
            drain_ratio = 0.0;
        } else {
            rem_secs = (tot_f - elapsed_s + 0.99) as i64;
            drain_ratio = (tot_f - elapsed_s) / tot_f;
            if drain_ratio < 0.0 { drain_ratio = 0.0; }
            if drain_ratio > 1.0 { drain_ratio = 1.0; }
            if !rm { ui.request_animation_frame(); }
        }
    }

    if has_toast && (now_t - toast_at) > 3.2 {
        has_toast = false;
    } else if has_toast && !rm {
        ui.request_animation_frame();
    }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = (scope_idx & 3) | ((dec_state & 3) << 2) | ((exp_mask & 7) << 4);
        st.clock.start_secs = granted_at;
        st.clock2.start_secs = toast_at;
        st.bool_val = has_toast;
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let sunken_bg = if p.dark { kui_ui::rgb(0x161619) } else { kui_ui::rgb(0xf7f7f8) };
    let fill_bg = if p.dark { kui_ui::rgba(0xffffff14) } else { kui_ui::rgba(0x0000000f) };
    let wash_bg = if p.dark { kui_ui::rgba(0xffffff0a) } else { kui_ui::rgba(0x00000008) };
    let action_loc = kui::tr(ui, "push to main", "推送到 main 主分支");
    let reason_loc = kui::tr(
        ui,
        "The fix for the flaky checkout test passed review and all checks.",
        "针对结账偶发失败用例的修复已通过代码评审与全部自动化检查。",
    );

    let items = default_preview();

    var card_shell = kui_ui::div(ui)
        .w_full()
        .rounded(11.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col();

    if dec_state == 0 {
        // Pending Ask Card
        let risk_tag = kui_ui::div(ui)
            .h(18.0).pl(5.0).pr(6.0).flex_none().rounded(4.0).bg(p.amber_soft)
            .flex_row().items_center().gap(3.0)
            .child(kui::pro_svg(ui, WARN_MINI_SVG, 11.5, 24.0, p.amber_ink))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Risky", "有风险")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap());

        let header = kui_ui::div(ui)
            .w_full().pt(16.0).pl(16.0).pr(14.0)
            .flex_row().items_center().gap(10.0)
            .child(kui::pro_agent_avatar(ui, "Coder GPT-6 Sol", 30.0))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(3.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0)
                            .child(kui_ui::text_el(ui, "Coder").text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, kui::tr(ui, "wants to", "请求执行")).text_size(13.0).text_color(p.text).whitespace_nowrap())
                            .child(
                                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                                    .child(kui_ui::text_el(ui, action_loc).text_size(13.0).font_medium().text_color(p.strong).truncate())
                            )
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                            .child(kui::pro_app_tile(ui, "github", 16.0))
                            .child(
                                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                                    .child(kui_ui::text_el(ui, "acme/web · GPT-6 Sol").text_size(12.0).text_color(p.muted).truncate())
                            )
                    )
            )
            .child(risk_tag);

        let reason_el = kui_ui::div(ui)
            .mt(12.0).ml(56.0).mr(16.0).pl(10.0)
            .border_l_1().border_color(fill_bg)
            .child(kui_ui::text_el(ui, reason_loc).text_size(12.0).text_color(p.text));

        // Preview impact list
        var prev_list = kui_ui::div(ui).w_full().flex_col().gap(2.0);
        for i in 0..items.len {
            let it = items[i];
            let is_open = (exp_mask & (1 << i)) != 0;
            let it_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "prev-item"), i);

            var row_face = kui_ui::div(ui)
                .id_u64(it_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .min_h(30.0)
                .px_pad(6.0)
                .rounded(6.0)
                .bg(if is_open { wash_bg } else { kgpui::transparent_black() })
                .hover_bg(wash_bg)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, it.icon, 14.0, p.muted))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                        .child(kui_ui::text_el(ui, kui::tr(ui, it.label, it.label_zh)).text_size(12.5).text_color(p.ink).truncate())
                );

            if it.is_diff {
                row_face = row_face.child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, it.meta_a).text_size(11.5).text_color(p.green_ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, it.meta_b).text_size(11.5).text_color(p.red_ink).whitespace_nowrap())
                );
            } else {
                row_face = row_face.child(
                    kui_ui::text_el(ui, it.meta_a).text_size(11.5).text_color(p.muted).whitespace_nowrap().flex_none()
                );
            }
            row_face = row_face.child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.5, p.faint));

            var item_wrap = kui_ui::div(ui).w_full().flex_col().child(row_face);
            if is_open {
                var snip = kui_ui::div(ui)
                    .ml(26.0).mr(4.0).mb(4.0).px_pad(8.0).py_pad(5.0)
                    .rounded(6.0).bg(wash_bg).border_1().border_color(p.line_soft)
                    .flex_col().gap(2.0);
                if i == 0 {
                    snip = snip
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                                .child(kui_ui::text_el(ui, "−").text_size(10.5).text_color(p.red_ink).w(8.0).flex_none())
                                .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, "if (cart.isLocked) return null;").text_size(10.5).text_color(p.red_ink).truncate()))
                        )
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                                .child(kui_ui::text_el(ui, "+").text_size(10.5).text_color(p.green_ink).w(8.0).flex_none())
                                .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, "await cart.acquireCheckoutLease({ timeoutMs: 1200 });").text_size(10.5).text_color(p.green_ink).truncate()))
                        );
                } else if i == 1 {
                    snip = snip
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                                .child(kui_ui::text_el(ui, "+").text_size(10.5).text_color(p.green_ink).w(8.0).flex_none())
                                .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, "test('retries transient 409 checkout lock', async () => {").text_size(10.5).text_color(p.green_ink).truncate()))
                        )
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                                .child(kui_ui::text_el(ui, "+").text_size(10.5).text_color(p.green_ink).w(8.0).flex_none())
                                .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, "  await expect(submitOrder(cart)).resolves.toBeOk();").text_size(10.5).text_color(p.green_ink).truncate()))
                        );
                } else {
                    snip = snip.child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, "·").text_size(10.5).text_color(p.text).w(8.0).flex_none())
                            .child(
                                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "pipeline: web-prod · region: us-east-1 · auto-rollback: on", "流水线: web-prod · 区域: us-east-1 · 自动回滚: 已开启")).text_size(10.5).text_color(p.text).truncate())
                            )
                    );
                }
                item_wrap = item_wrap.child(snip);
            }
            prev_list = prev_list.child(item_wrap);
        }

        let preview_section = kui_ui::div(ui)
            .w_full().mt(14.0).pt(12.0).pb(6.0).px_pad(16.0)
            .border_t_1().border_color(p.line)
            .flex_col().gap(6.0)
            .child(
                kui_ui::div(ui).px_pad(2.0).flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "What will happen", "即将产生的变更影响")).text_size(12.0).font_medium().text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui).min_w(16.0).h(16.0).px_pad(4.5).rounded(4.0)
                            .bg(p.logo_tile).border_1().border_color(p.line).flex_none()
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, "3").text_size(10.0).font_medium().text_color(p.text))
                    )
            )
            .child(
                kui_ui::div(ui).w_full().p(4.0).rounded(8.0).bg(sunken_bg)
                    .border_1().border_color(p.line_soft).flex_col()
                    .child(prev_list)
            );

        // Scope selector strip
        var scope_strip = kui_ui::div(ui)
            .w_full().p(2.5).rounded(8.0).bg(sunken_bg)
            .border_1().border_color(p.line_soft)
            .flex_row().items_center().gap(2.0);
        for s in 0..3 {
            let sel = s == scope_idx;
            let sc_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "scope"), s);
            var pill = kui_ui::div(ui)
                .id_u64(sc_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_1()
                .h(26.0)
                .px_pad(6.0)
                .rounded(6.0)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, scope_pill_label(ui, s)).text_size(12.0).font_medium().text_color(if sel { p.strong } else { p.text }).whitespace_nowrap());
            if sel {
                pill = pill.bg(card_bg).border_1().border_color(p.line_strong);
            } else {
                pill = pill.hover_bg(wash_bg);
            }
            scope_strip = scope_strip.child(pill);
        }

        let deny_btn = kui_ui::div(ui)
            .id_u64(deny_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(30.0)
            .pl(12.0).pr(8.0)
            .rounded(7.0)
            .bg(card_bg)
            .hover_bg(wash_bg)
            .border_1().border_color(p.line_strong)
            .cursor_pointer()
            .flex_none()
            .flex_row().items_center().gap(7.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Deny", "拒绝")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(
                kui_ui::div(ui).h(18.0).px_pad(4.5).rounded(4.0).bg(fill_bg).flex_none()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, "Esc").text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
            );

        let allow_btn = kui_ui::div(ui)
            .id_u64(allow_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(30.0)
            .pl(12.0).pr(8.0)
            .rounded(7.0)
            .bg(p.primary)
            .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
            .cursor_pointer()
            .flex_none()
            .flex_row().items_center().gap(7.0)
            .child(kui_ui::text_el(ui, scope_btn_label(ui, scope_idx)).text_size(13.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
            .child(
                kui_ui::div(ui).h(18.0).px_pad(4.5).rounded(4.0).bg(p.on_primary.opacity(0.16)).flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_svg(ui, ENTER_MINI_SVG, 11.0, 24.0, p.on_primary.opacity(0.84)))
            );

        let footer = kui_ui::div(ui)
            .w_full().mt(6.0).pt(13.0).pb(16.0).px_pad(16.0)
            .border_t_1().border_color(p.line)
            .flex_col().gap(10.0)
            .child(scope_strip)
            .child(kui_ui::text_el(ui, scope_hint_label(ui, scope_idx)).text_size(11.0).text_color(p.muted))
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_end().gap(8.0)
                    .child(deny_btn)
                    .child(allow_btn)
            );

        card_shell = card_shell
            .child(header)
            .child(reason_el)
            .child(preview_section)
            .child(footer);
    } else {
        // Folded Resolved Status Row
        let icon_el = if dec_state == 1 {
            kui::pro_icon(ui, kui::ProIcon.Check, 17.0, p.green)
        } else if dec_state == 3 {
            kui::pro_icon(ui, kui::ProIcon.Clock, 17.0, p.muted)
        } else {
            kui::pro_svg(ui, CIRCLE_CROSS_SVG, 17.5, 24.0, p.red_ink)
        };

        let lead_s: const u8[:] = if dec_state == 1 {
            if scope_idx == 0 {
                kui::tr(ui, "Allowed once", "已允许一次")
            } else if scope_idx == 1 {
                kui::tr(ui, "Allowed for 1 hour", "已允许 1 小时")
            } else {
                kui::tr(ui, "Always allowed", "已设为始终允许")
            }
        } else if dec_state == 3 {
            kui::tr(ui, "Grant expired", "限时授权已到期")
        } else {
            kui::tr(ui, "Denied", "已拒绝权限")
        };

        var note_buf: u8[..72] = [];
        if dec_state == 1 {
            if scope_idx == 1 {
                note_buf.append(fmt_remaining_grant(rem_secs, ui.chinese));
                note_buf.append(" · acme/web");
            } else if scope_idx == 0 {
                note_buf.append(kui::tr(ui, "Single request grant · acme/web", "仅本次调用有效 · acme/web"));
            } else {
                note_buf.append(kui::tr(ui, "Active until revoked · acme/web", "长期生效，可随时撤销 · acme/web"));
            }
        } else if dec_state == 3 {
            note_buf.append(kui::tr(ui, "Timed window ended · acme/web", "授权窗口已结束 · acme/web"));
        } else {
            note_buf.append(kui::tr(ui, "Blocked · acme/web", "已拦截 · acme/web"));
        }

        let ghost_lbl: const u8[:] = if dec_state == 1 {
            kui::tr(ui, "Revoke", "撤销")
        } else if dec_state == 3 {
            kui::tr(ui, "Ask again", "重新授权")
        } else {
            kui::tr(ui, "Change", "更改决定")
        };

        var action_dot: u8[..48] = [];
        action_dot.append("· ");
        action_dot.append(action_loc);

        let revoke_btn = kui_ui::div(ui)
            .id_u64(revoke_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(26.0)
            .px_pad(9.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_none()
            .flex_row().items_center()
            .child(kui_ui::text_el(ui, ghost_lbl).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap());

        var res_row = kui_ui::div(ui)
            .relative()
            .w_full()
            .min_h(58.0)
            .pl(16.0).pr(10.0).py_pad(10.0)
            .flex_row().items_center().gap(10.0)
            .child(icon_el)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                    .child(
                        kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, lead_s).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none())
                            .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, action_dot).text_size(13.0).text_color(p.muted).truncate()))
                    )
                    .child(
                        kui_ui::div(ui).w_full().min_w_0().overflow_hidden()
                            .child(kui_ui::text_el(ui, note_buf).text_size(12.0).text_color(p.muted).truncate())
                    )
            )
            .child(revoke_btn);

        if is_timed_active {
            var bar_dl = kui_ui::DrawList { .. };
            var trk = kui_ui::PathBuilder { .. };
            trk.add_rect(0.0, 0.0, 416.0, 2.0);
            trk.fill_into(bar_dl, wash_bg);
            var drn = kui_ui::PathBuilder { .. };
            drn.add_rect(0.0, 0.0, 416.0 * drain_ratio, 2.0);
            drn.fill_into(bar_dl, p.green.opacity(0.82));
            res_row = res_row.child(
                kui_ui::div(ui).absolute().left(0.0).right(0.0).bottom(0.0).h(2.0).overflow_hidden()
                    .child(kui_ui::canvas_el(ui, 416.0, 2.0, bar_dl.vertices))
            );
        }
        card_shell = card_shell.child(res_row);
    }

    var wrap = kui_ui::div(ui)
        .w_full()
        .py_pad(20.0)
        .px_pad(16.0)
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui).w_full().max_w(416.0).child(card_shell)
        );
    if has_toast {
        wrap = wrap.child(kui::pro_toast_banner(ui, scope_btn_label(ui, scope_idx), p.green));
    }
    wrap
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_permission_request(ui, "permission-request-demo")
}
