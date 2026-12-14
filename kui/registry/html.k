// Render KUI controls as native, accessible HTML in static documents.
// Exact 1:1 port of KUI registry/src/html.rs.

namespace kui;

import std;
import foundation.tokens;

enum HtmlButtonVariant {
    Primary,
    Secondary,
    Ghost,
    Danger,
}

enum HtmlSize {
    Sm,
    Md,
    Lg,
}

enum HtmlInputMode {
    Single,
    Multi,
    Password,
    Search,
    InlineSingle,
    InlineMulti,
}

// Render a KUI Button using its configured size, variant and activation state.
fn html_button(
    variant: HtmlButtonVariant,
    size: HtmlSize,
    disabled: bool,
    loading: bool,
    attrs: const u8[:],
    children: const u8[:],
) -> u8[>..] {
    let height: i64 = match size {
        Sm => 36,
        Md => 44,
        Lg => 50,
    };
    let radius: i64 = SURFACE_RADIUS as i64;
    let vname: const u8[:] = match variant {
        Primary => "primary",
        Secondary => "secondary",
        Ghost => "ghost",
        Danger => "danger",
    };
    let state: const u8[:] = if disabled {
        " disabled"
    } else if loading {
        " aria-busy=\"true\" aria-disabled=\"true\""
    } else {
        ""
    };
    var out: u8[>..] = [];
    format(
        out,
        "<button type=\"button\" data-kui-control=\"button\" data-variant=\"", vname,
        "\" style=\"--kui-height:", height, "px;--kui-radius:", radius, "px\" ",
        attrs, state, ">", children, "</button>",
    );
    return out;
}

// Render a native HTML editor with the same input mode as the GPU field.
fn html_field(mode: HtmlInputMode, attrs: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    if mode == HtmlInputMode.Multi || mode == HtmlInputMode.InlineMulti {
        format(out, "<textarea data-kui-control=\"field\" ", attrs, "></textarea>");
        return out;
    }
    let kind: const u8[:] = match mode {
        Search => "search",
        Password => "password",
        _ => "text",
    };
    format(out, "<input data-kui-control=\"field\" type=\"", kind, "\" ", attrs, ">");
    return out;
}
