# ios-architecture.md

## 摘要
建议做一款纯原生 SwiftUI App（零第三方运行时依赖，XcodeGen 生成工程，最低 iOS 18.0，Swift 6 严格并发），元数据用内置紧凑 catalog.json（约 2–3 MB，后台解码 + 内存索引）承载全部 12,260 条，收藏/卡册/历史用 SwiftData。图片不内置（全量 w640 要 266 MB、w480 要 169 MB），改为全远程按场景取 w480/w640/w1024/w1536 + 96 MB NSCache + 512 MB 磁盘 LRU，并可选提供应用内 266 MB 离线包，App 体积控制在 15 MB 内。网格先用 LazyVGrid + 预取窗口，以 Instruments 指标为门槛决定是否替换为 UICollectionView；搜索/筛选在 12,260 条内存数据上做预折叠字符串匹配，计算预算 15 ms 内。当前唯一阻塞项是 Phase 0 数据收尾：抓取在 429 退避后已缓存 327 页 / 9,710 条，catalog.json 尚未生成，需先跑完 12,260 条并产出校验通过的紧凑目录，再按 Phase 1–4（约 6.5–10.5 人日）推进。

## 方案
# CardAtlas（卡面图鉴）原生 iOS App 整体设计方案与实施计划

> 范围：个人自用、不发布 App Store。展示 cardart.cc/explore 全部 **12,260** 张卡面，支持浏览、搜索、筛选、排序、详情、收藏、卡册、浏览历史与图片缓存。本轮只交付方案与计划，不写代码。
> 环境事实：Xcode 27.2（27B48）、Swift 6.4.2、iOS 27.2 SDK、XcodeGen 2.49.1、iPhone 17（iOS 27.2）已启动、M3 Max / 64 GB；现有仓库 `/Users/steve/Developer/CardAtlas/` 下已有 `tools/`、`data/`、`docs/`。

## 0. 关键结论

| 决策点 | 结论 | 主要依据 |
| --- | --- | --- |
| 技术栈 | SwiftUI + Observation(`@Observable`) + NavigationStack + SwiftData；**零第三方运行时依赖**；XcodeGen 仅作构建期工程生成 | 功能边界清晰；XcodeGen 2.49.1 已安装；避免 SPM 依赖与版本维护 |
| 最低系统 | **iOS 18.0**；Xcode 27.2 / Swift 6 语言模式 / 严格并发完整检查 | 覆盖 Observation、SwiftData、ScrollPosition 等；模拟器为 iOS 27.2；新 API 用 `#available` 隔离 |
| 目录数据 | 内置紧凑 `catalog.json`（约 **2–3 MB**）+ 后台解码 + 内存索引；不入 SQLite / SwiftData | 原始合并数据约 9.2 MB，紧凑后 2 MB 级；12,260 条内存过滤为毫秒级；SQLite 收益为负 |
| 用户数据 | SwiftData：收藏、卡册（含条目与排序）、浏览历史 | 原生 `@Model`/`@Query`、关系级联删除、零依赖；数据量小 |
| 图片 | **全远程按需取图**（w480/w640/w1024/w1536）+ 内存 96 MB NSCache + 磁盘 512 MB LRU；另提供应用内可选**离线包**（全量 w640 ≈ 266 MB） | 全量内置 w640 要 266 MB、w480 要 169 MB，不划算；远程 + 缓存 App 体积 ≤ 15 MB，离线包等价满足离线需求 |
| 网格 | 先 `LazyVGrid` + 预取窗口；Instruments 不达标再在组件内替换 `UICollectionView` | 12,260 项惰性创建仅约 12–16 个可见 cell；给出明确替换门槛 |
| 数据补齐 | 用**列表分区抓取**（origin/theme/clean/layers/featured，约 1,250 页）替代 12,260 次详情页抓取；description/tags 留按需在线补全 | 列表项已含标题、机构、作者、类型、地区、图片、计数；详情字段对 v1 非必需 |
| 排序 | 最新 / 下载量 / 点赞数 / 标题；不做站点日/周/月榜 | 时间窗口榜单需要点赞时间序列，目录数据没有 |
| 实施顺序 | Phase 0 数据收尾（当前阻塞项）→ 1 骨架与数据层 → 2 网格与图片管线 → 3 搜索/详情/收藏 → 4 打磨验收 | 抓取已被 429 中断过，先拿到完整 12,260 条再进入 App 开发 |

**非目标（v1 不做）**：App Store 上架、账号登录/上传/评论/举报、钱包光泽/幻彩/金属特效、开卡包/随机漫游（可放 Phase 5）、iCloud 同步、拼音搜索、按 tag 搜索。

---

## 1. 产品形态与界面设计

### 1.1 信息架构

底部 4 个 Tab，每个 Tab 独立 `NavigationStack`：

| Tab | 内容 | 说明 |
| --- | --- | --- |
| 图鉴 | 全部卡面网格、类型/来源/主题快捷筛选、排序、筛选 Sheet | 默认首页，对齐站点 explore 页信息密度 |
| 搜索 | 搜索框、实时结果网格、无结果空状态 | 覆盖标题、英文标题、发卡机构、作者、类型、地区、主题 |
| 收藏 | 分段：收藏 / 卡册 / 历史 | 卡册支持新建、重命名、删除、排序、移除条目 |
| 设置 | 外观、网格列数、图片缓存大小与清理、离线包、关于与版权声明 | 显示目录版本、生成时间、12,260 张 |

路由用类型安全的 `Route` 枚举，每个 Tab 持有独立 path，支持状态恢复：

```swift
enum Route: Hashable, Codable, Sendable {
    case card(id: String)
    case issuer(slug: String)
    case author(id: String)
    case album(id: UUID)
    case settingsCache
}
```

`CardDetailView` 只接收 `cardID`，从 `CatalogStore.byID` O(1) 查找，避免在 NavigationPath 中携带大对象。上一张/下一张在当前来源列表（图鉴/搜索/收藏/卡册）内定位。

### 1.2 关键页面

**图鉴页（Explore）**：顶栏大标题「全部卡面」+ 计数「12,260 张卡面」；第一行横向 chips：全部 1.2万 / 借记卡或信用卡 9040 / 交通卡 2294 / 电子货币 277 / 驾照和身份证 37 / 艺术 334 / 车钥匙 278；第二行：来源分段（全部 / 官方卡面 / 原创设计）+ 8 个主题 chips（动漫 2785、艺术文化 2283、萌系 2002、城市旅行 1742、品牌 1715、自然 1659、运动 274、奢华 247）；右侧排序菜单与「筛选」按钮（打开 Sheet：地区 206、卡组织 20、发卡机构、作者、无标 clean 2455、可编辑图层 layers 2409、精选 18、仅收藏）。下方 2 列网格（iPad 3–4 列），卡片固定比例 **1536:969（1.585:1）**、圆角 12；cell 为卡图 + 单行标题 + 作者 handle 与小号点赞/下载数。参考 `/Users/steve/.playwright-mcp/cardart-explore-desktop.png` 的层级与留白，但不照搬站点导航、广告与上传入口。

**卡片单元（CardTileView）**：固定比例容器内叠放 `dominantColor` 占位、加载指示、w640 卡图；长按提供快捷菜单（收藏、加入卡册、分享）。避免阴影、模糊、`drawingGroup()` 等重绘制效果。

**详情页（CardDetail）**：顶部大图区（中性浅灰/深色底 + `dominantColor` 柔和背景），默认加载 **w1024**（1024×646），支持双击/捏合缩放，缩放超过 1.5× 或切换「原尺寸」时再加载 **w1536**；下方标题、英文标题、作者、点赞/下载/评论计数，操作栏（收藏、加入卡册、分享、保存 PNG）；元数据列表（卡种、地区、卡组织、来源、发卡机构、主题、发布时间、尺寸 1536×969）；底部上一张/下一张。站点「展示/钱包/原尺寸」中的钱包预览与光泽/幻彩/金属效果 v1 不做（需要额外素材与着色器，对「浏览图鉴」核心价值低），列为 Phase 5 可选。

**搜索页**：搜索框自动聚焦 + 防抖；结果用与图鉴相同的网格；顶部显示结果数与已生效筛选条件 chips；支持一键清空。搜索历史保存最近 10 条（`@AppStorage` 或 SwiftData）。

