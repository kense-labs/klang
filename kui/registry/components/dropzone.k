// Dropzone — Tactile file upload dropzone with fanning document sheets, PDF/CSV/PNG/JSON badges,
// live progress ETA, and recoverable error rows with Retry and Remove.
// Source-to-source pure-K port of KUI registry/src/components/dropzone.rs.

namespace kui_dropzone;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;

/// Recognized file badge categories for `Dropzone`.
enum FileKindBadge {
    Pdf,
    Csv,
    Png,
    Json,
    Other,
}

fn badge_from_filename(name: const u8[:]) -> FileKindBadge {
    var dot: i64 = -1;
    for i in 0..name.len {
        if name[i] == '.' { dot = i; }
    }
    if dot < 0 || dot + 1 >= name.len { return FileKindBadge.Other; }
    var ext: u8[..8] = [];
    for i in (dot + 1)..name.len {
        if ext.len >= 8 { break; }
        var c = name[i];
        if c >= 'A' && c <= 'Z' { c += 32; }
        ext.push(c);
    }
    if bytes_eq(ext, "pdf") { return FileKindBadge.Pdf; }
    if bytes_eq(ext, "csv") || bytes_eq(ext, "xlsx") || bytes_eq(ext, "xls") { return FileKindBadge.Csv; }
    if bytes_eq(ext, "png") || bytes_eq(ext, "jpg") || bytes_eq(ext, "jpeg") || bytes_eq(ext, "webp") || bytes_eq(ext, "svg") { return FileKindBadge.Png; }
    if bytes_eq(ext, "json") || bytes_eq(ext, "jsonl") || bytes_eq(ext, "yaml") || bytes_eq(ext, "yml") { return FileKindBadge.Json; }
    FileKindBadge.Other
}

fn badge_label(kind: FileKindBadge) -> const u8[:] {
    match kind {
        Pdf => "PDF",
        Csv => "CSV",
        Png => "PNG",
        Json => "JSON",
        Other => "FILE",
    }
}

fn badge_bg(kind: FileKindBadge, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Pdf => p.red_soft,
        Csv => p.green_soft,
        Png => p.purple.opacity(0.15),
        Json => p.amber_soft,
        Other => p.accent_soft,
    }
}

fn badge_fg(kind: FileKindBadge, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Pdf => p.red_ink,
        Csv => p.green_ink,
        Png => p.purple,
        Json => p.amber_ink,
        Other => p.blue,
    }
}

/// Lifecycle state of one upload item in `Dropzone`.
enum UploadStatus {
    Uploading,
    Done,
    Error,
}

/// Single file entry managed by `Dropzone`.
struct UploadItem {
    id: u8[..32] = [],
    name: u8[..96] = [],
    size_bytes: u64 = 0,
    progress: f32 = 0.0,
    status: UploadStatus = UploadStatus.Done,
    error_msg: u8[..96] = [],
    kind: FileKindBadge = FileKindBadge.Other,
}

struct UploadSimTrack {
    item_id: u8[..32] = [],
    started_at: f64 = 0.0,
    start_progress: f32 = 0.0,
    duration_secs: f32 = 4.0,
}

/// Typed events emitted by `Dropzone`.
enum DropzoneEvent {
    None,
    Changed,
    FilesAdded,
    Retried,
    Removed,
    Cleared,
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn set_u8_32(dst: u8[..32]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 32);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_96(dst: u8[..96]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 96);
    for i in 0..n { dst.push(src[i]); }
}

fn make_item(id: const u8[:], name: const u8[:], size_bytes: u64, progress: f32, status: UploadStatus, err: const u8[:]) -> UploadItem {
    var it = UploadItem { .. };
    set_u8_32(it.id, id);
    set_u8_96(it.name, name);
    it.size_bytes = size_bytes;
    it.progress = kui_ui::clamp01(progress);
    it.status = status;
    set_u8_96(it.error_msg, err);
    it.kind = badge_from_filename(name);
    it
}

