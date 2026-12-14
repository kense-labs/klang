// Kense Showcase Interactive Stories — Pure-K source-level recreation of:
//   - kense-gateway   (KStack: Heterogeneous GPU scheduler & inference console)
//   - kense-sandbox   (KStudio: Multi-machine workspace & AI agent runner console)
//   - kense-workbench (KWork: Native AI desktop workbench with chat, Git diff & Office)
//   - kense-klang     (K Language: Native compiler, borrow-checker & LSP IDE)

namespace kui_story;

import std;
import kui.engine.color;
import kui.engine.geom;
import kui.engine.style;
import kui.engine.state;
import kui.engine.element;
import kui.foundation.theme;
import kui.primitives.pro_icons;
import kui.primitives.brand_mark;
import kui.components.pro_chrome;

// =========================================================================
// 1. kense-gateway — KStack 异构算力与推理控制台
// =========================================================================

fn kstack_nav_item(ui: kui_ui::Ui&, p: kui::ProPalette, eid: u64, icon: kui::ProIcon, label: const u8[:], active: bool) -> kui_ui::El {
    kui_ui::div(ui).id_u64(eid).w_full().h(30.0).px_pad(10.0).rounded(8.0).cursor_pointer()
        .bg(if active { p.subtle } else { kgpui::transparent_black() })
        .hover_bg(p.subtle.with_alpha(0.7))
        .flex_row().items_center().gap(8.0)
        .child(kui::pro_icon(ui, icon, 14.0, if active { p.ink } else { p.muted }))
        .child(kui_ui::text_el(ui, label).text_size(12.0).font_medium().text_color(if active { p.ink } else { p.muted }))
}

