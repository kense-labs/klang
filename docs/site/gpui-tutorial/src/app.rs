//! Unified Full-Page Interactive K Language Book built in Rust + GPUI + KUI.
//!
//! Single cohesive editorial canvas (max 1080px centered):
//! - Top slim chapter bar with 4-part 16-chapter directory & 77-term searchable dictionary
//! - Chapter story lead + full-width bespoke GPUI interactive simulator
//! - Balanced 2-column body: Left = Core Reading + Live Inline Term Translator + Takeaways;
//!   Right = One compact, self-contained K Code & Terminal block + Hands-On prompt.
//! - Pinned bottom chapter navigation bar.

use std::{
    collections::{BTreeMap, BTreeSet},
    rc::Rc,
    sync::Arc,
};

use gpui::{prelude::*, *};
use kui::{
    components::pro_chrome::{
        ProBtnStyle, ProPalette, ProSelectionSensor, ProTone, pro_badge, pro_btn, pro_card_shadow,
        pro_mark_selected, pro_modal_appear, pro_selection_sensor, pro_tactile, pro_toast_banner,
        pro_underline_indicator,
    },
    foundation::Theme,
    primitives::{
        editor::{EditEvent, Editor, EditorShortcutEvent, InputMode, RunStyler},
        pro_icons::{ProIcon, pro_icon},
    },
};
use web_time::Instant;

use crate::{
    book::{self, ArtSpec, BookBlock, BookStep},
    glossary::{self, CATEGORIES, GlossaryEntry},
    lessons::{LESSONS, LessonSpec, PARTS},
    spotlight::{self, CodeSpotlight},
    stage::{SimCmd, SimState, StageData, StageInspect, render_stage},
    visuals::{self, FigureId},
    vm::{self, RunResult},
};

#[derive(Clone, Copy, PartialEq, Eq)]
enum TerminalTab {
    Output,
    Memory,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum CodePaneMode {
    Spotlight,
    Edit,
}

/// Root GPUI view for the 16-chapter K Language zero-to-mastery interactive tutorial.
pub struct KlangTutorialApp {
    lesson_idx: usize,
    current_step: usize,
    max_reached_step: usize,
    show_all_steps: bool,
    code_mode: CodePaneMode,
    preset_idx: usize,
    completed: BTreeSet<usize>,
    code_editor: Entity<Editor>,
    search_editor: Entity<Editor>,
    last_run: RunResult,
    spotlight_run: RunResult,
    step_cursor: Option<usize>,
    term_tab: TerminalTab,
    term_sensor: ProSelectionSensor,
    scroll_handle: ScrollHandle,
    editor_expanded: bool,
    hint_open: bool,
    sim: SimState,
    pool_seq: usize,
    inspect: Option<StageInspect>,
    selected_term: Option<&'static GlossaryEntry>,
    chapters_open: bool,
    glossary_open: bool,
    glossary_cat: &'static str,
    art_cache: BTreeMap<String, Arc<Image>>,
    art_requested: BTreeSet<&'static str>,
    lightbox_art: Option<ArtSpec>,
    toast: Option<(SharedString, Instant)>,
    _subs: Vec<Subscription>,
}

impl KlangTutorialApp {
    pub fn new(w: &mut Window, cx: &mut Context<Self>) -> Self {
        let initial_dark = ProPalette::get(cx).dark;
        let code_editor = cx.new(|cx| {
            let mut ed = Editor::new("K 语言代码编辑器", InputMode::Multi, w, cx);
            ed.font_size = 12.5;
            ed.set_command_submit(true);
            ed.set_placeholder("在这里编写或修改 K 语言代码，按 Cmd/Ctrl + Enter 运行...");
            ed.set_run_styler(make_klang_styler(initial_dark));
            ed
        });
        let search_editor = cx.new(|cx| {
            let mut ed = Editor::new("搜索专业名词", InputMode::Search, w, cx);
            ed.font_size = 13.0;
            ed.set_placeholder("搜索任意词，例如：数据栈、内联存储、切片、根、BCE、Cordis...");
            ed
        });

        let sub_theme = cx.observe_global::<Theme>(|this, cx| {
            let dark = ProPalette::get(cx).dark;
            this.code_editor.update(cx, |ed, cx| {
                ed.set_run_styler(make_klang_styler(dark));
                cx.notify();
            });
            cx.notify();
        });
        let sub_submit = cx.subscribe_in(
            &code_editor,
            w,
            |this, _, ev: &EditorShortcutEvent, _, cx| {
                if *ev == EditorShortcutEvent::CommandSubmit {
                    this.run_code(false, cx);
                }
            },
        );
        let sub_code_change = cx.subscribe(&code_editor, |this, _, ev: &EditEvent, cx| {
            if *ev == EditEvent::Changed {
                this.step_cursor = None;
                cx.notify();
            }
        });
        let sub_search = cx.subscribe(&search_editor, |_, _, ev: &EditEvent, cx| {
            if *ev == EditEvent::Changed {
                cx.notify();
            }
        });

        let mut app = Self {
            lesson_idx: 0,
            current_step: 0,
            max_reached_step: 0,
            show_all_steps: false,
            code_mode: CodePaneMode::Spotlight,
            preset_idx: 0,
            completed: BTreeSet::new(),
            code_editor,
            search_editor,
            last_run: RunResult {
                ok: true,
                outputs: Vec::new(),
                steps: Vec::new(),
                error: None,
                final_vars: Vec::new(),
            },
            spotlight_run: RunResult {
                ok: true,
                outputs: Vec::new(),
                steps: Vec::new(),
                error: None,
                final_vars: Vec::new(),
            },
            step_cursor: None,
            term_tab: TerminalTab::Output,
            term_sensor: pro_selection_sensor(),
            scroll_handle: ScrollHandle::new(),
            editor_expanded: false,
            hint_open: false,
            sim: SimState::for_chapter(0),
            pool_seq: 12,
            inspect: None,
            selected_term: None,
            chapters_open: false,
            glossary_open: false,
            glossary_cat: "全部",
            art_cache: BTreeMap::new(),
            art_requested: BTreeSet::new(),
            lightbox_art: None,
            toast: None,
            _subs: vec![sub_theme, sub_submit, sub_code_change, sub_search],
        };
        app.load_lesson(0, w, cx);
        app
    }

    fn lesson(&self) -> &'static LessonSpec {
        &LESSONS[self.lesson_idx]
    }

    pub fn load_external_code(&mut self, code: &str, w: &Window, cx: &mut Context<Self>) {
        self.code_mode = CodePaneMode::Edit;
        self.code_editor.update(cx, |ed, cx| ed.set_value(code, w, cx));
        self.run_code(true, cx);
        self.toast("已载入代码并运行");
        cx.notify();
    }

    fn toast(&mut self, msg: impl Into<SharedString>) {
        self.toast = Some((msg.into(), Instant::now()));
    }

    pub fn load_lesson(&mut self, idx: usize, w: &Window, cx: &mut Context<Self>) {
        self.lesson_idx = idx.min(LESSONS.len() - 1);
        self.current_step = 0;
        self.max_reached_step = 0;
        self.code_mode = CodePaneMode::Spotlight;
        self.preset_idx = 0;
        self.editor_expanded = false;
        self.hint_open = false;
        self.sim = SimState::for_chapter(self.lesson_idx);
        self.pool_seq = 12;
        self.inspect = None;
        self.selected_term = self
            .lesson()
            .terms
            .first()
            .and_then(|tid| glossary::lookup(tid));
        self.chapters_open = false;
        self.lightbox_art = None;
        self.step_cursor = None;
        self.scroll_handle.set_offset(point(px(0.), px(0.)));
        self.prefetch_chapter_art(self.lesson_idx);
        self.sync_spotlight_run();
        let starter = self.lesson().starter;
        self.code_editor
            .update(cx, |ed, cx| ed.set_value(starter, w, cx));
        self.run_code(true, cx);
        cx.notify();
    }

