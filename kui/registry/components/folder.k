// Folder — Project folder detail view (`Q3 Campaign`) with sticky breadcrumbs, document preview cards,
// Upload/Share/More actions, and right-hand file preview + scoped folder assistant panel inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/folder.rs.

namespace kui_folder;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let FOLDER_MARK_SVG: const u8[:] = "<path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"></path><path d=\"M33.5 16.75l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5Zm0 0h-9.77\" stroke=\"#00A1FF\" stroke-width=\"4.19\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\" stroke=\"#3CC7FF\" stroke-width=\"4.19\"></path>";
let BACK_ARROW_SVG: const u8[:] = "<path d=\"M5.5 12.002H19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10.9999 18.002C10.9999 18.002 4.99998 13.583 4.99997 12.0019C4.99996 10.4208 11 6.00195 11 6.00195\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

enum FolderFileKind {
    Document,
    Pdf,
    Spreadsheet,
    Image,
    Code,
}

struct FolderFileItem {
    id: const u8[:],
    name: const u8[:],
    kind: FolderFileKind,
    modified: const u8[:],
    size_kb: i64,
    owner: const u8[:],
    excerpt: const u8[:],
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    active_nav: i64 = 4, // Q3 Campaign
    sidebar_open: bool = true,
    folder_preset: i64 = 0, // 0=Q3 Campaign, 1=Brand assets, 2=Hiring, 3=Research
    shared: bool = true,
    empty: bool = false,
    notion_connected: bool = true,
    gdrive_connected: bool = true,
    more_menu_open: bool = false,
    share_menu_open: bool = false,
    panel_mode: i64 = 1, // 0=closed, 1=FilePreview, 2=Workspace Assistant
    selected_file_idx: i64 = 0,
    deleted_mask: i64 = 0,
    uploaded_count: i64 = 0, // 0..4 uploaded files
    active_thread: i64 = 0, // 0=budget vs brief, 1=headline variants, 2=extra follow-up
    extra_turn_sent: bool = false,
    toast_code: i64 = 0,
}

fn new(id: const u8[:] = "folder") -> State {
    State { id_str: id }
}

fn folder_name_for(preset: i64) -> const u8[:] {
    if preset == 1 { return "Brand assets"; }
    if preset == 2 { return "Hiring"; }
    if preset == 3 { return "Research"; }
    "Q3 Campaign"
}

fn preset_file_count(preset: i64) -> i64 {
    if preset == 1 { return 3; }
    if preset == 2 { return 4; }
    if preset == 3 { return 2; }
    5
}

fn kind_badge(k: FolderFileKind) -> const u8[:] {
    match k {
        Document => "DOC",
        Pdf => "PDF",
        Spreadsheet => "XLS",
        Image => "IMG",
        Code => "CODE",
    }
}

fn kind_label(ui: kui_ui::Ui&, k: FolderFileKind) -> const u8[:] {
    match k {
        Document => kui::tr(ui, "Document", "文档"),
        Pdf => "PDF",
        Spreadsheet => kui::tr(ui, "Spreadsheet", "电子表格"),
        Image => kui::tr(ui, "Image", "图片"),
        Code => kui::tr(ui, "Code", "代码"),
    }
}

fn kind_color(k: FolderFileKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Document => p.blue,
        Pdf => kui_ui::rgb(0xf04438),
        Spreadsheet => kui_ui::rgb(0x13b3a0),
        Image => p.amber,
        Code => p.purple,
    }
}

fn format_size_kb(kb: i64) -> u8[>..] {
    if kb >= 1024 {
        let tenths: i64 = ((kb * 10) + 512) / 1024;
        return str(tenths / 10, ".", tenths % 10, " MB");
    }
    str(kb, " KB")
}