fn render_kense_gateway(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let en = !ui.chinese;
    let base = kui_ui::eid_hash("kense-gateway-st");

    let st_nav .= ui.state_of(kui_ui::eid_index(base, 1));
    if !st_nav.initialized {
        st_nav.initialized = true;
        st_nav.int_val = 4; // 4 = Create Deployment (matches reference screenshot!)
    }
    var nav_idx = st_nav.int_val;
    var model_idx = ui.state_of(kui_ui::eid_index(base, 2)).int_val;
    var chip_idx = ui.state_of(kui_ui::eid_index(base, 3)).int_val;
    var strat_idx = ui.state_of(kui_ui::eid_index(base, 4)).int_val;
    var gpu_idx = ui.state_of(kui_ui::eid_index(base, 5)).int_val;
    let flags_v = ui.state_of(kui_ui::eid_index(base, 6)).int_val;
    var expert_mode = (flags_v & 1) != 0;
    var dgpu_slice = (flags_v & 2) != 0;
    var deployed_count = flags_v >> 2;

    // Handle clicks
    for i in 0..7 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + i)) { nav_idx = i; }
    }
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 20 + i)) { model_idx = i; }
        if ui.was_clicked(kui_ui::eid_index(base, 30 + i)) { chip_idx = i; }
        if ui.was_clicked(kui_ui::eid_index(base, 40 + i)) { strat_idx = i; }
    }
    for i in 0..8 {
        if ui.was_clicked(kui_ui::eid_index(base, 50 + i)) { gpu_idx = i; }
    }
    if ui.was_clicked(kui_ui::eid_index(base, 60)) { expert_mode = false; }
    if ui.was_clicked(kui_ui::eid_index(base, 61)) { expert_mode = true; }
    if ui.was_clicked(kui_ui::eid_index(base, 62)) { dgpu_slice = !dgpu_slice; }
    if ui.was_clicked(kui_ui::eid_index(base, 63)) { deployed_count += 1; }

    // Model & chip specs
    let model_names: const u8[:][4] = ["Qwen3-32B", "DeepSeek-R1-70B", "Qwen3-8B", "GLM-4.5-Air"];
    let model_full: const u8[:][4] = ["Qwen/Qwen3-32B", "deepseek-ai/DeepSeek-R1-70B", "Qwen/Qwen3-8B", "THUDM/GLM-4.5-Air"];
    let model_pub: const u8[:][4] = ["qwen3-32b", "deepseek-r1-70b", "qwen3-8b", "glm-4.5-air"];
    let model_deploy: const u8[:][4] = ["my-qwen", "r1-70b-prod", "qwen-8b-edge", "glm-air"];
    let weight_g: f32[4] = [32.4, 68.0, 16.2, 24.8];
    let eng_g: f32[4] = [3.6, 5.2, 2.4, 3.0];
    let kv_g: f32[4] = [26.0, 18.0, 14.4, 20.2];

    let chip_names_zh: const u8[:][4] = ["NVIDIA H800", "华为昇腾 910C", "平头哥 PPU", "AMD MI300X"];
    let chip_names_en: const u8[:][4] = ["NVIDIA H800", "Ascend 910C", "T-Head PPU", "AMD MI300X"];
    let chip_specs: const u8[:][4] = ["80 GiB · Hopper", "64 GiB · CANN", "96 GiB · ZW810E", "192 GiB · ROCm"];
    let chip_vram: f32[4] = [80.0, 64.0, 96.0, 192.0];
    let chip_nodes: const u8[:][4] = ["hz-gpu-node-04", "bj-npu-node-09", "sh-ppu-node-02", "sg-mi300-node-01"];
    let chip_imgs: const u8[:][4] = [
        "gpuworks/gpuworks-runner:cuda13.0-vllm0.30.0",
        "gpuworks/gpuworks-runner:cann8.1-mindie2.0",
        "gpuworks/gpuworks-runner:hanguang-vllm0.28.1",
        "gpuworks/gpuworks-runner:rocm6.4-sglang0.4.6",
    ];

    let w_gib = weight_g[model_idx];
    let e_gib = eng_g[model_idx];
    let k_gib = if dgpu_slice { kv_g[model_idx] * 0.5 } else { kv_g[model_idx] };
    let vram_max = chip_vram[chip_idx];
    let used = w_gib + e_gib + k_gib;
    let pct_i = min(((used / vram_max) * 100.0 + 0.5) as i64, 150);
    let fit_ok = used <= vram_max;

    // Top Header Bar
    let topbar = kui_ui::div(ui).w_full().h(46.0).px_pad(14.0).bg(p.panel).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(10.0)
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 15.0, p.muted))
                .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 16.0, p.ink))
                .child(kui_ui::text_el(ui, "KStack").text_size(14.0).font_semibold().text_color(p.ink))
                .child(kui_ui::div(ui).w(1.0).h(14.0).bg(p.line))
                .child(kui_ui::text_el(ui, if en { "Heterogeneous GPU & Inference Console" } else { "异构算力与推理控制台" }).text_size(12.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(12.0)
                .child(
                    kui_ui::div(ui).relative().flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Bell, 15.0, p.muted))
                        .child(kui_ui::div(ui).absolute().top(-2.0).right(-2.0).size(5.5).rounded_full().bg(p.green))
                )
                .child(
                    kui_ui::div(ui).h(28.0).px_pad(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 13.0, p.ink))
                        .child(kui_ui::text_el(ui, if en { "AI Assistant" } else { "AI 助手" }).text_size(11.5).font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Globe, 13.5, p.muted))
                        .child(kui_ui::text_el(ui, if en { "EN" } else { "中文" }).text_size(11.5).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.User, 13.5, p.muted))
                        .child(kui_ui::text_el(ui, "admin ▾").text_size(11.5).text_color(p.muted))
                )
                .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 14.0, p.muted))
        );

    // Left Sidebar (complete 1:1 KStack menu hierarchy)
    let sidebar = kui_ui::div(ui).w(176.0).h_full().p(10.0).bg(p.panel).border_r_1().border_color(p.line)
        .flex_col().justify_between()
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(2.0)
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 10), kui::ProIcon.Activity, if en { "Overview" } else { "概览" }, nav_idx == 0))
                .child(kui_ui::div(ui).pt(6.0).pb(2.0).px_pad(10.0).child(kui_ui::text_el(ui, if en { "OBSERVABILITY" } else { "观测与分析" }).text_size(10.0).text_color(p.faint)))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 11), kui::ProIcon.UsageChart, if en { "Monitor" } else { "监控中心" }, nav_idx == 1))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 12), kui::ProIcon.GitBranch, if en { "Topology" } else { "调度拓扑" }, nav_idx == 2))
                .child(kui_ui::div(ui).pt(6.0).pb(2.0).px_pad(10.0).child(kui_ui::text_el(ui, if en { "COMPUTE" } else { "计算资源" }).text_size(10.0).text_color(p.faint)))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 17), kui::ProIcon.Globe, if en { "Cloud Providers" } else { "外部平台" }, false))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 18), kui::ProIcon.Database, if en { "Compute Nodes" } else { "计算节点" }, false))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 13), kui::ProIcon.Grid, if en { "GPU Devices" } else { "GPU 设备" }, nav_idx == 3))
                .child(kui_ui::div(ui).pt(6.0).pb(2.0).px_pad(10.0).child(kui_ui::text_el(ui, if en { "MODELS" } else { "模型与镜像" }).text_size(10.0).text_color(p.faint)))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 19), kui::ProIcon.Folder, if en { "Model Catalog" } else { "模型目录" }, false))
                .child(kui_ui::div(ui).pt(6.0).pb(2.0).px_pad(10.0).child(kui_ui::text_el(ui, if en { "INFERENCE" } else { "推理服务" }).text_size(10.0).text_color(p.faint)))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 14), kui::ProIcon.List, if en { "Create Deploy" } else { "创建部署" }, nav_idx == 4))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 15), kui::ProIcon.Grid, if en { "Deployments" } else { "部署列表" }, nav_idx == 5))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 16), kui::ProIcon.Bolt, if en { "Playground" } else { "试验场" }, nav_idx == 6))
                .child(kui_ui::div(ui).pt(6.0).pb(2.0).px_pad(10.0).child(kui_ui::text_el(ui, if en { "PLATFORM" } else { "平台管理" }).text_size(10.0).text_color(p.faint)))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 29), kui::ProIcon.Lock, if en { "API Keys" } else { "API 令牌" }, false))
        )
        .child(
            kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).px_pad(8.0)
                .flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 13.0, p.faint))
                .child(kui_ui::text_el(ui, if en { "Collapse" } else { "收起导航" }).text_size(11.5).text_color(p.muted))
        );

    // Model preset segmented row
    var model_tabs = kui_ui::div(ui).w_full().flex_row().gap(4.0).p(3.0).rounded(10.0).bg(p.subtle);
    for i in 0..4 {
        let sel = model_idx == i;
        model_tabs = model_tabs.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 20 + i)).flex_1().h(28.0).rounded(7.0).cursor_pointer()
                .bg(if sel { p.card } else { kgpui::transparent_black() })
                .border_1().border_color(if sel { p.ink.with_alpha(0.6) } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, model_names[i]).text_size(11.5).font_medium().text_color(if sel { p.ink } else { p.muted }))
        );
    }

    // 4 Chip cards row
    var chip_row = kui_ui::div(ui).w_full().flex_row().gap(8.0);
    for i in 0..4 {
        let sel = chip_idx == i;
        let cname = if en { chip_names_en[i] } else { chip_names_zh[i] };
        chip_row = chip_row.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 30 + i)).flex_1().p(10.0).rounded(10.0).cursor_pointer()
                .bg(if sel { p.card } else { p.panel })
                .border_1().border_color(if sel { p.ink } else { p.line })
                .flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, cname).text_size(11.5).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, chip_specs[i]).text_size(10.0).font_mono().text_color(p.faint))
        );
    }

    // Scheduling strategy 4 cards
    let strat_t_zh: const u8[:][4] = ["自动选择", "手动指定", "多机协同", "PD 分离"];
    let strat_t_en: const u8[:][4] = ["Auto place", "Manual GPU", "Multi-node", "PD Disagg"];
    let strat_s_zh: const u8[:][4] = ["按显存与拓扑匹配", "选择节点与 GPU", "2 台计算节点", "Prefill / Decode"];
    let strat_s_en: const u8[:][4] = ["Fit VRAM & topo", "Pick node & GPU", "2 compute nodes", "Prefill / Decode"];
    var strat_row = kui_ui::div(ui).w_full().flex_row().gap(8.0);
    for i in 0..4 {
        let sel = strat_idx == i;
        strat_row = strat_row.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 40 + i)).flex_1().p(9.0).rounded(10.0).cursor_pointer()
                .bg(if sel { p.subtle } else { p.card })
                .border_1().border_color(if sel { p.ink } else { p.line })
                .flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, if en { strat_t_en[i] } else { strat_t_zh[i] }).text_size(11.5).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, if en { strat_s_en[i] } else { strat_s_zh[i] }).text_size(10.0).text_color(p.faint))
        );
    }

    // 8 GPU slot buttons (0..7)
    var gpu_slots = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    for i in 0..8 {
        let sel = gpu_idx == i;
        gpu_slots = gpu_slots.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 50 + i)).size(24.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.ink } else { p.card })
                .border_1().border_color(if sel { p.ink } else { p.line })
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, str(i)).text_size(11.0).font_mono().font_semibold().text_color(if sel { p.card } else { p.muted }))
        );
    }

    // Left main column (Basic Config + Node & GPU Scheduling)
    let config_card = kui_ui::div(ui).w_full().p(11.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, if en { "Basic configuration" } else { "基础配置" }).text_size(13.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, if en { "● Hardware verified spec" } else { "● 已应用真机验证规格" }).text_size(11.0).font_medium().text_color(p.green))
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_1().flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, if en { "* Model" } else { "* 模型" }).text_size(11.0).text_color(p.muted))
                        .child(
                            kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                                .flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, model_full[model_idx]).text_size(12.0).text_color(p.ink))
                                .child(kui_ui::text_el(ui, "⌄").text_size(12.0).text_color(p.faint))
                        )
                )
                .child(
                    kui_ui::div(ui).flex_1().flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, if en { "* Target accelerator" } else { "* 目标芯片" }).text_size(11.0).text_color(p.muted))
                        .child(
                            kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                                .flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, str(if en { chip_names_en[chip_idx] } else { chip_names_zh[chip_idx] }, " · ", chip_vram[chip_idx] as i64, " GiB")).text_size(12.0).text_color(p.ink))
                                .child(kui_ui::text_el(ui, "⌄").text_size(12.0).text_color(p.faint))
                        )
                )
        )
        .child(model_tabs)
        .child(chip_row)
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_1().flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, if en { "* Deployment name" } else { "* 部署名称" }).text_size(11.0).text_color(p.muted))
                        .child(
                            kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, model_deploy[model_idx]).text_size(12.0).font_mono().text_color(p.ink))
                        )
                )
                .child(
                    kui_ui::div(ui).flex_1().flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, if en { "Public model ID" } else { "对外模型名" }).text_size(11.0).text_color(p.muted))
                        .child(
                            kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, model_pub[model_idx]).text_size(12.0).font_mono().text_color(p.muted))
                        )
                )
        );

    let sched_card = kui_ui::div(ui).w_full().p(11.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, if en { "Node & Accelerator Scheduling" } else { "节点与加速卡调度" }).text_size(13.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, chip_imgs[chip_idx]).text_size(10.5).font_mono().text_color(p.faint))
        )
        .child(strat_row)
        .child(
            kui_ui::div(ui).w_full().px_pad(12.0).py_pad(8.0).rounded(9.0).bg(p.subtle).border_1().border_color(p.line)
                .flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Database, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, chip_nodes[chip_idx]).text_size(12.0).font_mono().font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, if en { "Matched" } else { "已匹配" }).text_size(11.0).font_medium().text_color(p.green))
                )
                .child(gpu_slots)
        );

    // Right Assessment Card (3-segment stacked VRAM budget bar!)
    let bar_w: f32 = 216.0;
    let frac_w = kui_ui::clamp01(w_gib / vram_max);
    let frac_e = kui_ui::clamp01(e_gib / vram_max);
    let frac_k = kui_ui::clamp01(k_gib / vram_max);
    let px_w = min(frac_w * bar_w, bar_w);
    let px_e = min(frac_e * bar_w, max(bar_w - px_w, 0.0));
    let px_k = min(frac_k * bar_w, max(bar_w - px_w - px_e, 0.0));

    let vram_bar = kui_ui::div(ui).w(bar_w).h(8.0).rounded_full().bg(p.subtle).overflow_hidden().flex_row()
        .child(kui_ui::div(ui).w(px_w).h_full().bg(p.blue))
        .child(kui_ui::div(ui).w(px_e).h_full().bg(p.amber))
        .child(kui_ui::div(ui).w(px_k).h_full().bg(p.green));

    let deploy_cta: u8[>..] = if deployed_count > 0 {
        str(if en { "✓ Deployed (" } else { "✓ 已创建部署 (" }, deployed_count, ")")
    } else {
        str(if en { "Create Inference Deployment" } else { "创建推理部署" })
    };

    let eval_card = kui_ui::div(ui).w(248.0).p(14.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .flex_col().gap(10.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, if en { "VRAM Estimate" } else { "配置评估" }).text_size(13.0).font_semibold().text_color(p.ink))
                .child(
                    kui_ui::div(ui).px_pad(8.0).py_pad(3.0).rounded(6.0)
                        .bg(if fit_ok { p.green.with_alpha(0.14) } else { p.red.with_alpha(0.14) })
                        .child(kui_ui::text_el(ui, if fit_ok { if en { "✓ Verified" } else { "✓ 校验通过" } } else { if en { "✕ Over VRAM" } else { "✕ 超出显存" } }).text_size(11.0).font_semibold().text_color(if fit_ok { p.green } else { p.red }))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, if en { "VRAM budget usage" } else { "显存预算占用" }).text_size(11.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, str(pct_i, "%")).text_size(12.0).font_mono().font_semibold().text_color(if fit_ok { p.ink } else { p.red }))
        )
        .child(vram_bar)
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(6.0).pt(4.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui_ui::div(ui).size(7.0).rounded(2.0).bg(p.blue)).child(kui_ui::text_el(ui, if en { "Weights" } else { "模型权重" }).text_size(11.5).text_color(p.muted)))
                        .child(kui_ui::text_el(ui, str(w_gib as i64, ".", ((w_gib * 10.0) as i64) % 10, " GiB")).text_size(11.5).font_mono().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui_ui::div(ui).size(7.0).rounded(2.0).bg(p.amber)).child(kui_ui::text_el(ui, if en { "Engine overhead" } else { "推理引擎开销" }).text_size(11.5).text_color(p.muted)))
                        .child(kui_ui::text_el(ui, str(e_gib as i64, ".", ((e_gib * 10.0) as i64) % 10, " GiB")).text_size(11.5).font_mono().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui_ui::div(ui).size(7.0).rounded(2.0).bg(p.green)).child(kui_ui::text_el(ui, if en { "KV Cache pool" } else { "KV 缓存池" }).text_size(11.5).text_color(p.muted)))
                        .child(kui_ui::text_el(ui, str(k_gib as i64, ".", ((k_gib * 10.0) as i64) % 10, " GiB")).text_size(11.5).font_mono().font_medium().text_color(p.green))
                )
                .child(
                    kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, if en { "Capacity limit" } else { "可用上限" }).text_size(11.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, str(vram_max as i64, " GiB")).text_size(11.5).font_mono().font_semibold().text_color(p.ink))
                )
        )
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 62)).w_full().px_pad(10.0).py_pad(8.0).rounded(9.0).bg(p.subtle).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, if en { "Single-GPU dGPU slicing" } else { "单卡 dGPU 显存切分" }).text_size(11.5).text_color(p.muted))
                .child(
                    kui_ui::div(ui).w(32.0).h(18.0).p(2.0).rounded_full().bg(if dgpu_slice { p.ink } else { p.line })
                        .flex_row().items_center().justify_end()
                        .child(kui_ui::div(ui).size(14.0).rounded_full().bg(p.card))
                )
        )
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 63)).w_full().h(36.0).rounded(9.0).bg(p.ink).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, deploy_cta).text_size(12.5).font_semibold().text_color(p.card))
        );

    // Main content header
    let content_head = kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, if en { "Inference / Deployments / Create" } else { "推理服务 / 部署列表 / 创建部署" }).text_size(11.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, if en { "| Create Deployment" } else { "| 创建部署" }).text_size(16.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, if en { "Select model & target chip to estimate weights, engine overhead & KV Cache VRAM before launch" } else { "选择模型与目标芯片，启动前自动评估权重、引擎开销与 KV Cache 显存容量" }).text_size(11.5).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(2.0).p(3.0).rounded_full().bg(p.subtle).border_1().border_color(p.line)
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 60)).h(26.0).px_pad(12.0).rounded_full().cursor_pointer()
                        .bg(if !expert_mode { p.ink } else { kgpui::transparent_black() })
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, if en { "Quick" } else { "快捷模式" }).text_size(11.5).font_medium().text_color(if !expert_mode { p.card } else { p.muted }))
                )
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 61)).h(26.0).px_pad(12.0).rounded_full().cursor_pointer()
                        .bg(if expert_mode { p.ink } else { kgpui::transparent_black() })
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, if en { "Expert" } else { "专家模式" }).text_size(11.5).font_medium().text_color(if expert_mode { p.card } else { p.muted }))
                )
        );

    // Save state back
    let sn .= ui.state_of(kui_ui::eid_index(base, 1)); sn.int_val = nav_idx;
    let sm .= ui.state_of(kui_ui::eid_index(base, 2)); sm.int_val = model_idx;
    let sc .= ui.state_of(kui_ui::eid_index(base, 3)); sc.int_val = chip_idx;
    let ss .= ui.state_of(kui_ui::eid_index(base, 4)); ss.int_val = strat_idx;
    let sg .= ui.state_of(kui_ui::eid_index(base, 5)); sg.int_val = gpu_idx;
    let sf .= ui.state_of(kui_ui::eid_index(base, 6));
    sf.int_val = (deployed_count << 2) | (if dgpu_slice { 2 } else { 0 }) | (if expert_mode { 1 } else { 0 });

    kui_ui::div(ui).w_full().h_full().bg(p.page).flex_col().overflow_hidden()
        .child(topbar)
        .child(
            kui_ui::div(ui).w_full().flex_1().flex_row().items_stretch()
                .child(sidebar)
                .child(
                    kui_ui::div(ui).flex_1().p(16.0).flex_col().gap(12.0)
                        .child(content_head)
                        .child(
                            kui_ui::div(ui).w_full().flex_1().flex_row().gap(12.0).items_start()
                                .child(kui_ui::div(ui).flex_1().flex_col().gap(12.0).child(config_card).child(sched_card))
                                .child(eval_card)
                        )
                )
        )
}

