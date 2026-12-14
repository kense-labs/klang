// KUI motion presets. Always branch on Theme.reduced_motion.
// Exact 1:1 port of KUI registry/src/foundation/motion.rs and DESIGN.md §6.

namespace kui;

struct MotionPreset {
    duration_ms: u64,
    ease: const u8[:],
}

struct MotionTokens {
    snappy: MotionPreset,
    smooth: MotionPreset,
    morph: MotionPreset,
    instant: MotionPreset,
}

fn motion_tokens() -> MotionTokens {
    MotionTokens {
        snappy: MotionPreset { duration_ms: 120, ease: "standard" },
        smooth: MotionPreset { duration_ms: 220, ease: "emphasized" },
        morph: MotionPreset { duration_ms: 280, ease: "emphasized" },
        instant: MotionPreset { duration_ms: 80, ease: "standard" },
    }
}

fn effective(mt: MotionTokens, preset: MotionPreset, reduced_motion: bool) -> MotionPreset {
    if reduced_motion {
        return MotionPreset { duration_ms: 0, ease: "linear" };
    }
    preset
}
