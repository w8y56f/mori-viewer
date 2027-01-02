---
name: mori-viewer-release
description: 为 Mori Viewer 打包并校验 Apple Silicon 与 Intel 通用 DMG，或按用户明确要求发布 GitHub Release。
---

# Mori Viewer 打包与发布

在 mori-viewer 根目录运行。日常开发使用 ./install.sh 更新 Mori Viewer Dev。./package.sh 仅打包 release，确认 Bundle ID 为 com.stone.mori-viewer。界面测试由用户完成，不操作图形界面，不强退旧进程。

## 本地打包

从 Info.plist 读取 CFBundleShortVersionString 和 CFBundleVersion。运行 ./package.sh，检查 arm64 与 x86_64、macOS 14 最低版本、应用签名、DMG 完整性及只读挂载复验。交付 build/MoriViewer-<版本>-universal.dmg 和 SHA-256。默认临时签名，可通过 SIGN_IDENTITY 指定证书。脚本没有公证步骤，如实报告签名及公证状态。仅打包时不写远端。

## GitHub 发布

仅在用户明确要求发布时进行。预期项目 w8y56f/mori-viewer。用 gh auth status、gh repo view w8y56f/mori-viewer --json visibility、git remote get-url origin 核对身份、公开状态和目标。没有仓库时说明现状，不自行创建或改变可见性。

1. 检查 git status --short、git rev-parse HEAD、git ls-remote origin refs/heads/main "refs/tags/v<版本>" 及 gh release list。使用与远端 main 一致的干净提交。核对版本及构建号递增，冲突时不覆盖既有发布。
2. 从该提交执行本地打包。核对产物 Info.plist 的版本、构建号、SourceRevision、ProjectURL。发布前复核远端提交和标签。说明实际签名、公证状态、支持架构及改动。
3. 使用 gh release create "v$version" "$dmg" --repo w8y56f/mori-viewer --target "$sha" --title "Mori Viewer $version" --notes-file "$notes"。变量分别为已核实的版本、产物路径、完整提交 SHA 和发布说明文件。
4. 用 gh release view 和 git ls-remote 复核标签、提交及附件。用 gh release download 下载到临时目录并用 cmp 比对。失败时先核对远端状态，同一提交的缺失附件可用 gh release upload 补传，遇到内容不一致停止并报告。交付链接、SHA-256、提交及验证结果。

5. 发布校验通过后，在相同干净提交运行 ./install.sh release，复核本机正式版的版本和 SourceRevision，保留 Dev 与默认文件关联。

Viewer 暂未接入 Sparkle，不发布 appcast，不使用 Calendar 的密钥或仓库。