fn format_bytes(bytes: u64) -> u8[..32] {
    var out: u8[..32] = [];
    let kb: u64 = 1024;
    let mb: u64 = 1024 * 1024;
    if bytes >= mb {
        let tenths = ((bytes * 10 + mb / 2) / mb) as i64;
        let whole = tenths / 10;
        let frac = tenths % 10;
        let s = if frac == 0 { str(whole, " MB") } else { str(whole, ".", frac, " MB") };
        set_u8_32(out, s);
    } else if bytes >= kb {
        let k = ((bytes + kb / 2) / kb) as i64;
        set_u8_32(out, str(k, " KB"));
    } else {
        set_u8_32(out, str(bytes as i64, " B"));
    }
    out
}

root struct Dropzone {
    initialized: bool = false,
    id_str: u8[..96] = [],
    max_size_bytes: u64 = 26214400, // 25 MB
    items: UploadItem[>..] = [],
    tracks: UploadSimTrack[>..] = [],
    sample_cursor: i64 = 0,
    next_seq: i64 = 10,
    drag_active: bool = false,
    fan_amt: f32 = 0.0,
    autoplay: bool = true,
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..96] = [],
    toast_at: f64 = -10.0,
    last_event: DropzoneEvent = DropzoneEvent.None,
}

fn seed_default_uploads(st: Dropzone&, now: f64) {
    st.items.resize(0);
    st.tracks.resize(0);
    st.items.push(make_item("up-1", "Q3-Board-Report.pdf", 2516582, 1.0, UploadStatus.Done, ""));
    st.items.push(make_item("up-2", "Customer-Cohort-Export.csv", 5033164, 0.42, UploadStatus.Uploading, ""));
    st.items.push(make_item("up-3", "Hero-Product-Shot.png", 3250585, 0.18, UploadStatus.Uploading, ""));
    st.items.push(make_item("up-4", "Schema-Manifest.json", 1258291, 0.54, UploadStatus.Error, "Upload failed – connection lost"));

    var tr1 = UploadSimTrack { .. };
    set_u8_32(tr1.item_id, "up-2");
    tr1.started_at = now;
    tr1.start_progress = 0.42;
    tr1.duration_secs = 4.8;
    st.tracks.push(tr1);

    var tr2 = UploadSimTrack { .. };
    set_u8_32(tr2.item_id, "up-3");
    tr2.started_at = now;
    tr2.start_progress = 0.18;
    tr2.duration_secs = 6.2;
    st.tracks.push(tr2);
}

fn init_dropzone(st: Dropzone&, id: const u8[:]) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_96(st.id_str, id);
    st.max_size_bytes = 25 * 1024 * 1024;
    st.sample_cursor = 0;
    st.next_seq = 10;
    st.drag_active = false;
    st.fan_amt = 0.0;
    st.autoplay = true;
    st.loading = false;
    st.empty = false;
    st.toast_msg.resize(0);
    st.toast_at = -10.0;
    st.last_event = DropzoneEvent.None;
    seed_default_uploads(st, kui_ui::now_secs());
}

fn add_sample_file(st: Dropzone&, kind: FileKindBadge, now: f64) {
    st.next_seq += 1;
    let id_s = str("up-", st.next_seq);
    let seq_mod = st.next_seq % 3;
    var fname: const u8[:] = "Design-Spec.pdf";
    var fsize: u64 = 1887436;
    match kind {
        Pdf => {
            fname = if seq_mod == 0 { "Q4-Architecture-Review.pdf" } else if seq_mod == 1 { "Design-System-Audit.pdf" } else { "Security-Whitepaper.pdf" };
            fsize = 2411724;
        },
        Csv => {
            fname = if seq_mod == 0 { "Revenue-Cohort-Q4.csv" } else if seq_mod == 1 { "Active-Workspaces.csv" } else { "Usage-Metrics-Export.csv" };
            fsize = 4194304;
        },
        Png => {
            fname = if seq_mod == 0 { "Dashboard-Light-Preview.png" } else if seq_mod == 1 { "Hero-Motion-Frame.png" } else { "Brand-Tile-Grid.png" };
            fsize = 2936012;
        },
        Json => {
            fname = if seq_mod == 0 { "Tokens-Manifest.json" } else if seq_mod == 1 { "Webhook-Payload.json" } else { "Workspace-Policy.json" };
            fsize = 942080;
        },
        Other => {
            fname = "Attachment-Bundle.zip";
            fsize = 3670016;
        },
    }
    st.items.push(make_item(id_s, fname, fsize, 0.06, UploadStatus.Uploading, ""));
    var tr = UploadSimTrack { .. };
    set_u8_32(tr.item_id, id_s);
    tr.started_at = now;
    tr.start_progress = 0.06;
    tr.duration_secs = 3.6;
    st.tracks.push(tr);
    st.last_event = DropzoneEvent.FilesAdded;
}

