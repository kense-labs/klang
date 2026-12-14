// KUI Engine — Style specification mapping directly onto official kense-labs/KGPUI (`kgpui`).
// Uses official `kgpui::Hsla`, `kgpui::CornerRadii`, `kgpui::BorderWidths`, `kgpui::BoxShadow`,
// `kgpui::Role`, and `kgpui::CursorStyle` directly with zero custom redefinitions.

namespace kui_ui;

import kgpui;
import .color;
import .geom;

enum Display {
    Flex,
    Block,
    None,
}

enum FlexDir {
    Row,
    Column,
    RowReverse,
    ColumnReverse,
}

enum Align {
    Stretch,
    Start,
    Center,
    End,
    Baseline,
}

enum Justify {
    Start,
    Center,
    End,
    Between,
    Around,
    Evenly,
}

enum Position {
    Relative,
    Absolute,
}

enum Overflow {
    Visible,
    Hidden,
    Scroll,
}

enum SizeSpec {
    Auto,
    Px { val: f32 },
    Percent { frac: f32 },
}

enum FontWeight {
    Regular,
    Medium,
    SemiBold,
    Bold,
}

enum FontFamily {
    Sans,
    Mono,
}

enum TextAlign {
    Left,
    Center,
    Right,
}

struct Style {
    display: Display = Display.Block,
    flex_dir: FlexDir = FlexDir.Row,
    flex_wrap: bool = false,
    flex_grow: f32 = 0.0,
    flex_shrink: f32 = 1.0,
    has_explicit_shrink: bool = false,
    flex_basis: SizeSpec = SizeSpec.Auto,
    align_items: Align = Align.Stretch,
    align_self: Align = Align.Stretch,
    has_align_self: bool = false,
    justify_content: Justify = Justify.Start,
    position: Position = Position.Relative,
    overflow_x: Overflow = Overflow.Visible,
    overflow_y: Overflow = Overflow.Visible,

    width: SizeSpec = SizeSpec.Auto,
    height: SizeSpec = SizeSpec.Auto,
    min_width: f32 = 0.0,
    min_height: f32 = 0.0,
    has_min_w: bool = false,
    has_min_h: bool = false,
    max_width: f32 = 1000000.0,
    max_height: f32 = 1000000.0,

    inset_top: f32 = 0.0,
    inset_right: f32 = 0.0,
    inset_bottom: f32 = 0.0,
    inset_left: f32 = 0.0,
    has_top: bool = false,
    has_right: bool = false,
    has_bottom: bool = false,
    has_left: bool = false,

    padding: kgpui::BorderWidths = kgpui::BorderWidths { .. },
    margin: kgpui::BorderWidths = kgpui::BorderWidths { .. },
    gap_x: f32 = 0.0,
    gap_y: f32 = 0.0,

    bg: kgpui::Hsla = kgpui::Hsla { .. },
    bg_gradient_end: kgpui::Hsla = kgpui::Hsla { .. },
    bg_gradient_angle: f32 = 0.0,
    has_gradient: bool = false,
    smooth_gradient: bool = false,

    border_widths: kgpui::BorderWidths = kgpui::BorderWidths { .. },
    border_color: kgpui::Hsla = kgpui::Hsla { .. },
    corners: kgpui::CornerRadii = kgpui::CornerRadii { .. },

    shadow: kgpui::BoxShadow = kgpui::BoxShadow { .. },
    has_shadow: bool = false,

    opacity: f32 = 1.0,
    z_index: i32 = 0,
    overlay_layer: bool = false,

    text_color: kgpui::Hsla = kgpui::Hsla { .. },
    has_text_color: bool = false,
    text_size: f32 = 14.0,
    has_text_size: bool = false,
    line_height: f32 = 20.0,
    has_line_height: bool = false,
    font_weight: FontWeight = FontWeight.Regular,
    has_font_weight: bool = false,
    font_family: FontFamily = FontFamily.Sans,
    has_font_family: bool = false,
    text_align: TextAlign = TextAlign.Left,
    whitespace_nowrap: bool = false,
    truncate: bool = false,

    cursor: kgpui::CursorStyle = kgpui::CursorStyle.Inherit,
    focus_ring_color: kgpui::Hsla = kgpui::Hsla { .. },
    has_focus_ring: bool = false,

    // Official `kgpui::Role` accessibility & interaction flags
    role: kgpui::Role = kgpui::Role.Group,
    has_explicit_role: bool = false,
    tab_index: i32 = -1,
    disabled: bool = false,
    busy: bool = false,
    checked: bool = false,
    has_checked: bool = false,
    selected: bool = false,
    expanded: bool = false,
    stop_propagation: bool = false,
}

fn default_style() -> Style { Style { .. } }
