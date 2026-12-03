
        export function tutorialReady() { queueMicrotask(() => window.klangTutorialReady?.()); }
        export function editorRegion(x, y, w, h, up, down) { window.klangEditorScroll?.(x, y, w, h, up, down); }
        export function loadArt(slug) { window.klangLoadArt?.(slug); }
    