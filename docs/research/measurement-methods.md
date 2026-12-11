# 健康量表与生活规律指标的采用条件

2026-12-11 · FeelGood 立项调研。**建议先交付用户能核对的睡眠时段、当下感受和每周活动记录。** 六种候选方法分别回答六个问题。能读到几天手表数据，并不意味着六种结果都能计算。下列产品取舍供需求评审，尚未在两块实表上验证。

## 1. 我每天是不是在相近时刻睡觉？

**SRI（睡眠规律指数）**比较相隔 24 小时的每一对时刻是否同为睡眠或同为清醒。令有效配对中状态相同的比例为 p，原式为 200p − 100。完全重复得 100，理论下界为 −100。原研究用 61 名大学生的 30 天睡眠日记，只取两端均有记录的配对。研究对象、记录密度及相关性结果，都不足以建立消费者的健康分界线。[Phillips 等，原文方法与公式](https://researchnow-admin.flinders.edu.au/ws/portalfiles/portal/137290951/Phillips_Irregular_P2017.pdf)

**采用条件。** Apple Watch 写入的清醒样本只覆盖两段睡眠之间的清醒片段。若把没有睡眠记录的白天一律补为清醒，两天都摘表也可能拉高规律分。反过来，只按已知的夜间时段算，重叠时段几乎全在睡，也会偏高。建议先画逐日主睡眠起止时刻、单列午睡、标出缺失日。拟引入 SRI 时，先对照全天日志，公布有效配对占比和昼夜覆盖情况，测试午睡、跨时区和整天摘表；原研究没有给出适用于本产品的覆盖率阈值。[Apple 睡眠样本定义](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis) · [SRI 原文](https://dspace.mit.edu/entities/publication/a214837c-309b-488e-85a8-d103e4bf826e)

## 2. 昨夜睡得怎样，醒来感觉如何？

**RU-SATED** 是睡眠自评量表，涵盖规律、满意度、日间清醒、时机、效率和时长。中文研究匹配了两地 911 名医护专业学生两次自评，验证对象为 v2.0 中文问卷。匹兹堡大学现提供 v4.0。中文论文记录了翻译和书面授权过程。学校说明限非商业科研、教育用途免费重印，改编须事先取得书面许可，商业使用需联系许可方。[中文验证研究及版本](https://link.springer.com/article/10.1186/s40359-023-01203-5) · [匹兹堡大学量表与许可](https://www.sleep.pitt.edu/research/measures-and-study-instruments)

**产品选择。** 睡眠详情可把时段、时长、中途清醒估计与用户自报的睡眠满意度、白天精神分别展示。缺失上床时间时，睡眠效率分母未知。若加入完整量表，应先明确使用哪个中文版本、电子分发授权和原版评分。传感器替换问卷条目后，其组合得分需要另行验证。[Apple 睡眠样本定义](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis) · [中文量表研究](https://link.springer.com/article/10.1186/s40359-023-01203-5)

## 3. 过去两周的主观幸福感怎样？

**WHO-5** 需要用户回答五个关于过去两周的问题，每项 0–5 分，求和为 0–25，可乘 4 显示为 0–100，越高表示自评幸福感越好。WHO 提供中文入口，2024 年出版物标注 CC BY-NC-SA 3.0。若规划商业发行，应先针对目标译本和发行方式取得适用许可。建议作为可选的双周回顾，保留作答日期、量表版本和回顾期；缺答显示未完成，当天的情绪打点保留为独立记录。[WHO 正式发布页、中文版本与许可](https://www.who.int/publications/m/item/WHO-UCN-MSD-MHE-2024.01)

## 4. 过去一个月，自己感受到多少压力？

**PSS-10** 为上月知觉压力自评，10 项各 0–4 分，第 4、5、7、8 项反向计分，合计 0–40。作者实验室指出它没有统一诊断截点，使用申请由 Mapi Research Trust 受理。申请本身免费，具体中文版本、电子呈现和产品使用权仍须确认。可选月度回顾适合与本人上次有效回答并列。把月度分数复制为每一分钟的压力标签，会丢失回顾期与当下事件的区别。[作者量表与许可说明](https://www.cmu.edu/dietrich/psychology/stress-immunity-disease-lab/scales/index.html) · [题目回顾窗口](https://www.cmu.edu/dietrich/psychology/stress-immunity-disease-lab/scales/html/pss.html) · [作者计分说明](https://www.cmu.edu/dietrich/psychology/stress-immunity-disease-lab/scales/html/pssscoring.html)

## 5. 能不能靠这块手表得出长期健康总分？

**AHA Life’s Essential 8（LE8）**关注心血管健康，八项为饮食、活动、尼古丁暴露、睡眠、BMI、血脂、血糖、血压。各维度评分后可取平均。仅依赖手表的睡眠和活动样本时，缺少其余维度。即使授权读取了健康数据，仍要逐项核实观测值与日期，例如血脂项目用到非 HDL 胆固醇，体重配合身高才可计算 BMI。[AHA 发布与计算说明](https://newsroom.heart.org/news/american-heart-association-adds-sleep-to-cardiovascular-health-checklist) · [AHA 科学声明入口](https://professional.heart.org/en/science-news/lifes-essential-8)

**产品选择。** 首版分别展示可用维度，保留体重原始点、移动平均、记录来源；整套 LE8 留待用户愿意补充饮食、化验、血压等资料后讨论。缺失维度以未知表示，关注某个生活习惯的单项趋势已有独立价值。若后续复用官方表格、译文、标识或图形，应按具体材料走 AHA 的许可渠道。[AHA 内容使用政策](https://www.heart.org/en/about-us/statements-and-policies/copyright-permission-guidelines)

## 6. 本周活动达到什么程度？

WHO 给一般成人的公共卫生参考为每周 150–300 分钟中等强度有氧活动，或 75–150 分钟高强度有氧活动，或等量组合，另有每周至少两天肌力训练。65 岁以上、孕产期等人群有相应说明。用年龄和适用人群匹配指南，比把同一目标推给所有用户更准确。[WHO 身体活动指南](https://www.who.int/publications/i/item/9789240015128/) · [WHO 分人群说明](https://www.who.int/europe/news-room/fact-sheets/item/physical-activity)

Apple 的锻炼圆环按达到个人快走强度等条件的完整分钟累计。从单一合计值无法拆出中强度、高强度和肌力训练日。建议周报先明确展示「已记录锻炼分钟」和可识别的训练类型；另列指南参考。待运动类型和强度分类有可核对的数据后，再展示有氧等效分钟与覆盖情况。摘表期间的空白应保留为未知。[Apple 锻炼分钟计算](https://support.apple.com/en-us/105002) · [WHO 强度与训练类型](https://www.who.int/europe/news-room/fact-sheets/item/physical-activity)

## 进入规格前的样例验收

| 样例 | 应看到的结果 |
| --- | --- |
| 两天各睡 7 小时，一天凌晨入睡、一天晚上入睡 | 时长相同，图上起止时间不同。昼夜清醒数据不足时仍可查看原始时段 |
| 夜间有分期，无明确上床时间，也没有本人反馈 | 保留已测时段，效率和满意度各自显示资料不足 |
| 日历里有 14 次情绪打点，未填 WHO-5 | 保留情绪变化，双周量表显示未作答 |
| 用户月度 PSS-10 有分数，当时在运动、心率升高 | 可查两条记录各自的来源及时间范围，不据此判断即时心理状态 |
| 仅有活动与睡眠，缺少血压、化验和生活方式信息 | 仍可查看睡眠、活动趋势，未覆盖的 LE8 维度保留未知 |
| 一周锻炼圆环累计达到 150 分钟，活动强度、肌力天数不明 | 显示已记录的分钟和未知项；宣称满足整套 WHO 指南仍缺证据 |

上述样例属于产品建议。量表授权、目标年龄、参与者愿意定期填写的频率，以及两块 Apple Watch 实际提供的昼夜覆盖率均待确认。