fn retry_item_by_id(st: Dropzone&, item_id: const u8[:], now: f64) {
    for i in 0..st.items.len {
        if bytes_eq(st.items[i].id, item_id) && st.items[i].status == UploadStatus.Error {
            st.items[i].status = UploadStatus.Uploading;
            st.items[i].progress = 0.12;
            st.items[i].error_msg.resize(0);
            var tr = UploadSimTrack { .. };
            set_u8_32(tr.item_id, item_id);
            tr.started_at = now;
            tr.start_progress = 0.12;
            tr.duration_secs = 3.4;
            st.tracks.push(tr);
            st.last_event = DropzoneEvent.Retried;
            return;
        }
    }
}

fn remove_item_at(st: Dropzone&, idx: i64) {
    if idx < 0 || idx >= st.items.len { return; }
    var target_id: u8[..32] = [];
    set_u8_32(target_id, st.items[idx].id);
    for i in idx..(st.items.len - 1) {
        st.items[i] = st.items[i + 1];
    }
    st.items.resize(st.items.len - 1);
    // Remove matching sim tracks
    var keep: i64 = 0;
    for i in 0..st.tracks.len {
        if !bytes_eq(st.tracks[i].item_id, target_id) {
            if keep != i { st.tracks[keep] = st.tracks[i]; }
            keep += 1;
        }
    }
    st.tracks.resize(keep);
    st.last_event = DropzoneEvent.Removed;
}

fn tick_uploads(st: Dropzone&, now: f64) -> bool {
    if !st.autoplay || st.tracks.len == 0 { return false; }
    var any_active = false;
    var keep: i64 = 0;
    for ti in 0..st.tracks.len {
        let elapsed = max(0.0, now - st.tracks[ti].started_at) as f32;
        let dur = max(0.2, st.tracks[ti].duration_secs);
        let u = kui_ui::clamp01(elapsed / dur);
        let eased = 1.0 - (1.0 - u) * (1.0 - u);
        let prog = st.tracks[ti].start_progress + (1.0 - st.tracks[ti].start_progress) * eased;
        var found = false;
        for ii in 0..st.items.len {
            if bytes_eq(st.items[ii].id, st.tracks[ti].item_id) && st.items[ii].status == UploadStatus.Uploading {
                found = true;
                if u >= 1.0 {
                    st.items[ii].progress = 1.0;
                    st.items[ii].status = UploadStatus.Done;
                    st.last_event = DropzoneEvent.Changed;
                } else {
                    st.items[ii].progress = prog;
                    any_active = true;
                }
                break;
            }
        }
        if found && u < 1.0 {
            if keep != ti { st.tracks[keep] = st.tracks[ti]; }
            keep += 1;
        }
    }
    st.tracks.resize(keep);
    any_active
}

fn add_rot_rect(pb: kui_ui::PathBuilder&, cx: f32, cy: f32, hw: f32, hh: f32, angle: f32) {
    let ca = cos(angle as f64) as f32;
    let sa = sin(angle as f64) as f32;
    let x0 = cx + (-hw) * ca - (-hh) * sa;
    let y0 = cy + (-hw) * sa + (-hh) * ca;
    let x1 = cx + (hw) * ca - (-hh) * sa;
    let y1 = cy + (hw) * sa + (-hh) * ca;
    let x2 = cx + (hw) * ca - (hh) * sa;
    let y2 = cy + (hw) * sa + (hh) * ca;
    let x3 = cx + (-hw) * ca - (hh) * sa;
    let y3 = cy + (-hw) * sa + (hh) * ca;
    pb.move_to(kui_ui::point(x0, y0));
    pb.line_to(kui_ui::point(x1, y1));
    pb.line_to(kui_ui::point(x2, y2));
    pb.line_to(kui_ui::point(x3, y3));
    pb.close();
}

