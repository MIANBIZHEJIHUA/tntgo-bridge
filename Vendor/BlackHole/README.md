# TNT Go 音量驱动

本目录是经过修改的 BlackHole v0.7.1 源码，用于把系统音量真实应用到发送给 TNT Go USB 扬声器的 PCM 上。本项目是独立修改版本，并非 Existential Audio 官方发行版。

- 上游：<https://github.com/ExistentialAudio/BlackHole>
- 上游提交：`e2b22aaaba4e507a097131704bf96dabc004d9cf`
- 许可证：GNU GPL v3（见仓库根目录 `LICENSES/BlackHole-GPLv3.txt`）；本项目按 GPL-3.0-only 分发
- 修改日期与作者：2026 年，TNT Go Bridge 贡献者

主要修改：

- `Config.h` 把产品名、UID、bundle ID 和工厂 UUID 改为本项目的独立值；
- 公开设备改为只输出，并在 `WriteMix` 阶段应用主音量/静音增益；
- 把处理后的 48 kHz 立体声 PCM 写入 App 可附加的共享环（`Sources/TNTGoAudio/`）；
- 采样率固定为 48 kHz，避免虚拟设备与物理扬声器采样时钟不一致。

`BlackHole.c`、`Config.h` 与 `Info.plist` 的修改版本仍按 GPLv3 分发；修改声明同时写在对应源文件头部。完整对应源码和许可证随仓库提供，构建出的驱动也携带 `LICENSE`。
