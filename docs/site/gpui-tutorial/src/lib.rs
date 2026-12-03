//! WASM + Native GPUI entry point for the K Language interactive beginner tutorial.

pub mod app;
pub mod book;
pub mod glossary;
pub mod lessons;
pub mod spotlight;
pub mod stage;
pub mod visuals;
pub mod vm;

/// Ask the browser host to fetch an anime illustration JPEG asynchronously (no-op on native).
pub fn request_art(slug: &str) {
    #[cfg(target_family = "wasm")]
    web::load_art_js(slug);
    #[cfg(not(target_family = "wasm"))]
    let _ = slug;
}

#[cfg(target_family = "wasm")]
mod web {
    use crate::app::KlangTutorialApp;
    use gpui::{App, Bounds, WindowBounds, WindowHandle, WindowOptions, prelude::*, px, size};
    use kui::{
        foundation::{AccentPalette, Theme, ThemeMode, init},
        primitives::control::UiLanguage,
    };
    use std::cell::{Cell, RefCell};
    use wasm_bindgen::prelude::wasm_bindgen;

    struct Host {
        app: gpui::AsyncApp,
        window: WindowHandle<KlangTutorialApp>,
    }

    thread_local! {
        static HOST: RefCell<Option<Host>> = const { RefCell::new(None) };
        static ACCENT: Cell<AccentPalette> = Cell::default();
    }

    #[wasm_bindgen(inline_js = "
        export function tutorialReady() { queueMicrotask(() => window.klangTutorialReady?.()); }
        export function editorRegion(x, y, w, h, up, down) { window.klangEditorScroll?.(x, y, w, h, up, down); }
        export function loadArt(slug) { window.klangLoadArt?.(slug); }
    ")]
    extern "C" {
        #[wasm_bindgen(js_name = tutorialReady)]
        fn tutorial_ready();
        #[wasm_bindgen(js_name = editorRegion)]
        fn editor_region(x: f32, y: f32, w: f32, h: f32, up: bool, down: bool);
        #[wasm_bindgen(js_name = loadArt)]
        pub(crate) fn load_art_js(slug: &str);
    }

    fn apply_theme(dark: bool, reduced: bool, cx: &mut App) -> bool {
        let mode = if dark {
            ThemeMode::Dark
        } else {
            ThemeMode::Light
        };
        let cur = Theme::global(cx);
        if cur.mode == mode && cur.reduced_motion == reduced {
            return false;
        }
        cx.update_global::<Theme, _>(|t, _| {
            t.set_mode(mode);
            t.reduced_motion = reduced;
        });
        cx.refresh_windows();
        true
    }

    #[wasm_bindgen]
    pub fn start(
        dark: bool,
        reduced: bool,
        accent_light: u32,
        accent_dark: u32,
        cjk_font: Vec<u8>,
    ) {
        std::panic::set_hook(Box::new(console_error_panic_hook::hook));
        gpui_platform::web_init();
        gpui_platform::application().run(move |cx: &mut App| {
            let mut fonts = vec![
                std::borrow::Cow::Borrowed(include_bytes!("../assets/LatinRegular.ttf").as_slice()),
                std::borrow::Cow::Borrowed(include_bytes!("../assets/LatinMedium.ttf").as_slice()),
                std::borrow::Cow::Borrowed(
                    include_bytes!("../assets/LatinSemiBold.ttf").as_slice(),
                ),
                std::borrow::Cow::Borrowed(
                    include_bytes!("../assets/FiraCode-Regular.ttf").as_slice(),
                ),
            ];
            if !cjk_font.is_empty() {
                fonts.push(std::borrow::Cow::Owned(cjk_font));
            }
            let _ = cx.text_system().add_fonts(fonts);

            cx.set_global(UiLanguage::Chinese);
            cx.set_global(kui::primitives::editor::EditorScrollRegion(
                |b, up, down| {
                    editor_region(
                        b.left().into(),
                        b.top().into(),
                        b.size.width.into(),
                        b.size.height.into(),
                        up,
                        down,
                    );
                },
            ));
            init(cx);
            if accent_light != 0 || accent_dark != 0 {
                Theme::global_mut(cx).set_accent(AccentPalette {
                    light: gpui::rgba(accent_light).into(),
                    dark: gpui::rgba(accent_dark).into(),
                });
            }
            apply_theme(dark, reduced, cx);

            let bounds = Bounds::centered(None, size(px(1200.), px(760.)), cx);
            let window = cx
                .open_window(
                    WindowOptions {
                        window_bounds: Some(WindowBounds::Windowed(bounds)),
                        inactive_frame_interval: None,
                        ..Default::default()
                    },
                    |w, cx| cx.new(|cx| KlangTutorialApp::new(w, cx)),
                )
                .expect("open K tutorial GPUI window");

            HOST.set(Some(Host {
                app: cx.to_async(),
                window,
            }));
            cx.activate(true);
            tutorial_ready();
        });
    }

