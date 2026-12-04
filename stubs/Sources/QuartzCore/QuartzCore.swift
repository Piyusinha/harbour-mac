// STUB (Linux type-check only) for Apple's QuartzCore (Core Animation), minimal.
@_exported import CoreGraphics

open class CALayer: NSObject, @unchecked Sendable {
    public override init() {}
    public init(layer: Any) {}
    open var frame: CGRect = .zero
    open var bounds: CGRect = .zero
    open var position: CGPoint = .zero
    open var cornerRadius: CGFloat = 0
    open var masksToBounds: Bool = false
    open var opacity: Float = 1
    open var isHidden: Bool = false
    open var backgroundColor: CGColor? = nil
    open var borderColor: CGColor? = nil
    open var borderWidth: CGFloat = 0
    open var shadowColor: CGColor? = nil
    open var shadowOpacity: Float = 0
    open var shadowRadius: CGFloat = 3
    open var shadowOffset: CGSize = .zero
    open var contents: Any? = nil
    open var contentsScale: CGFloat = 1
    open var transform: CATransform3D = CATransform3D()
    open var sublayers: [CALayer]? = nil
    open func addSublayer(_ layer: CALayer) {}
    open func removeFromSuperlayer() {}
    open func removeAllAnimations() {}
    open func setNeedsDisplay() {}
}
public struct CATransform3D: Sendable { public init() {} }
public let CATransform3DIdentity = CATransform3D()
open class CATransaction: NSObject {
    open class func begin() {}
    open class func commit() {}
    open class func flush() {}
    open class func setDisableActions(_ flag: Bool) {}
    open class func setAnimationDuration(_ dur: CFTimeInterval) {}
}
public func CACurrentMediaTime() -> CFTimeInterval { 0 }
