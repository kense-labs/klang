// Files — Workspace folder overview and reusable file template gallery inside AppShell.
// Pairs a filterable, column-sortable project folder overview (Grid and List modes) with a
// reusable document template gallery, 3 real persistent Editors (folder search, template search,
// inline rename), floating type-filter popover, loading skeletons, zero-data & filter-empty states,
// full keyboard navigation, and an on-demand Quick Look inspector hosted in AppShell.
// Direct 1:1 pure-K source-level port of KUI registry/src/components/files.rs.

namespace kui_files;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_FOLDERS: i64 = 32;
const MAX_TEMPLATES: i64 = 32;
const QUOTA_KB: i64 = 25600;

const FOLDER_MARK_SVG: const u8[:] = "<path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"></path><path d=\"M33.5 16.75l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5Zm0 0h-9.77\" stroke=\"#00A1FF\" stroke-width=\"4.19\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\" stroke=\"#3CC7FF\" stroke-width=\"4.19\"></path>";
const SORT_ASC_SVG: const u8[:] = "<path d=\"M7 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19L17 4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10 6.99998C10 6.99998 7.79053 4.00001 6.99998 4C6.20942 3.99999 4 7 4 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20 17C20 17 17.7905 20 17 20C16.2094 20 14 17 14 17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SORT_DESC_SVG: const u8[:] = "<path d=\"M7 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19L17 4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10 17C10 17 7.79053 20 6.99998 20C6.20942 20 4 17 4 17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20 7C20 7 17.7905 4 17 4C16.2094 4 14 7 14 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const VIEW_GRID_SVG: const u8[:] = "<path d=\"M3.88884 9.66294C4.39329 10 5.09552 10 6.49998 10C7.90445 10 8.60668 10 9.11113 9.66294C9.32951 9.51702 9.51701 9.32952 9.66292 9.11114C9.99998 8.60669 9.99998 7.90446 9.99998 6.5C9.99998 5.09554 9.99998 4.39331 9.66292 3.88886C9.51701 3.67048 9.32951 3.48298 9.11113 3.33706C8.60668 3 7.90445 3 6.49998 3C5.09552 3 4.39329 3 3.88884 3.33706C3.67046 3.48298 3.48296 3.67048 3.33705 3.88886C2.99998 4.39331 2.99998 5.09554 2.99998 6.5C2.99998 7.90446 2.99998 8.60669 3.33705 9.11114C3.48296 9.32952 3.67046 9.51702 3.88884 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14.8888 9.66294C15.3933 10 16.0955 10 17.5 10C18.9044 10 19.6067 10 20.1111 9.66294C20.3295 9.51702 20.517 9.32952 20.6629 9.11114C21 8.60669 21 7.90446 21 6.5C21 5.09554 21 4.39331 20.6629 3.88886C20.517 3.67048 20.3295 3.48298 20.1111 3.33706C19.6067 3 18.9044 3 17.5 3C16.0955 3 15.3933 3 14.8888 3.33706C14.6705 3.48298 14.483 3.67048 14.337 3.88886C14 4.39331 14 5.09554 14 6.5C14 7.90446 14 8.60669 14.337 9.11114C14.483 9.32952 14.6705 9.51702 14.8888 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3.88884 20.6629C4.39329 21 5.09552 21 6.49998 21C7.90445 21 8.60668 21 9.11113 20.6629C9.32951 20.517 9.51701 20.3295 9.66292 20.1111C9.99998 19.6067 9.99998 18.9045 9.99998 17.5C9.99998 16.0955 9.99998 15.3933 9.66292 14.8889C9.51701 14.6705 9.32951 14.483 9.11113 14.3371C8.60668 14 7.90445 14 6.49998 14C5.09552 14 4.39329 14 3.88884 14.3371C3.67046 14.483 3.48296 14.6705 3.33705 14.8889C2.99998 15.3933 2.99998 16.0955 2.99998 17.5C2.99998 18.9045 2.99998 19.6067 3.33705 20.1111C3.48296 20.3295 3.67046 20.517 3.88884 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14.8888 20.6629C15.3933 21 16.0955 21 17.5 21C18.9044 21 19.6067 21 20.1111 20.6629C20.3295 20.517 20.517 20.3295 20.6629 20.1111C21 19.6067 21 18.9045 21 17.5C21 16.0955 21 15.3933 20.6629 14.8889C20.517 14.6705 20.3295 14.483 20.1111 14.3371C19.6067 14 18.9044 14 17.5 14C16.0955 14 15.3933 14 14.8888 14.3371C14.6705 14.483 14.483 14.6705 14.337 14.8889C14 15.3933 14 16.0955 14 17.5C14 18.9045 14 19.6067 14.337 20.1111C14.483 20.3295 14.6705 20.517 14.8888 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const FUNNEL_SVG: const u8[:] = "<path d=\"M8.85746 12.5061C6.36901 10.6456 4.59564 8.59915 3.62734 7.44867C3.3276 7.09253 3.22938 6.8319 3.17033 6.3728C2.96811 4.8008 2.86701 4.0148 3.32795 3.5074C3.7889 3 4.60404 3 6.23433 3H17.7657C19.396 3 20.2111 3 20.672 3.5074C21.133 4.0148 21.0319 4.8008 20.8297 6.37281C20.7706 6.83191 20.6724 7.09254 20.3726 7.44867C19.403 8.60062 17.6261 10.6507 15.1326 12.5135C14.907 12.6821 14.7583 12.9567 14.7307 13.2614C14.4837 15.992 14.2559 17.4876 14.1141 18.2442C13.8853 19.4657 12.1532 20.2006 11.226 20.8563C10.6741 21.2466 10.0043 20.782 9.93278 20.1778C9.79643 19.0261 9.53961 16.6864 9.25927 13.2614C9.23409 12.9539 9.08486 12.6761 8.85746 12.5061Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

// --- Key, Buffer & String Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    var n = min(src.len, 48);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(src.len, 128);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    var n = min(src.len, 160);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var n = min(src.len, 256);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn trim_ascii(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && (src[lo] == ' ' || src[lo] == '\t' || src[lo] == '\r' || src[lo] == '\n') { lo += 1; }
    while hi > lo && (src[hi - 1] == ' ' || src[hi - 1] == '\t' || src[hi - 1] == '\r' || src[hi - 1] == '\n') { hi -= 1; }
    src[lo..hi]
}