    #[wasm_bindgen]
    pub fn set_preferences(dark: bool, reduced: bool) {
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                let changed = h.app.update(|cx| apply_theme(dark, reduced, cx));
                if changed {
                    h.app.update(|cx| {
                        let _ = h.window.update(cx, |app, w, cx| {
                            app.sync_theme(cx);
                            w.refresh();
                            w.bounds_changed(cx);
                        });
                    });
                }
            }
        });
    }

    #[wasm_bindgen]
    pub fn set_accent(light: u32, dark: u32) {
        let palette = AccentPalette {
            light: gpui::rgba(light).into(),
            dark: gpui::rgba(dark).into(),
        };
        if ACCENT.replace(palette) == palette {
            return;
        }
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    cx.update_global::<Theme, _>(|t, _| t.set_accent(palette));
                    cx.refresh_windows();
                });
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |app, w, cx| {
                        app.sync_theme(cx);
                        w.refresh();
                        w.bounds_changed(cx);
                    });
                });
            }
        });
    }

    #[wasm_bindgen]
    pub fn load_code(code: String) {
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |app, w, cx| {
                        app.load_external_code(&code, w, cx);
                        w.refresh();
                    });
                });
            }
        });
    }

    #[wasm_bindgen]
    pub fn select_lesson(idx: usize) {
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |app, w, cx| {
                        app.load_lesson(idx, w, cx);
                        w.refresh();
                    });
                });
            }
        });
    }

    #[wasm_bindgen]
    pub fn select_step(step: usize) {
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |app, w, cx| {
                        app.go_step(step, cx);
                        w.refresh();
                    });
                });
            }
        });
    }

    #[wasm_bindgen]
    pub fn set_inspector(tab: u8) {
        use crate::app::InspectorTab;
        let next = match tab {
            1 => InspectorTab::Memory,
            2 => InspectorTab::Challenge,
            3 => InspectorTab::Terms,
            _ => InspectorTab::Output,
        };
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |app, w, cx| {
                        app.set_inspector_tab(next, cx);
                        w.refresh();
                    });
                });
            }
        });
    }

    #[wasm_bindgen]
    pub fn set_edit_mode(edit: bool) {
        use crate::app::CodePaneMode;
        let mode = if edit {
            CodePaneMode::Edit
        } else {
            CodePaneMode::Spotlight
        };
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |app, w, cx| {
                        app.set_code_mode(mode, w, cx);
                        w.refresh();
                    });
                });
            }
        });
    }

    #[wasm_bindgen]
    pub fn set_illustration(slug: String, bytes: Vec<u8>) {
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |v, w, cx| {
                        v.insert_illustration(slug, bytes, cx);
                        w.refresh();
                    });
                });
            }
        });
    }

    #[wasm_bindgen]
    pub fn request_snapshot() {
        HOST.with_borrow(|h| {
            if let Some(h) = h {
                h.app.update(|cx| {
                    let _ = h.window.update(cx, |_, w, cx| w.bounds_changed(cx));
                });
            }
        });
    }
}

#[cfg(all(test, not(target_family = "wasm")))]
mod tests {
    use crate::{app::KlangTutorialApp, glossary, lessons::LESSONS, vm};
    use gpui::{BorrowAppContext, TestAppContext, px, size};
    use kui::{
        foundation::{Theme, ThemeMode},
        primitives::control::UiLanguage,
    };

