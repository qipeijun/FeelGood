import SwiftUI
import OSLog
import FeelingJournal

struct FeelingEditor: View {
    let original: FeelingEntry?
    let onSave: (FeelingEntry) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kind: FeelingKind = .mood
    @State private var feeling: Feeling?
    @State private var note = ""
    @State private var allDay = false
    @State private var isBackdated: Bool
    @State private var occurrence: Date
    @State private var saveFailed = false

    init(initialDate: Date, isBackdated: Bool, original: FeelingEntry? = nil, onSave: @escaping (FeelingEntry) throws -> Void) {
        _occurrence = State(initialValue: original?.occurredAt ?? initialDate)
        _isBackdated = State(initialValue: original != nil || isBackdated)
        _kind = State(initialValue: original?.feeling.descriptor.kind ?? .mood)
        _feeling = State(initialValue: original?.feeling)
        _note = State(initialValue: original?.note ?? "")
        _allDay = State(initialValue: original?.allDay == true)
        self.original = original
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("记录什么") {
                    Picker("感受类型", selection: $kind) {
                        ForEach(FeelingKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .onChange(of: kind) { _, _ in feeling = nil }
                    if kind == .mood {
                        Toggle("全天心情", isOn: $allDay)
                    }

                    ForEach(Feeling.allCases.filter { $0.descriptor.kind == kind }) { option in
                        Button {
                            feeling = option
                        } label: {
                            HStack {
                                Text(option.descriptor.title)
                                Spacer()
                                if feeling == option {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(feeling == option ? [.isSelected] : [])
                    }
                }

                Section("时间") {
                    Toggle("补记过去的感受", isOn: $isBackdated)
                    if isBackdated {
                        DatePicker("发生时间", selection: $occurrence, in: ...Date())
                    }
                }

                Section("备注（可选）") {
                    TextField("当时发生了什么？", text: $note, axis: .vertical)
                }
            }
            .navigationTitle(original == nil ? "记录感受" : "更正记录")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(feeling == nil)
                }
            }
            .alert("未能保存", isPresented: $saveFailed) {
                Button("好", role: .cancel) {}
            } message: {
                Text("你填写的内容还在，可以再试一次。")
            }
        }
    }

    private func save() {
        guard let feeling, feeling.descriptor.kind == kind else { return }
        let now = Date()
        let entry = FeelingEntry(
            id: original?.id ?? UUID(), feeling: feeling,
            occurredAt: isBackdated ? occurrence : now,
            recordedAt: original?.recordedAt ?? now,
            note: note, source: original?.source ?? .iPhoneSelfReport, allDay: kind == .mood && allDay,
            timeZoneID: original?.timeZoneID ?? TimeZone.current.identifier
        )
        do {
            try onSave(entry)
        } catch {
            let errorCode = (error as NSError).code
            Logger(subsystem: "com.qipeijun.feelgood", category: "FeelingJournal")
                .error("保存感受失败，错误码 \(errorCode, privacy: .public)")
            saveFailed = true
        }
    }
}
