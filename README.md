# Godot Toolkit

使用 Godot 4.8 打开根目录的 `project.godot`。按 F5 可查看两张示例纹理。

## 插件列表

### 1. 构建工具插件（`addons/build-tools/`）

通用构建与导出插件，当前提供**标准插件目录导出过滤与目标平台脚本和资源自动补包**功能，后续可扩展其他构建能力。

- 入口：`addons/build-tools/plugin.gd`
- 导出过滤模块：`addons/build-tools/editor/addon_export_filter.gd`
- **不误伤第三方插件**：仅对 `plugin.cfg` 的 `[plugin]` 节中显式声明了 `export_layout="standard"` 的插件生效；未声明该字段的第三方插件完全不会被过滤或修改。
- **可选额外排除**：若插件存在仅供编辑器使用的项目级配置文件，可在其 `plugin.cfg` 的 `[plugin]` 节中通过 `editor_exclude` 声明（支持逗号分隔字符串或 `PackedStringArray`，例如 `editor_exclude="res://texture_compression.cfg"`）。

### 2. 纹理压缩管理插件（`addons/texture-compression-manager/`）

1. 等待编辑器完成首次导入，通过「项目 → 工具 → 纹理压缩管理」打开已启用的插件。
2. 点击「预览」。初始配置为有损压缩，质量为 0.7。预览会显示一张待修改纹理（`compressible.png`）和一张排除纹理（`keep_lossless.png`）。
3. 点击「应用并重导入」。再次预览时，`compressible.png` 应显示为已符合。在「文件系统」中选中纹理后，可以在「导入」面板检查压缩模式；排除纹理仍为无损。

插件入口是 `addons/texture-compression-manager/plugin.gd`，对话框和纹理导入逻辑位于插件的 `editor/` 目录。项目设置保存在 `texture_compression.cfg`。插件启用时，导出会排除插件入口、编辑器脚本和纹理压缩配置。

---

## Godot 插件开发规范

### 1. 目录结构与命名

- 每个插件位于 `addons/<插件名>/`，目录名和 plugin.cfg 中的 name 统一使用 `kebab-case`（如 `build-tools`、`texture-compression-manager`），仅使用小写字母、数字和连字符，禁止空格、大写和特殊字符，避免跨仓库引入时发生命名冲突。
- **单插件自包含**：插件运行和编辑所需的脚本、场景、资源、原生扩展（GDExtension / Android AAR）、原生构建源码（C++/Java）及小游戏 JS 桥接脚本等必须全部收拢在 `addons/<插件名>/` 内部，严禁引用仓库根目录的 `demo/`、`test/` 等外部路径，也不要在顶层 `addons/` 下为同一插件拆分多个平级辅助目录，确保下游项目按单目录拉取即可独立使用。
- 顶层 `addons/<插件名>/` 保持极简，仅保留 `plugin.cfg`、`plugin.gd`（及 `.uid`）、`editor/`、`runtime/`（以及可选的许可证/说明文件）。
- 同一仓库内包含多个插件时，各插件目录之间保持解耦；若需协同，应通过配置约定（如 `export_layout="standard"`）而非硬编码跨插件路径。

标准目录布局如下（按实际需要创建子目录，纯编辑器插件只需 `editor/`）：

```text
addons/<插件名>/
├── plugin.cfg                  # 插件清单与导出声明
├── plugin.gd                   # 编辑器插件入口（仅做注册/反注册）
├── editor/                     # 编辑器面板、检查器、导入/导出与构建脚本（@tool）
└── runtime/                    # 跨平台公共运行时代码
    ├── native/                 # 多原生平台共用的运行时代码（如热更、本地媒体解析）
    │   ├── <跨原生扩展>/       # 可选：跨多原生平台的 GDExtension（如 ffmpeg/，内含 src/ + .gdignore）
    │   ├── windows/            # Windows 专属脚本、GDExtension（如 dx11/）及 src/（含 .gdignore）
    │   ├── macos/              # macOS 专属实现
    │   ├── linux/              # Linux 专属脚本、GDExtension 及 src/（含 .gdignore）
    │   ├── android/            # Android 专属脚本、AAR 及 src/（含 .gdignore）
    │   └── ios/                # iOS 专属实现
    ├── minigame/               # 多小游戏宿主共用的运行时代码及 JS 桥接脚本
    │   ├── wechat/             # 微信小游戏专属实现
    │   └── bytedance/          # 字节跳动小游戏（抖音 / TikTok）专属实现
    └── web/                    # 常规浏览器 Web 专属实现
```

