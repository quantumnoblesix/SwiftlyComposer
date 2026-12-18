#if canImport(UIKit)
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A photo, video or file picked from the "+" menu, copied to a temporary file.
public struct ComposerAttachment: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case image
        case video
        case file
    }

    public var kind: Kind
    /// A copy in the temporary directory, yours to move or delete.
    public var fileURL: URL
    public var contentType: UTType

    public init(kind: Kind, fileURL: URL, contentType: UTType) {
        self.kind = kind
        self.fileURL = fileURL
        self.contentType = contentType
    }

    init(fileURL: URL, contentType: UTType) {
        let kind: Kind = contentType.conforms(to: .image) ? .image : contentType.conforms(to: .movie) ? .video : .file
        self.init(kind: kind, fileURL: fileURL, contentType: contentType)
    }
}

/// An item of the "+" menu: one of the built-in actions or your own.
///
/// ```swift
/// ComposerBar(viewModel: composer) { send($0) }
///     .attachmentActions([
///         .photoLibrary,
///         .camera.title("Take Photo"),
///         .custom(id: "location", title: "Location", image: Image(systemName: "location")) { shareLocation() },
///         .textFormatting,
///     ])
///     .onAttachments { attachments in upload(attachments) }
/// ```
///
/// The photo library, camera and files actions are shown only once the bar
/// has an ``ComposerBar/onAttachments(_:)`` handler to receive what is picked.
public struct ComposerAttachmentAction: Identifiable {
    public enum Kind {
        /// Picks photos and videos with the system picker; needs no permission.
        case photoLibrary
        /// Takes a photo (and a video when the app can record audio). Needs
        /// `NSCameraUsageDescription` in the app's Info.plist; hidden without
        /// it and on devices without a camera.
        case camera
        /// Picks files with the document picker.
        case files
        /// Shows or hides the formatting toolbar.
        case textFormatting
        /// Runs your code.
        case custom(@MainActor () -> Void)
    }

    public let id: String
    public var kind: Kind
    /// The title, or the theme's string for built-in actions when `nil`.
    public var title: String?
    /// The icon, or the theme's icon for built-in actions when `nil`.
    public var image: Image?
    public var role: ButtonRole?

    public init(id: String, kind: Kind, title: String? = nil, image: Image? = nil, role: ButtonRole? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.image = image
        self.role = role
    }

    public static var photoLibrary: Self { Self(id: "photoLibrary", kind: .photoLibrary) }
    public static var camera: Self { Self(id: "camera", kind: .camera) }
    public static var files: Self { Self(id: "files", kind: .files) }
    public static var textFormatting: Self { Self(id: "textFormatting", kind: .textFormatting) }

    /// An action of your own, such as sharing a location or creating a poll.
    public static func custom(id: String, title: String, image: Image? = nil, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) -> Self {
        Self(id: id, kind: .custom(action), title: title, image: image, role: role)
    }

    /// The menu used when the app doesn't choose: photos, camera, files and text formatting.
    public static var defaults: [Self] { [.photoLibrary, .camera, .files, .textFormatting] }

    /// The same action with another title.
    public func title(_ title: String) -> Self {
        var action = self
        action.title = title
        return action
    }

    /// The same action with another icon.
    public func image(_ image: Image) -> Self {
        var action = self
        action.image = image
        return action
    }

    var needsAttachmentHandler: Bool {
        switch kind {
        case .photoLibrary, .camera, .files: true
        case .textFormatting, .custom: false
        }
    }

    func resolvedTitle(_ strings: ComposerStrings) -> String {
        if let title { return title }
        switch kind {
        case .photoLibrary: return strings.photoLibrary
        case .camera: return strings.camera
        case .files: return strings.files
        case .textFormatting: return strings.formatting
        case .custom: return id
        }
    }

    func resolvedImage(_ icons: ComposerTheme.Icons) -> Image? {
        if let image { return image }
        switch kind {
        case .photoLibrary: return icons.photoLibrary
        case .camera: return icons.camera
        case .files: return icons.files
        case .textFormatting: return icons.formatting
        case .custom: return nil
        }
    }
}

/// What the "+" button is.
public enum ComposerLeadingButton {
    /// A menu of ``ComposerAttachmentAction``s, or a formatting toggle when
    /// the only action is text formatting.
    case menu
    /// No button.
    case hidden
}

// MARK: - Pickers

enum AttachmentLoader {
    /// Copies picked photos and videos to temporary files.
    static func load(_ items: [PhotosPickerItem]) async -> [ComposerAttachment] {
        var attachments: [ComposerAttachment] = []
        for item in items {
            if let movie = try? await item.loadTransferable(type: PickedMovie.self) {
                attachments.append(ComposerAttachment(kind: .video, fileURL: movie.url, contentType: movie.contentType))
            } else if let data = try? await item.loadTransferable(type: Data.self) {
                let type = item.supportedContentTypes.first { $0.conforms(to: .image) } ?? .image
                if let url = try? write(data, as: type) {
                    attachments.append(ComposerAttachment(kind: .image, fileURL: url, contentType: type))
                }
            }
        }
        return attachments
    }

    /// Copies files from the document picker, which are only readable for a moment.
    static func load(_ urls: [URL]) -> [ComposerAttachment] {
        urls.compactMap { url in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: url.pathExtension) ?? .data
            guard let copy = try? copyToTemporaryDirectory(url) else { return nil }
            return ComposerAttachment(fileURL: copy, contentType: type)
        }
    }

    static func write(_ data: Data, as type: UTType) throws -> URL {
        let url = uniqueTemporaryURL(extension: type.preferredFilenameExtension ?? "dat")
        try data.write(to: url)
        return url
    }

    static func copyToTemporaryDirectory(_ url: URL) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let copy = directory.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    static func uniqueTemporaryURL(extension pathExtension: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("attachment-\(UUID().uuidString).\(pathExtension)")
    }
}

/// A video from the photo picker, copied out of the picker's temporary file.
private struct PickedMovie: Transferable {
    let url: URL
    let contentType: UTType

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = try AttachmentLoader.copyToTemporaryDirectory(received.file)
            let type = UTType(filenameExtension: copy.pathExtension) ?? .movie
            return PickedMovie(url: copy, contentType: type)
        }
    }
}

/// The system camera, returning a photo or video as an attachment.
struct CameraPicker: UIViewControllerRepresentable {
    let onPick: (ComposerAttachment?) -> Void

    /// Whether the camera can be offered: the device has one and the app explains why it needs it.
    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        var types = [UTType.image.identifier]
        // Videos record sound, which needs the microphone description too.
        if Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil {
            types.append(UTType.movie.identifier)
        }
        picker.mediaTypes = types
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPick: (ComposerAttachment?) -> Void

        init(onPick: @escaping (ComposerAttachment?) -> Void) {
            self.onPick = onPick
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let movie = info[.mediaURL] as? URL, let copy = try? AttachmentLoader.copyToTemporaryDirectory(movie) {
                onPick(ComposerAttachment(kind: .video, fileURL: copy, contentType: UTType(filenameExtension: copy.pathExtension) ?? .movie))
            } else if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9),
                      let url = try? AttachmentLoader.write(data, as: .jpeg) {
                onPick(ComposerAttachment(kind: .image, fileURL: url, contentType: .jpeg))
            } else {
                onPick(nil)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onPick(nil)
        }
    }
}
#endif
