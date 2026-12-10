# Rikka（已归档）

2026-12-10 归档。Rikka 0.4.10 在本机（Intel Iris Xe + NVIDIA RTX 3050 混合显卡）上启动后黑屏，只有鼠标。

日志 `~/.local/state/rikka/shell.log`：

```
selected GPU: NVIDIA GeForce RTX 3050 4GB Laptop GPU
ERROR rikka_ui_host::painter: failed to paint frame: Vulkan call failed:
compositor accepts no buffer format this GPU can export
```

原因是 compositor 在 Intel 核显上合成，而 shell 独立选择了 NVIDIA 独显，跨厂商 dmabuf 格式不兼容。尝试过在会话启动脚本里把 Vulkan 限制到 compositor 使用的显卡（`VK_DRIVER_FILES` + `VK_LOADER_DRIVERS_SELECT`），但实际启动仍然黑屏，因此不再启用。

目录名以 `_` 开头，`import-tree` 会忽略它。`de.nix` 中的 `rikka` 导入和 flake 的 `rikka` input 已移除。