**收藏页**：收藏分段为卡片网格（按收藏时间倒序，支持一键取消）；卡册分段为列表（封面取前 4 张卡拼图），进入卡册后网格支持编辑排序与移除；历史分段按最近浏览倒序，最多保留 500 条（超出裁剪最旧记录）。

**设置页**：外观（跟随系统/浅色/深色）、网格列数（2/3）、图片缓存统计（文件数、占用 MB）与清理按钮、离线包（全量 w640 约 266 MB；下载进度、暂停、续传、删除、完成后离线浏览）、关于（数据来源 cardart.cc、catalog 版本与生成时间、仅限个人非商业使用声明）。

### 1.3 视觉与交互约定

- 颜色：以系统语义色为主，沿用站点浅色简洁风；卡图 `dominantColor` 用于占位与详情背景；支持深色模式。Xcode 27.2 SDK 构建默认采用 iOS 26 引入的 Liquid Glass 外观，v1 顺势采用，不额外做旧外观兼容。
- 字体：系统 SF Pro + PingFang SC；正文 15–17pt，元数据 13–15pt；标题与计数用 `.monospacedDigit()` 避免刷新跳动。
- 间距：页面边距 16，网格间距 12，卡片内边距 8；按钮命中区 ≥ 44pt。
- 无障碍：文本支持 Dynamic Type；卡图 `accessibilityLabel` 为卡面标题；筛选 chips 提供选中状态描述。
- 滚动位置：使用 iOS 18 的 `ScrollPosition` / `scrollPosition(id:)` 在返回与切换筛选时恢复；筛选或排序变化时回到顶部。

---

## 2. 技术选型与工程结构

### 2.1 技术栈与理由

| 层 | 选型 | 理由与取舍 |
| --- | --- | --- |
| UI | SwiftUI + Observation（`@Observable`） | iOS 18 起成熟；Observation 按属性追踪，避免 `ObservableObject` 整页刷新，适合 12k 网格只更新必要视图 |
| 导航 | `NavigationStack` + `Route` 枚举 + 每 Tab 独立 path | 类型安全、可编码恢复状态、支持详情页前后翻页；不使用旧 `NavigationView` |
| 用户数据 | SwiftData（`@Model` + `@Query`） | 收藏/卡册/历史关系简单、零依赖、原生观察；不用 CoreData 或手写 JSON 文件 |
| 目录数据 | 内置 `catalog.json` + 后台解码 + 内存索引 | 只读、12,260 条、版本随构建更新；见第 3 节对比 |
| 图片 | `URLSession` + `ImageIO` + `NSCache` + 自研 actor 管线 | 需要按宽度取图、两级缓存、预取/取消、失败回退与离线包；`AsyncImage` 无法控制缓存上限、降采样与取消，不采用 |
| 第三方依赖 | **无运行时依赖**；XcodeGen 2.49.1 仅生成工程 | AGENTS.md 要求不新增依赖除非确有必要；图片管线约 400–600 行可覆盖需求。Kingfisher/Nuke 成熟，但会引入 SPM 依赖且离线包/按档位变体仍需自定义 |
| 并发 | Swift 6 语言模式（`SWIFT_VERSION = 6.0`，严格并发完整） | 图片管线与索引构建天然跨线程；用 actor 与 Sendable 值类型在编译期消除数据竞争 |
| 日志 | `os.Logger(subsystem: "com.cardatlas.app")` | 可用 `simctl spawn booted log show` 检索，便于验收与排查 |

**SwiftData 使用边界**：`@Model` 类型不是 `Sendable`，只在 `@MainActor` 上读写；跨 actor 只传 `cardID: String`、`UUID` 等值类型。`ModelContainer` 在 App 启动时创建，不使用 CloudKit，预留 `VersionedSchema` 以便后续迁移。用户数据存默认 Application Support（随系统备份），图片缓存与离线包不备份。

### 2.2 部署目标与构建设置

- **最低部署版本：iOS 18.0**。理由：Observation、SwiftData、`ScrollPosition`、`@Entry` 等均可用；覆盖绝大多数在用设备；iOS 26/27 专有 API 用 `#available` 隔离。个人自用若确认只在新系统设备运行，可上调到 iOS 26.0，但收益有限，不建议。
- Xcode 27.2（27B48）、Swift 6.4.2；`SWIFT_VERSION = 6.0`、`SWIFT_STRICT_CONCURRENCY = complete`。
- `TARGETED_DEVICE_FAMILY = 1,2`（iPhone 优先，iPad 自适应列数）；iPhone 仅竖屏（或允许横屏但网格自适应），iPad 支持横竖屏。
- Bundle ID 暂定 `com.cardatlas.app`，显示名「卡面图鉴」，项目名 `CardAtlas`。
- 工程文件用 XcodeGen 的 `project.yml` 管理，`.xcodeproj` 作为生成产物不提交（`.gitignore` 排除），避免手改 pbxproj 冲突。

`project.yml` 要点（参考）：

```yaml
name: CardAtlas
options:
  bundleIdPrefix: com.cardatlas
  deploymentTarget: { iOS: "18.0" }
  xcodeVersion: "27.2"
settings:
  base:
    SWIFT_VERSION: "6.0"
    SWIFT_STRICT_CONCURRENCY: complete
targets:
  CardAtlas:
    type: application
    platform: iOS
    sources:
      - path: CardAtlas
        excludes: [Resources/catalog.json]
    resources:
      - path: CardAtlas/Resources/catalog.json
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.cardatlas.app
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_KEY_CFBundleDisplayName: 卡面图鉴
        INFOPLIST_KEY_UILaunchScreen_Generation: YES
        INFOPLIST_KEY_NSPhotoLibraryAddUsageDescription: 用于将卡面图片保存到相册
        TARGETED_DEVICE_FAMILY: "1,2"
    scheme:
      testTargets: [CardAtlasTests]
  CardAtlasTests:
    type: bundle.unit-test
    platform: iOS
    sources: [CardAtlasTests]
    dependencies:
      - target: CardAtlas
```

### 2.3 项目目录结构（文件级）

根目录沿用 `/Users/steve/Developer/CardAtlas/`，与现有 `tools/`、`data/`、`docs/` 并列：

