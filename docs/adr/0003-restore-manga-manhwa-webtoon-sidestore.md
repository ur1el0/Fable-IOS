# ADR 0003: Restoring Manga, Manhwa, and Webtoon for Personal SideStore Builds

- **Status:** Accepted
- **Date:** 2026-12-31
- **Updates:** [ADR 0002](0002-ios-open-source-literature-focus-and-manga-feature-flag.md)

## Context

ADR 0002 disabled manga across Fable iOS using a hardcoded compile-time constant (`StoryStore.isMangaEnabled = false`) to keep public App Store builds compliant with Guideline 5.2 and avoid surfacing titles with MangaDex chapter gaps.

However, for **personal SideStore sideloaded builds** and offline reading, the graphic reader engine (`MangaReaderView`), MangaDex proxy endpoints (`backend/api/v1/endpoints/manga.py`), and SwiftData models remain valuable—especially with the hardened backend security fixes synced from `fable-api-hf` (`3907059`), chapter-gap advisory banners with official publisher handoff, low-bandwidth Data Saver windowed prefetch, memory-safe webtoon downsampling, and offline `.cbz` archive import.

## Decision

1. Replace the hardcoded `StoryStore.isMangaEnabled = false` constant with a **two-layer configurable toggle**:
   - **Build-time flag:** `FABLE_ENABLE_MANGA` in `FableApp-Info.plist` / Xcode build settings (defaults to `true` for personal SideStore builds; App Store distribution targets can set `FABLE_ENABLE_MANGA = NO`).
   - **Runtime user setting:** A user-facing **Show Manga, Manhwa & Webtoon** toggle in `SettingsView` (persisted in `UserDefaults`, only surfaced when the build permits manga).
2. Restore format segmentation across discovery and library views (`All`, `Prose`, `Manga`, `Manhwa / Webtoon`) with format badges (`MANGA`, `MANHWA`, `WEBTOON`) derived from `originalLanguage` (`ko`/`zh` default to vertical-strip Webtoon mode; `ja` defaults to RTL Manga mode).
3. Surface transparent chapter-gap notices (`MangaChapterGapDetector`) with `SFSafariViewController` links to official licensed releases whenever `externalSourceURL` is available.
4. Support **offline local `.cbz` comic archive import** (`LocalCBZImporter`) with strict security guards (zip-slip rejection, symlink rejection, max entry count, max uncompressed size, allowed image extensions only) so readers can read legally owned archives with zero connectivity.

## Consequences

- **Positive:** Personal SideStore builds get full Manga / Manhwa / Webtoon discovery, RTL & Webtoon reading modes, pinch/double-tap zoom, Data Saver / Full Quality toggle, per-panel retry, and offline `.cbz` reading.
- **Positive:** App Store builds remain strictly compliant simply by setting `FABLE_ENABLE_MANGA = NO` at build time—no code deletion required.
- **Positive:** Upstream MangaDex SSRF/ID/quoting protections and deterministic `UUIDv5(MANGA_NAMESPACE, ...)` alignment prevent security bugs and duplicate SwiftData records.
- **Trade-off:** Upstream MangaDex titles can still have licensed chapter gaps; mitigated via explicit in-reader gap banners and official publisher handoff links.
