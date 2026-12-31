# CardAtlas（卡面图鉴）整体设计方案与实施计划

> 日期：2026-12-19 · 状态：待评审（尚未开始写 App 代码）
> 数据来源：https://cardart.cc/explore · 环境：Xcode 27.2、Swift 6.4.2、iOS 27.2 SDK、XcodeGen 2.49.1、iPhone 17 模拟器
> 相关文件：`docs/findings.md`（勘察事实）· `docs/proposals/`（三路提案 + 评审意见）· `tools/crawl_catalog.mjs` · `data/catalog.json`

---

## 0. 结论速览

| 决策点 | 结论 |
| --- | --- |
| 数据 | **全量目录已抓完：12,260 张、0 重复**（`data/catalog.json`，9.4 MB 原始 JSON，7 个分区 513 页，校验通过）。 |
| 产品定位 | 个人自用的 Apple Wallet 卡面图鉴：展示与发现为主，轻收藏管理为辅；不做账号、上传、评论、抽卡、广告。 |
| 名称 | **CardAtlas**，中文显示名「卡面图鉴」，Bundle ID `com.cardatlas.app`。 |
| 信息架构 | 4 个 Tab：**发现 / 图鉴 / 搜索 / 收藏**；设置收进导航栏；漫游为发现右上角入口；每 Tab 独立 NavigationStack。 |
| 视觉 | **画廊白**（浅色 `#F7FAFD` 为设计基准，跟随系统，深色主题对等）；单一深青强调色 `#175E83`；卡面 1536×969 原比例、不叠加任何 UI。 |
| 图片策略 | **远程按需（w480/w640/w1024/w1536）+ 内存 96 MB + 磁盘 512 MB LRU**，App ≤ 15 MB；v1.1 可选应用内离线包（w640 ≈ 266 MB）。备选：内置 w480/w640 离线图库。 |
| 技术栈 | 纯原生 SwiftUI + Observation + NavigationStack + SwiftData；零第三方运行时依赖；XcodeGen 生成工程；最低 iOS 18.0，Swift 6 严格并发。 |
| 目录数据 | 内置紧凑 `catalog.json`（约 2–3 MB）+ 后台解码 + 内存索引（12,260 条搜索/筛选毫秒级）。 |
| 实施节奏 | Phase 0 数据收尾 → 1 骨架与数据层 → 2 图鉴网格与图片管线 → 3 搜索/详情/收藏/漫游 → 4 打磨验收（v1 约 7–10 人日）；v1.1 离线包与增强。 |

---

## 1. 数据获取：已完成的事实

### 1.1 抓取结果（2026-12-19 20:12 完成）

- 站点 explore 全量目录 **12,260 张**（首屏 24 张，游标分页 24 张/页）。
- 抓取方式：React Router 单路由数据接口 `GET /explore.data?sort=latest&_routes=routes%2F_site.explore&cursor=…`，游标为 keyset `base64(["l", publishedAt, id])`，`sort=latest` 下稳定。
- 按 filter 分 7 个分区并行（每分区独立游标链）：

| 分区 | 条数 | 页数 |
| --- | ---: | ---: |
| payment · origin=real（官方卡面） | 4,365 | 182 |
| payment · origin=original（原创设计） | 4,675 | 195 |
| transit（交通卡） | 2,294 | 96 |
| art（艺术卡面） | 334 | 14 |
| car-key（车钥匙） | 278 | 12 |
| emoney（电子货币） | 277 | 12 |
| id（驾照和身份证） | 37 | 2 |
| **合计（去重后）** | **12,260** | **513** |

- 校验：`crawl-report.json` 中 `complete=true`、`uniqueCards=12260`、`duplicateIds=0`，各分区 `fetched == total`。
- 抓取纪律：并发 2、请求间隔 350 ms、遇 429/503 按 `Retry-After` 退避（并发 4 时曾触发 429）；按页缓存可断点续抓。
- 产物：`data/catalog.json`（9.4 MB）、`data/crawl-report.json`、`data/pages/<partition>/page-XXXX.json`、`tools/crawl_catalog.mjs`。

### 1.2 目录统计（全量 12,260 条）

- 类型：payment 9,040 · transit 2,294 · art 334 · car-key 278 · emoney 277 · id 37。
- 地区：数据中出现 91 个非空地区码（taxonomy 共 206 个）；头部 CN 3,395 · GLOBAL 1,792 · US 1,396 · JP 1,112 · HK 617 · TW 400 · KR 356 · GB 322 · DE 286 · VN 249；无地区 135 张。
- 发卡机构：716 个 slug、1,429 个显示名；无结构化 issuer 3,221 张（其中仅 `issuerName` 文本 1,336、两者皆无 1,885）；头部招商银行 371 · 中国银行 346 · Suica 319 · 工商银行 292 · 北京一卡通 182 · 八达通 181 · 上海交通卡 152。
- 作者：2,508 位；头部 wishlist 2,027 张 · tm2012uk 280 · crypto 245 · applegangid 227。
- 热度：累计下载 445,900、点赞 27,108、评论 163；最高下载「百夫长黑卡」23,592。
- 发布时间：2026-09-23 至 2026-12-19；近 30 天新增约 830 张（约 28 张/天）→ 目录同步约每月一次即可。
- 图片：12,260 张全部具备 w480/w640/w1024/w1536/png 五个变体；版本 v1 12,072 / v2 181 / v3 4 / v4 3。
- 特性与脏值：`cleanTile` 非空 2,455 张（= clean 筛选总数，仅 w640/w1536 两档）、`layers=true` 2,409、`featured` 18（已在列表字段）；缺 `dominantColor` 1,231 张（10.0%）；`titleEn` 仅 254 张；同名组 489 组（最多「American Express」21 张）；最长标题 60 字；含 emoji 标题 16 张。
- 主题分布（多标签，合计 12,707）：anime-cartoon 2,785 · art-culture 2,283 · cute 2,002 · city-travel 1,742 · brands 1,715 · nature 1,659 · sports 274 · luxury 247。

### 1.3 列表字段与补全计划

列表项已有（直接可用）：
`id, title, titleEn, issuer{slug,zh,en,ja,ko,zht}, issuerName, issuerInTitle, status, featured, dominantColor, images{png,w1536,w1024,w640,w480}, cleanTile{w640,w1536}, author{id,name,handle,image}, likeCount, downloadCount, commentCount, likedByViewer, typeSlug, regionCode, publishedAt, createdAt`

列表接口**没有**：`origin`（非 payment）、`themes`、`network`、`layers`、`tags`、`description`、`albumCount`、`bytes`。补全方案（用带 filter 的 explore 分区抓成员 id 再回填，不逐张抓 12,260 个详情页）：

| 补抓分区 | 预计页数 | 回填字段 | 说明 |
| --- | ---: | --- | --- |
| `theme=<slug>` × 8 | ~530 | `themes[]` | 计数合计 12,707（可多主题） |
| `layers=true`（2,409） | ~101 | `hasLayers` | |
| 非 payment × `origin=real/original`（10 个分区，3,220 张） | ~135 | 全类型 `origin` | payment 的 origin 已知 |
| **合计** | **~770 页（约 10–20 分钟，限速下）** | | |
| ~~`clean=true`~~ | 0 | `hasClean` | **无需补抓**：`cleanTile != nil` 恰好 2,455 张 |
| ~~`featured=true`~~ | 0 | `featured` | **无需补抓**：已在列表字段（18 张） |
| `network=<slug>` × 20（约 377 页） | — | `network` | v1.1 再补（支撑卡组织筛选） |
| 详情 `.data`（10 KB/张） | — | `tags/description/albumCount/bytes/similar` | v1.1 按需在线补全，缓存到 Caches |

