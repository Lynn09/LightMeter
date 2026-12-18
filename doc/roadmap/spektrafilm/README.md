# B5 · Spektrafilm 来源与发布核查

核查日期 2026-12-18，基于 [3bb2c2d](https://github.com/andreavolpato/spektrafilm/tree/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc) 。本次只提交审计信息，未导入引擎、配置或 LUT。**尚未批准在 TestFlight 或 App Store 包中分发相关资源。** 这是项目的发布建议，不代表上游禁止商业应用。

## 配置映射

[manifest.json](manifest.json) 以 [FilmPreset.swift](../../../LightMeter/Models/FilmPreset.swift) 的包装资源名关联 ISO 和上游 stock，避免使用运行时 UUID。配置文件位于 [profiles](https://github.com/andreavolpato/spektrafilm/tree/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm/data/profiles) 目录，文件名为 stock 加 .json。Git blob ID 用于复核对象身份。每个上游配置的原作者为 Andrea Volpato，适用下述专门条款。

| 选择 | 对应配置 | 开发处理 |
|---|---|---|
| Portra 400 | kodak_portra_400 | B6 首批负片 |
| Velvia 100 | fujifilm_velvia_100 | B6 首批反转片 |
| Portra 160 | kodak_portra_160 | D2 负片 |
| Gold 200 | kodak_gold_200 | D2 负片 |
| Ultramax 400 | kodak_ultramax_400 | D2 负片 |
| Provia 100F | fujifilm_provia_100f | D2 反转片 |
| Ektachrome ISO 100 | kodak_ektachrome_100 | D2 确认乳剂版本后开放，名称和 ISO 不能证明具体版本 |
| Velvia 50 | 缺失 | 保留测光，显示“模拟未提供”。D3 另核数据权利后独立建模，不替换成 Velvia 100 |

## 分发判断

| 对象 | 证据与残留问题 | 下一步 |
|---|---|---|
| Python 引擎与代码移植 | [LICENSE](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/LICENSE) 和 [README](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/README.md) 指向 GPLv3 | 不向 iOS 目标复制、翻译或链接其代码。若要引入，先审查组合程序的源码提供、授权、分发限制与签名安装条件，或另谈许可 |
| JSON、派生 3D LUT 与换格式的查表数据 | [作者专门许可第 1–21、37–84 行](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/SPEKTRAFILM_LICENSE.txt#L1-L84) 指定 CC BY-SA 4.0。根目录和资源目录的专门许可 Git 对象相同。README 另有自定义许可和禁止转售措辞 | 按派生资源管理。桌面生成、转成纹理或压入安装包都不视为消除义务。发版前澄清冲突，复核商店附加条款和技术限制 |
| 单独付费滤镜包 | [专门许可第 87–108 行](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/SPEKTRAFILM_LICENSE.txt#L87-L108) 把不单卖 LUT 等列为作者额外愿望 | 暂不计划独立售卖。书面确认涉及商业分发、应用内付费、资源导出和署名位置的边界 |
| 手机模拟成片 | 作者在专门许可第 40–44 行区分完成的照片与可复用资源 | 用户照片不随附滤镜授权或水印。不要把可复用 LUT 嵌入照片文件 |
| 厂商数据、包装和品牌 | 上述许可未统一覆盖其他来源的素材 | 单列包装 PNG、品牌使用、参考图、厂商曲线和演示图片来源。未确认的素材不进入分发包 |

本表用于工程决策。实际发布前应结合 [CC BY-SA 4.0 正文](https://creativecommons.org/licenses/by-sa/4.0/legalcode.en) 第 2、3 节和 [GPLv3 正文](https://www.gnu.org/licenses/gpl-3.0.en.html) 第 5、6、10 节复核具体交付方案。

## B6 可先做的工作

- 使用自有恒等色表、灰阶和色卡测试预览、静帧与曝光隔离。无批准配置时显示原色，避免把原型 tint 当作正式胶片模型。
- 若使用 Spektrafilm 生成候选 LUT，在隔离的研究环境记录版本和参数。保留每份输入的 blob ID、观察路径、色域、输出文件 SHA-256 及修改人。不要自动写入 App 资源目录。
- 准备关于页与随附说明，包含作者、[项目地址](https://github.com/andreavolpato/spektrafilm)、许可链接、修改内容和修改人。按同许可提供派生资源。另附未修改的专门许可和 CHANGELOG.txt 属本项目建议做法。检查实际分发渠道是否妨碍接收者行使许可权利，不能假定另放下载链接即可解决。
- 若许可不适用，选用另行授权的资源或独立采集色卡与自有扫描样本，保留来源记录。未取得书面澄清前保持清单的 distributionApproved 为 false。此次没有联系上游。

## 复核

从仓库根目录使用 Python 3.9 或更高版本。默认检查不联网。第二条读取本机已有的 GitHub 递归树响应；第三条用 curl 对公开的固定版本取证，只在内存中读取响应。

```sh
python3 doc/roadmap/spektrafilm/audit.py
python3 doc/roadmap/spektrafilm/audit.py --tree /path/to/github-tree.json
python3 doc/roadmap/spektrafilm/audit.py --online
```

在线模式校验完整 Git 树、11 个对象的 Git blob 哈希，以及七份配置的 stock、正负片类型和许可标记。超时、限流或不匹配都必须视为核验未完成。脚本不判定商店法律兼容性，也不测试色彩准确度。