// =========================================================================
// 2. kense-sandbox — KStudio 多机开发与 AI 代理工作台
// =========================================================================

fn machine_card(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    eid: u64,
    selected: bool,
    name: const u8[:],
    os_str: const u8[:],
    line1_l: const u8[:],
    line1_r: const u8[:],
    line1_tone: kgpui::Hsla,
    line2_l: const u8[:],
    line2_r: const u8[:],
    cpu_pct: i64,
    mem_pct: i64,
    disk_str: const u8[:],
    en: bool,
) -> kui_ui::El {
    kui_ui::div(ui).id_u64(eid).flex_1().p(12.0).rounded(12.0).bg(p.card)
        .border_1().border_color(if selected { p.ink } else { p.line }).cursor_pointer()
        .flex_col().gap(9.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, name).text_size(13.0).font_semibold().text_color(p.ink))
                        .child(kui_ui::text_el(ui, os_str).text_size(10.5).text_color(p.faint))
                )
                .child(kui_ui::text_el(ui, if en { "● Online" } else { "● 在线" }).text_size(11.0).font_medium().text_color(p.green))
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(4.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, line1_l).text_size(11.5).text_color(p.ink))
                        .child(kui_ui::text_el(ui, line1_r).text_size(11.0).text_color(line1_tone))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, line2_l).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, line2_r).text_size(11.0).text_color(p.faint))
                )
        )
        .child(
            kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line).flex_row().items_center().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_1().flex_col().gap(3.0)
                        .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, "CPU").text_size(9.5).text_color(p.faint)).child(kui_ui::text_el(ui, str(cpu_pct, "%")).text_size(9.5).font_mono().text_color(p.ink)))
                        .child(kui::pro_spring_bar(ui, cpu_pct / 100.0, p.ink, 3.0))
                )
                .child(
                    kui_ui::div(ui).flex_1().flex_col().gap(3.0)
                        .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, if en { "RAM" } else { "内存" }).text_size(9.5).text_color(p.faint)).child(kui_ui::text_el(ui, str(mem_pct, "%")).text_size(9.5).font_mono().text_color(p.ink)))
                        .child(kui::pro_spring_bar(ui, mem_pct / 100.0, p.ink, 3.0))
                )
                .child(
                    kui_ui::div(ui).flex_1().flex_col().gap(3.0)
                        .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, if en { "Disk" } else { "磁盘" }).text_size(9.5).text_color(p.faint)).child(kui_ui::text_el(ui, disk_str).text_size(9.5).font_mono().text_color(p.ink)))
                        .child(kui::pro_spring_bar(ui, 0.55, p.faint, 3.0))
                )
        )
}