fn preset_file_at(preset: i64, idx: i64) -> FolderFileItem {
    if preset == 1 {
        if idx == 0 {
            return FolderFileItem {
                id: "logo-system", name: "Logo-System", kind: FolderFileKind.Pdf,
                modified: "Yesterday", size_kb: 3240, owner: "Jonas Weber",
                excerpt: "Primary wordmark geometry, monochrome lockups, and minimum clearspace ratios.",
            };
        }
        if idx == 1 {
            return FolderFileItem {
                id: "color-tokens", name: "Color-Tokens", kind: FolderFileKind.Document,
                modified: "3 days ago", size_kb: 860, owner: "Jonas Weber",
                excerpt: "Neutral surface roles, dark-mode contrast pairs, and semantic status tokens.",
            };
        }
        return FolderFileItem {
            id: "type-specimens", name: "Type-Specimens", kind: FolderFileKind.Pdf,
            modified: "Last week", size_kb: 1920, owner: "Alex Morgan",
            excerpt: "Display and body scale pairings with tabular figure rules for financial tables.",
        };
    }
    if preset == 2 {
        if idx == 0 {
            return FolderFileItem {
                id: "role-scorecard", name: "Role-Scorecard", kind: FolderFileKind.Document,
                modified: "4 hours ago", size_kb: 390, owner: "Alex Morgan",
                excerpt: "Evaluation rubric for Senior Product Engineer across systems design and craft.",
            };
        }
        if idx == 1 {
            return FolderFileItem {
                id: "headcount-plan", name: "Headcount-Plan", kind: FolderFileKind.Spreadsheet,
                modified: "Yesterday", size_kb: 540, owner: "Alex Morgan",
                excerpt: "Approved Q3–Q4 engineering and design hiring plan by team.",
            };
        }
        if idx == 2 {
            return FolderFileItem {
                id: "interview-loop", name: "Interview-Loop", kind: FolderFileKind.Document,
                modified: "3 days ago", size_kb: 310, owner: "Alex Morgan",
                excerpt: "Structured 4-stage panel schedule with calibration prompts.",
            };
        }
        return FolderFileItem {
            id: "offer-bands", name: "Offer-Bands", kind: FolderFileKind.Spreadsheet,
            modified: "Last week", size_kb: 400, owner: "Jonas Weber",
            excerpt: "Compensation benchmarks and equity band ranges by level.",
        };
    }
    if preset == 3 {
        if idx == 0 {
            return FolderFileItem {
                id: "user-interviews", name: "User-Interviews", kind: FolderFileKind.Document,
                modified: "Yesterday", size_kb: 610, owner: "Alex Morgan",
                excerpt: "Synthesis of 14 customer sessions on multi-folder context and template reuse.",
            };
        }
        return FolderFileItem {
            id: "survey-synthesis", name: "Survey-Synthesis", kind: FolderFileKind.Spreadsheet,
            modified: "5 days ago", size_kb: 350, owner: "Alex Morgan",
            excerpt: "Cohort retention and feature adoption scores across 320 teams.",
        };
    }
    // Default: Q3 Campaign (5 files)
    if idx == 0 {
        return FolderFileItem {
            id: "campaign-brief", name: "Campaign-Brief", kind: FolderFileKind.Document,
            modified: "2 hours ago", size_kb: 680, owner: "Alex Morgan",
            excerpt: "Positioning narrative, target enterprise personas, launch milestones, and channel KPIs for Q3.",
        };
    }
    if idx == 1 {
        return FolderFileItem {
            id: "launch-plan", name: "Launch-Plan", kind: FolderFileKind.Pdf,
            modified: "Yesterday", size_kb: 1840, owner: "Jonas Weber",
            excerpt: "Day-by-day rollout sequence across product blog, partner announcements, and customer webinars.",
        };
    }
    if idx == 2 {
        return FolderFileItem {
            id: "media-budget", name: "Media-Budget", kind: FolderFileKind.Spreadsheet,
            modified: "Yesterday", size_kb: 520, owner: "Jonas Weber",
            excerpt: "Committed Q3 paid, partner co-marketing, and developer benchmark spend ($53,150 of $54,500).",
        };
    }
    if idx == 3 {
        return FolderFileItem {
            id: "ad-copy", name: "Ad-Copy", kind: FolderFileKind.Document,
            modified: "3 days ago", size_kb: 290, owner: "Alex Morgan",
            excerpt: "Approved headline variants, social proof callouts, and landing page CTAs.",
        };
    }
    FolderFileItem {
        id: "results-q2", name: "Results-Q2", kind: FolderFileKind.Spreadsheet,
        modified: "Last week", size_kb: 740, owner: "Alex Morgan",
        excerpt: "Baseline Q2 conversion funnel, CAC payback by channel, and attribution lift.",
    }
}

fn uploaded_file_at(slot: i64) -> FolderFileItem {
    if slot == 0 {
        return FolderFileItem {
            id: "upload-1", name: "Creative-Assets", kind: FolderFileKind.Pdf,
            modified: "Just now", size_kb: 1420, owner: "Alex Morgan",
            excerpt: "Newly uploaded file indexed for project folder threads.",
        };
    }
    if slot == 1 {
        return FolderFileItem {
            id: "upload-2", name: "Partner-Tracker", kind: FolderFileKind.Spreadsheet,
            modified: "Just now", size_kb: 480, owner: "Alex Morgan",
            excerpt: "Newly uploaded file indexed for project folder threads.",
        };
    }
    if slot == 2 {
        return FolderFileItem {
            id: "upload-3", name: "Messaging-FAQ", kind: FolderFileKind.Document,
            modified: "Just now", size_kb: 310, owner: "Alex Morgan",
            excerpt: "Newly uploaded file indexed for project folder threads.",
        };
    }
    FolderFileItem {
        id: "upload-4", name: "UTM-Matrix", kind: FolderFileKind.Spreadsheet,
        modified: "Just now", size_kb: 260, owner: "Alex Morgan",
        excerpt: "Newly uploaded file indexed for project folder threads.",
    }
}

