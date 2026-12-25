<div id="k-by-example"></div>

# K 语言零基础入门教程

不管你以前从未写过一行代码，还是只接触过一点点表格公式或脚本，这篇教程都是专门为你写的。

在这里，我们不拽晦涩的底层术语，也不要求你学过 C、C++ 或 Rust。你只需要一台电脑、一个普通的文本编辑器，跟着下面的 12 节小课边看边试——花上半天时间，你就能从打印第一句问候语开始，一步步写出一个真正好用的命令行小工具。

> **阅读路线建议**
> - **零基础或刚接触编程的朋友**：请直接从 **第 1 课** 按顺序往下读。文中每一段完整代码都可以原样复制下来直接运行。
> - **已有 C++ / Rust / Go 经验的开发者**：如果你想在 10 分钟内了解 K 的数据栈内存模型与系统级特性差异，可以先看 [10 分钟快速上手](quickstart.md) 或 [C++ 与 Rust 开发者迁移指南](cpp_rust_guide.md)，也可以直接翻到本文末的 [第 12 课：进阶导读](#第-12-课进阶导读为什么-k-又快又省心)。

---

<div id="2-running-something"></div>

## 第 1 课：准备环境与第一个程序（3 分钟跑起来）

学编程最让人开心的一刻，就是亲手写下几行字，按下回车，看到电脑乖乖照着你的意思运行起来。我们先把工具装好，马上体验这一刻。

### 1.1 一行命令安装 K

首先打开电脑自带的**终端（命令行窗口）**：

- **macOS**：按 `Command + 空格`，输入 `Terminal`（终端）并回车。
- **Windows**：按 `Win` 键，输入 `PowerShell` 并回车。
- **Linux**：打开你常用的系统终端。

把下面对应系统的命令复制进终端，按下回车即可自动完成安装：

**macOS / Linux：**

```bash
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | bash
```

**Windows (PowerShell)：**

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

安装完成后，重新打开一个终端窗口，输入下面这行命令检查是否就绪：

```bash
k --version
```

只要屏幕打印出类似 `k v0.1.0...` 的版本号，就说明 K 编译器已经在你的电脑里准备就绪了！

### 1.2 写下你的第一个程序

在桌面上（或任意新建的练习文件夹里）用记事本、VS Code 或任何纯文本编辑器新建一个文件，取名为 **`hello.k`**（后缀 `.k` 代表这是一份 K 语言源码文件），在里面输入下面这 3 行代码并保存：

```klang
fn main() {
    print("你好，K 语言！");
}
```

接着在终端里进入这个文件夹，输入：

```bash
k hello.k
```

你会立刻在屏幕上看到输出：

```text
你好，K 语言！
```

恭喜你！你已经成功运行了人生中第一个 K 程序。我们来逐行拆解刚才这短短 3 行代码分别是什么意思：

1. **`fn main() { ... }`**：`fn` 是英文 *function*（函数）的缩写，`main` 是“主入口”的意思。你可以把 `fn main()` 想象成一栋房子的**正门**——电脑每次运行你的程序，都会自动找到这扇门，从左花括号 `{` 开始，一行一行往下执行，直到遇见右花括号 `}` 结束。
2. **`print("你好，K 语言！");`**：`print` 的意思是“打印到屏幕上”。被双引号 `" "` 包住的文字叫做**字符串**，电脑会把引号里的字原封不动地显示出来。
3. **行尾的分号 `;`**：就像中文里写完一句话要画句号一样，K 语言里每写完一条执行指令，就在末尾加一个英文分号 `;`，告诉电脑“这句话说完了”。

> **新手小贴士：千万留神中英文标点！**
> 写代码时，除了双引号 `"..."` 里面的中文内容和 `//` 后面的中文备注外，所有的括号 `()` `{}`、双引号 `""`、逗号 `,` 和分号 `;` **都必须切换成英文半角输入法**。如果不小心打成了中文全角分号 `；` 或中文引号 `“”`，电脑就会认不出来哦。

### 1.3 打印数字、算式与写备注（注释）

`print` 非常聪明，它不仅能打印文字，还能直接打印数字、算术结果，甚至把好几样东西拼在同一行里输出——只要用英文逗号 `,` 隔开就行：

```klang
// 双斜杠后面的内容叫“注释”，是写给我们自己看的笔记，电脑会自动忽略它
fn main() {
    print("今年是 ", 2026, " 年");
    print("买 3 杯奶茶共花费：", 18 * 3, " 元");
    print("100 大于 60 吗？答案是：", 100 > 60);
}
```

保存并运行 `k hello.k`，输出如下：

```text
今年是 2026 年
买 3 杯奶茶共花费：54 元
100 大于 60 吗？答案是：true
```

看到 `//` 了吗？在任何一行的 `//` 后面写字，电脑在运行时都会直接跳过。养成给关键代码写简短注释的习惯，过几个月回头看自己的代码也能一眼看懂。

### 1.4 边写边试 vs 打包成独立软件

平时学习时，你只需要记住 `k` 命令的三种常用姿势：

| 命令写法 | 它是干什么的 | 什么时候用 |
| --- | --- | --- |
| `k hello.k` | 在内存里瞬间编译并直接运行（不产生多余文件） | **平时学习和测试代码时最常用** |
| `k check hello.k` | 只检查代码有没有写错，不实际运行 | 快速排查拼写或类型错误 |
| `k build -O3 hello.k` | 生成一个独立的原生可执行程序（`hello` 或 `hello.exe`） | 写好了工具，想发给别人直接运行 |

---

<div id="3-familiar-syntax"></div>

## 第 2 课：变量与基本数据类型（把数据存进收纳盒）

如果程序只能算写死的数字，那就和普通计算器没区别了。想让程序记住“用户名叫什么”、“当前得了多少分”，我们就需要**变量**。

你可以把变量想象成**贴了名字标签的收纳盒**：把数据放进去，以后只要喊盒子的名字，就能随时取出里面的东西。

### 2.1 不变的 `let` 与可变的 `var`

在 K 语言里，准备盒子有两个关键词：**`let`** 和 **`var`**。

- **`let`（贴了封条的盒子，推荐平时优先用）**：一旦把数据放进去，就不能再换成别的值了。比如一个人的出生年份、一节课的时长，用 `let` 保护起来，后面代码写长了也绝不会手滑改乱。
- **`var`（随时能换内容的盒子）**：当这个数字确实需要不断变化时（比如游戏里的金币数、生命值、倒计时），就用 `var`。

把下面的代码放进文件运行试试：

```klang
fn main() {
    let player_name = "林晓";   // 名字固定不变，用 let
    var coins = 10;             // 金币会增减，用 var

    print(player_name, " 初始金币：", coins);

    coins = coins + 5;          // 捡到 5 枚金币，重新放回盒子里
    coins += 20;                // `coins += 20` 是 `coins = coins + 20` 的简写
    coins -= 8;                 // 花掉 8 枚金币
    coins++;                    // `coins++` 表示加 1

    print("现在的金币数：", coins);
}
```

运行结果：

```text
林晓 初始金币：10
现在的金币数：28
```

注意看代码里的单个等号 `=`：在编程里，**`=` 不读作“等于”，而读作“把右边算出来的结果放进左边的盒子里”**。

### 2.2 四种天天见面的数据类型

盒子装的东西有不同种类，这在编程里叫做**数据类型（Type）**。刚入门时，你只需要认识这四位老朋友：

| 类型分类 | K 语言写法 | 例子 | 通俗解释 |
| --- | --- | --- | --- |
| **整数** | `i64`（默认）、`i32`、`u8` | `42`、`-10`、`0` | 没有小数点的数。不注明时默认是范围极大的 64 位整数 `i64`；`u8` 专门装 `0` 到 `255` 的小数字（1 个字节） |
| **小数（浮点数）** | `f64`（默认）、`f32` | `3.14`、`0.75` | 带小数点的数字，算折扣、身高、坐标时用它 |
| **布尔值（真假）** | `bool` | `true`、`false` | 只有两个值：`true` 代表“真/成立”，`false` 代表“假/不成立” |
| **文字（字符串）** | `const u8[:]` 等 | `"你好"`、`"K"` | 用英文双引号包起来的一串文字 |

你可能会好奇：*“刚才写 `let coins = 10;` 的时候，我并没有写 `i64` 呀？”*

这是因为 K 拥有**自动类型推断**：看到 `10` 它就知道是整数，看到 `0.75` 就知道是小数，不用你每次啰嗦。只有当你特别想指定盒子规格时，才需要在变量名后面加个冒号写出来，比如 `var hp: i32 = 100;`。

### 2.3 加减乘除与两个防踩坑细节

我们来试试常用的数学运算和大小比较：

```klang
fn main() {
    let a = 7;
    let b = 2;

    print("加法：", a + b);
    print("减法：", a - b);
    print("乘法：", a * b);
    print("整数相除：", a / b);               // 注意：整数除以整数，小数部分会被直接舍去！
    print("求余数：", a % b);                 // 7 除以 2 商 3 余 1

    // 想算出精确的小数 3.5？用 `as f64` 把其中一个整数转成小数再除即可：
    let exact = (a as f64) / b;
    print("精确小数相除：", exact);

    // 比较大小会算出 true（真）或 false（假）
    print("a 等于 7 吗？", a == 7);           // 判断相等要用两个等号 ==
    print("a 不等于 b 吗？", a != b);
}
```

运行结果：

```text
加法：9
减法：5
乘法：14
整数相除：3
求余数：1
精确小数相除：3.5
a 等于 7 吗？true
a 不等于 b 吗？true
```

> **新手小贴士：记住这两个小细节，少走 90% 弯路**
> 1. **`=` 和 `==` 别搞混**：一个等号 `=` 是往变量里放东西；**两个等号 `==` 才是问电脑“左右两边相等吗？”**。
> 2. **整数相除只留整数**：`7 / 2` 得到的是 `3` 而不是 `3.5`。需要保留小数时，写 `7.0 / 2.0`，或者对变量写 `(a as f64) / b`（`as` 就是“转换成某种类型”的意思）。另外，K 的求余数 `%` 非常贴心，哪怕对负数求余（比如 `-7 % 3` 得到 `2`）结果也永远不会是负数。

---

## 第 3 课：条件判断（让程序学会看情况做决定）

现实生活里到处是“如果……否则……”：如果下雨就带伞，否则直接出门；如果满 100 元就免运费，否则加收 8 元。教电脑做决定的语法就叫**条件判断**。

### 3.1 `if`、`else if` 与 `else`

在 K 语言里，条件直接写在 `if` 后面（不需要加圆括号），要执行的动作写在花括号 `{ }` 里：

```klang
fn main() {
    let temp = 28;
    let is_raining = false;

    if temp >= 30 {
        print("天气炎热，记得开空调");
    } else if temp >= 20 {
        print("温度舒适，适合出门散步");
    } else {
        print("天气转凉，多穿件外套");
    }

    // `&&` 表示“并且”（两边都得成立），`||` 表示“或者”（一边成立即可），`!` 表示“取反”
    if temp >= 20 && !is_raining {
        print("既暖和又没下雨，出发去野餐吧！");
    }
}
```

运行结果：

```text
温度舒适，适合出门散步
既暖和又没下雨，出发去野餐吧！
```

这里用到了三个常用的逻辑连接词，和说话完全一样好记：
- **`&&`（并且）**：左边成立 **并且** 右边也成立，整体才算 `true`。
- **`||`（或者）**：左边成立 **或者** 右边成立（哪怕只占一样），整体就算 `true`。
- **`!`（不 / 取反）**：把 `true` 变成 `false`，把 `false` 变成 `true`（所以 `!is_raining` 就是“没在下雨”）。

### 3.2 直接算出结果的 `if` 表达式

很多时候，我们判断条件只是为了挑一个结果存进变量里。在 K 语言里，`if ... else ...` 本身就能直接产出一个值，一行就能写完，干净又直观：

```klang
fn main() {
    let order_amount = 85;
    let shipping_fee = if order_amount >= 99 { 0 } else { 8 };
    let tip = if shipping_fee == 0 { "已享包邮" } else { "含基础运费" };

    print("商品金额：", order_amount, " 元，运费：", shipping_fee, " 元（", tip, "）");
}
```

运行结果：

```text
商品金额：85 元，运费：8 元（含基础运费）
```

注意看 `{ 0 }` 和 `{ 8 }` 里面**没有写分号**——在 K 语言的花括号里，最后一项不带分号的式子，就是这个代码块交出来的结果。

<div id="match-and-match-written-as-functions"></div>

### 3.3 多选一利器：`match` 模式匹配

当情况有四五种甚至更多时，写一长串 `else if` 容易看花眼。这时用 **`match`**（匹配）就像查对照表一样一目了然：

```klang
fn main() {
    let day = 6;
    let plan = match day {
        1..6 => "工作日：专心搬砖学习",
        6, 7 => "周末：睡个懒觉去逛公园",
        _    => "无效的星期数字",
    };
    print("周 ", day, " 安排：", plan);

    let score = 86;
    let level = match score {
        90..101 => "优秀",
        75..90  => "良好",
        60..75  => "及格",
        0..60   => "需要加油",
        _       => "分数超出范围",
    };
    print(score, " 分评定为：", level);
}
```

运行结果：

```text
周 6 安排：周末：睡个懒觉去逛公园
86 分评定为：良好
```

读懂 `match` 只需记住三点：
- **`1..6` 是“左闭右开”范围**：包含左边的 `1`，但**不包含**右边的 `6`（也就是 `1, 2, 3, 4, 5`）。所以上面要包含 `100` 分时写的是 `90..101`。
- **`6, 7 => ...`**：用逗号可以把好几个条件合并到同一个分支。
- **下划线 `_`**：代表“除上面列出的情况以外的所有其他情况”，放在最后兜底。

### 3.4 提前把关的“门卫”：`guard`

平时去电影院看电影，检票员会在门口先看一眼“有票吗？没票请先去买票”，而不会让你走过长长的走廊到了座位上才检查。K 语言专门提供了一个叫 **`guard`（守卫）** 的语法来做这种前置检查：

```klang
fn check_in(age: i64, has_ticket: bool) {
    guard has_ticket else {
        print("拦下：请先购买门票后再入场");
        return;
    }
    guard age >= 12 else {
        print("拦下：本项目需年满 12 周岁");
        return;
    }

    // 走到这里的，一定既有票又满 12 岁，主逻辑平铺直叙，不用一层套一层缩进！
    print("检票通过，祝您游玩愉快！");
}

fn main() {
    check_in(15, false);
    check_in(10, true);
    check_in(18, true);
}
```

运行结果：

```text
拦下：请先购买门票后再入场
拦下：本项目需年满 12 周岁
检票通过，祝您游玩愉快！
```

`guard 条件 else { 离开动作 }` 的读法就是：“**必须确保条件成立，否则就执行 `else` 里的代码离开**”。用习惯之后，你的代码会永远保持清爽平整。

---

## 第 4 课：循环（让电脑不知疲倦地重复干活）

电脑最擅长的事情，就是一秒钟重复做几千万次枯燥的工作而不喊累。在 K 语言里，指挥电脑重复干活主要靠 **`for`** 和 **`while`**。

### 4.1 按次数或数字范围循环：`for`

想让一段代码重复执行固定次数，用 `for` 最简单：

```klang
fn main() {
    // 写法 1：`for i in 3` 会让 i 依次取 0、1、2（共执行 3 次）
    for i in 3 {
        print("拍手第 ", i + 1, " 下");
    }

    // 写法 2：`for n in 1..101` 会让 n 依次取 1 到 100（记住不包含右边的 101）
    var sum = 0;
    for n in 1..101 {
        sum += n;
    }
    print("从 1 加到 100 的总和是：", sum);
}
```

运行结果：

```text
拍手第 1 下
拍手第 2 下
拍手第 3 下
从 1 加到 100 的总和是：5050
```

> **新手小贴士：为什么编程里总是从 `0` 开始数数？**
> 当你写 `for i in 3` 时，`i` 依次拿到的是 `0`、`1`、`2`，刚好满 3 次。因为在计算机里，“第 0 号位置”代表“距离起点偏移 0 步”。后面第 6 课学列表时你会发现，列表的第一个元素也是 `list[0]`——适应两分钟就会觉得非常自然。

### 4.2 按条件循环：`while` 与跳出控制（`break` / `continue`）

有时候我们事先不知道要循环多少次，只知道“只要还没攒够钱，就继续每周存钱”。这种“只要条件成立就一直循环”的场景用 **`while`**：

```klang
fn main() {
    var saved = 0;
    var week = 0;

    while saved < 100 {
        week += 1;
        if week == 3 {
            print("第 3 周买书花光了零花钱，这周跳过不存");
            continue;   // `continue`：立刻跳过本周剩下的代码，直接进入下一周
        }
        saved += 35;
        print("第 ", week, " 周存完后，存钱罐里有：", saved, " 元");
    }

    // 如果想写一个靠内部判断来喊停的循环，可以用 `loop` 搭配 `break`：
    var countdown = 3;
    loop {
        print("倒计时：", countdown);
        countdown -= 1;
        if countdown == 0 {
            print("发射！");
            break;      // `break`：立刻打破并结束整个循环
        }
    }
}
```

运行结果：

```text
第 1 周存完后，存钱罐里有：35 元
第 2 周存完后，存钱罐里有：70 元
第 3 周买书花光了零花钱，这周跳过不存
第 4 周存完后，存钱罐里有：105 元
倒计时：3
倒计时：2
倒计时：1
发射！
```

---

## 第 5 课：函数（把常用功能打包成积木）

想象你在做一台自动咖啡机：你不想每次喝咖啡都从头组装加热管和水泵，而是希望按一下“做拿铁”按钮，投进咖啡豆和牛奶，机器就吐出一杯热拿铁。

在编程里，**函数（Function）** 就是这样一台打包好的小机器：接收你给的原料（**参数**），干完活后交出成品（**返回值**）。

### 5.1 定义和调用自己的函数

用 `fn` 就能定义一个新函数。参数写在圆括号里，返回值的类型写在箭头 `->` 后面：

```klang
// 接收长和宽两个小数，算出长方形面积并返回
fn rect_area(width: f64, height: f64) -> f64 {
    return width * height;
}

// 如果函数只负责干活（比如打印一句话），不需要交回结果，就省略 `-> 类型`
fn say_welcome(name: const u8[:]) {
    print("欢迎光临，", name, "！");
}

fn main() {
    say_welcome("阿泽");

    let room1 = rect_area(3.5, 4.0);
    let room2 = rect_area(5.0, 2.5);
    print("两间卧室总面积：", room1 + room2, " 平方米");
}
```

运行结果：

```text
欢迎光临，阿泽！
两间卧室总面积：26.5 平方米
```

小窍门：如果函数最后一行就是要返回的结果，连 `return` 和分号都可以省略，比如直接写成 `fn add(a: i64, b: i64) -> i64 { a + b }`，非常简练。

### 5.2 给参数设置默认值

如果某个参数在大多数时候都是同一个值（比如买饮品默认买 1 杯、默认正常冰），可以在定义函数时用 `= 默认值` 写好。调用时如果满意默认值，就可以省掉不填：

```klang
fn calc_total(unit_price: f64, count: i64 = 1, discount: f64 = 1.0) -> f64 {
    (unit_price * count) * discount
}

fn main() {
    print("单买一杯原价：", calc_total(20.0));
    print("买三杯原价：", calc_total(20.0, 3));
    print("买三杯打八折：", calc_total(20.0, 3, 0.8));
}
```

运行结果：

```text
单买一杯原价：20.0
买三杯原价：60.0
买三杯打八折：48.0
```

### 5.3 一次返回两个结果

很多语言的函数一次只能返回一个值，想同时告诉调用方“算出来是多少”和“有没有出错”非常麻烦。而在 K 语言里，函数天生就能用逗号并排返回多个结果：

```klang
// 返回商和“是否计算成功”两个结果
fn safe_divide(a: i64, b: i64) -> i64, bool {
    if b == 0 {
        return 0, false;    // 除数不能为 0，返回 false 表示失败
    }
    return a / b, true;
}

fn main() {
    let ans1, ok1 = safe_divide(20, 4);
    print("20 / 4 -> 成功：", ok1, "，结果：", ans1);

    let ans2, ok2 = safe_divide(20, 0);
    if !ok2 {
        print("20 / 0 -> 被安全拦截，除数不能是 0！");
    }
}
```

运行结果：

```text
20 / 4 -> 成功：true，结果：5
20 / 0 -> 被安全拦截，除数不能是 0！
```

<div id="13-generics-and-blocks-that-disappear"></div>

### 5.4 万能模板函数与超顺手的“点号调用”

K 语言的函数还有两个让新手倍感轻松的设计：

1. **不标参数类型，自动变成“万能函数”（泛型）**：比如你想写一个“挑出两个数里较大那个”的函数，如果参数不写类型 `fn bigger(a, b)`，那么传整数给它就能比整数，传小数给它就能比小数！
2. **`x.f(y)` 完全等价于 `f(x, y)`**：在 K 里没有复杂的“面向对象类方法”概念。任何普通函数，你都可以把第一个参数提到前面加个点 `.` 来调用，怎么顺嘴怎么写！

试着运行下面这段代码体会一下：

```klang
// 不写参数类型：整数、小数都能用
fn bigger(a, b) {
    if a > b { a } else { b }
}

fn double_num(n: i64) -> i64 {
    n * 2
}

fn main() {
    print("较大的整数：", bigger(12, 99));
    print("较大的小数：", bigger(3.14, 2.71));

    // 下面这两种调用方式 100% 等价！
    print("普通写法：", double_num(21));
    print("点号写法：", 21.double_num());
}
```

运行结果：

```text
较大的整数：99
较大的小数：3.14
普通写法：42
点号写法：42
```

记住这个小秘密：下一课你会频繁见到 `scores.push(95)`、`scores.sort()`，它们并不是什么神秘魔法，其实就是调用了 `push(scores, 95)` 和 `sort(scores)` 而已！

---

<div id="5-the-array-family"></div>

## 第 6 课：列表（数组）与切片（管理一排整齐的数据）

如果要记录全班 40 个人的成绩，总不能起 `score1`、`score2`……一直起到 `score40` 吧？把一排同类型的数据整整齐齐装进一个长条盒子里，就是**数组（Array，日常也常叫列表）**。

### 6.1 固定列表 vs 可以自由变长的列表（`T[>..]`）

在 K 语言里，最常用的列表只有下面几种，看括号里的符号就能一眼认出它的脾气：

| 写法（假设装整数 `i64`） | 它的特点 | 怎么记最简单 |
| --- | --- | --- |
| `i64[3]` | **固定长度**：永远只装 3 个元素，不多不少 | 方括号里直接写死格子数 |
| **`i64[>..]`** | **只增列表（日常最常用！）**：可以从空列表开始，用 `.push()` 源源不断往右追加新元素 | 把 **`>`** 看成向右生长的箭头 |
| `i64[>..<]` | **可增可减列表**：既能 `.push()` 往末尾加，也能 `.pop()` 从末尾弹出拿走 | 左右都有箭头，像叠盘子能放也能拿 |
| `i64[..8]` | **小容量内联列表**：最多装 8 个元素，常放在结构体卡片内部 | 上限封死在 8 格以内 |

我们马上动手试试最常用的只增列表 `i64[>..]` 和进出栈 `i64[>..<]`：

```klang
fn main() {
    // 1. 固定长度列表
    var top3: i64[3] = [98, 95, 91];
    print("第一名分数：", top3[0]);     // 记住：第一个元素编号是 0！

    // 2. 日常主力：可以不断往后追加的列表 `[>..]`
    var scores: i64[>..] = [];
    scores.push(78);
    scores.push(88);
    scores.push(96);
    print("成绩列表：", scores, "，共有 ", scores.len, " 门课");

    // 3. 像叠盘子一样后进先出的列表 `[>..<]`
    var plates: i64[>..<] = [];
    plates.push(101);
    plates.push(102);
    let last_plate = plates.pop();     // 拿走最末尾放进去的 102
    print("拿走盘子 ", last_plate, " 后，还剩：", plates);
}
```

运行结果：

```text
第一名分数：98
成绩列表：[78, 88, 96]，共有 3 门课
拿走盘子 102 后，还剩：[101]
```

### 6.2 遍历列表，以及原地修改列表元素（引用 `&`）

想把列表里的元素挨个看一遍，直接用 `for` 循环就行。如果你想在循环里**直接修改列表里原本的元素**，只需要在循环变量前加一个 **`&`** 符号：

```klang
fn main() {
    var prices: i64[>..] = [100, 200, 300];

    // 普通遍历：同时拿到元素值 `p` 和它的位置序号 `i`
    for p, i in prices {
        print("第 ", i, " 号商品原价：", p);
    }

    // 加 `&` 遍历：拿到的是“原件”而不是“复印件”，修改它会直接改掉列表里的内容！
    for &p in prices {
        p -= 20;    // 每件商品立减 20 元
    }
    print("全员立减后的价格：", prices);
}
```

运行结果：

```text
第 0 号商品原价：100
第 1 号商品原价：200
第 2 号商品原价：300
全员立减后的价格：[80, 180, 280]
```

> **秒懂 `&`（引用）：复印件 vs 原件**
> - 不带 `&`（`for p in prices`）：电脑把元素**复印**了一份交给你，你在纸上涂改不影响列表里的原件。
> - 带上 `&`（`for &p in prices` 或函数参数 `x: i64&`）：电脑让你直接摸到列表里的**原件本身**，改它就是改原件！而且在 K 语言里，编译器会自动保护所有引用，绝不会让你摸到已经失效的内存。

<div id="7-slices-that-cannot-dangle"></div>

### 6.3 切片（`T[:]`）：不抄写数据的“透明取景框”

假设你有一排 10 个数字，只想看中间 3 个，或者想写一个求和函数同时支持 `i64[3]`、`i64[>..]` 和 `i64[..8]` 怎么办？

答案是用**切片（Slice，写作 `T[:]`）**。切片就像拿一个透明取景框框住原列表的一段——它不花时间抄写数据，只是透过窗口看原列表：

```klang
// 参数写成切片 `i64[:]`，任何种类的整数列表、甚至列表的一小段都能传进来！
fn sum_all(xs: i64[:]) -> i64 {
    var total = 0;
    for x in xs {
        total += x;
    }
    return total;
}

fn main() {
    let fixed: i64[4] = [10, 20, 30, 40];
    var grow: i64[>..] = [1, 2, 3, 4, 5];

    let middle = grow[1..4];    // 取位置 1、2、3（即 [2, 3, 4]）
    let last_two = grow[^2..];  // `^2` 表示从末尾倒数第 2 个一直取到结尾（即 [4, 5]）

    print("中间一段：", middle, "，和为：", sum_all(middle));
    print("最后两个：", last_two, "，和为：", sum_all(last_two));
    print("固定列表总和：", sum_all(fixed));
    print("可增列表总和：", sum_all(grow));
}
```

运行结果：

```text
中间一段：[2, 3, 4]，和为：9
最后两个：[4, 5]，和为：9
固定列表总和：100
可增列表总和：15
```

**黄金习惯**：以后只要你写的函数只是读取列表（或原地改元素而不增删长度），就把参数类型写成 `T[:]`，这样你的函数在任何列表上都能通用！

### 6.4 标准库列表百宝箱：排序、筛选与转换（`import std;`）

在文件最上方写一句 **`import std;`**，就能打开 K 自带的标准工具箱，一行代码完成排序、挑数据和批量换算：

```klang
import std;

fn main() {
    var nums: i64[>..] = [45, 92, 60, 18, 85];

    // 1. 从小到大原地排序
    nums.sort();
    print("从小到大排序：", nums);

    // 2. 筛选出大于等于 60 的数字（花括号里的 `it` 代表当前检查的那个元素）
    let passed = nums.filter() { it >= 60 };
    print("及格的分数：", passed);

    // 3. 把每个及格分数都加上 5 分平时分，生成新列表
    let boosted = passed.map() { it + 5 };
    print("加平时分后：", boosted);
}
```

运行结果：

```text
从小到大排序：[18, 45, 60, 85, 92]
及格的分数：[60, 85, 92]
加平时分后：[65, 90, 97]
```

---

<div id="6-strings-are-byte-arrays"></div>

## 第 7 课：文字与字符串处理（拼接、切分与转数字）

在电脑内部，无论是英文字母 `'A'`、数字字符 `'9'` 还是 UTF-8 编码的汉字 `'好'`，全都是用一串 `0~255` 的字节（`u8`）按顺序拼出来的。

所以 K 语言没有发明一套繁琐的新字符串语法——**在 K 里，字符串就是字节列表（`u8` 数组）**！刚才第 6 课学的列表和切片本领，在文字上全都直接通用。

### 7.1 日常处理文字只需要记住这三招

你完全不用去管底层字节是怎么编码的，平时写程序只要记住下面这三种固定搭配就够用了：

1. **函数接收一段文字**：写 `const u8[:]`（只读文字切片，字符串字面量 `"你好"` 就是这个类型）。
2. **一句话快速拼出新文字**：用内置的 **`str(...)`**，括号里像 `print` 一样随便放文字和数字！
3. **分多步一点点拼出长文章**：建一个 `var out: u8[>..] = [];`，用 `out.append("...")` 或 `format(out, ...)` 往后追加。

看下面的例子，一眼就能掌握：

```klang
fn make_badge(name: const u8[:], id: i64) -> u8[>..] {
    // `str(...)` 会把括号里的所有内容拼成一段完整的新文字直接返回
    return str("[工牌 #", id, "] 姓名：", name);
}

fn main() {
    let badge = make_badge("苏晴", 108);
    print(badge);

    // 分多步拼接一段购物小票
    var receipt: u8[>..] = [];
    receipt.append("=== 购物小票 ===\n");   // `\n` 代表换行
    format(receipt, "商品：手冲咖啡 x ", 2, "\n");
    format(receipt, "合计：", 28 * 2, " 元");
    print(receipt);
}
```

运行结果：

```text
[工牌 #108] 姓名：苏晴
=== 购物小票 ===
商品：手冲咖啡 x 2
合计：56 元
```

### 7.2 整洁的多行文本（`"""`）

如果要写一段好几行的帮助说明或邮件模板，到处加 `\n` 太累了。用三个双引号 `"""` 包起来即可直接跨行书写，K 还会贴心地自动去掉和结尾 `"""` 对齐的缩进空格：

```klang
fn main() {
    let help_text = """
        欢迎使用记账小助手！
        可用命令：
          add   添加一笔支出
          list  查看本月账单
        """;
    print(help_text);
}
```

运行结果：

```text
欢迎使用记账小助手！
可用命令：
  add   添加一笔支出
  list  查看本月账单
```

### 7.3 去空格、切分文字与把文字变成数字（`import std;`）

处理用户输入或表格数据时，最常遇到的任务就是：“把两头多余的空格剪掉”、“按逗号把一句话拆成几段”、“把文字 `"42"` 变成真正能做加减法的数字 `42`”。导入 `std` 后，这几件事都有现成的顺手工具：

```klang
import std;

fn main() {
    // 1. `trim`：剪掉首尾多余的空格和换行
    let dirty = "   杭州西湖   \n";
    print("清洗后：[", trim(dirty), "]");

    // 2. `split`：按指定字符切分成一排小切片（零拷贝，速度极快！）
    let csv_line = "苹果,香蕉,橙子,葡萄";
    let fruits = split(csv_line, ',');
    print("一共切出 ", fruits.len, " 种水果，第 2 种是：", fruits[1]);

    // 3. `parse_int` / `parse_flt`：把文字解析成整数或小数，同时返回是否成功
    let num_text = "128";
    let n, ok = parse_int(num_text);
    if ok {
        print("文字转成数字后加 10：", n + 10);
    }
}
```

运行结果：

```text
清洗后：[杭州西湖]
一共切出 4 种水果，第 2 种是：香蕉
文字转成数字后加 10：138
```

---

<div id="8-nested-data-stays-inline"></div>

## 第 8 课：结构体与枚举（组装真实世界的事物）

到目前为止，一个变量只能零散地存一个数字或一段话。可现实生活里的一件商品，同时有“名称、单价、库存”；一笔外卖订单，同时处于“待接单、配送中、已送达”等状态之一。

**结构体（`struct`）** 和 **枚举（`enum`）** 就是帮你把零散数据组装成清晰模型的两件法宝。

### 8.1 结构体（`struct`）：把相关属性合成一张信息卡

用 `struct` 可以自己设计一张“信息卡模板”，里面包含哪几个字段、每个字段是什么类型，甚至可以给字段填好默认值：

```klang
// 定义一张“图书卡片”模板
struct Book {
    title: u8[..48],          // 书名：直接在卡片上预留最多 48 字节的文字栏
    price: f64,               // 价格
    in_stock: bool = true,    // 是否有货：默认填 true（有货）
}

// 可选技巧：写一个同名的 `format` 函数，告诉 `print` 怎么漂亮地打印 Book
fn format(out: u8[>..]&, b: Book) {
    let status = if b.in_stock { "有货" } else { "售罄" };
    format(out, "《", b.title, "》 ¥", b.price, " [", status, "]");
}

fn main() {
    // 创建两张具体的图书卡片（in_stock 有默认值，不填就自动是 true）
    var b1 = Book { title: "长安的荔枝", price: 45.0 };
    let b2 = Book { title: "三体", price: 59.0, in_stock: false };

    print(b1);
    print(b2);

    // 用点号 `.字段名` 随时读取或修改卡片里的某一项
    b1.price = 39.9;
    print("特价促销后：", b1);
}
```

运行结果：

```text
《长安的荔枝》 ¥45.0 [有货]
《三体》 ¥59.0 [售罄]
特价促销后：《长安的荔枝》 ¥39.9 [有货]
```

> **新手小贴士：为什么结构体里的短文字常写成 `u8[..48]`？**
> `u8[..48]` 的意思是“最多占 48 个字节的定长小格子”（一个汉字在 UTF-8 里占 3 个字节，48 字节足够装 16 个汉字或 48 个英文字母）。这样每张 `Book` 卡片的尺寸完全固定，装进列表 `Book[>..]` 后就能随时按编号 `books[0]` 读取或排序！如果文字长度完全没准（比如整篇日记），也可以写 `u8[]`。

<div id="9-enums-in-two-sizes"></div>

### 8.2 枚举（`enum`）：清晰表达“几种可能状态中的一种”

有些数据不是“同时拥有 A 和 B”，而是“**只能是 A、B、C 当中的某一种**”，而且不同情况还可能附带不同的信息。比如一个快递包裹：
- 要么是 **待发货（`Pending`）**（没有附加信息）；
- 要么是 **运输中（`Transit`）**（附带当前到达的城市名）；
- 要么是 **已签收（`Delivered`）**；
- 要么是 **派送异常（`Failed`）**（附带异常原因）。

用 **`enum`（枚举）** 搭配第 3 课学过的 **`match`**，写出来就像读自然语言一样严密：

```klang
enum Parcel {
    Pending,
    Transit { city: u8[..24] },
    Delivered,
    Failed { reason: u8[..48] },
}

fn show_parcel(p: Parcel) {
    match p {
        Pending      => print("包裹状态：商家正在打包"),
        Transit info => print("包裹状态：运输中，已到达 ", info.city),
        Delivered    => print("包裹状态：已由本人签收"),
        Failed err   => print("包裹状态：派送受阻（", err.reason, "）"),
    }
}

fn main() {
    var list: Parcel[>..] = [];
    list.push(Parcel.Pending);
    list.push(Parcel.Transit { city: "武汉转运中心" });
    list.push(Parcel.Failed { reason: "收件人电话无人接听" });
    list.push(Parcel.Delivered);

    for item in list {
        show_parcel(item);
    }
}
```

运行结果：

```text
包裹状态：商家正在打包
包裹状态：运输中，已到达 武汉转运中心
包裹状态：派送受阻（收件人电话无人接听）
包裹状态：已由本人签收
```

`enum` + `match` 最让人安心的地方在于**穷尽性检查**：假如以后你给 `Parcel` 新增了一种 `Returned`（已退回）状态，却忘了在 `show_parcel` 里处理它，K 编译器会立刻指出你漏了哪一种，绝不让半成品带病上线。

---

## 第 9 课：字典与文件读写（按键查表与保存数据）

学会了列表和结构体，我们再来解锁写实用工具必不可少的两项本领：**按名字秒查数据的字典**，以及**把结果真正保存到电脑硬盘文件里**。

### 9.1 字典（`dictionary`）：像查通讯录一样按名字找数据

在列表里找东西要从第 0 号挨个翻；而**字典（Dictionary，也叫哈希表）** 允许你给每条数据配一个“键（Key，比如菜名、单词、学号）”，一步就能查出对应的“值（Value，比如价格、次数、电话）”。

在文件开头加上 `import dictionary;` 即可使用：

```klang
import std;
import dictionary;

fn main() {
    // 创建一个“菜名 -> 价格（整数）”的字典
    var menu = dictionary<const u8[:], i64> {};
    menu.insert("牛肉面", 22);
    menu.insert("小笼包", 14);
    menu.insert("冰豆浆", 5);

    // 1. 按名字查找：`get` 找到时会返回结果，找不到时返回空（null）
    let noodle_price = menu.get("牛肉面");
    if noodle_price {
        print("查到了！牛肉面一碗 ", noodle_price, " 元");
    }

    let unknown = menu.get("佛跳墙");
    if !unknown {
        print("菜单里暂时没有佛跳墙");
    }

    // 2. 超实用的 `update`：统计一句话里每种水果各出现了几次
    let order_log = "草莓 蓝莓 草莓 芒果 草莓 蓝莓";
    var tally = dictionary<const u8[:], i64> {};
    each_split(order_log, ' ') {
        // 如果字典里还没有这个词，就先放入初始值 0，然后再执行 `it += 1`
        tally.update(it, 0) { it += 1; };
    };

    let straw = tally.get("草莓");
    if straw {
        print("共统计了 ", tally.count, " 种水果，其中草莓点了 ", straw, " 次");
    }
}
```

运行结果：

```text
查到了！牛肉面一碗 22 元
菜单里暂时没有佛跳墙
共统计了 3 种水果，其中草莓点了 3 次
```

### 9.2 读写本地文件与 `defer` 收尾好习惯（`import os;`）

想把程序生成的日记、账单写进硬盘，或者读取电脑上现成的 `.txt` / `.csv` 文件？只需在顶部加上 `import os;`：

```klang
import std;
import os;

fn main() {
    let path = "my_memo.txt";

    // `defer` 就像贴在门把手上的便签：无论 main 函数接下来怎么结束，
    // 在离开当前花括号之前，电脑都会自动执行这句清理临时文件的操作！
    defer delete_file(path);

    let memo_text = "今日待办：\n1. 学完 K 语言入门教程\n2. 动手写个小工具\n";
    if !write_file(path, memo_text) {
        print("写入文件失败！");
        return;
    }

    // 准备一个可增长的字节列表，把刚才写进硬盘的文件重新读回来
    var content: u8[>..] = [];
    if read_file(path, content) {
        print("成功从硬盘读回 ", content.len, " 字节内容：");
        print(trim(content));
    }
}
```

运行结果：

```text
成功从硬盘读回 72 字节内容：
今日待办：
1. 学完 K 语言入门教程
2. 动手写个小工具
```

留意上面的 **`defer`** 关键字：打开资源（比如创建临时文件、打开窗口或网络连接）后，紧跟着在下一行写 `defer 关闭动作;`，就再也不用担心后面提前 `return` 时忘记收尾清理了。

---

<div id="12-errors-and-return--from"></div>

## 第 10 课：从容应对错误，10 秒看懂编译器提示

新手写代码最怕两件事：一是程序运行时遇到脏数据突然崩溃，二是看到终端弹出一串英文报错就心里发慌。这一课帮你把这两只“纸老虎”彻底拆穿。

### 10.1 处理异常情况的三把钥匙

K 语言没有复杂的“异常捕获框架”，而是用三种非常直白的方式处理可能失败的操作：

1. **返回 `结果, bool`（前文已用过）**：比如 `let n, ok = parse_int(text);`，先看 `ok` 是不是 `true` 再往下走。
2. **可空引用 `T?`（找不到就给 `null`）**：比如在名单里找第一位满 18 岁的人，找到了就返回指向他的引用，找不到就返回 `null`。**K 编译器会强制你先写 `if person { ... }` 检查非空才能使用**，从根源上杜绝了困扰无数程序员的“空指针闪退”！
3. **跨层直达返回 `return ... from 外层函数名`**：当一个大任务拆成了好几层小函数，最里层的小函数发现第 2 行数据写错了，不用麻烦中间每一层函数帮忙传话，直接一句 `return ..., "错误原因" from 外层函数;` 就能一步退回总入口！

看下面这段清洗会员名单的例子，把这三把钥匙串起来感受一下：

```klang
import std;

struct Member {
    name: u8[..24],
    age: i64,
}

// 钥匙 2：`Member?`（末尾带问号）表示“可能找到一位成员，也可能返回 null”
fn find_first_adult(list: Member[:]) -> Member? {
    for &m in list {
        if m.age >= 18 { return m; }
    }
    return null;
}

// 里层小助手：解析单行文本。遇到脏数据时用 `return ... from load_members` 直接退回外层！
fn parse_member_line(line: const u8[:], line_no: i64) -> Member {
    let raw_name, raw_age, has_comma = split_once(line, ',');
    guard has_comma else {
        return [], str("第 ", line_no, " 行缺少英文逗号：", line) from load_members;
    }
    let age, ok = parse_int(trim(raw_age));
    guard ok && age >= 0 else {
        return [], str("第 ", line_no, " 行年龄不是有效数字：", trim(raw_age)) from load_members;
    }
    return Member { name: trim(raw_name), age: age };
}

// 外层入口：返回“成员列表”和“错误提示文字”（为空字符串 "" 代表完全成功）
fn load_members(text: const u8[:]) -> Member[>..], u8[] {
    var out: Member[>..] = [];
    var line_no = 0;
    each_split(text, '\n') {
        line_no += 1;
        let clean = trim(it);
        if clean.len > 0 {
            out.push(parse_member_line(clean, line_no));
        }
    };
    return out, "";
}

fn main() {
    let good_csv = "小宇, 15\n林芝, 22\n周航, 19";
    let list, err1 = load_members(good_csv);
    if err1.len == 0 {
        let adult = find_first_adult(list);
        if adult {
            print("导入成功！第一位成年成员是：", adult.name, "（", adult.age, " 岁）");
        }
    }

    let bad_csv = "小宇, 15\n林芝, 二十二";
    let _, err2 = load_members(bad_csv);
    if err2.len > 0 {
        print("温馨拦截脏数据 -> ", err2);
    }
}
```

运行结果：

```text
导入成功！第一位成年成员是：林芝（22 岁）
温馨拦截脏数据 -> 第 2 行年龄不是有效数字：二十二
```

看看 `parse_member_line` 有多干净：成功时它只管返回 `Member`，一旦遇到坏数据，`return ..., str(...) from load_members;` 直接替外层 `load_members` 交出错误报告！

### 10.2 别怕报错！10 秒读懂 K 编译器的贴心提示

只要写代码，不管是新手还是写了二十年的老程序员，每天都会写出拼写失误或类型小错。**编译报错不是电脑在批评你，而是贴身安全员在帮你提前排雷。**

假设我们故意写一段带错的小程序 `mistake.k`（用不可变的 `let` 定义了年龄，却在下一行强行修改它）：

```klang
fn main() {
    let age = 18;
    age = 19;  // error
}
```

运行 `k check mistake.k` 时，终端会给出这样三行提示：

```text
mistake.k:3: error: cannot assign to let age (§4.4)
    age = 19;
    ^~~~~~~~~
```

教你用 **“三步读法”** 10 秒修好它：
1. **先看最左边的定位 `mistake.k:3:`**：意思是问题出在 `mistake.k` 文件的**第 3 行**。
2. **再看底下的波浪线箭头 `^~~~~~~~~`**：它直接用手指着出问题的那句 `age = 19;`。
3. **最后看 `error:` 后面的原因**：`cannot assign to let age`（不能给 `let` 定义的常量 `age` 重新赋值）。哦！把第 2 行的 `let` 改成 `var`，立刻药到病除！

同理，如果你看到 `error: unknown function: trim`（不认识的函数 `trim`），八成只是忘了在文件第一行加上 `import std;`。

---

## 第 11 课：综合实战——动手做个“班级成绩单分析器”

现在，前 10 课的积木已经全部集齐了！我们来把变量、条件匹配、循环、函数、可增长列表、字符串切分、结构体和排序组合在一起，亲手写出一个完整的实用小程序：**班级成绩单分析器**。

### 11.1 项目目标

给程序输入一段原始的“姓名, 分数”文本记录，让它自动帮我们完成四件事：
1. 逐行清洗空格、检查格式是否合法，把数据装进 `Student` 结构体列表中；
2. 按分数**从高到低**自动排出名次；
3. 为每位同学评定等级（优秀 / 良好 / 及格 / 待提高）；
4. 统计总人数、及格人数与保留一位小数的全班平均分，打印出一份整洁的成绩报表。

### 11.2 完整可运行源码（`scores.k`）

新建文件 **`scores.k`**，输入以下完整代码（每一段用的都是你刚刚学过的语法！）：

```klang
import std;

struct Student {
    name: u8[..24],
    score: i64,
}

// 根据分数段返回等级标签
fn grade_label(score: i64) -> const u8[:] {
    match score {
        90..101 => "优秀",
        75..90  => "良好",
        60..75  => "及格",
        _       => "待提高",
    }
}

// 解析单行记录；如果格式不对，直接带着行号报错退回 parse_all
fn parse_student(line: const u8[:], line_no: i64) -> Student {
    let raw_name, raw_score, has_comma = split_once(line, ',');
    guard has_comma else {
        return [], str("第 ", line_no, " 行缺少逗号分隔") from parse_all;
    }
    let score, ok_num = parse_int(trim(raw_score));
    guard ok_num && score >= 0 && score <= 100 else {
        return [], str("第 ", line_no, " 行分数必须在 0 到 100 之间：", trim(raw_score)) from parse_all;
    }
    return Student { name: trim(raw_name), score: score };
}

// 解析整段多行文本
fn parse_all(csv_text: const u8[:]) -> Student[>..], u8[] {
    var list: Student[>..] = [];
    var line_no = 0;
    each_split(csv_text, '\n') {
        line_no += 1;
        let line = trim(it);
        if line.len > 0 {
            list.push(parse_student(line, line_no));
        }
    };
    return list, "";
}

fn main() {
    let raw_input = """
        林晓, 92
        陈默, 78
        周小川, 58
        苏晴, 96
        张远, 84
        """;

    var students, err = parse_all(raw_input);
    guard err.len == 0 else {
        print("成绩单读取失败：", err);
        return;
    }

    // 自定义比较规则：UFCS 链式调用 + 尾随闭包，`a.score > b.score` 表示高分排在前面
    students.sort() { a, b => a.score > b.score };

    var total_score = 0;
    var pass_count = 0;
    print("=== 班级成绩单（按高分排序）===");
    for s, idx in students {
        total_score += s.score;
        if s.score >= 60 {
            pass_count += 1;
        }
        print("第 ", idx + 1, " 名：", s.name, " — ", s.score, " 分 [", grade_label(s.score), "]");
    }

    let avg = (total_score as f64) / students.len;
    var summary: u8[>..] = [];
    format(summary, "总人数：", students.len, " 人 | 及格：", pass_count, " 人 | 平均分：");
    format_flt(summary, avg, 1);    // 保留 1 位小数追加到 summary 中
    print("-------------------------------");
    print(summary);
}
```

### 11.3 运行与打包发布

在终端里运行它：

```bash
k scores.k
```

你会看到一份排版整齐的成绩分析单：

```text
=== 班级成绩单（按高分排序）===
第 1 名：苏晴 — 96 分 [优秀]
第 2 名：林晓 — 92 分 [优秀]
第 3 名：张远 — 84 分 [良好]
第 4 名：陈默 — 78 分 [良好]
第 5 名：周小川 — 58 分 [待提高]
-------------------------------
总人数：5 人 | 及格：4 人 | 平均分：81.6
```

想把它变成一个脱离源码也能高速运行的独立软件？执行：

```bash
k build -O3 scores.k
./scores
```

你还可以自己动手试着改两处，验收一下今天的学习成果：
1. 在 `raw_input` 里多加两位同学，或者故意把某行分数改成 `120`，看看错误拦截是不是立刻生效？
2. 结合第 9 课学的 `import os;` 和 `write_file("report.txt", summary)`，把统计摘要顺手保存到硬盘文件里！

---

<div id="1-the-core-idea"></div>
<div id="4-where-values-live"></div>
<div id="leaving-a-scope-frees-its-data"></div>
<div id="copies-are-visible"></div>

## 第 12 课：进阶导读——为什么 K 又快又省心？

学到这里，你已经掌握了日常编写 K 程序的全部核心技能！最后花 5 分钟，我们用大白话揭开一个你可能会好奇的问题：**为什么 K 语言写起来像脚本语言一样清爽，运行速度却能媲美甚至超越手工调优的 C++ 和 Rust？**

### 12.1 “草稿本翻页”内存模型：既不卡顿，也不泄漏

在其他编程语言里，管理内存通常只有两条路：
- 要么像 Python / Java / Go 一样请一位**后台保洁员（垃圾回收器 GC）**，每隔一会儿暂停你的程序来全屋扫描垃圾；
- 要么像 C / C++ / Rust 一样要求程序员自己操心每一块内存什么时候释放，或者手写大量复杂的生命周期符号（如 `'a`）。

K 语言走了第三条更巧妙的路——**数据栈（Data Stacks）**：

![数据栈与作用域生命周期图解](../diagrams/svg/zh/data-stacks-memory.svg)

你可以把数据栈想象成一本**按顺序往下写的草稿本**：
- 当一个函数或循环创建可增长列表（如 `u8[>..]`）时，只是把书签往后推一格，紧挨着往下写，不需要向操作系统零碎申请内存；
- 当花括号 `{ ... }` 作用域结束时，哪怕你在里面生成了十万个字符串，也无需挨个销毁——**只要把书签退回进门时的位置，整页草稿瞬间归零复用！**
- 此外，大列表在赋值或传参时**绝不会偷偷在后台复制**；只有当你明确写出 `var b = copy(a);` 时才会复制一份新列表，所有性能开销一眼可见。

<div id="nothing-moves-so-references-survive-growth"></div>
<div id="10-linking-things-without-pointers"></div>
<div id="self-and-sentinels"></div>
<div id="an-index-for-variable-size-elements"></div>
<div id="11-lifetimes-that-do-not-nest"></div>
<div id="several-tables-one-context"></div>

### 12.2 列表变长时从不“搬家”，引用永远稳固

在许多语言里，往动态数组追加元素一旦空间不够，整个数组就会搬家到新地址，导致之前指向第 0 个元素的引用瞬间失效报错。

而在 K 的数据栈上，可增长列表 `[>..]` 原地向后生长，**已有元素永远不会搬家**！用 `.=` 绑定的元素引用，哪怕后面再追加一百万个新元素也照样稳稳有效：

```klang
struct Task { id: i32, done: bool }

fn main() {
    var tasks: Task[>..] = [];
    // `.=` 表示把 first 直接绑定到刚放进去的第 0 号元素原件上
    var first .= tasks.push(Task { id: 1, done: false });

    for i in 2..10001 {
        tasks.push(Task { id: i as i32, done: false });
    }

    // 后面追加了一万条任务，first 依然稳稳指向第 0 号任务！
    first.done = true;
    print("总任务数：", tasks.len, "，第 0 号任务已完成：", tasks[0].done);
}
```

运行结果：

```text
总任务数：10000，第 0 号任务已完成：true
```

如果以后你需要写树、链表，或者按任意顺序反复删除并复用槽位的数据结构，K 标准库还提供了安全的槽位池 `slot_pool`、4 字节紧凑相对引用 `Node&<u32>` 以及只占实际变体字节数的紧凑枚举 `Shape..`——等你写大型项目需要省内存时，再去翻看参考手册即可。

<div id="14-threads-that-share-nothing"></div>
<div id="15-saving-and-loading-data-as-bytes"></div>
<div id="16-calling-c"></div>
<div id="17-about-the-speed"></div>
<div id="18-limitations"></div>
<div id="19-calling-k-from-c"></div>

### 12.3 K 还能带你做什么？（高阶特性速览）

随着你越写越熟练，K 工具箱里还有许多强大的进阶能力随时待命：

- **零数据竞争的多核并行与异步（`thread_fn` / `async fn`）**：K 的工作线程彼此拥有独立的数据栈，只通过带类型的安全消息队列（`qput` / `qget` 或 `channel`）传递数据，不用加锁也绝不会踩到多线程内存冲突。
- **一键转字节存档与安全加载（`to_bytes` / `from_bytes`）**：复杂的数据结构可以直接一键导出为字节流存入文件；读回时 `from_bytes` 会自动校验每一个标签和偏移量，损坏的文件会被安全拦截。
- **与 C 语言双向无缝互通（`extern fn` 与 `export fn`）**：用 `extern fn` 可以直接调用现成的 C 语言系统库；反过来用 `export fn` 配合 `k --standalone --header app.h -o app.c app.k` 还能把你写的 K 函数生成标准 C 头文件与源码，嵌入任何 C/C++ 宿主工程中（详见 [命令行工具指南](command_line.md#8-writing-the-c-yourself) 与 [语言参考手册](reference.md#export-fn)）。
- **多平台输出（原生机器码 + WebAssembly）**：同一份 K 代码既能生成极致速度的本机程序，也能用 `k build --target wasm32-wasip1` 编译成 `.wasm` 模块在沙箱或网页运行时中执行。

### 12.4 现代 K 语法糖与工程实战（`using`、`..base`、解构、`?.`/`??`、具名实参、UFCS 与异步）

掌握基础语法后，善用 K 的现代语法糖可以让系统级代码既零开销又像高级脚本一样清爽：

1. **结构体更新 `..base`、字段默认值与解构绑定**：`Endpoint { port: 443, tls: true, ..dev }` + `let { host, port, tls } = prod;`。
2. **具名实参 + 尾表达式返回**：`dial("api.k", retries: 5)`，单表达式函数体可省略 `return`。
3. **可选链 `?.` 与空合并 `??`**：`p?.next?.val ?? -1`，彻底告别多层空值判空嵌套。
4. **`using` 自动清理与 `defer` / `errdefer`**：`using let s = open_session(1);` 离开作用域自动 LIFO 调用 `s.dispose()`；`errdefer` 仅在错误展开（`return ... from` / `exception::throw`）时回滚。
5. **UFCS 链式调用 + 尾随闭包 + 反向切片**：`nums.filter() { it % 2 == 0 }.map() { it * 10 }` 与 `nums[^2..]`，零中间堆分配。

```klang
import std;
import http.cache;

struct Endpoint { host: const u8[:], port: i64 = 8080, tls: bool = false }
struct Session  { id: i64 }
struct Node     { val: i64, next: Node? = null }

fn open_session(id: i64) -> Session { Session { id: id } }
fn dispose(s: Session) { print("close#", s.id); }
fn dial(host: const u8[:], port: i64 = 443, retries: i64 = 2) -> i64 { port + retries }

fn prepare(fail: bool, rolled_back: bool&) -> bool {
    errdefer { rolled_back = true; }
    guard !fail else { return false from prepare; }
    return true;
}

fn main() {
    // 1. 结构体更新 (..base) 与解构绑定
    let dev  = Endpoint { host: "localhost" };
    let prod = Endpoint { port: 443, tls: true, ..dev };
    let { host, port, tls } = prod;
    print(host, ":", port, " tls=", tls);

    // 2. 具名实参与默认参数
    print("dial=", dial("api.k", retries: 5));

    // 3. 可选链 (?.) 与空合并 (??)
    let tail = Node { val: 42 };
    let head = Node { val: 10, next: tail };
    let p: Node? = head;
    let empty: Node? = null;
    print("opt=", p?.next?.val ?? -1, " fallback=", empty?.val ?? 99);

    // 4. UFCS 链式组合子 + 尾随闭包 + 反向切片
    let nums: i64[5] = [1, 2, 3, 4, 5];
    let doubled = nums.filter() { it % 2 == 0 }.map() { it * 10 };
    print("evens=", doubled, " tail=", nums[^2..]);

    // 5. 流式构建器 + errdefer 错误回滚
    var rolled = false;
    assert(!prepare(true, rolled) && rolled);
    var cc = http_cache::CacheControl { .. };
    let _ = cc.set_public().set_max_age(60).set_immutable();
    var hdr: u8[>..] = [];
    cc.format_header(hdr);
    print("cache=", hdr);

    // 6. C# 风格 `using` 作用域自动释放（LIFO）
    using let outer = open_session(1);
    using (let inner = open_session(2)) {
        print("active#", outer.id, ",", inner.id);
    }
}
```

```
localhost:443 tls=true
dial=448
opt=42 fallback=99
evens=[20, 40] tail=[4, 5]
cache=public, max-age=60, immutable
active#1,2
close#2
close#1
```

6. **结构化并发（`async fn` / `await` / `task_scope`）**：在词法作用域内并发执行异步任务，退出前保证所有子任务收敛，无孤儿任务泄漏：

```klang
import std;

async fn square_async(x: i64) -> i64 {
    await yield_now();
    x * x
}

fn main() {
    var r0: i64 = 0;
    var r1: i64 = 0;
    task_scope(square_async(4), square_async(9)) { sc =>
        r0 = sc.join(0);
        r1 = sc.join(1);
    }
    print("async=", r0, ",", r1);
}
```

```
async=16,81
```

7. **完整工程工具链与 KStudio IDE**：使用 `k new myapp` 创建带 `k.kcl` 项目清单的工程，用 `k test`、`k format --check .`、`k task` 与 `k doctor` 管理构建与测试；桌面开发推荐使用内置 `.k`/`.kcl` 支持与 `k lsp`/`k dap` 的 **[KStudio IDE](editors.md#kstudio-ide)**。

<div id="20-where-to-go-next"></div>

### 12.5 你的下一步学习路线

入门通关之后，不需要死记硬背整本语法书，按你的兴趣挑选下一站即可：

| 你接下来想做什么 | 推荐打开的文档 |
| --- | --- |
| **直接上手生产级后端 / CLI / 安全实战配方**（全部自动编译验证） | [K 语言生产实战手册（Cookbook）](cookbook.md) |
| **掌握地道 K 工程写法与性能/安全惯用法** | [惯用 K 最佳实践（Effective K）](effective_k.md) |
| **看完整可运行程序**（语言基础、算法、HTTP/CLI/SQL/PKI 实战、小游戏共 35 个示例） | [35 个精选实战示例](samples.md) |
| **查全部 210 个零外部依赖纯 K 标准库模块**（含 100 个已形式化验证核心模块，覆盖 `embed`/`verify.model`/HTTP/TLS 1.3/健康探针/幂等/Webhook/gRPC/SOCKS5/STOMP/CIDR/RESP/Redis Cluster/PGWire/PostgreSQL `COPY`/MySQL/连接池/MQTT/AMQP/Kafka/OCSP/WAL KV/B-Tree/LSM/Raft/GCRA/CRDT/退避/OAuth2/RBAC/密文/ABAC/SLSA/Fuzz/审计链/SLO/SBOM/OTLP/看门狗/SQL/密码学/PKI 等） | [K 标准库指南](stdlib.md#module-map) |
| **遇到某个语法想查完整规则与细节** | [K 语言参考手册](reference.md) |
| **看图理解内存字节是怎么排布的、速度从哪来** | [图解内存字节布局（K, Byte by Byte）](byte_by_byte.html) · [18 张 K 语言架构图解](diagrams.md) |
| **从 C++ 或 Rust 转过来，想看常见写法对照表** | [C++ 与 Rust 开发者迁移指南](cpp_rust_guide.md) |
| **安装 KStudio IDE 或配置 VS Code / Neovim / Helix / Emacs** | [KStudio IDE 与编辑器指南](editors.md) · [VS Code 扩展指南](vscode.md) · [命令行工具 `k`](command_line.md) |