fn cmp_ascii_ci(a: const u8[:], b: const u8[:]) -> i64 {
    let n = min(a.len, b.len);
    for i in 0..n {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca < cb { return -1; }
        if ca > cb { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

fn ascii_eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    cmp_ascii_ci(a, b) == 0
}

fn in_rect(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && x >= b.origin.x && x <= b.origin.x + b.size.width
        && y >= b.origin.y && y <= b.origin.y + b.size.height
}

// --- Public Enums, Type Aliases & Helpers (1:1 Rust Parity) ---

enum FileAccess {
    Shared,
    Private,
}

type FilesAccess = FileAccess;

fn access_label(ui: const kui_ui::Ui&, a: FileAccess) -> const u8[:] {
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

fn access_toggled(a: FileAccess) -> FileAccess {
    match a {
        Shared => FileAccess.Private,
        Private => FileAccess.Shared,
    }
}

enum FileDocKind {
    Document,
    Spreadsheet,
    Pdf,
    Image,
    Code,
}

type FilesTemplateKind = FileDocKind;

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

fn kind_label(ui: const kui_ui::Ui&, k: FileDocKind) -> const u8[:] {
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

enum FolderTab {
    All,
    Shared,
    Private,
}

fn folder_tab_from_i64(v: i64) -> FolderTab {
    if v == 1 { return FolderTab.Shared; }
    if v == 2 { return FolderTab.Private; }
    FolderTab.All
}

fn folder_tab_to_i64(t: FolderTab) -> i64 {
    match t {
        All => 0,
        Shared => 1,
        Private => 2,
    }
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

fn tpl_tab_from_i64(v: i64) -> TemplateOwnerTab {
    if v == 1 { return TemplateOwnerTab.Mine; }
    if v == 2 { return TemplateOwnerTab.SharedWithMe; }
    TemplateOwnerTab.All
}

fn tpl_tab_to_i64(t: TemplateOwnerTab) -> i64 {
    match t {
        All => 0,
        Mine => 1,
        SharedWithMe => 2,
    }
}

enum FileSortField {
    Name,
    Modified,
    Size,
    Owner,
}

type FilesSortField = FileSortField;

fn sort_field_from_i64(v: i64) -> FileSortField {
    if v == 1 { return FileSortField.Modified; }
    if v == 2 { return FileSortField.Size; }
    if v == 3 { return FileSortField.Owner; }
    FileSortField.Name
}

fn sort_field_to_i64(f: FileSortField) -> i64 {
    match f {
        Name => 0,
        Modified => 1,
        Size => 2,
        Owner => 3,
    }
}

// --- Public Data Structs, Constructors & Events ---

struct FilesFolderItem {
    id: u8[..64] = [],
    name: u8[..128] = [],
    access: FileAccess = FileAccess.Shared,
    file_count: i64 = 0,
    owner: u8[..64] = [],
    modified: u8[..48] = [],
    modified_rank: i64 = 1,
    size_kb: i64 = 120,
}

fn folder_item(
    id: const u8[:],
    name: const u8[:],
    access: FileAccess,
    file_count: i64,
) -> FilesFolderItem {
    let cnt = max(0, file_count);
    let def_kb = max(120, cnt * 420);
    FilesFolderItem {
        id: buf64(id),
        name: buf128(name),
        access: access,
        file_count: cnt,
        owner: buf64("Alex Morgan"),
        modified: buf48("Today"),
        modified_rank: 1,
        size_kb: def_kb,
    }
}

fn with_owner(item: FilesFolderItem, owner: const u8[:]) -> FilesFolderItem {
    var out = item;
    out.owner = buf64(owner);
    out
}

fn with_modified(item: FilesFolderItem, modified: const u8[:], rank: i64) -> FilesFolderItem {
    var out = item;
    out.modified = buf48(modified);
    out.modified_rank = rank;
    out
}

fn with_size_kb(item: FilesFolderItem, size_kb: i64) -> FilesFolderItem {
    var out = item;
    out.size_kb = max(0, size_kb);
    out
}

struct FilesTemplateItem {
    id: u8[..64] = [],
    name: u8[..128] = [],
    kind: FileDocKind = FileDocKind.Document,
    owner: u8[..64] = [],
    access: FileAccess = FileAccess.Shared,
    modified: u8[..48] = [],
    size_kb: i64 = 340,
    summary: u8[..256] = [],
}

fn template_item(
    id: const u8[:],
    name: const u8[:],
    kind: FileDocKind,
    owner: const u8[:],
    access: FileAccess,
) -> FilesTemplateItem {
    FilesTemplateItem {
        id: buf64(id),
        name: buf128(name),
        kind: kind,
        owner: buf64(owner),
        access: access,
        modified: buf48("Yesterday"),
        size_kb: 340,
        summary: buf256("Reusable workspace template ready for new threads and folders."),
    }
}

fn with_meta(item: FilesTemplateItem, modified: const u8[:], size_kb: i64) -> FilesTemplateItem {
    var out = item;
    out.modified = buf48(modified);
    out.size_kb = max(0, size_kb);
    out
}

fn with_summary(item: FilesTemplateItem, summary: const u8[:]) -> FilesTemplateItem {
    var out = item;
    out.summary = buf256(summary);
    out
}

// All 7 events emitted by FilesScreen (1:1 Rust FilesEvent parity).
enum FilesEvent {
    Navigate { label: u8[..128] },
    OpenFolder { name: u8[..128] },
    CreateFolder { name: u8[..128] },
    SelectTemplate { name: u8[..128] },
    AddTemplate { name: u8[..128] },
    RenameItem { id: u8[..64], name: u8[..128] },
    DeleteItem { id: u8[..64] },
}

// --- Default Data & Pure Filter / Sort Logic ---

fn default_folders() -> FilesFolderItem[..32] {
    var out: FilesFolderItem[..32] = [];
    out.push(
        folder_item("brand-assets", "Brand assets", FileAccess.Shared, 3)
            .with_owner("Jonas Weber")
            .with_modified("Yesterday", 2)
            .with_size_kb(4820),
    );
    out.push(
        folder_item("hiring", "Hiring", FileAccess.Private, 4)
            .with_owner("Alex Morgan")
            .with_modified("3 days ago", 3)
            .with_size_kb(1640),
    );
    out.push(
        folder_item("q3-campaign", "Q3 Campaign", FileAccess.Shared, 5)
            .with_owner("Alex Morgan")
            .with_modified("2 hours ago", 1)
            .with_size_kb(3180),
    );
    out.push(
        folder_item("research", "Research", FileAccess.Private, 2)
            .with_owner("Alex Morgan")
            .with_modified("Last week", 4)
            .with_size_kb(960),
    );
    out
}

fn default_templates() -> FilesTemplateItem[..32] {
    var out: FilesTemplateItem[..32] = [];
    out.push(
        template_item("brand-guidelines", "Brand-Guidelines", FileDocKind.Pdf, "Jonas Weber", FileAccess.Shared)
            .with_meta("2 days ago", 2480)
            .with_summary("Typography hierarchy, logo clearspace rules, monochrome lockups, and approved product screenshots."),
    );
    out.push(
        template_item("campaign-budget", "Campaign-Budget", FileDocKind.Spreadsheet, "Jonas Weber", FileAccess.Shared)
            .with_meta("Yesterday", 640)
            .with_summary("Channel-by-channel Q3 spend tracker with planned, committed, and variance formulas."),
    );
    out.push(
        template_item("design-book", "Design-Book", FileDocKind.Document, "Alex Morgan", FileAccess.Private)
            .with_meta("4 days ago", 1120)
            .with_summary("Component review rubric, token naming checklist, and dark-mode contrast sign-off template."),
    );
    out.push(
        template_item("weekly-report", "Weekly-Report", FileDocKind.Spreadsheet, "Alex Morgan", FileAccess.Private)
            .with_meta("Last week", 510)
            .with_summary("Weekly KPI rollup covering pipeline velocity, activation rate, and open launch blockers."),
    );
    out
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

fn compare_folders(a: const FilesFolderItem&, b: const FilesFolderItem&, field: FileSortField, asc: bool) -> i64 {
    let raw: i64 = match field {
        Name => cmp_ascii_ci(a.name, b.name),
        Modified => if a.modified_rank < b.modified_rank { -1 } else if a.modified_rank > b.modified_rank { 1 } else { 0 },
        Size => if a.size_kb < b.size_kb { -1 } else if a.size_kb > b.size_kb { 1 } else { 0 },
        Owner => cmp_ascii_ci(a.owner, b.owner),
    };
    if asc { raw } else { -raw }
}

fn filter_and_sort_folder_indices(
    items: const FilesFolderItem[:],
    tab: FolderTab,
    query: const u8[:],
    field: FileSortField,
    asc: bool,
) -> i64[..32] {
    let q = trim_ascii(query);
    var out: i64[..32] = [];
    for idx in 0..items.len {
        if out.len >= MAX_FOLDERS { break; }
        let it = items[idx];
        let tab_ok = match tab {
            All => true,
            Shared => it.access == FileAccess.Shared,
            Private => it.access == FileAccess.Private,
        };
        if !tab_ok { continue; }
        let q_ok = q.len == 0 || kui::contains_ci(it.name, q) || kui::contains_ci(it.owner, q);
        if !q_ok { continue; }
        out.push(idx);
    }
    // Stable insertion sort matching Rust slice::sort_by
    for i in 1..out.len {
        let cur = out[i];
        var j = i;
        while j > 0 && compare_folders(items[out[j - 1]], items[cur], field, asc) > 0 {
            out[j] = out[j - 1];
            j -= 1;
        }
        out[j] = cur;
    }
    out
}

fn filter_and_sort_folders(
    items: const FilesFolderItem[:],
    tab: FolderTab,
    query: const u8[:],
    field: FileSortField,
    asc: bool,
) -> FilesFolderItem[..32] {
    let idxs = filter_and_sort_folder_indices(items, tab, query, field, asc);
    var out: FilesFolderItem[..32] = [];
    for i in 0..idxs.len {
        out.push(items[idxs[i]]);
    }
    out
}

fn filter_and_sort_template_indices(
    items: const FilesTemplateItem[:],
    tab: TemplateOwnerTab,
    current_user: const u8[:],
    has_kind_filter: bool,
    kind_filter: FileDocKind,
    query: const u8[:],
    asc: bool,
) -> i64[..32] {
    let q = trim_ascii(query);
    let me = trim_ascii(current_user);
    var out: i64[..32] = [];
    for idx in 0..items.len {
        if out.len >= MAX_TEMPLATES { break; }
        let it = items[idx];
        let is_mine = ascii_eq_ci(trim_ascii(it.owner), me);
        let tab_ok = match tab {
            All => true,
            Mine => is_mine,
            SharedWithMe => !is_mine && it.access == FileAccess.Shared,
        };
        if !tab_ok { continue; }
        if has_kind_filter && it.kind != kind_filter { continue; }
        let q_ok = q.len == 0
            || kui::contains_ci(it.name, q)
            || kui::contains_ci(it.owner, q)
            || kui::contains_ci(kind_badge(it.kind), q);
        if !q_ok { continue; }
        out.push(idx);
    }
    // Stable insertion sort by case-insensitive name
    for i in 1..out.len {
        let cur = out[i];
        var j = i;
        while j > 0 {
            let cmp = cmp_ascii_ci(items[out[j - 1]].name, items[cur].name);
            let ord = if asc { cmp } else { -cmp };
            if ord > 0 {
                out[j] = out[j - 1];
                j -= 1;
            } else {
                break;
            }
        }
        out[j] = cur;
    }
    out
}

fn filter_and_sort_templates(
    items: const FilesTemplateItem[:],
    tab: TemplateOwnerTab,
    current_user: const u8[:],
    has_kind_filter: bool,
    kind_filter: FileDocKind,
    query: const u8[:],
    asc: bool,
) -> FilesTemplateItem[..32] {
    let idxs = filter_and_sort_template_indices(items, tab, current_user, has_kind_filter, kind_filter, query, asc);
    var out: FilesTemplateItem[..32] = [];
    for i in 0..idxs.len {
        out.push(items[idxs[i]]);
    }
    out
}

// --- Screen State, Constructors & Builders ---

struct FilesScreen {
    id_str: const u8[:] = "files",
    shell: kui::AppShell = kui::AppShell {
        id_str: "files-shell",
        preset: kui::AppShellPreset.Chat,
        active_nav: 1,
        side_cards: true,
        has_work_area: false,
        panel_open: false,
        panel_width: 348.0,
        ..
    },
    standalone: bool = false,
    workspace_name: u8[..128] = [],
    user_name: u8[..128] = [],
    user_email: u8[..128] = [],
    loading: bool = false,
    empty: bool = false,
    learn_more_open: bool = false,
    folders: FilesFolderItem[..32] = [],
    templates: FilesTemplateItem[..32] = [],
    folder_tab: FolderTab = FolderTab.All,
    folder_view: FolderViewMode = FolderViewMode.Grid,
    folder_sort_field: FileSortField = FileSortField.Name,
    folder_sort_asc: bool = true,
    template_tab: TemplateOwnerTab = TemplateOwnerTab.All,
    has_template_kind_filter: bool = false,
    template_kind_filter: FileDocKind = FileDocKind.Document,
    template_sort_asc: bool = true,
    type_menu_open: bool = false,
    folder_search_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    template_search_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    rename_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    renaming_id: u8[..64] = [],
    // Selection & Quick Look: kind 0=none, 1=folder, 2=template
    sel_kind: i64 = 0,
    sel_id: u8[..64] = [],
    ql_kind: i64 = 0,
    ql_id: u8[..64] = [],
    last_ql_kind: i64 = 0,
    last_ql_id: u8[..64] = [],
    created_seq: i64 = 0,
    measured_width: f32 = 684.0,
    last_vp_w: f32 = 0.0,
    last_side_w: f32 = 0.0,
    last_insp_w: f32 = 0.0,
    started_at: f64 = -1.0,
    toast_msg: u8[..160] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    events: FilesEvent[..16] = [],
}

type State = FilesScreen;

fn init_editors(s: FilesScreen&, base: u64) {
    s.folder_search_ed = kui::Editor { id: key(base, "folder-search-editor"), mode: kui::InputMode.Search, .. };
    s.template_search_ed = kui::Editor { id: key(base, "tpl-search-editor"), mode: kui::InputMode.Search, .. };
    s.rename_ed = kui::Editor { id: key(base, "rename-editor"), mode: kui::InputMode.Single, .. };
}

fn ensure_editors(s: FilesScreen&, base: u64) {
    let f_eid = key(base, "folder-search-editor");
    if s.folder_search_ed.id != f_eid {
        init_editors(s, base);
    }
}

fn init_screen(s: FilesScreen&, id: const u8[:]) {
    let base = kui_ui::eid_hash(id);
    s.id_str = id;
    var sh = kui::app_shell_new("files-shell", kui::AppShellLayout.Inset);
    sh = kui::app_shell_with_preset(sh, kui::AppShellPreset.Chat);
    sh = kui::app_shell_with_active(sh, 1);
    sh = kui::app_shell_with_side_cards(sh, true);
    sh = kui::app_shell_with_work_area(sh, false, false);
    sh = kui::app_shell_with_panel_width(sh, 348.0);
    s.shell = sh;
    s.standalone = false;
    s.workspace_name = buf128("Acme");
    s.user_name = buf128("Alex Morgan");
    s.user_email = buf128("alex@acme.ai");
    s.loading = false;
    s.empty = false;
    s.learn_more_open = false;
    s.folders = default_folders();
    s.templates = default_templates();
    s.folder_tab = FolderTab.All;
    s.folder_view = FolderViewMode.Grid;
    s.folder_sort_field = FileSortField.Name;
    s.folder_sort_asc = true;
    s.template_tab = TemplateOwnerTab.All;
    s.has_template_kind_filter = false;
    s.template_kind_filter = FileDocKind.Document;
    s.template_sort_asc = true;
    s.type_menu_open = false;
    s.renaming_id.resize(0);
    s.sel_kind = 0;
    s.sel_id.resize(0);
    s.ql_kind = 0;
    s.ql_id.resize(0);
    s.last_ql_kind = 0;
    s.last_ql_id.resize(0);
    s.created_seq = 0;
    s.measured_width = 684.0;
    s.last_vp_w = 0.0;
    s.last_side_w = 0.0;
    s.last_insp_w = 0.0;
    s.started_at = -1.0;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.events.resize(0);
    init_editors(s, base);
}

fn new(id: const u8[:] = "files") -> FilesScreen {
    var s = FilesScreen {};
    init_screen(s, id);
    s
}

fn active_workspace(s: const FilesScreen&) -> const u8[:] {
    let t = trim_ascii(s.workspace_name);
    if t.len > 0 { return t; }
    "Acme"
}

fn active_user_name(s: const FilesScreen&) -> const u8[:] {
    let t = trim_ascii(s.user_name);
    if t.len > 0 { return t; }
    "Alex Morgan"
}

fn active_user_email(s: const FilesScreen&) -> const u8[:] {
    let t = trim_ascii(s.user_email);
    if t.len > 0 { return t; }
    "alex@acme.ai"
}

// --- Builders, Getters & Mutators (1:1 Rust Parity) ---

fn standalone(s: FilesScreen, is_standalone: bool = true) -> FilesScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn with_standalone(s: FilesScreen, is_standalone: bool) -> FilesScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn workspace(s: const FilesScreen&) -> const u8[:] {
    active_workspace(s)
}

fn is_loading(s: const FilesScreen&) -> bool {
    s.loading
}

fn is_empty(s: const FilesScreen&) -> bool {
    s.empty
}

fn with_workspace(s: FilesScreen, ws: const u8[:]) -> FilesScreen {
    var out = s;
    let t = trim_ascii(ws);
    if t.len > 0 {
        out.workspace_name = buf128(t);
    }
    out
}

fn with_user(s: FilesScreen, name: const u8[:], email: const u8[:]) -> FilesScreen {
    var out = s;
    out.user_name = buf128(name);
    out.user_email = buf128(email);
    out
}

fn with_folders(s: FilesScreen, folders: const FilesFolderItem[:]) -> FilesScreen {
    var out = s;
    out.folders.resize(0);
    let n = min(folders.len, MAX_FOLDERS);
    for i in 0..n {
        out.folders.push(folders[i]);
    }
    out
}

fn with_templates(s: FilesScreen, templates: const FilesTemplateItem[:]) -> FilesScreen {
    var out = s;
    out.templates.resize(0);
    let n = min(templates.len, MAX_TEMPLATES);
    for i in 0..n {
        out.templates.push(templates[i]);
    }
    out
}

fn with_view_mode(s: FilesScreen, mode: FolderViewMode) -> FilesScreen {
    var out = s;
    out.folder_view = mode;
    out
}

fn with_loading(s: FilesScreen, loading: bool) -> FilesScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: FilesScreen, empty: bool) -> FilesScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_loading(s: FilesScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: FilesScreen&, empty: bool) {
    s.empty = empty;
}

fn shell(s: const FilesScreen&) -> const kui::AppShell& {
    return s.shell;
}

fn emit(s: FilesScreen&, ev: FilesEvent) {
    if s.events.len >= 16 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const FilesScreen&) -> const FilesEvent[:] {
    s.events
}

fn clear_events(s: FilesScreen&) {
    s.events.resize(0);
}

fn show_toast(s: FilesScreen&, msg: const u8[:]) {
    s.toast_msg = buf160(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Lookup, Selection & Domain Mutations ---

fn find_folder_idx(s: const FilesScreen&, fid: const u8[:]) -> i64 {
    for i in 0..s.folders.len {
        if s.folders[i].id == fid { return i; }
    }
    -1
}

fn find_template_idx(s: const FilesScreen&, tid: const u8[:]) -> i64 {
    for i in 0..s.templates.len {
        if s.templates[i].id == tid { return i; }
    }
    -1
}

fn set_selected(s: FilesScreen&, kind: i64, id: const u8[:]) {
    s.sel_kind = kind;
    s.sel_id = buf64(id);
}

fn open_quick_look(s: FilesScreen&, kind: i64, id: const u8[:]) {
    s.ql_kind = kind;
    s.ql_id = buf64(id);
    s.last_ql_kind = kind;
    s.last_ql_id = buf64(id);
    s.shell.panel_open = true;
}

fn close_quick_look(s: FilesScreen&) {
    s.ql_kind = 0;
    s.ql_id.resize(0);
    s.shell.panel_open = false;
}

fn visible_folder_indices(s: const FilesScreen&) -> i64[..32] {
    if s.empty {
        var none: i64[..32] = [];
        return none;
    }
    filter_and_sort_folder_indices(
        s.folders,
        s.folder_tab,
        s.folder_search_ed.value,
        s.folder_sort_field,
        s.folder_sort_asc,
    )
}

fn visible_template_indices(s: const FilesScreen&) -> i64[..32] {
    if s.empty {
        var none: i64[..32] = [];
        return none;
    }
    filter_and_sort_template_indices(
        s.templates,
        s.template_tab,
        active_user_name(s),
        s.has_template_kind_filter,
        s.template_kind_filter,
        s.template_search_ed.value,
        s.template_sort_asc,
    )
}

fn visible_folders(s: const FilesScreen&) -> FilesFolderItem[..32] {
    if s.empty {
        var none: FilesFolderItem[..32] = [];
        return none;
    }
    filter_and_sort_folders(
        s.folders,
        s.folder_tab,
        s.folder_search_ed.value,
        s.folder_sort_field,
        s.folder_sort_asc,
    )
}

fn visible_templates(s: const FilesScreen&) -> FilesTemplateItem[..32] {
    if s.empty {
        var none: FilesTemplateItem[..32] = [];
        return none;
    }
    filter_and_sort_templates(
        s.templates,
        s.template_tab,
        active_user_name(s),
        s.has_template_kind_filter,
        s.template_kind_filter,
        s.template_search_ed.value,
        s.template_sort_asc,
    )
}

fn start_rename(s: FilesScreen&, target_id: const u8[:], current_name: const u8[:], ui: kui_ui::Ui&) {
    s.renaming_id = buf64(target_id);
    kui::set_text(s.rename_ed, current_name);
    s.rename_ed.select_all = true;
    ui.set_focus(s.rename_ed.id, false);
}

fn commit_rename(s: FilesScreen&, ui: const kui_ui::Ui&) {
    if s.renaming_id.len == 0 { return; }
    let target_id = s.renaming_id;
    s.renaming_id.resize(0);
    let next_raw = trim_ascii(s.rename_ed.value);
    if next_raw.len == 0 {
        return;
    }
    let next_name = buf128(next_raw);
    var applied = false;
    let fidx = find_folder_idx(s, target_id);
    if fidx >= 0 {
        s.folders[fidx].name = next_name;
        applied = true;
    } else {
        let tidx = find_template_idx(s, target_id);
        if tidx >= 0 {
            s.templates[tidx].name = next_name;
            applied = true;
        }
    }
    if applied {
        s.emit(FilesEvent.RenameItem { id: target_id, name: next_name });
        s.show_toast(str(kui::tr(ui, "Renamed to", "已重命名为"), " \"", next_name, "\""));
    }
}

fn create_folder(s: FilesScreen&, ui: kui_ui::Ui&) {
    if s.empty {
        s.folders.resize(0);
        s.empty = false;
    }
    if s.folders.len >= MAX_FOLDERS {
        s.show_toast(kui::tr(ui, "Folder limit reached", "文件夹数量已达上限"));
        return;
    }
    s.created_seq += 1;
    let seq = s.created_seq;
    let base_lbl = kui::tr(ui, "Untitled folder", "新建文件夹");
    let name_buf = if seq == 1 { buf128(base_lbl) } else { buf128(str(base_lbl, " ", seq)) };
    let id_buf = buf64(str("folder-new-", seq));
    let access = if s.folder_tab == FolderTab.Private { FileAccess.Private } else { FileAccess.Shared };
    let item = folder_item(id_buf, name_buf, access, 0)
        .with_owner(active_user_name(s))
        .with_modified(kui::tr(ui, "Just now", "刚刚"), 0)
        .with_size_kb(0);
    s.folders.push(item);
    s.set_selected(1, id_buf);
    s.emit(FilesEvent.CreateFolder { name: name_buf });
    s.start_rename(id_buf, name_buf, ui);
}

fn add_template(s: FilesScreen&, ui: kui_ui::Ui&) {
    if s.empty {
        s.templates.resize(0);
        s.empty = false;
    }
    if s.templates.len >= MAX_TEMPLATES {
        s.show_toast(kui::tr(ui, "Template limit reached", "模板数量已达上限"));
        return;
    }
    s.created_seq += 1;
    let seq = s.created_seq;
    let default_kinds: FileDocKind[3] = [FileDocKind.Document, FileDocKind.Spreadsheet, FileDocKind.Pdf];
    let kind = if s.has_template_kind_filter {
        s.template_kind_filter
    } else {
        default_kinds[seq % 3]
    };
    let name_buf = match kind {
        Document => buf128(str("Project-Spec-", seq)),
        Spreadsheet => buf128(str("Forecast-Model-", seq)),
        Pdf => buf128(str("Executive-Deck-", seq)),
        Image => buf128(str("Visual-Board-", seq)),
        Code => buf128(str("Automation-Script-", seq)),
    };
    let id_buf = buf64(str("tpl-new-", seq));
    let tpl = template_item(id_buf, name_buf, kind, active_user_name(s), FileAccess.Private)
        .with_meta(kui::tr(ui, "Just now", "刚刚"), 280);
    s.templates.push(tpl);
    if s.template_tab == TemplateOwnerTab.SharedWithMe {
        s.template_tab = TemplateOwnerTab.All;
    }
    s.set_selected(2, id_buf);
    s.open_quick_look(2, id_buf);
    s.emit(FilesEvent.AddTemplate { name: name_buf });
    s.start_rename(id_buf, name_buf, ui);
}

fn remove_folder_at(s: FilesScreen&, pos: i64) {
    if pos < 0 || pos >= s.folders.len { return; }
    for i in (pos + 1)..s.folders.len {
        s.folders[i - 1] = s.folders[i];
    }
    s.folders.resize(s.folders.len - 1);
}

fn remove_template_at(s: FilesScreen&, pos: i64) {
    if pos < 0 || pos >= s.templates.len { return; }
    for i in (pos + 1)..s.templates.len {
        s.templates[i - 1] = s.templates[i];
    }
    s.templates.resize(s.templates.len - 1);
}

fn delete_item(s: FilesScreen&, kind: i64, id: const u8[:], ui: const kui_ui::Ui&) {
    let target_id = buf64(id);
    if kind == 1 {
        let idx = find_folder_idx(s, target_id);
        if idx >= 0 {
            remove_folder_at(s, idx);
            s.emit(FilesEvent.DeleteItem { id: target_id });
        }
    } else if kind == 2 {
        let idx = find_template_idx(s, target_id);
        if idx >= 0 {
            remove_template_at(s, idx);
            s.emit(FilesEvent.DeleteItem { id: target_id });
        }
    }
    if s.ql_kind == kind && s.ql_id == target_id {
        s.close_quick_look();
        s.last_ql_kind = 0;
        s.last_ql_id.resize(0);
    }
    if s.sel_kind == kind && s.sel_id == target_id {
        s.sel_kind = 0;
        s.sel_id.resize(0);
    }
    if s.renaming_id == target_id {
        s.renaming_id.resize(0);
    }
    s.show_toast(kui::tr(ui, "Item removed", "已移除项目"));
}

fn toggle_access(s: FilesScreen&, kind: i64, id: const u8[:]) {
    if kind == 1 {
        let idx = find_folder_idx(s, id);
        if idx >= 0 {
            s.folders[idx].access = access_toggled(s.folders[idx].access);
        }
    } else if kind == 2 {
        let idx = find_template_idx(s, id);
        if idx >= 0 {
            s.templates[idx].access = access_toggled(s.templates[idx].access);
        }
    }
}

fn step_selection(s: FilesScreen&, delta: i64) {
    let f_idxs = visible_folder_indices(s);
    let t_idxs = visible_template_indices(s);
    let total = f_idxs.len + t_idxs.len;
    if total == 0 { return; }

    var cur_pos: i64 = -1;
    if s.sel_kind == 1 {
        for i in 0..f_idxs.len {
            if s.folders[f_idxs[i]].id == s.sel_id {
                cur_pos = i;
                break;
            }
        }
    } else if s.sel_kind == 2 {
        for i in 0..t_idxs.len {
            if s.templates[t_idxs[i]].id == s.sel_id {
                cur_pos = f_idxs.len + i;
                break;
            }
        }
    }

    var next_pos: i64 = 0;
    if cur_pos >= 0 {
        next_pos = (cur_pos + delta) % total;
        if next_pos < 0 { next_pos += total; }
    } else if delta >= 0 {
        next_pos = 0;
    } else {
        next_pos = total - 1;
    }

    if next_pos < f_idxs.len {
        let fid = s.folders[f_idxs[next_pos]].id;
        s.set_selected(1, fid);
        if s.ql_kind != 0 {
            s.open_quick_look(1, fid);
        }
    } else {
        let tid = s.templates[t_idxs[next_pos - f_idxs.len]].id;
        s.set_selected(2, tid);
        if s.ql_kind != 0 {
            s.open_quick_look(2, tid);
        }
    }
}

// --- Frame Input Processing ---

fn is_card_or_row_eid(s: const FilesScreen&, base: u64, eid: u64) -> bool {
    if eid == 0 { return false; }
    for i in 0..s.folders.len {
        let fid = s.folders[i].id;
        if eid == key(base, str("fcard-", fid)) || eid == key(base, str("frow-", fid)) {
            return true;
        }
    }
    for i in 0..s.templates.len {
        if eid == key(base, str("tcard-", s.templates[i].id)) {
            return true;
        }
    }
    false
}

fn update(s: FilesScreen&, ui: kui_ui::Ui&, base: u64) {
    s.ensure_editors(base);
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );

    // Capture focus state BEFORE editor handlers mutate it so shortcuts never leak into typing
    let was_folder_search_focused = ui.is_focused(s.folder_search_ed.id);
    let was_tpl_search_focused = ui.is_focused(s.template_search_ed.id);
    let was_rename_focused = ui.is_focused(s.rename_ed.id);
    let was_any_ed_focused = was_folder_search_focused || was_tpl_search_focused || was_rename_focused;

    // Detect Space / Return key events (so keyboard Space on a focused card toggles Quick Look
    // instead of firing OpenFolder, and Return doesn't double-fire with kgpui activation).
    var space_pressed = false;
    var enter_pressed = false;
    var escape_pressed = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown && !ev.meta && !ev.ctrl {
            let k = ui.event_key_name(ev);
            if k == "Space" || k == " " || k == "space" { space_pressed = true; }
            else if k == "Return" || k == "Enter" || k == "enter" { enter_pressed = true; }
            else if k == "Escape" || k == "escape" { escape_pressed = true; }
        }
    }

    // 1. Persistent Editor input handling
    let _ = kui::edit_input(s.folder_search_ed, ui);
    let _ = kui::edit_input(s.template_search_ed, ui);

    var rename_just_resolved = false;
    if s.renaming_id.len > 0 {
        let ren_ev = kui::edit_input(s.rename_ed, ui);
        if ren_ev == kui::EditEvent.Submitted {
            s.commit_rename(ui);
            if ui.is_focused(s.rename_ed.id) { ui.clear_focus(); }
            rename_just_resolved = true;
        } else if ren_ev == kui::EditEvent.Cancelled {
            s.renaming_id.resize(0);
            if ui.is_focused(s.rename_ed.id) { ui.clear_focus(); }
            rename_just_resolved = true;
        }
    }

    // Commit active inline rename when user clicks outside the rename input box
    if s.renaming_id.len > 0 && !rename_just_resolved {
        let wrap_b = ui.bounds_of(key(base, "rename-wrap"));
        let ed_b = ui.bounds_of(s.rename_ed.id);
        let has_bounds = wrap_b.size.width > 0.0 || ed_b.size.width > 0.0;
        var outside_click = false;
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
                if has_bounds {
                    if !in_rect(wrap_b, ev.x, ev.y) && !in_rect(ed_b, ev.x, ev.y) {
                        outside_click = true;
                    }
                } else if ui.clicked_eid != 0 && ui.clicked_eid != s.rename_ed.id && ui.clicked_eid != key(base, "rename-wrap") {
                    outside_click = true;
                }
            }
        }
        if outside_click {
            s.commit_rename(ui);
            if ui.is_focused(s.rename_ed.id) { ui.clear_focus(); }
        }
    }

    // 2. Escape handling (works even when an editor is focused)
    if escape_pressed && !shell_overlay_open && !rename_just_resolved {
        if s.renaming_id.len > 0 {
            s.renaming_id.resize(0);
            if ui.is_focused(s.rename_ed.id) { ui.clear_focus(); }
        } else if s.type_menu_open {
            s.type_menu_open = false;
        } else if s.ql_kind != 0 {
            s.close_quick_look();
        } else if was_folder_search_focused || was_tpl_search_focused {
            ui.clear_focus();
        }
    }

    // 3. Learn more fold toggle & dismiss
    if ui.was_clicked(key(base, "learn-more")) {
        s.learn_more_open = !s.learn_more_open;
    }
    if ui.was_clicked(key(base, "close-learn-more")) {
        s.learn_more_open = false;
    }

    // 4. Search boxes & clear buttons
    let clear_f_hit = ui.was_clicked(key(base, "folder-search-clear"));
    if clear_f_hit {
        kui::set_text(s.folder_search_ed, "");
    }
    if !clear_f_hit && ui.was_clicked(key(base, "folder-search-box")) {
        ui.set_focus(s.folder_search_ed.id, false);
    }
    let clear_t_hit = ui.was_clicked(key(base, "tpl-search-clear"));
    if clear_t_hit {
        kui::set_text(s.template_search_ed, "");
    }
    if !clear_t_hit && ui.was_clicked(key(base, "tpl-search-box")) {
        ui.set_focus(s.template_search_ed.id, false);
    }

    // 5. Folder section toolbar clicks
    if ui.was_clicked(key(base, "ftab-all")) { s.folder_tab = FolderTab.All; }
    else if ui.was_clicked(key(base, "ftab-shared")) { s.folder_tab = FolderTab.Shared; }
    else if ui.was_clicked(key(base, "ftab-private")) { s.folder_tab = FolderTab.Private; }

    if ui.was_clicked(key(base, "folder-sort")) {
        s.folder_sort_asc = !s.folder_sort_asc;
    }
    if ui.was_clicked(key(base, "view-grid")) {
        s.folder_view = FolderViewMode.Grid;
    }
    if ui.was_clicked(key(base, "view-list")) {
        s.folder_view = FolderViewMode.List;
    }
    if ui.was_clicked(key(base, "create-folder")) || ui.was_clicked(key(base, "empty-new-folder")) {
        s.create_folder(ui);
    }
    if ui.was_clicked(key(base, "reset-folder-filter")) {
        s.folder_tab = FolderTab.All;
        kui::set_text(s.folder_search_ed, "");
    }

    // Folder list sortable column headers
    let col_keys: (const u8[:])[4] = ["col-name", "col-mod", "col-size", "col-owner"];
    for ci in 0..4 {
        if ui.was_clicked(key(base, col_keys[ci])) {
            let fld = sort_field_from_i64(ci);
            if s.folder_sort_field == fld {
                s.folder_sort_asc = !s.folder_sort_asc;
            } else {
                s.folder_sort_field = fld;
                s.folder_sort_asc = true;
            }
        }
    }

    // 6. Template section toolbar & floating type popover clicks
    if ui.was_clicked(key(base, "ttab-all")) { s.template_tab = TemplateOwnerTab.All; }
    else if ui.was_clicked(key(base, "ttab-mine")) { s.template_tab = TemplateOwnerTab.Mine; }
    else if ui.was_clicked(key(base, "ttab-shared")) { s.template_tab = TemplateOwnerTab.SharedWithMe; }

    if ui.was_clicked(key(base, "type-filter-btn")) {
        s.type_menu_open = !s.type_menu_open;
    }
    if s.type_menu_open {
        if ui.was_clicked(key(base, "type-menu-scrim")) {
            s.type_menu_open = false;
        } else if ui.was_clicked(key(base, "topt-all")) {
            s.has_template_kind_filter = false;
            s.type_menu_open = false;
        } else {
            let opt_keys: (const u8[:])[5] = ["topt-doc", "topt-xls", "topt-pdf", "topt-img", "topt-code"];
            for oi in 0..5 {
                if ui.was_clicked(key(base, opt_keys[oi])) {
                    s.has_template_kind_filter = true;
                    s.template_kind_filter = kind_from_i64(oi);
                    s.type_menu_open = false;
                    break;
                }
            }
        }
    }

    if ui.was_clicked(key(base, "tpl-sort")) {
        s.template_sort_asc = !s.template_sort_asc;
    }
    if ui.was_clicked(key(base, "add-template")) || ui.was_clicked(key(base, "empty-add-template")) {
        s.add_template(ui);
    }
    if ui.was_clicked(key(base, "reset-tpl-filter")) {
        s.template_tab = TemplateOwnerTab.All;
        s.has_template_kind_filter = false;
        kui::set_text(s.template_search_ed, "");
    }

    // 7. Folder card / list row / template card clicks
    // Suppress kgpui Space-key click synthesis on cards so Space exclusively toggles Quick Look.
    let suppress_card_space = space_pressed && !was_any_ed_focused && !shell_overlay_open
        && ui.key_press_eid != 0 && ui.clicked_eid == ui.key_press_eid
        && is_card_or_row_eid(s, base, ui.clicked_eid);
    let card_enter_consumed = enter_pressed && !was_any_ed_focused && !shell_overlay_open
        && ui.key_press_eid != 0 && ui.clicked_eid == ui.key_press_eid
        && is_card_or_row_eid(s, base, ui.clicked_eid);

    if !s.loading && !s.empty && !suppress_card_space {
        for i in 0..s.folders.len {
            let fid = s.folders[i].id;
            let fname = s.folders[i].name;
            if ui.was_clicked(key(base, str("frow-ql-", fid))) {
                s.set_selected(1, fid);
                s.open_quick_look(1, fid);
                break;
            }
            if ui.was_clicked(key(base, str("frow-rn-", fid))) {
                s.set_selected(1, fid);
                s.start_rename(fid, fname, ui);
                break;
            }
            if ui.was_clicked(key(base, str("fcard-", fid))) || ui.was_clicked(key(base, str("frow-", fid))) {
                s.set_selected(1, fid);
                s.emit(FilesEvent.OpenFolder { name: fname });
                s.emit(FilesEvent.Navigate { label: fname });
                break;
            }
        }
        for i in 0..s.templates.len {
            let tid = s.templates[i].id;
            let tname = s.templates[i].name;
            if ui.was_clicked(key(base, str("tcard-", tid))) {
                s.set_selected(2, tid);
                s.open_quick_look(2, tid);
                s.emit(FilesEvent.SelectTemplate { name: tname });
                break;
            }
        }
    }

    // 8. Quick Look inspector action buttons
    if s.ql_kind == 1 {
        let fidx = find_folder_idx(s, s.ql_id);
        if fidx >= 0 {
            let fid = s.folders[fidx].id;
            let fname = s.folders[fidx].name;
            if ui.was_clicked(key(base, str("ql-open-folder-", fid))) {
                s.emit(FilesEvent.OpenFolder { name: fname });
                s.emit(FilesEvent.Navigate { label: fname });
                s.show_toast(str(kui::tr(ui, "Opened", "已打开"), " ", fname));
            } else if ui.was_clicked(key(base, str("ql-rn-folder-", fid))) {
                s.start_rename(fid, fname, ui);
            } else if ui.was_clicked(key(base, "ql-toggle-folder-acc")) {
                s.toggle_access(1, fid);
            } else if ui.was_clicked(key(base, "ql-del-folder")) {
                s.delete_item(1, fid, ui);
            }
        }
    } else if s.ql_kind == 2 {
        let tidx = find_template_idx(s, s.ql_id);
        if tidx >= 0 {
            let tid = s.templates[tidx].id;
            let tname = s.templates[tidx].name;
            if ui.was_clicked(key(base, str("ql-rn-tpl-", tid))) {
                s.start_rename(tid, tname, ui);
            } else if ui.was_clicked(key(base, "ql-toggle-tpl-acc")) {
                s.toggle_access(2, tid);
            } else if ui.was_clicked(key(base, "ql-del-tpl")) {
                s.delete_item(2, tid, ui);
            }
        }
    }

    // 9. Global page keyboard shortcuts (when no editor or shell overlay is active)
    if !was_any_ed_focused && !shell_overlay_open {
        let non_card_btn_activated = ui.key_press_eid != 0
            && ui.clicked_eid == ui.key_press_eid
            && !is_card_or_row_eid(s, base, ui.clicked_eid);

        for ev in ui.events {
            if ev.kind != kui_ui::UiEventKind.KeyDown || ev.meta || ev.ctrl { continue; }
            let k = ui.event_key_name(ev);
            if k == "j" || k == "J" || k == "Down" || k == "down" || k == "Right" || k == "right" {
                s.step_selection(1);
            } else if k == "k" || k == "K" || k == "Up" || k == "up" || k == "Left" || k == "left" {
                s.step_selection(-1);
            } else if k == "/" {
                ui.set_focus(s.folder_search_ed.id, false);
            } else if k == "v" || k == "V" {
                s.folder_view = match s.folder_view {
                    Grid => FolderViewMode.List,
                    List => FolderViewMode.Grid,
                };
            } else if (k == " " || k == "Space" || k == "space") && !non_card_btn_activated {
                if s.sel_kind != 0 {
                    if s.ql_kind == s.sel_kind && s.ql_id == s.sel_id {
                        s.close_quick_look();
                    } else {
                        s.open_quick_look(s.sel_kind, s.sel_id);
                    }
                }
            } else if (k == "Return" || k == "Enter" || k == "enter") && !non_card_btn_activated && !card_enter_consumed {
                if s.sel_kind == 1 {
                    let fidx = find_folder_idx(s, s.sel_id);
                    if fidx >= 0 {
                        let fname = s.folders[fidx].name;
                        s.emit(FilesEvent.OpenFolder { name: fname });
                        s.emit(FilesEvent.Navigate { label: fname });
                    }
                } else if s.sel_kind == 2 {
                    let tidx = find_template_idx(s, s.sel_id);
                    if tidx >= 0 {
                        let tid = s.templates[tidx].id;
                        let tname = s.templates[tidx].name;
                        s.open_quick_look(2, tid);
                        s.emit(FilesEvent.SelectTemplate { name: tname });
                    }
                }
            } else if k == "r" || k == "R" {
                if s.sel_kind == 1 {
                    let fidx = find_folder_idx(s, s.sel_id);
                    if fidx >= 0 {
                        s.start_rename(s.folders[fidx].id, s.folders[fidx].name, ui);
                    }
                } else if s.sel_kind == 2 {
                    let tidx = find_template_idx(s, s.sel_id);
                    if tidx >= 0 {
                        s.start_rename(s.templates[tidx].id, s.templates[tidx].name, ui);
                    }
                }
            } else if k == "Backspace" || k == "backspace" {
                if s.ql_kind != 0 {
                    s.close_quick_look();
                } else if s.folder_tab != FolderTab.All || s.has_template_kind_filter {
                    s.folder_tab = FolderTab.All;
                    s.has_template_kind_filter = false;
                }
            }
        }
    }
}

// --- Shared UI Building Blocks (Extracted Helpers for Compiler Safety) ---

fn render_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    has_icon: bool,
    icon: kui::ProIcon,
    label: const u8[:],
    style_kind: kui::ProBtnStyle,
    height_px: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let small = height_px <= 29.0;
    let pad_x = if small { 9.0 } else { 12.0 };
    let fs = if small { 12.5 } else { 13.0 };
    let isz = if small { 13.0 } else { 14.0 };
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
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn render_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    aria: const u8[:],
    size_px: f32,
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

fn render_empty_card(
    ui: kui_ui::Ui&,
    icon: kui::ProIcon,
    title: const u8[:],
    desc: const u8[:],
    cta_eid: u64,
    cta_label: const u8[:],
    subtle_bg: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var box = kui_ui::div(ui)
        .mt(16.0)
        .w_full()
        .p(28.0)
        .rounded(12.0)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.subtle)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, 20.0, p.muted)),
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc).max_w(340.0).text_size(12.5).line_height(18.0).text_color(p.muted).text_center());
    if subtle_bg {
        box = box.bg(p.card.opacity(0.5));
    }
    if cta_label.len > 0 {
        box = box.child(
            kui_ui::div(ui)
                .mt(4.0)
                .child(render_action_btn(ui, cta_eid, false, kui::ProIcon.Plus, cta_label, kui::ProBtnStyle.Secondary, 30.0, p)),
        );
    }
    box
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
        .w(52.0)
        .ml(8.0)
        .child(page)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(-8.0)
                .bottom(10.0)
                .px_pad(4.5)
                .py_pad(2.5)
                .rounded(3.0)
                .bg(tag_bg)
                .child(
                    kui_ui::text_el(ui, kind_badge(kind))
                        .text_size(9.0)
                        .line_height(10.0)
                        .font_semibold()
                        .text_color(kui_ui::rgb(0xffffff))
                        .whitespace_nowrap(),
                ),
        )
}