```text
/Users/steve/Developer/CardAtlas/
├── project.yml                         # XcodeGen 工程定义
├── .gitignore                          # build/, *.xcodeproj, DerivedData, data/pages/
├── README.md                           # 抓取、构建、验收命令
├── docs/
│   ├── findings.md                     # 已有事实简报
│   └── design.md                       # 本方案落盘版本
├── tools/
│   ├── crawl_catalog.mjs               # 已有；补充 enrichment 分区参数与断点续爬
│   ├── build_catalog.mjs               # 新增：归一化、校验、产出 App catalog.json
│   └── vendor/turbo-stream/            # 已有
├── data/                               # 抓取中间产物，不进 App
│   ├── pages/<partition>/page-XXXX.json
│   ├── items-<partition>.json
│   ├── catalog.json                    # 爬虫原始合并（约 9.2 MB）
│   ├── crawl-report.json
│   └── build-report.json               # build_catalog 校验报告
├── CardAtlas/
│   ├── App/
│   │   ├── CardAtlasApp.swift          # @main、ModelContainer、环境注入
│   │   ├── AppModel.swift              # @MainActor @Observable 依赖容器
│   │   └── Route.swift                 # Route 枚举 + NavigationRouter
│   ├── Models/
│   │   ├── Card.swift                  # Card / CardType / CardOrigin
│   │   ├── Catalog.swift               # CatalogFile / Taxonomy / Issuer / Author / Catalog
│   │   ├── CardQuery.swift             # 筛选条件、排序、匹配与 facet 计数
│   │   ├── FavoriteCard.swift          # SwiftData @Model
│   │   ├── Album.swift                 # SwiftData @Model（含条目关系）
│   │   ├── AlbumItem.swift             # SwiftData @Model
│   │   └── ViewHistory.swift           # SwiftData @Model
│   ├── Data/
│   │   ├── CatalogStore.swift          # 后台解码 catalog.json，持有 Catalog + SearchIndex
│   │   ├── SearchIndex.swift           # 折叠归一化、多字段匹配、相关度
│   │   ├── Persistence.swift           # ModelContainer 构造与 Schema 版本
│   │   └── UserDataStore.swift         # 收藏/卡册/历史写入（MainActor）
│   ├── Services/
│   │   ├── ImageService.swift          # @MainActor @Observable 视图门面
│   │   ├── ImagePipeline.swift         # actor：in-flight 去重、并发闸门、预取、取消
│   │   ├── ImageDiskCache.swift        # actor：文件布局、LRU 裁剪、清理、统计
│   │   ├── MemoryImageCache.swift      # NSCache 封装（线程安全，同步命中）
│   │   ├── ImageDecoder.swift          # ImageIO 降采样（nonisolated）
│   │   ├── ImageKey.swift              # ImageKey / CardImageVariant
│   │   ├── ImageURLBuilder.swift       # 主机 + imageBase + 变体文件名（单点构造）
│   │   └── OfflinePackManager.swift    # 可选：全量 w640 离线包（下载/续传/进度/删除）
│   ├── Features/
│   │   ├── Explore/
│   │   │   ├── ExploreView.swift
│   │   │   ├── ExploreModel.swift      # @Observable：query、排序、结果缓存、预取协调
│   │   │   ├── CardGridView.swift      # LazyVGrid（替换 UICollectionView 的隔离边界）
│   │   │   ├── CardTileView.swift
│   │   │   ├── FilterSheetView.swift
│   │   │   └── SortMenu.swift
│   │   ├── Search/
│   │   │   ├── SearchView.swift
│   │   │   └── SearchModel.swift       # 防抖、取消、结果网格
│   │   ├── CardDetail/
│   │   │   ├── CardDetailView.swift
│   │   │   ├── CardDetailModel.swift
│   │   │   ├── ZoomableCardView.swift  # 捏合/双击缩放、w1536 按需加载
│   │   │   └── MetadataListView.swift
│   │   ├── Favorites/
│   │   │   ├── FavoritesView.swift
│   │   │   └── FavoriteGridModel.swift
│   │   ├── Albums/
│   │   │   ├── AlbumListView.swift
│   │   │   ├── AlbumDetailView.swift
│   │   │   └── AddToAlbumSheet.swift
│   │   ├── History/
│   │   │   └── HistoryView.swift
│   │   └── Settings/
│   │       ├── SettingsView.swift
│   │       └── CacheSettingsView.swift
│   ├── DesignSystem/
│   │   ├── Theme.swift                 # 间距/圆角/颜色 token、hex 解析
│   │   ├── CardAspect.swift            # 1536:969 比例与列宽→图片档位选择
│   │   └── Components/
│   │       ├── RemoteCardImage.swift   # 占位/加载/失败重试/取消
│   │       ├── FlowLayout.swift        # chips 换行布局
│   │       └── EmptyStateView.swift
│   ├── Support/
│   │   ├── AppLog.swift                # os.Logger(subsystem: "com.cardatlas.app")
│   │   └── Formatters.swift            # 日期、计数（2.4万）
│   └── Resources/
│       ├── catalog.json                # build_catalog 产物（约 2–3 MB）
│       └── Assets.xcassets/            # AppIcon、AccentColor
└── CardAtlasTests/
    ├── CatalogDecodingTests.swift
    ├── SearchIndexTests.swift
    ├── CardQueryTests.swift
    ├── ImageDiskCacheTests.swift
    ├── ImageURLBuilderTests.swift
    └── Fixtures/query-cases.json
```

---

## 3. 数据层

### 3.1 catalog.json 还是 SQLite

先给出基于实测的体量：列表项原始 JSON 平均 **784 B/条**（926 条样本实测），全量 12,260 条约 **9.2 MB**；页面文件平均 19.2 KB/页（24 条/页）。归一化后（短键、作者与机构字典化/整数索引、时间戳转秒、图片路径只存 `imageBase`）实测最小记录约 **130 B/条**，紧凑 `catalog.json` 约 **1.9–2.6 MB**（含 origin/themes 等 enrichment 字段）；即使保留作者 ID 字符串的短键对象写法也约 3.7–4.4 MB。gzip 后约 0.5–0.8 MB（App 包内不压缩，仅作传输参考）。

| 方案 | 体积 | 加载与查询 | 更新与复杂度 | 结论 |
| --- | --- | --- | --- | --- |
| 内置紧凑 `catalog.json` + 内存索引 | 约 2–3 MB | 后台解码约 40–100 ms；索引构建约 100–200 ms；过滤/搜索毫秒级 | 换数据只需替换文件；零依赖；测试简单 | **推荐** |
| 内置 SQLite（只读）+ FTS5 | 约 3–5 MB（含索引） | 不占内存，但每次查询过 SQL；FTS5 默认分词对中文不友好，需 trigram 或自建分词 | 需要 SQLite C API 或 GRDB 依赖；schema/迁移/测试成本高；12k 行收益为零 | 不采用 |
| SwiftData 导入目录 | 约 8–12 MB 数据库 | 首次导入慢（数秒），查询走 Core Data 栈 | 与用户数据同库，升级/迁移风险高 | 不采用；SwiftData 只存用户数据 |

**加载策略**：`CatalogStore` 在启动后立刻以 `Task.detached(priority: .userInitiated)` 解码 `catalog.json` 并构建 `byID` 字典与 `SearchIndex`，完成后回到 `@MainActor` 发布。首屏先渲染骨架/占位，数据就绪后网格一次性出现（目标 ≤ 300 ms）。目录对象全部为不可变 `Sendable` 值类型，内存占用估算：`[Card]` 约 4–6 MB + `SearchIndex` 约 3–5 MB + 字典与 taxonomy 约 1 MB，合计 **< 15 MB**。若未来支持远程更新目录，只需把新 `catalog.json` 下载到 Application Support 并校验 `schemaVersion`/`count` 后替换加载，不影响 SwiftData。

**字段缺失降级**：样本 926 条中 `issuer` 缺失 325 条（其中 78 条有 `issuerName` 自由文本）、`regionCode` 缺失 128 条、`titleEn` 仅 24 条有值。所有可选字段解码容错，未知枚举映射为 `.unknown`，UI 对空值隐藏对应行而不是崩溃。

### 3.2 元数据字段模型

App 内领域模型（`Models/Card.swift`、`Models/Catalog.swift`）：

```swift
enum CardType: String, Codable, Sendable, CaseIterable {
    case payment, transit, art, emoney, id
    case carKey = "car-key"
    case unknown
}

enum CardOrigin: String, Codable, Sendable, CaseIterable {
    case real, original, unknown   // 官方卡面 / 原创设计 / 未知
}

struct Author: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let handle: String
}

struct Issuer: Identifiable, Codable, Hashable, Sendable {
    var id: String { slug }
    let slug: String
    let zh: String?
    let en: String?
    let ja: String?
    let ko: String?
    let zht: String?
}

struct Card: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let titleEn: String?
    let issuerSlug: String?        // 引用 Catalog.issuers
    let issuerName: String?        // issuer 为空时的自由文本
    let type: CardType
    let regionCode: String?        // 引用 taxonomy.regions
    let networkSlug: String?       // 引用 taxonomy.networks，enrichment 后可得
    let origin: CardOrigin
    let themes: [String]           // theme slug 数组
    let authorID: String?          // 引用 Catalog.authors
    let dominantColorHex: String?
    let likeCount: Int
    let downloadCount: Int
    let commentCount: Int
    let featured: Bool
    let hasClean: Bool             // cleanTile 非空
    let hasLayers: Bool
    let imageVersion: String       // "v1" / "v2"；拼图片 URL 用
    let publishedAt: Date
    let createdAt: Date
}

struct Taxonomy: Codable, Sendable {
    let types: [TypeInfo]          // slug + zh/en/ja/ko/zht + icon
    let themes: [ThemeInfo]        // slug + 多语言名
    let regions: [RegionInfo]      // code + 多语言名 + continent（206 个）
    let networks: [NetworkInfo]    // slug + 多语言名（20 个）
}

struct Catalog: Sendable {
    let schemaVersion: Int
    let generatedAt: Date
    let cards: [Card]
    let byID: [String: Card]
    let issuers: [String: Issuer]
    let authors: [String: Author]
    let taxonomy: Taxonomy
}
```

磁盘上的 `catalog.json` 结构（`tools/build_catalog.mjs` 产出，短键以控制体积）：

