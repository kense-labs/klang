// Kense geometric brand mark for compact controls and lockups.
// Based on docs/logo/kense-mark-{light,dark}.svg in the K workspace.

namespace kui;

import engine.color;
import engine.element;
import foundation.tokens;

// KGPUI does not apply SVG clipPath. Intersect the blue wave with each bar in advance.
let KENSE_MARK_SVG: const u8[:] = "<svg viewBox=\"0 0 100 100\" fill=\"currentColor\"><path d=\"M33.8 14.6V46.7L47.0 35.8L52.2 41.3L38.0 54.0H57.4L85.8 86.4H57.3L34.0 61.2V72.5L17.6 86.8H14.2V34.0Z\"/><path d=\"M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z\"/><path d=\"M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z\"/><path d=\"M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z\"/><path fill=\"#4D60FD\" d=\"M38.1 16.9L41.4 13.4L42.2 12.8L48.4 12.8L51.81 17.32L50.8 17.2L49.22 17.74L47.76 18.54L46.34 19.45L44.91 20.29L43.42 20.89L42.09 21.06Z\"/><path fill=\"#4D60FD\" d=\"M55.3 13.5L55.3 12.8L65.1 12.8L67.68 16.11L66.8 15.7L65.55 15.3L64.37 15.4L63.25 15.95L62.16 16.94L61.09 18.33L60.19 19.79Z\"/><path fill=\"#4D60FD\" d=\"M71.8 12.8L84.1 12.8L81.95 14.53L81.67 14.56L80.76 14.58L79.8 14.5L78.72 14.26L77.76 14.01L76.86 13.88L75.97 13.95L75.03 14.36L74 15.2L73.78 15.37Z\"/></svg>";

fn kense_mark(ui: kui_ui::Ui&, size_px: f32, dark: bool) -> kui_ui::El {
    let col = if dark { kui_ui::rgb(KENSE_ON_BRAND_HEX) } else { kui_ui::rgb(KENSE_BRAND_HEX) };
    kui_ui::svg_el(ui, KENSE_MARK_SVG, size_px, 100.0, col)
}
