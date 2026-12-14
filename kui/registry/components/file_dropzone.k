// FileDropzone — Local attachments with per-attempt tickets, bounded validation, and host-controlled upload progress.
// Source-to-source pure-K translation of KUI registry/src/components/file_dropzone.rs and apps/story/src/family_story/forms.rs.

namespace kui_file_dropzone;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.form_files;
import primitives.glyph;

enum UploadState {
    Uploading,
    Uploaded,
    Failed,
}

enum FileEvent {
    None,
    Upload,
    Removed,
}

struct FileRow {
    file: kui::PickedFile,
    state: UploadState = UploadState.Uploaded,
    fail_en: const u8[:] = "",
    fail_zh: const u8[:] = "",
    ticket: i64 = 0,
    progress: f32 = 1.0,
    started_at: f64 = 0.0,
}

struct FileDropzone {
    id_str: const u8[:],
    label_en: const u8[:] = "Add launch assets",
    label_zh: const u8[:] = "添加发布素材",
    desc_en: const u8[:] = "PDF, images or video up to 10 MB.",
    desc_zh: const u8[:] = "PDF、图片或视频，最大 10 MB。",
    max_bytes: i64 = 10485760,
    max_count: i64 = 8,
    sequence: i64 = 0,
    rows: FileRow[..12] = [],
    error_code: i64 = 0, // 0 none, 1 limit, 2 too large, 3 bad type
    error_file: const u8[:] = "",
    sample_cursor: i64 = 0,
}

fn ends_with_ext(name: const u8[:], ext: const u8[:]) -> bool {
    if ext.len > name.len { return false; }
    let off = name.len - ext.len;
    for i in 0..ext.len {
        var a = name[off + i];
        var b = ext[i];
        if a >= 'A' && a <= 'Z' { a += 32; }
        if b >= 'A' && b <= 'Z' { b += 32; }
        if a != b { return false; }
    }
    true
}

fn is_allowed_ext(name: const u8[:]) -> bool {
    ends_with_ext(name, ".pdf") || ends_with_ext(name, ".png") || ends_with_ext(name, ".jpg")
        || ends_with_ext(name, ".jpeg") || ends_with_ext(name, ".webp")
        || ends_with_ext(name, ".mov") || ends_with_ext(name, ".mp4")
}

fn seed_row(fd: FileDropzone&, name: const u8[:], mime: const u8[:], bytes: i64, state: UploadState, fail_en: const u8[:] = "", fail_zh: const u8[:] = "") {
    if fd.rows.len >= 12 { return; }
    fd.sequence += 1;
    fd.rows.push(FileRow {
        file: kui::PickedFile { name: name, mime: mime, bytes: bytes, progress: if state == UploadState.Uploaded { 1.0 } else { 0.0 } },
        state: state,
        fail_en: fail_en,
        fail_zh: fail_zh,
        ticket: fd.sequence,
        progress: if state == UploadState.Uploaded { 1.0 } else { 0.0 },
        started_at: 0.0,
    });
}

fn enqueue_file(fd: FileDropzone&, name: const u8[:], mime: const u8[:], bytes: i64, now: f64) -> FileEvent {
    fd.error_code = 0;
    fd.error_file = "";
    if fd.rows.len >= fd.max_count {
        fd.error_code = 1;
        return FileEvent.None;
    }
    if bytes > fd.max_bytes {
        fd.error_code = 2;
        fd.error_file = name;
        return FileEvent.None;
    }
    if !is_allowed_ext(name) {
        fd.error_code = 3;
        return FileEvent.None;
    }
    fd.sequence += 1;
    fd.rows.push(FileRow {
        file: kui::PickedFile { name: name, mime: mime, bytes: bytes, progress: 0.0 },
        state: UploadState.Uploading,
        ticket: fd.sequence,
        progress: 0.0,
        started_at: now,
        ..
    });
    FileEvent.Upload
}

fn format_mb(bytes: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let tenths = (bytes * 10 + 500000) / 1000000;
    format(out, tenths / 10, ".", tenths % 10, " MB");
    out
}

