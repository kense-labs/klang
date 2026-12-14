// Files — Workspace folder overview and reusable file template gallery inside AppShell.
// Pairs filterable, sortable project folders (Grid and List modes), reusable document template
// cards with miniature artwork previews, storage quota bar, and Quick Look inspector.
// Faithful pure-K source-to-source port of KUI registry/src/components/files.rs.

namespace kui_files;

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
let SORT_ASC_SVG: const u8[:] = "<path d=\"M7 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19L17 4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10 6.99998C10 6.99998 7.79053 4.00001 6.99998 4C6.20942 3.99999 4 7 4 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20 17C20 17 17.7905 20 17 20C16.2094 20 14 17 14 17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SORT_DESC_SVG: const u8[:] = "<path d=\"M7 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19L17 4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10 17C10 17 7.79053 20 6.99998 20C6.20942 20 4 17 4 17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20 7C20 7 17.7905 4 17 4C16.2094 4 14 7 14 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let VIEW_GRID_SVG: const u8[:] = "<path d=\"M3.88884 9.66294C4.39329 10 5.09552 10 6.49998 10C7.90445 10 8.60668 10 9.11113 9.66294C9.32951 9.51702 9.51701 9.32952 9.66292 9.11114C9.99998 8.60669 9.99998 7.90446 9.99998 6.5C9.99998 5.09554 9.99998 4.39331 9.66292 3.88886C9.51701 3.67048 9.32951 3.48298 9.11113 3.33706C8.60668 3 7.90445 3 6.49998 3C5.09552 3 4.39329 3 3.88884 3.33706C3.67046 3.48298 3.48296 3.67048 3.33705 3.88886C2.99998 4.39331 2.99998 5.09554 2.99998 6.5C2.99998 7.90446 2.99998 8.60669 3.33705 9.11114C3.48296 9.32952 3.67046 9.51702 3.88884 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14.8888 9.66294C15.3933 10 16.0955 10 17.5 10C18.9044 10 19.6067 10 20.1111 9.66294C20.3295 9.51702 20.517 9.32952 20.6629 9.11114C21 8.60669 21 7.90446 21 6.5C21 5.09554 21 4.39331 20.6629 3.88886C20.517 3.67048 20.3295 3.48298 20.1111 3.33706C19.6067 3 18.9044 3 17.5 3C16.0955 3 15.3933 3 14.8888 3.33706C14.6705 3.48298 14.483 3.67048 14.337 3.88886C14 4.39331 14 5.09554 14 6.5C14 7.90446 14 8.60669 14.337 9.11114C14.483 9.32952 14.6705 9.51702 14.8888 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3.88884 20.6629C4.39329 21 5.09552 21 6.49998 21C7.90445 21 8.60668 21 9.11113 20.6629C9.32951 20.517 9.51701 20.3295 9.66292 20.1111C9.99998 19.6067 9.99998 18.9045 9.99998 17.5C9.99998 16.0955 9.99998 15.3933 9.66292 14.8889C9.51701 14.6705 9.32951 14.483 9.11113 14.3371C8.60668 14 7.90445 14 6.49998 14C5.09552 14 4.39329 14 3.88884 14.3371C3.67046 14.483 3.48296 14.6705 3.33705 14.8889C2.99998 15.3933 2.99998 16.0955 2.99998 17.5C2.99998 18.9045 2.99998 19.6067 3.33705 20.1111C3.48296 20.3295 3.67046 20.517 3.88884 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14.8888 20.6629C15.3933 21 16.0955 21 17.5 21C18.9044 21 19.6067 21 20.1111 20.6629C20.3295 20.517 20.517 20.3295 20.6629 20.1111C21 19.6067 21 18.9045 21 17.5C21 16.0955 21 15.3933 20.6629 14.8889C20.517 14.6705 20.3295 14.483 20.1111 14.3371C19.6067 14 18.9044 14 17.5 14C16.0955 14 15.3933 14 14.8888 14.3371C14.6705 14.483 14.483 14.6705 14.337 14.8889C14 15.3933 14 16.0955 14 17.5C14 18.9045 14 19.6067 14.337 20.1111C14.483 20.3295 14.6705 20.517 14.8888 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let FUNNEL_SVG: const u8[:] = "<path d=\"M8.85746 12.5061C6.36901 10.6456 4.59564 8.59915 3.62734 7.44867C3.3276 7.09253 3.22938 6.8319 3.17033 6.3728C2.96811 4.8008 2.86701 4.0148 3.32795 3.5074C3.7889 3 4.60404 3 6.23433 3H17.7657C19.396 3 20.2111 3 20.672 3.5074C21.133 4.0148 21.0319 4.8008 20.8297 6.37281C20.7706 6.83191 20.6724 7.09254 20.3726 7.44867C19.403 8.60062 17.6261 10.6507 15.1326 12.5135C14.907 12.6821 14.7583 12.9567 14.7307 13.2614C14.4837 15.992 14.2559 17.4876 14.1141 18.2442C13.8853 19.4657 12.1532 20.2006 11.226 20.8563C10.6741 21.2466 10.0043 20.782 9.93278 20.1778C9.79643 19.0261 9.53961 16.6864 9.25927 13.2614C9.23409 12.9539 9.08486 12.6761 8.85746 12.5061Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

enum FileAccess {
    Shared,
    Private,
}

enum FileDocKind {
    Document,
    Spreadsheet,
    Pdf,
    Image,
    Code,
}

enum FolderTab {
    All,
    Shared,
    Private,
}

enum FolderViewMode {
    Grid,
    List,
}

enum TemplateOwnerTab {
    All,
    Mine,
    SharedWithMe,
}

enum FileSortField {
    Name,
    Modified,
    Size,
    Owner,
}

struct FilesFolderItem {
    id: const u8[:],
    name: const u8[:],
    access: FileAccess,
    file_count: i64,
    owner: const u8[:],
    modified: const u8[:],
    modified_rank: i64,
    size_kb: i64,
}

