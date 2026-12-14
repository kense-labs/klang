# ChargeSession

A shared KUI view for a simulated battery charging session. The host owns real charger state and network calls.

```sh
kui add charge-session
```

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.charge_session;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_charge_session::new("charge-session");
    kui_charge_session::render(state, ui)
}
```

For copied source, import from `components.charge_session`.

| Option | K type | Default |
| --- | --- | --- |
| `title` | `const u8[:]` | `"Fast charger 4"` |
| `location` | `const u8[:]` | `"Harbor Street hub, 150 kW"`. Empty hides it |
| `capacity` | `f64` | 77 kWh |
| `max_power` | `f64` | 150 kW |
| `start_charge`, `default_limit`, `min_limit`, `taper_at` | `f64` | 34%, 80%, 50%, 50% |
| `rate` | `f64` | 0.42 per kWh |
| `currency`, `locale` | `const u8[:]` | `"USD"`, `"en-US"` |
| `speed` | `f64` | 1. One second represents 40 simulated seconds. Zero freezes energy while packets keep moving |
| `paused` | `bool` | false. Freezes energy and packets |
| `accent` | `Option<Hsla>` | Theme accent |
| `label` | `Option<const u8[:]>` | Title |

`ChargeSessionLimitChanged(f64)` emits once per settled limit change. `ChargeSessionStateChanged` provides the new `Charging`, `Stopped` or `Complete` state and a `ChargeSessionDetail` snapshot with charge, energy, cost and limit. A restarted session returns to the starting charge and keeps the chosen limit. Raising the limit after completion resumes the simulation.

The battery and graph both support pointer and touch scrubbing. Focus the limit slider and use arrows for 1%, Shift plus arrows or Page Up/Down for 10%, and Home/End for the endpoints. Vertical touch gestures preserve page scrolling in the Web preview.

Use `with_style` and `with_id` for root layout and identity. Use `with_visibility` and `set_paused` for host lifecycle, and `with_cost_formatter` for any currency/locale formatting beyond the built-in defaults. The graph and stats sit side by side from 640px. The card uses tighter padding and a full-width action below 420px.