### 1.4 图片规格与体积（实测抽样）

| 档位 | 尺寸 | 均值 | 全量估算 | 用途 |
| --- | --- | ---: | ---: | --- |
| w480 | 480×303 | ~14 KB | ~169 MB | 小缩略图（列表行、小格、省流档） |
| w640 | 640×404 | ~22 KB | ~266 MB | 网格主力（iPhone 竖屏 2 列 @3x ≈ 524–594 px） |
| w1024 | 1024×646 | ~44 KB | ~528 MB | 详情默认大图 |
| w1536 | 1536×969 | ~117 KB | ~1.4 GB | 缩放/原尺寸、clean 无标大图 |
| card.png | 1536×969 | ~0.9 MB | ~10.8 GB | 仅「保存原图」按需下载 |

- 路径：`https://cardart.cc/img/cards/<id>/<vN>/w640.webp`（`vN` 取自目录里的图片路径，如 `v2`）；clean 版为 `clean-w640.webp` / `clean.webp`。`i.cardart.cc` 同样可直连，host 集中配置并支持回退。
- 响应头：`cache-control: public, max-age=31536000, immutable`，Cloudflare 缓存命中（HIT），单张 w640 约 0.3 s；iOS 14+ 原生解码 WebP（Phase 0 做 30 分钟 spike 在 iOS 18 模拟器实测 ImageIO 解码与直连）。
- 不把 12,260 张图打进 App 二进制：w640 全量 266 MB、w480 169 MB，构建/安装/更新都变重；图片是可缓存、按需获取的静态资源。

### 1.5 使用条款与署名规范

- CardArt 条款：下载的卡面仅限**个人、非商业用途**（除非作者另有说明）；站点与 Apple 无关。
- 本项目定位个人自用、不发布 App Store、不提供整库导出/再分发。
- 固定署名：详情页展示作者 name/handle + 源站链接 `https://cardart.cc/c/<id>`；关于页与发现页 footer 写「数据与图片版权归 CardArt 及原作者，仅限个人非商业使用，数据截至 catalog.generatedAt」；作者头像仅在线加载并缓存；README 记录条款来源。

---

## 2. 产品设计

### 2.1 定位

**把 cardart.cc 的 12,260 张 Apple Wallet 卡面装进口袋的图鉴：随手翻、按条件找、收藏成册。**

| 维度 | 决策 |
| --- | --- |
| 展示 vs 管理 | 展示为主（浏览、发现、详情、漫游），轻管理为辅（收藏、自建卡册、浏览历史） |
| 离线 vs 在线 | 元数据离线完整（浏览/搜索/筛选/收藏/漫游全部离线可用）；图片走缓存，看过即可离线；v1.1 可下载全量离线包 |
| 不是 | 不是卡包工具（不生成 .pkpass）、不是上传/创作/社区客户端、不做广告 |
| 数据诚实 | 热度为快照值，标注「数据截至 2026-12-19」；缺失字段隐藏或归「未标注」，不编造 |

名称：**CardAtlas**（中文显示名「卡面图鉴」）；备选「卡面志」「拾卡」。

设计原则：① 卡面是主角（占屏 ≥ 60%，UI 退后）；② 两击到卡（打开到任意卡详情 ≤ 2 次点击）；③ 查找能力不依赖网络；④ 筛选可解释（每项带数量、常驻结果数）；⑤ 克制管理；⑥ 数据诚实。

### 2.2 信息架构

底部 4 个 Tab，各自独立 `NavigationStack`：

| Tab | 图标（SF Symbols） | 职责 |
| --- | --- | --- |
| **发现** | `sparkles` / `house` | 首页：搜索入口、精选 18、分类（6 类型 + 8 主题）、最近查看、最新上架、随机漫游按钮、设置入口、版权 footer |
| **图鉴** | `square.grid.2x2` | 全量 12,260 张网格：类型 chips、筛选、排序、活跃条件 chips、结果数 |
| **搜索** | `magnifyingglass` | 搜索框 + 最近搜索 + 结果网格 + 无结果态；支持叠加筛选 |
| **收藏** | `heart` | 分段：收藏 / 卡册 / 历史（最近浏览，最多 200） |

- **设置不占 Tab**：入口在「发现」右上角齿轮（以及收藏页底部行）。
- **漫游不占 Tab**：发现右上角 `shuffle` 按钮 → 全屏随机一张；在漫游上下文中左右滑 = 继续随机（近 20 张不重复），可一键收藏/分享/进详情。v1.1 加范围面板与跳过已看。
- 全局入口：发现页顶部搜索框点击 → 切到「搜索」并聚焦。

页面清单（15 个）：首启欢迎页（1 屏，可跳过）、发现首页、图鉴页、筛选面板（sheet）、搜索页、卡面详情页、原尺寸预览页、漫游全屏页、收藏页、卡册详情页、新建/编辑卡册（sheet）、加入卡册面板（sheet）、作者页、设置页、系统分享面板 + 全局 toast/alert。

导航规则：
1. 详情页 `CardDetailView` 只接收 `cardID`，从 `CatalogStore.byID` O(1) 取数据；压入来源 Tab 的栈，返回恢复列表与滚动位置（`ScrollPosition`）。
2. 详情携带 `CardContext`（来源查询/当前序号/相邻卡 id），用于底部「上一张 / 下一张」；深链或随机进入时为单卡/随机上下文。
3. 模态只做短任务（筛选、加入卡册、新建卡册、原尺寸预览、分享）。
4. 内部深链预留：`cardatlas://card/<id>`、`cardatlas://find?…`、`cardatlas://album/<id>`；对外分享用源站链接。
5. 长按卡片出 context menu（收藏 / 加入卡册 / 保存 / 分享 / 复制标题）；网格不做双击收藏。

### 2.3 核心用户流程

