import SwiftUI
import UniformTypeIdentifiers

public struct LibraryView: View {
    @EnvironmentObject var store: StoryStore
    @ObservedObject private var auth = AuthManager.shared
    
    @State private var selectedFilter: String = "All"
    @State private var selectedStoryToRead: Story?
    @State private var isShowingProfileSheet: Bool = false
    @State private var isShowingCBZImporter: Bool = false
    @State private var cbzImportAlertMessage: String?
    
    private var mangaActive: Bool {
        StoryStore.isMangaBuildPermitted && store.isMangaToggleEnabled
    }

    private var cbzContentTypes: [UTType] {
        var types: [UTType] = [.zip]
        if let cbzType = UTType(filenameExtension: "cbz") {
            types.insert(cbzType, at: 0)
        }
        return types
    }

    var filterCategories: [String] {
        var base: [String] = ["All", "Prose"]
        if mangaActive {
            base.append("Manga")
            base.append("Manhwa / Webtoon")
        }
        let extraGenres = store.genres.map(\.name).filter { name in
            let lower = name.lowercased()
            if lower == "all" || lower == "prose" || lower == "manga" || lower == "manhwa" || lower == "webtoon" {
                return false
            }
            return true
        }
        return base + extraGenres
    }
    
    var filteredRecentStories: [Story] {
        let validStories = store.stories.filter { story in
            if PersistenceService.legacyDemoStoryIds.contains(story.id) { return false }
            if !mangaActive && story.isGraphicContent {
                return false
            }
            return true
        }

        if (selectedFilter == "Manga" || selectedFilter == "Manhwa / Webtoon") && mangaActive {
            let comicStories = validStories.filter { store.storyMatchesCategory($0, category: selectedFilter) }
            var seen = Set<String>()
            var uniqueComics: [Story] = []
            for item in comicStories {
                let key = item.providerId ?? item.id.uuidString
                if !seen.contains(key) {
                    seen.insert(key)
                    uniqueComics.append(item)
                }
            }
            return uniqueComics.sorted { first, second in
                let firstDirect = (first.badgeText == "DIRECT PANELS" || first.badgeText == "LOCAL CBZ") ? 1 : 0
                let secondDirect = (second.badgeText == "DIRECT PANELS" || second.badgeText == "LOCAL CBZ") ? 1 : 0
                if firstDirect != secondDirect {
                    return firstDirect > secondDirect
                }
                return false
            }
        }
        if selectedFilter == "All" {
            return validStories
        } else {
            return validStories.filter { store.storyMatchesCategory($0, category: selectedFilter) }
        }
    }

    private var visibleRecentGutenbergStories: [Story] {
        store.recentGutenbergStories.filter { story in
            !PersistenceService.legacyDemoStoryIds.contains(story.id)
                && (selectedFilter == "All" || store.storyMatchesCategory(story, category: selectedFilter))
        }
    }

    private var visiblePopularGutenbergStories: [Story] {
        store.popularGutenbergStories.filter { story in
            !PersistenceService.legacyDemoStoryIds.contains(story.id)
                && (selectedFilter == "All" || store.storyMatchesCategory(story, category: selectedFilter))
        }
    }

    private var visibleStandardEbooksStories: [Story] {
        let base = store.standardEbooksStories.isEmpty
            ? store.stories.filter { $0.sourceProvider == .standardEbooks }
            : store.standardEbooksStories
        return base.filter { story in
            !PersistenceService.legacyDemoStoryIds.contains(story.id)
                && (selectedFilter == "All" || store.storyMatchesCategory(story, category: selectedFilter))
        }
    }
    
    public init() {}
    
