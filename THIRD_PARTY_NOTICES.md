# 第三方组件与许可说明

TNT Go Bridge（TNT Go 伴侣）整体以 **GNU GPL v3.0（仅此版本，GPL-3.0-only）** 发布，完整条款见仓库根目录的 `LICENSE`。

本项目包含以下第三方源码或以第三方源码修改得到的组件。各组件的许可全文位于 `LICENSES/`，构建应用时会随 App 一并放入 `Contents/Resources/Licenses/`。各组件仍适用其原始许可；本项目对它们的修改以及整体组合作品按 GPL-3.0-only 分发。

## TouchMyMac（MIT）

- 上游：<https://github.com/jinghuichen/touchMyMac>
- 版本：v2.1.2（提交 `90607c1d0568810483499b7b830c5f9a46f67ed5`）
- 版权：Copyright (c) 2024 Sebastian Hueber；Copyright (c) 2026 Jinghui Chen
- 许可：MIT，见 `LICENSES/TouchMyMac-LICENSE.txt` 与 `Vendor/TouchMyMacCore/LICENSE`
- 使用位置：
  - `Vendor/TouchMyMacCore/`：触屏 HID 解释、触点状态机与指针/手势输出核心。本项目将其 HID 匹配限定为 TNT Go（`31CE:5101`），并适配到本应用的触屏管理器。
  - `Sources/TNTGoDriver/Touchscreen/FloatingKeyboard.swift`：移植并适配的悬浮虚拟键盘界面与按键逻辑。
- 本项目修改了部分核心源码与头文件（HID 匹配范围、少量类型转换和错误输出清理）；详见 `Vendor/TouchMyMacCore/README.md`。
- MIT 版权声明与许可文本随仓库和构建出的 App 一起保留。

## BlackHole（GPLv3）

- 上游：<https://github.com/ExistentialAudio/BlackHole>
- 基线版本：v0.7.1（提交 `e2b22aaaba4e507a097131704bf96dabc004d9cf`）
- 许可：GNU GPL v3.0，见 `LICENSES/BlackHole-GPLv3.txt`
- 使用位置：
  - `Vendor/BlackHole/`：经过修改的 BlackHole 驱动源码、配置与 `Info.plist`。
  - `Sources/TNTGoAudio/`：本项目自有的共享音频环、输出端 AudioUnit 与对应头文件。它们与修改后的 BlackHole 一起构建为 `TNTGoDriverAudio.driver`，并由 App 用于播放；按项目整体许可以 GPL-3.0-only 分发。
  - `Sources/TNTGoDriver/Audio/VirtualAudioRouter.swift`：App 侧的驱动安装、启用、停用与音量路由逻辑。
- 修改说明（2026 年，TNT Go Bridge 贡献者）：
  - 将产品名、设备名、设备 UID、bundle ID 和 CFPlugIn 工厂 UUID 改为本项目独立值；
  - 虚拟设备只提供输出能力，并在写入共享环前应用主音量/静音增益；
  - 使用平方音量曲线（`gain = scalar²`）改善听感；
  - 在驱动加载时清理遗留共享内存环；
  - 采样率固定为 48 kHz；
  - 将音频数据通过本项目自有的共享环交给 App，由 App 输出到物理扬声器。
- 修改过的源文件头部带有修改声明；完整对应源码和 GPLv3 许可证随仓库提供，构建出的驱动包内也包含 GPLv3 许可证。
- BlackHole 名称、标志与商标归 Existential Audio Inc. 所有。本项目是独立修改版本，使用独立设备名称“TNT Go 音量”，不使用 BlackHole 图标或品牌素材。

## InstantSpaceSwitcher（MIT）

- 上游：<https://github.com/jurplel/InstantSpaceSwitcher>
- 版权：Copyright (c) 2026 jurplel
- 许可：MIT，见 `LICENSES/InstantSpaceSwitcher-MIT.txt`
- 使用位置：`Sources/TNTGoDriver/Output/SystemGesturePoster.swift` 中 Dock swipe 事件的原始 IOHID payload 组装与序列化逻辑，由上游 `Sources/ISS/event_serialize.c` 改编并翻译为 Swift。手势映射、事件发送与项目集成逻辑为本项目编写。
- 源文件头部保留版权与许可声明；MIT 许可文本随仓库和构建出的 App 一同分发。

## 研究参考

项目调研阶段还参考了以下公开项目的协议记录与思路，**未将其应用层源码复制进本仓库**：

- [huang-wangzuo/tntgo-touchpad](https://github.com/huang-wangzuo/tntgo-touchpad)
- [TZDXF/tntgo-mac](https://github.com/TZDXF/tntgo-mac)
- [electrie00/TNTgo-Boom](https://github.com/electrie00/TNTgo-Boom)
- [osy/GK701HIDDevice#4](https://github.com/osy/GK701HIDDevice/issues/4)

从 TNT Go 设备读取的 HID 报告描述符与解析小工具位于 `Tools/HIDResearch/`；这些描述符仅包含设备型号、VID/PID、使用页和报告格式，不含设备序列号或个人主机信息。