fn kstudio_alert_row(ui: kui_ui::Ui&, p: kui::ProPalette, title: const u8[:], desc: const u8[:], btn: const u8[:]) -> kui_ui::El {
    kui_ui::div(ui).w_full().px_pad(14.0).py_pad(10.0).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(10.0)
                .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, p.amber))
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, title).text_size(12.0).font_semibold().text_color(p.ink))
                        .child(kui_ui::text_el(ui, desc).text_size(11.0).text_color(p.muted))
                )
        )
        .child(
            kui_ui::div(ui).h(26.0).px_pad(10.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, btn).text_size(11.0).font_medium().text_color(p.ink))
        )
}

fn render_kense_sandbox(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let en = !ui.chinese;
    let base = kui_ui::eid_hash("kense-sandbox-st");
    var sel_m = ui.state_of(kui_ui::eid_index(base, 1)).int_val;
    var sessions = 3 + ui.state_of(kui_ui::eid_index(base, 2)).int_val;

    for i in 0..6 {
        if ui.was_clicked(kui_ui::eid_index(base, 20 + i)) { sel_m = i; }
    }
    if ui.was_clicked(kui_ui::eid_index(base, 10)) { sessions += 1; }

    let rail = kui_ui::div(ui).w(44.0).h_full().py_pad(12.0).bg(p.panel).border_r_1().border_color(p.line)
        .flex_col().items_center().justify_between()
        .child(
            kui_ui::div(ui).flex_col().items_center().gap(14.0)
                .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 17.0, p.ink))
                .child(kui_ui::div(ui).size(30.0).rounded(8.0).bg(p.subtle).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Terminal, 15.0, p.ink)))
                .child(kui::pro_icon(ui, kui::ProIcon.Grid, 15.0, p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 15.0, p.muted))
        )
        .child(kui::pro_icon(ui, kui::ProIcon.Settings, 15.0, p.muted));

    let sidebar = kui_ui::div(ui).w(176.0).h_full().p(10.0).bg(p.panel).border_r_1().border_color(p.line)
        .flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, if en { "OVERVIEW" } else { "总览" }).text_size(10.0).text_color(p.faint))
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 30), kui::ProIcon.Activity, if en { "Overview" } else { "概览" }, true))
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 31), kui::ProIcon.UsageChart, if en { "AI Usage" } else { "AI 用量" }, false))
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 32), kui::ProIcon.ClipboardDoc, if en { "Audit Log" } else { "操作记录" }, false))
        .child(kui_ui::div(ui).pt(5.0).child(kui_ui::text_el(ui, if en { "WORKLOADS" } else { "工作负载" }).text_size(10.0).text_color(p.faint)))
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 33), kui::ProIcon.GitBranch, if en { "Runners (6)" } else { "Runner 任务  6" }, false))
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 34), kui::ProIcon.Sparkles, if en { "Agent Tasks (1)" } else { "智能体任务  1" }, false))
        .child(
            kui_ui::div(ui).w_full().h(28.0).px_pad(10.0).rounded(7.0).flex_row().items_center().gap(8.0)
                .child(kui::brand_mark_el(ui, kui::BrandMark.GitHub, 13.5, p.muted))
                .child(kui_ui::text_el(ui, "GitHub").text_size(12.0).text_color(p.muted))
        )
        .child(kui_ui::div(ui).pt(5.0).child(kui_ui::text_el(ui, if en { "EXECUTION" } else { "执行" }).text_size(10.0).text_color(p.faint)))
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 35), kui::ProIcon.Bolt, if en { "Batch Run" } else { "批量执行" }, false))
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 36), kui::ProIcon.Calendar, if en { "Schedules" } else { "定时任务" }, false))
        .child(
            kui_ui::div(ui).w_full().h(26.0).mt(4.0).mb(4.0).px_pad(8.0).rounded(6.0).bg(p.card).border_1().border_color(p.line)
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, if en { "Search" } else { "搜索" }).text_size(11.0).text_color(p.faint))
                .child(kui_ui::div(ui).px_pad(4.0).py_pad(1.0).rounded(3.0).bg(p.subtle).child(kui_ui::text_el(ui, "/").text_size(9.5).font_mono().text_color(p.faint)))
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().px_pad(4.0).pt(2.0)
                .child(kui_ui::text_el(ui, if en { "MACHINES  9" } else { "机器  9" }).text_size(10.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, "+").text_size(12.0).text_color(p.faint))
        )
        .child(
            kui_ui::div(ui).px_pad(6.0).py_pad(3.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).size(5.5).rounded_full().bg(p.green))
                .child(kui_ui::text_el(ui, "Forge").text_size(11.5).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).pl(16.0).py_pad(2.0).flex_row().items_center().gap(6.0)
                .child(kui::brand_mark_el(ui, kui::BrandMark.Claude, 11.5, p.ink))
                .child(kui_ui::text_el(ui, "Checkout fix").text_size(11.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).pl(16.0).py_pad(2.0).flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Terminal, 11.0, p.faint))
                .child(kui_ui::text_el(ui, "Shell · checkout").text_size(10.5).text_color(p.faint))
        )
        .child(
            kui_ui::div(ui).px_pad(6.0).py_pad(3.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).size(5.5).rounded_full().bg(p.green))
                .child(kui_ui::text_el(ui, "Orbit").text_size(11.5).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).pl(16.0).py_pad(2.0).flex_row().items_center().gap(6.0)
                .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 11.5, p.blue))
                .child(kui_ui::text_el(ui, "Codex · ios-app").text_size(11.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).px_pad(6.0).py_pad(3.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).size(5.5).rounded_full().bg(p.green))
                .child(kui_ui::text_el(ui, "Beacon").text_size(11.5).font_medium().text_color(p.ink))
        )
        .child(kui_ui::div(ui).pl(16.0).py_pad(2.0).child(kui_ui::text_el(ui, "OpenCode · api").text_size(11.0).text_color(p.muted)));

    let alerts = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
        .child(kstudio_alert_row(ui, p,
            if en { "forge-03 is offline" } else { "forge-03 已离线" },
            if en { "forge-03 is installed but not running." } else { "forge-03 已安装但未运行。" },
            if en { "View Runner" } else { "查看 Runner" },
        ))
        .child(kstudio_alert_row(ui, p,
            if en { "\"train (small)\" has no available runner" } else { "“train (small)” 找不到可用的 Runner" },
            if en { "Queued 6m in acme/models. No runner carries the gpu label." } else { "已在 acme/models 中排队 6 分钟。没有 Runner 带有 gpu 标签。" },
            if en { "View Queue" } else { "查看队列" },
        ))
        .child(kstudio_alert_row(ui, p,
            if en { "Vault is low on disk space" } else { "Vault 的磁盘空间不足" },
            if en { "Total 4.0 TB, 41 GB remaining. Runner caches grow over time." } else { "总容量 4.0 TB，剩余 41 GB。Runner 缓存会随时间增长。" },
            if en { "Inspect" } else { "查看机器" },
        ))
        .child(
            kui_ui::div(ui).w_full().px_pad(14.0).py_pad(7.0)
                .child(kui_ui::text_el(ui, if en { "Show 2 more" } else { "显示另外 2 项" }).text_size(11.0).text_color(p.muted))
        );

    let row1 = kui_ui::div(ui).w_full().flex_row().gap(10.0)
        .child(machine_card(ui, p, kui_ui::eid_index(base, 20), sel_m == 0, "Forge", "macOS 26 · arm64",
            "Checkout fix", if en { "Working..." } else { "正在工作..." }, p.muted,
            if en { "3 Runners" } else { "3 个 Runner" }, if en { "2 busy" } else { "2 个忙碌" }, 37, 41, "1.2 TB", en))
        .child(machine_card(ui, p, kui_ui::eid_index(base, 21), sel_m == 1, "sandbox", if en { "Ubuntu 24.04 · Container" } else { "Ubuntu 24.04 · Forge 容器" },
            if en { "Idle. Launch an agent here." } else { "暂无运行项，可在此启动智能体。" }, "", p.faint,
            "", "", 8, 14, "1.2 TB", en))
        .child(machine_card(ui, p, kui_ui::eid_index(base, 22), sel_m == 2, "Orbit", "macOS 26 · arm64",
            "Codex · ios-app", if en { "Needs you" } else { "等待你处理" }, p.amber,
            if en { "2 Runners" } else { "2 个 Runner" }, if en { "1 busy" } else { "1 个忙碌" }, 33, 52, "203 GB", en));

    let row2 = kui_ui::div(ui).w_full().flex_row().gap(10.0)
        .child(machine_card(ui, p, kui_ui::eid_index(base, 23), sel_m == 3, "Beacon", "Ubuntu 24.04 · x64",
            "OpenCode · api", if en { "Working..." } else { "正在工作..." }, p.muted,
            "Add rate limit headers", if en { "Working..." } else { "正在工作..." }, 61, 58, "840 GB", en))
        .child(machine_card(ui, p, kui_ui::eid_index(base, 24), sel_m == 4, "win-test", if en { "Windows 11 · VM on Beacon" } else { "Windows 11 · Beacon 虚拟机" },
            if en { "Idle. Launch an agent here." } else { "暂无运行项，可在此启动智能体。" }, "", p.faint,
            "", "", 12, 29, "512 GB", en))
        .child(machine_card(ui, p, kui_ui::eid_index(base, 25), sel_m == 5, "Pebble", "Fedora Linux 42 · x64",
            if en { "1 Runner" } else { "1 个 Runner" }, if en { "Idle" } else { "空闲" }, p.faint,
            "", "", 5, 19, "620 GB", en));

    let ss1 .= ui.state_of(kui_ui::eid_index(base, 1)); ss1.int_val = sel_m;
    let ss2 .= ui.state_of(kui_ui::eid_index(base, 2)); ss2.int_val = sessions - 3;

    let kstudio_top = kui_ui::div(ui).w_full().h(34.0).bg(p.panel).border_b_1().border_color(p.line).flex_row().items_center()
        .child(
            kui_ui::div(ui).w(220.0).h_full().px_pad(12.0).border_r_1().border_color(p.line)
                .flex_row().items_center().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).size(10.0).rounded_full().bg(p.line))
                        .child(kui_ui::div(ui).size(10.0).rounded_full().bg(p.line))
                        .child(kui_ui::div(ui).size(10.0).rounded_full().bg(p.line))
                )
                .child(kui_ui::text_el(ui, if en { "Dev" } else { "开发" }).text_size(12.0).font_semibold().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_1().h_full().px_pad(14.0).flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, "←  →").text_size(12.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, if en { "Overview" } else { "概览" }).text_size(12.5).font_semibold().text_color(p.ink))
                )
                .child(kui::pro_icon(ui, kui::ProIcon.Terminal, 14.0, p.muted))
        );

    kui_ui::div(ui).w_full().h_full().bg(p.page).flex_col().overflow_hidden()
        .child(kstudio_top)
        .child(
            kui_ui::div(ui).w_full().flex_1().min_h(0.0).flex_row()
                .child(rail)
                .child(sidebar)
                .child(
                    kui_ui::div(ui).flex_1().p(16.0).flex_col().gap(12.0)
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                                .child(
                                    kui_ui::div(ui).flex_col().gap(3.0)
                                        .child(kui_ui::text_el(ui, if en { "Good morning" } else { "早上好" }).text_size(20.0).font_semibold().text_color(p.ink))
                                        .child(kui_ui::text_el(ui, str(if en { "9 machines · 8 online · " } else { "9 台机器 · 8 台在线 · " }, sessions, if en { " agents working · 1 needs you · 4/8 runners busy" } else { " 个智能体正在工作 · 1 项等待你处理 · 8 个 Runner 中 4 个忙碌" })).text_size(11.5).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, if en { "Updated 11s ago   ↻ Refresh telemetry" } else { "更新于 11 秒前   ↻ 刷新遥测" }).text_size(10.5).text_color(p.faint))
                                )
                                .child(
                                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 10)).h(32.0).px_pad(14.0).rounded(9.0).bg(p.ink).cursor_pointer()
                                        .flex_row().items_center().justify_center()
                                        .child(kui_ui::text_el(ui, if en { "+ New Session" } else { "+ 新建会话" }).text_size(12.0).font_semibold().text_color(p.card))
                                )
                        )
                        .child(alerts)
                        .child(row1)
                        .child(row2)
                )
        )
}

