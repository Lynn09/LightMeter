# latent 1.0 (2) · SpektraFilm 本地 Beta 准备与测试说明

> 仅适用于独立 `Beta` 构建配置（编译条件 `SPEKTRAFILM_BETA`，资源子目录 `BetaLUT/`）。正式 `Release` 构建不包含 SpektraFilm 代码、UI、署名页或色表资源。**在确认外测分发许可前，不得将未获准的 SpektraFilm `.bin` LUT 提交入库或上传至外部 TestFlight / App Store（prod）。**

[首轮 1.0 (1) 测试说明（简体中文）](TestFlight.md) · [English 1.0 (1) listing](TestFlight-en.md) · [SpektraFilm 许可核查](../roadmap/spektrafilm/README.md) · [B6 本地烘焙记录](../roadmap/spektrafilm/B6.md)

## 构建与隔离机制

- **独立配置**：`LightMeter.xcodeproj` 与 `project.yml` 提供独立 `Beta` 配置（基于 Release 优化与 dSYM，仅在 `Beta` 定义 `SPEKTRAFILM_BETA`，`SPEKTRAFILM_BETA_LUT_DIR` 默认为空）。
- **独立资源路径**：
  - `Beta`（`SPEKTRAFILM_BETA`）：仅从应用包内 `Bundle.main` 的 `BetaLUT/<stock>.bin` 读取；由 Build Phase `Copy Beta Film LUTs` 在 `CONFIGURATION == "Beta"` 且显式传入 `SPEKTRAFILM_BETA_LUT_DIR` 时校验 33³ RGBA float32（574,992 字节）后拷入包内。默认仅纳入 6 款正式候选胶片（Portra 400、Portra 160、Gold 200、Ultramax 400、Velvia 100、Provia 100F），排除乳剂版本未核实的近似 `kodak_ektachrome_100`（除非显式设置 `SPEKTRAFILM_BETA_INCLUDE_APPROXIMATE=1`）。
  - `Debug`（`DEBUG`）：保留原有行为，继续从沙盒 `Documents/LocalLUT/<stock>.bin` 读取（通过 `scripts/install-local-luts.sh` 侧载）。
  - `Release`：不定义 `SPEKTRAFILM_BETA`，`FilmRenderer` 恒返回 `nil`/`false`，Build Phase 自动清除 `BetaLUT/` 并退出；即使命令行传入 `SPEKTRAFILM_BETA_LUT_DIR` 也不会打入任何 LUT。
- **许可与署名入口**：`Beta` 构建在「胶卷与器材 → 关于 latent → 胶片模拟与许可」提供 SpektraFilm（Andrea Volpato，提交 `3bb2c2d`，CC BY-SA 4.0）署名、范围与近似声明；该入口仅在 `SPEKTRAFILM_BETA` 下编译，不进入正式 `Release`。
- **仓库零未获准资产**：仓库不存放 `.bin` 色表，亦不把自制测试数据打包为正式资源。

## 许可核查前置条件（发外测/上线前必检）

- `doc/roadmap/spektrafilm/manifest.json` 当前仍为 `"distributionApproved": false`。
- 上游 Python 引擎为 GPLv3（iOS 目标未复制、翻译或链接）；配置 JSON 与派生 3D LUT 按 `SPEKTRAFILM_LICENSE.txt` 指定 CC BY-SA 4.0，同时上游 README 含自定义/禁止转售措辞。
- 向外部 TestFlight 分发含派生 LUT 的构建前，需确认：① 外测再分发书面授权或 CC BY-SA 4.0 合规交付方案；② 是否纳入乳剂版本未核实的 `kodak_ektachrome_100`（近似）；③ 是否在外测构建中隐藏 `CoffeeSupportView`（`lightmeter.tip.coffee`）以规避商业/内购边界争议；④ 真实反馈邮箱与 Beta App Review 联系信息。**取得完整授权前禁止上 prod。**

---

## 简体中文 · TestFlight 测试说明（适用于已获授权并打包 `BetaLUT` 的 `1.0 (2)`）

### Beta 描述（可直接粘贴）

latent 帮助胶片摄影师在拍摄前选择曝光参数、预览画幅构图与实验性胶片模拟效果，并将本机保存的取景照片与真实冲扫底片对齐比较。本轮外测候选版本为 `1.0 (2)`，新增 6 款实验性本机 3D LUT 胶片模拟预览与出图（Portra 400、Portra 160、Gold 200、Ultramax 400、Velvia 100、Provia 100F；Velvia 50 与 Ektachrome 100 本轮暂不内置色表，保留原色预览），支持可选的胶片颗粒、高光光晕与按胶片保存的个人冲扫校正。胶片模拟仅作视觉参考，不影响测光读数。无需登录，首次启动请允许相机权限；激光测距为可选项，需要支持 LiDAR 的设备。

### 验收步骤（可直接粘贴）

