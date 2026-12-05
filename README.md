# 九号出行

原生 SwiftUI iPhone 应用工程。目标设备：九号 MZ MIX 2024，2.4 英寸仪表，固件 1.5.6；用户系统 iOS 27 及以上，尚未实机验证。

## 已实现
- 简洁深色首页，240 × 320 原生表盘预览。
- 电光脉冲、赛道橙线、冰川极简、日光高对比四套主题及本地记忆。
- 大号等宽速度数字、分明的数据层级，演示速度滑杆。
- 前台 GPS 速度、定位拒绝提示、过期定位清空；车辆未知数据不伪造。

## 当前边界
这不是已能投屏的成品。GitHub Actions 已编译成功，未签名预览 IPA 位于 dist/NineRide-preview-unsigned.ipa。尚未模拟器渲染或实车验证。没有实现车辆蓝牙认证、MPEG-2 编码、帧分包、传输流控或心跳。未验证 MZ MIX 2024 / 1.5.6 的协议，也不保证参考 F2z 的协议完全相同。不支持跨应用镜像、CarPlay 或锁屏投屏。

## 无 Mac 构建预览版
1. 在自己的 GitHub 创建仓库，将本目录内容作为仓库根目录上传（不上传 reference）。
2. Actions → Build preview IPA → Run workflow。
3. 成功后下载 NineRide-preview-unsigned artifact，其中包含未签名 IPA。
4. 使用自有签名方式安装；签名工具、账号和 iOS 27 的兼容性需另外验证。

已在私有仓库 https://github.com/realjuemie/NineRide 执行云端构建并通过： https://github.com/realjuemie/NineRide/actions/runs/47475532749 。包内 arm64 可执行文件和应用标识已核对。

有 Mac 时安装 Xcode 和 XcodeGen，执行 `bash scripts/build-ipa.sh`。也可执行 `xcodegen generate` 后在 Xcode 打开生成的工程并设置自己的签名团队。

## 协议研究证据
参考：https://github.com/yanjie233/NinebotPlay
本地 reference/NinebotPlay 为原仓库快照，仅供研究，未将安卓代码集成到本应用。
- README：240 × 320 蓝牙 MPEG2 的实测车型为 F2z；画面走九号自己的编码和发送链路。
- app/src/main/java/dev/ichinomiya/ninebotenhance/hook/MirrorModule.java：引用官方 cn.ninebot.capture.mpeg2 编码类。
- notification/DashboardHud.java：240 × 320 布局及顶部留白。

后续需要：针对用户车辆确认可用蓝牙通道与认证流程、合法获取实际会话协议样本、实现并验证编码与分包，再接通 SwiftUI 帧渲染输出。不能用五寸 Wi-Fi/H.264 协议冒充小屏适配。
