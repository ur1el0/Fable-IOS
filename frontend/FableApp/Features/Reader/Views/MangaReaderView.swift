import SafariServices
import SwiftUI
import UIKit

enum MangaReaderAccessibilityActions {
    static func chromeControls(isVisible: Bool) -> String {
        isVisible ? "Hide reader controls" : "Show reader controls"
    }

    static let previousPage = "Previous page"
    static let nextPage = "Next page"

    static func pageLabel(_ pageNumber: Int) -> String {
        "Manga page \(pageNumber)"
    }
}

private struct MangaReaderAccessibilityModifier: ViewModifier {
    let isChromeVisible: Bool
    let onToggleChrome: () -> Void
    let onPreviousPage: () -> Void
    let onNextPage: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Manga reader")
            .accessibilityHint("Use reader actions to move between pages or show the reader controls.")
            .accessibilityAction(named: Text(MangaReaderAccessibilityActions.chromeControls(isVisible: isChromeVisible))) {
                onToggleChrome()
            }
            .accessibilityAction(named: Text(MangaReaderAccessibilityActions.previousPage)) {
                onPreviousPage()
            }
            .accessibilityAction(named: Text(MangaReaderAccessibilityActions.nextPage)) {
                onNextPage()
            }
    }
}

public enum MangaReadingMode: String, CaseIterable, Identifiable {
    case webtoon = "Webtoon"
    case paged = "Paging"
    case rightToLeft = "Manga (RTL)"

    public var id: String { rawValue }
    public var iconName: String {
        switch self {
        case .webtoon: return "arrow.up.and.down"
        case .paged: return "arrow.left.and.right"
        case .rightToLeft: return "arrow.right.to.line"
        }
    }
}

public struct MangaReaderView: View {
    @EnvironmentObject var store: StoryStore
    @Environment(\.dismiss) var dismiss

    let story: Story

    @State private var chapters: [Chapter] = []
    @State private var currentChapterIndex: Int = 0
    @State private var currentPageIndex: Int = 0
    @State private var readingMode: MangaReadingMode
    @State private var isChromeVisible: Bool = true
    @State private var isLoading: Bool = false
    @State private var chapterLoadError: String?
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero
    @State private var isShowingChapterSheet: Bool = false
    @State private var isShowingPublisherReader: Bool = false
    @State private var isInvertedColor: Bool = false
    @State private var isRestoringWebtoonScroll: Bool = true
    @State private var webtoonScrollTrigger: Int = 0
    @State private var sessionStartTime: Date = Date()
    @State private var isRefreshingChapterURLs: Bool = false
    @State private var dismissedGapKeys: Set<String> = []
    @State private var panelRefreshEpoch: Int = 0

    private enum ReaderTapZone {
        case left
        case center
        case right
    }

    public init(story: Story) {
        self.story = story
        let defaultMode: MangaReadingMode = story.isManhwaOrWebtoon ? .webtoon : .rightToLeft
        _readingMode = State(initialValue: defaultMode)
    }

    private var currentChapter: Chapter? {
        if chapters.indices.contains(currentChapterIndex) {
            return chapters[currentChapterIndex]
        }
        return nil
    }

    private var externalChapterURL: URL? {
        currentChapter?.externalSourceURL
    }

