<div align="center">

<img src="docs/assets/icon.png" width="112" height="112" alt="CardAtlas 应用图标" />

# CardAtlas · 卡面图鉴

**探索 13,194 张 Apple Wallet 卡面设计，并在 iOS 上原生为钱包卡片一键换肤。**

[![Release](https://img.shields.io/github/v/release/zxfccmm4/CardAtlas?style=flat-square&color=175E83&label=release)](https://github.com/zxfccmm4/CardAtlas/releases)
[![iOS 18.0+](https://img.shields.io/badge/iOS-18.0%2B-175E83?style=flat-square&logo=apple&logoColor=white)](https://github.com/zxfccmm4/CardAtlas/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Catalog](https://img.shields.io/badge/收录-13%2C194_张卡面-2C6E49?style=flat-square)](#图鉴数据概览)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0--or--later-4A5568?style=flat-square)](LICENSE)

[English](README.md) · **简体中文**

[核心特性](#核心特性) · [应用截图](#应用截图) · [下载安装](#下载与安装) · [本地构建](#本地构建) · [自动发布](#自动发布) · [致谢](#致谢与参考)

</div>

---

CardAtlas 是一款原生 **SwiftUI** 应用，采用 **Swift 6 严格并发**且零第三方 Swift 包依赖。它将来自 [cardart.cc](https://cardart.cc/explore) 与 [Cardentify](https://cards.no2.ac/) 的 **13,194** 张 Apple Wallet 卡面，与内置 **WQ Files**（`worse_query` + `hotd0g` 回退）换肤引擎结合在一起——你可以直接将图鉴卡面或相册图片写入本机钱包卡片，并随时从自动备份一键还原。

## 核心特性

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>Apple 钱包一键换肤</strong><br/>
      读取 <code>/private/var/mobile/Library/Passes/Cards</code> 中的已安装卡片，支持图鉴直写或相册选图（全屏 <code>1536×969</code> 裁切），写入前自动备份原始卡面，支持随时还原。
    </td>
    <td width="50%" valign="top">
      <strong>叠放与平铺双视图</strong><br/>
      「我的钱包」采用类似原生 Apple 钱包的叠放卡片布局，具备空间弹射动效、下拉收起与两段式机械震感，也可随时切换为平铺列表视图。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>光学卡面舞台</strong><br/>
      支持<em>展示</em>、<em>钱包</em>、<em>原尺寸</em>三种视图，陀螺仪与拖动驱动光泽、幻彩、金属效果，支持无标/带标切换、本地相似推荐与作者主页。
    </td>
    <td width="50%" valign="top">
      <strong>流畅导航与柔和模糊</strong><br/>
      探索、图鉴、钱包三页恢复 iOS 26 风格的顶部柔和渐进模糊；图鉴分类筛选栏随页面自然滚动，全局统一 iOS 18 原生 Zoom 缩放转场。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>多维搜索与收藏管理</strong><br/>
      150 ms 防抖搜索，支持中英日韩、变音折叠、<code>@作者</code>、发卡机构、地区与主题；基于 SwiftData 持久化收藏、2×2 封面卡册与 200 条历史记录。
    </td>
    <td width="50%" valign="top">
      <strong>高性能与无障碍</strong><br/>
      96 MB 内存 + 512 MB LRU 磁盘缓存、ImageIO 降采样、并发闸门（6）与域名回退；支持五语本地化、VoiceOver 自定义操作、Dynamic Type（AX5）及减弱动态效果。
    </td>
  </tr>
</table>

## 应用截图

<table align="center">
  <tr>
    <td align="center"><img src="docs/screenshots/02-discover.png" width="180" alt="探索" /><br/><sub><b>探索</b></sub></td>
    <td align="center"><img src="docs/screenshots/03-explore.png" width="180" alt="图鉴" /><br/><sub><b>图鉴</b></sub></td>
    <td align="center"><img src="docs/screenshots/11-detail-wallet.png" width="180" alt="钱包预览" /><br/><sub><b>钱包预览</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/12-detail-holo.png" width="180" alt="幻彩光效" /><br/><sub><b>幻彩光效</b></sub></td>
    <td align="center"><img src="docs/screenshots/28-dark-discover.png" width="180" alt="深色探索" /><br/><sub><b>深色模式 · 探索</b></sub></td>
    <td align="center"><img src="docs/screenshots/32-dark-wallet.png" width="180" alt="深色钱包" /><br/><sub><b>深色模式 · 钱包</b></sub></td>
  </tr>
</table>

## 图鉴数据概览

内置离线目录（`CardAtlas/Resources/catalog.json`，2.7 MB，快照日期 `2026-12-19`）：

| 维度 | 数量 | 明细 |
| :--- | ---: | :--- |
| **卡面总数** | **13,194** | [cardart.cc](https://cardart.cc/explore) **12,260** · [Cardentify](https://cards.no2.ac/) **934** |
| **卡种分类** | **6** | 付款卡 `9,974` · 交通卡 `2,294` · 艺术卡面 `334` · 车钥匙 `278` · 电子货币 `277` · 证件 `37` |
| **索引维度** | — | `206` 个地区 · `21` 个卡组织 · `12` 个主题 · `774` 家发卡机构 |
| **特色标签** | — | `2,455` 张无标版 · `2,409` 张可编辑图层 · `18` 张精选 |
| **界面语言** | **5** | English · 简体中文 · 繁體中文 · 日本語 · 한국어 |

## 下载与安装

每次推送版本标签（`v*`）后，**[GitHub Releases](https://github.com/zxfccmm4/CardAtlas/releases)** 会自动构建并发布以下 **arm64** 安装包：

| 安装包 | 签名方式 | 适用场景 |
| :--- | :--- | :--- |
| **`CardAtlas-unsigned.ipa`** | 原始未签名（不含 `_CodeSignature`） | 使用个人证书或第三方签名工具自签 |
| **`CardAtlas.ipa`** | Ad-hoc + App Group（`group.com.cardatlas.app`） | SideStore / AltStore（`worse_query` + `hotd0g` 回退） |
| **`CardAtlas-hotd0g-only.ipa`** | Ad-hoc（无 App Group） | 仅使用 `hotd0g` 回退通道 |
| **`CardAtlas-trollstore.tipa`** | Ad-hoc（no-sandbox 权限） | TrollStore 免沙盒直接读写 |
| `SHA256SUMS.txt` · `BUILD-INFO.txt` | — | 校验值与构建元数据 |

> [!NOTE]
> 在 **iOS 26+** 上，`worse_query` 需要签名工具保留 App Group 权限；在 **iOS 15–18** 与 **iOS 27.3 beta 2+** 上，CardAtlas 会自动回退到 `hotd0g`。

> [!IMPORTANT]
> **自签 `CardAtlas-unsigned.ipa` 时**，需保持 `Info.plist` 的 **`CFBundleIdentifier` 与描述文件的 `application-identifier`（去掉 Team ID 前缀）一致**；否则 `hotd0g` 连接 `siriactionsd` 会报错 `NSCocoaErrorDomain (4097)` 并无法读取钱包卡片。（修改 Bundle ID 会被视为新 App 安装，如有旧备份请先导出。）

> [!TIP]
> 每次修改钱包卡面前均会自动生成原始备份，可随时在「**钱包**」标签页中查看或一键还原。

## 本地构建

环境要求：**macOS**、**Xcode 26+**（或 27.2）、**Swift 6** 及 **[XcodeGen](https://github.com/yonaskolb/XcodeGen)**。

```bash
# 从 project.yml 生成 CardAtlas.xcodeproj
xcodegen generate --spec project.yml

# 在模拟器上运行单元测试与 UI 冒烟测试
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

## 自动发布

[`.github/workflows/release.yml`](.github/workflows/release.yml) 会在 `macos-latest` 上运行 `./Scripts/build_ipa.sh`，并在推送 `v*` 标签后自动发布包含 **`CardAtlas-unsigned.ipa`** 及其他侧载变体的 GitHub Release：

```bash
git tag -a v1.1.0 -m "CardAtlas v1.1.0"
git push origin v1.1.0
```

也可以在仓库 **Actions → Release Unsigned IPA** 页面通过 `workflow_dispatch` 手动触发构建或试运行。

<details>
<summary><b>目录结构</b></summary>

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
docs/                               设计文档、截图与 README 素材
```

</details>

<details>
<summary><b>数据管线（<code>tools/</code>）</b></summary>

```bash
node tools/crawl_catalog.mjs        # 基础分区游标抓取
node tools/crawl_enrich.mjs         # 补抓 themes / layers / origin / network
node tools/build_catalog.mjs        # 归一化校验并生成 CardAtlas/Resources/catalog.json
node tools/download_images.mjs      # 可选：下载 w640 本地镜像（已加入 .gitignore）
```

</details>

<details>
<summary><b>调试深链（<code>cardatlas://</code>）</b></summary>

启动参数传入 `-deeplink <url>` 或直接通过 URL Scheme 打开：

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

</details>

## 致谢与参考

本应用嵌入了 **WQ Files** 的 GPL-3.0-or-later 代码，并以 **GPL-3.0-or-later** 协议发布，详情见 [`LICENSE`](LICENSE) 与 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

| 项目 | 作者 | 用途 |
| :--- | :--- | :--- |
| **[AirCard for iOS](https://github.com/missuo/aircard-ios)** | missuo | 钱包卡片检测、卡面写入、缓存清理与备份还原参考 |
| **[hotd0g](https://github.com/lostfnm/hotd0g)** | Simon Münch (lostfnm) | iOS 15.0 – 27.3（RC）沙盒逃逸 |
| **[worse_query](https://github.com/forcequitOS/worse_query)** | Taj C (forcequit) | App Group token 技术 |
| **[WQ Files](https://github.com/kolbicz/WQFiles)** | kolbicz | 嵌入式沙盒访问层（`Vendor/WQAccess/`） |
| **[SimLink](https://github.com/missuo/SimLink)** | missuo | iOS 集成、工程结构与构建管线参考 |
| **[cardart.cc](https://cardart.cc/explore)** · **[Cardentify](https://cards.no2.ac/)** | 社区 | 卡面元数据与图片来源 |

---

<div align="center">

基于 **[GPL-3.0-or-later](LICENSE)** 协议开源 · © 2026 CardAtlas

<sub>所有卡面图片与商标版权均归各发卡机构、原作者及原始来源站点所有。<br/>Apple、iPhone、iOS、Apple Pay 及 Apple Wallet 为 Apple Inc. 的商标，本项目与 Apple 无关联或背书关系。</sub>

</div>
