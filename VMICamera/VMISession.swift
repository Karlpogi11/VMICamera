import SwiftUI
import Combine
import AVFoundation
import UIKit
import ImageIO
import UniformTypeIdentifiers

struct LibrarySubfolder: Identifiable, Hashable {
    let mainFolderName: String
    let name: String
    let folderURL: URL
    let fileCount: Int
    let createdAt: Date
    let category: String?
    let isDone: Bool
    let isUploaded: Bool
    let relativePath: String

    var id: String { folderURL.path }

    var locationDescription: String { "\(mainFolderName)/\(relativePath)" }
}

struct LibraryMainFolder: Identifiable, Hashable {
    let name: String
    let subfolders: [LibrarySubfolder]

    var id: String { name.lowercased() }
    var totalFiles: Int { subfolders.reduce(0) { $0 + $1.fileCount } }
}

struct LibraryCaptureDate: Identifiable, Hashable {
    let mainFolderName: String
    let datePathComponent: String
    let subfolders: [LibrarySubfolder]

    var id: String { "\(mainFolderName)/\(datePathComponent)" }
    var totalFiles: Int { subfolders.reduce(0) { $0 + $1.fileCount } }
}

enum CaptureImageSizeOption: String, CaseIterable, Identifiable {
    case original
    case below1mb
    case below500kb
    case below300kb

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Original"
        case .below1mb: return "Below 1 MB"
        case .below500kb: return "Below 500 KB"
        case .below300kb: return "Below 300 KB"
        }
    }

    var detail: String {
        switch self {
        case .original:
            return "Highest detail, no extra shrink"
        case .below1mb:
            return "Balanced quality and size"
        case .below500kb:
            return "Smaller file with good detail"
        case .below300kb:
            return "Smallest file, more compression"
        }
    }

    var targetByteCount: Int? {
        switch self {
        case .original: return nil
        case .below1mb: return 950_000
        case .below500kb: return 480_000
        case .below300kb: return 285_000
        }
    }

    var minimumQuality: CGFloat {
        switch self {
        case .original: return 1.0
        case .below1mb: return 0.88
        case .below500kb: return 0.82
        case .below300kb: return 0.76
        }
    }

    var minimumScaleFactor: CGFloat {
        switch self {
        case .original: return 1.0
        case .below1mb: return 0.80
        case .below500kb: return 0.72
        case .below300kb: return 0.64
        }
    }
}

enum CapturePreferenceKeys {
    static let imageSize = "capture.image.size"
}

class VMISession: ObservableObject {
    // Folder structure
    @Published var mainFolder: String = ""       // e.g. Karl
    @Published var activeSubfolder: String = ""  // e.g. 20012345_05-09-26
    @Published var selectedCategoryForNewFolder: String?

    // File naming
    @Published var arNumber: String = ""         // e.g. 20012345
    @Published var captureLabel: String = ""     // e.g. DOA, Part 2, Box photos
    @Published var captureDate: Date = Date()
    @Published var captureCounter: Int = 1
    @Published private(set) var sessionCaptureBaseName: String = ""

    // Capture state
    @Published var capturedFiles: [CapturedFile] = []
    @Published var isSessionActive: Bool = false
    @Published var libraryMainFolders: [LibraryMainFolder] = []
    @Published var postSessionMainFolder: String?
    @Published var lastStorageError: String?

    // Saved folder list
    @Published var savedMainFolders: [String] = []

    private let mainFoldersKey = "vmi_main_folders"
    private let supportedExtensions = Set(["jpg", "jpeg", "heic", "png", "mp4", "mov"])
    private let imageExtensions = Set(["jpg", "jpeg", "heic", "png"])
    private let categoryCodes = ["KBB", "SK", "QSL", "MI", "PA"]
    private let subfolderMetadataFileName = ".vmicamera.meta.json"
    private let ioQueue = DispatchQueue(label: "com.vmi.camera.session-io", qos: .utility)
    private let captureSaveQueue = DispatchQueue(label: "com.vmi.camera.capture-save", qos: .userInitiated)
    private var activeFolderURL: URL?

    private struct SubfolderMetadata: Codable {
        var category: String?
        var done: Bool?
        var uploaded: Bool?

