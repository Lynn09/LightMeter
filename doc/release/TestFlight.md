# latent 首轮测试发行包

[English beta copy](TestFlight-en.md) · [简体中文隐私政策](privacy.html) · [English privacy policy](privacy-en.html) · [1.0 (2) SpektraFilm 本地 Beta 准备与测试说明](TestFlight-SpektraFilm-Beta.md)

## App Store Connect 简体中文文案

- 名称候选　latent 胶片测光表
- 副标题　锁定一帧，看清高光与暗部
- 类别建议　摄影与录像
- 关键词　摄影,胶卷,点测光,多点测光,曝光补偿,分区曝光,测距,景深,长曝光,反转片,负片,光圈,快门
- 宣传文本　拍下这张底片前，先看看窗外的高光和室内的暗部能否同时保留。锁定画面，滑动分区尺，在同一帧上比较曝光选择。

### 应用描述

latent 为使用手动胶片相机的摄影师提供曝光参考。选择胶片和拍摄 EI，锁定光圈或快门，就能查看另一项参数的建议值。

街拍时，用中央方框瞄准主体，按一下测光。面对逆光人像，轻点画面分别测量脸部和背景。遇到复杂光线，可以同时读取 9、16 或 25 个区域，锁定这一帧，再选择保留暗部或保护高光。

八款胶片预设支持单独调整宽容度。根据自己冲扫的包围曝光样片，以三分之一档修正高光和暗部边界。还可以记录每张底片的参数，或用减光镜补偿和 B 门倒计时辅助长曝光。

开启「测光并拍照」后，单点测光或分区锁定会把取景照片和参数保存到本机。冲扫后，在测光记录中导入你选中的照片，手动对齐并滑动分界线比较。关闭「测光并拍照」即可只测光。

实时测光需要相机权限，激光测距需要支持 LiDAR 的设备。分区读数基于手机预览估算，胶片预设为参考值。测试重要场景前，建议用熟悉的测光表和实拍结果校对。

## TestFlight 测试说明

### Beta 描述（可直接粘贴）

latent 帮助胶片摄影师在拍摄前选择曝光参数、预览取景构图，并将本机保存的取景照片与冲扫底片对齐比较。请用熟悉的胶片相机和测光表对照 latent，重点验证曝光参考、分区锁定、高清照片保存与冲扫对齐。无需登录，首次启动请允许相机权限；激光测距为可选项，需要支持 LiDAR 的设备。本轮测试不包含实验性胶片模拟色表，候选版本为 1.0 (1)。

### 本轮测试重点

1. 在均匀光线下对准同一张灰卡，使用相同 EI，对比中央测光和参考表的读数。请记录光圈、快门和光源。
2. 在窗边试用分区测光。点击左下角切换 9、16、25 区，锁定后移动手机。画面和读数应一起停住，解锁后恢复实时取景。
3. 在锁定画面上滑动分区尺。观察高光数字的斑马纹和暗部箭头，再切换假色，检查图层位置。
4. 打开胶卷与器材，调整一款胶片的宽容度。切换胶片后再切回来，确认自定义值没有串用。
5. 在「胶卷与器材」中开启「另存高清照片」，拍摄后在测光记录中对比取景静帧与高清照片的尺寸和时间差。若设备仅保留静帧，请记录机型和所用镜头。
6. 打开带取景照片的测光记录，导入三张测试冲扫。分别调整两张的缩放与位置，点「保存对齐」。重启后确认每张照片保留各自的对齐设置。
7. 仅用测试记录验证删除。左滑移除一张冲扫，确认其余副本可用。再删除整条记录，检查其他记录和相册原图都未改变。
8. 有 LiDAR 的设备请对比卷尺读数。没有 LiDAR 的设备请确认普通测光仍可使用。
9. 在 iPhone 设置中为 latent 分别选择简体中文和英文。核对胶片、EI、卷名和历史读数是否保持一致。更改地区时检查距离单位和小数点。
10. （可选，仅当本构建启用赞助入口）在「胶卷与器材 → 关于 latent → 请我喝杯咖啡」中查看单次自愿赞助弹窗与沙盒价格展示，确认无需付费即可使用全部功能；TestFlight 沙盒环境不会产生真实扣款。

