# FeelGood · 好状态

![从夜里安睡到清晨散步，抬腕看看自己的状态](docs/design/readme-cover.jpg)

FeelGood 是 iPhone 和 Apple Watch 上的个人健康助手。手表记得你昨晚睡了多久，你记得今天下午那场会让人有多累。FeelGood 把这两种记录放回同一天，方便你从自己的经历里找规律。

## 你可以回顾什么

- **某一天的状态**　在手表上点选当下的心情、压力或精力，也可以在手机上写下当时发生的事。以后翻到这一天，感受、睡眠、训练和称重记录都能按时间查看。
- **一段时间的变化**　连接苹果健康后，可以回看睡眠、活动、体重和体脂记录，再对照自己填过的心情与压力。看体重时，可以沿着同一台秤的七日均线观察变化，也可以点回某天看原始读数。
- **睡眠与压力的关系**　周报把每晚的主睡眠和起床当天下午的压力自评配在一起。可比较的记录够多时，你能看到睡得较短和较长的两组日子里，各有几天自觉压力偏高。点开日期就能查看依据。

## 试用

iPhone 测试版以未签名 IPA 发布，下载后需签名安装。每个版本的更新内容见发布页。

[下载 iPhone 测试版](https://github.com/qipeijun/FeelGood/releases) · [安装与覆盖升级](docs/development/iPhone测试包.md)

## 本地开发

用 Xcode 打开 `FeelGood.xcodeproj`，选择 `FeelGood` 或 `FeelGood Watch` 运行对应应用。工程最低部署版本为 iOS 17 和 watchOS 10。健康记录和报告的计算逻辑位于 Swift 包 `FeelingJournal`，可在仓库根目录运行 `swift test`。
