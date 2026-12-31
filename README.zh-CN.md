# CardAtlas · 卡面图鉴

[English](README.md) | 简体中文

原生 SwiftUI iOS 应用，浏览 **13,194** 张 Apple Wallet 卡面设计，并通过内置 **WQ Files**（`worse_query` + `hotd0g` 回退）直接将图鉴卡面或相册图片写入本机钱包卡片。

采用 **Swift 6 严格并发**，零第三方 Swift 包依赖，最低支持 **iOS 18.0**，基于 **GPL-3.0-or-later** 协议开源。

---

## 核心特性

- **13,194 张卡面与双数据源** — 收录 [cardart.cc](https://cardart.cc/explore) **12,260** 张与 [Cardentify](https://cards.no2.ac/) **934** 张（`2026-12-19` 快照），覆盖付款卡 `payment`（9,974）、交通卡 `transit`（2,294）、艺术卡面 `art`（334）、车钥匙 `car-key`（278）、电子货币 `emoney`（277）与证件 `id`（37）；涵盖 206 个地区、21 个卡组织、12 个主题、774 家发卡机构（含 2,455 张无标版、2,409 张可编辑图层、18 张精选）。
- **Apple 钱包一键换肤** — 通过内置 WQ Files（优先 App Group `worse_query`，iOS 15–18 与 iOS 27.3 beta 2+ 自动回退 `hotd0g`）读取 `/private/var/mobile/Library/Passes/Cards`，支持直接写入图鉴卡面或从相册选图（全屏 1536×969 裁切），自动备份原始卡面并可一键还原。
- **叠放与平铺双视图** — 「我的钱包」默认采用类似原生 Apple 钱包的叠放卡片布局，支持空间弹射动画、下拉收起与两段式机械震感，也可随时切换为平铺列表视图。
- **光学详情与沉浸浏览** — 支持展示 / 钱包 / 原尺寸三视图，陀螺仪与拖动驱动光泽 / 幻彩 / 金属效果，带标与无标切换、相似推荐、作者主页以及 iOS 18 原生 Zoom 缩放转场。
- **柔和渐进模糊与流畅导航** — 探索、图鉴、钱包三页恢复 iOS 26 风格的顶部柔和渐进模糊效果；图鉴顶部分类栏随页面自然滚动。
- **收藏、卡册与历史** — 基于 SwiftData 持久化，支持 2×2 封面卡册、新建/重命名/删除/批量编辑，以及最多 200 条浏览历史。
- **五语适配与无障碍** — 支持英文、简体中文、繁体中文、日文与韩文；支持 VoiceOver 自定义操作、Dynamic Type（最高 AX5）及减弱动态效果。
- **高性能图片管线** — 96 MB 内存缓存 + 512 MB LRU 磁盘缓存、并发闸门（6）、ImageIO 降采样（`w480`/`w640`/`w1024`/`w1536`）、预取/取消及域名回退。

## 应用截图

| 探索 | 图鉴 | 钱包预览 | 幻彩光效 | 深色探索 | 深色钱包 |
| :---: | :---: | :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/02-discover.png" width="140"> | <img src="docs/screenshots/03-explore.png" width="140"> | <img src="docs/screenshots/11-detail-wallet.png" width="140"> | <img src="docs/screenshots/12-detail-holo.png" width="140"> | <img src="docs/screenshots/28-dark-discover.png" width="140"> | <img src="docs/screenshots/32-dark-wallet.png" width="140"> |

## 安装与自动发布

每次推送版本标签（`v*`）后，[GitHub Releases](https://github.com/zxfccmm4/CardAtlas/releases) 会自动构建并发布以下 **arm64** 安装包：

| 产物 | 签名方式 | 用途 |
| --- | --- | --- |
| `CardAtlas-unsigned.ipa` | 原始未签名（不含 `_CodeSignature`） | 使用个人证书或第三方签名工具自签 |
| `CardAtlas.ipa` | Ad-hoc + App Group（`group.com.cardatlas.app`） | SideStore / AltStore（`worse_query` + `hotd0g` 回退） |
| `CardAtlas-hotd0g-only.ipa` | Ad-hoc（无 App Group） | 仅使用 `hotd0g` 回退通道 |
| `CardAtlas-trollstore.tipa` | Ad-hoc（no-sandbox 权限） | TrollStore 免沙盒直接读写 |
| `SHA256SUMS.txt` · `BUILD-INFO.txt` | — | 校验值与构建元数据 |

> **兼容性提示**：iOS 26+ 使用 `worse_query` 需签名工具保留 App Group 权限；iOS 15–18 与 iOS 27.3 beta 2+ 将自动回退到 `hotd0g`。修改钱包卡面前请确保已生成原始备份。

## 本地构建

环境要求：macOS + Xcode 26+（或 27.2）、Swift 6 及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
# 从 project.yml 生成 Xcode 工程
xcodegen generate --spec project.yml

# 在模拟器上运行单元与 UI 冒烟测试
xcodebuild test \
  -project CardAtlas.xcodeproj \
  -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build

# 打包未签名与各类侧载 IPA 到 dist/
./Scripts/build_ipa.sh

# 可选：手动覆盖版本号与构建号
CARDATLAS_MARKETING_VERSION=1.1.0 CARDATLAS_BUILD_NUMBER=2 ./Scripts/build_ipa.sh
```

## GitHub Actions 自动发布

[`.github/workflows/release.yml`](.github/workflows/release.yml) 会在 `macos-latest` 上自动构建 Release `arm64` 包并发布包含未签名 IPA 的 GitHub Release。发布新版本只需推送 `v` 开头的标签：

```bash
git tag v1.1.0
git push origin v1.1.0
```

也可以在仓库 **Actions** 页面通过 `workflow_dispatch` 手动触发构建或试运行。

## 目录结构

```text
project.yml                         XcodeGen 工程定义（.xcodeproj 为生成产物）
Scripts/build_ipa.sh                构建未签名及各变体 arm64 IPA 到 dist/
.github/workflows/release.yml       自动打包未签名 IPA 并发布 GitHub Release
Vendor/WQAccess/                    未修改的 WQ Files 0.9.75 子集（GPL-3.0-or-later）
CardAtlas/
  App/                              CardAtlasApp · AppModel · AppRouter（路由与深链）
  Models/                           Card · Catalog · CardQuery
  Data/                             CatalogStore · SearchIndex · Persistence（SwiftData）· UserDataStore
  Services/                         图片管线、CardActions 及 Services/Wallet/ 换肤引擎
  DesignSystem/                     Theme、柔和模糊修饰符、CardAspect、Motion、RemoteCardImage
  Features/                         Root · Home · Discover · Explore · Search · CardDetail · Wallet
                                    Wander · Favorites · Author · Onboarding · Settings
  Resources/                        catalog.json（2.7 MB）· Localizable.xcstrings（5 语言）· Assets
CardAtlasTests/                     单元测试（目录、搜索、筛选、缓存、动效、钱包引擎）
CardAtlasUITests/                   UI 冒烟测试
tools/                              Node.js / Python 数据抓取与目录构建脚本
docs/                               设计方案、调研记录、提案与截图
```

## 数据管线（`tools/`）

```bash
node tools/crawl_catalog.mjs        # 基础分区游标抓取
node tools/crawl_enrich.mjs         # 补抓 themes / layers / origin / network
node tools/build_catalog.mjs        # 归一化校验并生成 CardAtlas/Resources/catalog.json
node tools/download_images.mjs      # 可选：下载 w640 本地镜像（已加入 .gitignore）
```

## 调试深链

使用启动参数 `-deeplink <url>` 或直接打开 `cardatlas://`：

```text
cardatlas://explore
cardatlas://find?type=transit&theme=anime-cartoon
cardatlas://search?q=amex
cardatlas://discover?scroll=themes
cardatlas://wallet
cardatlas://wallet?page=access
cardatlas://favorites?segment=albums
cardatlas://card/<id>?mode=wallet&effect=holo&clean=1&sheet=original
```

## 致谢与参考

本应用嵌入了 **WQ Files** 的 GPL-3.0-or-later 代码，并以 **GPL-3.0-or-later** 协议发布，详情见 [`LICENSE`](LICENSE) 与 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

- **[AirCard for iOS](https://github.com/missuo/aircard-ios)**（missuo）— 钱包卡片检测、卡面写入、缓存清理与备份还原参考。
- **[hotd0g](https://github.com/lostfnm/hotd0g)**（Simon Münch / lostfnm）— iOS 15.0 至 27.3（RC）沙盒逃逸。
- **[worse_query](https://github.com/forcequitOS/worse_query)**（Taj C / forcequit）— App Group token 技术。
- **[WQ Files](https://github.com/kolbicz/WQFiles)**（kolbicz）— 嵌入式沙盒访问层（`Vendor/WQAccess/`）。
- **[SimLink](https://github.com/missuo/SimLink)**（missuo）— iOS 集成、工程结构与构建管线参考。
- 数据与卡面来源：[cardart.cc](https://cardart.cc/explore) 与 [Cardentify](https://cards.no2.ac/)。

## 许可与声明

CardAtlas 采用 **GNU General Public License v3.0 or later** 许可协议（[`LICENSE`](LICENSE)）。

所有卡面图片与商标版权均归各发卡机构、原作者及原始来源站点所有。Apple、iPhone、iOS、Apple Pay 及 Apple Wallet 为 Apple Inc. 的商标，本项目与 Apple 无关联或背书关系。
