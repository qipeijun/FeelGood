import SwiftUI
import FeelingJournal

struct PressureWeekSection: View {
    let review: WeeklyPressureReview
    let select: (Date) -> Void

    var body: some View {
        Section("睡眠与下午自觉压力") {
            if let comparison = review.comparison {
                Text("主睡眠较短的 \(comparison.shorter.count) 天中，有 \(comparison.shorterHigh) 天压力填为偏高。较长组为 \(comparison.longerHigh)/\(comparison.longer.count) 天。")
                    .font(.headline)
            }
            Text("配对 \(review.pairs.count)/\(review.days.count) 天 · 下午最后一次自评")
                .foregroundStyle(.secondary)
            ForEach(review.days, id: \.self) { day in
                Button {
                    select(day)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(day, format: .dateTime.month().day().weekday())
                        if let pair = review.pairs.first(where: { $0.day == day }) {
                            Text("主睡眠 \(Int(pair.mainSleep / 60)) 分钟 · \(pair.entry.occurredAt.formatted(.dateTime.hour().minute())) \(pair.entry.feeling.descriptor.title)")
                                .font(.caption)
                        } else {
                            Text("缺少配对记录").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(day > Date())
            }
        }
    }
}
