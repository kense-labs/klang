// Bespoke multi-facet folded-ribbon brand logomarks for the Kense product suite.
// Exact 1:1 port of KUI website/site/src/brand_marks.rs.

namespace kui_site;

import std;

fn silhouette_paths(kind: const u8[:]) -> const u8[:] {
    if kind == "kstack" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.92\" d=\"M32 7 55 18.5 32 30 9 18.5Z\"/><path fill=\"currentColor\" fill-opacity=\"0.64\" d=\"m15.6 26.8 16.4 8.2 16.4-8.2L55 30.2 32 41.8 9 30.2Z\"/><path fill=\"currentColor\" fill-opacity=\"0.42\" d=\"m15.6 38.6 16.4 8.2 16.4-8.2L55 42 32 53.6 9 42Z\"/>";
    }
    if kind == "kstudio" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.46\" fill-rule=\"evenodd\" d=\"M12 11h40a6 6 0 0 1 6 6v24a6 6 0 0 1-6 6H12a6 6 0 0 1-6-6V17a6 6 0 0 1 6-6Zm3 7v20h34V18H15Z\"/><path fill=\"currentColor\" fill-opacity=\"0.9\" d=\"M21 23h9v10h-9Zm13 0h9v4h-9Zm0 6h9v4h-9ZM20 51h24l3 4H17Z\"/>";
    }
    if kind == "kui" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.44\" fill-rule=\"evenodd\" d=\"M18 8h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H18A10 10 0 0 1 8 34V18A10 10 0 0 1 18 8Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V19a2 2 0 0 0-2-2H19Z\"/><path fill=\"currentColor\" fill-opacity=\"0.88\" fill-rule=\"evenodd\" d=\"M30 20h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H30a10 10 0 0 1-10-10V30a10 10 0 0 1 10-10Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V31a2 2 0 0 0-2-2H31Z\"/>";
    }
    if kind == "kfik" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.54\" d=\"M9 17 24 9l4.2 6.8L17.5 22v20l10.7 6.2L24 55 9 47Z\"/><path fill=\"currentColor\" fill-opacity=\"0.9\" d=\"M55 17 40 9l-4.2 6.8L46.5 22v20l-10.7 6.2L40 55l15-8Z\"/><path fill=\"currentColor\" d=\"m32 21 10.5 11L32 43 21.5 32Z\"/>";
    }
    if kind == "kwork" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.52\" fill-rule=\"evenodd\" d=\"M16 9h32a6 6 0 0 1 6 6v22H10V15a6 6 0 0 1 6-6Zm4 9h11v4.5H20V18Zm0 8h20v4.5H20V26Z\"/><path fill=\"currentColor\" fill-opacity=\"0.9\" d=\"M10 40h44l5 11.5A3.5 3.5 0 0 1 55.8 56H8.2A3.5 3.5 0 0 1 5 51.5Z\"/>";
    }
    if kind == "klang" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.9\" d=\"M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v40a3 3 0 0 1-3 3h-5a3 3 0 0 1-3-3Z\"/><path fill=\"currentColor\" fill-opacity=\"0.54\" d=\"M23 29.5 40.5 9H52.5L33.5 31.5H23Z\"/><path fill=\"currentColor\" fill-opacity=\"0.88\" d=\"M32.5 29.5 53.5 55H40.5L23 34V29.5Z\"/>";
    }
    if kind == "krun" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.38\" d=\"M9 14h14l16 18-16 18H9l16-18Z\"/><path fill=\"currentColor\" fill-opacity=\"0.68\" d=\"M23 14h14l16 18-16 18H23l16-18Z\"/><path fill=\"currentColor\" fill-opacity=\"0.95\" d=\"m38 20 18 12-18 12 6.5-12Z\"/>";
    }
    if kind == "aios" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.44\" d=\"M32 6 52 17.5 42.5 23 32 17 21.5 23 12 17.5Z\"/><path fill=\"currentColor\" fill-opacity=\"0.7\" d=\"M54 21v22L35 54v-11l9.5-5.5V26.5Z\"/><path fill=\"currentColor\" fill-opacity=\"0.92\" d=\"M10 21 19.5 26.5v11L29 43v11L10 43Z\"/><circle cx=\"32\" cy=\"32\" r=\"6.2\" fill=\"currentColor\"/>";
    }
    if kind == "acp" || kind == "dsh-acp" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.52\" d=\"M10 23c5.5-9.5 16-14 28-11l5-5 9 13-15 3 4.5-4.5c-8.2-1.8-15.4 1.2-19.8 8.5Z\"/><path fill=\"currentColor\" fill-opacity=\"0.9\" d=\"M54 41c-5.5 9.5-16 14-28 11l-5 5-9-13 15-3-4.5 4.5c8.2 1.8 15.4-1.2 19.8-8.5Z\"/><path fill=\"currentColor\" d=\"m32 26.2 5.8 5.8-5.8 5.8-5.8-5.8Z\"/>";
    }
    if kind == "kcl" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.55\" d=\"M25 9 8 32l17 23 6.8-5.4L19.4 32l12.4-17.6Z\"/><path fill=\"currentColor\" fill-opacity=\"0.9\" d=\"m39 9 17 23-17 23-6.8-5.4L44.6 32 32.2 14.4Z\"/><path fill=\"currentColor\" d=\"m32 24.5 6.2 7.5-6.2 7.5-6.2-7.5Z\"/>";
    }
    if kind == "docs" {
        return "<path fill=\"currentColor\" fill-opacity=\"0.4\" d=\"M18 9h28a6 6 0 0 1 6 6v34a6 6 0 0 1-6 6H18a6 6 0 0 1-6-6V15a6 6 0 0 1 6-6Z\"/><path fill=\"currentColor\" fill-opacity=\"0.88\" d=\"M12 15h28a6 6 0 0 1 6 6v30a6 6 0 0 1-6 6H12a6 6 0 0 1-6-6V21a6 6 0 0 1 6-6Z\"/>";
    }
    "<rect x=\"8\" y=\"10\" width=\"48\" height=\"44\" rx=\"11\" fill=\"currentColor\" fill-opacity=\"0.86\"/><path d=\"m21 24 8 8-8 8m12 0h10\" stroke=\"var(--bg, #fff)\" stroke-width=\"4.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>"
}

