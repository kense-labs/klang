# kgpui

English | [简体中文](README.zh-CN.md)

**kgpui** is a pure-K GUI framework engineered as a seamless replacement for Rust GPUI, with zero Rust GPUI dependency. It ships a complete application runtime, Flexbox/Grid layout engine, deferred & anchored overlays, contextual keymaps & action dispatch, in-app drag and drop, rich/interactive text, Unicode 17 shaping & editing, multi-window orchestration, accessibility, and opt-in native adapters for macOS (Metal + AppKit), Windows (Direct3D 12 + Win32), and Web (WASI + Chromium).

The core consists of **217 pure-K library modules** organized in a strict 4-layer DDD architecture (`domain` → `application` / `presentation` → opt-in `infrastructure`), mechanically enforced by [verification/layers.k](verification/layers.k) and backed by **84 TLA+ formal models** and **19 Z3 SMT proofs**. See the full [Rust GPUI Parity & Enterprise GA Matrix](docs/GPUI_PARITY_GA.md) and [ARCHITECTURE.md](ARCHITECTURE.md).

## Run the counter

With the K compiler installed, run the following from this checkout.

```sh
k examples/counter.k
```

Click **Increment**, press Space to activate the focused button or press R to reset. The [example](examples/counter.k) shows how to own the host, retain the scene across clean frames, publish button semantics and release textures before closing the device. It uses one graphics context per process.

## Declarative elements

Run `k examples/elements.k` for a [declarative counter](examples/elements.k). Build a window with `host.render_view`, add containers and children with stable positive IDs and attach action IDs with `on_click`. Resolve activations with `element_action` before rebuilding the view. Reserve distinct IDs for shortcuts and element targets because they share the host action queue.

Call `paint_elements` and `describe_elements` after layout or input changes. Both use the same declarations. Labels inherit foreground and size. Supply a separate accessible name when the visible text needs context. The default desktop measurement uses the built-in font at its fixed size. For custom typography, call `measure_elements` on the draft inside `render_elements` with a function returning logical width and height.

### Parent-scoped element IDs

Keep one `Elements`, `Tree` and `State` together per window. Inside a render callback, key children by stable item identity so reordering preserves focus, capture and scroll position.

```k
let panel = draft.keyed(-1, "panel");
let root = draft.child(-1, panel);
let save = draft.keyed(root, "save").on_click(42);
let button = draft.child(root, save);
```

After a successful render, `ui.lookup_id(0, "save")` returns the handle under the first record, or zero if absent. The parent argument is a current record index, with -1 for the root. Two panels can each have a save button. A duplicate sibling key or attaching a keyed element to another parent rejects the frame. Removing a key for one committed frame retires its handle. A rejected frame preserves mounted keys and retires newly issued handles.

Use `draft.keyed(root, "row", item_id)` for a signed item number. [Typed keys](domain/layout/identity.k) also support unsigned integers, raw paths, 16-byte UUIDs, 20-byte opaque IDs, source locations and focus handles. `kgpui::entity_id("documents", entity)` includes the store name, slot and generation. Give each store a distinct name. Use `keyed_path` and `lookup_path` for a nonempty sequence of typed keys. The builder copies key bytes immediately.

Explicit `div(id)` numbers are global within the tree. Prefer positive numbers below 2^52. The allocator uses 2^52 through 2^53 − 1 for exact browser transport and remembers explicit numbers in that range across frames, including rejected builds. Never pass a generated handle back to `div`. See [identity tests](tests/identity.k).

### Keyed component state

Keep a `KeyedState<T>` per view and state type alongside a stable `Store<T>`. Wrap every render, including frames that omit the component. Return the result of `render_elements` or `host.render_view` from the callback.

```k
var toggles = kgpui::KeyedState<bool> { .. };
var store = kgpui::Store<bool> { .. };
var token = kgpui::Entity<bool> { .. };
// Inside the frame loop
let built = toggles.state_frame(store, 6) { items, values =>
    ui.render_elements(tree, state, viewport) { draft =>
        let root = draft.child(-1, kgpui::div(1));
        token = draft.use_keyed_state(items, values, root, "more") { id => false };
        let current = values.read(token);
        guard current else { abort("Missing toggle state"); }
        let expanded: bool = current;
        let menu = draft.child(root, draft.keyed(root, "more").aria_expanded(expanded).on_click(101));
    }
};
```

For a fixed call site use `draft.use_state(items, values, root) { id => false }`. K supplies the caller's file basename and line. The column defaults to zero. Calls on the same line or in identically named files can share a key under the same parent. Use an explicit key for lists or ambiguous locations.

The initializer receives the resolved ID and runs once per continuous lifetime. A name, typed key or path can share an element's identity or exist without adding a layout node. Nest frames for multiple state types. On input, use `store.change(token) { value => value = !value; }` and `store.flush(views)` to collect the owning view IDs that need repainting. Multiple writes coalesce. See the [browser menu](tests/composition_browser.k) and [native switches](tests/keyed_gpu.k).

Successful frames release omitted entities and observers. A failed render discards new bindings and retains previous ones. Writes to existing entities and external initializer effects are immediate, so keep initializers free of side effects. Use the same store and view throughout, leave destruction to the table, and call `toggles.release_state(store)` on unmount. Treat entity handles as local to their store.

### Conditional elements and child groups

Use `when`, `when_some` and `when_none` to transform an element only when the condition matches. An unselected branch never runs. A present option containing zero or false still selects `when_some`. Use `when_else(condition, named_function) { e => ... }` for two branches. K accepts a named function as the first branch and a trailing block as the second. `map` can return another type.

```k
let save = kgpui::div(2).on_click(101).bg(kgpui::white())
    .when(selected) { e => e.bg(kgpui::rgb(0x225588)) };
let ok = draft.children(parent, [save, kgpui::div(3).on_click(102)]);
```

Inside a render draft, the same conditional methods take the parent index before the condition and pass the draft and parent into the block. A selected `when_some` also passes the unwrapped value. `children` accepts a slice of elements, a typed optional element, or a slice of data and a block. Each invocation can append zero or more siblings and their descendants.

```k
let ok = draft.children(parent, [10, 20, 30]) { group, p, index, id =>
    let included = group.when(p, index < visible_count) { body, row =>
        let button = body.child(row, kgpui::div(id).h(32).on_click(id), str("Open ", id));
    };
};
```

Use stable IDs from the data when filtering or reordering. Each group may append to its parent and to nodes created during that invocation. A previous iteration's subtree is closed. An invalid insertion marks the draft failed and stops further iterations. A successful group still needs the normal mount checks, including unique IDs. A failed `render_elements` leaves the previous tree, listeners and input state intact. Arbitrary side effects in user callbacks are outside that rollback.

Run `make browser-composition` with the browser test prerequisites to replay real Chromium clicks and keyboard activation through K and WASI, including a delayed click on a removed control.

### Deferred and anchored overlays

Use `deferred(priority)` or `with_priority(priority)` to lift a popover, tooltip or menu into an overlay pass above the base tree. Deferred subtrees escape ancestor `overflow_hidden` and scroll clips, paint and hit-test in ascending `(priority, declaration)` order, and preserve logical parent links for event bubbling, focus containment and modal scopes.

Use `anchored()` with `anchor_corner`, `anchor_position`, `anchor_offset`, `snap_to_window`, `snap_to_window_with_margin` and `anchor_fit` (`AnchorFit.SwitchAxis`, `AnchorFit.Clamp` or `AnchorFit.None`) to position an out-of-flow overlay without altering its parent's size or scroll range.

```k
let popup = draft.child(trigger,
    kgpui::div(4)
        .deferred(2)
        .anchored()
        .anchor_corner(kgpui::AnchorCorner.TopLeft)
        .anchor_offset(0, 32)
        .snap_to_window_with_margin(8)
        .w(180)
        .h(120)
        .on_mouse_down_out(99));
```

Parent-anchored overlays recompute their position when an enclosing container scrolls. Hidden ancestors suppress deferred descendants completely. Root elements cannot be deferred or anchored, and negative priorities or non-finite anchor parameters reject the frame without mutating the committed tree. Run `k --debug tests/overlay.k`, `k --debug tests/overlay_gpu.k` and `make formal-overlay`.

### GPUI parity primitives (actions, drag-and-drop, groups, globals, rich text, testing)

* **Declarative key contexts & actions**: Attach `draft.key_context(index, "Editor mode=normal")` and `on_action(action, handler)` / `capture_action(action, handler)` to elements. `route_element_actions` syncs `KeyContexts` from the focused ancestor path without resetting multi-stroke chords while contexts stay unchanged, then dispatches matched actions in Capture → Bubble order. Use `dispatch_focus_action` for programmatic dispatch. See [element_actions.k](tests/element_actions.k) and [element_actions_gpu.k](tests/element_actions_gpu.k).
* **In-app drag and drop**: Declare sources with `on_drag(kind, payload, handler)`, targets with `on_drop(kind, handler)` and `on_drag_move(kind, handler)`, and hover highlights with `drag_over(fill, kind)`. Drive `DragSession` with `step_drag` (threshold, `can_drop` predicate, overlay precedence, blur/unmount cancellation) and pass the session to `paint_elements`. See [drag_drop.k](tests/drag_drop.k) and [drag_drop_gpu.k](tests/drag_drop_gpu.k).
* **Named groups, visibility, decorations, grid & canvas**: Chain `group("card")` with `group_hover` / `group_active` / `group_focus` / `group_drag_over`, `invisible()` / `visible()`, `underline()` / `line_through()`, declarative `grid(cols, row_height)` / `col_span` / `row_span`, and `canvas(id, tag)` elements. See [styled_parity.k](tests/styled_parity.k) and [styled_parity_gpu.k](tests/styled_parity_gpu.k).
* **Reactive globals, window appearance & focus blur**: Observe typed `GlobalCell<T>` values per window with coalesced delivery via `observe_global` / `update_global` / `deliver_global`, track `WindowAppearance` (`Light`, `Dark`, `VibrantLight`, `VibrantDark`) via `set_window_appearance`, and clear focus via `focus_handle.blur(state)`. See [globals_appearance.k](tests/globals_appearance.k).
* **Rich & interactive text**: Attach validated UTF-8 highlight spans (`HighlightStyle`: color, background, underline, strikethrough, weight, interactive `tag`) with `draft.styled_text(index, highlights)` and hit-test clickable ranges with `ui.hit_interactive_text(tree, id, point)`. See [styled_text.k](tests/styled_text.k) and [styled_text_gpu.k](tests/styled_text_gpu.k).
* **Deterministic headless testing & GA matrix**: Use `TestDriver` (`open_test_driver`, `advance_ms`, `simulate_click`, `simulate_key`, `simulate_drag`) for zero-flake full-stack UI tests. See [enterprise_e2e.k](tests/enterprise_e2e.k), [enterprise_e2e_gpu.k](tests/enterprise_e2e_gpu.k) and [docs/GPUI_PARITY_GA.md](docs/GPUI_PARITY_GA.md).

