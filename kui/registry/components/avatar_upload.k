// AvatarUpload — Local avatar preview and normalized crop with zoom, pan, and ticketed upload progress.
// Source-to-source pure-K translation of KUI registry/src/components/avatar_upload.rs and apps/story/src/family_story/forms.rs.

namespace kui_avatar_upload;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.form_files;
import primitives.glyph;

struct AvatarCrop {
    zoom: f32 = 1.0,
    x: f32 = 0.0,
    y: f32 = 0.0,
}

enum AvatarEvent {
    None,
    Upload,
    Removed,
}

struct Photo {
    preset_id: i64 = 0, // 0..2 studio sample portraits
    name: const u8[:] = "studio-1.png",
    bytes: i64 = 48000,
    crop: AvatarCrop = AvatarCrop {},
}

struct AvatarUpload {
    id_str: const u8[:],
    name: const u8[:] = "Jordan Reyes",
    has_current: bool = true,
    current: Photo = Photo {},
    has_draft: bool = false,
    draft: Photo = Photo {},
    uploading: bool = false,
    upload_started_at: f64 = 0.0,
    progress: f32 = 0.0,
    saved_at: f64 = -10.0,
    ticket: i64 = 0,
    error_code: i64 = 0, // 0 none, 1 >5MB, 2 bad format, 3 connection lost
    fail_next: bool = false,
    size_slide: kui_ui::Slide = kui_ui::Slide {},
    drag_active: bool = false,
    drag_origin_x: f32 = 0.0,
    drag_origin_y: f32 = 0.0,
    drag_crop_x: f32 = 0.0,
    drag_crop_y: f32 = 0.0,
}

let LIMIT_BYTES: i64 = 5 * 1024 * 1024;

