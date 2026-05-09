import SwiftUI
import Combine
import UIKit

struct LibrarySubfolder: Identifiable, Hashable {
    let mainFolderName: String
    let name: String
    let folderURL: URL
    let fileCount: Int

    var id: String { folderURL.path }
}

struct LibraryMainFolder: Identifiable, Hashable {
    let name: String
    let subfolders: [LibrarySubfolder]

    var id: String { name.lowercased() }
    var totalFiles: Int { subfolders.reduce(0) { $0 + $1.fileCount } }
}

class VMISession: ObservableObject {
    // Folder structure
    @Published var mainFolder: String = ""       // e.g. Karl
    @Published var activeSubfolder: String = ""  // e.g. 20012345_05-09-26

    // File naming
    @Published var arNumber: String = ""         // e.g. 20012345
    @Published var captureDate: Date = Date()
    @Published var captureCounter: Int = 1
    @Published private(set) var sessionCaptureBaseName: String = ""

    // Capture state
    @Published var capturedFiles: [CapturedFile] = []
    @Published var isSessionActive: Bool = false
    @Published var libraryMainFolders: [LibraryMainFolder] = []

    // Saved folder list
    @Published var savedMainFolders: [String] = []

    private let mainFoldersKey = "vmi_main_folders"
    private let supportedExtensions = Set(["jpg", "jpeg", "heic", "png", "mp4", "mov"])
    private let imageExtensions = Set(["jpg", "jpeg", "heic", "png"])
    private let ioQueue = DispatchQueue(label: "com.vmi.camera.session-io", qos: .utility)

    init() {
        savedMainFolders = UserDefaults.standard.stringArray(forKey: mainFoldersKey) ?? []
        refreshLibrary()
    }

    // MARK: - Computed

