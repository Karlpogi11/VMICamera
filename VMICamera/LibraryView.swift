import SwiftUI
import QuickLook

private enum LibraryHomeRoute: Hashable {
    case mainFolder(String)
    case subfolder(LibrarySubfolder)
}

struct LibraryHomeView: View {
    @EnvironmentObject var session: VMISession
    @Binding var showSetup: Bool
    @Binding var pendingMainFolderToOpen: String?
    @State private var mainFolderToDelete: LibraryMainFolder?
    @State private var navigationPath = NavigationPath()
    @State private var isRestoringFromPhotos = false
    @State private var restoreMessage: String?
    @State private var isSearching = false
    @State private var searchQuery = ""
    @FocusState private var isSearchFieldFocused: Bool

    var body: some View {
        NavigationStack(path: $navigationPath) {
            VStack(spacing: 0) {
                if isSearching {
                    searchBar
                }

                content
            }
            .navigationDestination(for: LibraryHomeRoute.self) { route in
                switch route {
                case .mainFolder(let name):
                    MainFolderSubfoldersView(mainFolderName: name)
                        .environmentObject(session)
                case .subfolder(let folder):
                    BrowserFilesView(folder: folder)
                        .environmentObject(session)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 12) {
                        Button(action: beginSearch) {
                            Image(systemName: "magnifyingglass")
                        }
                        .accessibilityLabel("Search")

                        Button(action: session.refreshLibrary) {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
                ToolbarItem(placement: .principal) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("VMI Camera")
                            .font(.headline)
                        Text("by karl")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .baselineOffset(2)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button(action: restoreFromPhotos) {
                            Label("Restore", systemImage: "photo.on.rectangle.angled")
                        }
                        .disabled(isRestoringFromPhotos)

                        Button(action: { showSetup = true }) {
                            Label("New", systemImage: "camera")
                        }
                    }
                }
            }
        }
        .onAppear {
            session.refreshLibrary()
            openPendingMainFolderIfNeeded()
        }
        .onChange(of: pendingMainFolderToOpen) { _, _ in
            openPendingMainFolderIfNeeded()
        }
        .alert("Restore from Photos", isPresented: Binding(
            get: { restoreMessage != nil },
            set: { if !$0 { restoreMessage = nil } }
        )) {
            Button("OK", role: .cancel) { restoreMessage = nil }
        } message: {
            Text(restoreMessage ?? "")
        }
        .confirmationDialog(
            "Delete main folder?",
            isPresented: Binding(
                get: { mainFolderToDelete != nil },
                set: { if !$0 { mainFolderToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let folder = mainFolderToDelete {
                    _ = session.deleteMainFolder(named: folder.name)
                }
                mainFolderToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                mainFolderToDelete = nil
            }
        } message: {
            Text("This deletes all subfolders and files inside this user folder.")
        }
    }

    private func openPendingMainFolderIfNeeded() {
        guard let folder = pendingMainFolderToOpen, !folder.isEmpty else { return }
        pendingMainFolderToOpen = nil
        navigationPath.append(LibraryHomeRoute.mainFolder(folder))
    }

    // MARK: - Search

    @ViewBuilder
    private var content: some View {
        if session.libraryMainFolders.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "folder")
                    .font(.system(size: 42))
                    .foregroundStyle(.tertiary)
                Text("No folders yet")
                    .font(.headline)
                Text("Start a capture session to create folders.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else if isSearching && !trimmedSearchQuery.isEmpty {
            searchResults
        } else {
            List(session.libraryMainFolders) { mainFolder in
                NavigationLink(value: LibraryHomeRoute.mainFolder(mainFolder.name)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(mainFolder.name)
                            .font(.headline)
                        Text("\(mainFolder.subfolders.count) subfolder(s) • \(mainFolder.totalFiles) file(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .contextMenu {
                    Button(role: .destructive, action: {
                        mainFolderToDelete = mainFolder
                    }) {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("Search folders, AR, category", text: $searchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isSearchFieldFocused)

                if !searchQuery.isEmpty {
                    Button(action: { searchQuery = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Button("Cancel", action: endSearch)
                .font(.subheadline)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }

    @ViewBuilder
    private var searchResults: some View {
        if matchingMainFolders.isEmpty && matchingSubfolders.isEmpty {
            ContentUnavailableView.search(text: trimmedSearchQuery)
        } else {
            List {
                if !matchingSubfolders.isEmpty {
                    Section("Captures") {
                        ForEach(matchingSubfolders) { folder in
                            NavigationLink(value: LibraryHomeRoute.subfolder(folder)) {
                                searchRow(for: folder)
                            }
                        }
                    }
                }

                if !matchingMainFolders.isEmpty {
                    Section("Main Folders") {
                        ForEach(matchingMainFolders) { folder in
                            NavigationLink(value: LibraryHomeRoute.mainFolder(folder.name)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(folder.name)
                                        .font(.headline)
                                    Text("\(folder.subfolders.count) subfolder(s) • \(folder.totalFiles) file(s)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func searchRow(for folder: LibrarySubfolder) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(folder.name)
                    .font(.subheadline.weight(.semibold))

                if let category = folder.category {
                    Text(category)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(Capsule())
                }
            }

            Text("\(folder.mainFolderName) • \(folder.relativePath)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Text("\(folder.fileCount) file(s)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingMainFolders: [LibraryMainFolder] {
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return [] }
        return session.libraryMainFolders.filter {
            $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    private var matchingSubfolders: [LibrarySubfolder] {
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return [] }
        return session.libraryMainFolders
            .flatMap { $0.subfolders }
            .filter { folder in
                folder.name.localizedCaseInsensitiveContains(query)
                    || folder.relativePath.localizedCaseInsensitiveContains(query)
                    || folder.mainFolderName.localizedCaseInsensitiveContains(query)
                    || (folder.category?.localizedCaseInsensitiveContains(query) ?? false)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func beginSearch() {
        withAnimation(.easeInOut(duration: 0.15)) { isSearching = true }
        DispatchQueue.main.async { isSearchFieldFocused = true }
    }

    private func endSearch() {
        isSearchFieldFocused = false
        searchQuery = ""
        withAnimation(.easeInOut(duration: 0.15)) { isSearching = false }
    }

    private func restoreFromPhotos() {
        isRestoringFromPhotos = true
        PhotoLibrarySaver.shared.importVMICameraAssets { result in
            switch result {
            case .failure(let error):
                isRestoringFromPhotos = false
                restoreMessage = error.localizedDescription
            case .success(let items):
                session.restorePhotoLibraryItems(items) { summary in
                    isRestoringFromPhotos = false
                    restoreMessage = "Imported \(summary.imported) file(s) and restored categories for \(summary.categoriesRestored) folder(s). Skipped \(summary.skipped) existing file(s)." +
                        (summary.failed > 0 ? " Failed to restore \(summary.failed) file(s)." : "")
                }
            }
        }
    }
}

struct MainFolderSubfoldersView: View {
    @EnvironmentObject var session: VMISession
    @Environment(\.dismiss) private var dismiss

    let mainFolderName: String

    @State private var isSelecting = false
    @State private var selectedSubfolderIDs: Set<String> = []
    @State private var activeSheet: MainFolderSubfoldersSheet?
    @State private var subfolderToRename: LibrarySubfolder?
    @State private var renamedSubfolderName = ""
    @State private var renameErrorMessage: String?
    @State private var subfoldersToDelete: [LibrarySubfolder] = []
    @State private var showDateBrowser = false

    private var subfolders: [LibrarySubfolder] {
        session.subfolders(forMainFolder: mainFolderName)
    }

    private var selectedSubfolders: [LibrarySubfolder] {
        subfolders.filter { selectedSubfolderIDs.contains($0.id) }
    }

    var body: some View {
        Group {
            if subfolders.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 36))
                        .foregroundStyle(.tertiary)
                    Text("No subfolders")
                        .font(.headline)
                    Text("Capture files to create a subfolder.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(subfolders) { folder in
                    subfolderRowContent(for: folder)
                    .contextMenu {
                        if !isSelecting {
                            Button(action: {
                                activeSheet = MainFolderSubfoldersSheet(kind: .share([folder.folderURL]))
                            }) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            Button(action: {
                                subfolderToRename = folder
                                renamedSubfolderName = session.suggestedRename(for: folder)
                            }) {
                                Label("Rename", systemImage: "pencil")
                            }
                            Menu("Set Category") {
                                ForEach(session.availableCategoryCodes, id: \.self) { code in
                                    Button(action: {
                                        _ = session.setCategory(code, for: folder)
                                    }) {
                                        if folder.category == code {
                                            Label(code, systemImage: "checkmark")
                                        } else {
                                            Text(code)
                                        }
                                    }
                                }
                            }
                            Button(action: {
                                _ = session.setUploaded(!folder.isUploaded, for: folder)
                            }) {
                                Label(
                                    folder.isUploaded ? "Clear Uploaded Mark" : "Mark Uploaded",
                                    systemImage: folder.isUploaded ? "checkmark.circle.fill" : "checkmark.circle"
                                )
                            }
                            Button(role: .destructive, action: {
                                subfoldersToDelete = [folder]
                            }) {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(mainFolderName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if !session.captureDates(forMainFolder: mainFolderName).isEmpty {
                    Button(action: { showDateBrowser = true }) {
                        Label("Dates", systemImage: "calendar")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !isSelecting {
                    Button(action: { activeSheet = MainFolderSubfoldersSheet(kind: .setup) }) {
                        Image(systemName: "plus")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting && !selectedSubfolderIDs.isEmpty {
                    Button(action: shareSelectedSubfolders) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting && !selectedSubfolderIDs.isEmpty {
                    Button(action: markSelectedSubfoldersUploaded) {
                        Image(systemName: "checkmark.seal")
                    }
                    .accessibilityLabel("Mark selected uploaded")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting && !selectedSubfolderIDs.isEmpty {
                    Button(role: .destructive, action: {
                        subfoldersToDelete = selectedSubfolders
                    }) {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Delete selected")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !subfolders.isEmpty {
                    Button(isSelecting ? "Done" : "Select") {
                        if isSelecting {
                            selectedSubfolderIDs.removeAll()
                        }
                        isSelecting.toggle()
                    }
                }
            }
        }
        .confirmationDialog(
            deleteDialogTitle(for: subfoldersToDelete),
            isPresented: Binding(
                get: { !subfoldersToDelete.isEmpty },
                set: { if !$0 { subfoldersToDelete = [] } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                _ = session.deleteSubfolders(subfoldersToDelete)
                selectedSubfolderIDs.subtract(Set(subfoldersToDelete.map(\.id)))
                subfoldersToDelete = []
            }
            Button("Cancel", role: .cancel) {
                subfoldersToDelete = []
            }
        } message: {
            Text(deleteWarningText(for: subfoldersToDelete))
        }
        .alert(
            "Rename subfolder",
            isPresented: Binding(
                get: { subfolderToRename != nil },
                set: { if !$0 { clearRenameState() } }
            )
        ) {
            TextField("Subfolder name", text: $renamedSubfolderName)
            Button("Save") {
                saveRenamedSubfolder()
            }
            .disabled(renamedSubfolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {
                clearRenameState()
            }
        } message: {
            Text("Use a unique subfolder name.")
        }
        .alert(
            "Rename Failed",
            isPresented: Binding(
                get: { renameErrorMessage != nil },
                set: { if !$0 { renameErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                renameErrorMessage = nil
            }
        } message: {
            Text(renameErrorMessage ?? "Unable to rename subfolder.")
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet.kind {
            case .share(let items):
                ShareSheet(items: items)
            case .setup:
                SetupView(fixedMainFolder: mainFolderName)
                    .environmentObject(session)
            }
        }
        .sheet(isPresented: $showDateBrowser) {
            DateBrowserView(mainFolderName: mainFolderName)
                .environmentObject(session)
        }
        .onAppear { session.refreshLibrary() }
    }

    @ViewBuilder
    private func subfolderRowContent(for folder: LibrarySubfolder) -> some View {
        if isSelecting {
            Button(action: { toggleSelection(for: folder) }) {
                subfolderRow(folder)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                BrowserFilesView(folder: folder, onStartCapture: { dismiss() })
                    .environmentObject(session)
            } label: {
                subfolderRow(folder)
            }
        }
    }

    @ViewBuilder
    private func subfolderRow(_ folder: LibrarySubfolder) -> some View {
        HStack(spacing: 10) {
            if isSelecting {
                Image(systemName: selectedSubfolderIDs.contains(folder.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selectedSubfolderIDs.contains(folder.id) ? Color.accentColor : .secondary)
            }

            Image(systemName: "folder.fill")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(folder.name)
                        .font(.subheadline.weight(.semibold))
                    statusBadges(for: folder)
                }
                                Text("\(folder.fileCount) file(s) • \(folder.relativePath)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                Text(folder.createdAt, style: .date)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func statusBadges(for folder: LibrarySubfolder) -> some View {
        if folder.isUploaded || folder.category != nil {
            HStack(spacing: 4) {
                if folder.isUploaded {
                    uploadedBadge()
                }
                if let category = folder.category {
                    categoryBadge(category)
                }
            }
        }
    }

    @ViewBuilder
    private func categoryBadge(_ value: String) -> some View {
        Text(value)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(Capsule())
    }

    @ViewBuilder
    private func uploadedBadge() -> some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark")
            Text("Uploaded")
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .background(Color(uiColor: .tertiarySystemFill))
        .overlay(
            Capsule().stroke(Color.secondary.opacity(0.12), lineWidth: 0.5)
        )
        .clipShape(Capsule())
    }

    private func toggleSelection(for folder: LibrarySubfolder) {
        if selectedSubfolderIDs.contains(folder.id) {
            selectedSubfolderIDs.remove(folder.id)
        } else {
            selectedSubfolderIDs.insert(folder.id)
        }
    }

    private func shareSelectedSubfolders() {
        let urls = subfolders
            .filter { selectedSubfolderIDs.contains($0.id) }
            .map { $0.folderURL }
        guard !urls.isEmpty else { return }
        activeSheet = MainFolderSubfoldersSheet(kind: .share(urls))
    }

    private func markSelectedSubfoldersUploaded() {
        _ = session.setUploaded(true, for: selectedSubfolders)
    }

    private func saveRenamedSubfolder() {
        guard let folder = subfolderToRename else { return }
        let renamed = session.renameSubfolder(folder, to: renamedSubfolderName)
        if renamed {
            selectedSubfolderIDs.remove(folder.id)
            clearRenameState()
        } else {
            renameErrorMessage = "Pick a unique name and avoid \"/\"."
        }
    }

    private func clearRenameState() {
        subfolderToRename = nil
        renamedSubfolderName = ""
    }

    private func deleteDialogTitle(for folders: [LibrarySubfolder]) -> String {
        folders.count == 1 ? "Delete subfolder?" : "Delete selected subfolders?"
    }

    private func deleteWarningText(for folders: [LibrarySubfolder]) -> String {
        guard !folders.isEmpty else {
            return "This will permanently delete this subfolder and all captured files inside it."
        }

        if folders.count == 1, let folder = folders.first {
            if folder.isUploaded {
                return "This folder is marked uploaded. It will permanently delete this subfolder and all captured files inside it."
            }

            return "This folder is not marked done or uploaded yet. Delete only if you have already sent or uploaded it."
        }

        let uploadedCount = folders.filter(\.isUploaded).count
        if uploadedCount == folders.count {
            return "This will permanently delete \(folders.count) uploaded subfolders and all captured files inside them."
        }

        return "This will permanently delete \(folders.count) selected subfolders and all captured files inside them. Make sure the ones you need are already sent or uploaded."
    }

}

private struct MainFolderSubfoldersSheet: Identifiable {
    let id = UUID()
    let kind: Kind

    enum Kind {
        case share([Any])
        case setup
    }
}

private struct DateBrowserView: View {
    @EnvironmentObject var session: VMISession
    @Environment(\.dismiss) private var dismiss

    let mainFolderName: String

    private var dates: [LibraryCaptureDate] {
        session.captureDates(forMainFolder: mainFolderName)
    }

    var body: some View {
        NavigationStack {
            List(dates) { date in
                NavigationLink {
                    DateFolderShareView(date: date)
                        .environmentObject(session)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(date.datePathComponent)
                            .font(.headline)
                        Text("\(date.subfolders.count) folder(s) • \(date.totalFiles) file(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Capture Dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct DateFolderShareView: View {
    @EnvironmentObject var session: VMISession

    let date: LibraryCaptureDate

    @State private var exportURL: URL?
    @State private var exportError: String?

    var body: some View {
        List(date.subfolders) { folder in
            VStack(alignment: .leading, spacing: 3) {
                Text(folder.name)
                    .font(.subheadline.weight(.semibold))
                Text("\(folder.category ?? "Uncategorized") • \(folder.fileCount) file(s)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(date.datePathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: shareDateFolder) {
                    Label("AirDrop Date Folder", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { exportURL != nil },
            set: { if !$0 { exportURL = nil } }
        )) {
            if let exportURL {
                ShareSheet(items: [exportURL])
            }
        }
        .alert("Unable to Prepare Date Folder", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("OK", role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "Please try again.")
        }
    }

    private func shareDateFolder() {
        do {
            exportURL = try session.makeDateExport(for: date)
        } catch {
            exportError = error.localizedDescription
        }
    }
}

struct BrowserFilesView: View {
    @EnvironmentObject var session: VMISession
    @Environment(\.dismiss) private var dismiss

    let folder: LibrarySubfolder
    let onStartCapture: (() -> Void)?

    @State private var files: [CapturedFile] = []
    @State private var isSelecting = false
    @State private var selectedFileIDs: Set<String> = []
    @State private var activeSheet: BrowserFilesSheet?
    @State private var fileToDelete: CapturedFile?
    @State private var fileGridFrames: [String: CGRect] = [:]
    @State private var dragSelectionMode: DragSelectionMode?
    @State private var lastDraggedFileID: String?
    @State private var lastDragLocation: CGPoint?
    @State private var fileGridViewportHeight: CGFloat = 0
    @State private var edgeAutoScrollDirection: EdgeAutoScrollDirection?
    @State private var edgeAutoScrollTask: Task<Void, Never>?

    init(folder: LibrarySubfolder, onStartCapture: (() -> Void)? = nil) {
        self.folder = folder
        self.onStartCapture = onStartCapture
    }

    private var currentFolder: LibrarySubfolder {
        session.subfolders(forMainFolder: folder.mainFolderName)
            .first(where: { $0.id == folder.id }) ?? folder
    }

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 6)]
    private let supportedExtensions = Set(["jpg", "jpeg", "heic", "png", "mp4", "mov"])

    private enum DragSelectionMode {
        case select
        case deselect
    }

    private enum EdgeAutoScrollDirection {
        case up
        case down
    }

    var body: some View {
        Group {
            if files.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44))
                        .foregroundStyle(.tertiary)
                    Text("No files")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                                ZStack(alignment: .topTrailing) {
                                    FileThumbnail(file: file)
                                        .onTapGesture {
                                            if isSelecting {
                                                toggleSelection(for: file)
                                            } else {
                                                activeSheet = BrowserFilesSheet(kind: .preview(startIndex: index))
                                            }
                                        }
                                        .contextMenu {
                                            if !isSelecting {
                                                Button(action: {
                                                    activeSheet = BrowserFilesSheet(kind: .share([file.url]))
                                                }) {
                                                    Label("Share", systemImage: "square.and.arrow.up")
                                                }
                                                Button(role: .destructive, action: {
                                                    fileToDelete = file
                                                }) {
                                                    Label("Delete", systemImage: "trash")
                                                }
                                            }
                                        }

                                    if isSelecting {
                                        Button(action: { toggleSelection(for: file) }) {
                                            Image(systemName: selectedFileIDs.contains(file.id) ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 24))
                                                .foregroundStyle(selectedFileIDs.contains(file.id) ? Color.accentColor : .white)
                                                .padding(8)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .id(file.id)
                                .background(
                                    GeometryReader { proxy in
                                        Color.clear.preference(
                                            key: FileGridItemFramePreferenceKey.self,
                                            value: [file.id: proxy.frame(in: .named("fileGridSpace"))]
                                        )
                                    }
                                )
                            }
                        }
                        .padding(6)
                    }
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: FileGridViewportHeightPreferenceKey.self,
                                value: proxy.size.height
                            )
                        }
                    )
                    .coordinateSpace(name: "fileGridSpace")
                    .scrollDisabled(dragSelectionMode != nil)
                    .onPreferenceChange(FileGridItemFramePreferenceKey.self) { fileGridFrames = $0 }
                    .onPreferenceChange(FileGridViewportHeightPreferenceKey.self) { fileGridViewportHeight = $0 }
                    .simultaneousGesture(selectionDragGesture(with: scrollProxy), isEnabled: isSelecting)
                }
            }
        }
        .navigationTitle(folder.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !isSelecting {
                    Button(action: startCaptureInFolder) {
                        Image(systemName: "camera.fill")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !isSelecting {
                    Button(action: toggleUploadedStatus) {
                        Image(systemName: currentFolder.isUploaded ? "checkmark.seal.fill" : "checkmark.seal")
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        currentFolder.isUploaded ? "Clear uploaded mark" : "Mark uploaded"
                    )
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    Button(action: shareSelectedFiles) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(selectedFileIDs.isEmpty)
                } else if !files.isEmpty {
                    Button(action: shareAll) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !files.isEmpty {
                    Button(isSelecting ? "Done" : "Select") {
                        if isSelecting {
                            selectedFileIDs.removeAll()
                            endDragSelection()
                        }
                        isSelecting.toggle()
                    }
                }
            }
        }
        .onAppear(perform: loadFiles)
        .onDisappear(perform: stopEdgeAutoScroll)
        .sheet(item: $activeSheet) { sheet in
            switch sheet.kind {
            case .preview(let startIndex):
                MultiItemQuickLookPreview(
                    urls: files.map { $0.url },
                    startIndex: startIndex
                ) {
                    activeSheet = nil
                }
            case .share(let items):
                ShareSheet(items: items)
            }
        }
        .confirmationDialog(
            "Delete file?",
            isPresented: Binding(
                get: { fileToDelete != nil },
                set: { if !$0 { fileToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let file = fileToDelete else { return }
                _ = session.deleteFile(at: file.url)
                selectedFileIDs.remove(file.id)
                fileToDelete = nil
                loadFiles()
            }
            Button("Cancel", role: .cancel) {
                fileToDelete = nil
            }
        } message: {
            Text("This file will be removed from local storage.")
        }
    }

    private func loadFiles() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder.folderURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        files = urls
            .filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
            .map { url in
                let ext = url.pathExtension.lowercased()
                return CapturedFile(
                    name: url.lastPathComponent,
                    url: url,
                    isVideo: ext == "mp4" || ext == "mov"
                )
            }
            .sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    private func shareAll() {
        activeSheet = BrowserFilesSheet(kind: .share(files.map { $0.url }))
    }

    private func toggleSelection(for file: CapturedFile) {
        if selectedFileIDs.contains(file.id) {
            selectedFileIDs.remove(file.id)
        } else {
            selectedFileIDs.insert(file.id)
        }
    }

    private func shareSelectedFiles() {
        let urls = files
            .filter { selectedFileIDs.contains($0.id) }
            .map { $0.url }
        guard !urls.isEmpty else { return }
        activeSheet = BrowserFilesSheet(kind: .share(urls))
    }

    private func toggleUploadedStatus() {
        _ = session.setUploaded(!currentFolder.isUploaded, for: currentFolder)
    }

    private func startCaptureInFolder() {
        session.startSession(folder: currentFolder)
        if let onStartCapture {
            onStartCapture()
        } else {
            dismiss()
        }
    }

    private func selectionDragGesture(with proxy: ScrollViewProxy) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("fileGridSpace"))
            .onChanged { value in
                guard isSelecting else { return }
                handleDragSelection(at: value.location)
                if dragSelectionMode != nil {
                    updateEdgeAutoScroll(at: value.location, with: proxy)
                } else {
                    stopEdgeAutoScroll()
                }
            }
            .onEnded { _ in
                endDragSelection()
            }
    }

    private func handleDragSelection(at point: CGPoint) {
        guard let file = file(at: point) else { return }

        if dragSelectionMode == nil {
            dragSelectionMode = selectedFileIDs.contains(file.id) ? .deselect : .select
        }

        guard lastDraggedFileID != file.id else { return }
        lastDraggedFileID = file.id

        switch dragSelectionMode {
        case .select:
            selectedFileIDs.insert(file.id)
        case .deselect:
            selectedFileIDs.remove(file.id)
        case .none:
            break
        }
    }

    private func endDragSelection() {
        stopEdgeAutoScroll()
        dragSelectionMode = nil
        lastDraggedFileID = nil
        lastDragLocation = nil
    }

    private func file(at point: CGPoint) -> CapturedFile? {
        for file in files {
            if let rect = fileGridFrames[file.id], rect.contains(point) {
                return file
            }
        }
        return nil
    }

    private func updateEdgeAutoScroll(at point: CGPoint, with proxy: ScrollViewProxy) {
        lastDragLocation = point

        let viewportHeight = fileGridViewportHeight > 0 ? fileGridViewportHeight : UIScreen.main.bounds.height

        let edgeThreshold: CGFloat = 56
        let lowerEdgeStart = max(edgeThreshold, viewportHeight - edgeThreshold)

        if point.y <= edgeThreshold {
            startEdgeAutoScroll(direction: .up, with: proxy)
        } else if point.y >= lowerEdgeStart {
            startEdgeAutoScroll(direction: .down, with: proxy)
        } else {
            stopEdgeAutoScroll()
        }
    }

    private func startEdgeAutoScroll(direction: EdgeAutoScrollDirection, with proxy: ScrollViewProxy) {
        guard isSelecting else { return }
        guard edgeAutoScrollDirection != direction else { return }

        edgeAutoScrollTask?.cancel()
        edgeAutoScrollDirection = direction
        edgeAutoScrollTask = Task {
            while !Task.isCancelled {
                await MainActor.run {
                    performEdgeAutoScrollStep(direction: direction, with: proxy)
                }
                try? await Task.sleep(nanoseconds: 90_000_000)
            }
        }
    }

    private func stopEdgeAutoScroll() {
        edgeAutoScrollTask?.cancel()
        edgeAutoScrollTask = nil
        edgeAutoScrollDirection = nil
    }

    private func performEdgeAutoScrollStep(direction: EdgeAutoScrollDirection, with proxy: ScrollViewProxy) {
        guard isSelecting else {
            stopEdgeAutoScroll()
            return
        }

        guard let targetID = nextAutoScrollTargetID(direction: direction) else { return }
        withAnimation(.linear(duration: 0.08)) {
            proxy.scrollTo(targetID, anchor: direction == .up ? .top : .bottom)
        }

        if let point = lastDragLocation {
            handleDragSelection(at: point)
        }
    }

    private func nextAutoScrollTargetID(direction: EdgeAutoScrollDirection) -> String? {
        let visibleItems: [(index: Int, rect: CGRect)] = files.enumerated().compactMap { index, file in
            guard let rect = fileGridFrames[file.id] else { return nil }
            return (index, rect)
        }

        guard !visibleItems.isEmpty else { return nil }

        switch direction {
        case .up:
            guard let topVisible = visibleItems.min(by: { $0.rect.minY < $1.rect.minY }) else { return nil }
            let targetIndex = max(topVisible.index - 2, 0)
            return files[targetIndex].id
        case .down:
            guard let bottomVisible = visibleItems.max(by: { $0.rect.maxY < $1.rect.maxY }) else { return nil }
            let targetIndex = min(bottomVisible.index + 2, files.count - 1)
            return files[targetIndex].id
        }
    }
}

private struct FileGridItemFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct FileGridViewportHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct BrowserFilesSheet: Identifiable {
    let id = UUID()
    let kind: Kind

    enum Kind {
        case preview(startIndex: Int)
        case share([Any])
    }
}

struct MultiItemQuickLookPreview: UIViewControllerRepresentable {
    let urls: [URL]
    let startIndex: Int
    let onDismiss: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(urls: urls, onDismiss: onDismiss)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let previewController = QLPreviewController()
        previewController.dataSource = context.coordinator
        previewController.currentPreviewItemIndex = clampedIndex(for: urls.count)
        previewController.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: context.coordinator,
            action: #selector(Coordinator.doneTapped)
        )

        return UINavigationController(rootViewController: previewController)
    }

    func updateUIViewController(_ navigationController: UINavigationController, context: Context) {
        context.coordinator.urls = urls
    }

    private func clampedIndex(for count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(startIndex, 0), count - 1)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var urls: [URL]
        private let onDismiss: () -> Void

        init(urls: [URL], onDismiss: @escaping () -> Void) {
            self.urls = urls
            self.onDismiss = onDismiss
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            urls.count
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            urls[index] as NSURL
        }

        @objc func doneTapped() {
            onDismiss()
        }
    }
}