fn render(fd: FileDropzone&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(fd.id_str);
    let drop_id = kui_ui::eid_child(base, "dropzone");

    // Advance any active simulated uploads (5 steps * 140ms = 0.70s matching upstream forms.rs)
    for i in 0..fd.rows.len {
        if fd.rows[i].state == UploadState.Uploading {
            let elapsed = now - fd.rows[i].started_at;
            let frac = kui_ui::clamp01((elapsed / 0.70) as f32);
            fd.rows[i].progress = frac;
            if frac >= 1.0 {
                fd.rows[i].state = UploadState.Uploaded;
            } else {
                ui.request_animation_frame();
            }
        }
    }

    // Handle dropzone click (simulates choosing a new launch asset)
    if ui.was_clicked(drop_id) {
        let pick = fd.sample_cursor % 4;
        fd.sample_cursor += 1;
        if pick == 0 {
            fd.enqueue_file("press-kit-cover.png", "image/png", 1400000, now);
        } else if pick == 1 {
            fd.enqueue_file("release-notes.pdf", "application/pdf", 620000, now);
        } else if pick == 2 {
            fd.enqueue_file("demo-walkthrough.mp4", "video/mp4", 4900000, now);
        } else {
            fd.enqueue_file("studio-hero-2x.webp", "image/webp", 1100000, now);
        }
    }

    // Handle Retry and Remove clicks on rows
    var remove_idx: i64 = -1;
    for i in 0..fd.rows.len {
        let ticket = fd.rows[i].ticket;
        let retry_id = kui_ui::eid_index(kui_ui::eid_child(base, "retry"), ticket);
        let rm_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), ticket);
        if ui.was_clicked(retry_id) && fd.rows[i].state == UploadState.Failed {
            fd.sequence += 1;
            fd.rows[i].ticket = fd.sequence;
            fd.rows[i].state = UploadState.Uploading;
            fd.rows[i].progress = 0.0;
            fd.rows[i].started_at = now;
            ui.request_animation_frame();
        }
        if ui.was_clicked(rm_id) {
            remove_idx = i;
        }
    }
    if remove_idx >= 0 {
        for j in remove_idx..(fd.rows.len - 1) {
            fd.rows[j] = fd.rows[j + 1];
        }
        fd.rows.resize(fd.rows.len - 1);
    }

    // Stacked 3-card file icon matching upstream FileDropzone render
    let hovered = ui.is_hovered(drop_id);
    let lift: f32 = if hovered { 5.0 } else { 0.0 };
    var stack = kui_ui::div(ui).relative().w(56.0).h(44.0).flex_none();
    for i in 0..3 {
        let left_px: f32 = i * 7.0;
        let top_px: f32 = (if i == 1 { 0.0 } else { 4.0 }) - lift;
        var card = kui_ui::div(ui)
            .absolute()
            .left(left_px)
            .top(top_px)
            .w(30.0)
            .h(35.0)
            .rounded(r)
            .border_1()
            .border_color(p.line)
            .bg(p.panel)
            .shadow_sm()
            .flex_row()
            .items_center()
            .justify_center();
        if i == 2 {
            card = card.child(kui::glyph_icon(ui, kui::Glyph.Up, 16.0, p.secondary));
        }
        stack = stack.child(card);
    }

    let lbl = kui::tr(ui, fd.label_en, fd.label_zh);
    let target = kui_ui::div(ui)
        .id_u64(drop_id)
        .role(kgpui::Role.Button)
        .aria_label(lbl)
        .tab_index(0)
        .w_full()
        .min_h(165.0)
        .p(20.0)
        .gap(6.0)
        .rounded(r)
        .border_1()
        .border_color(if hovered { p.bright } else { p.faint })
        .bg(if hovered { p.hover } else { p.panel })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .items_center()
        .justify_center()
        .child(stack)
        .child(kui_ui::text_el(ui, lbl).text_size(14.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Drop, paste, or choose files from your device", "拖放、粘贴或点击选择设备上的文件"))
                .text_size(12.0)
                .text_color(p.faint)
                .text_center()
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, fd.desc_en, fd.desc_zh))
                .text_size(12.0)
                .text_color(p.faint)
                .text_center()
        );

    var result = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(538.0)
        .flex_col()
        .gap(8.0)
        .child(target);

    for i in 0..fd.rows.len {
        let row = fd.rows[i];
        let failed = row.state == UploadState.Failed;
        let uploading = row.state == UploadState.Uploading;
        let mb_txt = format_mb(row.file.bytes);
        var meta: u8[>..] = [];
        meta.append(mb_txt);
        meta.append(" · ");
        if row.state == UploadState.Uploaded {
            meta.append(kui::tr(ui, "Uploaded", "已上传"));
        } else if failed {
            meta.append(kui::tr(ui, "Failed", "失败"));
            meta.append(": ");
            meta.append(kui::tr(ui, row.fail_en, row.fail_zh));
        } else {
            let pct = (row.progress * 100.0) as i64;
            format(meta, pct, "%");
        }

        let is_video = ends_with_ext(row.file.name, ".mov") || ends_with_ext(row.file.name, ".mp4");
        let icon_g = if is_video { kui::Glyph.Play } else { kui::Glyph.FileText };
        let retry_id = kui_ui::eid_index(kui_ui::eid_child(base, "retry"), row.ticket);
        let rm_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), row.ticket);

        var item = kui_ui::div(ui)
            .w_full()
            .px_pad(8.0)
            .py_pad(6.0)
            .min_h(52.0)
            .gap(8.0)
            .rounded(r)
            .border_1()
            .bg(p.panel)
            .border_color(if failed { p.danger.opacity(0.44) } else { p.line })
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .size(34.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::glyph_icon(ui, icon_g, 18.0, p.secondary))
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, row.file.name).text_size(13.5).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, meta).text_size(12.0).text_color(if failed { p.danger } else { p.faint }).truncate())
            );

        if failed {
            item = item.child(
                kui_ui::div(ui)
                    .id_u64(retry_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Retry", "重试"))
                    .tab_index(0)
                    .flex_none()
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(6.0)
                    .border_1()
                    .border_color(p.line)
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }

        item = item.child(
            kui_ui::div(ui)
                .id_u64(rm_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Remove file", "移除文件"))
                .tab_index(0)
                .flex_none()
                .size(28.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 14.0, p.secondary))
        );

        result = result.child(item);
        if uploading {
            result = result.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(3.0)
                    .rounded_full()
                    .bg(p.line)
                    .overflow_hidden()
                    .child(kui_ui::div(ui).w_pct(kui_ui::clamp01(row.progress)).h_full().bg(p.bright))
            );
        }
    }

    if fd.error_code != 0 {
        let err_txt: u8[>..] = if fd.error_code == 1 {
            kui::tr(ui, "File limit reached", "文件数量已达上限")
        } else if fd.error_code == 2 {
            str(fd.error_file, ": ", kui::tr(ui, "file too large", "文件过大"))
        } else {
            kui::tr(ui, "File type is not allowed", "不支持此文件类型")
        };
        result = result.child(
            kui_ui::text_el(ui, err_txt)
                .text_size(12.0)
                .text_color(p.danger)
        );
    }

    result
}

var g_fd: FileDropzone = FileDropzone { id_str: "file-dropzone", .. };
var g_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        g_fd = FileDropzone { id_str: "file-dropzone", .. };
        g_fd.seed_row("lounge-chair-hero.jpg", "image/jpeg", 1800000, UploadState.Uploaded);
        g_fd.seed_row("brand-guidelines.pdf", "application/pdf", 2400000, UploadState.Uploaded);
        g_fd.seed_row("launch-video.mov", "video/quicktime", 8600000, UploadState.Failed, "Connection lost", "连接中断");
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(g_fd.render(ui))
}
