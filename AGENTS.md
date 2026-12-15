## Godot 插件目录与导出

### 目录划分

- 每个插件放在 `addons/<插件名>/`。根目录保留 `plugin.cfg` 和它指向的 `plugin.gd`。入口负责注册菜单、面板和导出回调，具体功能放入对应目录。遵循本规范并交由 `addons/build_tools/` 统一处理导出的插件，在 `plugin.cfg` 的 `[plugin]` 节声明 `export_layout="standard"`（可选 `editor_exclude` 排除仅供编辑器使用的项目配置文件），以避免误伤第三方插件。
- 编辑器面板、检查器、导入和构建工具放在 `editor/`。需要在 Godot 编辑器内执行的脚本使用 `@tool`。纯编辑器插件只需创建 `editor/`。
- 跨平台的游戏运行时代码直接放在 `runtime/`。原生专用代码放在 `runtime/native/`，例如原生热更和断点续传。小游戏宿主专用代码放在 `runtime/minigame/`，例如微信 `wx` 分包桥接。常规浏览器 Web 专用代码放在 `runtime/web/`。按实际需要创建平台目录。
- 多个原生平台共用的脚本直接放在 `runtime/native/`。某个系统独有的实现按需放入 `runtime/native/windows/`、`runtime/native/macos/`、`runtime/native/linux/`、`runtime/native/android/` 或 `runtime/native/ios/`。
- 多个小游戏宿主共用的脚本直接放在 `runtime/minigame/`。微信小游戏专属实现按需放入 `runtime/minigame/wechat/`，字节跳动小游戏专属实现按需放入 `runtime/minigame/bytedance/`。

### 依赖与导出

- 编辑器代码可以引用公共运行时代码。导出后的运行时应能独立加载公共层。公共脚本和场景避免对编辑器或平台专属脚本建立静态引用。需要在 F5 中访问编辑器适配器，或按平台切换实现时，先判断环境，再用 `load()` 动态加载对应脚本。
- 导出时排除插件入口、`editor/` 和仅供编辑器使用的配置。使用「导出选定资源」时，启用 `addons/build_tools/` 会在导出开始时按目标平台自动补入对应 `runtime/` 脚本（或将动态加载的平台脚本显式加入对应预设）。
  - 原生包包含公共层、`runtime/native/` 根目录中的共用脚本和目标系统的子目录，排除其他系统的子目录、`runtime/minigame/` 及 `runtime/web/`。
  - 小游戏包包含公共层、`runtime/minigame/` 根目录中的共用脚本和目标宿主的子目录，排除其他宿主的子目录、`runtime/native/` 及 `runtime/web/`。
  - 常规浏览器 Web 包包含公共层及 `runtime/web/`，排除 `runtime/native/` 和 `runtime/minigame/`。
- 目录名用于表达代码职责，实际打包范围由导出预设或 `EditorExportPlugin` 决定。使用导出回调排除 GDScript 时，让过滤回调先于 Godot 的 `GDScript` 导出插件运行，以免待排除脚本已被编译并写入包。

### 调整与验证

- 移动 `.gd` 时一并移动对应的 `.gd.uid`，并更新场景、脚本引用、导出预设、构建命令和文档中的路径。
- 调整目录后验证编辑器插件入口和受影响的功能。改动涉及导出范围时，检查对应 ZIP 或 PCK，确认所需脚本已入包，编辑器脚本和另一平台的专属脚本已排除。