// Vector-rendered circular studio portrait artwork matching upstream studio-1..3 sample photos
fn render_studio_portrait(ui: kui_ui::Ui&, preset: i64, side: f32, crop: AvatarCrop) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5 + crop.x * side * 0.65;
    let cy = side * 0.5 + crop.y * side * 0.65;
    let z = crop.zoom;

    let bg_col = match preset {
        0 => kui_ui::rgb(0xdfeaf7),
        1 => kui_ui::rgb(0xf6e4d6),
        _ => kui_ui::rgb(0xdff2e9),
    };
    let accent_col = match preset {
        0 => kui_ui::rgb(0x4b74b2),
        1 => kui_ui::rgb(0xc66d43),
        _ => kui_ui::rgb(0x2e856e),
    };
    let coat_col = match preset {
        0 => kui_ui::rgb(0x223047),
        1 => kui_ui::rgb(0x3a2a24),
        _ => kui_ui::rgb(0x1f3632),
    };
    let skin_col = match preset {
        0 => kui_ui::rgb(0xe8be9e),
        1 => kui_ui::rgb(0xd49b76),
        _ => kui_ui::rgb(0xf0ccb0),
    };
    let hair_col = match preset {
        0 => kui_ui::rgb(0x241d1a),
        1 => kui_ui::rgb(0x1b1716),
        _ => kui_ui::rgb(0x523726),
    };

    // Soft studio backdrop circle + subtle ambient halo
    pb.add_circle(side * 0.5, side * 0.5, side * 0.52, 36);
    pb.fill_into(dl, bg_col);

    pb.reset();
    pb.add_circle(cx - side * 0.16 * z, cy - side * 0.18 * z, side * 0.34 * z, 28);
    pb.fill_into(dl, accent_col.opacity(0.18));

    // Shoulders & jacket
    pb.reset();
    pb.add_circle(cx, cy + side * 0.44 * z, side * 0.36 * z, 32);
    pb.fill_into(dl, coat_col);

    // Collar accent
    pb.reset();
    pb.move_to(kui_ui::point(cx - side * 0.09 * z, cy + side * 0.14 * z));
    pb.line_to(kui_ui::point(cx, cy + side * 0.25 * z));
    pb.line_to(kui_ui::point(cx + side * 0.09 * z, cy + side * 0.14 * z));
    pb.close();
    pb.fill_into(dl, accent_col);

    // Neck
    pb.reset();
    pb.add_rect(cx - side * 0.065 * z, cy + side * 0.06 * z, side * 0.13 * z, side * 0.12 * z);
    pb.fill_into(dl, skin_col);

    // Hair silhouette behind head
    pb.reset();
    pb.add_circle(cx, cy - side * 0.10 * z, side * 0.195 * z, 28);
    pb.fill_into(dl, hair_col);

    // Face
    pb.reset();
    pb.add_circle(cx, cy - side * 0.06 * z, side * 0.165 * z, 28);
    pb.fill_into(dl, skin_col);

    // Hair bang sweep
    pb.reset();
    pb.add_arc(cx, cy - side * 0.11 * z, side * 0.175 * z, -PI * 0.95, -PI * 0.08, 18);
    pb.close();
    pb.fill_into(dl, hair_col);

    // Subtle smile & eyes
    pb.reset();
    pb.add_circle(cx - side * 0.055 * z, cy - side * 0.07 * z, max(1.1, side * 0.015 * z), 10);
    pb.fill_into(dl, hair_col);
    pb.reset();
    pb.add_circle(cx + side * 0.055 * z, cy - side * 0.07 * z, max(1.1, side * 0.015 * z), 10);
    pb.fill_into(dl, hair_col);

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn avatar_progress_ring(ui: kui_ui::Ui&, side: f32, progress: f32, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.5;
    let rad = side * 0.5 - 2.0;
    let p = kui_ui::clamp01(progress);
    if p > 0.005 {
        let a0 = -PI * 0.5;
        pb.add_arc(cx, cy, rad, a0, a0 + p * TAU, 48);
        pb.stroke_into(dl, 2.5, ink, true);
    }
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn zoom_draft(av: AvatarUpload&, delta: f32) {
    if !av.has_draft { return; }
    av.draft.crop.zoom = clamp(av.draft.crop.zoom + delta, 1.0, 3.0);
    let lim = (av.draft.crop.zoom - 1.0) * 0.5;
    av.draft.crop.x = clamp(av.draft.crop.x, -lim, lim);
    av.draft.crop.y = clamp(av.draft.crop.y, -lim, lim);
}

fn select_sample(av: AvatarUpload&, preset: i64, bytes: i64, valid_image: bool) {
    if av.uploading { return; }
    av.error_code = 0;
    if bytes > LIMIT_BYTES {
        av.error_code = 1;
        return;
    }
    if !valid_image {
        av.error_code = 2;
        return;
    }
    let fname = if preset == 0 { "studio-1.png" } else if preset == 1 { "studio-2.png" } else { "studio-3.png" };
    av.has_draft = true;
    av.draft = Photo {
        preset_id: preset,
        name: fname,
        bytes: bytes,
        crop: AvatarCrop { zoom: 1.0, x: 0.0, y: 0.0 },
    };
}

fn start_upload(av: AvatarUpload&, now: f64) {
    if av.uploading || !av.has_draft { return; }
    av.ticket += 1;
    av.error_code = 0;
    av.uploading = true;
    av.upload_started_at = now;
    av.progress = 0.0;
}

fn render(av: AvatarUpload&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(av.id_str);
    let photo_id = kui_ui::eid_child(base, "photo");
    let replace_id = kui_ui::eid_child(base, "replace");
    let remove_id = kui_ui::eid_child(base, "remove");
    let out_id = kui_ui::eid_child(base, "zoom-out");
    let in_id = kui_ui::eid_child(base, "zoom-in");
    let save_id = kui_ui::eid_child(base, "save");
    let cancel_id = kui_ui::eid_child(base, "cancel");

    // Advance simulated upload (5 steps * 145ms = 0.725s)
    if av.uploading {
        let elapsed = now - av.upload_started_at;
        av.progress = kui_ui::clamp01((elapsed / 0.725) as f32);
        if av.progress >= 1.0 {
            av.uploading = false;
            if av.fail_next {
                av.fail_next = false;
                av.error_code = 3;
            } else {
                av.current = av.draft;
                av.has_current = true;
                av.has_draft = false;
                av.saved_at = now;
                av.error_code = 0;
            }
        } else {
            ui.request_animation_frame();
        }
    }

    // Interactive handlers
    if !av.uploading {
        if !av.has_draft {
            if ui.was_clicked(photo_id) || ui.was_clicked(replace_id) {
                let next_p = if av.has_current { (av.current.preset_id + 1) % 3 } else { 0 };
                av.select_sample(next_p, 48000, true);
            }
            if ui.was_clicked(remove_id) && av.has_current {
                av.has_current = false;
                av.error_code = 0;
            }
        } else {
            if ui.was_clicked(out_id) { av.zoom_draft(-0.2); }
            if ui.was_clicked(in_id) { av.zoom_draft(0.2); }
            if ui.was_clicked(save_id) { av.start_upload(now); ui.request_animation_frame(); }
            if ui.was_clicked(cancel_id) {
                av.has_draft = false;
                av.error_code = 0;
            }
            // Drag pan when zoomed in
            if ui.is_pressed(photo_id) && ui.mouse_down_left {
                if !av.drag_active {
                    av.drag_active = true;
                    av.drag_origin_x = ui.mouse_pos.x;
                    av.drag_origin_y = ui.mouse_pos.y;
                    av.drag_crop_x = av.draft.crop.x;
                    av.drag_crop_y = av.draft.crop.y;
                } else {
                    let lim = (av.draft.crop.zoom - 1.0) * 0.5;
                    av.draft.crop.x = clamp(av.drag_crop_x + (ui.mouse_pos.x - av.drag_origin_x) / 160.0, -lim, lim);
                    av.draft.crop.y = clamp(av.drag_crop_y + (ui.mouse_pos.y - av.drag_origin_y) / 160.0, -lim, lim);
                }
            } else {
                av.drag_active = false;
            }
        }
    }

    let target_side: f32 = if av.has_draft && !av.uploading { 148.0 } else { 88.0 };
    av.size_slide.duration(target_side, 0.34, rm);
    let side_v, side_anim = av.size_slide.value(rm);
    if side_anim { ui.request_animation_frame(); }
    let side = clamp(side_v, 88.0, 148.0);

    let saved_age = if rm { 1.0 } else { (now - av.saved_at) as f32 };
    let show_saved_ring = saved_age >= 0.0 && saved_age < 0.48;
    if show_saved_ring { ui.request_animation_frame(); }

    var inner = kui_ui::div(ui)
        .size(side)
        .relative()
        .rounded_full()
        .overflow_hidden()
        .bg(p.hover)
        .flex_row()
        .items_center()
        .justify_center();

    if av.has_draft {
        inner = inner.child(render_studio_portrait(ui, av.draft.preset_id, side, av.draft.crop));
    } else if av.has_current {
        inner = inner.child(render_studio_portrait(ui, av.current.preset_id, side, av.current.crop));
    } else {
        inner = inner.child(kui_ui::text_el(ui, "JR").text_size(24.0).font_semibold().text_color(p.secondary));
    }

    if av.uploading {
        inner = inner.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .rounded_full()
                .bg(kgpui::black().opacity(0.36))
                .child(avatar_progress_ring(ui, side, av.progress, p.bright))
        );
    }

    var photo_wrap = kui_ui::div(ui)
        .id_u64(photo_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Change profile photo", "更换头像"))
        .tab_index(0)
        .relative()
        .flex_none()
        .rounded_full()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(inner);
    if show_saved_ring {
        let st = kui_ui::clamp01(saved_age / 0.48);
        photo_wrap = photo_wrap.child(
            kui_ui::div(ui)
                .absolute()
                .left(-side * 0.05 * st)
                .top(-side * 0.05 * st)
                .size(side * (1.0 + 0.10 * st))
                .rounded_full()
                .border_2()
                .border_color(p.success.opacity(1.0 - st))
        );
    }

    var details = kui_ui::div(ui)
        .flex_1()
        .min_w(180.0)
        .flex_col()
        .gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Profile photo", "个人头像")).text_size(14.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "PNG, JPG or WebP, up to 5 MB", "PNG、JPG 或 WebP，最大 5 MB"))
                .text_size(12.0)
                .text_color(p.faint)
        );

    if !av.has_draft {
        let rep_lbl = if av.has_current {
            kui::tr(ui, "Replace photo", "更换照片")
        } else {
            kui::tr(ui, "Choose photo", "选择照片")
        };
        var actions = kui_ui::div(ui)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(replace_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(12.0).rounded(r).bg(p.panel).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, rep_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        if av.has_current {
            actions = actions.child(
                kui_ui::div(ui)
                    .id_u64(remove_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(10.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Remove", "移除")).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
            );
        }
        details = details.child(actions);
    } else if av.uploading {
        let pct = (av.progress * 100.0) as i64;
        details = details.child(
            kui_ui::text_el(ui, str(kui::tr(ui, "Uploading", "上传中"), " ", pct, "%"))
                .text_size(12.5)
                .text_color(p.secondary)
        );
    } else {
        let save_lbl = if av.error_code == 0 { kui::tr(ui, "Save", "保存") } else { kui::tr(ui, "Retry", "重试") };
        let z_pct = (av.draft.crop.zoom * 100.0) as i64;
        details = details.child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(out_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Zoom out", "缩小")).tab_index(0)
                        .size(30.0).rounded(r).bg(p.stage).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::glyph_icon(ui, kui::Glyph.Minus, 14.0, p.ink))
                )
                .child(kui_ui::text_el(ui, str(z_pct, "%")).text_size(11.5).font_mono().text_color(p.secondary).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .id_u64(in_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Zoom in", "放大")).tab_index(0)
                        .size(30.0).rounded(r).bg(p.stage).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::glyph_icon(ui, kui::Glyph.Plus, 14.0, p.ink))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(save_id).role(kgpui::Role.Button).tab_index(0)
                        .h(30.0).px_pad(12.0).rounded(r).bg(p.bright).cursor_pointer()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, save_lbl).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(cancel_id).role(kgpui::Role.Button).tab_index(0)
                        .h(30.0).px_pad(10.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
                )
        );
    }

    var section = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(16.0)
                .child(photo_wrap)
                .child(details)
        );

    if av.error_code != 0 {
        let err_msg = if av.error_code == 1 {
            kui::tr(ui, "Image must be smaller than 5 MB", "图片不能超过 5 MB")
        } else if av.error_code == 2 {
            kui::tr(ui, "Choose a PNG, JPG or WebP image", "请选择 PNG、JPG 或 WebP 图片")
        } else {
            kui::tr(ui, "Connection lost", "连接中断")
        };
        section = section.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Alert, 14.0, p.danger))
                .child(kui_ui::text_el(ui, err_msg).text_size(12.0).text_color(p.danger))
        );
    }

    section
}