fn render_search_box(
    ui: kui_ui::Ui&,
    box_eid: u64,
    clear_eid: u64,
    ed: const kui::Editor&,
    placeholder: const u8[:],
    main_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let compact_search = main_w < 780.0;
    var box = kui_ui::div(ui)
        .id_u64(box_eid)
        .w(if compact_search { 136.0 } else { 172.0 })
        .h(28.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(if focused { p.focus } else { p.line })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted))
        .child(kui::input_line(
            ui,
            ed,
            placeholder,
            13.0,
            24.0,
            p.ink,
            p.muted,
            p.accent_soft,
        ));
    if ed.value.len > 0 {
        box = box.child(
            kui_ui::div(ui)
                .id_u64(clear_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear search", "清空搜索"))
                .tab_index(0)
                .size(18.0)
                .flex_none()
                .rounded(4.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted)),
        );
    }
    box
}

// --- Folder Section Renderers ---

fn render_folder_tab_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Tab)
        .aria_label(label)
        .tab_index(0)
        .selected(active)
        .relative()
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .border_1()
        .border_color(if active {
            if pill_ready { kgpui::transparent_black() } else { p.line_strong }
        } else {
            p.line
        })
        .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, label)
                .text_size(13.0)
                .text_color(if active { p.ink } else { p.text })
                .whitespace_nowrap(),
        );
    if !active {
        btn = btn.hover_bg(p.hover);
    }
    btn
}

