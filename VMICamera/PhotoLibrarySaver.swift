import Foundation
import Photos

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
}