### 2. `plugin.cfg` 声明规范

- `[plugin]` 节应完整填写 `name`、`description`、`author`、`version`、`script="plugin.gd"`。
- 遵循本规范并交由 `addons/build-tools/` 统一处理导出过滤与自动补包的插件，必须显式声明 `export_layout="standard"`：

```ini
[plugin]

name="My Addon"
description="Short description of the addon."
author="team_or_author"
version="1.0.0"
script="plugin.gd"
export_layout="standard"
; 可选：仅供编辑器使用的项目级配置文件（支持逗号分隔字符串或 PackedStringArray）
; editor_exclude="res://my_editor_only.cfg"
```

- 未声明 `export_layout="standard"` 的第三方插件不会被 `addons/build-tools/` 过滤或修改，避免误伤。

### 3. 入口脚本与代码分层

- 根目录的 `plugin.gd` 仅负责注册/注销菜单、面板、检查器、`EditorExportPlugin` 等；具体业务逻辑拆入 `editor/`。
- `_exit_tree()` 必须对称清理 `_enter_tree()` 中注册的所有菜单项、节点、导出插件与信号，确保编辑器重载或禁用插件时不残留状态。
- 需要在编辑器内执行的脚本标注 `@tool`。
- 若插件可能在未启用 `addons/build-tools/` 的项目中单独使用，且包含必须排除的编辑器代码，可在插件内自行注册一个名称以 `"0 "` 开头的轻量 `EditorExportPlugin` 作为兜底（参考 `addons/texture-compression-manager/plugin.gd`）。

### 4. 运行时依赖与平台隔离

- 编辑器代码可以引用 `runtime/` 公共运行时代码；导出后的运行时必须能够独立加载，不依赖 `editor/` 或插件入口。
- 公共脚本和场景禁止对 `editor/` 或平台专属目录建立静态引用（避免 `preload()` 或直接类型依赖）。需要在编辑器预览（F5）中访问编辑器适配器，或按平台切换实现时，先通过 `OS.has_feature(...)` 判断环境，再用 `ResourceLoader.exists()` + `load()` 动态加载对应脚本；动态加载的实例字段使用 `RefCounted` / `Object` 标注，对其方法返回值避免无类型推导的 `:=`（应显式标注类型或通过 `str()` 等显式转换，避免 Godot 解析报错）。
- **原生源码与二进制产物共存规范**：
  - C++/Java 原生构建源码统一放在对应平台目录的 `src/` 下（如 `runtime/native/windows/src/`、`runtime/native/android/src/`、`runtime/native/ffmpeg/src/`），并在 `src/` 内放置 `.gdignore`，防止 Godot 扫描或导入非游戏资源。
  - 本地编译或脚本下载生成的二进制产物（`.dll`、`.so`、`.dylib`、`.aar` 及对应 `.gdextension`）直接产出到对应平台目录，便于 Godot 自动发现和 `build-tools` 按平台过滤；若不纳入 Git 仓库，应在 `.gitignore` 中按产物目录或后缀精确忽略，**避免误忽略同级 `src/` 源码**。

### 5. 导出过滤与自动补包

- 导出应用时，在“导出选定场景”或“导出选定资源”模式下，build-tools 会在导出开始时勾选项目默认场景，将它追加到当前预设的 export_files 并保存。支持场景路径与 UID，保留已有选择并尊重显式排除规则。单独导出 .pck 或 .zip 时不改变任何勾选项。若复用已导出应用的预设，资源包也会沿用已保存的默认场景选择。需要不同内容时请使用独立预设。