fn render_folder_skel_card(ui: kui_ui::Ui&, is_grid: bool, phase: f32, idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let idx_f: f32 = idx;
    let ph = phase + idx_f * 0.08;
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(if is_grid { 56.0 } else { 48.0 })
        .px_pad(12.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 26.0, 26.0, 6.0, ph))
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 90.0, 11.0, 4.0, ph))
                .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 9.0, 4.0, ph)),
        )
}

fn render_folder_card(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    folder: const FilesFolderItem&,
    main_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_selected = s.sel_kind == 1 && s.sel_id == folder.id;
    let is_renaming = s.renaming_id.len > 0 && s.renaming_id == folder.id;
    let file_word = if folder.file_count == 1 {
        kui::tr(ui, "file", "个文件")
    } else {
        kui::tr(ui, "files", "个文件")
    };
    let meta_txt = str(access_label(ui, folder.access), " · ", folder.file_count, " ", file_word);

    let title_el = if is_renaming {
        let wrap = kui_ui::div(ui)
            .id_u64(key(base, "rename-wrap"))
            .h(22.0)
            .px_pad(4.0)
            .rounded(4.0)
            .bg(p.panel)
            .border_1()
            .border_color(p.focus)
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.rename_ed,
                kui::tr(ui, "Rename", "重命名"),
                13.0,
                20.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        ui.nodes[wrap.idx].style.stop_propagation = true;
        wrap
    } else {
        kui_ui::text_el(ui, folder.name)
            .text_size(13.0)
            .line_height(20.0)
            .font_medium()
            .text_color(p.strong)
            .truncate()
    };

    let compact_card = main_w < 820.0;
    let border_c = if is_selected { p.focus } else { p.line };
    var card = kui_ui::div(ui)
        .id_u64(key(base, str("fcard-", folder.id)))
        .role(kgpui::Role.Button)
        .aria_label(folder.name)
        .tab_index(0)
        .selected(is_selected)
        .w_full()
        .min_w_0()
        .overflow_hidden()
        .h(56.0)
        .pl(if compact_card { 10.0 } else { 12.0 })
        .pr(if compact_card { 11.0 } else { 14.0 })
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(border_c)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(if compact_card { 9.0 } else { 12.0 })
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .flex_none()
                .child(kui::pro_svg(ui, FOLDER_MARK_SVG, if compact_card { 24.0 } else { 26.0 }, 67.0, kui_ui::rgb(0xffffff))),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .overflow_hidden()
                .flex_col()
                .child(title_el)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .overflow_hidden()
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui_ui::div(ui).flex_none().child(kui::pro_icon(ui, access_icon(folder.access), 12.0, p.faint)))
                        .child(
                            kui_ui::text_el(ui, meta_txt)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                        ),
                ),
        );
    if !is_selected {
        card = card.hover_bg(p.hover);
    }
    card
}