fn render_doc_artwork(ui: kui_ui::Ui&, kind: FolderFileKind, p: kui::ProPalette) -> kui_ui::El {
    let tag_bg = kind_color(kind, p);
    var page = kui_ui::div(ui)
        .w(52.0)
        .pt(10.0)
        .px_pad(10.0)
        .pb(22.0)
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .flex_col()
        .gap(8.0);

    match kind {
        Pdf => {
            page = page
                .child(kui_ui::div(ui).w_full().h(14.0).rounded(2.0).bg(p.ink.opacity(0.07)))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(5.0)
                        .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                        .child(kui_ui::div(ui).w(26.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                        .child(kui_ui::div(ui).w(20.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11))),
                );
        },
        Spreadsheet => {
            var rows = kui_ui::div(ui).flex_col().gap(5.0);
            for r in 0..4 {
                let cbg = if r == 0 { p.ink.opacity(0.22) } else { p.ink.opacity(0.10) };
                rows = rows.child(
                    kui_ui::div(ui)
                        .flex_row()
                        .gap(3.0)
                        .child(kui_ui::div(ui).flex_1().h(2.0).rounded(1.0).bg(cbg))
                        .child(kui_ui::div(ui).flex_1().h(2.0).rounded(1.0).bg(cbg))
                        .child(kui_ui::div(ui).flex_1().h(2.0).rounded(1.0).bg(cbg)),
                );
            }
            page = page.child(rows);
        },
        _ => {
            page = page.child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(5.0)
                    .child(kui_ui::div(ui).w(20.0).h(2.5).rounded(1.0).bg(p.ink.opacity(0.18)))
                    .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                    .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                    .child(kui_ui::div(ui).w(26.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                    .child(kui_ui::div(ui).w(18.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11))),
            );
        },
    }

    kui_ui::div(ui)
        .relative()
        .w(56.0)
        .flex_col()
        .items_center()
        .child(page)
        .child(
            kui_ui::div(ui)
                .mt(-16.0)
                .ml(-28.0)
                .px_pad(4.5)
                .py_pad(2.0)
                .rounded(3.0)
                .bg(tag_bg)
                .child(kui_ui::text_el(ui, kind_badge(kind)).text_size(9.0).font_semibold().text_color(kui_ui::rgb(0xffffff))),
        )
}

fn render_channel_row(ui: kui_ui::Ui&, ch: const u8[:], plan: const u8[:], act: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .h(28.0)
        .px_pad(8.0)
        .border_t_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, ch).flex_1().truncate().text_size(11.5).text_color(p.ink))
        .child(kui_ui::text_el(ui, plan).w(62.0).text_size(11.5).text_color(p.text))
        .child(kui_ui::text_el(ui, act).w(62.0).text_size(11.5).text_color(p.text))
}

fn render_checklist_row(ui: kui_ui::Ui&, label: const u8[:], done: bool, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, if done { kui::ProIcon.Check } else { kui::ProIcon.Clock }, 12.0, if done { p.green } else { p.faint }))
        .child(kui_ui::text_el(ui, label).text_size(11.5).text_color(if done { p.muted } else { p.ink }))
}

fn render_msg_bubble(ui: kui_ui::Ui&, is_user: bool, text: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let avatar = if is_user {
        kui::pro_person_avatar(ui, "Alex Morgan", 22.0)
    } else {
        kui::pro_agent_avatar(ui, "folder-assistant", 22.0)
    };
    kui_ui::div(ui)
        .p(9.0)
        .rounded(9.0)
        .bg(if is_user { p.chip } else { p.card })
        .border_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_start()
        .gap(8.0)
        .child(avatar)
        .child(kui_ui::text_el(ui, text).flex_1().min_w(0.0).text_size(12.0).text_color(p.ink))
}

