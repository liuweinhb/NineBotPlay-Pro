# 九号出行 0.2.0 · 实验版

目标：九号 MZ MIX 2024 / 2.4 英寸仪表 1.5.6。原生 SwiftUI。当前未完成该车实测，不能当作已验证的完整投屏替代品。

## 实现范围
- 四套 240×320 表盘、主题记忆、前台 GPS（需主动启用）、演示模式。
- CoreBluetooth 扫描，识别支持的广播，车主按 P 键确认本机配对。
- 本机 Keychain 保存密钥、会话认证、指令白名单、超时和断线恢复。
- 发现独立视频服务、MPEG-2 软件编码、实验性 RTP 分包、RTCP 心跳、无响应写入流控。
- 只有导航通道确认且收到匹配心跳回复后才尝试发送画面。发送状态不等于仪表已显示。
- 连接诊断导出、内置应用图标、明确权限说明。

尚未支持：车辆电量/电压读取、自动导航、跨 App 镜像、CarPlay、锁屏/后台投屏。未知车辆值显示“—”，演示数据不发送至仪表。固件要求改变码率或报告丢帧时会停止并保留诊断，尚无完整自适应策略。广播 v2/v3 允许尝试本地认证，其他账号/SDK 认证路径不冒充支持。

## LiveContainer 安装
导入 dist/NineRide-0.2.0-resign.ipa，允许容器完成应用重签名。包内自带 ad-hoc 签名用于结构校验，不是 Apple 安装证书。

若显示“数据文件夹未创建”：长按应用 → 设置 → 容器 → 创建数据文件夹 → 输入名称 → 设置为默认容器 → 再启动。这一步由 LiveContainer 管理，无法靠 App 在启动前自行创建。不要直接删除其他已有容器数据。

官方容器说明：https://livecontainer.github.io/zh-CN/docs/guides/containers-and-external-data

首次启动不自动请求蓝牙或定位权限；扫描和启用 GPS 时才请求。LiveContainer 实际的蓝牙权限/钥匙串隔离仍需真机验证。直接通过 SideStore 安装本 App 是另一种运行路径，不等同于 LiveContainer。

## 首次连接
1. 停车、打开车辆电源，断开官方 App 占用的连接。
2. 首页“连接车辆”→ 扫描 → 选择车辆。
3. 点击“建立本机配对”，等待提示“车机已就绪”后短按 P 键。
4. 配对保存成功后，选择“连接并测试投屏”。确认实验功能提示。
5. 未出画时先导出诊断；不要以手机显示发送字节判定仪表兼容。

## 构建与验证
GitHub Actions 会从官方 FFmpeg n7.1.1 构建最小 MPEG-2 静态库，分别编译 arm64 真机和模拟器版本；执行协议/编码单元测试及冷启动、连接页面 UI 测试，上传结果包和截图。云端测试不代替 LiveContainer 和实车测试。

本地 macOS：安装 Xcode、XcodeGen；依次执行 scripts/build-ffmpeg.sh、scripts/build-ipa.sh、scripts/test-simulator.sh。

产物含可重新签名 IPA、源码、FFmpeg 源码和用于重新链接的目标文件。应用使用 AGPL-3.0；依赖说明见 THIRD_PARTY_NOTICES.md。官方 IPA、反汇编、密钥和用户车辆日志均不上传 GitHub。