- **首次打开**：读取内置目录（目标 < 300 ms）→ 首启欢迎页（1 屏可跳过：12,260 张已内置、数据日期、个人非商业说明）→ 发现首页。零登录、零权限、零网络请求；首次「保存原图」时才申请相册「仅添加照片」权限。
- **发现首页**：搜索框 → 精选 18（横向吸附，不自动轮播）→ 分类 6 类型（图标 + 名称 + 数量）→ 主题 8 chips → 最近查看（最多 10 张，有记录才出现）→ 最新上架 8 张 +「查看全部 12,260 张 →」→ 版权 footer。
- **图鉴**：类型 chips 吸顶（全部 12,260 + 6 类计数）→ 筛选 sheet（类型/来源/主题/地区/机构/无标版/可编辑图层/仅收藏；同维 OR、跨维 AND；底部「查看 N 张结果」草稿态）→ 排序（**最多下载默认** / 最新 / 最多点赞 / 标题）→ 活跃条件 chips + 结果数 → 网格滚动。
- **搜索**：150 ms 防抖；匹配 title、titleEn、机构多语言名、作者 name/handle、主题、地区、类型、id；中文子串（「百夫长」「招商」）、英文前缀（「amex」）、日韩、混合 token（「amex 金卡」）；未输入时显示最近搜索（8 条）+ 试试 chips；结果顶部可出作者行；无结果给建议 chips + 清除筛选。
- **详情**：Hero 卡面（先 w640，再交叉淡入 w1024；点击/捏合放大 > 1.5× 或「原尺寸」取 w1536）；clean 卡可切「带标 / 无标」（cleanTile w640 本地/缓存，w1536 在线）；标题、徽标（精选/官方/原创/无标版/可编辑图层）、作者行（→ 作者页）、社区数据（赞 · 下载，只读并标注来源）、规格表（卡种/来源/卡组织(v1.1)/地区/机构/尺寸/发布日期/主题 chips 可点跳筛选）、相似卡面（本地规则：同类型 + 同主题/机构/地区，按下载量取 8）、上一张/下一张；底部操作栏：收藏、加入卡册、保存、分享。
- **保存与分享**：保存原图 = 在线拉 `card.png`（~0.9 MB，进度、重试、权限处理）写入相册；分享 = w1024 渲染图（离线用 w640/w480）+ 文案「标题 · 作者 · https://cardart.cc/c/<id>」；不分享本地数据；不做「添加到 Apple Wallet」。
- **漫游**：全量随机一张（避开当前与最近 10 张），左右滑继续随机、上滑看详情、心形收藏、分享；预取后 2 张。
- **收藏与卡册**：收藏 1 击写入 SwiftData（可撤销）；卡册增删改、一张卡可属多册、从卡册移除不影响收藏；历史分段最多 200 条；空态均有下一步引导。

### 2.4 标题显示规则（解决 489 组重名）

- `issuerInTitle` 为 `undefined` 且有 issuer → 显示 `"<issuer 本地化名> · <title>"`（如截图中的「美国运通（美国） · 百夫长白金卡」；全量 4,836 张，标题本身不含机构名）；
- `issuerInTitle` 为 `title` / `both` → 原样显示 title（4,104 + 99 张，标题已含机构名）；
- 无结构化 issuer → 用 `issuerName` 文本兜底（1,336 张）；两者皆无（1,885 张）原样显示；
- 空标题显示「未命名卡面」；最长 60 字，网格 2 行截断、详情完整显示。

### 2.5 功能范围

**v1（MVP）**：发现首页；图鉴（12,260 网格 + 类型 chips + 筛选 + 4 排序 + 活跃 chips + 结果数）；搜索（防抖/最近搜索/无结果）；详情（w640→w1024、捏合缩放取 w1536、clean 切换、元数据、作者页、本地相似 8 张、上一张/下一张、收藏/加入卡册/保存 PNG/分享）；收藏/卡册/历史；轻量漫游（随机一张 + 全部/收藏范围）；设置（外观、缓存统计与清理、关于与版权）；深色模式、Dynamic Type、基础 VoiceOver、Reduce Motion。

**v1.1**：应用内离线包（全量 w640 ≈ 266 MB，下载/暂停/续传/删除）；目录增量同步（约每月，Mac 端脚本生成增量包，可回滚）；network 分区补抓（~377 页）支撑卡组织筛选；详情按需在线补全（description/tags/albumCount/bytes）；拼音搜索；漫游范围面板/跳过已看/历史回退；iPad 侧栏筛选；Widget（今日一卡）；钱包叠卡预览与光泽/幻彩/金属光效（见 §3.6）；卡册导出长图。

**v2（可选）**：iCloud 同步；本地无配额「开卡包」彩蛋；按主色找相似；智能卡册；Spotlight/快捷指令；英文界面。

**不做**：账号/登录/上传/评论/举报/关注、站内他人卡册、广告位、.pkpass、10.8 GB PNG 全量下载、站点日/周/月榜（快照无时间序列）、评论入口（无评论数据）。

### 2.6 边界情况（摘要）

搜索无结果 → 空态 + 清除筛选 + 建议；离线 → 目录/缓存图照常，高清与保存原图提示需联网；图片 404 → 回退链 w1024→w640→w480→`dominantColor` 占位 + 重试，404 会话内记忆；收藏/卡册/历史为空 → 引导按钮；漫游池为空 → 引导；数据脏值（空标题、无地区 135、无机构 3,221、缺主色 1,231、489 组重名）→ 归「未标注」/隐藏行/中性占位/机构前缀；权限拒绝 → 说明 + 去设置；大字体/VoiceOver/减少动效 → 降列、完整朗读、关闭转场与光效动画；收藏只存 card id + 标题快照，目录更新后卡下架仍可显示占位与快照标题。

---

## 3. 视觉与交互设计

### 3.1 视觉方向：画廊白（Gallery Light）

- 延续 CardArt 网站气质：冷灰白底 + 白面 + 单一深青强调色；**浅色为设计基准，默认跟随系统**，深色主题对等（夜画廊）；详情可进深色沉浸舞台（v1.1）。
- 理由：浅底同时托住明/暗/近灰卡面（10.0% 卡缺主色、大量 `#121214`/`#ededed`）；深色主题保留用于夜间，用 0.5pt 白色细描边分离暗卡。
- 原则：强调色只有一个（深青）；红色只用于错误与破坏性操作（收藏激活 = 实心心形 + accent + 文字「已收藏」）；选中胶囊用 `text/primary` 填充 + 反色文字。

### 3.2 色彩 Token

| Token | 浅色（默认） | 深色（夜画廊） | 用途 |
| --- | --- | --- | --- |
| `bg/base` | `#F7FAFD` | `#0E1116` | 页面底色 |
| `bg/stage` | `#F0F4F7` | `#15181C` | 详情舞台、占位底 |
| `surface` | `#FFFFFF` | `#191C22` | 卡片、面板、输入框 |
| `surface/elevated` | `#FFFFFF` | `#22262C` | 菜单、选中分段 |
| `surface/muted` | `#EEF2F6` | `#24282E` | 胶囊底、分段槽、搜索框 |
| `separator` | `#E2E8EE` | `#2E343C` | 分隔线、描边 |
| `text/primary` | `#0E151B` | `#F2F5F7` | 标题、正文 |
| `text/secondary` | `#55616D` | `#A3ADB8` | 副标题、说明 |
| `text/tertiary` | `#63707C` | `#7C8894` | 元信息、占位 |
| `accent` | `#175E83` | `#6FB7DA` | 链接、文字按钮、收藏激活、焦点 |
| `accent/fill` | `#175E83` + 白字 | `#63B1D6` + `#07171F` 字 | 主按钮 |
| `accent/soft` | `#E3EEF4` | `#12303D` | 原创徽标、选中浅底 |
| `danger` | `#B42318` | `#F97066` | 仅错误、删除 |
| `card/ring` | 黑 6% 0.5pt | 白 10% 0.5pt | 卡面描边 |

### 3.3 dominantColor 氛围色派生（AmbientTint）

`dominantColor` 不能直接当 UI 色。导入目录时预计算：解析 HSB → 若 `S < 0.12` 或 `B < 0.10` 或 `B > 0.92`（或缺失，1,231 张）用中性氛围色（浅 `#64748B` / 深 `#93A0AE`）→ 否则保留色相，`S = clamp(S, 0.30, 0.60)`、`B = clamp(B, 0.42, 0.72)`。

