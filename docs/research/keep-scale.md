# Keep 体脂秤与苹果健康

2026-12-11 · 用户已确认其苹果健康中有体重和体脂率两项记录。所附摘要截图直接显示体重和 BMI；体脂率依据用户确认。FeelGood 以授权后的 HealthKit 读取为接入方案，开发时再核对样本来源、可读历史范围和删除同步。

## 已查到的能力与缺口

| 环节 | 证据及结论 |
| --- | --- |
| 秤 → Keep | Keep 的 iOS 应用说明提到智能设备接入、身体数据记录及体重同步，明确叙述了第三方数据进入 Keep 的方向。公开说明未给出每款秤、每个指标向苹果健康输出的对照表。称量后在 Keep 看到哪两项，是用户这款秤的第一项证据。[Keep 在中国区 App Store 的产品说明](https://apps.apple.com/cn/app/id952694580) |
| Keep → 苹果健康 | 苹果允许用户按 App 和类型分别控制写入、读取权限。本次查到的 Keep 官方介绍和公开材料不足以确认当前 iOS 版会为指定秤自动写入体重、体脂率，更未确认重装、换机和初次授权时的历史回填。Keep 官方隐私政策入口可达，但页面静态响应未提供可独立验证的逐字段写入表。[苹果健康共享指南](https://support.apple.com/zh-cn/guide/iphone/iph5ede58c3d/27/ios/27) · [Keep 隐私政策入口](https://m.gotokeep.com/fd-page/document/show?param=privacy) |
| 苹果健康 → FeelGood | HealthKit 分别定义体重 bodyMass、体脂率 bodyFatPercentage、BMI bodyMassIndex 和去脂体重 leanBodyMass。可分别授权、分别读取。体重一项可用时仍可做体重趋势，体脂空值保持空缺。去脂体重与秤所报肌肉量含义不同。授权后可以查询可见的历史样本。[Apple 身体测量类型](https://developer.apple.com/documentation/healthkit/data-types) · [读取数据](https://developer.apple.com/documentation/healthkit/reading-data-from-healthkit) |
| 历史与文件导入 | 苹果健康支持用户导出已进入其数据库的数据为 XML。仍留在 Keep 内的旧称量，要看 Keep 是否提供逐条导出和文件实际列。此次未取得该秤的导出样例，不能承诺 CSV、历史补传或具体可回填年限。只有发现历史断档且取得合适的脱敏文件样例时，再评估导入。[苹果导出说明](https://support.apple.com/zh-cn/guide/iphone/iph5ede58c3d/27/ios/27) |
| Keep 账号直连 | Keep 在公司公告中提到 KeepClaw，发布者提供的 keep-query 包说明列举查询近期身体数据、体脂统计。尚未查到可供第三方原生 iOS 应用嵌入的授权条款、原始称量记录稳定 ID、分页、删除同步与完整历史契约。将它保留为后备调研项；需核对授权和实际输出再排期。[Keep 公司公告](https://www.hkexnews.hk/listedco/listconews/sehk/2026/0325/2026032500120_c.pdf) · [发布包说明](https://www.npmjs.com/package/@keepclaw/keep-query) |

## 一次称量能验证什么

1. 从秤背面或 Keep 设备详情记下型号，记录 Keep 和 iOS 版本。在 Keep 中选一条有明确日期的旧称量作对照。
2. 在 iPhone「健康 → 摘要 → 头像 → 隐私 → App → Keep」查看**允许 Keep 写入**的类别，分别记体重、体脂率有无开关及状态。若 Keep 还未发起权限请求，先检查 Keep 的苹果健康连接入口。只有读权限时，无法证明可以输出。[苹果健康共享指南](https://support.apple.com/zh-cn/guide/iphone/iph5ede58c3d/27/ios/27)
3. 按日常方式上秤，确认这是自己的身体档案，并在 Keep 查看新记录的称量时间及实际字段。在「健康」分别进入体重和体脂率的全部数据，打开对应条目，核对日期、值、单位和来源。只需要反馈两个字段有无以及来源，可以隐去具体体重。[苹果健康数据及来源管理](https://support.apple.com/en-mt/108779)
4. 另查步骤 1 的旧日期。新样本存在、旧样本缺失，只能确认新记录已同步。旧样本已存在，还要看它是过去已同步还是开通后回填；未知时只标「该段历史可读」。另一次称量后复核可重复性。手机健康中若只能识别来源 Keep，产品中就只标 Keep，不推断具体秤。
5. 开发后再验最后一段：分别授权 FeelGood 读取，核对与苹果健康同一记录的时间、单位、来源；重新打开应用没有多一条，删除后趋势重算。多次真实称量可能具有相同数值，不能只按日期或体重去重。[HealthKit 查询与变更](https://developer.apple.com/documentation/healthkit/reading-data-from-healthkit)

**验收口径**：两个字段分别记录「Keep 有记录」「苹果健康有 Keep 来源的记录」「FeelGood 能读到」三项。前两项可在立项阶段验证，第三项等待开发。未得到本机证据时，规格写「支持读取苹果健康已有体重、体脂率」，Keep 全量历史、其他体成分、账号直连均保留待核。
