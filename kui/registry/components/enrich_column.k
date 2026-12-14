// EnrichColumn — Host-driven enrichment queue for an editable table column with concurrency scheduling.
// Direct pure-K port of upstream KUI `registry/src/components/enrich_column.rs`
// and `apps/story/src/extra_story/inputs.rs` ("enrich-column").

namespace kui_enrich_column;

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

struct EnrichRow {
    id: const u8[:],
    name: const u8[:],
    domain: const u8[:],
}

struct EnrichSource {
    label: const u8[:],
    href: const u8[:],
}

struct EnrichResult {
    value: const u8[:],
    has_source: bool,
    source: EnrichSource,
}

enum EnrichStatus {
    Idle,
    Queued,
    Running,
    Done,
    Failed,
    Review,
}

enum EnrichEvent {
    Requested,
    Cancelled,
    Changed,
    OpenSource,
}

struct Cell {
    row: EnrichRow,
    status: EnrichStatus,
    has_value: bool,
    edited: bool,
    has_pending: bool,
    has_source: bool,
    started_at: f64,
}

struct EnrichColumn {
    id_str: const u8[:],
    title: const u8[:],
    concurrency: i64 = 2,
    editor_open: bool = false,
    fail_once: bool = true,
    source_note: bool = false,
    row_status: i64[7] = [0, 0, 0, 0, 0, 0, 0],
    row_start: f64[7] = [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0],
    row_edited: bool[7] = [false, false, false, false, false, false, false],
    row_had_val: bool[7] = [false, false, false, false, false, false, false],
    row_before_val: bool[7] = [false, false, false, false, false, false, false],
    editor_height: kui_ui::Slide,
}

fn eid_ci(p: u64, name: const u8[:], i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(p, name), i)
}

fn bmark(ui: kui_ui::Ui&, name: const u8[:], sz: f32, col: kgpui::Hsla) -> kui_ui::El {
    let m, _ = kui::infer_app_brand(name);
    kui::brand_mark_el(ui, m, sz, col)
}

fn ui_btn(ui: kui_ui::Ui&, id_v: u64, label: const u8[:], style_kind: kui::ProBtnStyle, h_px: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let pad_x = if h_px <= 29.0 { 9.0 } else { 12.0 };
    let fs = if h_px <= 29.0 { 12.0 } else { 13.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var el = kui_ui::div(ui)
        .id_u64(id_v)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(h_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap());
    if bc.a > 0.001 {
        el = el.border_1().border_color(bc);
    }
    el
}

fn new(id_str: const u8[:]) -> EnrichColumn {
    EnrichColumn {
        id_str: id_str,
        title: "Company",
        concurrency: 2,
        editor_open: false,
        fail_once: true,
        source_note: false,
        row_status: [0, 0, 0, 0, 0, 0, 0],
        row_start: [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0],
        row_edited: [false, false, false, false, false, false, false],
        row_had_val: [false, false, false, false, false, false, false],
        row_before_val: [false, false, false, false, false, false, false],
        editor_height: kui_ui::slide_snappy(0.0),
    }
}

fn status_from_i64(v: i64) -> EnrichStatus {
    match v {
        1 => EnrichStatus.Queued,
        2 => EnrichStatus.Running,
        3 => EnrichStatus.Done,
        4 => EnrichStatus.Failed,
        5 => EnrichStatus.Review,
        _ => EnrichStatus.Idle,
    }
}

fn status_to_i64(s: EnrichStatus) -> i64 {
    match s {
        Idle => 0,
        Queued => 1,
        Running => 2,
        Done => 3,
        Failed => 4,
        Review => 5,
    }
}

fn row_id(i: i64) -> const u8[:] {
    match i {
        0 => "linear",
        1 => "vercel",
        2 => "notion",
        3 => "figma",
        4 => "stripe",
        5 => "supabase",
        _ => "retool",
    }
}

fn row_name(i: i64) -> const u8[:] {
    match i {
        0 => "Linear",
        1 => "Vercel",
        2 => "Notion",
        3 => "Figma",
        4 => "Stripe",
        5 => "Supabase",
        _ => "Retool",
    }
}

fn row_domain(i: i64) -> const u8[:] {
    match i {
        0 => "linear.app",
        1 => "vercel.com",
        2 => "notion.so",
        3 => "figma.com",
        4 => "stripe.com",
        5 => "supabase.com",
        _ => "retool.com",
    }
}

fn row_result_text(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "180 people · Series C", "180 人 · C 轮"),
        1 => kui::tr(ui, "820 people · Series F", "820 人 · F 轮"),
        2 => kui::tr(ui, "1,100 people · Series C", "1,100 人 · C 轮"),
        3 => kui::tr(ui, "1,400 people · Public company", "1,400 人 · 上市公司"),
        4 => kui::tr(ui, "8,000 people · Series I", "8,000 人 · I 轮"),
        5 => kui::tr(ui, "180 people · Series D", "180 人 · D 轮"),
        _ => kui::tr(ui, "360 people · Series C", "360 人 · C 轮"),
    }
}