## Virtual lists

Run `k examples/virtual_list.k` to explore [one million rows](examples/virtual_list.k). Scroll or click a row to center it. Keep one `ListState` and one `Heights` per list. Initialize the height index with `reset(count, estimate)`. A fixed-height list starts with one compressed run. Use `list.remeasure_items` to replace a half-open range of estimates with measured heights. `list.splice` inserts a run of estimated heights and preserves the leading visible row when possible.

Call `layout_list` with the viewport before building rows. `scroll_to_item` positions a row when needed and `scroll_to_item_strict` also repositions visible rows. Both accept `Top`, `Center`, `Bottom` and `Nearest` strategies and an optional leading margin in target row heights. Requests for unavailable rows wait for layout. Set `flipped` to reverse display order and `alignment` to `Bottom` for short transcripts. `FollowMode.Tail` follows updates until the user scrolls away. Scrolling back to the end resumes following.

Use `virtual_rows` on a dedicated container matching the viewport, with no padding or native scrolling. The builder creates one direct child per row with an application-supplied stable ID and can add nested elements. The adapter sets the row's position and height. Set `list.view.overscan` for extra mounted rows at each edge. Route wheel events through `route_list_scroll` and rebuild after the offset changes. Only mounted rows participate in input. The accessibility snapshot includes rows intersecting the viewport.

## Track scrolling

Create `let history = kgpui::scroll_handle(7)` and declare `kgpui::div(7).track_scroll(history)`. The handle uses the container's stable ID. Its copies share requests through the owning tree. The [desktop test](tests/scroll_gpu.k) shows how to scroll between otherwise clean frames.

* Use `history.scroll_to_bottom(tree)` before rebuilding a chat thread or `history.scroll_to_item(tree, index)` to reveal a zero-based child. Oversized children align to logical start. `scroll_to_top_of_item` always aligns to start within the scroll limits. The next layout or frame consumes the latest request per container. Headless callers can apply pending work to the current layout with `tree.flush_scroll()`. Missing item requests wait until the item appears or `cancel_scroll` clears them.
* Read `offset` as the physical translation of content. A normal vertical list moves toward negative Y. `max_offset` returns positive travel. `set_offset` clamps the translation immediately when mounted. Each container scrolls along its layout axis. Nest a row and column for independent axes.
* `bounds` returns the inner viewport. `bounds_for_item` returns unscrolled child geometry and a success flag. Hidden slots count toward `children_count`. `logical_scroll_top` and `logical_scroll_bottom` return the child index and signed displacement from the corresponding logical edge. An empty list returns index -1.
* Save `history.scroll_anchor(tree)` before inserting or moving rows. Queue `history.restore_scroll(tree, anchor)` before rebuilding to preserve the leading child's position by ID. A missing anchor falls back to the clamped current offset.

Run `k --debug tests/scroll.k` for the layout matrix and `make formal-scroll` for the Z3 reveal-distance checks.

## Measure children before painting

Run `k examples/prepaint.k` to try the [measured tabs](examples/prepaint.k). Attach `on_children_prepainted(listener)` to a container with a positive listener ID. Keep a reusable `kgpui::Prepaint` alongside the tree. After layout and input, call `host.prepaint_view(tree, elements, pass)` before painting. The callback receives the listener ID, parent geometry and a read-only slice of direct children in declaration order. Copy any measurements needed after the callback.

Each entry has a stable `id` and three rectangles in logical window coordinates. `layout` excludes the direct parent's scroll offset. `bounds` includes scrolling and `visible` intersects those bounds with the clip mask. Hidden children keep their slot with `displayed` false and empty rectangles. Offscreen children keep their full bounds.

Return true from the callback when changed geometry needs a follow-up frame. The desktop host combines requests into a single redraw. Headless and multi-window callers use `elements.prepaint_elements(tree, pass)` and inspect `pass.redraw` after success. Use `pass.prepaint_order(parent_id, indices)` to choose a one-pass traversal order. Supply every zero-based child index once, including hidden slots. Invalid or stale orders fail before callback delivery.

## Keyboard focus

### Declarative event listeners

Attach positive listener IDs to elements with `on_mouse_down(button, id)`, `on_mouse_up(button, id)`, `on_mouse_move(id)`, `on_scroll(id)`, `on_hover(id)`, `on_key_down(id)`, `on_key_up(id)`, `on_focus_in(id)`, `on_focus_out(id)` and `on_click_event(id)`. The hover handler receives Enter and Leave. Each setter replaces its own slot. Use `draft.listen(index, kind, id, phase, button)` to append more handlers in registration order. A button of `PointerButton.None` matches all buttons.

Use [`host.begin_element_frame(tree)`](tests/element_input_gpu.k), [`surface.begin_element_frame(app, tree)`](tests/windows.k) or [`batch.route_element_input`](tests/element_input.k) with a callback taking the listener ID and routed event. Return an `EventReply`. Handle structural changes such as closing windows and rebuilding the tree after dispatch. Each child window keeps its own action queue. Native menu commands retain their position between input events, and `surface.edit_frame` uses the focus recorded at each edit. A positive action is appended immediately. Stopping propagation skips remaining handlers. Preventing a default updates the event for subsequent handlers. For clicks, `on_click(action)` still supplies the default action via `elements.element_action(tree, id)`. A decoration that observes pointer events can capture the pointer while the enclosing control retains focus and activation. Use distinct IDs for callback actions and element IDs in consumers sharing the output queue.

Use `relative()`, `absolute()`, `inset()`, `inset_left()`, `top()`, `right()` and `bottom()` to position overlays. `occlude()` makes an otherwise passive element a pointer target. `on_mouse_down_out(id)` and `on_mouse_up_out(button, id)` run before ordinary capture, in registration order within the active scope. They test the physical pointer against clipped bounds even during capture. Use `cursor_pointer()` for a pointing hand and `active(fill)` for pressed feedback.

### Flex layout and the border box

Use `div(1).flex().items_center().gap(8).px(12)` for a horizontal container. Set `flex_col()` for a column. A child with `w(80).h_full().flex_none()` keeps its width while `flex_1()` takes a share of the remaining space using a zero basis. `flex_auto()` grows and shrinks from the preferred size. `flex_initial()` only shrinks. Padding and layout borders are excluded from shrink weights.

Use `w` and `h` with logical pixels or lengths such as `percent(0.5)`. Physical minimum and maximum dimensions take pixel values. The parent direction determines how these map to main and cross axes. A definite zero is distinct from an automatic dimension. The viewport still determines the root rectangle.

Use `size(24)` for a square or `size(percent(0.5))` for half of each parent dimension. Reset a dimension with `w_auto()`, `h_auto()` or `size_auto()`. Use `left`, `right`, `top`, `bottom`, `inset_x` and `inset_y` for physical offsets. Existing `square` and `inset_left` builders still work. Code that accessed the former text fields `Element.size` and `Element.left` directly should use `font_size` and `alignment == TextAlign.Left`. Use `text_size` and `text_left` when building labels.

Use `m`, `mx`, `my`, `ml`, `mr`, `mt` and `mb` for margins. Each accepts signed pixels, a percentage or `Length.Auto`. Percentage margins on all four edges use the containing width. Later setters override only the affected edges. For example, `div(2).size(24).m(4).ml_auto()` consumes available space on the left of a button while retaining four pixels on the other edges. The `_auto()` variants also work on pairs and all edges.

Wrapped lines in `div(id)` stretch by default. A supplied `div(id, style)` retains the explicit style's line distribution. Use `content_start()`, `content_center()`, `content_end()`, `content_between()`, `content_around()`, `content_evenly()` or `content_stretch()` to change it. `content_normal()` restores stretch. Logical `justify_start()` and `justify_end()` follow writing direction even in reverse flow. An individual child can use `self_start()` or `self_end()` for logical alignment, `self_flex_start()` or `self_flex_end()` to follow wrap reversal, and `self_auto()` to inherit again.

Use `p`, `px`, `py`, `pl`, `pr`, `pt` and `pb` for physical padding. `border_1().border_color(rgb(0x171717))` reserves a pixel on every edge. Individual edges can override that width, for example `border_b_2()`. The older `outline` draws inside the bounds without consuming space. `overflow_hidden()` clips descendants to the outer bounds minus painted borders. Transparent borders reserve layout space. Scrolling keeps the existing content viewport.

### Inherited label styles

Chain `text_size(16).line_height(24).font_weight(600).text_color(rgb(0x171717))` on a container. Each field inherits independently. Sizes and line heights use logical pixels. A translucent text color affects only the glyphs. Explicit breaks (LF, CR, CRLF and Unicode line or paragraph separators) produce separate lines, including space for empty lines. The line block is centered vertically.

