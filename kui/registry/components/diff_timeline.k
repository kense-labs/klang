// DiffTimeline — Pull-request edit-by-edit timeline with dual overlaid diff curves, per-file bars, and diff preview.
// Direct pure-K port of upstream KUI `registry/src/components/diff_timeline.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("diff-timeline").

namespace kui_diff_timeline;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let CHART_H: f32 = 152.0;
let SCALE_W: f32 = 38.0;
let FILE_ROW_H: f32 = 28.0;
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum DiffLineKind {
    Context,
    Add,
    Remove,
}

struct DiffSnippetLine {
    kind: DiffLineKind,
    code: u8[..96],
}

fn snippet_line(kind: DiffLineKind, code: const u8[:]) -> DiffSnippetLine {
    var b: u8[..96] = [];
    b.append(code);
    DiffSnippetLine { kind: kind, code: b }
}

struct DiffEdit {
    at_secs: i64,
    file: u8[..64],
    added: i64,
    removed: i64,
    note: u8[..96],
    note_zh: u8[..96],
    diff: DiffSnippetLine[..4],
}

struct DiffTimelineAgent {
    id: u8[..24],
    name: u8[..48],
}

enum DiffTimelineEvent {
    InspectEdit,
    ReplayStarted,
}

struct AggregatedFileRow {
    file: u8[..64],
    added: i64,
    removed: i64,
    edit_indices: i64[..4],
}

struct DiffTimeline {
    agent: DiffTimelineAgent,
    context: u8[..32],
    duration_secs: i64,
    base_elapsed_secs: f32,
    live: bool,
    replay_from_zero: bool,
    replay_started_at: f64,
    inspected_edit: i64,
    max_rows: i64,
}

fn diff_edit_make(
    at_secs: i64,
    file: const u8[:],
    added: i64,
    removed: i64,
    note: const u8[:],
    note_zh: const u8[:],
    d0: DiffSnippetLine,
    d1: DiffSnippetLine,
    d2: DiffSnippetLine,
) -> DiffEdit {
    var fp: u8[..64] = [];
    fp.append(file);
    var nt: u8[..96] = [];
    nt.append(note);
    var nz: u8[..96] = [];
    nz.append(note_zh);
    var dl: DiffSnippetLine[..4] = [];
    dl.push(d0);
    dl.push(d1);
    dl.push(d2);
    DiffEdit {
        at_secs: at_secs,
        file: fp,
        added: added,
        removed: removed,
        note: nt,
        note_zh: nz,
        diff: dl,
    }
}

