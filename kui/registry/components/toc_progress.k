// ReadingOutline (toc-progress) — Scroll-linked article and interactive table of contents
// with a stepped SVG/vector progress rail and smooth animated section jumps.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/toc_progress.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_toc_progress;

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
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.nav;

struct ReadingSection {
    heading: const u8[:],
    body: const u8[:],
    depth: i64 = 0,
}

struct SectionChanged {
    index: i64,
}

struct ReadingOutline {
    id_str: const u8[:],
    title: const u8[:],
    byline: const u8[:] = "",
    current: i64 = 0,
    minutes: i64 = 6,
    scroll_y: f32 = 0.0,
    reading: kui_ui::Slide = kui_ui::Slide {},
    jump_active: bool = false,
    jump_slide: kui_ui::Slide = kui_ui::Slide {},
    jump_goal: f32 = 0.0,
}

fn reading_section(heading: const u8[:], body: const u8[:], depth: i64 = 0) -> ReadingSection {
    ReadingSection { heading: heading, body: body, depth: depth }
}

fn new(id: const u8[:], title: const u8[:], minutes: i64, byline: const u8[:] = "") -> ReadingOutline {
    ReadingOutline {
        id_str: id,
        title: title,
        byline: byline,
        current: 0,
        minutes: max(1, minutes),
        scroll_y: 0.0,
        reading: kui_ui::slide_new(0.0),
        jump_active: false,
        jump_slide: kui_ui::slide_new(0.0),
        jump_goal: 0.0,
    }
}

