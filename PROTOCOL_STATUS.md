# 小屏协议适配证据与边界

2026-12-05，官方包 6.10.14 / build 3873。

- 从字符串混淆调用恢复 NBImageVideoEncoder 默认 codecName= mpeg2video（调用地址 0x101755224）。
- 独立服务 6E400001-0000-0000-006E-696E65626F74；RTP 写入 6E400002-0000-0000-006E-696E65626F74；RTCP 写入 6E400003-0000-0000-006E-696E65626F74。与认证使用的 Nordic UART 基址不同。
- NBRTPHandler 默认标准枚举2，payload type 32；分包函数在 0x101757650。该分支设置 RTP 扩展，extension length=1 word。
- 官方 video-specific serializer 临时输出8字节，但 rtp_header_set_ext 实际拷贝1×4字节，再用 write_u32 按大端输出，不能误当成24字节头。20字节头和扩展字节序已有固定向量测试。
- 心跳使用 RTCP APP subtype5，两个32位值按小端写入负载。MPEG-2 模式0为当前实验配置，车型配置映射仍需核对；未收到匹配回复不输出视频。
- 蓝牙写入上限取系统协商值，优先 writeWithoutResponse 并遵守就绪回调；仅支持 withResponse 的特征逐包等待写入完成，再继续发送。
- 本版本没有从官方包复制任何可执行模块。认证源自 CarWithin 本地开源实现，保留显式 P 键配对和密钥轮换保护。

未验证：MZ MIX 2024 / 1.5.6 使用上述协议分支、视频服务是否需额外初始化、模式值、最佳码率/帧率、实际画面方位、心跳通知是否拆包、LiveContainer 下系统权限行为。因此本版本是可进行连接和协议试验的实现，不能标注为全功能已验证版。


## 0.4.0 补充

- MZ MIX 2024 / 1.5.6 已有用户确认蓝牙配对和实车出画。原厂 `NBVideoFactoryModule.bundle/2.4_inches_config.json` 的首块内容从 y=34 开始，黑底 `#000000`、文字 `#F5F5F5` 或 `#FFFFFF`，底部卡片 `#252525`。主题和媒体合成都预留这一顶部区域。
- 固定只读映射依据 NinebotPlay 的 BatteryTelemetry/RideState 及基于配置提取的 [Segway E 系列寄存器表](https://nootnooot.codeberg.page/segway-ninebot-ble/devices/segway-escooter-e/)。DIS 01 / B1 为 10 mV 电压、B5 为百分比、BD 为有符号电机功率。MZ MIX 回包尚待验证，每个寄存器连续两次无回复后当次会话停止查询。
- CarWithin 的浏览器原始视频入口返回 Annex B 视频，由本 App 解码后做等比例小屏合成。其本机 CarPlay 协商和配件身份仍由 CarWithin 管理。
