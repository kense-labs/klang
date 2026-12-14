# TextShimmer

Show a soft highlight sweeping over an active status label.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add text-shimmer`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.text_shimmer;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_text_shimmer::new("text-shimmer");
    kui_text_shimmer::render(state, ui)
}
```

## Interaction

Pause with set_active or set_visible; defaults to a 1.8 second sweep.

## API

`set_active` · `(bool, kui_ui::Ui&)`

Pause with set_active or set_visible; defaults to a 1.8 second sweep.

`with_font_size(f32)` 默认16px，接受正有限数，微光带仍按2.2em计算。

`with_active(bool)` 设置初始活动状态，默认true；false从静态文字开始，不播放停用过渡。

Event: `—`.

## Motion

The highlight passes across the label; reduced motion shows steady text.

Desktop GPU and web use the exact same pure K KUI component.