struct FilesTemplateItem {
    id: const u8[:],
    name: const u8[:],
    kind: FileDocKind,
    owner: const u8[:],
    access: FileAccess,
    modified: const u8[:],
    size_kb: i64,
    summary: const u8[:],
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    active_nav: i64 = 2,
    sidebar_open: bool = true,
    learn_more_open: bool = false,
    folder_tab: FolderTab = FolderTab.All,
    folder_view: FolderViewMode = FolderViewMode.Grid,
    folder_sort_field: FileSortField = FileSortField.Name,
    folder_sort_asc: bool = true,
    template_tab: TemplateOwnerTab = TemplateOwnerTab.All,
    template_kind_filter: i64 = -1, // -1=All, 0=Doc, 1=Xls, 2=Pdf, 3=Img, 4=Code
    template_sort_asc: bool = true,
    type_menu_open: bool = false,
    // Bits 0..5 active folders (default 0b1111 = 4 canonical folders, bits 4..5 created folders)
    folder_active_mask: i64 = 15,
    folder_shared_mask: i64 = 21, // bits 0, 2, 4 shared (Brand assets, Q3 Campaign, new folder 1)
    // Bits 0..5 active templates (default 0b1111 = 4 canonical templates, bits 4..5 added templates)
    tpl_active_mask: i64 = 15,
    tpl_shared_mask: i64 = 3, // bits 0, 1 shared (Brand-Guidelines, Campaign-Budget)
    // Quick look selection: ql_kind: 0=none, 1=folder, 2=template; ql_idx: 0..5
    ql_kind: i64 = 0,
    ql_idx: i64 = 0,
    toast_code: i64 = 0,
}

fn new(id: const u8[:] = "files") -> State {
    State { id_str: id }
}

fn access_label(ui: kui_ui::Ui&, a: FileAccess) -> const u8[:] {
    match a {
        Shared => kui::tr(ui, "Shared", "已共享"),
        Private => kui::tr(ui, "Private", "私密"),
    }
}

fn access_icon(a: FileAccess) -> kui::ProIcon {
    match a {
        Shared => kui::ProIcon.Users,
        Private => kui::ProIcon.KeyLock,
    }
}

fn kind_from_i64(k: i64) -> FileDocKind {
    if k == 1 { return FileDocKind.Spreadsheet; }
    if k == 2 { return FileDocKind.Pdf; }
    if k == 3 { return FileDocKind.Image; }
    if k == 4 { return FileDocKind.Code; }
    FileDocKind.Document
}

fn kind_to_i64(k: FileDocKind) -> i64 {
    match k {
        Document => 0,
        Spreadsheet => 1,
        Pdf => 2,
        Image => 3,
        Code => 4,
    }
}

fn kind_badge(k: FileDocKind) -> const u8[:] {
    match k {
        Document => "DOC",
        Spreadsheet => "XLS",
        Pdf => "PDF",
        Image => "IMG",
        Code => "CODE",
    }
}

fn kind_label(ui: kui_ui::Ui&, k: FileDocKind) -> const u8[:] {
    match k {
        Document => kui::tr(ui, "Document", "文档"),
        Spreadsheet => kui::tr(ui, "Spreadsheet", "电子表格"),
        Pdf => "PDF",
        Image => kui::tr(ui, "Image", "图片"),
        Code => kui::tr(ui, "Code", "代码"),
    }
}

fn kind_color(k: FileDocKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Document => p.blue,
        Spreadsheet => kui_ui::rgb(0x13b3a0),
        Pdf => kui_ui::rgb(0xf04438),
        Image => p.amber,
        Code => p.purple,
    }
}

fn folder_tab_from_i64(v: i64) -> FolderTab {
    if v == 1 { return FolderTab.Shared; }
    if v == 2 { return FolderTab.Private; }
    FolderTab.All
}

fn folder_tab_to_i64(t: FolderTab) -> i64 {
    match t { All => 0, Shared => 1, Private => 2 }
}

fn tpl_tab_from_i64(v: i64) -> TemplateOwnerTab {
    if v == 1 { return TemplateOwnerTab.Mine; }
    if v == 2 { return TemplateOwnerTab.SharedWithMe; }
    TemplateOwnerTab.All
}

fn tpl_tab_to_i64(t: TemplateOwnerTab) -> i64 {
    match t { All => 0, Mine => 1, SharedWithMe => 2 }
}

fn sort_field_from_i64(v: i64) -> FileSortField {
    if v == 1 { return FileSortField.Modified; }
    if v == 2 { return FileSortField.Size; }
    if v == 3 { return FileSortField.Owner; }
    FileSortField.Name
}

fn sort_field_to_i64(f: FileSortField) -> i64 {
    match f { Name => 0, Modified => 1, Size => 2, Owner => 3 }
}

fn format_size_kb(kb: i64) -> u8[>..] {
    if kb >= 1024 {
        let tenths: i64 = ((kb * 10) + 512) / 1024;
        let whole = tenths / 10;
        let frac = tenths % 10;
        return str(whole, ".", frac, " MB");
    }
    str(kb, " KB")
}

fn folder_at(idx: i64, shared_mask: i64) -> FilesFolderItem {
    let acc = if ((shared_mask >> idx) & 1) != 0 { FileAccess.Shared } else { FileAccess.Private };
    if idx == 0 {
        return FilesFolderItem {
            id: "brand-assets", name: "Brand assets", access: acc, file_count: 3,
            owner: "Jonas Weber", modified: "Yesterday", modified_rank: 2, size_kb: 4820,
        };
    }
    if idx == 1 {
        return FilesFolderItem {
            id: "hiring", name: "Hiring", access: acc, file_count: 4,
            owner: "Alex Morgan", modified: "3 days ago", modified_rank: 3, size_kb: 1640,
        };
    }
    if idx == 2 {
        return FilesFolderItem {
            id: "q3-campaign", name: "Q3 Campaign", access: acc, file_count: 5,
            owner: "Alex Morgan", modified: "2 hours ago", modified_rank: 1, size_kb: 3180,
        };
    }
    if idx == 3 {
        return FilesFolderItem {
            id: "research", name: "Research", access: acc, file_count: 2,
            owner: "Alex Morgan", modified: "Last week", modified_rank: 4, size_kb: 960,
        };
    }
    if idx == 4 {
        return FilesFolderItem {
            id: "folder-new-1", name: "Untitled folder", access: acc, file_count: 0,
            owner: "Alex Morgan", modified: "Just now", modified_rank: 0, size_kb: 120,
        };
    }
    FilesFolderItem {
        id: "folder-new-2", name: "Untitled folder 2", access: acc, file_count: 0,
        owner: "Alex Morgan", modified: "Just now", modified_rank: 0, size_kb: 120,
    }
}

