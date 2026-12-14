// Website controls use the KUI document renderer; live stories use kgpui.
// Exact 1:1 port of KUI website/site/src/controls.rs.

namespace kui_site;

import std;
import kui.html;

fn ctrl_button(attrs: const u8[:], children: const u8[:]) -> u8[>..] {
    kui::html_button(kui::HtmlButtonVariant.Secondary, kui::HtmlSize.Md, false, false, attrs, children)
}

fn ctrl_search(attrs: const u8[:]) -> u8[>..] {
    kui::html_field(kui::HtmlInputMode.Search, attrs)
}

fn ctrl_text(attrs: const u8[:]) -> u8[>..] {
    kui::html_field(kui::HtmlInputMode.Single, attrs)
}