// =========================================================================
// 3. kense-workbench — KWork 原生 AI 桌面工作台
// =========================================================================

fn diff_line(ui: kui_ui::Ui&, p: kui::ProPalette, lno: const u8[:], sign: const u8[:], code: const u8[:], kind: i64) -> kui_ui::El {
    // kind: 0=ctx, 1=add, 2=del
    let bg = if kind == 1 { p.green.with_alpha(0.11) } else if kind == 2 { p.red.with_alpha(0.12) } else { kgpui::transparent_black() };
    let sc = if kind == 1 { p.green } else if kind == 2 { p.red } else { p.faint };
    kui_ui::div(ui).w_full().h(20.0).px_pad(10.0).bg(bg).flex_row().items_center().gap(10.0)
        .child(kui_ui::div(ui).w(20.0).child(kui_ui::text_el(ui, lno).text_size(10.5).font_mono().text_color(p.faint)))
        .child(kui_ui::div(ui).w(12.0).child(kui_ui::text_el(ui, sign).text_size(11.0).font_mono().font_semibold().text_color(sc)))
        .child(kui_ui::text_el(ui, code).text_size(11.0).font_mono().text_color(p.ink))
}

fn render_kense_workbench(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let en = !ui.chinese;
    let base = kui_ui::eid_hash("kense-workbench-st");
    var right_tab = ui.state_of(kui_ui::eid_index(base, 1)).int_val; // 0=Diff, 1=Office, 2=Terminal
    var sub_tab = ui.state_of(kui_ui::eid_index(base, 2)).int_val;
    var sent_followup = ui.state_of(kui_ui::eid_index(base, 3)).bool_val;

    for i in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + i)) { right_tab = i; }
    }
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 20 + i)) { sub_tab = i; }
    }
    if ui.was_clicked(kui_ui::eid_index(base, 30)) { sent_followup = !sent_followup; }

    // Left sidebar (matching kense-workbench-zh-dark.jpg 1:1 with top nav + Codex thread icons)
    let sidebar = kui_ui::div(ui).w(184.0).h_full().p(10.0).bg(p.panel).border_r_1().border_color(p.line)
        .flex_col().justify_between()
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(3.0)
                .child(
                    kui_ui::div(ui).w_full().h(28.0).px_pad(8.0).mb(4.0).flex_row().items_center().gap(10.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, "←   →").text_size(12.0).text_color(p.faint))
                )
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 40), kui::ProIcon.Search, if en { "Search" } else { "搜索" }, false))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 41), kui::ProIcon.Plus, if en { "New chat" } else { "新建对话" }, false))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 42), kui::ProIcon.Inbox, if en { "Inbox" } else { "收件箱" }, false))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 43), kui::ProIcon.PageDoc, if en { "Docs" } else { "文档" }, false))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 44), kui::ProIcon.GitBranch, if en { "Git changes" } else { "Git 变更" }, true))
                .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 46), kui::ProIcon.MoreHorizontal, if en { "More actions" } else { "更多操作" }, false))
                .child(
                    kui_ui::div(ui).w_full().pt(12.0).pb(4.0).px_pad(10.0).flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, if en { "THREADS" } else { "对话" }).text_size(10.5).text_color(p.faint))
                        .child(kui::pro_icon(ui, kui::ProIcon.Folder, 12.0, p.faint))
                )
                .child(
                    kui_ui::div(ui).w_full().h(30.0).px_pad(8.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                        .flex_row().items_center().justify_between()
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 13.0, p.ink))
                                .child(kui_ui::text_el(ui, "Reading time").text_size(12.0).font_medium().text_color(p.ink))
                        )
                        .child(kui_ui::div(ui).size(5.5).rounded_full().bg(p.ink))
                )
                .child(
                    kui_ui::div(ui).w_full().h(28.0).px_pad(8.0).flex_row().items_center().justify_between()
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 13.0, p.muted))
                                .child(kui_ui::text_el(ui, "Field guide").text_size(12.0).text_color(p.muted))
                        )
                        .child(kui_ui::text_el(ui, "27m").text_size(10.5).font_mono().text_color(p.faint))
                )
                .child(
                    kui_ui::div(ui).w_full().h(28.0).px_pad(8.0).flex_row().items_center().justify_between()
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 13.0, p.muted))
                                .child(kui_ui::text_el(ui, "Release notes").text_size(12.0).text_color(p.muted))
                        )
                        .child(kui_ui::text_el(ui, "1h").text_size(10.5).font_mono().text_color(p.faint))
                )
        )
        .child(kstack_nav_item(ui, p, kui_ui::eid_index(base, 45), kui::ProIcon.Settings, if en { "Settings" } else { "设置" }, false));

    // Center Chat Pane
    var chat_body = kui_ui::div(ui).w_full().flex_1().p(16.0).flex_col().gap(12.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(
                    kui_ui::div(ui).max_w(290.0).p(12.0).rounded(14.0).bg(p.subtle)
                        .child(kui_ui::text_el(ui, if en { "Round reading time up to the next minute. Even the shortest field note should show at least 1 min read." } else { "把阅读时长向上取整到下一分钟。哪怕最短的现场笔记，也至少显示 1 分钟阅读。" }).text_size(12.0).text_color(p.ink))
                )
        )
        .child(kui_ui::text_el(ui, if en { "Worked for 12s ▸" } else { "用时 12s ▸" }).text_size(11.0).text_color(p.faint))
        .child(kui_ui::text_el(ui, if en { "Updated reading time estimation in reading_time.k. Short notes now stay at 1 min while longer notes round up at 220 words/min." } else { "已更新 reading_time.k 中的阅读时长估算。短笔记现在保持 1 分钟，较长笔记按每分钟 220 词向上取整。" }).text_size(12.0).text_color(p.ink))
        .child(kui_ui::text_el(ui, if en { "Edge cases" } else { "边界检查" }).text_size(12.0).font_semibold().text_color(p.ink))
        .child(kui_ui::text_el(ui, if en { "• Empty note → 1 min\n• 220 words → 1 min\n• 221 words → 2 min" } else { "• 空笔记 → 1 min\n• 220 词 → 1 min\n• 221 词 → 2 min" }).text_size(11.5).font_mono().text_color(p.muted))
        .child(kui_ui::text_el(ui, if en { "Added regression tests — all passing." } else { "新增回归测试已通过。" }).text_size(12.0).text_color(p.ink));

    if sent_followup {
        chat_body = chat_body.child(
            kui_ui::div(ui).w_full().p(10.0).rounded(10.0).bg(p.green.with_alpha(0.1)).border_1().border_color(p.green.with_alpha(0.3))
                .child(kui_ui::text_el(ui, if en { "✓ Codex verified k test — 3/3 assertions passed in 0.4s" } else { "✓ Codex 已运行 k test — 3/3 断言全部通过 (0.4s)" }).text_size(11.5).font_medium().text_color(p.green))
        );
    }

    let composer = kui_ui::div(ui).w_full().p(12.0).rounded(14.0).bg(p.card).border_1().border_color(p.line)
        .flex_col().gap(10.0)
        .child(kui_ui::text_el(ui, if en { "Ask a follow-up..." } else { "继续追问..." }).text_size(12.5).text_color(p.faint))
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 14.0, p.muted))
                        .child(kui::pro_icon(ui, kui::ProIcon.Mic, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, "Context").text_size(11.5).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 14.0, p.ink))
                        .child(kui_ui::text_el(ui, "Codex").text_size(11.5).font_medium().text_color(p.ink))
                        .child(
                            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 30)).size(28.0).rounded_full().bg(p.blue).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.0, kgpui::white()))
                        )
                )
        );

    let center_pane = kui_ui::div(ui).flex_1().h_full().bg(p.card).border_r_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).w_full().h(40.0).px_pad(16.0).border_b_1().border_color(p.line)
                .flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, "Field Notes /").text_size(12.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, "Reading time").text_size(12.5).font_semibold().text_color(p.ink))
                )
                .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted))
        )
        .child(chat_body)
        .child(kui_ui::div(ui).w_full().p(14.0).child(composer));

    // Right Pane (Diff / Office / Terminal)
    let rtabs_en: const u8[:][3] = ["Diff", "Office", "Terminal"];
    let rtabs_zh: const u8[:][3] = ["Diff", "Office 表格", "终端"];
    var rtab_bar = kui_ui::div(ui).w_full().h(40.0).px_pad(10.0).border_b_1().border_color(p.line).flex_row().items_center().gap(6.0);
    for i in 0..3 {
        let sel = right_tab == i;
        rtab_bar = rtab_bar.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 10 + i)).h(28.0).px_pad(10.0).rounded(7.0).cursor_pointer()
                .bg(if sel { p.card } else { kgpui::transparent_black() })
                .border_1().border_color(if sel { p.line } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, if en { rtabs_en[i] } else { rtabs_zh[i] }).text_size(11.5).font_medium().text_color(if sel { p.ink } else { p.muted }))
        );
    }

    var right_body = kui_ui::div(ui).w_full().flex_1().p(12.0).flex_col().gap(10.0);
    if right_tab == 0 {
        let subs_zh: const u8[:][4] = ["更改 1", "历史", "PR", "议题"];
        let subs_en: const u8[:][4] = ["Changes 1", "History", "PR", "Issues"];
        var sub_bar = kui_ui::div(ui).flex_row().items_center().gap(2.0).p(2.0).rounded(8.0).bg(p.subtle);
        for i in 0..4 {
            let sel = sub_tab == i;
            sub_bar = sub_bar.child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 20 + i)).h(24.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                    .bg(if sel { p.card } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, if en { subs_en[i] } else { subs_zh[i] }).text_size(11.0).font_medium().text_color(if sel { p.ink } else { p.muted }))
            );
        }
        right_body = right_body
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                    .child(sub_bar)
                    .child(kui_ui::text_el(ui, "main ▾").text_size(11.0).font_mono().text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).w_full().px_pad(4.0).py_pad(2.0).flex_row().items_center().gap(10.0)
                    .child(kui_ui::text_el(ui, "↻   ···   ✓").text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, if en { "Draft review" } else { "起草审查" }).text_size(11.5).font_medium().text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
                    .child(
                        kui_ui::div(ui).w_full().px_pad(12.0).py_pad(8.0).bg(p.panel).border_b_1().border_color(p.line)
                            .flex_row().items_center().justify_between()
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                    .child(kui_ui::text_el(ui, "▾").text_size(11.0).text_color(p.faint))
                                    .child(kui_ui::div(ui).px_pad(4.0).py_pad(1.0).rounded(4.0).bg(p.amber.with_alpha(0.18)).child(kui_ui::text_el(ui, "~").text_size(10.0).font_mono().text_color(p.amber)))
                                    .child(kui_ui::text_el(ui, "reading_time.k").text_size(11.5).font_mono().font_medium().text_color(p.ink))
                                    .child(kui_ui::text_el(ui, "src").text_size(10.5).text_color(p.faint))
                            )
                            .child(
                                kui_ui::div(ui).flex_row().gap(6.0)
                                    .child(kui_ui::text_el(ui, "+13").text_size(11.0).font_mono().font_semibold().text_color(p.green))
                                    .child(kui_ui::text_el(ui, "-1").text_size(11.0).font_mono().font_semibold().text_color(p.red))
                            )
                    )
                    .child(diff_line(ui, p, "5", "-", "    words / WORDS_PER_MINUTE", 2))
                    .child(diff_line(ui, p, "5", "+", "    max((words + 219) / 220, 1)", 1))
                    .child(diff_line(ui, p, "6", "+", "}", 1))
                    .child(diff_line(ui, p, "8", "+", "test \"counts_partial_minutes\" {", 1))
                    .child(diff_line(ui, p, "9", "+", "    assert(minutes(0) == 1);", 1))
                    .child(diff_line(ui, p, "10", "+", "    assert(minutes(220) == 1);", 1))
                    .child(diff_line(ui, p, "11", "+", "    assert(minutes(221) == 2);", 1))
                    .child(diff_line(ui, p, "12", "+", "}", 1))
            );
    } else if right_tab == 1 {
        right_body = right_body.child(
            kui_ui::div(ui).w_full().p(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, "reading_time_audit.xlsx").text_size(12.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, "Row 1 · Quick note (0 words)   : 0m -> 1m").text_size(11.5).font_mono().text_color(p.muted))
                .child(kui_ui::text_el(ui, "Row 2 · Daily log (220 words)  : 1m -> 1m").text_size(11.5).font_mono().text_color(p.muted))
                .child(kui_ui::text_el(ui, "Row 3 · Field note (221 words) : 1m -> 2m").text_size(11.5).font_mono().text_color(p.green))
        );
    } else {
        right_body = right_body.child(
            kui_ui::div(ui).w_full().p(12.0).rounded(12.0).bg(p.ink).flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, "$ k test src/reading_time.k").text_size(11.5).font_mono().text_color(p.card))
                .child(kui_ui::text_el(ui, "ok counts_partial_minutes (0.01s)").text_size(11.5).font_mono().text_color(p.green))
                .child(kui_ui::text_el(ui, "1 passed, 0 failed").text_size(11.5).font_mono().text_color(p.card.with_alpha(0.75)))
        );
    }

    let right_pane = kui_ui::div(ui).w(340.0).h_full().bg(p.panel).flex_col()
        .child(rtab_bar)
        .child(right_body);

    let st1 .= ui.state_of(kui_ui::eid_index(base, 1)); st1.int_val = right_tab;
    let st2 .= ui.state_of(kui_ui::eid_index(base, 2)); st2.int_val = sub_tab;
    let st3 .= ui.state_of(kui_ui::eid_index(base, 3)); st3.bool_val = sent_followup;

    kui_ui::div(ui).w_full().h_full().bg(p.page).flex_row().overflow_hidden()
        .child(sidebar)
        .child(center_pane)
        .child(right_pane)
}