fn template_at(idx: i64, shared_mask: i64) -> FilesTemplateItem {
    let acc = if ((shared_mask >> idx) & 1) != 0 { FileAccess.Shared } else { FileAccess.Private };
    if idx == 0 {
        return FilesTemplateItem {
            id: "brand-guidelines", name: "Brand-Guidelines", kind: FileDocKind.Pdf,
            owner: "Jonas Weber", access: acc, modified: "2 days ago", size_kb: 2480,
            summary: "Typography hierarchy, logo clearspace rules, monochrome lockups, and approved product screenshots.",
        };
    }
    if idx == 1 {
        return FilesTemplateItem {
            id: "campaign-budget", name: "Campaign-Budget", kind: FileDocKind.Spreadsheet,
            owner: "Jonas Weber", access: acc, modified: "Yesterday", size_kb: 640,
            summary: "Channel-by-channel Q3 spend tracker with planned, committed, and variance formulas.",
        };
    }
    if idx == 2 {
        return FilesTemplateItem {
            id: "design-book", name: "Design-Book", kind: FileDocKind.Document,
            owner: "Alex Morgan", access: acc, modified: "4 days ago", size_kb: 1120,
            summary: "Component review rubric, token naming checklist, and dark-mode contrast sign-off template.",
        };
    }
    if idx == 3 {
        return FilesTemplateItem {
            id: "weekly-report", name: "Weekly-Report", kind: FileDocKind.Spreadsheet,
            owner: "Alex Morgan", access: acc, modified: "Last week", size_kb: 510,
            summary: "Weekly KPI rollup covering pipeline velocity, activation rate, and open launch blockers.",
        };
    }
    if idx == 4 {
        return FilesTemplateItem {
            id: "tpl-new-1", name: "Project-Spec-1", kind: FileDocKind.Document,
            owner: "Alex Morgan", access: acc, modified: "Just now", size_kb: 280,
            summary: "Reusable workspace template ready for new threads and folders.",
        };
    }
    FilesTemplateItem {
        id: "tpl-new-2", name: "Forecast-Model-2", kind: FileDocKind.Spreadsheet,
        owner: "Alex Morgan", access: acc, modified: "Just now", size_kb: 280,
        summary: "Reusable workspace template ready for new threads and folders.",
    }
}

fn render_doc_artwork(ui: kui_ui::Ui&, kind: FileDocKind, p: kui::ProPalette) -> kui_ui::El {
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
        Image => {
            page = page
                .child(kui_ui::div(ui).w_full().h(14.0).rounded(2.0).bg(p.ink.opacity(0.07)))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(5.0)
                        .child(kui_ui::div(ui).w_full().h(2.0).rounded(1.0).bg(p.ink.opacity(0.11)))
                        .child(kui_ui::div(ui).w(24.0).h(2.0).rounded(1.0).bg(p.ink.opacity(0.11))),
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
                .child(
                    kui_ui::text_el(ui, kind_badge(kind))
                        .text_size(9.0)
                        .font_semibold()
                        .text_color(kui_ui::rgb(0xffffff))
                        .whitespace_nowrap(),
                ),
        )
}

fn folder_matches(f: FilesFolderItem, tab: FolderTab) -> bool {
    match tab {
        All => true,
        Shared => match f.access { Shared => true, _ => false },
        Private => match f.access { Private => true, _ => false },
    }
}

fn tpl_matches(t: FilesTemplateItem, tab: TemplateOwnerTab, kind_flt: i64) -> bool {
    let is_sh = match t.access { Shared => true, _ => false };
    let tab_ok = match tab {
        All => true,
        Mine => kui::contains_ci(t.owner, "Alex Morgan"),
        SharedWithMe => !kui::contains_ci(t.owner, "Alex Morgan") && is_sh,
    };
    let kind_ok = kind_flt < 0 || kind_to_i64(t.kind) == kind_flt;
    tab_ok && kind_ok
}