    public var body: some View {
        NavigationStack {
            ZStack {
                FableTheme.background.ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        // Header Date, Title & Profile Avatar
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text("DISCOVER")
                                        .fableFont(size: 11, weight: .bold)
                                        .tracking(1.4)
                                        .foregroundColor(FableTheme.brandPrimary)
                                    
                                    // Live Cloud Connectivity Pill
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(store.isBackendReachable ? Color.green : Color.orange)
                                            .frame(width: 6, height: 6)
                                        Text(store.isBackendReachable ? "Live Cloud" : "Offline Cache")
                                            .fableFont(size: 9, weight: .bold)
                                            .foregroundColor(store.isBackendReachable ? Color.green : Color.orange)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((store.isBackendReachable ? Color.green : Color.orange).opacity(0.12))
                                    .clipShape(Capsule())
                                }
                                
                                Text("Library")
                                    .fableFont(size: 32, weight: .black, design: .default)
                                    .foregroundColor(FableTheme.textPrimary)
                            }
                            
                            Spacer()

                            if mangaActive {
                                Button(action: {
                                    FableHaptics.light()
                                    isShowingCBZImporter = true
                                }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "doc.badge.plus")
                                            .fableFont(size: 12, weight: .semibold)
                                        Text("Import .cbz")
                                            .fableFont(size: 11, weight: .bold)
                                    }
                                    .foregroundColor(FableTheme.brandPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(FableTheme.brandPrimary.opacity(0.12))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Import local CBZ comic archive")
                            }
                            
                            Button(action: {
                                isShowingProfileSheet = true
                            }) {
                                FableImageView(name: auth.currentSession?.avatarName, placeholderIcon: "person.crop.circle")
                                    .frame(width: 40, height: 40)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(FableTheme.divider, lineWidth: 1.5))
                                    .shadow(color: Color.black.opacity(0.06), radius: 4, y: 2)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

                        ProviderCatalogStatusView()
                        
                        // Category Filter Pills
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(filterCategories, id: \.self) { cat in
                                    Button(action: {
                                        FableHaptics.selection()
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                            selectedFilter = cat
                                        }
                                    }) {
                                        Text(cat)
                                            .fableFont(size: 13, weight: selectedFilter == cat ? .semibold : .medium)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 8)
                                            .background(selectedFilter == cat ? FableTheme.brandPrimary : FableTheme.surfaceVariant)
                                            .foregroundColor(selectedFilter == cat ? .white : FableTheme.textPrimary)
                                            .clipShape(Capsule())
                                            .shadow(color: selectedFilter == cat ? FableTheme.brandPrimary.opacity(0.25) : Color.clear, radius: 4, y: 2)
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 4)
                        }
                        .zIndex(2)
                        
                        if store.stories.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "books.vertical")
                                    .fableFont(size: 32)
                                    .foregroundColor(FableTheme.textMuted)
                                Text("Your library is empty")
                                    .fableFont(size: 18, weight: .semibold)
                                    .foregroundColor(FableTheme.textPrimary)
                                Text(store.isBackendReachable
                                     ? "No titles are available from the live catalog yet."
                                     : "Connect to the catalog to discover books. Previously saved books will remain available offline.")
                                    .fableFont(size: 14)
                                    .multilineTextAlignment(.center)
                                    .foregroundColor(FableTheme.textMuted)
                                Button("Retry catalog sync") {
                                    Task { await store.syncWithCloudBackend() }
                                }
                                .fableFont(size: 14, weight: .semibold)
                                .foregroundColor(FableTheme.brandPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(24)
                            .background(FableTheme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.horizontal, 20)
                        }

                        // Featured Hero Card
                        if let featuredStory = (selectedFilter == "All" ? (filteredRecentStories.first(where: { $0.isTaleOfTheDay }) ?? filteredRecentStories.first) : filteredRecentStories.first) {
                            VStack(alignment: .leading, spacing: 0) {
                                ZStack(alignment: .top) {
                                    Button {
                                        selectedStoryToRead = featuredStory
                                    } label: {
                                        ZStack(alignment: .bottom) {
                                            FableImageView(name: featuredStory.effectiveCoverImage, title: featuredStory.title, placeholderIcon: "square.stack")
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 220)
                                                .clipped()

                                            // Elegant gradient scrim for contrast
                                            LinearGradient(
                                                colors: [Color.clear, Color.black.opacity(0.45)],
                                                startPoint: .center,
                                                endPoint: .bottom
                                            )
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 220)
                                        .clipped()
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    HStack {
                                        if featuredStory.contentFormat == .manga {
                                            storyBadge(for: featuredStory)
                                        } else {
                                            HStack(spacing: 4) {
                                                Image(systemName: "sparkles")
                                                    .fableFont(size: 8, weight: .bold)
                                                Text("FEATURED TITLE")
                                                    .fableFont(size: 10, weight: .heavy)
                                                    .tracking(1.0)
                                            }
                                            .foregroundColor(FableTheme.brandPrimary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(FableTheme.cardBackground.opacity(0.95))
                                            .clipShape(Capsule())
                                            .shadow(color: Color.black.opacity(0.06), radius: 3, y: 1)
                                        }

                                        Spacer()

                                        Button {
                                            FableHaptics.light()
                                            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                                                store.toggleBookmark(for: featuredStory)
                                            }
                                        } label: {
                                            Image(systemName: featuredStory.isBookmarked ? "bookmark.fill" : "bookmark")
                                                .fableFont(size: 13, weight: .semibold)
                                                .foregroundColor(featuredStory.isBookmarked ? FableTheme.brandPrimary : FableTheme.textPrimary)
                                                .padding(8)
                                                .background(FableTheme.cardBackground.opacity(0.95))
                                                .clipShape(Circle())
                                                .shadow(color: Color.black.opacity(0.08), radius: 3, y: 1)
                                        }
                                        .accessibilityLabel(featuredStory.isBookmarked ? "Remove bookmark" : "Bookmark story")
                                    }
                                    .padding(14)
                                }

                                Button {
                                    selectedStoryToRead = featuredStory
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 6) {
                                            Text(featuredStory.author)
                                                .fableFont(size: 13, weight: .semibold)
                                                .foregroundColor(FableTheme.brandPrimary)
                                            Text("•")
                                                .foregroundColor(FableTheme.textMuted)
                                            HStack(spacing: 3) {
                                                Image(systemName: "clock")
                                                    .fableFont(size: 10)
                                                Text("\(featuredStory.readingTimeMinutes) min read")
                                                    .fableFont(size: 13, weight: .regular)
                                            }
                                            .foregroundColor(FableTheme.textMuted)
                                        }

                                        Text(featuredStory.title)
                                            .fableFont(size: 24, weight: .bold, design: .serif)
                                            .foregroundColor(FableTheme.textPrimary)

                                        Text(featuredStory.excerpt)
                                            .fableFont(size: 14, weight: .regular, design: .default)
                                            .foregroundColor(FableTheme.textSecondary)
                                            .lineSpacing(3)
                                            .lineLimit(3)
                                    }
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(FableTheme.cardBackground)
                                }
                                .buttonStyle(.plain)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(FableTheme.divider.opacity(0.8), lineWidth: 0.8)
                            )
                            .shadow(color: Color.black.opacity(0.025), radius: 3, x: 0, y: 1)
                            .shadow(color: Color.black.opacity(0.06), radius: 14, x: 0, y: 6)
                            .padding(.horizontal, 20)
                        }

                        // Continue Reading Section
                        if let inProgressStory = store.continueReadingStory {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("Continue Reading")
                                        .fableFont(size: 18, weight: .bold, design: .default)
                                        .foregroundColor(FableTheme.textPrimary)
                                    
                                    Spacer()
                                    
                                    Button("See All") {
                                        FableHaptics.light()
                                        store.selectedTab = .shelf
                                    }
                                    .fableFont(size: 13, weight: .semibold)
                                    .foregroundColor(FableTheme.brandPrimary)
                                }
                                .padding(.horizontal, 20)
                                
                                Button(action: {
                                    FableHaptics.medium()
                                    selectedStoryToRead = inProgressStory
                                }) {
                                    HStack(spacing: 14) {
                                        FableImageView(name: inProgressStory.effectiveCoverImage ?? inProgressStory.effectiveHeroImage, title: inProgressStory.title, placeholderIcon: "square.stack")
                                            .frame(width: 64, height: 80)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .stroke(FableTheme.divider.opacity(0.8), lineWidth: 0.8)
                                            )
                                        
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(spacing: 6) {
                                                HStack(spacing: 4) {
                                                    Image(systemName: inProgressStory.contentFormat == .manga ? "photo.on.rectangle.angled" : "book.closed.fill")
                                                        .fableFont(size: 8)
                                                    Text(inProgressStory.contentFormat == .manga ? "MANGA" : "BOOK")
                                                        .fableFont(size: 9, weight: .heavy)
                                                }
                                                .foregroundColor(FableTheme.brandPrimary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2.5)
                                                .background(FableTheme.brandPrimary.opacity(0.08))
                                                .clipShape(Capsule())
                                                
                                                Text(inProgressStory.author)
                                                    .fableFont(size: 12)
                                                    .foregroundColor(FableTheme.textMuted)
                                                    .lineLimit(1)
                                            }
                                            
                                            Text(inProgressStory.title)
                                                .fableFont(size: 16, weight: .bold, design: .serif)
                                                .foregroundColor(FableTheme.textPrimary)
                                                .lineLimit(1)
                                            
                                            // Refined Progress Bar with subtle gradient
                                            GeometryReader { geo in
                                                ZStack(alignment: .leading) {
                                                    Capsule()
                                                        .fill(Color.gray.opacity(0.12))
                                                        .frame(height: 5)
                                                    
                                                    Capsule()
                                                        .fill(
                                                            LinearGradient(
                                                                colors: [FableTheme.brandPrimary, FableTheme.brandAccent],
                                                                startPoint: .leading,
                                                                endPoint: .trailing
                                                            )
                                                        )
                                                        .frame(width: max(4, geo.size.width * CGFloat(inProgressStory.progressPercent) / 100.0), height: 5)
                                                }
                                            }
                                            .frame(height: 5)
                                            .padding(.top, 2)
                                            
                                            if let chapNum = inProgressStory.lastReadChapterNumber {
                                                Text("\(inProgressStory.progressPercent)% complete • Ch. \(chapNum) • Page \(inProgressStory.currentPage) of \(inProgressStory.totalPages)")
                                                    .fableFont(size: 11, weight: .medium)
                                                    .monospacedDigit()
                                                    .foregroundColor(FableTheme.textMuted)
                                            } else {
                                                Text("\(inProgressStory.progressPercent)% complete • Page \(inProgressStory.currentPage) of \(inProgressStory.totalPages)")
                                                    .fableFont(size: 11, weight: .medium)
                                                    .monospacedDigit()
                                                    .foregroundColor(FableTheme.textMuted)
                                            }
                                        }
                                        
                                        Spacer()
                                        
                                        Image(systemName: "play.fill")
                                            .fableFont(size: 11, weight: .bold)
                                            .foregroundColor(FableTheme.brandPrimary)
                                            .padding(11)
                                            .background(FableTheme.brandPrimary.opacity(0.1))
                                            .clipShape(Circle())
                                    }
                                    .padding(14)
                                    .background(FableTheme.cardBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(FableTheme.divider.opacity(0.8), lineWidth: 0.8)
                                    )
                                    .shadow(color: Color.black.opacity(0.02), radius: 3, x: 0, y: 1)
                                    .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 4)
                                    .padding(.horizontal, 20)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.top, 6)
                        }

                        if !visibleRecentGutenbergStories.isEmpty {
                            providerBookCollection(
                                title: "New on Gutenberg",
                                subtitle: "Recently added public-domain books",
                                badge: "NEW",
                                stories: visibleRecentGutenbergStories
                            )
                        }

                        if !visiblePopularGutenbergStories.isEmpty {
                            providerBookCollection(
                                title: "Reader Favorites",
                                subtitle: "Popular books from Project Gutenberg",
                                badge: "POPULAR",
                                stories: visiblePopularGutenbergStories
                            )
                        }

                        if !visibleStandardEbooksStories.isEmpty {
                            providerBookCollection(
                                title: "Standard Ebooks",
                                subtitle: "Typography-first public-domain editions",
                                badge: "STANDARD EBOOKS",
                                stories: visibleStandardEbooksStories
                            )
                        }
                        
                        // Complete library catalog
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Browse Library")
                                    .fableFont(size: 18, weight: .bold, design: .default)
                                    .foregroundColor(FableTheme.textPrimary)
                                    
                                    Spacer()
                                    
                                Text("\(filteredRecentStories.count) titles")
                                    .fableFont(size: 12, weight: .medium)
                                    .foregroundColor(FableTheme.textMuted)
                            }
                            .padding(.horizontal, 20)
                            
                            VStack(spacing: 12) {
                                ForEach(filteredRecentStories) { story in
                                    HStack(alignment: .top, spacing: 10) {
                                        Button {
                                            selectedStoryToRead = story
                                        } label: {
                                            HStack(alignment: .top, spacing: 14) {
                                                FableImageView(name: story.effectiveCoverImage, title: story.title, placeholderIcon: "square.stack")
                                                    .frame(width: 72, height: 96)
                                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                            .stroke(FableTheme.divider.opacity(0.6), lineWidth: 0.6)
                                                    )

                                                VStack(alignment: .leading, spacing: 5) {
                                                    storyBadge(for: story)

                                                    Text(story.title)
                                                        .fableFont(size: 16, weight: .bold, design: .serif)
                                                        .foregroundColor(FableTheme.textPrimary)
                                                        .lineLimit(1)

                                                    Text(story.author)
                                                        .fableFont(size: 12, weight: .medium)
                                                        .foregroundColor(FableTheme.textMuted)
                                                        .lineLimit(1)

                                                    Text(story.excerpt)
                                                        .fableFont(size: 12, weight: .regular)
                                                        .foregroundColor(FableTheme.textSecondary)
                                                        .lineLimit(2)
                                                        .lineSpacing(2)
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        HStack(spacing: 2) {
                                            if store.downloadingStoryIds.contains(story.id) {
                                                ProgressView()
                                                    .controlSize(.small)
                                                    .frame(width: 34, height: 34)
                                            } else if !store.isStoryDownloaded(story) {
                                                Button {
                                                    FableHaptics.medium()
                                                    Task {
                                                        try? await store.downloadBookForOffline(story)
                                                    }
                                                } label: {
                                                    Image(systemName: "arrow.down.circle")
                                                        .fableFont(size: 14, weight: .semibold)
                                                        .foregroundColor(FableTheme.textMuted)
                                                        .frame(width: 34, height: 34)
                                                        .contentShape(Rectangle())
                                                }
                                                .accessibilityLabel("Download book for offline")
                                            }

                                            Button {
                                                FableHaptics.light()
                                                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                                                    store.toggleBookmark(for: story)
                                                }
                                            } label: {
                                                Image(systemName: story.isBookmarked ? "bookmark.fill" : "bookmark")
                                                    .fableFont(size: 14, weight: .semibold)
                                                    .foregroundColor(story.isBookmarked ? FableTheme.brandPrimary : FableTheme.textMuted)
                                                    .frame(width: 36, height: 36)
                                                    .background(story.isBookmarked ? FableTheme.brandPrimary.opacity(0.1) : Color.clear)
                                                    .clipShape(Circle())
                                                    .contentShape(Rectangle())
                                            }
                                            .accessibilityLabel(story.isBookmarked ? "Remove bookmark" : "Bookmark story")
                                        }
                                    }
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(FableTheme.cardBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(FableTheme.divider.opacity(0.8), lineWidth: 0.8)
                                    )
                                    .shadow(color: Color.black.opacity(0.02), radius: 2, x: 0, y: 1)
                                    .shadow(color: Color.black.opacity(0.045), radius: 8, x: 0, y: 3)
                                    .padding(.horizontal, 20)
                                }
                            }
                        }
                        .padding(.top, 6)
                        .padding(.bottom, 90) // spacing for custom tab bar
                    }
                }
                .refreshable {
                    await store.syncWithCloudBackend()
                }
            }
            .fullScreenCover(item: $selectedStoryToRead) { story in
                let currentStory = store.stories.first(where: { $0.id == story.id }) ?? story
                if currentStory.contentFormat == .manga || currentStory.sourceProvider == .mangadex {
                    MangaReaderView(story: currentStory)
                        .environmentObject(store)
                } else {
                    ReaderView(story: currentStory)
                        .environmentObject(store)
                }
            }
            .sheet(isPresented: $isShowingProfileSheet) {
                ProfileView()
                    .environmentObject(store)
            }
            .fileImporter(
                isPresented: $isShowingCBZImporter,
                allowedContentTypes: cbzContentTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let fileURL = urls.first else { return }
                    Task {
                        do {
                            let imported = try await store.importLocalCBZ(from: fileURL)
                            cbzImportAlertMessage = "Imported \"\(imported.title)\" for offline reading."
                            selectedStoryToRead = imported
                        } catch {
                            cbzImportAlertMessage = error.localizedDescription
                        }
                    }
                case .failure(let error):
                    cbzImportAlertMessage = error.localizedDescription
                }
            }
            .alert("Comic Archive Import", isPresented: Binding(
                get: { cbzImportAlertMessage != nil },
                set: { if !$0 { cbzImportAlertMessage = nil } }
            )) {
                Button("OK", role: .cancel) { cbzImportAlertMessage = nil }
            } message: {
                Text(cbzImportAlertMessage ?? "")
            }
            .onChange(of: store.selectedCategory) { _, newValue in
                withAnimation(.easeInOut(duration: 0.25)) {
                    selectedFilter = newValue
                }
            }
            .onChange(of: store.activeReaderStory) { _, newValue in
                selectedStoryToRead = newValue
            }
            .onAppear {
#if DEBUG
                if let filter = ProcessInfo.processInfo.environment["AUTO_SELECT_FILTER"], !filter.isEmpty {
                    selectedFilter = filter
                }
#endif
                if mangaActive {
                    Task {
                        await store.fetchMangaPublicStories()
                    }
                }
#if DEBUG
                if let targetTitle = ProcessInfo.processInfo.environment["AUTO_OPEN_MANGA"], !targetTitle.isEmpty {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        if let match = store.stories.first(where: { $0.title.localizedCaseInsensitiveContains(targetTitle) }) {
                            selectedStoryToRead = match
                        }
                    }
                }