仅用于：网格加载占位（14%/20% 圆角块，**无扫光**）、详情舞台径向渐变（顶部 16%/26%）、详情卡面投影、卡册空封面。**禁止**用于页面背景、按钮、文字、胶囊、Tab 栏。

### 3.4 字体与 Dynamic Type

不内置字体。中文 PingFang SC、西文/数字 SF Pro；标题只用字重建立层级。

| 用途 | 规格 | TextStyle |
| --- | --- | --- |
| 页面大标题 | 34pt Bold | `.largeTitle` |
| 详情卡名 | 28pt Semibold | `.largeTitle` |
| 区块标题 | 22pt Bold | `.title2` |
| 网格卡面标题 | 15pt Semibold，2 行（AX 3 行） | `.subheadline` |
| 正文 | 17pt Regular，行距 +2 | `.body` |
| 元信息/规格 | 13pt Regular/Medium | `.footnote` |
| 徽标/标签 | 11pt Semibold | `.caption2` |
| 数字统计 | 15pt Medium，`.monospacedDigit()`，`FormatStyle` 中文紧凑（2.4万） | `.subheadline` |
| 按钮 | 17pt Semibold | `.headline` |
| 胶囊/筛选 | 14–15pt Medium，视觉高 36pt、点击区 44pt | `.subheadline` |

- 全部用 TextStyle 或 `@ScaledMetric`，禁止裸 `Font.system(size:)`；支持到 AX5。
- `dynamicTypeSize.isAccessibilitySize`：iPhone 网格 1 列、iPad 2–3 列；详情双栏折单栏；规格表标签在上值在下；胶囊用 `FlowLayout` 换行；导航栏大标题 `.dynamicTypeSize(...(.accessibility2))` 限高。

### 3.5 卡面呈现规范

- **比例**：固定 1536:969（≈1.585:1），任何视图不裁切、不变形；卡面内容不被 UI 覆盖。
- **圆角**（`.continuous`）：网格 8pt；详情 `min(max(卡宽 × 0.045, 12), 22)`（iPhone 竖屏约 16pt）；钱包视图 5% 卡宽（v1.1）；原尺寸 0pt。
- **阴影/描边**：网格浅色 黑 8% blur 5 y 2 + 0.5pt 黑 6%；深色 黑 55% blur 6 y 3 + 0.5pt 白 10%。详情浅色 氛围色 22% blur 24 y 12 + 黑 10% blur 4 y 2；深色 黑 60% blur 28 y 16 + 氛围色 28% 辉光 blur 36。网格不用氛围色投影；阴影只作用于可见 cell。
- **列数公式**（按容器宽度，不按设备型号）：

```
m = 16 (W<600) / 20 (600≤W<900) / 24 (W≥900)
g = 12 (W<900) / 16 (W≥900)
cols = max(2, floor((W - 2m + g) / (156 + g)))
```

  iPhone 竖屏 2 列（165–198pt，**不做 3 列**）；iPhone 横屏 4–5 列；Duo 展开 4 列；iPad 4–7 列；行间距 20/24pt；列数变化 0.2s 过渡。
- **网格单元**：卡面 → 8pt → 标题（15pt Semibold，2 行；featured 标题前加 12pt `sparkles` accent 图标）→ 3pt → 元信息行（左：机构本地化名 ?? 原创设计/类型；右：`heart` + 点赞数，0 隐藏）。**不放作者头像、下载量、评论数**；网格内不放心形按钮；卡面直接落在 `bg/base` 上，不套白底板。
- **Do / Don't**：不在卡面上叠心形、角标、渐变遮罩、文字；不做 3D 倾斜网格/自动轮播；浅深两套都保留 0.5pt 描边；占位同比例同圆角、无扫光。

### 3.6 详情页视图（v1 与 v1.1 边界）

**v1（推荐范围）**：
- **展示**（默认）：舞台底色 + 氛围渐变 + 圆角卡面 + 氛围投影；卡宽 = 屏宽 − 32pt。点击/捏合放大（1×–4×，双击「适应 ↔ 100%」）超过 1.5× 或进入**原尺寸**（全屏画布 `#1A1D21`，直角原图、无光效、暂停换卡、下滑关闭）时取 w1536。
- 分段仅「展示 | 原尺寸」；clean 卡在 Hero 下方出现「带标 / 无标」切换。
- 顶部：返回、页码（如 3 / 18）、分享、更多（复制标题/作者、在 Safari 打开原页面）。滚动过舞台后导航栏变为迷你卡缩略图 + 卡名。
- 底部操作栏（`safeAreaInset`）：收藏、加入卡册、保存（PNG）、分享。

**v1.1 可选亮点（按视觉稿，已设计好，待你拍板是否提前）**：
- **钱包视图**：跟随主题的叠卡预览（当前卡在前，后方叠上下文 2 张卡；「叠放：被遮挡 / 完整」切换；卡圆角 5% 卡宽）；单击「模拟刷卡」（轻抬 6pt →「靠近读卡器」→ 1.2s 后「模拟刷卡完成」）；常驻标注「Wallet 叠卡预览 · 模拟刷卡不会产生真实支付 · 非 Apple 官方组件」。
- **光效：光泽 / 幻彩 / 金属**：核心原则「**静止时卡面保持原样，不改动作者作品**」；光效只在拖动/倾斜时渐入，松手 0.25s 回原图（总不透明度 = `smoothstep(0.15, 1.0, |tilt|)`）。
  - 光泽（默认）：30° 斜向白高光带（宽 ≈ 35% 卡宽、峰值 0.28）+ 3D 轻倾 ±4°（展示）/±8°（钱包）。
  - 幻彩：低饱和虹彩（峰值 0.18、色相随 tilt ±20°、`AngularGradient`/`MeshGradient` + `.hueRotation` + `.screen`）。
  - 金属：窄锐高光（宽 12%、峰值 0.5）+ 细拉丝纹（SwiftUI `Shader`）+ `saturation(0.88)/contrast(1.06)` 随倾斜渐入。
  - 驱动：真机 `CMMotionManager` 30Hz + 低通滤波（0.15），停止 0.5s 归零；**模拟器用卡面拖动映射 tilt**（可演示可截图）；Reduce Motion 下禁用倾斜/扫光/流动，拖动高光直接跟手。
- **沉浸全屏**：单击或上滑卡面进入，`#0A0B0D` + 氛围辉光 34%，卡宽 92%，保留光效与换卡；下滑退出；首次提示「左右切换 · 下滑退出」。

### 3.7 关键转场、手势与触觉

