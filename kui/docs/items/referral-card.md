# ReferralCard

A KUI referral program with email chips, a conversion funnel and a paid milestone.

```sh
kui add referral-card
```

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.referral_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_referral_card::new("referral-card");
    kui_referral_card::render(state, ui)
}
```

With copied source, import from `components.referral_card`. Use unique stable IDs and newest-first referral snapshots. `Referral::new` takes an ID, email, `ReferralStage` and ISO invitation date. Names and avatar images are optional. Update the list with `set_referrals` as confirmations and paid conversions arrive.

| Option | K type | Default |
| --- | --- | --- |
| `link` | `const u8[:]` | Sample invite URL |
| `reward` | `u32` | 20 whole units |
| `currency` | `const u8[:]` | USD |
| `title`, `description` | `Option<const u8[:]>` | Generated from reward and currency |
| `referrals` | `Option<Vec<Referral>>` | Sample program when unset |
| `milestone` | `ReferralMilestone` | 5 paid referrals, 3 months free, applied to the next invoice |
| `share_message` | `Option<const u8[:]>` | Card title |
| `max_invites` | `usize` | 10 per request |
| `simulate` | `Option<bool>` | Enabled when referrals are unset |
| `on_invite` | `Fn(ReferralInvite, kui_ui::Ui&) -> Task<Result<(), const u8[:]>>` | Simulated delivery |
| `on_share` | `Fn(ReferralShareChannel, const u8[:], kui_ui::Ui&)` | Simulated share |
| `on_copy` | `Fn(const u8[:], kui_ui::Ui&)` | No callback |
| `on_milestone` | `Fn(&ReferralMilestone, &mut App)` | No callback |
| `with_style` | `Fn(Div) -> Div` | No override |

Enter, Tab, comma and space commit the draft. Paste addresses separated by spaces, commas or newlines. In the empty field, Enter sends the chips and Backspace removes the last one. The editor keeps its focus while a request is pending. Errors preserve the draft. Cancelling or dropping a pending card marks the request signal as cancelled. The host may observe that signal and abort its work.

`referral_share_url(channel, link, message)` returns a URL for X, LinkedIn or email. Copy writes the complete URL through the active platform. Host callbacks are responsible for delivery and opening external destinations. The sample program uses local fictitious addresses.
