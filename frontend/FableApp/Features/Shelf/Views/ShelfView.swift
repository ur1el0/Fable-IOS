import SwiftUI

public struct ShelfView: View {
    @EnvironmentObject var store: StoryStore
    
    @State private var selectedTab: String = "Saved"
    @State private var selectedFormatFilter: String = "All"
    @State private var selectedStoryToRead: Story?
    @State private var selectedQuoteTarget: Annotation?
    @State private var isShowingSettingsSheet: Bool = false
    @State private var isShowingProfileSheet: Bool = false
    
    let tabs = ["Saved", "Finished", "My Drafts"]

    private var mangaActive: Bool {
        StoryStore.isMangaBuildPermitted && store.isMangaToggleEnabled
    }

    private var formatFilters: [String] {
        mangaActive ? ["All", "Prose", "Manga", "Manhwa / Webtoon"] : ["All", "Prose"]
    }
    
    var displayedStories: [Story] {
        let basePool = store.stories.filter { !PersistenceService.legacyDemoStoryIds.contains($0.id) }
        let activePool = mangaActive ? basePool : basePool.filter { !$0.isGraphicContent }
        let formatPool = activePool.filter {
            selectedFormatFilter == "All" || store.storyMatchesCategory($0, category: selectedFormatFilter)
        }
        switch selectedTab {
        case "Finished":
            return formatPool.filter { $0.isCompleted || $0.progressPercent >= 100 }
        case "My Drafts":
            return store.profileStories
        default: // "Saved"
            return formatPool.filter { $0.isBookmarked || ($0.progressPercent > 0 && !$0.isCompleted) }
        }
    }
    
    public init() {}
    