fn render_folder_list_header_cell(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    is_name: bool,
    active: bool,
    asc: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let arrow = if active { if asc { " ↑" } else { " ↓" } } else { "" };
    var cell = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.ColumnHeader)
        .aria_label(label)
        .tab_index(0)
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, str(label, arrow))
                .text_size(11.5)
                .font_medium()
                .text_color(if active { p.ink } else { p.muted })
                .whitespace_nowrap(),
        );
    if is_name {
        cell = cell.flex_1().min_w_0();
    } else {
        cell = cell.w(110.0).flex_none();
    }
    cell
}

fn render_folder_list_row(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    folder: const FilesFolderItem&,
    show_secondary: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_selected = s.sel_kind == 1 && s.sel_id == folder.id;
    let is_renaming = s.renaming_id.len > 0 && s.renaming_id == folder.id;
    let file_word = if folder.file_count == 1 {
        kui::tr(ui, "file", "个文件")
    } else {
        kui::tr(ui, "files", "个文件")
    };
    let sub_meta = str(access_label(ui, folder.access), " · ", folder.file_count, " ", file_word);

    let name_cell = if is_renaming {
        let wrap = kui_ui::div(ui)
            .id_u64(key(base, "rename-wrap"))
            .h(24.0)
            .w(180.0)
            .px_pad(6.0)
            .rounded(5.0)
            .bg(p.panel)
            .border_1()
            .border_color(p.focus)
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.rename_ed,
                kui::tr(ui, "Rename", "重命名"),
                13.0,
                22.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        ui.nodes[wrap.idx].style.stop_propagation = true;
        wrap
    } else {
        kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::text_el(ui, folder.name).text_size(13.0).font_medium().text_color(p.strong).truncate())
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(3.0)
                    .child(kui::pro_icon(ui, access_icon(folder.access), 11.0, p.faint))
                    .child(kui_ui::text_el(ui, sub_meta).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
            )
    };

    let actions = kui_ui::div(ui)
        .w(60.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_end()
        .gap(2.0)
        .child(render_icon_btn(
            ui,
            key(base, str("frow-ql-", folder.id)),
            kui::ProIcon.Eye,
            kui::tr(ui, "Quick Look", "快速预览"),
            26.0,
            false,
            p,
        ))
        .child(render_icon_btn(
            ui,
            key(base, str("frow-rn-", folder.id)),
            kui::ProIcon.Note,
            kui::tr(ui, "Rename", "重命名"),
            26.0,
            false,
            p,
        ));
    ui.nodes[actions.idx].style.stop_propagation = true;

    let border_c = if is_selected { p.focus } else { p.line };
    var row = kui_ui::div(ui)
        .id_u64(key(base, str("frow-", folder.id)))
        .role(kgpui::Role.Row)
        .aria_label(folder.name)
        .tab_index(0)
        .selected(is_selected)
        .w_full()
        .h(48.0)
        .px_pad(12.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(border_c)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(12.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui_ui::div(ui).flex_none().child(kui::pro_svg(ui, FOLDER_MARK_SVG, 24.0, 67.0, kui_ui::rgb(0xffffff))))
                .child(name_cell),
        );
    if !is_selected {
        row = row.hover_bg(p.hover);
    }
    if show_secondary {
        row = row
            .child(kui_ui::text_el(ui, folder.modified).w(110.0).flex_none().text_size(12.0).text_color(p.muted).truncate())
            .child(kui_ui::text_el(ui, format_size_kb(folder.size_kb)).w(110.0).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(kui_ui::text_el(ui, folder.owner).w(110.0).flex_none().text_size(12.0).text_color(p.muted).truncate());
    }
    row.child(actions)
}

fn render_folder_list_table(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    vis_idxs: const i64[:],
    main_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let show_secondary = main_w >= 620.0;
    var head_row = kui_ui::div(ui)
        .w_full()
        .h(30.0)
        .px_pad(12.0)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(render_folder_list_header_cell(
            ui,
            key(base, "col-name"),
            kui::tr(ui, "Name", "名称"),
            true,
            s.folder_sort_field == FileSortField.Name,
            s.folder_sort_asc,
            p,
        ));
    if show_secondary {
        head_row = head_row
            .child(render_folder_list_header_cell(
                ui,
                key(base, "col-mod"),
                kui::tr(ui, "Modified", "修改时间"),
                false,
                s.folder_sort_field == FileSortField.Modified,
                s.folder_sort_asc,
                p,
            ))
            .child(render_folder_list_header_cell(
                ui,
                key(base, "col-size"),
                kui::tr(ui, "Size", "大小"),
                false,
                s.folder_sort_field == FileSortField.Size,
                s.folder_sort_asc,
                p,
            ))
            .child(render_folder_list_header_cell(
                ui,
                key(base, "col-owner"),
                kui::tr(ui, "Owner", "所有者"),
                false,
                s.folder_sort_field == FileSortField.Owner,
                s.folder_sort_asc,
                p,
            ));
    }
    head_row = head_row.child(kui_ui::div(ui).w(60.0).flex_none());

    var list = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(head_row);
    for i in 0..vis_idxs.len {
        list = list.child(render_folder_list_row(s, ui, base, s.folders[vis_idxs[i]], show_secondary, p));
    }
    list
}

fn render_folder_section(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    main_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let vis_idxs = visible_folder_indices(s);
    let count_val = if s.loading { s.folders.len } else { vis_idxs.len };

    // Left tabs with sliding pro_pill_indicator
    let ftab_surface = key(base, "ftab-pill");
    let ftab_eids: u64[3] = [key(base, "ftab-all"), key(base, "ftab-shared"), key(base, "ftab-private")];
    let ftab_labels: (const u8[:])[3] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Shared", "已共享"),
        kui::tr(ui, "Private", "私密"),
    ];
    let active_fti = folder_tab_to_i64(s.folder_tab);
    let active_ft_eid = ftab_eids[active_fti];
    let ftab_pill_ready = ui.bounds_of(ftab_surface).size.width >= 1.0
        && ui.bounds_of(active_ft_eid).size.height >= 1.0;

    var tabs_row = kui_ui::div(ui)
        .id_u64(ftab_surface)
        .relative()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(ui, ftab_surface, active_ft_eid, 6.0, p.select, p.line_strong, false));
    for ti in 0..3 {
        tabs_row = tabs_row.child(render_folder_tab_btn(
            ui,
            ftab_eids[ti],
            ftab_labels[ti],
            active_fti == ti,
            ftab_pill_ready,
            p,
        ));
    }

    // Sort asc/desc toggle button
    let sort_aria = if s.folder_sort_asc {
        kui::tr(ui, "Sorted A to Z – sort Z to A", "当前正序 – 切换倒序")
    } else {
        kui::tr(ui, "Sorted Z to A – sort A to Z", "当前倒序 – 切换正序")
    };
    let sort_btn = kui_ui::div(ui)
        .id_u64(key(base, "folder-sort"))
        .role(kgpui::Role.Button)
        .aria_label(sort_aria)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_svg(ui, if s.folder_sort_asc { SORT_ASC_SVG } else { SORT_DESC_SVG }, 15.0, 24.0, p.muted));

    // Grid / List segmented toggle with sliding pro_pill_indicator
    let is_grid = s.folder_view == FolderViewMode.Grid;
    let fview_surface = key(base, "fview-pill");
    let vgrid_eid = key(base, "view-grid");
    let vlist_eid = key(base, "view-list");
    let active_fv_eid = if is_grid { vgrid_eid } else { vlist_eid };
    let fv_pill_ready = ui.bounds_of(fview_surface).size.width >= 1.0
        && ui.bounds_of(active_fv_eid).size.height >= 1.0;

    var grid_btn = kui_ui::div(ui)
        .id_u64(vgrid_eid)
        .role(kgpui::Role.RadioButton)
        .aria_label(kui::tr(ui, "Grid", "网格"))
        .tab_index(0)
        .selected(is_grid)
        .relative()
        .w(26.0)
        .h(24.0)
        .rounded(4.0)
        .bg(if is_grid && !fv_pill_ready { p.card } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_svg(ui, VIEW_GRID_SVG, 14.0, 24.0, if is_grid { p.ink } else { p.faint }));
    if !is_grid { grid_btn = grid_btn.hover_bg(p.hover); }

    var list_btn = kui_ui::div(ui)
        .id_u64(vlist_eid)
        .role(kgpui::Role.RadioButton)
        .aria_label(kui::tr(ui, "List", "列表"))
        .tab_index(0)
        .selected(!is_grid)
        .relative()
        .w(26.0)
        .h(24.0)
        .rounded(4.0)
        .bg(if !is_grid && !fv_pill_ready { p.card } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.List, 14.0, if !is_grid { p.ink } else { p.faint }));
    if is_grid { list_btn = list_btn.hover_bg(p.hover); }

    let view_toggle = kui_ui::div(ui)
        .id_u64(fview_surface)
        .relative()
        .h(28.0)
        .p(2.0)
        .rounded(6.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, fview_surface, active_fv_eid, 4.0, p.card, p.line, true))
        .child(grid_btn)
        .child(list_btn);

    let search_box = render_search_box(
        ui,
        key(base, "folder-search-box"),
        key(base, "folder-search-clear"),
        s.folder_search_ed,
        kui::tr(ui, "Search folders...", "搜索文件夹..."),
        main_w,
        p,
    );

    let create_btn = render_action_btn(
        ui,
        key(base, "create-folder"),
        true,
        kui::ProIcon.Plus,
        kui::tr(ui, "Create folder", "新建文件夹"),
        kui::ProBtnStyle.Primary,
        28.0,
        p,
    );

    let toolbar = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(tabs_row)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(sort_btn)
                .child(view_toggle)
                .child(search_box)
                .child(create_btn),
        );

    let cols: i64 = if !is_grid || main_w < 460.0 {
        1
    } else if main_w < 580.0 {
        2
    } else {
        4
    };

    let body = if s.loading {
        var skel_wrap = kui_ui::div(ui).mt(16.0).w_full().flex_col().gap(11.0);
        var start: i64 = 0;
        while start < 4 {
            let end = min(4, start + cols);
            var row = kui_ui::div(ui).w_full().flex_row().gap(11.0);
            for idx in start..end {
                row = row.child(render_folder_skel_card(ui, is_grid, phase, idx, p));
            }
            skel_wrap = skel_wrap.child(row);
            start = end;
        }
        skel_wrap
    } else if s.empty || s.folders.len == 0 {
        render_empty_card(
            ui,
            kui::ProIcon.Folder,
            kui::tr(ui, "No folders yet", "暂无文件夹"),
            kui::tr(ui, "Create a folder to organize project files and shared references.", "创建文件夹以整理项目文件与共享资料。"),
            key(base, "empty-new-folder"),
            kui::tr(ui, "New folder", "新建文件夹"),
            true,
            p,
        )
    } else if vis_idxs.len == 0 {
        render_empty_card(
            ui,
            kui::ProIcon.Search,
            kui::tr(ui, "No matching folders", "无匹配文件夹"),
            kui::tr(ui, "Try clearing the search query or switching visibility tabs.", "可改清空搜索词或切换可见性标签。"),
            key(base, "reset-folder-filter"),
            kui::tr(ui, "Show all folders", "显示全部文件夹"),
            false,
            p,
        )
    } else if !is_grid {
        render_folder_list_table(s, ui, base, vis_idxs, main_w, p)
    } else {
        var grid = kui_ui::div(ui).mt(16.0).w_full().flex_col().gap(11.0);
        var start: i64 = 0;
        while start < vis_idxs.len {
            let end = min(vis_idxs.len, start + cols);
            var row = kui_ui::div(ui).w_full().flex_row().gap(11.0);
            for ci in start..end {
                row = row.child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .child(render_folder_card(s, ui, base, s.folders[vis_idxs[ci]], main_w, p)),
                );
            }
            let rem = cols - (end - start);
            for _ in 0..rem {
                row = row.child(kui_ui::div(ui).flex_1().min_w_0());
            }
            grid = grid.child(row);
            start = end;
        }
        grid
    };

    let vtx_key: i64 = (if is_grid { 0 } else { 1 }) * 32
        + active_fti * 4
        + (if s.loading { 2 } else { 0 })
        + (if s.empty { 1 } else { 0 });

    kui_ui::div(ui)
        .mt(if main_w < 600.0 { 32.0 } else { 36.0 })
        .w_full()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "FOLDERS", "文件夹"))
                        .text_size(11.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.muted),
                )
                .child(
                    kui_ui::text_el(ui, str(count_val))
                        .text_size(11.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.faint),
                ),
        )
        .child(toolbar)
        .child(kui::pro_view_transition(ui, key(base, "folders-body-vtx"), vtx_key, body))
}