```json
{
  "v": 1,
  "generatedAt": "2026-12-19T12:30:00Z",
  "count": 12260,
  "taxonomy": { "types": [], "themes": [], "regions": [], "networks": [] },
  "issuers": [{ "slug": "icbc", "zh": "中国工商银行", "en": "Industrial and Commercial Bank of China (ICBC)", "ja": "...", "ko": "...", "zht": "..." }],
  "authors": [{ "id": "vCklURtWySY6NNURB0RP5gCiUJvwIj4r", "name": "aquabet", "handle": "aquabet" }],
  "cards": [{
    "id": "g5lm22n1ym", "t": "百夫长黑卡", "te": null,
    "is": null, "in": null, "ty": "payment", "rg": "GLOBAL",
    "og": "real", "th": [], "nw": "amex", "a": 12,
    "dc": "#121214", "lk": 290, "dl": 23592, "cm": 4,
    "ft": 0, "cl": 0, "ly": 0, "iv": "v2", "pub": 1790234832
  }]
}
```

`CatalogFile` 用 `CodingKeys` 映射到领域模型；`CardType`/`CardOrigin` 自定义 `init(from:)` 对未知值回落 `.unknown`。

### 3.3 数据来源与补齐策略（与抓取衔接）

列表接口每张卡已提供：`id, title, titleEn, issuer, issuerName, issuerInTitle, featured, dominantColor, images{png,w1536,w1024,w640,w480}, cleanTile, author, likeCount, downloadCount, commentCount, typeSlug, regionCode, publishedAt, createdAt`。**不提供**：`origin`（非 payment 类型）、`themes`、`tags`、`network`、`clean`/`layers` 布尔、`description`、`bytes`/`width`/`height`。详情页才有这些字段，但抓 12,260 个详情页在 1 req/s 下约 3.4 小时，且多次 429 后成本更高。

推荐用**列表过滤分区**补齐，而非详情抓取：

| 分区 | 页数估算 | 得到字段 |
| --- | --- | --- |
| 7 个基础分区（已有：payment-real 4365、payment-original 4675、transit 2294、art 334、car-key 278、emoney 277、id 37） | 约 513 页（按分区取整） | 全部 12,260 条基础字段；payment 的 origin 可由分区名得知 |
| `origin=real`、`origin=original`（全类型） | 约 511 页 | 所有类型的 origin（若两分区之和 < 12,260，剩余标 unknown） |
| 8 个 `theme=<slug>` 分区 | 约 530 页（各主题计数之和 12,707，卡片可多主题） | 每张卡的 themes |
| `clean=true`（2455）、`layers=true`（2409）、`featured=true`（18） | 约 103 + 101 + 1 页 | hasClean、hasLayers、featured |
| 合计（含基础） | 约 1,760 页 | 约 30–90 分钟（受 429 影响），远低于 12,260 次详情请求 |

`tags`、`description`、`network` 不批量抓取：`network` 只有 20 种且非核心筛选，v1 可留空；`description` 与 `tags` 在 Phase 5 可做「按需在线补全」——打开详情页时请求 `/c/<id>.data?_routes=routes%2F_site.c.%24id`，成功则把补充字段写入 Caches 目录的轻量 JSON 缓存，离线或失败时直接用目录数据，不影响主流程。

**抓取现状（2026-12-19 20:09 实测）**：早期并发 4 的抓取在缓存 247 页后触发 HTTP 429 中断；当前脚本已改为并发 2、350 ms 请求间隔、429/503 读取 `Retry-After` 并退避重试（最多 8 次）、按页断点续爬。实测已缓存 **327 页 / 9,710 条**：art 334、car-key 278、emoney 277、id 37 四个分区完成；payment-original 169 页 4,056 条、payment-real 143 页 3,432 条、transit 54 页 1,296 条仍在进行，余约 2,550 条；`data/catalog.json` 与 `crawl-report.json` 尚未产出。因此 **Phase 0 是当前唯一阻塞项**，但抓取与 App 开发可部分并行（Phase 1 骨架可先用已缓存的 9,710 条或子集开发）。

**`tools/build_catalog.mjs` 职责**：读取 `items-*.json` 与各分区归属表 → 按 id 去重 → 归一化（issuer/author 字典、整数索引、短键、`imageVersion` 从图片路径提取、时间戳毫秒转秒、枚举校验）→ 产出 `CardAtlas/Resources/catalog.json` 与 `data/build-report.json` → 断言：`count == 12260`、`duplicateIds == 0`、每个分区 `fetched == total`、`type` 全部合法、`imageBase` 形如 `/img/cards/<id>/v<N>/`、缺失字段统计、体积上限（≤ 3.5 MB）；任何断言失败以非 0 退出码结束。

### 3.4 搜索、筛选与排序

**为什么 12,260 条在内存里过滤足够**：线性扫描 12,260 个预折叠字符串，平均每条约 60–100 字符，单次全量匹配在 M3 上约 1–5 ms，A 系列设备预算 10–25 ms；排序 12,260 条约 2–8 ms。没有磁盘 I/O、没有 SQL 规划开销，且能完全控制中文子串、英文前缀、变音符号与相关度。只有数据规模上到 10 万级或需要复杂全文/聚合时才值得换 SQLite FTS5；当前换 SQLite 只会增加体积、依赖与复杂度。

**搜索索引（`SearchIndex`）**：

- 构建时对每张卡预计算两个折叠串：`titleFold`（title + titleEn）与 `secondaryFold`（发卡机构多语言名与 slug、作者 name 与 handle、类型多语言名、地区多语言名与 code、主题多语言名、card id）。
- 折叠规则：`folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_Hans_CN"))`，处理大小写、变音（`Itaú` ↔ `itau`）、全角/半角。
- 查询按空白与标点切 token；**所有 token 都必须在合并串中命中**（token 间 AND，字段间 OR）；匹配方式为子串包含，天然支持中文（「百夫长」「招商」）、英文前缀（「amex」「visa」）、日韩文字与混合查询（「amex 金卡」）。
- 相关度：标题完全相等 100 → 标题前缀 80 → 标题包含 60 → 次要字段包含 40；同分时按当前排序键（默认最新）。结果直接返回 `[Int]` 下标，避免复制大数组。
- 明确不做：拼音首字母/全拼搜索（需要拼音表或依赖）、按 `tags` 搜索（数据未抓）、拼写纠错。

**执行方式**：`SearchModel` 用 100–120 ms 防抖；每次输入取消上一个搜索任务，在后台任务执行 `SearchIndex.search` + `CardQuery` 过滤排序，结果回 `@MainActor` 发布；空查询直接走图鉴查询路径。

**筛选（`CardQuery`）**：`types: Set<CardType>`、`origins: Set<CardOrigin>`、`themes: Set<String>`（多选时 OR）、`regionCodes: Set<String>`、`networkSlugs: Set<String>`、`issuerSlugs: Set<String>`、`authorIDs: Set<String>`、`cleanOnly`、`layersOnly`、`featuredOnly`、`favoriteOnly`、`albumID: UUID?`、`searchText: String`。多维度之间 AND。`facet` 计数由当前过滤结果一次遍历得出（12k 条约 1–2 ms），或对类型/主题/来源预计算静态计数。收藏与卡册筛选通过 `UserDataStore` 提供 `Set<String>` cardID 集合参与匹配。

**排序**：`latest`（publishedAt 降序，默认，对齐站点）、`downloads`（downloadCount 降序）、`likes`（likeCount 降序）、`title`（`localizedStandardCompare` 升序）。站点 `popular` 的日/周/月/总榜依赖时间窗口点赞数据，目录无法复现，v1 不做。

**性能预算**：

| 操作 | 预算（模拟器 M3） | 预算（真机） |
| --- | --- | --- |
| 搜索计算（12,260 条） | p95 ≤ 15 ms | p95 ≤ 40 ms |
| 搜索端到端（含 100 ms 防抖） | ≤ 150 ms | ≤ 200 ms |
| 筛选 + 排序（12,260 条） | ≤ 10 ms | ≤ 30 ms |
| 索引构建（后台） | ≤ 200 ms | ≤ 350 ms |
| 目录解码（后台） | ≤ 100 ms | ≤ 200 ms |

---

## 4. 图片策略

### 4.1 方案对比与推荐