    fn current_spotlight(&self) -> &'static CodeSpotlight {
        let list = spotlight::chapter_spotlights(self.lesson_idx);
        let idx = self.current_step.min(list.len().saturating_sub(1));
        &list[idx]
    }

    fn sync_spotlight_run(&mut self) {
        let code = self.current_spotlight().code;
        self.spotlight_run = vm::run_k(code);
    }

    fn enter_edit_from_spotlight(&mut self, w: &Window, cx: &mut Context<Self>) {
        let code = self.current_spotlight().code;
        self.code_mode = CodePaneMode::Edit;
        self.code_editor
            .update(cx, |ed, cx| ed.set_value(code, w, cx));
        self.run_code(true, cx);
        self.toast("已载入当前步骤代码，可自由修改并按 ⌘Enter 运行");
        cx.notify();
    }

    pub fn insert_illustration(&mut self, slug: String, bytes: Vec<u8>, cx: &mut Context<Self>) {
        if bytes.is_empty() {
            return;
        }
        self.art_cache
            .insert(slug, Arc::new(Image::from_bytes(ImageFormat::Jpeg, bytes)));
        cx.notify();
    }

    fn ensure_art(&mut self, slug: &'static str) {
        if self.art_cache.contains_key(slug) || !self.art_requested.insert(slug) {
            return;
        }
        #[cfg(target_family = "wasm")]
        {
            crate::request_art(slug);
        }
        #[cfg(not(target_family = "wasm"))]
        {
            let path = format!(
                "{}/www/illustrations/{slug}.jpg",
                env!("CARGO_MANIFEST_DIR")
            );
            if let Ok(bytes) = std::fs::read(&path)
                && !bytes.is_empty()
            {
                self.art_cache.insert(
                    slug.to_string(),
                    Arc::new(Image::from_bytes(ImageFormat::Jpeg, bytes)),
                );
            }
        }
    }

    fn prefetch_chapter_art(&mut self, idx: usize) {
        for st in book::chapter_steps(idx) {
            if let Some(a) = st.art {
                self.ensure_art(a.slug);
            }
        }
        if idx + 1 < LESSONS.len() {
            for st in book::chapter_steps(idx + 1) {
                if let Some(a) = st.art {
                    self.ensure_art(a.slug);
                    break;
                }
            }
        }
    }

    pub fn go_step(&mut self, step: usize, cx: &mut Context<Self>) {
        let len = book::chapter_steps(self.lesson_idx).len();
        let target = step.min(len.saturating_sub(1));
        self.current_step = target;
        self.max_reached_step = self.max_reached_step.max(target);
        self.code_mode = CodePaneMode::Spotlight;
        self.step_cursor = None;
        self.lightbox_art = None;
        self.prefetch_chapter_art(self.lesson_idx);
        self.sync_spotlight_run();
        if !self.show_all_steps {
            self.scroll_handle.set_offset(point(px(0.), px(0.)));
        }
        cx.notify();
    }

    pub fn set_show_all_steps(&mut self, show_all: bool, cx: &mut Context<Self>) {
        self.show_all_steps = show_all;
        if show_all {
            let last = book::chapter_steps(self.lesson_idx).len().saturating_sub(1);
            self.max_reached_step = self.max_reached_step.max(last);
        }
        cx.notify();
    }

    fn apply_code(&mut self, code: &str, silent: bool, w: &Window, cx: &mut Context<Self>) {
        self.code_mode = CodePaneMode::Edit;
        self.code_editor
            .update(cx, |ed, cx| ed.set_value(code, w, cx));
        self.run_code(silent, cx);
    }

    fn run_code(&mut self, silent_toast: bool, cx: &mut Context<Self>) {
        let src = self.code_editor.read(cx).value().to_string();
        let res = vm::run_k(&src);
        let lesson = self.lesson();
        let newly_solved = if (lesson.check)(&res) {
            self.completed.insert(self.lesson_idx)
        } else {
            false
        };
        self.last_run = res;
        self.step_cursor = None;
        if newly_solved {
            self.toast(format!("完成第 {} 章：{}", lesson.num, lesson.short_title));
        } else if !silent_toast && !self.last_run.ok {
            self.toast("发现一处小问题，看终端提示即可修复");
        }
        cx.notify();
    }

    fn step_forward(&mut self, cx: &mut Context<Self>) {
        let src = self.code_editor.read(cx).value().to_string();
        if self.step_cursor.is_none() {
            let res = vm::run_k(&src);
            let lesson = self.lesson();
            if (lesson.check)(&res) {
                self.completed.insert(self.lesson_idx);
            }
            self.last_run = res;
            if self.last_run.steps.is_empty() {
                cx.notify();
                return;
            }
            self.step_cursor = Some(0);
        } else if let Some(cur) = self.step_cursor {
            if cur + 1 < self.last_run.steps.len() {
                self.step_cursor = Some(cur + 1);
            } else {
                self.step_cursor = None;
            }
        }
        cx.notify();
    }

    fn handle_sim_cmd(&mut self, cmd: SimCmd, w: &mut Window, cx: &mut Context<Self>) {
        match cmd {
            SimCmd::SetTab(t) => {
                self.sim.tab = t;
                self.inspect = None;
            }
            SimCmd::SetSub(s) => {
                self.sim.sub = s;
            }
            SimCmd::ToggleFlag => {
                self.sim.flag = !self.sim.flag;
            }
            SimCmd::IncCount(max_v) => {
                self.sim.count = (self.sim.count + 1).min(max_v);
            }
            SimCmd::DecCount => {
                self.sim.count = self.sim.count.saturating_sub(1).max(1);
            }
            SimCmd::ResetCount(v) => {
                self.sim.count = v;
            }
            SimCmd::JumpLesson(idx) => {
                self.load_lesson(idx, w, cx);
                return;
            }
            SimCmd::PoolAlloc => {
                const LABELS: &[&str] = &[
                    "Item#12", "Item#13", "Item#14", "Item#15", "Item#16", "Item#17",
                ];
                if let Some(pos) = self.sim.slots.iter().position(|s| s.is_none()) {
                    let lbl = LABELS[self.pool_seq % LABELS.len()];
                    self.pool_seq += 1;
                    self.sim.slots[pos] = Some(lbl);
                    self.inspect = Some(StageInspect {
                        title: "复用空闲储物柜",
                        desc: format!("从空闲表领走 #{pos} 号柜并写入 {lbl}，零堆分配。"),
                        term: Some("对象池"),
                    });
                } else {
                    self.inspect = Some(StageInspect {
                        title: "4 个演示柜已满",
                        desc: "点击任意占用柜触发 free() 放回空闲表，即可观察新元素原地复用！".into(),
                        term: Some("对象池"),
                    });
                }
            }
            SimCmd::PoolFree(i) => {
                if i < self.sim.slots.len() && self.sim.slots[i].is_some() {
                    self.sim.slots[i] = None;
                    self.inspect = Some(StageInspect {
                        title: "归还到空闲登记表",
                        desc: format!("已将 #{i} 号柜登记为空闲（不归还底层内存），下次 alloc 会直接原地复用！"),
                        term: Some("对象池"),
                    });
                }
            }
            SimCmd::CodePreset(code) => {
                self.apply_code(code, false, w, cx);
                return;
            }
        }
        cx.notify();
    }

    /// Render one structured book block, weaving `inline_fig` naturally between opening text and details.
    #[inline(never)]
    fn render_book_block(
        &self,
        b_idx: usize,
        block: &BookBlock,
        inline_fig: Option<FigureId>,
        p: &ProPalette,
        cx: &Context<Self>,
    ) -> AnyElement {
        match *block {
            BookBlock::Story {
                title,
                paragraphs,
                bullets,
            } => {
                let mut box_el = div()
                    .flex()
                    .flex_col()
                    .gap(px(14.))
                    .child(
                        div()
                            .pl(px(14.))
                            .border_l_2()
                            .border_color(p.line_strong)
                            .text_size(px(17.5))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(p.ink)
                            .child(title),
                    );
                let split_at = if !bullets.is_empty() {
                    paragraphs.len()
                } else {
                    paragraphs.len().min(1)
                };
                for &para in &paragraphs[..split_at] {
                    box_el = box_el.child(
                        div()
                            .text_size(px(15.))
                            .line_height(px(27.))
                            .text_color(p.text)
                            .child(para),
                    );
                }
                if let Some(fig) = inline_fig {
                    box_el = box_el.child(visuals::render_figure(fig, p));
                }
                for &para in &paragraphs[split_at..] {
                    box_el = box_el.child(
                        div()
                            .text_size(px(15.))
                            .line_height(px(27.))
                            .text_color(p.text)
                            .child(para),
                    );
                }
                if !bullets.is_empty() {
                    let mut bl = div().flex().flex_col().gap(px(10.)).pt(px(2.));
                    for &(k, v) in bullets {
                        bl = bl.child(
                            div()
                                .p(px(12.))
                                .rounded(px(8.))
                                .border_1()
                                .border_color(p.line_soft)
                                .bg(p.side_tint)
                                .flex()
                                .flex_col()
                                .gap(px(4.))
                                .child(
                                    div()
                                        .text_size(px(14.))
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(p.ink)
                                        .child(k),
                                )
                                .child(
                                    div()
                                        .text_size(px(14.5))
                                        .line_height(px(25.))
                                        .text_color(p.text)
                                        .child(v),
                                ),
                        );
                    }
                    box_el = box_el.child(bl);
                }
                box_el.into_any_element()
            }
            BookBlock::Section {
                heading,
                paragraphs,
                bullets,
            } => {
                let mut sec = div()
                    .flex()
                    .flex_col()
                    .gap(px(14.))
                    .child(
                        div()
                            .text_size(px(17.5))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(p.ink)
                            .child(heading),
                    );
                let split_at = if !bullets.is_empty() {
                    paragraphs.len()
                } else {
                    paragraphs.len().min(1)
                };
                for &para in &paragraphs[..split_at] {
                    sec = sec.child(
                        div()
                            .text_size(px(15.))
                            .line_height(px(27.))
                            .text_color(p.text)
                            .child(para),
                    );
                }
                if let Some(fig) = inline_fig {
                    sec = sec.child(visuals::render_figure(fig, p));
                }
                for &para in &paragraphs[split_at..] {
                    sec = sec.child(
                        div()
                            .text_size(px(15.))
                            .line_height(px(27.))
                            .text_color(p.text)
                            .child(para),
                    );
                }
                if !bullets.is_empty() {
                    let mut bl = div().flex().flex_col().gap(px(10.)).pt(px(2.));
                    for &(k, v) in bullets {
                        bl = bl.child(
                            div()
                                .p(px(12.))
                                .rounded(px(8.))
                                .border_1()
                                .border_color(p.line_soft)
                                .bg(p.side_tint)
                                .flex()
                                .flex_col()
                                .gap(px(4.))
                                .child(
                                    div()
                                        .text_size(px(14.))
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(p.ink)
                                        .child(k),
                                )
                                .child(
                                    div()
                                        .text_size(px(14.5))
                                        .line_height(px(25.))
                                        .text_color(p.text)
                                        .child(v),
                                ),
                        );
                    }
                    sec = sec.child(bl);
                }
                sec.into_any_element()
            }
            BookBlock::Table {
                caption,
                headers,
                rows,
            } => {
                let mut tbl = div()
                    .w_full()
                    .rounded(px(8.))
                    .border_1()
                    .border_color(p.line)
                    .overflow_hidden()
                    .flex()
                    .flex_col();
                let mut hrow = div()
                    .w_full()
                    .bg(p.side_tint)
                    .border_b_1()
                    .border_color(p.line)
                    .flex();
                for (ci, &h) in headers.iter().enumerate() {
                    hrow = hrow.child(
                        div()
                            .when(ci == 0, |d| d.w(px(140.)).flex_shrink_0())
                            .when(ci > 0, |d| d.flex_1().min_w_0())
                            .px(px(12.))
                            .py(px(9.))
                            .text_size(px(12.5))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(p.ink)
                            .child(h),
                    );
                }
                tbl = tbl.child(hrow);
                for (ri, row) in rows.iter().enumerate() {
                    let mut rdiv = div()
                        .w_full()
                        .bg(p.page)
                        .when(ri + 1 < rows.len(), |d| {
                            d.border_b_1().border_color(p.line_soft)
                        })
                        .flex()
                        .items_start();
                    for (ci, &cell) in row.iter().enumerate() {
                        rdiv = rdiv.child(
                            div()
                                .when(ci == 0, |d| d.w(px(140.)).flex_shrink_0())
                                .when(ci > 0, |d| d.flex_1().min_w_0())
                                .px(px(12.))
                                .py(px(10.))
                                .text_size(px(13.))
                                .line_height(px(22.))
                                .when(ci == 0, |d| {
                                    d.font_weight(FontWeight::MEDIUM).text_color(p.ink)
                                })
                                .when(ci > 0, |d| d.text_color(p.text))
                                .child(cell),
                        );
                    }
                    tbl = tbl.child(rdiv);
                }
                div()
                    .flex()
                    .flex_col()
                    .gap(px(12.))
                    .when_some(inline_fig, |d, fig| d.child(visuals::render_figure(fig, p)))
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .gap(px(8.))
                            .child(
                                div()
                                    .text_size(px(13.))
                                    .font_weight(FontWeight::MEDIUM)
                                    .text_color(p.muted)
                                    .child(caption),
                            )
                            .child(tbl),
                    )
                    .into_any_element()
            }
            BookBlock::Callout { title, body } => div()
                .flex()
                .flex_col()
                .gap(px(14.))
                .when_some(inline_fig, |d, fig| d.child(visuals::render_figure(fig, p)))
                .child(
                    div()
                        .w_full()
                        .p(px(16.))
                        .rounded(px(8.))
                        .border_1()
                        .border_color(p.line)
                        .bg(p.side_tint)
                        .flex()
                        .flex_col()
                        .gap(px(6.))
                        .child(
                            div()
                                .text_size(px(14.5))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(p.ink)
                                .child(title),
                        )
                        .child(
                            div()
                                .text_size(px(14.5))
                                .line_height(px(25.))
                                .text_color(p.text)
                                .child(body),
                        ),
                )
                .into_any_element(),
            BookBlock::CodeSample {
                title,
                caption,
                code,
            } => div()
                .flex()
                .flex_col()
                .gap(px(14.))
                .when_some(inline_fig, |d, fig| d.child(visuals::render_figure(fig, p)))
                .child(
                    div()
                        .w_full()
                        .rounded(px(8.))
                        .border_1()
                        .border_color(p.line)
                        .bg(p.side_tint)
                        .overflow_hidden()
                        .flex()
                        .flex_col()
                        .child(
                            div()
                                .px(px(14.))
                                .py(px(9.))
                                .border_b_1()
                                .border_color(p.line_soft)
                                .flex()
                                .items_center()
                                .justify_between()
                                .gap(px(8.))
                                .child(
                                    div()
                                        .text_size(px(13.))
                                        .font_weight(FontWeight::MEDIUM)
                                        .text_color(p.ink)
                                        .child(title),
                                )
                                .child(
                                    div()
                                        .id(("kt-sample-load", b_idx))
                                        .cursor_pointer()
                                        .px(px(9.))
                                        .py(px(4.))
                                        .rounded(px(6.))
                                        .border_1()
                                        .border_color(p.line)
                                        .bg(p.page)
                                        .text_size(px(12.))
                                        .font_weight(FontWeight::MEDIUM)
                                        .text_color(p.ink)
                                        .hover(|s| s.bg(p.hover))
                                        .on_click(cx.listener(move |this, _, w, cx| {
                                            this.apply_code(code, false, w, cx);
                                            this.toast("已载入右侧终端并运行");
                                        }))
                                        .child("在右侧终端试跑 →"),
                                ),
                        )
                        .child(
                            div()
                                .px(px(14.))
                                .py(px(12.))
                                .bg(p.page)
                                .font_family(p.mono)
                                .text_size(px(12.5))
                                .line_height(px(21.))
                                .text_color(p.ink)
                                .child(code),
                        )
                        .child(
                            div()
                                .px(px(14.))
                                .py(px(8.))
                                .border_t_1()
                                .border_color(p.line_soft)
                                .text_size(px(12.5))
                                .text_color(p.muted)
                                .child(caption),
                        ),
                )
                .into_any_element(),
        }
    }

    fn render_takeaways(&self, lesson: &'static LessonSpec, p: &ProPalette) -> AnyElement {
        let mut summary_box = div()
            .pt(px(16.))
            .border_t_1()
            .border_color(p.line_soft)
            .flex()
            .flex_col()
            .gap(px(8.))
            .child(
                div()
                    .text_size(px(13.5))
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(p.ink)
                    .child("本章 3 句话小结"),
            );
        for &line in lesson.takeaways {
            summary_box = summary_box.child(
                div()
                    .flex()
                    .items_start()
                    .gap(px(8.))
                    .child(div().text_size(px(14.)).text_color(p.faint).child("·"))
                    .child(
                        div()
                            .flex_1()
                            .text_size(px(14.5))
                            .line_height(px(25.))
                            .text_color(p.text)
                            .child(line),
                    ),
            );
        }
        summary_box.into_any_element()
    }

    /// Render a single progressive illustrated step (heading pill + figure/stage + prose + optional summary).
    #[inline(never)]
    fn render_step_section(
        &self,
        step_idx: usize,
        total_steps: usize,
        step: &BookStep,
        blocks: &'static [BookBlock],
        lesson: &'static LessonSpec,
        diagram_card: Option<AnyElement>,
        p: &ProPalette,
        cx: &Context<Self>,
    ) -> AnyElement {
        let mut col = div()
            .w_full()
            .flex()
            .flex_col()
            .gap(px(18.))
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap(px(8.))
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(11.5))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(p.ink)
                            .child(format!("步骤 {:02} / {:02}", step_idx + 1, total_steps)),
                    )
                    .child(
                        div()
                            .px(px(7.))
                            .py(px(2.))
                            .rounded(px(5.))
                            .border_1()
                            .border_color(p.line)
                            .bg(p.side_tint)
                            .text_size(px(11.))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.muted)
                            .child(step.badge.label()),
                    )
                    .child(
                        div()
                            .text_size(px(12.))
                            .text_color(p.faint)
                            .child(step.short_label),
                    ),
            );

        if let Some(art) = step.art {
            col = col.child(self.render_art_card(art, p, cx));
        }

        if step.embed_stage {
            col = col.child(
                div()
                    .text_size(px(14.))
                    .line_height(px(24.))
                    .text_color(p.muted)
                    .child("动手点一点下方互动实验里的按钮与模块，边操作边感受原理，也可随时配合右侧终端验证："),
            );
            if let Some(card) = diagram_card {
                col = col.child(card);
            }
        }

        let slice = &blocks[step.block_start..step.block_end];
        if slice.is_empty() {
            if let Some(fig) = step.figure {
                col = col.child(visuals::render_figure(fig, p));
            }
        } else {
            for (offset, block) in slice.iter().enumerate() {
                let inline_fig = if offset == 0 { step.figure } else { None };
                col = col.child(self.render_book_block(
                    step.block_start + offset,
                    block,
                    inline_fig,
                    p,
                    cx,
                ));
            }
        }

        if step.show_summary {
            col = col.child(self.render_takeaways(lesson, p));
        }

        col.into_any_element()
    }

    #[inline(never)]
    fn render_art_card(&self, art: ArtSpec, p: &ProPalette, cx: &Context<Self>) -> AnyElement {
        let image = self.art_cache.get(art.slug).cloned();
        let canvas = if let Some(img_arc) = image {
            div()
                .w_full()
                .h(px(344.))
                .bg(rgb(0xfcfaf5))
                .overflow_hidden()
                .child(img(img_arc).w_full().h(px(344.)).object_fit(ObjectFit::Cover))
                .into_any_element()
        } else {
            div()
                .w_full()
                .h(px(344.))
                .bg(p.side_tint)
                .flex()
                .items_center()
                .justify_center()
                .child(
                    div()
                        .text_size(px(12.5))
                        .text_color(p.muted)
                        .child("正在加载漫画插图..."),
                )
                .into_any_element()
        };

        div()
            .id(SharedString::from(format!("kt-art-{}", art.slug)))
            .cursor_pointer()
            .w_full()
            .rounded(px(10.))
            .border_1()
            .border_color(p.line)
            .bg(p.page)
            .shadow(pro_card_shadow(p.dark))
            .overflow_hidden()
            .flex()
            .flex_col()
            .on_click(cx.listener(move |this, _, _, cx| {
                this.lightbox_art = Some(art);
                cx.notify();
            }))
            .child(canvas)
            .child(
                div()
                    .px(px(14.))
                    .py(px(10.))
                    .border_t_1()
                    .border_color(p.line_soft)
                    .bg(p.page)
                    .flex()
                    .items_center()
                    .justify_between()
                    .gap(px(12.))
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .flex()
                            .flex_col()
                            .gap(px(2.))
                            .child(
                                div()
                                    .text_size(px(13.))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(p.ink)
                                    .child(art.title),
                            )
                            .child(
                                div()
                                    .text_size(px(12.5))
                                    .line_height(px(19.))
                                    .text_color(p.muted)
                                    .child(art.caption),
                            ),
                    )
                    .child(
                        div()
                            .flex_shrink_0()
                            .px(px(8.))
                            .py(px(4.))
                            .rounded(px(6.))
                            .border_1()
                            .border_color(p.line)
                            .bg(p.side_tint)
                            .flex()
                            .items_center()
                            .gap(px(4.))
                            .text_size(px(11.5))
                            .text_color(p.muted)
                            .child(pro_icon(ProIcon::Search, 11., p.muted))
                            .child("放大"),
                    ),
            )
            .into_any_element()
    }

    #[inline(never)]
    fn render_lightbox_modal(&self, p: &ProPalette, cx: &Context<Self>) -> Option<AnyElement> {
        let art = self.lightbox_art?;
        let image = self.art_cache.get(art.slug).cloned();
        let visual = if let Some(img_arc) = image {
            img(img_arc)
                .w_full()
                .h(px(518.))
                .object_fit(ObjectFit::Contain)
                .into_any_element()
        } else {
            div()
                .w_full()
                .h(px(518.))
                .flex()
                .items_center()
                .justify_center()
                .text_size(px(13.))
                .text_color(p.muted)
                .child("正在加载原图...")
                .into_any_element()
        };

        Some(
            div()
                .id("kt-lb-backdrop")
                .absolute()
                .inset_0()
                .bg(hsla(0., 0., 0., if p.dark { 0.76 } else { 0.56 }))
                .flex()
                .items_center()
                .justify_center()
                .p(px(24.))
                .on_click(cx.listener(|this, _, _, cx| {
                    this.lightbox_art = None;
                    cx.notify();
                }))
                .child(pro_modal_appear(
                    "kt-lb-modal",
                    "lightbox",
                    0.0,
                    div()
                        .id("kt-lb-card")
                        .w(px(920.))
                        .rounded(px(12.))
                        .border_1()
                        .border_color(p.line_strong)
                        .bg(p.card)
                        .shadow(pro_card_shadow(p.dark))
                        .overflow_hidden()
                        .flex()
                        .flex_col()
                        .on_click(|_, _, cx| cx.stop_propagation())
                        .child(
                            div()
                                .w_full()
                                .bg(rgb(0xfcfaf5))
                                .child(visual),
                        )
                        .child(
                            div()
                                .px(px(20.))
                                .py(px(14.))
                                .border_t_1()
                                .border_color(p.line)
                                .flex()
                                .items_center()
                                .justify_between()
                                .gap(px(14.))
                                .child(
                                    div()
                                        .flex_1()
                                        .flex()
                                        .flex_col()
                                        .gap(px(3.))
                                        .child(
                                            div()
                                                .text_size(px(15.))
                                                .font_weight(FontWeight::SEMIBOLD)
                                                .text_color(p.ink)
                                                .child(art.title),
                                        )
                                        .child(
                                            div()
                                                .text_size(px(13.5))
                                                .line_height(px(22.))
                                                .text_color(p.text)
                                                .child(art.caption),
                                        ),
                                )
                                .child(
                                    div()
                                        .id("kt-lb-close")
                                        .cursor_pointer()
                                        .px(px(10.))
                                        .py(px(6.))
                                        .rounded(px(7.))
                                        .border_1()
                                        .border_color(p.line)
                                        .bg(p.page)
                                        .hover(|s| s.bg(p.hover))
                                        .flex()
                                        .items_center()
                                        .gap(px(5.))
                                        .text_size(px(12.5))
                                        .text_color(p.ink)
                                        .on_click(cx.listener(|this, _, _, cx| {
                                            this.lightbox_art = None;
                                            cx.notify();
                                        }))
                                        .child(pro_icon(ProIcon::Close, 13., p.muted))
                                        .child("关闭"),
                                ),
                        ),
                ))
                .into_any_element(),
        )
    }

    #[inline(never)]
    fn render_chapters_modal(&self, p: &ProPalette, cx: &Context<Self>) -> Option<AnyElement> {
        if !self.chapters_open {
            return None;
        }

            let mut list = div().flex().flex_col().gap(px(14.));
            for &part in PARTS {
                let mut group = div().flex().flex_col().gap(px(3.)).child(
                    div()
                        .px(px(10.))
                        .pb(px(3.))
                        .text_size(px(11.5))
                        .font_weight(FontWeight::MEDIUM)
                        .text_color(p.muted)
                        .child(part),
                );
                for (idx, l) in LESSONS.iter().enumerate() {
                    if l.part != part {
                        continue;
                    }
                    let on = idx == self.lesson_idx;
                    let done = self.completed.contains(&idx);
                    group = group.child(pro_tactile(
                        ("kt-ch-row", idx),
                        l.title,
                        8.,
                        if on { p.subtle } else { p.card },
                        p.hover,
                        if on { p.line_strong } else { transparent_black() },
                        p.primary,
                        on,
                        div()
                            .w_full()
                            .px(px(10.))
                            .py(px(8.))
                            .flex()
                            .items_center()
                            .justify_between()
                            .gap(px(10.))
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(10.))
                                    .min_w_0()
                                    .child(
                                        div()
                                            .w(px(22.))
                                            .font_family(p.mono)
                                            .text_size(px(11.5))
                                            .text_color(if done { p.green_ink } else { p.muted })
                                            .child(if done { "✓" } else { l.num }),
                                    )
                                    .child(
                                        div()
                                            .text_size(px(13.))
                                            .font_weight(if on {
                                                FontWeight::SEMIBOLD
                                            } else {
                                                FontWeight::NORMAL
                                            })
                                            .text_color(p.ink)
                                            .child(l.title),
                                    ),
                            )
                            .child(
                                div()
                                    .font_family(p.mono)
                                    .text_size(px(11.))
                                    .text_color(p.muted)
                                    .child(l.file),
                            ),
                        cx,
                        move |this, w, cx| this.load_lesson(idx, w, cx),
                    ));
                }
                list = list.child(group);
            }
            Some(
                div()
                    .id("kt-ch-backdrop")
                    .absolute()
                    .inset_0()
                    .bg(hsla(0., 0., 0., if p.dark { 0.56 } else { 0.22 }))
                    .flex()
                    .items_center()
                    .justify_center()
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.chapters_open = false;
                        cx.notify();
                    }))
                    .child(pro_modal_appear(
                        "kt-ch-modal",
                        "chapters",
                        0.0,
                        div()
                            .id("kt-ch-card")
                            .w(px(520.))
                            .h(px(620.))
                            .rounded(px(8.))
                            .border_1()
                            .border_color(p.line_strong)
                            .bg(p.card)
                            .shadow(pro_card_shadow(p.dark))
                            .flex()
                            .flex_col()
                            .overflow_hidden()
                            .on_click(|_, _, cx| cx.stop_propagation())
                            .child(
                                div()
                                    .px(px(18.))
                                    .py(px(14.))
                                    .border_b_1()
                                    .border_color(p.line)
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(
                                        div()
                                            .text_size(px(14.5))
                                            .font_weight(FontWeight::SEMIBOLD)
                                            .text_color(p.ink)
                                            .child("目录 · 全 16 章"),
                                    )
                                    .child(
                                        div()
                                            .font_family(p.mono)
                                            .text_size(px(11.5))
                                            .text_color(p.muted)
                                            .child(format!(
                                                "已完成 {} / {}",
                                                self.completed.len(),
                                                LESSONS.len()
                                            )),
                                    ),
                            )
                            .child(
                                div()
                                    .id("kt-ch-scroll")
                                    .flex_1()
                                    .overflow_y_scroll()
                                    .p(px(14.))
                                    .child(list),
                            ),
                    ))
                    .into_any_element(),
            )
        
    }

    #[inline(never)]
    fn render_glossary_modal(&self, p: &ProPalette, cx: &Context<Self>) -> Option<AnyElement> {
        if !self.glossary_open {
            return None;
        }

            let query = self.search_editor.read(cx).value().to_string();
            let filtered = glossary::filter_entries(self.glossary_cat, &query);
            let mut cat_row = div().flex().items_center().gap(px(6.)).flex_wrap();
            for &cat in CATEGORIES {
                let on = cat == self.glossary_cat;
                cat_row = cat_row.child(pro_tactile(
                    SharedString::from(format!("kt-gcat-{cat}")),
                    cat,
                    6.,
                    if on { p.primary } else { p.page },
                    if on { p.primary } else { p.hover },
                    if on { p.primary } else { p.line },
                    p.primary,
                    on,
                    div()
                        .px(px(9.))
                        .py(px(3.))
                        .text_size(px(12.))
                        .font_weight(FontWeight::MEDIUM)
                        .text_color(if on { p.on_primary } else { p.text })
                        .child(cat),
                    cx,
                    move |this, _, cx| {
                        this.glossary_cat = cat;
                        cx.notify();
                    },
                ));
            }

            let mut list = div().flex().flex_col().gap(px(10.));
            if filtered.is_empty() {
                list = list.child(
                    div()
                        .py(px(36.))
                        .text_size(px(13.))
                        .text_color(p.muted)
                        .flex()
                        .justify_center()
                        .child("没有匹配的名词，试试换一个关键词。"),
                );
            } else {
                for g in &filtered {
                    list = list.child(
                        div()
                            .p(px(14.))
                            .rounded(px(8.))
                            .border_1()
                            .border_color(p.line)
                            .bg(p.page)
                            .flex()
                            .flex_col()
                            .gap(px(6.))
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(
                                        div()
                                            .flex()
                                            .items_baseline()
                                            .gap(px(8.))
                                            .child(
                                                div()
                                                    .text_size(px(14.))
                                                    .font_weight(FontWeight::SEMIBOLD)
                                                    .text_color(p.ink)
                                                    .child(g.title),
                                            )
                                            .child(
                                                div()
                                                    .font_family(p.mono)
                                                    .text_size(px(11.5))
                                                    .text_color(p.muted)
                                                    .child(g.en),
                                            ),
                                    )
                                    .child(pro_badge(g.cat, ProTone::Neutral, false, cx)),
                            )
                            .child(div().text_size(px(13.)).text_color(p.ink).child(g.simple))
                            .child(
                                div()
                                    .text_size(px(12.5))
                                    .text_color(p.text)
                                    .child(g.analogy),
                            )
                            .when(!g.code.is_empty(), |d| {
                                d.child(
                                    div()
                                        .px(px(10.))
                                        .py(px(6.))
                                        .rounded(px(6.))
                                        .bg(p.side_tint)
                                        .font_family(p.mono)
                                        .text_size(px(11.5))
                                        .text_color(p.ink)
                                        .child(g.code),
                                )
                            }),
                    );
                }
            }

            Some(
                div()
                    .id("kt-gl-backdrop")
                    .absolute()
                    .inset_0()
                    .bg(hsla(0., 0., 0., if p.dark { 0.56 } else { 0.24 }))
                    .flex()
                    .items_center()
                    .justify_center()
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.glossary_open = false;
                        cx.notify();
                    }))
                    .child(pro_modal_appear(
                        "kt-gl-modal",
                        "glossary",
                        0.0,
                        div()
                            .id("kt-gl-card")
                            .w(px(650.))
                            .h(px(620.))
                            .rounded(px(8.))
                            .border_1()
                            .border_color(p.line_strong)
                            .bg(p.card)
                            .shadow(pro_card_shadow(p.dark))
                            .flex()
                            .flex_col()
                            .overflow_hidden()
                            .on_click(|_, _, cx| cx.stop_propagation())
                            .child(
                                div()
                                    .px(px(20.))
                                    .py(px(14.))
                                    .border_b_1()
                                    .border_color(p.line)
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(
                                        div()
                                            .text_size(px(15.))
                                            .font_weight(FontWeight::SEMIBOLD)
                                            .text_color(p.ink)
                                            .child(format!("名词词典（{} 词）", glossary::GLOSSARY.len())),
                                    )
                                    .child(
                                        div()
                                            .id("kt-gl-close")
                                            .cursor_pointer()
                                            .p(px(5.))
                                            .rounded(px(6.))
                                            .hover(|s| s.bg(p.hover))
                                            .on_click(cx.listener(|this, _, _, cx| {
                                                this.glossary_open = false;
                                                cx.notify();
                                            }))
                                            .child(pro_icon(ProIcon::Close, 14., p.muted)),
                                    ),
                            )
                            .child(
                                div()
                                    .px(px(20.))
                                    .py(px(12.))
                                    .border_b_1()
                                    .border_color(p.line_soft)
                                    .flex()
                                    .flex_col()
                                    .gap(px(10.))
                                    .child(
                                        div()
                                            .px(px(10.))
                                            .py(px(7.))
                                            .rounded(px(8.))
                                            .border_1()
                                            .border_color(p.line)
                                            .bg(p.page)
                                            .flex()
                                            .items_center()
                                            .gap(px(8.))
                                            .child(pro_icon(ProIcon::Search, 14., p.muted))
                                            .child(
                                                div()
                                                    .flex_1()
                                                    .min_w_0()
                                                    .child(self.search_editor.clone()),
                                            ),
                                    )
                                    .child(cat_row),
                            )
                            .child(
                                div()
                                    .id("kt-gl-scroll")
                                    .flex_1()
                                    .overflow_y_scroll()
                                    .px(px(20.))
                                    .py(px(14.))
                                    .child(list),
                            ),
                    ))
                    .into_any_element(),
            )
        
    }
    #[inline(never)]
    fn render_spotlight_code(
        &self,
        sp: &'static CodeSpotlight,
        p: &ProPalette,
        cx: &Context<Self>,
    ) -> AnyElement {
        let focus_bg = if p.dark {
            hsla(217. / 360., 0.85, 0.56, 0.13)
        } else {
            hsla(217. / 360., 0.90, 0.55, 0.08)
        };
        let added_bg = if p.dark {
            hsla(142. / 360., 0.72, 0.45, 0.14)
        } else {
            hsla(142. / 360., 0.72, 0.42, 0.09)
        };
        let callout_bg: Hsla = if p.dark {
            rgb(0x161922).into()
        } else {
            rgb(0xf0f6ff).into()
        };
        let callout_border = if p.dark {
            hsla(217. / 360., 0.80, 0.65, 0.42)
        } else {
            hsla(217. / 360., 0.85, 0.52, 0.36)
        };
        let accent_blue: Hsla = if p.dark {
            rgb(0x60a5fa).into()
        } else {
            rgb(0x2563eb).into()
        };
        let accent_green: Hsla = if p.dark {
            rgb(0x4ade80).into()
        } else {
            rgb(0x16a34a).into()
        };

        let mut rows = div()
            .w_full()
            .flex()
            .flex_col()
            .font_family(p.mono)
            .text_size(px(12.5))
            .line_height(px(21.));

        for (zero_idx, raw_line) in sp.code.lines().enumerate() {
            let line_no = zero_idx + 1;
            let focused = line_no >= sp.focus.0 && line_no <= sp.focus.1;
            let added = sp.added.contains(&line_no);

            let rail_col = if added {
                accent_green
            } else if focused {
                accent_blue
            } else {
                transparent_black()
            };
            let row_bg = if focused && added {
                added_bg
            } else if focused {
                focus_bg
            } else {
                transparent_black()
            };

            let display_text = if raw_line.is_empty() { " " } else { raw_line };
            let hl = k_syntax_highlights(display_text, p.dark, p.ink);

            rows = rows.child(
                div()
                    .w_full()
                    .px(px(10.))
                    .py(px(1.5))
                    .border_l_2()
                    .border_color(rail_col)
                    .bg(row_bg)
                    .when(!focused, |d| d.opacity(0.36))
                    .flex()
                    .items_start()
                    .gap(px(6.))
                    .child(
                        div()
                            .w(px(22.))
                            .flex_shrink_0()
                            .text_size(px(11.))
                            .text_color(if focused { p.muted } else { p.faint })
                            .child(format!("{line_no:>2}")),
                    )
                    .child(
                        div()
                            .w(px(10.))
                            .flex_shrink_0()
                            .text_size(px(11.5))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(if added { accent_green } else { transparent_black() })
                            .child(if added { "+" } else { " " }),
                    )
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .text_color(p.ink)
                            .child(StyledText::new(display_text.to_string()).with_highlights(hl)),
                    ),
            );

            // Code Hike inline speech-bubble callout anchored directly below its target line!
            let leading_spaces = raw_line.bytes().take_while(|&b| b == b' ').count();
            let indent_px = (leading_spaces as f32 * 5.5).min(64.0);
            for co in sp.callouts {
                if co.line != line_no {
                    continue;
                }
                rows = rows.child(
                    div()
                        .w_full()
                        .pl(px(44. + indent_px))
                        .pr(px(14.))
                        .pt(px(2.))
                        .pb(px(6.))
                        .flex()
                        .flex_col()
                        .gap(px(1.))
                        .child(
                            div()
                                .pl(px(10.))
                                .font_family(p.mono)
                                .text_size(px(10.))
                                .line_height(px(11.))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(accent_blue)
                                .child("↑"),
                        )
                        .child(
                            div()
                                .w_full()
                                .px(px(11.))
                                .py(px(7.))
                                .rounded(px(8.))
                                .border_1()
                                .border_color(callout_border)
                                .bg(callout_bg)
                                .flex()
                                .items_start()
                                .gap(px(8.))
                                .child(
                                    div()
                                        .flex_shrink_0()
                                        .px(px(6.))
                                        .py(px(1.5))
                                        .rounded(px(4.))
                                        .bg(if p.dark {
                                            hsla(217. / 360., 0.85, 0.56, 0.22)
                                        } else {
                                            hsla(217. / 360., 0.90, 0.52, 0.12)
                                        })
                                        .font_family(p.mono)
                                        .text_size(px(11.))
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(accent_blue)
                                        .child(co.token),
                                )
                                .child(
                                    div()
                                        .flex_1()
                                        .min_w_0()
                                        .text_size(px(12.5))
                                        .line_height(px(19.))
                                        .text_color(p.ink)
                                        .child(co.note),
                                ),
                        ),
                );
            }
        }

        let focus_badge = if sp.focus.0 == sp.focus.1 {
            format!("聚焦 L{}", sp.focus.0)
        } else {
            format!("聚焦 L{}–L{}", sp.focus.0, sp.focus.1)
        };

        div()
            .w_full()
            .flex()
            .flex_col()
            .child(
                div()
                    .px(px(14.))
                    .py(px(7.))
                    .border_b_1()
                    .border_color(p.line_soft)
                    .bg(p.side_tint)
                    .flex()
                    .items_center()
                    .justify_between()
                    .gap(px(8.))
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .flex()
                            .items_center()
                            .gap(px(7.))
                            .child(div().w(px(6.)).h(px(6.)).rounded_full().bg(accent_blue).flex_shrink_0())
                            .child(
                                div()
                                    .flex_1()
                                    .min_w_0()
                                    .text_size(px(11.5))
                                    .font_weight(FontWeight::MEDIUM)
                                    .text_color(p.ink)
                                    .overflow_hidden()
                                    .whitespace_nowrap()
                                    .child(sp.caption),
                            )
                            .child(
                                div()
                                    .flex_shrink_0()
                                    .px(px(6.))
                                    .py(px(1.))
                                    .rounded(px(4.))
                                    .bg(p.page)
                                    .border_1()
                                    .border_color(p.line)
                                    .font_family(p.mono)
                                    .text_size(px(10.))
                                    .text_color(p.muted)
                                    .child(focus_badge),
                            ),
                    )
                    .child(
                        div()
                            .id("kt-sp-to-edit")
                            .flex_shrink_0()
                            .cursor_pointer()
                            .px(px(8.))
                            .py(px(3.))
                            .rounded(px(5.))
                            .border_1()
                            .border_color(p.line)
                            .bg(p.page)
                            .text_size(px(11.))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.ink)
                            .hover(|s| s.bg(p.hover))
                            .on_click(cx.listener(|this, _, w, cx| {
                                this.enter_edit_from_spotlight(w, cx);
                            }))
                            .child("动手改这段 →"),
                    ),
            )
            .child(
                div()
                    .id("kt-sp-scroll")
                    .h(px(336.))
                    .overflow_y_scroll()
                    .py(px(10.))
                    .bg(p.page)
                    .child(rows),
            )
            .into_any_element()
    }
}