Pass the same `desktop::Fonts` to `host.render_view(tree, elements, fonts)` and `host.finish_frame(scene, images, 0, fonts)` for matching measurement and drawing. Headless views can call `draft.measure_fonts(faces)`. Include the actual font variants in the face list. Weights 1–1000 prefer siblings with the same family name, width and slant, preserving fallback slots and atlas IDs. Without an explicit weight, face order is unchanged. Unnamed faces retain their slots. The default built-in desktop font is fixed size and weight. Canvas text records may append a weight after the RTL flag.

### Wrapping and alignment

Use `text_left()`, `text_center()` or `text_right()` on a label or ancestor. Explicit physical alignment is independent of bidirectional shaping. In Canvas records the alignment field uses 0 for center, 1 for left and 2 for right.

Use `whitespace_normal()` to wrap at Unicode opportunities, falling back to whole graphemes for overlong words. Use `whitespace_nowrap()` to keep only hard breaks (the legacy default). A `line_clamp(2)` enables wrapping when whitespace is unspecified and marks a hidden suffix with an ellipsis. Use `truncate()` for clipped single-line overflow, or `text_ellipsis()` to enable end truncation without changing whitespace. Accessible names retain the full input.

Desktop `render_view` performs measurement. In headless builds call `measure_fonts` or `measure_elements` on the draft before mounting to supply advances for soft wrapping. The custom measurement callback must accept individual graphemes as well as full lines. A measured leaf keeps its advances through viewport resizing. Shaping occurs again per displayed row, so contextual forms at new boundaries can change the final ink width.

Use `div(1).opacity(0.5)` to fade an element and its descendants. The factor must be finite and in [0, 1]. Nested factors multiply per draw command, including text, custom paint and focus rings. Fully transparent controls retain layout, input and accessibility. Desktop and window clients apply the factor when drawing, so cached textures can be reused. Canvas hosts should strip the optional `opacity <factor> ` prefix before parsing each drawing record and multiply canvas global alpha inside the saved drawing state.

Use `tab_index(n)` to make an element focusable and include it in keyboard traversal. Signed indices sort in ascending order, including negative values. Equal paths retain paint order. Use `tab_stop(false)` after `tab_index` to keep a control available to pointer and programmatic focus while skipping it during Tab traversal. A busy control can retain focus while activation is disabled. A `tab_group()` contributes its index to the path of every nested focus target, including its own handle.

Create a handle with `kgpui::focus_handle(id)` using the same stable ID as the element. Call `host.focus(tree, handle)`, `host.focus_next(tree)` or `host.focus_prev(tree)` to change focus, reveal the target and refresh hover. The [desktop example test](tests/tab_gpu.k) shows a non-stop group, a pointer-only tab skip, keyboard wraparound and accessibility focus. Headless callers can use `handle.focus(tree, state)` and the corresponding tree methods. Handles are scoped to the supplied tree. Check the result when a target may be hidden, disabled or outside the current modal scope.

## View subscriptions

Keep a single `ViewEvents<S,T,E>` for a pair of source and target stores and one event type. Handles are local to these stores and their application. You may use the same store for both sides. Subscribe after attaching the target view and retain the returned token for explicit cancellation.

```k
var channel = kgpui::ViewEvents<i64, bool, i64> { .. };
let token = channel.subscribe_view(app, controls, button, panels, view);
let queued = channel.emit_from(controls, button, 42);
let changes = channel.deliver_views(app, controls, panels) { value, sender, event, id =>
    if id == token && event == 42 { value = !value; }
};
```

Each emission visits the sender's subscriptions in registration order. Delivery processes the batch present at entry. Recursive delivery returns zero and newly queued events wait for the next batch. The callback edits a tentative model copy. If the sender, target, attachment, window or subscription expires during the callback, the copy is discarded. A newer write to the target also wins. These checks cannot undo external side effects in the callback.

Every successful commit queues observers and requests a frame from the target window. Use `app.notify_view(panels, view)` for an explicit notification without a value change. Repeated notifications coalesce until the observer queue and pending frame are consumed. Call `channel.unsubscribe_view(token)` to cancel pending and future deliveries. Each drain also scans and compacts the subscription list, including idle channels when drained with an empty queue.

The [native test](tests/view_events_gpu.k) routes a button click through a typed event and verifies the resulting pixels. The [store tests](tests/view_events.k) cover slot reuse, reentrant updates, migration and cancellation.

## Routed input

Use [`host.begin_event_frame(tree)`](tests/routed_gpu.k) with a callback returning `kgpui::EventReply`. A headless caller can use [`batch.route_input`](tests/routed_input.k) with the same callback. Use `track_pointer()` for a hit target and `track_focus()` for a focusable element. An ancestor can style its subtree using `hover` and `focus_within`.

Filter on `kind`, `phase` and `current`. During capture the callback visits parents first. During bubbling it visits the target first. Both phases include the target. `target` stays fixed during a dispatch. On a primary drag, `hit` identifies the enabled element under the pointer while `target` follows capture. Use `tree.contains_target(panel, event.hit)` from a scope listener to detect outside presses. The new `WindowInput.Auxiliary` variant carries non-primary mouse buttons.

Return `stop` to end propagation and `prevent` to cancel the default action. Set `redraw` when the view changes, or supply a positive `action` for the host queue. A prevented release still clears pointer capture. Clicks from primary releases and keyboard activation can be canceled separately. Hover and focus boundary notifications report committed changes and skip ancestors common to both paths. Apply structural updates after the input batch.

## Next-frame callbacks

Use `app.on_next_frame(owner, callback)` to run an owned K closure once on the next drawable frame. A positive ticket can be cancelled with `app.cancel_frame(ticket)`. A stale owner returns zero. Registration wakes `wait_ms` and `next_wake` independently of repaint. A suspended window keeps its queue until exposure. Closing the window discards it.

```k
let ticket = app.on_next_frame(owner, fn[direction: i64 = -1](ctx: kgpui::FrameContext) -> kgpui::FrameEffect {
    kgpui::FrameEffect { action: 17, value: ctx.focus, focus_step: direction, .. }
});
```

The callback receives the window generation, ticket, time in milliseconds and current focus. K copies up to 64 bytes of captured values. Return a `FrameEffect` to request repaint, move focus (negative for previous, positive for next) or deliver an application action and value. For delayed entity work, capture a typed handle and check its generation at delivery.

Native `windows::Surface` processes the queue after preparing layout and before input. Read `surface.frame_events` after a successful begin. A single `desktop::Host` has its own `host.on_next_frame(callback)`, `host.cancel_frame(ticket)`, `host.needs_frame()` and `host.frame_events`. Each begin replaces the previous events. The host clock measures time since graphics startup. Multiwindow surfaces use the monotonic system clock.

For custom loops call `app.run_frame_callbacks(owner, now_ms) { current, event => ... }` once before `take_frame`. Repaint requests apply automatically. The delivery block can mutate the app, handle actions, apply focus through `tree.apply_frame_focus(state, event.effect)` and request the next callback. Work appended during delivery waits for the next pump. See the [lifecycle tests](tests/frame_callbacks.k) and [GPU example](tests/frame_callbacks_gpu.k).

## Multiple native windows

Build and run the [shared counter](examples/windows.k) from the repository root. Click either button to increment both counters, press R to reset, or close one window to continue in the other.

```sh
mkdir -p target
k build examples/windows.k -o target/two-windows
target/two-windows
```

Import `kgpui.windows` and call `if windows::serve() { return; }` at the start of the compiled program, before creating windows or workers. For font atlases, pass `desktop::Fonts` to `serve` in each process. The K graphics package has a process-wide context. Each surface launches the same executable with a dedicated native window and renderer. The parent owns the application, trees, focus routing, shortcuts and semantic data. This requires permission to spawn local children and bind a temporary loopback listener. Launch data goes to the child on stdin. No external server or separate bridge is needed.

Keep one `windows::Surface` and one tree per window. Pass the tree root ID to `open` and defer `close`. Pair every successful `begin_frame` with `finish_frame`. A clean frame can replay the child's retained scene. If encoding fails, retry with a smaller scene or close the surface. The transport caps packets at 64 MiB, scenes at 131,072 commands and 1,048,576 path points. Upload process-local RGBA assets with `surface.upload_asset` before referencing their keys. [Integration tests](tests/windows.k) cover independent GPU readback, asset updates, stale owners and unexpected child exit.

The adapter is synchronous and targets compiled desktop programs. Each window has its own process overhead and OS application identity. The optional AppKit menu bar belongs to the process that installs it. Tests exercise native windows on macOS.

### Window geometry and displays on macOS

For a single desktop window use `macos::window_geometry()`, `macos::list_displays(displays)` and `macos::request_window(request)` on the main thread. The adapter uses the SDL3 instance owned by the graphics package. For multiple windows, start children with `macos_windows::serve()`. Use `surface.list_displays(app, displays)` and `surface.request_window(app, request)`. The portable child declines these operations.

- Read `surface.geometry`, `surface.geometry_changed` and `surface.display_changed` after a successful `begin_frame`. Test `geometry.valid_geometry()` before using the result. The first valid snapshot counts as a change.
- `geometry.bounds` reports the content origin and size in desktop coordinates. Displays left of or above the primary display may have negative coordinates. `geometry.pixels` reports the drawable size in pixels. Use `surface.viewport` for rendering.
- Pass a growable array of `kgpui::DisplayInfo` to list displays. Each entry has an ID, primary flag, bounds, usable bounds and content scale. Match IDs within the same window process. Refresh the list after display changes.
- Construct `kgpui::WindowRequest { kgpui::WindowOp.Resize, 800, 600 }` or use `Move` with a signed desktop position. For `Minimize`, `Maximize`, `Restore`, `EnterFullscreen`, `ExitFullscreen` and `Raise`, use zero for both arguments. Resize dimensions range from 1 through 16,384. A successful request means the backend accepted it. Continue pumping frames to observe the result.

