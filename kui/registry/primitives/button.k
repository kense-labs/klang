// Shared interaction state contract for KUI button-like controls (no default chrome).
// Exact 1:1 port of KUI registry/src/primitives/button.rs.

namespace kui;

import engine.state;

struct ButtonBehavior {
    id: u64,
    disabled: bool = false,
    selected: bool = false,
}

fn button_behavior(id: const u8[:]) -> ButtonBehavior {
    ButtonBehavior { id: kui_ui::eid_hash(id), disabled: false, selected: false }
}

fn with_disabled(b: ButtonBehavior, d: bool) -> ButtonBehavior {
    ButtonBehavior { disabled: d, ..b }
}

fn with_selected(b: ButtonBehavior, s: bool) -> ButtonBehavior {
    ButtonBehavior { selected: s, ..b }
}