impl Render for KlangTutorialApp {
    fn render(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let lesson = self.lesson();
        let solved = self.completed.contains(&self.lesson_idx);
        let progress_ratio = (self.lesson_idx + 1) as f32 / LESSONS.len() as f32;

        let is_spotlight = self.code_mode == CodePaneMode::Spotlight;
        let cur_spotlight = self.current_spotlight();
        let active_run = if is_spotlight {
            &self.spotlight_run
        } else {
            &self.last_run
        };
        let active_step = if is_spotlight {
            None
        } else {
            self.step_cursor
                .and_then(|idx| self.last_run.steps.get(idx))
        };
        let cur_outputs: &[String] = active_step
            .map(|s| s.outputs.as_slice())
            .unwrap_or(&active_run.outputs);
        let cur_vars = active_step
            .map(|s| s.vars.as_slice())
            .unwrap_or(&active_run.final_vars);
        let active_err = &active_run.error;

        // ===================================================================
        // Top Unified Slim Navigation Bar (46px)
        // ===================================================================
        let top_bar = div()
            .relative()
            .h(px(46.))
            .px(px(32.))
            .border_b_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .items_center()
            .justify_between()
            .gap(px(12.))
            .child(
                div()
                    .id("kt-chapters-btn")
                    .cursor_pointer()
                    .px(px(8.))
                    .py(px(5.))
                    .ml(px(-8.))
                    .rounded(px(6.))
                    .flex()
                    .items_center()
                    .gap(px(8.))
                    .hover(|s| s.bg(p.hover))
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.chapters_open = !this.chapters_open;
                        cx.notify();
                    }))
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(12.))
                            .text_color(p.muted)
                            .child(format!("{} / 15", lesson.num)),
                    )
                    .child(
                        div()
                            .text_size(px(13.))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.ink)
                            .child(lesson.short_title),
                    )
                    .child(pro_icon(ProIcon::ChevronDown, 12., p.muted)),
            )
            .child(
                div()
                    .flex_shrink_0()
                    .flex()
                    .items_center()
                    .gap(px(6.))
                    .child(
                        div()
                            .id("kt-glossary-open")
                            .cursor_pointer()
                            .px(px(10.))
                            .py(px(5.))
                            .rounded(px(6.))
                            .flex()
                            .items_center()
                            .gap(px(5.))
                            .text_size(px(12.5))
                            .text_color(p.text)
                            .hover(|s| s.bg(p.hover).text_color(p.ink))
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.glossary_open = true;
                                this.chapters_open = false;
                                cx.notify();
                            }))
                            .child(pro_icon(ProIcon::PageDoc, 13., p.muted))
                            .child("名词词典"),
                    )
                    .child(div().w(px(1.)).h(px(14.)).bg(p.line))
                    .child(
                        div()
                            .id("kt-top-prev")
                            .w(px(28.))
                            .h(px(28.))
                            .rounded(px(6.))
                            .flex()
                            .items_center()
                            .justify_center()
                            .when(self.lesson_idx > 0, |d| {
                                d.cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(|this, _, w, cx| {
                                        if this.lesson_idx > 0 {
                                            this.load_lesson(this.lesson_idx - 1, w, cx);
                                        }
                                    }))
                            })
                            .child(pro_icon(
                                ProIcon::ChevronLeft,
                                13.,
                                if self.lesson_idx > 0 { p.ink } else { p.faint },
                            )),
                    )
                    .child(
                        div()
                            .id("kt-top-next")
                            .w(px(28.))
                            .h(px(28.))
                            .rounded(px(6.))
                            .flex()
                            .items_center()
                            .justify_center()
                            .when(self.lesson_idx + 1 < LESSONS.len(), |d| {
                                d.cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(|this, _, w, cx| {
                                        if this.lesson_idx + 1 < LESSONS.len() {
                                            this.load_lesson(this.lesson_idx + 1, w, cx);
                                        }
                                    }))
                            })
                            .child(pro_icon(
                                ProIcon::ChevronRight,
                                13.,
                                if self.lesson_idx + 1 < LESSONS.len() {
                                    p.ink
                                } else {
                                    p.faint
                                },
                            )),
                    ),
            )
            .child(
                div()
                    .absolute()
                    .left_0()
                    .bottom_0()
                    .h(px(1.5))
                    .w(relative(progress_ratio))
                    .bg(p.primary),
            );

        // ===================================================================
        // Hero: Full-Width Bespoke Interactive Simulator
        // ===================================================================
        let stage_data = StageData {
            lesson_idx: self.lesson_idx,
            sim: &self.sim,
            vars: cur_vars,
            outputs: cur_outputs,
            has_error: !self.last_run.ok,
        };
        let stage_visual = render_stage(
            &stage_data,
            cx,
            |this, info, _, cx| {
                if let Some(tid) = info.term
                    && let Some(g) = glossary::lookup(tid)
                {
                    this.selected_term = Some(g);
                }
                this.inspect = Some(info);
                cx.notify();
            },
            |this, cmd, w, cx| {
                this.handle_sim_cmd(cmd, w, cx);
            },
        );

        let diagram_card = div()
            .w_full()
            .rounded(px(8.))
            .border_1()
            .border_color(p.line)
            .bg(p.side_tint)
            .overflow_hidden()
            .flex()
            .flex_col()
            .child(stage_visual)
            .when_some(self.inspect.clone(), |d, info| {
                d.child(
                    div()
                        .px(px(18.))
                        .py(px(10.))
                        .border_t_1()
                        .border_color(p.line_soft)
                        .bg(p.page)
                        .flex()
                        .items_center()
                        .justify_between()
                        .gap(px(10.))
                        .child(
                            div()
                                .flex_1()
                                .text_size(px(12.5))
                                .text_color(p.text)
                                .child(format!("{} — {}", info.title, info.desc)),
                        )
                        .child(
                            div()
                                .id("kt-ins-x")
                                .cursor_pointer()
                                .p(px(3.))
                                .rounded(px(4.))
                                .hover(|s| s.bg(p.hover))
                                .on_click(cx.listener(|this, _, _, cx| {
                                    this.inspect = None;
                                    cx.notify();
                                }))
                                .child(pro_icon(ProIcon::Close, 12., p.muted)),
                        ),
                )
            });

        // ===================================================================
        // Progressive Illustrated Stepper Bar + Left Reading Flow
        // ===================================================================
        let blocks = book::chapter_blocks(self.lesson_idx);
        let steps = book::chapter_steps(self.lesson_idx);
        let total_steps = steps.len().max(1);
        let cur_step = self.current_step.min(total_steps - 1);

        let mut step_pills = div().flex().items_center().flex_wrap().gap(px(6.));
        for (i, st) in steps.iter().enumerate() {
            let active = !self.show_all_steps && i == cur_step;
            let visited = self.show_all_steps || i < self.max_reached_step || (i == self.max_reached_step && i != cur_step);
            let num_txt = if visited && !active {
                "✓".to_string()
            } else {
                format!("{:02}", i + 1)
            };
            step_pills = step_pills.child(pro_tactile(
                ("kt-step-pill", i),
                format!("第 {} 步：{}", i + 1, st.short_label),
                999.,
                if active { p.primary } else { p.page },
                if active { p.primary } else { p.hover },
                if active { p.primary } else { p.line },
                p.primary,
                active,
                div()
                    .px(px(10.))
                    .py(px(4.))
                    .flex()
                    .items_center()
                    .gap(px(5.))
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(10.5))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(if active {
                                p.on_primary
                            } else if visited {
                                p.green_ink
                            } else {
                                p.faint
                            })
                            .child(num_txt),
                    )
                    .child(
                        div()
                            .text_size(px(12.))
                            .font_weight(if active {
                                FontWeight::MEDIUM
                            } else {
                                FontWeight::NORMAL
                            })
                            .text_color(if active {
                                p.on_primary
                            } else if visited {
                                p.ink
                            } else {
                                p.muted
                            })
                            .child(st.short_label),
                    ),
                cx,
                move |this, _, cx| this.go_step(i, cx),
            ));
        }

        let show_all = self.show_all_steps;
        let stepper_bar = div()
            .w_full()
            .py(px(10.))
            .border_y_1()
            .border_color(p.line_soft)
            .flex()
            .items_center()
            .justify_between()
            .gap(px(14.))
            .child(step_pills)
            .child(
                div()
                    .flex_shrink_0()
                    .flex()
                    .items_center()
                    .gap(px(10.))
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(11.5))
                            .text_color(p.muted)
                            .child(if show_all {
                                format!("全章 {} 步", total_steps)
                            } else {
                                format!("{} / {}", cur_step + 1, total_steps)
                            }),
                    )
                    .child(
                        div()
                            .id("kt-toggle-all-steps")
                            .cursor_pointer()
                            .px(px(9.))
                            .py(px(4.))
                            .rounded(px(6.))
                            .border_1()
                            .border_color(p.line)
                            .bg(p.page)
                            .text_size(px(11.5))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.ink)
                            .hover(|s| s.bg(p.hover))
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.set_show_all_steps(!show_all, cx);
                            }))
                            .child(if show_all { "切回分步阅读" } else { "展开全章" }),
                    ),
            );

        let spotlights = spotlight::chapter_spotlights(self.lesson_idx);
        let mut stage_slot = Some(diagram_card.into_any_element());
        let mut reading_col = div().w_full().flex().flex_col().gap(px(12.));

        let active_rail: Hsla = if p.dark {
            rgb(0x60a5fa).into()
        } else {
            rgb(0x2563eb).into()
        };

        for (s_idx, st) in steps.iter().enumerate() {
            let is_cur = s_idx == cur_step;
            let expanded = self.show_all_steps || is_cur;
            let visited = s_idx < self.max_reached_step || (s_idx == self.max_reached_step && !is_cur);
            let sp = &spotlights[s_idx.min(spotlights.len() - 1)];
            let focus_tag = if sp.focus.0 == sp.focus.1 {
                format!("右侧聚焦 L{}", sp.focus.0)
            } else {
                format!("右侧聚焦 L{}–L{}", sp.focus.0, sp.focus.1)
            };

            if expanded {
                let card_stage = if st.embed_stage { stage_slot.take() } else { None };
                let mut expanded_card = div()
                    .id(("kt-ch-step-open", s_idx))
                    .w_full()
                    .pl(px(16.))
                    .pr(px(4.))
                    .py(px(10.))
                    .border_l_2()
                    .border_color(if is_cur { active_rail } else { p.line })
                    .flex()
                    .flex_col()
                    .gap(px(16.))
                    .when(self.show_all_steps && !is_cur, |d| {
                        d.cursor_pointer()
                            .hover(|s| s.border_color(active_rail))
                            .on_click(cx.listener(move |this, _, _, cx| this.go_step(s_idx, cx)))
                    })
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .gap(px(8.))
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(6.))
                                    .child(
                                        div()
                                            .w(px(6.))
                                            .h(px(6.))
                                            .rounded_full()
                                            .bg(if is_cur { active_rail } else { p.faint }),
                                    )
                                    .child(
                                        div()
                                            .font_family(p.mono)
                                            .text_size(px(11.))
                                            .font_weight(FontWeight::MEDIUM)
                                            .text_color(if is_cur { active_rail } else { p.muted })
                                            .child(if is_cur {
                                                format!("● {focus_tag}")
                                            } else {
                                                format!("点击同步 {focus_tag}")
                                            }),
                                    ),
                            )
                            .child(
                                div()
                                    .text_size(px(11.))
                                    .text_color(p.faint)
                                    .child(sp.caption),
                            ),
                    )
                    .child(self.render_step_section(
                        s_idx,
                        total_steps,
                        st,
                        blocks,
                        lesson,
                        card_stage,
                        &p,
                        cx,
                    ));

                if !self.show_all_steps {
                    let prev_btn = if cur_step > 0 {
                        let prev_idx = cur_step - 1;
                        let prev_lbl = steps[prev_idx].short_label;
                        div()
                            .id("kt-step-prev")
                            .cursor_pointer()
                            .px(px(10.))
                            .py(px(6.))
                            .rounded(px(7.))
                            .border_1()
                            .border_color(p.line)
                            .bg(p.page)
                            .text_size(px(12.5))
                            .text_color(p.text)
                            .hover(|s| s.bg(p.hover).text_color(p.ink))
                            .on_click(cx.listener(move |this, _, _, cx| this.go_step(prev_idx, cx)))
                            .child(format!("← 上一步 · {prev_lbl}"))
                            .into_any_element()
                    } else {
                        div()
                            .text_size(px(12.))
                            .text_color(p.faint)
                            .child(format!("第 1 步 / 共 {total_steps} 步"))
                            .into_any_element()
                    };

                    let next_btn = if cur_step + 1 < total_steps {
                        let next_idx = cur_step + 1;
                        let next_lbl = steps[next_idx].short_label;
                        let next_tag = steps[next_idx].badge.label();
                        pro_btn(
                            "kt-step-next",
                            format!("继续：{next_lbl}（{next_tag}）→"),
                            None,
                            ProBtnStyle::Primary,
                            false,
                            cx,
                            move |this, _, cx| this.go_step(next_idx, cx),
                        )
                        .into_any_element()
                    } else if self.lesson_idx + 1 < LESSONS.len() {
                        let next_ch = self.lesson_idx + 1;
                        let next_title = LESSONS[next_ch].short_title;
                        pro_btn(
                            "kt-step-next-ch",
                            format!("进入下一章 · {next_title} →"),
                            None,
                            ProBtnStyle::Primary,
                            false,
                            cx,
                            move |this, w, cx| this.load_lesson(next_ch, w, cx),
                        )
                        .into_any_element()
                    } else {
                        div()
                            .text_size(px(12.5))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.green_ink)
                            .child("全书 16 章已学完 ✓")
                            .into_any_element()
                    };

                    expanded_card = expanded_card.child(
                        div()
                            .pt(px(14.))
                            .border_t_1()
                            .border_color(p.line_soft)
                            .flex()
                            .items_center()
                            .justify_between()
                            .gap(px(12.))
                            .child(prev_btn)
                            .child(next_btn),
                    );
                }

                reading_col = reading_col.child(expanded_card);
            } else {
                // Collapsed Code Hike Spotlight step card (click to jump & focus right code!)
                let step_badge_txt = if visited {
                    "✓".to_string()
                } else {
                    format!("{:02}", s_idx + 1)
                };
                reading_col = reading_col.child(
                    div()
                        .id(("kt-ch-step-card", s_idx))
                        .cursor_pointer()
                        .w_full()
                        .px(px(14.))
                        .py(px(11.))
                        .rounded(px(8.))
                        .border_1()
                        .border_color(p.line_soft)
                        .bg(p.side_tint)
                        .hover(|s| s.bg(p.hover).border_color(p.line))
                        .on_click(cx.listener(move |this, _, _, cx| this.go_step(s_idx, cx)))
                        .flex()
                        .items_center()
                        .justify_between()
                        .gap(px(12.))
                        .child(
                            div()
                                .flex_1()
                                .min_w_0()
                                .flex()
                                .items_center()
                                .gap(px(10.))
                                .child(
                                    div()
                                        .w(px(22.))
                                        .flex_shrink_0()
                                        .font_family(p.mono)
                                        .text_size(px(11.5))
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(if visited { p.green_ink } else { p.muted })
                                        .child(step_badge_txt),
                                )
                                .child(
                                    div()
                                        .flex()
                                        .flex_col()
                                        .gap(px(2.))
                                        .min_w_0()
                                        .child(
                                            div()
                                                .flex()
                                                .items_center()
                                                .gap(px(7.))
                                                .child(
                                                    div()
                                                        .text_size(px(13.5))
                                                        .font_weight(FontWeight::MEDIUM)
                                                        .text_color(p.ink)
                                                        .child(st.short_label),
                                                )
                                                .child(
                                                    div()
                                                        .px(px(6.))
                                                        .py(px(1.))
                                                        .rounded(px(4.))
                                                        .bg(p.page)
                                                        .border_1()
                                                        .border_color(p.line)
                                                        .text_size(px(10.5))
                                                        .text_color(p.muted)
                                                        .child(st.badge.label()),
                                                ),
                                        )
                                        .child(
                                            div()
                                                .text_size(px(12.))
                                                .text_color(p.muted)
                                                .overflow_hidden()
                                                .whitespace_nowrap()
                                                .child(sp.caption),
                                        ),
                                ),
                        )
                        .child(
                            div()
                                .flex_shrink_0()
                                .font_family(p.mono)
                                .text_size(px(11.))
                                .text_color(p.muted)
                                .child(format!("L{}–L{} →", sp.focus.0, sp.focus.1)),
                        ),
                );
            }
        }

        // Live Inline Term Translator Card (placed neatly in Right Companion Column!)
        let mut term_chips = div().flex().items_center().gap(px(6.)).flex_wrap();
        for &tid in lesson.terms {
            let on = self.selected_term.is_some_and(|t| t.id == tid);
            term_chips = term_chips.child(pro_tactile(
                SharedString::from(format!("kt-term-{tid}")),
                format!("查看解释：{tid}"),
                6.,
                if on { p.primary } else { p.page },
                if on { p.primary } else { p.hover },
                if on { p.primary } else { p.line },
                p.primary,
                on,
                div()
                    .px(px(8.))
                    .py(px(3.))
                    .text_size(px(12.))
                    .font_weight(if on {
                        FontWeight::MEDIUM
                    } else {
                        FontWeight::NORMAL
                    })
                    .text_color(if on { p.on_primary } else { p.text })
                    .child(tid),
                cx,
                move |this, _, cx| {
                    this.selected_term = glossary::lookup(tid);
                    cx.notify();
                },
            ));
        }

        let term_card = div()
            .w_full()
            .p(px(16.))
            .rounded(px(8.))
            .border_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .flex_col()
            .gap(px(10.))
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .text_size(px(13.))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(p.ink)
                            .child("本章名词翻译器"),
                    )
                    .child(
                        div()
                            .id("kt-term-all")
                            .cursor_pointer()
                            .text_size(px(12.))
                            .text_color(p.muted)
                            .hover(|s| s.text_color(p.ink))
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.glossary_open = true;
                                cx.notify();
                            }))
                            .child(format!("全部 {} 词 →", glossary::GLOSSARY.len())),
                    ),
            )
            .child(term_chips)
            .when_some(self.selected_term, |d, g| {
                d.child(
                    div()
                        .pt(px(10.))
                        .border_t_1()
                        .border_color(p.line_soft)
                        .flex()
                        .flex_col()
                        .gap(px(6.))
                        .child(
                            div()
                                .flex()
                                .items_baseline()
                                .gap(px(8.))
                                .child(
                                    div()
                                        .text_size(px(13.5))
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(p.ink)
                                        .child(g.title),
                                )
                                .child(
                                    div()
                                        .font_family(p.mono)
                                        .text_size(px(11.))
                                        .text_color(p.muted)
                                        .child(g.en),
                                ),
                        )
                        .child(
                            div()
                                .text_size(px(13.5))
                                .line_height(px(23.))
                                .text_color(p.ink)
                                .child(g.simple),
                        )
                        .child(
                            div()
                                .text_size(px(13.))
                                .line_height(px(22.))
                                .text_color(p.text)
                                .child(g.analogy),
                        )
                        .when(!g.code.is_empty(), |c| {
                            c.child(
                                div()
                                    .px(px(10.))
                                    .py(px(6.))
                                    .rounded(px(6.))
                                    .bg(p.side_tint)
                                    .font_family(p.mono)
                                    .text_size(px(11.5))
                                    .text_color(p.ink)
                                    .child(g.code),
                            )
                        }),
                )
            });

        // ===================================================================
        // Body Right Block (440px): ONE Compact Self-Contained K Terminal Card
        // ===================================================================
        let mut preset_links = div().flex().items_center().gap(px(10.));
        for (idx, pr) in lesson.presets.iter().enumerate() {
            let on = idx == self.preset_idx;
            let code = pr.code;
            preset_links = preset_links.child(
                div()
                    .id(("kt-pr", idx))
                    .cursor_pointer()
                    .text_size(px(11.5))
                    .whitespace_nowrap()
                    .font_weight(if on {
                        FontWeight::MEDIUM
                    } else {
                        FontWeight::NORMAL
                    })
                    .text_color(if on { p.ink } else { p.muted })
                    .hover(|s| s.text_color(p.ink))
                    .on_click(cx.listener(move |this, _, w, cx| {
                        this.preset_idx = idx;
                        this.apply_code(code, true, w, cx);
                    }))
                    .child(pr.label),
            );
        }

        let step_label: SharedString = match self.step_cursor {
            Some(i) => format!("{}/{}", i + 1, self.last_run.steps.len()).into(),
            None => "单步".into(),
        };

        // Theme-adaptive terminal surface tokens: crisp macOS-light terminal in Light mode, obsidian console in Dark mode
        let term_bg: Hsla = if p.dark { rgb(0x09090b).into() } else { rgb(0xf8f9fa).into() };
        let term_bar: Hsla = if p.dark { rgb(0x121215).into() } else { rgb(0xf3f4f6).into() };
        let term_line: Hsla = if p.dark { hsla(0., 0., 1., 0.09) } else { p.line };
        let term_dot: Hsla = if p.dark { hsla(0., 0., 1., 0.22) } else { hsla(0., 0., 0., 0.14) };
        let term_btn_bg: Hsla = if p.dark { hsla(0., 0., 1., 0.06) } else { p.page };
        let term_btn_border: Hsla = if p.dark { hsla(0., 0., 1., 0.16) } else { p.line };
        let term_btn_hover: Hsla = if p.dark { hsla(0., 0., 1., 0.12) } else { p.hover };
        let term_ghost_hover: Hsla = if p.dark { hsla(0., 0., 1., 0.08) } else { hsla(0., 0., 0., 0.05) };
        let term_run_bg: Hsla = if p.dark { rgb(0xf4f4f5).into() } else { p.primary };
        let term_run_fg: Hsla = if p.dark { rgb(0x09090b).into() } else { p.on_primary };
        let term_ink: Hsla = if p.dark { rgb(0xf4f4f5).into() } else { p.ink };
        let term_muted: Hsla = if p.dark { rgb(0x9ca3af).into() } else { p.muted };
        let term_faint: Hsla = if p.dark { rgb(0x6b7280).into() } else { p.faint };
        let term_green: Hsla = if p.dark { rgb(0x4ade80).into() } else { p.green_ink };
        let term_blue: Hsla = if p.dark { rgb(0x93c5fd).into() } else { rgb(0x2563eb).into() };
        let term_red: Hsla = if p.dark { rgb(0xf87171).into() } else { p.red };
        let term_red_ink: Hsla = if p.dark { rgb(0xfca5a5).into() } else { p.red_ink };

        let mut out_lines = div()
            .flex()
            .flex_col()
            .gap(px(5.))
            .font_family(p.mono)
            .text_size(px(12.5))
            .line_height(px(21.));

        out_lines = out_lines.child(
            div()
                .flex()
                .items_center()
                .gap(px(7.))
                .mb(px(3.))
                .child(div().text_size(px(12.)).text_color(term_blue).child("~/klang"))
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(term_green).child("$"))
                .child(div().text_size(px(12.)).text_color(term_ink).child(if is_spotlight {
                    format!("k {}  # 步骤 {:02}", lesson.file, cur_step + 1)
                } else {
                    format!("k {}", lesson.file)
                })),
        );

        if cur_outputs.is_empty() && active_err.is_none() {
            out_lines = out_lines.child(
                div()
                    .text_size(px(12.))
                    .text_color(term_faint)
                    .child("(no output)"),
            );
        } else {
            for ln in cur_outputs {
                out_lines = out_lines.child(div().text_color(term_ink).child(ln.clone()));
            }
        }

        if let Some(err) = active_err {
            out_lines = out_lines.child(
                div()
                    .mt(px(8.))
                    .pl(px(12.))
                    .py(px(4.))
                    .border_l_2()
                    .border_color(term_red)
                    .flex()
                    .flex_col()
                    .gap(px(4.))
                    .child(
                        div()
                            .font_family(p.mono)
                            .text_size(px(12.))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(term_red_ink)
                            .child(err.title.clone()),
                    )
                    .child(
                        div()
                            .text_size(px(12.5))
                            .line_height(px(20.))
                            .text_color(term_ink)
                            .child(err.coach.clone()),
                    ),
            );
        } else {
            out_lines = out_lines.child(
                div()
                    .mt(px(6.))
                    .flex()
                    .items_center()
                    .gap(px(7.))
                    .child(div().text_size(px(12.)).text_color(term_blue).child("~/klang"))
                    .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(term_green).child("$"))
                    .child(div().w(px(7.)).h(px(13.)).rounded(px(1.)).bg(term_faint)),
            );
        }

        let mut mem_rows = div()
            .flex()
            .flex_col()
            .gap(px(5.))
            .font_family(p.mono);
        mem_rows = mem_rows.child(
            div()
                .flex()
                .items_center()
                .gap(px(7.))
                .mb(px(3.))
                .child(div().text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(term_green).child("$"))
                .child(div().text_size(px(12.)).text_color(term_muted).child("k inspect --vars")),
        );
        if cur_vars.is_empty() {
            mem_rows = mem_rows.child(
                div()
                    .text_size(px(12.))
                    .text_color(term_faint)
                    .child("当前作用域还没有变量。"),
            );
        } else {
            for v in cur_vars {
                mem_rows = mem_rows.child(
                    div()
                        .py(px(4.))
                        .border_b_1()
                        .border_color(term_line)
                        .flex()
                        .items_center()
                        .justify_between()
                        .gap(px(10.))
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .gap(px(8.))
                                .child(
                                    div()
                                        .text_size(px(12.))
                                        .font_weight(FontWeight::MEDIUM)
                                        .text_color(term_blue)
                                        .child(v.name.clone()),
                                )
                                .child(
                                    div()
                                        .text_size(px(11.))
                                        .text_color(term_muted)
                                        .child(if v.is_var { "var" } else { "let" }),
                                ),
                        )
                        .child(
                            div()
                                .text_size(px(12.))
                                .text_color(term_green)
                                .overflow_hidden()
                                .whitespace_nowrap()
                                .child(v.display.clone()),
                        ),
                );
            }
        }

        let term_status_caption: String = if let Some(st) = active_step {
            format!("line {} · {}", st.line, st.narration)
        } else if active_err.is_some() {
            "exit 1 · ⌘Enter 重试".into()
        } else if is_spotlight {
            "exit 0 · 聚光灯实时运行".into()
        } else {
            "exit 0 · ⌘Enter 运行".into()
        };

        let line_count = self.code_editor.read(cx).value().lines().count();
        let editor_h = if self.editor_expanded {
            420.0
        } else {
            (line_count as f32 * 20.0 + 46.0).clamp(240.0, 326.0)
        };

        let mode_switcher = div()
            .p(px(2.))
            .rounded(px(7.))
            .border_1()
            .border_color(term_line)
            .bg(if p.dark { hsla(0., 0., 1., 0.04) } else { p.subtle })
            .flex()
            .items_center()
            .gap(px(2.))
            .child(
                div()
                    .id("kt-mode-sp")
                    .cursor_pointer()
                    .px(px(8.))
                    .py(px(2.5))
                    .rounded(px(5.))
                    .bg(if is_spotlight { p.page } else { transparent_black() })
                    .text_size(px(11.))
                    .font_weight(if is_spotlight {
                        FontWeight::SEMIBOLD
                    } else {
                        FontWeight::NORMAL
                    })
                    .text_color(if is_spotlight { term_ink } else { term_muted })
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.code_mode = CodePaneMode::Spotlight;
                        this.step_cursor = None;
                        this.sync_spotlight_run();
                        cx.notify();
                    }))
                    .child("聚光灯"),
            )
            .child(
                div()
                    .id("kt-mode-ed")
                    .cursor_pointer()
                    .px(px(8.))
                    .py(px(2.5))
                    .rounded(px(5.))
                    .bg(if !is_spotlight { p.page } else { transparent_black() })
                    .text_size(px(11.))
                    .font_weight(if !is_spotlight {
                        FontWeight::SEMIBOLD
                    } else {
                        FontWeight::NORMAL
                    })
                    .text_color(if !is_spotlight { term_ink } else { term_muted })
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.code_mode = CodePaneMode::Edit;
                        cx.notify();
                    }))
                    .child("自由编辑"),
            );

        let compact_terminal_card = div()
            .w_full()
            .flex()
            .flex_col()
            .gap(px(14.))
            .child(
                div()
                    .w_full()
                    .rounded(px(10.))
                    .border_1()
                    .border_color(p.line_strong)
                    .bg(p.page)
                    .shadow(pro_card_shadow(p.dark))
                    .overflow_hidden()
                    .flex()
                    .flex_col()
                    // Authentic Terminal Window Title Bar + Code Hike Mode Switcher
                    .child(
                        div()
                            .h(px(42.))
                            .px(px(12.))
                            .border_b_1()
                            .border_color(term_line)
                            .bg(term_bar)
                            .flex()
                            .items_center()
                            .justify_between()
                            .gap(px(8.))
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(8.))
                                    .min_w_0()
                                    .child(
                                        // Three understated window dots
                                        div()
                                            .flex()
                                            .items_center()
                                            .gap(px(4.5))
                                            .child(div().w(px(8.5)).h(px(8.5)).rounded_full().bg(term_dot))
                                            .child(div().w(px(8.5)).h(px(8.5)).rounded_full().bg(term_dot))
                                            .child(div().w(px(8.5)).h(px(8.5)).rounded_full().bg(term_dot)),
                                    )
                                    .child(pro_icon(ProIcon::Terminal, 13., term_muted))
                                    .child(
                                        div()
                                            .font_family(p.mono)
                                            .text_size(px(11.5))
                                            .font_weight(FontWeight::MEDIUM)
                                            .text_color(term_ink)
                                            .whitespace_nowrap()
                                            .child(lesson.file),
                                    )
                                    .child(mode_switcher),
                            )
                            .child(
                                div()
                                    .flex_shrink_0()
                                    .flex()
                                    .items_center()
                                    .gap(px(5.))
                                    .when(!is_spotlight, |d| {
                                        d.child(
                                            div()
                                                .id("kt-reset")
                                                .cursor_pointer()
                                                .px(px(6.))
                                                .py(px(4.))
                                                .rounded(px(6.))
                                                .text_size(px(11.5))
                                                .text_color(term_muted)
                                                .hover(move |s| {
                                                    s.bg(term_ghost_hover).text_color(term_ink)
                                                })
                                                .on_click(cx.listener(|this, _, w, cx| {
                                                    let starter = this.lesson().starter;
                                                    this.preset_idx = 0;
                                                    this.apply_code(starter, true, w, cx);
                                                    this.toast("已重置代码");
                                                }))
                                                .child("重置"),
                                        )
                                    })
                                    .child(
                                        div()
                                            .id("kt-step")
                                            .cursor_pointer()
                                            .px(px(8.))
                                            .py(px(4.))
                                            .rounded(px(6.))
                                            .border_1()
                                            .border_color(term_btn_border)
                                            .bg(term_btn_bg)
                                            .text_size(px(11.5))
                                            .font_weight(FontWeight::MEDIUM)
                                            .text_color(term_ink)
                                            .hover(move |s| s.bg(term_btn_hover))
                                            .on_click(cx.listener(|this, _, w, cx| {
                                                if this.code_mode == CodePaneMode::Spotlight {
                                                    this.enter_edit_from_spotlight(w, cx);
                                                }
                                                this.step_forward(cx);
                                            }))
                                            .child(step_label),
                                    )
                                    .child(
                                        div()
                                            .id("kt-run")
                                            .cursor_pointer()
                                            .px(px(9.))
                                            .py(px(4.))
                                            .rounded(px(6.))
                                            .bg(term_run_bg)
                                            .flex()
                                            .items_center()
                                            .gap(px(4.5))
                                            .text_size(px(11.5))
                                            .font_weight(FontWeight::SEMIBOLD)
                                            .text_color(term_run_fg)
                                            .hover(|s| s.opacity(0.88))
                                            .on_click(cx.listener(|this, _, _, cx| {
                                                if this.code_mode == CodePaneMode::Spotlight {
                                                    this.sync_spotlight_run();
                                                    this.toast("已运行当前聚光灯代码");
                                                    cx.notify();
                                                } else {
                                                    this.run_code(false, cx);
                                                }
                                            }))
                                            .child(pro_icon(ProIcon::Play, 11., term_run_fg))
                                            .child("运行"),
                                    ),
                            ),
                    )
                    // Code Pane: Code Hike Spotlight Walkthrough OR Live Editable KUI Editor
                    .child(if is_spotlight {
                        self.render_spotlight_code(cur_spotlight, &p, cx)
                    } else {
                        div()
                            .w_full()
                            .flex()
                            .flex_col()
                            .when(lesson.presets.len() > 1, |d| {
                                d.child(
                                    div()
                                        .h(px(30.))
                                        .px(px(14.))
                                        .border_b_1()
                                        .border_color(p.line_soft)
                                        .bg(p.page)
                                        .flex()
                                        .items_center()
                                        .justify_between()
                                        .gap(px(8.))
                                        .child(
                                            div()
                                                .flex()
                                                .items_center()
                                                .gap(px(10.))
                                                .child(
                                                    div()
                                                        .text_size(px(11.5))
                                                        .text_color(p.faint)
                                                        .child("示例"),
                                                )
                                                .child(preset_links),
                                        )
                                        .when(line_count > 11, |d| {
                                            d.child(
                                                div()
                                                    .id("kt-ed-exp")
                                                    .cursor_pointer()
                                                    .text_size(px(11.))
                                                    .text_color(p.muted)
                                                    .hover(|s| s.text_color(p.ink))
                                                    .on_click(cx.listener(|this, _, _, cx| {
                                                        this.editor_expanded =
                                                            !this.editor_expanded;
                                                        cx.notify();
                                                    }))
                                                    .child(if self.editor_expanded {
                                                        "收起"
                                                    } else {
                                                        "展开"
                                                    }),
                                            )
                                        }),
                                )
                            })
                            .child(
                                div()
                                    .h(px(editor_h))
                                    .px(px(16.))
                                    .py(px(14.))
                                    .bg(p.page)
                                    .font_family(p.mono)
                                    .child(self.code_editor.clone()),
                            )
                            .into_any_element()
                    })
                    // Theme-Adaptive Live Shell Terminal Console (196px)
                    .child(
                        div()
                            .h(px(196.))
                            .border_t_1()
                            .border_color(term_line)
                            .bg(term_bg)
                            .flex()
                            .flex_col()
                            .child(
                                div()
                                    .relative()
                                    .h(px(34.))
                                    .px(px(16.))
                                    .border_b_1()
                                    .border_color(term_line)
                                    .bg(term_bar)
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .gap(px(8.))
                                    .child(
                                        div()
                                            .relative()
                                            .h_full()
                                            .flex()
                                            .items_center()
                                            .gap(px(14.))
                                            .child(pro_underline_indicator(
                                                "kt-term-ind",
                                                if self.term_tab == TerminalTab::Output {
                                                    "out"
                                                } else {
                                                    "mem"
                                                },
                                                self.term_sensor.clone(),
                                                1.5,
                                                term_ink,
                                            ))
                                            .child(
                                                div()
                                                    .id("kt-tab-out")
                                                    .relative()
                                                    .h_full()
                                                    .cursor_pointer()
                                                    .flex()
                                                    .items_center()
                                                    .gap(px(5.))
                                                    .text_size(px(11.5))
                                                    .font_weight(FontWeight::MEDIUM)
                                                    .text_color(
                                                        if self.term_tab == TerminalTab::Output {
                                                            term_ink
                                                        } else {
                                                            term_muted
                                                        },
                                                    )
                                                    .when(
                                                        self.term_tab == TerminalTab::Output,
                                                        |d| {
                                                            d.child(pro_mark_selected(
                                                                &self.term_sensor,
                                                            ))
                                                        },
                                                    )
                                                    .on_click(cx.listener(|this, _, _, cx| {
                                                        this.term_tab = TerminalTab::Output;
                                                        cx.notify();
                                                    }))
                                                    .child("终端输出"),
                                            )
                                            .child(
                                                div()
                                                    .id("kt-tab-mem")
                                                    .relative()
                                                    .h_full()
                                                    .cursor_pointer()
                                                    .flex()
                                                    .items_center()
                                                    .gap(px(4.))
                                                    .text_size(px(11.5))
                                                    .font_weight(FontWeight::MEDIUM)
                                                    .text_color(
                                                        if self.term_tab == TerminalTab::Memory {
                                                            term_ink
                                                        } else {
                                                            term_muted
                                                        },
                                                    )
                                                    .when(
                                                        self.term_tab == TerminalTab::Memory,
                                                        |d| {
                                                            d.child(pro_mark_selected(
                                                                &self.term_sensor,
                                                            ))
                                                        },
                                                    )
                                                    .on_click(cx.listener(|this, _, _, cx| {
                                                        this.term_tab = TerminalTab::Memory;
                                                        cx.notify();
                                                    }))
                                                    .child("内存变量")
                                                    .child(
                                                        div()
                                                            .font_family(p.mono)
                                                            .text_size(px(10.5))
                                                            .text_color(term_muted)
                                                            .child(cur_vars.len().to_string()),
                                                    ),
                                            ),
                                    )
                                    .child(
                                        div()
                                            .font_family(p.mono)
                                            .text_size(px(11.))
                                            .text_color(if self.last_run.error.is_some() {
                                                term_red_ink
                                            } else if active_step.is_some() {
                                                term_ink
                                            } else {
                                                term_green
                                            })
                                            .overflow_hidden()
                                            .whitespace_nowrap()
                                            .child(term_status_caption),
                                    ),
                            )
                            .child(
                                div()
                                    .id("kt-term-scroll")
                                    .flex_1()
                                    .overflow_y_scroll()
                                    .px(px(18.))
                                    .py(px(14.))
                                    .child(if self.term_tab == TerminalTab::Output {
                                        out_lines.into_any_element()
                                    } else {
                                        mem_rows.into_any_element()
                                    }),
                            ),
                    ),
            )
            // Compact Hands-On Strip Directly Beneath Small Terminal Block
            .child(
                div()
                    .w_full()
                    .p(px(14.))
                    .rounded(px(8.))
                    .border_1()
                    .border_color(if solved { p.green } else { p.line })
                    .bg(p.side_tint)
                    .flex()
                    .flex_col()
                    .gap(px(8.))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .gap(px(8.))
                            .child(
                                div()
                                    .text_size(px(12.5))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(if solved { p.green_ink } else { p.ink })
                                    .child(if solved { "✓ 实验已完成" } else { "动手试试" }),
                            )
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(10.))
                                    .child(
                                        div()
                                            .id("kt-hint-btn")
                                            .cursor_pointer()
                                            .text_size(px(11.5))
                                            .text_color(p.muted)
                                            .hover(|s| s.text_color(p.ink))
                                            .on_click(cx.listener(|this, _, _, cx| {
                                                this.hint_open = !this.hint_open;
                                                cx.notify();
                                            }))
                                            .child(if self.hint_open { "收起提示" } else { "提示" }),
                                    )
                                    .child(
                                        div()
                                            .id("kt-sol-btn")
                                            .cursor_pointer()
                                            .text_size(px(11.5))
                                            .text_color(p.muted)
                                            .hover(|s| s.text_color(p.ink))
                                            .on_click(cx.listener(|this, _, w, cx| {
                                                let sol = this.lesson().solution;
                                                this.apply_code(sol, false, w, cx);
                                            }))
                                            .child("填入示例"),
                                    ),
                            ),
                    )
                    .child(
                        div()
                            .text_size(px(12.5))
                            .text_color(p.text)
                            .child(lesson.challenge),
                    )
                    .when(self.hint_open, |d| {
                        d.child(
                            div()
                                .pt(px(6.))
                                .border_t_1()
                                .border_color(p.line_soft)
                                .text_size(px(12.))
                                .text_color(p.muted)
                                .child(lesson.hint),
                        )
                    })
                    .when(solved && self.lesson_idx + 1 < LESSONS.len(), |d| {
                        let next_idx = self.lesson_idx + 1;
                        let next_title = LESSONS[next_idx].short_title;
                        d.child(div().pt(px(2.)).child(pro_btn(
                            "kt-solved-next",
                            format!("下一章：{next_title} →"),
                            None,
                            ProBtnStyle::Primary,
                            true,
                            cx,
                            move |this, w, cx| this.load_lesson(next_idx, w, cx),
                        )))
                    }),
            )
            .child(term_card);

        // ===================================================================
        // Pinned Quiet Bottom Chapter Navigation Bar
        // ===================================================================
        let bottom_bar = div()
            .h(px(48.))
            .px(px(32.))
            .border_t_1()
            .border_color(p.line)
            .bg(p.page)
            .flex()
            .items_center()
            .justify_between()
            .child(if self.lesson_idx > 0 {
                let prev = self.lesson_idx - 1;
                div()
                    .id("kt-foot-prev")
                    .cursor_pointer()
                    .text_size(px(12.5))
                    .text_color(p.muted)
                    .hover(|s| s.text_color(p.ink))
                    .on_click(cx.listener(move |this, _, w, cx| this.load_lesson(prev, w, cx)))
                    .child(format!("← 上一章 · {}", LESSONS[prev].short_title))
                    .into_any_element()
            } else {
                div()
                    .text_size(px(12.))
                    .text_color(p.faint)
                    .child("前言")
                    .into_any_element()
            })
            .child(
                div()
                    .font_family(p.mono)
                    .text_size(px(11.5))
                    .text_color(p.muted)
                    .child(format!("第 {} / 15 章", lesson.num)),
            )
            .child(if self.lesson_idx + 1 < LESSONS.len() {
                let next = self.lesson_idx + 1;
                div()
                    .id("kt-foot-next")
                    .cursor_pointer()
                    .text_size(px(12.5))
                    .font_weight(FontWeight::MEDIUM)
                    .text_color(p.ink)
                    .hover(|s| s.opacity(0.72))
                    .on_click(cx.listener(move |this, _, w, cx| this.load_lesson(next, w, cx)))
                    .child(format!("下一章 · {} →", LESSONS[next].short_title))
                    .into_any_element()
            } else {
                div()
                    .text_size(px(12.5))
                    .text_color(p.muted)
                    .child("全书阅读完成")
                    .into_any_element()
            });

        let chapters_modal = self.render_chapters_modal(&p, cx);
        let glossary_modal = self.render_glossary_modal(&p, cx);
        let lightbox_modal = self.render_lightbox_modal(&p, cx);

        // ===================================================================
        // Unified Single-Canvas Page Root
        // ===================================================================
        div()
            .id("kt-gpui-root")
            .relative()
            .size_full()
            .flex()
            .flex_col()
            .bg(p.page)
            .text_color(p.ink)
            .when(cfg!(target_family = "wasm"), |mut d| {
                d = d.font_family("KUI Preview Latin");
                d.text_style().font_fallbacks = Some(FontFallbacks::from_fonts(vec![
                    "KUI Input Sans".into(),
                    "Fira Code".into(),
                ]));
                d
            })
            .child(top_bar)
            // Code Hike Sticky Dual-Scroll Editorial Layout (left walkthrough scrolls, right Spotlight + Terminal stays pinned!)
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .w_full()
                    .px(px(32.))
                    .flex()
                    .justify_center()
                    .child(
                        div()
                            .w_full()
                            .max_w(px(1260.))
                            .h_full()
                            .min_h_0()
                            .flex()
                            .items_stretch()
                            .gap(px(32.))
                            // Left Scrollable Code Hike Walkthrough Column
                            .child(
                                div()
                                    .id("kt-page-scroll")
                                    .track_scroll(&self.scroll_handle)
                                    .flex_1()
                                    .min_w_0()
                                    .h_full()
                                    .overflow_y_scroll()
                                    .pr(px(10.))
                                    .py(px(24.))
                                    .flex()
                                    .flex_col()
                                    .gap(px(20.))
                                    .child(
                                        div()
                                            .flex()
                                            .flex_col()
                                            .gap(px(6.))
                                            .child(
                                                div()
                                                    .font_family(p.mono)
                                                    .text_size(px(12.))
                                                    .text_color(p.muted)
                                                    .child(format!(
                                                        "{}  ·  第 {} 章",
                                                        lesson.part, lesson.num
                                                    )),
                                            )
                                            .child(
                                                div()
                                                    .text_size(px(25.))
                                                    .font_weight(FontWeight::SEMIBOLD)
                                                    .text_color(p.ink)
                                                    .child(lesson.title),
                                            )
                                            .child(
                                                div()
                                                    .text_size(px(14.5))
                                                    .line_height(px(25.))
                                                    .text_color(p.text)
                                                    .child(lesson.lead),
                                            ),
                                    )
                                    .child(stepper_bar)
                                    .child(reading_col),
                            )
                            // Right Sticky Code Hike Spotlight + Live K Terminal + Glossary Column
                            .child(
                                div()
                                    .id("kt-right-scroll")
                                    .w(px(556.))
                                    .flex_shrink_0()
                                    .h_full()
                                    .overflow_y_scroll()
                                    .py(px(24.))
                                    .child(compact_terminal_card),
                            ),
                    ),
            )
            .child(bottom_bar)
            .when_some(chapters_modal, |d, m| d.child(m))
            .when_some(glossary_modal, |d, m| d.child(m))
            .when_some(lightbox_modal, |d, m| d.child(m))
            .child(pro_toast_banner(self.toast.clone()))
    }
}