The [desktop test](tests/geometry_macos.k) checks two hidden windows. Run `target/geometry_macos-mac --live` after `make macos-desktop` to exercise mode changes on a logged-in desktop. This briefly enters fullscreen.

### Visibility and deferred drawing

With `macos_windows::serve()`, on-screen children sample AppKit minimization and occlusion on input polls. Read `surface.visibility` after `begin_frame`. A partially visible window keeps drawing. A fully covered or minimized window releases pointer capture, stops replaying cached frames and retains pending repaint requests. Explicitly hidden and headless windows remain available for offscreen rendering.

Keep pumping frames for all open surfaces. Use `app.take_frame(surface.owner)` to decide when to rebuild a scene and pass its return value as the fourth argument to `surface.finish_frame`. A suspended window can finish without a first scene. If you send a new scene while suspended, the child retains it for later presentation. The first frame after exposure requests a redraw.

For a single on-screen `desktop::Host`, call `host.set_visibility(macos::window_visibility())` on the main thread before beginning each frame. The [AppKit test](tests/visibility_macos.k) briefly orders a small test window on and off screen. The [child test](tests/visibility_windows.k) uses controlled visibility changes and checks GPU pixels before and after recovery.

## Browser accessibility

Import `kgpui.browser` and keep one `browser::Accessibility { window: 7, .. }` per window with a stable positive ID. Build one rooted `kgpui::Semantics` tree per frame using `begin_semantics`. Call `host.publish(tree, html)` with a growable byte buffer. A successful publication replaces the fragment and clears earlier input. A rejected snapshot leaves the buffer and queue intact. The adapter accepts up to 16,384 nodes, 128 levels and 16 MiB of semantic text.

Mount the UTF-8 fragment in a positioned container aligned with the canvas. Restore focus on the element marked `data-focused` and selection from `data-anchor` and `data-cursor` in UTF-16 units. The embedding page handles DOM events, keyboard behavior for custom roles, and transport. The scene renderer does not install listeners or mount HTML automatically.

Pass each event to `host.receive(tree, line)` without a newline. Prefix the operation with the original target's `data-window`, `data-epoch` and `data-node` strings, separated by single spaces. Keep IDs as strings to preserve 64-bit precision.

```text
7 1 5 press
7 1 3 number 1.75
7 1 6 value ePCfmIB5
7 1 6 select 3 1
```

Other operations include `focus`, `increment` and `decrement`. Encode the complete UTF-8 value in Base64 or use `-` for empty text. Selection arguments are anchor then cursor. Call `host.drain(tree, state, actions)`, then consume staged changes through `host.edit_field` and `host.adjust_number` before the next drain or publication. Each batch holds up to 4,096 requests and 1 MiB of decoded input.

Run `make browser-accessibility` with the WASI SDK, Node, Playwright and Chromium available. The test driver reads the Chromium accessibility tree and replays captured interactions in native K and WASI.

## Use the library

```k
import kgpui from "github.com/kense-labs/kgpui@main";

fn main() {
    var tree = kgpui::Tree { .. };
    let root = tree.add(-1, 1, kgpui::Style { .. });
    let button = tree.add(root, 2, kgpui::Style { basis: 48, .. });
    tree.interact(button, true, true);
    tree.layout(kgpui::Rect { 0, 0, 320, 144 });
    var state = kgpui::State { .. };
    let click = kgpui::Input { x: 30, y: 24, down: true, up: true, .. };
    assert(kgpui::dispatch(state, tree.targets, click) == 2);
}
```

Use a commit SHA in place of `main` for reproducible builds. A sibling checkout can be imported with `import kgpui from "../kgpui";`. Import `kgpui.desktop`, `kgpui.background` or `kgpui.browser` explicitly for desktop presentation, worker queues or the scene command stream.

## Architecture

The [architecture guide](ARCHITECTURE.md) describes domain invariants, application use cases, presentation and infrastructure adapters. Run `make boundaries` to check imports and compile consumers against isolated parts of the library.

## Capabilities and limits