// --- Template Section Renderers ---

fn render_template_tab_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Tab)
        .aria_label(label)
        .tab_index(0)
        .selected(active)
        .relative()
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .border_1()
        .border_color(if active {
            if pill_ready { kgpui::transparent_black() } else { p.line_strong }
        } else {
            p.line
        })
        .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, label)
                .text_size(13.0)
                .text_color(if active { p.ink } else { p.text })
                .whitespace_nowrap(),
        );
    if !active {
        btn = btn.hover_bg(p.hover);
    }
    btn
}

fn render_type_menu_option(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    checked: bool,
    pill_ready: bool,
    interactive: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var item = kui_ui::div(ui)
        .role(kgpui::Role.MenuItem)
        .aria_label(label)
        .tab_index(0)
        .selected(checked)
        .relative()
        .h(30.0)
        .px_pad(10.0)
        .rounded(8.0)
        .bg(if checked && !pill_ready { p.select } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_between()
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, label)
                .text_size(13.0)
                .font_weight(if checked { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if checked { p.ink } else { p.text })
                .whitespace_nowrap(),
        );
    if interactive {
        item = item.id_u64(eid);
    }
    if !checked {
        item = item.hover_bg(p.hover);
    }
    if checked {
        item = item.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
    }
    item
}

fn render_type_popover(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    type_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let interactive = s.type_menu_open;
    let anchor = ui.bounds_of(key(base, "type-filter-btn"));
    let page_b = ui.bounds_of(key(base, "page-root"));
    let menu_w: f32 = 184.0;
    let menu_h: f32 = 194.0;
    var local_x: f32 = if page_b.size.width > 0.0 && anchor.size.width > 0.0 {
        anchor.origin.x - page_b.origin.x
    } else {
        16.0
    };
    var local_y: f32 = if page_b.size.height > 0.0 && anchor.size.height > 0.0 {
        (anchor.origin.y + anchor.size.height + 4.0) - page_b.origin.y
    } else {
        220.0
    };
    if page_b.size.width > 0.0 {
        local_x = max(8.0, min(local_x, max(8.0, page_b.size.width - menu_w - 8.0)));
    }
    if page_b.size.height > 0.0
        && local_y + menu_h > page_b.size.height - 8.0
        && (anchor.origin.y - page_b.origin.y) >= menu_h + 12.0
    {
        local_y = (anchor.origin.y - menu_h - 4.0) - page_b.origin.y;
    }

    let opt_eids: u64[6] = [
        key(base, "topt-all"),
        key(base, "topt-doc"),
        key(base, "topt-xls"),
        key(base, "topt-pdf"),
        key(base, "topt-img"),
        key(base, "topt-code"),
    ];
    let opt_labels: (const u8[:])[6] = [
        kui::tr(ui, "All types", "全部类型"),
        kui::tr(ui, "Document (DOC)", "文档 (DOC)"),
        kui::tr(ui, "Spreadsheet (XLS)", "表格 (XLS)"),
        "PDF",
        kui::tr(ui, "Image (IMG)", "图片 (IMG)"),
        kui::tr(ui, "Code", "代码"),
    ];
    let sel_idx: i64 = if !s.has_template_kind_filter { 0 } else { kind_to_i64(s.template_kind_filter) + 1 };
    let menu_surface = key(base, "type-menu-pill");
    let active_opt_eid = opt_eids[sel_idx];
    let pill_ready = ui.bounds_of(menu_surface).size.width >= 1.0
        && ui.bounds_of(active_opt_eid).size.height >= 1.0;

    var menu = kui_ui::div(ui)
        .id_u64(menu_surface)
        .role(kgpui::Role.Menu)
        .relative()
        .w(menu_w)
        .p(4.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(1.0)
        .child(kui::pro_pill_indicator(
            ui,
            menu_surface,
            active_opt_eid,
            8.0,
            p.select,
            kgpui::transparent_black(),
            false,
        ));
    for oi in 0..6 {
        menu = menu.child(render_type_menu_option(
            ui,
            opt_eids[oi],
            opt_labels[oi],
            sel_idx == oi,
            pill_ready,
            interactive,
            p,
        ));
    }
    ui.nodes[menu.idx].style.stop_propagation = true;

    var wrap = kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(22)
        .left(local_x)
        .top(local_y - 4.0 * (1.0 - type_amt))
        .opacity(type_amt)
        .child(menu);
    if interactive {
        wrap = wrap.id_u64(key(base, "type-menu"));
    }
    wrap
}

fn render_template_skel_card(ui: kui_ui::Ui&, preview_h: f32, phase: f32, idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let idx_f: f32 = idx;
    let ph = phase + idx_f * 0.1;
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .h(preview_h)
                .p(3.0)
                .rounded(12.0)
                .bg(frame_bg)
                .border_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .size_full()
                        .rounded(10.0)
                        .bg(p.card)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_skeleton_bar_shimmer(ui, 52.0, 66.0, 6.0, ph)),
                ),
        )
        .child(kui_ui::div(ui).mt(10.0).child(kui::pro_skeleton_bar_shimmer(ui, 116.0, 12.0, 4.0, ph)))
        .child(kui_ui::div(ui).mt(6.0).child(kui::pro_skeleton_bar_shimmer(ui, 148.0, 10.0, 4.0, ph)))
}

