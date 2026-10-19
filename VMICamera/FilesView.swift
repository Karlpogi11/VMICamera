import SwiftUI
import ImageIO

struct FilesView: View {
    @EnvironmentObject var session: VMISession
    @Environment(\.dismiss) var dismiss

    @State private var isSelecting = false
    @State private var selectedSubfolderIDs: Set<String> = []
    @State private var activeSheet: FilesListSheet?
    @State private var subfolderToRename: LibrarySubfolder?
    @State private var renamedSubfolderName = ""
    @State private var renameErrorMessage: String?
    @State private var subfoldersToDelete: [LibrarySubfolder] = []

    private var subfolders: [LibrarySubfolder] {
        session.subfolders(forMainFolder: session.mainFolder)
    }

    private var selectedSubfolders: [LibrarySubfolder] {
        subfolders.filter { selectedSubfolderIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if session.mainFolder.isEmpty {
                    emptyState(icon: "folder.badge.questionmark", text: "No active folder")
                } else if subfolders.isEmpty {
                    emptyState(icon: "folder", text: "No subfolders yet")
                } else {
                    List(subfolders) { folder in
                        subfolderRowContent(for: folder)
                        .contextMenu {
                            if !isSelecting {
                                Button(action: {
                                    activeSheet = FilesListSheet(kind: .share([folder.folderURL]))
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
            .navigationTitle(session.mainFolder.isEmpty ? "Captured" : session.mainFolder)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !isSelecting && !session.mainFolder.isEmpty {
                        Button(action: { activeSheet = FilesListSheet(kind: .setup) }) {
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
        }
        .onAppear {
            session.refreshLibrary()
            session.refreshCapturedFiles()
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
                SetupView(fixedMainFolder: session.mainFolder)
                    .environmentObject(session)
            }
        }
    }

    @ViewBuilder
    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text(text)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

            if folder.name == session.activeSubfolder {
                Text("Current")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color(uiColor: .tertiarySystemFill))
                    .clipShape(Capsule())
            }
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
        activeSheet = FilesListSheet(kind: .share(urls))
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

private struct FilesListSheet: Identifiable {
    let id = UUID()
    let kind: Kind

    enum Kind {
        case share([Any])
        case setup
    }
}

struct FileThumbnail: View {
    let file: CapturedFile
    @State private var thumb: UIImage? = nil

    var body: some View {
        ZStack {
            Color(uiColor: .secondarySystemBackground)

            if let img = thumb {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: file.isVideo ? "video.fill" : "photo")
                    .foregroundStyle(.tertiary)
            }

            if file.isVideo {
                Image(systemName: "play.fill")
                    .foregroundColor(.white)
                    .padding(6)
                    .background(.black.opacity(0.5))
                    .clipShape(Circle())
            }

            VStack {
                Spacer()
                Text(file.displayName)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.black.opacity(0.54))
            }
        }
        .frame(height: 110)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onAppear { loadThumb() }
    }

    func loadThumb() {
        guard !file.isVideo else { return }
        let cacheKey = file.url.path as NSString
        if let cached = ThumbnailCache.shared.object(forKey: cacheKey) {
            thumb = cached
            return
        }

        DispatchQueue.global(qos: .background).async {
            guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil) else { return }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 320
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
            let image = UIImage(cgImage: cgImage)
            ThumbnailCache.shared.setObject(image, forKey: cacheKey)
            DispatchQueue.main.async {
                thumb = image
            }
        }
    }
}

enum ThumbnailCache {
    static let shared: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 400
        return cache
    }()
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    private static var didPrewarm = false

    static func prewarmIfNeeded() {
        guard !didPrewarm else { return }
        didPrewarm = true

        DispatchQueue.main.async {
            let warmupController = UIActivityViewController(
                activityItems: ["warmup"],
                applicationActivities: nil
            )
            _ = warmupController.view
        }
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