- **网格 → 详情**：iOS 18 原生 zoom 转场——网格单元 `.matchedTransitionSource(id: card.id, in: namespace)`，详情根视图 `.navigationTransition(.zoom(sourceID: card.id, in: namespace))`（对应网站 `view-transition-name: card-art`）；hero 直接用已缓存的 w640，转场无白闪；Reduce Motion 自动降级为交叉淡入。
- **左右换卡**：v1 用「上一张 / 下一张」按钮 + 系统边缘返回；左右滑分页（3 页窗口 `TabView` + 落定重建、`Transaction.disablesAnimations`；备选自研 ZStack 弹簧分页，阈值 35% 卡宽或 400pt/s）作为 v1.1 增强，先做原型验证重建闪动。上下文来自入口（图鉴/精选/搜索/收藏/卡册/漫游），首尾不循环（0.985 缩放回弹 + rigid 触觉），漫游模式无限生成（近 20 张不重复）；预取相邻卡 w1024；切卡氛围渐变 0.45s 交叉淡入、`tilt` 归零。
- **手势分工**：单击卡面（展示 = 沉浸 [v1.1] / 钱包 = 模拟刷卡 [v1.1]）；双击仅原尺寸「适应 ↔ 100%」；拖动卡面驱动光效 [v1.1]；下拉 = 原生交互式返回；发现页下拉露出 `.searchable`；搜索滚动收起键盘。
- **长按菜单**：收藏/取消收藏、加入卡册…、保存到相册、分享、复制标题；详情追加「复制作者 @handle」「在 CardArt 打开」。
- **触觉**（`.sensoryFeedback`，可关）：网格→详情 `.impact(light, 0.5)`；换卡落定 `.impact(soft, 0.8)`；越界 `.impact(rigid, 0.5)`；收藏 `.impact(light, 0.8)`；沉浸进出 `.impact(soft, 0.6)`；切换视图/光效/筛选应用 `.selection`；保存成功/失败 `.success`/`.error`；滚动与普通点击无触觉。

### 3.8 加载态、空态与错误态

- **加载**：网格本地解码 < 100 ms 无骨架；远程时每格氛围色 14%/20% 同比例占位、**无扫光**，解码后 120 ms 淡入；详情 w640 → w1536 到达 0.2s 淡入，> 300 ms 才显示 12pt 细进度环；原尺寸/PNG 中央进度环 +「正在加载原图 · 1.2 MB」可取消；保存 toast「正在保存… → 已保存到相册」。不用全屏转圈、不用闪烁骨架。
- **空态**（`ContentUnavailableView` 风格，图标 40pt + 标题 20pt + 说明 15pt + 至多两按钮）：
  - 收藏为空：「还没有收藏」/「在卡面详情点按心形，或长按网格里的卡面快速收藏。」→ 去发现 · 随机一张
  - 卡册为空：「还没有卡册」/「把同一主题的卡面收进一本卡册。」→ 新建卡册
  - 卡册详情空：「这本卡册还是空的」→ 去图鉴
  - 搜索初始：最近搜索 + 试试 chips；搜索无结果：「没有找到"xxx"」→ 建议 chips · 清除筛选
  - 筛选 0 结果：「没有符合条件的卡面」→ 可移除条件 chips · 重置全部
- **错误**：单格图片失败 → 氛围色占位 + 图标，轻点重试（不弹窗）；大面积离线 → 顶部 44pt 横幅「当前无网络，已显示离线内容」；详情高清失败 → 保留 w640 + 角标重试；原尺寸/PNG 失败 → 画布内提示 + 重试；权限拒绝 → Alert「无法保存到相册 / 请在系统设置中允许 CardAtlas 添加照片」→ 去设置 · 取消；保存失败 → 底部 toast 3s + 重试；收藏/卡册写入失败 → Alert「没能保存这项更改，请重试。」。

### 3.9 无障碍与适配

- **VoiceOver**：网格单元合并为一个元素，label「百夫长黑卡，美国运通，借记卡或信用卡，290 个赞，已收藏」，hint「轻点查看详情，长按更多操作」，custom actions：收藏/取消收藏、加入卡册、保存、分享；卡面图对 VO 隐藏；动态播报（筛选应用「筛选后 3,420 张」、换卡「第 3 张，共 12,260 张，Revolut 金属卡」、保存成功/失败）；装饰图标 `.accessibilityHidden(true)`。
- **视觉**：正文/次级/三级文字对比度 ≥ 4.5:1；状态不只靠颜色（官方/原创用文字徽标，选中行勾选 + 加粗）；Increase Contrast 描边升 1pt；Reduce Transparency 底部栏/导航栏/toast 改不透明 surface；Smart Invert 下卡面与头像 `.accessibilityIgnoresInvertColors()`。
- **Reduce Motion**：zoom 转场 → 0.15s 交叉淡入；换卡 → 淡入无位移；沉浸 → 淡入；光效 → 无倾斜/扫光/流动，拖动高光直接跟手；收藏心形无弹跳；氛围渐变立即切换；列数变化立即。
- **触控**：可点区域 ≥ 44×44pt；底部栏 56pt + 安全区；触觉可关。
- **屏幕**：iPhone 支持竖/横；W ≥ 680pt 详情自动双栏（左舞台 ~58% + 右信息 ~42%）；iPad W ≥ 900 图鉴左侧 280pt 筛选栏 + 右侧网格；iPhone Duo 折叠 2 列/单栏、展开按容器宽度（~700pt → 4 列/双栏）；全部按容器宽度公式，不读设备型号；用 `scrollPosition(id:)` 在横竖切换保留位置。

### 3.10 不要做什么

不让 UI 抢卡面（无全屏彩色渐变、玻璃拟态、霓虹、动态背景；dominantColor 不染页面/按钮/文字）；不在网格卡面叠任何东西、不裁切不拉伸；不在静止时改动卡面（无自动循环扫光）；不做花哨动效（不自动轮播、无 3D 倾斜网格、无粒子/视差/弹跳/流光边框）；不做社区与账号、不做开卡包抽卡、不做广告/内购；不假装是 Apple Wallet（无「添加到 Apple Wallet」按钮，钱包视图明确标注模拟）；不展示死入口（无评论按钮、无关注按钮）；不发明图标和字体（只用 SF Symbols，不内置中文字体）；不牺牲滚动性能（网格不用氛围色投影/实时模糊/着色器）；不滥用权限与打扰（首启不弹登录/通知/相册权限）；不写空话文案。

---

## 4. 技术架构

### 4.1 技术选型

| 层 | 选型 | 理由 |
| --- | --- | --- |
| UI | SwiftUI + Observation（`@Observable`） | 按属性追踪，12k 网格只更新必要视图 |
| 导航 | `NavigationStack` + `Route` 枚举 + 每 Tab 独立 path | 类型安全、可编码恢复、详情页前后翻页 |
| 用户数据 | SwiftData（`@Model` + `@Query`） | 收藏/卡册/历史，原生观察、零依赖；仅在 `@MainActor` 读写；预留 `VersionedSchema` |
| 目录数据 | 内置紧凑 `catalog.json`（~2–3 MB）+ 后台解码 + 内存索引 | 12,260 条内存过滤毫秒级；比 SQLite/FTS5 简单、体积小、更新只需换文件 |
| 图片 | `URLSession` + ImageIO 降采样 + `NSCache` + 自研 actor 管线 | 按宽度取图、两级缓存、预取/取消、失败回退；`AsyncImage` 做不到缓存上限与降采样 |
| 依赖 | 零第三方运行时依赖；XcodeGen 2.49.1 生成工程 | AGENTS.md 不新增依赖；`project.yml` 即工程源文件，`.xcodeproj` 不入库 |
| 并发 | Swift 6 语言模式、`SWIFT_STRICT_CONCURRENCY=complete` | 图片管线与索引构建跨线程，用 actor + Sendable 值类型 |
| 日志 | `os.Logger(subsystem: "com.cardatlas.app")` | `simctl spawn booted log show` 可检索 |

