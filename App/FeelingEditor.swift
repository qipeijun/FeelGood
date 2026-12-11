#if os(iOS)
import SwiftUI
import OSLog
import FeelingJournal

/// iPhone 极速快记 Sheet：单手可达的 3 秒快选 + 底部主保存钮 + 触觉反馈。
struct FeelingEditor: View {
    let original: FeelingEntry?
    let onSave: (FeelingEntry) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var kind: FeelingKind
    @State private var feeling: Feeling?
    @State private var note: String
    @State private var allDay: Bool
    @State private var isBackdated: Bool
    @State private var occurrence: Date
    @State private var saveFailed = false
    @State private var selectionTick = 0
    @State private var savedTick = 0

    init(
        initialDate: Date,
        isBackdated: Bool,
        initialKind: FeelingKind = .pressure,
        original: FeelingEntry? = nil,
        onSave: @escaping (FeelingEntry) throws -> Void
    ) {
        _occurrence = State(initialValue: original?.occurredAt ?? initialDate)
        _isBackdated = State(initialValue: original != nil || isBackdated)
        _kind = State(initialValue: original?.feeling.descriptor.kind ?? initialKind)
        _feeling = State(initialValue: original?.feeling)
        _note = State(initialValue: original?.note ?? "")
        _allDay = State(initialValue: original?.allDay == true)
        self.original = original
        self.onSave = onSave
    }

    private var options: [Feeling] {
        Feeling.allCases.filter { $0.descriptor.kind == kind }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("感受类型", selection: $kind) {
                        ForEach(FeelingKind.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, newKind in
                        selectionTick += 1
                        if let current = feeling, current.descriptor.kind != newKind {
                            feeling = nil
                        }
                    }

                    choiceGrid

                    TextField("写一句当时发生的事（可选）", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(FGTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(FGTheme.cardStroke, lineWidth: 0.5)
                        )

                    FGCard(padding: 0, cornerRadius: 18) {
                        VStack(spacing: 0) {
                            if kind == .mood {
                                Toggle("记为全天心情", isOn: $allDay)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                Divider().padding(.leading, 16)
                            }
                            Toggle("补记过去的时间", isOn: $isBackdated.animation(reduceMotion ? nil : FGMotion.snappy))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                            if isBackdated {
                                Divider().padding(.leading, 16)
                                DatePicker("发生时间", selection: $occurrence, in: ...Date())
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Text(primaryButtonTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(feeling == nil ? Color.secondary.opacity(0.32) : FGTheme.brand)
                        )
                }
                .buttonStyle(FGPressButtonStyle())
                .disabled(feeling == nil)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
            .background(FGTheme.canvas.ignoresSafeArea())
            .navigationTitle(original == nil ? "记录感受" : "更正记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .fontWeight(.semibold)
                        .disabled(feeling == nil)
                }
            }
            .sensoryFeedback(.selection, trigger: selectionTick)
            .sensoryFeedback(.success, trigger: savedTick)
            .alert("未能保存", isPresented: $saveFailed) {
                Button("好", role: .cancel) {}
            } message: {
                Text("你填写的内容还在，可以再试一次。")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
    }

    private var primaryButtonTitle: String {
        guard let feeling else { return "先选一项此刻感受" }
        let prefix = original == nil ? "保存" : "更新"
        return "\(prefix)\(kind.title) · \(feeling.descriptor.title)"
    }

    private var choiceGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 8),
            count: options.count == 5 ? 5 : 3
        )
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(options) { option in
                let isSelected = feeling == option
                let tint = FGTheme.color(for: option)
                Button {
                    selectionTick += 1
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                        feeling = option
                    }
                } label: {
                    VStack(spacing: 6) {
                        Circle()
                            .fill(tint)
                            .frame(width: 11, height: 11)
                            .scaleEffect(isSelected && !reduceMotion ? 1.18 : 1)
                        Text(option.descriptor.title)
                            .font(options.count == 5 ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                            .foregroundStyle(isSelected ? tint : Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(isSelected ? tint.opacity(0.14) : FGTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isSelected ? tint : FGTheme.cardStroke, lineWidth: isSelected ? 1.6 : 0.5)
                    )
                }
                .buttonStyle(FGPressButtonStyle())
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
    }

    private func save() {
        guard let feeling, feeling.descriptor.kind == kind else { return }
        let now = Date()
        let entry = FeelingEntry(
            id: original?.id ?? UUID(),
            feeling: feeling,
            occurredAt: isBackdated ? occurrence : now,
            recordedAt: original?.recordedAt ?? now,
            note: note,
            source: original?.source ?? .iPhoneSelfReport,
            allDay: kind == .mood && allDay,
            timeZoneID: original?.timeZoneID ?? TimeZone.current.identifier
        )
        do {
            try onSave(entry)
            savedTick += 1
        } catch {
            let errorCode = (error as NSError).code
            Logger(subsystem: "com.qipeijun.feelgood", category: "FeelingJournal")
                .error("保存感受失败，错误码 \(errorCode, privacy: .public)")
            saveFailed = true
        }
    }
}
#endif