    var dateString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd-yy"
        return formatter.string(from: captureDate)
    }

    var baseFileName: String {
        "\(arNumber)_\(dateString)"
    }

    var activeCaptureBaseName: String {
        sessionCaptureBaseName.isEmpty ? baseFileName : sessionCaptureBaseName
    }

    var photoAlbumName: String {
        if mainFolder.isEmpty {
            return "VMICamera"
        }
        if activeSubfolder.isEmpty {
            return "VMICamera - \(mainFolder)"
        }
        return "VMICamera - \(mainFolder) - \(activeSubfolder)"
    }

    func nextFileName(ext: String) -> String {
        "\(activeCaptureBaseName)_\(captureCounter).\(ext)"
    }

    var sessionFolderURL: URL? {
        guard !mainFolder.isEmpty, !activeSubfolder.isEmpty else { return nil }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs
            .appendingPathComponent(mainFolder)
            .appendingPathComponent(activeSubfolder)
    }

    var mainFolderURL: URL? {
        guard !mainFolder.isEmpty else { return nil }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent(mainFolder)
    }

    // MARK: - Actions

    func startSession() {
        guard !mainFolder.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        sessionCaptureBaseName = baseFileName
        isSessionActive = true
        activeSubfolder = activeCaptureBaseName
        createSessionFolder()
        refreshCapturedFiles()
        refreshLibrary()
        captureCounter = nextCaptureCounter(from: capturedFiles)
    }

    func startSession(mainFolder: String, subfolder: String) {
        let trimmedMain = mainFolder.trimmingCharacters(in: .whitespaces)
        let trimmedSubfolder = subfolder.trimmingCharacters(in: .whitespaces)
        guard !trimmedMain.isEmpty, !trimmedSubfolder.isEmpty else { return }

        self.mainFolder = trimmedMain
        activeSubfolder = trimmedSubfolder
        createSessionFolder()

        let existingFiles = files(in: sessionFolderURL)
        sessionCaptureBaseName = detectCaptureBaseName(from: existingFiles, fallback: trimmedSubfolder)

        isSessionActive = true
        refreshCapturedFiles()
        refreshLibrary()
        captureCounter = nextCaptureCounter(from: capturedFiles)
    }

    func resetSession() {
        arNumber = ""
        captureDate = Date()
        captureCounter = 1
        sessionCaptureBaseName = ""
        capturedFiles = []
        activeSubfolder = ""
        isSessionActive = false
        refreshLibrary()
    }

    private func createSessionFolder() {
        guard let url = sessionFolderURL else { return }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func refreshCapturedFiles() {
        guard let folder = sessionFolderURL else {
            capturedFiles = []
            captureCounter = 1
            return
        }

        let files = files(in: folder)

        capturedFiles = files
        if sessionCaptureBaseName.isEmpty {
            sessionCaptureBaseName = detectCaptureBaseName(from: files, fallback: activeSubfolder)
        }
        captureCounter = nextCaptureCounter(from: files)
    }

    private func nextCaptureCounter(from files: [CapturedFile]) -> Int {
        let prefix = "\(activeCaptureBaseName)_"
        let maxValue = files
            .compactMap { file -> Int? in
                guard file.name.hasPrefix(prefix) else { return nil }
                let stem = file.url.deletingPathExtension().lastPathComponent
                let suffix = String(stem.dropFirst(prefix.count))
                return Int(suffix)
            }
            .max() ?? 0
        return maxValue + 1
    }

    func saveFile(data: Data, ext: String) -> URL? {
        guard let folder = sessionFolderURL else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let normalizedExt = ext.lowercased()
        let name = nextFileName(ext: normalizedExt)
        let destination = folder.appendingPathComponent(name)

        let finalData: Data
        if imageExtensions.contains(normalizedExt) {
            finalData = overlayedPhotoData(from: data, fileName: name) ?? data
        } else {
            finalData = data
        }

        do {
            try finalData.write(to: destination, options: .atomic)
            let file = CapturedFile(name: name, url: destination, isVideo: normalizedExt == "mp4" || normalizedExt == "mov")
            DispatchQueue.main.async {
                self.capturedFiles.append(file)
                self.captureCounter += 1
                self.refreshLibrary()
            }
            return destination
        } catch {
            return nil
        }
    }

    func saveVideoFile(from tempURL: URL, ext: String = "mp4") -> URL? {
        guard let folder = sessionFolderURL else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let normalizedExt = ext.lowercased()
        let name = nextFileName(ext: normalizedExt)
        let destination = folder.appendingPathComponent(name)

        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: tempURL, to: destination)
            let file = CapturedFile(name: name, url: destination, isVideo: true)
            DispatchQueue.main.async {
                self.capturedFiles.append(file)
                self.captureCounter += 1
                self.refreshLibrary()
            }
            return destination
        } catch {
            return nil
        }
    }

    @discardableResult
    func deleteFile(at url: URL) -> Bool {
        do {
            try FileManager.default.removeItem(at: url)

            DispatchQueue.main.async {
                self.capturedFiles.removeAll { $0.url.path == url.path }

                if let currentFolder = self.sessionFolderURL,
                   url.deletingLastPathComponent().path == currentFolder.path {
                    self.captureCounter = self.nextCaptureCounter(from: self.capturedFiles)
                }

                self.refreshLibrary()
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func deleteSubfolder(_ folder: LibrarySubfolder) -> Bool {
        do {
            try FileManager.default.removeItem(at: folder.folderURL)

            DispatchQueue.main.async {
                if self.mainFolder == folder.mainFolderName,
                   self.activeSubfolder == folder.name {
                    self.capturedFiles = []
                    self.captureCounter = 1
                    self.sessionCaptureBaseName = ""
                }
                self.refreshLibrary()
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func deleteMainFolder(named name: String) -> Bool {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folderURL = docs.appendingPathComponent(name)

        do {
            if FileManager.default.fileExists(atPath: folderURL.path) {
                try FileManager.default.removeItem(at: folderURL)
            }

            DispatchQueue.main.async {
                self.savedMainFolders.removeAll {
                    $0.caseInsensitiveCompare(name) == .orderedSame
                }
                UserDefaults.standard.set(self.savedMainFolders, forKey: self.mainFoldersKey)

                if self.mainFolder.caseInsensitiveCompare(name) == .orderedSame {
                    self.mainFolder = ""
                    self.activeSubfolder = ""
                    self.capturedFiles = []
                    self.captureCounter = 1
                    self.sessionCaptureBaseName = ""
                }

                self.refreshLibrary()
            }
            return true
        } catch {
            return false
        }
    }

    func refreshLibrary() {
        ioQueue.async {
            let folders = self.scanLibraryMainFolders()
            DispatchQueue.main.async {
                self.libraryMainFolders = folders
            }
        }
    }

    func subfolders(forMainFolder name: String) -> [LibrarySubfolder] {
        if let folder = libraryMainFolders.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return folder.subfolders
        }
        return []
    }

    private func scanLibraryMainFolders() -> [LibraryMainFolder] {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]

        let folderURLs = (try? fm.contentsOfDirectory(
            at: docs,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let mainFolders: [LibraryMainFolder] = folderURLs
            .filter { isDirectory($0) }
            .map { mainURL in
                let subfolders = scanSubfolders(in: mainURL)
                return LibraryMainFolder(name: mainURL.lastPathComponent, subfolders: subfolders)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        return mainFolders
    }

    private func scanSubfolders(in mainURL: URL) -> [LibrarySubfolder] {
        let fm = FileManager.default
        let subfolderURLs = (try? fm.contentsOfDirectory(
            at: mainURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let folders: [LibrarySubfolder] = subfolderURLs
            .filter { isDirectory($0) }
            .map { subfolderURL in
                let files = (try? fm.contentsOfDirectory(
                    at: subfolderURL,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []

                let count = files.filter { supportedExtensions.contains($0.pathExtension.lowercased()) }.count

                return LibrarySubfolder(
                    mainFolderName: mainURL.lastPathComponent,
                    name: subfolderURL.lastPathComponent,
                    folderURL: subfolderURL,
                    fileCount: count
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        return folders
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    func addMainFolder(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !savedMainFolders.contains(trimmed) else { return }
        savedMainFolders.append(trimmed)
        savedMainFolders.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        UserDefaults.standard.set(savedMainFolders, forKey: mainFoldersKey)
    }

    func deleteMainFolder(at offsets: IndexSet) {
        let removed = offsets.map { savedMainFolders[$0] }
        savedMainFolders.remove(atOffsets: offsets)
        UserDefaults.standard.set(savedMainFolders, forKey: mainFoldersKey)

        if removed.contains(mainFolder) {
            mainFolder = ""
        }
    }

    private func overlayedPhotoData(from data: Data, fileName: String) -> Data? {
        guard let image = UIImage(data: data) else { return nil }

        let rendererFormat = UIGraphicsImageRendererFormat.default()
        rendererFormat.scale = image.scale
        rendererFormat.opaque = true

        let renderer = UIGraphicsImageRenderer(size: image.size, format: rendererFormat)
        let rendered = renderer.image { context in
            image.draw(in: CGRect(origin: .zero, size: image.size))

            let labelText = fileNameWithoutExtension(fileName)
            let fontSize = max(18, image.size.width * 0.032)
            let padding = max(12, image.size.width * 0.02)

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .left

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraph
            ]

            let textSize = labelText.size(withAttributes: attributes)
            let boxWidth = min(image.size.width - (padding * 2), textSize.width + (padding * 1.6))
            let boxHeight = textSize.height + padding
            let boxRect = CGRect(
                x: padding,
                y: image.size.height - boxHeight - padding,
                width: boxWidth,
                height: boxHeight
            )

            let boxPath = UIBezierPath(roundedRect: boxRect, cornerRadius: padding * 0.45)
            UIColor.black.withAlphaComponent(0.52).setFill()
            boxPath.fill()

            let textRect = CGRect(
                x: boxRect.minX + (padding * 0.8),
                y: boxRect.minY + ((boxRect.height - textSize.height) / 2),
                width: boxRect.width - (padding * 1.2),
                height: textSize.height
            )
            labelText.draw(in: textRect, withAttributes: attributes)

            context.cgContext.flush()
        }

        return rendered.jpegData(compressionQuality: 0.92)
    }

    private func fileNameWithoutExtension(_ fileName: String) -> String {
        URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
    }

    private func files(in folder: URL?) -> [CapturedFile] {
        guard let folder else { return [] }

        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        return urls
            .filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
            .map { url in
                let ext = url.pathExtension.lowercased()
                return CapturedFile(
                    name: url.lastPathComponent,
                    url: url,
                    isVideo: ext == "mp4" || ext == "mov"
                )
            }
            .sorted { lhs, rhs in
                lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    private func detectCaptureBaseName(from files: [CapturedFile], fallback: String) -> String {
        var bestBase = fallback
        var bestIndex = 0

        for file in files {
            let stem = file.url.deletingPathExtension().lastPathComponent
            guard let (base, index) = parseFileStem(stem) else { continue }
            if index >= bestIndex {
                bestIndex = index
                bestBase = base
            }
        }

        return bestBase
    }

    private func parseFileStem(_ stem: String) -> (String, Int)? {
        guard let lastUnderscore = stem.lastIndex(of: "_") else { return nil }
        let base = String(stem[..<lastUnderscore])
        let suffixStart = stem.index(after: lastUnderscore)
        let suffix = String(stem[suffixStart...])
        guard !base.isEmpty, let index = Int(suffix) else { return nil }
        return (base, index)
    }
}

struct CapturedFile: Identifiable {
    let name: String
    let url: URL
    let isVideo: Bool

    var id: String { url.path }
    var displayName: String { url.deletingPathExtension().lastPathComponent }
}