fn render_fanned_sheets(ui: kui_ui::Ui&, p: kui::ProPalette, fan: f32) -> kui_ui::El {
    let w: f32 = 104.0;
    let h: f32 = 58.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    let sheet_fill = if p.dark { kui_ui::rgb(0x232327) } else { kgpui::white() };
    let sheet_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.20) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };

    // Left fanned PDF sheet
    let l_ang: f32 = -(0.16 + fan * 0.14);
    let l_cx: f32 = 34.0 - fan * 6.0;
    let l_cy: f32 = 31.0 - fan * 2.0;
    pb.reset();
    add_rot_rect(pb, l_cx, l_cy, 12.5, 16.0, l_ang);
    pb.fill_into(dl, sheet_fill);
    pb.stroke_into(dl, 1.0, sheet_bdr, true);
    pb.reset();
    add_rot_rect(pb, l_cx - 1.0, l_cy + 3.0, 8.5, 3.8, l_ang);
    pb.fill_into(dl, p.red.opacity(0.22));
    pb.stroke_into(dl, 0.9, p.red, true);

    // Right fanned PNG sheet
    let r_ang: f32 = 0.16 + fan * 0.14;
    let r_cx: f32 = 70.0 + fan * 6.0;
    let r_cy: f32 = 31.0 - fan * 2.0;
    pb.reset();
    add_rot_rect(pb, r_cx, r_cy, 12.5, 16.0, r_ang);
    pb.fill_into(dl, sheet_fill);
    pb.stroke_into(dl, 1.0, sheet_bdr, true);
    pb.reset();
    add_rot_rect(pb, r_cx + 1.0, r_cy + 3.0, 8.5, 3.8, r_ang);
    pb.fill_into(dl, p.purple.opacity(0.22));
    pb.stroke_into(dl, 0.9, p.purple, true);

    // Center elevated upload sheet card
    let c_cy: f32 = 29.0 - fan * 3.0;
    pb.reset();
    add_rot_rect(pb, 52.0, c_cy, 15.0, 18.5, 0.0);
    pb.fill_into(dl, sheet_fill);
    pb.stroke_into(dl, 1.15, if fan > 0.4 { p.blue } else { p.line_strong }, true);

    // Up-arrow glyph inside center sheet
    let arrow_c = if fan > 0.4 { p.blue } else { p.muted };
    pb.reset();
    pb.move_to(kui_ui::point(52.0, c_cy + 6.0));
    pb.line_to(kui_ui::point(52.0, c_cy - 5.5));
    pb.move_to(kui_ui::point(47.5, c_cy - 1.0));
    pb.line_to(kui_ui::point(52.0, c_cy - 5.5));
    pb.line_to(kui_ui::point(56.5, c_cy - 1.0));
    pb.stroke_into(dl, 1.6, arrow_c, true);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_dashed_border_bar(ui: kui_ui::Ui&, p: kui::ProPalette, active: bool, hovered: bool) -> kui_ui::El {
    let w: f32 = 468.0;
    let h: f32 = 2.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let stroke_c = if active { p.blue } else if hovered { p.blue.opacity(0.65) } else { p.line_strong };
    var x: f32 = 2.0;
    while x < w - 4.0 {
        pb.reset();
        pb.move_to(kui_ui::point(x, 1.0));
        pb.line_to(kui_ui::point(min(w - 2.0, x + 7.0), 1.0));
        pb.stroke_into(dl, 1.2, stroke_c, true);
        x += 12.0;
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(st: Dropzone&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_dropzone(st, "dropzone");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let en = !ui.chinese;
    let narrow = ui.viewport_w < 480.0;
    let base = kui_ui::eid_hash(st.id_str);

    if tick_uploads(st, now) {
        ui.request_animation_frame();
    }

    if st.loading {
        return kui_ui::div(ui)
            .w_full()
            .max_w(520.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .p(16.0)
            .flex_col()
            .gap(12.0)
            .child(kui::pro_skeleton_bar(ui, 460.0, 128.0))
            .child(kui::pro_skeleton_bar(ui, 460.0, 42.0))
            .child(kui::pro_skeleton_bar(ui, 460.0, 42.0));
    }

    // Tactile drop area
    let drop_id = kui_ui::eid_index(base, 1);
    let drop_hovered = ui.is_hovered(drop_id);
    if ui.was_clicked(drop_id) {
        let kinds: FileKindBadge[4] = [FileKindBadge.Pdf, FileKindBadge.Csv, FileKindBadge.Png, FileKindBadge.Json];
        let k = kinds[st.sample_cursor % 4];
        st.sample_cursor += 1;
        add_sample_file(st, k, now);
        st.drag_active = false;
        set_u8_96(st.toast_msg, kui::tr(ui, "File queued for upload", "文件已加入上传队列"));
        st.toast_at = now;
    }

    let fan_target: f32 = if st.drag_active { 1.0 } else if drop_hovered { 0.65 } else { 0.0 };
    st.fan_amt = st.fan_amt + (fan_target - st.fan_amt) * 0.35;
    if abs(fan_target - st.fan_amt) > 0.02 || (now - st.toast_at) < 2.2 {
        ui.request_animation_frame();
    }

    let drop_bg = if st.drag_active {
        p.accent_soft
    } else if drop_hovered {
        p.hover
    } else {
        p.subtle
    };
    let drop_bdr = if st.drag_active {
        p.blue
    } else if drop_hovered {
        p.blue.opacity(0.55)
    } else {
        p.line_strong
    };

    var prompt_line = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(4.0);
    if st.drag_active {
        prompt_line = prompt_line.child(
            kui_ui::text_el(ui, kui::tr(ui, "Release to drop files", "松开即可上传文件"))
                .text_size(13.0)
                .font_semibold()
                .text_color(p.blue)
        );
    } else {
        prompt_line = prompt_line
            .child(kui_ui::text_el(ui, kui::tr(ui, "Drop files here or", "拖拽文件到此处或")).text_size(13.0).text_color(p.ink))
            .child(kui_ui::text_el(ui, kui::tr(ui, "browse", "点击浏览")).text_size(13.0).font_semibold().text_color(p.blue));
    }

    let drop_area = kui_ui::div(ui)
        .id_u64(drop_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Drop files here or browse", "拖拽文件到此处或点击浏览"))
        .tab_index(0)
        .w_full()
        .py_pad(18.0)
        .px_pad(14.0)
        .rounded(8.0)
        .bg(drop_bg)
        .border_1()
        .border_color(drop_bdr)
        .cursor_pointer()
        .flex_col()
        .items_center()
        .gap(6.0)
        .child(render_dashed_border_bar(ui, p, st.drag_active, drop_hovered))
        .child(render_fanned_sheets(ui, p, st.fan_amt))
        .child(prompt_line)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "PDF, CSV, PNG, JSON · up to 25 MB each", "支持 PDF、CSV、PNG、JSON · 单文件上限 25 MB"))
                .text_size(11.5)
                .text_color(p.muted)
        );

    // Quick-drop strip (+ PDF, + CSV, + PNG, + JSON, Preview drag toggle)
    let quick_kinds: FileKindBadge[4] = [FileKindBadge.Pdf, FileKindBadge.Csv, FileKindBadge.Png, FileKindBadge.Json];
    let quick_labels: const u8[:][4] = ["+ PDF", "+ CSV", "+ PNG", "+ JSON"];
    var quick_left = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);
    for qi in 0..4 {
        let qid = kui_ui::eid_index(base, 20 + qi);
        if ui.was_clicked(qid) {
            add_sample_file(st, quick_kinds[qi], now);
        }
        quick_left = quick_left.child(
            kui_ui::div(ui)
                .id_u64(qid)
                .role(kgpui::Role.Button)
                .aria_label(quick_labels[qi])
                .tab_index(0)
                .h(24.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.chip)
                .hover_bg(p.chip_hover)
                .border_1()
                .border_color(p.line)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, quick_labels[qi]).text_size(11.0).font_medium().text_color(p.text).whitespace_nowrap())
        );
    }

    let drag_tog_id = kui_ui::eid_index(base, 30);
    if ui.was_clicked(drag_tog_id) {
        st.drag_active = !st.drag_active;
    }
    let drag_lbl = if st.drag_active {
        kui::tr(ui, "Dragging active", "拖拽态已开启")
    } else {
        kui::tr(ui, "Preview drag", "预览拖拽态")
    };
    let drag_tog = kui_ui::div(ui)
        .id_u64(drag_tog_id)
        .role(kgpui::Role.Button)
        .aria_label(drag_lbl)
        .tab_index(0)
        .h(24.0)
        .px_pad(8.0)
        .flex_none()
        .rounded(6.0)
        .bg(if st.drag_active { p.accent_soft } else { kgpui::transparent_black() })
        .hover_bg(if st.drag_active { p.accent_soft } else { p.hover })
        .border_1()
        .border_color(if st.drag_active { p.blue.opacity(0.45) } else { p.line })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, drag_lbl).text_size(11.0).font_medium().text_color(if st.drag_active { p.blue } else { p.muted }).whitespace_nowrap());

    let quick_strip = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .pb(4.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(quick_left)
        .child(drag_tog);

    // Upload item rows (or empty state)
    var remove_idx: i64 = -1;
    var retry_idx: i64 = -1;
    var rows_section = kui_ui::div(ui).w_full().flex_col().gap(6.0).pt(6.0);

    if st.items.len == 0 {
        let sample_btn, sample_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-drop-samples"),
            kui::tr(ui, "Drop sample files", "填入示例文件"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        if sample_hit {
            seed_default_uploads(st, now);
            st.last_event = DropzoneEvent.FilesAdded;
        }
        rows_section = rows_section.child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(20.0)
                .flex_col()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "No uploads yet", "暂无上传文件")).text_size(13.0).font_medium().text_color(p.muted))
                .child(sample_btn)
        );
    } else {
        for idx in 0..st.items.len {
            let it = st.items[idx];
            let sz = format_bytes(it.size_bytes);
            let pct = ((it.progress * 100.0 + 0.5) as i64);
            let eta_s = max(1, (((1.0 - it.progress) * 5.0 + 0.5) as i64));

            let type_badge = kui_ui::div(ui)
                .w(36.0)
                .h(26.0)
                .flex_none()
                .rounded(6.0)
                .bg(badge_bg(it.kind, p))
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, badge_label(it.kind)).text_size(10.0).font_semibold().text_color(badge_fg(it.kind, p)).whitespace_nowrap());

            var sub_line = kui_ui::div(ui).flex_row().items_center().gap(6.0);
            if it.status == UploadStatus.Done {
                sub_line = sub_line
                    .child(kui_ui::text_el(ui, sz).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Uploaded", "已上传")).text_size(11.5).text_color(p.green_ink).whitespace_nowrap());
            } else if it.status == UploadStatus.Uploading {
                let eta_lbl = if en { str(pct, "% · ", eta_s, "s left") } else { str(pct, "% · 剩余 ", eta_s, " 秒") };
                sub_line = sub_line
                    .child(kui_ui::text_el(ui, sz).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                    .child(kui_ui::text_el(ui, eta_lbl).text_size(11.5).text_color(p.blue).whitespace_nowrap());
            } else {
                let err_txt = if it.error_msg.len > 0 { it.error_msg } else { kui::tr(ui, "Upload failed – connection lost", "上传失败 — 连接中断") };
                sub_line = sub_line
                    .child(kui_ui::text_el(ui, sz).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                    .child(kui_ui::text_el(ui, err_txt).text_size(11.5).text_color(p.red_ink));
            }

            var mid_col = kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(3.0)
                .child(kui_ui::text_el(ui, it.name).text_size(12.5).font_medium().text_color(p.ink))
                .child(sub_line);
            if it.status == UploadStatus.Uploading {
                mid_col = mid_col.child(kui::pro_spring_bar(ui, it.progress, p.blue, 4.0));
            }

            var actions = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
            if it.status == UploadStatus.Done {
                actions = actions.child(
                    kui_ui::div(ui)
                        .size(22.0)
                        .rounded_full()
                        .bg(p.green_soft)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.green))
                );
            } else if it.status == UploadStatus.Error {
                let rid = kui_ui::eid_index(base, 200 + idx);
                if ui.was_clicked(rid) { retry_idx = idx; }
                actions = actions.child(
                    kui_ui::div(ui)
                        .id_u64(rid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Retry", "重试"))
                        .tab_index(0)
                        .h(24.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .bg(p.accent_soft)
                        .hover_bg(p.blue.opacity(0.20))
                        .border_1()
                        .border_color(p.blue.opacity(0.32))
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(11.5).font_medium().text_color(p.blue).whitespace_nowrap())
                );
            }
            let rm_btn, rm_hit = kui::pro_icon_btn(
                ui,
                str(st.id_str, "-rm-", idx),
                kui::ProIcon.Close,
                kui::tr(ui, "Remove", "移除"),
                24.0,
                false,
            );
            if rm_hit { remove_idx = idx; }
            actions = actions.child(rm_btn);

            rows_section = rows_section.child(
                kui_ui::div(ui)
                    .w_full()
                    .px_pad(10.0)
                    .py_pad(8.0)
                    .rounded(8.0)
                    .bg(if it.status == UploadStatus.Error { p.red_soft.opacity(0.45) } else { p.subtle })
                    .border_1()
                    .border_color(if it.status == UploadStatus.Error { p.red.opacity(0.35) } else { p.line })
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(type_badge)
                    .child(mid_col)
                    .child(actions)
            );
        }
    }

    if retry_idx >= 0 && retry_idx < st.items.len {
        var rid_buf: u8[..32] = [];
        set_u8_32(rid_buf, st.items[retry_idx].id);
        retry_item_by_id(st, rid_buf, now);
    }
    if remove_idx >= 0 && remove_idx < st.items.len {
        remove_item_at(st, remove_idx);
    }

    // Footer summary + Retry failed + Clear
    var n_done: i64 = 0;
    var n_up: i64 = 0;
    var n_err: i64 = 0;
    for idx in 0..st.items.len {
        match st.items[idx].status {
            Done => { n_done += 1; },
            Uploading => { n_up += 1; },
            Error => { n_err += 1; },
        }
    }

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(520.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(10.0)
                .flex_col()
                .child(drop_area)
                .child(quick_strip)
                .child(rows_section)
        );

    if st.items.len > 0 {
        let total = st.items.len;
        let summary_txt = if n_up > 0 {
            if en { str("Uploading ", n_up, " of ", total) } else { str("正在上传 ", n_up, " / ", total) }
        } else if n_err > 0 {
            if en { str(n_done, " uploaded · ", n_err, " failed") } else { str("已上传 ", n_done, " 项 · ", n_err, " 项失败") }
        } else {
            if en { str("All ", total, " files uploaded") } else { str("全部 ", total, " 个文件已上传完成") }
        };

        var foot_actions = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
        if n_err > 0 {
            let r_all_id = kui_ui::eid_index(base, 300);
            if ui.was_clicked(r_all_id) {
                for idx in 0..st.items.len {
                    if st.items[idx].status == UploadStatus.Error {
                        var id_b: u8[..32] = [];
                        set_u8_32(id_b, st.items[idx].id);
                        retry_item_by_id(st, id_b, now);
                    }
                }
            }
            foot_actions = foot_actions.child(
                kui_ui::div(ui)
                    .id_u64(r_all_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Retry failed", "重试失败项"))
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(6.0)
                    .bg(p.accent_soft)
                    .hover_bg(p.blue.opacity(0.20))
                    .border_1()
                    .border_color(p.blue.opacity(0.32))
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Retry failed", "重试失败项")).text_size(12.0).font_medium().text_color(p.blue).whitespace_nowrap())
            );
        }

        let clr_btn, clr_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-foot-clear"),
            kui::tr(ui, "Clear", "清空"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        if clr_hit {
            st.items.resize(0);
            st.tracks.resize(0);
            st.last_event = DropzoneEvent.Cleared;
        }
        foot_actions = foot_actions.child(clr_btn);

        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .h(44.0)
                .pl(if narrow { 12.0 } else { 16.0 })
                .pr(10.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, summary_txt).text_size(12.0).text_color(p.muted).flex_1().min_w(0.0))
                .child(foot_actions)
        );
    }

    var root_box = kui_ui::div(ui)
        .w_full()
        .relative()
        .flex_col()
        .gap(8.0)
        .child(card);

    if st.toast_msg.len > 0 && (now - st.toast_at) < 2.2 {
        root_box = root_box.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .child(kui::pro_toast_banner(ui, st.toast_msg, p.green))
        );
    }
    root_box
}

var g_demo: Dropzone = Dropzone { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_dropzone(g_demo, "story-dropzone");
    render(g_demo, ui)
}