        init(category: String? = nil, done: Bool? = nil, uploaded: Bool? = nil) {
            self.category = category
            self.done = done
            self.uploaded = uploaded
        }
    }

    private struct FileReservation {
        let folderURL: URL
        let baseName: String
    }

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
        "\(safeFolderComponent(arNumber))_\(dateString)"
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
        let baseName = "VMICamera - \(mainFolder) - \(activeSubfolder)"
        guard let category = normalizedCategoryCode(from: selectedCategoryForNewFolder) else {
            return baseName
        }
        return "\(baseName) - \(category)"
    }

    func nextFileName(ext: String) -> String {
        "\(activeCaptureBaseName)_\(captureCounter).\(ext)"
    }

    var sessionFolderURL: URL? {
        guard !mainFolder.isEmpty, !activeSubfolder.isEmpty else { return nil }
        if let activeFolderURL {
            return activeFolderURL
        }
        return documentsURL
            .appendingPathComponent(mainFolder)
            .appendingPathComponent(activeSubfolder)
    }

    var mainFolderURL: URL? {
        guard !mainFolder.isEmpty else { return nil }
        return documentsURL.appendingPathComponent(mainFolder)
    }

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func captureFolderName(reference: String, label: String = "") -> String {
        let safeReference = safeFolderComponent(reference)
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty else { return safeReference }
        return "\(safeReference) — \(safeFolderComponent(trimmedLabel))"
    }

    func folderPathComponents(mainFolder: String, category: String?, date: Date, arNumber: String, label: String = "") -> [String] {
        [
            safeFolderComponent(mainFolder),
            safeFolderComponent(category ?? "Uncategorized"),
            folderDateString(for: date),
            captureFolderName(reference: arNumber, label: label)
        ]
    }

    private func folderDateString(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // MARK: - Actions

    func startSession() {
        let trimmedMainFolder = mainFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAR = arNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMainFolder.isEmpty,
              !trimmedAR.isEmpty,
              let category = normalizedCategoryCode(from: selectedCategoryForNewFolder),
              categoryCodes.contains(category) else { return }

        mainFolder = trimmedMainFolder
        arNumber = trimmedAR
        sessionCaptureBaseName = baseFileName
        isSessionActive = true
        let dateFolderURL = documentsURL
            .appendingPathComponent(safeFolderComponent(trimmedMainFolder), isDirectory: true)
            .appendingPathComponent(safeFolderComponent(category), isDirectory: true)
            .appendingPathComponent(folderDateString(for: captureDate), isDirectory: true)
        activeSubfolder = uniqueSubfolderName(
            for: captureFolderName(reference: trimmedAR, label: captureLabel),
            in: dateFolderURL
        )
        activeFolderURL = dateFolderURL.appendingPathComponent(activeSubfolder, isDirectory: true)
        createSessionFolder()
        if let subfolderURL = sessionFolderURL {
            _ = writeCategory(selectedCategoryForNewFolder, to: subfolderURL, refreshAfterWrite: false)
            _ = writeDone(false, to: subfolderURL, refreshAfterWrite: false)
        }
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
        activeFolderURL = subfolders(forMainFolder: trimmedMain)
            .first(where: { $0.name.caseInsensitiveCompare(trimmedSubfolder) == .orderedSame })?.folderURL
        selectedCategoryForNewFolder = subfolders(forMainFolder: trimmedMain)
            .first(where: { $0.name.caseInsensitiveCompare(trimmedSubfolder) == .orderedSame })?.category
        createSessionFolder()
        if let subfolderURL = sessionFolderURL {
            _ = writeDone(false, to: subfolderURL, refreshAfterWrite: false)
        }

        let existingFiles = files(in: sessionFolderURL)
        sessionCaptureBaseName = detectCaptureBaseName(from: existingFiles, fallback: trimmedSubfolder)

        isSessionActive = true
        refreshCapturedFiles()
        refreshLibrary()
        captureCounter = nextCaptureCounter(from: capturedFiles)
    }

    func startSession(folder: LibrarySubfolder) {
        guard !folder.mainFolderName.isEmpty, !folder.name.isEmpty else { return }
        mainFolder = folder.mainFolderName
        activeSubfolder = folder.name
        activeFolderURL = folder.folderURL
        selectedCategoryForNewFolder = folder.category
        createSessionFolder()
        _ = writeDone(false, to: folder.folderURL, refreshAfterWrite: false)

        let existingFiles = files(in: folder.folderURL)
        sessionCaptureBaseName = detectCaptureBaseName(from: existingFiles, fallback: folder.name)
        isSessionActive = true
        refreshCapturedFiles()
        refreshLibrary()
        captureCounter = nextCaptureCounter(from: capturedFiles)
    }

    func finishSession() {
        let finishedMainFolder = mainFolder
        if let subfolderURL = sessionFolderURL {
            _ = writeDone(true, to: subfolderURL, refreshAfterWrite: false)
        }

        postSessionMainFolder = finishedMainFolder
        arNumber = ""
        captureLabel = ""
        captureDate = Date()
        captureCounter = 1
        sessionCaptureBaseName = ""
        selectedCategoryForNewFolder = nil
        activeFolderURL = nil
        capturedFiles = []
        activeSubfolder = ""
        isSessionActive = false
        refreshLibrary()
    }

    func resetSession() {
        finishSession()
    }

    private func createSessionFolder() {
        guard let url = sessionFolderURL else { return }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            reportStorageError("Unable to create capture folder: \(error.localizedDescription)")
        }
    }

    private func safeFolderComponent(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitized = trimmed.replacingOccurrences(of: "/", with: "-")
        return sanitized.isEmpty ? "Restored" : sanitized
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

    func savePhotoFile(
        data: Data,
        imageSizeOption: CaptureImageSizeOption,
        completion: @escaping (URL?) -> Void
    ) {
        guard let reservation = reserveNextFileReservation() else {
            DispatchQueue.main.async {
                completion(nil)
            }
            return
        }

        captureSaveQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async {
                    completion(nil)
                }
                return
            }

            autoreleasepool {
                do {
                    try FileManager.default.createDirectory(
                        at: reservation.folderURL,
                        withIntermediateDirectories: true
                    )
                } catch {
                    self.reportStorageError("Unable to create capture folder: \(error.localizedDescription)")
                    DispatchQueue.main.async { completion(nil) }
                    return
                }

                guard let payload = self.optimizedImagePayload(
                    from: data,
                    fileNameBase: reservation.baseName,
                    sizeOption: imageSizeOption
                ) else {
                    DispatchQueue.main.async {
                        completion(nil)
                    }
                    return
                }

                let name = "\(reservation.baseName).\(payload.fileExtension)"
                let destination = reservation.folderURL.appendingPathComponent(name)

                do {
                    try payload.data.write(to: destination, options: .atomic)
                    let file = CapturedFile(name: name, url: destination, isVideo: false)
                    DispatchQueue.main.async {
                        self.capturedFiles.append(file)
                        self.refreshLibrary()
                        completion(destination)
                    }
                } catch {
                    self.reportStorageError("Unable to save photo: \(error.localizedDescription)")
                    DispatchQueue.main.async {
                        completion(nil)
                    }
                }
            }
        }
    }

    func saveVideoFile(from tempURL: URL, ext: String = "mp4") -> URL? {
        let normalizedExt = ext.lowercased()
        guard let reservation = reserveNextFileReservation() else { return nil }
        let name = "\(reservation.baseName).\(normalizedExt)"
        let destination = reservation.folderURL.appendingPathComponent(name)

        do {
            try FileManager.default.createDirectory(
                at: reservation.folderURL,
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: tempURL, to: destination)
            let file = CapturedFile(name: name, url: destination, isVideo: true)
            DispatchQueue.main.async {
                self.capturedFiles.append(file)
                self.refreshLibrary()
            }
            return destination
        } catch {
            reportStorageError("Unable to save video: \(error.localizedDescription)")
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
        deleteSubfolders([folder])
    }

    @discardableResult
    func deleteSubfolders(_ folders: [LibrarySubfolder]) -> Bool {
        let uniqueFolders = Dictionary(
            folders.map { ($0.id, $0) },
            uniquingKeysWith: { current, _ in current }
        ).values
        guard !uniqueFolders.isEmpty else { return true }

        var allSucceeded = true
        var deletedActiveFolder = false

        for folder in uniqueFolders {
            do {
                if FileManager.default.fileExists(atPath: folder.folderURL.path) {
                    try FileManager.default.removeItem(at: folder.folderURL)
                }

                if self.mainFolder.caseInsensitiveCompare(folder.mainFolderName) == .orderedSame,
                   self.activeSubfolder.caseInsensitiveCompare(folder.name) == .orderedSame {
                    deletedActiveFolder = true
                }
            } catch {
                allSucceeded = false
            }
        }

        DispatchQueue.main.async {
            if deletedActiveFolder {
                self.capturedFiles = []
                self.captureCounter = 1
                self.sessionCaptureBaseName = ""
                self.activeSubfolder = ""
                self.isSessionActive = false
            }
            self.refreshLibrary()
        }

        return allSucceeded
    }

    @discardableResult
    func renameSubfolder(_ folder: LibrarySubfolder, to newName: String) -> Bool {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedName.contains("/") else {
            return false
        }

        if trimmedName.caseInsensitiveCompare(folder.name) == .orderedSame {
            return true
        }

        let destinationURL = folder.folderURL
            .deletingLastPathComponent()
            .appendingPathComponent(trimmedName, isDirectory: true)

        guard !FileManager.default.fileExists(atPath: destinationURL.path) else {
            return false
        }

        do {
            try FileManager.default.moveItem(at: folder.folderURL, to: destinationURL)

            DispatchQueue.main.async {
                if self.mainFolder.caseInsensitiveCompare(folder.mainFolderName) == .orderedSame,
                   self.activeSubfolder.caseInsensitiveCompare(folder.name) == .orderedSame {
                    self.activeSubfolder = trimmedName
                    self.refreshCapturedFiles()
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

    func captureDates(forMainFolder name: String) -> [LibraryCaptureDate] {
        let grouped = Dictionary(grouping: subfolders(forMainFolder: name)) { folder in
            datePathComponent(for: folder) ?? folderDateString(for: folder.createdAt)
        }

        return grouped.map { date, folders in
            LibraryCaptureDate(
                mainFolderName: name,
                datePathComponent: date,
                subfolders: folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            )
        }
        .sorted { $0.datePathComponent > $1.datePathComponent }
    }

    func suggestedRename(for folder: LibrarySubfolder) -> String {
        guard let category = folder.category?.trimmingCharacters(in: .whitespacesAndNewlines),
              !category.isEmpty else {
            return folder.name
        }

        let date = datePathComponent(for: folder) ?? folderDateString(for: folder.createdAt)
        return "\(category) \(date)"
    }

    func makeDateExport(for date: LibraryCaptureDate) throws -> URL {
        let fm = FileManager.default
        let exportRoot = fm.temporaryDirectory
            .appendingPathComponent("VMICameraShare", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(date.datePathComponent, isDirectory: true)

        try fm.createDirectory(at: exportRoot, withIntermediateDirectories: true)

        for folder in date.subfolders {
            let category = safeFolderComponent(folder.category ?? "Uncategorized")
            let categoryURL = exportRoot.appendingPathComponent(category, isDirectory: true)
            try fm.createDirectory(at: categoryURL, withIntermediateDirectories: true)

            let destinationURL = categoryURL
                .appendingPathComponent(folder.name, isDirectory: true)
            try fm.copyItem(at: folder.folderURL, to: destinationURL)
        }

        return exportRoot
    }

    private func datePathComponent(for folder: LibrarySubfolder) -> String? {
        let components = folder.relativePath.split(separator: "/").map(String.init)
        return components.first(where: isFolderDate)
    }

    private func isFolderDate(_ value: String) -> Bool {
        guard value.count == 10 else { return false }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter.date(from: value) != nil
    }

    func inferredCategory(for folderName: String) -> String? {
        let upper = folderName.uppercased()
        let tokens = upper
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        if let tokenMatch = tokens.first(where: categoryCodes.contains) {
            return tokenMatch
        }

        for code in categoryCodes where upper.hasPrefix(code) {
            guard upper.count > code.count else { return code }
            let nextIndex = upper.index(upper.startIndex, offsetBy: code.count)
            if !upper[nextIndex].isLetter {
                return code
            }
        }

        return nil
    }

    struct PhotoLibraryRestoreSummary {
        var imported = 0
        var skipped = 0
        var failed = 0
        var categoriesRestored = 0
    }

    func restorePhotoLibraryItems(
        _ items: [PhotoLibraryImportItem],
        completion: @escaping (PhotoLibraryRestoreSummary) -> Void
    ) {
        captureSaveQueue.async { [weak self] in
            guard let self else { return }
            var summary = PhotoLibraryRestoreSummary()
            var restoredCategories = Set<String>()

            for item in items {
                let mainFolder = self.safeFolderComponent(item.mainFolder)
                let subfolder = self.safeFolderComponent(item.subfolder)
                let category = self.normalizedCategoryCode(from: item.category)
                    .flatMap { self.categoryCodes.contains($0) ? $0 : nil }
                    ?? self.inferredCategory(for: "\(mainFolder) \(subfolder)")
                    ?? "Uncategorized"
                let dateFolder = self.folderDateString(for: item.captureDate ?? Date())
                let folderURL = self.documentsURL
                    .appendingPathComponent(mainFolder, isDirectory: true)
                    .appendingPathComponent(category, isDirectory: true)
                    .appendingPathComponent(dateFolder, isDirectory: true)
                    .appendingPathComponent(subfolder, isDirectory: true)
                let filename = URL(fileURLWithPath: item.filename).lastPathComponent
                let destination = folderURL.appendingPathComponent(filename)
                let legacyDestination = self.documentsURL
                    .appendingPathComponent(mainFolder, isDirectory: true)
                    .appendingPathComponent(subfolder, isDirectory: true)
                    .appendingPathComponent(filename)

                do {
                    try FileManager.default.createDirectory(
                        at: folderURL,
                        withIntermediateDirectories: true
                    )

                    if FileManager.default.fileExists(atPath: destination.path) {
                        summary.skipped += 1
                        try? FileManager.default.removeItem(at: item.temporaryURL)
                    } else {
                        try FileManager.default.moveItem(at: item.temporaryURL, to: destination)
                        summary.imported += 1
                    }

                    if legacyDestination.standardizedFileURL.path != destination.standardizedFileURL.path,
                       FileManager.default.fileExists(atPath: legacyDestination.path) {
                        try? FileManager.default.removeItem(at: legacyDestination)
                    }

                    if category != "Uncategorized",
                       self.writeCategory(category, to: folderURL, refreshAfterWrite: false) {
                        restoredCategories.insert(folderURL.path)
                    }
                } catch {
                    summary.failed += 1
                    try? FileManager.default.removeItem(at: item.temporaryURL)
                }
            }

            summary.categoriesRestored = restoredCategories.count

            DispatchQueue.main.async {
                self.refreshLibrary()
                completion(summary)
            }
        }
    }

    var availableCategoryCodes: [String] {
        categoryCodes
    }

    @discardableResult
    func setCategory(_ category: String?, for folder: LibrarySubfolder) -> Bool {
        let normalizedCategory = normalizedCategoryCode(from: category)
        if let normalizedCategory, !categoryCodes.contains(normalizedCategory) {
            return false
        }

        let destinationURL = folderURL(for: folder, movedToCategory: normalizedCategory)
        let sourcePath = folder.folderURL.standardizedFileURL.path
        let destinationPath = destinationURL.standardizedFileURL.path

        if sourcePath == destinationPath {
            return writeCategory(normalizedCategory, to: folder.folderURL, refreshAfterWrite: true)
        }

        let fm = FileManager.default
        guard !fm.fileExists(atPath: destinationURL.path) else {
            return false
        }

        do {
            try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: folder.folderURL, to: destinationURL)

            guard writeCategory(normalizedCategory, to: destinationURL, refreshAfterWrite: false) else {
                return false
            }

            DispatchQueue.main.async {
                if self.activeFolderURL?.standardizedFileURL.path == sourcePath {
                    self.activeFolderURL = destinationURL
                    self.selectedCategoryForNewFolder = normalizedCategory
                    self.refreshCapturedFiles()
                }

                self.refreshLibrary()
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func setUploaded(_ uploaded: Bool, for folder: LibrarySubfolder) -> Bool {
        setUploaded(uploaded, for: [folder])
    }

    @discardableResult
    func setUploaded(_ uploaded: Bool, for folders: [LibrarySubfolder]) -> Bool {
        let uniqueFolders = Dictionary(
            folders.map { ($0.id, $0) },
            uniquingKeysWith: { current, _ in current }
        ).values
        guard !uniqueFolders.isEmpty else { return true }

        var allSucceeded = true

        for folder in uniqueFolders {
            let updated = updateSubfolderMetadata(
                for: folder.folderURL,
                refreshAfterWrite: false,
                mutate: { metadata in
                    metadata.uploaded = uploaded ? true : nil
                })
            if !updated {
                allSucceeded = false
            }
        }

        DispatchQueue.main.async {
            self.refreshLibrary()
        }

        return allSucceeded
    }

    @discardableResult
    private func writeCategory(_ category: String?, to subfolderURL: URL, refreshAfterWrite: Bool) -> Bool {
        let normalizedCategory = normalizedCategoryCode(from: category)
        if let normalizedCategory, !categoryCodes.contains(normalizedCategory) {
            return false
        }

        return updateSubfolderMetadata(
            for: subfolderURL,
            refreshAfterWrite: refreshAfterWrite
        ) { metadata in
            metadata.category = normalizedCategory
        }
    }

    private func folderURL(for folder: LibrarySubfolder, movedToCategory category: String?) -> URL {
        let targetCategory = safeFolderComponent(category ?? "Uncategorized")
        var relativeComponents = folder.relativePath
            .split(separator: "/")
            .map(String.init)

        let mainFolderURL = relativeComponents.reduce(folder.folderURL) { url, _ in
            url.deletingLastPathComponent()
        }

        if relativeComponents.count >= 3 {
            relativeComponents[0] = targetCategory
        } else if relativeComponents.first?.caseInsensitiveCompare(targetCategory) != .orderedSame {
            relativeComponents.insert(targetCategory, at: 0)
        }

        return relativeComponents.reduce(mainFolderURL) { url, component in
            url.appendingPathComponent(component, isDirectory: true)
        }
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
        var folders: [LibrarySubfolder] = []
        scanSessionFolders(
            under: mainURL,
            mainFolderName: mainURL.lastPathComponent,
            relativeComponents: [],
            into: &folders
        )

        return folders.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.locationDescription.localizedStandardCompare(rhs.locationDescription) == .orderedAscending
        }
    }

    private func scanSessionFolders(
        under parentURL: URL,
        mainFolderName: String,
        relativeComponents: [String],
        into folders: inout [LibrarySubfolder]
    ) {
        let fm = FileManager.default
        let childURLs = (try? fm.contentsOfDirectory(
            at: parentURL,
            includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        for childURL in childURLs where isDirectory(childURL) {
            let files = (try? fm.contentsOfDirectory(
                at: childURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
            let fileCount = files.filter { supportedExtensions.contains($0.pathExtension.lowercased()) }.count
            let metadata = readSubfolderMetadata(for: childURL)
            let isSessionFolder = fileCount > 0 || metadata != nil
            let childComponents = relativeComponents + [childURL.lastPathComponent]

            if isSessionFolder {
                let resourceValues = try? childURL.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                let createdAt = resourceValues?.creationDate ?? resourceValues?.contentModificationDate ?? .distantPast
                let categoryHint = childComponents.count >= 3 ? childComponents[0] : childURL.lastPathComponent
                let category = readCategory(from: metadata, folderName: categoryHint)

                folders.append(LibrarySubfolder(
                    mainFolderName: mainFolderName,
                    name: childURL.lastPathComponent,
                    folderURL: childURL,
                    fileCount: fileCount,
                    createdAt: createdAt,
                    category: category,
                    isDone: metadata?.done == true,
                    isUploaded: metadata?.uploaded == true,
                    relativePath: childComponents.joined(separator: "/")
                ))
            } else {
                scanSessionFolders(
                    under: childURL,
                    mainFolderName: mainFolderName,
                    relativeComponents: childComponents,
                    into: &folders
                )
            }
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private func subfolderMetadataURL(for subfolderURL: URL) -> URL {
        subfolderURL.appendingPathComponent(subfolderMetadataFileName, isDirectory: false)
    }

    private func readSubfolderMetadata(for subfolderURL: URL) -> SubfolderMetadata? {
        let metadataURL = subfolderMetadataURL(for: subfolderURL)

        guard let data = try? Data(contentsOf: metadataURL) else {
            return nil
        }

        return try? JSONDecoder().decode(SubfolderMetadata.self, from: data)
    }

    private func readCategory(from metadata: SubfolderMetadata?, folderName: String) -> String? {
        if let normalized = normalizedCategoryCode(from: metadata?.category),
           categoryCodes.contains(normalized) {
            return normalized
        }

        return inferredCategory(for: folderName)
    }

    @discardableResult
    private func updateSubfolderMetadata(
        for subfolderURL: URL,
        refreshAfterWrite: Bool,
        mutate: (inout SubfolderMetadata) -> Void
    ) -> Bool {
        let metadataURL = subfolderMetadataURL(for: subfolderURL)
        var metadata = readSubfolderMetadata(for: subfolderURL) ?? SubfolderMetadata()
        mutate(&metadata)

        do {
            if metadata.category == nil, metadata.uploaded == nil {
                if FileManager.default.fileExists(atPath: metadataURL.path) {
                    try FileManager.default.removeItem(at: metadataURL)
                }
            } else {
                let data = try JSONEncoder().encode(metadata)
                try data.write(to: metadataURL, options: .atomic)
            }

            if refreshAfterWrite {
                DispatchQueue.main.async {
                    self.refreshLibrary()
                }
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    private func writeDone(_ done: Bool, to subfolderURL: URL, refreshAfterWrite: Bool) -> Bool {
        updateSubfolderMetadata(
            for: subfolderURL,
            refreshAfterWrite: refreshAfterWrite
        ) { metadata in
            metadata.done = done ? true : nil
        }
    }

    func consumePostSessionMainFolder() -> String? {
        defer { postSessionMainFolder = nil }
        return postSessionMainFolder
    }

    private func normalizedCategoryCode(from value: String?) -> String? {
        guard let value else { return nil }
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return normalized.isEmpty ? nil : normalized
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

    private struct EncodedImagePayload {
        let data: Data
        let fileExtension: String
    }

    private func reserveNextFileReservation() -> FileReservation? {
        if Thread.isMainThread {
            return reserveNextFileReservationOnMain()
        }

        return DispatchQueue.main.sync {
            reserveNextFileReservationOnMain()
        }
    }

    private func reserveNextFileReservationOnMain() -> FileReservation? {
        guard let folder = sessionFolderURL else { return nil }
        let reservation = FileReservation(
            folderURL: folder,
            baseName: "\(activeCaptureBaseName)_\(captureCounter)"
        )
        captureCounter += 1
        return reservation
    }

    private func reportStorageError(_ message: String) {
        DispatchQueue.main.async {
            self.lastStorageError = message
        }
    }

    private func optimizedImagePayload(
        from data: Data,
        fileNameBase: String,
        sizeOption: CaptureImageSizeOption
    ) -> EncodedImagePayload? {
        autoreleasepool {
            guard let image = UIImage(data: data) else { return nil }

            let rendererFormat = UIGraphicsImageRendererFormat.default()
            rendererFormat.scale = image.scale
            rendererFormat.opaque = true

            let renderer = UIGraphicsImageRenderer(size: image.size, format: rendererFormat)
            let rendered = renderer.image { context in
                image.draw(in: CGRect(origin: .zero, size: image.size))

                let labelText = overlayLabelText(from: fileNameBase)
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

            if let targetByteCount = sizeOption.targetByteCount {
                if let heicData = compressedImageData(
                    from: rendered,
                    targetByteCount: targetByteCount,
                    preferredType: .heic,
                    minimumQuality: sizeOption.minimumQuality,
                    minimumScaleFactor: sizeOption.minimumScaleFactor
                ) {
                    return EncodedImagePayload(data: heicData, fileExtension: "heic")
                }

                if let jpegData = compressedImageData(
                    from: rendered,
                    targetByteCount: targetByteCount,
                    preferredType: .jpeg,
                    minimumQuality: sizeOption.minimumQuality,
                    minimumScaleFactor: sizeOption.minimumScaleFactor
                ) {
                    return EncodedImagePayload(data: jpegData, fileExtension: "jpg")
                }
            } else {
                if let heicData = encodedData(rendered, quality: 1.0, preferredType: .heic) {
                    return EncodedImagePayload(data: heicData, fileExtension: "heic")
                }

                if let jpegData = encodedData(rendered, quality: 1.0, preferredType: .jpeg) {
                    return EncodedImagePayload(data: jpegData, fileExtension: "jpg")
                }
            }

            return nil
        }
    }

    // Keep the saved photo under a soft size cap without lowering quality more than needed.
    private func compressedImageData(
        from image: UIImage,
        targetByteCount: Int,
        preferredType: UTType,
        minimumQuality: CGFloat,
        minimumScaleFactor: CGFloat
    ) -> Data? {
        var workingImage = image
        var scaleFactor: CGFloat = 1.0
        var bestData: Data?

        while scaleFactor >= minimumScaleFactor {
            if let data = bestEncodedData(
                for: workingImage,
                targetByteCount: targetByteCount,
                preferredType: preferredType,
                minimumQuality: minimumQuality
            ) {
                bestData = data
                if data.count <= targetByteCount {
                    return data
                }
            }

            scaleFactor *= 0.92
            workingImage = resizedImage(image, scaleFactor: scaleFactor)
        }

        return bestData ?? bestEncodedData(
            for: workingImage,
            targetByteCount: targetByteCount,
            preferredType: preferredType,
            minimumQuality: minimumQuality
        )
    }

    private func bestEncodedData(
        for image: UIImage,
        targetByteCount: Int,
        preferredType: UTType,
        minimumQuality: CGFloat
    ) -> Data? {
        let maximumQuality: CGFloat = 0.98

        guard let minimumData = encodedData(image, quality: minimumQuality, preferredType: preferredType) else {
            return nil
        }

        if minimumData.count > targetByteCount {
            return minimumData
        }

        var lower = minimumQuality
        var upper = maximumQuality
        var bestData = minimumData

        for _ in 0..<7 {
            let quality = (lower + upper) / 2
            guard let data = encodedData(image, quality: quality, preferredType: preferredType) else { break }

            if data.count <= targetByteCount {
                bestData = data
                lower = quality
            } else {
                upper = quality
            }
        }

        return bestData
    }

    private func encodedData(_ image: UIImage, quality: CGFloat, preferredType: UTType) -> Data? {
        guard let cgImage = image.cgImage else {
            return preferredType == .jpeg ? image.jpegData(compressionQuality: quality) : nil
        }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, preferredType.identifier as CFString, 1, nil) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            return nil
        }

        return data as Data
    }

    private func resizedImage(_ image: UIImage, scaleFactor: CGFloat) -> UIImage {
        let newSize = CGSize(
            width: max(1, image.size.width * scaleFactor),
            height: max(1, image.size.height * scaleFactor)
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        format.opaque = true

        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    private func fileNameWithoutExtension(_ fileName: String) -> String {
        URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
    }

    private func overlayLabelText(from fileName: String) -> String {
        fileNameWithoutExtension(fileName).replacingOccurrences(of: "_", with: " | ")
    }

    private func uniqueSubfolderName(for baseName: String, in parentURL: URL) -> String {
        do {
            try FileManager.default.createDirectory(at: parentURL, withIntermediateDirectories: true)
        } catch {
            reportStorageError("Unable to create capture folder: \(error.localizedDescription)")
        }

        if !folderExists(named: baseName, in: parentURL) {
            return baseName
        }

        var index = 1
        while folderExists(named: "\(baseName)(\(index))", in: parentURL) {
            index += 1
        }
        return "\(baseName)(\(index))"
    }

    private func folderExists(named folderName: String, in parentURL: URL) -> Bool {
        let folderURL = parentURL.appendingPathComponent(folderName, isDirectory: true)
        return FileManager.default.fileExists(atPath: folderURL.path)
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
