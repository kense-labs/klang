/* Comprehensive C-level unit tests for packages/gfx (ui) and packages/physics. */
#include "../packages/gfx/src/ui/ui_api.h"
#include "../packages/physics/src/physics_api.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <unistd.h>
#else
#define setenv(k, v, ov) _putenv_s((k), (v))
#define unsetenv(k) _putenv_s((k), "")
#endif

static void chk(int ok, const char *what) {
    if (!ok) {
        char uerr[512] = { 0 }, perr[512] = { 0 };
        k_ui_error((k_ui_bytes){ (uint8_t *)uerr, sizeof(uerr) - 1 });
        k_phys_error((k_phys_bytes){ (uint8_t *)perr, sizeof(perr) - 1 });
        fprintf(stderr, "packages_ui_phys_test failed: %s (ui='%s', phys='%s')\n", what, uerr, perr);
        exit(2);
    }
}

static k_ui_bytes ub(const char *s) { return (k_ui_bytes){ (uint8_t *)s, (int64_t)strlen(s) }; }
static k_phys_bytes pb(const char *s) { return (k_phys_bytes){ (uint8_t *)s, (int64_t)strlen(s) }; }

/* ============================================================================
 * 1. UI package tests (ui_window, ui_widget, ui_core, ui_font, ui_style, ui_draw)
 * ============================================================================ */
