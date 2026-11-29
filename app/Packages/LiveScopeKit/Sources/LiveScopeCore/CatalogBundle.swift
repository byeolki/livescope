import Foundation

/// The `FeatureCatalog/` folder (04 section 4): `catalog.json`, `thumbs.bin`, `attributions.json` and
/// `classes.json`. `decoder.f16` is read by the causal view (w3) and is not loaded here.
public struct CatalogBundle: Sendable {
    /// One photo credit; `thumbs` entries point at these by index.
    public struct Attribution: Codable, Equatable, Sendable {
        public let imageID: String
        public let author: String
        public let authorURL: String
        public let originalURL: String
        public let license: String

        public init(imageID: String, author: String, authorURL: String, originalURL: String, license: String) {
            self.imageID = imageID
            self.author = author
            self.authorURL = authorURL
            self.originalURL = originalURL
            self.license = license
        }

        enum CodingKeys: String, CodingKey {
            case imageID = "imageId", author, authorURL = "authorUrl", originalURL = "originalUrl", license
        }
    }

    public enum LoadError: Error, Equatable, CustomStringConvertible {
        case missingFile(String)
        case invalid(file: String, detail: String)

        public var description: String {
            switch self {
            case .missingFile(let name): "catalog: \(name) is missing"
            case .invalid(let file, let detail): "catalog: \(file) \(detail)"
            }
        }
    }

    public let catalog: FeatureCatalog
    public let attributions: [Attribution]
    /// ImageNet class names, index i names logit i (04 section 3).
    public let classes: [String]
    // Memory-mapped: thumbs.bin is ~35 MB and only a few slices are read at a time.
    private let thumbs: Data

    public init(catalog: FeatureCatalog, thumbs: Data, attributions: [Attribution], classes: [String]) {
        self.catalog = catalog
        self.thumbs = thumbs
        self.attributions = attributions
        self.classes = classes
    }

    /// Loads a catalog folder.
    /// - Throws: `LoadError` naming the missing or malformed file.
    public static func load(from directory: URL) throws -> CatalogBundle {
        func read(_ name: String, mapped: Bool = false) throws -> Data {
            let url = directory.appending(path: name)
            guard FileManager.default.fileExists(atPath: url.path) else { throw LoadError.missingFile(name) }
            return try Data(contentsOf: url, options: mapped ? .alwaysMapped : [])
        }
        func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            do {
                return try JSONDecoder().decode(type, from: try read(name))
            } catch let error as LoadError {
                throw error
            } catch {
                throw LoadError.invalid(file: name, detail: "could not be decoded: \(error)")
            }
        }
        let catalog: FeatureCatalog
        do {
            catalog = try FeatureCatalog.decode(from: try read("catalog.json"))
        } catch let error as LoadError {
            throw error
        } catch {
            throw LoadError.invalid(file: "catalog.json", detail: "could not be decoded: \(error)")
        }
        return CatalogBundle(
            catalog: catalog, thumbs: try read("thumbs.bin", mapped: true),
            attributions: try decode([Attribution].self, "attributions.json"), classes: try decode([String].self, "classes.json"))
    }

    /// Loads `decoder.f16` from a catalog folder: the feature directions the causal view subtracts.
    public static func loadDecoder(from directory: URL, featureCount: Int, width: Int) throws -> DecoderDirections {
        let url = directory.appending(path: "decoder.f16")
        guard FileManager.default.fileExists(atPath: url.path) else { throw LoadError.missingFile("decoder.f16") }
        return try DecoderDirections(data: Data(contentsOf: url, options: .alwaysMapped), featureCount: featureCount, width: width)
    }

    /// JPEG bytes of thumbnail `index` of `feature`, or nil when the feature has fewer thumbnails.
    public func thumbnailData(feature: Int, index: Int) -> Data? {
        let entries = catalog.features[feature].thumbs
        guard entries.indices.contains(index) else { return nil }
        let entry = entries[index]
        guard entry.offset >= 0, entry.length > 0, entry.offset + entry.length <= thumbs.count else { return nil }
        return thumbs.subdata(in: entry.offset..<(entry.offset + entry.length))
    }

    /// Photo credit of thumbnail `index` of `feature`.
    public func attribution(feature: Int, index: Int) -> Attribution? {
        let entries = catalog.features[feature].thumbs
        guard entries.indices.contains(index), attributions.indices.contains(entries[index].attribution) else { return nil }
        return attributions[entries[index].attribution]
    }

    /// Every rule the bundle writer must follow that the app relies on; empty when the bundle is sound.
    public func problems() -> [String] {
        var found: [String] = []
        if classes.count != 1000 { found.append("classes.json has \(classes.count) names, expected 1000") }
        for feature in catalog.features {
            let expected = catalog.expectedThumbnailCount(for: feature.id)
            if feature.thumbs.count != expected {
                found.append("feature \(feature.id) has \(feature.thumbs.count) thumbnails, its tier expects \(expected)")
            }
            for entry in feature.thumbs {
                if entry.offset < 0 || entry.length <= 0 || entry.offset + entry.length > thumbs.count {
                    found.append("feature \(feature.id) thumbnail \(entry.offset)+\(entry.length) is outside thumbs.bin")
                } else if thumbs[thumbs.startIndex + entry.offset] != 0xFF || thumbs[thumbs.startIndex + entry.offset + 1] != 0xD8 {
                    found.append("feature \(feature.id) thumbnail at \(entry.offset) is not a JPEG")
                }
                if !attributions.indices.contains(entry.attribution) {
                    found.append("feature \(feature.id) thumbnail credit \(entry.attribution) is not in attributions.json")
                }
            }
        }
        return found
    }
}
