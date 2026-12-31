# CardAtlas

English | [简体中文](README.zh-CN.md)

A native SwiftUI iOS app for exploring **13,194** Apple Wallet card designs — and writing custom artwork directly to your installed Apple Wallet passes via **WQ Files** (`worse_query` + `hotd0g` fallback).

Built with **Swift 6 strict concurrency**, zero external Swift package dependencies, and targeting **iOS 18.0+**. Open-sourced under **GPL-3.0-or-later**.

---

## Highlights

- **13,194 Card Designs Across Two Sources** — **12,260** from [cardart.cc](https://cardart.cc/explore) and **934** from [Cardentify](https://cards.no2.ac/) (`2026-12-19` snapshot), covering `payment` (9,974), `transit` (2,294), `art` (334), `car-key` (278), `emoney` (277), and `id` (37) across 206 regions, 21 networks, 12 themes, and 774 issuers (`2,455` clean, `2,409` layered, `18` featured).
- **Apple Wallet Card Skinning** — Scan installed passes in `/private/var/mobile/Library/Passes/Cards` via embedded WQ Files (`worse_query` using App Group when available, `hotd0g` fallback on iOS 15–18 and iOS 27.3 beta 2+). Apply any catalog card or Photos image (with a full-screen 1536×969 cropper) directly to a pass, with automatic original backups and one-tap restore.
- **Interactive Wallet Stack & Flat List** — Browse Wallet passes in an Apple Wallet-inspired overlapping deck featuring spatial card flight, pull-down-to-fold gestures, and two-stage haptics, or switch to a flat list anytime.
- **Optical Card Detail & Immersive View** — Switch between Display, Wallet, and Original views with gyroscope/drag-driven Gloss, Holo, and Metal effects, clean-artwork toggles, local similarity recommendations, author pages, and native iOS 18 zoom transitions.
- **Soft Progressive Blur & Fluid Navigation** — Restored iOS 26-style soft progressive blur under Discover, Explore, and Wallet headers; Explore's category bar scrolls smoothly with the card grid.
- **Favorites, Albums & History** — Persistent SwiftData collections with custom 2×2 album covers, rename/delete/batch edit, and up to 200 recently viewed entries.
- **5-Language Localization & Accessibility** — English, Simplified Chinese, Traditional Chinese, Japanese, and Korean; VoiceOver custom actions, Dynamic Type up to AX5, and Reduce Motion support.
- **High-Performance Image Pipeline** — 96 MB memory cache + 512 MB LRU disk cache, concurrency throttling (6), ImageIO downsampling (`w480`/`w640`/`w1024`/`w1536`), prefetching/cancellation, and host fallback.

## Screenshots

| Discover | Explore | Wallet Preview | Holo Optics | Dark Discover | Dark Wallet |
| :---: | :---: | :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/02-discover.png" width="140"> | <img src="docs/screenshots/03-explore.png" width="140"> | <img src="docs/screenshots/11-detail-wallet.png" width="140"> | <img src="docs/screenshots/12-detail-holo.png" width="140"> | <img src="docs/screenshots/28-dark-discover.png" width="140"> | <img src="docs/screenshots/32-dark-wallet.png" width="140"> |

## Installation & Releases

Pre-built **arm64** packages are automatically published on [GitHub Releases](https://github.com/zxfccmm4/CardAtlas/releases) whenever a version tag (`v*`) is pushed:

| Artifact | Signing | Purpose |
| --- | --- | --- |
| `CardAtlas-unsigned.ipa` | Raw unsigned (no `_CodeSignature`) | Sign with your own certificate / signing tool |
| `CardAtlas.ipa` | Ad-hoc + App Group (`group.com.cardatlas.app`) | SideStore / AltStore (`worse_query` + `hotd0g` fallback) |
| `CardAtlas-hotd0g-only.ipa` | Ad-hoc (no App Group) | `hotd0g` fallback only |
| `CardAtlas-trollstore.tipa` | Ad-hoc (no-sandbox entitlements) | TrollStore direct file access |
| `SHA256SUMS.txt` · `BUILD-INFO.txt` | — | Checksums and build metadata |

> **Compatibility note**: On iOS 26+, `worse_query` requires an App Group entitlement preserved by your signer. On iOS 15–18 and iOS 27.3 beta 2+, CardAtlas falls back to `hotd0g` automatically. Always keep automatic backups enabled before modifying Wallet passes.

## Build from Source

Requirements: macOS with Xcode 26+ (or 27.2), Swift 6, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
# Generate the Xcode project from project.yml
xcodegen generate --spec project.yml

# Build and run unit + UI smoke tests on Simulator
xcodebuild test \
  -project CardAtlas.xcodeproj \
  -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build

# Build all unsigned / ad-hoc sideloading IPAs into dist/
./Scripts/build_ipa.sh

# Optionally override marketing version / build number
CARDATLAS_MARKETING_VERSION=1.1.0 CARDATLAS_BUILD_NUMBER=2 ./Scripts/build_ipa.sh
```

## Automated Releases (GitHub Actions)

[`.github/workflows/release.yml`](.github/workflows/release.yml) builds the Release `arm64` artifacts on `macos-latest` and publishes a GitHub Release automatically when you push a version tag:

```bash
git tag v1.1.0
git push origin v1.1.0
```

You can also trigger the workflow manually from the **Actions** tab via `workflow_dispatch` with an optional version string and `create_release` toggle.

## Project Structure

```text
project.yml                         XcodeGen specification (.xcodeproj is generated)
Scripts/build_ipa.sh                Builds unsigned + sideloadable arm64 IPAs into dist/
.github/workflows/release.yml       Automated Release build & unsigned IPA publishing
Vendor/WQAccess/                    Unmodified WQ Files 0.9.75 subset (GPL-3.0-or-later)
CardAtlas/
  App/                              CardAtlasApp, AppModel, AppRouter (routes & deep links)
  Models/                           Card, Catalog, CardQuery
  Data/                             CatalogStore, SearchIndex, Persistence (SwiftData), UserDataStore
  Services/                         Image pipeline, CardActions, and Services/Wallet/ skinning engine
  DesignSystem/                     Theme, soft blur modifiers, CardAspect, Motion, RemoteCardImage
  Features/                         Root, Home, Discover, Explore, Search, CardDetail, Wallet,
                                    Wander, Favorites, Author, Onboarding, Settings
  Resources/                        catalog.json (2.7 MB), Localizable.xcstrings (5 languages), Assets
CardAtlasTests/                     Unit tests (Catalog, Search, Query, Cache, Motion, Wallet)
CardAtlasUITests/                   UI smoke tests
tools/                              Node.js / Python catalog crawling & build scripts
docs/                               Design plan, findings, proposals, and screenshots
```

## Data Pipeline (`tools/`)

```bash
node tools/crawl_catalog.mjs        # Cursor crawl across base partitions
node tools/crawl_enrich.mjs         # Backfill themes / layers / origin / network
node tools/build_catalog.mjs        # Normalize & validate -> CardAtlas/Resources/catalog.json
node tools/download_images.mjs      # Optional local w640 image mirror (git-ignored)
```

## Debug Deep Links

Launch with `-deeplink <url>` or open via `cardatlas://`:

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

## Acknowledgements & Credits

This app embeds GPL-3.0-or-later code from **WQ Files** and is released under **GPL-3.0-or-later** — see [`LICENSE`](LICENSE) and [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

- **[AirCard for iOS](https://github.com/missuo/aircard-ios)** by missuo — Wallet card detection, artwork writing, cache clearing, and backup restoration reference.
- **[hotd0g](https://github.com/lostfnm/hotd0g)** by Simon Münch (lostfnm) — sandbox escape for iOS 15.0 to 27.3 (RC).
- **[worse_query](https://github.com/forcequitOS/worse_query)** by Taj C (forcequit) — App Group token technique.
- **[WQ Files](https://github.com/kolbicz/WQFiles)** by kolbicz — embedded sandbox-access layer (`Vendor/WQAccess/`).
- **[SimLink](https://github.com/missuo/SimLink)** by missuo — iOS integration, app structure, and build pipeline reference.
- Card metadata & artwork sources: [cardart.cc](https://cardart.cc/explore) and [Cardentify](https://cards.no2.ac/).

## License & Disclaimer

CardAtlas is licensed under the **GNU General Public License v3.0 or later** ([`LICENSE`](LICENSE)).

All card artwork and trademarks remain the property of their respective issuers, creators, and upstream sources. Apple, iPhone, iOS, Apple Pay, and Apple Wallet are trademarks of Apple Inc. This project is not affiliated with or endorsed by Apple.
