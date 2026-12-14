// KUI — Kense UI kit for K (klang), running on native desktop GPU and WebAssembly
// from one authoritative component source.
// Package entry point (`import kui from "./registry";`).

namespace kui;

// Official kense-labs/KGPUI v1.0.0 engine (`https://github.com/kense-labs/KGPUI`, rev `eb3455f`)
import kgpui;

// Layer 0: KUI-to-KGPUI Engine Bridge (`kui_ui`)
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.svg;
import engine.text;
import engine.state;
import engine.layout;
import engine.element;
import engine.host;
import engine.wasm_bridge;

// Layer 1: Foundation & Semantic HTML
import foundation.tokens;
import foundation.motion;
import foundation.theme;
import foundation.init;
import html;

// Layer 2: All 30 KUI Primitives
import primitives.sizing;
import primitives.button;
import primitives.control;
import primitives.family;
import primitives.color_motion;
import primitives.clipboard;
import primitives.currency;
import primitives.direct_touch;
import primitives.flyout;
import primitives.commit;
import primitives.disclosure;
import primitives.pro_icons;
import primitives.glyph;
import primitives.brand_mark;
import primitives.kense_mark;
import primitives.emoji_catalog;
import primitives.phone_flags;
import primitives.editor;
import primitives.field;
import primitives.form_chrome;
import primitives.form_choices;
import primitives.form_dates;
import primitives.form_files;
import primitives.menu;
import primitives.nav;
import primitives.picker;
import primitives.strip;
import primitives.presentation;
import primitives.plot;
import primitives.ops_surface;

// Layer 3: Pro Chrome, AppShell, and Flagship Button
import components.pro_chrome;
import components.app_shell;
import components.app_shell_flat;
import components.button.style;
import components.button.button;