#endif
            }
        }
    }

    private func providerBookCollection(
        title: String,
        subtitle: String,
        badge: String,
        stories: [Story]
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .fableFont(size: 18, weight: .bold)
                    .foregroundColor(FableTheme.textPrimary)
                Text(subtitle)
                    .fableFont(size: 12)
                    .foregroundColor(FableTheme.textMuted)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(stories) { story in
                        Button {
                            selectedStoryToRead = story
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                ZStack(alignment: .topLeading) {
                                    FableImageView(
                                        name: story.effectiveCoverImage,
                                        title: story.title,
                                        placeholderIcon: "book.closed"
                                    )
                                    .frame(width: 132, height: 166)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    Text(badge)
                                        .fableFont(size: 8, weight: .heavy)
                                        .tracking(0.4)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(FableTheme.brandPrimary)
                                        .clipShape(Capsule())
                                        .padding(7)
                                }

                                Text(story.title)
                                    .fableFont(size: 13, weight: .semibold, design: .serif)
                                    .foregroundColor(FableTheme.textPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)

                                Text(story.author)
                                    .fableFont(size: 11)
                                    .foregroundColor(FableTheme.textMuted)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(width: 132, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func storyBadge(for story: Story) -> some View {
        HStack(spacing: 6) {
            if story.contentFormat == .manga {
                if story.badgeText == "DIRECT PANELS" {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill")
                            .fableFont(size: 8)
                        Text("DIRECT PANELS")
                            .fableFont(size: 9, weight: .heavy)
                            .tracking(0.5)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(red: 0.12, green: 0.58, blue: 0.32))
                    .clipShape(Capsule())
                } else if story.badgeText == "OFFICIAL LINK" {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.right")
                            .fableFont(size: 8, weight: .bold)
                        Text("OFFICIAL LINK")
                            .fableFont(size: 9, weight: .heavy)
                            .tracking(0.5)
                    }
                    .foregroundColor(Color.orange)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.15))
                    .clipShape(Capsule())
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: story.isManhwaOrWebtoon ? "arrow.up.and.down.square" : "photo.on.rectangle.angled")
                            .fableFont(size: 8)
                        Text(story.comicFormatBadge)
                            .fableFont(size: 9, weight: .heavy)
                            .tracking(0.5)
                    }
                    .foregroundColor(FableTheme.brandPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(FableTheme.surface)
                    .clipShape(Capsule())
                }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "book.closed.fill")
                        .fableFont(size: 8)
                    Text(story.sourceProvider == .standardEbooks ? "STANDARD EBOOKS" : story.genre.rawValue.uppercased())
                        .fableFont(size: 9, weight: .heavy)
                        .tracking(0.5)
                }
                .foregroundColor(FableTheme.brandPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(FableTheme.surface)
                .clipShape(Capsule())
            }

            if store.isStoryDownloaded(story) {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down.circle.fill")
                        .fableFont(size: 8)
                    Text("OFFLINE")
                        .fableFont(size: 8.5, weight: .heavy)
                        .tracking(0.5)
                }
                .foregroundColor(Color(red: 0.12, green: 0.62, blue: 0.32))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color(red: 0.12, green: 0.62, blue: 0.32).opacity(0.12))
                .clipShape(Capsule())
            }
        }
    }
}

#Preview {
    LibraryView()
        .environmentObject(StoryStore())
}