var g_av: AvatarUpload = AvatarUpload { id_str: "avatar-upload", .. };
var g_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        g_av = AvatarUpload {
            id_str: "avatar-upload",
            size_slide: kui_ui::slide_snappy(88.0),
            ..
        };
    }

    let p = kui::paint_get();
    let r = kui::surface_radius();

    // Sample photo & error trigger bar from upstream apps/story/src/family_story/forms.rs
    for i in 0..3 {
        let sid = kui_ui::eid_index(kui_ui::eid_hash("av-sample-photo"), i);
        if ui.was_clicked(sid) {
            g_av.select_sample(i, 48000, true);
        }
    }
    let big_id = kui_ui::eid_hash("av-12mb");
    let pdf_id = kui_ui::eid_hash("av-pdf");
    let fail_id = kui_ui::eid_hash("av-fail-next");
    if ui.was_clicked(big_id) { g_av.select_sample(0, 12000000, true); }
    if ui.was_clicked(pdf_id) { g_av.select_sample(0, 8, false); }
    if ui.was_clicked(fail_id) { g_av.fail_next = !g_av.fail_next; }

    let widget = g_av.render(ui);

    var sample_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);
    for i in 0..3 {
        let sid = kui_ui::eid_index(kui_ui::eid_hash("av-sample-photo"), i);
        let aria = str(kui::tr(ui, "Photo", "照片"), " ", i + 1);
        sample_bar = sample_bar.child(
            kui_ui::div(ui)
                .id_u64(sid)
                .role(kgpui::Role.Button)
                .aria_label(aria)
                .tab_index(0)
                .flex_none()
                .size(30.0)
                .rounded_full()
                .overflow_hidden()
                .border_1()
                .border_color(p.line)
                .cursor_pointer()
                .child(render_studio_portrait(ui, i, 30.0, AvatarCrop {}))
        );
    }
    sample_bar = sample_bar
        .child(
            kui_ui::div(ui)
                .id_u64(big_id).role(kgpui::Role.Button).tab_index(0)
                .h(30.0).px_pad(10.0).rounded(r).bg(p.stage).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "12 MB photo", "12 MB 照片")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(pdf_id).role(kgpui::Role.Button).tab_index(0)
                .h(30.0).px_pad(10.0).rounded(r).bg(p.stage).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "PDF file", "PDF 文件")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(fail_id).role(kgpui::Role.Button).tab_index(0)
                .h(30.0).px_pad(10.0).rounded(r)
                .bg(if g_av.fail_next { p.hover } else { p.stage })
                .border_1().border_color(if g_av.fail_next { p.faint } else { p.line })
                .hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Fail next upload", "下次上传失败")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        );

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(500.0)
        .p(16.0)
        .gap(10.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Profile", "个人资料")).text_size(18.0).font_semibold().text_color(p.ink))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Click or drop a photo on the avatar. Uploads are simulated.", "点击头像或拖入图片。此示例模拟上传。"))
                .text_size(12.5)
                .text_color(p.faint)
        )
        .child(widget)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Sample photos and failure cases", "样例照片和错误示例"))
                .text_size(12.0)
                .text_color(p.faint)
        )
        .child(sample_bar);

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(card)
}
