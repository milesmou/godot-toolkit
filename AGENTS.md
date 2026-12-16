## Godot 插件开发规范

### 目录与命名

- 每个插件放在 `addons/<插件名>/`，目录名和 plugin.cfg 中的 name 统一使用 `kebab-case`（如 `build-tools`、`texture-compression-manager`），仅使用小写字母、数字和连字符，禁止空格、大写和特殊字符，且保持唯一。单个插件必须自包含，所有运行和编辑依赖都在 `addons/<插件名>/` 内部，严禁引用根目录 `demo/`、`test/` 等外部路径，确保下游按目录拉取即可独立运行。
- 根目录保留 `plugin.cfg` 和它指向的 `plugin.gd`（及 `.uid`），顶层仅包含 `editor/`、`runtime/`（以及可选的许可证/说明文件），不要在插件根或顶层 `addons/` 下拆分多个平级辅助目录。`plugin.gd` 仅负责轻量注册与对称清理（`_exit_tree()` 必须完整注销菜单、控件、导出插件与信号），具体实现放入对应子目录。
- 遵循本规范并交由 `addons/build-tools/` 统一处理导出的插件，在 `plugin.cfg` 的 `[plugin]` 节声明 `export_layout="standard"`（可选 `editor_exclude` 排除仅供编辑器使用的项目级配置文件），以避免误伤第三方插件。
- 编辑器面板、检查器、导入和构建工具放在 `editor/`，编辑器内执行的脚本使用 `@tool`。纯编辑器插件只需创建 `editor/`。
- 跨平台的游戏运行时代码直接放在 `runtime/`，按需创建平台目录：
  - 原生专用代码放在 `runtime/native/`；多原生平台共用脚本或跨原生扩展（如 FFmpeg GDExtension）放在 `runtime/native/` 根目录或独立功能子目录（如 `runtime/native/ffmpeg/`），单系统实现及平台专属 GDExtension / AAR 放入 `windows/`、`macos/`、`linux/`、`android/` 或 `ios/`（同一系统有多个独立扩展时可在其下再建子目录，如 `windows/dx11/`、`windows/native_video/`）。
  - 原生 C++/Java 构建源码放在对应平台目录下的 `src/`（如 `runtime/native/android/src/`、`runtime/native/windows/src/`），并在 `src/` 内放置 `.gdignore` 避免 Godot 扫描非游戏资源；本地编译或下载的二进制产物（`.dll`/`.so`/`.dylib`/`.aar`/`.gdextension` 等）在 `.gitignore` 中按具体路径或后缀精确忽略，避免误忽略同级 `src/` 源码。
  - 小游戏宿主专用代码及 JS 桥接脚本等宿主运行时资源放在 `runtime/minigame/`；多宿主共用放在 `runtime/minigame/` 根目录，专属实现按需放入 `wechat/` 或 `bytedance/`。
  - 常规浏览器 Web 专用代码按需放在 `runtime/web/`。

### 依赖与导出

- 编辑器代码可以引用公共运行时代码；导出后的运行时必须能独立加载公共层。公共脚本和场景禁止对 `editor/` 或平台专属脚本建立静态引用（避免 `preload()` 或静态类型依赖）。需要在 F5 中访问编辑器适配器或按平台切换实现时，先通过 `OS.has_feature(...)` 判断环境，再用 `ResourceLoader.exists()` + `load()` 动态加载对应脚本；动态加载对象的成员改用基类（如 `RefCounted` / `Object`）标注，对其方法返回值避免无类型推导的 `:=`（应显式标注类型或做类型转换）。
- 导出时排除插件入口、`editor/` 和 `editor_exclude` 声明的配置。脚本与其他运行时资源使用相同平台规则。按 README 第 5 节将资源分配给 PCK、平台库导出流程或宿主目录，禁止将平台库当作普通数据补入 PCK。预设需在生成扩展注册清单前排除非目标扩展。
  - 原生包包含公共层、`runtime/native/` 根目录共用脚本和目标系统子目录（`windows`、`macos`、`linux`/`linuxbsd`、`android`、`ios`），排除其他系统子目录、`runtime/minigame/` 及 `runtime/web/`。
  - 小游戏包（含 `minigame` feature）包含公共层、`runtime/minigame/` 根目录共用脚本和目标宿主子目录（`wechat`、`bytedance`/`douyin`/`tiktok`），排除其他宿主子目录、`runtime/native/` 及 `runtime/web/`。
  - 常规浏览器 Web 包（含 `web` 且不含 `minigame` feature）包含公共层及 `runtime/web/`，排除 `runtime/native/` 和 `runtime/minigame/`。
- 目录名用于表达代码职责，实际打包范围由导出预设或 `EditorExportPlugin` 决定。自定义排除 GDScript 的导出插件时，`_get_name()` 需以 `"0 "` 开头，使其先于 Godot 内置 `GDScript` 导出插件运行。

### 调整与验证

- 新增或移动 `.gd`、`.tscn` 时一并提交或移动对应的 `.uid` 文件，并同步更新场景、脚本引用、导出预设、构建命令和文档中的路径。
- 调整目录或导出逻辑后，验证编辑器插件启停与受影响功能，运行相关测试（如 `test/addon_export_filter_test.gd`）；涉及导出范围改动时，检查对应 ZIP 或 PCK，确认目标平台脚本已入包、编辑器脚本与非目标平台脚本已排除，且第三方插件未被误删。

## Godot 插件引用规范

- 业务工程和独立插件测试工程统一使用 `godot-pm`（[milesmou/godot-pm](https://github.com/milesmou/godot-pm)）通过 `packages/packages.json` 和 `packages/packages-lock.json` 按目录拉取外部插件；不再使用 Git Submodule 或 `gd-plug`，也不直接复制外部插件源码提交到业务仓库。
- `addons/godot-pm/`（可通过 Godot Asset Library 或 GitHub Release 安装）、`packages/packages.json` 和 `packages/packages-lock.json` 随业务仓库提交，并在 `project.godot` 的 `[editor_plugins]` 中启用 `res://addons/godot-pm/plugin.cfg`；在 `packages/packages.json` 中统一使用完整 Git URL（如 `https://github.com/owner/repo.git` 或 SSH URL），并通过 `include` 明确列出需要的 `addons/<插件名>` 子目录，避免拉入上游仓库的 `demo/`、`test/` 等文件。
- 联调期可使用 `"branch": "main"`（或通过 `packages/packages.local.json` 配置本机路径覆盖而不污染 `packages/packages-lock.json`）；正式项目或发布分支优先锁定 `"tag"` 或 `"commit"`，并提交 `packages/packages-lock.json` 保证构建可复现。
- `.gitignore` 必须忽略 `packages/packages.local.json` 和所有由 `godot-pm` 拉取的外部插件目录，不得提交外部拉取的插件源码，且不要忽略 `addons/godot-pm/`、`packages/packages.json`、`packages/packages-lock.json` 或本仓库自研插件目录（Git 缓存与同步状态保存在 `.godot/godot-pm/`）。
- 首次克隆后直接用 Godot 编辑器打开工程，`godot-pm` 会自动拉取缺失依赖、启用插件并在需要时重启编辑器；日常可在编辑器菜单「Project → Tools → Package Manager (godot-pm)」执行 Sync、Update 或设置本地覆盖。引用声明 `export_layout="standard"` 的插件时建议同时引入并启用 `addons/build-tools`。
- 外部拉取的插件视为只读依赖：修改应在上游插件仓库完成并提交后，再通过 `godot-pm` 更新同步到业务工程（本地联调期间可使用 `packages/packages.local.json`）。
