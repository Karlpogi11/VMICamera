import Foundation
import Photos
import ImageIO

struct PhotoLibraryImportItem {
    let mainFolder: String
    let subfolder: String
    let filename: String
    let temporaryURL: URL
    let assetIdentifier: String
    let isVideo: Bool
    let category: String?
    let captureDate: Date?
}

enum PhotoLibraryImportError: LocalizedError {
    case accessDenied

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Photos access is required to restore VMICamera albums."
        }
    }
}

final class PhotoLibrarySaver {
    static let shared = PhotoLibrarySaver()

    private let queue = DispatchQueue(label: "com.vmi.camera.photo-library")

    private init() {}

    func prepareAlbum(named albumName: String) {
        requestAccess { granted in
            guard granted else { return }
            self.queue.async {
                self.ensureAlbum(named: albumName) { _ in }
            }
        }
    }

    func savePhoto(fileURL: URL, albumName: String, completion: ((Bool) -> Void)? = nil) {
        saveAsset(
            albumName: albumName,
            createAsset: {
                PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: fileURL)?.placeholderForCreatedAsset
            },
            completion: completion
        )
    }

    func saveVideo(fileURL: URL, albumName: String, completion: ((Bool) -> Void)? = nil) {
        saveAsset(
            albumName: albumName,
            createAsset: {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)?.placeholderForCreatedAsset
            },
            completion: completion
        )
    }

    func importVMICameraAssets(completion: @escaping (Result<[PhotoLibraryImportItem], Error>) -> Void) {
        requestAccess { granted in
            guard granted else {
                DispatchQueue.main.async {
                    completion(.failure(PhotoLibraryImportError.accessDenied))
                }
                return
            }

            self.queue.async {
                let albums = PHAssetCollection.fetchAssetCollections(
                    with: .album,
                    subtype: .albumRegular,
                    options: nil
                )

                var albumAssets: [(mainFolder: String, subfolder: String, category: String?, asset: PHAsset)] = []
                var seenAssets = Set<String>()

                albums.enumerateObjects { album, _, _ in
                    guard let folders = self.folders(from: album.localizedTitle ?? "") else { return }

                    let assets = PHAsset.fetchAssets(in: album, options: nil)
                    assets.enumerateObjects { asset, _, _ in
                        guard asset.mediaType == .image || asset.mediaType == .video,
                              seenAssets.insert("\(folders.main)/\(folders.sub)/\(asset.localIdentifier)").inserted
                        else { return }
                        albumAssets.append((folders.main, folders.sub, folders.category, asset))
                    }
                }

                guard !albumAssets.isEmpty else {
                    DispatchQueue.main.async { completion(.success([])) }
                    return
                }

                let group = DispatchGroup()
                var importedItems: [PhotoLibraryImportItem] = []
                let resultsQueue = DispatchQueue(label: "com.vmi.camera.photo-import-results")

                for entry in albumAssets {
                    guard let resource = self.primaryResource(for: entry.asset) else { continue }
                    group.enter()

                    let filename = URL(fileURLWithPath: resource.originalFilename).lastPathComponent
                    let safeFilename = filename.isEmpty ? "\(entry.asset.localIdentifier).\(entry.asset.mediaType == .video ? "mov" : "jpg")" : filename
                    let temporaryURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent("vmi_import_\(UUID().uuidString)_\(safeFilename)")
                    let options = PHAssetResourceRequestOptions()
                    options.isNetworkAccessAllowed = true

                    PHAssetResourceManager.default().writeData(
                        for: resource,
                        toFile: temporaryURL,
                        options: options
                    ) { error in
                        if error == nil {
                            let item = PhotoLibraryImportItem(
                                mainFolder: entry.mainFolder,
                                subfolder: entry.subfolder,
                                filename: safeFilename,
                                temporaryURL: temporaryURL,
                                assetIdentifier: entry.asset.localIdentifier,
                                isVideo: entry.asset.mediaType == .video,
                                category: entry.category,
                                captureDate: self.captureDate(for: temporaryURL, asset: entry.asset)
                            )
                            resultsQueue.sync { importedItems.append(item) }
                        } else {
                            try? FileManager.default.removeItem(at: temporaryURL)
                        }
                        group.leave()
                    }
                }

                group.notify(queue: self.queue) {
                    DispatchQueue.main.async {
                        completion(.success(importedItems))
                    }
                }
            }
        }
    }

    private func saveAsset(
        albumName: String,
        createAsset: @escaping () -> PHObjectPlaceholder?,
        completion: ((Bool) -> Void)?
    ) {
        requestAccess { granted in
            guard granted else {
                completion?(false)
                return
            }
            self.queue.async {
                self.ensureAlbum(named: albumName) { album in
                    guard let album else {
                        completion?(false)
                        return
                    }
                    PHPhotoLibrary.shared().performChanges({
                        guard
                            let placeholder = createAsset(),
                            let albumChangeRequest = PHAssetCollectionChangeRequest(for: album)
                        else { return }
                        albumChangeRequest.addAssets([placeholder] as NSArray)
                    }, completionHandler: { success, _ in
                        completion?(success)
                    })
                }
            }
        }
    }

    private func requestAccess(completion: @escaping (Bool) -> Void) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch status {
        case .authorized, .limited:
            completion(true)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                completion(newStatus == .authorized || newStatus == .limited)
            }
        default:
            completion(false)
        }
    }

    private func ensureAlbum(named albumName: String, completion: @escaping (PHAssetCollection?) -> Void) {
        if let album = fetchAlbum(named: albumName) {
            completion(album)
            return
        }

        var placeholder: PHObjectPlaceholder?
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
            placeholder = request.placeholderForCreatedAssetCollection
        }, completionHandler: { success, _ in
            guard success, let placeholder else {
                completion(nil)
                return
            }
            let result = PHAssetCollection.fetchAssetCollections(
                withLocalIdentifiers: [placeholder.localIdentifier],
                options: nil
            )
            completion(result.firstObject)
        })
    }

    private func fetchAlbum(named albumName: String) -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", albumName)
        options.fetchLimit = 1
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
    }

    private func folders(from albumTitle: String) -> (main: String, sub: String, category: String?)? {
        let prefix = "VMICamera - "
        guard albumTitle.hasPrefix(prefix) else { return nil }

        let parts = String(albumTitle.dropFirst(prefix.count))
            .components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count >= 2 else { return nil }

        let category = parts.last.flatMap { categoryCodes.contains($0.uppercased()) ? $0.uppercased() : nil }
        let folderParts = category == nil ? parts : Array(parts.dropLast())
        guard folderParts.count >= 2 else { return nil }

        let main = folderParts[0]
        let sub = folderParts.dropFirst().joined(separator: " - ")
        guard !main.isEmpty, !sub.isEmpty else { return nil }
        return (main, sub, category)
    }

    private let categoryCodes = ["KBB", "SK", "QSL", "MI", "PA"]

    private func captureDate(for fileURL: URL, asset: PHAsset) -> Date? {
        if asset.mediaType == .image,
           let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            let metadataDate = [
                exif?[kCGImagePropertyExifDateTimeOriginal],
                exif?[kCGImagePropertyExifDateTimeDigitized],
                tiff?[kCGImagePropertyTIFFDateTime]
            ]
            .compactMap { $0 as? String }
            .compactMap(parseMetadataDate)
            .first

            if let metadataDate {
                return metadataDate
            }
        }

        return asset.creationDate
    }

    private func parseMetadataDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: value)
    }

    private func primaryResource(for asset: PHAsset) -> PHAssetResource? {
        let resources = PHAssetResource.assetResources(for: asset)
        if asset.mediaType == .video {
            return resources.first { $0.type == .video } ?? resources.first
        }
        return resources.first { $0.type == .photo || $0.type == .fullSizePhoto } ?? resources.first
    }
}