fn render_template_card(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    tpl: const FilesTemplateItem&,
    preview_h: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_selected = (s.sel_kind == 2 && s.sel_id == tpl.id)
        || (s.ql_kind == 2 && s.ql_id == tpl.id);
    let is_renaming = s.renaming_id.len > 0 && s.renaming_id == tpl.id;
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let border_c = if is_selected { p.focus } else { p.line };

    let name_el = if is_renaming {
        let wrap = kui_ui::div(ui)
            .id_u64(key(base, "rename-wrap"))
            .mt(8.0)
            .h(22.0)
            .px_pad(4.0)
            .rounded(4.0)
            .bg(p.panel)
            .border_1()
            .border_color(p.focus)
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.rename_ed,
                kui::tr(ui, "Rename", "重命名"),
                13.0,
                20.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        ui.nodes[wrap.idx].style.stop_propagation = true;
        wrap
    } else {
        kui_ui::text_el(ui, tpl.name)
            .mt(8.0)
            .text_size(13.0)
            .line_height(20.0)
            .font_medium()
            .text_color(p.strong)
            .truncate()
    };

    let left_meta = str(kind_label(ui, tpl.kind), " · ", tpl.owner);

    kui_ui::div(ui)
        .id_u64(key(base, str("tcard-", tpl.id)))
        .role(kgpui::Role.Button)
        .aria_label(tpl.name)
        .tab_index(0)
        .selected(is_selected)
        .flex_1()
        .min_w_0()
        .overflow_hidden()
        .flex_col()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .h(preview_h)
                .p(3.0)
                .rounded(12.0)
                .bg(frame_bg)
                .border_1()
                .border_color(border_c)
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
                        .child(render_doc_artwork(ui, tpl.kind, p)),
                ),
        )
        .child(name_el)
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_w_0()
                .overflow_hidden()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, left_meta)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                )
                .child(kui_ui::text_el(ui, "·").flex_none().text_size(12.0).line_height(16.0).text_color(p.faint))
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui::pro_icon(ui, access_icon(tpl.access), 12.0, p.faint))
                        .child(
                            kui_ui::text_el(ui, access_label(ui, tpl.access))
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                ),
        )
}

fn render_templates_section(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    main_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let vis_idxs = visible_template_indices(s);
    let count_val = if s.loading { s.templates.len } else { vis_idxs.len };

    // Left tabs with sliding pro_pill_indicator
    let ttab_surface = key(base, "ttab-pill");
    let ttab_eids: u64[3] = [key(base, "ttab-all"), key(base, "ttab-mine"), key(base, "ttab-shared")];
    let ttab_labels: (const u8[:])[3] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Mine", "我的"),
        kui::tr(ui, "Shared with me", "与我共享"),
    ];
    let active_tti = tpl_tab_to_i64(s.template_tab);
    let active_tt_eid = ttab_eids[active_tti];
    let ttab_pill_ready = ui.bounds_of(ttab_surface).size.width >= 1.0
        && ui.bounds_of(active_tt_eid).size.height >= 1.0;

    var tabs_row = kui_ui::div(ui)
        .id_u64(ttab_surface)
        .relative()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(ui, ttab_surface, active_tt_eid, 6.0, p.select, p.line_strong, false));
    for ti in 0..3 {
        tabs_row = tabs_row.child(render_template_tab_btn(
            ui,
            ttab_eids[ti],
            ttab_labels[ti],
            active_tti == ti,
            ttab_pill_ready,
            p,
        ));
    }

    // Type filter trigger button (popover itself renders as floating overlay on page-root)
    let type_lbl: u8[>..] = if s.has_template_kind_filter {
        str(kui::tr(ui, "Type", "类型"), ": ", kind_badge(s.template_kind_filter))
    } else {
        str(kui::tr(ui, "Type", "类型"))
    };
    let type_btn = kui_ui::div(ui)
        .id_u64(key(base, "type-filter-btn"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Filter by type", "按类型筛选"))
        .expanded(s.type_menu_open)
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(if s.has_template_kind_filter { p.line_strong } else { p.line })
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_svg(ui, FUNNEL_SVG, 14.0, 24.0, p.muted))
        .child(
            kui_ui::text_el(ui, type_lbl)
                .text_size(13.0)
                .text_color(if s.has_template_kind_filter { p.ink } else { p.text })
                .whitespace_nowrap(),
        )
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let tpl_sort_btn = kui_ui::div(ui)
        .id_u64(key(base, "tpl-sort"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Sort templates", "排序模板"))
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_svg(ui, if s.template_sort_asc { SORT_ASC_SVG } else { SORT_DESC_SVG }, 15.0, 24.0, p.muted));

    let search_box = render_search_box(
        ui,
        key(base, "tpl-search-box"),
        key(base, "tpl-search-clear"),
        s.template_search_ed,
        kui::tr(ui, "Search templates...", "搜索模板..."),
        main_w,
        p,
    );

    let add_tpl_btn = render_action_btn(
        ui,
        key(base, "add-template"),
        true,
        kui::ProIcon.Plus,
        kui::tr(ui, "Add template", "添加模板"),
        kui::ProBtnStyle.Secondary,
        28.0,
        p,
    );

    let toolbar = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(tabs_row)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(type_btn)
                .child(tpl_sort_btn)
                .child(search_box)
                .child(add_tpl_btn),
        );

    let cols: i64 = if main_w < 460.0 {
        1
    } else if main_w < 580.0 {
        2
    } else {
        4
    };
    let preview_h: f32 = if main_w < 600.0 { 128.0 } else { 148.0 };

    let body = if s.loading {
        var skel_grid = kui_ui::div(ui).mt(16.0).w_full().flex_col().gap(16.0);
        var start: i64 = 0;
        while start < 4 {
            let end = min(4, start + cols);
            var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
            for idx in start..end {
                row = row.child(render_template_skel_card(ui, preview_h, phase, idx, p));
            }
            skel_grid = skel_grid.child(row);
            start = end;
        }
        skel_grid
    } else if s.empty || s.templates.len == 0 {
        render_empty_card(
            ui,
            kui::ProIcon.PageDoc,
            kui::tr(ui, "No templates yet", "暂无模板"),
            kui::tr(ui, "Save reusable briefs, budgets, and reports for your workspace.", "保存可复用的简报、预算表与报告模板。"),
            key(base, "empty-add-template"),
            kui::tr(ui, "Add template", "添加模板"),
            true,
            p,
        )
    } else if vis_idxs.len == 0 {
        render_empty_card(
            ui,
            kui::ProIcon.Filter,
            kui::tr(ui, "No matching templates", "无匹配模板"),
            kui::tr(ui, "Reset the type or ownership filter to see all workspace templates.", "重置类型或归属筛选以查看全部工作区模板。"),
            key(base, "reset-tpl-filter"),
            kui::tr(ui, "Reset filters", "重置筛选"),
            false,
            p,
        )
    } else {
        var grid = kui_ui::div(ui).mt(16.0).w_full().flex_col().gap(16.0);
        var start: i64 = 0;
        while start < vis_idxs.len {
            let end = min(vis_idxs.len, start + cols);
            var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
            for ci in start..end {
                row = row.child(render_template_card(s, ui, base, s.templates[vis_idxs[ci]], preview_h, p));
            }
            let rem = cols - (end - start);
            for _ in 0..rem {
                row = row.child(kui_ui::div(ui).flex_1().min_w_0());
            }
            grid = grid.child(row);
            start = end;
        }
        grid
    };

    let k_code: i64 = if s.has_template_kind_filter { kind_to_i64(s.template_kind_filter) + 1 } else { 0 };
    let vtx_key: i64 = active_tti * 64 + k_code * 4 + (if s.loading { 2 } else { 0 }) + (if s.empty { 1 } else { 0 });

    kui_ui::div(ui)
        .mt(if main_w < 600.0 { 32.0 } else { 36.0 })
        .w_full()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "FILE TEMPLATES", "文件模板"))
                        .text_size(11.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.muted),
                )
                .child(
                    kui_ui::text_el(ui, str(count_val))
                        .text_size(11.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.faint),
                ),
        )
        .child(toolbar)
        .child(kui::pro_view_transition(ui, key(base, "tpls-body-vtx"), vtx_key, body))
}

// --- Quick Look Inspector Renderers ---

fn render_sample_file_row(ui: kui_ui::Ui&, name: const u8[:], kind: FileDocKind, p: kui::ProPalette) -> kui_ui::El {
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
        .child(kui_ui::text_el(ui, name).text_size(12.5).text_color(p.ink).truncate())
        .child(
            kui_ui::div(ui)
                .px_pad(5.0)
                .py_pad(1.5)
                .rounded(4.0)
                .bg(tc.opacity(0.16))
                .flex_none()
                .child(kui_ui::text_el(ui, kind_badge(kind)).text_size(10.0).font_semibold().text_color(tc).whitespace_nowrap()),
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
        .child(kui_ui::text_el(ui, item).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.ink))
        .child(kui_ui::text_el(ui, plan).w(68.0).flex_none().text_size(12.0).text_color(p.text))
        .child(kui_ui::text_el(ui, act).w(68.0).flex_none().text_size(12.0).text_color(p.text))
}

fn render_folder_inspector(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    folder: const FilesFolderItem&,
    p: kui::ProPalette,
) -> kui_ui::El {
    var total_f_kb: i64 = 0;
    for i in 0..s.folders.len {
        total_f_kb += s.folders[i].size_kb;
    }
    let denom_kb = max(1, total_f_kb);
    let num_f: f32 = folder.size_kb;
    let den_f: f32 = denom_kb;
    let share_frac = max(0.04, min(1.0, num_f / den_f));

    var files_list = kui_ui::div(ui).flex_col().gap(6.0);
    if folder.file_count <= 0 {
        files_list = files_list.child(
            kui_ui::div(ui)
                .p(12.0)
                .rounded(8.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_soft)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Folder, 14.0, p.faint))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No files in this folder yet", "该文件夹暂无文件"))
                        .text_size(12.0)
                        .text_color(p.muted),
                ),
        );
    } else if folder.name == "Q3 Campaign" || folder.id == "q3-campaign" {
        let names: (const u8[:])[5] = ["Campaign-Brief", "Launch-Plan", "Media-Budget", "Ad-Copy", "Results-Q2"];
        let kinds: FileDocKind[5] = [FileDocKind.Document, FileDocKind.Pdf, FileDocKind.Spreadsheet, FileDocKind.Document, FileDocKind.Spreadsheet];
        let limit = min(folder.file_count, 5);
        for i in 0..limit {
            files_list = files_list.child(render_sample_file_row(ui, names[i], kinds[i], p));
        }
    } else if folder.name == "Brand assets" || folder.id == "brand-assets" {
        let names: (const u8[:])[3] = ["Logo-System", "Color-Tokens", "Type-Specimens"];
        let kinds: FileDocKind[3] = [FileDocKind.Pdf, FileDocKind.Document, FileDocKind.Pdf];
        let limit = min(folder.file_count, 3);
        for i in 0..limit {
            files_list = files_list.child(render_sample_file_row(ui, names[i], kinds[i], p));
        }
    } else if folder.name == "Hiring" || folder.id == "hiring" {
        let names: (const u8[:])[4] = ["Role-Scorecard", "Headcount-Plan", "Interview-Loop", "Offer-Bands"];
        let kinds: FileDocKind[4] = [FileDocKind.Document, FileDocKind.Spreadsheet, FileDocKind.Document, FileDocKind.Spreadsheet];
        let limit = min(folder.file_count, 4);
        for i in 0..limit {
            files_list = files_list.child(render_sample_file_row(ui, names[i], kinds[i], p));
        }
    } else {
        let names: (const u8[:])[2] = ["User-Interviews", "Survey-Synthesis"];
        let kinds: FileDocKind[2] = [FileDocKind.Document, FileDocKind.Spreadsheet];
        let limit = min(folder.file_count, 2);
        for i in 0..limit {
            files_list = files_list.child(render_sample_file_row(ui, names[i], kinds[i], p));
        }
    }

    let is_shared = folder.access == FileAccess.Shared;
    let body = kui_ui::div(ui)
        .p(12.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .p(14.0)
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
                        .min_w_0()
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, folder.name).text_size(14.0).font_medium().text_color(p.strong).truncate())
                        .child(
                            kui_ui::text_el(ui, str(access_label(ui, folder.access), " · ", format_size_kb(folder.size_kb), " · ", folder.modified))
                                .text_size(12.0)
                                .text_color(p.muted),
                        ),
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
                                .child(kui::pro_person_avatar(ui, folder.owner, 18.0))
                                .child(kui_ui::text_el(ui, folder.owner).text_size(12.0).text_color(p.ink)),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Access", "访问权限")).text_size(12.0).text_color(p.muted))
                        .child(kui::pro_badge(ui, access_label(ui, folder.access), if is_shared { kui::ProTone.Blue } else { kui::ProTone.Neutral }, false)),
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
                                .child(kui_ui::text_el(ui, format_size_kb(folder.size_kb)).text_size(12.0).text_color(p.ink)),
                        )
                        .child(kui::pro_spring_bar_keyed(
                            ui,
                            key(base, str("ql-fquota-", folder.id)),
                            share_frac,
                            p.blue,
                            p.chip,
                            4.0,
                            2.0,
                        )),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "FILES IN FOLDER", "文件夹内容")).text_size(11.0).font_medium().text_color(p.muted))
                .child(files_list),
        )
        .child(
            kui_ui::div(ui)
                .pt(4.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(render_action_btn(
                    ui,
                    key(base, str("ql-open-folder-", folder.id)),
                    true,
                    kui::ProIcon.Folder,
                    kui::tr(ui, "Open folder", "打开文件夹"),
                    kui::ProBtnStyle.Primary,
                    28.0,
                    p,
                ))
                .child(render_action_btn(
                    ui,
                    key(base, str("ql-rn-folder-", folder.id)),
                    false,
                    kui::ProIcon.Note,
                    kui::tr(ui, "Rename", "重命名"),
                    kui::ProBtnStyle.Secondary,
                    28.0,
                    p,
                ))
                .child(render_action_btn(
                    ui,
                    key(base, "ql-toggle-folder-acc"),
                    false,
                    kui::ProIcon.Users,
                    kui::tr(ui, "Toggle access", "切换权限"),
                    kui::ProBtnStyle.Ghost,
                    28.0,
                    p,
                ))
                .child(render_action_btn(
                    ui,
                    key(base, "ql-del-folder"),
                    true,
                    kui::ProIcon.Trash,
                    kui::tr(ui, "Delete", "删除"),
                    kui::ProBtnStyle.Danger,
                    28.0,
                    p,
                )),
        );

    let vtx_key = kui_ui::eid_hash(str("folder-", folder.id)) as i64;
    kui::pro_view_transition(ui, key(base, "files-insp-vtx"), vtx_key, body)
}

