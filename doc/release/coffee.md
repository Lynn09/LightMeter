# LightMeter 自愿赞助

在「胶卷与器材 → 关于 LightMeter → 请我喝杯咖啡」提供单次、自愿的开发者小费。所有功能免费，不提供付费权益、订阅或外部收款链接。商品 ID 为 `lightmeter.tip.coffee`。价格取自 StoreKit 的 `displayPrice`，本地测试金额仅作演示。

## 本机验证

安装 XcodeGen 后可运行 `bash scripts/test-coffee.sh <模拟器 UDID>`。脚本使用独立的临时测试宿主，不改变主工程的运行配置。iOS 26.2 模拟器已通过商品加载、单次购买、重复点击保护和家长批准测试。iOS 26.4 模拟器出现 SKInternalErrorDomain Code 3，未能保存测试配置。检查单项测试实际通过，跳过不算通过。

1. 将 [Coffee.storekit](../../tests/Coffee.storekit) 添加到 Xcode Project Navigator 的测试分组，关闭所有 Target Membership。复制本地开发 Scheme，在 Edit Scheme → Run → Options → StoreKit Configuration 选中此文件。不要改共享发行 Scheme。
2. 通过 Xcode 启动，在测光、回看和设置首页确认无购买弹窗。进入赞助页，核对价格和单次付款说明。在模拟交易面板取消，确认仍可使用所有功能。
3. 再次点击购买并通过模拟确认，核对致谢文案。连点应仅出现一次系统确认。通过 Debug → StoreKit → Manage Transactions 检查交易已完成。退出赞助页后重新进入，才可发起另一笔赞助。
4. 打开 Ask to Buy，核对等待状态，审批前不显示成功。模拟批准后核对致谢。测试网络失败、商品缺失和限制购买时的提示。重新获取价格不能自动发起购买。
5. 测试结束将 StoreKit Configuration 设为 None。使用生产配置的沙盒环境复测，不在正式环境进行测试扣费。

## 上线前

- 在对应 App ID 和目标配置中确认 In-App Purchase 可用。在 App Store Connect 核对付费协议、税务及银行资料。为发行应用创建一个消耗型项目，与代码中的商品 ID 完全一致。选择销售地区和正式价格，填写本地化名称、说明及审核截图。不同 Bundle ID 的调试版本不会自动获得发行应用的商品。
- 在 App Store Connect 沙盒校验真实本地化价格、取消、待审批、成功、重新启动及未完成交易处理。无商品时页面显示暂不可用，不会模拟收款成功。
- 首次提交时将内购项目与应用版本一起送审。在审核备注中说明入口、单次自愿付款及全部功能免费。发布前复核隐私声明和商店元数据。

参考 Apple [审核指南 3.1.1](https://developer.apple.com/app-store/review/guidelines/#in-app-purchase)、[创建消耗型项目](https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/create-consumable-or-non-consumable-in-app-purchases/)及 [StoreKit 测试](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-storekit-testing-in-xcode)。