fn render_inspector(st: State&, ui: kui_ui::Ui&, total_folder_kb: i64, p: kui::ProPalette) -> kui_ui::El {
    let close_btn, close_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-ql-close"),
        kui::ProIcon.Close,
        kui::tr(ui, "Close Quick Look", "关闭预览"),
        26.0,
        false,
    );
    if close_hit { st.ql_kind = 0; }

    let toggle_btn, toggle_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-ql-toggle-acc"),
        kui::tr(ui, "Toggle access", "切换权限"),
        kui::ProBtnStyle.Ghost,
        28.0,
    );
    let del_btn, del_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-ql-del"),
        kui::ProIcon.Trash,
        kui::tr(ui, "Delete", "删除"),
        kui::ProBtnStyle.Danger,
        28.0,
    );

    if st.ql_kind == 1 {
        let idx = st.ql_idx;
        if toggle_hit {
            st.folder_shared_mask = st.folder_shared_mask ^ (1 << idx);
            st.toast_code = 3;
        }
        if del_hit {
            st.folder_active_mask = st.folder_active_mask & ~(1 << idx);
            st.ql_kind = 0;
            st.toast_code = 4;
        }
        let f = folder_at(idx, st.folder_shared_mask);
        let is_shared = match f.access { Shared => true, _ => false };
        let denom: i64 = if total_folder_kb > 0 { total_folder_kb } else { 1 };
        var share_f: f32 = (f.size_kb as f32) / denom;
        if share_f < 0.05 { share_f = 0.05; }
        if share_f > 1.0 { share_f = 1.0; }

        var sample_list = kui_ui::div(ui).flex_col().gap(6.0);
        if idx == 2 {
            sample_list = sample_list
                .child(render_sample_row(ui, "Campaign-Brief", FileDocKind.Document, p))
                .child(render_sample_row(ui, "Launch-Plan", FileDocKind.Pdf, p))
                .child(render_sample_row(ui, "Media-Budget", FileDocKind.Spreadsheet, p))
                .child(render_sample_row(ui, "Ad-Copy", FileDocKind.Document, p))
                .child(render_sample_row(ui, "Results-Q2", FileDocKind.Spreadsheet, p));
        } else if idx == 0 {
            sample_list = sample_list
                .child(render_sample_row(ui, "Logo-System", FileDocKind.Pdf, p))
                .child(render_sample_row(ui, "Color-Tokens", FileDocKind.Document, p))
                .child(render_sample_row(ui, "Type-Specimens", FileDocKind.Pdf, p));
        } else if idx == 1 {
            sample_list = sample_list
                .child(render_sample_row(ui, "Role-Scorecard", FileDocKind.Document, p))
                .child(render_sample_row(ui, "Headcount-Plan", FileDocKind.Spreadsheet, p))
                .child(render_sample_row(ui, "Interview-Loop", FileDocKind.Document, p))
                .child(render_sample_row(ui, "Offer-Bands", FileDocKind.Spreadsheet, p));
        } else {
            sample_list = sample_list
                .child(render_sample_row(ui, "User-Interviews", FileDocKind.Document, p))
                .child(render_sample_row(ui, "Survey-Synthesis", FileDocKind.Spreadsheet, p));
        }

        let open_btn, open_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-ql-open-folder"),
            kui::ProIcon.Folder,
            kui::tr(ui, "Open folder", "打开文件夹"),
            kui::ProBtnStyle.Primary,
            28.0,
        );
        if open_hit { st.toast_code = 5; }

        return kui_ui::div(ui)
            .w(324.0)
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
                            .child(kui::pro_icon(ui, kui::ProIcon.Folder, 15.0, p.muted))
                            .child(kui_ui::text_el(ui, f.name).text_size(13.0).font_medium().text_color(p.ink).truncate()),
                    )
                    .child(close_btn),
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_h(0.0)
                    .overflow_y_scroll()
                    .p(12.0)
                    .flex_col()
                    .gap(13.0)
                    .child(
                        kui_ui::div(ui)
                            .p(12.0)
                            .rounded(10.0)
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .gap(12.0)
                            .child(kui::pro_svg(ui, FOLDER_MARK_SVG, 34.0, 67.0, kui_ui::rgb(0xffffff)))
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(2.0)
                                    .child(kui_ui::text_el(ui, f.name).text_size(14.0).font_medium().text_color(p.strong).truncate())
                                    .child(kui_ui::text_el(ui, str(access_label(ui, f.access), " · ", format_size_kb(f.size_kb), " · ", f.modified)).text_size(11.5).text_color(p.muted)),
                            ),
                    )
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
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Access", "访问权限")).text_size(12.0).text_color(p.muted))
                                    .child(kui::pro_badge(ui, access_label(ui, f.access), if is_shared { kui::ProTone.Blue } else { kui::ProTone.Neutral }, false)),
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
                                            .child(kui_ui::text_el(ui, kui::tr(ui, "Storage share", "存储占比")).text_size(12.0).text_color(p.muted))
                                            .child(kui_ui::text_el(ui, format_size_kb(f.size_kb)).text_size(12.0).text_color(p.ink)),
                                    )
                                    .child(kui::pro_spring_bar(ui, share_f, p.blue, 4.0)),
                            ),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .gap(6.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "FILES IN FOLDER", "文件夹内容")).text_size(11.0).font_medium().text_color(p.muted))
                            .child(sample_list),
                    )
                    .child(
                        kui_ui::div(ui)
                            .pt(4.0)
                            .flex_row()
                            .flex_wrap()
                            .items_center()
                            .gap(6.0)
                            .child(open_btn)
                            .child(toggle_btn)
                            .child(del_btn),
                    ),
            );
    }

    // Template Quick Look
    let idx = st.ql_idx;
    if toggle_hit {
        st.tpl_shared_mask = st.tpl_shared_mask ^ (1 << idx);
        st.toast_code = 3;
    }
    if del_hit {
        st.tpl_active_mask = st.tpl_active_mask & ~(1 << idx);
        st.ql_kind = 0;
        st.toast_code = 4;
    }
    let t = template_at(idx, st.tpl_shared_mask);
    let is_shared = match t.access { Shared => true, _ => false };
    let is_sheet = match t.kind { Spreadsheet => true, _ => false };

    let preview_block = if is_sheet {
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
                    .child(kui_ui::text_el(ui, "Line item").flex_1().text_size(11.0).font_medium().text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Planned").w(66.0).text_size(11.0).font_medium().text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Actual").w(66.0).text_size(11.0).font_medium().text_color(p.muted)),
            )
            .child(render_budget_row(ui, "Paid acquisition", "$18,000", "$17,400", p))
            .child(render_budget_row(ui, "Partner launch", "$24,500", "$24,500", p))
            .child(render_budget_row(ui, "Content studio", "$12,000", "$11,250", p))
    } else {
        kui_ui::div(ui)
            .p(12.0)
            .rounded(9.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .gap(8.0)
            .child(kui_ui::text_el(ui, t.summary).text_size(12.5).text_color(p.text))
            .child(
                kui_ui::div(ui)
                    .pt(6.0)
                    .border_t_1()
                    .border_color(p.line_soft)
                    .flex_col()
                    .gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Context variables & owner placeholders", "上下文变量与负责人占位符")).text_size(11.5).text_color(p.muted)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Ready to attach to any project folder", "可直接挂载至任意项目文件夹")).text_size(11.5).text_color(p.muted)),
                    ),
            )
    };

    kui_ui::div(ui)
        .w(324.0)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, t.name).text_size(13.0).font_medium().text_color(p.ink).truncate()),
                )
                .child(close_btn),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_h(0.0)
                .overflow_y_scroll()
                .p(12.0)
                .flex_col()
                .gap(13.0)
                .child(
                    kui_ui::div(ui)
                        .h(128.0)
                        .rounded(10.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_doc_artwork(ui, t.kind, p)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, t.name).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, str(kind_label(ui, t.kind), " · ", format_size_kb(t.size_kb), " · ", t.modified)).text_size(12.0).text_color(p.muted)),
                )
                .child(preview_block)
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
                                        .child(kui::pro_person_avatar(ui, t.owner, 18.0))
                                        .child(kui_ui::text_el(ui, t.owner).text_size(12.0).text_color(p.ink)),
                                ),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Visibility", "可见性")).text_size(12.0).text_color(p.muted))
                                .child(kui::pro_badge(ui, access_label(ui, t.access), if is_shared { kui::ProTone.Blue } else { kui::ProTone.Neutral }, false)),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(6.0)
                        .child(toggle_btn)
                        .child(del_btn),
                ),
        )
}

