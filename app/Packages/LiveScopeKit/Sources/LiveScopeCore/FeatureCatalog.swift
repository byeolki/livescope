import Foundation

/// `catalog.json` of the feature catalog bundle (04 section 4).
public struct FeatureCatalog: Codable, Equatable, Sendable {
    public struct ThumbTiers: Codable, Equatable, Sendable {
        public let shown: Int
        public let other: Int
    }

    public struct Metrics: Codable, Equatable, Sendable {
        public let ev: [Double]?
        public let l0: Double?
        public let dead: Double?
    }

    public enum LabelSource: String, Codable, Sendable {
        case vlm, manual, none
    }

    /// A slice of `thumbs.bin` plus the index of its photo credit in `attributions.json`.
    public struct Thumbnail: Codable, Equatable, Sendable {
        public let offset: Int
        public let length: Int
        public let attribution: Int

        public init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            offset = try container.decode(Int.self)
            length = try container.decode(Int.self)
            attribution = try container.decode(Int.self)
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.unkeyedContainer()
            try container.encode(offset)
            try container.encode(length)
            try container.encode(attribution)
        }
    }

    public struct Feature: Codable, Equatable, Sendable {
        public let id: Int
        public let group: Int
        public let label: String
        public let labelSource: LabelSource
        public let labelShown: Bool
        public let confidence: Double?
        public let consistency: Int?
        public let frequency: Double
        public let scale: Double
        public let dense: Bool
        public let thumbs: [Thumbnail]

        /// The name the UI shows: the label when it passed checks, else "Feature #id".
        public func displayName(isInterim: Bool) -> String {
            if isInterim || !labelShown || label.isEmpty { return "Feature #\(id)" }
            return label
        }
    }

    public let contract: Int
    public let saeID: String
    public let dSae: Int
    public let groups: [Int]
    public let slots: [Int]
    public let layer: Int
    public let interim: Bool
    public let thumbTiers: ThumbTiers
    public let metrics: Metrics?
    public let features: [Feature]

    enum CodingKeys: String, CodingKey {
        case contract, saeID = "saeId", dSae, groups, slots, layer, interim, thumbTiers, metrics, features
    }

    /// Decodes `catalog.json` and checks that `features` is in id order.
    public static func decode(from data: Data) throws -> FeatureCatalog {
        let catalog = try JSONDecoder().decode(FeatureCatalog.self, from: data)
        guard catalog.features.enumerated().allSatisfy({ $0.offset == $0.element.id }) else {
            throw ContractError.catalogShape("features are not in id order")
        }
        return catalog
    }
}