fn render_inspector(st: State&, ui: kui_ui::Ui&, root_id: u64, active_file_count: i64, total_kb: i64, p: kui::ProPalette) -> kui_ui::El {
    let folder_name = folder_name_for(st.folder_preset);
    let is_ws = st.panel_mode == 2;

    let close_btn, close_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-insp-close"),
        kui::ProIcon.Close,
        kui::tr(ui, "Close panel", "关闭面板"),
        26.0,
        false,
    );
    if close_hit { st.panel_mode = 0; }

    let tab_prev_eid = kui_ui::eid_child(root_id, "insp-prev");
    let tab_ws_eid = kui_ui::eid_child(root_id, "insp-ws");
    if ui.was_clicked(tab_prev_eid) { st.panel_mode = 1; }
    if ui.was_clicked(tab_ws_eid) { st.panel_mode = 2; }

    let mode_bar = kui_ui::div(ui)
        .px_pad(12.0)
        .py_pad(8.0)
        .border_b_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(tab_prev_eid)
                .role(kgpui::Role.Tab)
                .tab_index(0)
                .h(26.0)
                .px_pad(9.0)
                .rounded(6.0)
                .bg(if !is_ws { p.select } else { kgpui::transparent_black() })
                .hover_bg(if !is_ws { p.select } else { p.hover })
                .border_1()
                .border_color(if !is_ws { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Eye, 12.0, if !is_ws { p.ink } else { p.muted }))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Preview", "文件预览")).text_size(12.0).text_color(if !is_ws { p.ink } else { p.muted }).whitespace_nowrap()),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(tab_ws_eid)
                .role(kgpui::Role.Tab)
                .tab_index(0)
                .h(26.0)
                .px_pad(9.0)
                .rounded(6.0)
                .bg(if is_ws { p.select } else { kgpui::transparent_black() })
                .hover_bg(if is_ws { p.select } else { p.hover })
                .border_1()
                .border_color(if is_ws { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.0, if is_ws { p.ink } else { p.muted }))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Folder assistant", "文件夹助手")).text_size(12.0).text_color(if is_ws { p.ink } else { p.muted }).whitespace_nowrap()),
        );

    var body = kui_ui::div(ui);
    var head_title: const u8[:] = folder_name;
    var head_icon = kui::ProIcon.ProjectFolder;

    if !is_ws {
        let f_idx = st.selected_file_idx;
        let f = if f_idx >= 100 {
            uploaded_file_at(f_idx - 100)
        } else {
            let max_n = preset_file_count(st.folder_preset);
            let safe_i = if f_idx >= 0 && f_idx < max_n { f_idx } else { 0 };
            preset_file_at(st.folder_preset, safe_i)
        };
        head_title = f.name;
        head_icon = kui::ProIcon.PageDoc;

        let is_sheet = match f.kind { Spreadsheet => true, _ => false };
        let denom = if total_kb > 0 { total_kb } else { 1 };
        var share_f: f32 = (f.size_kb as f32) / denom;
        if share_f < 0.05 { share_f = 0.05; }
        if share_f > 1.0 { share_f = 1.0; }

        let work_btn, work_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-ql-work"),
            kui::ProIcon.NewChat,
            kui::tr(ui, "Work in folder", "在文件夹中协作"),
            kui::ProBtnStyle.Primary,
            28.0,
        );
        if work_hit { st.panel_mode = 2; }

        let del_btn, del_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-ql-del-file"),
            kui::ProIcon.Trash,
            kui::tr(ui, "Delete", "删除"),
            kui::ProBtnStyle.Danger,
            28.0,
        );
        if del_hit && f_idx < 100 {
            st.deleted_mask = st.deleted_mask | (1 << f_idx);
            st.panel_mode = 0;
            st.toast_code = 3;
        }

        let artifact = if is_sheet {
            kui_ui::div(ui)
                .rounded(9.0)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .h(26.0)
                        .px_pad(8.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, "Channel").flex_1().text_size(11.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, "Planned").w(62.0).text_size(11.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, "Actual").w(62.0).text_size(11.0).font_medium().text_color(p.muted)),
                )
                .child(render_channel_row(ui, "Launch video", "$18,000", "$17,400", p))
                .child(render_channel_row(ui, "Partner co-mktg", "$24,500", "$24,500", p))
                .child(render_channel_row(ui, "Benchmarks", "$12,000", "$11,250", p))
                .child(render_channel_row(ui, "Total", "$54,500", "$53,150", p))
        } else {
            kui_ui::div(ui)
                .p(12.0)
                .rounded(9.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(8.0)
                .child(kui_ui::text_el(ui, f.excerpt).text_size(12.5).text_color(p.text))
                .child(
                    kui_ui::div(ui)
                        .pt(6.0)
                        .border_t_1()
                        .border_color(p.line_soft)
                        .flex_col()
                        .gap(5.0)
                        .child(render_checklist_row(ui, kui::tr(ui, "Approved messaging & positioning", "已审定核心传播口径"), true, p))
                        .child(render_checklist_row(ui, kui::tr(ui, "Partner quote sign-off", "合作方引言确认"), true, p))
                        .child(render_checklist_row(ui, kui::tr(ui, "Final Thursday 09:00 UTC publish", "周四 09:00 UTC 正式发布"), false, p)),
                )
        };

        body = kui_ui::div(ui)
            .p(12.0)
            .flex_col()
            .gap(13.0)
            .child(
                kui_ui::div(ui)
                    .h(124.0)
                    .rounded(10.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(render_doc_artwork(ui, f.kind, p)),
            )
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, f.name).text_size(14.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, str(kind_label(ui, f.kind), " · ", format_size_kb(f.size_kb), " · ", f.modified)).text_size(12.0).text_color(p.muted)),
            )
            .child(artifact)
            .child(
                kui_ui::div(ui)
                    .rounded(10.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .p(10.0)
                    .flex_col()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Owner", "所有者")).text_size(12.0).text_color(p.muted))
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(6.0)
                                    .child(kui::pro_person_avatar(ui, f.owner, 18.0))
                                    .child(kui_ui::text_el(ui, f.owner).text_size(12.0).text_color(p.ink)),
                            ),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Folder", "所属文件夹")).text_size(12.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, folder_name).text_size(12.0).text_color(p.ink)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .gap(5.0)
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .justify_between()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Folder size share", "文件夹容量占比")).text_size(12.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, format_size_kb(f.size_kb)).text_size(12.0).text_color(p.ink)),
                            )
                            .child(kui::pro_spring_bar(ui, share_f, kind_color(f.kind, p), 4.0)),
                    ),
            )
            .child(kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0).child(work_btn).child(del_btn));
    } else {
        // Folder assistant workspace
        let notion_eid = kui_ui::eid_child(root_id, "src-notion");
        let gdrive_eid = kui_ui::eid_child(root_id, "src-gdrive");
        if ui.was_clicked(notion_eid) { st.notion_connected = !st.notion_connected; }
        if ui.was_clicked(gdrive_eid) { st.gdrive_connected = !st.gdrive_connected; }

        let th0_eid = kui_ui::eid_child(root_id, "fth-0");
        let th1_eid = kui_ui::eid_child(root_id, "fth-1");
        if ui.was_clicked(th0_eid) { st.active_thread = 0; }
        if ui.was_clicked(th1_eid) { st.active_thread = 1; }

        let send_eid = kui_ui::eid_child(root_id, "send-prompt");
        if ui.was_clicked(send_eid) {
            st.extra_turn_sent = true;
            st.toast_code = 4;
        }

        var msgs = kui_ui::div(ui).flex_col().gap(8.0);
        if st.active_thread == 0 {
            msgs = msgs
                .child(render_msg_bubble(ui, true, "Summarize any budget variance against our launch milestones.", p))
                .child(render_msg_bubble(ui, false, "Across Media-Budget and Campaign-Brief, $53,150 of the $54,500 cap is committed (-$1,350 under budget), with Thursday 09:00 UTC locked for launch.", p));
        } else {
            msgs = msgs
                .child(render_msg_bubble(ui, true, "Do the Ad-Copy headlines match the tone in Launch-Plan?", p))
                .child(render_msg_bubble(ui, false, "Yes — all three primary headlines emphasize fast setup and shared workspace governance without unverified claims.", p));
        }
        if st.extra_turn_sent {
            msgs = msgs
                .child(render_msg_bubble(ui, true, "Check partner budget delta against Q2 baseline.", p))
                .child(render_msg_bubble(ui, false, str("Checked ", active_file_count, " files in ", folder_name, ": Partner co-marketing is flat at $24,500 vs plan with +14% projected CAC payback."), p));
        }

        body = kui_ui::div(ui)
            .p(12.0)
            .flex_col()
            .gap(12.0)
            .child(
                kui_ui::div(ui)
                    .p(10.0)
                    .rounded(10.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Note, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Project instructions", "项目专属指令")).text_size(11.5).font_medium().text_color(p.ink)),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            "Ground every answer in Q3 Campaign brief milestones, approved ad copy, and the $54,500 channel budget cap.",
                        )
                        .text_size(12.0)
                        .text_color(p.muted),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .h(26.0)
                            .px_pad(8.0)
                            .rounded(7.0)
                            .bg(p.chip)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Folder, 12.0, p.blue))
                            .child(kui_ui::text_el(ui, str(active_file_count, " ", kui::tr(ui, "folder files", "个文件夹文档"))).text_size(11.5).text_color(p.ink).whitespace_nowrap()),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(notion_eid)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .h(26.0)
                            .pl(5.0)
                            .pr(8.0)
                            .rounded(7.0)
                            .bg(if st.notion_connected { p.card } else { p.chip })
                            .border_1()
                            .border_color(if st.notion_connected { p.line_strong } else { p.line })
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .cursor_pointer()
                            .child(kui::pro_app_tile(ui, "Notion", 16.0))
                            .child(kui_ui::text_el(ui, "Notion").text_size(11.5).text_color(if st.notion_connected { p.ink } else { p.faint }).whitespace_nowrap()),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(gdrive_eid)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .h(26.0)
                            .pl(5.0)
                            .pr(8.0)
                            .rounded(7.0)
                            .bg(if st.gdrive_connected { p.card } else { p.chip })
                            .border_1()
                            .border_color(if st.gdrive_connected { p.line_strong } else { p.line })
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .cursor_pointer()
                            .child(kui::pro_app_tile(ui, "Google Drive", 16.0))
                            .child(kui_ui::text_el(ui, "Google Drive").text_size(11.5).text_color(if st.gdrive_connected { p.ink } else { p.faint }).whitespace_nowrap()),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(th0_eid)
                            .role(kgpui::Role.Tab)
                            .tab_index(0)
                            .h(26.0)
                            .px_pad(8.0)
                            .rounded(6.0)
                            .bg(if st.active_thread == 0 { p.select } else { p.card })
                            .border_1()
                            .border_color(if st.active_thread == 0 { p.line_strong } else { p.line })
                            .flex_row()
                            .items_center()
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, str(folder_name, " budget")).text_size(11.5).text_color(if st.active_thread == 0 { p.ink } else { p.muted }).whitespace_nowrap()),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(th1_eid)
                            .role(kgpui::Role.Tab)
                            .tab_index(0)
                            .h(26.0)
                            .px_pad(8.0)
                            .rounded(6.0)
                            .bg(if st.active_thread == 1 { p.select } else { p.card })
                            .border_1()
                            .border_color(if st.active_thread == 1 { p.line_strong } else { p.line })
                            .flex_row()
                            .items_center()
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, "Headline variants").text_size(11.5).text_color(if st.active_thread == 1 { p.ink } else { p.muted }).whitespace_nowrap()),
                    ),
            )
            .child(msgs)
            .child(
                kui_ui::div(ui)
                    .p(8.0)
                    .rounded(10.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(6.0)
                    .child(
                        kui_ui::text_el(ui, str(kui::tr(ui, "Ask anything in ", "在此文件夹提问："), folder_name, "…"))
                            .flex_1()
                            .min_w(0.0)
                            .truncate()
                            .text_size(12.0)
                            .text_color(p.faint),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(send_eid)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .size(26.0)
                            .rounded_full()
                            .bg(p.primary)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 13.0, p.on_primary)),
                    ),
            );
    }

    kui_ui::div(ui)
        .w(336.0)
        .flex_none()
        .h_full()
        .min_h(0.0)
        .bg(p.panel)
        .border_l_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .h(46.0)
                .px_pad(14.0)
                .flex_none()
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(kui::pro_icon(ui, head_icon, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, head_title).text_size(13.0).font_medium().text_color(p.ink).truncate()),
                )
                .child(close_btn),
        )
        .child(mode_bar)
        .child(kui_ui::div(ui).flex_1().min_h(0.0).overflow_y_scroll().child(body))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let folder_name = folder_name_for(st.folder_preset);
    let base_count = preset_file_count(st.folder_preset);
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };

    // Calculate visible files and total size
    var active_cnt: i64 = 0;
    var total_kb: i64 = 0;
    if !st.empty {
        for ui_i in 0..st.uploaded_count {
            active_cnt += 1;
            total_kb += uploaded_file_at(ui_i).size_kb;
        }
        for i in 0..base_count {
            if ((st.deleted_mask >> i) & 1) == 0 {
                active_cnt += 1;
                total_kb += preset_file_at(st.folder_preset, i).size_kb;
            }
        }
    }

    // Header buttons
    let more_btn, more_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-more-btn"),
        kui::ProIcon.MoreHorizontal,
        kui::tr(ui, "More", "更多操作"),
        28.0,
        st.more_menu_open,
    );
    if more_hit {
        st.more_menu_open = !st.more_menu_open;
        st.share_menu_open = false;
    }

    let share_btn, share_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-share-btn"),
        kui::ProIcon.Users,
        kui::tr(ui, "Share", "共享"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if share_hit {
        st.share_menu_open = !st.share_menu_open;
        st.more_menu_open = false;
    }

    let upload_btn, upload_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-upload-btn"),
        kui::ProIcon.Upload,
        kui::tr(ui, "Upload files", "上传文件"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    if upload_hit {
        st.empty = false;
        if st.uploaded_count < 4 {
            st.selected_file_idx = 100 + st.uploaded_count;
            st.uploaded_count += 1;
            st.panel_mode = 1;
            st.toast_code = 1;
        }
    }

    // Action drawers (More / Share)
    var action_drawer = kui_ui::div(ui);
    if st.more_menu_open {
        let m_work_btn, m_work_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-m-work"),
            kui::ProIcon.NewChat,
            kui::tr(ui, "Work in folder", "在文件夹中协作"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        let m_clear_btn, m_clear_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-m-clear"),
            if st.empty || active_cnt == 0 { kui::ProIcon.Refresh } else { kui::ProIcon.Trash },
            if st.empty || active_cnt == 0 { kui::tr(ui, "Restore sample files", "恢复示例文件") } else { kui::tr(ui, "Clear folder files", "清空文件夹") },
            if st.empty || active_cnt == 0 { kui::ProBtnStyle.Secondary } else { kui::ProBtnStyle.Danger },
            28.0,
        );
        if m_work_hit { st.more_menu_open = false; st.panel_mode = 2; }
        if m_clear_hit {
            st.more_menu_open = false;
            if st.empty || active_cnt == 0 {
                st.empty = false;
                st.deleted_mask = 0;
            } else {
                st.empty = true;
            }
        }
        action_drawer = kui_ui::div(ui)
            .mt(10.0)
            .p(10.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(8.0)
            .child(m_work_btn)
            .child(m_clear_btn);
    } else if st.share_menu_open {
        let sw_ws, _ = kui::pro_switch(ui, str(st.id_str, "-sh-ws"), st.shared, kui::tr(ui, "Share with workspace", "与工作区共享"));
        let sw_not, _ = kui::pro_switch(ui, str(st.id_str, "-sh-not"), st.notion_connected, "Notion");
        let sw_gd, _ = kui::pro_switch(ui, str(st.id_str, "-sh-gd"), st.gdrive_connected, "Google Drive");
        let copy_btn, copy_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-copy-link"),
            kui::ProIcon.Link,
            kui::tr(ui, "Copy folder link", "复制文件夹链接"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        if copy_hit {
            st.share_menu_open = false;
            st.toast_code = 2;
        }
        action_drawer = kui_ui::div(ui)
            .mt(10.0)
            .p(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(kui_ui::text_el(ui, str(kui::tr(ui, "Share with ", "共享给 "), st.workspace)).text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Members can view & chat with files", "工作区成员可查看并引用文件")).text_size(11.5).text_color(p.muted)),
                    )
                    .child(sw_ws),
            )
            .child(kui_ui::div(ui).h(1.0).bg(p.line))
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "CONNECTED SOURCES", "已连接数据源")).text_size(11.0).font_medium().text_color(p.faint))
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(7.0)
                                    .child(kui::pro_app_tile(ui, "Notion", 18.0))
                                    .child(kui_ui::text_el(ui, "Notion · Launch wiki").text_size(12.5).text_color(p.ink)),
                            )
                            .child(sw_not),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(7.0)
                                    .child(kui::pro_app_tile(ui, "Google Drive", 18.0))
                                    .child(kui_ui::text_el(ui, "Google Drive · Creative assets").text_size(12.5).text_color(p.ink)),
                            )
                            .child(sw_gd),
                    ),
            )
            .child(kui_ui::div(ui).flex_row().child(copy_btn));
    }

    // Files grid
    var files_body = kui_ui::div(ui).mt(20.0);
    if st.empty || active_cnt == 0 {
        let start_ws_btn, start_ws_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-empty-ws"),
            kui::ProIcon.NewChat,
            kui::tr(ui, "Work in folder", "在文件夹中协作"),
            kui::ProBtnStyle.Primary,
            28.0,
        );
        if start_ws_hit { st.panel_mode = 2; }
        files_body = files_body.child(
            kui_ui::div(ui)
                .rounded(12.0)
                .border_1()
                .border_color(p.line)
                .p(16.0)
                .flex_col()
                .items_center()
                .gap(12.0)
                .child(kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Folder,
                    kui::tr(ui, "No files yet", "暂无文件"),
                    kui::tr(ui, "Upload documents or spreadsheets, or start a chat scoped to this folder.", "上传文档或表格，或在此文件夹内发起对话。"),
                ))
                .child(start_ws_btn),
        );
    } else {
        var grid = kui_ui::div(ui).flex_row().flex_wrap().gap(12.0);
        // Newly uploaded files first
        var u_i: i64 = st.uploaded_count - 1;
        while u_i >= 0 {
            let f = uploaded_file_at(u_i);
            let f_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "ufcard"), u_i);
            let fid_num = 100 + u_i;
            if ui.was_clicked(f_eid) {
                st.selected_file_idx = fid_num;
                st.panel_mode = 1;
            }
            let sel = st.selected_file_idx == fid_num;
            grid = grid.child(render_file_card(ui, f_eid, f, sel, frame_bg, p));
            u_i -= 1;
        }
        // Preset files
        for i in 0..base_count {
            if ((st.deleted_mask >> i) & 1) == 0 {
                let f = preset_file_at(st.folder_preset, i);
                let f_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "pfcard"), i);
                if ui.was_clicked(f_eid) {
                    st.selected_file_idx = i;
                    st.panel_mode = 1;
                }
                let sel = st.selected_file_idx == i;
                grid = grid.child(render_file_card(ui, f_eid, f, sel, frame_bg, p));
            }
        }
        files_body = files_body.child(grid);
    }

    let crumbs = kui_ui::div(ui)
        .h(46.0)
        .flex_none()
        .px_pad(20.0)
        .bg(p.panel)
        .border_b_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Files", "文件")).text_size(13.0).text_color(p.muted))
        .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
        .child(kui_ui::text_el(ui, folder_name).text_size(13.0).font_medium().text_color(p.ink));

    var scroll_inner = kui_ui::div(ui)
        .pt(14.0)
        .px_pad(28.0)
        .pb(44.0)
        .flex_col();

    if st.toast_code > 0 {
        let msg: u8[>..] = if st.toast_code == 1 {
            str(kui::tr(ui, "Uploaded file to ", "已上传文件至 "), folder_name)
        } else if st.toast_code == 2 {
            str(kui::tr(ui, "Folder link copied", "已复制文件夹链接"))
        } else if st.toast_code == 3 {
            str(kui::tr(ui, "File removed from folder", "已从文件夹移除文件"))
        } else {
            str(kui::tr(ui, "Folder assistant answered with ", "文件夹助手已结合 "), active_cnt, kui::tr(ui, " files", " 份文档回答"))
        };
        scroll_inner = scroll_inner.child(kui_ui::div(ui).mb(10.0).child(kui::pro_toast_banner(ui, msg, p.green_ink)));
    }

    scroll_inner = scroll_inner
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_svg(ui, BACK_ARROW_SVG, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Files", "文件")).text_size(13.0).text_color(p.muted)),
        )
        .child(
            kui_ui::div(ui)
                .mt(18.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui::pro_svg(ui, FOLDER_MARK_SVG, 26.0, 67.0, kui_ui::rgb(0xffffff)))
                        .child(kui_ui::text_el(ui, folder_name).text_size(22.0).font_medium().text_color(p.strong)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(more_btn)
                        .child(share_btn)
                        .child(upload_btn),
                ),
        )
        .child(action_drawer)
        .child(files_body);

    let main_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .min_h(0.0)
        .bg(p.panel)
        .flex_col()
        .child(crumbs)
        .child(kui_ui::div(ui).flex_1().min_h(0.0).overflow_y_scroll().child(scroll_inner));

    var page = kui_ui::div(ui).size_full().min_h(0.0).flex_row().child(main_col);
    if st.panel_mode > 0 {
        page = page.child(render_inspector(st, ui, root_id, active_cnt, total_kb, p));
    }

    let navs: kui::ShellNavItem[8] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "search", label: kui::tr(ui, "Search", "搜索"), icon: kui::ProIcon.Search, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "5" },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.ProjectFolder, badge: "3" },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.ProjectFolder, badge: "4" },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.ProjectFolder, badge: "2" },
    ];

    let shell, next_nav = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        st.workspace,
        navs,
        st.active_nav,
        st.sidebar_open,
        page,
        false,
    );
    if next_nav != st.active_nav {
        st.active_nav = next_nav;
        if next_nav >= 4 && next_nav <= 7 {
            st.folder_preset = next_nav - 4;
            st.deleted_mask = 0;
            st.selected_file_idx = 0;
            st.empty = false;
        }
    }
    shell
}

