# 留帧 PurePick (iOS Native Photo Culling App)

> **核心理念**：拒绝笼统归类与黑盒批量盲删，每一帧照片的去留皆由你亲手裁决。

## 核心独创特性
1. **同刻双图同步缩放守擂（Sync-Zoom Arena PK）**：自动识别连拍簇，双指放大任一画面另一画面同步锁定同一相对坐标，支持「选上守擂」「选下夺擂」「两张都留」「两张都弃」「末帧独审」与多步原子撤销。
2. **24h 犹豫冰盒（Hesitation Icebox）**：下滑纠结照片直接冰封 24 小时，情绪冷却后再复审，不打断心流。
3. **端侧焦点与体积 X-Ray HUD**：纯本地 Sobel 边缘梯度清晰度参考分 + 精确文件体积与编码角标，100% 离线运行，零网络上传。
4. **30 帧微冲刺 + 暂存保险箱二次核验**：所有淘汰照片先暂存保险箱，随时大图复核或一键救回；确认后调用 iOS 官方 `PHAssetChangeRequest.deleteAssets` 单次弹窗移入系统“最近删除”（享 30 天兜底）。

## 本地校验与云端免签构建
- 运行静态工程完整性检查：
  ```powershell
  python scripts/verify_ios_project.py
  ```
- 推送至 GitHub 仓库后，`.github/workflows/build-unsigned-ipa.yml` 自动在云端 `macos-latest` 编译输出 `PurePick-Unsigned.ipa`，下载后即可使用 **Sideloadly** 或 **SideStore / AltStore** 免费签名安装至 iPhone。
