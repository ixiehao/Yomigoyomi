# macOS 安装包

## 制作

在仓库根目录运行 `./scripts/check.sh`，再运行 `./scripts/package-dmg.sh`。脚本使用 Xcode 命令行工具、系统 `hdiutil` 和 `scripts/dmg-requirements.txt` 中固定版本的 Finder 镜像工具。首次制作时默认在 `.build/dmg-tools/` 安装这些工具。已有对应环境时，可将其 Python 路径传入 `YOMIGOYOMI_DMG_PYTHON`。

若在受限 shell（例如自动化会话）中构建，SwiftUI 的宏插件服务可能返回 `produced malformed response`；此时给 `swiftc` 追加 `-Xfrontend -disable-sandbox`，或用一个包装脚本注入该参数后置于 `PATH` 前。

默认构建本机架构。可用 `YOMIGOYOMI_ARCH=arm64` 或 `YOMIGOYOMI_ARCH=x86_64` 指定目标。文件名以 `-Mac-AppleSilicon.dmg` 或 `-Mac-Intel.dmg` 结尾，连同各自的 `.sha256` 保存在 `dist/`。符号保存在 `.build/symbols/<版本>-<架构>/<主程序 UUID>/`，主程序和语音辅助进程的 dSYM 都按 UUID 核验。

## 验包

打包脚本会挂载只读成品，验证 Finder 背景、两个图标位置、卷图标和「应用程序」捷径，再检查公开曲库、主程序与语音辅助进程的签名、架构和 macOS 14.0 部署目标。应用及辅助进程使用 ad-hoc 签名。当前本机预览尚未经过 Apple 公证。

从镜像复制应用到一个隔离的安装目录，启动时使用 `YOMIGOYOMI_DATA_DIR` 指定测试资料目录，便于复验首次启动、重启和升级。生产文库位于用户的 Application Support 目录。移除安装的 App 后，文库保留在原处。

验证安装包校验和时，进入 `dist/` 并运行 `shasum -a 256 -c 对应文件.dmg.sha256`。

## 0.1.25 验收 · 2026-12-26

- Apple 芯片与 Intel 安装包通过镜像布局、ad-hoc 签名、架构、macOS 14.0 部署目标和 SHA-256 核验，两包内各 61 个文件。从镜像复制到隔离目录、以 `YOMIGOYOMI_DATA_DIR` 指向空目录启动后，两包均保持运行并生成 `reading.sqlite3`。Intel 版经 Rosetta 启动，未在 Intel 实机验证。
- 包内播放按钮使用独立的 `player-stop` 图标，停止播放与停止朗读的文案分开，四语齐备；31 首曲目带 `scoreLicense`，详情页显示乐谱许可链接。完整项目检查（含 `checks/provenance.test.cjs`）通过。测试包未经 Apple 公证。

## 0.1.23 验收 · 2026-12-11

- Apple 芯片与 Intel 安装包通过镜像布局、ad-hoc 签名、架构、macOS 14.0 部署目标、公开曲库和 SHA-256 核验。两个包均在 Apple 芯片 Mac 的隔离资料目录中打开阅读界面；Intel 版通过 Rosetta 启动，未在 Intel 实机验证。
- 完整项目检查通过。包含假名注音与短句跟读、离线许可及本地化「关于」面板。测试包未经过 Apple 公证。

## 0.1.21 验收 · 2026-12-10

- Apple 芯片及 Intel 最终 DMG 均通过布局、签名、架构、最低系统和 SHA-256 检查。Intel 应用在 Apple 芯片 Mac 的 Rosetta 下验证，未在 Intel 实机运行。
- 两个成品的隔离副本均从线上目录下载并导入 2026 年 12 月月刊，11 篇文章成功入库。Apple 芯片版进一步检查了文章译文和重启后保留；完整自动检查在正常音频环境下通过。

## 早期版本验收

0.1.2 至 0.1.15 的验证覆盖过安装包签名与布局、隔离资料迁移、阅读与跟读、导入和本地语音。测试环境及支持范围以各版本的发布说明为准。
