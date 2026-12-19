import Foundation

let TOOL_VERSION = "ios-0.146"

var GLOBAL_CONFIG = ToolConfig()

struct ToolConfig {
    var healEnabled: Bool = false
    var healBatch: Int = 200
    var healIntervalMs: Int = 200
    var trainEnabled: Bool = false
    var trainBatch: Int = 200
    var trainIntervalMs: Int = 200
    var trainType: Int = 0
    var trainTier: Int = 10
    var useDiamond: Bool = false
    var floatDot: Bool = false
    var switchEnabled: Bool = true
    var marchSpeedEnabled: Bool = false
    var marchSpeedIntervalMs: Int = 1000
    var marchSpeedUseDiamond: Bool = true
    var moveCityMode: Int = 0
    var moveCityKid: Int = 0
    var moveCityX: Int = 0
    var moveCityY: Int = 0
    var moveCityCmd: Int = 0
    var moveCityAt: Double = 0
    var moveCityEnabled: Bool = true
    var swapEnabled: Bool = false
    var swapHeads: String = ""
    var swapTargetType: Int = 0
    var swapX: Int = 0
    var swapY: Int = 0
    var swapFlagAbbr: String = ""

    func toDictionary() -> [String: Any] {
        return [
            "healEnabled": healEnabled,
            "healBatch": healBatch,
            "healInterval": healIntervalMs,
            "trainEnabled": trainEnabled,
            "trainBatch": trainBatch,
            "trainInterval": trainIntervalMs,
            "trainType": trainType,
            "trainTier": trainTier,
            "useDiamond": useDiamond,
            "floatDot": floatDot,
            "switchEnabled": switchEnabled,
            "marchSpeedEnabled": marchSpeedEnabled,
            "marchSpeedIntervalMs": marchSpeedIntervalMs,
            "marchSpeedUseDiamond": marchSpeedUseDiamond,
            "moveCityMode": moveCityMode,
            "moveCityKid": moveCityKid,
            "moveCityX": moveCityX,
            "moveCityY": moveCityY,
            "moveCityCmd": moveCityCmd,
            "moveCityAt": moveCityAt,
            "moveCityEnabled": moveCityEnabled,
            "swapEnabled": swapEnabled,
            "swapHeads": swapHeads,
            "swapTargetType": swapTargetType,
            "swapX": swapX,
            "swapY": swapY,
            "swapFlagAbbr": swapFlagAbbr
        ]
    }

    static func fromDictionary(_ d: [String: Any]) -> ToolConfig {
        var c = ToolConfig()
        c.healEnabled = d["healEnabled"] as? Bool ?? false
        c.healBatch = max(1, min(100000, d["healBatch"] as? Int ?? 200))
        c.healIntervalMs = max(100, d["healInterval"] as? Int ?? 200)
        c.trainEnabled = d["trainEnabled"] as? Bool ?? false
        c.trainBatch = max(1, min(100000, d["trainBatch"] as? Int ?? 200))
        c.trainIntervalMs = max(1, d["trainInterval"] as? Int ?? 200)
        c.trainType = d["trainType"] as? Int ?? 0
        c.trainTier = max(1, min(12, d["trainTier"] as? Int ?? 10))
        c.useDiamond = d["useDiamond"] as? Bool ?? false
        c.floatDot = d["floatDot"] as? Bool ?? false
        c.switchEnabled = d["switchEnabled"] as? Bool ?? true
        c.marchSpeedEnabled = d["marchSpeedEnabled"] as? Bool ?? false
        c.marchSpeedIntervalMs = d["marchSpeedIntervalMs"] as? Int ?? 1000
        c.marchSpeedUseDiamond = d["marchSpeedUseDiamond"] as? Bool ?? true
        c.moveCityMode = d["moveCityMode"] as? Int ?? 0
        c.moveCityKid = d["moveCityKid"] as? Int ?? 0
        c.moveCityX = d["moveCityX"] as? Int ?? 0
        c.moveCityY = d["moveCityY"] as? Int ?? 0
        c.moveCityCmd = d["moveCityCmd"] as? Int ?? 0
        c.moveCityAt = d["moveCityAt"] as? Double ?? 0
        c.moveCityEnabled = d["moveCityEnabled"] as? Bool ?? true
        c.swapEnabled = d["swapEnabled"] as? Bool ?? false
        c.swapHeads = d["swapHeads"] as? String ?? ""
        c.swapTargetType = d["swapTargetType"] as? Int ?? 0
        c.swapX = d["swapX"] as? Int ?? 0
        c.swapY = d["swapY"] as? Int ?? 0
        c.swapFlagAbbr = d["swapFlagAbbr"] as? String ?? ""
        return c
    }

    static func fromDefaults() -> ToolConfig {
        let d = UserDefaults.standard
        return ToolConfig(
            healEnabled: d.bool(forKey: "healEnabled"),
            healBatch: d.object(forKey: "healBatch") == nil ? 200 : max(1, min(100000, d.integer(forKey: "healBatch"))),
            healIntervalMs: d.object(forKey: "healInterval") == nil ? 200 : max(100, d.integer(forKey: "healInterval")),
            trainEnabled: d.bool(forKey: "trainEnabled"),
            trainBatch: d.object(forKey: "trainBatch") == nil ? 200 : max(1, min(100000, d.integer(forKey: "trainBatch"))),
            trainIntervalMs: d.object(forKey: "trainInterval") == nil ? 200 : max(1, d.integer(forKey: "trainInterval")),
            trainType: d.integer(forKey: "trainType"),
            trainTier: d.object(forKey: "trainTier") == nil ? 10 : max(1, min(12, d.integer(forKey: "trainTier"))),
            useDiamond: d.bool(forKey: "useDiamond"),
            floatDot: d.bool(forKey: "floatDot"),
            switchEnabled: d.object(forKey: "switchEnabled") == nil ? true : d.bool(forKey: "switchEnabled"),
            marchSpeedEnabled: d.bool(forKey: "marchSpeedEnabled"),
            marchSpeedIntervalMs: d.object(forKey: "marchSpeedIntervalMs") == nil ? 1000 : d.integer(forKey: "marchSpeedIntervalMs"),
            marchSpeedUseDiamond: d.object(forKey: "marchSpeedUseDiamond") == nil ? true : d.bool(forKey: "marchSpeedUseDiamond"),
            moveCityMode: d.integer(forKey: "moveCityMode"),
            moveCityKid: d.integer(forKey: "moveCityKid"),
            moveCityX: d.integer(forKey: "moveCityX"),
            moveCityY: d.integer(forKey: "moveCityY"),
            moveCityCmd: d.integer(forKey: "moveCityCmd"),
            moveCityAt: d.double(forKey: "moveCityAt"),
            moveCityEnabled: d.object(forKey: "moveCityEnabled") == nil ? true : d.bool(forKey: "moveCityEnabled"),
            swapEnabled: d.bool(forKey: "swapEnabled"),
            swapHeads: d.string(forKey: "swapHeads") ?? "",
            swapTargetType: d.integer(forKey: "swapTargetType"),
            swapX: d.integer(forKey: "swapX"),
            swapY: d.integer(forKey: "swapY"),
            swapFlagAbbr: d.string(forKey: "swapFlagAbbr") ?? ""
        )
    }
}