    public var body: some View {
        NavigationStack {
            ZStack {
                FableTheme.background.ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        // Brand Logo Header
                        HStack(spacing: 8) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .fableFont(size: 13)
                                .foregroundColor(.white)
                                .padding(7)
                                .background(FableTheme.brandPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            
                            Text("Fable")
                                .fableFont(size: 20, weight: .bold, design: .default)
                                .foregroundColor(FableTheme.textPrimary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        
                        // Title Row with Profile & Settings
                        HStack {
                            Text("My Shelf")
                                .fableFont(size: 32, weight: .bold, design: .serif)
                                .foregroundColor(FableTheme.textPrimary)
                            
                            Spacer()
                            
                            HStack(spacing: 6) {
                                Button(action: {
                                    FableHaptics.light()
                                    isShowingProfileSheet = true
                                }) {
                                    ZStack {
                                        Circle()
                                            .fill(FableTheme.brandPrimary.opacity(0.1))
                                            .frame(width: 40, height: 40)
                                        
                                        Image(systemName: "person.crop.circle")
                                            .fableFont(size: 19)
                                            .foregroundColor(FableTheme.brandPrimary)
                                    }
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Author profile and reading analytics")
                                
                                Button(action: {
                                    FableHaptics.light()
                                    isShowingSettingsSheet = true
                                }) {
                                    ZStack {
                                        Circle()
                                            .fill(FableTheme.surface)
                                            .frame(width: 40, height: 40)
                                        
                                        Image(systemName: "gearshape")
                                            .fableFont(size: 17)
                                            .foregroundColor(FableTheme.textPrimary)
                                    }
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Settings")
                            }
                        }
                        .padding(.horizontal, 20)
                        
                        // Segmented Filter Bar
                        HStack(spacing: 0) {
                            ForEach(tabs, id: \.self) { tab in
                                Button(action: {
                                    FableHaptics.selection()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                        selectedTab = tab
                                    }
                                }) {
                                    Text(tab)
                                        .fableFont(size: 14, weight: selectedTab == tab ? .semibold : .medium)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(selectedTab == tab ? FableTheme.cardBackground : Color.clear)
                                        .foregroundColor(selectedTab == tab ? FableTheme.textPrimary : FableTheme.textMuted)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(selectedTab == tab ? Color.black.opacity(0.04) : Color.clear, lineWidth: 1)
                                        )
                                        .shadow(color: selectedTab == tab ? Color.black.opacity(0.06) : Color.clear, radius: 4, y: 1)
                                }
                            }
                        }
                        .padding(4)
                        .background(FableTheme.surfaceVariant)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, 20)

                        if selectedTab != "My Drafts" && formatFilters.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(formatFilters, id: \.self) { fmt in
                                        Button(action: {
                                            FableHaptics.selection()
                                            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                                selectedFormatFilter = fmt
                                            }
                                        }) {
                                            Text(fmt)
                                                .fableFont(size: 12, weight: selectedFormatFilter == fmt ? .semibold : .medium)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 6)
                                                .background(selectedFormatFilter == fmt ? FableTheme.brandPrimary : FableTheme.surfaceVariant)
                                                .foregroundColor(selectedFormatFilter == fmt ? .white : FableTheme.textPrimary)
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                        
                        // Apple Fitness-Inspired Reading Stats Card
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                HStack(spacing: 6) {
                                    Image(systemName: "chart.line.uptrend.xyaxis")
                                        .fableFont(size: 13, weight: .bold)
                                        .foregroundColor(FableTheme.brandPrimary)
                                    Text("Reading Journal & Stats")
                                        .fableFont(size: 15, weight: .bold)
                                        .foregroundColor(FableTheme.textPrimary)
                                }
                                Spacer()
                                
                                Text("THIS MONTH")
                                    .fableFont(size: 10, weight: .heavy)
                                    .tracking(0.8)
                                    .foregroundColor(FableTheme.textMuted)
                            }
                            
                            // 3 Circular Metric Hubs
                            HStack(spacing: 0) {
                                // Stories Completed
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.green.opacity(0.12))
                                            .frame(width: 44, height: 44)
                                        Image(systemName: "checkmark.seal.fill")
                                            .fableFont(size: 20)
                                            .foregroundColor(.green)
                                    }
                                    
                                    Text("\(store.readingStats.storiesReadCount)")
                                        .fableFont(size: 22, weight: .bold)
                                        .monospacedDigit()
                                        .foregroundColor(FableTheme.textPrimary)
                                    
                                    Text("Completed")
                                        .fableFont(size: 11, weight: .medium)
                                        .foregroundColor(FableTheme.textMuted)
                                }
                                .frame(maxWidth: .infinity)
                                
                                Divider().frame(height: 48)
                                
                                // Total Logged Time
                                VStack(spacing: 6) {
                                    let mins = store.readingStats.totalMinutesRead
                                    let formattedTime = mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
                                    
                                    ZStack {
                                        Circle()
                                            .fill(FableTheme.brandPrimary.opacity(0.12))
                                            .frame(width: 44, height: 44)
                                        Image(systemName: "clock.fill")
                                            .fableFont(size: 18)
                                            .foregroundColor(FableTheme.brandPrimary)
                                    }
                                    
                                    Text(formattedTime)
                                        .fableFont(size: 22, weight: .bold)
                                        .monospacedDigit()
                                        .foregroundColor(FableTheme.textPrimary)
                                    
                                    Text("Logged Time")
                                        .fableFont(size: 11, weight: .medium)
                                        .foregroundColor(FableTheme.textMuted)
                                }
                                .frame(maxWidth: .infinity)
                                
                                Divider().frame(height: 48)
                                
                                // Days Streak
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.orange.opacity(0.12))
                                            .frame(width: 44, height: 44)
                                        Image(systemName: "flame.fill")
                                            .fableFont(size: 20)
                                            .foregroundColor(.orange)
                                    }
                                    
                                    Text("\(store.readingStats.streakDays)")
                                        .fableFont(size: 22, weight: .bold)
                                        .monospacedDigit()
                                        .foregroundColor(FableTheme.textPrimary)
                                    
                                    Text("Day Streak")
                                        .fableFont(size: 11, weight: .medium)
                                        .foregroundColor(FableTheme.textMuted)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            
                            // Tactical Editorial Quote Deck
                            if !store.pinnedQuotes.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Image(systemName: "quote.opening")
                                            .fableFont(size: 11, weight: .bold)
                                            .foregroundColor(FableTheme.brandPrimary)
                                        Text("PINNED PASSAGES")
                                            .fableFont(size: 10, weight: .bold)
                                            .tracking(1.0)
                                            .foregroundColor(FableTheme.textMuted)
                                        Spacer()
                                    }
                                    
                                    TabView {
                                        ForEach(store.pinnedQuotes) { quote in
                                            Button(action: {
                                                if let matchingStory = store.stories.first(where: { $0.id == quote.storyId }) ?? PersistenceService.shared.fetchStory(id: quote.storyId) {
                                                    selectedQuoteTarget = quote
                                                    selectedStoryToRead = matchingStory
                                                }
                                            }) {
                                                VStack(alignment: .leading, spacing: 8) {
                                                    HStack(alignment: .top, spacing: 6) {
                                                        Text("“")
                                                            .fableFont(size: 34, weight: .bold, design: .serif)
                                                            .foregroundColor(quote.color.displayColor)
                                                            .offset(y: -6)
                                                        
                                                        Text(quote.selectedText)
                                                            .fableFont(size: 13, weight: .medium, design: .serif)
                                                            .foregroundColor(FableTheme.textPrimary)
                                                            .lineSpacing(3)
                                                            .lineLimit(3)
                                                            .multilineTextAlignment(.leading)
                                                    }
                                                    
                                                    HStack {
                                                        let attribution = [quote.storyTitle, quote.storyAuthor]
                                                            .filter { !$0.isEmpty }
                                                            .joined(separator: " • ")
                                                        if !attribution.isEmpty {
                                                            Text("— \(attribution)")
                                                                .fableFont(size: 11, weight: .medium)
                                                                .foregroundColor(FableTheme.textMuted)
                                                                .lineLimit(1)
                                                        }
                                                        
                                                        Spacer()
                                                        
                                                        HStack(spacing: 3) {
                                                            Text("OPEN")
                                                                .fableFont(size: 9, weight: .bold)
                                                                .tracking(0.8)
                                                            Image(systemName: "chevron.right")
                                                                .fableFont(size: 8, weight: .bold)
                                                        }
                                                        .foregroundColor(FableTheme.brandPrimary)
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 4)
                                                        .background(FableTheme.brandPrimary.opacity(0.1))
                                                        .clipShape(Capsule())
                                                    }
                                                }
                                                .padding(14)
                                                .background(FableTheme.surface.opacity(0.7))
                                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 14)
                                                        .stroke(quote.color.displayColor.opacity(0.3), lineWidth: 1)
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .frame(height: 116)
                                    .tabViewStyle(.page(indexDisplayMode: .automatic))
                                }
                                .padding(.top, 4)
                            } else {
                                HStack(spacing: 10) {
                                    Image(systemName: "text.quote")
                                        .fableFont(size: 16)
                                        .foregroundColor(FableTheme.brandPrimary)
                                    Text("Highlight and pin memorable passages while reading to view them here.")
                                        .fableFont(size: 12, weight: .medium)
                                        .foregroundColor(FableTheme.textSecondary)
                                }
                                .padding(12)
                                .background(FableTheme.surface.opacity(0.5))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .padding(.top, 2)
                            }
                        }
                        .padding(18)
                        .background(FableTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
                        .shadow(color: FableTheme.brandPrimary.opacity(0.06), radius: 12, y: 4)
                        .padding(.horizontal, 20)
                        
                        // Active Stories Collection
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("\(selectedTab.uppercased()) TITLES (\(displayedStories.count))")
                                    .fableFont(size: 11, weight: .bold)
                                    .monospacedDigit()
                                    .tracking(1.0)
                                    .foregroundColor(FableTheme.textMuted)
                                Spacer()
                            }
                            .padding(.horizontal, 20)
                            
                            VStack(spacing: 0) {
                                if displayedStories.isEmpty {
                                    VStack(spacing: 14) {
                                        Image(systemName: selectedTab == "Finished" ? "checkmark.circle" : (selectedTab == "My Drafts" ? "square.and.pencil" : "books.vertical"))
                                            .fableFont(size: 38)
                                            .foregroundColor(FableTheme.textMuted.opacity(0.5))
                                        
                                        Text(selectedTab == "My Drafts" ? "No drafts yet" : (selectedTab == "Finished" ? "No finished stories yet" : "Your shelf is empty"))
                                            .fableFont(size: 16, weight: .bold, design: .serif)
                                            .foregroundColor(FableTheme.textPrimary)
                                        
                                        Text(selectedTab == "My Drafts" ? "Head to the Write tab to begin drafting your first tale." : (StoryStore.isMangaEnabled ? "Explore the library to discover novels, short fiction, and manga." : "Explore the library to discover classic books, fables, and short fiction."))
                                            .fableFont(size: 13)
                                            .foregroundColor(FableTheme.textMuted)
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, 32)
                                        
                                        if selectedTab != "My Drafts" {
                                            Button(action: {
                                                store.selectedTab = .library
                                            }) {
                                                Text("Browse Library")
                                                    .fableFont(size: 13, weight: .bold)
                                                    .foregroundColor(.white)
                                                    .padding(.horizontal, 18)
                                                    .padding(.vertical, 9)
                                                    .background(FableTheme.brandPrimary)
                                                    .clipShape(Capsule())
                                            }
                                            .padding(.top, 4)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 40)
                                } else {
                                    ForEach(Array(displayedStories.enumerated()), id: \.element.id) { index, story in
                                        Button(action: {
                                            selectedQuoteTarget = nil
                                            selectedStoryToRead = story
                                        }) {
                                            HStack(spacing: 14) {
                                                // Book Cover with Realistic Depth
                                                FableImageView(name: story.effectiveCoverImage, placeholderIcon: "square.stack")
                                                    .frame(width: 52, height: 72)
                                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                                    .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .stroke(Color.black.opacity(0.06), lineWidth: 1)
                                                    )
                                                
                                                VStack(alignment: .leading, spacing: 4) {
                                                    // Genre / Format Pill & Offline Badge
                                                    HStack(spacing: 6) {
                                                        Text(story.contentFormat == .manga ? "MANGA" : (story.sourceProvider == .standardEbooks ? "STANDARD EBOOKS" : story.genre.rawValue.uppercased()))
                                                            .fableFont(size: 8, weight: .heavy)
                                                            .foregroundColor(FableTheme.brandPrimary)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(FableTheme.surface)
                                                            .clipShape(Capsule())

                                                        if store.isStoryDownloaded(story) {
                                                            HStack(spacing: 3) {
                                                                Image(systemName: "arrow.down.circle.fill")
                                                                    .fableFont(size: 8)
                                                                Text("OFFLINE")
                                                                    .fableFont(size: 8, weight: .heavy)
                                                            }
                                                            .foregroundColor(Color(red: 0.12, green: 0.62, blue: 0.32))
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(Color(red: 0.12, green: 0.62, blue: 0.32).opacity(0.12))
                                                            .clipShape(Capsule())
                                                        }
                                                    }
                                                    
                                                    // Serif Title
                                                    Text(story.title)
                                                        .fableFont(size: 15, weight: .bold, design: .serif)
                                                        .foregroundColor(FableTheme.textPrimary)
                                                        .lineLimit(1)
                                                    
                                                    Text(story.author)
                                                        .fableFont(size: 12)
                                                        .foregroundColor(FableTheme.textMuted)
                                                    
                                                    // Reading Progress Indicator
                                                    if story.isCompleted {
                                                        HStack(spacing: 4) {
                                                            Image(systemName: "checkmark.circle.fill")
                                                                .fableFont(size: 11)
                                                            Text("Completed")
                                                                .fableFont(size: 11, weight: .medium)
                                                        }
                                                        .foregroundColor(Color.green.opacity(0.9))
                                                    } else if let chapNum = story.lastReadChapterNumber, story.progressPercent > 0 {
                                                        Text("Ch. \(chapNum) • Page \(story.currentPage) of \(story.totalPages)")
                                                            .fableFont(size: 11, weight: .medium)
                                                            .monospacedDigit()
                                                            .foregroundColor(FableTheme.brandPrimary)
                                                    } else if story.progressPercent > 0 {
                                                        Text("Page \(story.currentPage) of \(story.totalPages) • \(story.readingTimeMinutes)m left")
                                                            .fableFont(size: 11, weight: .medium)
                                                            .monospacedDigit()
                                                            .foregroundColor(FableTheme.brandPrimary)
                                                    } else {
                                                        Text("\(story.readingTimeMinutes)m read")
                                                            .fableFont(size: 11, weight: .medium)
                                                            .monospacedDigit()
                                                            .foregroundColor(FableTheme.brandPrimary)
                                                    }
                                                }
                                                
                                                Spacer()
                                                
                                                // Dual-Gradient Progress Ring
                                                ZStack {
                                                    Circle()
                                                        .stroke(Color.gray.opacity(0.12), lineWidth: 3.5)
                                                        .frame(width: 34, height: 34)
                                                    
                                                    if story.isCompleted {
                                                        Image(systemName: "checkmark")
                                                            .fableFont(size: 13, weight: .bold)
                                                            .foregroundColor(.green)
                                                    } else {
                                                        Circle()
                                                            .trim(from: 0, to: CGFloat(max(0, min(100, story.progressPercent))) / 100.0)
                                                            .stroke(
                                                                LinearGradient(
                                                                    colors: [FableTheme.brandPrimary, FableTheme.brandPrimary.opacity(0.7)],
                                                                    startPoint: .topLeading,
                                                                    endPoint: .bottomTrailing
                                                                ),
                                                                style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                                                            )
                                                            .rotationEffect(.degrees(-90))
                                                            .frame(width: 34, height: 34)
                                                        
                                                        Text("\(story.progressPercent)%")
                                                            .fableFont(size: 9, weight: .bold)
                                                            .monospacedDigit()
                                                            .foregroundColor(FableTheme.brandPrimary)
                                                    }
                                                }
                                                
                                                // Story Action Menu
                                                Menu {
                                                    Button(action: {
                                                        store.removeFromShelf(storyId: story.id)
                                                    }) {
                                                        Label("Remove from Shelf", systemImage: "trash")
                                                    }
                                                    
                                                    Button(action: {
                                                        store.markAsFinished(storyId: story.id)
                                                    }) {
                                                        Label("Mark as Finished", systemImage: "checkmark.circle")
                                                    }
                                                    
                                                    ShareLink(item: "\(story.title) by \(story.author)") {
                                                        Label("Share Tale", systemImage: "square.and.arrow.up")
                                                    }
                                                } label: {
                                                    Image(systemName: "ellipsis")
                                                        .fableFont(size: 14)
                                                        .foregroundColor(FableTheme.textMuted)
                                                        .frame(width: 44, height: 44)
                                                        .contentShape(Rectangle())
                                                }
                                                .accessibilityLabel("Story options for \(story.title)")
                                            }
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 12)
                                        }
                                        .buttonStyle(.plain)
                                        
                                        if index < displayedStories.count - 1 {
                                            Divider()
                                                .padding(.horizontal, 16)
                                        }
                                    }
                                }
                            }
                            .background(FableTheme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
                            .shadow(color: Color.black.opacity(0.04), radius: 10, y: 4)
                            .padding(.horizontal, 20)
                        }
                        
                        Spacer().frame(height: 100) // Spacing for floating glass navigation bar
                    }
                }
                .refreshable {
                    await store.syncWithCloudBackend()
                }
            }
            .fullScreenCover(item: $selectedStoryToRead, onDismiss: {
                selectedQuoteTarget = nil
            }) { story in
                let currentStory = store.stories.first(where: { $0.id == story.id }) ?? story
                if currentStory.contentFormat == .manga || currentStory.sourceProvider == .mangadex {
                    MangaReaderView(story: currentStory)
                        .environmentObject(store)
                } else {
                    ReaderView(story: currentStory, initialTargetAnnotation: selectedQuoteTarget)
                        .environmentObject(store)
                }
            }
            .sheet(isPresented: $isShowingSettingsSheet) {
                SettingsView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $isShowingProfileSheet) {
                ProfileView()
                    .environmentObject(store)
            }
            .onChange(of: store.tourShelfTab) { _, newValue in
                withAnimation(.easeInOut(duration: 0.25)) {
                    selectedTab = newValue
                }
            }
            .onChange(of: store.isShowingSettings) { _, newValue in
                isShowingSettingsSheet = newValue
            }
            .onChange(of: store.isShowingProfile) { _, newValue in
                isShowingProfileSheet = newValue
            }
            .onAppear {
                store.reloadReadingStats()
            }
        }
    }
}

#Preview {
    ShelfView()
        .environmentObject(StoryStore())
}