fn default_pr_edits() -> DiffEdit[..8] {
    var out: DiffEdit[..8] = [];
    out.push(diff_edit_make(
        18,
        "components/hero-banner.tsx",
        52,
        8,
        "Replace static callout with annual savings pill",
        "将静态提示替换为年付折扣胶囊",
        snippet_line(DiffLineKind.Remove, "  <span className=\"badge\">New</span>"),
        snippet_line(DiffLineKind.Add, "  <BillingBadge savePct={20} annual={annual} />"),
        snippet_line(DiffLineKind.Context, "  <h1 className=\"hero-title\">{heading}</h1>"),
    ));
    out.push(diff_edit_make(
        46,
        "lib/billing/tiers.ts",
        64,
        18,
        "Normalize monthly & annual Stripe price IDs",
        "统一月付与年付 Stripe 价格标识结构",
        snippet_line(DiffLineKind.Remove, "export const PRO_PRICE = \"price_monthly\";"),
        snippet_line(DiffLineKind.Add, "export const TIER_PRICES: Record<PlanId, CycleMap> = {"),
        snippet_line(DiffLineKind.Add, "  pro: { monthly: 29, annual: 24 },"),
    ));
    out.push(diff_edit_make(
        78,
        "components/pricing-table.tsx",
        88,
        24,
        "Build 3-column comparison grid with seat slider",
        "构建三列套餐对比矩阵与席位滑杆",
        snippet_line(DiffLineKind.Context, "export function PricingTable({ cycle }: Props) {"),
        snippet_line(DiffLineKind.Remove, "  return <LegacyPlanList plans={PLANS} />;"),
        snippet_line(DiffLineKind.Add, "  return <TierGrid plans={PLANS} seats={seats} />;"),
    ));
    out.push(diff_edit_make(
        112,
        "styles/pricing.css",
        46,
        31,
        "Drop legacy float rules for CSS subgrid",
        "移除旧版浮动布局并迁移至 CSS subgrid",
        snippet_line(DiffLineKind.Remove, ".plan-col { float: left; width: 33.3%; }"),
        snippet_line(DiffLineKind.Add, ".tier-grid { display: grid; gap: 16px; }"),
        snippet_line(DiffLineKind.Add, ".tier-card { grid-row: span 4; subgrid: rows; }"),
    ));
    out.push(diff_edit_make(
        142,
        "public/icons/enterprise-shield.svg",
        24,
        0,
        "Add crisp 16x16 SOC2 shield vector",
        "新增 16x16 SOC2 安全盾牌矢量图标",
        snippet_line(DiffLineKind.Add, "<svg viewBox=\"0 0 16 16\" fill=\"none\">"),
        snippet_line(DiffLineKind.Add, "  <path d=\"M8 1.5L13.5 4v4.2c0 3.4-2.4 5.6-5.5 6.3\" />"),
        snippet_line(DiffLineKind.Add, "</svg>"),
    ));
    out.push(diff_edit_make(
        168,
        "components/pricing-table.tsx",
        56,
        19,
        "Wire keyboard roving focus across billing toggle",
        "为计费周期切换接入键盘方向键焦点漫游",
        snippet_line(DiffLineKind.Remove, "  const onToggle = () => setAnnual(!annual);"),
        snippet_line(DiffLineKind.Add, "  const onKey = useRovingCycle(annual, setAnnual);"),
        snippet_line(DiffLineKind.Add, "  <BillingToggle onKeyDown={onKey} value={annual} />"),
    ));
    out.push(diff_edit_make(
        196,
        "tests/pricing-table.spec.ts",
        54,
        12,
        "Cover proration math and annual toggle snapshots",
        "补充按比例计费与年付切换快照测试",
        snippet_line(DiffLineKind.Context, "test(\"annual toggle updates seat total\", () => {"),
        snippet_line(DiffLineKind.Add, "  expect(calcAnnualTotal(5, \"pro\")).toBe(1440);"),
        snippet_line(DiffLineKind.Add, "});"),
    ));
    out
}

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn ends_with_ci(s: const u8[:], suf: const u8[:]) -> bool {
    if s.len < suf.len { return false; }
    let off = s.len - suf.len;
    for i in 0..suf.len {
        var c = s[off + i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        var sc = suf[i];
        if sc >= 'A' && sc <= 'Z' { sc = sc + 32; }
        if c != sc { return false; }
    }
    true
}

fn split_dir_part(path: const u8[:]) -> u8[..64] {
    var slash: i64 = -1;
    for i in 0..path.len {
        if path[i] == '/' { slash = i; }
    }
    var out: u8[..64] = [];
    if slash >= 0 {
        for i in 0..(slash + 1) {
            out.push(path[i]);
        }
    }
    out
}

fn split_base_part(path: const u8[:]) -> u8[..64] {
    var slash: i64 = -1;
    for i in 0..path.len {
        if path[i] == '/' { slash = i; }
    }
    var out: u8[..64] = [];
    let start = slash + 1;
    for i in start..path.len {
        out.push(path[i]);
    }
    out
}

fn format_mm_ss(secs: i64) -> u8[..16] {
    let clamped = if secs < 0 { 0 } else { secs };
    let mins = clamped / 60;
    let rem = clamped % 60;
    var out: u8[..16] = [];
    if rem < 10 {
        format(out, mins, ":0", rem);
    } else {
        format(out, mins, ":", rem);
    }
    out
}

fn compute_y_scale_max(edits: const DiffEdit[:]) -> i64 {
    var total_add: i64 = 0;
    var total_del: i64 = 0;
    for i in 0..edits.len {
        total_add += edits[i].added;
        total_del += edits[i].removed;
    }
    var peak = if total_add > total_del { total_add } else { total_del };
    if peak < 20 { peak = 20; }
    if peak <= 50 { return 50; }
    if peak <= 100 { return 100; }
    if peak <= 200 { return 200; }
    if peak <= 400 { return 400; }
    ((peak + 199) / 200) * 200
}

fn aggregate_visible_files(edits: const DiffEdit[:], elapsed_secs: f32) -> AggregatedFileRow[..8] {
    var rows: AggregatedFileRow[..8] = [];
    for i in 0..edits.len {
        let ed = edits[i];
        if ed.at_secs > elapsed_secs + 0.001 { continue; }
        var found: i64 = -1;
        for r in 0..rows.len {
            if str_eq(rows[r].file, ed.file) {
                found = r;
                break;
            }
        }
        if found >= 0 {
            rows[found].added += ed.added;
            rows[found].removed += ed.removed;
            rows[found].edit_indices.push(i);
        } else {
            var eidx: i64[..4] = [];
            eidx.push(i);
            rows.push(AggregatedFileRow {
                file: ed.file,
                added: ed.added,
                removed: ed.removed,
                edit_indices: eidx,
            });
        }
    }
    rows
}

fn file_icon_kind(path: const u8[:]) -> kui::ProIcon {
    if ends_with_ci(path, ".svg") || ends_with_ci(path, ".png") || ends_with_ci(path, ".webp") {
        return kui::ProIcon.Sparkles;
    }
    if ends_with_ci(path, ".json") || ends_with_ci(path, ".sql") || ends_with_ci(path, ".csv") {
        return kui::ProIcon.Database;
    }
    if path.len > 0 && path[path.len - 1] == '/' {
        return kui::ProIcon.Folder;
    }
    kui::ProIcon.Code
}

fn file_icon_color(path: const u8[:], p: kui::ProPalette) -> kgpui::Hsla {
    if ends_with_ci(path, ".svg") || ends_with_ci(path, ".png") || ends_with_ci(path, ".webp") {
        return p.pink;
    }
    if ends_with_ci(path, ".json") || ends_with_ci(path, ".sql") || ends_with_ci(path, ".csv") {
        return p.green;
    }
    if path.len > 0 && path[path.len - 1] == '/' {
        return p.amber;
    }
    p.blue
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving {
        ui.request_animation_frame();
    }
    v
}

struct SeriesPt {
    t: f32,
    v: f32,
}

fn paint_tip_dot(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    cx: f32,
    cy: f32,
    radius: f32,
    fill_c: kgpui::Hsla,
    ring_c: kgpui::Hsla,
    ring_w: f32,
) {
    if radius <= 0.3 { return; }
    pb.reset();
    pb.add_circle(cx, cy, radius, 16);
    pb.fill_into(dl, fill_c);
    if ring_w > 0.1 {
        pb.reset();
        pb.add_circle(cx, cy, radius, 16);
        pb.stroke_into(dl, ring_w, ring_c, true);
    }
}

fn build_chart_canvas(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    edits: const DiffEdit[:],
    elapsed_s: f32,
    dur_f: f32,
    y_max_f: f32,
    is_live_now: bool,
    hovered_file: const u8[:],
    inspected_edit: i64,
    scrub_x_frac: f32,
    scrub_alpha: f32,
    glow_phase: f32,
    card_bg: kgpui::Hsla,
    rm: bool,
) -> kui_ui::El {
    let cw: f32 = 508.0;
    let ch: f32 = CHART_H;

    var add_pts: SeriesPt[..24] = [];
    var del_pts: SeriesPt[..24] = [];
    var net_pts: SeriesPt[..24] = [];
    add_pts.push(SeriesPt { t: 0.0, v: 0.0 });
    del_pts.push(SeriesPt { t: 0.0, v: 0.0 });
    net_pts.push(SeriesPt { t: 0.0, v: 0.0 });

    var cum_add: f32 = 0.0;
    var cum_del: f32 = 0.0;
    for i in 0..edits.len {
        let t: f32 = edits[i].at_secs;
        if t > elapsed_s + 0.001 { break; }
        let last_t = add_pts[add_pts.len - 1].t;
        let pre_t = max(last_t, t - 6.0);
        if pre_t > last_t + 0.5 {
            add_pts.push(SeriesPt { t: pre_t, v: cum_add });
            del_pts.push(SeriesPt { t: pre_t, v: cum_del });
            net_pts.push(SeriesPt { t: pre_t, v: max(0.0, cum_add - cum_del) });
        }
        cum_add += edits[i].added;
        cum_del += edits[i].removed;
        add_pts.push(SeriesPt { t: t, v: cum_add });
        del_pts.push(SeriesPt { t: t, v: cum_del });
        net_pts.push(SeriesPt { t: t, v: max(0.0, cum_add - cum_del) });
    }
    let last_t_end = add_pts[add_pts.len - 1].t;
    if elapsed_s > last_t_end + 0.2 {
        add_pts.push(SeriesPt { t: elapsed_s, v: cum_add });
        del_pts.push(SeriesPt { t: elapsed_s, v: cum_del });
        net_pts.push(SeriesPt { t: elapsed_s, v: max(0.0, cum_add - cum_del) });
    }

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let pad_top: f32 = 6.0;
    let plot_h: f32 = ch - pad_top - 4.0;

    // 1. Horizontal dashed gridlines (0..4) + solid baseline
    for g in 0..4 {
        let gy = pad_top + (g / 4.0) * plot_h;
        var dx: f32 = 0.0;
        while dx < cw {
            let x1 = min(cw, dx + 2.4);
            pb.reset();
            pb.move_to(kui_ui::point(dx, gy));
            pb.line_to(kui_ui::point(x1, gy));
            pb.stroke_into(dl, 1.0, p.line, false);
            dx += 6.0;
        }
    }
    let base_y = pad_top + plot_h;
    pb.reset();
    pb.move_to(kui_ui::point(0.0, base_y));
    pb.line_to(kui_ui::point(cw, base_y));
    pb.stroke_into(dl, 1.0, p.line_strong, false);

    // 2. Vertical dashed "now" cursor while live
    let now_frac = min(1.0, max(0.0, elapsed_s / dur_f));
    if is_live_now && now_frac > 0.01 && now_frac < 0.995 {
        let nx = now_frac * cw;
        var dy: f32 = pad_top;
        while dy < base_y {
            let y1 = min(base_y, dy + 2.2);
            pb.reset();
            pb.move_to(kui_ui::point(nx, dy));
            pb.line_to(kui_ui::point(nx, y1));
            pb.stroke_into(dl, 1.0, p.line_strong, false);
            dy += 5.0;
        }
    }

    // 3. Removed area + stroke
    let del_fill_a: f32 = if p.dark { 0.14 } else { 0.11 };
    if del_pts.len >= 2 {
        pb.reset();
        let x0 = min(1.0, max(0.0, del_pts[0].t / dur_f)) * cw;
        let y0 = pad_top + (1.0 - min(1.0, max(0.0, del_pts[0].v / y_max_f))) * plot_h;
        pb.move_to(kui_ui::point(x0, base_y));
        pb.line_to(kui_ui::point(x0, y0));
        for i in 1..del_pts.len {
            let px = min(1.0, max(0.0, del_pts[i].t / dur_f)) * cw;
            let py = pad_top + (1.0 - min(1.0, max(0.0, del_pts[i].v / y_max_f))) * plot_h;
            pb.line_to(kui_ui::point(px, py));
        }
        let xl = min(1.0, max(0.0, del_pts[del_pts.len - 1].t / dur_f)) * cw;
        pb.line_to(kui_ui::point(xl, base_y));
        pb.close();
        pb.fill_into(dl, p.red.opacity(del_fill_a));

        pb.reset();
        for i in 0..del_pts.len {
            let px = min(1.0, max(0.0, del_pts[i].t / dur_f)) * cw;
            let py = pad_top + (1.0 - min(1.0, max(0.0, del_pts[i].v / y_max_f))) * plot_h;
            if i == 0 { pb.move_to(kui_ui::point(px, py)); } else { pb.line_to(kui_ui::point(px, py)); }
        }
        pb.stroke_into(dl, 1.75, p.red, false);
    }

    // 4. Added area + stroke
    let add_fill_a: f32 = if p.dark { 0.17 } else { 0.14 };
    if add_pts.len >= 2 {
        pb.reset();
        let x0 = min(1.0, max(0.0, add_pts[0].t / dur_f)) * cw;
        let y0 = pad_top + (1.0 - min(1.0, max(0.0, add_pts[0].v / y_max_f))) * plot_h;
        pb.move_to(kui_ui::point(x0, base_y));
        pb.line_to(kui_ui::point(x0, y0));
        for i in 1..add_pts.len {
            let px = min(1.0, max(0.0, add_pts[i].t / dur_f)) * cw;
            let py = pad_top + (1.0 - min(1.0, max(0.0, add_pts[i].v / y_max_f))) * plot_h;
            pb.line_to(kui_ui::point(px, py));
        }
        let xl = min(1.0, max(0.0, add_pts[add_pts.len - 1].t / dur_f)) * cw;
        pb.line_to(kui_ui::point(xl, base_y));
        pb.close();
        pb.fill_into(dl, p.green.opacity(add_fill_a));

        pb.reset();
        for i in 0..add_pts.len {
            let px = min(1.0, max(0.0, add_pts[i].t / dur_f)) * cw;
            let py = pad_top + (1.0 - min(1.0, max(0.0, add_pts[i].v / y_max_f))) * plot_h;
            if i == 0 { pb.move_to(kui_ui::point(px, py)); } else { pb.line_to(kui_ui::point(px, py)); }
        }
        pb.stroke_into(dl, 1.75, p.green, false);
    }

    // 5. Dashed Net delta curve
    if net_pts.len >= 2 {
        for i in 0..(net_pts.len - 1) {
            let x0 = min(1.0, max(0.0, net_pts[i].t / dur_f)) * cw;
            let y0 = pad_top + (1.0 - min(1.0, max(0.0, net_pts[i].v / y_max_f))) * plot_h;
            let x1 = min(1.0, max(0.0, net_pts[i + 1].t / dur_f)) * cw;
            let y1 = pad_top + (1.0 - min(1.0, max(0.0, net_pts[i + 1].v / y_max_f))) * plot_h;
            let seg_dx = x1 - x0;
            let seg_dy = y1 - y0;
            let seg_len = sqrt(seg_dx * seg_dx + seg_dy * seg_dy);
            let steps: i64 = max(1, (seg_len / 6.0) as i64);
            let steps_f: f32 = steps;
            for k in 0..steps {
                let u0 = k / steps_f;
                let u1 = min(1.0, (k + 0.52) / steps_f);
                pb.reset();
                pb.move_to(kui_ui::point(x0 + seg_dx * u0, y0 + seg_dy * u0));
                pb.line_to(kui_ui::point(x0 + seg_dx * u1, y0 + seg_dy * u1));
                pb.stroke_into(dl, 1.15, p.faint, false);
            }
        }
    }

    // 6. Vertical inspection hairline & baseline dot when an edit is inspected
    if scrub_alpha > 0.01 {
        let gx = min(1.0, max(0.0, scrub_x_frac)) * cw;
        pb.reset();
        pb.move_to(kui_ui::point(gx, pad_top));
        pb.line_to(kui_ui::point(gx, base_y));
        pb.stroke_into(dl, 1.2, p.line_strong.opacity(scrub_alpha), false);
        if inspected_edit >= 0 && inspected_edit < edits.len {
            let ex = min(1.0, max(0.0, edits[inspected_edit].at_secs / dur_f)) * cw;
            paint_tip_dot(dl, pb, ex, base_y, 3.4, p.ink.opacity(scrub_alpha), card_bg.opacity(scrub_alpha), 1.5);
        }
    }

    // 7. Baseline edit pins for hovered file
    if hovered_file.len > 0 {
        for i in 0..edits.len {
            let ed = edits[i];
            if ed.at_secs <= elapsed_s + 0.001 && str_eq(ed.file, hovered_file) {
                let px = min(1.0, max(0.0, ed.at_secs / dur_f)) * cw;
                let pin_c = if ed.added >= ed.removed { p.green } else { p.red };
                paint_tip_dot(dl, pb, px, base_y, 3.0, pin_c, card_bg, 1.6);
            }
        }
    }

    // 8. End dots + breathing live glow rings
    let net_last = net_pts[net_pts.len - 1];
    let nlx = min(1.0, max(0.0, net_last.t / dur_f)) * cw;
    let nly = pad_top + (1.0 - min(1.0, max(0.0, net_last.v / y_max_f))) * plot_h;
    paint_tip_dot(dl, pb, nlx, nly, 2.5, p.faint, card_bg, 1.4);

    let del_last = del_pts[del_pts.len - 1];
    let dlx = min(1.0, max(0.0, del_last.t / dur_f)) * cw;
    let dly = pad_top + (1.0 - min(1.0, max(0.0, del_last.v / y_max_f))) * plot_h;
    if is_live_now && !rm {
        var gp = glow_phase + 0.25;
        if gp >= 1.0 { gp -= 1.0; }
        let gr = 3.0 + 6.5 * kui::pro_ease(gp);
        paint_tip_dot(dl, pb, dlx, dly, gr, p.red.opacity((1.0 - gp) * 0.30), kgpui::transparent_black(), 0.0);
    }
    paint_tip_dot(dl, pb, dlx, dly, 3.2, p.red, card_bg, 1.6);

    let add_last = add_pts[add_pts.len - 1];
    let alx = min(1.0, max(0.0, add_last.t / dur_f)) * cw;
    let aly = pad_top + (1.0 - min(1.0, max(0.0, add_last.v / y_max_f))) * plot_h;
    if is_live_now && !rm {
        let gr = 3.0 + 6.5 * kui::pro_ease(glow_phase);
        paint_tip_dot(dl, pb, alx, aly, gr, p.green.opacity((1.0 - glow_phase) * 0.32), kgpui::transparent_black(), 0.0);
    }
    paint_tip_dot(dl, pb, alx, aly, 3.2, p.green, card_bg, 1.6);

    kui_ui::canvas_el(ui, cw, ch, dl.vertices)
}

fn render_diff_preview_card(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    ed: DiffEdit,
    edit_idx: i64,
    vis_count: i64,
    eid_prev: u64,
    eid_next: u64,
    eid_close: u64,
) -> kui_ui::El {
    let pop_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xfafafa) };
    let dir_p = split_dir_part(ed.file);
    let base_p = split_base_part(ed.file);
    let ts_str = format_mm_ss(ed.at_secs);
    let note_txt: const u8[:] = if ui.chinese { ed.note_zh } else { ed.note };

    var add_str: u8[..16] = [];
    format(add_str, "+", ed.added);
    var del_str: u8[..16] = [];
    format(del_str, "−", ed.removed);
    var step_lbl: u8[..24] = [];
    format(step_lbl, edit_idx + 1, " / ", vis_count);

    var diff_box = kui_ui::div(ui)
        .w_full()
        .mt(6.0)
        .rounded(6.0)
        .bg(p.hover)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col();

    for i in 0..ed.diff.len {
        let dl = ed.diff[i];
        let row_bg = match dl.kind {
            Add => p.green_soft,
            Remove => p.red_soft,
            Context => kgpui::transparent_black(),
        };
        let sign: const u8[:] = match dl.kind {
            Add => "+",
            Remove => "−",
            Context => " ",
        };
        let sign_c = match dl.kind {
            Add => p.green_ink,
            Remove => p.red_ink,
            Context => p.faint,
        };
        let code_c = match dl.kind {
            Context => p.muted,
            _ => p.ink,
        };
        diff_box = diff_box.child(
            kui_ui::div(ui)
                .w_full()
                .pr(8.0)
                .py_pad(2.0)
                .bg(row_bg)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui).w(18.0).flex_none().flex_row().justify_center()
                        .child(kui_ui::text_el(ui, sign).font_mono().text_size(10.5).text_color(sign_c))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden()
                        .child(kui_ui::text_el(ui, dl.code).font_mono().text_size(10.5).text_color(code_c).truncate())
                )
        );
    }

    let prev_btn = kui_ui::div(ui)
        .id_u64(eid_prev)
        .cursor_pointer()
        .h(20.0).px_pad(5.0).rounded(5.0)
        .bg(if ui.is_hovered(eid_prev) { p.hover } else { kgpui::transparent_black() })
        .flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 11.0, p.muted));

    let next_btn = kui_ui::div(ui)
        .id_u64(eid_next)
        .cursor_pointer()
        .h(20.0).px_pad(5.0).rounded(5.0)
        .bg(if ui.is_hovered(eid_next) { p.hover } else { kgpui::transparent_black() })
        .flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 11.0, p.muted));

    let close_btn = kui_ui::div(ui)
        .id_u64(eid_close)
        .cursor_pointer()
        .h(20.0).w(20.0).rounded(5.0)
        .bg(if ui.is_hovered(eid_close) { p.hover } else { kgpui::transparent_black() })
        .flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted));

    kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pb(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(9.0)
                .rounded(9.0)
                .bg(pop_bg)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden().flex_row().items_center()
                                .child(kui_ui::text_el(ui, dir_p).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, base_p).text_size(12.0).font_medium().text_color(p.ink).truncate())
                        )
                        .child(kui_ui::text_el(ui, ts_str).text_size(11.0).font_mono().text_color(p.muted).whitespace_nowrap().flex_none())
                        .child(
                            kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0)
                                .child(prev_btn)
                                .child(kui_ui::text_el(ui, step_lbl).text_size(10.5).font_mono().text_color(p.muted).whitespace_nowrap())
                                .child(next_btn)
                                .child(close_btn)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .mt(6.0)
                        .pt(6.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .child(
                            kui_ui::div(ui).pl(7.0).border_l_1().border_color(p.green).flex_none().flex_row().items_center().gap(5.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Added", "新增")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, add_str).text_size(11.5).font_medium().font_mono().text_color(p.green_ink).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).pl(7.0).border_l_1().border_color(p.red).flex_none().flex_row().items_center().gap(5.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Removed", "删除")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, del_str).text_size(11.5).font_medium().font_mono().text_color(p.red_ink).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden()
                                .child(kui_ui::text_el(ui, note_txt).text_size(11.5).text_color(p.muted).truncate())
                        )
                )
                .child(diff_box)
        )
}