fn render_sample_row(ui: kui_ui::Ui&, name: const u8[:], kind: FileDocKind, p: kui::ProPalette) -> kui_ui::El {
    let tc = kind_color(kind, p);
    kui_ui::div(ui)
        .h(32.0)
        .px_pad(10.0)
        .rounded(8.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_center()
        .justify_between()
        .child(kui_ui::text_el(ui, name).text_size(12.5).text_color(p.ink))
        .child(
            kui_ui::div(ui)
                .px_pad(5.0)
                .py_pad(1.5)
                .rounded(4.0)
                .bg(tc.opacity(0.16))
                .child(kui_ui::text_el(ui, kind_badge(kind)).text_size(10.0).font_semibold().text_color(tc)),
        )
}

fn render_budget_row(ui: kui_ui::Ui&, item: const u8[:], plan: const u8[:], act: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .h(28.0)
        .px_pad(8.0)
        .border_t_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, item).flex_1().truncate().text_size(11.5).text_color(p.ink))
        .child(kui_ui::text_el(ui, plan).w(66.0).text_size(11.5).text_color(p.text))
        .child(kui_ui::text_el(ui, act).w(66.0).text_size(11.5).text_color(p.text))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };

    // Storage quota
    var folder_kb: i64 = 0;
    var tpl_kb: i64 = 0;
    for i in 0..6 {
        if ((st.folder_active_mask >> i) & 1) != 0 { folder_kb += folder_at(i, st.folder_shared_mask).size_kb; }
        if ((st.tpl_active_mask >> i) & 1) != 0 { tpl_kb += template_at(i, st.tpl_shared_mask).size_kb; }
    }
    let used_kb = folder_kb + tpl_kb;
    var quota_ratio: f32 = used_kb / 25600.0;
    if quota_ratio < 0.02 { quota_ratio = 0.02; }
    if quota_ratio > 1.0 { quota_ratio = 1.0; }

    let learn_eid = kui_ui::eid_child(root_id, "learn-more");
    if ui.was_clicked(learn_eid) { st.learn_more_open = !st.learn_more_open; }

    var learn_card = kui_ui::div(ui);
    if st.learn_more_open {
        let dism_btn, dism_hit = kui::pro_icon_btn(
            ui,
            str(st.id_str, "-close-learn"),
            kui::ProIcon.Close,
            kui::tr(ui, "Dismiss", "关闭"),
            24.0,
            false,
        );
        if dism_hit { st.learn_more_open = false; }
        learn_card = kui_ui::div(ui)
            .mt(10.0)
            .p(12.0)
            .rounded(10.0)
            .bg(p.chip)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Shared folders sync automatically across workspace members; templates clone cleanly into new threads.",
                        "共享文件夹会自动向工作区成员同步；文件模板可一键复制至新对话。",
                    ),
                )
                .flex_1()
                .min_w(0.0)
                .text_size(12.5)
                .text_color(p.text),
            )
            .child(dism_btn);
    }

    // ── Folders toolbar ──────────────────────────────────────────────────────────
    var ftab_row = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    for ti in 0..3 {
        let t_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "ftab"), ti);
        if ui.was_clicked(t_eid) { st.folder_tab = folder_tab_from_i64(ti); }
        let act = folder_tab_to_i64(st.folder_tab) == ti;
        let lbl = if ti == 0 { kui::tr(ui, "All", "全部") } else if ti == 1 { kui::tr(ui, "Shared", "已共享") } else { kui::tr(ui, "Private", "私密") };
        ftab_row = ftab_row.child(
            kui_ui::div(ui)
                .id_u64(t_eid)
                .role(kgpui::Role.Tab)
                .tab_index(0)
                .h(28.0)
                .px_pad(10.0)
                .rounded(6.0)
                .bg(if act { p.select } else { kgpui::transparent_black() })
                .hover_bg(if act { p.select } else { p.hover })
                .border_1()
                .border_color(if act { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, lbl).text_size(12.5).text_color(if act { p.ink } else { p.text }).whitespace_nowrap()),
        );
    }

    let fsort_eid = kui_ui::eid_child(root_id, "folder-sort");
    if ui.was_clicked(fsort_eid) { st.folder_sort_asc = !st.folder_sort_asc; }
    let fsort_btn = kui_ui::div(ui)
        .id_u64(fsort_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .size(28.0)
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_svg(ui, if st.folder_sort_asc { SORT_ASC_SVG } else { SORT_DESC_SVG }, 15.0, 24.0, p.muted));

    let vgrid_eid = kui_ui::eid_child(root_id, "view-grid");
    let vlist_eid = kui_ui::eid_child(root_id, "view-list");
    if ui.was_clicked(vgrid_eid) { st.folder_view = FolderViewMode.Grid; }
    if ui.was_clicked(vlist_eid) { st.folder_view = FolderViewMode.List; }
    let is_grid = match st.folder_view { Grid => true, _ => false };

    let view_toggle = kui_ui::div(ui)
        .h(28.0)
        .p(2.0)
        .rounded(6.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .id_u64(vgrid_eid)
                .role(kgpui::Role.RadioButton)
                .tab_index(0)
                .w(26.0)
                .h(24.0)
                .rounded(4.0)
                .bg(if is_grid { p.card } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_svg(ui, VIEW_GRID_SVG, 14.0, 24.0, if is_grid { p.ink } else { p.faint })),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(vlist_eid)
                .role(kgpui::Role.RadioButton)
                .tab_index(0)
                .w(26.0)
                .h(24.0)
                .rounded(4.0)
                .bg(if !is_grid { p.card } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.List, 14.0, if !is_grid { p.ink } else { p.faint })),
        );

    let create_folder_btn, create_folder_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-create-folder"),
        kui::ProIcon.Plus,
        kui::tr(ui, "Create folder", "新建文件夹"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    if create_folder_hit {
        if ((st.folder_active_mask >> 4) & 1) == 0 {
            st.folder_active_mask = st.folder_active_mask | (1 << 4);
            st.ql_kind = 1;
            st.ql_idx = 4;
            st.toast_code = 1;
        } else if ((st.folder_active_mask >> 5) & 1) == 0 {
            st.folder_active_mask = st.folder_active_mask | (1 << 5);
            st.ql_kind = 1;
            st.ql_idx = 5;
            st.toast_code = 1;
        }
    }

    // Collect visible folder count
    var vis_f_cnt: i64 = 0;
    for fi in 0..6 {
        if ((st.folder_active_mask >> fi) & 1) != 0 && folder_matches(folder_at(fi, st.folder_shared_mask), st.folder_tab) {
            vis_f_cnt += 1;
        }
    }

    var folders_body = kui_ui::div(ui).mt(14.0);
    if vis_f_cnt == 0 {
        folders_body = folders_body.child(
            kui_ui::div(ui)
                .rounded(12.0)
                .border_1()
                .border_color(p.line)
                .child(kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Folder,
                    kui::tr(ui, "No matching folders", "无匹配文件夹"),
                    kui::tr(ui, "Try switching visibility tabs or create a new folder.", "可切换可见性标签或新建文件夹。"),
                )),
        );
    } else if is_grid {
        var grid = kui_ui::div(ui).flex_row().flex_wrap().gap(10.0);
        for step in 0..6 {
            let fi = if st.folder_sort_asc { step } else { 5 - step };
            if ((st.folder_active_mask >> fi) & 1) != 0 {
                let f = folder_at(fi, st.folder_shared_mask);
                if folder_matches(f, st.folder_tab) {
                    let c_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "fcard"), fi);
                    if ui.was_clicked(c_eid) {
                        st.ql_kind = 1;
                        st.ql_idx = fi;
                    }
                    let sel = st.ql_kind == 1 && st.ql_idx == fi;
                    let fword = if f.file_count == 1 { kui::tr(ui, "file", "个文件") } else { kui::tr(ui, "files", "个文件") };
                    grid = grid.child(
                        kui_ui::div(ui)
                            .id_u64(c_eid)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .flex_1()
                            .min_w(168.0)
                            .h(56.0)
                            .px_pad(12.0)
                            .rounded(10.0)
                            .bg(p.card)
                            .hover_bg(p.hover)
                            .border_1()
                            .border_color(if sel { p.focus } else { p.line })
                            .flex_row()
                            .items_center()
                            .gap(10.0)
                            .cursor_pointer()
                            .overflow_hidden()
                            .child(kui::pro_svg(ui, FOLDER_MARK_SVG, 26.0, 67.0, kui_ui::rgb(0xffffff)))
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(2.0)
                                    .child(kui_ui::text_el(ui, f.name).truncate().text_size(13.0).font_medium().text_color(p.strong))
                                    .child(
                                        kui_ui::div(ui)
                                            .flex_row()
                                            .items_center()
                                            .gap(4.0)
                                            .child(kui::pro_icon(ui, access_icon(f.access), 11.5, p.faint))
                                            .child(kui_ui::text_el(ui, str(access_label(ui, f.access), " · ", f.file_count, " ", fword)).truncate().text_size(11.5).text_color(p.muted)),
                                    ),
                            ),
                    );
                }
            }
        }
        folders_body = folders_body.child(grid);
    } else {
        // Folder list table with sortable headers
        var head_row = kui_ui::div(ui).h(30.0).px_pad(12.0).flex_row().items_center().gap(10.0);
        for ci in 0..4 {
            let h_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "fcol"), ci);
            let fld = sort_field_from_i64(ci);
            if ui.was_clicked(h_eid) {
                if sort_field_to_i64(st.folder_sort_field) == ci {
                    st.folder_sort_asc = !st.folder_sort_asc;
                } else {
                    st.folder_sort_field = fld;
                    st.folder_sort_asc = true;
                }
            }
            let act = sort_field_to_i64(st.folder_sort_field) == ci;
            let arrow = if act { if st.folder_sort_asc { " ↑" } else { " ↓" } } else { "" };
            let h_lbl = if ci == 0 { kui::tr(ui, "Name", "名称") } else if ci == 1 { kui::tr(ui, "Modified", "修改时间") } else if ci == 2 { kui::tr(ui, "Size", "大小") } else { kui::tr(ui, "Owner", "所有者") };
            var hcell = kui_ui::div(ui)
                .id_u64(h_eid)
                .role(kgpui::Role.ColumnHeader)
                .tab_index(0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, str(h_lbl, arrow)).text_size(11.5).font_medium().text_color(if act { p.ink } else { p.muted }).whitespace_nowrap());
            if ci == 0 { hcell = hcell.flex_1().min_w(0.0); } else { hcell = hcell.w(96.0).flex_none(); }
            head_row = head_row.child(hcell);
        }
        head_row = head_row.child(kui_ui::div(ui).w(34.0).flex_none());

        var list = kui_ui::div(ui).flex_col().gap(6.0).child(head_row);
        for step in 0..6 {
            let fi = if st.folder_sort_asc { step } else { 5 - step };
            if ((st.folder_active_mask >> fi) & 1) != 0 {
                let f = folder_at(fi, st.folder_shared_mask);
                if folder_matches(f, st.folder_tab) {
                    let r_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "frow"), fi);
                    let ql_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "fql"), fi);
                    if ui.was_clicked(r_eid) || ui.was_clicked(ql_eid) {
                        st.ql_kind = 1;
                        st.ql_idx = fi;
                    }
                    let sel = st.ql_kind == 1 && st.ql_idx == fi;
                    let fword = if f.file_count == 1 { kui::tr(ui, "file", "个文件") } else { kui::tr(ui, "files", "个文件") };
                    list = list.child(
                        kui_ui::div(ui)
                            .id_u64(r_eid)
                            .role(kgpui::Role.Row)
                            .tab_index(0)
                            .h(46.0)
                            .px_pad(12.0)
                            .rounded(10.0)
                            .bg(p.card)
                            .hover_bg(p.hover)
                            .border_1()
                            .border_color(if sel { p.focus } else { p.line })
                            .flex_row()
                            .items_center()
                            .gap(10.0)
                            .cursor_pointer()
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_row()
                                    .items_center()
                                    .gap(10.0)
                                    .child(kui::pro_svg(ui, FOLDER_MARK_SVG, 22.0, 67.0, kui_ui::rgb(0xffffff)))
                                    .child(kui_ui::text_el(ui, f.name).truncate().text_size(13.0).font_medium().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, str(access_label(ui, f.access), " · ", f.file_count, " ", fword)).text_size(11.5).text_color(p.muted).whitespace_nowrap()),
                            )
                            .child(kui_ui::text_el(ui, f.modified).w(96.0).flex_none().truncate().text_size(12.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, format_size_kb(f.size_kb)).w(96.0).flex_none().text_size(12.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, f.owner).w(96.0).flex_none().truncate().text_size(12.0).text_color(p.muted))
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(ql_eid)
                                    .w(34.0)
                                    .h(26.0)
                                    .rounded(6.0)
                                    .hover_bg(p.chip)
                                    .flex_none()
                                    .flex_row()
                                    .items_center()
                                    .justify_center()
                                    .child(kui::pro_icon(ui, kui::ProIcon.Eye, 14.0, p.muted)),
                            ),
                    );
                }
            }
        }
        folders_body = folders_body.child(list);
    }

    // ── Templates toolbar & gallery ──────────────────────────────────────────────
    var ttab_row = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    for ti in 0..3 {
        let t_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "ttab"), ti);
        if ui.was_clicked(t_eid) { st.template_tab = tpl_tab_from_i64(ti); }
        let act = tpl_tab_to_i64(st.template_tab) == ti;
        let lbl = if ti == 0 { kui::tr(ui, "All", "全部") } else if ti == 1 { kui::tr(ui, "Mine", "我的") } else { kui::tr(ui, "Shared with me", "与我共享") };
        ttab_row = ttab_row.child(
            kui_ui::div(ui)
                .id_u64(t_eid)
                .role(kgpui::Role.Tab)
                .tab_index(0)
                .h(28.0)
                .px_pad(10.0)
                .rounded(6.0)
                .bg(if act { p.select } else { kgpui::transparent_black() })
                .hover_bg(if act { p.select } else { p.hover })
                .border_1()
                .border_color(if act { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, lbl).text_size(12.5).text_color(if act { p.ink } else { p.text }).whitespace_nowrap()),
        );
    }

    let type_eid = kui_ui::eid_child(root_id, "type-btn");
    if ui.was_clicked(type_eid) { st.type_menu_open = !st.type_menu_open; }
    let type_lbl: u8[>..] = if st.template_kind_filter >= 0 {
        str(kui::tr(ui, "Type", "类型"), ": ", kind_badge(kind_from_i64(st.template_kind_filter)))
    } else {
        str(kui::tr(ui, "Type", "类型"))
    };
    let type_btn = kui_ui::div(ui)
        .id_u64(type_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(if st.template_kind_filter >= 0 { p.line_strong } else { p.line })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_svg(ui, FUNNEL_SVG, 14.0, 24.0, p.muted))
        .child(kui_ui::text_el(ui, type_lbl).text_size(12.5).text_color(if st.template_kind_filter >= 0 { p.ink } else { p.text }).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let tsort_eid = kui_ui::eid_child(root_id, "tpl-sort");
    if ui.was_clicked(tsort_eid) { st.template_sort_asc = !st.template_sort_asc; }
    let tsort_btn = kui_ui::div(ui)
        .id_u64(tsort_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .size(28.0)
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_svg(ui, if st.template_sort_asc { SORT_ASC_SVG } else { SORT_DESC_SVG }, 15.0, 24.0, p.muted));

    let add_tpl_btn, add_tpl_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-add-tpl"),
        kui::ProIcon.Plus,
        kui::tr(ui, "Add template", "添加模板"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if add_tpl_hit {
        if ((st.tpl_active_mask >> 4) & 1) == 0 {
            st.tpl_active_mask = st.tpl_active_mask | (1 << 4);
            st.ql_kind = 2;
            st.ql_idx = 4;
            st.toast_code = 2;
        } else if ((st.tpl_active_mask >> 5) & 1) == 0 {
            st.tpl_active_mask = st.tpl_active_mask | (1 << 5);
            st.ql_kind = 2;
            st.ql_idx = 5;
            st.toast_code = 2;
        }
    }

    var type_drawer = kui_ui::div(ui);
    if st.type_menu_open {
        var trow = kui_ui::div(ui)
            .mt(8.0)
            .p(8.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0);
        for ki in 0..6 {
            let k_val = ki - 1;
            let k_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "type-opt"), ki);
            if ui.was_clicked(k_eid) {
                st.template_kind_filter = k_val;
                st.type_menu_open = false;
            }
            let act = st.template_kind_filter == k_val;
            let klbl = if k_val < 0 {
                kui::tr(ui, "All types", "全部类型")
            } else if k_val == 0 {
                kui::tr(ui, "Document (DOC)", "文档 (DOC)")
            } else if k_val == 1 {
                kui::tr(ui, "Spreadsheet (XLS)", "表格 (XLS)")
            } else if k_val == 2 {
                "PDF"
            } else if k_val == 3 {
                kui::tr(ui, "Image (IMG)", "图片 (IMG)")
            } else {
                kui::tr(ui, "Code", "代码")
            };
            trow = trow.child(
                kui_ui::div(ui)
                    .id_u64(k_eid)
                    .role(kgpui::Role.MenuItem)
                    .tab_index(0)
                    .h(26.0)
                    .px_pad(9.0)
                    .rounded(6.0)
                    .bg(if act { p.select } else { p.subtle })
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, klbl).text_size(12.0).text_color(if act { p.ink } else { p.text }).whitespace_nowrap()),
            );
        }
        type_drawer = trow;
    }

    var vis_t_cnt: i64 = 0;
    for ti in 0..6 {
        if ((st.tpl_active_mask >> ti) & 1) != 0 && tpl_matches(template_at(ti, st.tpl_shared_mask), st.template_tab, st.template_kind_filter) {
            vis_t_cnt += 1;
        }
    }

    var tpls_body = kui_ui::div(ui).mt(14.0);
    if vis_t_cnt == 0 {
        tpls_body = tpls_body.child(
            kui_ui::div(ui)
                .rounded(12.0)
                .border_1()
                .border_color(p.line)
                .child(kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Filter,
                    kui::tr(ui, "No matching templates", "无匹配模板"),
                    kui::tr(ui, "Reset the type or ownership filter to see all workspace templates.", "重置类型或归属筛选以查看全部工作区模板。"),
                )),
        );
    } else {
        var tgrid = kui_ui::div(ui).flex_row().flex_wrap().gap(12.0);
        for step in 0..6 {
            let ti = if st.template_sort_asc { step } else { 5 - step };
            if ((st.tpl_active_mask >> ti) & 1) != 0 {
                let t = template_at(ti, st.tpl_shared_mask);
                if tpl_matches(t, st.template_tab, st.template_kind_filter) {
                    let c_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "tcard"), ti);
                    if ui.was_clicked(c_eid) {
                        st.ql_kind = 2;
                        st.ql_idx = ti;
                    }
                    let sel = st.ql_kind == 2 && st.ql_idx == ti;
                    tgrid = tgrid.child(
                        kui_ui::div(ui)
                            .id_u64(c_eid)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .flex_1()
                            .min_w(168.0)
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
                                            .child(render_doc_artwork(ui, t.kind, p)),
                                    ),
                            )
                            .child(kui_ui::text_el(ui, t.name).mt(8.0).truncate().text_size(13.0).font_medium().text_color(p.strong))
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(4.0)
                                    .child(kui_ui::text_el(ui, str(kind_label(ui, t.kind), " · ", t.owner)).flex_1().min_w(0.0).truncate().text_size(11.5).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                                    .child(kui::pro_icon(ui, access_icon(t.access), 11.5, p.faint))
                                    .child(kui_ui::text_el(ui, access_label(ui, t.access)).text_size(11.5).text_color(p.muted).whitespace_nowrap()),
                            ),
                    );
                }
            }
        }
        tpls_body = tpls_body.child(tgrid);
    }

    var page_scroll = kui_ui::div(ui)
        .flex_1()
        .min_h(0.0)
        .overflow_y_scroll()
        .pt(32.0)
        .px_pad(28.0)
        .pb(44.0)
        .flex_col();

    if st.toast_code > 0 {
        let msg: u8[>..] = if st.toast_code == 1 {
            str(kui::tr(ui, "Created new project folder", "已创建新项目文件夹"))
        } else if st.toast_code == 2 {
            str(kui::tr(ui, "Added reusable file template", "已添加可复用文件模板"))
        } else if st.toast_code == 3 {
            str(kui::tr(ui, "Updated visibility permissions", "已更新访问权限"))
        } else if st.toast_code == 4 {
            str(kui::tr(ui, "Item removed", "已移除项目"))
        } else {
            str(kui::tr(ui, "Opened folder workspace", "已打开文件夹工作区"))
        };
        page_scroll = page_scroll.child(kui_ui::div(ui).mb(12.0).child(kui::pro_toast_banner(ui, msg, p.blue)));
    }

    page_scroll = page_scroll
        .child(kui_ui::text_el(ui, kui::tr(ui, "Files", "文件")).text_size(22.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::div(ui)
                .mt(4.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "See files you recently used in chats and manage files saved in folders.",
                            "查看近期对话中使用过的文件，并管理保存在文件夹中的资料。",
                        ),
                    )
                    .text_size(13.0)
                    .text_color(p.text),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(learn_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .border_b_1()
                        .border_color(p.line_strong)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(13.0).text_color(p.ink).whitespace_nowrap()),
                ),
        )
        .child(
            kui_ui::div(ui)
                .mt(12.0)
                .max_w(340.0)
                .flex_col()
                .gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace storage", "工作区存储配额")).text_size(11.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, str(format_size_kb(used_kb), " / 25.0 MB")).text_size(11.5).font_medium().text_color(p.ink)),
                )
                .child(kui::pro_spring_bar(ui, quota_ratio, p.blue, 5.0)),
        )
        .child(learn_card)
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "FOLDERS", "文件夹")).text_size(11.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, str(vis_f_cnt)).text_size(11.0).font_medium().text_color(p.faint)),
                )
                .child(
                    kui_ui::div(ui)
                        .mt(10.0)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .justify_between()
                        .gap(10.0)
                        .child(ftab_row)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .flex_wrap()
                                .items_center()
                                .gap(6.0)
                                .child(fsort_btn)
                                .child(view_toggle)
                                .child(create_folder_btn),
                        ),
                )
                .child(folders_body),
        )
        .child(
            kui_ui::div(ui)
                .mt(32.0)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "FILE TEMPLATES", "文件模板")).text_size(11.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, str(vis_t_cnt)).text_size(11.0).font_medium().text_color(p.faint)),
                )
                .child(
                    kui_ui::div(ui)
                        .mt(10.0)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .justify_between()
                        .gap(10.0)
                        .child(ttab_row)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .flex_wrap()
                                .items_center()
                                .gap(6.0)
                                .child(type_btn)
                                .child(tsort_btn)
                                .child(add_tpl_btn),
                        ),
                )
                .child(type_drawer)
                .child(tpls_body),
        );

    var main_row = kui_ui::div(ui)
        .size_full()
        .min_h(0.0)
        .bg(p.panel)
        .flex_row()
        .child(kui_ui::div(ui).flex_1().min_w(0.0).h_full().min_h(0.0).flex_col().child(page_scroll));

    if st.ql_kind > 0 {
        main_row = main_row.child(render_inspector(st, ui, folder_kb, p));
    }

    let navs: kui::ShellNavItem[8] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "search", label: kui::tr(ui, "Search", "搜索"), icon: kui::ProIcon.Search, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "4" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.ProjectFolder, badge: "" },
    ];

    let shell, next_nav = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        st.workspace,
        navs,
        st.active_nav,
        st.sidebar_open,
        main_row,
        false,
    );
    if next_nav != st.active_nav {
        st.active_nav = next_nav;
        if next_nav == 4 { st.ql_kind = 1; st.ql_idx = 2; }
        else if next_nav == 5 { st.ql_kind = 1; st.ql_idx = 0; }
        else if next_nav == 6 { st.ql_kind = 1; st.ql_idx = 1; }
        else if next_nav == 7 { st.ql_kind = 1; st.ql_idx = 3; }
    }
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo-files-state");
    let s1 = kui_ui::eid_child(sid, "s1");
    let s2 = kui_ui::eid_child(sid, "s2");
    let s3 = kui_ui::eid_child(sid, "s3");
    let s4 = kui_ui::eid_child(sid, "s4");
    let s5 = kui_ui::eid_child(sid, "s5");
    let s6 = kui_ui::eid_child(sid, "s6");
    let s7 = kui_ui::eid_child(sid, "s7");
    let s8 = kui_ui::eid_child(sid, "s8");
    let s9 = kui_ui::eid_child(sid, "s9");
    var st = new("files-demo");
    let is_init = ui.state_of(sid).initialized;
    if is_init {
        st.active_nav = ui.state_of(sid).int_val;
        st.sidebar_open = ui.state_of(sid).bool_val;
        st.folder_tab = folder_tab_from_i64(ui.state_of(s1).int_val);
        st.learn_more_open = ui.state_of(s1).bool_val;
        st.folder_view = if ui.state_of(s2).bool_val { FolderViewMode.List } else { FolderViewMode.Grid };
        st.folder_sort_field = sort_field_from_i64(ui.state_of(s2).int_val);
        st.template_tab = tpl_tab_from_i64(ui.state_of(s3).int_val);
        st.folder_sort_asc = ui.state_of(s3).bool_val;
        st.template_kind_filter = ui.state_of(s4).int_val;
        st.template_sort_asc = ui.state_of(s4).bool_val;
        st.folder_active_mask = ui.state_of(s5).int_val;
        st.type_menu_open = ui.state_of(s5).bool_val;
        st.folder_shared_mask = ui.state_of(s6).int_val;
        st.tpl_active_mask = ui.state_of(s7).int_val;
        st.tpl_shared_mask = ui.state_of(s8).int_val;
        st.ql_kind = ui.state_of(s9).int_val / 16;
        st.ql_idx = ui.state_of(s9).int_val % 16;
        st.toast_code = ui.state_of(s6).float_val as i64;
    } else {
        st.active_nav = 2;
        st.sidebar_open = true;
        st.template_kind_filter = -1;
        st.folder_sort_asc = true;
        st.template_sort_asc = true;
        st.folder_active_mask = 15;
        st.folder_shared_mask = 21;
        st.tpl_active_mask = 15;
        st.tpl_shared_mask = 3;
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = st.active_nav;
        r.bool_val = st.sidebar_open;
    }
    { let r .= ui.state_of(s1); r.int_val = folder_tab_to_i64(st.folder_tab); r.bool_val = st.learn_more_open; }
    { let r .= ui.state_of(s2); r.int_val = sort_field_to_i64(st.folder_sort_field); r.bool_val = match st.folder_view { List => true, _ => false }; }
    { let r .= ui.state_of(s3); r.int_val = tpl_tab_to_i64(st.template_tab); r.bool_val = st.folder_sort_asc; }
    { let r .= ui.state_of(s4); r.int_val = st.template_kind_filter; r.bool_val = st.template_sort_asc; }
    { let r .= ui.state_of(s5); r.int_val = st.folder_active_mask; r.bool_val = st.type_menu_open; }
    { let r .= ui.state_of(s6); r.int_val = st.folder_shared_mask; r.float_val = st.toast_code; }
    { ui.state_of(s7).int_val = st.tpl_active_mask; }
    { ui.state_of(s8).int_val = st.tpl_shared_mask; }
    { ui.state_of(s9).int_val = st.ql_kind * 16 + st.ql_idx; }
    el
}
