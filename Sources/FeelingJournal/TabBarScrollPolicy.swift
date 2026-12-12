import Foundation

/// 根页向上回看时保持底栏展开，重新向下浏览时交还系统自动收起。
public struct TabBarScrollPolicy: Equatable, Sendable {
    public private(set) var keepExpanded: Bool
    private var returnStart: CGFloat?

    public init(keepExpanded: Bool = false) {
        self.keepExpanded = keepExpanded
    }

    /// 使用已剔除回弹的偏移量。只记转向时的起点，避免慢速回滚被拆成多个小位移。
    public func scrolled(from previous: CGFloat, to current: CGFloat) -> Self {
        if current <= 0 { return Self(keepExpanded: true) }
        if current > previous { return Self() }
        guard current < previous, !keepExpanded else { return self }

        let start = returnStart ?? previous
        if start - current >= 4 { return Self(keepExpanded: true) }
        var pending = self
        pending.returnStart = start
        return pending
    }
}