- [Runtime](domain/state/store.k), [windows](application/app.k) and [jobs](application/executor.k) use generation-checked handles, subscriptions, timers and cancellable work. The [worker pool](infrastructure/background.k) delivers typed results to live views.
- [Layout](domain/layout/tree.k) includes flex, grid, absolute positioning, container queries and scroll clipping. [Lists](domain/layout/list.k) support variable row heights. The tests cover selected layout behavior. Intrinsic sizing cycles still need broader validation.
- [Editing](domain/editing/editor.k) tracks grapheme boundaries and UTF-16 offsets. [Bidirectional ordering](domain/editing/reorder.k) and [line breaking](domain/editing/linebreak.k) use Unicode 17 data. The width-based text path cannot reproduce every contextual glyph or font fallback. Host shaping can supply visual edges.
- [TrueType](domain/graphics/truetype.k) reads borrowed sfnt bytes with Unicode cmap 4 or 12, horizontal advances and simple or compound glyf outlines. Keep the bytes alive and immutable. Call `scene.rasterize_label(index, face, key, version, scale)` before presentation for single-line labels. Reserve a unique positive image key per label and change version when inputs change. Uncovered graphemes, unsupported joining scripts and an ellipsis that cannot fit leave the command intact for host rendering. The tiny test fonts contain original geometric shapes.
- [Compact outlines](domain/graphics/cff.k) use the same `truetype` and `glyph_path` APIs for OTTO files and collection slots. [Type 2 paths](domain/graphics/charstring.k) support lines, cubic curves, flex, local and global calls and CID font dictionaries. [CFF2](https://learn.microsoft.com/en-us/typography/opentype/spec/cff2) opens at its default instance. Hints are consumed without grid fitting. The renderer assumes standard design-unit matrices. Custom matrices, legacy seac composites and arithmetic operators remain unsupported. The [geometric tests](tests/cff.k) compare outlines from two small original fonts.
- [Variable fonts](domain/graphics/variation.k) expose `face.axis_count()` and `face.axis_info(index)`. Create a TrueType or CFF2 instance with `let bold, ok = face.font_instance([kgpui::AxisSetting { "wght", 700 }]);`. Each call starts from the original defaults. Values are clamped, and duplicate or unknown tags fail. The [tests](tests/variation.k) exercise avar v1, CFF2 blend, HVAR advances and MVAR ascent and descent. Increment the desktop font revision when replacing an instance. Up to 16 axes are supported. The [TrueType implementation](domain/graphics/gvar.k) interpolates sparse and dense tuples, applies composite translations and derives advances from phantom points when HVAR is absent. The [geometric fixture](tests/gvar.k) covers positive, negative and intermediate regions. [Coupled axes](tests/mapped.k) support avar v2 using one snapshot for all axes. [Variable layout](domain/graphics/layout_variation.k) handles format 1 axis conditions, required variation alternates, horizontal positioning and variable anchors. Horizontal [AAT tracking](domain/graphics/tracking.k) uses track zero and defaults to 12 points. Set `face.point_size` to the intended typographic size or zero to disable tracking. Pixel size still controls rasterization.
- [Font collections](domain/graphics/collection.k) support TTC 1.0 and 2.0. Iterate zero-based slots with `font_count(bytes)` and `truetype(bytes, index)`. The default index is zero. Skip failed slots, including bitmap-only faces. Table slices borrow the entire file. The [collection example](tests/collection.k) uses local geometric fonts with shared tables.
- [Family matching](domain/typography/family.k) returns an index into the supplied faces or −1. For example, `match_font(faces, "Avenir Next", 700, true)` prefers bold italic. Width class (1–9, default 5) takes priority over slant and [CSS weight preference](https://www.w3.org/TR/css-fonts-4/#font-matching-algorithm). The first equal match wins. Compare family names with ASCII case folding and exact non-ASCII bytes. `face.font_name(out, 16, 0x804)` requests a Chinese family name in UTF-8. The default language is US English. Name IDs 16 and 17 fall back to 1 and 2. Unicode, Windows Unicode and Mac Roman names are supported. Keep the selected faces in fallback order and increment the desktop font revision when replacing them.
- [Latin shaping](domain/graphics/opentype.k) exposes `face.shape_latin(text, run)` with font-unit advances, placements and UTF-8 byte ranges. Labels use the same run for measurement and drawing. The selected script’s default language system (or DFLT) supplies single, ligature and contextual substitutions and GPOS pair kerning by glyph or class. [Anchor positioning](domain/graphics/marks.k) supports mark-to-base, mark-to-ligature and mark-to-mark attachment with GDEF classes and mark filtering sets. This bounded subset skips unsupported lookups. Indic reordering, cursive positioning, user feature overrides, legacy kern tables, hinting, variable axes and CFF remain open.
- [Devanagari shaping](domain/graphics/devanagari.k) supports modern OpenType `dev2` fonts. Labels select a covering face with a modern script table when available. Use `face.shape_script(text, run, "dev2")` for a single run. The [geometric fixture](tests/devanagari.fea) exercises conjuncts, half forms, reph, pre-base vowels, anchors and spacing. Legacy `deva` lookup order, broken-syllable repair and language-specific forms remain open.
- [Arabic shaping](domain/graphics/arabic.k) resolves Unicode 17 joining before selecting faces. Labels support positional forms, transparent marks, ZWJ and ZWNJ, required ligatures, contextual substitutions and component anchors. Use `face.shape_script(text, run, "arab")` for font-unit metrics in logical order. Use `layout_label` for visual placement and fallback. The [tests](tests/arabic.k) use geometric outlines. Fonts need OpenType features for the requested joining forms. Arabic uses its own mark ordering and composition rules. Other joining scripts remain open.
- [Cursive positioning](domain/graphics/cursive.k) aligns OpenType entry and exit anchors across filtered marks. The baseline can start at either end of the chain. Single and pair positioning also work inside contextual and chained contextual rules. The [fixture](tests/cursive.fea) exercises both writing directions and extension lookups.
- [Unicode 17 normalization](domain/shared/normalization.k) provides NFC, NFD, NFKC and NFKD. Call `kgpui::normalize_utf8(text, output, kgpui::Normalization.NFD)` with a growable byte buffer. NFC is the default. Invalid UTF-8 leaves the output untouched. Use `normalized_scalars` for source byte spans. The editor preserves original input. Compatibility folding requires an explicit request. The [conformance test](tests/normalization.k) checks all five columns of [NormalizationTest.txt](https://www.unicode.org/Public/17.0.0/ucd/NormalizationTest.txt) and the remaining single scalars.
- [Font fallback](domain/typography/label.k) accepts an ordered slice of up to 64 faces. Call `layout.layout_label(faces, text, size, limit)` on a `LabelLayout` to measure a horizontal label of up to 4096 UTF-8 bytes. A negative limit disables ellipsis. `layout.label_hit(x)` returns a source byte boundary. Ligature carets are evenly spaced. `scene.rasterize_label_fonts(index, faces, key, version, scale)` draws the same layout using the label command’s alignment, size and ellipsis flag. Each drawable grapheme needs one face covering its glyphs. [Canonical mapping](domain/graphics/composition.k) selects decomposed or composed glyphs per grapheme in non-Arabic runs while preserving original byte ranges. Ellipsis searches whole grapheme prefixes and can retain fewer characters when a longer prefix shapes narrower.
- [Bidirectional labels](domain/typography/visual_label.k) resolve visual order, mirror paired characters and shape Hebrew with the OpenType `hebr` script. Pass `Direction.Auto` (default), `Direction.Ltr` or `Direction.Rtl` as the fifth argument of `layout_label`. Scene labels use the command’s RTL flag for the paragraph direction. Numbers and embedded Latin runs retain their own direction. RTL ellipsis appears at the left edge. Directional controls participate in ordering without requiring glyphs.
- Caret stops follow visual order and retain original UTF-8 byte offsets. At a direction change, `layout.label_hit(x, true)` and `layout.label_caret(offset, true)` prefer the left side of an ambiguity. Omit the boolean to prefer the right. A missing caret returns -1. The [layout tests](tests/visual_label.k) and [GPU test](tests/visual_label_gpu.k) use original geometric outlines.
- [Scenes](presentation/scene.k) include shapes, paths, textures and text. [SVG](domain/graphics/svg_draw.k) supports basic geometry, transforms, fills, strokes, linear gradients and local clipping. Clip silhouettes are unioned at 16 samples per pixel, then intersected with enclosing clips. External references, general CSS, filters, text in SVG and recursive use chains are unsupported.
- [Semantics](domain/accessibility/semantics.k) builds an owned tree with hit testing, focus and revision-checked text actions. The optional macOS adapter exposes this tree to AppKit. The browser module serializes commands and requires a host to display them.

This is an initial independent implementation. Full Rust GPUI behavior, system menus, cross-platform accessibility, Finder interoperability testing and cross-platform rendering parity remain open. Existing Rust clients require migration to the K API.

## Color and opacity

Use `rgb(0x171717)`, `rgba(0x17171780)` or `hsla(h, s, l, a)` for [colors](domain/graphics/color.k). The HSLA constructor takes normalized channels with hue in turns. `to_hsla()` and `to_rgb()` convert between HSLA and byte RGB with floating alpha. `color_channels()` exposes unquantized channels for interpolation. HSLA interpolation takes the shorter hue arc. `opacity` multiplies alpha and `with_alpha` replaces it. A partial `blend` tints the base color while retaining its alpha. Use the scene compositor to layer translucent objects.

`parse_rgba` accepts three, four, six and eight hex digits after a hash. `write_hex` appends lowercase RGBA with rounded alpha. `packed` truncates alpha to match GPUI integer conversion. SVG fills, strokes and gradient stops accept these hex forms and lowercase RGB or HSL functions with optional alpha. See the [color tests](tests/color.k). Run `make formal-color` to prove the real-valued channel bounds and lightness equation. The regular test suite [checks every RGB8 triplet](tests/color_roundtrip.k) with the compiled implementation.

## Timeline animation

Pass a nonempty slice of [Animation](domain/interaction/animation.k) values to `app.play_animation(owner, player, chain, now_ms, action)`. Keep one [AnimationPlayer](application/animation_player.k) per animated element. Use the returned `index` to select the segment, `phase` for normalized time and `value` for the eased value. A negative index indicates invalid input. To supply a custom curve, use `play_animation_with` and return a finite value from the callback receiving the index, phase and built-in value. Overshoot is allowed.

Use the same monotonic millisecond clock throughout an app. Set `app.animation_epoch_ms` once to choose a shared origin (default zero). A segment runs once by default. `Playback.Repeat` loops from its own start and `Playback.Synced` aligns all windows to the shared origin. Repeating segments never hand off. A completed one-shot renders its endpoint before advancing to the next segment. A zero duration displays a static endpoint immediately. With reduced motion, playback displays the last segment at its end for one-shots or its start for loops.

Positive `steps` quantize time before easing and override `max_fps`. The player wakes at the first observable millisecond of the next step. Continuous segments use a 16 ms frame interval by default or round a positive finite frame cap up to a whole millisecond per frame. Use `app.stop_animation(player)` when removing an element or restarting a sequence. See [window scheduling](tests/animation_player.k) and [GPU playback](tests/animation_gpu.k). Run `make formal-animation` with Z3 to check the arithmetic.

## Spring animation

Use [Spring](domain/interaction/motion.k) with stiffness, damping and mass. Time in the motion API is in seconds. Use `advance` for a fixed target or `track` for a target moving at constant velocity. To update several motions with identical parameters and elapsed time, reuse `config.propagator(dt)` and call `step.apply_spring(state, target)` for each motion. Check the returned boolean before using the updated state.

For window playback, keep one [SpringPlayer](application/spring_player.k) per animated value. Initialize a request with `config.animate_spring(initial)`. Call `app.play_spring(owner, player, request, target, now_ms, action)` during rendering. Read `player.animation.state.position` and `velocity`. The clock here is in milliseconds. Set `request.playback` to pause, stop, complete or cancel. Pausing preserves velocity. Stopping discards velocity. Completion follows the latest target and cancellation restores the initial value. Call `app.stop_spring(player)` on removal. See [timer tests](tests/spring_player.k) and [GPU playback](tests/spring_gpu.k).

The settling estimate uses a conservative energy bound for a fixed target. A negative duration indicates no finite estimate. The normalized `sampled_easing` curve permits overshoot and falls back to linear interpolation without a finite duration. Run `make formal-spring` to check the continuous model with Z3. Floating-point integration is tested separately.

## Static and animated images

Use one [ImageCache](application/image_cache.k) per app. Call `cache.fetch_image(name, options)` to prefetch or `app.use_image(cache, owner, name, options)` to request a frame when a pending load settles. A zero ticket serial means the cache refused the request. Start work only when `request.start` is true. The key includes the exact name, source kind, version, requested ICO size and SVG dimensions and color. Change the version when the source changes. Successful and failed loads remain until `app.remove_image(cache, ticket)` or `app.clear_images(cache)`. Defaults allow 4,096 entries and 256 MiB of names, frame records and RGBA payloads. Allocation overhead and in-flight work are separate.

For synchronous loads, `app.complete_image(cache, ticket, bytes)` returns whether it accepted the completion. Inspect `cache.image_state(ticket)` and `cache.image_error(ticket)` for the outcome. See [cached playback](tests/image_cache_gpu.k) for borrowing frame and pixel slices during `with_image`. Keep cache mutations outside the callback.

For [background loads](tests/image_worker.k), import `kgpui.background`, start one `background::ImageLoader` per cache and call `loader.submit_image(cache, ticket, data)`. File loads use the key as a local path. Supply encoded bytes for embedded, memory and URI sources. The host controls HTTP requests. Retry a full queue on a later tick or call `app.fail_image`. Pump `loader.drain_images(app, cache, budget)` while work is outstanding, then call `loader.stop_images(app, cache)` before shutdown. The defaults are two threads and four outstanding requests. Limits are 16 outstanding requests, 64 MiB of input and 128 MiB of output pixels per job. Removal invalidates late responses. A running decoder can finish before its thread exits.

Call `image.decode_image(bytes)` on a `RenderImage` to detect Netpbm, TIFF, BMP, ICO, WebP, GIF, JPEG, PNG or [animated PNG](https://www.w3.org/TR/png-3/#animation-information). For raw straight RGBA8 use `image.set_rgba(width, height, pixels)`. Both preserve the existing image on failure.

The [Netpbm decoder](domain/graphics/pnm.k) reads the first PBM, PGM, PPM or PAM image (P1 through P7). It accepts plain and raw samples, packed PBM scanlines, 16-bit big-endian samples and grayscale or RGB tuples with optional alpha. Input is limited to 64 MiB and each dimension to 4,096 pixels. Run `make formal-pnm` with Z3 to check packed row indexing and sample conversion bounds.

The [TIFF decoder](domain/graphics/tiff.k) displays the first classic TIFF image. It handles strips and tiles, contiguous and separate samples, horizontal prediction, both byte orders, unsigned grayscale, palette, RGB, CMYK, associated and straight alpha, and 32-bit floating point samples. Compression options include uncompressed data, PackBits, LZW, zlib Deflate and 8-bit JPEG with optional shared tables. Limits are 4096 pixels per axis, 64 MiB of input, 65,536 strips or tiles and a 256 MiB combined block processing budget. BigTIFF, fax compression, floating point prediction and non-JPEG YCbCr are unsupported.

For [Windows icons](domain/graphics/ico.k), the default selects the greatest bit depth, then the greatest area. Use `image.decode_render_ico(bytes, target)` to prefer an exact square size, then the nearest entry large enough to downsample. If none fits, the closest smaller entry wins. The decoder supports embedded PNGs and bitmap entries with AND masks.

The [bitmap decoder](domain/graphics/bitmap.k) accepts core and Windows DIB headers, 1/2/4/8-bit palettes, 16/24/32-bit color, contiguous channel masks and BMP RLE4/RLE8. Limits are 64 MiB per file and 4096 pixels per axis. Embedded JPEG or PNG compression in BMP and OS/2 version 2 headers are unsupported.

The [WebP decoder](domain/graphics/webp.k) supports VP8 key frames, VP8L, raw or compressed alpha, and mixed animated frames. It uses a transparent canvas and clears disposed patches to transparent, consistent with GPUI playback. Durations of zero use 1 ms. Input limits are 64 MiB, 4096 pixels per axis, 4096 frames and 128 MiB of combined RGBA canvases. Lossless entropy maps support up to 4096 groups per image. ICC profiles and alpha preprocessing hints are ignored.

The [GIF decoder](domain/graphics/gif.k) reads GIF87a and GIF89a images with global or local palettes, interlacing, transparency, partial frames and disposal. The canvas starts transparent and background disposal clears to transparent. Missing or zero delays use 10 ms. Without a loop extension the sequence plays once. A positive Netscape repeat count adds that many plays after the first, and zero repeats forever. Text extensions are skipped. Input is limited to 64 MiB, 4096 pixels per axis, 4096 frames and 128 MiB of combined RGBA canvases.

The K JPEG decoder accepts 8-bit Huffman sequential and progressive DCT streams. It supports grayscale, YCbCr, RGB, CMYK and Adobe YCCK. It ignores ICC profiles. Limits include 64 MiB of input, 4096 pixels per axis, 40 Mi samples across padded planes and 256 scans. Use `kgpui::decode_jpeg(pixels, bytes)` for width, height and success without constructing a render image. Arithmetic, lossless and higher precision JPEG are unsupported.

For TIFF, static WebP, JPEG and PNG, `RenderImage` applies all eight EXIF orientations before computing frame dimensions and the texture revision. Invalid direction tags default to the stored orientation. The raw `decode_jpeg` and `decode_png` functions always return the stored pixel order. Animated PNG uses the original canvas coordinates.

For PNG alone use `image.decode_render_png(bytes)`. A separate default PNG image stays out of playback. Use the existing `decode_png` to read that default image alone. The decoder accepts up to 4,096 frames with at most 128 MiB of combined RGBA canvases. A zero delay numerator uses a 1 ms minimum.

Call `scene.paint_image(mask, box, image, key, style, frame, scale)` with a positive image key and an [ImageStyle](domain/graphics/render_image.k). The default is centered containment, full opacity and square corners. Choose `Fit.Cover`, `Fill`, `ScaleDown`, centered `Native` or top-left `None` as needed. Grayscale, independent corner radii and fractional scales up to 8 are supported. The [presentation layer](presentation/image.k) uses bilinear filtering and the same clipped raster limits as styled rectangles. Use a distinct key per different draw within a scene.

For a window, keep one `ImagePlayer` per view. Call `app.play_image(owner, player, image, now_ms, action, reduced)` at paint time, then pass the returned frame index to `paint_image`. The player uses the application timer queue, a positive action and monotonic milliseconds. Stop it with `app.stop_image(player)` when removing the view. For other hosts, `image.sample_image(elapsed_us)` returns an index and microseconds until the next frame. A negative wait means no timer is needed. See the [window test](tests/image_gpu.k).

## Styled rectangles

Use `scene.paint_quad(mask, quad, key, scale, opacity)` to draw a [PaintQuad](domain/graphics/quad.k) between the outer and inset shadow passes. Supply logical bounds, clockwise corner radii starting at the top left, a background, border widths in top/right/bottom/left order, a straight-alpha border color and a solid or dashed border style. Both scale and opacity default to 1. A nonzero stroke covers at least one device pixel.

Choose [solid_background, linear_gradient, pattern_slash or checkerboard](domain/graphics/quad_fill.k). Gradient angles run clockwise from the top. Stops accept fractional positions and an optional Oklab interpolation flag. Slash widths and gaps must each be below 257 device pixels. A blank background is transparent. Use `rgba(ink, alpha)` for a color with explicit opacity.

Use a separate positive image key for each distinct raster in a frame. Opaque square-corner fills without borders use a direct fill command. Other quads accept clipped areas up to 4,194,304 pixels with sides up to 8,192. The [GPU test](tests/quad_gpu.k) compares a single draw with two clipped draws and checks texture reuse across moves.

## Layered box shadows

Use `div(7).rounded_full().shadow_sm()` for a raised pill. Use `rounded_t`, `rounded_b`, `rounded_l`, `rounded_r` or the individual corner setters such as `rounded_tl` to override only selected corners. Each radius is capped at half the shorter side after layout.

The [element helpers](presentation/decoration.k) support `shadow_xs`, `shadow_sm`, `shadow_md`, `shadow_lg`, `shadow_xl`, `shadow_2xl` and `shadow_none`. Use `element.shadow(outer, inner)` for two custom layers or `element.shadow(layer)` for one. For longer stacks, call `draft.set_shadows(index, layers)` after adding the child. It copies and replaces the stack for this render. Invalid layers reject the draft.

Drop shadows paint before the fill, inset shadows before content, and borders after descendants. An ancestor clip can cut through a shadow even when the element itself is outside the viewport. Decorations inherit element opacity and do not extend hit targets. The painter allocates texture keys down from the largest exact integer, skipping element IDs and images already in the scene. Use low, distinct keys for additional images in custom painters. See the [pixel tests](tests/decoration_gpu.k).

Call `scene.paint_drop_shadows(mask, box, corners, layers, first_key, scale, opacity)` before drawing the background. Call `scene.paint_inset_shadows` with the same arguments afterwards. Both calls return a success flag. Use `uniform_corners(8)` or clockwise `CornerRadii` starting at the top left. Each `BoxShadow` sets an offset, blur radius (Gaussian sigma), signed spread radius, RGB ink, opacity and inset flag in logical coordinates. Positive spread expands an outer silhouette and contracts an inset hole. The legacy `scene.shadow` keeps its three box filters.

Reserve consecutive positive image keys starting at `first_key`, one per input layer including skipped entries. The [renderer](presentation/box_shadow.k) derives revisions from the visible geometry and paint. Scale defaults to 1 and accepts values up to 8. Each clipped layer can cover up to 4,194,304 device pixels with sides up to 8,192. A pass can add up to 16,777,216 pixels. Invalid layers or conflicting keys reject their pass before drawing. Quads, images and shadows share up to 16 MiB of cached pixels across scene resets. Call `scene.clear_raster_cache()` or the existing `scene.clear_shadow_cache()` to discard those entries.

## Accessible elements and keyboard focus

Use `div(7).role(Role.ListBox).track_focus().aria_expanded(true)` for a focusable list. Mark the current option with `role(Role.ListBoxOption).aria_selected(true).aria_active_descendant()`. The first enabled, non-busy claim under the keyboard owner wins in snapshot order. `snapshot.reported_focus()` gives the ID announced to assistive technology. Keyboard events still target the owner. Use `focus_visible(ink, width)` for a keyboard-only border. It paints inside the box without changing layout, pointer targets or tab order.

The [element API](presentation/accessibility.k) supports boolean and mixed toggles, levels, positions, set sizes and double-precision ranges. Set text on the draft with `draft.aria_label(index, text)`, `aria_description`, `aria_value` and `aria_keyshortcuts`. An explicit empty label suppresses the visible-text fallback. Invalid UTF-8, inconsistent ranges and nonpositive steps reject the draft. See [the list and slider example](tests/aria.k).

The element field formerly called `role` is now `semantic_role` so K can resolve the `role(...)` method. The existing `accessible(...)` builder remains available. Rebuild parent and child windows together for version 8 of the window protocol. All properties travel with each snapshot. AppKit combines descriptions and shortcuts in accessibility help and uses zero-based indices and disclosure levels. Set size remains snapshot metadata.

### Adjustable controls

For sliders, spin buttons and splitters, supply `aria_numeric_value` and optional minimum, maximum and step properties. VoiceOver increment and decrement requests use the declared step, defaulting to one. An explicit numeric value keeps its double precision. Requests run in arrival order and each result is clamped to the bounds. A meter, progress indicator, disabled or busy control, or a range with equal bounds remains read-only.

After draining accessibility requests, call `let next, changed = bridge.adjust_number(snapshot, id, current);` for each adjustable control. If the application value no longer matches the snapshot, queued requests for that control are discarded. When `changed` is true, store `next`, repaint, and publish the updated snapshot before the next batch. For a [child window](tests/window_accessibility.k), use `surface.adjust_accessible_number(app, snapshot, id, current)` during its active frame.

## Native accessibility on macOS

Import `kgpui.macos` with K v0.4.1 on Apple Silicon. Use one `macos::AccessibilityHost` per process on the main thread. In a desktop window, build a `kgpui::Semantics` snapshot with `begin_semantics(focus_id)`, `add_semantic` and `describe_field`. Call `bridge.install(snapshot, host.viewport)` after layout. The bridge uses the single SDL3 window. An optional third argument supplies an AppKit content view directly. The bridge takes over its accessibility children while installed.

After `host.begin_frame`, call `bridge.drain(snapshot, host.state, host.actions)` before changing the snapshot. This applies focus and press requests and stages text and numeric changes. Call `bridge.edit_field(snapshot, id, editor)` for each published editor before the next drain. Rebuild and install a fresh snapshot after changes to layout, focus, enabled state or text. Replacing the tree discards outstanding requests. Close the bridge before closing the desktop window. It restores the previous children if it still owns the subtree.

The [native tests](tests/accessibility_macos.k) exercise AppKit selectors, UTF-16 selection, undo and stale requests. The [desktop test](tests/accessibility_gpu.k) discovers a button from the native window, checks screen coordinates, invokes its press action and reads back the changed pixels. These tests invoke the AppKit API directly. VoiceOver interaction still needs separate testing.

### Accessibility in multiple windows

Use `kgpui.macos_windows` and enter `macos_windows::serve()` before opening the windows. Keep a separate semantic snapshot for each surface.

1. Call `surface.publish_accessibility(app, snapshot)` after layout. Use `begin_semantics` for every new snapshot. Publish up to 16,384 nodes, 128 levels and 16 MiB of UTF-8 labels and values.
2. After `surface.begin_frame`, call `surface.drain_accessibility(app, snapshot)` before republishing. The child returns requests in the frame report. The parent appends accepted presses to `surface.actions` and applies focus to the window input state.
3. Call `surface.edit_accessible_field(app, snapshot, id, editor)` for each editor in that frame. A replacement and its selection form one undo entry. Only the active, focused window can deliver requests. Rebuild the snapshot after changes.
4. Use `surface.remove_accessibility(app)` to restore the previous tree while the window remains open. The default portable child declines publication and continues serving frames.

The [two-window test](tests/window_accessibility.k) invokes native selectors in hidden child windows, including identical control IDs in both trees, revision changes, failed publications and replacement of a window in a reused slot.

## Application menus

Build a `kgpui::MenuBar` with `add_menu(-1, title)` for each top-level menu. Use returned indices as parents for submenus, separators, Services and actions. Each action has a positive ID. Configure checked or disabled state, editing role and shortcut modifiers with `MenuOptions`. Disabling a submenu disables its descendants. The model owns UTF-8 labels and key equivalents and accepts up to 4,096 entries.

On macOS, import `kgpui.macos` and call `menus.install(bar)` on a `macos::MenuHost` on the main thread after opening the desktop host. Call `menus.drain(host.actions)` after `begin_frame` and before handling the actions. Mark the host dirty if a command needs a repaint. `take_will_open()` consumes the pending menu-open notification. For an application with window entities, pair `install_window(app, owner, bar)` with `drain_window(app, actions)`. Only the active drawable owner can receive a command.

Drain before replacing the menu. A successful installation discards commands from the previous snapshot. A failed validation keeps the installed menu. Reinstall after changing labels, checkmarks, shortcuts or enabled state. Call `menus.close()` before shutting down the host to restore the previous menu. AppKit can retain the first Services menu for the process lifetime, so the adapter moves it between menu trees and restores its original parent.

See [the native example](examples/menu.k). The View menu toggles the background with Command+B and resets it with Command+R. It uses the optional K v0.4.1 toolchain described below.

### Dock menus on macOS

Create a separate `kgpui::MenuBar { dock: true, .. }` and install it with a `macos::DockHost`. The Dock accepts actions, separators and submenus at the root. Services belong to the main menu. Use `dock.drain(actions)` for application commands even when no window is active. Each host has its own pending commands and `take_will_open()` flag. The [example](examples/menu.k) updates the same checkmark in both menus.

Install on the main thread after the desktop host opens. Call `dock.close()` before closing that host. The adapter temporarily takes over the application delegate and forwards optional methods to the previous delegate. Avoid replacing the delegate while the menu is installed. Dock commands stay in the current process and are excluded from the window menu protocol.

### Menus in multiple windows

For native AppKit menus in compiled multiwindow applications, import `kgpui.macos_windows` and call `if macos_windows::serve() { return; }` before creating the app. This optional entry point needs the same K v0.4.1 toolchain and graphics packages as the native example. The portable `windows::serve()` entry point returns a negative acknowledgement for menu installations.

Call `surface.set_menus(app, bar)` for each open surface. After `surface.begin_frame`, read `surface.actions` for ordinary and menu actions and `surface.menu_opened` for menu-open notifications. Call `surface.remove_menus(app)` to restore the child's original menu. Replacement and removal discard pending menu commands. Only the focused, active, drawable window receives commands. Each child has its own menu installation, even if two surfaces use the same item indices.

The [two-window test](tests/window_menus.k) exercises native AppKit dispatch through the hidden-window test hook, action ordering, GPU readback and window reuse. Commands are ordered at graphics polling boundaries. The graphics backend does not expose finer timing within a single event batch.

## System cursors

Set `tree.nodes[button].cursor_style = kgpui::CursorStyle.PointingHand` on a hit target registered with `tree.interact`. The frontmost clipped target inherits its nearest explicit ancestor style. Disabled targets still block lower controls. Set `tree.window_cursor` for a window-wide override and restore `Inherit` to follow hit testing again. The desktop host and each native surface resolve styles on every input frame, including cached frames.

Set `host.cursor.policy.mode` or `surface.cursor.policy.mode` to `kgpui::CursorHideMode.OnTyping` for committed text, or `OnTypingAndAction` to include keyboard actions. The default is `Never`. Both hosts expose `hide_cursor_until_mouse_moves()` and `is_cursor_visible()`. Motion, mouse buttons and focus loss restore visibility.

Use `kgpui::css_cursor(style)` for CSS names. The graphics toolkit approximates grab, link, copy and context menus with a pointer, grabbing with move, vertical text with text, and column or row resize with axis resize.

## Contextual keyboard shortcuts

Build a [Keymap](domain/interaction/keymap.k) with `map.bind_keys(keys, action, context)`. Each key contains a physical code and its modifiers. Push contexts from the outermost scope to the focused element with `stack.push_context("Workspace")` and `stack.push_context("Editor mode=full")`. A key's first definition in a layer wins. An example predicate is `Workspace > Editor && mode == full && !Popup`. Predicates support parentheses, equality, inequality, conjunction, disjunction and descendants. Negation tests the whole current context stack. A descendant's right operand sees the suffix below its first matching ancestor.

Call `map.matches_for(stack, input, matches)` for ordered exact matches and prefix status. Deeper contexts win, then later declarations. An empty predicate matches at the deepest level. Use `BindingMode.Disable` to block lower-ranked commands of equal or weaker source precedence, or `BindingMode.Unbind` to suppress one action. Lower source numbers are stronger. Use `map.possible_next(stack, prefix, offers)` to list enabled continuations. Limits are 64 strokes per binding, 4 KiB and 128 syntax nodes per predicate, 48 nested parser calls and a 131,072-visit evaluation budget. Invalid registrations leave the keymap unchanged.

Use one [KeyRouter](application/key_router.k) per window with a persistent map and stack. A pending chord owns a single timer with a default timeout of one second. Call `app.pause_keys` and `app.resume_keys` to preserve the remaining timeout. On a mismatch, the router resolves the longest complete prefix and retries the new key. `app.route_key` and `app.expire_keys` append ordered deliveries. An action of zero passes the physical stroke to the caller. Changing focus, owner, map version or stack version discards a pending chord. Call `app.reset_keys` on blur or before replacing the map or stack object.

For a desktop host use [begin_keymap_frame](tests/keymap_gpu.k) and pump frames on timer wakes as well as input. Commands arrive in `host.actions`. Unhandled current strokes follow the ordinary binding and focus path. The replay buffer holds delayed unbound strokes for the current batch. Text and IME events remain separate. For interleaved raw strokes and actions use the ordered application API.

Use [`host.begin_mapped_frame`](tests/keymap_gpu.k) or [`surface.begin_mapped_frame`](tests/windows.k) when elements and contextual shortcuts share a window. Keep a separate `KeyRouter` and replay buffer per window. Each key down finishes an expired sequence, invokes the focused element's capture and bubble listeners, then tries the keymap. A pending or matched sequence consumes the stroke. Unmatched strokes continue to bindings, Tab traversal or activation. Returning `prevent` cancels the pending sequence and suppresses the default for that stroke. Returning `stop` alone ends propagation and keeps shortcut processing enabled. Key releases still reach listeners. Pump a frame at the timer deadline even when there are no new strokes.

## Clipboard and focused fields

The desktop editor and native surfaces use the owning graphics context for Ctrl/Cmd+C, X and V. A cut deletes the selection only after a successful write. A paste creates one undo step. The text channel accepts UTF-8 up to 16 MiB without embedded NULs. Empty or failed reads leave the editor and destination buffer unchanged. The gfx backend exposes plain text only.

For direct access use `surface.set_clipboard_text(text)` and `surface.clipboard_text(out)`. For several editors in one surface, drain `surface.next_edit_target()` until zero between begin and finish. Call `surface.edit_frame(app, id, editor, single_line, true)` for the returned ID or `surface.skip_edit_target()` for an unhandled route. This preserves copy and paste order across focus changes. A false edit result can mean the event was consumed without modifying the document.

The [child process test](tests/clipboard_windows.k) opens a headless surface with the last argument of `open` set to true. Each headless process uses a private clipboard. A hidden native window still uses the system clipboard.

### Native macOS pasteboards

Import `kgpui.macos` with a K compiler supporting `extern ptr fn` and `ffi::dlopen` (tested on Apple Silicon with K v0.4.1). Use this adapter on the main thread. Open a `macos::Pasteboard` with `macos::BoardKind.General`, `Find` or `Private` and call `close()` when done. The private option creates a separate AppKit pasteboard with a unique name.

Build a `kgpui::ClipboardItem` using `add_entry(kind, data, metadata, html)`. Metadata and HTML are optional for text. Paths must be absolute on macOS. Encoded images retain their bytes. Supported types include PNG, JPEG, TIFF, GIF, WebP, SVG, BMP, ICO and Netpbm. A single text entry supports Rust GPUI metadata through the legacy pasteboard names and SeaHash. Text takes priority over paths for plain-text paste. Decode a specific entry with `item.clipboard_image(index, image, options)`. For SVG, set both output dimensions. ICO accepts an optional target size. The [type helpers](domain/editing/clipboard.k) map kinds to MIME types and extensions and recognize the JPEG and TIFF aliases `image/jpg` and `image/tif`. Items are limited to 1,024 entries and 64 MiB in total.

Use `board.write_item(item)` and `board.read_item(item)` for structured data, or `board.edit_clipboard(editor, action)` to cut, copy or paste text. See the [AppKit round trip](tests/pasteboard.k) and [desktop keyboard integration](tests/pasteboard_gpu.k). This adapter is opt-in. The default gfx clipboard remains text-only. The adapter validates entries before clearing the board. A platform failure after clearing can still lose previous clipboard contents.

### Native Win32 adapter (Windows)

Import `kgpui.win32` with K v0.4.1 on Windows x64 (`win32.k` and `infrastructure/win32/`). The adapter loads `user32.dll` and `kernel32.dll` dynamically through an audited 10-signature trampoline list in [infrastructure/win32/abi.k](infrastructure/win32/abi.k):

* **UTF-8 ↔ UTF-16LE codec**: `win32::utf8_to_utf16le` and `win32::utf16le_to_utf8` handle BMP, CJK and supplementary surrogate pairs (`U+10000..U+10FFFF`) and reject unpaired surrogates; proved bijective in [Win32Utf16.smt2](verification/Win32Utf16.smt2).
* **System clipboard with TOCTOU guard**: `win32::read_clipboard_text`, `win32::write_clipboard_text`, `win32::clipboard_sequence`, and `win32::write_clipboard_if_unchanged` check `GetClipboardSequenceNumber()` inside the `OpenClipboard` lock before modifying contents and guarantee zero `GlobalAlloc` leaks; proved in [Win32Clipboard.tla](verification/Win32Clipboard.tla).
* **Display DPI, geometry, visibility & native `HMENU`**: `win32::primary_display_info`, `win32::window_geometry_hwnd`, `win32::apply_window_request_hwnd`, `win32::window_visibility_hwnd`, and `win32::build_win32_menu` / `win32::destroy_win32_menu`. See [tests/win32_native.k](tests/win32_native.k).

## File drag and drop on macOS

Use one `macos::FileDropHost` on the main thread with `kgpui.macos`. For process-backed windows use the surface methods below.

1. After layout, call `drag.install(host.viewport, targets)` with the drop zones in paint order. Repeat when the viewport or targets change. A disabled frontmost target blocks those behind it. For a custom NSView, pass its pointer as the third argument.
2. Call `drag.drain(batch)` each frame to replace the contents of a `kgpui::FileDrops`. Iterate `batch.events` for Entered, Pending, Submit, Exited and Ended. Positions are in viewport pixels. Consecutive Pending events over the same target may be combined.
3. Inspect paths on Entered or Submit with `batch.copy_drop_paths(i, item)`. To accept a Submit, use `batch.take_drop(i, current_targets, item)` exactly once. It returns the current target ID or zero if rejected. The resulting `kgpui::ClipboardItem` contains ordered Path entries. The application decides how to handle the files.
4. To initiate a drag while the left mouse button is held, call `drag.start_external_drag(item)` with absolute UTF-8 paths. Other apps can copy. Pass `true` as the second argument to also allow moves within this app. Check the Ended event's result for None, Copy or Move.
5. Call `drag.close()` before closing the window.

The [desktop test](tests/file_drop_macos.k) uses a hidden window, native pasteboards and simulated drag callbacks. It does not automate Finder.

### File drops in multiple windows

Start children with `macos_windows::serve()`. Each surface owns an independent stream. Call `surface.install_file_drops(app, targets)` after layout and when the viewport or drop zones change. Up to 16,384 zones are supported. An empty list enables dragging out only. The portable child declines installation and keeps serving frames.

After each successful `surface.begin_frame`, call `surface.drain_file_drops(app, batch)` before the next frame, removal or closure. Use a separate batch per window and consume submissions with `batch.take_drop(i, current_targets, item)`. Keep IDs stable while a drag is in flight. Remove the registration with `surface.remove_file_drops(app)` before repurposing IDs.

Call `surface.start_external_drag(app, item)` while the originating window has the left button held. The optional fourth argument enables moves within that child process only. Other windows run in separate processes and use copy. The [window test](tests/file_drop_macos.k) injects AppKit callbacks into two hidden children and checks path isolation, delivery and rendered pixels.

## Platform text input

The [editor input API](domain/editing/ime.k) uses directed UTF-16 ranges. Call `replace_and_mark(text, selected, range)` with a selection relative to the incoming text and a replacement range in the visible document. Omitted replacements target the previous mark or current selection. `preview(display)` exposes the provisional text and selection to layout. Use `underline_marked_text` with the measured preview to decorate the mark, and `bounds_for_range` or `character_index_for_point` with the same origin for candidate placement and hit testing. `unmark_text()` accepts the preview. `commit_composition(text)` substitutes the final text. Cancellation leaves history intact.

The K graphics toolkit delivers committed text one scalar at a time. `desktop::edit_batch` groups adjacent text events into one undo entry. In a compiled multiwindow app, enable `surface.text_input(true)` and call `surface.edit_frame(app, focus_id, editor)` between begin and finish for each field. Each route is consumed once using the focus at the event. The default graphics event stream only carries committed text. Hosts with composition events can forward them using the API above. See the [range tests](tests/ime.k) and [multiwindow input tests](tests/windows.k).

### Native preedit on macOS

Import `kgpui.macos_ime` with K v0.4.1 and an SDL3-backed gfx build that exposes the SDL symbols. On the main thread, open a `macos_ime::Input` with `input.open(host)` after opening one native desktop window. Opening fails if the symbols or window are unavailable. Close the input before closing the desktop host.

1. Run `input.begin_frame(host, tree, bindings)` to poll and route both input streams.
2. Call `input.edit_frame(host, focus_id, editor)` once per field, including fields that may have lost focus. An empty preedit cancels the mark. Commits still use the ordinary editor history.
3. Measure the preview, draw its mark and pass the caret rectangle in viewport pixels to `input.candidate_area(host, caret)`. Finish with `host.finish_frame(scene, images)`.

The [hidden-window test](tests/ime_macos.k) injects events through SDL3, reads back the input area and checks the rendered underline. Each input adapter handles one window in its own process. It cannot recover replacement ranges omitted by SDL. If focus is lost or the event streams disagree, the adapter drops the pending marks and preserves the graphics events. The `synchronized` field reports whether merging succeeded.

### Multiwindow preedit on macOS

Import `kgpui.macos_windows` and call `macos_windows::serve()` at program startup. Enable `surface.text_input(true)` for each native window. In each frame use `surface.edit_frame(app, focus_id, editor)` for each field, including fields that just lost focus. The parent keeps the preview, UTF-16 selection and undo history. During the frame call `surface.candidate_area(app, focus_id, caret)` with the measured caret in viewport pixels. The request succeeds only for the focused field of the active native window with preedit enabled. Disabling text input queues cancellation for the next frame.

The [two-window test](tests/window_ime.k) uses `inject_preedit(text, cursor, length)` on hidden native windows. The two optional offsets count Unicode scalars. The portable child and headless fallback still deliver committed text and decline native candidate positioning. The same fallback applies if the SDL3 symbols are unavailable.

## Desktop glyph atlas

Pass an ordered font set to `host.finish_frame(scene, images, seconds, fonts)`. For example, use `desktop::Fonts { faces: faces, revision: 1, scale: 2, .. }` with a slice of parsed TrueType faces. Keep the bytes alive and change the revision when the face order or contents change. Leave text commands in the scene. See the [GPU test](tests/atlas_gpu.k) for a complete headless example.

The adapter retains up to four 512 × 512 RGBA sheets per Images instance (4 MiB of texture pixels). It uploads white coverage on misses and tints it at draw time. Integer translation and color changes reuse the same masks. Size is quantized to 1/64 device pixel and placement to 1/4 device pixel. This still performs layout each frame.

Pages used by pending draws stay pinned through submission. Idle pages expire after 120 rendered frames. If no slot is available, the adapter can upload whole K-rendered labels within a 16 MiB per-frame allowance. Unsupported labels and resource failures fall back to the host text renderer. Read `images.glyphs` after a frame for hits, region uploads, uploaded bytes, recycled pages, whole-label spills, spill bytes and host fallbacks. Closing the host releases the textures.

## Verify

Verified with K v0.4.1 across macOS (Apple Silicon Metal + AppKit), Windows 11 (NVIDIA RTX 4090 Direct3D 12 + Win32), Linux x64, and WASI + Chromium.

```sh
make check                                      # 217-module layer boundaries, isolated probes, format --check
make test                                       # 95 unit suites, browser snapshots, Unicode 17 & image corpora
make desktop                                    # 48 GPU pixel-readback, multi-window & example smoke tests
make formal TLA2TOOLS_JAR=/path/to/tla2tools.jar # All 84 TLA+ formal models
make formal-overlay formal-drag formal-styled-text formal-win32 # Z3 SMT proofs (19 targets total)
make bench                                      # Performance benchmarks

# Optional native platform suites
make macos K_MACOS=k
make macos-desktop K_MACOS=k GFX_PACKAGE=/path/to/klang/packages/gfx
make browser-accessibility browser-composition  # WASI + Chromium E2E
# On Windows x64:
k --debug tests/win32_native.k
```

The [tests](tests) include full-stack enterprise E2E tests ([enterprise_e2e.k](tests/enterprise_e2e.k), [enterprise_e2e_gpu.k](tests/enterprise_e2e_gpu.k)), Unicode 17 conformance corpora (19,338 line breaks, 861,948 BiDi cases, 1,094,978 normalization checks), TIFF/BMP/ICO/WebP/GIF/PNG/JPEG/APNG reference corpora, and GPU pixel readbacks. The [verification suite](verification) provides 84 TLA+ models and 19 Z3 SMT real/integer arithmetic proofs.

## License

[MIT](LICENSE). Unicode-derived data and conformance fixtures are covered by the [Unicode License](UNICODE-LICENSE.txt).
