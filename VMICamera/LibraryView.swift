import SwiftUI
import QuickLook

struct LibraryHomeView: View {
    @EnvironmentObject var session: VMISession
    @Binding var showSetup: Bool
    @State private var mainFolderToDelete: LibraryMainFolder?

    var body: some View {
        NavigationStack {
            Group {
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
                } else {
                    List(session.libraryMainFolders) { mainFolder in
                        NavigationLink {
                            MainFolderSubfoldersView(mainFolderName: mainFolder.name)
                                .environmentObject(session)
                        } label: {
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
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: session.refreshLibrary) {
                        Image(systemName: "arrow.clockwise")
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
                    Button(action: { showSetup = true }) {
                        Label("New", systemImage: "camera")
                    }
                }
            }
        }
        .onAppear { session.refreshLibrary() }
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
}

struct MainFolderSubfoldersView: View {
    @EnvironmentObject var session: VMISession

    let mainFolderName: String

    @State private var isSelecting = false
    @State private var selectedSubfolderIDs: Set<String> = []
    @State private var showShareSheet = false
    @State private var shareItems: [Any] = []
    @State private var subfolderToDelete: LibrarySubfolder?

    private var subfolders: [LibrarySubfolder] {
        session.subfolders(forMainFolder: mainFolderName)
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
                                shareItems = [folder.folderURL]
                                showShareSheet = true
                            }) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            Button(role: .destructive, action: {
                                subfolderToDelete = folder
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
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting && !selectedSubfolderIDs.isEmpty {
                    Button(action: shareSelectedSubfolders) {
                        Image(systemName: "square.and.arrow.up")
                    }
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
            "Delete subfolder?",
            isPresented: Binding(
                get: { subfolderToDelete != nil },
                set: { if !$0 { subfolderToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let folder = subfolderToDelete {
                    _ = session.deleteSubfolder(folder)
                }
                subfolderToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                subfolderToDelete = nil
            }
        } message: {
            Text("This will permanently delete this subfolder and all captured files inside it.")
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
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
                BrowserFilesView(folder: folder)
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
                Text(folder.name)
                    .font(.subheadline.weight(.semibold))
                Text("\(folder.fileCount) file(s)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 2)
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
        shareItems = urls
        showShareSheet = true
    }

}

struct BrowserFilesView: View {
    @EnvironmentObject var session: VMISession

    let folder: LibrarySubfolder

    @State private var files: [CapturedFile] = []
    @State private var isSelecting = false
    @State private var selectedFileIDs: Set<String> = []
    @State private var showPreview = false
    @State private var previewStartIndex = 0
    @State private var showShareSheet = false
    @State private var shareItems: [Any] = []
    @State private var fileToDelete: CapturedFile?

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 6)]
    private let supportedExtensions = Set(["jpg", "jpeg", "heic", "png", "mp4", "mov"])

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
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                            ZStack(alignment: .topTrailing) {
                                FileThumbnail(file: file)
                                    .onTapGesture {
                                        if isSelecting {
                                            toggleSelection(for: file)
                                        } else {
                                            previewStartIndex = index
                                            showPreview = true
                                        }
                                    }
                                    .contextMenu {
                                        if !isSelecting {
                                            Button(action: {
                                                shareItems = [file.url]
                                                showShareSheet = true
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
                                } else {
                                    Button(action: { fileToDelete = file }) {
                                        Image(systemName: "trash.circle.fill")
                                            .font(.system(size: 22))
                                            .foregroundStyle(.white, .black.opacity(0.55))
                                            .padding(6)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(6)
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
                        }
                        isSelecting.toggle()
                    }
                }
            }
        }
        .onAppear(perform: loadFiles)
        .sheet(isPresented: $showPreview) {
            MultiItemQuickLookPreview(
                urls: files.map { $0.url },
                startIndex: previewStartIndex
            ) {
                showPreview = false
            }
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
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
        shareItems = files.map { $0.url }
        showShareSheet = true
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
        shareItems = urls
        showShareSheet = true
    }

    private func startCaptureInFolder() {
        session.startSession(mainFolder: folder.mainFolderName, subfolder: folder.name)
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