单张体积（实测均值）：w480 ≈ 14 KB、w640 ≈ 22 KB、w1024 ≈ 44 KB、w1536 ≈ 117 KB、原始 PNG ≈ 0.9 MB。全量 12,260 张：w480 ≈ **169 MB**、w640 ≈ **266 MB**、w1024 ≈ **528 MB**、w1536 ≈ **1.4 GB**、PNG ≈ **10.8 GB**。

| 方案 | App 体积 | 首屏/离线 | 流量与体验 | 结论 |
| --- | --- | --- | --- | --- |
| A. 全量内置 w640 | 约 270 MB | 完全离线、零延迟 | 构建、安装、每次重装都搬 266 MB；目录更新需重打二进制；绝大多数卡只看一次，性价比极低 | 不采用 |
| B. 内置 w480 + 远程高清 | 约 175 MB | 离线可看缩略图，详情需网络 | 体积仍大；480 在 3× 屏详情页偏糊 | 不采用（仅在用户坚持开箱离线时的备选） |
| C. 全远程 + 磁盘缓存（按需） | **≤ 15 MB** | 在线浏览；看过的图可离线 | 依赖网络，但 Cloudflare CDN 直连；缓存上限 512 MB 可容纳全部 w640（266 MB）及数百张 w1024 | **推荐** |
| D. C + 应用内可选离线包（全量 w640 ≈ 266 MB） | 同上，离线包在 Application Support | 用户主动下载后完全离线浏览全量 | 与内置同磁盘代价，但不进二进制、可暂停续传、可删除、可随目录更新校验 | **推荐作为 C 的增强（Phase 4）** |

**结论**：采用 C，并在 Phase 4 加 D。个人自用的核心诉求是「快、全、能翻」，而不是「装完就离线」；C 让 App 体积保持在 15 MB 内、安装启动快，512 MB 磁盘缓存自动覆盖全部网格图，离线包则给需要飞行模式浏览全量 12,260 张的场景兜底，且不会让 266 MB 资源进入每次构建与模拟器安装。若用户明确要求首装即离线，再退到方案 B。

### 4.2 图片规格与 URL 构造

图片位于 Cloudflare CDN，路径形如 `https://cardart.cc/img/cards/<id>/<vN>/w640.webp`（样本 `g5lm22n1ym` 为 `v2`，其余多为 `v1`；部分卡在 `i.cardart.cc` 亦可直连，主机集中配置，Phase 0 抽样确认后固定）。`catalog.json` 只存 `imageBase = /img/cards/<id>/<vN>/` 与 `hasClean`，由 `ImageURLBuilder` 单点拼 URL：

| 场景 | 档位 | 文件名 | 解码内存 | 说明 |
| --- | --- | --- | --- | --- |
| 小缩略图（收藏/卡册小格、列表行、iPad 多列小格） | w480 | `w480.webp` | 0.55 MB（480×303×4） | 显示像素 ≤ 360 时选它 |
| 图鉴网格（iPhone 2 列 174.5pt @3x = 524 px） | w640 | `w640.webp` | 0.99 MB（640×404×4） | 主力档位；显示像素 361–680 |
| 详情默认大图（约 361pt @3x = 1083 px） | w1024 | `w1024.webp` | 2.52 MB（1024×646×4） | 显示像素 681–1100 |
| 详情缩放/原尺寸、离线包备选 | w1536 | `w1536.webp` | 5.68 MB（1536×969×4） | 显示像素 > 1100 或用户放大 > 1.5× |
| 无标版（仅 235/926 样本有 cleanTile） | 仅 w640 / w1536 | `clean-w640.webp` / `clean.webp` | 同上 | 站点未提供 clean 的 w480/w1024，映射表集中处理，缺失档位回退 w640/w1536 |
| 保存原始 PNG（按需下载） | 原始 | `card.png`（平均 0.9 MB） | — | 仅用户点「保存 PNG」时下载，不缓存 |

`CardAspect` 统一提供「显示宽度 × 屏幕倍率 → 档位」规则：`pixels ≤ 360 → w480；≤ 680 → w640；≤ 1100 → w1024；否则 w1536`，并把实际像素数归入 240/360/480/640/1024/1536 桶作为降采样与缓存键的一部分。

### 4.3 图片管线设计

```text
RemoteCardImage (.task(id: ImageKey))
        │ 1. 同步查内存缓存（命中即显示，0ms，无闪烁）
        ▼
ImageService (@MainActor @Observable)  ── 视图门面，不阻塞主线程
        │ await
        ▼
ImagePipeline (actor)
  ├─ 内存命中？ ───────────────────────────────► 返回 UIImage
  ├─ in-flight 去重：同 key 复用同一 Task（waiter 计数）
  ├─ 并发闸门（网络上限 6）
  ├─ 离线包命中？ ──► 读文件 ──► ImageDecoder 降采样 ──► 内存
  ├─ 磁盘缓存命中？ ──► 读 Data ──► ImageDecoder 降采样 ──► 内存
  └─ 网络：URLSession.data(for:) ──► 校验 200 / image/* / 大小上限
              ├─ 写 ImageDiskCache（失败不影响显示）
              └─ ImageDecoder 降采样 ──► 内存 ──► 返回 UIImage
```

**Swift 6 严格并发实现要点**：

```swift
struct ImageKey: Hashable, Sendable {
    let cardID: String
    let variant: CardImageVariant      // w480 / w640 / w1024 / w1536
    let clean: Bool
    let pixelBucket: Int               // 降采样目标桶，见 4.2
}

actor ImagePipeline {
    private struct InFlight {
        let task: Task<UIImage?, Never>
        var waiters: Int
        let isPrefetch: Bool
    }
    private var inFlight: [ImageKey: InFlight] = [:]
    private var activeNetworkRequests = 0          // 闸门上限 6
    private let memory: MemoryImageCache           // 线程安全 NSCache 封装，同步命中
    private let disk: ImageDiskCache               // actor
    private let offline: OfflinePackManager?       // actor（可选）

    func image(for key: ImageKey) async -> UIImage?        // 等待者；取消时减计数，归零则取消底层 Task
    func prefetch(_ keys: [ImageKey])                      // 低优先级、去重、跳过已缓存
    func cancelPrefetch()                                  // 筛选/排序变化时调用
    func clearMemory()
}
```

- **同步内存命中**：`MemoryImageCache` 用 `final class ...: @unchecked Sendable` 封装 `NSCache<NSString, UIImage>`（NSCache 本身线程安全）；`RemoteCardImage` 在 `.task(id:)` 开始时同步查询，滚回已看过的卡不出现占位闪烁。`totalCostLimit = 96 MB`（约 97 张 w640 解码图，约 6–8 屏），`countLimit = 300`，cost 取 `width × height × 4`；收到内存警告时 `removeAllObjects()`。
- **降采样**：`ImageDecoder` 为 `nonisolated` 静态函数，使用 ImageIO：`CGImageSourceCreateWithData` + `CGImageSourceCreateThumbnailAtIndex`，参数 `kCGImageSourceCreateThumbnailFromImageAlways: true`、`kCGImageSourceCreateThumbnailWithTransform: true`、`kCGImageSourceShouldCacheImmediately: true`、`kCGImageSourceThumbnailMaxPixelSize: pixelBucket`。iOS 14+ 原生支持 WebP 解码，无需第三方库；解码不产生全尺寸位图，避免大图瞬时峰值。
- **in-flight 去重与取消**：同一 `ImageKey` 只发一个底层任务，预取与可见 cell 共享；`withTaskCancellationHandler` 在等待者取消时递减 `waiters`，归零且非预取才 `task.cancel()` 并移除表项；`URLSession.data(for:)` 自动响应任务取消。视图在 `await` 返回后检查 `Task.isCancelled` 再赋值。
- **预取**：网格中索引 `i` 的 cell 出现时，协调器请求 `i+4 ... i+12`（约后 2–3 行）的 w640 图；跳过内存/磁盘/离线包已命中的 key；预取任务标记 `isPrefetch`，不因单个 cell 消失而取消；筛选、排序、搜索变化时调用 `cancelPrefetch()` 并清空队列。并发上限 6，对 CDN 温和，单屏新增流量约 8×22 KB ≈ 176 KB。
- **失败回退与重试**：HTTP 404/410 记录到会话内 `missingKeys`，不再预取，直接显示 `dominantColor` 占位 + 图标；超时/5xx 自动重试 1 次（退避 500 ms），仍失败显示「点击重试」；离线且无缓存时显示占位与「无网络」提示。占位容器固定 1536:969 比例，加载完成不产生布局跳动。
- **UIImage 与 Sendable**：解码得到 `CGImage` 后在 `ImageService`/`ImagePipeline` 边界包装成 `UIImage`；近年 SDK 中 `UIImage` 已标注不可变 Sendable，若个别 API 仍报并发警告，用轻量 `@unchecked Sendable` 包装类型收口，不散落 `@preconcurrency`。
- **磁盘缓存（`ImageDiskCache` actor）**：根目录 `Caches/CardImages/`；文件路径 `Caches/CardImages/<id 前 2 字符>/<id>-<variant>[-clean].webp`（约 49k 文件分散到 256 个子目录以内，APFS 友好）。读命中时更新文件修改时间用于 LRU；写入后累计大小，超过上限（默认 **512 MB**，设置页可选 256 MB / 512 MB / 1 GB）按 mtime 从旧到新删除直到降到上限的 80%（滞回，避免每次写入都裁剪）。清理时机：启动后低优先级后台执行、单次写入后若超限触发、设置页手动「清除图片缓存」。Caches 目录默认不随 iCloud 备份，系统低存储时也可能清理，正合适。
- **离线包（`OfflinePackManager` actor，Phase 4）**：存放 `Application Support/OfflinePack/`，设置 `isExcludedFromBackup = true`；下载全部卡片的 w640 到 `<id>.webp`，并发 3、失败退避、按已存在文件续传，进度通过 `AsyncStream` 上报；写入 `manifest.json`（catalog 生成时间、预期数量 12,260、完成数）。管线查找顺序：内存 → 离线包 → 磁盘缓存 → 网络。完成后可在飞行模式下浏览全量；删除离线包只删该目录，不影响普通缓存。