- 最低部署 **iOS 18.0**（Observation、SwiftData、ScrollPosition、zoom 转场可用）；iOS 26/27 新特性用 `#available` 隔离；Liquid Glass 只依赖系统 Tab/工具栏自动适配，不手写玻璃层。
- `TARGETED_DEVICE_FAMILY = 1,2`（iPhone 优先，iPad 自适应列数）；iPhone 竖/横屏、iPad 全方向。
- 紧凑目录 schema 带 `schemaVersion / generatedAt / count / taxonomy / issuers / authors / cards`；卡片短键（`id,t,te,is,in,ty,rg,og,th,nw,a,dc,lk,dl,cm,ft,cl,ly,iv,pub`），图片只存 `imageVersion`（URL 由 `ImageURLBuilder` 单点拼接），时间戳转秒；约 130 B/条 → 约 2–3 MB。`CardType`/`CardOrigin` 对未知值回落 `.unknown`。

### 4.2 工程结构

```text
/Users/steve/Developer/CardAtlas/
├── project.yml                     # XcodeGen 工程定义
├── docs/                           # findings.md · design-plan.md · proposals/
├── tools/
│   ├── crawl_catalog.mjs           # 已有（基础 7 分区）
│   ├── crawl_enrich.mjs            # 新增：themes / layers / 非 payment origin（~770 页）
│   ├── build_catalog.mjs           # 新增：归一化、校验、产出紧凑 catalog.json
│   ├── download_images.mjs         # 新增：限速、断点续传、逐文件校验，落 w640 本地副本（离线包源）
│   └── vendor/turbo-stream/        # 已有解码器
├── data/                           # 抓取中间产物（不进 App）
├── CardAtlas/
│   ├── App/                        # CardAtlasApp · AppModel · Route
│   ├── Models/                     # Card · Catalog · CardQuery · FavoriteCard · Album · AlbumItem · ViewHistory
│   ├── Data/                       # CatalogStore · SearchIndex · Persistence · UserDataStore
│   ├── Services/                   # ImageService · ImagePipeline · ImageDiskCache · MemoryImageCache
│   │                               # ImageDecoder · ImageKey · ImageURLBuilder · OfflinePackManager(v1.1)
│   ├── Features/                   # Discover · Explore · Search · Wander · CardDetail · Favorites · Albums · History · Settings
│   ├── DesignSystem/               # Theme · CardAspect · RemoteCardImage · FlowLayout · EmptyStateView
│   ├── Support/                    # AppLog · Formatters
│   └── Resources/                  # catalog.json（构建产物）· Assets.xcassets
└── CardAtlasTests/                 # CatalogDecoding · SearchIndex · CardQuery · ImageDiskCache（4 组）
```

### 4.3 数据层

- **加载**：启动后 `Task.detached(priority: .userInitiated)` 解码 `catalog.json` + 构建 `byID` 与 `SearchIndex`（目标 ≤ 300 ms），完成后回 MainActor 发布；内存合计 < 15 MB。所有模型为不可变 `Sendable` 值类型；可选字段缺失回落 `.unknown`，UI 隐藏空行。
- **搜索**（`SearchIndex`）：每张卡预计算两个折叠串（`titleFold`：title+titleEn；`secondaryFold`：机构多语言名与 slug、`issuerName`、作者 name/handle、类型/地区/主题多语言名、card id），用 `.caseInsensitive + .diacriticInsensitive + .widthInsensitive` 折叠；查询按空白/标点切 token，**全部 token 命中**（字段间 OR）；相关度：标题全等 100 / 前缀 80 / 包含 60 / 次要字段 40；同分按当前排序键。返回 `[Int]` 下标数组（不复制对象）。不做拼音（v1.1）。
- **筛选**（`CardQuery`）：types / origins / themes / regionCodes / issuerSlugs / authorIDs / cleanOnly / layersOnly / featuredOnly / favoriteOnly / albumID / searchText；同维 OR、跨维 AND；facet 计数一次遍历得出（12k 条约 1–2 ms）；收藏/卡册用 `Set<String>` 参与匹配；结果上限不设，LazyVGrid 直接渲染 `[Int]`/`[Card]`。
- **排序**：downloads（默认，近似站点热门·总）/ latest / likes / title（`localizedStandardCompare`）；不做周期榜。
- **性能预算**：搜索计算 p95 ≤ 15 ms（模拟器）/ 40 ms（真机），端到端 ≤ 150 ms；筛选+排序 ≤ 10 ms；索引构建 ≤ 200 ms。

### 4.4 图片管线

- **档位规则**：显示像素 ≤ 360 → w480；≤ 680 → w640；≤ 1100 → w1024；否则 w1536；放大 > 1.5× 或原尺寸取 w1536；clean 仅 w640/w1536（缺失档位回退）。
- **查找顺序**：同步内存命中（0 ms，无闪烁）→ in-flight 去重（同 key 共享 Task，waiter 计数，取消归零才 cancel）→ 离线包（v1.1）→ 磁盘缓存 → 网络（并发闸门 6）。
- **降采样**：ImageIO `CGImageSourceCreateThumbnailAtIndex`（`kCGImageSourceThumbnailMaxPixelSize = pixelBucket`、`kCGImageSourceCreateThumbnailFromImageAlways`、`ShouldCacheImmediately`）；WebP 系统原生解码（Phase 0 spike 实测）。
- **内存缓存**：`NSCache<NSString, UIImage>`（`@unchecked Sendable` 封装），`totalCostLimit = 96 MB`（cost = w×h×4），`countLimit = 300`，内存警告清空。
- **磁盘缓存**：`Caches/CardImages/<id 前 2 字符>/<id>-<variant>[-clean].webp`，上限 512 MB（可设 256 MB/1 GB），超限按 mtime LRU 裁剪到 80%（滞回），读命中刷新 mtime；启动后台裁剪、设置页可清。缓存键含 `imageVersion`，目录更新后旧键自动失效。
- **预取**：cell 出现时预取后 4–12 个（约 2–3 行）w640；筛选/排序变化时 `cancelPrefetch()`；单屏新增流量约 176 KB。
- **失败**：404/410 记入会话 `missingKeys` 不再预取；超时/5xx 重试 1 次（500 ms）；仍失败显示占位 + 点击重试；占位固定 1536:969 不跳动；host 单点配置（cardart.cc 主、i.cardart.cc 回退）。
- **离线包（v1.1）**：`Application Support/OfflinePack/<id>.webp`（w640，不备份），并发 3、续传、`manifest.json` 记录进度；完成后飞行模式可看全量。

### 4.5 性能设计

- 网格：`ScrollView + LazyVGrid`（列数按 §3.5 公式），固定比例容器、轻量 cell、稳定 `id: \.id`、不在 body 里过滤/排序、缓存结果数组；无阴影/模糊/`drawingGroup()`；`ScrollPosition` 恢复滚动。
- 替换门槛：Release 模拟器 Instruments「Animation Hitches」30 s 快速滚动，hitch time > 5 ms/s 或 < 58 fps 连续两次 → 把 `CardGridView` 内部换成 `UICollectionView` + prefetching，对外接口不变。
- 详情：默认 w1024；w1536 仅在放大/原尺寸时取，不进长期内存缓存；背景用 dominantColor 纯色/渐变，不解码模糊图；保存 PNG 流式下载。
- 指标：冷启动到首帧 ≤ 0.5 s、到可交互 ≤ 1.0 s；网格内存峰值 ≤ 180 MB；详情 ≤ 250 MB；App 体积 ≤ 15 MB（无离线包）。

