import SwiftUI

struct BooksShellView: View {
    @EnvironmentObject var vault: VaultStore
    @StateObject private var userBooks = UserBooksStore()

    @State private var selectedTab: Int = 0
    @State private var activeBook: SampleBook? = nil
    @State private var activeImportedBook: ImportedBook? = nil
    @State private var showBookImporter: Bool = false
    @State private var searchText: String = ""
    @State private var headerTapCount: Int = 0
    @State private var lastTapDate: Date = .distantPast
    @State private var showPasscodeSheet: Bool = false
    @State private var showSetupWizard: Bool = false
    @State private var bookmarkedIds: Set<String> = ["meditations"]

    private let books = SampleBooksLibrary.all

    var body: some View {
        TabView(selection: $selectedTab) {
            homeTab
                .tabItem {
                    Label("Home", systemImage: "book.fill")
                }
                .tag(0)

            libraryTab
                .tabItem {
                    Label("Library", systemImage: "books.vertical.fill")
                }
                .tag(1)

            collectionsTab
                .tabItem {
                    Label("Collections", systemImage: "rectangle.stack.fill")
                }
                .tag(2)

            searchTab
                .tabItem {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .tag(3)
        }
        .tint(.primary)
        .sheet(item: $activeBook) { book in
            BookReaderView(
                book: book,
                isBookmarked: bookmarkedIds.contains(book.id),
                onToggleBookmark: {
                    if bookmarkedIds.contains(book.id) {
                        bookmarkedIds.remove(book.id)
                    } else {
                        bookmarkedIds.insert(book.id)
                    }
                }
            )
        }
        .sheet(item: $activeImportedBook) { imported in
            ImportedBookReaderSheet(book: imported, store: userBooks)
        }
        .sheet(isPresented: $showBookImporter) {
            BookImportPicker(
                onPick: { url in
                    showBookImporter = false
                    userBooks.importBook(from: url)
                },
                onCancel: {
                    showBookImporter = false
                }
            )
        }
        .sheet(isPresented: $showPasscodeSheet) {
            PasscodeSheetView()
                .environmentObject(vault)
        }
        .sheet(isPresented: $showSetupWizard) {
            VaultSetupWizardView()
                .environmentObject(vault)
        }
    }

    // MARK: - Home (Reading Now)

    private var homeTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Secret 5-tap trigger on Reading Now header
                    HStack {
                        Text("Reading Now")
                            .font(.system(size: 32, weight: .bold, design: .serif))
                            .onTapGesture {
                                handleHeaderSecretTap()
                            }
                        Spacer()
                        Image(systemName: "person.crop.circle")
                            .font(.title2)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)

                    // Featured Current Book (Long-press 2.5s secret trigger)
                    if let current = books.first {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Continue Reading")
                                .font(.headline)
                                .foregroundColor(.secondary)
                                .padding(.horizontal)

                            HStack(spacing: 16) {
                                BookCoverCard(book: current, width: 112, height: 165)
                                    .onLongPressGesture(minimumDuration: 2.2) {
                                        triggerSecretEntry()
                                    }

                                VStack(alignment: .leading, spacing: 8) {
                                    Text(current.category.uppercased())
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.orange)
                                    Text(current.title)
                                        .font(.title3.weight(.bold))
                                    Text(current.author)
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)

                                    ProgressView(value: current.progress)
                                        .tint(.orange)
                                        .padding(.top, 4)
                                    Text("\(Int(current.progress * 100))% completed")
                                        .font(.caption)
                                        .foregroundColor(.secondary)

                                    Button {
                                        activeBook = current
                                    } label: {
                                        Text("Continue")
                                            .font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 18)
                                            .padding(.vertical, 8)
                                            .background(Color.primary)
                                            .foregroundColor(Color(.systemBackground))
                                            .clipShape(Capsule())
                                    }
                                    .padding(.top, 4)
                                }
                                Spacer()
                            }
                            .padding()
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.horizontal)
                        }
                    }

                    // Daily Reading Goal card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "flame.fill")
                                .foregroundColor(.orange)
                            Text("Reading Goals")
                                .font(.headline)
                            Spacer()
                            Text("12 of 20 min today")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        ProgressView(value: 0.6)
                            .tint(.orange)
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal)

                    // Horizontal Shelf
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recent Titles")
                            .font(.title3.weight(.bold))
                            .padding(.horizontal)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                ForEach(books) { book in
                                    Button {
                                        activeBook = book
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            BookCoverCard(book: book, width: 120, height: 176)
                                            Text(book.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundColor(.primary)
                                                .lineLimit(1)
                                                .frame(width: 120, alignment: .leading)
                                            Text(book.author)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                                .frame(width: 120, alignment: .leading)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .navigationBarHidden(true)
        }
    }

    // MARK: - Library Tab

    private var libraryTab: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 20) {
                    ForEach(userBooks.importedBooks) { imported in
                        Button {
                            activeImportedBook = imported
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottomLeading) {
                                    LinearGradient(
                                        colors: [Color.orange.opacity(0.85), Color.red.opacity(0.75)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    VStack(alignment: .leading, spacing: 6) {
                                        Image(systemName: imported.kind == .pdf ? "doc.richtext.fill" : "doc.text.fill")
                                            .font(.title)
                                            .foregroundColor(.white.opacity(0.9))
                                        Spacer()
                                        Text(imported.title)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundColor(.white)
                                            .lineLimit(3)
                                        Text(imported.kind == .pdf ? "PDF Book" : "Text Book")
                                            .font(.caption2)
                                            .foregroundColor(.white.opacity(0.8))
                                    }
                                    .padding(12)
                                }
                                .frame(width: 145, height: 210)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .shadow(color: .black.opacity(0.2), radius: 5, x: 0, y: 3)

                                Text(imported.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.primary)
                                    .lineLimit(2)
                                Text(imported.kind == .pdf ? "PDF" : "TXT")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                userBooks.deleteBook(imported)
                            } label: {
                                Label("Remove Book", systemImage: "trash")
                            }
                        }
                    }

                    ForEach(books) { book in
                        Button {
                            activeBook = book
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                BookCoverCard(book: book, width: 145, height: 210)
                                Text(book.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.primary)
                                    .lineLimit(2)
                                Text(book.author)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showBookImporter = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    // MARK: - Collections Tab

    private var collectionsTab: some View {
        NavigationStack {
            List {
                Section("My Collections") {
                    Label("Want to Read (\(books.count))", systemImage: "bookmark")
                    Label("Finished (1)", systemImage: "checkmark.circle")
                    Label("Bookmarks (\(bookmarkedIds.count))", systemImage: "star")
                }
                Section("Categories") {
                    Label("Philosophy", systemImage: "building.columns")
                    Label("Strategy", systemImage: "shield")
                    Label("Mystery", systemImage: "magnifyingglass")
                    Label("Classics", systemImage: "book.closed")
                }
            }
            .navigationTitle("Collections")
        }
    }

    // MARK: - Search Tab (Secret Code Trigger — Zero Search History)

    private var filteredBooks: [SampleBook] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return books }
        return books.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || $0.author.localizedCaseInsensitiveContains(q)
                || $0.category.localizedCaseInsensitiveContains(q)
        }
    }

    private var searchTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Books, Authors, Categories", text: $searchText)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onSubmit {
                            handleSearchSubmit()
                        }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .padding()

                if filteredBooks.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "book.closed")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No Results")
                            .font(.headline)
                        Text("Try searching for another title or author.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                } else {
                    List(filteredBooks) { book in
                        Button {
                            activeBook = book
                        } label: {
                            HStack(spacing: 12) {
                                BookCoverCard(book: book, width: 44, height: 64)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(book.title)
                                        .font(.headline)
                                    Text(book.author)
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Search")
        }
    }

    // MARK: - Secret Trigger Handlers

    private func handleHeaderSecretTap() {
        let now = Date()
        if now.timeIntervalSince(lastTapDate) > 2.0 {
            headerTapCount = 1
        } else {
            headerTapCount += 1
        }
        lastTapDate = now

        if headerTapCount >= 5 {
            headerTapCount = 0
            triggerSecretEntry()
        }
    }

    private func handleSearchSubmit() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !vault.isConfigured {
            if query == "#1234" || query == "#0000" {
                searchText = ""
                showSetupWizard = true
            }
            return
        }
        if vault.verifySearchCodeAndUnlock(query) {
            searchText = ""
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private func triggerSecretEntry() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if vault.isConfigured {
            showPasscodeSheet = true
        } else {
            showSetupWizard = true
        }
    }
}

// MARK: - Book Cover & Working Reader

struct BookCoverCard: View {
    let book: SampleBook
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: book.coverColors, startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: book.symbol)
                    .font(.system(size: width * 0.22))
                    .foregroundColor(.white.opacity(0.85))
                Spacer()
                Text(book.title)
                    .font(.system(size: max(10, width * 0.11), weight: .bold, design: .serif))
                    .foregroundColor(.white)
                    .lineLimit(3)
                Text(book.author)
                    .font(.system(size: max(8, width * 0.08)))
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)
            }
            .padding(max(8, width * 0.1))
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.2), radius: 5, x: 0, y: 3)
    }
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case light = "Light"
    case sepia = "Sepia"
    case dark = "Dark"
    var id: String { rawValue }

    var background: Color {
        switch self {
        case .light: return Color(.systemBackground)
        case .sepia: return Color(red: 0.96, green: 0.93, blue: 0.85)
        case .dark: return Color(red: 0.11, green: 0.11, blue: 0.12)
        }
    }

    var foreground: Color {
        switch self {
        case .light: return .primary
        case .sepia: return Color(red: 0.24, green: 0.18, blue: 0.12)
        case .dark: return Color(white: 0.88)
        }
    }
}