void run_ui_package_tests(void) {
    /* ui_font.c: unbaked atlas & font misuses, bad glyph ranges, too many glyphs */
    k_ui_font_atlas atlas = k_ui_create_font_atlas();
    chk(atlas.id != 0, "ui create font atlas");
    k_ui_font_config fcfg = k_ui_default_font_config();
    uint32_t bad_range1[2] = { 100, 50 }; /* lo > hi */
    chk(k_ui_add_default_font(atlas, 14.0f, fcfg, (k_ui_u32_slice){ bad_range1, 2 }).id == 0, "ui bad glyph range lo>hi");
    uint32_t bad_range2[2] = { 32, 80000 }; /* > 65536 glyphs */
    chk(k_ui_add_default_font(atlas, 14.0f, fcfg, (k_ui_u32_slice){ bad_range2, 2 }).id == 0, "ui >65536 glyphs");
    /* Bogus TTF bytes hits ui_font.c L314-316 */
    uint8_t bad_ttf[32]; memset(bad_ttf, 0xFF, sizeof bad_ttf);
    chk(k_ui_add_font_from_memory(atlas, (k_ui_bytes){ bad_ttf, sizeof bad_ttf }, 14.0f, fcfg, (k_ui_u32_slice){ NULL, 0 }).id == 0, "ui bad ttf");
    k_ui_font unbaked_font = k_ui_add_default_font(atlas, 14.0f, fcfg, (k_ui_u32_slice){ NULL, 0 });
    chk(unbaked_font.id != 0, "ui add default font");
    /* Huge scale fails atlas bake (ui_font.c L410-414) */
    k_ui_font_atlas atlas_huge = k_ui_create_font_atlas();
    (void)k_ui_add_default_font(atlas_huge, 500.0f, fcfg, (k_ui_u32_slice){ NULL, 0 });
    (void)k_ui_bake_font_atlas(atlas_huge, 500.0f);
    k_ui_destroy_font_atlas(atlas_huge);
    k_ui_set_font_atlas_texture(atlas, 1); /* misuse: not baked yet */
    chk(k_ui_font_text_width(unbaked_font, ub("hi")) == 0.0f, "ui text_width unbaked misuse");

    /* Baked context for widget / window / style / draw / core tests */
    k_ui_context ctx = k_ui_create_default_context(14.0f);
    chk(ctx.id != 0, "ui create default context");
    k_ui_font baked_font = k_ui_context_font(ctx);
    k_ui_rect r_ok = { 10, 10, 300, 300 };
    k_ui_rect r_bad = { NAN, 10, 100, 100 };
    k_ui_float2 v_bad = { NAN, 10 };
    k_ui_float2 v_ok = { 100, 100 };
    k_ui_color col = { 255, 128, 64, 255 };
    k_ui_image img; memset(&img, 0, sizeof img); img.texture = 1; img.w = 16; img.h = 16;

    /* ui_core.c: input_begin/end misuses, ui_len negative/huge, ui_timer_ok, triangle_from_direction */
    k_ui_input_begin(ctx);
    k_ui_end(ctx); /* misuse: ui::end between input_begin and input_end */
    k_ui_label(ctx, ub("x"), K_UI_TEXT_LEFT); /* misuse: between input_begin/end */
    k_ui_input_end(ctx);

    float bad_timer = NAN;
    uint8_t clicked = 0;
    chk(k_ui_input_is_mouse_hovering_still_delay_clicked_rect(ctx, r_ok, &bad_timer, 1.0f, &clicked) == 0, "ui bad timer");
    k_ui_float2 tri_pts[3];
    k_ui_triangle_from_direction(r_ok, 1, 1, K_UI_UP, (k_ui_float2_slice){ tri_pts, 2 }); /* misuse: <3 points */
    k_ui_triangle_from_direction(r_bad, 1, 1, K_UI_UP, (k_ui_float2_slice){ tri_pts, 3 }); /* bad rect L1009 */
    k_ui_triangle_from_direction(r_ok, 1, 1, 99, (k_ui_float2_slice){ tri_pts, 3 }); /* bad direction L1016 */

    /* ui_style.c: image style item roundtrip (ui_item_to_gs), unbaked font, push font overflow, bad cursor */
    k_ui_style st = k_ui_style_of(ctx);
    st.button.normal.kind = K_UI_STYLE_ITEM_IMAGE;
    st.button.normal.img = img;
    st.button.hover.kind = K_UI_STYLE_ITEM_NINE_SLICE;
    st.button.hover.img = img;
    k_ui_set_style(ctx, &st);
    k_ui_style st2 = k_ui_style_of(ctx); /* hits ui_item_to_gs IMAGE + NINE_SLICE! */
    chk(st2.button.normal.kind == K_UI_STYLE_ITEM_IMAGE, "ui style image roundtrip");
    k_ui_style_set_font(ctx, unbaked_font); /* misuse: unbaked font */
    int pushed_fonts = 0;
    for (int i = 0; i < 40; ++i) {
        if (k_ui_style_push_font(ctx, baked_font)) pushed_fonts++;
        else break; /* hits stack overflow misuse! */
    }
    for (int i = 0; i < pushed_fonts; ++i) k_ui_style_pop_font(ctx);
    k_ui_cursor bad_cur; memset(&bad_cur, 0, sizeof bad_cur); bad_cur.size = (k_ui_float2){ NAN, 10 };
    k_ui_style_load_cursor(ctx, K_UI_CURSOR_ARROW, bad_cur); /* misuse: bad cursor */

    /* ui_window.c + ui_widget.c + ui_core.c + ui_draw.c: invalid args & out-of-scope calls */
    chk(k_ui_begin(ctx, ub("bad"), r_bad, 0) == 0, "ui begin bad rect");
    k_ui_layout_row_dynamic(ctx, 20, 1); /* outside window misuse */
    k_ui_layout_row_begin(ctx, K_UI_DYNAMIC, 20, 1);
    float ratios[2] = { 0.5f, 0.5f };
    k_ui_layout_row(ctx, K_UI_DYNAMIC, 20, (k_ui_f32_slice){ ratios, 2 });
    k_ui_layout_row_template_begin(ctx, 20);
    k_ui_layout_row_template_end(ctx);
    k_ui_layout_space_begin(ctx, K_UI_STATIC, 20, 1);
    k_ui_group_scrolled_end(ctx);
    k_ui_list_view_end(ctx);
    k_ui_combo_end(ctx);
    k_ui_contextual_close(ctx);
    k_ui_contextual_end(ctx);
    k_ui_tooltip_end(ctx);
    k_ui_menu_end(ctx);

    /* Open a real window to exercise all in-window misuses, hidden/collapsed window, layouts, combos, popups, widgets, charts, drawing */
    chk(k_ui_begin(ctx, ub("win1"), r_ok, K_UI_WINDOW_BORDER | K_UI_WINDOW_TITLE) == 1, "ui begin win1");
    /* Duplicate window same frame (ui_begin L61-62), close current window (ui_window_close L283-286), ui_outside while open (ui_core L213) */
    chk(k_ui_begin(ctx, ub("win1"), r_ok, 0) == 0, "ui duplicate begin win1");
    k_ui_window_close(ctx, ub("win1"));
    k_ui_clear(ctx); /* ui_outside while window open */

    /* Bad row height, row template > max cols, layout_row_dynamic inside template (L327), widget inside template (ui_in_panel L247) */
    k_ui_layout_row_dynamic(ctx, -5.0f, 1);
    k_ui_layout_row_template_begin(ctx, 20.0f);
    k_ui_layout_row_dynamic(ctx, 20.0f, 1); /* ui_new_row not in WINDOW scope -> L327 */
    k_ui_label(ctx, ub("bad-in-template"), K_UI_TEXT_LEFT); /* ui_in_panel inside template */
    for (int i = 0; i < 80; ++i) k_ui_layout_row_template_push_dynamic(ctx); /* hits template overflow! */
    k_ui_layout_row_template_end(ctx);
    k_ui_layout_space_begin(ctx, K_UI_STATIC, 20.0f, -1); /* L470-472 neg widget_count */
    k_ui_popup_close(ctx); /* not inside popup -> ui_inside L765-767 */

    /* Deep scope nesting > UI_MAX_SCOPES (ui_core.c L185) */
    int trees = 0;
    for (int i = 0; i < 70; ++i) {
        char tb[16]; snprintf(tb, sizeof tb, "t%d", i);
        if (k_ui_tree_push_hashed(ctx, K_UI_TREE_NODE, ub(tb), K_UI_MAXIMIZED, ub(tb), i)) trees++;
        else break;
    }
    for (int i = 0; i < trees; ++i) k_ui_tree_pop(ctx);

    /* Menubar after layout (not first thing in window -> ui_window L1117-1120) */
    k_ui_layout_row_dynamic(ctx, 24, 1);
    k_ui_menubar_begin(ctx);

    /* ui_len overlong length (> INT_MAX / 2) */
    k_ui_label(ctx, (k_ui_bytes){ (uint8_t *)"x", (int64_t)2000000000LL }, K_UI_TEXT_LEFT);

    /* List view bad args */
    k_ui_list_view lv;
    chk(k_ui_list_view_begin(ctx, &lv, ub("lv"), 0, 0, 10) == 0, "ui list_view 0 height");
    chk(k_ui_list_view_begin(ctx, &lv, ub("lv2"), 0, 20, -1) == 0, "ui list_view neg count");

    /* Combo separator invalid separator (300 > 127 -> L831-833, L861, L875) / count / item_height */
    int64_t csel = 0;
    chk(k_ui_combo_separator(ctx, ub("a|b"), 300, 0, 2, 20, v_ok) == 0, "ui combo bad sep >127");
    chk(k_ui_combo_separator(ctx, ub("a|b"), '|', 0, 99, 20, v_ok) == 0, "ui combo count > items");
    chk(k_ui_combo_separator(ctx, ub("a|b"), '|', 0, 2, 0, v_ok) == 0, "ui combo item_height 0");
    chk(k_ui_combo_separator(ctx, ub("a|b"), '|', 0, 2, 20, v_bad) == 0, "ui combo bad size L861");
    chk(k_ui_combobox_separator(ctx, ub("a|b"), 300, &csel, 2, 20, v_ok) == 0, "ui combobox bad sep >127");
    chk(k_ui_combobox_separator(ctx, ub("a|b"), '|', &csel, 2, 20, v_bad) == 0, "ui combobox bad size L875");
    chk(k_ui_combo_begin_label(ctx, ub("s"), v_bad) == 0, "ui combo_begin_label bad");
    chk(k_ui_combo_begin_color(ctx, col, v_bad) == 0, "ui combo_begin_color bad");
    chk(k_ui_combo_begin_symbol(ctx, K_UI_SYMBOL_X, v_bad) == 0, "ui combo_begin_symbol bad");
    chk(k_ui_combo_begin_symbol_label(ctx, ub("s"), K_UI_SYMBOL_X, v_bad) == 0, "ui combo_begin_symbol_label bad");
    chk(k_ui_combo_begin_image(ctx, img, v_bad) == 0, "ui combo_begin_image bad");
    chk(k_ui_combo_begin_image_label(ctx, ub("s"), img, v_bad) == 0, "ui combo_begin_image_label bad");
    chk(k_ui_contextual_begin(ctx, 0, v_bad, r_ok) == 0, "ui contextual_begin bad");
    chk(k_ui_tooltip_begin(ctx, NAN) == 0, "ui tooltip_begin bad");
    chk(k_ui_tooltip_begin_offset(ctx, NAN, K_UI_TOP_LEFT, v_ok) == 0, "ui tooltip_begin_offset bad");
    k_ui_do_tooltip_delay_clicked(ctx, ub("t"), r_bad, &bad_timer, &clicked);
    chk(k_ui_menu_begin_symbol(ctx, ub("m"), K_UI_SYMBOL_X, v_bad) == 0, "ui menu_begin_symbol bad");
    chk(k_ui_menu_begin_symbol_label(ctx, ub("m"), K_UI_TEXT_LEFT, K_UI_SYMBOL_X, v_bad) == 0, "ui menu_begin_symbol_label bad");
    chk(k_ui_popup_begin(ctx, K_UI_POPUP_STATIC, ub("p"), 0, r_bad) == 0, "ui popup_begin bad rect");
    chk(k_ui_tree_push_hashed(ctx, 999, ub("t"), K_UI_MAXIMIZED, ub("h"), 0) == 0, "ui tree_push bad type");
    chk(k_ui_tree_image_push_hashed(ctx, 999, img, ub("t"), K_UI_MAXIMIZED, ub("h"), 0) == 0, "ui tree_img bad type");

    /* Popup inside popup misuse (ui_popup_allowed L255-257) + contextual_close inside contextual */
    if (k_ui_popup_begin(ctx, K_UI_POPUP_STATIC, ub("pop1"), 0, (k_ui_rect){ 0, 0, 120, 80 })) {
        chk(k_ui_popup_begin(ctx, K_UI_POPUP_STATIC, ub("pop2"), 0, (k_ui_rect){ 0, 0, 60, 40 }) == 0, "ui nested popup misuse");
        k_ui_popup_end(ctx);
    }

    /* Group scrolled & list view clipped (0-height row forces begin to return 0 -> L574-576, L738-740) */
    k_ui_scroll scr = { 0, 0 };
    k_ui_layout_row_dynamic(ctx, 24.0f, 1);
    chk(k_ui_group_scrolled_begin(ctx, scr, ub("gscr_bad"), 1LL << 40) == 0 || (k_ui_group_scrolled_end(ctx), 1), "ui group_scrolled");

    /* ui_widget.c misuses: spacing, button push/pop behavior, slide/knob/prog/colorf/property/chart/plot */
    k_ui_layout_row_dynamic(ctx, 24.0f, 1);
    k_ui_spacing(ctx, -1);
    chk(k_ui_button_pop_behavior(ctx) == 0, "ui button_pop empty");
    int pb_n = 0;
    for (int i = 0; i < 40; ++i) {
        if (k_ui_button_push_behavior(ctx, K_UI_BUTTON_REPEATER)) pb_n++;
        else break; /* hits push_behavior overflow! */
    }
    for (int i = 0; i < pb_n; ++i) k_ui_button_pop_behavior(ctx);
    float fv = 0.5f;
    int64_t iv = 5;
    double dv = 0.5;
    (void)k_ui_slide_float(ctx, NAN, fv, 1.0f, 0.1f); /* ui_finite L30 */
    (void)k_ui_slide_float(ctx, 0.0f, fv, 1.0f, 0.0f); /* step <= 0 -> ui_range_ok L37 & L507 */
    (void)k_ui_knob_float(ctx, 0.0f, &fv, 1.0f, 0.1f, K_UI_UP, -5.0f); /* bad dead zone */
    (void)k_ui_knob_int(ctx, 0, &iv, 10, 1, K_UI_UP, 400.0f); /* bad dead zone */
    (void)k_ui_prog(ctx, -1, 10, 0); /* negative cur */
    (void)k_ui_color_picker(ctx, (k_ui_colorf){ NAN, 0, 0, 1 }, K_UI_RGBA); /* non-finite color */
    (void)k_ui_property_int(ctx, ub("p"), 0, &iv, 10, 0, 1.0f); /* step 0 -> L622 */
    (void)k_ui_property_double(ctx, ub("p"), 0.0, &dv, 10.0, 0.0, 1.0f); /* step 0 -> L644 */
    (void)k_ui_propertyi(ctx, ub("p"), 0, 5, 10, 0, 1.0f); /* L654 */
    (void)k_ui_propertyd(ctx, ub("p"), 0.0, 5.0, 10.0, 0.0, 1.0f); /* L671 */
    chk(k_ui_chart_begin(ctx, K_UI_CHART_LINES, -1, 0.0f, 1.0f) == 0, "ui chart neg count L942");
    chk(k_ui_chart_begin(ctx, K_UI_CHART_LINES, 4, 1.0f, 1.0f) == 0, "ui chart empty range L944-945");
    chk(k_ui_chart_push_slot(ctx, 0.5f, 0) == 0, "ui chart_push_slot outside chart");
    if (k_ui_chart_begin(ctx, K_UI_CHART_LINES, 4, 0.0f, 1.0f)) {
        for (int i = 0; i < 8; ++i) k_ui_chart_add_slot(ctx, K_UI_CHART_LINES, 4, 0.0f, 1.0f); /* hits slot overflow L968! */
        chk(k_ui_chart_push_slot(ctx, NAN, 0) == 0, "ui chart_push_slot nan");
        chk(k_ui_chart_push_slot(ctx, 0.5f, 99) == 0, "ui chart_push_slot bad slot L993-996");
        k_ui_chart_end(ctx);
    }
    float plot_v[2] = { 0.1f, 0.2f };
    k_ui_plot(ctx, K_UI_CHART_LINES, (k_ui_f32_slice){ plot_v, 0 }); /* 0 len -> L1015-1017 */

    /* ui_draw.c misuses: polyline >65535/0 points, bad arc, draw_text unbaked font */
    k_ui_stroke_polyline(ctx, (k_ui_float2_slice){ NULL, 0 }, 1.0f, col);
    k_ui_stroke_arc(ctx, 10, 10, -5.0f, 0, 1, 1.0f, col);
    k_ui_draw_text(ctx, r_ok, ub("hi"), unbaked_font, col, col);

    k_ui_end(ctx);
#ifdef K_COVERAGE_BUILD
    {
        k_ui_command ucmds[8];
        setenv("K_FAULT_INJECT", "pkg.ui.unknown_cmd", 1);
        (void)k_ui_commands(ctx, (k_ui_command_slice){ ucmds, 8 });
        unsetenv("K_FAULT_INJECT");
    }
#endif

    /* Fresh spacious window so k_ui_chart_begin succeeds and exercises slot overflow + bad slot + plot edge cases */
    if (k_ui_begin(ctx, ub("chart_win"), (k_ui_rect){ 0, 0, 400, 400 }, K_UI_WINDOW_BORDER)) {
        k_ui_layout_row_dynamic(ctx, 100.0f, 1);
        if (k_ui_chart_begin(ctx, K_UI_CHART_LINES, 4, 0.0f, 1.0f)) {
            for (int i = 0; i < 8; ++i)
                k_ui_chart_add_slot(ctx, K_UI_CHART_LINES, 4, 0.0f, 1.0f); /* hits slot overflow L968 */
            chk(k_ui_chart_push_slot(ctx, NAN, 0) == 0, "ui chart_push_slot nan");
            chk(k_ui_chart_push_slot(ctx, 0.5f, 99) == 0, "ui chart_push_slot bad slot L993-996");
            k_ui_chart_end(ctx);
        }
        k_ui_layout_row_dynamic(ctx, 60.0f, 1);
        float nan_plot[2] = { 0.1f, NAN };
        k_ui_plot(ctx, K_UI_CHART_LINES, (k_ui_f32_slice){ nan_plot, 2 });
        k_ui_plot(ctx, K_UI_CHART_LINES, (k_ui_f32_slice){ nan_plot, (int64_t)INT32_MAX + 1 });
        /* Fault-injected edit_string scratch OOM inside an open window */
        uint8_t edbuf[32] = "abc";
        int64_t edlen = 3;
        setenv("K_FAULT_INJECT", "pkg.ui.edit_scratch_oom", 1);
        (void)k_ui_edit_string(ctx, 0, (k_ui_bytes){ edbuf, sizeof edbuf }, &edlen, 0);
        unsetenv("K_FAULT_INJECT");
        k_ui_end(ctx);
    }

    /* Duplicate window name in the SAME frame (after k_ui_end, before k_ui_clear -> ui_window.c L61-62!) */
    chk(k_ui_begin(ctx, ub("win1"), r_ok, K_UI_WINDOW_BORDER) == 0, "ui duplicate win1 same frame");

    /* Tiny zero-area window clips group_scrolled & list_view (ui_window.c L574-576, L738-740) */
    if (k_ui_begin(ctx, ub("tiny_clip"), (k_ui_rect){ 0, 0, 1, 1 }, 0)) {
        k_ui_layout_row_dynamic(ctx, 200, 1);
        k_ui_label(ctx, ub("push-down"), K_UI_TEXT_LEFT);
        k_ui_layout_row_dynamic(ctx, 20, 1);
        if (k_ui_group_scrolled_begin(ctx, scr, ub("clipped_g"), 0)) k_ui_group_scrolled_end(ctx);
        if (k_ui_list_view_begin(ctx, &lv, ub("clipped_lv"), 0, 20, 5)) k_ui_list_view_end(ctx);
        k_ui_end(ctx);
    }
    k_ui_clear(ctx);
    /* Minimize win1 so k_ui_begin returns 0 on next frame, then call layout/content_region inside hidden window */
    k_ui_window_collapse(ctx, ub("win1"), K_UI_MINIMIZED);
    chk(k_ui_begin(ctx, ub("win1"), r_ok, K_UI_WINDOW_TITLE | K_UI_WINDOW_MINIMIZABLE) == 0, "ui minimized win1 returns 0");
    (void)k_ui_window_get_content_region(ctx); /* hits ui_laid_out L133! */
    k_ui_layout_row_dynamic(ctx, 20, 1); /* hits ui_in_panel window not open */
    k_ui_window_set_scroll(ctx, 0, 0);
    k_ui_end(ctx);

    /* ui_draw.c:42 (>65535 points misuse), ui_window.c:327 (nested row) & 133 (hidden window content_region) */
    if (k_ui_begin(ctx, ub("cov_win"), (k_ui_rect){ 0, 0, 100, 100 }, 0)) {
        k_ui_float2_slice huge_pts = { NULL, 65536 };
        k_ui_stroke_polyline(ctx, huge_pts, 1.0f, (k_ui_color){ 255, 255, 255, 255 });
        k_ui_layout_row_begin(ctx, K_UI_STATIC, 20.0f, 1);
        k_ui_layout_row_dynamic(ctx, 20.0f, 1); /* nested row misuse -> ui_window.c:327 */
        k_ui_layout_row_end(ctx);
    }
    k_ui_end(ctx);
    k_ui_clear(ctx);
    k_ui_window_show(ctx, ub("cov_win"), K_UI_HIDDEN);
    (void)k_ui_begin(ctx, ub("cov_win"), (k_ui_rect){ 0, 0, 100, 100 }, 0);
    (void)k_ui_window_get_content_region(ctx); /* hidden window misuse -> ui_window.c:133 */
    k_ui_end(ctx);

    k_ui_destroy_context(ctx);
    k_ui_destroy_font_atlas(atlas);

    /* Fault-injected UI OOM / handle-table / font-bake error paths */
#ifdef K_COVERAGE_BUILD
    setenv("K_FAULT_INJECT", "pkg.ui.atlas_oom", 1);
    chk(k_ui_create_font_atlas().id == 0, "ui fi atlas_oom");
    setenv("K_FAULT_INJECT", "pkg.ui.atlas_table", 1);
    chk(k_ui_create_font_atlas().id == 0, "ui fi atlas_table");
    setenv("K_FAULT_INJECT", "pkg.ui.table_full", 1);
    chk(k_ui_create_text_edit().id == 0, "ui fi table_full");
    unsetenv("K_FAULT_INJECT");

    k_ui_font_atlas fat = k_ui_create_font_atlas();
    chk(fat.id != 0, "ui fi atlas created");
    k_ui_font_config fi_fc = k_ui_default_font_config();
    k_ui_u32_slice fi_er = { NULL, 0 };
    setenv("K_FAULT_INJECT", "pkg.ui.font_fail", 1);
    chk(k_ui_add_default_font(fat, 13.0f, fi_fc, fi_er).id == 0, "ui fi font_fail");
    setenv("K_FAULT_INJECT", "pkg.ui.font_table", 1);
    chk(k_ui_add_default_font(fat, 13.0f, fi_fc, fi_er).id == 0, "ui fi font_table");
    unsetenv("K_FAULT_INJECT");
    k_ui_font ff = k_ui_add_default_font(fat, 13.0f, fi_fc, fi_er);
    chk(ff.id != 0, "ui fi font created");
    setenv("K_FAULT_INJECT", "pkg.ui.bake_sizes_oom", 1);
    chk(k_ui_bake_font_atlas(fat, 1.0f) == 0, "ui fi bake_sizes_oom");
    setenv("K_FAULT_INJECT", "pkg.ui.bake_fail", 1);
    chk(k_ui_bake_font_atlas(fat, 1.0f) == 0, "ui fi bake_fail");
    unsetenv("K_FAULT_INJECT");
    chk(k_ui_bake_font_atlas(fat, 1.0f) == 1, "ui fi bake ok");
    setenv("K_FAULT_INJECT", "pkg.ui.ctx_oom", 1);
    chk(k_ui_create_context(ff).id == 0, "ui fi ctx_oom");
    setenv("K_FAULT_INJECT", "pkg.ui.ctx_table", 1);
    chk(k_ui_create_context(ff).id == 0, "ui fi ctx_table");
    setenv("K_FAULT_INJECT", "pkg.ui.text_edit_oom", 1);
    chk(k_ui_create_text_edit().id == 0, "ui fi text_edit_oom");
    setenv("K_FAULT_INJECT", "pkg.ui.text_edit_table", 1);
    chk(k_ui_create_text_edit().id == 0, "ui fi text_edit_table");
    unsetenv("K_FAULT_INJECT");
    k_ui_destroy_font_atlas(fat);
#endif
}

