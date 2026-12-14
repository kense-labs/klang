# Wallet stack

Fan a handful of payment cards, passes, or memberships. Lift a card to see its balance and three recent transactions.

## Installation

```sh
kui add wallet-stack
```

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.wallet_stack;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_wallet_stack::new("wallet-stack");
    kui_wallet_stack::render(state, ui)
}
```

## API

| Input | Default | Behavior |
| --- | --- | --- |
| `new(Vec<WalletStackCard>, kui_ui::Ui&)` | Required | Cards in source order. Starts closed with the first card in front. |
| `with_id(impl Into<ElementId>)` | Entity-derived ID | Stable root element identity. |
| `with_label(impl const u8[:])` | Wallet / 钱包 | Visible heading and accessible group name. |
| `with_currency(impl const u8[:])` | `USD` | ISO currency code used for balance and activity amounts. |
| `with_locale(impl const u8[:])` | `en-US` | Selects number separators and currency formatting for supported locales. |
| `with_amount_formatter(impl Fn(f64, &str, &str) -> String + 'static)` | Built-in formatter | Host override. Arguments are amount, currency, and locale. |
| `with_style(impl Fn(Div) -> Div + 'static)` | None | Refines the root layout. |
| `front_card()`, `selected_card()` | First card, no selection | Return the visible front card or the currently open card. |
| `set_device_light(Option<[f32; 2]>, kui_ui::Ui&)` | Pointer light | Host can supply orientation axes normalized to −1 to 1. Passing `None` restores pointer tracking. |
| `WalletStackSelected(Option<WalletStackCard>)` | No event on initialization | Emits the opened card, or `None` when it returns to the stack. Closed-stack browsing emits no selection event. |

`WalletStackCard::new` takes ID, issuer, product, display suffix, holder, balance, and balance label. Supply only the display suffix. The component keeps at most its last four ASCII digits. `with_variant` selects `Metal` (default), `Black`, `Glass`, or `Color`. `with_finish` maps `Paper` to `Metal`, `Graphite` to `Black`, and `Clay` or `Photo` to `Color`. `with_tint` sets the color material’s base. `with_expiration`, `with_image`, and `with_transactions` add optional content. `with_network` accepts `Fictional` (default), `Hidden`, `Label(const u8[:])`, or `Svg(const u8[:])` with a registered SVG path.

`WalletTransaction::new` takes ID, merchant, detail, and amount. Negative amounts are expenses. Positive amounts are credits. `with_icon` supplies a KUI glyph and `with_avatar` accepts an image that takes precedence over the glyph.

## Interaction and motion

- Hover to fan and illuminate the front card. Drag down for the next card or up for the previous card. Dragging at either end encounters resistance, and a flick settles at most one card away.
- Click or tap a card to open its activity. Pull the open card down, press Esc, or use All cards to close and return focus to it. Down and Right advance, Up and Left go back, and Home and End jump to the endpoints. Enter and Space toggle the focused card. Only the front card is a tab stop in the card stack.
- Cards keep the ID-1 ratio and scale down from 296px to the available width. Rectangular card corners use the shared surface radius at full scale. Activity lists display the first three entries in source order.
- Card position and opening settle on critically damped springs. Direct manipulation shares the same geometry. Balance count-up and staggered activity fade stop requesting frames when settled. Reduced motion snaps state changes and omits pointer light, tilt, and staged reveals.
