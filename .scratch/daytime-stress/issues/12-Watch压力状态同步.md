# 12：Watch压力状态同步

Status: ready-for-agent
Blocked by: 06、08

交付：同步最新状态和可追溯历史，支持离线恢复。范围为非 UI 本地研发，产品约束见[规格](../spec.md)。

- [x] 同步最新状态和可追溯历史，支持离线恢复。
- [x] 乱序不覆盖新状态，重复包不重复计数，与睡眠通道共存。
- [x] 用虚构输入验证成功与边界，设备验证单列。

## Comments

2026-12-12 本地研发完成。证据：offlineRoundTripAndDeletion、replyBeforeDeliveryAndRemovalOfEvidence；WCSession 仅静态核对。见[接入与验收](../../../docs/development/日间压力核心接入与验收.md)。
