# 菜单与手势逐项核对

对照 [Rust MenuCore](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/menu.rs#L232-L801) 和 [原版示例与交互测试](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/collections.rs#L743-L799)。K 的 [共享菜单](../../registry/primitives/menu.k) 在弹层中绘制，键盘焦点留在面板，选项不逐个占用 Tab 顺序。保留项目规定的 8 像素圆角。以下坐标来自 390 × 520 英文深色预览，字体和图标的边缘仍有差异。

## dropdown-menu

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/dropdown_menu.rs#L87) · [K 实现](../../registry/components/dropdown_menu.k) · [键盘与动画测试](../../tests/menus_test.k)

- 浏览器对照中，触发按钮和 192 像素面板的右边都在 x 约 282。按钮高 36，面板间距 8，三行之间保留归档分隔线。打开时箭头旋转，面板位移和透明度随弹簧变化，行按 24 毫秒间隔入场。
- 在浏览器按 End 后归档高亮，回车后显示 Project archived，焦点回到按钮。K 测试在 50 毫秒采样标题变宽或缩短及面板过渡，另测八行菜单跳过禁用项、末项滚动可见、列表缩短和 Escape 退出。

## context-menu

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/context_menu.rs#L51) · [K 实现](../../registry/components/context_menu.k) · [复制和定位测试](../../tests/menus_test.k)

- 目标卡片宽 190，高约 107。在两版的 (278, 285) 右击，弹层都从 x 约 174 开始，宽 208，距右边 8。面板在指针附近淡入，三行依次出现，删除命令使用危险色。
- 浏览器 Escape 回到卡片后按 Shift+F10，面板改在卡片左侧内缩 12 的位置打开。测试还验证窗口改变尺寸时关闭、剪贴板等待期间不报成功、拒绝后显示重试提示。

## swipe-actions

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/swipe_actions.rs#L220-L520) · [K 实现](../../registry/components/swipe_actions.k) · [头像](../../registry/primitives/portraits.k) · [手势测试](../../tests/swipe_test.k)

- 两版列表都在 x 约 16、y 约 95 开始，宽 358，每行高 82，头像直径 38。首行菜单宽 192，右侧留 7。浏览器从菜单归档、撤销、再从 x 44 拖至 306，结果均为剩余 3 封。第二封左滑约 103 后展开两格，点击稍后处理，剩余 2 封且回执为 Snoozed。
- 8 像素方向锁，80 毫秒采样和 90 毫秒速度有效期，移动距离与松手速度共同决定展开和提交。测试覆盖纵向退出、取消、20 像素回差、快速反向、禁用整行提交、保留行和恢复。滑出和折叠使用 0.21、0.32 秒的弹簧参数。原版在收行时扩展最外侧按钮，即使点击稍后处理也可能短暂看到红色，回执仍保留实际选项。
- K 每实例支持 64 行，每侧至多 4 项。示例只处理本地数据。键盘从菜单移除后焦点转到下一项可用菜单。

## reactions

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/reactions.rs#L85-L451) · [K 实现](../../registry/components/reactions.k) · [KGPUI 断行](../../registry/engine/element.k) · [顺序、焦点和动画测试](../../tests/reactions_test.k)

- 390 和 760 像素宽度下，卡片分别宽 358 和 438，英文正文按原版断成五行和四行。KGPUI 决定段落的字素边界和换行位置。390 下首行按钮在 y 约 316，新增按钮上方的 262 × 74 工具栏不占正文空间。
- 浏览器选 Love，计数 26 变 27，新增的回应排在末尾，加号换到下一行。再点 Love 回到 26。K 测试从 End 和回车添加 Ship it，移除后焦点回加号。自定义数据按首次出现顺序展示，过滤未知和重复项，移除途中重选保留原位。
- 数字按增减方向在 18 像素高的槽内滚动 0.2 秒，图标弹起，宽度和右侧间距一起收放。60 毫秒采样时宽度仍在增加，图标比例大于 1。减少动态效果时直接到终态。每实例最多 16 个选项。

## user-menu

[原版账户菜单](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/user_menu.rs#L83-L470) · [原版宿主](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/collections.rs#L356-L428) · [K 实现](../../registry/components/user_menu.k) · [回调和手势测试](../../tests/account_test.k)

- 桌面 760 × 626 对照中，两版触发器中心都是 (380, 132)，展开面板从 (256, 160) 开始，宽 248。身份区高 62，操作行高 32。K 采用示例源码的桌面默认展开。本地 Rust WASM 初次加载时收起，点击后再比对面板。
- 手机 390 × 520 的头像中心在 (195, 313)，底部面板从 y 约 178 开始，遮罩铺满全宽。手柄高 22，命令行高 46，偏好按钮为 37 × 33。实际拖动 67 像素关闭。K 测试覆盖取消、恰好 48 像素回弹和超过阈值关闭。嵌入预览可使用宿主断点。
- 浏览器切换浅色后菜单保持打开。键盘左右键循环状态和外观，60 毫秒采样高亮位置。宿主同步外观不重复发事件。组件等候 finish_sign_out，测试确认两秒后仍在等待，失败可重试。示例在 649 毫秒重复点击时仍只提交一次，651 毫秒显示 Signed out。只模拟退出，不操作真实账户。
- 每个菜单最多 61 个自定义链接。头像可传 SVG 片段，未提供时从姓名提取首字。K 版未接入远程图片加载。