fn row_manual_text(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "185 people · Series C (verified)", "185 人 · C 轮（已核实）"),
        1 => kui::tr(ui, "800+ people · Series F (note)", "800+ 人 · F 轮（备注）"),
        2 => kui::tr(ui, "1,100+ people · Enterprise", "1,100+ 人 · 企业级"),
        3 => kui::tr(ui, "1,400+ people · NYSE: FIG", "1,400+ 人 · 已上市"),
        4 => kui::tr(ui, "8,000+ people · Global", "8,000+ 人 · 全球"),
        5 => kui::tr(ui, "200 people · Series D", "200 人 · D 轮"),
        _ => kui::tr(ui, "350 people · Series C", "350 人 · C 轮"),
    }
}

fn status_label(ui: kui_ui::Ui&, s: EnrichStatus) -> const u8[:] {
    match s {
        Idle => kui::tr(ui, "Ready", "待处理"),
        Queued => kui::tr(ui, "Queued", "排队中"),
        Running => kui::tr(ui, "Working…", "处理中…"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Review => kui::tr(ui, "Review", "待确认"),
    }
}

fn pump_queue(s: EnrichColumn&, now: f64) {
    // Advance running cells past 0.50s
    for i in 0..7 {
        if s.row_status[i] == 2 && s.row_start[i] >= 0.0 {
            let elapsed = now - s.row_start[i];
            if elapsed >= 0.50 {
                s.row_start[i] = -1.0;
                if i == 1 && s.fail_once {
                    s.fail_once = false;
                    s.row_status[i] = 4; // Failed
                } else if s.row_edited[i] {
                    s.row_status[i] = 5; // Review conflict
                } else {
                    s.row_status[i] = 3; // Done
                    s.row_had_val[i] = true;
                }
            }
        }
    }
    // Count running
    var running_count: i64 = 0;
    for i in 0..7 {
        if s.row_status[i] == 2 {
            running_count = running_count + 1;
        }
    }
    var slots = s.concurrency - running_count;
    if slots < 0 { slots = 0; }
    for i in 0..7 {
        if slots == 0 { break; }
        if s.row_status[i] == 1 {
            s.row_status[i] = 2;
            s.row_start[i] = now;
            slots = slots - 1;
        }
    }
}

fn render(s: EnrichColumn&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pal = kui::pro_palette();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(s.id_str);
    let now = kui_ui::now_secs();

    // Advance scheduled enrichment jobs
    pump_queue(s, now);

    // Check actions
    let toggle_id = kui_ui::eid_child(sid, "enrich-editor-toggle");
    let run_all_id = kui_ui::eid_child(sid, "enrich-all");
    let stop_id = kui_ui::eid_child(sid, "enrich-stop");
    let undo_id = kui_ui::eid_child(sid, "enrich-undo");
    let prompt_preset_id = kui_ui::eid_child(sid, "enrich-prompt-preset");

    if ui.was_clicked(toggle_id) {
        s.editor_open = !s.editor_open;
    }

    var any_running = false;
    for i in 0..7 {
        if s.row_status[i] == 1 || s.row_status[i] == 2 {
            any_running = true;
        }
    }

    if any_running {
        if ui.was_clicked(stop_id) {
            for i in 0..7 {
                if s.row_status[i] == 1 || s.row_status[i] == 2 {
                    s.row_status[i] = 0;
                    s.row_start[i] = -1.0;
                }
            }
            any_running = false;
        }
    } else {
        if ui.was_clicked(run_all_id) {
            s.source_note = false;
            for i in 0..7 {
                s.row_before_val[i] = s.row_had_val[i];
                s.row_status[i] = 1; // Queued
                s.row_start[i] = -1.0;
            }
            pump_queue(s, now);
            any_running = true;
        }
    }

    if ui.was_clicked(undo_id) {
        s.source_note = false;
        for i in 0..7 {
            if s.row_status[i] == 1 || s.row_status[i] == 2 {
                s.row_start[i] = -1.0;
            }
            if !s.row_edited[i] {
                s.row_had_val[i] = s.row_before_val[i];
            }
            s.row_status[i] = 0;
        }
        any_running = false;
    }

    // Per-row click handlers
    for i in 0..7 {
        let r_run_id = eid_ci(sid, "enrich-run", i);
        let r_edit_id = eid_ci(sid, "enrich-edit", i);
        let r_acc_id = eid_ci(sid, "enrich-accept", i);
        let r_keep_id = eid_ci(sid, "enrich-keep", i);
        let r_src_id = eid_ci(sid, "enrich-source", i);

        if ui.was_clicked(r_run_id) {
            s.row_before_val[i] = s.row_had_val[i];
            s.row_status[i] = 1;
            s.row_start[i] = -1.0;
            pump_queue(s, now);
            any_running = true;
        }
        if ui.was_clicked(r_edit_id) {
            s.row_edited[i] = !s.row_edited[i];
            if s.row_edited[i] {
                s.row_had_val[i] = true;
                if s.row_status[i] == 3 {
                    s.row_status[i] = 0;
                }
            }
        }
        if ui.was_clicked(r_acc_id) {
            s.row_edited[i] = false;
            s.row_had_val[i] = true;
            s.row_status[i] = 3;
        }
        if ui.was_clicked(r_keep_id) {
            s.row_status[i] = 0;
        }
        if ui.was_clicked(r_src_id) {
            s.source_note = true;
        }
    }

    // Instruction text persisted via text_state
    let prompt_key = kui_ui::eid_child(sid, "enrich-prompt");
    let default_inst = kui::tr(
        ui,
        "Find each company's team size and latest funding round",
        "查找每家公司的团队规模与最新一轮融资",
    );
    let alt_inst = kui::tr(
        ui,
        "Find headquarters city, team size, and latest funding stage",
        "查找总部城市、团队规模与最新融资阶段",
    );
    if ui.was_clicked(prompt_preset_id) {
        let cur = ui.read_text_state(prompt_key, default_inst);
        if cur.len == default_inst.len {
            ui.write_text_state(prompt_key, alt_inst);
        } else {
            ui.write_text_state(prompt_key, default_inst);
        }
    }
    let inst_buf = ui.read_text_state(prompt_key, default_inst);

    // Smooth slide animation for editor panel
    s.editor_height.duration(if s.editor_open { 1.0 } else { 0.0 }, 0.24, false);
    let eh_raw, _, _ = s.editor_height.sample(now);
    let editor_h = kui_ui::clamp01(eh_raw);

    // Recompute running status after clicks
    any_running = false;
    var done_count: i64 = 0;
    for i in 0..7 {
        if s.row_status[i] == 1 || s.row_status[i] == 2 {
            any_running = true;
        }
        if s.row_status[i] == 3 {
            done_count = done_count + 1;
        }
    }

    // Header row
    let title_str = kui::tr(ui, "Company", "公司");
    let header = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "enrich-header"))
        .role(kgpui::Role.Row)
        .flex_row()
        .items_center()
        .min_h(56.0)
        .px_pad(12.0)
        .py_pad(8.0)
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "enrich-title"))
                .role(kgpui::Role.ColumnHeader)
                .w(176.0)
                .flex_none()
                .pr(8.0)
                .border_r_1()
                .border_color(p.line)
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, title_str))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "enrich-result-header"))
                .role(kgpui::Role.ColumnHeader)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .text_size(14.0)
                                .font_medium()
                                .text_color(p.ink)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Enrichment", "补全结果")))
                        )
                        .child(
                            kui::pro_badge(
                                ui,
                                if any_running {
                                    kui::tr(ui, "Running", "运行中")
                                } else if done_count > 0 {
                                    kui::tr(ui, "Enriched", "已补全")
                                } else {
                                    kui::tr(ui, "2 concurrent", "并发 2")
                                },
                                if any_running { kui::ProTone.Blue } else if done_count > 0 { kui::ProTone.Green } else { kui::ProTone.Neutral },
                            )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.secondary)
                        .truncate()
                        .child(kui_ui::text_el(ui, inst_buf))
                )
        );

    // Build rows
    var rows_el = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "enrich-rows"))
        .role(kgpui::Role.RowGroup)
        .flex_col()
        .w_full();

    for i in 0..7 {
        let st = status_from_i64(s.row_status[i]);
        let st_lbl = status_label(ui, st);
        let is_running = s.row_status[i] == 2;
        let is_queued = s.row_status[i] == 1;
        let is_failed = s.row_status[i] == 4;
        let is_review = s.row_status[i] == 5;
        let is_done = s.row_status[i] == 3;
        let has_val = s.row_had_val[i];
        let is_edited = s.row_edited[i];

        let pulse = if is_running {
            0.05 + 0.04 * (sin(now * 6.0 + i) as f32)
        } else {
            0.0
        };
        let row_bg = if is_running {
            p.bright.opacity(pulse)
        } else if is_failed {
            p.danger.opacity(0.05)
        } else if is_review {
            pal.amber.opacity(0.06)
        } else {
            p.panel.opacity(0.0)
        };

        // Value cell column
        var val_col = kui_ui::div(ui)
            .id_u64(eid_ci(sid, "enrich-cell", i))
            .role(kgpui::Role.Cell)
            .flex_1()
            .min_w(0.0)
            .flex_col()
            .gap(4.0);

        let r_edit_id = eid_ci(sid, "enrich-edit", i);
        if has_val {
            let val_text: const u8[:] = if is_edited {
                row_manual_text(ui, i)
            } else {
                row_result_text(ui, i)
            };
            val_col = val_col.child(
                kui_ui::div(ui)
                    .id_u64(r_edit_id)
                    .role(kgpui::Role.Button)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .min_h(30.0)
                    .px_pad(8.0)
                    .rounded(rad)
                    .border(1.0)
                    .border_color(if is_edited { pal.blue } else { p.line })
                    .bg(p.stage)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .text_size(13.0)
                            .text_color(p.ink)
                            .truncate()
                            .child(kui_ui::text_el(ui, val_text))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .text_size(11.0)
                            .text_color(if is_edited { pal.blue } else { p.faint })
                            .whitespace_nowrap()
                            .child(kui_ui::text_el(
                                ui,
                                if is_edited { kui::tr(ui, "Edited", "已编辑") } else { kui::tr(ui, "Edit", "编辑") }
                            ))
                    )
            );
            if !is_done && s.row_status[i] != 0 {
                val_col = val_col.child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(if is_failed { p.danger } else { p.secondary })
                        .child(kui_ui::text_el(ui, st_lbl))
                );
            }
        } else {
            val_col = val_col.child(
                kui_ui::div(ui)
                    .id_u64(r_edit_id)
                    .role(kgpui::Role.Button)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .min_h(30.0)
                    .cursor_pointer()
                    .text_size(12.0)
                    .text_color(if is_failed { p.danger } else { p.secondary })
                    .child(kui_ui::text_el(ui, st_lbl))
            );
        }

        if is_failed {
            val_col = val_col.child(
                kui_ui::div(ui)
                    .text_size(12.0)
                    .text_color(p.danger)
                    .child(kui_ui::text_el(
                        ui,
                        kui::tr(ui, "Sample lookup failed; retry.", "样例查询失败，请重试。")
                    ))
            );
        }

        if is_review {
            var sug_buf: u8[..128] = [];
            let sug_prefix = kui::tr(ui, "Suggested", "建议值");
            for b in sug_prefix { sug_buf.push(b); }
            sug_buf.push(':'); sug_buf.push(' ');
            let sug_val = row_result_text(ui, i);
            for b in sug_val { sug_buf.push(b); }

            val_col = val_col
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, sug_buf))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .flex_wrap()
                        .gap(6.0)
                        .child(
                            ui_btn(
                                ui,
                                eid_ci(sid, "enrich-accept", i),
                                kui::tr(ui, "Use suggestion", "使用建议"),
                                kui::ProBtnStyle.Secondary,
                                28.0,
                            )
                        )
                        .child(
                            ui_btn(
                                ui,
                                eid_ci(sid, "enrich-keep", i),
                                kui::tr(ui, "Keep mine", "保留当前值"),
                                kui::ProBtnStyle.Ghost,
                                28.0,
                            )
                        )
                );
        }

        if is_done {
            val_col = val_col.child(
                kui_ui::div(ui)
                    .id_u64(eid_ci(sid, "enrich-source", i))
                    .role(kgpui::Role.Button)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(rad)
                    .bg(p.tray)
                    .text_size(11.0)
                    .text_color(p.secondary)
                    .cursor_pointer()
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Sample source ↗", "样例来源 ↗")))
            );
        }

        // Row container
        var row_el = kui_ui::div(ui)
            .id_u64(eid_ci(sid, "enrich-row", i))
            .role(kgpui::Role.Row)
            .w_full()
            .min_h(46.0)
            .flex_row()
            .items_center()
            .gap(12.0)
            .px_pad(12.0)
            .py_pad(6.0)
            .border_t_1()
            .border_color(p.line)
            .bg(row_bg)
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_ci(sid, "enrich-name", i))
                    .role(kgpui::Role.RowHeader)
                    .w(176.0)
                    .flex_none()
                    .flex_col()
                    .gap(1.0)
                    .border_r_1()
                    .border_color(p.line)
                    .pr(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(bmark(ui, row_name(i), 16.0, p.ink))
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .text_size(14.0)
                                    .font_medium()
                                    .text_color(p.ink)
                                    .truncate()
                                    .child(kui_ui::text_el(ui, row_name(i)))
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .text_size(11.0)
                            .text_color(p.secondary)
                            .truncate()
                            .child(kui_ui::text_el(ui, row_domain(i)))
                    )
            )
            .child(val_col);

        if !is_running && !is_queued {
            row_el = row_el.child(
                ui_btn(
                    ui,
                    eid_ci(sid, "enrich-run", i),
                    if is_failed { kui::tr(ui, "Retry", "重试") } else { kui::tr(ui, "Run", "运行") },
                    kui::ProBtnStyle.Secondary,
                    30.0,
                )
            );
        } else {
            row_el = row_el.child(
                kui_ui::div(ui)
                    .flex_none()
                    .w(44.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(
                        kui_ui::div(ui)
                            .size(8.0)
                            .rounded(4.0)
                            .bg(if is_running { pal.blue } else { p.faint })
                    )
            );
        }

        rows_el = rows_el.child(row_el);
    }

    // Actions footer
    let toggle_lbl = if s.editor_open {
        kui::tr(ui, "Close editor", "关闭编辑")
    } else {
        kui::tr(ui, "Edit instruction", "编辑指令")
    };
    var actions = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(ui_btn(ui, toggle_id, toggle_lbl, kui::ProBtnStyle.Ghost, 32.0));

    if any_running {
        actions = actions.child(
            ui_btn(ui, stop_id, kui::tr(ui, "Stop", "停止"), kui::ProBtnStyle.Secondary, 32.0)
        );
    } else {
        actions = actions.child(
            ui_btn(ui, run_all_id, kui::tr(ui, "Run all", "全部运行"), kui::ProBtnStyle.Primary, 32.0)
        );
    }

    actions = actions.child(
        ui_btn(ui, undo_id, kui::tr(ui, "Undo", "撤销"), kui::ProBtnStyle.Ghost, 32.0)
    );

    // Table card
    var card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "enrich-column"))
        .role(kgpui::Role.Table)
        .w_full()
        .max_w(760.0)
        .rounded(rad)
        .border(1.0)
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .child(header);

    if editor_h > 0.01 {
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(16.0)
                .pb(12.0)
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(
                            kui_ui::div(ui)
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.secondary)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Instruction", "处理指令")))
                        )
                        .child(
                            ui_btn(
                                ui,
                                prompt_preset_id,
                                kui::tr(ui, "Switch prompt", "切换指令"),
                                kui::ProBtnStyle.Ghost,
                                24.0,
                            )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .min_h(52.0)
                        .p(10.0)
                        .rounded(rad)
                        .border(1.0)
                        .border_color(p.line)
                        .bg(p.stage)
                        .text_size(13.0)
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, inst_buf))
                )
        );
    }

    card = card
        .child(rows_el)
        .child(
            kui_ui::div(ui)
                .border_t_1()
                .border_color(p.line)
                .p(10.0)
                .child(actions)
        );

    var wrap = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(10.0)
        .child(card);

    if s.source_note {
        wrap = wrap.child(
            kui_ui::div(ui)
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Sample source selected; no page was opened.",
                        "已选择样例来源，未打开网页。",
                    )
                ))
        );
    }

    wrap
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("enrich-column-demo");
    var col = new("enrich-column-demo");
    let now = kui_ui::now_secs();

    // Load persisted state across frames
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = false; // editor_open
            st.int_val = 1;      // bit0=fail_once, bit1=source_note
            st.primary_slide = kui_ui::slide_snappy(0.0);
            // Seed initial state: Linear Done, Vercel Queued/Ready for user to click Run all
            col.row_status[0] = 3;
            col.row_had_val[0] = true;
        } else {
            col.editor_open = st.bool_val;
            col.fail_once = (st.int_val & 1) != 0;
            col.source_note = (st.int_val & 2) != 0;
            col.editor_height = st.primary_slide;
        }
    }
    for i in 0..7 {
        let rsid = eid_ci(sid, "row-state", i);
        let rs .= ui.state_of(rsid);
        if !rs.initialized {
            rs.initialized = true;
            rs.int_val = col.row_status[i];
            rs.bool_val = col.row_had_val[i];
            rs.clock.start_secs = -1.0;
            rs.float_val = 0.0; // bit0=edited, bit1=before_val
        } else {
            col.row_status[i] = rs.int_val;
            col.row_had_val[i] = rs.bool_val;
            col.row_start[i] = rs.clock.start_secs;
            let flags = rs.float_val as i64;
            col.row_edited[i] = (flags & 1) != 0;
            col.row_before_val[i] = (flags & 2) != 0;
        }
    }

    let _ = now;
    let out = render(col, ui);

    // Persist state back
    {
        let st .= ui.state_of(sid);
        st.bool_val = col.editor_open;
        var mask: i64 = 0;
        if col.fail_once { mask = mask | 1; }
        if col.source_note { mask = mask | 2; }
        st.int_val = mask;
        st.primary_slide = col.editor_height;
    }
    for i in 0..7 {
        let rsid = eid_ci(sid, "row-state", i);
        let rs .= ui.state_of(rsid);
        rs.int_val = col.row_status[i];
        rs.bool_val = col.row_had_val[i];
        rs.clock.start_secs = col.row_start[i];
        var f: i64 = 0;
        if col.row_edited[i] { f = f | 1; }
        if col.row_before_val[i] { f = f | 2; }
        rs.float_val = f;
    }

    out
}