fn render_template_inspector(
    ui: kui_ui::Ui&,
    base: u64,
    tpl: const FilesTemplateItem&,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_shared = tpl.access == FileAccess.Shared;
    let preview_block = if tpl.kind == FileDocKind.Spreadsheet {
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
                    .child(kui_ui::text_el(ui, "Planned").w(68.0).flex_none().text_size(11.0).font_medium().text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Actual").w(68.0).flex_none().text_size(11.0).font_medium().text_color(p.muted)),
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
            .child(kui_ui::text_el(ui, tpl.summary).text_size(12.5).line_height(19.0).text_color(p.text))
            .child(
                kui_ui::div(ui)
                    .pt(4.0)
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
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Context variables & owner placeholders", "上下文变量与负责人占位符")).text_size(12.0).text_color(p.muted)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Ready to attach to any project folder", "可直接挂载至任意项目文件夹")).text_size(12.0).text_color(p.muted)),
                    ),
            )
    };

    let body = kui_ui::div(ui)
        .p(12.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .h(136.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_doc_artwork(ui, tpl.kind, p)),
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, tpl.name).text_size(14.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(ui, str(kind_label(ui, tpl.kind), " · ", format_size_kb(tpl.size_kb), " · ", tpl.modified))
                        .text_size(12.0)
                        .text_color(p.muted),
                ),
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
                                .child(kui::pro_person_avatar(ui, tpl.owner, 18.0))
                                .child(kui_ui::text_el(ui, tpl.owner).text_size(12.0).text_color(p.ink)),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Visibility", "可见性")).text_size(12.0).text_color(p.muted))
                        .child(kui::pro_badge(ui, access_label(ui, tpl.access), if is_shared { kui::ProTone.Blue } else { kui::ProTone.Neutral }, false)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(render_action_btn(
                    ui,
                    key(base, str("ql-rn-tpl-", tpl.id)),
                    false,
                    kui::ProIcon.Note,
                    kui::tr(ui, "Rename", "重命名"),
                    kui::ProBtnStyle.Secondary,
                    28.0,
                    p,
                ))
                .child(render_action_btn(
                    ui,
                    key(base, "ql-toggle-tpl-acc"),
                    false,
                    kui::ProIcon.Users,
                    kui::tr(ui, "Toggle access", "切换权限"),
                    kui::ProBtnStyle.Ghost,
                    28.0,
                    p,
                ))
                .child(render_action_btn(
                    ui,
                    key(base, "ql-del-tpl"),
                    true,
                    kui::ProIcon.Trash,
                    kui::tr(ui, "Delete", "删除"),
                    kui::ProBtnStyle.Danger,
                    28.0,
                    p,
                )),
        );

    let vtx_key = kui_ui::eid_hash(str("tpl-", tpl.id)) as i64;
    kui::pro_view_transition(ui, key(base, "files-insp-vtx"), vtx_key, body)
}

fn render_inspector_content(
    s: const FilesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> bool, u8[..128], kui::ProIcon, kui_ui::El {
    let kind = if s.ql_kind != 0 { s.ql_kind } else { s.last_ql_kind };
    let target_id = if s.ql_kind != 0 { s.ql_id } else { s.last_ql_id };
    if kind == 1 {
        let idx = find_folder_idx(s, target_id);
        if idx >= 0 {
            let f = s.folders[idx];
            return true, f.name, kui::ProIcon.Folder, render_folder_inspector(s, ui, base, f, p);
        }
    } else if kind == 2 {
        let idx = find_template_idx(s, target_id);
        if idx >= 0 {
            let t = s.templates[idx];
            return true, t.name, kui::ProIcon.PageDoc, render_template_inspector(ui, base, t, p);
        }
    }
    return false, buf128(""), kui::ProIcon.Folder, kui_ui::div(ui);
}

// --- Inner Page Renderer ---

fn render_page(s: FilesScreen&, ui: kui_ui::Ui&, base: u64, main_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    let elapsed: f32 = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
    let scaled = elapsed * 0.75;
    var frac = scaled - (scaled as! i64);
    if frac < 0.0 { frac += 1.0; }
    let phase: f32 = if s.loading && !rm {
        ui.request_animation_frame();
        frac
    } else {
        0.25
    };

    let pad_x: f32 = if main_w < 600.0 { 16.0 } else if main_w < 840.0 { 20.0 } else { 32.0 };
    let pad_top: f32 = if main_w < 600.0 { 52.0 } else { 46.0 };
    let pad_bot: f32 = if main_w < 600.0 { 40.0 } else { 56.0 };

    // Workspace storage quota strip with pro_spring_bar_keyed
    var used_kb: i64 = 0;
    if !s.empty {
        for i in 0..s.folders.len { used_kb += s.folders[i].size_kb; }
        for i in 0..s.templates.len { used_kb += s.templates[i].size_kb; }
    }
    let used_f: f32 = used_kb;
    let quota_f: f32 = QUOTA_KB;
    let quota_ratio = max(0.02, min(1.0, used_f / quota_f));

    let quota_strip = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .max_w(340.0)
        .flex_col()
        .gap(5.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace storage", "工作区存储配额")).text_size(11.5).text_color(p.muted))
                .child(
                    kui_ui::text_el(ui, str(format_size_kb(used_kb), " / ", format_size_kb(QUOTA_KB)))
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.ink),
                ),
        )
        .child(kui::pro_spring_bar_keyed(
            ui,
            key(base, "ws-quota-bar"),
            quota_ratio,
            p.blue,
            p.chip,
            5.0,
            2.5,
        ));

    // Learn more animated fold card
    let learn_amt = kui::pro_phase(ui, key(base, "learn-more-phase"), s.learn_more_open, 0.22, 0.16);
    var has_learn = false;
    var learn_fold = kui_ui::div(ui);
    if learn_amt > 0.001 {
        has_learn = true;
        let learn_card = kui_ui::div(ui)
            .pt(12.0)
            .w_full()
            .child(
                kui_ui::div(ui)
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
                        .min_w_0()
                        .text_size(12.5)
                        .text_color(p.text),
                    )
                    .child(render_icon_btn(
                        ui,
                        key(base, "close-learn-more"),
                        kui::ProIcon.Close,
                        kui::tr(ui, "Dismiss", "关闭"),
                        24.0,
                        false,
                        p,
                    )),
            );
        learn_fold = kui::pro_fold(ui, key(base, "learn-more-fold"), learn_amt, 66.0, learn_card);
    }

    let folders_el = render_folder_section(s, ui, base, main_w, phase, p);
    let templates_el = render_templates_section(s, ui, base, main_w, phase, p);

    var scroll_body = kui_ui::div(ui)
        .id_u64(key(base, "scroll"))
        .flex_1()
        .min_h_0()
        .w_full()
        .overflow_y_scroll()
        .pt(pad_top)
        .px_pad(pad_x)
        .pb(pad_bot)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Files", "文件"))
                .text_size(if main_w < 600.0 { 20.0 } else { 24.0 })
                .line_height(if main_w < 600.0 { 26.0 } else { 32.0 })
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::div(ui)
                .mt(4.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(5.0)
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
                    .line_height(20.0)
                    .text_color(p.text),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "learn-more"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Learn more", "了解更多"))
                        .tab_index(0)
                        .border_b_1()
                        .border_color(p.line_strong)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .text_color(p.text)
                                .whitespace_nowrap(),
                        ),
                ),
        )
        .child(quota_strip);

    if has_learn {
        scroll_body = scroll_body.child(learn_fold);
    }
    scroll_body = scroll_body
        .child(folders_el)
        .child(templates_el);

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(scroll_body);

    // Floating Type filter popover + click-outside scrim (animated via pro_phase)
    let type_amt = kui::pro_phase(ui, key(base, "type-menu-pres"), s.type_menu_open, 0.18, 0.12);
    if type_amt > 0.001 {
        if s.type_menu_open {
            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "type-menu-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }
        page = page.child(render_type_popover(s, ui, base, type_amt, p));
    }

    // Bottom-right timed toast overlay
    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    page
}

// --- Top-Level Screen Render (Full AppShellPreset.Chat + Resizable Quick Look Inspector) ---

fn render(s: FilesScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.standalone {
        let measured = ui.bounds_of(key(base, "page-root")).size.width;
        let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
        s.last_vp_w = ui.viewport_w;
        if measured <= 1.0 { ui.request_animation_frame(); }
        let main_w = if measured > 10.0 && !vp_changed { measured } else { max(1.0, ui.viewport_w) };
        s.measured_width = main_w;
        return s.render_page(ui, base, main_w);
    }

    // Sample sidebar & Quick Look inspector panel widths via AppShell
    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let was_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if was_open && !s.shell.panel_open {
        s.ql_kind = 0;
        s.ql_id.resize(0);
    }
    if was_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    let inset: f32 = if side_w == 0.0 { 16.0 } else if insp_w > 1.0 && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let fallback_w = max(1.0, ui.viewport_w - side_w - insp_w - inset);
    let measured = ui.bounds_of(key(base, "page-root")).size.width;
    let layout_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5
        || abs(side_w - s.last_side_w) > 0.5
        || abs(insp_w - s.last_insp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    s.last_side_w = side_w;
    s.last_insp_w = insp_w;
    let main_w = if measured > 10.0 && !layout_changed { measured } else { fallback_w };
    s.measured_width = main_w;

    let page = s.render_page(ui, base, main_w);

    var insp_idx: i32 = -1;
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let has_insp, insp_title, insp_icon, insp_body = render_inspector_content(s, ui, base, p);
        if has_insp {
            let panel = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body);
            insp_idx = panel.idx;
        }
    }

    let ws_str: const u8[:] = active_workspace(s);
    let uname_str: const u8[:] = active_user_name(s);
    let uemail_str: const u8[:] = active_user_email(s);

    // Uses AppShellPreset.Chat: Acme workspace switcher, ⌘K search, New chat / Folders (active) /
    // Integrations, Projects group (Q3 Campaign, Brand assets, Hiring, Research), side_cards = true,
    // bottom user footer, collapsible 48px icon rail, drag resizers, <680px mobile drawer,
    // and drag-resizable 348px Quick Look inspector (<860px auto-collapse).
    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
        [],
        [],
        insp_idx,
        insp_w,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(FilesEvent.Navigate { label: buf128(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.PanelOpen && s.shell.last_event_arg == "false" {
        s.ql_kind = 0;
        s.ql_id.resize(0);
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: FilesScreen[16] = [FilesScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("files:preview") {
        init_screen(s, "files-demo");
    }
    s.render(ui)
}