---

## 5. 性能设计

### 5.1 12,260 项网格滚动

`ScrollView` + `LazyVGrid`（iPhone 2 列，iPad 按 `horizontalSizeClass` 3–4 列）只实例化可见的约 12–16 个 cell，12,260 个数据项本身只是一次轻量 `ForEach`。要保证流畅，落实以下约束：

- cell 固定 `aspectRatio(1536.0 / 969.0, contentMode: .fit)`，使用 `.scaledToFill()` + `.clipped()` 的固定尺寸图片，不随文字伸缩；标题 1 行截断。
- `ForEach(filteredCards, id: \.id)` 使用稳定 `card.id`；禁止 `id: \.self` 或每次生成 UUID；不在 body 中做过滤/排序/格式化，`ExploreModel` 缓存当前 `[Card]` 结果数组与 facet，只有 query 变化才重算。
- cell 内不持有 `@State` 以外的共享状态；图片加载在 `.task(id: key)` 中，视图复用/消失自动取消；预取通过 `ExploreModel` 轻量协调器按索引触发，不在 `onAppear` 里改全局数组。
- 不使用阴影、模糊、`drawingGroup()`、复杂渐变遮罩；占位仅纯色 + 小号 ProgressView。
- 滚动位置用 iOS 18 `ScrollPosition` 恢复；切换筛选/排序时滚到顶部并调用 `ImagePipeline.cancelPrefetch()`。
- 预取窗口 8–12 张、网络并发上限 6，避免快速滑动时堆积数百个请求。

**替换门槛**：在 iPhone 17 模拟器 Release 构建上用 Instruments「Animation Hitches」录 30 秒快速往返滚动，若 hitch time > 5 ms/s 或平均帧率 < 58 fps 连续两次出现，则把 `CardGridView` 内部替换为 `UIViewRepresentable` 包装的 `UICollectionView`（ compositional layout、diffable data source、`UICollectionViewDataSourcePrefetching`），对外仍只接收 `[Card]` 与回调，其余模块不受影响。先用 LazyVGrid 是因为它代码量小、迭代快，且 12k 量级通常够用；替换边界预留在 `CardGridView.swift` 一个文件内。

### 5.2 详情页大图与内存峰值

- 默认加载 w1024（解码 2.52 MB）；仅在缩放超过 1.5×、点击「原尺寸」或横屏铺满时请求 w1536（解码 5.68 MB）。切换回默认比例不主动释放 w1024，但 w1536 不进长期内存缓存或使用独立低上限缓存，离开详情页即释放。
- 详情页背景用 `dominantColor` 的低透明度纯色/渐变，不额外解码模糊图。
- 保存 PNG 走 `URLSession.downloadTask` 流式落临时文件后转存相册，不把 0.9 MB PNG 整张解码进内存。
- 缩放用 `MagnifyGesture` + 双击 `TapGesture` 调整 scale/offset，限制 1–3×，不引入 `UIScrollView` 除非手势体验不足。

### 5.3 性能预算与测量

| 指标 | 目标 | 测量方式 |
| --- | --- | --- |
| 冷启动到首帧 | ≤ 0.5 s | Instruments App Launch / `os_signpost` |
| 启动到网格可交互 | ≤ 1.0 s（Release 模拟器）；真机 ≤ 1.0 s 冷启动 | 录屏逐帧或 signpost |
| 目录解码 + 索引 | ≤ 300 ms（后台，不阻塞首屏） | signpost + 日志 |
| 网格滚动 | hitch time < 5 ms/s；掉帧 < 1% | Instruments Animation Hitches，30 s 快速滚动 |
| 网格内存峰值 | ≤ 180 MB（真机；模拟器 Debug 允许 +30%） | Instruments Allocations |
| 详情内存峰值 | ≤ 250 MB | Instruments Allocations |
| 图片可见延迟 | 内存 0 ms；磁盘 ≤ 50 ms；网络 w640 p50 ≤ 150 ms / p95 ≤ 500 ms | signpost 分段计时 |
| 搜索计算 / 端到端 | ≤ 15 ms / ≤ 150 ms | XCTest measure + signpost |
| App 体积（无离线包） | ≤ 15 MB | `du -sh CardAtlas.app` |
| 磁盘缓存上限 | 512 MB，超限自动裁剪到 80% | 单测 + `simctl get_app_container` 查看 |

---

## 6. 构建、测试与验收流程

### 6.1 命令行创建与管理工程

XcodeGen 2.49.1 已安装（`/opt/homebrew/bin/xcodegen`），`project.yml` 即工程源文件；修改目录结构或构建设置后重新 `xcodegen generate`，无需手改 `.pbxproj`。`xcodegen` 是构建期工具，不进入 App 运行时依赖。

```bash
# 1) 生成工程
cd /Users/steve/Developer/CardAtlas
xcodegen generate --spec project.yml

# 2) 构建 Debug（模拟器）
xcodebuild -project CardAtlas.xcodeproj -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build -configuration Debug build

# 3) 安装并启动（iPhone 17 已启动；未启动先执行 xcrun simctl boot "iPhone 17"）
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/CardAtlas.app
xcrun simctl launch booted com.cardatlas.app

# 4) 截图、深色模式、录屏
xcrun simctl io booted screenshot /tmp/cardatlas-explore.png
xcrun simctl ui booted appearance dark
xcrun simctl io booted recordVideo --codec=h264 /tmp/cardatlas-scroll.mp4

# 5) 单元测试
xcodebuild test -project CardAtlas.xcodeproj -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build

# 6) Release 体积与启动测量
xcodebuild -project CardAtlas.xcodeproj -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build -configuration Release build
du -sh build/Build/Products/Release-iphonesimulator/CardAtlas.app

# 7) 检查缓存目录与日志
xcrun simctl get_app_container booted com.cardatlas.app data
xcrun simctl spawn booted log show --last 2m --predicate 'subsystem == "com.cardatlas.app"'

# 8) 真机（可选，需要 Apple ID Team 与已连接设备）
xcodebuild -project CardAtlas.xcodeproj -scheme CardAtlas \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates \
  DEVELOPMENT_TEAM=<TEAM_ID> -derivedDataPath build-device build
xcrun devicectl device install app --device <UDID> build-device/Build/Products/Debug-iphoneos/CardAtlas.app
xcrun devicectl device process launch --device <UDID> com.cardatlas.app
```

模拟器截图可重复、可脚本化，作为每阶段验收依据；所有命令写入 `README.md` 与（可选）`Makefile`。

