# Godot Toolkit Demo

使用 Godot 4.8 打开根目录的 `project.godot`。按 F5 可查看两张示例纹理。

## 试用纹理压缩插件

1. 等待编辑器完成首次导入，通过「项目 → 工具 → 纹理压缩管理」打开已启用的插件。
2. 点击「预览」。初始配置为有损压缩，质量为 0.7。预览会显示一张待修改纹理（`compressible.png`）和一张排除纹理（`keep_lossless.png`）。
3. 点击「应用并重导入」。再次预览时，`compressible.png` 应显示为已符合。在「文件系统」中选中纹理后，可以在「导入」面板检查压缩模式；排除纹理仍为无损。

插件入口是 `addons/texture_compression_manager/plugin.gd`，对话框和纹理导入逻辑位于插件的 `editor/` 目录。项目设置保存在 `texture_compression.cfg`。插件启用时，导出会排除插件入口、编辑器脚本和纹理压缩配置。