遇到问题时，进入「胶卷与器材 → 隐私与测试反馈」复制模板，在 TestFlight 中发送反馈。请注明机型、系统版本和复现步骤，涉及冲扫时请补充照片格式、张数及出错步骤。无需提供原图，截图请避开人脸和私人信息。

### Beta 审核备注（可直接粘贴）

No account or sign-in is required. Allow camera access on a physical iPhone. Tap the grid icon at the lower right, wait for exposure to settle, and tap the lock to freeze the measured frame. Tap again to resume. LiDAR is optional and used for distance measurement only. Exposure readings are estimates. When Also Save HD Photo is enabled in Film & Gear, supported cameras save an additional local HD still alongside the viewfinder frame. In a saved record with a viewfinder photo, use the system photo picker to import scans. Each selected image is stored as a local JPEG copy with its own alignment settings. Swipe to remove a copy or delete the record and its attachments. Neither action changes the originals. The app does not upload photos or records. Device backups may include local data. Optional one-time developer tips are located under Film & Gear > About latent > Buy Me a Coffee (tip products are not yet verified and availability is not guaranteed; no functionality requires payment).

### App Store Connect 隐私核对清单

- 相机与深度数据在设备上处理。关闭「测光并拍照」后，新测光不自动存图，已有记录保持不变。
- 系统照片选择器仅交付用户选中的冲扫图。App 保存长边最多 4096 像素的 JPEG 副本和逐张对齐设置，无需申请完整相册访问权限。
- 测光记录、取景照片、冲扫副本、对齐设置和偏好保存在本机，按设备设置可能进入系统备份。App 不上传这些数据。删除记录会删除本机关联文件，不能承诺清除既有系统备份。
- 反馈模板只含版本号和空白问题，复制到本机剪贴板后 10 分钟过期。另行核对用户主动提交的 TestFlight 反馈、截图和诊断信息的处理方式。

## 首轮构建范围

- 常规 Release 不包含相机诊断面板和本地研究用胶片模拟色表。胶片曝光预设仍可用。不要邀请外测用户验证 Debug 专属功能。
- 增加高清附件测试。打开「另存高清照片」，拍摄后查看静帧与高清照片、尺寸和时间差。若设备只保留静帧，请记录镜头和机型。
- [自愿赞助](coffee.md)使用单次消耗型内购。提交前核对商品配置与沙盒状态。若本轮未配置商品，建议在外测构建中关闭赞助入口。

## 提交前核对

- 开发者账号已开通，提交前核对正式团队、唯一 Bundle ID、签名与候选版本 1.0 (1)。当前开发测试用的标识符不作为正式决定，App Store Connect 后台配置待实际核实。
- 确认公开支持邮箱、运营者名称和反馈保留方式（联系信息与后台状态尚未核实，请按实际资料填写，勿编造占位信息），完善 privacy.html 联系段落，部署到可公开访问的 HTTPS 地址，另准备支持页面。审核联系人、电话和反馈邮箱在 App Store Connect 内填写。
- 按最终归档核对隐私申报和导出合规。当前版本未发现将相机或拍摄记录发送到开发者服务器的代码。另核对自愿反馈的实际处理方式。
- 浅色、深色、着色图标已在 AppIcon 资源中。核对胶片包装、品牌图像及商店截图的使用授权。
- 实机截图建议依次展示中央测光、逆光九区锁定、25 区高光警示、胶片标定、长曝光倒计时。使用自有场景并清除私人记录。
- 首轮测试分两步：先通过内部测试完成真机冒烟验证，再邀请 5 至 10 位外部测试者（覆盖带和不带 LiDAR 的设备）。外部测试需先提交 Beta 审核，获准后再发邀请。
