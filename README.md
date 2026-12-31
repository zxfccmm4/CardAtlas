<div align="center">

<img src="docs/assets/icon.png" width="112" height="112" alt="CardAtlas app icon" />

# CardAtlas

**Explore 13,194 Apple Wallet card designs — and skin your own Wallet passes natively on iOS.**

[![Release](https://img.shields.io/github/v/release/zxfccmm4/CardAtlas?style=flat-square&color=175E83&label=release)](https://github.com/zxfccmm4/CardAtlas/releases)
[![iOS 18.0+](https://img.shields.io/badge/iOS-18.0%2B-175E83?style=flat-square&logo=apple&logoColor=white)](https://github.com/zxfccmm4/CardAtlas/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Catalog](https://img.shields.io/badge/catalog-13%2C194_cards-2C6E49?style=flat-square)](#catalog-snapshot)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0--or--later-4A5568?style=flat-square)](LICENSE)

**English** · [简体中文](README.zh-CN.md)

[Features](#features) · [Screenshots](#screenshots) · [Download](#download--install) · [Build](#build-from-source) · [Releases](#automated-releases) · [Credits](#acknowledgements)

</div>

---

CardAtlas is a native **SwiftUI** app crafted with **Swift 6 strict concurrency** and zero external Swift package dependencies. It combines a searchable archive of **13,194** Apple Wallet card designs from [cardart.cc](https://cardart.cc/explore) and [Cardentify](https://cards.no2.ac/) with an embedded **WQ Files** (`worse_query` + `hotd0g` fallback) engine so you can write any catalog card or Photos image straight onto your installed Wallet passes — with automatic backups and one-tap restore.

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>Wallet Card Skinning</strong><br/>
      Scan installed passes in <code>/private/var/mobile/Library/Passes/Cards</code>, write any catalog design or Photos image via a full-screen <code>1536×969</code> cropper, and restore originals anytime from automatic backups.
    </td>
    <td width="50%" valign="top">
      <strong>Interactive Deck &amp; Flat List</strong><br/>
      Browse Wallet passes in an Apple Wallet-inspired overlapping stack with spatial card flight, pull-down-to-fold gestures, and layered haptics — or toggle to a flat list view.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Optical Card Stage</strong><br/>
      Inspect designs across <em>Display</em>, <em>Wallet</em>, and <em>Original</em> views with drag &amp; gyroscope-driven Gloss, Holo, and Metal shaders, clean-artwork toggles, similar-card suggestions, and author pages.
    </td>
    <td width="50%" valign="top">
      <strong>Fluid Navigation &amp; Soft Blur</strong><br/>
      Restored iOS 26-style soft progressive blur under Discover, Explore, and Wallet headers, a naturally scrolling category bar in Explore, and unified iOS 18 native zoom transitions.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Multi-Facet Search &amp; Collections</strong><br/>
      150 ms debounced search across CJK, Latin prefixes, diacritics, <code>@authors</code>, issuers, regions, and themes; persistent SwiftData favorites, 2×2 cover albums, and 200-item history.
    </td>
    <td width="50%" valign="top">
      <strong>Performance &amp; Accessibility</strong><br/>
      96 MB memory + 512 MB LRU disk cache with ImageIO downsampling, concurrency gating (6), and host fallback. Localized in 5 languages with VoiceOver actions, Dynamic Type (AX5), and Reduce Motion.
    </td>
  </tr>
</table>

## Screenshots

<table align="center">
  <tr>
    <td align="center"><img src="docs/screenshots/02-discover.png" width="180" alt="Discover" /><br/><sub><b>Discover</b></sub></td>
    <td align="center"><img src="docs/screenshots/03-explore.png" width="180" alt="Explore" /><br/><sub><b>Explore</b></sub></td>
    <td align="center"><img src="docs/screenshots/11-detail-wallet.png" width="180" alt="Wallet Preview" /><br/><sub><b>Wallet Preview</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/12-detail-holo.png" width="180" alt="Holo Optics" /><br/><sub><b>Holo Optics</b></sub></td>
    <td align="center"><img src="docs/screenshots/28-dark-discover.png" width="180" alt="Dark Discover" /><br/><sub><b>Dark Mode · Discover</b></sub></td>
    <td align="center"><img src="docs/screenshots/32-dark-wallet.png" width="180" alt="Dark Wallet" /><br/><sub><b>Dark Mode · Wallet</b></sub></td>
  </tr>
</table>

## Catalog Snapshot

Bundled offline catalog (`CardAtlas/Resources/catalog.json`, 2.7 MB, snapshot date `2026-12-19`):

| Metric | Count | Breakdown |
| :--- | ---: | :--- |
| **Total Cards** | **13,194** | [cardart.cc](https://cardart.cc/explore) **12,260** · [Cardentify](https://cards.no2.ac/) **934** |
| **Card Types** | **6** | Payment `9,974` · Transit `2,294` · Art `334` · Car Key `278` · E-Money `277` · ID `37` |
| **Taxonomy** | — | `206` regions · `21` networks · `12` themes · `774` issuers |
| **Special Variants** | — | `2,455` clean artwork · `2,409` layered · `18` featured |
| **Languages** | **5** | English · 简体中文 · 繁體中文 · 日本語 · 한국어 |

## Download & Install

Every version tag (`v*`) automatically publishes **arm64** packages to **[GitHub Releases](https://github.com/zxfccmm4/CardAtlas/releases)**:

| Package | Signing | Best For |
| :--- | :--- | :--- |
| **`CardAtlas-unsigned.ipa`** | Unsigned (no `_CodeSignature`) | Signing with your own certificate or preferred signing tool |
| **`CardAtlas.ipa`** | Ad-hoc + App Group (`group.com.cardatlas.app`) | SideStore / AltStore (`worse_query` + `hotd0g` fallback) |
| **`CardAtlas-hotd0g-only.ipa`** | Ad-hoc (no App Group) | `hotd0g` fallback only |
| **`CardAtlas-trollstore.tipa`** | Ad-hoc (no-sandbox entitlements) | TrollStore direct file access |
| `SHA256SUMS.txt` · `BUILD-INFO.txt` | — | Verification checksums and build metadata |

> [!NOTE]
> On **iOS 26+**, `worse_query` requires your signer to preserve an App Group entitlement. On **iOS 15–18** and **iOS 27.3 beta 2+**, CardAtlas automatically falls back to `hotd0g`.

> [!IMPORTANT]
> **When self-signing `CardAtlas-unsigned.ipa`**, keep `CFBundleIdentifier` in `Info.plist` **identical to your provisioning profile's `application-identifier`** (without the Team ID prefix). Otherwise `siriactionsd` rejects `hotd0g` with `NSCocoaErrorDomain (4097)` and Wallet cards cannot be read. (Changing the Bundle ID installs it as a separate app, so export any backups first.)

> [!TIP]
> Automatic original-artwork backups are created before skinning a pass — you can inspect or restore them anytime from the **Wallet** tab.

## Build from Source

Requires **macOS**, **Xcode 26+** (or 27.2), **Swift 6**, and **[XcodeGen](https://github.com/yonaskolb/XcodeGen)**.

```bash
# Generate CardAtlas.xcodeproj from project.yml
xcodegen generate --spec project.yml

# Run unit & UI smoke tests on Simulator
xcodebuild test \
  -project CardAtlas.xcodeproj \
  -scheme CardAtlas \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build

# Package unsigned & sideloadable arm64 IPAs into dist/
./Scripts/build_ipa.sh

# Optionally override marketing version & build number
CARDATLAS_MARKETING_VERSION=1.1.0 CARDATLAS_BUILD_NUMBER=2 ./Scripts/build_ipa.sh
```

## Automated Releases

[`.github/workflows/release.yml`](.github/workflows/release.yml) runs on `macos-latest`, executes `./Scripts/build_ipa.sh`, and attaches `CardAtlas-unsigned.ipa` plus all sideloading variants and checksums to a new GitHub Release whenever a `v*` tag is pushed:

```bash
git tag -a v1.1.0 -m "CardAtlas v1.1.0"
git push origin v1.1.0
```

You can also launch a manual build or dry-run from **Actions → Release Unsigned IPA** (`workflow_dispatch`).

<details>
<summary><b>Project Structure</b></summary>

```text
project.yml                         XcodeGen specification (.xcodeproj is generated)
Scripts/build_ipa.sh                Builds unsigned + sideloadable arm64 IPAs into dist/
.github/workflows/release.yml       Automated Release build & unsigned IPA publishing
Vendor/WQAccess/                    Unmodified WQ Files 0.9.75 subset (GPL-3.0-or-later)
CardAtlas/
  App/                              CardAtlasApp, AppModel, AppRouter (routes & deep links)
  Models/                           Card, Catalog, CardQuery
  Data/                             CatalogStore, SearchIndex, Persistence (SwiftData), UserDataStore
  Services/                         Image pipeline, CardActions, Services/Wallet/ skinning engine
  DesignSystem/                     Theme, soft blur modifiers, CardAspect, Motion, RemoteCardImage
  Features/                         Root, Home, Discover, Explore, Search, CardDetail, Wallet,
                                    Wander, Favorites, Author, Onboarding, Settings
  Resources/                        catalog.json (2.7 MB), Localizable.xcstrings (5 languages), Assets
CardAtlasTests/                     Unit tests (Catalog, Search, Query, Cache, Motion, Wallet)
CardAtlasUITests/                   UI smoke tests
tools/                              Node.js / Python catalog crawling & build scripts
docs/                               Design docs, screenshots, and README assets
```

</details>

<details>
<summary><b>Data Pipeline (<code>tools/</code>)</b></summary>

```bash
node tools/crawl_catalog.mjs        # Cursor crawl across base partitions
node tools/crawl_enrich.mjs         # Backfill themes / layers / origin / network
node tools/build_catalog.mjs        # Normalize & validate -> CardAtlas/Resources/catalog.json
node tools/download_images.mjs      # Optional local w640 image mirror (git-ignored)
```

</details>

<details>
<summary><b>Debug Deep Links (<code>cardatlas://</code>)</b></summary>

Pass `-deeplink <url>` at launch or open directly via URL scheme:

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

## Acknowledgements

CardAtlas embeds GPL-3.0-or-later code from **WQ Files** and is released under **GPL-3.0-or-later** — see [`LICENSE`](LICENSE) and [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

| Project | Author | Role |
| :--- | :--- | :--- |
| **[AirCard for iOS](https://github.com/missuo/aircard-ios)** | missuo | Wallet card detection, artwork writing, cache clearing & backup restoration reference |
| **[hotd0g](https://github.com/lostfnm/hotd0g)** | Simon Münch (lostfnm) | Sandbox escape for iOS 15.0 – 27.3 (RC) |
| **[worse_query](https://github.com/forcequitOS/worse_query)** | Taj C (forcequit) | App Group token technique |
| **[WQ Files](https://github.com/kolbicz/WQFiles)** | kolbicz | Embedded sandbox-access layer (`Vendor/WQAccess/`) |
| **[SimLink](https://github.com/missuo/SimLink)** | missuo | iOS integration, app structure & build pipeline reference |
| **[cardart.cc](https://cardart.cc/explore)** · **[Cardentify](https://cards.no2.ac/)** | Community | Card metadata & artwork sources |

---

<div align="center">

Licensed under **[GPL-3.0-or-later](LICENSE)** · © 2026 CardAtlas

<sub>All card artwork and trademarks belong to their respective issuers, creators, and upstream sources.<br/>Apple, iPhone, iOS, Apple Pay, and Apple Wallet are trademarks of Apple Inc. Not affiliated with or endorsed by Apple.</sub>

</div>
