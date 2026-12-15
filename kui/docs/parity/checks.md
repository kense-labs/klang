# 组件核对范围

[逐项核对表](../COMPONENT-PARITY.md) 记录每个组件对应的 Rust 和 K 入口。143 个组件有布局、动效和交互三类记录，253 个仍需逐项验证。基础包另列，不计入组件数量。

## 源码索引

[接口索引](api-index.tsv) 从本地 Rust 仓库的 [1bc549e](https://github.com/kense-labs/KUI/tree/1bc549ecb39af169b0cdc29069a343ab69a14d5b/registry/src) 和本地 K 组件入口提取，按组件 ID 关联。索引包含 396 行。查找时可以先根据目录中的类型名定位 Rust 的直接 impl，再按名称检索 K 文件。

- rust_methods 列出本次检出的公开 with_、set_ 和 on_ 方法。no_same_name_in_k_file 列出 K 入口里没有找到同名函数的部分。343 个 Rust 入口提取到了这些方法，其中 308 个至少有一个名字未匹配。
- rust_event 记录直接实现 EventEmitter 时的事件类型，same_event_name_in_k_file 记录 K 入口中的同名类型。344 个 Rust 入口检出了事件类型，其中 201 个在 K 入口中检出了同名类型。
- 名称匹配不校验参数、返回值和分支行为。跨文件实现、公共 primitives、宏、别名和通过字段设置属性的写法也会造成差异。相同文件内其他类型的同名函数可能被计入。需要结合测试和实际操作判断。

[全屏任务看板](screens.md#agent-inbox-board)、[后台任务组件](screens.md#agent-inbox) 和 [决策收件箱](screens.md#inbox) 是三项独立实现。全屏看板的拒绝操作会停止任务，后台组件的拒绝操作会标记任务失败。两者各自按照 Rust 行为测试。

## 助手执行过程

[六个组件的核对记录](operations.md) 包含运行状态、执行泳道、任务计划、上下文用量、工具调用和思考过程（`reasoning-block`）。原来固定在演示中的数据已分离，组件可由宿主提供数据。记录同时列出了 K 容量上限和仍有差异的绘制细节。

[单次运行详情](screens.md#agent-run-detail)、[权限管理](screens.md#agent-permissions)、[任务管理](screens.md#agent-tasks)和[工具调用拓扑](screens.md#agent-tool-calls)均有独立的状态和交互测试，并已在桌面与手机浏览器下并排核对。

## 已完成重写的核心业务页面

原先标记为固定下标/假交互的三项优先组件已完成源码级纯 K 重写并转入核对通过状态：

| 业务页面 | 已对齐的 Rust 行为 | 验证记录 |
|---|---|---|
| reasoning-block | [默认 Live 流式启动、逐字扫光、滚轮计时、2 行溢出遮罩与异步复制](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/reasoning_block.rs#L36-L595) | [operations.md#reasoning-block](operations.md#reasoning-block) · [reasoning_test.k](../../tests/reasoning_test.k) |
| agent-tasks | [真实内联编辑器校验非空标题、补充项目、连续新建独立 ID 插入首项并选中](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tasks.rs#L635-L687) | [screens.md#agent-tasks](screens.md#agent-tasks) · [tasks_screen_test.k](../../tests/tasks_screen_test.k) |
| agent-tool-calls | [每次重试生成独立调用记录并选中，事件携带原调用 ID，支持拖动调高、搜索与动态拓扑](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tool_calls.rs#L1297-L1332) | [screens.md#agent-tool-calls](screens.md#agent-tool-calls) · [tool_calls_screen_test.k](../../tests/tool_calls_screen_test.k) |
| agents | [全量 AppShell 花名册、真实新建智能体弹窗、14 天运行柱图与实时搜索/暂停恢复](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agents.rs#L737-L1480) | [screens.md#agents](screens.md#agents) · [agents_screen_test.k](../../tests/agents_screen_test.k) |
| agent-orchestration | [通用 DFS 编排树、实时脉冲连线、通用审批推进、可拖动瀑布图与手机 360px 底表](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_orchestration.rs#L1165-L1950) | [screens.md#agent-orchestration](screens.md#agent-orchestration) · [orchestration_screen_test.k](../../tests/orchestration_screen_test.k) |
| agent-schedules | [活动波形图与定时标记、水平计划行与 30×18 开关、手动定时进度与连续新建计划](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_schedules.rs#L385-L1100) | [screens.md#agent-schedules](screens.md#agent-schedules) · [schedules_screen_test.k](../../tests/schedules_screen_test.k) |
| agent-skills | [无重复标签开关、实时搜索、四步新建向导（含 SKILL.md 解析与 Drafting 动效）与安装环](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_skills.rs#L636-L1520) | [screens.md#agent-skills](screens.md#agent-skills) · [skills_screen_test.k](../../tests/skills_screen_test.k) |
| agent-thread | [真实三编辑器（主输入/Dock 回答/内联审批）、880ms 流式输出、决策 Dock 与多页签手机抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_thread.rs#L376-L1350) | [screens.md#agent-thread](screens.md#agent-thread) · [thread_screen_test.k](../../tests/thread_screen_test.k) |
| agent-usage | [垂直渐变累计曲线与蓝虚线预测、真实内联预算编辑器、3 秒入账胶囊与 Projects/Models 联动](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_usage.rs#L530-L1200) | [screens.md#agent-usage](screens.md#agent-usage) · [usage_screen_test.k](../../tests/usage_screen_test.k) |
| app-shell | [未读蓝点、返回栏、持久搜索/地址编辑器、左右拖拽调宽与双击复位、手机抽屉与会话隔离](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell.rs#L179-L660) | [screens.md#app-shell](screens.md#app-shell) · [app_shell_test.k](../../tests/app_shell_test.k) |
| app-shell-flat | [扁平无外框工作区预设、with_workspace 与事件透传](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell_flat.rs#L30-L150) | [screens.md#app-shell-flat](screens.md#app-shell-flat) · [app_shell_test.k](../../tests/app_shell_test.k) |
| assistant-home | [居中多行 InlineMulti 输入框、4+3 / 2×2 提示词、多色品牌标与流式回复切换](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_home.rs#L251-L650) | [screens.md#assistant-home](screens.md#assistant-home) · [assistant_home_test.k](../../tests/assistant_home_test.k) |
| assistant-overview | [三档 Bento 网格、280 天可键盘导航热力图、文件工作区联动与流式多轮对话](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_overview.rs#L516-L1320) | [screens.md#assistant-overview](screens.md#assistant-overview) · [assistant_overview_test.k](../../tests/assistant_overview_test.k) |
| agent-run | [内联删除线 Diff 逐块/全部审批与撤销、实时计时、有序可关页签与文件检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run.rs#L745-L1480) | [screens.md#agent-run](screens.md#agent-run) · [agent_run_test.k](../../tests/agent_run_test.k) |
| agent-chat | [Linen Overshirt 三页签简报/素材/活动检查器、渠道开关、多智能体条与流式续聊](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat.rs#L361-L1120) | [screens.md#agent-chat](screens.md#agent-chat) · [agent_chat_test.k](../../tests/agent_chat_test.k) |
| agent-chat-rail | [52px 图标轨 + 双可调宽栏、9 行交互式表格与公式栏、sources.md 清单与手机双抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_rail.rs#L360-L1200) | [screens.md#agent-chat-rail](screens.md#agent-chat-rail) · [agent_chat_rail_test.k](../../tests/agent_chat_rail_test.k) |
| agent-chat-progress | [300px Progress 侧栏与早期步骤折叠、三条工具 JSON 轨迹与复制、手机遮罩抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_progress.rs#L364-L1150) | [screens.md#agent-chat-progress](screens.md#agent-chat-progress) · [agent_chat_progress_test.k](../../tests/agent_chat_progress_test.k) |
| ai-chat-revenue | [48px 折叠轨无顶栏、渐变收入面积图、周区间拖拽框选内联追问与 Stripe/HubSpot 检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_revenue.rs#L269-L1120) | [screens.md#ai-chat-revenue](screens.md#ai-chat-revenue) · [ai_chat_revenue_test.k](../../tests/ai_chat_revenue_test.k) |
| ai-chat-spend | [48px 折叠轨居中线程、Providers/Teams 拆分与趋势图、可拖拽节省滑块与 RoutingRules 面板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_spend.rs#L351-L1180) | [screens.md#ai-chat-spend](screens.md#ai-chat-spend) · [ai_chat_spend_test.k](../../tests/ai_chat_spend_test.k) |
| onboarding | [AppShell 四步清单、单色开关、24 项邀请去重、真实剪贴板与快捷键](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding.rs#L51-L820) | [screens.md#onboarding](screens.md#onboarding) · [onboarding_test.k](../../tests/onboarding_test.k) |
| onboarding-website | [域名与 Punycode 校验、零延迟更新与右侧完整滑移仪表盘实时落地](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_website.rs#L50-L567) | [screens.md#onboarding-website](screens.md#onboarding-website) · [onboarding_website_test.k](../../tests/onboarding_website_test.k) |
| onboarding-brand | [中英文逗号多别名、空态骨架修复、Card/Chat/Email 标本与自定义色板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_brand.rs#L67-L590) | [screens.md#onboarding-brand](screens.md#onboarding-brand) · [onboarding_brand_test.k](../../tests/onboarding_brand_test.k) |
| onboarding-tone | [3×3×3 回复矩阵、10×10 圆形滑块双轴、单色开关与方向键单选组](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_tone.rs#L132-L871) | [screens.md#onboarding-tone](screens.md#onboarding-tone) · [onboarding_tone_test.k](../../tests/onboarding_tone_test.k) |
| onboarding-ready | [四行折叠检查清单、多域名徽章、Starter Prompt 联动、真实剪贴板与实时预览](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_ready.rs#L122-L624) | [screens.md#onboarding-ready](screens.md#onboarding-ready) · [onboarding_ready_test.k](../../tests/onboarding_ready_test.k) |
| settings-general | [Settings 外壳、LongEditor 2000 字上限校验、脏保存栏、删除确认与 Cmd+S](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_general.rs#L36-L507) | [screens.md#settings-general](screens.md#settings-general) · [settings_general_test.k](../../tests/settings_general_test.k) |
| settings-profile | [Settings 外壳底栏联动、500 字上下文、place_flyout 悬浮下拉与掩码密码抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_profile.rs#L69-L621) | [screens.md#settings-profile](screens.md#settings-profile) · [settings_profile_test.k](../../tests/settings_profile_test.k) |
| settings-preferences | [60fps 5 槽 Auto 模型滚轮、1500 字双指令校验、悬浮选择器与动态记忆](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_preferences.rs#L153-L929) | [screens.md#settings-preferences](screens.md#settings-preferences) · [settings_preferences_test.k](../../tests/settings_preferences_test.k) |
| settings-models | [默认模型禁用回退对账、16 项真实 BYOK、多条自定义模型与展开式权限条](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_models.rs#L302-L813) | [screens.md#settings-models](screens.md#settings-models) · [settings_models_test.k](../../tests/settings_models_test.k) |
| settings-members | [动态成员/团队表、全选批量改角色、行内 2FA/撤销折叠条与窄屏藏列](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_members.rs#L230-L584) | [screens.md#settings-members](screens.md#settings-members) · [settings_members_test.k](../../tests/settings_members_test.k) |
| settings-subscription | [月/年付待结账单、独立草稿取消回退、>=85% 橙色用量条与全量跨页入口](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_subscription.rs#L105-L501) | [screens.md#settings-subscription](screens.md#settings-subscription) · [settings_subscription_test.k](../../tests/settings_subscription_test.k) |
| settings-notifications | [零重字单色开关、动态 16 项渠道矩阵、日月图标与 place_flyout 悬浮菜单](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_notifications.rs#L58-L830) | [screens.md#settings-notifications](screens.md#settings-notifications) · [settings_notifications_test.k](../../tests/settings_notifications_test.k) |
| settings-privacy | [零重字单色开关、Cookie 抽屉、1.8s 过期剪贴板、动态访问柱条与优先级 Esc](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_privacy.rs#L81-L776) | [screens.md#settings-privacy](screens.md#settings-privacy) · [settings_privacy_test.k](../../tests/settings_privacy_test.k) |
| settings-security | [严格域名与 IPv4/IPv6 CIDR、防闪烁锁定开关、悬浮时长菜单与 1.8s 剪贴板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_security.rs#L38-L318) | [screens.md#settings-security](screens.md#settings-security) · [settings_security_test.k](../../tests/settings_security_test.k) |
| analytics | [三张实测宽度悬停刷选图、pow(0.82/0.85) 非线性缩放、六档断点与快捷键](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/analytics.rs#L42-L611) | [screens.md#analytics](screens.md#analytics) · [analytics_test.k](../../tests/analytics_test.k) |
| crm | [四视图内联单元格编辑、三类选择器、32 步撤销重做栈、列排序与独立公司日志](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/crm.rs#L209-L1146) | [screens.md#crm](screens.md#crm) · [crm_test.k](../../tests/crm_test.k) |
| evals | [1.8s 动态跑测进度、实测交互趋势图、逐词删除线 Diff 与悬浮版本/模型菜单](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/evals.rs#L126-L1033) | [screens.md#evals](screens.md#evals) · [evals_test.k](../../tests/evals_test.k) |
| files | [三持久编辑器、四列真排序、悬浮类型筛选、Quick Look 检查器与响应式网格](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/files.rs#L163-L1096) | [screens.md#files](screens.md#files) · [files_test.k](../../tests/files_test.k) |
| folder | [多轮对话/指令/重命名三编辑器、任意上传删除、悬浮 More/Share 与初始关检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/folder.rs#L89-L1014) | [screens.md#folder](screens.md#folder) · [folder_test.k](../../tests/folder_test.k) |
| integrations | [搜索与悬浮请求双编辑器、无框多色品牌标、独立范围无重字开关与 340px 检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integrations.rs#L133-L790) | [screens.md#integrations](screens.md#integrations) · [integrations_test.k](../../tests/integrations_test.k) |
| brand-regions | [175 国多环地图与射线命中、点击缩放、质心锚定浮窗、精准国旗与实测浮层](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/brand_regions.rs#L317-L1242) | [screens.md#brand-regions](screens.md#brand-regions) · [brand_regions_test.k](../../tests/brand_regions_test.k) |
| prompt-explorer | [160×88 流动极光头图、UTF-16 趋势算法、24 条批量自动增高与悬浮联想](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/prompt_explorer.rs#L177-L1410) | [screens.md#prompt-explorer](screens.md#prompt-explorer) · [prompt_explorer_test.k](../../tests/prompt_explorer_test.k) |

## 双尺寸交互抽样

[原始记录](interactions.tsv) 由 [纯 K 检查程序](../../tools/interaction-probe/main.k) 生成，每个组件各测两种尺寸，共 792 行。程序直接调用网站和原生端共用的 story host，不触发真实系统操作。

| 画布 | 时间推进后画面变化 | 悬停后画面变化 | 点击命中选定控件 | 点击后画面变化 | Tab 后有键盘焦点 |
|---|---:|---:|---:|---:|---:|
| 1280 × 760 | 108 | 275 | 395 | 314 | 388 |
| 390 × 760 | 100 | 272 | 395 | 302 | 388 |

1. 固定测试时钟，绘制三帧，再前进 1.125 秒，比较绘制指令。时间变化可能来自计时器或仍在进行的布局。
2. 启用减少动态效果，待两帧后，检查控件中心是否在画布内、是否被覆盖。visible_centres 统计有指针手形或 Tab 索引且中心能命中自身的候选。每个页面选一个，优先有按钮语义的控件。
3. 通过 KGPUI 派发悬停、按下和松开。click_delivered 比较实际收到点击的 ID 和候选 ID。click_changed 比较悬停与点击后两帧的绘制指令。点击当前选中项可能没有变化，焦点或反馈也可能单独引起变化。
4. 派发 Tab 和 Escape。tab_stops 统计交互前启用且标记为可聚焦的制表位，tab_focus 记录点击后按 Tab 能否得到键盘焦点。两项在不同时间采样。

avatar 没有符合条件的点击候选。avatar、now-playing、dictation-button、ticket-tear、agent-cursor、social-proof-toast、agent-ledger 和 agent-monitor 没有在这条路径中得到键盘焦点。是否应该聚焦需要按具体交互判断。该抽样不覆盖所有按钮、弹层、拖动路径，也不能判定两版视觉相同。

## 复查命令

在 kui 目录运行。最后一条命令可只检查指定组件。

```sh
./scripts/verify-all.sh
./scripts/verify-copies.sh
k run tools/interaction-probe/main.k
k run tools/interaction-probe/main.k -- agent-inbox
```

## 构建和预览记录

- 权限管理和单次运行详情加入后，186 个 K 测试通过。这两个页面另行安装到空项目并运行通过。此前曾对 396 个组件逐项运行 init、add、doctor 和演示入口。397 个注册表条目校验了 453 份 K 源文件的 SHA-256。
- 上一版网站构建和检查通过，共 880 个 HTML 页面。中英文、明暗主题、桌面和已提供手机预览的样例共 2140 帧。静态导出和本地实时接口分别检查了同一组尺寸、绘制命令、文本坐标有限值和裁剪栈。静态站的帧文件与导出目录逐字节比对。
- 133 个手机预览的 532 帧中，有 58 条文本布局矩形越过画布边界。其中 54 条在内部裁剪区域中，涉及 task-board、workflow-builder、live-session、agent-gallery、app-directory、mission-control 和 client-context。其余 4 条来自 live-session 的 390 × 520 首屏底部，文字行框的下缘超过视口约 3 像素，仍需检查滚动时的显示。计数包含不同语言和主题下的重复项。
- 第 6–7 批完成可观测性（`step-console`/`log-stream`/`packet-dissector`）、AI 与工作区表单（15 项，见 [blocks.md](blocks.md)）、专业图表/数据卡片（13 项，见 [blocks.md](blocks.md)）及首批 17 项智能体系统组件（`agent-checkpoints` 至 `agent-steering`，见 [agents.md](agents.md)），并统一了底层 `registry/engine/path.k` `stroke_into` 与 `fill_into` 正向绕序，彻底消除同色描边与实心三角箭头叠加时的绕序镂空。
- 在浏览器中操作两个收件箱、全屏任务看板和记忆管理。检查收件箱中文文档代码页签，并将全屏任务看板、记忆管理中英文页面复制按钮提供的四份 K 示例分别编译并渲染。详见[业务页面记录](screens.md)。
- [助手执行过程的五个组件](operations.md) 各自安装到空项目并运行。另从构建后的中英文页面提取复制按钮提供的 10 份示例，分别编译和渲染通过。context-window 编译时提示三处可省略的浮点转换。
- 五项演示在 320、354、390、470、500、628、760 七档宽度各检查中英两种语言的深色初始画面。70 组实时绘制指令中没有文本行框超出画布，且所有上下文用量演示都可以看到压缩按钮。

- [思考过程](../../registry/components/reasoning_block.k) 已按 Rust `ExplanationNote` 与 `ReasoningDemo` 完成 1:1 纯 K 重写，默认从 `Live` 流式状态启动，补齐逐字扫光、`RollingNumber` 秒表、2 行溢出渐变遮罩与异步复制回执，并已计入三项核对完成数。
- Batch 6（18 个可观测性、检视动效、AI 对话与工作区表单组件：`step-console`、`log-stream`、`packet-dissector`、`inspect-agent-card`、`inspect-composer`、`ai-answer`、`chat-composer`、`cited-answer`、`model-picker`、`thinking-state`、`writing-assistant`、`command-menu`、`integration-picker`、`billing-schedule`、`integration-settings`、`prompt-library`、`stepper-form`、`dropzone`）已完成 1:1 纯 K 重写：116 项新增与全局测试全部通过（0 警告），18/18 独立 `verify-copies.sh` 安装校验通过，并完成 54 张桌面 `1280×760`、手机 `390×760` 及实机点击/输入/浮层/键盘交互截图与 Rust WASM 逐项比对，累计已核对组件推进至 `113 / 396`。
