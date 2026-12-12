import Foundation

public enum PhonePermission: Equatable, Sendable {
    case unknown // 正在读取或无法确定
    case undetermined // 尚未询问
    case denied // 用户已拒绝，需到系统设置修改
    case quiet // 临时、静默授权或横幅未开启
    case allowed // 已许可并允许显示提示

    public var openSettings: Bool { self == .denied }
    public var fullyAllowed: Bool { self == .allowed }
}

/// 只持久化本人选择，系统授权和交付状态每次重新查询。
public struct PhoneSetup: Codable, Sendable {
    public var introductionDismissed = false
    public var care = CareSettings()
    public init() {}

    public func showIntroduction(existingRecords: Bool) -> Bool {
        !introductionDismissed && !existingRecords
    }
}