1. **原色与模拟切换 & 曝光隔离**：选择 Portra 400 或 Velvia 100，在均匀光线下对准固定灰卡或主体测光。点击取景器右上角「模拟 / 原色」按钮切换预览，确认画面色调变化但原始测光 EV100、建议光圈与快门保持不变。
2. **六款色表与两款原色回退**：依次切换 8 款胶片预设。确认 Portra 400 / 160、Gold 200、Ultramax 400、Velvia 100、Provia 100F 右上角显示「模拟」；Velvia 50 与 Ektachrome 不显示模拟按钮并保持原色预览（设置页分别提示暂用原色预览 / 未加载本地色表）。
3. **预览、定格与保存一致性**：开启模拟后滑动分区尺调节 ±1 EV 补偿，测试单点测光拍照、多点测光拍照与分区锁定保存。确认实时预览、定格画面与「测光记录」中已保存照片的色调、亮度和裁切一致，且照片不含取景框、斑马纹或文字叠加；切回原色后确认历史模拟照片不被改写。
4. **高清照片与冲扫对比**：在「胶卷与器材」开启「另存高清照片」，模拟开启时拍摄并在「测光记录」详情核对「胶片模拟」标签及静帧与高清照片色调一致。导入真实冲扫进入「冲扫与对比」，核对「左 · 胶片模拟  右 · 真实冲扫」与手动对齐保存。
5. **颗粒、高光光晕与画幅联动**：在「胶卷与器材」中分别开关「胶片颗粒」与「高光光晕」，在 135 / 6×6 / 4×5 画幅间切换，确认空间尺度随画幅变化、关闭后恢复干净画面且预览与出图一致。
6. **个人冲扫校正独立性**：在「胶卷与器材 → 个人冲扫校正」调节当前胶片冷暖、色调与饱和度，确认仅影响当前胶片、不改变测光 EV、重启后保留、点「重置此胶片的冲扫校正」恢复归零，且不影响历史照片。
7. **署名页、性能与双语检查**：进入「胶卷与器材 → 关于 latent → 胶片模拟与许可」核对 Spektrafilm 署名与许可信息。连续开启模拟 + 颗粒 + 光晕取景 3–5 分钟记录流畅度与发热；在 iPhone 设置切换简体中文与英文，核对新增控件无错译或大字号截断。

---

## English · TestFlight Listing & Acceptance Steps (for authorized `1.0 (2)` with `BetaLUT`)

### Beta App Description (Copy-Pasteable)

latent helps film photographers choose exposures, preview framing with experimental film color simulation, and compare saved viewfinder photos with real film scans. Candidate build `1.0 (2)` adds experimental on-device 3D LUT film simulation for six stocks (Portra 400, Portra 160, Gold 200, Ultramax 400, Velvia 100, and Provia 100F; Velvia 50 and Ektachrome 100 are not bundled in this build and stay in original color), plus optional film grain, halation, and per-film scan color corrections. Film simulation is a visual reference only and does not affect exposure metering. No account is required. Allow camera access on an iPhone; LiDAR distance measurement is optional.

### What to Test / Acceptance Steps (Copy-Pasteable)

1. **Simulation toggle & metering isolation**: Select Portra 400 or Velvia 100 and meter an evenly lit gray card or static subject. Tap the top-right Film / Original button and confirm the preview look changes while measured EV100, aperture, and shutter speed stay identical.
2. **Stock coverage & fallback**: Cycle through all 8 presets. Confirm Portra 400, Portra 160, Gold 200, Ultramax 400, Velvia 100, and Provia 100F show “Film”; confirm Velvia 50 and Ektachrome hide the toggle and stay in original color.
3. **Preview, freeze & saved-photo consistency**: With simulation on, adjust ±1 EV on the zone scale and test spot, multi-spot, and locked-zone captures. Confirm live preview, frozen frame, and saved photos in Readings match in tone, brightness, and framing with no UI overlays baked in. Switching back to Original must not modify previously saved simulated photos.
4. **HD photo & scan comparison**: Enable “Also Save HD Photo” in Film & Gear, capture with simulation on, and verify the “Film simulation” badge plus consistent rendering across the meter frame and HD photo. Import a film scan and verify “Left · Simulation  Right · Film scan” with persistent manual alignment.
5. **Grain, halation & format scaling**: Toggle “Film Grain” and “Halation” across 135, 6×6, and 4×5 formats. Confirm effect scale adapts to format, clears when toggled off, and matches between preview and saved photos.
6. **Per-film scan corrections**: Adjust Warmth, Tint, and Saturation under Film & Gear > Scan Corrections for one stock. Confirm changes stay scoped to that stock, survive relaunch, leave exposure metering and older photos unchanged, and reset via “Reset Corrections for This Film”.
7. **Attribution, performance & localization**: Open Film & Gear > About latent > Film Simulation & Licenses to verify Spektrafilm attribution and scope notice. Run live simulation + grain + halation for 3–5 minutes and note smoothness and thermals. Switch between English and Simplified Chinese in iPhone Settings and check for clipping at larger text sizes.

### Beta App Review Notes (Draft — Confirm Coffee Tip & Contact Info Before Submitting)

No account or sign-in is required. Allow camera access on a physical iPhone. In addition to spot, multi-spot, and zone metering, optional LiDAR distance measurement, and local scan comparison via the system photo picker, candidate build 1.0 (2) includes optional on-device film color simulation (3D LUT, grain, halation, and per-film color balance) rendered locally via Core Image, accessible from the top-right viewfinder toggle and Film & Gear, with attribution under Film & Gear > About latent > Film Simulation & Licenses. All camera frames, simulated photos, and imported scan copies remain on device and are never uploaded. Exposure readings and film looks are visual estimates only.