- 启用 `addons/build-tools/` 后，所有声明 `export_layout="standard"` 的插件在导出时都会排除插件入口、`editor/` 及 `editor_exclude` 声明的配置，并按目标平台导出特征（feature）保留对应的 `runtime/` 内容：
  - **原生包**：包含 `runtime/` 公共层、`runtime/native/` 根目录共用脚本和目标系统子目录（匹配 `windows`、`macos`、`linux` / `linuxbsd`、`android`、`ios`），排除其他系统子目录、`runtime/minigame/` 及 `runtime/web/`。
  - **小游戏包**（含 `minigame` feature）：包含 `runtime/` 公共层、`runtime/minigame/` 根目录共用脚本和目标宿主子目录（匹配 `wechat`、`bytedance` / `douyin` / `tiktok`），排除其他宿主子目录、`runtime/native/` 及 `runtime/web/`。
  - **常规浏览器 Web 包**（含 `web` 且不含 `minigame` feature）：包含 `runtime/` 公共层及 `runtime/web/`，排除 `runtime/native/` 和 `runtime/minigame/`。
- 脚本与其他运行时文件共用上面的平台规则。只扫描已声明标准布局的插件，跳过隐藏目录、符号链接、含 .gdignore 的子目录和 native 下的 src。把源码、构建配置和私密数据放在运行时目录之外。
- 配置、数据、着色器、场景及媒体按原路径加入 PCK。选定资源模式会补入动态加载的脚本、支持的导入资源映射和匹配平台的产物。文件类型见 addon_export_filter.gd 中的 destination。复杂场景的依赖仍应通过 Godot 预设选择。
- 已在 .gdextension 的 libraries 或 dependencies 中声明的库交给 Godot。选定资源模式应在预设 include_filter 中加入目标清单，并通过 exclude_filter 提前排除其他平台目录，否则引擎生成的 extension_list.cfg 可能保留失效路径。示例见视频工程的 export_presets.cfg。
- 独立 DLL、SO 和 dylib 交由目标平台的共享库导出流程，iOS 静态库交由 Xcode 工程。多架构 Android 的 SO 需在文件名或目录中标明 ABI（如 arm64-v8a/libexample.so）。Android 的 AAR/JAR 交给 Gradle，已有自定义注册逻辑的插件在 [plugin] 下设置 android_libraries="custom" 避免重复。
- Web 导出到 HTML 时，JS、MJS 和 WASM 按 addons 下的相对路径放到页面旁。启用配套的 godot-minigame 导出器时，宿主文件放在 js/libs/<插件名>/runtime/ 下。可在 [plugin] 设置 minigame_entry="runtime/minigame/bridge.js"，将入口导入到 game.js 的 adapter 之后。未指定入口的脚本只复制，不自动执行。
- 单独导出 PCK 或资源 ZIP 不等于生成完整应用。包外文件、签名及平台构建步骤应在对应平台完整导出时验证。插件只处理已有文件，不推断缺失库或后端替代关系。
- 目录名仅用于表达职责，实际打包范围由导出预设或 `EditorExportPlugin` 决定。自定义排除 GDScript 的 `EditorExportPlugin` 时，`_get_name()` 需以 `"0 "` 开头，使其先于 Godot 内置的 `GDScript` 导出插件运行，避免待排除脚本已被编译并写入包。

### 6. UID 管理与验证

- 新增或移动 `.gd`、`.tscn` 等资源时，必须一并提交或移动对应的 `.uid` 文件，并同步更新场景、脚本引用、导出预设、构建命令与文档路径。
- 调整目录或导出规则后，需完成以下验证：
  1. 重新打开编辑器，确认插件入口及受影响功能正常启用、禁用与重载。
  2. 运行相关自动化测试（如 `godot --headless --path . --script res://test/addon_export_filter_test.gd`）。
  3. 涉及导出范围改动时，检查生成的 ZIP / PCK，确认目标平台运行时脚本已入包、编辑器脚本与其他平台专属脚本已排除、第三方插件未被误删。

