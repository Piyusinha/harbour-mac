import Foundation

/// Deterministic pseudo-random generator (SplitMix64) so pet behaviour is reproducible in tests.
public struct SplitMix64: RandomNumberGenerator, Codable, Hashable, Sendable {
    public var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

public enum PetMood: String, Codable, Hashable, Sendable {
    case happy, sleepy, sleeping, hungry, stressed, dancing, eating
    public var label: String {
        switch self {
        case .happy: return "Happy"; case .sleepy: return "Sleepy"; case .sleeping: return "Sleeping"
        case .hungry: return "Hungry"; case .stressed: return "Busy"; case .dancing: return "Dancing"; case .eating: return "Munching"
        }
    }
}

public enum PetActivity: String, Codable, Hashable, Sendable { case idle, walk, dance, sleep, eat, sweat }

/// What the pet reacts to.
public struct PetInputs: Equatable, Sendable {
    public var cpuLoad: Double
    public var isMusicPlaying: Bool
    /// Seconds since the user last touched the Mac (or the widget).
    public var idleSeconds: TimeInterval
    public init(cpuLoad: Double = 0, isMusicPlaying: Bool = false, idleSeconds: TimeInterval = 0) {
        self.cpuLoad = cpuLoad; self.isMusicPlaying = isMusicPlaying; self.idleSeconds = idleSeconds
    }
}

/// Persistent pet state.
public struct PetState: Codable, Hashable, Sendable {
    public var name: String
    public var snacks: Int
    /// 0 = full, 1 = starving.
    public var hunger: Double
    /// Horizontal position, 0...1 of the walkable width.
    public var x: Double
    /// +1 walking right, -1 left.
    public var direction: Int
    public var frame: Int
    public var mood: PetMood
    public var activity: PetActivity
    public var lastUpdate: Date
    public var eatingUntil: Date?

    public init(name: String = "Pinch", now: Date) {
        self.name = name; snacks = 0; hunger = 0.2; x = 0.3; direction = 1; frame = 0
        mood = .happy; activity = .idle; lastUpdate = now; eatingUntil = nil
    }

    public var statusText: String { "\(mood.label) · \(snacks) snack\(snacks == 1 ? "" : "s")" }
}

/// The pet's behaviour. Pure: call `step` on a timer with the current inputs.
public struct PixelPetBrain: Codable, Hashable, Sendable {
    public private(set) var state: PetState
    private var rng: SplitMix64
    /// Hunger gained per hour.
    public var hungerPerHour: Double = 1.0 / 8.0
    public var calendar: Calendar = .current

    enum CodingKeys: String, CodingKey { case state, rng, hungerPerHour }

    public init(state: PetState, seed: UInt64 = 0xC0FFEE) {
        self.state = state; self.rng = SplitMix64(seed: seed)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = try c.decode(PetState.self, forKey: .state)
        rng = try c.decode(SplitMix64.self, forKey: .rng)
        hungerPerHour = try c.decode(Double.self, forKey: .hungerPerHour)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(state, forKey: .state); try c.encode(rng, forKey: .rng); try c.encode(hungerPerHour, forKey: .hungerPerHour)
    }

    public static func == (l: PixelPetBrain, r: PixelPetBrain) -> Bool { l.state == r.state && l.rng == r.rng }
    public func hash(into h: inout Hasher) { h.combine(state); h.combine(rng) }

    /// Decides mood from inputs and time (highest priority first).
    public func mood(for inputs: PetInputs, now: Date) -> PetMood {
        if let until = state.eatingUntil, now < until { return .eating }
        let hour = calendar.component(.hour, from: now)
        if inputs.idleSeconds > 15 * 60 || hour < 6 { return .sleeping }
        if inputs.cpuLoad > 0.8 { return .stressed }
        if inputs.isMusicPlaying { return .dancing }
        if state.hunger > 0.7 { return .hungry }
        if hour >= 22 { return .sleepy }
        return .happy
    }

    /// Advances the animation by one step (call ~1 Hz).
    public mutating func step(inputs: PetInputs, now: Date) {
        let elapsed = max(0, now.timeIntervalSince(state.lastUpdate))
        state.hunger = (state.hunger + elapsed / 3600 * hungerPerHour).clamped(to: 0...1)
        state.lastUpdate = now
        if let until = state.eatingUntil, now >= until { state.eatingUntil = nil }
        state.mood = mood(for: inputs, now: now)
        state.frame = (state.frame + 1) % 2

        switch state.mood {
        case .sleeping: state.activity = .sleep
        case .eating: state.activity = .eat
        case .dancing: state.activity = .dance
        case .stressed: state.activity = .sweat
        case .happy, .hungry, .sleepy:
            // Wander: mostly walk when happy, mostly idle when hungry/sleepy.
            let walkChance: UInt64 = state.mood == .happy ? 70 : 25
            state.activity = rng.next() % 100 < walkChance ? .walk : .idle
        }

        if state.activity == .walk {
            let speed = 0.06
            var nx = state.x + Double(state.direction) * speed
            if nx >= 1 { nx = 1; state.direction = -1 }
            if nx <= 0 { nx = 0; state.direction = 1 }
            if rng.next() % 100 < 8 { state.direction *= -1 }
            state.x = nx
        }
    }

    /// Feeding resets hunger and plays the eating animation for 3 s.
    public mutating func feed(now: Date) {
        state.snacks += 1
        state.hunger = max(0, state.hunger - 0.5)
        state.eatingUntil = now.addingTimeInterval(3)
        state.mood = .eating
        state.activity = .eat
    }
}

/// Pixel sprites (from the approved design canvas). Characters: `.` empty,
/// `R` body, `K` eye, `S` sweat drop, `Z` sleep mark, `N` music note.
public enum PetSprites {
    public static let body = ["RR.R.....R.RR", "RRRR.....RRRR", ".RR.K...K.RR.", "..R.R...R.R..", "...RRRRRRR...", "..RRRRRRRRR..", ".RRRRRRRRRRR."]
    public static let sleepingBody = [".............", "RR.......RR..", "RRR.......RRR", "..R.-...-.R..", "...RRRRRRR...", "..RRRRRRRRR..", ".RRRRRRRRRRR."]
    public static let legs: [[String]] = [["..R.R...R.R..", ".R...R.R...R."], [".R.R.....R.R.", "R...R...R...R"]]
    public static let width = 13

    /// The grid for an activity and frame. All rows are `width` characters wide.
    public static func grid(activity: PetActivity, frame: Int) -> [String] {
        let f = abs(frame) % 2
        switch activity {
        case .sleep:
            return sleepingBody + legs[0]
        case .dance:
            // Claws alternate up/down.
            let top = f == 0 ? body : [".RR.......RR.", "RRRR.....RRRR"] + Array(body.dropFirst(2))
            return top + legs[f]
        case .sweat:
            var b = body
            b[2] = ".RR.K...K.RRS"
            return b + legs[f]
        case .eat:
            var b = body
            b[3] = "..R.RRRRR.R.."
            return b + legs[0]
        case .idle:
            return body + legs[0]
        case .walk:
            return body + legs[f]
        }
    }
}