/// Compute syntax-highlight byte ranges for one K code line in the Code Hike Spotlight view.
fn k_syntax_highlights(
    text: &str,
    dark: bool,
    base_col: Hsla,
) -> Vec<(std::ops::Range<usize>, HighlightStyle)> {
    let kw_col: Hsla = if dark {
        rgb(0xc4b5fd).into()
    } else {
        rgb(0x9a3412).into()
    };
    let ty_col: Hsla = if dark {
        rgb(0x7dd3fc).into()
    } else {
        rgb(0x1d4ed8).into()
    };
    let str_col: Hsla = if dark {
        rgb(0x86efac).into()
    } else {
        rgb(0x15803d).into()
    };
    let num_col: Hsla = if dark {
        rgb(0xfcd34d).into()
    } else {
        rgb(0xb45309).into()
    };
    let cm_col: Hsla = if dark {
        rgb(0x71717a).into()
    } else {
        rgb(0x8a8a8e).into()
    };

    let mut out = Vec::new();
    let bytes = text.as_bytes();
    let n = bytes.len();
    let mut i = 0usize;

    while i < n {
        if bytes[i] == b'/' && bytes.get(i + 1) == Some(&b'/') {
            out.push((i..n, HighlightStyle::color(cm_col)));
            break;
        }
        if bytes[i] == b'"' {
            let start = i;
            i += 1;
            while i < n && bytes[i] != b'"' {
                if bytes[i] == b'\\' && i + 1 < n {
                    i += 1;
                    i += text[i..].chars().next().map_or(1, char::len_utf8);
                } else {
                    i += text[i..].chars().next().map_or(1, char::len_utf8);
                }
            }
            if i < n {
                i += 1;
            }
            out.push((start..i, HighlightStyle::color(str_col)));
            continue;
        }
        if bytes[i].is_ascii_digit()
            && (i == 0 || (!bytes[i - 1].is_ascii_alphanumeric() && bytes[i - 1] != b'_'))
        {
            let start = i;
            while i < n && (bytes[i].is_ascii_digit() || bytes[i] == b'.' || bytes[i] == b'_') {
                i += 1;
            }
            out.push((start..i, HighlightStyle::color(num_col)));
            continue;
        }
        if bytes[i].is_ascii_alphabetic() || bytes[i] == b'_' {
            let start = i;
            while i < n && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_') {
                i += 1;
            }
            let word = &text[start..i];
            let col = if matches!(
                word,
                "fn" | "let"
                    | "var"
                    | "const"
                    | "struct"
                    | "enum"
                    | "if"
                    | "else"
                    | "match"
                    | "guard"
                    | "for"
                    | "in"
                    | "while"
                    | "loop"
                    | "break"
                    | "continue"
                    | "return"
                    | "from"
                    | "defer"
                    | "import"
                    | "as"
                    | "true"
                    | "false"
                    | "null"
                    | "recursive"
                    | "thread_fn"
                    | "extern"
                    | "export"
            ) {
                Some(kw_col)
            } else if matches!(
                word,
                "i64"
                    | "i32"
                    | "u8"
                    | "u32"
                    | "f64"
                    | "f32"
                    | "bool"
                    | "Item"
                    | "Order"
                    | "Shape"
                    | "Result"
                    | "Student"
                    | "Product"
                    | "Record"
            ) {
                Some(ty_col)
            } else {
                None
            };
            if let Some(c) = col {
                out.push((start..i, HighlightStyle::color(c)));
            } else {
                let _ = base_col;
            }
            continue;
        }
        i += text[i..].chars().next().map_or(1, char::len_utf8);
    }
    out
}

