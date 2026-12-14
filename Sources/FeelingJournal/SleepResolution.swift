import Foundation

/// 每个半开时段保留原始记录，供用户追溯来源取舍。卧床由上层单独核对。
public struct SleepResolution: Codable, Equatable, Sendable {
    public enum Reason: String, Codable, Sendable {
        case corrected // 本人修正覆盖原始判断
        case single // 时段内只有一条测量
        case preferred // 使用本人指定的来源
        case device // 该时段有手表实测分期，优先于普通来源
        case detailed // 有具体分期或清醒证据，优先于笼统的睡着记录
        case duplicate // 同一阶段由多个记录覆盖，只算一次
        case unstaged // 分期冲突但均支持睡着
        case uncertain // 睡着和清醒冲突，时段保持未知
    }
    public let interval: DateInterval
    public let records: [SleepSample]
    public let selected: SleepSample?
    public let reason: Reason

    static func resolve(_ samples: [SleepSample], preferredSource: String?, edits: SleepEdits) -> [Self] {
        let ordered = samples.filter { $0.phase != .inBed }.sorted {
            $0.start == $1.start ? $0.id.uuidString < $1.id.uuidString : $0.start < $1.start
        }
        let boundaries = edits.items.flatMap { [$0.bounds.start, $0.interval.start, $0.interval.end, $0.bounds.end] }
        let cuts = Set(ordered.flatMap { [$0.start, $0.end] } + boundaries).sorted()
        var active: [SleepSample] = []
        var cursor = 0
        var result: [Self] = []
        for (start, end) in zip(cuts, cuts.dropFirst()) {
            active.removeAll { $0.end <= start }
            while cursor < ordered.count, ordered[cursor].start == start {
                active.append(ordered[cursor])
                cursor += 1
            }
            if let edit = edits.items.last(where: { item in
                // 延长边界只填空白，不覆盖相邻实测或此前的本人修正。
                if item.action == .adjust, item.interval.start <= start, start < item.interval.end, !active.isEmpty { return false }
                return item.covers(start)
            }) {
                let keep = edit.action != .ignore && edit.action != .split
                    && edit.interval.start <= start && start < edit.interval.end
                let manual = SleepSample(id: edit.id, start: edit.interval.start, end: edit.interval.end,
                                         phase: edit.action == .awake ? .awake : .asleep, source: "本人修正")
                let selected = keep ? SleepSample(id: fragmentID(manual, start), start: start, end: end,
                                                  phase: manual.phase, source: manual.source) : nil
                result.append(Self(interval: DateInterval(start: start, end: end), records: active,
                                   selected: selected, reason: .corrected))
                continue
            }
            guard !active.isEmpty else { continue }
            let preferred = active.filter { $0.source == preferredSource }
            let candidates = preferred.isEmpty ? active : preferred
            let detailed = candidates.filter { $0.phase != .asleep }
            let device = detailed.filter { $0.watchMeasurement == true }
            let winners = device.isEmpty ? (detailed.isEmpty ? candidates : detailed) : device
            let first = winners[0]
            let conflict = winners.contains { $0.phase != first.phase }
            let reason: Reason
            if conflict {
                reason = winners.contains { $0.phase == .awake } ? .uncertain : .unstaged
            } else if active.count == 1 {
                reason = .single
            } else if candidates.count < active.count {
                reason = .preferred
            } else if !device.isEmpty && device.count < candidates.count {
                reason = .device
            } else {
                reason = winners.count < candidates.count ? .detailed : .duplicate
            }
            // 一个来源可能被另一来源切成多段。片段标识稳定，原始 UUID 保留在 records。
            let selected = reason == .uncertain ? nil : SleepSample(
                id: fragmentID(first, start), start: start, end: end,
                phase: conflict ? .asleep : first.phase, source: first.source, watchMeasurement: first.watchMeasurement
            )
            result.append(Self(interval: DateInterval(start: start, end: end),
                               records: active, selected: selected, reason: reason))
        }
        return result
    }

    private static func fragmentID(_ sample: SleepSample, _ start: Date) -> UUID {
        guard start != sample.start else { return sample.id }
        var id = sample.id.uuid
        let bits = start.timeIntervalSinceReferenceDate.bitPattern.bigEndian
        withUnsafeMutableBytes(of: &id) { bytes in
            withUnsafeBytes(of: bits) { time in
                for i in time.indices { bytes[i + 8] ^= time[i] }
            }
        }
        return UUID(uuid: id)
    }
}
