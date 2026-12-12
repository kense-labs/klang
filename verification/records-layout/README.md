# 事件日志布局实验

本轮未通过三平台一致性门槛。保留变长版和原有两个 Rust 构建。三种 K 候选将四轮回放都需要的三个数值存入记录头，回放仍按原顺序逐条相加。Move 使用编号与两个位移，Say 使用编号、长度与首字节，Quit 使用编号、退出码与零，Tick 使用一和两个零。事件标签和文本也保留。内联版将全部字段放入同一记录，定长分列版为每个记录头配一个标签和有界字符串，紧凑分列版为每个记录头配一个标签，仅为 Say 追加变长文本。

## 端到端计时

按[复测说明](../../bench/diagnostics/run-medium.md)使用 --records-layout 和 --blocking。在同一台 ARM64 主机先后运行 macOS 和 Linux，Windows x64 使用 SSH 4090 实机。三平台[输入清单](inputs.csv)一致。每个程序预热三次，正式轮换 30 轮，计入构建日志和四轮回放。下表为毫秒中位数。Rust 采用原枚举与 String，使用 Fat 和 Thin LTO，尚无同布局 Rust 对照。这些数字包含布局与分配策略的差异。

| 平台 | 原变长 | 内联 | 定长分列 | 紧凑分列 | Rust Fat | Rust Thin | 最快 Rust/最快 K | 95% 区间 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| [macOS](macos.csv) | 80.948 | 36.570 | 34.439 | 32.270 | 106.862 | 106.820 | 3.310 | 3.256–3.325 |
| [Linux](linux.csv) | 82.543 | 43.686 | 39.147 | 40.820 | 119.701 | 119.576 | 3.055 | 2.993–3.071 |
| [Windows](windows.csv) | 284.400 | 243.651 | 217.802 | 202.228 | 500.866 | 532.713 | 2.477 | 2.365–2.609 |

按平台选最快 K 或固定紧凑分列版，两者的最大比值除以最小比值减一均为 33.65%。下面两条命令均应返回 1。

```sh
d=verification/records-layout
v=bench/diagnostics/verify_0ac0f59.k
k --jit --stdlib stdlib "$v" -- --records-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
k --jit --stdlib stdlib "$v" -- --records-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --fixed
```

## 内存和完整性

对本轮 Linux 二进制分别独立启动三次，使用 wait4 读取峰值常驻内存。下表单位为 KiB。

| 程序 | 第一次 | 第二次 | 第三次 |
|---|---:|---:|---:|
| 原变长 | 37520 | 37532 | 37416 |
| 内联 | 98968 | 98980 | 98964 |
| 定长分列 | 98980 | 98980 | 98948 |
| 紧凑分列 | 46832 | 46820 | 46820 |
| Rust Fat | 158884 | 160016 | 159420 |
| Rust Thin | 160872 | 160200 | 158876 |

在 Linux 上将下列检查片段分别插入本轮 400 万条输入源码中 `var total = 0;` 之前，用相同原生优化选项编译。逐行输出标签及所有原始字段，包括完整文本，末尾保留原始两行汇总。四份输出均逐字节一致，SHA-256 为 `79d4d73fc37d44e34b82aab80967814e28218a344380bf7d7f983bb5264f9f6d`。检查片段不参与计时。该差分实验覆盖指定种子与规模，不能证明任意输入的正确性。形式化规则待确认。

### records_var.k

```k
    for e in log {
        match e {
            Tick => { print(0); },
            Move m => { print(1, ",", m.id, ",", m.dx, ",", m.dy); },
            Say &v => { print(2, ",", v.id, ",", v.text[..]); },
            Quit q => { print(3, ",", q.id, ",", q.code); },
        }
    }
```

### records_inline.k

```k
    for j in log.len {
        let e = log[j];
        let t = log[j];
        if t.tag == 0 { print(0); }
        else if t.tag == 1 { print(1, ",", e.id, ",", e.x, ",", e.y); }
        else if t.tag == 2 {
            assert(e.x == t.text.len && e.y == t.text[0]);
            print(2, ",", e.id, ",", t.text[..]);
        }
        else { assert(t.tag == 3); print(3, ",", e.id, ",", e.x); }
    }
```

### records_columns.k

```k
    for j in log.len {
        let e = log[j];
        let t = data[j];
        if t.tag == 0 { print(0); }
        else if t.tag == 1 { print(1, ",", e.id, ",", e.x, ",", e.y); }
        else if t.tag == 2 {
            assert(e.x == t.text.len && e.y == t.text[0]);
            print(2, ",", e.id, ",", t.text[..]);
        }
        else { assert(t.tag == 3); print(3, ",", e.id, ",", e.x); }
    }
```

### records_compact.k

```k
    assert(tags.len == log.len);
    var j = 0;
    for text in texts {
        while j < log.len && tags[j] != 2 {
            let e = log[j];
            if tags[j] == 0 { print(0); }
            else if tags[j] == 1 { print(1, ",", e.id, ",", e.x, ",", e.y); }
            else { assert(tags[j] == 3); print(3, ",", e.id, ",", e.x); }
            j++;
        }
        let e = log[j];
        assert(e.x == text.len && e.y == text[0]);
        print(2, ",", e.id, ",", text[..]);
        j++;
    }
    while j < log.len {
        let e = log[j];
        if tags[j] == 0 { print(0); }
        else if tags[j] == 1 { print(1, ",", e.id, ",", e.x, ",", e.y); }
        else { assert(tags[j] == 3); print(3, ",", e.id, ",", e.x); }
        j++;
    }
```
