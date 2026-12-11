# 06: 重构 Apple Watch 端表冠分页与快记体验

**What to build:** 将 Apple Watch 端从裸列表与下拉选择器重构为 OLED 纯黑底、表冠纵向分页（两页聚焦）的原生 watchOS 体验：第 1 页聚焦「此刻快记」，顶部轻切压力 / 心情 / 精力维度，主体为高对比大触控选项胶囊，点按即刻保存并触发触觉反馈，底部清楚展示已同步或待同步条数与一键重试入口；第 2 页聚焦「全天睡眠」，以大圆体突出全天睡眠时长、同步时间戳与状态提示。确保同时适配 Apple Watch Series 5（watchOS 10.6.1 小屏）与 Series 10。

**Blocked by:** 01: 建立苹果原生视觉系统与纯 Swift 展示组装层

**Status:** ready-for-agent

- [ ] Watch 端采用表冠纵向两页切换，第 1 页大触控按钮点选压力、心情或精力即刻保存并给出清晰的触觉与已保存/待同步视觉反馈。
- [ ] 离线状态下显示待同步条数与重试入口，重连同步后自动清空待发队列且不重复落库。
- [ ] 第 2 页以「X小时Y分」大圆体展示手机同步来的全天睡眠总量及最近更新时间，确认午睡后同步更新。
- [ ] 仅使用 watchOS 10+ 兼容 API，在 Series 5 40mm 小屏与 Series 10 上文本与按钮均不截断。

## Comments

2026-12-11 · 代码阶段已落地并通过 FeelingJournal 19 项 Swift 单元测试、全量 Swift 6 语法与类型预检、plutil 工程校验及 git diff --check。iOS/watchOS 真机运行、Liquid Glass 光学效果、浅深色/大字号/降低透明度及 S5/S10 实测见 [设备集中验收](../../first-release/设备集中验收.md#原生-ui-重构专项验收native-ui-redesign)。