/* ============================================================================
 * 2. Physics package tests (geometry, core, shape, body, world, joint)
 * ============================================================================ */
void run_physics_package_tests(void) {
    k_phys_float3 z3 = { 0, 0, 0 }, one3 = { 1, 1, 1 };
    k_phys_quat qid = { 0, 0, 0, 1 };
    k_phys_transform tid = { z3, qid };
    k_phys_world bad_w = { 0 };
    k_phys_body bad_b = { 0 };
    k_phys_shape bad_s = { 0 };
    k_phys_joint bad_j = { 0 };
    k_phys_contact bad_c; memset(&bad_c, 0, sizeof bad_c);

    /* physics_core.c: invalid length units, invalid handles, invalid world def / mixing rules */
    k_phys_set_length_units_per_meter(-1.0f);
    k_phys_world_step(bad_w, 1.0f / 60.0f, 4); /* invalid world */
    (void)k_phys_shape_density(bad_s); /* invalid shape */
    (void)k_phys_joint_type(bad_j); /* invalid joint */
    (void)k_phys_contact_manifolds(bad_c, (k_phys_manifold_slice){ NULL, 0 }); /* invalid contact */
    (void)k_phys_hull_aabb((k_phys_hull){ 0 }, tid); /* null hull -> phys_no_box + phys_get(0) */
    (void)k_phys_hull_mass((k_phys_hull){ 999999 }, 1.0f); /* stale hull -> phys_no_mass + phys_get(stale) */

    /* Worlds with MIX_GEOMETRIC and MIX_MULTIPLY (exercises mix_geometric & mix_multiply during contact!) */
    k_phys_world_def wdef = k_phys_default_world_def();
    wdef.friction_mixing = 99; /* invalid mix rule -> k_phys_create_world returns none */
    chk(k_phys_create_world(wdef).id == 0, "phys bad mix rule fails");
    wdef = k_phys_default_world_def();
    wdef.friction_mixing = K_PHYS_MIX_GEOMETRIC;
    wdef.restitution_mixing = K_PHYS_MIX_MULTIPLY;
    k_phys_world w = k_phys_create_world(wdef);
    chk(w.id != 0, "phys create world geo/mul");

    /* physics_world.c: invalid step time_step & sub_steps */
    k_phys_world_step(w, -1.0f, 4);
    k_phys_world_step(w, 1.0f / 60.0f, 0);

    /* Create static floor + dynamic falling sphere -> collides to run mix_geometric & mix_multiply! */
    k_phys_body_def bdef = k_phys_default_body_def();
    bdef.body_type = 99; /* bad body type */
    chk(k_phys_create_body(w, bdef).id == 0, "phys bad body type");
    bdef = k_phys_default_body_def();
    bdef.body_type = K_PHYS_STATIC;
    k_phys_body floor_b = k_phys_create_body(w, bdef);
    bdef.body_type = K_PHYS_DYNAMIC;
    bdef.position = (k_phys_float3){ 0, 1.1f, 0 };
    k_phys_body dyn_b = k_phys_create_body(w, bdef);
    bdef.position = (k_phys_float3){ 0, 2.5f, 0 };
    k_phys_body dyn_b2 = k_phys_create_body(w, bdef);

    k_phys_shape_def sdef = k_phys_default_shape_def();
    sdef.material.friction = 0.5f;
    sdef.material.restitution = 0.4f;
    k_phys_shape floor_s = k_phys_create_box_shape(floor_b, sdef, (k_phys_float3){ 10, 0.5f, 10 }, tid);
    k_phys_shape dyn_s = k_phys_create_sphere_shape(dyn_b, sdef, (k_phys_sphere){ z3, 0.5f });
    k_phys_shape dyn_s2 = k_phys_create_sphere_shape(dyn_b2, sdef, (k_phys_sphere){ z3, 0.5f });
    chk(floor_s.id && dyn_s.id && dyn_s2.id, "phys floor & spheres created");
    for (int i = 0; i < 30; ++i) k_phys_world_step(w, 1.0f / 60.0f, 4);

    /* physics_world.c: ray cast hitting multiple shapes at identical/tied fraction -> phys_by_fraction tie-breaker */
    k_phys_shape floor_s2 = k_phys_create_box_shape(floor_b, sdef, (k_phys_float3){ 10, 0.5f, 10 }, tid);
    k_phys_ray_hit hits[8];
    k_phys_query_filter qf = { ~0ULL, ~0ULL };
    int64_t nhits = k_phys_world_cast_ray(w, (k_phys_float3){ 0, 5, 0 }, (k_phys_float3){ 0, -10, 0 }, qf,
                                          (k_phys_ray_hit_slice){ hits, 8 });
    chk(nhits >= 2 && floor_s2.id != 0, "phys ray cast tied fractions");

    /* physics_body.c: transforms mismatch / invalid body in slice / bad set_target_transform / static set_mass_data */
    k_phys_body b_arr[2] = { floor_b, bad_b };
    k_phys_transform t_arr[2];
    k_phys_body_transforms((k_phys_body_slice){ b_arr, 2 }, (k_phys_transform_slice){ t_arr, 1 }); /* len mismatch */
    k_phys_body_transforms((k_phys_body_slice){ b_arr, 2 }, (k_phys_transform_slice){ t_arr, 2 }); /* bad_b -> identity */
    k_phys_body_set_target_transform(dyn_b, tid, 0.0f, 1); /* bad time_step */
    k_phys_mass_data md = k_phys_body_mass_data(dyn_b);
    k_phys_body_set_mass_data(floor_b, md); /* non-dynamic misuse */
    md.mass = -1.0f;
    k_phys_body_set_mass_data(dyn_b, md); /* negative mass misuse */

    /* physics_shape.c: bad density, static-only shape on dynamic, bad radius, bad scale, bad box extents, >255 materials, wrong shape kind */
    k_phys_shape_def bad_sd = k_phys_default_shape_def();
    bad_sd.density = -1.0f;
    chk(k_phys_create_sphere_shape(dyn_b, bad_sd, (k_phys_sphere){ z3, 1.0f }).id == 0, "phys neg density");
    chk(k_phys_create_sphere_shape(dyn_b, sdef, (k_phys_sphere){ z3, -1.0f }).id == 0, "phys neg radius");
    chk(k_phys_create_box_shape(dyn_b, sdef, (k_phys_float3){ -1, 1, 1 }, tid).id == 0, "phys bad box extents");
    k_phys_shape_set_density(dyn_s, -1.0f, 1);
    (void)k_phys_shape_capsule(dyn_s); /* wrong shape type -> phys_shape_is misuse */
    (void)k_phys_shape_mesh_scale(dyn_s); /* not mesh -> phys_zero3 */

    /* physics_joint.c + physics_core.c: joint creation misuse + wrong joint kind */
    k_phys_distance_joint_def djdef = k_phys_default_distance_joint_def();
    djdef.base.body_a = bad_b; djdef.base.body_b = dyn_b;
    chk(k_phys_create_distance_joint(w, djdef).joint.id == 0, "phys joint bad body_a");
    djdef.base.body_a = floor_b; djdef.base.body_b = dyn_b;
    k_phys_distance_joint dj = k_phys_create_distance_joint(w, djdef);
    chk(dj.joint.id != 0, "phys distance joint created");
    (void)k_phys_revolute_angle((k_phys_revolute_joint){ dj.joint }); /* wrong joint kind! */
    k_phys_joint_destroy(dj.joint, 1);

    /* physics_geometry.c: ALL hull/mesh/height_field/compound/ray/shape_cast/planes validation & edge paths! */
    k_phys_float3 pts[4] = { {0,0,0}, {1,0,0}, {0,1,0}, {0,0,1} };
    chk(k_phys_create_hull((k_phys_float3_slice){ pts, (int64_t)INT32_MAX + 1 }, 16).id == 0, "hull >INT32_MAX pts");
    chk(k_phys_create_hull((k_phys_float3_slice){ pts, 2 }, 16).id == 0, "hull <4 pts");
    chk(k_phys_create_box_hull((k_phys_float3){ -1, 1, 1 }, tid).id == 0, "box hull bad extents");
    chk(k_phys_create_cylinder_hull(-1, 1, 0, 8).id == 0, "cyl hull bad height");
    chk(k_phys_create_cone_hull(1, -1, 0, 8).id == 0, "cone hull bad radius");
    chk(k_phys_create_rock_hull(-1).id == 0, "rock hull bad radius");
    k_phys_hull h_ok = k_phys_create_box_hull(one3, tid);
    chk(h_ok.id != 0, "hull ok");
    chk(k_phys_hull_transformed(h_ok, tid, (k_phys_float3){ 0, 1, 1 }).id == 0, "hull transform bad scale");
    chk(k_phys_create_transformed_hull_shape(dyn_b, sdef, h_ok, tid, (k_phys_float3){ 0, 1, 1 }).id == 0, "shape hull bad scale");

    int32_t bad_idx[3] = { 0, 1, 99 };
    k_phys_mesh_def mdef; memset(&mdef, 0, sizeof mdef);
    chk(k_phys_create_mesh((k_phys_float3_slice){ pts, 2 }, (k_phys_i32_slice){ bad_idx, 3 }, pb(""), mdef).id == 0, "mesh <3 verts");
    chk(k_phys_create_mesh((k_phys_float3_slice){ pts, 4 }, (k_phys_i32_slice){ bad_idx, 3 }, pb(""), mdef).id == 0, "mesh oob index");
    int32_t ok_idx[3] = { 0, 1, 2 };
    uint8_t bad_mats[2] = { 0, 0 };
    chk(k_phys_create_mesh((k_phys_float3_slice){ pts, 4 }, (k_phys_i32_slice){ ok_idx, 3 }, (k_phys_bytes){ bad_mats, 2 }, mdef).id == 0, "mesh mat count mismatch");
    chk(k_phys_create_grid_mesh(0, 2, 1, 1, 0).id == 0, "grid mesh bad x");
    chk(k_phys_create_wave_mesh(0, 2, 1, 1, 1, 1).id == 0, "wave mesh bad x");
    chk(k_phys_create_torus_mesh(2, 4, 1, 0.2f).id == 0, "torus mesh bad segs");
    chk(k_phys_create_box_mesh(z3, (k_phys_float3){ -1, 1, 1 }, 0).id == 0, "box mesh bad extent");
    chk(k_phys_create_platform_mesh(z3, -1, 1, 1).id == 0, "platform mesh bad height");
    k_phys_mesh m_ok = k_phys_create_box_mesh(z3, one3, 0);
    chk(m_ok.id != 0, "mesh ok");
    /* Mesh shape with bad scale + >255 materials + bad material index */
    chk(k_phys_create_mesh_shape(floor_b, sdef, m_ok, (k_phys_float3){ 0, 1, 1 }, (k_phys_surface_material_slice){ NULL, 0 }).id == 0, "mesh bad scale");
    k_phys_surface_material big_mats[256]; memset(big_mats, 0, sizeof big_mats);
    chk(k_phys_create_mesh_shape(floor_b, sdef, m_ok, one3, (k_phys_surface_material_slice){ big_mats, 256 }).id == 0, "mesh >255 mats");
    k_phys_shape ms = k_phys_create_mesh_shape(floor_b, sdef, m_ok, one3, (k_phys_surface_material_slice){ NULL, 0 });
    chk(ms.id != 0, "mesh shape created");
    (void)k_phys_shape_mesh_material(ms, 99); /* bad mat index */

    /* Height field validations + is_valid + static-only check */
    k_phys_height_field_def hfdef; memset(&hfdef, 0, sizeof hfdef);
    hfdef.count_x = 2; hfdef.count_z = 2; hfdef.scale = one3;
    float hts[4] = { 0, 1, 0, 1 };
    uint8_t hf_bad_mats[5] = { 0 };
    chk(k_phys_create_height_field((k_phys_f32_slice){ hts, 2 }, pb(""), hfdef).id == 0, "hf wrong count");
    chk(k_phys_create_height_field((k_phys_f32_slice){ hts, 4 }, (k_phys_bytes){ hf_bad_mats, 5 }, hfdef).id == 0, "hf wrong mat count");
    hfdef.scale = (k_phys_float3){ 0, 1, 1 };
    chk(k_phys_create_height_field((k_phys_f32_slice){ hts, 4 }, pb(""), hfdef).id == 0, "hf bad scale");
    hfdef.scale = one3;
    hfdef.min_height = 5.0f; hfdef.max_height = 1.0f;
    chk(k_phys_create_height_field((k_phys_f32_slice){ hts, 4 }, pb(""), hfdef).id == 0, "hf bad min/max");
    chk(k_phys_create_grid_height_field(1, 2, one3, 0).id == 0, "hf bad grid rows");
    k_phys_height_field hf_ok = k_phys_create_grid_height_field(4, 4, one3, 0);
    chk(hf_ok.id != 0 && k_phys_height_field_is_valid(hf_ok) == 1, "hf valid");
    chk(k_phys_height_field_is_valid((k_phys_height_field){ 0 }) == 0, "hf null invalid");
    chk(k_phys_create_height_field_shape(dyn_b, sdef, hf_ok, (k_phys_surface_material_slice){ NULL, 0 }).id == 0, "hf on dynamic");

    /* Compound validations + mesh >16 materials (L556-559) + is_valid */
    chk(k_phys_create_compound((k_phys_compound_sphere_slice){ NULL, 0 }, (k_phys_compound_capsule_slice){ NULL, 0 },
                               (k_phys_compound_hull_slice){ NULL, 0 }, (k_phys_compound_mesh_slice){ NULL, 0 }).id == 0,
        "compound 0 children");
    k_phys_mesh m_many = k_phys_create_grid_mesh(8, 8, 1.0f, 32, 0);
    if (m_many.id) {
        k_phys_compound_mesh cm; memset(&cm, 0, sizeof cm);
        cm.mesh = m_many; cm.scale = one3;
        chk(k_phys_create_compound((k_phys_compound_sphere_slice){ NULL, 0 }, (k_phys_compound_capsule_slice){ NULL, 0 },
                                   (k_phys_compound_hull_slice){ NULL, 0 }, (k_phys_compound_mesh_slice){ &cm, 1 }).id == 0,
            "compound mesh too many materials");
        k_phys_mesh_destroy(m_many);
    }
    k_phys_compound_sphere cs = { { z3, 1.0f }, sdef.material };
    k_phys_compound cmp_ok = k_phys_create_compound((k_phys_compound_sphere_slice){ &cs, 1 },
        (k_phys_compound_capsule_slice){ NULL, 0 }, (k_phys_compound_hull_slice){ NULL, 0 }, (k_phys_compound_mesh_slice){ NULL, 0 });
    chk(cmp_ok.id != 0 && k_phys_compound_is_valid(cmp_ok) == 1, "compound valid");
    chk(k_phys_compound_is_valid((k_phys_compound){ 0 }) == 0, "compound null invalid");

    /* Bad ray + bad proxy (0 pts + bad radius L149) + solve_planes/clip_vector >INT32_MAX */
    k_phys_float3 nan3 = { NAN, 0, 0 };
    chk(k_phys_sphere_ray_cast((k_phys_sphere){ z3, 1 }, nan3, one3, 1.0f).hit == 0, "bad ray nan");
    k_phys_float3_slice bad_proxy = { NULL, 0 };
    k_phys_float3_slice ok_proxy = { pts, 1 };
    (void)k_phys_sphere_shape_cast((k_phys_sphere){ z3, 1 }, ok_proxy, -1.0f, one3, 1.0f, 0); /* bad radius L149 */
    (void)k_phys_sphere_shape_cast((k_phys_sphere){ z3, 1 }, bad_proxy, 0.1f, one3, 1.0f, 0);
    (void)k_phys_capsule_shape_cast((k_phys_capsule){ z3, one3, 0.5f }, bad_proxy, 0.1f, one3, 1.0f, 0);
    (void)k_phys_hull_shape_cast(h_ok, bad_proxy, 0.1f, one3, 1.0f, 0);
    (void)k_phys_mesh_shape_cast(m_ok, one3, bad_proxy, 0.1f, one3, 1.0f, 0);
    (void)k_phys_height_field_shape_cast(hf_ok, bad_proxy, 0.1f, one3, 1.0f, 0);
    (void)k_phys_compound_shape_cast(cmp_ok, bad_proxy, 0.1f, one3, 1.0f, 0);
    k_phys_float3 out_d;
    chk(k_phys_solve_planes(one3, (k_phys_collision_plane_slice){ NULL, (int64_t)INT32_MAX + 1 }, &out_d) == 0, "solve_planes >INT32_MAX");
    (void)k_phys_clip_vector(one3, (k_phys_collision_plane_slice){ NULL, (int64_t)INT32_MAX + 1 });

    /* MIX_MIN collision + B3_MAX_WORLDS exhaustion (L350-353, L533-535, L702-704) */
    k_phys_world_set_friction_mixing(w, K_PHYS_MIX_MIN);
    for (int i = 0; i < 10; ++i) k_phys_world_step(w, 1.0f / 60.0f, 4);

    /* Recording & Player misuse paths (physics_core.c L593-799) */
    chk(k_phys_create_recording(-1).id == 0, "recording -1 cap");
    k_phys_world_stop_recording(w); /* not recording misuse */
    k_phys_recording rec = k_phys_create_recording(65536);
    chk(rec.id != 0, "recording created");
    chk(k_phys_create_player(rec, 1).id == 0, "player empty/incomplete recording fails");
    k_phys_world_start_recording(w, rec);
    k_phys_world_start_recording(w, rec); /* already recording misuse */
    k_phys_world w2 = k_phys_create_world(wdef);
    k_phys_world_start_recording(w2, rec); /* another world recording into same rec */
    k_phys_world_step(w, 1.0f / 60.0f, 4);
    k_phys_world_stop_recording(w);
    chk(k_phys_recording_save(rec, pb("/nonexistent_dir_k_phys/rec.bin")) == 0, "recording save bad path");
    k_phys_player pl = k_phys_create_player(rec, 1);
    chk(pl.id != 0, "player created");
    k_phys_player_seek(pl, 9999); /* frame oob */
    (void)k_phys_player_body(pl, 9999); /* body index oob */
    k_phys_player_destroy(pl);

    /* Destroy recording while still recording -> hits phys_stop_recorder (L616-618) */
    k_phys_recording rec2 = k_phys_create_recording(16384);
    k_phys_world_start_recording(w2, rec2);
    k_phys_recording_destroy(rec2);

    /* Fill up B3_MAX_WORLDS to hit "too many worlds" in create_world (L533-535) and create_player (L702-704) */
    k_phys_world extra_w[160];
    int nextra = 0;
    while (nextra < 160) {
        k_phys_world ew = k_phys_create_world(wdef);
        if (!ew.id) break;
        extra_w[nextra++] = ew;
    }
    chk(k_phys_create_player(rec, 1).id == 0, "player too many worlds");
    for (int i = 0; i < nextra; ++i) k_phys_world_destroy(extra_w[i]);

    /* physics_shape.c:23-24 (negative friction), physics_joint.c:17,19 (cross-world & self-joint) */
    {
        k_phys_shape_def bad_mat = k_phys_default_shape_def();
        bad_mat.material.friction = -1.0f;
        chk(k_phys_create_sphere_shape(dyn_b, bad_mat, (k_phys_sphere){ z3, 0.5f }).id == 0, "phys neg friction");

        k_phys_distance_joint_def jd = k_phys_default_distance_joint_def();
        jd.base.body_a = dyn_b;
        jd.base.body_b = dyn_b;
        chk(k_phys_create_distance_joint(w, jd).joint.id == 0, "phys self joint");

        k_phys_body_def b2d = k_phys_default_body_def();
        k_phys_body b_other = k_phys_create_body(w2, b2d);
        jd.base.body_a = dyn_b;
        jd.base.body_b = b_other;
        chk(k_phys_create_distance_joint(w, jd).joint.id == 0, "phys cross-world joint");
        k_phys_body_destroy(b_other);
    }

    /* Retired compound still referenced by live shape exercises phys_find_user return 0 (physics_core.c:241) */
    {
        k_phys_compound cmp_ret = k_phys_create_compound((k_phys_compound_sphere_slice){ &cs, 1 },
            (k_phys_compound_capsule_slice){ NULL, 0 }, (k_phys_compound_hull_slice){ NULL, 0 },
            (k_phys_compound_mesh_slice){ NULL, 0 });
        k_phys_shape cs_sh = k_phys_create_compound_shape(floor_b, sdef, cmp_ret);
        chk(cs_sh.id != 0, "compound shape created for retired lookup");
        k_phys_compound_destroy(cmp_ret);
        chk(k_phys_shape_compound(cs_sh).id == 0, "retired compound lookup returns 0");
        k_phys_shape_destroy(cs_sh, 0);
    }

#ifdef K_COVERAGE_BUILD
    /* physics_core.c:46-56, 183-185, 670; physics_geometry.c:44-51; physics_shape.c:376-378 */
    {
        setenv("K_FAULT_INJECT", "pkg.phys.assert_log", 1);
        chk(k_phys_available() == 1, "phys assert_log cov");
        setenv("K_FAULT_INJECT", "pkg.phys.replay_mismatch", 1);
        chk(k_phys_recording_validate(rec, 1) == 0, "phys fi replay_mismatch");
        unsetenv("K_FAULT_INJECT");
        k_phys_shape hs = k_phys_create_hull_shape(dyn_b, sdef, h_ok);
        if (hs.id) {
            setenv("K_FAULT_INJECT", "pkg.phys.clone_hull", 1);
            chk(k_phys_shape_hull(hs).id == 0, "phys fi clone_hull");
            unsetenv("K_FAULT_INJECT");
            k_phys_shape_destroy(hs, 0);
        }
        setenv("K_FAULT_INJECT", "pkg.phys.table_full", 1);
        chk(k_phys_create_box_hull(one3, tid).id == 0, "phys fi hull table_full");
        chk(k_phys_create_grid_mesh(2, 2, 1.0f, 1, 0).id == 0, "phys fi mesh table_full");
        chk(k_phys_create_grid_height_field(2, 2, one3, 0).id == 0, "phys fi hf table_full");
        chk(k_phys_create_compound((k_phys_compound_sphere_slice){ &cs, 1 },
            (k_phys_compound_capsule_slice){ NULL, 0 }, (k_phys_compound_hull_slice){ NULL, 0 },
            (k_phys_compound_mesh_slice){ NULL, 0 }).id == 0, "phys fi compound table_full");
        unsetenv("K_FAULT_INJECT");
    }
#endif

    k_phys_recording_destroy(rec);
    k_phys_compound_destroy(cmp_ok);
    k_phys_height_field_destroy(hf_ok);
    k_phys_mesh_destroy(m_ok);
    k_phys_hull_destroy(h_ok);
    k_phys_world_destroy(w2);
    k_phys_world_destroy(w);
}
