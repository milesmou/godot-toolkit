# Godot Toolkit

使用 Godot 4.8 打开根目录的 `project.godot`。按 F5 可查看两张示例纹理。

## 插件列表

### 1. 构建工具插件（`addons/build_tools/`）

通用构建与导出插件，当前提供**标准插件目录导出过滤与目标平台脚本自动补包**功能，后续可扩展其他构建能力。

- 入口：`addons/build_tools/plugin.gd`
- 导出过滤模块：`addons/build_tools/editor/addon_export_filter.gd`
- **不误伤第三方插件**：仅对 `plugin.cfg` 的 `[plugin]` 节中显式声明了 `export_layout="standard"` 的插件生效；未声明该字段的第三方插件完全不会被过滤或修改。
- **可选额外排除**：若插件存在仅供编辑器使用的项目级配置文件，可在其 `plugin.cfg` 的 `[plugin]` 节中通过 `editor_exclude` 声明（支持逗号分隔字符串或 `PackedStringArray`，例如 `editor_exclude="res://texture_compression.cfg"`）。

### 2. 纹理压缩管理插件（`addons/texture_compression_manager/`）

1. 等待编辑器完成首次导入，通过「项目 → 工具 → 纹理压缩管理」打开已启用的插件。
2. 点击「预览」。初始配置为有损压缩，质量为 0.7。预览会显示一张待修改纹理（`compressible.png`）和一张排除纹理（`keep_lossless.png`）。
3. 点击「应用并重导入」。再次预览时，`compressible.png` 应显示为已符合。在「文件系统」中选中纹理后，可以在「导入」面板检查压缩模式；排除纹理仍为无损。

插件入口是 `addons/texture_compression_manager/plugin.gd`，对话框和纹理导入逻辑位于插件的 `editor/` 目录。项目设置保存在 `texture_compression.cfg`。插件启用时，导出会排除插件入口、编辑器脚本和纹理压缩配置。

---

## Godot 插件目录与导出规范

### 目录划分

- 每个插件放在 `addons/<插件名>/`。根目录保留 `plugin.cfg` 和它指向的 `plugin.gd`。入口负责注册菜单、面板和导出回调，具体功能放入对应目录。
- 遵循本规范并希望由 `addons/build_tools/` 统一处理导出过滤与自动补包的插件，需在 `plugin.cfg` 的 `[plugin]` 节中显式声明：

  ```ini
  [plugin]
  name="My Addon"
  script="plugin.gd"
  export_layout="standard"
  ; 可选：仅供编辑器使用的项目级配置文件
  ; editor_exclude="res://my_editor_only.cfg"
  ```

- 编辑器面板、检查器、导入和构建工具放在 `editor/`。需要在 Godot 编辑器内执行的脚本使用 `@tool`。纯编辑器插件只需创建 `editor/`。
- 跨平台的游戏运行时代码直接放在 `runtime/`。按实际需要创建平台目录：
  - 原生专用代码放在 `runtime/native/`（例如原生热更和断点续传）。多个原生平台共用的脚本直接放在 `runtime/native/`；某个系统独有的实现按需放入 `runtime/native/windows/`、`runtime/native/macos/`、`runtime/native/linux/`、`runtime/native/android/` 或 `runtime/native/ios/`。
  - 小游戏宿主专用代码放在 `runtime/minigame/`（例如微信 `wx` 分包桥接）。多个小游戏宿主共用的脚本直接放在 `runtime/minigame/`；微信小游戏专属实现按需放入 `runtime/minigame/wechat/`，字节跳动小游戏（抖音 / TikTok）专属实现按需放入 `runtime/minigame/bytedance/`。
  - 常规浏览器 Web 专用代码按需放在 `runtime/web/`。

### 依赖与导出

- 编辑器代码可以引用公共运行时代码。导出后的运行时应能独立加载公共层。公共脚本和场景避免对编辑器或平台专属脚本建立静态引用。需要在 F5 中访问编辑器适配器，或按平台切换实现时，先判断环境，再用 `load()` 动态加载对应脚本。
- 导出时排除插件入口、`editor/` 和仅供编辑器使用的配置（`editor_exclude`）：
  - **原生包**：包含 `runtime/` 公共层、`runtime/native/` 根目录中的共用脚本和目标系统的子目录，排除其他系统的子目录、`runtime/minigame/` 及 `runtime/web/`。
  - **小游戏包**（含 `minigame` feature）：包含 `runtime/` 公共层、`runtime/minigame/` 根目录中的共用脚本和目标宿主的子目录，排除其他宿主的子目录、`runtime/native/` 及 `runtime/web/`。
  - **常规浏览器 Web 包**（含 `web` 且不含 `minigame` feature）：包含 `runtime/` 公共层及 `runtime/web/`，排除 `runtime/native/` 和 `runtime/minigame/`。
- 使用「导出选定场景/资源」模式时，`addons/build_tools/` 会在 `_export_begin()` 中按上述规则自动扫描目标平台所需的 `runtime/` 脚本并通过 `add_file()` 补入 PCK（自动跳过已选中文件及 Autoload），无需手动勾选。
- 目录名用于表达代码职责，实际打包范围由导出预设或 `EditorExportPlugin` 决定。使用导出回调排除 GDScript 时，让过滤回调先于 Godot 的 `GDScript` 导出插件运行（如名称以 `"0 "` 开头），以免待排除脚本已被编译并写入包。

### 调整与验证

- 移动 `.gd` 时一并移动对应的 `.gd.uid`，并更新场景、脚本引用、导出预设、构建命令和文档中的路径。
- 调整目录后验证编辑器插件入口和受影响的功能。改动涉及导出范围时，检查对应 ZIP 或 PCK，确认所需脚本已入包，编辑器脚本和另一平台的专属脚本已排除，且第三方插件未被误删。