    #[test]
    fn all_sixteen_chapters_vm_terms_and_challenges_pass() {
        assert_eq!(LESSONS.len(), 16);
        assert!(glossary::GLOSSARY.len() >= 70);
        for (idx, lesson) in LESSONS.iter().enumerate() {
            let blocks = crate::book::chapter_blocks(idx);
            let steps = crate::book::chapter_steps(idx);
            let spotlights = crate::spotlight::chapter_spotlights(idx);
            assert_eq!(
                spotlights.len(),
                steps.len(),
                "Chapter {} spotlight count ({}) != step count ({})",
                lesson.num,
                spotlights.len(),
                steps.len()
            );
            for (sp_i, sp) in spotlights.iter().enumerate() {
                let line_cnt = sp.code.lines().count();
                assert!(
                    sp.focus.0 >= 1 && sp.focus.0 <= sp.focus.1 && sp.focus.1 <= line_cnt,
                    "Chapter {} step {} spotlight focus {:?} out of 1..={}",
                    lesson.num,
                    sp_i,
                    sp.focus,
                    line_cnt
                );
                for &ln in sp.added {
                    assert!(
                        ln >= 1 && ln <= line_cnt,
                        "Chapter {} step {} added line {} out of 1..={}",
                        lesson.num,
                        sp_i,
                        ln,
                        line_cnt
                    );
                }
                for co in sp.callouts {
                    assert!(
                        co.line >= 1 && co.line <= line_cnt,
                        "Chapter {} step {} callout line {} out of 1..={}",
                        lesson.num,
                        sp_i,
                        co.line,
                        line_cnt
                    );
                }
                let sr = vm::run_k(sp.code);
                assert!(
                    sr.ok,
                    "Chapter {} step {} spotlight `{}` failed to run: {:?}",
                    lesson.num, sp_i, sp.caption, sr.error
                );
            }
            assert!(
                steps.len() >= 3,
                "Chapter {} should have at least 3 progressive steps",
                lesson.num
            );
            let mut cursor = 0usize;
            let mut stage_count = 0usize;
            let mut summary_count = 0usize;
            let mut art_count = 0usize;
            for (s_i, st) in steps.iter().enumerate() {
                if let Some(a) = st.art {
                    art_count += 1;
                    let art_path = format!(
                        "{}/www/illustrations/{}.jpg",
                        env!("CARGO_MANIFEST_DIR"),
                        a.slug
                    );
                    let bytes = std::fs::read(&art_path)
                        .unwrap_or_else(|e| panic!("Missing illustration `{art_path}`: {e}"));
                    assert!(
                        bytes.len() > 10_000 && bytes[0] == 0xFF && bytes[1] == 0xD8,
                        "Illustration `{art_path}` is not a valid JPEG"
                    );
                }
                assert_eq!(
                    st.block_start, cursor,
                    "Chapter {} step {} has non-contiguous block_start ({} != {})",
                    lesson.num, s_i, st.block_start, cursor
                );
                assert!(
                    st.block_end >= st.block_start && st.block_end <= blocks.len(),
                    "Chapter {} step {} has invalid block range {}..{} (len {})",
                    lesson.num,
                    s_i,
                    st.block_start,
                    st.block_end,
                    blocks.len()
                );
                cursor = st.block_end;
                if st.embed_stage {
                    stage_count += 1;
                }
                if st.show_summary {
                    summary_count += 1;
                }
            }
            assert_eq!(
                cursor,
                blocks.len(),
                "Chapter {} progressive steps did not cover all {} blocks",
                lesson.num,
                blocks.len()
            );
            assert_eq!(
                stage_count, 1,
                "Chapter {} must embed its interactive simulator exactly once",
                lesson.num
            );
            assert_eq!(
                summary_count, 1,
                "Chapter {} must show chapter summary once",
                lesson.num
            );
            assert!(
                art_count >= 1,
                "Chapter {} must include at least one anime illustration",
                lesson.num
            );
            for block in blocks {
                if let crate::book::BookBlock::CodeSample { title, code, .. } = block {
                    let r = vm::run_k(code);
                    assert!(r.ok, "Chapter {} sample `{title}` failed: {:?}", lesson.num, r.error);
                }
            }
            for &tid in lesson.terms {
                assert!(
                    glossary::lookup(tid).is_some(),
                    "Chapter {} missing glossary entry for term `{tid}`",
                    lesson.num
                );
            }
            let start = vm::run_k(lesson.starter);
            assert!(
                start.ok,
                "Chapter {} starter failed: {:?}",
                lesson.num,
                start.error
            );
            assert!(
                !(lesson.check)(&start),
                "Chapter {} starter should not pre-solve challenge",
                lesson.num
            );
            let sol = vm::run_k(lesson.solution);
            assert!(
                sol.ok,
                "Chapter {} solution failed: {:?}",
                lesson.num,
                sol.error
            );
            assert!(
                (lesson.check)(&sol),
                "Chapter {} solution did not pass check; outputs={:?}",
                lesson.num,
                sol.outputs
            );
            for pr in lesson.presets {
                let rp = vm::run_k(pr.code);
                let is_err = pr.label.contains("漏") || pr.label.contains("试改");
                if is_err {
                    assert!(!rp.ok, "Error preset {} unexpectedly succeeded", pr.label);
                } else {
                    assert!(rp.ok, "Preset {} failed: {:?}", pr.label, rp.error);
                }
            }
        }
    }

