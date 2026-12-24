import Foundation

// JSON shapes of the backend's forms (api_library.py): `{"kind": "setsReps" | "timed" | "runRows" | "runLines", …}`.

private enum FormKey: String, CodingKey {
    case kind, sets, reps, repsMax, weightKg, rir, rirMin, restSec, perSide, bodyweight, prTest, durations, rows, lines
}

extension SetsRepsForm: Codable {
    /// nil is written as null: the backend's defaults (3 × 10, RIR 3, 90 s) apply only to a field left out.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: FormKey.self)
        try c.encode("setsReps", forKey: .kind)
        try c.encode(sets, forKey: .sets); try c.encode(reps, forKey: .reps); try c.encode(repsMax, forKey: .repsMax)
        try c.encode(weightKg, forKey: .weightKg); try c.encode(rir, forKey: .rir); try c.encode(rirMin, forKey: .rirMin)
        try c.encode(restSec, forKey: .restSec)
        try c.encode(perSide, forKey: .perSide); try c.encode(bodyweight, forKey: .bodyweight); try c.encode(prTest, forKey: .prTest)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FormKey.self)
        self.init()
        sets = try c.decodeIfPresent(Int.self, forKey: .sets); reps = try c.decodeIfPresent(Int.self, forKey: .reps)
        repsMax = try c.decodeIfPresent(Int.self, forKey: .repsMax); weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg)
        rir = try c.decodeIfPresent(Int.self, forKey: .rir); rirMin = try c.decodeIfPresent(Int.self, forKey: .rirMin)
        restSec = try c.decodeIfPresent(Double.self, forKey: .restSec)
        perSide = try c.decodeIfPresent(Bool.self, forKey: .perSide) ?? false
        bodyweight = try c.decodeIfPresent(Bool.self, forKey: .bodyweight) ?? false
        prTest = try c.decodeIfPresent(Bool.self, forKey: .prTest) ?? false
    }
}

extension VariantForm: Codable {
    public func encode(to encoder: Encoder) throws {
        switch self {
        case .setsReps(let f): try f.encode(to: encoder)
        case .timed(let d, let r):
            var c = encoder.container(keyedBy: FormKey.self)
            try c.encode("timed", forKey: .kind); try c.encode(d, forKey: .durations); try c.encode(r, forKey: .restSec)
        case .run(let lines):
            var c = encoder.container(keyedBy: FormKey.self)
            try c.encode("runLines", forKey: .kind); try c.encode(lines, forKey: .lines)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FormKey.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "setsReps": self = .setsReps(try SetsRepsForm(from: decoder))
        case "timed": self = .timed(durations: try c.decode(String.self, forKey: .durations),
                                    restSec: try c.decodeIfPresent(Double.self, forKey: .restSec))
        case "runLines": self = .run(lines: try c.decode(String.self, forKey: .lines))
        case let k: throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "unknown form \(k)")
        }
    }
}


extension AdjustForm: Codable {
    public func encode(to encoder: Encoder) throws {
        switch self {
        case .setsReps(let f): try f.encode(to: encoder)
        case .timed(let d, let r):
            var c = encoder.container(keyedBy: FormKey.self)
            try c.encode("timed", forKey: .kind); try c.encode(d, forKey: .durations); try c.encode(r, forKey: .restSec)
        case .run(let rows):
            var c = encoder.container(keyedBy: FormKey.self)
            try c.encode("runRows", forKey: .kind); try c.encode(rows, forKey: .rows)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FormKey.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "setsReps": self = .setsReps(try SetsRepsForm(from: decoder))
        case "timed": self = .timed(durations: try c.decode(String.self, forKey: .durations),
                                    restSec: try c.decodeIfPresent(Double.self, forKey: .restSec))
        case "runRows": self = .run(try c.decode([RunRow].self, forKey: .rows))
        case let k: throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "unknown form \(k)")
        }
    }
}