### 4.6 构建、测试与验收

```bash
xcodegen generate --spec project.yml
xcodebuild -project CardAtlas.xcodeproj -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build build
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/CardAtlas.app
xcrun simctl launch booted com.cardatlas.app
xcrun simctl io booted screenshot /tmp/cardatlas-explore.png
xcodebuild test -project CardAtlas.xcodeproj -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build
```

- 单测（4 组）：`CatalogDecodingTests`（count=12,260、id 唯一、枚举合法、引用存在、URL 可构造）、`SearchIndexTests`（中文 2 字词/英文大小写/变音/日韩/混合 token「amex 金卡」/作者 handle/空查询/无结果/相关度）、`CardQueryTests`（单维与组合筛选、4 排序、facet、空结果）、`ImageDiskCacheTests`（store/read、超限裁剪到 80%、clear、并发 100 次无竞争）；`ImageURLBuilderTests` 可并入解码测试。不做快照测试与全流程 UI 自动化。
- **统一验收表**：
  - 数据：12,260 唯一、0 重复、build-report 字段覆盖率；随机 100 条详情对源站核对一致。
  - 性能：解码+索引 ≤ 300 ms；搜索计算 p95 ≤ 15 ms / 端到端 ≤ 150 ms；筛选排序 ≤ 10 ms；网格 hitch < 5 ms/s 且内存 < 180 MB；详情 < 250 MB；App ≤ 15 MB；缓存 512 MB LRU。
  - 功能：12,260 网格可滚到底；收藏/卡册/历史杀进程重启保留；保存 PNG/分享/权限拒绝路径；无网时已缓存图可看、未缓存占位 + 重试；漫游 20 次无连续重复。
  - 状态：空收藏、空卡册、搜索无结果、筛选 0 结果、断网、权限拒绝可达（Debug 开关触发）。
  - 产出：iPhone 17 模拟器 7 张截图（图鉴浅/深、筛选、搜索、详情、收藏卡册、设置）+ 30 s 滚动录屏 + `xcodebuild test` 日志。
- 真机（可选）：`xcodebuild -destination 'generic/platform=iOS' -allowProvisioningUpdates DEVELOPMENT_TEAM=<TEAM_ID>` + `devicectl` 安装启动；免费 Apple ID 7 天重签。

---

## 5. 实施计划

| 阶段 | 内容 | 产物 | 验收标准 | 粗估 |
| --- | --- | --- | --- | --- |
| **Phase 0 数据收尾** | 基础目录已完成（12,260/0 重复）；补抓 themes + layers + 非 payment origin（~770 页，10–20 分钟）；写 `build_catalog.mjs` 归一化校验；写 `download_images.mjs` 落一份 w640 本地副本（~266 MB，离线包源 + 兑现「获取所有卡面」）；30 分钟 spike 实测 ImageIO 解码 WebP 与双 host 直连 | `data/catalog.json`、`CardAtlas/Resources/catalog.json`（~2–3 MB）、`data/build-report.json`、`data/images/w640/`（12,260 个 webp）、`data/download-report.json` | `complete=true`、`uniqueCards=12260`、`duplicateIds=0`；build 断言全过且 ≤ 3.5 MB；图片 12,260/12,260 非空且抽样 30 张解码通过 | 0.5–1 天（含抓取与下载） |
| **Phase 1 骨架与数据层** | `project.yml`、App 入口、Route、Card/Catalog/CardQuery/SearchIndex、CatalogStore、SwiftData 模型、4 组单测 | 可运行骨架 + 测试 | `xcodegen` + `xcodebuild` 零错误、Swift 6 严格并发零警告；单测全绿；解码+索引 ≤ 300 ms | 1–1.5 天 |
| **Phase 2 图鉴网格与图片管线** | 图鉴页、CardGridView、RemoteCardImage、ImagePipeline/DiskCache/Decoder、预取取消、筛选 sheet、排序、活跃 chips、基础收藏 | 可滚动浏览全量 + 缓存 + 单测 | 30 s 快速滚动 hitch < 5 ms/s、掉帧 < 1%、内存 < 180 MB；断网仍显示已缓存图；缓存超限自动裁剪；筛选/排序结果正确 | 2–3 天 |
| **Phase 3 搜索/详情/收藏/漫游** | 发现首页、SearchView、CardDetail（w640→w1024→w1536、捏合缩放、原尺寸、clean 切换、相似、上一张/下一张）、收藏/卡册/历史、作者页、漫游全屏、保存原图与分享 | 全部核心页面 + 测试 | 搜索计算 p95 ≤ 15 ms；样例查询命中；收藏/卡册/历史杀进程重启保留；漫游 20 次无连续重复；保存/分享/拒权路径完整 | 2–3 天 |
| **Phase 4 打磨验收** | 深色模式、iPad 自适应列数、空态/错误态/离线提示、设置页（外观/缓存/关于与版权）、VoiceOver/Reduce Motion、README | Release 构建、7 张验收截图、录屏 | 冷启动 ≤ 1.0 s；App ≤ 15 MB；截图与录屏齐；统一验收表全过 | 1–2 天 |
| **v1.1 可选增强** | 离线包（w640 266 MB）；目录增量同步（约每月）；network 补抓（~377 页）与卡组织筛选；详情在线补全（description/tags/albumCount/bytes）；钱包叠卡预览与光泽/幻彩/金属光效 + 沉浸舞台；左右滑分页；漫游范围/跳过已看；拼音搜索；Widget；iPad 侧栏；卡册导出 | 按需 | 离线包完成后飞行模式可看全量；光效静止即原图、松手复原 | 按兴趣 |

> 人日为粗估，不含 429 等待时间。Phase 0 的补抓/下载可与 Phase 1 骨架并行（App 字段全部 optional）。

---

## 6. 风险与对策（摘要）

