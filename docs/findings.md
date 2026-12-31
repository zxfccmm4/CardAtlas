# CardAtlas 设计简报（事实清单，来自 2026-12-19 实地勘察）

## 1. 需求
用户要求：
1. 获取 https://cardart.cc/explore 页面上所有卡面；
2. 生成一款原生 iOS App 用来展示这些卡面；
3. 当前阶段：先给整体设计方案和计划（尚未开始写 App）。

## 2. 数据源事实（已核实）
- 站点：cardart.cc（CardArt），React Router v7 SSR 应用，中文界面可用。
- 目录规模：explore 全量 **12,260 张卡面**（页面首屏 24 张，游标分页每次 24 张，共 511 页）。
- 分页接口：`GET /explore.data?sort=latest&_routes=routes%2F_site.explore&cursor=<cursor>`，返回 turbo-stream 编码数据。
- 游标为 keyset：base64(`["l", publishedAt, id]`)，`sort=latest` 下稳定；`sort` 另有 `popular`（配 period day/week/month/all）与 `downloads`。
- 可按 filter 分区并行抓取（参数：type, origin, theme, region, issuer, network, tag, clean, layers, featured, q）。分区：payment&origin=real 4365、payment&origin=original 4675、transit 2294、art 334、car-key 278、emoney 277、id 37，合计正好 12,260。
- 列表项字段：id, title, titleEn, issuer{slug,zh,en,ja,ko,zht}, issuerInTitle, status, featured, dominantColor, images{png,w1536,w1024,w640,w480}, author{id,name,handle,image}, likeCount, downloadCount, commentCount, likedByViewer, typeSlug, regionCode, publishedAt, createdAt。
- 详情页 `GET /c/<id>.data?_routes=routes%2F_site.c.%24id` 额外字段：description/descriptionEn, type, region{code,zh,en,ja,ko,zht,continent}, issuer, network{slug,zh,en,...}, origin(real=官方卡面 / original=原创设计), themes[], tags[], width(1536), height(969), bytes, updatedAt, clean（无标版图片）, layers(可编辑图层), albumCount, similar, neighbors。
- 分类维度：types 6 种（payment 借记卡或信用卡 9040 / transit 交通卡 2294 / art 334 / car-key 278 / emoney 277 / id 37）；regions 206 个；networks 20 个；themes 8 个（anime-cartoon 2785, art-culture 2283, cute 2002, city-travel 1742, brands 1715, nature 1659, sports 274, luxury 247）；clean=true 2455；layers=true 2409；featured=true 18。
- 图片规格：1536×969（Apple Wallet 卡面比例 1.585:1），webp 四档 + 原始 PNG：
  - w480 平均 ~14 KB（全量约 169 MB）
  - w640 平均 ~22 KB（全量约 266 MB）
  - w1024 平均 ~44 KB（全量约 528 MB）
  - w1536 平均 ~117 KB（全量约 1.4 GB）
  - card.png 平均 ~0.9 MB（全量约 10.8 GB，不建议全量）
  - 少数卡另有 clean.webp（去标版）。
  - 图片在 Cloudflare CDN（cardart.cc / i.cardart.cc），支持直接 GET。
- 站内功能（参考）：发现流（类型/主题/标签/地区/卡组织/发卡机构筛选、排序、日/周/月/总榜）、卡面详情（展示/钱包/原尺寸预览，光泽/幻彩/金属效果切换，下载 PNG，收藏，加入卡册，分享，举报）、卡册（用户合集）、作者页、随机漫游（wander）、开卡包（抽卡玩法，每日限次）。
- 使用条款：CardArt 下载的卡面仅限个人、非商业用途（除非作者另有说明）。本项目定位为个人自用 App，不发布 App Store；如未来公开分发需处理版权/署名问题。
- 截图参考（Playwright 截取，可读）：
  - `/Users/steve/.playwright-mcp/cardart-explore-desktop.png`（explore 页）
  - `/Users/steve/.playwright-mcp/cardart-detail-desktop.png`（卡面详情页）
- 样例数据（可读）：
  - `/tmp/cardart-explore.json`（explore 首屏解码）
  - `/tmp/cardart-latest.json`（sort=latest 首屏解码）
  - `/tmp/cardart-detail.json`（某卡详情解码）
- 抓取脚本与产物目录：`/Users/steve/Developer/CardAtlas/`（tools/crawl_catalog.mjs；data/catalog.json 正在抓取，约几分钟完成）。
- **抓取结果（2026-12-19 20:12 完成）**：`data/crawl-report.json` 中 `complete=true`、`uniqueCards=12260`、`duplicateIds=0`，7 个分区 fetched==total；`data/catalog.json` 9.4 MB（原始列表字段）。全量统计：payment 9,040（real 4,365 / original 4,675）、transit 2,294、art 334、car-key 278、emoney 277、id 37；出现 92 个地区、716 个发卡机构（3,221 张无机构）、2,508 位作者；累计下载 445,900、点赞 27,108；发布时间 2026-09-23 至 2026-12-19；12,260 张全部具备 w480/w640/w1024/w1536/png 五个变体。
- 列表接口缺 `origin`（非 payment）、`themes`、`network`、`clean`/`layers` 布尔、`tags`、`description`；可用带 filter 的 explore 分区补抓（非 payment origin ~135 页、8 个 theme ~530 页、clean ~103 页、layers ~101 页、featured 1 页、20 个 network ~377 页，合计 ~1,250 页，约 25–40 分钟）。

## 3. 本机环境
- macOS，Xcode 27.2（Build 27B48），Swift 6.4.2，iOS SDK 27.2（iphoneos27.2 / iphonesimulator27.2）。
- 可用模拟器：iPhone 17（已启动）、iPhone 18 Pro、iPhone 18 Pro Max、iPhone Air、iPhone 17e、iPhone Duo、iPad Pro/Air/mini 多款。
- Node v24.18.0，npm 可用；无第三方 Swift 依赖偏好（AGENTS.md：不新增依赖除非确有必要）。
- 用户为中文用户，最终文档与 App 文案以简体中文为主，可做多语言。

## 4. 设计目标与约束
- 原生 iOS App（SwiftUI 优先），个人使用，需在模拟器跑通并截图验收。
- 需要展示全部 12,260 张卡面，浏览要流畅（网格滚动、搜索、筛选、详情）。
- 关键待定：图片内置 vs 远程（App 体积权衡）、部署目标版本（建议 iOS 18+ 兼顾 iOS 26/27 新特性）、App 名称（暂定 CardAtlas / 卡面图鉴）。
- 本轮只交付「整体设计方案 + 实施计划」，不写 App 代码；计划要具体可执行（阶段、产物、验收标准）。