### 6.2 模拟器与真机差异

| 维度 | 模拟器 | 真机 |
| --- | --- | --- |
| 性能 | 跑在 M3 Max 上，CPU/GPU 远快于手机；12k 滚动和搜索会比真机宽松 | 需预留 30–50% 性能余量；关键指标应在真机复测 |
| 内存压力 | 无 jetsam 约束，内存峰值只能看 Instruments 读数 | 有系统内存压力与后台回收，必须控制缓存上限 |
| 网络 | 走 Mac 网络，CDN 延迟/带宽不代表蜂窝 | 弱网与流量需另测；离线包与缓存行为更关键 |
| 系统版本 | 仅 iOS 27.2（iPhone 17 等） | 可能是 iOS 18–27，最低版本兼容性需真机验证 |
| 沙盒路径 | 可用 `simctl get_app_container` 直接查看 Caches 文件与大小 | 需通过 App 设置页或 Xcode Devices 查看 |
| 系统能力 | 相册保存、分享、手势可用但简化；无真实后台下载与热节流 | 相册权限、分享扩展、后台任务与发热降频以真机为准 |
| 外观 | Liquid Glass 渲染与系统一致 | 性能开销与屏幕亮度/色彩需真机确认 |

### 6.3 最小测试策略

**值得写（Phase 1–3 落地，保持 5 个文件以内）**：

1. `CatalogDecodingTests`：解码内置 `catalog.json`，断言 `count == 12,260`、id 唯一、`type`/`origin` 全部合法、`issuerSlug`/`authorID` 引用存在、每张卡能构造出 `w480/w640/w1024/w1536` URL、`hasClean` 卡的 clean URL 合法。这是数据契约，价值最高。
2. `SearchIndexTests`：中文（「百夫长」「招商」）、英文与大小写（「amex」「VISA」）、变音与全角（「Itaú」「ＡＭＥＸ」）、作者 handle（「aquabet」）、多 token（「amex 金卡」）、空查询、无结果、相关度顺序；用小型 fixture 保证期望确定。
3. `CardQueryTests`：单维度与组合筛选（类型 × 来源 × 主题 × clean × 收藏）、四种排序、facet 计数、空结果。
4. `ImageDiskCacheTests`：临时目录中 store/read、路径确定性、超限按 mtime 裁剪到 80%、clear、离线包优先、TaskGroup 并发 100 次读写无竞争。
5. `ImageURLBuilderTests`：各档位 URL、clean 变体映射、非法 id 兜底。
6. `tools/build_catalog.mjs` 内置断言（12,260 唯一、分区完整、字段合法、体积上限），失败非 0 退出，作为 Phase 0 的自动验收。
7. 可选 1 条 XCUITest 冒烟（`CardAtlasUITests/LaunchSmokeTests.swift`）：启动 → 首张卡出现 → 点入详情 → 点收藏 → 返回；只验路径通，不验样式。

**不值得写**：SwiftUI 快照/像素对比（样式迭代快、维护贵）；真实网络集成测试（CDN 不稳定，用临时目录或本地 mock 替代）；SwiftData 的琐碎 CRUD 测试（保留 1 条持久化往返冒烟即可）；全流程 UI 自动化（用 `simctl` 截图人工验收更快）。性能用 Instruments 与一次性 `measure` 记录，不设容易抖动的硬性 CI 门槛。

### 6.4 验收截图清单

模拟器 iPhone 17 输出 7 张：图鉴浅色、图鉴深色、筛选 Sheet、搜索结果（中英混排各一或合并）、详情页（含元数据与操作栏）、收藏/卡册、设置页（缓存统计 + 离线包）。另附 30 秒滚动录屏与 `xcodebuild test` 通过日志。

---

## 7. 实施阶段划分

> 人日为粗估，不含 429 等待时间；本轮不执行，仅作为后续执行清单。

### Phase 0 数据收尾与目录产物（0.5–1 人日，当前阻塞项）

- **现状**：抓取脚本已改为并发 2 + 350 ms 间隔 + 429 退避并支持断点续爬；20:09 时已缓存 327 页 / 9,710 条，余约 2,550 条，`data/catalog.json` 与 `crawl-report.json` 尚未生成。
- **工作**：等待 7 个基础分区完成；按需补抓 enrichment 分区（origin=real/original、8 个 theme、clean、layers、featured，约 1,250 页，30–90 分钟）；编写 `tools/build_catalog.mjs` 归一化、校验并产出 `CardAtlas/Resources/catalog.json` 与 `data/build-report.json`；抽样验证各档位图片 URL（约 30 张，注意限速）。
- **产物**：`data/items-*.json`、`data/crawl-report.json`（`complete: true`）、`data/catalog.json`（原始约 9.2 MB）、`data/build-report.json`、`CardAtlas/Resources/catalog.json`（约 2–3 MB）、`tools/build_catalog.mjs`。
- **验收**：`crawl-report.complete == true`、`uniqueCards == 12260`、`duplicateIds == 0`、各分区 `fetched == total`；`build_catalog` 断言全过且体积 ≤ 3.5 MB；抽样图片 URL 100% 返回 200 且 `content-type: image/webp`。若 enrichment 被 429 拖延，允许先交付基础分区（origin 仅 payment 已知、themes 缺省），App 字段均可选，不阻塞 Phase 1。

### Phase 1 工程骨架与数据层（1–1.5 人日）

- **工作**：`project.yml`、App 入口、`AppModel`、`Route`、`Card/Catalog/CardQuery/SearchIndex`、`CatalogStore`、`Persistence` 与 SwiftData 模型、`CardAtlasTests` 前三组测试；首页先显示目录统计（总数 12,260、类型/主题分布）验证数据链路。
- **产物**：可运行的 `CardAtlas.app` 骨架、可生成工程、全部单元测试。
- **验收**：`xcodegen generate` 与 `xcodebuild build` 零错误、Swift 6 严格并发零警告；`xcodebuild test` 全绿（解码 12,260 条、搜索与查询用例通过）；启动日志显示解码 + 索引 ≤ 300 ms；模拟器截图显示统计页与 12,260 计数。

### Phase 2 图鉴网格与图片管线（2–3 人日）

- **工作**：`ExploreView` + `CardGridView`（LazyVGrid 2 列）+ `CardTileView` + `RemoteCardImage`；`ImageService/ImagePipeline/ImageDiskCache/MemoryImageCache/ImageDecoder/ImageURLBuilder`；预取与取消；排序菜单与筛选 Sheet（类型/来源/主题/clean/layers/收藏）；基础收藏写入（可提前到本阶段）。
- **产物**：可滚动浏览全部卡面的图鉴页、筛选 Sheet、图片缓存与预取、对应单元测试。
- **验收**：在完整 12,260 条目录下快速滚动 30 秒无崩溃、无长期空白；Instruments hitch time < 5 ms/s、掉帧 < 1%；网格内存峰值 < 180 MB；已浏览图片在断网后仍从磁盘缓存显示；缓存超过上限自动裁剪；截图：图鉴页、筛选 Sheet。

### Phase 3 搜索、详情与个人数据（2–3 人日）

- **工作**：`SearchView/SearchModel`（防抖、取消、相关度）；`CardDetailView`、`ZoomableCardView`（w1024 默认、w1536 按需）、元数据列表、上一张/下一张；`UserDataStore` 与收藏/卡册/历史完整流程；`AddToAlbumSheet`；PNG 保存与分享。
- **产物**：搜索页、详情页、收藏/卡册/历史三个分段及测试。
- **验收**：样例查询命中符合预期（「百夫长」「amex」「招商」「itau」「aquabet」「amex 金卡」）；搜索计算 p95 ≤ 15 ms、端到端 ≤ 150 ms；详情默认 w1024、放大后请求 w1536；详情内存峰值 < 250 MB；收藏、建卡册、加卡、移除、浏览历史在杀掉进程重启后保留；截图：搜索结果、详情页、收藏/卡册。

### Phase 4 打磨与验收（1–2 人日）

