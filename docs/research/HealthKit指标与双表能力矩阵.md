# HealthKit 指标与双表能力矩阵

2026-12-11。对照 FeelGood V0.1 PDF 第 8–9 页的 18 类数据和第 18 页的功能优先级。P0、P1 沿用 PDF 的**功能级提案**；同类指标中的可选项不自动成为首版承诺。表中数字版本按「iOS / watchOS」顺序表示公开符号的引入版本。设备栏讨论记录的产生条件，手机读取已有记录还取决于授权、数据来源和同步。S5 最高 watchOS 10.6.1，S10 可更新到 watchOS 27。[Apple 兼容表](https://support.apple.com/en-la/118490) · [HealthKit 类型目录](https://developer.apple.com/documentation/healthkit/data-types) · [各类型读写权限](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)

## 核心趋势、睡眠与主动记录

| 指标及产品用途 | 公开字段与显示单位 | S5 / S10 实际生产路径 | 验证与显示条件 |
| --- | --- | --- | --- |
| 心率，活动背景和近期趋势 | heartRate，次/分（8/2） | 两表自动间歇测量，运动及主动打开心率会产生不同采样背景 | 分开比较静止、运动和恢复期，显示测量时间与缺口。[心率白皮书](https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf) |
| 静息和步行平均心率，长期基线 | restingHeartRate、walkingHeartRateAverage，次/分（11/4） | 两表由系统结合活动与心率估计 | 使用系统样本，区分佩戴不充分与确有记录。静息心率不取当天最低心率。[Apple 心率说明](https://support.apple.com/en-sg/120277) |
| HRV 与个人基线 | heartRateVariabilitySDNN，毫秒（11/4）；新版 RMSSD 见下 | S5/S10 基础路径都是自动生成且相对稀疏的 SDNN，也可能有正念呼吸期间记录 | 同设备、时段、情境展示，再验证不同来源合并是否合理。分析逐搏间隔须另查 HKHeartbeatSeriesQuery 的可见记录和间隙。[HRV 白皮书](https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf#page=13) |
| 夜间睡眠与中断，P0 | sleepAnalysis（8/2），区间起止、分钟及分类；分期自 16/9 | 两表佩戴并启动相应跟踪后可有睡眠及分期记录 | 对实际存在的 asleepCore、asleepDeep、asleepREM、asleepUnspecified、awake、inBed 分别处理。卧床和睡眠区间可能重叠；累计汇总避免重复，未覆盖时段留空。[睡眠区间](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis) · [分期验证](https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf) |
| 午睡，P0 已记录时段，P1 补充识别 | 仍用 sleepAnalysis 起止和分钟，主睡眠与午睡的业务归属待确认 | S5 无 watchOS 11 的计划外跟踪改进；S10 对检出的计划外睡眠可产生记录，两表均可作为用户主动补记入口 | 白皮书对 1–3 小时已检出时段写睡/醒、超过 3 小时写分期。15–30 分钟待人工时间记录对照；夜班白天长睡也可能是主睡眠。[Apple 白皮书附录](https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf#page=9) |
| 睡眠呼吸、夜间温度、血氧，支持睡眠/恢复解释 | respiratoryRate，次/分（8/2）；appleSleepingWristTemperature，℃（16/9）；oxygenSaturation，%（8/2） | 睡眠呼吸两表可有；腕温、血氧 S5 无对应传感器，S10 有条件。腕温依赖夜间跟踪，血氧取决于地区、型号、设置 | 对照睡眠区间和样本来源。区分腕温与体温，区分缺样和零值。S10 美版部分型号在 iPhone 处理血氧，实机核对读取结果。[Apple 生命体征](https://support.apple.com/en-ae/120142) · [Apple 类型](https://developer.apple.com/documentation/healthkit/data-types) |
| 步数、距离、爬楼和运动分钟，P0 活动概览 | stepCount（步）、distanceWalkingRunning（km）、flightsClimbed（层），8/2；appleExerciseTime（分钟），9.3/2.2 | S5/S10 自动记录，手机也可产生部分同类记录 | 走同一段路后与「健康」对照日累计，避免手表和手机相加；未佩戴且无样本不等于久坐。[iPhone 与 Watch 来源](https://support.apple.com/guide/iphone/intro-to-health-data-iphbb8259c61/ios) |
| 运动类型、时长、心率、活动能量，P0 运动回顾 | HKWorkout（8/2）含 workoutActivityType、起止、duration（秒）。关联 heartRate（次/分）、activeEnergyBurned（千卡，8/2） | 两表由用户开始锻炼、系统提示后确认或第三方写入。运动日常累计与逐次训练分别读取 | 核对暂停造成的时长差异与缺失的心率，检验重叠训练来源。每段步行是否有 workout 取决于来源。[HKWorkout](https://developer.apple.com/documentation/healthkit/hkworkout) · [活动类型](https://developer.apple.com/documentation/healthkit/data-types) |
| 情绪记录，P0 | HKStateOfMind（18/11），valence（−1 至 1）、labels、associations、kind，区分此刻感受与全天心情 | S10 可经兼容系统主动记录；S5 的 watchOS 10 支持系统的心理状态记录体验，第三方无法在该表直接调用 watchOS 11 的类。另可设计自有快捷输入，由手机承接 | 验证 S5 经系统记录后，已授权手机能读到什么；自有输入和手机重试不得重复。单独记录唤醒度时定义自己的量尺。[系统心理状态](https://support.apple.com/en-us/119065) · [公开字段](https://developer.apple.com/documentation/healthkit/hkstateofmind) · [API 版本](https://developer.apple.com/tutorials/data/documentation/healthkit/hkstateofmind.json) |
| 疲劳、主观压力、睡眠满意度，P0 状态回顾 | 疲劳症状可用 fatigue（13.6/7，类别及严重度）。每日自评、量表及醒后恢复可使用产品记录，维度、选项与量表版本分别保存 | 两表和手机可主动填写。正念或引导呼吸可记录 mindfulSession（10/3）起止和时长 | 首次测量明确问题和时间范围，只有练习时长时不生成自评分数或呼吸频率。PSS-10 等许可另核。[症状与正念类型](https://developer.apple.com/documentation/healthkit/data-types) |
| 生活事件，P0 记录、P1 规律发现 | 产品时间点或区间、工作/加班/社交/休息等标签；HKStateOfMind.associations 可承载与某次情绪关联的既有选项 | S5/S10/手机由用户主动记录 | 没有事件记录时不假设「没有加班」。核对跨午夜事件与次日情绪的配对。[心理状态字段](https://developer.apple.com/documentation/healthkit/hkstateofmind) |
| 体重、BMI、体脂率，P0 趋势及 P1 Keep 适配 | bodyMass（kg）、bodyMassIndex（HealthKit count，界面通常无单位）、bodyFatPercentage（%），8/2 | 两表均依赖外部体脂秤、手动或其他应用写入。可由身高体重计算 BMI 时标注推算 | Keep 需逐项验证产生新样本与已有历史；同值的两次真实称量均保留。体脂缺失时体重仍可使用。[Apple 身体测量](https://developer.apple.com/documentation/healthkit/data-types) · [Keep 调研](keep-scale.md) |

## 体能、系统事件与扩展指标

| 指标及用途 | 公开字段与显示单位 | S5 / S10 来源和条件 | 实测与解释范围 |
| --- | --- | --- | --- |
| ECG、系统心脏事件，记录与回顾 | HKElectrocardiogram（14/7），记录时间、系统分类、可选平均心率（次/分），如读取波形按导联记录电压；highHeartRateEvent、lowHeartRateEvent、irregularHeartRhythmEvent 为事件类别 | 两表有 ECG 硬件，需受支持地区、资格、开启功能及用户在系统 ECG App 触碰表冠。通知记录由系统按配置生成 | 先验手机可访问的历史 ECG 和分类。腕上读取 API 的存在不能启动一次系统级 ECG 测量。重现系统记录时保留来源、测量时间及「无法判定」等原始状态。[ECG 使用说明](https://support.apple.com/en-ie/guide/watch/apdea4c50a57/27/watchos/27) · [ECG 对象](https://developer.apple.com/documentation/healthkit/hkelectrocardiogram) · [系统事件](https://developer.apple.com/documentation/healthkit/data-types) |
| 有氧适能、运动后一分钟心率恢复，运动回顾和 P1 恢复观察 | vo2Max（11/4），mL/kg/min；heartRateRecoveryOneMinute（16/9）官方定义为峰值运动心率至结束后一分钟的下降量，API 使用离散正值 count | S5/S10 支持相应符号。两表在合格的户外走、跑、徒步等条件下可能估算 VO₂max；HRR 是否产出需按实际训练核查 | 比较运动类型、样本时间、覆盖次数；按 API 取 HRR 的 count 和「一分钟下降」语义，避免以最后一个运动点与任意次分钟心率自行代替系统结果。[VO₂max 条件](https://support.apple.com/en-sg/108790) · [HRR 字段及单位](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartraterecoveryoneminute) |
| 步速、步长与步态，活动背景 | walkingSpeed（m/s）、walkingStepLength（cm）、walkingAsymmetryPercentage（%）、walkingDoubleSupportPercentage（%），14/7 | 苹果将多项行走指标列为放在口袋或近腰携带的 iPhone 自动估算。S5/S10 可与手机共用结果，不能凭表端符号认定它独立采集 | 仅带表与带手机步行分别检查每项样本来源；运动速度和日常步速分别呈现。[Apple 行走数据](https://support.apple.com/en-ie/guide/iphone/iphbb8259c61/ios) · [指标定义](https://developer.apple.com/documentation/healthkit/data-types) |
| 噪声、日照，生活环境关联 | environmentalAudioExposure（dBA，13/6）；timeInDaylight（分钟，17/10） | 两表在启用环境声测量时可能生成噪声级别；日照 S10 在消费端支持范围，S5 的文档表述不一致 | 噪声看暴露时段，日照看估计的日间户外分钟。按设备分别实测，缺数据与室内零分钟分开。[噪声使用条件](https://support.apple.com/en-gb/HT209593) · [日照证据与 S5 分歧](新增指标依据.md) |
| 饮食、饮水、咖啡因、酒精，P1 生活因素或 P2 营养分析 | dietaryEnergyConsumed（千卡）、dietaryProtein、dietaryCarbohydrates、dietaryFatTotal（g）、dietaryWater（mL）、dietaryCaffeine（mg）、numberOfAlcoholicBeverages（标准杯数） | S5/S10 都依赖用户输入或其他应用，核对记录口径。不同国家标准杯定义需单独约定 | 饮食标签可作为事件单独存在，缺少量与单位时保留定性记录。杯饮料、咖啡因毫克与血液酒精浓度分别建模。[营养与酒精数据](https://developer.apple.com/documentation/healthkit/data-types) |
| 血压、血糖、血脂，P1 长期健康评估待选 | bloodPressureSystolic / bloodPressureDiastolic（mmHg，保留成对测量）；bloodGlucose（mmol/L 或 mg/dL）；检验单血脂需保留项目编码及报告单位，候选来源 HKClinicalRecord + FHIR 实验室结果 | S5/S10 本项目均以血压计、血糖仪、实验室或手动数据为来源；手机链接的临床记录受机构和地区覆盖及专门授权限制 | 核对测量、单位、餐前后背景与日期，区分 LDL、HDL、总胆固醇。dietaryCholesterol 表示食物摄入，不能填充血脂检验。资料不齐时展示已有项。[HealthKit 类型](https://developer.apple.com/documentation/healthkit/data-types) · [临床记录及授权](https://developer.apple.com/documentation/healthkit/accessing-health-records) |

## iOS 27 的公开变化

- **HRV 新字段。** 官方 DocC 元数据显示 heartRateVariabilityRMSSD 自 iOS 27.0、watchOS 27.0 起提供。Apple 将系统 Recovery HRV 新体验列在 S12/Ultra 4。S10 能安装 watchOS 27，S5 不能，因此 S10 的 API 可用性和两表是否自行产出此类样本分别核验。产品以毫秒表达 RMSSD，按独立序列保留来源。该符号文档尚少，具体读取单位用目标 SDK 与真实样本复核。SDNN 的历史与 RMSSD 的历史分开统计。[Apple RMSSD 符号/版本](https://developer.apple.com/tutorials/data/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilityrmssd.json) · [Apple 新设备能力](https://www.apple.com/newsroom/2026/09/apple-advances-health-and-fitness-capabilities-using-apple-intelligence/)
- **运动训练区间。** HKWorkoutZoneGroup（27/27）新增对特定训练的心率、骑行功率区间及区间内时间的访问，系统还支持读偏好区间及训练中接收更新。S10 在系统版本和训练数据都满足时可验证，旧 S5 历史需看实际 workout 是否附区间。与运动努力程度 workoutEffortScore / estimatedWorkoutEffortScore（2024 年引入）分开。同期新增 menopausalState、bleedingAfterMenopause 等类别，V0.1 尚未提出对应功能。[HealthKit 更新](https://developer.apple.com/documentation/updates/healthkit)
- **睡眠评分与 Readiness。** Apple 官方应用能显示的体验与第三方公开字段分别核对。2025 年 Apple DTS 答复当时无睡眠评分读取 API；本次检索当前公开数量类型、类别与更新说明仍未定位苹果系统睡眠评分或 Readiness 总分读取接口。HKScoredAssessment 的已列子类为 GAD-7 和 PHQ-9。现有设计可独立展示已授权的睡眠时长、时段和分期。[Apple DTS](https://developer.apple.com/forums/thread/800403) · [官方数量标识符](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier) · [评分基类](https://developer.apple.com/documentation/healthkit/hkscoredassessment)

## 数据接入的验收入口

每个字段至少对照「健康」同一条明细的值、单位、测量时间及来源。两表各自佩戴一段可辨认的时间后，在 iPhone 查来源及重叠记录。累积量、睡眠区间、离散测量和主观反馈分别验收聚合结果；权限只开一部分、样本修改或删除、手机锁屏及旧记录迟到时复查报告。每种设备的实测记录包括系统版本、数据类型、来源、观察时长、样本数及实际覆盖区间。没有可用记录时，不从空结果推断用户拒绝授权。[HealthKit 读取与变更](https://developer.apple.com/documentation/healthkit/reading-data-from-healthkit) · [隐私行为](https://developer.apple.com/documentation/healthkit/protecting-user-privacy) · [双表实测设计](apple-watch.md)

本次核查使用 Apple API 文档、DocC 平台元数据、设备使用指南与白皮书。尚未获得目标 iPhoneOS SDK 的编译结果、用户双表样本或实测延迟。优先级仍需产品评审。
