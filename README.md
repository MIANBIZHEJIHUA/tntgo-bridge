# TNT Go Bridge（TNT Go 伴侣）

让 **Smartisan TNT go（USB `31CE:5101`，有线连接）** 在 macOS 上成为一块完整可用的输入与音频外设。

> **English summary** — TNT Go Bridge (Chinese name: TNT Go 伴侣) is an unofficial, local-only macOS companion for the Smartisan TNT go. It remaps the hardware voice key, turns the touchpad and touchscreen into macOS input, provides a floating touch keyboard, and adds software volume control through a source-built virtual audio driver. It requires Input Monitoring and Accessibility permissions and does not send data over the network. Licensed under GPL-3.0-only; see [Licensing](#许可与版权) below.

应用界面随系统语言切换：英文环境显示 **TNT Go Bridge**，简体中文环境显示 **TNT Go 伴侣**。界面与菜单均支持中英双语。

> 非官方项目，与 Smartisan／字节跳动、Existential Audio、Apple 均无关联。TNT Go 是原硬件产品的名称。

当前发布版本：**v1.0.0**（macOS 13+，Apple Silicon / arm64）。

## 功能

- **语音键映射**：把 TNT Go 键盘的专用语音键（Report 1 / HID usage `0xAC`）转换为普通按键，默认 **F15**；也可以从 F1–F20、编辑与导航键、字母、数字和符号中选择目标键。支持按住连发。
- **触控板**：单指移动、轻点/物理按压、按住拖拽、双指滚动与右键、反转滚动；可在“三指拖移”和“三指滑动”之间二选一（首次启动跟随系统触控板设置），并支持四指滑动和捏合触发的 macOS 系统手势。
- **屏幕触控**：在 TNT Go 屏幕上直接轻点、滚动（带惯性）、长按拖拽、双指点击/捏合、三指手势；自动优先映射到外接显示器，也可手动选择显示器。
- **悬浮虚拟键盘**：四指上滑呼出、下滑收起；支持完整/迷你布局、粘滞修饰键、输入源切换、拖动；设置页也可以直接显示或隐藏。
- **软件音量**：通过基于 BlackHole 定制的虚拟声卡，让系统音量、媒体键和应用音量滑块真正作用于 TNT Go 的 USB 扬声器。使用平方音量曲线（`gain = scalar²`），虚拟设备只输出、不创建虚拟麦克风。
- **原生设置界面**：菜单栏常驻应用（不占程序坞），五个设置页——状态、语音键、触控板、屏幕触控、音频；支持登录时自动启动。
- **诊断与日志**：普通日志始终记录并自动轮转；详细诊断日志和原始 HID 报告为会话级、默认关闭的可选开关。日志仅保存在本机，可在界面中清空。

## 系统要求与测试环境

- **硬件**：Smartisan TNT go（USB VID/PID `31CE:5101`）；键盘、触控板与触屏通过 USB-C 连接。
- **系统**：macOS 13 或更高；当前发布的 DMG 只支持 **Apple Silicon（arm64）**，不支持 Intel Mac。完整验证环境为 **macOS 27.3.1、Apple Silicon**；其他 macOS 版本尚未完整验证。
- **工具链（仅源码构建需要）**：SwiftPM / Swift 5.9 以上；本机使用 Swift 6.4.4 与 **Command Line Tools**（无需完整 Xcode）。`scripts/build.sh` 在本机构建当前架构的 App；发布脚本 `scripts/package-dmg.sh` 只接受 arm64 构建产物。
- **权限**：输入监控、辅助功能；安装或卸载虚拟声卡时需要管理员密码。

## 权限

| 权限 | 用途 | 未授权时 |
| --- | --- | --- |
| 输入监控（Input Monitoring） | 读取 TNT Go 键盘/触控板复合接口与屏幕触摸接口的 HID 报告 | 语音键、触控板、屏幕触控无法读取 |
| 辅助功能（Accessibility） | 向 macOS 发送按键、指针、点击、滚动、触屏和虚拟键盘事件 | 能读取但不能向其他应用发送输入 |
| 管理员授权（仅音频驱动） | 将 `TNTGoDriverAudio.driver` 安装到 `/Library/Audio/Plug-Ins/HAL/` 并重启 `coreaudiod` | 无法启用软件音量 |

在 **系统设置 → 隐私与安全性** 中授予“输入监控”和“辅助功能”。应用不需要关闭 SIP，不安装内核扩展，也不使用 DriverKit entitlement；普通运行时不需要 root。

## 安装

### 从 GitHub Releases 安装（推荐）

从 [Releases](https://github.com/MIANBIZHEJIHUA/tntgo-bridge/releases/latest) 下载最新安装包（当前为 `v1.0.0`）：

- `TNT-Go-Bridge-1.0.0-arm64.dmg`：Apple Silicon 安装包。
- `SHA256SUMS.txt`：DMG 的 SHA-256 校验值，可用 `shasum -a 256 -c SHA256SUMS.txt` 核对（需先进入下载目录）。

安装步骤：

1. 打开 DMG，把 `TNT Go Bridge.app` 拖到右侧的 Applications（应用程序）文件夹。
2. 从“应用程序”启动。应用只显示在菜单栏，不占用程序坞。
3. 首次打开如果被 macOS 阻止：本发布包使用项目本地自签名证书，**没有经过 Apple 公证**。请先尝试打开一次应用，随后在“系统设置 → 隐私与安全性”中滚动到“安全性”区域，找到关于 TNT Go Bridge 的提示并点击“**仍要打开**”，按系统要求输入管理员密码或使用 Touch ID 确认，然后再次打开应用。

   如果系统提示应用“已损坏 / 无法打开”，只有在核对 `SHA256SUMS.txt` 且确认文件来自本项目 Releases 页面后，才建议在终端执行下面的命令清除下载隔离属性作为兜底（这等价于绕过 Gatekeeper 检查）：

   ```bash
   xattr -dr com.apple.quarantine "/Applications/TNT Go Bridge.app"
   ```

4. 在“系统设置 → 隐私与安全性”中授予输入监控和辅助功能权限。
5. 从菜单栏图标打开设置：在“状态”页确认权限；按需调整选项；在“音频”页安装虚拟声卡（需要管理员密码），音频服务重启后点击“启用软件音量”。

DMG 内的“安装说明.txt”也包含同样的中文/英文说明。由于应用未经过 Apple 公证，每台新 Mac 首次打开时都需要通过“系统设置 → 隐私与安全性”手动放行；这不影响系统的权限授权流程。

### 从源码构建

也可以在自己的 Apple Silicon Mac 上从源码构建：

```bash
git clone https://github.com/MIANBIZHEJIHUA/tntgo-bridge.git
cd tntgo-bridge

./scripts/setup-local-signing.sh   # 只需运行一次：创建本地代码签名证书
./scripts/build.sh                 # 运行测试 + release 构建 + 音频驱动 + App 打包/签名
./scripts/install.sh               # 安装到 /Applications（或 ~/Applications）并启动
```

说明：

- `scripts/build.sh` 输出到 `dist/`（已被 `.gitignore` 忽略）。构建时会剥离调试符号并检查 App 中不含 `/Users/` 或 `/home/` 绝对路径，避免把本机用户名、工作目录等带入产物。
- 本地签名证书名为 `TNT Go Driver Local Signing`（保留旧内部名称以兼容已有权限）。稳定签名可让“输入监控/辅助功能”授权在重新构建后继续有效；没有该证书时脚本会回退到 ad-hoc 签名，此时需要重新授权。
- 当前 Release 的 DMG 同样使用这个本地自签名证书，**不是** Apple Developer ID，也没有经过 Apple 公证。若未来需要更顺畅的公开分发体验，应改用 Developer ID 签名、Hardened Runtime 并经过 Apple 公证。
- `scripts/build.sh` 支持 `--skip-tests`（跳过单元测试）和 `--setup-signing`（构建前初始化本地签名）。

安装完成后，按提示授予权限，从菜单栏图标打开设置。详细步骤：

1. 在“状态”页确认输入监控和辅助功能均已授权。
2. 在“语音键/触控板/屏幕触控”页按需调整。
3. 在“音频”页点击 **安装虚拟声卡…**，在系统授权窗口输入管理员密码；音频服务重启后点击 **启用软件音量**。

## 使用说明

菜单栏图标显示连接和权限状态，菜单中可以打开设置、重新检测权限与设备、显示日志或退出应用。

### 状态

连接状态、两项权限、登录时自动启动、日志占用、打开或清空日志，以及可展开的“工作方式与隐私”说明。

### 语音键

- 语音键默认映射为 **F15**，可在“映射为”下拉框中选择其他单键。
- “按住时连续触发”默认开启；关闭后按住只发送一次。
- 来源固定为 TNT Go 语音键，无需录制或训练。实现读取 Boot Keyboard 报告并在边沿检测后发送 `CGEvent`；兼容 Consumer 报告中的同信号（共用去重状态）。

#### 配合 Typeless 等语音输入软件使用

映射后的按键是普通的 macOS 键盘事件，可以用来触发任何支持自定义全局快捷键的输入法或语音输入软件。例如在 Mac 上使用 **Typeless** 输入时：

1. 在 Typeless 中把开始/结束语音输入的快捷键设置为 **F15**；如果 Typeless 的快捷键录制不支持 F15，可以在本应用的“映射为”里改用它能识别的其他单键。
2. 确认本应用“语音键”页已启用语音键映射，目标键与 Typeless 中的设置一致。
3. 按 TNT Go 键盘上的语音键，驱动会向 macOS 发送 F15 并触发 Typeless 的语音输入；结束方式取决于 Typeless 的快捷键设置。
4. 如果使用的是“按一下开始/结束”或“按住说话”，建议关闭“按住时连续触发”，避免长按时连续发送重复按键。

这样可以用 TNT Go 的实体语音键唤醒 Mac 上的 Typeless 来完成语音输入。驱动本身只负责发送映射后的按键，不包含语音识别，也不读取麦克风；Typeless 等第三方软件是否联网、如何处理音频和文字，由它们自己的设置与隐私政策决定。

### 触控板

- 指针速度（`0.35×–2.0×`）、滚动速度（`0.3×–3.0×`）、轻点左键、双指滚动、反转滚动。
- 三指拖移与三指滑动互斥；首次启动时跟随系统触控板的三指拖移设置。
- 多指系统手势通过 macOS 的 Dock swipe 事件通道发送；四指滑动/捏合由同一通道处理。
- 键盘上的这个触控板**不提供**滚动惯性和捏合缩放；这是与屏幕触摸功能的区别。
- 五指及以上的触点不触发多指手势。

### 屏幕触控

- 支持单指轻点/拖动、长按拖拽、直接拖动控件、双指轻点/捏合、三指上滑/左右滑。
- 四指上滑/下滑显示或隐藏悬浮虚拟键盘；也可在“虚拟键盘”区域手动显示/隐藏。
- 屏幕触摸通过集成的 TouchMyMac 用户态核心实现，独立于键盘/触控板接口工作；系统原生触屏手势在 macOS 27 仅对内置触屏的 MacBook Pro 开放。
- 悬浮键盘支持完整/迷你布局、粘滞修饰键、输入源切换、顶部横条拖动。

### 音频

- “音频”页可安装、启用、停用、卸载虚拟声卡，并调整音量与静音。
- 虚拟设备：**TNT Go 音量**（设备 UID `TNTGoDriverAudio_UID`，固定 48 kHz、双声道、仅输出）。
- 安装/卸载驱动需要管理员授权并会重启 `coreaudiod`；不需要关闭 SIP，也不是内核扩展。
- 停用软件音量、退出应用或拔掉 TNT Go 时，系统输出会切回物理扬声器；再次启动应用后需要手动点击“启用软件音量”。

## 日志与隐私

- **不联网、无遥测**：源码中没有网络请求或上传逻辑。请留意应用没有启用 App Sandbox，因此“本地运行”是当前代码行为，不是系统级强制沙箱。
- **普通日志**：`~/Library/Logs/TNTGoDriver/driver.log` 与 `driver.old.log`，各上限约 2.5 MB，合计约 5 MB。每次追加前检查并在运行中轮转。日志目录权限为 `0700`，文件为 `0600`。
- **可选诊断**（“状态”页两个开关，默认关闭，重启后自动关闭）：
  - 详细诊断日志：记录指针、滚动等高频调试事件。
  - 原始 HID 报告：仅记录触控板报告、Consumer/媒体报告，以及确实包含语音键的报告；键盘报告中的修饰键和其他按键字节全部脱敏，普通打字不会写入日志。
- 环境变量 `TNTGO_DIAGNOSTICS=1`、`TNTGO_RAW_HID_REPORTS=1` 可强制开启本会话的对应日志；旧版 `TNTGO_DEBUG_REPORTS=1` 仍兼容。`TNTGO_LOG_STDERR=1` 会把日志同时写到标准错误。
- 自检使用 `~/Library/Logs/TNTGoDriver/selftest.log`。界面“清空日志”只删除 `driver.log` / `driver.old.log`，不会删除自检日志；卸载脚本会删除整个日志目录。
- **音频共享环**：虚拟声卡与 App 通过本地 POSIX 共享内存 `/tntgo_driver_audio_ring`（失败时回退到 `/Library/Preferences/Audio/Data/com.tntgo.macdriver.audio-ring.pcm`）交换实时 PCM 音频与同步状态。为允许用户态 App 与 Core Audio 驱动进程共同访问，共享对象当前以 `0666` 权限创建；在不可信的多用户 Mac 上，其他本地用户可能访问该音频流。建议仅在单用户 Mac 上使用；这是后续可改进的本地 IPC 安全问题。
- 测试夹具（`Tests/TNTGoCoreTests/Fixtures/`）是在 TNT Go 上采集的匿名触控轨迹，仅含相对时间、触点与坐标数据，不含键盘内容或个人身份信息。
- 卸载会删除应用、偏好设置、日志和本地签名私钥；本地签名证书保留在钥匙串中，除非使用 `--remove-signing`。

## 已知限制

- 当前发布仅支持 **Apple Silicon（arm64）**，不支持 Intel Mac；完整验证环境为 macOS 27.3.1 / Apple Silicon，其他 macOS 版本尚未完整验证。从源码构建的 App 架构取决于构建所用的 Mac。
- 多指系统手势依赖 macOS 27 上的非公开 `CGEvent` 字段与装饰事件负载；系统更新可能导致行为变化。
- 键盘触控板没有惯性滚动与捏合缩放；三指拖移和三指滑动互斥；五指及以上不触发多指手势。
- 同时连接 TNT Go 和妙控板时，妙控板的悬停/放大手势可能失效。这是 TNT Go 自带 Touch Pad HID 集合与 macOS 的仲裁冲突，退出本应用后仍可能出现，本项目当前不修复。
- 自检（`./scripts/run-selftest.sh`）覆盖权限、按键注入、指针、点击、滚动与拖拽，**不覆盖**触控板 HID 解析、屏幕触控、悬浮键盘和音频路径；这些功能由单元测试和实机使用验证。
- 虚拟声卡在系统声音设置中的设备名保持为“TNT Go 音量”；英文界面用 “TNT Go Volume” 描述同一设备。
- GitHub Releases 中的 DMG/App 使用本地自签名证书，**未经过 Apple 公证**；其他 Mac 首次打开时需通过“系统设置 → 隐私与安全性”点击“仍要打开”（只有核对 SHA-256 并确认来源后，才考虑清除 quarantine 属性的兜底方式）。输入监控/辅助功能权限仍需要在每台 Mac 上重新授予。

## 构建、测试与自检

```bash
swift test                          # 单元测试
./scripts/build.sh                  # 测试 + 构建 + 打包 + 本地签名
./scripts/build.sh --skip-tests     # 只构建应用
./scripts/package-dmg.sh            # 生成 dist/TNT-Go-Bridge-<version>-arm64.dmg 和 SHA256SUMS.txt
./scripts/run-selftest.sh           # 对已安装应用运行端到端事件自检
```

当前基线：**47 项单元测试（5 个测试套件）**全部通过；已安装应用的中英文 `--self-test` 均为 **11/11** 通过。

`scripts/package-dmg.sh` 要求 App 主程序和内嵌音频驱动均为 arm64 且独立签名有效。它会创建包含 App、Applications 快捷方式和“安装说明.txt”的 DMG，用本地证书签名 DMG，并挂载验证版本、架构、App/驱动签名与路径清洁情况，最后生成 `SHA256SUMS.txt`。

`scripts/run-selftest.sh` 会启动已安装应用的 `--self-test` 模式：创建临时窗口捕获点击，监听会话事件并核对注入的按键、指针、点击、滚动和拖动事件，同时写入 `selftest.log`。

## 卸载

```bash
./scripts/uninstall.sh                  # 删除应用、日志、偏好、Application Support；保留本地签名证书
./scripts/uninstall.sh --remove-signing # 同时删除本地签名证书
```

卸载脚本会请求管理员权限移除 `/Library/Audio/Plug-Ins/HAL/TNTGoDriverAudio.driver` 并重启音频服务。也可以在“音频”页先卸载虚拟声卡，再删除应用。如果系统设置隐私列表中仍显示“TNT Go Bridge”，手动选中后按 `−` 即可。

## 工程结构

```text
tntgo-driver/
├── Package.swift
├── Sources/
│   ├── TNTGoCore/         # 纯逻辑：报告解析、手势引擎、语音键、日志策略
│   ├── TNTGoAudio/        # C 共享音频环与输出 AudioUnit
│   └── TNTGoDriver/       # 菜单栏 App
│       ├── App/           # 入口与 AppDelegate
│       ├── Audio/         # 虚拟声卡安装、路由与状态
│       ├── Diagnostics/   # 日志、自检
│       ├── Input/         # HID 管理器
│       ├── Localization/  # 中英文本地化辅助
│       ├── Model/         # AppModel 及触控板/触屏/语音键扩展
│       ├── Output/        # 事件注入与系统手势
│       ├── Touchscreen/   # 悬浮虚拟键盘
│       └── UI/            # 设置窗口、组件与五个页面
├── Tests/TNTGoCoreTests/  # 单元测试与触控夹具
├── Tools/HIDResearch/     # 公开的 HID 报告描述符与解析脚本
├── Vendor/
│   ├── BlackHole/         # 修改过的 BlackHole v0.7.1（GPLv3）
│   └── TouchMyMacCore/    # TouchMyMac v2.1.2 触屏核心（MIT）
├── Resources/             # 图标、菜单栏模板、中英本地化字符串
├── scripts/               # 签名、构建、DMG 打包、安装、自检、卸载
├── LICENSES/              # 第三方许可证全文
├── LICENSE                # 项目许可证（GPL-3.0-only）
├── NOTICE                 # 版权归属说明
└── THIRD_PARTY_NOTICES.md # 第三方组件与修改声明
```

`.build/`、`dist/` 和本地签名材料不进入版本库。提交前请只跟踪源码、资源、文档和第三方许可文件。

## 许可与版权

Copyright © 2026 TNT Go Bridge contributors。

除另有说明外，本项目自有代码以 **GNU GPL v3.0（仅此版本，GPL-3.0-only）** 发布，完整条款见 [LICENSE](LICENSE)，版权归属见 [NOTICE](NOTICE)。由于项目包含并链接了修改过的 BlackHole（GPLv3）音频驱动，整体按 GPL-3.0-only 分发；之后如果发布二进制，需要同时提供对应版本的完整源码和许可文本。

第三方组件保留各自许可：

- **BlackHole（GPLv3）**：修改后的虚拟声卡驱动，源码在 `Vendor/BlackHole/`，相关共享环与输出代码在 `Sources/TNTGoAudio/`。
- **TouchMyMac（MIT）**：触屏核心与虚拟键盘移植，源码在 `Vendor/TouchMyMacCore/` 和 `Sources/TNTGoDriver/Touchscreen/FloatingKeyboard.swift`。
- **InstantSpaceSwitcher（MIT）**：`Sources/TNTGoDriver/Output/SystemGesturePoster.swift` 中的 Dock swipe 事件序列化由上游实现改编。

各组件版本、修改说明与完整许可文本见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 与 [LICENSES/](LICENSES/)。

## 调研参考

以下公开项目为 HID 协议、事件格式或硬件行为的研究提供了参考；其应用层源码未复制到本仓库（第三方组件以 `Vendor/` 中明确列出的为准）：

- [huang-wangzuo/tntgo-touchpad](https://github.com/huang-wangzuo/tntgo-touchpad)
- [TZDXF/tntgo-mac](https://github.com/TZDXF/tntgo-mac)
- [electrie00/TNTgo-Boom](https://github.com/electrie00/TNTgo-Boom)
- [osy/GK701HIDDevice#4](https://github.com/osy/GK701HIDDevice/issues/4)

触控板报告布局、Consumer 报告与语音键识别等协议调查记录与描述符解析工具在 `Tools/HIDResearch/`。

---

本项目在开发、重构、测试与开源发布准备过程中使用了 DeepSeek Harness（DSH）。

[![](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)