struct BookReaderView: View {
    let book: SampleBook
    let isBookmarked: Bool
    let onToggleBookmark: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var chapterIndex: Int = 0
    @State private var fontSize: CGFloat = 18
    @State private var theme: ReaderTheme = .sepia

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        let chapter = book.chapters[chapterIndex]
                        Text(chapter.title)
                            .font(.system(size: fontSize + 4, weight: .bold, design: .serif))
                            .foregroundColor(theme.foreground)
                        Text(chapter.body)
                            .font(.system(size: fontSize, design: .serif))
                            .lineSpacing(8)
                            .foregroundColor(theme.foreground)
                    }
                    .padding(24)
                }
            }
            .navigationTitle(book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        onToggleBookmark()
                    } label: {
                        Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    }
                    Menu {
                        Picker("Theme", selection: $theme) {
                            ForEach(ReaderTheme.allCases) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        Button("Larger Text") { fontSize = min(28, fontSize + 2) }
                        Button("Smaller Text") { fontSize = max(13, fontSize - 2) }
                        if book.chapters.count > 1 {
                            Divider()
                            ForEach(book.chapters.indices, id: \.self) { idx in
                                Button(book.chapters[idx].title) {
                                    chapterIndex = idx
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "textformat.size")
                    }
                }
            }
        }
    }
}
