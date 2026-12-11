# iPhone 测试包

在 [GitHub Actions 手动打包页](https://github.com/qipeijun/FeelGood/actions/workflows/iphone-ipa.yml) 点 **Run workflow**，选择分支、填写本次更新内容并确认。也可以告诉 Codex「给我打一个 main 分支的 iPhone 测试包，版本 0.2.0，更新说明按实际改动整理」。只有手动触发才会编译。

版本号留空会读取所选分支的工程版本。表单填写的版本号只用于本次运行。每次新发起的运行都会分配递增的构建号，重新运行同一任务沿用原构建号。

发布成功后，在 [Releases](https://github.com/qipeijun/FeelGood/releases) 找到对应的测试版（Pre-release）。标题显示版本号和构建号，正文列出更新内容、对应提交和安装方法。展开 **Assets**，直接下载 `FeelGood-版本号-构建号-unsigned.ipa`，在 iPhone 上用全能签导入并签名安装。Actions 的 **Artifacts** 同时保留一份压缩包。

## 覆盖升级

1. 在旧版中记一条容易辨认的日记，记下日期和原话。
2. 选择更高版本，或同版本下构建号更大的测试包。保留已安装的应用，在全能签中沿用旧版的签名团队和 Bundle ID。原始包的标识为 `com.qipeijun.feelgood`，如果首次签名时改过，则沿用改后的值。
3. 在原应用上覆盖安装，确认版本已更新，再按日期找到原来的日记，补记一条并重新打开。若系统提示签名不匹配或要求卸载，先取消并核对签名配置，卸载可能清除本地日记。

从 0.1.1 起，打开「今天」会检查公开发布的 iPhone 测试包。点右上角「版本更新」或「有新版本」，可以手动检查、阅读更新内容、复制直链或下载 IPA。首次从 0.1 升级时先到 Releases 下载。
