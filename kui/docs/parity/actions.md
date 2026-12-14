# 操作控件的源码对照

## button

- [Rust 按钮](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/button/button.rs#L175-L456) · [原版示例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/base_buttons.rs) · [K 按钮](../../registry/components/button/button.k) · [过渡测试](../../tests/actions_test.k) · [示例测试](../../tests/story_parity_test.k)
- 760 × 520 时三排的控件起点约为 143、236、335。两版浏览器均点击保存和上传，反馈文字不挤动第一排，上传只保留旋转图标。390 宽首行删除键自动换行。
- 通过按钮 ID 保留前一帧的文字和图标，前置、后置和纯图标共用过渡。K 测试在 55 毫秒检查旧英文与新中文同时绘制，稳定后只保留新文本。减少动态效果时立刻切换。示例测试模拟剪贴板拒绝，检查 1.8 秒反馈和 1.2 秒上传状态。字体测量可能造成约 1 像素的宽度差，超过 256 字节的旧标签不参与文字过渡。

## action-button

- [Rust 按钮](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/action_button.rs) · [异步结果](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/commit.rs#L104-L177) · [示例计时](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story.rs#L62-L115) · [K 按钮](../../registry/components/action_button.k) · [测试](../../tests/actions_test.k)
- 760 宽时保存按钮顶边 221，高 44。两版在浏览器点击进入 Saving，保持中心点并缩窄。预览接口检查 420 毫秒后的 Saved 和 2.4 秒复位。真正的组件等待调用方提交结果，只有示例自动确认。K 测试检查逐阶段固定宽度、等待期间重复点击、拒绝过期及重复结果、失败返回初态。

## action-swap

- [Rust 切换](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/action_swap.rs) · [字符配对与位移](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/family.rs#L377-L520) · [K 切换](../../registry/components/action_swap.k) · [共享状态机](../../registry/primitives/commit.k) · [测试](../../tests/actions_test.k)
- 390 宽时操作区左右各留 8 像素，三个按钮高 36，顶边依次约 124、192、261。两版浏览器实测关注与加入资料库可同时进行。K 版检查反向移出时收窄为加载图标、断网后的邀请重试和恢复成功。未向任何人发出邀请。
- 关注同步更新。资料库在 380 毫秒收到示例结果，等待状态至少 450 毫秒。邀请在 1.1 秒完成，失败和成功均在 1.9 秒复位。按发起请求时的网络开关决定结果。切换中的相同字符按最长公共子序列匹配，单字定位使用 KGPUI 字宽估算，字距与 Rust 的整行塑形有小幅差异。

## split-button

- [Rust 入口](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/split_button.rs) · [共享菜单](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/strip.rs#L850-L972) · [K 入口](../../registry/components/split_button.k) · [K 原语](../../registry/primitives/strip.k) · [测试](../../tests/strip_test.k)
- 390 × 520 的英文预览中，两版发布按钮都从 (123, 220) 开始，大小为 143 × 46。菜单在下方叠放，主按钮保持原位。按向下键再回车，主区变为 Draft saved，底部确认文字居中。K 的菜单外框约 190 × 120，Rust 截图可见内区约 188 × 118。
- 菜单逐项延迟 16 毫秒，反向循环、Esc 返回、键盘焦点及 1.8 秒重复确认均有测试。预览接口验证从最后一个控件按 Tab 会返回宿主页面。演示只更改本地状态。

## button-group

- [Rust 入口](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/button_group.rs) · [三排示例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story.rs#L380-L424) · [K 实现](../../registry/components/button_group.k) · [测试](../../tests/strip_test.k)
- 390 宽时，三排顶边分别为 174、242、302，含边框高度为 44、36、44。首排宽度约 364，和 Rust 相差约 1 像素。高亮用 260 毫秒的位移弹簧，选中段两侧分隔线一起淡出。
- 浏览器连续执行放大、归档和打开菜单，显示 110% 和 Restore。点击禁用的删除项保留菜单，选中 Mark as final 后关闭且缩放仍为 110%。测试覆盖正反向 Tab、跳过禁用项、缩放复位及两个操作独立确认。复制使用平台回执。

## floating-button-group

- [Rust 入口](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/floating_button_group.rs) · [原版布局与高亮](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/strip.rs#L387-L611) · [K 实现](../../registry/components/floating_button_group.k) · [图标](../../registry/primitives/glyph.k) · [测试](../../tests/strip_test.k)
- 390 宽时三组的外框分别为 342 × 46、46 × 215 和 145 × 38。水平提示在上方，竖排在右侧。浏览器检查撤销后重做变为可用、锁定和隐藏图层。两处共用的眼睛图标已按 Rust 的两条闭合曲线补齐。
- 高亮移动用 420 毫秒弹簧，按下再缩小 3.5%。测试检查悬停 249 和 251 毫秒两帧、禁用项跳过、锁定开关、撤销与重做。缩放值按 10 到 200 限制，和原版一样，浮动示例不额外显示百分比或操作消息。

## expanding-button-group

- [Rust 入口](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/expanding_button_group.rs) · [确认逻辑](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/strip.rs#L267-L328) · [K 实现](../../registry/components/expanding_button_group.k) · [测试](../../tests/strip_test.k)
- 390 宽时三排初始文字为 Reply、Download、Publish，起点约为 (27, 178)、(27, 242)、(27, 298)。两版浏览器检查从 Reply 移到 Forward 时相邻宽度同步变化。点击后马上移向另一个图标，两版均保持绿色勾和 Forwarded。
- K 测试采样第 90 毫秒的宽度，以及确认后 1.399 秒和 1.401 秒的切换。指针进入收起项时保留 4 像素边缘缓冲。异步复制被拒绝时显示 Failed。共享过渡保存前一段不超过 256 字节的标签。

## copy-button

- [Rust 入口](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/copy_button.rs#L51-L199) · [原版示例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story.rs#L795-L837) · [K 实现](../../registry/components/copy_button.k) · [测试](../../tests/actions_test.k)
- 390 宽时两版链接栏都从 x = 8 开始，宽 374，高 44。K 上边约 204，比 Rust 高约 1 像素。桌面宽度限制为 400。保留源码指定的等宽字体，浏览器中 K 的示例链接字距略宽。
- 预览接口核对链接及邀请码内容、模拟拒绝和成功回执，未写入系统剪贴板。K 测试检查等待期间的重复提交、失败重试、60 毫秒时的文字交叠和宽度变化、成功回执后 1.9 秒复位。另逐个解析 62 个共享图标并断言有绘制顶点。

## icon-morph

- [Rust 控件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/icon_morph.rs) · [图标绘制](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/glyph.rs#L1100-L1298) · [K 控件](../../registry/components/icon_morph.k) · [K 绘制](../../registry/primitives/glyph.k) · [测试](../../tests/morph_test.k)
- 390 × 560 深色预览中，两版第一格左上角约 (67, 20)，单格 124.5，间距 8。八格排为两列。对照日月切换、铃铛反切、播放状态和爱心计数 128 → 129。复制示例等待剪贴板回执。
- 对 40 毫秒后的反切采样，检查颜色从中间值继续。爱心轨迹按 80 点采样，外圈和 7 粒点在过渡后消失。测试还覆盖受控请求、外部设置和普通自定义图标对。非内置形变对使用淡入淡出。

## confirm-morph

- [Rust 控件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/confirm_morph.rs#L184-L405) · [原版示例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story.rs#L877-L994) · [K 控件](../../registry/components/confirm_morph.k) · [测试](../../tests/morph_test.k)
- 760 × 520 时项目名与按钮同排，触发区约 (340, 212)，146 × 36。390 宽改为上下排列，按钮中心约 (195, 246)。检查宽度弹簧、取消与确认按钮分时出现、提交中的转圈、过期后按钮禁用和还原入口换行。
- 预览实测长按删除、还原、倒计时和 Esc 取消。独立测试覆盖移出后回退、6 秒后收起、长按 1 秒、倒计时 2.999 秒取消与 3 秒触发、5 秒后撤销过期。请求未返回时保持等待，失败重试会更换编号，迟到回执无效。示例用 800 毫秒模拟业务回执。

## hold-to-confirm

- [Rust 控件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/hold_to_confirm.rs#L107-L353) · [原版测试](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/collections.rs#L688-L711) · [K 控件](../../registry/components/hold_to_confirm.k) · [测试](../../tests/morph_test.k)
- 390 × 520 两版按钮均约 (116, 219)，158 × 44，提示行中心约 y = 289。浏览器查看 Rust 指针长按完成、K 指针短按回弹、空格长按完成和还原。图标笔画与文字基线仍有细微差别。
- 使用实际时钟控制填充进度。按下缩到 97%，松开回弹，快速重按从当前可见进度继续。测试对照 23 和 25 像素移出、回到按钮、失焦、1.199 秒松手和 1.2 秒按满。减少动效保留长按时限。完成后只在一帧返回 true，恢复前可读取 confirmed。另检查完成后第 75 毫秒的宽度和文字交叠。

## theme-switch

- [Rust 控件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/theme_switch.rs#L84-L209) · [四种示例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story.rs#L1078-L1130) · [宿主测试](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/tests.rs#L15-L49) · [K 控件](../../registry/components/theme_switch.k) · [K 测试](../../tests/theme_switch_test.k)
- 390 × 220 英文预览按钮的实测触发范围约为 (123.4, 92)，143.2 × 36。纯图标入口为 38 × 38。宿主接收下一主题、模式和窗口坐标，决定应用时机。四种模式都测试了指针与回车激活、焦点、独立预览、宿主回执和减少动效。
- 两版浏览器中观察 Reveal 从左边开始覆盖。K 测试在 380 毫秒的 10% 处检查遮罩宽度。文档页实测拖出取消保持原来的浅色，随后按回车切到深色。反向切换在当前图标位置重新定向。网站由 [浏览器适配器](../../apps/web/www/preview.js) 转换触发坐标，[页面宿主](../../website/client/site.js) 管理整页遮罩。

## theme-switch-eclipse

- [K 入口](../../registry/components/theme_switch_eclipse.k) · [共享过渡](../../registry/components/theme_switch.k) · [测试](../../tests/theme_switch_test.k)
- 在独立文档页验证深浅切换。390 × 220 独立示例按 96 段椭圆计算，纵半径为高度的 1.1 倍。测试采样 43 毫秒时的最右顶点及 430 毫秒后结束状态，验证宿主收到 eclipse 和同一按钮的坐标。

## theme-switch-split

- [K 入口](../../registry/components/theme_switch_split.k) · [共享过渡](../../registry/components/theme_switch.k) · [测试](../../tests/theme_switch_test.k)
- 独立文档页实测深转浅。390 × 220 时对照水平中线 y = 110，测试在 39 毫秒采样遮罩起点和高度，检查上下对称、390 毫秒结束及 split 请求。

## theme-switch-rise

- [K 入口](../../registry/components/theme_switch_rise.k) · [共享过渡](../../registry/components/theme_switch.k) · [测试](../../tests/theme_switch_test.k)
- 独立文档页实测浅转深。390 × 220 时测量 36 毫秒处遮罩的纵坐标与高度，两者之和等于底边 220。检查 360 毫秒结束及 rise 请求。三个独立变体的几何中间值均来自 K 测试时钟，浏览器检查覆盖页面实际切换结果。