    #[test]
    fn gpui_tutorial_renders_all_lessons_and_dark_mode_without_panic() {
        let mut app = TestAppContext::single();
        app.update(|cx| {
            kui::init(cx);
            cx.set_global(UiLanguage::Chinese);
        });
        let (view, window) = app.add_window_view(KlangTutorialApp::new);
        window.simulate_resize(size(px(1240.), px(780.)));
        window.run_until_parked();

        // Render every lesson and step through every progressive beat + full-chapter mode
        for idx in 0..LESSONS.len() {
            window.update(|w, cx| {
                view.update(cx, |v, cx| v.load_lesson(idx, w, cx));
            });
            window.run_until_parked();
            let n_steps = crate::book::chapter_steps(idx).len();
            for s in 1..n_steps {
                window.update(|_, cx| {
                    view.update(cx, |v, cx| v.go_step(s, cx));
                });
                window.run_until_parked();
            }
        }

        // Switch to dark mode + full-chapter view + all 4 inspector tabs + edit mode + responsive widths
        window.update(|w, cx| {
            cx.update_global::<Theme, _>(|t, _| t.set_mode(ThemeMode::Dark));
            assert!(kui::components::pro_chrome::ProPalette::get(cx).dark);
            cx.refresh_windows();
            view.update(cx, |v, cx| {
                v.sync_theme(cx);
                v.set_show_all_steps(true, cx);
                v.load_lesson(1, w, cx);
                v.set_inspector_tab(crate::app::InspectorTab::Memory, cx);
                v.set_inspector_tab(crate::app::InspectorTab::Challenge, cx);
                v.set_inspector_tab(crate::app::InspectorTab::Terms, cx);
                v.set_code_mode(crate::app::CodePaneMode::Edit, w, cx);
                v.load_external_code("fn main() {\n    print(\"你好，GPUI！\");\n}", w, cx);
            });
        });
        window.run_until_parked();

        // Toggle back from dark mode to light mode and verify palette flips cleanly
        window.update(|w, cx| {
            cx.update_global::<Theme, _>(|t, _| t.set_mode(ThemeMode::Light));
            assert!(!kui::components::pro_chrome::ProPalette::get(cx).dark);
            cx.refresh_windows();
            view.update(cx, |v, cx| v.sync_theme(cx));
            w.refresh();
        });
        window.run_until_parked();

        // Exercise narrow stacked layout and wide desktop layout
        for (rw, rh) in [(780., 680.), (1024., 720.), (1440., 860.)] {
            window.simulate_resize(size(px(rw), px(rh)));
            window.run_until_parked();
        }
    }
}