- **工作**：深色模式与 iPad 自适应列数；空状态/错误状态/离线提示；设置页（外观、列数、缓存统计与清理、离线包下载/暂停/续传/删除、关于与版权声明）；无障碍标签；启动与滚动复测；`README.md`；可选 1 条 UI 冒烟测试。
- **产物**：可日常使用的 Release 构建、离线包、验收截图与录屏、README。
- **验收**：Release 冷启动到可交互 ≤ 1.0 s；App 体积（不含离线包）≤ 15 MB；离线包完成后开飞行模式可浏览全量 12,260 张；7 张验收截图 + 30 秒滚动录屏；全部测试通过；真机（如有签名）完成一次安装启动验证。

### Phase 5 可选增强（按兴趣取舍）

- 详情页按需在线补全（description、tags、network，缓存到 Caches）；
- 钱包叠卡预览、光泽/幻彩/金属效果切换；
- 随机漫游与开卡包（每日限次，与站点对齐）；
- 导出卡册/收藏清单、分享卡片拼图；
- 拼音搜索与 tag 搜索（需要额外索引或数据抓取）。

---

## 8. 主要技术风险与缓解

| 风险 | 早期信号 | 影响 | 缓解 |
| --- | --- | --- | --- |
| 抓取 429 反复出现、目录不完整 | `crawl.log` 出现 429、`crawl-report.complete=false`、`uniqueCards < 12260` | 图鉴缺卡或阻塞开发 | 并发 ≤ 2、350 ms 间隔、遵守 `Retry-After`、断点续爬（已实施）；分多次运行；先完成基础分区，enrichment 后补；`build_catalog` 强制校验 12,260 与唯一 id |
| 列表接口缺少 origin/themes/network/clean/layers/tags | `build-report.json` 字段覆盖率低 | 部分筛选维度为空 | 用列表分区补抓（约 1,250 页）；模型字段全部 optional + `.unknown`；tags/description 留 Phase 5 按需补全；UI 对未知值隐藏而非报错 |
| 图片 CDN 限流、404 或变体缺失（clean 只有 w640/w1536） | 失败占位增多、日志中 429/404 计数上升 | 卡图不显示、体验下降 | 并发闸门 6、预取窗口 8–12、失败占位 + 单次重试、404 会话内记忆；变体映射集中在 `ImageURLBuilder`；离线包限速续传；不批量抓图 |
| LazyVGrid 12k 滚动不达标或内存偏高 | Instruments hitch > 5 ms/s、帧率 < 58 fps、内存 > 180 MB | 滚动卡顿 | 固定比例、轻量 cell、稳定 id、缓存查询结果、限制预取与并发；不达标时把 `CardGridView` 内部替换为 `UICollectionView` + prefetching，对外接口不变 |
| Swift 6 严格并发编译冲突（UIKit、SwiftData、URLSession） | 大量 Sendable 报错/警告 | 阻塞构建 | 值类型 `Sendable`；SwiftData 仅在 `@MainActor`；`NSCache` 封装 `@unchecked Sendable`；不滥用 `@preconcurrency`；Phase 1 即开启完整检查，不事后补救 |
| 版权与使用条款 | 需要对外分发或内置全量图 | 违反 CardArt 仅限个人非商业条款 | 个人自用、不上架；不把全量图片打进可分享产物；关于页与 README 标注来源与条款；如需公开分发再单独处理授权 |
| 站点改版或图片路径变更（v1→v2） | 图片 404、schema 解码失败 | 功能失效 | `catalog.json` 带 `schemaVersion`，卡片存 `imageVersion`；URL 构造单点；失败回退；重新抓取仅需替换资源文件并重跑校验 |
| 模拟器性能与真机差异 | 模拟器流畅但真机掉帧/被杀 | 验收误判 | 性能预算留 30–50% 余量；关键指标在真机复测；内存缓存与磁盘缓存硬上限；真机签名需 Apple ID Team（免费账号 7 天重签） |
| 真机系统版本低于模拟器 | 旧系统真机崩溃或行为差异 | 真机不可用 | 最低部署目标 iOS 18.0；新 API 全部 `#available` 隔离；有旧系统设备时补充真机验证 |

---

## 9. 待确认事项

1. **离线需求强度**：是否接受「默认在线 + 可选离线包（全量 w640 ≈ 266 MB）」？若必须首装即离线，需改选内置 w480（169 MB）+ 远程高清，App 体积约 175 MB。
2. **部署目标**：iOS 18.0 是否满足真机设备？若全部设备已在 iOS 26+，可上调以简化可用性判断，但不影响 v1 架构。
3. **真机安装**：是否需要真机签名与安装（需要 Apple ID Team；免费账号 7 天重签），还是模拟器验收即可。
4. **详情增强**：是否需要 description/tags 在线补全与钱包/特效预览，或留到 Phase 5。

## 关键决策
- 采用纯原生 SwiftUI + Observation(@Observable) + NavigationStack + SwiftData，零第三方运行时依赖；仅用已安装的 XcodeGen 2.49.1 生成工程。
- 最低部署目标定为 iOS 18.0，使用 Xcode 27.2 / Swift 6 语言模式并开启完整严格并发检查，iOS 26/27 特性用 #available 隔离。
- 12,260 条目录元数据采用内置紧凑 catalog.json（约 2–3 MB）后台解码 + 内存索引，不放入 SQLite 或 SwiftData；收藏、卡册、浏览历史用 SwiftData。
- 搜索、筛选、排序全部在内存完成：预计算折叠搜索串，后台防抖执行，搜索计算预算 ≤ 15ms（真机 ≤ 40ms），不引入 SQLite FTS5。
- 图片不内置（拒绝 266 MB w640 / 169 MB w480），采用全远程按场景取 w480/w640/w1024/w1536 + 96 MB 内存 NSCache + 512 MB 磁盘 LRU；另提供应用内可选的 266 MB 离线包。
- 网格先用 LazyVGrid + 预取窗口，以 Instruments 指标（hitch < 5ms/s、网格内存峰值 < 180 MB）为门槛，不达标再在 CardGridView 内替换为 UICollectionView。
- 数据补齐采用列表分区抓取（origin/theme/clean/layers/featured，约 1,250 页）而不是 12,260 次详情页抓取；description/tags 留待 Phase 5 按需在线补全。
- 排序只做最新、下载量、点赞数、标题四种；站点日/周/月榜因缺少时间窗口数据不做。
- Phase 0 先完成抓取收尾与 build_catalog 校验（当前 327 页 / 9,710 条，catalog.json 未生成），以 crawl-report.complete=true 且 uniqueCards=12260 为前置门禁。
- 验收以命令行 xcodebuild + simctl 截图/录屏 + 最小单元测试（解码、搜索、筛选、磁盘缓存、URL 构造）为准，只保留 1 条可选 UI 冒烟测试。

## 风险
- 抓取 429 反复出现导致目录不完整：并发 ≤2、350ms 间隔、遵守 Retry-After、断点续爬（已实施）；先完成基础分区再补 enrichment；build_catalog 强制校验 12,260 与唯一 id。
- 列表接口缺 origin/themes/network/clean/layers/tags：用约 1,250 页的列表分区补抓替代 12,260 次详情请求；模型字段全部 optional 并回落 unknown；tags/description 留 Phase 5 按需补全。
- 图片 CDN 限流、404 或变体缺失（clean 仅有 w640/w1536）：并发闸门 6、预取窗口 8–12、失败占位+单次重试、404 会话内记忆、变体映射集中在 ImageURLBuilder、离线包限速续传。
- LazyVGrid 12k 项滚动不达标或内存偏高：固定比例、轻量 cell、稳定 id、缓存查询结果、限制预取；以 Instruments 门槛（hitch < 5ms/s、网格内存 < 180 MB）决定是否在 CardGridView 内替换为 UICollectionView + prefetching。
- Swift 6 严格并发编译冲突（UIKit、SwiftData、URLSession）：值类型 Sendable、SwiftData 仅 MainActor、NSCache 封装 @unchecked Sendable，Phase 1 即开启完整检查，不滥用 @preconcurrency。
- 版权与使用条款：仅个人自用不上架；不把全量图片打进可分享产物；关于页与 README 标注来源与仅限个人非商业使用。
- 站点改版或图片路径版本变化：catalog.json 带 schemaVersion、卡片存 imageVersion、URL 构造单点、失败回退；重新抓取只需替换资源文件并重跑校验。
- 模拟器性能与真机差异、真机签名与旧系统兼容：预算留 30–50% 余量，关键指标真机复测；iOS 18.0 部署目标 + #available；免费 Apple ID 签名 7 天重签。