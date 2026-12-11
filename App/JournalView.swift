import SwiftUI
import OSLog
import FeelingJournal

struct JournalView: View {
    let journal: FeelingJournal
    @Environment(\.calendar) private var calendar
    @State private var tab: Tab = .today
    @State private var selectedDate = Date()
    @State private var captureDate: Date?
    @State private var reloadToken = false

    private enum Tab {
        case today  // 记录当下的感受
        case review // 从日历查找某一天
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                List {
                    Section {
                        Button {
                            captureDate = Date()
                        } label: {
                            Label("记录感受", systemImage: "square.and.pencil")
                                .font(.headline)
                                .frame(minHeight: 44, alignment: .leading)
                        }
                    } header: {
                        Text("此刻，你感觉怎么样？")
                            .font(.title2.weight(.semibold))
                            .textCase(nil)
                            .foregroundStyle(.primary)
                    }
                    timeline(for: Date())
                }
                .navigationTitle("今天")
                .modifier(UpdateToolbar())
            }
            .tabItem { Label("今天", systemImage: "sun.max") }
            .tag(Tab.today)

            NavigationStack {
                List {
                    Section("选择日期") {
                        DatePicker("回顾日期", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                    timeline(for: selectedDate)
                }
                .navigationTitle("状态回顾")
                .toolbar {
                    Button {
                        captureDate = calendar.isDateInToday(selectedDate) ? Date() : selectedDate
                    } label: {
                        Label("记录感受", systemImage: "square.and.pencil")
                    }
                }
            }
            .tabItem { Label("回顾", systemImage: "calendar") }
            .tag(Tab.review)
        }
        .sheet(isPresented: Binding(
            get: { captureDate != nil },
            set: { if !$0 { captureDate = nil } }
        )) {
            if let captureDate {
                FeelingEditor(initialDate: captureDate, isBackdated: !calendar.isDateInToday(captureDate)) { entry in
                    try journal.save(entry)
                    selectedDate = entry.occurredAt
                    tab = .review
                    self.captureDate = nil
                }
            }
        }
    }

    private func timeline(for date: Date) -> some View {
        DayTimeline(
            date: date,
            result: Result { try journal.entries(on: date, calendar: calendar) },
            onRetry: { reloadToken.toggle() }
        )
        .id(reloadToken)
    }
}

private struct DayTimeline: View {
    let date: Date
    let result: Result<[FeelingEntry], Error>
    let onRetry: () -> Void

    var body: some View {
        Section {
            switch result {
            case .success(let entries):
                if entries.isEmpty {
                    Text("当天还没有感受记录")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        timelineRow(entry)
                    }
                }
            case .failure(let error):
                Label("暂时无法读取这一天的记录。", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                    .onAppear {
                        let details = error as NSError
                        Logger(subsystem: "com.qipeijun.feelgood", category: "FeelingJournal")
                            .error("读取感受失败，错误域 \(details.domain, privacy: .public)，错误码 \(details.code, privacy: .public)")
                    }
                Button("重试读取", action: onRetry)
            }
        } header: {
            Text(date, format: .dateTime.year().month().day().weekday())
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func timelineRow(_ entry: FeelingEntry) -> some View {
        let descriptor = entry.feeling.descriptor
        return VStack(alignment: .leading, spacing: 5) {
            Label {
                Text(entry.occurredAt, format: .dateTime.hour().minute())
                    .monospacedDigit()
            } icon: {
                Image(systemName: "circle.fill")
                    .imageScale(.small)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            .font(.caption.weight(.semibold))

            Text("\(descriptor.kind.title) · \(descriptor.title)")
                .font(.headline)

            if !entry.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(entry.note)
            }

            Text(entry.source.title)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("填写于 \(entry.recordedAt.formatted(.dateTime.year().month().day().hour().minute()))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