- **429 限流 / 目录不完整**：并发 2 + 350 ms 间隔 + Retry-After + 断点续爬（已实施）；build 强制校验 12,260 与唯一 id。
- **字段缺口**：enrichment 分区补抓（~770 页）替代 12,260 次详情请求；模型字段 optional + `.unknown`，UI 隐藏未知项；network/tags/description 留 v1.1；clean/featured 无需补抓。
- **ImageIO WebP 与 host 未实测**：Phase 0 做 30 分钟 spike；失败则回退 `URLSession` 下载 + 系统 `UIImage(data:)`（iOS 14+ 同样支持 WebP）或改用小尺寸 PNG 方案。
- **CDN 限流 / 404 / 变体缺失**（clean 只有 w640/w1536）：并发闸门 6、预取窗口 8–12、失败占位 + 单次重试、404 会话内记忆；变体映射集中在 `ImageURLBuilder`；host 主备切换。
- **LazyVGrid 12k 滚动不达标**：固定比例、轻量 cell、稳定 id、限制预取；不达标时在 `CardGridView` 内替换 `UICollectionView`。
- **Swift 6 严格并发冲突**：值类型 Sendable；SwiftData 仅 MainActor；NSCache `@unchecked Sendable` 封装；Phase 1 即开完整检查。
- **数据脏值**：缺主色 1,231（中性兜底）、无地区 135、无机构 3,221、重名 489 组、60 字长标题、16 张 emoji 标题——UI 规则见 §2.4/§2.6。
- **体积/构建/安装成本未实测**：Phase 2 实测一次 Release 包体积、xcodebuild 与 simctl install 时长；若将来改内置图库以实测为准。
- **版权与条款**：个人自用、不上架；详情/关于/发现 footer 三处署名 + 数据日期；不提供整库导出。
- **站点改版 / 路径版本变化**：catalog 带 `schemaVersion`、卡片存 `imageVersion`、URL 单点构造；重抓只需替换资源。
- **模拟器与真机差异**：性能留 30–50% 余量；真机复测关键指标；iOS 18 部署目标 + `#available`。

---

## 7. 待拍板事项

1. **图片策略**：A. 远程按需 + 两级缓存 + v1.1 可选离线包（推荐：App ≤ 15 MB，构建安装快，首启需联网）；B. 内置 w480（App 约 175 MB，首装即离线）；C. 内置 w640（约 270 MB）。
2. **漫游位置**：A. 发现页右上角入口 + 详情随机切换（推荐，不占 Tab）；B. 独立「漫游」Tab；C. v1 不做漫游。
3. **详情增强**：A. v1 纯画廊 + 缩放 + clean 切换，钱包模拟刷卡与三种光效后置 v1.1（推荐）；B. v1 保留钱包叠卡预览（无模拟刷卡/光效）；C. 三视图 + 三种光效全部做进 v1（约 +2–3 人日）。
4. **补抓范围**：A. themes + layers + 非 payment origin（~770 页，10–20 分钟，推荐）；B. 再补 network（+~377 页）以支撑卡组织筛选；C. 只补 themes。
5. **真机验收**：A. 先模拟器跑通并截图验收，真机可选（推荐）；B. 需要真机安装（需 Apple ID Team，免费账号 7 天重签）。

---

## 8. 实施记录与验收结果（2026-12-19 更新）

### 8.1 已拍板决策

- **1A 图片策略**：远程按需 + 内存/磁盘两级缓存；v1.1 离线包（`data/images/w640` 已下载全量本地副本作为离线包源与资产归档）。
- **2A 漫游**：发现右上角 `shuffle` 入口（全屏随机），不占 Tab。
- **3C 详情增强进 v1**：展示 / 钱包 / 原尺寸三视图 + 光泽 / 幻彩 / 金属三种光效（静止保持原图，拖动 + 陀螺仪驱动）+ 沉浸全屏，已全部实现。
- **4B 补抓范围**：themes + layers + 非 payment origin + network（20 个卡组织分区），全部完成并回填进紧凑目录。
- **5A 验收**：iPhone 17（iOS 27.2）模拟器跑通并截图；另在 iPad Pro 11"（M5）模拟器验证自适应列数。

### 8.2 数据收尾结果

- enrichment：`enrichment-report.json` `complete=true`；themes 7,892 张有主题、layers 2,409、origin 12,260（100%）、network 8,484（payment 9,040 中 556 张无卡组织）。
- `build_catalog.mjs`：`count=12260`、0 重复、0 断言错误；紧凑目录 **2.5 MB**（3.5 MB 上限内），issuers 716、authors 2,508。
- `download_images.mjs`：12,260 张 w640 全部落盘 `data/images/w640/<id>.webp`（RIFF/WEBP 校验，0 失败，耗时 564 s，`download-report.json` `complete=true`）。**实测全量 414 MB（均 33.8 KB/张）**，比 24 张抽样的 266 MB 估计大——离线包体积按 414 MB 计划。

### 8.3 v1 实现与验证

- 工程：`project.yml` + XcodeGen；`xcodebuild` Debug/Release 均构建成功，Release 包 **8.3 MB**（含 2.5 MB 目录）。
- 单元测试：**35 / 35 通过**（CatalogDecoding 2、SearchIndex 11、CardQuery 11、ImageDiskCache 5、ImageURLBuilder 6）；XCUITest 点按冒烟 **5 / 5 通过**（`CardAtlasUITests/LaunchSmokeTests`）。
- 模拟器实测截图：`docs/screenshots/`（发现、图鉴、`?type=transit` 筛选预设、搜索 amex 530 条、详情三视图、光泽/幻彩/金属光效、clean 无标、沉浸全屏、钱包叠卡、漫游、收藏/卡册/历史/加入卡册、设置、深色模式、首启引导、iPad 4 列网格）。
- 实测通过的流程：图片 CDN 加载与磁盘缓存（设置页显示缓存文件数与体积）、保存原图 PNG 到相册（`DCIM/100APPLE` 中 1536×969 PNG）、系统分享面板（图片 + 「标题 · 作者 · 链接」）、相册权限弹窗、收藏/卡册/历史 SwiftData 持久化、深链 `cardatlas://`。
- 修复过的问题：Swift 6 下 Photos 变更闭包继承 MainActor 导致保存崩溃 → 抽出 `nonisolated` 助手；搜索预填被防抖任务清空；相册封面在 LazyVGrid 中塌缩 → 改 GeometryReader 固定单元格；沉浸页元信息多余分隔符；**点击卡面图片无法进入详情**（`RemoteCardImage` 为失败重试挂的内层 `onTapGesture` 吞掉了网格单元 / 精选 Button / 详情舞台的点击）→ 改为仅在失败时显示重试 Button，并新增 `CardAtlasUITests`（5 个点按冒烟用例）覆盖网格点卡进详情、精选点卡、钱包模拟刷卡、原尺寸、沉浸与漫游。
- 设计返工（用户反馈「展示/钱包按钮有问题、特效不符合 Apple 风格」）：详情页控件全部改为系统原生控件——`Picker(.segmented)` 用于 展示/钱包/原尺寸、带标/无标、被遮挡/完整，`Menu` + `Picker` + `.buttonStyle(.bordered)` 用于光效（iOS 26 自动呈 Liquid Glass 外观）；光效重做为克制的 Apple Wallet 风格：柔和斜向高光带 + 柔和热区（`.screen`/`.softLight`、无整卡彩虹、无模糊滤镜），幻彩改为低饱和粉彩扫光带，金属为窄高光线 + 极淡拉丝纹；3D 倾斜降到 ±3.5°（展示）/ ±6°（钱包），松手弹簧回弹，阴影与环境光减淡。UI 测试补充 钱包→展示 切换断言。

### 8.4 已知边界 / v1.1 待办

- 未在真机与 iOS 18 真机系统上运行（仅 iOS 27.2 模拟器）；未做 Instruments 滚动 hitch 正式采集。
- 陀螺仪光效需真机验证；模拟器只能验证拖动（以及调试参数 `tilt=` 强制倾斜）。
- v1.1：离线包（数据源已备）、目录月度增量、详情在线补全（description/tags/albumCount/bytes）、拼音搜索、Widget、iPad 侧栏筛选、卡册导出、左右滑分页。
