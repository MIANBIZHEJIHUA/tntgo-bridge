# TouchMyMacCore（MIT）

本目录是 [TouchMyMac](https://github.com/jinghuichen/touchMyMac) v2.1.2（提交 `90607c1d0568810483499b7b830c5f9a46f67ed5`）触屏核心的本地副本，供 TNT Go Bridge 集成。

- 版权：Copyright (c) 2024 Sebastian Hueber；Copyright (c) 2026 Jinghui Chen
- 许可：MIT，见同目录 `LICENSE` 与仓库根目录的 `LICENSES/TouchMyMac-LICENSE.txt`
- 本项目修改（2026 年）：
  - 将 HID 设备匹配限定为 TNT Go（`31CE:5101` 的触屏接口）；
  - 为适配本应用编译清理少量类型转换、格式字符串和调试输出；
  - 清理 `TUCTouchInputManager.m` 中一处无关的第三方应用名称注释（无行为变化）；
  - 通过 `Sources/TNTGoDriver/Model/AppModel+Touchscreen.swift` 接入应用的生命周期与手势处理。
- 悬浮虚拟键盘的 Swift 移植版位于 `Sources/TNTGoDriver/Touchscreen/FloatingKeyboard.swift`，保留了原版权与 MIT 许可声明。
