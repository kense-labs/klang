// Clipboard bridge shared across CopyButton, CodeBlock, InstallSnippet, and Editor.
// Exact 1:1 port of KUI registry/src/primitives/clipboard.rs.

namespace kui;

import std;
import engine.state;

fn clipboard_write(ui: kui_ui::Ui&, text: const u8[:]) -> bool {
    ui.clipboard_buf.resize(0);
    ui.clipboard_buf.append(text);
    ui.clipboard_pending = true;
    true
}

fn clipboard_read(ui: const kui_ui::Ui&) -> const u8[:] {
    ui.clipboard_buf
}

// Browsers acknowledge writes asynchronously. Only the requesting control
// consumes the result, including when a different control has gained focus.
fn copy_feedback(ui: kui_ui::Ui&, eid: u64, text: const u8[:], activated: bool) -> i32 {
    if activated {
        ui.clipboard_owner = eid;
        let ok = clipboard_write(ui, text);
        if ui.clipboard_async { return 0; }
        return if ok { 1 } else { -1 };
    }
    if ui.clipboard_owner == eid { return ui.clipboard_result; }
    0
}