fn render_diff_timeline(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_state = kui_ui::eid_child(base, "dt-st");
    let eid_replay = kui_ui::eid_child(base, "dt-replay");
    let eid_prev = kui_ui::eid_child(base, "dt-prev");
    let eid_next = kui_ui::eid_child(base, "dt-next");
    let eid_close = kui_ui::eid_child(base, "dt-close");
    let eid_file_base = kui_ui::eid_child(base, "dt-frow");
    let eid_piece_base = kui_ui::eid_child(base, "dt-epiece");
    let eid_scrub_x = kui_ui::eid_child(base, "dt-scrub-x");
    let eid_scrub_a = kui_ui::eid_child(base, "dt-scrub-a");

    let edits = default_pr_edits();
    let duration_secs: i64 = 240;
    let dur_f: f32 = 240.0;
    let now_t = kui_ui::now_secs();

    // Load retained state: int_val = inspected_edit (-1 = None), bool_val = replay_from_zero, clock.start_secs = started_at, float_val2 = base_elapsed_secs
    var inspected_edit: i64 = -1;
    var replay_from_zero = false;
    var started_at: f64 = now_t;
    var base_elapsed_secs: f32 = 204.0;
    {
        let st .= ui.state_of(eid_state);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
            st.bool_val = false;
            st.clock.start_secs = now_t;
            st.float_val2 = 204.0;
        }
        inspected_edit = st.int_val;
        replay_from_zero = st.bool_val;
        started_at = st.clock.start_secs;
        base_elapsed_secs = st.float_val2;
    }

    // Handle interactions
    if ui.was_clicked(eid_replay) {
        replay_from_zero = true;
        started_at = now_t;
        base_elapsed_secs = 0.0;
        inspected_edit = -1;
        ui.request_animation_frame();
    }

    // Compute current elapsed seconds
    let dt_s: f32 = max(0.0, (now_t - started_at) as f32);
    var elapsed_s: f32 = base_elapsed_secs;
    if replay_from_zero && !rm {
        elapsed_s = min(dur_f, dt_s * 36.0);
        if elapsed_s >= dur_f - 0.05 {
            replay_from_zero = false;
            base_elapsed_secs = dur_f;
            elapsed_s = dur_f;
        }
    } else if !rm {
        elapsed_s = min(dur_f, base_elapsed_secs + dt_s * 1.5);
    } else {
        elapsed_s = min(dur_f, base_elapsed_secs);
    }

    // Determine visible edits
    var vis_count: i64 = 0;
    var latest_edit_idx: i64 = -1;
    for i in 0..edits.len {
        if edits[i].at_secs <= elapsed_s + 0.001 {
            vis_count += 1;
            latest_edit_idx = i;
        }
    }

    if ui.was_clicked(eid_close) {
        inspected_edit = -1;
    }
    if ui.was_clicked(eid_prev) && vis_count > 0 {
        if inspected_edit <= 0 { inspected_edit = vis_count - 1; } else { inspected_edit -= 1; }
    }
    if ui.was_clicked(eid_next) && vis_count > 0 {
        if inspected_edit < 0 || inspected_edit + 1 >= vis_count { inspected_edit = 0; } else { inspected_edit += 1; }
    }

    let file_rows = aggregate_visible_files(edits, elapsed_s);

    // File row clicks (non-nested: clicking file label inspects last edit of that file; clicking edit piece inspects that edit)
    for fi in 0..file_rows.len {
        let fr_eid = kui_ui::eid_index(eid_file_base, fi);
        if ui.was_clicked(fr_eid) && file_rows[fi].edit_indices.len > 0 {
            let last_ei = file_rows[fi].edit_indices[file_rows[fi].edit_indices.len - 1];
            inspected_edit = if inspected_edit == last_ei { -1 } else { last_ei };
        }
    }
    for ei in 0..edits.len {
        let ep_eid = kui_ui::eid_index(eid_piece_base, ei);
        if ui.was_clicked(ep_eid) {
            inspected_edit = if inspected_edit == ei { -1 } else { ei };
        }
    }

    if inspected_edit >= vis_count {
        inspected_edit = -1;
    }

    // Persist retained state
    {
        let st .= ui.state_of(eid_state);
        st.int_val = inspected_edit;
        st.bool_val = replay_from_zero;
        st.clock.start_secs = started_at;
        st.float_val2 = base_elapsed_secs;
    }

    // Request animation frame whenever live or replaying (prevents frozen_time!)
    let is_live_now = elapsed_s < dur_f - 0.05;
    if !rm {
        ui.request_animation_frame();
    }

    var total_added: i64 = 0;
    var total_removed: i64 = 0;
    for fi in 0..file_rows.len {
        total_added += file_rows[fi].added;
        total_removed += file_rows[fi].removed;
    }
    let net_delta = total_added - total_removed;

    // Rolling animated counters
    let anim_add = (spring_val(ui, kui_ui::eid_child(base, "tot-add"), total_added, 0.30, rm) + 0.5) as i64;
    let anim_del = (spring_val(ui, kui_ui::eid_child(base, "tot-del"), total_removed, 0.30, rm) + 0.5) as i64;

    var add_pill_txt: u8[..16] = [];
    format(add_pill_txt, "+", anim_add);
    var del_pill_txt: u8[..16] = [];
    format(del_pill_txt, "−", anim_del);

    var across_txt: u8[..32] = [];
    if ui.chinese {
        format(across_txt, "涉及 ", file_rows.len, " 个文件");
    } else if file_rows.len == 1 {
        across_txt.append("across 1 file");
    } else {
        format(across_txt, "across ", file_rows.len, " files");
    }

    // Determine hovered file for synchronized chart baseline pins
    var hovered_file: u8[..64] = [];
    for fi in 0..file_rows.len {
        if ui.is_hovered(kui_ui::eid_index(eid_file_base, fi)) {
            hovered_file = file_rows[fi].file;
            break;
        }
    }

    // Status subtitle line
    var status_el = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if latest_edit_idx >= 0 {
        let lfp = edits[latest_edit_idx].file;
        let ldir = split_dir_part(lfp);
        let lbase = split_base_part(lfp);
        if is_live_now {
            status_el = status_el
                .child(kui_ui::text_el(ui, kui::tr(ui, "Editing", "正在编辑")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden().flex_row().items_center()
                        .child(kui_ui::text_el(ui, ldir).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, lbase).text_size(12.0).text_color(p.ink).truncate())
                );
        } else {
            let done_ts = format_mm_ss(edits[latest_edit_idx].at_secs);
            var done_txt: u8[..48] = [];
            format(done_txt, kui::tr(ui, "Completed at", "完成于"), " ", done_ts);
            status_el = status_el
                .child(kui::pro_svg(ui, SVG_CHECK, 12.5, 16.0, p.green))
                .child(kui_ui::text_el(ui, done_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap());
        }
    } else {
        status_el = status_el.child(
            kui_ui::text_el(ui, kui::tr(ui, "Waiting for the first edit…", "等待首次代码修改…"))
                .text_size(12.0).text_color(p.muted).whitespace_nowrap()
        );
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.075) };

    // 1. Header
    let header = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .px_pad(16.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui::pro_agent_avatar(ui, "claude", 24.0))
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Frontend agent", "前端智能体")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "· PR #214").text_size(12.5).text_color(p.muted).whitespace_nowrap())
                )
                .child(status_el)
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(p.green_soft).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, add_pill_txt).text_size(12.0).font_medium().font_mono().text_color(p.green_ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(p.red_soft).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, del_pill_txt).text_size(12.0).font_medium().font_mono().text_color(p.red_ink).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, across_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );

    // 2. Dual cumulative chart + axes
    let y_max = compute_y_scale_max(edits);
    let y_max_f: f32 = y_max;

    var y_scale_col = kui_ui::div(ui)
        .w(SCALE_W)
        .h(CHART_H)
        .pr(8.0)
        .flex_none()
        .flex_col()
        .justify_between()
        .items_end();
    for step in 0..5 {
        let val = (y_max * (4 - step)) / 4;
        var vb: u8[..12] = [];
        format(vb, val);
        y_scale_col = y_scale_col.child(
            kui_ui::text_el(ui, vb).text_size(10.5).font_mono().text_color(p.faint).whitespace_nowrap()
        );
    }

    let scrub_target_x: f32 = if inspected_edit >= 0 && inspected_edit < edits.len {
        min(1.0, max(0.0, edits[inspected_edit].at_secs / dur_f))
    } else {
        min(1.0, max(0.0, elapsed_s / dur_f))
    };
    let scrub_x = spring_val(ui, eid_scrub_x, scrub_target_x, 0.22, rm);
    let scrub_a = spring_val(ui, eid_scrub_a, if inspected_edit >= 0 { 1.0 } else { 0.0 }, 0.18, rm);
    let glow_raw = (now_t / 1.6) as f32;
    let glow_phase = glow_raw - floor(glow_raw);

    let chart_canvas = build_chart_canvas(
        ui, p, edits, elapsed_s, dur_f, y_max_f, is_live_now,
        hovered_file, inspected_edit, scrub_x, scrub_a, glow_phase, card_bg, rm,
    );

    var x_axis = kui_ui::div(ui)
        .w_full()
        .h(20.0)
        .mt(2.0)
        .flex_row()
        .items_center()
        .justify_between();
    for step in 0..5 {
        let secs = (duration_secs * step) / 4;
        let t_lbl = format_mm_ss(secs);
        x_axis = x_axis.child(
            kui_ui::text_el(ui, t_lbl).text_size(10.5).font_mono().text_color(p.faint).whitespace_nowrap()
        );
    }

    let chart_body = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .px_pad(16.0)
        .pb(4.0)
        .flex_row()
        .items_start()
        .child(y_scale_col)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                .child(chart_canvas)
                .child(x_axis)
        );

    // 3. Per-file segmented diff bars (sibling clickables: left file button + per-edit piece buttons)
    var max_file_churn: i64 = 1;
    let full_rows = aggregate_visible_files(edits, dur_f);
    for fi in 0..full_rows.len {
        let c = full_rows[fi].added + full_rows[fi].removed;
        if c > max_file_churn { max_file_churn = c; }
    }
    let max_churn_f: f32 = max_file_churn;

    var active_file: u8[..64] = [];
    if inspected_edit >= 0 && inspected_edit < edits.len {
        active_file = edits[inspected_edit].file;
    } else if hovered_file.len > 0 {
        active_file = hovered_file;
    } else if is_live_now && latest_edit_idx >= 0 {
        active_file = edits[latest_edit_idx].file;
    }

    var files_list = kui_ui::div(ui)
        .w_full()
        .px_pad(10.0)
        .py_pad(4.0)
        .max_h(182.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(1.0);

    for fi in 0..file_rows.len {
        let frow = file_rows[fi];
        let fr_eid = kui_ui::eid_index(eid_file_base, fi);
        let dir_s = split_dir_part(frow.file);
        let base_s = split_base_part(frow.file);
        let is_on = active_file.len > 0 && str_eq(active_file, frow.file);
        let row_bg = if is_on { p.hover } else { kgpui::transparent_black() };

        let churn = max(1, frow.added + frow.removed);
        let target_ratio: f32 = min(1.0, max(0.08, churn / max_churn_f));
        let bar_ratio = spring_val(ui, kui_ui::eid_child(fr_eid, "bar"), target_ratio, 0.36, rm);
        let bar_total_w: f32 = max(14.0, bar_ratio * 210.0);

        var seg_bar = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(3.0);
        let piece_count_f: f32 = max(1, frow.edit_indices.len);
        let piece_w: f32 = max(8.0, (bar_total_w - (frow.edit_indices.len - 1) * 3.0) / piece_count_f);
        for pi in 0..frow.edit_indices.len {
            let e_idx = frow.edit_indices[pi];
            let ed = edits[e_idx];
            let ed_tot: f32 = max(1, ed.added + ed.removed);
            let add_w = piece_w * (ed.added / ed_tot);
            let del_w = piece_w * (ed.removed / ed_tot);
            let ep_eid = kui_ui::eid_index(eid_piece_base, e_idx);
            let is_ep_sel = inspected_edit == e_idx;
            let dim_piece = inspected_edit >= 0 && is_on && !is_ep_sel;
            let op: f32 = if dim_piece { 0.35 } else { 0.88 };

            var piece_el = kui_ui::div(ui)
                .id_u64(ep_eid)
                .cursor_pointer()
                .w(piece_w)
                .h(8.0)
                .rounded(2.5)
                .overflow_hidden()
                .flex_none()
                .flex_row()
                .when(is_ep_sel) { it.border_1().border_color(p.ink) };
            if add_w > 0.5 {
                piece_el = piece_el.child(kui_ui::div(ui).w(add_w).h(8.0).bg(p.green.opacity(op)));
            }
            if del_w > 0.5 {
                piece_el = piece_el.child(kui_ui::div(ui).w(del_w).h(8.0).bg(p.red.opacity(op)));
            }
            seg_bar = seg_bar.child(piece_el);
        }

        var fa_buf: u8[..12] = [];
        format(fa_buf, "+", frow.added);
        var fd_buf: u8[..12] = [];
        format(fd_buf, "−", frow.removed);

        let file_btn = kui_ui::div(ui)
            .id_u64(fr_eid)
            .cursor_pointer()
            .w(214.0)
            .h(FILE_ROW_H)
            .px_pad(6.0)
            .rounded(6.0)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(7.0)
            .child(kui::pro_icon(ui, file_icon_kind(frow.file), 13.5, file_icon_color(frow.file, p)))
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden().flex_row().items_center()
                    .child(kui_ui::text_el(ui, dir_s).text_size(12.0).text_color(p.faint).truncate())
                    .child(kui_ui::text_el(ui, base_s).text_size(12.0).text_color(p.ink).whitespace_nowrap().flex_none())
            );

        let counts_box = kui_ui::div(ui)
            .w(74.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_end()
            .gap(6.0)
            .child(kui_ui::text_el(ui, fa_buf).text_size(11.5).font_medium().font_mono().text_color(if frow.added == 0 { p.faint } else { p.green_ink }).whitespace_nowrap())
            .child(kui_ui::text_el(ui, fd_buf).text_size(11.5).font_medium().font_mono().text_color(if frow.removed == 0 { p.faint } else { p.red_ink }).whitespace_nowrap());

        files_list = files_list.child(
            kui_ui::div(ui)
                .w_full()
                .h(FILE_ROW_H)
                .pr(6.0)
                .rounded(7.0)
                .bg(row_bg)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(file_btn)
                .child(seg_bar)
                .child(counts_box)
        );
    }

    // 4. Footer legend + Replay button
    var net_buf: u8[..16] = [];
    if net_delta >= 0 {
        format(net_buf, "+", net_delta);
    } else {
        format(net_buf, "−", -net_delta);
    }

    let replay_btn = kui_ui::div(ui)
        .id_u64(eid_replay)
        .cursor_pointer()
        .h(24.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if ui.is_hovered(eid_replay) { p.hover } else { kgpui::transparent_black() })
        .border_1()
        .border_color(if ui.is_hovered(eid_replay) { p.line } else { kgpui::transparent_black() })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.5, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重放")).text_size(11.5).text_color(p.muted).whitespace_nowrap());

    let footer = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pt(6.0)
        .pb(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(14.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).w(12.0).h(2.0).rounded(1.0).bg(p.green))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Added", "新增")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).w(12.0).h(2.0).rounded(1.0).bg(p.red))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Removed", "删除")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).w(12.0).h(1.5).bg(p.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Net", "净增")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, net_buf).text_size(12.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                )
        )
        .child(replay_btn);

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(580.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .flex_col()
        .child(header)
        .child(chart_body);

    if inspected_edit >= 0 && inspected_edit < edits.len {
        card = card.child(render_diff_preview_card(
            ui, p, edits[inspected_edit], inspected_edit, vis_count,
            eid_prev, eid_next, eid_close,
        ));
    }

    card = card
        .child(files_list)
        .child(footer);

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_diff_timeline(ui, "story-diff-timeline")
}