---

## Godot 插件引用规范

业务工程或独立插件测试工程引用外部 Godot 插件时，统一采用 [godot-pm](https://github.com/milesmou/godot-pm) 按目录拉取，**不再使用 Git Submodule 或 `gd-plug`**（避免整库拉入或手工命令行初始化），也**不手动复制外部插件源码提交到业务仓库**。

### 1. 工程接入结构

在需要引用插件的项目中保留以下受版本控制的文件：

- `addons/godot-pm/`：`godot-pm` 插件目录（通过 Godot Asset Library 或 GitHub Release ZIP 安装），随业务仓库提交并在 `project.godot` 中默认启用，确保克隆后打开工程即自动同步。
- `packages/packages.json`：依赖声明文件。
- `packages/packages-lock.json`：锁定精确 commit 与传递依赖，保证团队和 CI 构建可复现。

### 2. `packages/packages.json` 编写规范

- 始终使用完整 Git URL（如 `https://github.com/owner/repo.git` 或 SSH URL）。
- 始终通过 `include` 明确列出需要拉取的插件子目录（如 `["addons/build-tools"]`），避免把上游仓库的 `demo/`、`test/`、`project.godot` 等文件拉入当前工程。

示例：

```json
{
	"schema_version": 1,
	"auto_sync_on_open": true,
	"auto_restart_on_sync": true,
	"dependencies": {
		"build-tools": {
			"git": "https://github.com/milesmou/godot-toolkit.git",
			"branch": "main",
			"include": ["addons/build-tools"],
			"auto_enable": true
		},
		"godot-minigame": {
			"git": "https://github.com/milesmou/godot-minigame.git",
			"branch": "main",
			"include": ["addons/godot-minigame"],
			"auto_enable": true
		}
	}
}
```

### 3. 版本锁定与本地联调

- **联调 / 开发期**：可使用 `"branch": "main"`，或通过本机 `packages/packages.local.json`（进 `.gitignore`）将任意依赖临时覆盖为本机路径而不污染 `packages/packages-lock.json`。
- **正式项目 / 发布分支**：建议锁定 `"tag": "vX.Y.Z"` 或 `"commit": "<SHA>"`，并提交 `packages/packages-lock.json` 确保构建可复现。

### 4. `.gitignore` 配置规范

- 必须忽略 `packages/packages.local.json`，以及所有由 `godot-pm` 拉取的外部插件目录，禁止将拉取下来的插件源码提交到当前仓库（Git 缓存与同步状态统一存放在 `.godot/godot-pm/`）。
- **不要**忽略 `addons/godot-pm/`、`packages/packages.json` 和 `packages/packages-lock.json`；若仓库同时维护自研插件，仅忽略外部拉取的目录，不要忽略整个 `/addons/`。

```gitignore
packages/packages.local.json
/addons/build-tools/
/addons/godot-minigame/
```

### 5. 安装、更新与协作流程

- **自动安装**：首次克隆项目后直接用 Godot 编辑器打开 `project.godot`，`godot-pm` 会自动拉取缺失依赖、启用插件并在需要时重启编辑器。
- **手动管理**：通过「Project → Tools → Package Manager (godot-pm)」执行 Sync、Update All、单包更新、添加/移除依赖或配置本地覆盖。
- **只读依赖原则**：通过 `godot-pm` 拉取的目录视为只读依赖。如需修改外部插件，应在上游插件仓库完成改动、测试并推送后，再在业务工程中执行 Update 同步（联调期间可使用 `packages/packages.local.json`）。
- **项目文档同步**：接入 `godot-pm` 的工程应在自身 `README.md` 中说明依赖列表与自动同步流程。
