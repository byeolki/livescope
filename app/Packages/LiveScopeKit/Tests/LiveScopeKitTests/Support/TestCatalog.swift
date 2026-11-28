import Foundation
import LiveScopeCore

/// Builds small catalogs in code, so catalog and stabiliser rules are tested on any slot layout.
enum TestCatalog {
    struct Entry {
        var labelShown = false
        var dense = false
        var frequency = 0.05
        var scale = 1.0
        var label = ""
    }

    /// One entry per feature of `layout`; `overrides` changes individual features.
    static func make(layout: SlotLayout, interim: Bool, overrides: [Int: Entry] = [:], saeID: String = "test") -> FeatureCatalog {
        let features = (0..<layout.featureCount).map { id -> [String: Any] in
            let entry = overrides[id] ?? Entry()
            let thumbCount = entry.frequency == 0 ? 0 : entry.labelShown ? 4 : 2
            return [
                "id": id, "group": layout.group(ofFeature: id), "label": entry.label,
                "labelSource": entry.labelShown ? "vlm" : "none", "labelShown": entry.labelShown,
                "frequency": entry.frequency, "scale": entry.scale, "dense": entry.dense,
                "thumbs": (0..<thumbCount).map { [$0 * 10, 10, 0] },
            ]
        }
        let json: [String: Any] = [
            "contract": expectedContractVersion, "saeId": saeID, "dSae": layout.featureCount, "groups": layout.groupSizes, "slots": layout.slotsPerGroup,
            "layer": 10, "interim": interim, "thumbTiers": ["shown": 4, "other": 2], "features": features,
        ]
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! FeatureCatalog.decode(from: data)
    }
}

extension FeatureCatalog {
    /// A copy with one feature's thumbnail list replaced, for negative tests.
    init(copying catalog: FeatureCatalog, replacingThumbsOf feature: Int, with thumbs: [FeatureCatalog.Thumbnail]) {
        var json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(catalog)) as! [String: Any]
        var features = json["features"] as! [[String: Any]]
        features[feature]["thumbs"] = thumbs.map { [$0.offset, $0.length, $0.attribution] }
        json["features"] = features
        self = try! FeatureCatalog.decode(from: JSONSerialization.data(withJSONObject: json))
    }
}

extension SlotLayout {
    /// Contract 2's layout (ADR-046), for tests that check the real geometry; production reads it from metadata.
    static let contract2 = SlotLayout(groupSizes: [512, 2048, 8192], slotsPerGroup: [26, 15, 7])!
}

extension FeatureCatalog {
    /// A copy with one feature's confidence set, for copy tests.
    init(copying catalog: FeatureCatalog, settingConfidenceOf feature: Int, to confidence: Double) {
        var json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(catalog)) as! [String: Any]
        var features = json["features"] as! [[String: Any]]
        features[feature]["confidence"] = confidence
        json["features"] = features
        self = try! FeatureCatalog.decode(from: JSONSerialization.data(withJSONObject: json))
    }
}