fn render(
    ro: ReadingOutline&,
    ui: kui_ui::Ui&,
    sections: const ReadingSection[:],
) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(ro.id_str);
    let article_eid = kui_ui::eid_child(base, "article");
    let toc_list_eid = kui_ui::eid_child(base, "toc-list");
    let jump_eid = kui_ui::eid_child(base, "jump");
    var changed = false;

    if sections.len == 0 {
        return kui_ui::div(ui).id_u64(base), false;
    }

    // Restore retained scroll, reading marker slide, and jump slide
    {
        let st .= ui.state_of(base);
        if st.initialized {
            ro.scroll_y = st.scroll_y;
            ro.current = st.int_val;
            ro.reading = st.primary_slide;
        }
    }
    {
        let jst .= ui.state_of(jump_eid);
        if jst.initialized {
            ro.jump_active = jst.bool_val;
            ro.jump_slide = jst.primary_slide;
            ro.jump_goal = jst.float_val;
        }
    }

    let desktop = ui.viewport_w >= 560.0;
    let viewport_h: f32 = if ui.viewport_h < 540.0 { 300.0 } else { 384.0 };

    // Estimate deterministic per-section heights & tops from measured bounds (fallback on frame 1)
    var sec_tops: f32[>..] = [];
    var sec_heights: f32[>..] = [];
    var acc_y: f32 = 0.0;
    for i in 0..sections.len {
        let art_sec_eid = kui_ui::eid_child(base, str("art-", i));
        let b = ui.bounds_of(art_sec_eid);
        let h_est: f32 = if b.size.height > 20.0 {
            b.size.height
        } else {
            let lines = max(2.0, ceil((sections[i].body.len as f32) / (if desktop { 44.0 } else { 36.0 })));
            28.0 + lines * 22.0 + 24.0
        };
        sec_tops.push(acc_y);
        sec_heights.push(h_est);
        acc_y += h_est;
    }
    let content_h = acc_y;
    let max_scroll = max(0.0, content_h - viewport_h);

    // Handle mouse wheel scroll over article
    let art_bounds = ui.bounds_of(article_eid);
    let wheel = ui.wheel_delta_y();
    if abs(wheel) > 0.01 && kui_ui::contains(art_bounds, ui.mouse_pos) {
        ro.jump_active = false;
        ro.scroll_y = kui_ui::clampf(ro.scroll_y - wheel * 28.0, 0.0, max_scroll);
    }

    // Handle TOC item clicks -> smooth animated scroll jump (0.30s)
    for i in 0..sections.len {
        let tid = kui_ui::eid_child(base, str("section-", i));
        if ui.was_clicked(tid) {
            let goal = kui_ui::clampf(sec_tops[i], 0.0, max_scroll);
            ro.jump_slide.reset(ro.scroll_y);
            ro.jump_slide.duration(goal, 0.30, rm);
            ro.jump_goal = goal;
            ro.jump_active = true;
            if rm {
                ro.scroll_y = goal;
                ro.jump_active = false;
            }
        }
    }

    var anim_active = false;
    if ro.jump_active {
        let jy, j_act = ro.jump_slide.value(rm);
        ro.scroll_y = kui_ui::clampf(jy, 0.0, max_scroll);
        if j_act { anim_active = true; }
        if !j_act || abs(ro.scroll_y - ro.jump_goal) < 0.05 {
            ro.scroll_y = ro.jump_goal;
            ro.jump_active = false;
        }
    }
    ro.scroll_y = kui_ui::clampf(ro.scroll_y, 0.0, max_scroll);

    // Compute reading fraction, active section index, and continuous rail marker
    let fraction: f32 = if max_scroll > 0.0 { kui_ui::clamp01(ro.scroll_y / max_scroll) } else { 0.0 };
    let last = sections.len - 1;
    var active: i64 = 0;
    var within: f32 = 0.0;
    if max_scroll > 0.0 && ro.scroll_y >= max_scroll - 0.5 {
        active = last;
        within = 1.0;
    } else {
        for i in 0..sections.len {
            if ro.scroll_y >= sec_tops[i] - 4.0 {
                active = i;
                within = kui_ui::clamp01((ro.scroll_y - sec_tops[i]) / max(1.0, sec_heights[i]));
            }
        }
    }

    let marker_target = min(last as f32, (active as f32) + within);
    ro.reading.duration(marker_target, 0.24, rm);
    let marker, m_act = ro.reading.value(rm);
    if m_act { anim_active = true; }
    if active != ro.current {
        ro.current = active;
        changed = true;
    }

    let rem_mins = max(1, ceil((1.0 - fraction) * (ro.minutes as f32)) as i64);
    let remaining = str(rem_mins, " ", kui::tr(ui, "min left", "分钟读完"));

    // Build scrollable article content column
    var art_inner = kui_ui::div(ui)
        .relative()
        .top(-ro.scroll_y)
        .w_full()
        .flex_col();

    var toc_rows = kui_ui::div(ui)
        .id_u64(toc_list_eid)
        .relative()
        .w_full()
        .flex_col()
        .gap(2.0);

    for i in 0..sections.len {
        let sec = sections[i];
        let art_sec_eid = kui_ui::eid_child(base, str("art-", i));
        let heading_sz: f32 = if sec.depth == 0 { 17.0 } else { 15.0 };
        art_inner = art_inner.child(
            kui_ui::div(ui)
                .id_u64(art_sec_eid)
                .w_full()
                .flex_none()
                .px_pad(12.0)
                .pb(20.0)
                .flex_col()
                .gap(8.0)
                .child(kui_ui::text_el(ui, sec.heading).text_size(heading_sz).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, sec.body).text_size(14.0).line_height(22.0).text_color(p.secondary))
        );

        let tid = kui_ui::eid_child(base, str("section-", i));
        let depth_clamped = min(4, max(0, sec.depth));
        let is_act = i == active;
        let toc_btn = kui_ui::div(ui)
            .id_u64(tid)
            .role(kgpui::Role.Button)
            .aria_label(sec.heading)
            .selected(is_act)
            .tab_index(0)
            .w_full()
            .min_h(26.0)
            .py_pad(3.0)
            .pl(22.0 + 8.0 * (depth_clamped as f32))
            .pr(6.0)
            .flex_row()
            .items_center()
            .justify_start()
            .rounded(6.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(
                kui_ui::text_el(ui, sec.heading)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(if is_act { p.ink } else { p.secondary })
            );
        toc_rows = toc_rows.child(toc_btn);
    }

    // Stepped vector guide rail & moving progress dot (exact port of upstream toc_progress.rs canvas)
    let toc_bounds = ui.bounds_of(toc_list_eid);
    var rail_w: f32 = if desktop { 188.0 } else { 320.0 };
    var rail_h: f32 = (sections.len as f32) * 28.0;
    if toc_bounds.size.width > 10.0 { rail_w = toc_bounds.size.width; }
    if toc_bounds.size.height > 10.0 { rail_h = toc_bounds.size.height; }

    var centers_x: f32[>..] = [];
    var centers_y: f32[>..] = [];
    for i in 0..sections.len {
        let depth_clamped = min(4, max(0, sections[i].depth));
        let cx = 10.0 + (depth_clamped as f32) * 8.0;
        let tid = kui_ui::eid_child(base, str("section-", i));
        let rb = ui.bounds_of(tid);
        let cy: f32 = if toc_bounds.size.height > 10.0 && rb.size.height > 4.0 {
            (rb.origin.y - toc_bounds.origin.y) + rb.size.height * 0.5
        } else {
            (i as f32) * 28.0 + 13.0
        };
        centers_x.push(cx);
        centers_y.push(cy);
    }

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if centers_x.len > 0 {
        pb.move_to(kui_ui::point(centers_x[0], centers_y[0]));
        for i in 0..(centers_x.len - 1) {
            let x0 = centers_x[i];
            let y0 = centers_y[i];
            let x1 = centers_x[i + 1];
            let y1 = centers_y[i + 1];
            let middle = y0 + (y1 - y0) * 0.5;
            pb.line_to(kui_ui::point(x0, middle - 3.0));
            pb.line_to(kui_ui::point(x1, middle + 3.0));
            pb.line_to(kui_ui::point(x1, y1));
        }
        pb.stroke_into(dl, 1.25, p.line, false);

        // Moving dot smoothly tracing the bent segments
        let m_idx = min(centers_x.len - 1, max(0, floor(marker) as i64));
        let nxt_idx = min(centers_x.len - 1, m_idx + 1);
        let fx = centers_x[m_idx];
        let fy = centers_y[m_idx];
        let tx = centers_x[nxt_idx];
        let ty = centers_y[nxt_idx];
        let frac_part = kui_ui::clamp01(marker - (m_idx as f32));
        let dot_y = fy + (ty - fy) * frac_part;
        let mid_y = fy + (ty - fy) * 0.5;
        let bend = kui_ui::clamp01((dot_y - mid_y + 3.0) / 6.0);
        let dot_x = fx + (tx - fx) * bend;

        pb.reset();
        pb.add_circle(dot_x, dot_y, 3.0, 16);
        pb.fill_into(dl, p.ink);
    }

    let rail_canvas = kui_ui::div(ui)
        .absolute()
        .top(0.0)
        .left(0.0)
        .child(kui_ui::canvas_el(ui, rail_w, rail_h, dl.vertices));
    toc_rows = toc_rows.child(rail_canvas);

    // TOC sidebar card
    var toc_panel = kui::nav_panel(ui)
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .pb(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "On this page", "本页目录")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, remaining).text_size(11.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(toc_rows);
    if desktop {
        toc_panel = toc_panel.w(212.0).flex_none().p(12.0);
    } else {
        toc_panel = toc_panel.w_full().p(14.0);
    }

    // Article header + scrollable body pane
    var art_head = kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::text_el(ui, ro.title)
                .text_size(24.0)
                .line_height(30.0)
                .font_medium()
                .text_color(p.ink)
        );
    if ro.byline.len > 0 {
        art_head = art_head.child(kui_ui::text_el(ui, ro.byline).text_size(12.0).text_color(p.faint));
    }

    // Subtle right scrollbar thumb indicating position
    var scroll_wrap = kui_ui::div(ui)
        .id_u64(article_eid)
        .relative()
        .w_full()
        .h(viewport_h)
        .overflow_hidden()
        .child(art_inner);
    if max_scroll > 1.0 {
        let thumb_h = max(28.0, viewport_h * (viewport_h / max(viewport_h, content_h)));
        let thumb_y = fraction * max(0.0, viewport_h - thumb_h);
        scroll_wrap = scroll_wrap.child(
            kui_ui::div(ui)
                .absolute()
                .right(2.0)
                .top(thumb_y)
                .w(3.0)
                .h(thumb_h)
                .rounded_full()
                .bg(p.faint.opacity(0.35))
        );
    }

    var article_panel = kui::nav_panel(ui)
        .p(16.0)
        .gap(14.0)
        .child(art_head)
        .child(scroll_wrap);
    if desktop {
        article_panel = article_panel.flex_1().min_w(0.0);
    } else {
        article_panel = article_panel.w_full();
    }

    // Save retained state
    {
        let st .= ui.state_of(base);
        st.initialized = true;
        st.scroll_y = ro.scroll_y;
        st.int_val = ro.current;
        st.primary_slide = ro.reading;
    }
    {
        let jst .= ui.state_of(jump_eid);
        jst.initialized = true;
        jst.bool_val = ro.jump_active;
        jst.primary_slide = ro.jump_slide;
        jst.float_val = ro.jump_goal;
    }
    if anim_active { ui.request_animation_frame(); }

    let root = if desktop {
        kui_ui::div(ui)
            .id_u64(base)
            .w(min(728.0, max(520.0, ui.viewport_w - 32.0)))
            .flex_row()
            .items_start()
            .gap(12.0)
            .child(article_panel)
            .child(toc_panel)
    } else {
        kui_ui::div(ui)
            .id_u64(base)
            .w(min(520.0, max(280.0, ui.viewport_w - 32.0)))
            .flex_col()
            .gap(12.0)
            .child(toc_panel)
            .child(article_panel)
    };
    return root, changed;
}