fn render_file_card(ui: kui_ui::Ui&, eid: u64, f: FolderFileItem, sel: bool, frame_bg: kgpui::Hsla, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_1()
        .min_w(160.0)
        .flex_col()
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .h(132.0)
                .p(3.0)
                .rounded(12.0)
                .bg(frame_bg)
                .border_1()
                .border_color(if sel { p.focus } else { p.line })
                .child(
                    kui_ui::div(ui)
                        .size_full()
                        .rounded(10.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line_soft)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_doc_artwork(ui, f.kind, p)),
                ),
        )
        .child(kui_ui::text_el(ui, f.name).mt(8.0).truncate().text_size(13.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, str(kind_label(ui, f.kind), " · ", f.modified)).truncate().text_size(11.5).text_color(p.muted))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo-folder-state");
    let s1 = kui_ui::eid_child(sid, "s1");
    let s2 = kui_ui::eid_child(sid, "s2");
    let s3 = kui_ui::eid_child(sid, "s3");
    let s4 = kui_ui::eid_child(sid, "s4");
    let s5 = kui_ui::eid_child(sid, "s5");
    let s6 = kui_ui::eid_child(sid, "s6");
    let s7 = kui_ui::eid_child(sid, "s7");
    var st = new("folder-demo");
    if ui.state_of(sid).initialized {
        st.active_nav = ui.state_of(sid).int_val;
        st.sidebar_open = ui.state_of(sid).bool_val;
        st.folder_preset = ui.state_of(s1).int_val;
        st.shared = ui.state_of(s1).bool_val;
        st.panel_mode = ui.state_of(s2).int_val;
        st.empty = ui.state_of(s2).bool_val;
        st.selected_file_idx = ui.state_of(s3).int_val;
        st.notion_connected = ui.state_of(s3).bool_val;
        st.deleted_mask = ui.state_of(s4).int_val;
        st.gdrive_connected = ui.state_of(s4).bool_val;
        st.uploaded_count = ui.state_of(s5).int_val;
        st.more_menu_open = ui.state_of(s5).bool_val;
        st.active_thread = ui.state_of(s6).int_val;
        st.share_menu_open = ui.state_of(s6).bool_val;
        st.toast_code = ui.state_of(s7).int_val;
        st.extra_turn_sent = ui.state_of(s7).bool_val;
    } else {
        st.active_nav = 4;
        st.sidebar_open = true;
        st.shared = true;
        st.notion_connected = true;
        st.gdrive_connected = true;
        st.panel_mode = 1;
        st.selected_file_idx = 0;
    }
    let el = st.render(ui);
    { let r .= ui.state_of(sid); r.initialized = true; r.int_val = st.active_nav; r.bool_val = st.sidebar_open; }
    { let r .= ui.state_of(s1); r.int_val = st.folder_preset; r.bool_val = st.shared; }
    { let r .= ui.state_of(s2); r.int_val = st.panel_mode; r.bool_val = st.empty; }
    { let r .= ui.state_of(s3); r.int_val = st.selected_file_idx; r.bool_val = st.notion_connected; }
    { let r .= ui.state_of(s4); r.int_val = st.deleted_mask; r.bool_val = st.gdrive_connected; }
    { let r .= ui.state_of(s5); r.int_val = st.uploaded_count; r.bool_val = st.more_menu_open; }
    { let r .= ui.state_of(s6); r.int_val = st.active_thread; r.bool_val = st.share_menu_open; }
    { let r .= ui.state_of(s7); r.int_val = st.toast_code; r.bool_val = st.extra_turn_sent; }
    el
}