fn detail_paths(kind: const u8[:]) -> const u8[:] {
    if kind == "kstack" {
        return "<path fill=\"#4F46E5\" d=\"m9 42 23-11.4L55 42 32 53.6Z\"/><path fill=\"#3730A3\" d=\"m32 53.6 23-11.6v4.2L32 57.8Z\"/><path fill=\"#6366F1\" d=\"m9 30.2 23-11.4 23 11.4L32 41.8Z\"/><path fill=\"#4338CA\" d=\"m32 41.8 23-11.6v4.2L32 46Z\"/><path fill=\"#A5B4FC\" d=\"M32 7 55 18.5 32 30 9 18.5Z\"/><path fill=\"#818CF8\" d=\"m32 30 23-11.5v4.2L32 34.2Z\"/><path fill=\"#EEF2FF\" d=\"m32 13.4 9.2 4.6-9.2 4.6-9.2-4.6Z\"/>";
    }
    if kind == "kstudio" {
        return "<rect x=\"7\" y=\"10\" width=\"50\" height=\"36\" rx=\"8\" fill=\"#0F766E\"/><path fill=\"#14B8A6\" d=\"M15 10h34a8 8 0 0 1 8 8v5H7v-5a8 8 0 0 1 8-8Z\"/><rect x=\"13\" y=\"18\" width=\"16\" height=\"20\" rx=\"3.5\" fill=\"#CCFBF1\"/><rect x=\"33\" y=\"18\" width=\"18\" height=\"8.5\" rx=\"2.5\" fill=\"#5EEAD4\"/><rect x=\"33\" y=\"29.5\" width=\"18\" height=\"8.5\" rx=\"2.5\" fill=\"#99F6E4\"/><path fill=\"#115E59\" d=\"M24 46h16l4 7.5a2 2 0 0 1-1.8 2.9H21.8a2 2 0 0 1-1.8-2.9Z\"/>";
    }
    if kind == "kui" {
        return "<path fill=\"#60A5FA\" fill-rule=\"evenodd\" d=\"M18 8h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H18A10 10 0 0 1 8 34V18A10 10 0 0 1 18 8Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V19a2 2 0 0 0-2-2H19Z\"/><path fill=\"#2563EB\" fill-rule=\"evenodd\" d=\"M30 20h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H30a10 10 0 0 1-10-10V30a10 10 0 0 1 10-10Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V31a2 2 0 0 0-2-2H31Z\"/><path fill=\"#1E3A8A\" d=\"M35 20h9v9h-9z\" opacity=\"0.32\"/><path fill=\"#93C5FD\" d=\"M35 16h9v15h-9z\"/><path fill=\"#1D4ED8\" d=\"M20 35h9v9h-9z\"/><path fill=\"#DBEAFE\" d=\"m32 27.2 4.8 4.8-4.8 4.8-4.8-4.8Z\"/>";
    }
    if kind == "kfik" {
        return "<path fill=\"#6EE7B7\" d=\"M9 17 24 9l4.2 6.8L17.5 22v10H9Z\"/><path fill=\"#10B981\" d=\"M9 32h8.5v10l10.7 6.2L24 55 9 47Z\"/><path fill=\"#34D399\" d=\"M55 17 40 9l-4.2 6.8L46.5 22v10H55Z\"/><path fill=\"#047857\" d=\"M55 32h-8.5v10l-10.7 6.2L40 55l15-8Z\"/><path fill=\"#059669\" d=\"m32 21 10.5 11L32 43 21.5 32Z\"/><path fill=\"#A7F3D0\" d=\"m32 21 10.5 11H21.5Z\"/><path fill=\"#ECFDF5\" d=\"m32 26.8 5.2 5.2-5.2 5.2-5.2-5.2Z\"/>";
    }
    if kind == "kwork" {
        return "<path fill=\"#FBBF24\" d=\"M16 9h32a6 6 0 0 1 6 6v23H10V15a6 6 0 0 1 6-6Z\"/><path fill=\"#FDE68A\" d=\"M16 9h32a6 6 0 0 1 6 6v5H10v-5a6 6 0 0 1 6-6Z\"/><path fill=\"#B45309\" d=\"M10 36h44v4H10Z\"/><path fill=\"#D97706\" d=\"M10 39h44l5.2 11.8A3.4 3.4 0 0 1 56 55.6H8a3.4 3.4 0 0 1-3.2-4.8Z\"/><path fill=\"#78350F\" d=\"m19 20 6.5 5-6.5 5v-3.4l3.2-1.6-3.2-1.6Zm9.5 6.8h15v3.4h-15Z\"/><rect x=\"24\" y=\"45.5\" width=\"16\" height=\"4\" rx=\"2\" fill=\"#FEF3C7\"/>";
    }
    if kind == "klang" {
        return "<path fill=\"var(--klang-stem, #18181B)\" d=\"M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v40a3 3 0 0 1-3 3h-5a3 3 0 0 1-3-3Z\"/><path fill=\"var(--klang-cap, #52525B)\" d=\"M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v8H11Z\"/><path fill=\"var(--klang-wing-top, #3F3F46)\" d=\"M23 29.5 40.5 9H52.5L33.5 31.5H23Z\"/><path fill=\"var(--klang-wing-bot, #09090B)\" d=\"M32.5 29.5 53.5 55H40.5L23 34V29.5Z\"/><path fill=\"var(--klang-fold, #000000)\" d=\"m32.5 29.5 6.8 8.2-9.5 1.8L23 34Z\"/><path fill=\"var(--klang-spark, #FFFFFF)\" d=\"m27.5 27.2 4.8 4.8-4.8 4.8-4.8-4.8Z\"/>";
    }
    if kind == "krun" {
        return "<path fill=\"#FDA4AF\" d=\"M8 14h14l16 18-16 18H8l16-18Z\"/><path fill=\"#FB7185\" d=\"M21 14h14.5l16 18-16 18H21l16-18Z\"/><path fill=\"#E11D48\" d=\"m35.5 18 20.5 14-20.5 14 7.5-14Z\"/><path fill=\"#9F1239\" d=\"m43 32 13 0-20.5 14Z\"/>";
    }
    if kind == "aios" {
        return "<path fill=\"#C4B5FD\" d=\"M32 6 52.8 18 43 23.6 32 17.2 21 23.6 11.2 18Z\"/><path fill=\"#8B5CF6\" d=\"M54.5 21.2V45.2L33.8 57.2V45.8L44.7 39.5V26.8Z\"/><path fill=\"#5B21B6\" d=\"M9.5 21.2 19.3 26.8V39.5L30.2 45.8V57.2L9.5 45.2Z\"/><path fill=\"#EDE9FE\" d=\"m32 23.2 7.6 4.4v8.8L32 40.8l-7.6-4.4v-8.8Z\"/><circle cx=\"32\" cy=\"32\" r=\"3.6\" fill=\"#4C1D95\"/>";
    }
    if kind == "acp" || kind == "dsh-acp" {
        return "<path fill=\"#5EEAD4\" d=\"M10 24C15.5 13.5 26.5 9 39 12.2l4.6-4.7L53 21l-15.5 3.2 4.6-4.6c-8.2-1.8-15.6 1.2-20.1 8.6Z\"/><path fill=\"#0D9488\" d=\"M54 40c-5.5 10.5-16.5 15-29 11.8L20.4 56.5 11 43l15.5-3.2-4.6 4.6c8.2 1.8 15.6-1.2 20.1-8.6Z\"/><path fill=\"#14B8A6\" d=\"m32 24.8 7.2 7.2-7.2 7.2-7.2-7.2Z\"/><path fill=\"#CCFBF1\" d=\"m32 28.2 3.8 3.8-3.8 3.8-3.8-3.8Z\"/>";
    }
    if kind == "kcl" {
        return "<path fill=\"#94A3B8\" d=\"M25 9 8 32h11.4L31.8 14.4Z\"/><path fill=\"#475569\" d=\"M8 32l17 23 6.8-5.4L19.4 32Z\"/><path fill=\"#CBD5E1\" d=\"m39 9 17 23H44.6L32.2 14.4Z\"/><path fill=\"#64748B\" d=\"M56 32 39 55l-6.8-5.4L44.6 32Z\"/><path fill=\"#2DD4BF\" d=\"m32 23.5 6.8 8.5-6.8 8.5-6.8-8.5Z\"/><path fill=\"#0F766E\" d=\"m32 23.5 6.8 8.5-6.8 8.5Z\" opacity=\"0.42\"/>";
    }
    if kind == "docs" {
        return "<rect x=\"17\" y=\"8\" width=\"34\" height=\"42\" rx=\"7\" fill=\"#93C5FD\"/><rect x=\"11\" y=\"14\" width=\"35\" height=\"42\" rx=\"7\" fill=\"#2563EB\"/><rect x=\"18\" y=\"24\" width=\"19\" height=\"3.6\" rx=\"1.8\" fill=\"#EFF6FF\"/><rect x=\"18\" y=\"31.5\" width=\"14\" height=\"3.6\" rx=\"1.8\" fill=\"#BFDBFE\"/><rect x=\"18\" y=\"39\" width=\"16.5\" height=\"3.6\" rx=\"1.8\" fill=\"#93C5FD\"/>";
    }
    "<rect x=\"8\" y=\"10\" width=\"48\" height=\"44\" rx=\"11\" fill=\"#1E293B\"/><path fill=\"#334155\" d=\"M19 10h26a11 11 0 0 1 11 11v4H8v-4A11 11 0 0 1 19 10Z\"/><path d=\"m20 26 8.5 7-8.5 7\" stroke=\"#34D399\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/><rect x=\"33\" y=\"37\" width=\"11\" height=\"4.4\" rx=\"2.2\" fill=\"#FBBF24\"/>"
}

fn brand_emblem(kind: const u8[:], size: i64) -> u8[>..] {
    str(
        "<svg class=\"kense-emblem-svg\" width=\"", size, "\" height=\"", size,
        "\" viewBox=\"0 0 64 64\" fill=\"none\" aria-hidden=\"true\">",
        detail_paths(kind), "</svg>"
    )
}

fn brand_mega_logo(kind: const u8[:]) -> u8[>..] {
    str(
        "<span class=\"kense-mega-logo\" data-mega-logo aria-hidden=\"true\"><svg class=\"logo-silhouette\" viewBox=\"0 0 64 64\" fill=\"none\">",
        silhouette_paths(kind),
        "</svg><svg class=\"logo-detail\" viewBox=\"0 0 64 64\" fill=\"none\">",
        detail_paths(kind),
        "</svg></span>"
    )
}