// Upstream NavDemo ("toc-progress") exact story:
// "Reducing checkout cold starts" / "缩短结账服务的冷启动时间" with all 8 nested sections.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sections: ReadingSection[8] = [
        reading_section(
            kui::tr(ui, "Why cold starts mattered", "冷启动的影响"),
            kui::tr(
                ui,
                "A request spends time resolving modules before it can answer the first checkout. We recorded a trace for each step and compared warm requests against fresh workers.",
                "第一次结账需要先解析模块。我们记录每个步骤的耗时，对比缓存命中和新工作进程的结果。",
            ),
            0,
        ),
        reading_section(
            kui::tr(ui, "Measuring the boot", "测量启动耗时"),
            kui::tr(
                ui,
                "We replayed production requests on clean workers. Timing spans around imports, initialization and network calls showed where the latency accumulated.",
                "我们在新进程上重放生产请求，逐段测量导入、初始化与网络调用，定位主要延迟。",
            ),
            0,
        ),
        reading_section(
            kui::tr(ui, "Tracing every phase", "跟踪各个阶段"),
            kui::tr(
                ui,
                "The tracing timeline separated cache reads from module compilation. Smaller startup bundles let the first request finish earlier.",
                "跟踪时间线将缓存读取与模块编译分开。减小启动包以后，首个请求可以更早完成。",
            ),
            1,
        ),
        reading_section(
            kui::tr(ui, "Module resolution", "模块解析"),
            kui::tr(
                ui,
                "Several dependencies searched the same directories on startup. Consolidating those lookups meant the process spent less time waiting on disk.",
                "多个依赖在启动时重复搜索同一批目录。合并这些查询后，进程等待磁盘的时间减少了。",
            ),
            1,
        ),
        reading_section(
            kui::tr(ui, "Loading lazily", "按需加载"),
            kui::tr(
                ui,
                "We postponed imports used only for refunds and exports until the request actually needed them. The main checkout route could then start with a smaller set of modules.",
                "退款和导出功能的模块改为在请求真正需要时才加载。结账主流程因此只需加载更少的模块。",
            ),
            0,
        ),
        reading_section(
            kui::tr(ui, "Splitting the bundle", "拆分产物"),
            kui::tr(
                ui,
                "Separating the payment integration from the shared bundle gave each deployment a stable core. A provider update no longer forced every worker to rebuild that core.",
                "把支付集成从共享产物拆出后，每次部署都有稳定的核心模块。更新服务商接口时，工作进程无需重建核心模块。",
            ),
            1,
        ),
        reading_section(
            kui::tr(ui, "Warming the cache", "预热缓存"),
            kui::tr(
                ui,
                "A brief warm-up request now runs after deployment. It primes the cache with the same modules that the first real checkout would load.",
                "部署后会执行一次简短的预热请求，将首笔真实结账需要加载的模块提前写入缓存。",
            ),
            0,
        ),
        reading_section(
            kui::tr(ui, "Results", "测试结果"),
            kui::tr(
                ui,
                "We compared each release with the same traffic replay. The first checkout finished sooner, and subsequent requests kept the same throughput.",
                "每次发布均使用同一组请求回放来对比。首笔结账更快完成，后续请求的吞吐量保持稳定。",
            ),
            0,
        ),
    ];

    var ro = new(
        "toc-progress-demo",
        kui::tr(ui, "Reducing checkout cold starts", "缩短结账服务的冷启动时间"),
        6,
        kui::tr(ui, "Kense Engineering · September 18, 2026", "Kense 工程团队 · 2026 年 9 月 18 日"),
    );
    let view, _ = render(ro, ui, sections);

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(view)
}