// =========================================================================
// 4. kense-klang — K Language Native Compiler & LSP IDE
// =========================================================================

fn code_line(ui: kui_ui::Ui&, p: kui::ProPalette, lno: const u8[:], txt: const u8[:], inlay: const u8[:], tone: kgpui::Hsla, show_inlay: bool) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().h(22.0).px_pad(12.0).flex_row().items_center().gap(12.0)
        .child(kui_ui::div(ui).w(20.0).flex_row().justify_end().child(kui_ui::text_el(ui, lno).text_size(11.0).font_mono().text_color(p.faint)))
        .child(kui_ui::text_el(ui, txt).text_size(12.0).font_mono().text_color(tone));
    if show_inlay && inlay.len > 0 {
        row = row.child(
            kui_ui::div(ui).px_pad(6.0).py_pad(1.0).rounded(4.0).bg(p.subtle)
                .child(kui_ui::text_el(ui, inlay).text_size(10.5).font_mono().text_color(p.muted))
        );
    }
    row
}

fn render_kense_klang(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let en = !ui.chinese;
    let base = kui_ui::eid_hash("kense-klang-st");
    var file_idx = ui.state_of(kui_ui::eid_index(base, 1)).int_val;
    let st_flags .= ui.state_of(kui_ui::eid_index(base, 2));
    if !st_flags.initialized {
        st_flags.initialized = true;
        st_flags.int_val = 1; // bit0=inlay_hints(true), bit1=e0312(false), bit2..=run_count
    }
    let fv = st_flags.int_val;
    var inlay_on = (fv & 1) != 0;
    var e0312_on = (fv & 2) != 0;
    var run_count = 1 + (fv >> 2);

    for i in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + i)) { file_idx = i; }
        if ui.was_clicked(kui_ui::eid_index(base, 20 + i)) { file_idx = i; }
    }
    if ui.was_clicked(kui_ui::eid_index(base, 30)) { run_count += 1; }
    if ui.was_clicked(kui_ui::eid_index(base, 31)) { e0312_on = !e0312_on; }
    if ui.was_clicked(kui_ui::eid_index(base, 32)) { inlay_on = !inlay_on; }

    let fnames: const u8[:][3] = ["graph_csr.k", "02_memory.k", "respond.k"];

    let titlebar = kui_ui::div(ui).w_full().h(34.0).px_pad(12.0).bg(p.panel).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).size(10.0).rounded_full().bg(kui_ui::rgb(0xff5f57)))
                        .child(kui_ui::div(ui).size(10.0).rounded_full().bg(kui_ui::rgb(0xfebc2e)))
                        .child(kui_ui::div(ui).size(10.0).rounded_full().bg(kui_ui::rgb(0x28c840)))
                )
                .child(kui_ui::text_el(ui, "←  →").text_size(11.5).text_color(p.faint))
        )
        .child(
            kui_ui::div(ui).h(22.0).px_pad(36.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line)
                .flex_row().items_center().justify_center().gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Search, 11.0, p.faint))
                .child(kui_ui::text_el(ui, str("klang — ", fnames[file_idx])).text_size(11.0).font_mono().text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 13.5, p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 13.5, p.muted))
        );

    // VS Code Activity Bar (leftmost 42px vertical icon rail matching kense-klang-zh-dark.jpg 1:1!)
    let activity_bar = kui_ui::div(ui).w(42.0).h_full().py_pad(8.0).bg(p.panel).border_r_1().border_color(p.line)
        .flex_col().items_center().justify_between()
        .child(
            kui_ui::div(ui).w_full().flex_col().items_center().gap(14.0)
                .child(
                    kui_ui::div(ui).w_full().h(32.0).relative()
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::div(ui).absolute().left(0.0).top(4.0).w(2.0).h(24.0).bg(p.blue))
                        .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 16.0, p.ink))
                )
                .child(kui::pro_icon(ui, kui::ProIcon.Search, 16.0, p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 16.0, p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.Bolt, 15.0, p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.Grid, 16.0, p.muted))
        )
        .child(kui::pro_icon(ui, kui::ProIcon.Settings, 16.0, p.muted));

    // Explorer sidebar
    var explorer = kui_ui::div(ui).w(176.0).h_full().p(10.0).bg(p.panel).border_r_1().border_color(p.line)
        .flex_col().justify_between();
    var file_list = kui_ui::div(ui).w_full().flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, if en { "EXPLORER · KLANG" } else { "资源管理器 · KLANG" }).text_size(10.0).font_semibold().text_color(p.faint));
    for i in 0..3 {
        let sel = file_idx == i;
        file_list = file_list.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 10 + i)).w_full().h(26.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.blue.with_alpha(0.11) } else { kgpui::transparent_black() })
                .flex_row().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, "K").text_size(11.0).font_semibold().text_color(if sel { p.blue } else { p.muted }))
                .child(kui_ui::text_el(ui, fnames[i]).text_size(11.5).font_mono().text_color(if sel { p.ink } else { p.muted }))
        );
    }
    file_list = file_list
        .child(kui_ui::div(ui).pt(14.0).pb(4.0).child(kui_ui::text_el(ui, if en { "OUTLINE" } else { "大纲 · OUTLINE" }).text_size(10.0).font_semibold().text_color(p.faint)))
        .child(kui_ui::text_el(ui, "  Vertex (u32 in dist)").text_size(11.0).font_mono().text_color(p.muted))
        .child(kui_ui::text_el(ui, "  EdgeEnd (upto out)").text_size(11.0).font_mono().text_color(p.muted))
        .child(kui_ui::text_el(ui, "  bfs(src, start)").text_size(11.0).font_mono().font_medium().text_color(p.blue))
        .child(kui_ui::text_el(ui, "  main()").text_size(11.0).font_mono().text_color(p.muted));

    explorer = explorer
        .child(file_list)
        .child(
            kui_ui::div(ui).w_full().px_pad(8.0).py_pad(5.0).rounded(7.0).bg(p.card).border_1().border_color(p.line)
                .child(kui_ui::text_el(ui, "● klang-language.vsix").text_size(10.5).font_mono().text_color(p.green))
        );

    // Editor top tabs + actions
    var tab_strip = kui_ui::div(ui).flex_row().items_center();
    for i in 0..3 {
        let sel = file_idx == i;
        tab_strip = tab_strip.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 20 + i)).h(34.0).px_pad(12.0).cursor_pointer()
                .bg(if sel { p.card } else { p.panel }).border_r_1().border_color(p.line)
                .flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, "K").text_size(11.0).font_semibold().text_color(if sel { p.ink } else { p.faint }))
                .child(kui_ui::text_el(ui, fnames[i]).text_size(11.5).font_mono().text_color(if sel { p.ink } else { p.muted }))
        );
    }

    let editor_head = kui_ui::div(ui).w_full().h(34.0).bg(p.panel).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between()
        .child(tab_strip)
        .child(
            kui_ui::div(ui).pr(10.0).flex_row().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 30)).h(24.0).px_pad(10.0).rounded(6.0).bg(p.green.with_alpha(0.14)).cursor_pointer()
                        .flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, "▷ Run with JIT").text_size(11.0).font_semibold().text_color(p.green))
                )
                .child(
                    kui_ui::div(ui).h(24.0).px_pad(8.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line)
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, "Emit C99 / WASI").text_size(10.5).font_mono().text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 31)).h(24.0).px_pad(8.0).rounded(6.0)
                        .bg(if e0312_on { p.red } else { p.red.with_alpha(0.14) }).cursor_pointer()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, if en { "⚠ Test E0312" } else { "⚠ 测试 E0312" }).text_size(10.5).font_medium().text_color(if e0312_on { kgpui::white() } else { p.red }))
                )
        );

    let breadcrumb = kui_ui::div(ui).w_full().h(28.0).px_pad(12.0).bg(p.card).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between()
        .child(kui_ui::text_el(ui, str("bench › klang › ", fnames[file_idx], " › checkfree fn bfs")).text_size(11.0).font_mono().text_color(p.muted))
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 32)).flex_row().items_center().gap(6.0).cursor_pointer()
                .child(kui_ui::div(ui).w(24.0).h(14.0).rounded_full().bg(if inlay_on { p.green } else { p.line }))
                .child(kui_ui::text_el(ui, "Inlay Hints").text_size(10.5).font_mono().text_color(if inlay_on { p.green } else { p.muted }))
        );

    let code_body = kui_ui::div(ui).w_full().flex_1().min_h(0.0).overflow_hidden().py_pad(4.0).bg(p.card).flex_col().gap(0.0)
        .child(code_line(ui, p, "1", "// CSR breadth-first search · 0 runtime bounds checks", "", p.green, inlay_on))
        .child(code_line(ui, p, "2", "var dist: i32[>..] = [];", "// data-stack arena", p.ink, inlay_on))
        .child(code_line(ui, p, "3", "type Vertex = u32 in dist;", "// 0 <= v < dist.len", p.blue, inlay_on))
        .child(code_line(ui, p, "4", "var out: Vertex[>..] = [];  type EdgeEnd = u32 upto out;", "", p.ink, inlay_on))
        .child(kui_ui::div(ui).pl(44.0).py_pad(1.0).child(kui_ui::text_el(ui, "1 instantiation  |  checkfree verified (0 bounds checks)").text_size(10.0).font_mono().text_color(p.faint)))
        .child(code_line(ui, p, "5", "checkfree fn bfs(src: Vertex, start: EdgeEnd[>..]& ) -> i64 {", "", p.blue, inlay_on).bg(p.subtle.with_alpha(0.55)))
        .child(code_line(ui, p, "6", "    assert(start.len > dist.len);", "// proves start[u + 1]", p.ink, inlay_on))
        .child(code_line(ui, p, "7", "    dist[src] = 0; q.push(src);", "", p.ink, inlay_on))
        .child(code_line(ui, p, "8", "    for k in start[u]..start[u as i64 + 1] {", "", p.blue, inlay_on))
        .child(code_line(ui, p, "9", "        let w = out[k];", ": Vertex", p.ink, inlay_on))
        .child(code_line(ui, p, "10", "        if dist[w] < 0 { dist[w] = d + 1; q.push(w); }", "", if e0312_on { p.red } else { p.ink }, inlay_on))
        .child(code_line(ui, p, "11", "    } }", "", p.ink, inlay_on))
        .child(kui_ui::div(ui).pl(44.0).py_pad(1.0).child(kui_ui::text_el(ui, "▶ Run with JIT  |  Generate C").text_size(10.0).font_mono().text_color(p.faint)))
        .child(code_line(ui, p, "12", "fn main() { print(bfs(0, start)); }", "", p.blue, inlay_on));

    let term_status = if e0312_on {
        "error[E0312]: cannot prove index `w` in bounds without `type Vertex = u32 in dist`"
    } else {
        "[ok] 0 errors, 0 warnings · checkfree fn bfs verified (0 bounds checks)"
    };
    let bottom_panel = kui_ui::div(ui).w_full().h(124.0).flex_none().overflow_hidden().bg(p.panel).border_t_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).w_full().h(28.0).px_pad(12.0).border_b_1().border_color(p.line).flex_row().items_center().gap(16.0)
                .child(kui_ui::text_el(ui, str(if en { "PROBLEMS " } else { "问题 PROBLEMS " }, if e0312_on { "1" } else { "0" })).text_size(10.5).font_mono().text_color(if e0312_on { p.red } else { p.muted }))
                .child(kui_ui::text_el(ui, "OUTPUT · k lsp").text_size(10.5).font_mono().text_color(p.muted))
                .child(
                    kui_ui::div(ui).h_full().relative().flex_row().items_center()
                        .child(kui_ui::text_el(ui, if en { "TERMINAL" } else { "终端 TERMINAL" }).text_size(10.5).font_mono().font_semibold().text_color(p.ink))
                        .child(kui_ui::div(ui).absolute().left(0.0).right(0.0).bottom(0.0).h(2.0).bg(p.blue))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_1().p(10.0).flex_col().gap(3.5)
                .child(kui_ui::text_el(ui, "$ k lsp --version").text_size(11.0).font_mono().text_color(p.blue))
                .child(kui_ui::text_el(ui, "k 0.2.2 language-server · entryFile = bench/klang/graph_csr.k").text_size(11.0).font_mono().text_color(p.muted))
                .child(kui_ui::text_el(ui, str("$ k check --diagnostics json bench/klang/", fnames[file_idx])).text_size(11.0).font_mono().text_color(p.blue))
                .child(kui_ui::text_el(ui, term_status).text_size(11.0).font_mono().font_medium().text_color(if e0312_on { p.red } else { p.green }))
                .child(kui_ui::text_el(ui, if en { "$ Run k run --jit or k check ..." } else { "$ 输入 k run --jit 或 k check 回车执行 ..." }).text_size(10.5).font_mono().text_color(p.faint))
        );

    let statusbar = kui_ui::div(ui).w_full().h(22.0).pr(10.0).bg(p.panel).border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).h_full().flex_row().items_center().gap(10.0)
                .child(
                    kui_ui::div(ui).w(34.0).h_full().bg(kui_ui::rgb(0x007acc))
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, "><").text_size(10.0).font_mono().font_semibold().text_color(kgpui::white()))
                )
                .child(kui_ui::text_el(ui, str("main*   ✓ K   ▷ Run (#", run_count, ")")).text_size(10.5).font_mono().text_color(p.muted))
        )
        .child(kui_ui::text_el(ui, "Ln 5, Col 1   Spaces: 4   UTF-8   K").text_size(10.5).font_mono().text_color(p.faint));

    let sf1 .= ui.state_of(kui_ui::eid_index(base, 1)); sf1.int_val = file_idx;
    let sf2 .= ui.state_of(kui_ui::eid_index(base, 2));
    sf2.int_val = ((run_count - 1) << 2) | (if e0312_on { 2 } else { 0 }) | (if inlay_on { 1 } else { 0 });

    kui_ui::div(ui).w_full().h_full().bg(p.page).flex_col().overflow_hidden()
        .child(titlebar)
        .child(
            kui_ui::div(ui).w_full().flex_1().flex_row().items_stretch()
                .child(activity_bar)
                .child(explorer)
                .child(
                    kui_ui::div(ui).flex_1().h_full().flex_col()
                        .child(editor_head)
                        .child(breadcrumb)
                        .child(code_body)
                        .child(bottom_panel)
                )
        )
        .child(statusbar)
}

fn try_render_kense_showcase(ui: kui_ui::Ui&, id: const u8[:]) -> kui_ui::El, bool {
    if id == "kense-gateway" { return render_kense_gateway(ui), true; }
    if id == "kense-sandbox" { return render_kense_sandbox(ui), true; }
    if id == "kense-workbench" { return render_kense_workbench(ui), true; }
    if id == "kense-klang" { return render_kense_klang(ui), true; }
    return kui_ui::div(ui), false;
}
