# 助手执行过程组件

对应 [Rust 演示和宿主回调](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/operations.rs#L415-L795)。使用同一组深色英文演示，在浏览器中并排查看 Rust WASM 和 K 实时预览。下文的坐标以组件预览区左上角为原点。自动化测试使用 KGPUI 派发指针、键盘和文本输入，按固定时钟采样。

[共用控件与动画](../../registry/primitives/ops_surface.k) 对照 [原版 ops_surface](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/ops_surface.rs#L225-L388)。切换短文本时新文字在 160 毫秒内上移 2 像素，旧文字在 100 毫秒内向上淡出，中途再次更新时保留未消失文字的权重。上一条文字的缓存上限为 256 字节。演示用的定时器和实际接入时由宿主更新的数据分开处理。模拟审批、工具调用和压缩均只影响本地演示状态。

## agent-status

[原版实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_status.rs#L38-L192) · [原版长文本用例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/operations/tests.rs#L808-L850) · [K 实现](../../registry/components/agent_status.k) · [回归测试](../../tests/agent_operations_test.k#L18-L59)

- 宿主传入助手名称、活动文字和最多 128 个步骤。未完成步骤决定转圈状态，全部完成显示勾，空列表显示品牌图标或灯泡。切换演示助手时重新开始，每 700 毫秒完成一步。
- 状态文字宽度取 14 像素字号下的测量值向上取整再加 4，受视口宽度限制。宽度和详情折叠使用 240 毫秒弹簧。测试在 80 毫秒采样，确认宽度介于起点和终点之间。圆弧周期为 1.2 秒，减少动效时静止。
- 模拟点击文字中心展开，传入三遍长结果。在 622 和 320 像素宽度下，结果折行后高度均大于 34 像素，距面板底部 17 像素，容差 1 像素。收起后检查面板已从本帧节点树卸载。
- 在 390 宽的浏览器预览中切换研究助手，两版完成后均显示三步、3s 和 360 像素宽的详情面板。Rust WASM 的 Ready 首帧有字体测量偏差，K 版保留完整文字。

## agent-timeline

[原版实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_timeline.rs#L54-L468) · [K 实现](../../registry/components/agent_timeline.k) · [回归测试](../../tests/agent_operations_test.k#L70-L155)

- 传入最多 128 条泳道、512 个片段、可选模型名与汇总文字。取有限结束时间的最大值，最短 1 秒。过滤反向、越界和无效片段，负起点从零开始。按实际出现的类型生成图例。
- 面板最大宽度 524，行高 42，片段高 16。当视口宽度小于 500 时，标签列从 124 收至 82，轴从五等分变为两等分。测试的独立面板宽 524 和 390 时，时间轴宽分别为 350 和 282。网站外层左右各留 8 像素。
- 播放按真实秒数推进，单帧最多前进 0.1 秒再乘倍速。固定时钟先推进 80 毫秒，切到两倍速再推进 1 秒，游标从 0.08 到 0.28。父子连线在子片段开始后的 360 毫秒内先横后竖画出。减少动效时初始停在终点，仍可主动重播。
- 选中子片段时保留直接父级高亮，连续点同一段两次，分别收到索引为 1 的 SpanSelected。拖动超出两端时游标限制在 0 到 12 秒之间，检查了 Home、End、方向键和暂停。浏览器在约 21 秒处选中研究员，两版显示同一条 2.9–13.0s 的详情。K 版已填充条的边角更圆，模型名省略位置有字体差异。

## agent-plan

[原版编辑和执行逻辑](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_plan.rs#L49-L673) · [原版几何用例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/operations/tests.rs#L588-L655) · [K 实现](../../registry/components/agent_plan.k) · [回归测试](../../tests/agent_operations_test.k#L165-L329)

- 支持最多 64 个步骤，每项最多 4096 个 UTF-8 字节。点击步骤即编辑，回车和保存按钮提交，空白项保持编辑，Esc 放弃。编辑中不能审批。测试用鼠标从首行拖至第三行、Alt 加方向键移动和菜单删除，检查顺序和 Changed 事件。
- 同一套宿主逻辑接收 Approve、Revise、Pause 和 Restart。外部更新 completed，通过 fail_current 提供原因，重试保持下标，跳过递增一步。K 的 visible 布尔字段由宿主更新。仅演示页按 680 毫秒一步推进，暂停或失败取消当前计时。
- 进度条过渡 260 毫秒，勾形描边过渡 220 毫秒。测试在 6、0、6 个完成项之间中断切换，检查六行的 20 像素槽位、14 像素圆盘和 12 像素勾形同心，完成前后不偏移。
- 浏览器在 628 和 390 宽度下的卡片起点分别为 (42, 54) 和 (14, 25)，宽度分别为 544 和 362。修正了草稿文字居中，新增断言检查绘制文字左对齐且从卡片左侧 47 像素开始。网页将第一步改为“核对账单接口”，执行完成后重启、模拟超时、跳过，计数由 0/6 变为 1/6。

## context-window

[原版分配和压缩](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/context_window.rs#L19-L443) · [原版连续压缩用例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/operations/tests.rs#L287-L364) · [K 实现](../../registry/components/context_window.k) · [回归测试](../../tests/capacity_test.k)

- 由宿主传入最多 64 个类别、颜色、用量、总量、预留量和阈值。三个按钮分别发送 Message、Attach、Compact，宿主更新分配后调用 did_compact。没有减少时不触发压缩。悬停暂时覆盖点击选中的类别。
- 网格 20 列 10 行，间距 2 像素，阈值额外留 6 像素。628 宽时网格为 488 × 249。手机预览改用网格宽度计算高度，390 宽时为 645。面板顶边距 25，宽屏与手机端都能看到底部操作。
- 每个类别的显示量使用 360 毫秒过渡。压缩从已绘制单元的颜色和透明度开始，每格错开 6 毫秒，720 毫秒后再用 140 毫秒恢复。在第 96 毫秒检查第 29 格透明度小于 0.9、第 80 格大于 0.99。中途增加 21000 再压缩，逐格前后透明度差小于 0.06。减少动效时直接到位。
- 浏览器两版都从 427K 降到 172K，提示释放 254625 个词元，剩余 763525 可用。K 的总量使用非负 i64，极大整数精度与 Rust 的 u64 不同。

## tool-call

[原版实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/tool_call.rs#L64-L463) · [K 实现](../../registry/components/tool_call.k) · [回归测试](../../tests/tool_call_test.k)

- 支持最多 64 个调用和按序耗时。组头展示前三个不同工具，按实际运行和失败数更新。面板窄于 440 像素时隐藏行尾输出摘要，保留耗时，把审批和重试放在说明下方。390 和 628 宽时分别核对了说明换行、行末耗时与对话框位置。
- 点击调用只展开一项，组头收起再展开保留详情。组和详情按实测高度使用 260 毫秒折叠，行入场用 160 毫秒，逐行延迟 20 毫秒并上移 6 像素。检查收起后整组高 47 像素，展开中间帧高度在收起和完全展开之间。
- 仅待审批项允许批准和拒绝，仅失败项可重试。检查 ToolAction 类型与调用下标，运行中的调用等待宿主提供输出。网页拒绝第二项并重试第三项，演示计时结束后显示 910ms，展开后可见 1 pending migration。复制测试通过模拟宿主成功和失败回执检查反馈，未改动系统剪贴板。

## reasoning-block

[原版实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/reasoning_block.rs#L36-L595) · [原版演示](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/operations/reasoning.rs#L1-L260) · [K 实现](../../registry/components/reasoning_block.k) · [回归测试](../../tests/reasoning_test.k)

- 宿主驱动的 `ExplanationNote` 支持最多 16 段 `NoteStep` 推理步骤，提供 `parse_transcript`、`set_transcript`、`plain`、`plain_on`、`set_visible`、`is_expanded`、`set_expanded`、`set_state`（重复完成保留用户折叠状态）、`set_error`/`clear_error` 与 `NoteEvent`（`StopRequested`、`RetryRequested`）。演示 `ReasoningDemo` 与可复用组件分离，按会话槽位隔离，默认从 `Live` 模式启动，每步按原版 `300..3950ms` 节拍流入并于 `4100ms` 完成展开，展开或不可见时暂停重播，折叠后于 `10600ms` 重启。
- 顶部品牌标志按原版使用 `18px` 占位与 `22px` `kense_mark`；标题行运行态执行 `2.0s` 逐 UTF-8 字符明暗扫光（`shimmer_caption_el`），配合 `ops_swap_label` 状态切换与 `RollingNumber`（`0.40s` 滚轮、`0.42s` 宽度展开）秒数计时，折叠箭头按 `260ms` 旋转（`glyph_chevron_rotated`）。
- 实时 2 行预览区高 `40px`，通过 `240ms` `preview_y` 滚动跟踪底部，仅在内容高度超过 `40px` 时挂载 `16px` 顶部渐变遮罩；正文新到达片段按 `140ms` `ParagraphInk` 渐显，摘要与全文分别按 `260ms` 折叠过渡。`28×28` 图标复制按钮将所有标题与正文以 `"\n\n"` 拼接写入剪贴板，按宿主异步回执显示成功/失败状态并在 `1.6s` 后复位。
- 桌面 `1000×640` 浅色与手机 `390×760` 深色并排对照 Rust WASM 与 K 实时预览：验证 `Live` 中间帧（`Thinking 1s` + 扫光 + 2 行预览）、`4.6s` 自动完成展开（`Thought for 4s` 与四段空心节点时间线）、切换 `Interrupted` 后点击 `Retry` 恢复 `Live` 流式输出，以及五组回归测试（覆盖流式解析、中途折返、减少动效、`plain_on` 与异步复制）。

## step-console

[原版实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/step_console.rs#L1-L821) · [原版演示](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/extra_story/observability.rs#L96-L135) · [K 实现](../../registry/components/step_console.k) · [八组回归测试](../../tests/step_console_test.k)

- 补齐 `StepStage`（`new`、`with_offset_ms`/`with_duration_ms` 对 NaN/±Inf 做 `is_finite` 校验、`with_summary`、`with_detail`、`with_metric`）、`StepLogLine`（`new`、`with_stage`）、`StepSelected` 事件与 `StepConsole` 全部域方法（`with_auto_follow`、`set_stages`、`set_logs`、`push_log`、`select_stage`、`selected_stage_id`、`visible_logs`）。`auto_follow` 开启时在阶段集合变化后按原版优先级（首个 `Failed` → 末个 `Running` → 末个非 `Pending` → 首个）动态跟随。
- 布局对齐 Rust `p_6()`（24px）外边距、左侧 `w(280)` + 右侧 `flex_1().min_w(320)` 自然换行（390px 手机端零溢出堆叠）、阶段卡 `gap(4)` 与选中态悬停边框、日志台 `min_h(220)` 与统一 `12px` 非等宽四列（`72 / 42 / 96 / flex_1`），并为阶段列表与日志控制台分配独立 `.id_u64(...)` 保证有/无指标阶段切换时滚动位置不串位。
- 实机浏览器 `1280×760`、`390×760` 并排对照 Rust WASM：点击 `Preflight checks` 同帧切换摘要与 `image ok` / `disk 14 GB` 指标芯片，点击 `Current step` 切到 `All logs` 展示全部 5 条日志；8 组单元测试与独立拷贝安装校验全部通过。

## log-stream

[原版实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/log_stream.rs#L1-L731) · [原版演示](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/extra_story/observability.rs#L143-L223) · [K 实现](../../registry/components/log_stream.k) · [七组回归测试](../../tests/log_stream_test.k)

- 切换为官方 `components.switch`（`42×24` 胶囊开关，含弹簧滑移/拉伸与减动效收敛），补齐 `LogSource`、`LogEntry`（最多 16 组任意键值字段）、`LogEntrySelected` 与 `LogStream` 全部域方法；初始未选中条目（详情栏隐藏，匹配 Rust），`sources` 为空时隐藏侧栏，`format_bytes` 按 IEEE 偶舍入对齐 Rust `{:.1}`（`1420 B -> 1.4 KB`、`3840 B -> 3.8 KB`）。
- 搜索框改用 `kui::input_line`（`w(260)`、`px(8) py(4)`，无多余放大镜图标，具备真实 530ms 闪烁光标、全选高亮、横向滚动与首尾空白裁剪）；侧栏 `w(192)`、行容器 `min_w(320) min_h(240) max_h(360) gap(2)` 与显式滚动 ID、多行折行消息及 `w(240)` 详情面板均与 Rust 对齐。
- 实机浏览器 `1280×760`、`390×760` 并排对照 Rust WASM：首帧详情栏收起，点击首条日志弹出 `Entry details`（`status: 200` / `latency: 4.2ms`），点击 `Follow tail` 开关平滑关闭；7 组单元测试与独立拷贝安装校验全部通过。

## packet-dissector

[原版实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/packet_dissector.rs#L1-L717) · [原版演示](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/extra_story/observability.rs#L231-L311) · [K 实现](../../registry/components/packet_dissector.k) · [八组回归测试](../../tests/packet_dissector_test.k)

- 补齐 `ProtocolField`（`redacted`）、`ProtocolLayer`（范围区间 `end >= start` 钳位）、`PacketFrame`（`f64` 有限非负 RTT、`with_payload` 自动回填 `wire_bytes`）、`FrameSelected` 事件与 `PacketDissector` 全部域方法；彻底移除写死的 `["HTTP", "RPC"]`，改为从 `frames` 动态提取并排序去重协议集合且支持大小写无关筛选。
- 修复 `format_hex_dump` 动态缓冲区以完整输出 256 字节 16 行（不再于 208 字节静默截断）及 `"… +N bytes"` 截断尾注；帧列表补齐 `.overflow_y_scroll().max_h(340)` 与独立滚动 ID，右侧检视栏 `w(390)`，单行无折行 RTT 宽度 `w(58)` 使 `29 B` 与 `2005.0ms` 在桌面与手机端同基线对齐。
- 实机浏览器 `1280×760`、`390×760` 并排对照 Rust WASM：点击 `RPC` 芯片同帧过滤至 `1 / 3 frames` 并展示 `DEADLINE_EXCEEDED` 与 JSON 十六进制转储；8 组单元测试与独立拷贝安装校验全部通过。