/// Restrained editorial K syntax highlighter for KUI [`Editor`].
fn make_klang_styler(dark: bool) -> RunStyler {
    let kw_col: Hsla = if dark {
        rgb(0xc4b5fd).into()
    } else {
        rgb(0x9a3412).into()
    };
    let ty_col: Hsla = if dark {
        rgb(0x7dd3fc).into()
    } else {
        rgb(0x1d4ed8).into()
    };
    let str_col: Hsla = if dark {
        rgb(0x86efac).into()
    } else {
        rgb(0x15803d).into()
    };
    let num_col: Hsla = if dark {
        rgb(0xfcd34d).into()
    } else {
        rgb(0xb45309).into()
    };
    let cm_col: Hsla = if dark {
        rgb(0x71717a).into()
    } else {
        rgb(0x8a8a8e).into()
    };

    Rc::new(move |text: &str, base: &TextRun| {
        if text.is_empty() {
            return vec![base.clone()];
        }
        let mut runs = Vec::new();
        let bytes = text.as_bytes();
        let n = bytes.len();
        let mut i = 0usize;

        let push = |runs: &mut Vec<TextRun>, len: usize, color: Hsla| {
            if len == 0 {
                return;
            }
            if let Some(last) = runs.last_mut()
                && last.color == color
            {
                last.len += len;
                return;
            }
            let mut r = base.clone();
            r.len = len;
            r.color = color;
            runs.push(r);
        };

        while i < n {
            if bytes[i] == b'/' && bytes.get(i + 1) == Some(&b'/') {
                let start = i;
                while i < n && bytes[i] != b'\n' {
                    i += text[i..].chars().next().map_or(1, char::len_utf8);
                }
                push(&mut runs, i - start, cm_col);
                continue;
            }
            if bytes[i] == b'"' {
                let start = i;
                i += 1;
                while i < n && bytes[i] != b'"' {
                    if bytes[i] == b'\\' && i + 1 < n {
                        i += 1;
                        i += text[i..].chars().next().map_or(1, char::len_utf8);
                    } else {
                        i += text[i..].chars().next().map_or(1, char::len_utf8);
                    }
                }
                if i < n {
                    i += 1;
                }
                push(&mut runs, i - start, str_col);
                continue;
            }
            if bytes[i].is_ascii_digit()
                && (i == 0 || !bytes[i - 1].is_ascii_alphanumeric() && bytes[i - 1] != b'_')
            {
                let start = i;
                while i < n && (bytes[i].is_ascii_digit() || bytes[i] == b'.' || bytes[i] == b'_') {
                    i += 1;
                }
                push(&mut runs, i - start, num_col);
                continue;
            }
            if bytes[i].is_ascii_alphabetic() || bytes[i] == b'_' {
                let start = i;
                while i < n && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_') {
                    i += 1;
                }
                let word = &text[start..i];
                let col = if matches!(
                    word,
                    "fn" | "let"
                        | "var"
                        | "const"
                        | "struct"
                        | "enum"
                        | "if"
                        | "else"
                        | "match"
                        | "guard"
                        | "for"
                        | "in"
                        | "while"
                        | "loop"
                        | "break"
                        | "continue"
                        | "return"
                        | "from"
                        | "defer"
                        | "import"
                        | "as"
                        | "true"
                        | "false"
                        | "null"
                        | "recursive"
                        | "thread_fn"
                        | "extern"
                        | "export"
                ) {
                    kw_col
                } else if matches!(
                    word,
                    "i64"
                        | "i32"
                        | "u8"
                        | "u32"
                        | "f64"
                        | "f32"
                        | "bool"
                        | "Item"
                        | "Order"
                        | "Shape"
                        | "Result"
                        | "Student"
                ) {
                    ty_col
                } else {
                    base.color
                };
                push(&mut runs, i - start, col);
                continue;
            }
            let ch_len = text[i..].chars().next().map_or(1, char::len_utf8);
            push(&mut runs, ch_len, base.color);
            i += ch_len;
        }
        runs
    })
}
