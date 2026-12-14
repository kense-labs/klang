# Announcement bar

Show dismissible announcements and actions.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add announcement-bar`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.announcement_bar;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_announcement_bar::new("announcement-bar");
    kui_announcement_bar::render(state, ui)
}
```

## Interaction

Messages rotate every six seconds and pause while hovered or focused. Close the bar or activate its action.

## API

`reopen` · `(kui_ui::Ui&)`

Provide message IDs, optional action labels and countdown durations. The default tone is `Surface`; use `with_tone(AnnouncementTone::Inverted)` for high contrast. AnnouncementEvent reports actions and dismissal. The host persists dismissal and handles navigation.

Event: `AnnouncementEvent`.

## Motion

Messages crossfade. On narrow containers the message wraps, and dismissal collapses from the measured height of the wrapped bar. Reduced motion applies changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