    private var externalPublisherName: String {
        guard let url = externalChapterURL, let host = url.host?.lowercased() else {
            return "Official Publisher"
        }
        if host.contains("manga-up") {
            return "Manga UP (Square Enix)"
        } else if host.contains("mangaplus") {
            return "MANGA Plus (Shueisha)"
        } else if host.contains("viz.com") {
            return "VIZ Media"
        } else if host.contains("kodansha") {
            return "Kodansha"
        } else if host.contains("webtoons") {
            return "WEBTOON"
        }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    private var activePageUrls: [String] {
        currentChapter?.panelURLs(preferFullQuality: store.preferFullQualityManga) ?? []
    }

    private var hasFullQualityOption: Bool {
        guard let chapter = currentChapter else { return false }
        return !chapter.fullResUrls.isEmpty && !chapter.dataSaverUrls.isEmpty
    }

    private var activeChapterGap: MangaChapterGap? {
        if let gap = MangaChapterGapDetector.gapPreceding(chapterIndex: currentChapterIndex, in: chapters) {
            return gap
        }
        return MangaChapterGapDetector.gapFollowing(chapterIndex: currentChapterIndex, in: chapters)
    }

    private var activeGapPublisherURL: URL? {
        if let currentURL = externalChapterURL { return currentURL }
        if chapters.indices.contains(currentChapterIndex + 1),
           let nextURL = chapters[currentChapterIndex + 1].externalSourceURL {
            return nextURL
        }
        return nil
    }

    private var accessibilityActions: MangaReaderAccessibilityModifier {
        MangaReaderAccessibilityModifier(
            isChromeVisible: isChromeVisible,
            onToggleChrome: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isChromeVisible.toggle()
                }
            },
            onPreviousPage: { backtrackPage() },
            onNextPage: { advancePage() }
        )
    }

    public var body: some View {
        ZStack {
            // High-contrast cinema black background for maximum art pop
            Color.black.ignoresSafeArea()

            // Main Content Area
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(FableTheme.brandPrimary)
                    Text("Loading panels...")
                        .fableFont(size: 13, weight: .medium)
                        .foregroundColor(.gray)
                }
            } else if let chapterLoadError {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .fableFont(size: 28)
                        .foregroundColor(FableTheme.brandPrimary)
                        .accessibilityHidden(true)
                    Text(chapterLoadError)
                        .fableFont(size: 14, weight: .medium)
                        .foregroundColor(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                    Button("Retry") {
                        Task { await loadMangaChapters() }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
            } else if activePageUrls.isEmpty {
                if let externalURL = externalChapterURL {
                    VStack(spacing: 20) {
                        FableImageView(
                            name: story.coverImageUrl,
                            title: story.title,
                            placeholderIcon: "book.pages",
                            contentMode: .fill
                        )
                        .frame(width: 140, height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.6), radius: 16, x: 0, y: 8)

                        VStack(spacing: 8) {
                            Text(currentChapter?.title ?? "Official Chapter")
                                .fableFont(size: 18, weight: .bold)
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)

                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.seal.fill")
                                    .fableFont(size: 12)
                                    .foregroundColor(FableTheme.brandPrimary)
                                Text("Official Licensed Release")
                                    .fableFont(size: 12, weight: .bold)
                                    .foregroundColor(FableTheme.brandPrimary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(FableTheme.brandPrimary.opacity(0.15))
                            .clipShape(Capsule())

                            Text("This chapter is licensed and published by \(externalPublisherName). Open the official release in Fable’s in-app browser.")
                                .fableFont(size: 13)
                                .foregroundColor(.gray)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }

                        Button {
                            isShowingPublisherReader = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "safari.fill")
                                    .fableFont(size: 14, weight: .semibold)
                                Text("Open official release")
                                    .fableFont(size: 14, weight: .bold)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(FableTheme.brandPrimary)
                            .clipShape(Capsule())
                            .shadow(color: FableTheme.brandPrimary.opacity(0.4), radius: 10, x: 0, y: 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open the official release from \(externalPublisherName)")
                        .accessibilityHint("Opens the publisher page in Fable’s in-app browser.")
                    }
                    .padding(.vertical, 40)
                } else {
                    VStack(spacing: 16) {
                        FableImageView(
                            name: story.coverImageUrl,
                            title: story.title,
                            placeholderIcon: "photo.stack",
                            contentMode: .fill
                        )
                        .frame(width: 120, height: 170)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                        )

                        Text("No pages available")
                            .fableFont(size: 16, weight: .bold)
                            .foregroundColor(.white)
                        Text("This manga chapter has no published image panels yet.")
                            .fableFont(size: 13)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            } else {
                GeometryReader { geo in
                    ZStack {
                        Group {
                            if readingMode == .webtoon {
                                // Vertical Webtoon Continuous Scroll (zero-gap seamless strips)
                                ScrollViewReader { scrollProxy in
                                    ScrollView(showsIndicators: false) {
                                        LazyVStack(spacing: 0) {
                                            ForEach(Array(activePageUrls.enumerated()), id: \.offset) { index, urlString in
                                                MangaPageView(
                                                    urlString: urlString,
                                                    pageNumber: index + 1,
                                                    refreshEpoch: panelRefreshEpoch,
                                                    targetWidthPixels: max(1, geo.size.width) * UIScreen.main.scale,
                                                    onRefreshChapterURLs: {
                                                        await refreshCurrentChapterURLs()
                                                    }
                                                )
                                                .id("panel-\(index)")
                                                .onAppear {
                                                    if !isRestoringWebtoonScroll && currentPageIndex != index {
                                                        currentPageIndex = index
                                                    }
                                                }
                                                .onTapGesture(count: 2) {
                                                    toggleDoubleTapZoom(viewportSize: geo.size)
                                                }
                                                .onTapGesture(count: 1) {
                                                    withAnimation(.easeInOut(duration: 0.2)) {
                                                        isChromeVisible.toggle()
                                                    }
                                                }
                                            }
                                        }
                                        .padding(.bottom, 80)
                                    }
                                    .scrollDisabled(zoomScale > 1.05)
                                    .onChange(of: webtoonScrollTrigger) { _, _ in
                                        let targetIndex = min(max(0, currentPageIndex), max(0, activePageUrls.count - 1))
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                            withAnimation(.easeInOut(duration: 0.2)) {
                                                scrollProxy.scrollTo("panel-\(targetIndex)", anchor: .top)
                                            }
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                                isRestoringWebtoonScroll = false
                                            }
                                        }
                                    }
                                }
                            } else {
                                // Horizontal Page Flip (Paging LTR or RTL)
                                TabView(selection: $currentPageIndex) {
                                    ForEach(Array(activePageUrls.enumerated()), id: \.offset) { index, urlString in
                                        MangaPageView(
                                            urlString: urlString,
                                            pageNumber: index + 1,
                                            refreshEpoch: panelRefreshEpoch,
                                            targetWidthPixels: max(1, geo.size.width) * UIScreen.main.scale,
                                            onRefreshChapterURLs: {
                                                await refreshCurrentChapterURLs()
                                            }
                                        )
                                        .tag(index)
                                    }
                                }
                                .tabViewStyle(.page(indexDisplayMode: .never))
                                .environment(\.layoutDirection, readingMode == .rightToLeft ? .rightToLeft : .leftToRight)
                            }
                        }
                        .applyColorInvert(isInvertedColor)
                        .scaleEffect(zoomScale)
                        .offset(panOffset)
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { val in
                                    let nextScale = ComicZoomMath.clampScale(lastZoomScale * val)
                                    zoomScale = nextScale
                                    panOffset = ComicZoomMath.clampPanOffset(
                                        panOffset,
                                        scale: nextScale,
                                        viewportSize: geo.size
                                    )
                                }
                                .onEnded { _ in
                                    lastZoomScale = zoomScale
                                    if zoomScale <= 1.05 {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                            resetZoom()
                                        }
                                    } else {
                                        panOffset = ComicZoomMath.clampPanOffset(
                                            panOffset,
                                            scale: zoomScale,
                                            viewportSize: geo.size
                                        )
                                        lastPanOffset = panOffset
                                    }
                                }
                        )
                        .simultaneousGesture(
                            DragGesture()
                                .onChanged { value in
                                    guard zoomScale > 1.05 else { return }
                                    let candidate = CGSize(
                                        width: lastPanOffset.width + value.translation.width,
                                        height: lastPanOffset.height + value.translation.height
                                    )
                                    panOffset = ComicZoomMath.clampPanOffset(
                                        candidate,
                                        scale: zoomScale,
                                        viewportSize: geo.size
                                    )
                                }
                                .onEnded { _ in
                                    guard zoomScale > 1.05 else { return }
                                    lastPanOffset = panOffset
                                }
                        )

                        // Tachiyomi 3-Zone Tap Navigation Overlay (Active in Paged Modes when unzoomed)
                        if readingMode != .webtoon && zoomScale <= 1.05 {
                            HStack(spacing: 0) {
                                // Left 30% Zone (Prev in LTR; Next in RTL)
                                Color.clear
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        toggleDoubleTapZoom(viewportSize: geo.size)
                                    }
                                    .onTapGesture(count: 1) {
                                        handleTapZone(.left)
                                    }
                                    .frame(width: geo.size.width * 0.30)

                                // Center 40% Zone (Menu Toggle)
                                Color.clear
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        toggleDoubleTapZoom(viewportSize: geo.size)
                                    }
                                    .onTapGesture(count: 1) {
                                        handleTapZone(.center)
                                    }
                                    .frame(width: geo.size.width * 0.40)

                                // Right 30% Zone (Next in LTR; Prev in RTL)
                                Color.clear
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        toggleDoubleTapZoom(viewportSize: geo.size)
                                    }
                                    .onTapGesture(count: 1) {
                                        handleTapZone(.right)
                                    }
                                    .frame(width: geo.size.width * 0.30)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityHidden(true)
                        } else if readingMode != .webtoon && zoomScale > 1.05 {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    toggleDoubleTapZoom(viewportSize: geo.size)
                                }
                                .allowsHitTesting(true)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }

            // Minimalist Overlay Floating Chrome
            if isChromeVisible {
                VStack(spacing: 0) {
                    // Floating Top Navigation Bar
                    HStack(alignment: .center, spacing: 12) {
                        Button(action: {
                            FableHaptics.light()
                            dismiss()
                        }) {
                            Image(systemName: "chevron.left")
                                .fableFont(size: 15, weight: .bold)
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                                .background(Color.white.opacity(0.14))
                                .clipShape(Circle())
                        }
                        .accessibilityLabel("Close manga reader")

                        VStack(alignment: .leading, spacing: 2) {
                            Text(story.title)
                                .fableFont(size: 15, weight: .bold)
                                .foregroundColor(.white)
                                .lineLimit(1)

                            if let chapter = currentChapter {
                                Text(chapter.title.isEmpty ? "Chapter \(chapter.chapterNumber)" : chapter.title)
                                    .fableFont(size: 11, weight: .medium)
                                    .monospacedDigit()
                                    .foregroundColor(.white.opacity(0.7))
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        // Ink Inversion (Night Contrast Filter)
                        Button(action: {
                            if store.hapticFeedback {
                                HapticManager.selection()
                            }
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isInvertedColor.toggle()
                            }
                        }) {
                            Image(systemName: isInvertedColor ? "circle.righthalf.filled.inverse" : "circle.righthalf.filled")
                                .fableFont(size: 13, weight: .bold)
                                .foregroundColor(isInvertedColor ? FableTheme.brandPrimary : .white)
                                .frame(width: 40, height: 40)
                                .background(Color.white.opacity(0.14))
                                .clipShape(Circle())
                        }
                        .accessibilityLabel("Toggle contrast filter")

                        // Mode & Quality Selector Menu (Webtoon / Paging / RTL + Data Saver)
                        Menu {
                            Section("Reading Mode") {
                                ForEach(MangaReadingMode.allCases) { mode in
                                    Button(action: {
                                        if store.hapticFeedback {
                                            HapticManager.selection()
                                        }
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                            readingMode = mode
                                            resetZoom()
                                        }
                                    }) {
                                        HStack {
                                            Label(mode.rawValue, systemImage: mode.iconName)
                                            if readingMode == mode {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }

                            Section("Image Quality") {
                                Button(action: {
                                    store.preferFullQualityManga = false
                                    prefetchPanels(around: currentPageIndex)
                                }) {
                                    Label(
                                        store.preferFullQualityManga ? "Data Saver" : "Data Saver (Active)",
                                        systemImage: store.preferFullQualityManga ? "gauge.with.dots.needle.33percent" : "checkmark"
                                    )
                                }

                                Button(action: {
                                    store.preferFullQualityManga = true
                                    prefetchPanels(around: currentPageIndex)
                                }) {
                                    Label(
                                        store.preferFullQualityManga ? "Full Quality (Active)" : "Full Quality",
                                        systemImage: store.preferFullQualityManga ? "checkmark" : "sparkles.tv"
                                    )
                                }
                                .disabled(!hasFullQualityOption && currentChapter?.fullResUrls.isEmpty == true)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: readingMode.iconName)
                                    .fableFont(size: 11, weight: .bold)
                                Text(readingMode.rawValue)
                                    .fableFont(size: 12, weight: .semibold)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.16))
                            .clipShape(Capsule())
                        }

                        // Chapter List Selector
                        if chapters.count > 1 {
                            Button(action: {
                                if store.hapticFeedback {
                                    HapticManager.selection()
                                }
                                isShowingChapterSheet = true
                            }) {
                                Image(systemName: "list.bullet")
                                    .fableFont(size: 13, weight: .bold)
                                    .foregroundColor(.white)
                                    .frame(width: 38, height: 38)
                                    .background(Color.white.opacity(0.14))
                                    .clipShape(Circle())
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 50)
                    .padding(.bottom, 16)
                    .background(
                        LinearGradient(
                            colors: [Color.black.opacity(0.9), Color.black.opacity(0.4), Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // Chapter-gap advisory banner when source skips chapter numbers
                    if let gap = activeChapterGap {
                        let gapKey = "\(gap.previousChapterNumber)-\(gap.nextChapterNumber)"
                        if !dismissedGapKeys.contains(gapKey) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .fableFont(size: 13)
                                    .foregroundColor(.orange)
                                    .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Chapter Gap Notice")
                                        .fableFont(size: 12, weight: .bold)
                                        .foregroundColor(.white)
                                    Text(gap.message)
                                        .fableFont(size: 11)
                                        .foregroundColor(.white.opacity(0.85))
                                        .fixedSize(horizontal: false, vertical: true)

                                    if activeGapPublisherURL != nil {
                                        Button {
                                            isShowingPublisherReader = true
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "safari")
                                                    .fableFont(size: 10, weight: .semibold)
                                                Text("Check official publisher")
                                                    .fableFont(size: 11, weight: .bold)
                                            }
                                            .foregroundColor(FableTheme.brandPrimary)
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.top, 2)
                                    }
                                }

                                Spacer()

                                Button {
                                    dismissedGapKeys.insert(gapKey)
                                } label: {
                                    Image(systemName: "xmark")
                                        .fableFont(size: 11, weight: .bold)
                                        .foregroundColor(.white.opacity(0.6))
                                        .padding(6)
                                }
                                .accessibilityLabel("Dismiss chapter gap notice")
                            }
                            .padding(12)
                            .background(Color.black.opacity(0.85))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.orange.opacity(0.45), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                        }
                    }

                    Spacer()

                    // Minimalist Bottom Scrubber Chrome
                    VStack(spacing: 12) {
                        // Interactive Page Scrubber Slider (Tachiyomi-style scrubber)
                        if activePageUrls.count > 1 {
                            HStack(spacing: 12) {
                                Text("\(currentPageIndex + 1)")
                                    .fableFont(size: 12, weight: .heavy, design: .monospaced)
                                    .foregroundColor(.white)
                                    .frame(width: 32, alignment: .trailing)

                                Slider(
                                    value: Binding(
                                        get: { Double(currentPageIndex) },
                                        set: { newVal in
                                            let rounded = Int(newVal.rounded())
                                            if rounded != currentPageIndex && activePageUrls.indices.contains(rounded) {
                                                currentPageIndex = rounded
                                                if readingMode == .webtoon {
                                                    triggerWebtoonScroll()
                                                }
                                                if store.hapticFeedback {
                                                    HapticManager.selection()
                                                }
                                            }
                                        }
                                    ),
                                    in: 0...Double(max(1, activePageUrls.count - 1)),
                                    step: 1
                                )
                                .tint(FableTheme.brandPrimary)
                                .accessibilityLabel("Page")
                                .accessibilityValue("Page \(currentPageIndex + 1) of \(activePageUrls.count)")
                                .accessibilityHint("Adjust to move to a page.")

                                Text("\(activePageUrls.count)")
                                    .fableFont(size: 12, weight: .heavy, design: .monospaced)
                                    .foregroundColor(.white.opacity(0.5))
                                    .frame(width: 32, alignment: .leading)
                            }
                            .padding(.horizontal, 24)
                        }

                        HStack {
                            // Prev Chapter
                            Button(action: {
                                if currentChapterIndex > 0 {
                                    if store.hapticFeedback {
                                        HapticManager.impact(style: .light)
                                    }
                                    currentChapterIndex -= 1
                                    currentPageIndex = 0
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "backward.end.fill")
                                        .fableFont(size: 10)
                                    Text("Prev")
                                        .fableFont(size: 12, weight: .semibold)
                                }
                                .foregroundColor(currentChapterIndex > 0 ? .white : .white.opacity(0.3))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(currentChapterIndex > 0 ? 0.12 : 0.04))
                                .clipShape(Capsule())
                            }
                            .disabled(currentChapterIndex == 0)

                            Spacer()

                            // Page Counter or External Release Tag
                            if !activePageUrls.isEmpty {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(FableTheme.brandPrimary)
                                        .frame(width: 5, height: 5)
                                    Text("\(readingMode.rawValue.uppercased()) • \(currentPageIndex + 1) / \(activePageUrls.count)")
                                        .fableFont(size: 11, weight: .heavy)
                                        .monospacedDigit()
                                        .tracking(0.5)
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.65))
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.2), lineWidth: 0.8)
                                )
                                .clipShape(Capsule())
                            } else if externalChapterURL != nil {
                                Text("OFFICIAL RELEASE")
                                    .fableFont(size: 10, weight: .heavy)
                                    .tracking(1.0)
                                    .foregroundColor(FableTheme.brandPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(FableTheme.brandPrimary.opacity(0.18))
                                    .clipShape(Capsule())
                            }

                            Spacer()

                            // Next Chapter
                            Button(action: {
                                if currentChapterIndex < chapters.count - 1 {
                                    if store.hapticFeedback {
                                        HapticManager.impact(style: .light)
                                    }
                                    currentChapterIndex += 1
                                    currentPageIndex = 0
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Text("Next")
                                        .fableFont(size: 12, weight: .semibold)
                                    Image(systemName: "forward.end.fill")
                                        .fableFont(size: 10)
                                }
                                .foregroundColor(currentChapterIndex < chapters.count - 1 ? .white : .white.opacity(0.3))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(currentChapterIndex < chapters.count - 1 ? 0.12 : 0.04))
                                .clipShape(Capsule())
                            }
                            .disabled(currentChapterIndex >= chapters.count - 1)
                        }
                        .padding(.horizontal, 24)
                    }
                    .padding(.bottom, 38)
                    .padding(.top, 18)
                    .background(
                        LinearGradient(
                            colors: [Color.clear, Color.black.opacity(0.5), Color.black.opacity(0.9)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
        .modifier(accessibilityActions)
        .onAppear {
            self.sessionStartTime = Date()
        }
        .onDisappear {
            store.flushPendingMangaProgress()
            let elapsed = Int(Date().timeIntervalSince(sessionStartTime))
            store.logReadingSession(for: story, seconds: elapsed)
        }
        .task {
            await loadMangaChapters()
        }
        .onChange(of: currentChapterIndex) { _, newIndex in
            resetZoom()
            prefetchPanels(around: currentPageIndex)
            persistReadingProgress(chapterIndex: newIndex, pageIndex: currentPageIndex)
            triggerWebtoonScroll()
        }
        .onChange(of: currentPageIndex) { _, newPage in
            prefetchPanels(around: newPage)
            persistReadingProgress(chapterIndex: currentChapterIndex, pageIndex: newPage)
        }
        .onChange(of: store.preferFullQualityManga) { _, _ in
            panelRefreshEpoch += 1
            prefetchPanels(around: currentPageIndex)
        }
        .sheet(isPresented: $isShowingPublisherReader) {
            if let publisherURL = activeGapPublisherURL {
                InAppPublisherBrowser(url: publisherURL)
                    .ignoresSafeArea()
            }
        }
        .onChange(of: readingMode) { _, newMode in
            if newMode == .webtoon {
                triggerWebtoonScroll()
            }
        }
        .sheet(isPresented: $isShowingChapterSheet) {
            NavigationStack {
                List(Array(chapters.enumerated()), id: \.element.id) { index, chap in
                    Button(action: {
                        currentChapterIndex = index
                        currentPageIndex = 0
                        isShowingChapterSheet = false
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chap.title.isEmpty ? "Chapter \(chap.chapterNumber)" : chap.title)
                                    .fableFont(size: 15, weight: index == currentChapterIndex ? .bold : .medium)
                                    .foregroundColor(index == currentChapterIndex ? FableTheme.brandPrimary : FableTheme.textPrimary)
                                if chap.pageUrls.isEmpty, chap.externalSourceURL != nil {
                                    Text("Official Release")
                                        .fableFont(size: 12, weight: .semibold)
                                        .foregroundColor(FableTheme.brandPrimary)
                                } else {
                                    Text("\(chap.pageUrls.count) panels")
                                        .fableFont(size: 12)
                                        .foregroundColor(FableTheme.textMuted)
                                }
                            }
                            Spacer()
                            if index == currentChapterIndex {
                                Image(systemName: "checkmark")
                                    .foregroundColor(FableTheme.brandPrimary)
                            }
                        }
                    }
                }
                .navigationTitle("Chapters")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    @MainActor
    private func handleTapZone(_ zone: ReaderTapZone) {
        switch zone {
        case .left:
            if readingMode == .rightToLeft {
                advancePage()
            } else {
                backtrackPage()
            }
        case .right:
            if readingMode == .rightToLeft {
                backtrackPage()
            } else {
                advancePage()
            }
        case .center:
            if store.hapticFeedback {
                HapticManager.selection()
            }
            withAnimation(.easeInOut(duration: 0.2)) {
                isChromeVisible.toggle()
            }
        }
    }

    @MainActor
    private func advancePage() {
        if currentPageIndex < activePageUrls.count - 1 {
            if store.hapticFeedback {
                HapticManager.impact(style: .light)
            }
            withAnimation(.easeInOut(duration: 0.18)) {
                currentPageIndex += 1
            }
        } else if currentChapterIndex < chapters.count - 1 {
            if store.hapticFeedback {
                HapticManager.impact(style: .medium)
            }
            currentChapterIndex += 1
            currentPageIndex = 0
        }
    }

    @MainActor
    private func backtrackPage() {
        if currentPageIndex > 0 {
            if store.hapticFeedback {
                HapticManager.impact(style: .light)
            }
            withAnimation(.easeInOut(duration: 0.18)) {
                currentPageIndex -= 1
            }
        } else if currentChapterIndex > 0 {
            if store.hapticFeedback {
                HapticManager.impact(style: .medium)
            }
            currentChapterIndex -= 1
            currentPageIndex = 0
        }
    }

    @MainActor
    private func loadMangaChapters() async {
        guard !isLoading else { return }
        let hasReadableChapter = story.chapters?.contains {
            !$0.pageUrls.isEmpty || $0.externalSourceURL != nil
        } ?? false
        if let existing = story.chapters, !existing.isEmpty, hasReadableChapter {
            self.chapters = existing
            restoreSavedChapter()
            prefetchPanels(around: currentPageIndex)
            return
        }
        isLoading = true
        chapterLoadError = nil
        defer { isLoading = false }

        let fetched: [Chapter]
        do {
            fetched = try await store.fetchChapters(for: story)
        } catch {
            chapterLoadError = "Couldn't load chapters. Check your connection and try again."
            return
        }
        if !fetched.isEmpty {
            self.chapters = fetched.sorted(by: { $0.chapterNumber < $1.chapterNumber })
        } else {
            // Synthesize single chapter with story pageUrls if present
            let single = Chapter(
                storyId: story.id,
                chapterNumber: 1,
                title: story.title,
                content: "",
                wordCount: 0,
                pageUrls: []
            )
            self.chapters = [single]
        }
        restoreSavedChapter()
        prefetchPanels(around: currentPageIndex)
    }

    @MainActor
    private func resetZoom() {
        zoomScale = ComicZoomMath.minScale
        lastZoomScale = ComicZoomMath.minScale
        panOffset = .zero
        lastPanOffset = .zero
    }

    @MainActor
    private func toggleDoubleTapZoom(viewportSize: CGSize) {
        let targetScale = ComicZoomMath.toggleDoubleTapZoom(currentScale: zoomScale)
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            zoomScale = targetScale
            lastZoomScale = targetScale
            if targetScale <= 1.05 {
                panOffset = .zero
                lastPanOffset = .zero
            } else {
                panOffset = ComicZoomMath.clampPanOffset(panOffset, scale: targetScale, viewportSize: viewportSize)
                lastPanOffset = panOffset
            }
        }
    }

    @MainActor
    private func refreshCurrentChapterURLs() async {
        guard !isRefreshingChapterURLs, story.sourceProvider == .mangadex else { return }
        isRefreshingChapterURLs = true
        defer { isRefreshingChapterURLs = false }
        let savedChapterId = currentChapter?.id
        let savedChapterNumber = currentChapter?.chapterNumber
        guard let refreshed = try? await store.fetchChapters(for: story), !refreshed.isEmpty else {
            return
        }
        let sorted = refreshed.sorted(by: { $0.chapterNumber < $1.chapterNumber })
        self.chapters = sorted
        if let savedChapterId, let idx = sorted.firstIndex(where: { $0.id == savedChapterId }) {
            self.currentChapterIndex = idx
        } else if let savedChapterNumber, let idx = sorted.firstIndex(where: { $0.chapterNumber == savedChapterNumber }) {
            self.currentChapterIndex = idx
        }
        panelRefreshEpoch += 1
        prefetchPanels(around: currentPageIndex)
    }

    @MainActor
    private func restoreSavedChapter() {
        let progress = store.stories.first(where: { $0.id == story.id }) ?? story
        if let chapterId = progress.lastReadChapterId,
           let savedIndex = chapters.firstIndex(where: { $0.id.uuidString == chapterId }) {
            currentChapterIndex = savedIndex
        } else if let chapterNumber = progress.lastReadChapterNumber,
                  let savedIndex = chapters.firstIndex(where: { $0.chapterNumber == chapterNumber }) {
            currentChapterIndex = savedIndex
        } else {
            currentChapterIndex = 0
        }
        if !chapters.indices.contains(currentChapterIndex) {
            currentChapterIndex = 0
        }
        if progress.currentPage > 1 {
            let restoredPage = progress.currentPage - 1
            if activePageUrls.indices.contains(restoredPage) {
                currentPageIndex = restoredPage
            }
        } else {
            currentPageIndex = 0
        }
        persistReadingProgress(chapterIndex: currentChapterIndex, pageIndex: currentPageIndex)
        triggerWebtoonScroll()
    }

    @MainActor
    private func triggerWebtoonScroll() {
        isRestoringWebtoonScroll = true
        webtoonScrollTrigger += 1
    }

    @MainActor
    private func persistReadingProgress(chapterIndex: Int, pageIndex: Int) {
        guard chapters.indices.contains(chapterIndex) else { return }
        let chapter = chapters[chapterIndex]
        let totalPagesInChap = max(1, activePageUrls.count)
        let pageNumber = min(totalPagesInChap, max(1, pageIndex + 1))

        store.updateMangaProgress(
            for: story.id,
            page: pageNumber,
            totalPages: totalPagesInChap,
            chapterIndex: chapterIndex,
            totalChapters: max(1, chapters.count),
            chapterId: chapter.id.uuidString,
            chapterNumber: chapter.chapterNumber
        )
    }

    @MainActor
    private func prefetchPanels(around pageIndex: Int) {
        let pageList = activePageUrls
        let range = ComicZoomMath.windowedPrefetchRange(
            currentIndex: pageIndex,
            totalCount: pageList.count,
            behind: 2,
            ahead: 4
        )
        let urls = range.compactMap { index -> URL? in
            guard pageList.indices.contains(index),
                  let url = URL(string: pageList[index]),
                  url.scheme?.lowercased() == "https" else {
                return nil
            }
            return url
        }

        guard !urls.isEmpty else {
            return
        }

        Task { @MainActor in
            await DiskImageCache.shared.prefetch(urls: urls)
        }
    }
}

@MainActor
private struct MangaPageView: View {
    let urlString: String
    let pageNumber: Int
    let refreshEpoch: Int
    let targetWidthPixels: CGFloat
    let onRefreshChapterURLs: () async -> Void

    private static let maxManualRetries = 3
    @State private var retryCount: Int = 0
    @State private var loadFailed: Bool = false
    @State private var isRetrying: Bool = false

    private var imageURL: URL? {
        guard let url = URL(string: urlString) else {
            return nil
        }
        if LocalCBZGuard.isLocalComicFileURL(url) {
            return url
        }
        if PublicHTTPSURLPolicy.allows(url) {
            return url
        }
        return nil
    }

    private var reloadIdentity: String {
        "\(urlString)#e=\(refreshEpoch)#r=\(retryCount)"
    }

    var body: some View {
        ZStack {
            Color.black

            if let imageURL, !loadFailed {
                FableRemoteImageView(
                    url: imageURL,
                    contentMode: .fit,
                    targetWidthPixels: targetWidthPixels,
                    onLoadResult: { succeeded in
                        isRetrying = false
                        loadFailed = !succeeded
                    }
                ) {
                    loadingPlaceholder
                }
                .id(reloadIdentity)
                .frame(maxWidth: .infinity)
                .clipped()
            } else {
                unavailablePlaceholder
            }
        }
        .clipped()
        .accessibilityElement(children: loadFailed ? .contain : .ignore)
        .accessibilityLabel(MangaReaderAccessibilityActions.pageLabel(pageNumber))
        .accessibilityAddTraits(.isImage)
    }

    private var loadingPlaceholder: some View {
        VStack(spacing: 8) {
            ProgressView()
                .tint(FableTheme.brandPrimary)
            Text("Loading panel \(pageNumber)...")
                .fableFont(size: 11)
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }

    private var unavailablePlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.badge.exclamationmark")
                .fableFont(size: 28)
                .foregroundColor(.gray)
            Text("Panel \(pageNumber) unavailable")
                .fableFont(size: 12, weight: .semibold)
                .foregroundColor(.white.opacity(0.8))

            if retryCount < Self.maxManualRetries {
                Button {
                    guard !isRetrying else { return }
                    isRetrying = true
                    loadFailed = false
                    retryCount += 1
                    if retryCount >= 2 {
                        Task {
                            await onRefreshChapterURLs()
                            isRetrying = false
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                            .fableFont(size: 11, weight: .bold)
                        Text(retryCount == 0 ? "Retry" : "Retry (\(retryCount)/\(Self.maxManualRetries))")
                            .fableFont(size: 12, weight: .bold)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(FableTheme.brandPrimary)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Retry loading panel \(pageNumber)")
            } else {
                Button {
                    Task {
                        isRetrying = true
                        await onRefreshChapterURLs()
                        retryCount = 0
                        loadFailed = false
                        isRetrying = false
                    }
                } label: {
                    Text("Refresh chapter link")
                        .fableFont(size: 12, weight: .bold)
                        .foregroundColor(FableTheme.brandPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(FableTheme.brandPrimary.opacity(0.18))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}

private extension View {
    @ViewBuilder
    func applyColorInvert(_ active: Bool) -> some View {
        if active {
            self.colorInvert()
        } else {
            self
        }
    }
}

private struct InAppPublisherBrowser: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let browser = SFSafariViewController(url: url)
        browser.dismissButtonStyle = .done
        return browser
    }

    func updateUIViewController(_ browser: SFSafariViewController, context: Context) {}
}

