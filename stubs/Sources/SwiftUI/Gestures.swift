// STUB (Linux type-check only): gestures.
import Foundation

@MainActor @preconcurrency
public protocol Gesture<Value> {
    associatedtype Value
    associatedtype Body: Gesture
    var body: Self.Body { get }
}
public protocol _PrimitiveGesture: Gesture where Body == Never {}
extension _PrimitiveGesture { public var body: Never { fatalError() } }
extension Never: Gesture { public typealias Value = Never }
public struct GestureMask: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let none = GestureMask([]), gesture = GestureMask(rawValue: 1), subviews = GestureMask(rawValue: 2), all = GestureMask(rawValue: 3) }

public struct DragGesture: _PrimitiveGesture {
    public struct Value: Equatable, Sendable {
        public var time: Date
        public var location: CGPoint
        public var startLocation: CGPoint
        public var translation: CGSize { .zero }
        public var velocity: CGSize { .zero }
        public var predictedEndLocation: CGPoint { .zero }
        public var predictedEndTranslation: CGSize { .zero }
    }
    public var minimumDistance: CGFloat
    public init(minimumDistance: CGFloat = 10, coordinateSpace: some CoordinateSpaceProtocol = .local) { self.minimumDistance = minimumDistance }
    @_disfavoredOverload public init(minimumDistance: CGFloat = 10, coordinateSpace: CoordinateSpace = .local) { self.minimumDistance = minimumDistance }
}
public struct TapGesture: _PrimitiveGesture { public typealias Value = Void; public init(count: Int = 1) {} }
public struct SpatialTapGesture: _PrimitiveGesture {
    public struct Value: Equatable, Sendable { public var location: CGPoint }
    public init(count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local) {}
}
public struct LongPressGesture: _PrimitiveGesture { public typealias Value = Bool; public init(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10) {} }
public struct MagnifyGesture: _PrimitiveGesture { public struct Value: Equatable, Sendable { public var magnification: CGFloat }; public init(minimumScaleDelta: CGFloat = 0.01) {} }
public struct SimultaneousGesture<First: Gesture, Second: Gesture>: _PrimitiveGesture { public struct Value { public var first: First.Value?; public var second: Second.Value? } }
public struct ExclusiveGesture<First: Gesture, Second: Gesture>: _PrimitiveGesture { public enum Value { case first(First.Value), second(Second.Value) } }
public struct SequenceGesture<First: Gesture, Second: Gesture>: _PrimitiveGesture { public enum Value { case first(First.Value), second(First.Value, Second.Value?) } }
public struct _ChangedGesture<Content: Gesture>: _PrimitiveGesture { public typealias Value = Content.Value }
public struct _EndedGesture<Content: Gesture>: _PrimitiveGesture { public typealias Value = Content.Value }
public struct _MapGesture<Content: Gesture, Value>: _PrimitiveGesture {}
public struct GestureStateGesture<Base: Gesture, State>: _PrimitiveGesture { public typealias Value = Base.Value }
public struct AnyGesture<Value>: _PrimitiveGesture { public init<T: Gesture>(_ gesture: T) where Value == T.Value {} }

extension Gesture {
    public func onChanged(_ action: @escaping (Self.Value) -> Void) -> _ChangedGesture<Self> where Self.Value: Equatable { fatalError() }
    public func onEnded(_ action: @escaping (Self.Value) -> Void) -> _EndedGesture<Self> { fatalError() }
    public func map<T>(_ body: @escaping (Self.Value) -> T) -> _MapGesture<Self, T> { fatalError() }
    public func updating<State>(_ state: GestureState<State>, body: @escaping (Self.Value, inout State, inout Transaction) -> Void) -> GestureStateGesture<Self, State> { fatalError() }
    public func simultaneously<Other: Gesture>(with other: Other) -> SimultaneousGesture<Self, Other> { fatalError() }
    public func exclusively<Other: Gesture>(before other: Other) -> ExclusiveGesture<Self, Other> { fatalError() }
    public func sequenced<Other: Gesture>(before other: Other) -> SequenceGesture<Self, Other> { fatalError() }
    public func modifiers(_ modifiers: EventModifiers) -> some Gesture<Value> { self }
}
