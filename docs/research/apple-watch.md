# Apple Watch 数据与产品承诺

2026-12-11 · FeelGood 立项调研。目标设备为用户现有的 Series 5 和 Series 10，手机界面以 iOS 27 为设计目标。以下结论来自公开文档，真机覆盖率和刷新延迟仍待验证。

## 核心能力

| 用户问题 | 一手依据 | 对产品的影响 |
| --- | --- | --- |
| 换表会丢掉当天的历史吗？ | iPhone 支持配对多块表并自动连接正在佩戴的一块。健康 App 按数据类型管理来源及优先级。HealthKit 应用要处理多个来源、用户删除及修改。[配对与切换](https://support.apple.com/guide/watch/pair-another-apple-watch-with-your-iphone-apd9a204e8d8/watchos) · [来源优先级](https://support.apple.com/en-mt/108779) · [HealthKit](https://developer.apple.com/documentation/healthkit/) | 可设计统一的手机时间线，保留来源。按指标处理重叠区间，睡眠时长只计一次，步数与系统聚合核对。换表和迟到样本触发重算。来源不明确时保留未知。 |
| 两块表能得到同样的体验吗？ | S5 最高为 watchOS 10.6.1，S10 支持 watchOS 27。腕温要求 Series 8 或更新机型或 Ultra。部分健康能力还受地区与设置影响。[兼容表](https://support.apple.com/en-la/118490) · [升级条件](https://support.apple.com/en-us/108926) · [生命体征](https://support.apple.com/en-ae/120142) | 将「手机读取 S5 产生的记录」和「在 S5 安装 FeelGood 表端」分别验收。后者需要支持 watchOS 10 的构建与实机。通用报告按实际可用指标出具，S5 缺腕温时保留其他维度。 |
| 能知道过去睡了多久、何时醒过吗？ | 开启睡眠跟踪并佩戴后，系统可估计清醒、核心、深睡和 REM，写入健康 App。watchOS 10 手册已经包含分期。论文的逐片段分期结果含分类错误。[睡眠使用指南](https://support.apple.com/guide/watch/track-your-sleep-crpxel1lvun9/watchos) · [watchOS 10 手册](https://help.apple.com/pdf/watch/10/en_US/apple-watch-user-guide-watchos10.pdf#page=298) · [算法白皮书](https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf#page=9) | 可在授权后读取已有区间，汇总睡眠时长并展示可用的分期。仅有睡眠时段时显示时长，图例标明分期属于手表估计。 |
| 白天眯 20 分钟能自动记上吗？ | Apple 白皮书附录记载了 watchOS 11/iOS 18 的计划外跟踪。当系统已检出一段睡眠时，实际睡眠 1 至 3 小时写入睡/醒，超过 3 小时写完整分期。2025 年更新改善了静止清醒的辨别。该材料未验证 15–30 分钟午睡的检出率，夜间分期准确率也不足以推算它。[白皮书附录](https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf#page=9) | 首版可自动纳入系统已有的午睡时段，另提供手动补记。系统晚到时合并重复时间。S5 缺少 watchOS 11 扩展能力。S10 在用户实际系统上的短午睡覆盖率另测。自主推断午睡应独立验证误报与漏报。 |
| 能直接显示苹果睡眠评分吗？ | 苹果睡眠 App 展示基于时长、入睡一致性及中断的评分。Apple DTS 在 2025 年答复当时无公开读取 API，本次检索未找到面向 iOS 27 的新接口。本机 xcrun 未找到 iPhoneOS SDK，尚缺当前 SDK 的最终核验。[评分说明](https://support.apple.com/en-gb/108906) · [DTS 答复](https://developer.apple.com/forums/thread/800403) · [HealthKit 更新](https://developer.apple.com/documentation/updates/healthkit) | 首版可承诺时长、作息、清醒区间及主观恢复回顾。展示系统原分需先查目标 SDK，再核对实机样本。 |
| 能全天实时发现压力吗？ | Apple 的心率技术白皮书区分运动、静止和正念呼吸等不同采样场景，记录的 HRV 使用 SDNN。watchOS 对大部分类型的后台投递设每小时最多一次的限制，注册频率表示上限。样本采集、写入 HealthKit、通知应用分别发生。[心率与 HRV 白皮书](https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf#page=12) · [后台投递](https://developer.apple.com/documentation/HealthKit/HKHealthStore/enableBackgroundDelivery%28for%3Afrequency%3AwithCompletion%3A%29?language=objc) | 展示最近一次测量时间，对稀疏或过期数据留空。压力提示须另有有效模型和时效验证。产品中明确观察到的生理信号以及用户主动报告的感受。 |
| 装好就能看到自己的趋势吗？ | 样本查询读取当前可见的历史。观察查询提示数据变更，锚定查询取得新增与删除。后台能力须开启且在真机测试。[读取数据](https://developer.apple.com/documentation/healthkit/reading-data-from-healthkit) · [观察查询](https://developer.apple.com/documentation/healthkit/executing-observer-queries) | 导入可见历史并显示覆盖天数。对空历史、有历史但稀疏、已删除样本分别验收，当周报告随修订更新。 |
| 如果只想分享睡眠呢？ | 每种类型可分别授权读与写。应用无法区分拒绝读取和确无外部样本。锁屏时受保护数据可能暂不可读。向第三方披露健康数据需要特定用途和事先明示同意。[隐私说明](https://developer.apple.com/documentation/healthkit/protecting-user-privacy) · [Apple 开发者协议](https://developer.apple.com/support/downloads/terms/apple-developer-program/Apple-Developer-Program-License-Agreement-English.pdf#page=27) | 按功能请求，显示「暂无可读取的记录」，给出核对来源与授权的入口。可先本地生成报告，若未来提供云端解释，另行决定用途与数据范围。 |
| Watch 端怎样做到好用？ | 苹果设计指南强调单屏速览、简短操作，常亮时隐藏敏感健康内容。图表指南支持从小图趋势进入交互详情。[watchOS 设计](https://developer.apple.com/design/human-interface-guidelines/designing-for-watchos) · [常亮隐私](https://developer.apple.com/design/human-interface-guidelines/always-on) · [图表](https://developer.apple.com/design/human-interface-guidelines/charting-data) | 生图和原型候选场景为抬腕读到「指标、测量时间」，一两步记录感受。手机承接睡眠明细与周月对照。 |

## 立项时需要挑战的竞争假设

苹果已公布面向支持 Apple Intelligence 的机型的健康洞察和跨维度长期趋势，具体功能受地区、语言、机型影响。Apple 自家的 Readiness 面向 Series 12 与 Ultra 4。建议在用户实际的 iPhone、S5、S10 上检查可用体验，再请用户比较「前夜睡眠与第二天自报疲劳配对，之后一次习惯调整能否复盘」和系统已有的洞察哪一项更有帮助。[苹果产品公告及适用条件](https://www.apple.com/newsroom/2026/09/apple-advances-health-and-fitness-capabilities-using-apple-intelligence/)

## 待实机验证的计划

| 场景 | 留存哪些证据 | 哪个决定依赖结果 |
| --- | --- | --- |
| 两表轮换及跨午夜同步 | 手机及两表的系统版本、样本来源、起止时刻、各自抵达时间、重叠与删除前后的日合计；与健康 App 同日同指标比对 | S5 客户端支持范围、同步说明及合并规则 |
| 午睡与安静坐卧对照 | 由用户独立标记休息与自觉入睡的起止、设备和跟踪设置，分别统计 15–30 分钟、30–60 分钟、至少 60 分钟时系统记录/漏记与清醒被误记次数。用户回忆仅作为体验对照 | 是否值得增加「疑似午睡，待确认」，何时仅提供补记 |
| 上班、活动、静坐、未佩戴和锁屏 | 每种条件下对照样本时间、间隔、可见性及新鲜度。记录提示实际到达时间与用户是否觉得及时 | 是否值得启用压力提醒，如何显示过期状态 |
| 部分授权与修订 | 仅开放睡眠，记录手机表现。删除或补录一段睡眠后核对当日和周报，查看缺失数据是否触发误判 | 空状态文案、纠错及报告重算 |
| 表端与手机原型 | 用同一组有缺口的示例，请用户抬腕读出最新测量时间，在手机指出午睡来源和回顾使用的有效天数 | 双端视觉层级与开发前生图定调 |

以上是计划内的验证场景。本轮未接入用户的健康数据或真机，也未运行构建。
