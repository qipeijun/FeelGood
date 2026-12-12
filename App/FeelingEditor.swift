#if os(iOS)
import SwiftUI
import OSLog
import FeelingJournal

/// 按评审原型的 24×24 坐标绘制，支持自定义反色（用于选中态高对比度胶囊）。
struct FGMoodGlyph: View {
    let feeling: Feeling
    var tint: Color? = nil

    var body: some View {
        if feeling.descriptor.kind == .mood {
            let resolvedTint = tint ?? FGTheme.color(for: feeling)
            Canvas { context, size in
                let side = min(size.width, size.height)
                context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
                context.scaleBy(x: side / 24, y: side / 24)
                var outline = Path(ellipseIn: CGRect(x: 3.4, y: 3.4, width: 17.2, height: 17.2))
                var dots = Path()
                var sparkle = Path()

                func eyes(y: CGFloat, radius: CGFloat) -> Path {
                    var path = Path()
                    for x: CGFloat in [9.2, 14.8] {
                        path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
                    }
                    return path
                }

                switch feeling {
                case .veryHappy:
                    outline.move(to: CGPoint(x: 8.2, y: 10.6))
                    outline.addQuadCurve(to: CGPoint(x: 10.6, y: 10.6), control: CGPoint(x: 9.4, y: 9.1))
                    outline.move(to: CGPoint(x: 13.4, y: 10.6))
                    outline.addQuadCurve(to: CGPoint(x: 15.8, y: 10.6), control: CGPoint(x: 14.6, y: 9.1))
                    outline.move(to: CGPoint(x: 8.5, y: 14.1))
                    outline.addQuadCurve(to: CGPoint(x: 15.5, y: 14.1), control: CGPoint(x: 12, y: 17.6))
                    sparkle.move(to: CGPoint(x: 19.8, y: 2.6))
                    sparkle.addLine(to: CGPoint(x: 19.8, y: 5.8))
                    sparkle.move(to: CGPoint(x: 18.2, y: 4.2))
                    sparkle.addLine(to: CGPoint(x: 21.4, y: 4.2))
                case .happy:
                    dots = eyes(y: 10.2, radius: 0.9)
                    outline.move(to: CGPoint(x: 8.8, y: 14.1))
                    outline.addQuadCurve(to: CGPoint(x: 15.2, y: 14.1), control: CGPoint(x: 12, y: 16.8))
                case .calm:
                    outline.move(to: CGPoint(x: 8.4, y: 10.4))
                    outline.addLine(to: CGPoint(x: 10.3, y: 10.4))
                    outline.move(to: CGPoint(x: 13.7, y: 10.4))
                    outline.addLine(to: CGPoint(x: 15.6, y: 10.4))
                    outline.move(to: CGPoint(x: 9.4, y: 14.9))
                    outline.addLine(to: CGPoint(x: 14.6, y: 14.9))
                case .lowMood:
                    dots = eyes(y: 10.4, radius: 0.85)
                    outline.move(to: CGPoint(x: 9.2, y: 15.6))
                    outline.addQuadCurve(to: CGPoint(x: 14.8, y: 15.3), control: CGPoint(x: 12, y: 13.9))
                case .veryLowMood:
                    outline.move(to: CGPoint(x: 8.2, y: 10.1))
                    outline.addQuadCurve(to: CGPoint(x: 10.6, y: 10.1), control: CGPoint(x: 9.4, y: 11.4))
                    outline.move(to: CGPoint(x: 13.4, y: 10.1))
                    outline.addQuadCurve(to: CGPoint(x: 15.8, y: 10.1), control: CGPoint(x: 14.6, y: 11.4))
                    outline.move(to: CGPoint(x: 8.8, y: 16))
                    outline.addQuadCurve(to: CGPoint(x: 15.2, y: 16), control: CGPoint(x: 12, y: 13.3))
                default: return
                }
                context.fill(dots, with: .color(resolvedTint))
                context.stroke(outline, with: .color(resolvedTint),
                               style: StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
                context.stroke(sparkle, with: .color(resolvedTint),
                               style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("心情\(feeling.descriptor.title)")
        }
    }
}

/// iPhone 快记与更正弹层（ADR-0003）。
struct FeelingEditor: View {
    let original: FeelingEntry?
    let onSave: (FeelingEntry) throws -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private let initialDate: Date
    private let initiallyBackdated: Bool
    @State private var submissionStarted = false
    @State private var draftID = UUID()
    @State private var firstAttempt: Date?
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
        initialKind: FeelingKind = .mood,
        original: FeelingEntry? = nil,
        onSave: @escaping (FeelingEntry) throws -> Void
    ) {
        self.initialDate = initialDate
        self.initiallyBackdated = isBackdated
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

    private var hasUnsavedChanges: Bool {
        if let original {
            return feeling != original.feeling
                || note != original.note
                || allDay != (original.allDay == true)
                || !isBackdated || occurrence != original.occurredAt
        }
        return feeling != nil || !note.isEmpty || allDay || isBackdated != initiallyBackdated
            || (isBackdated && occurrence != initialDate)
    }

    var body: some View {
        FGSheetContainer(
            title: original == nil ? "记下此刻" : "更正记录",
            detentStyle: .comfortable,
            preventDismiss: hasUnsavedChanges
        ) {
            VStack(alignment: .leading, spacing: 14) {
                FGSegmentedControl(
                    items: FeelingKind.allCases,
                    selection: $kind,
                    title: { $0 == .pressure ? "压力" : $0.title }
                )
                .onChange(of: kind) { _, newKind in
                    selectionTick += 1
                    if let current = feeling, current.descriptor.kind != newKind {
                        feeling = nil
                    }
                }

                choiceGrid

                TextField("写一句此刻的备注（可选）", text: $note, axis: .vertical)
                    .font(.system(size: 14))
                    .lineLimit(2...4)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .background(FGRecess(cornerRadius: 14))

                VStack(spacing: 0) {
                    if kind == .mood {
                        Toggle("记为全天心情", isOn: $allDay)
                            .font(.system(size: 14, weight: .medium))
                            .tint(FGTheme.feelingGreen)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 16)
                    }
                    Toggle("补记过去的时间", isOn: $isBackdated.animation(reduceMotion ? nil : FGMotion.snappy))
                        .font(.system(size: 14, weight: .medium))
                        .tint(FGTheme.feelingGreen)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    if isBackdated {
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 16)
                        DatePicker("发生时间", selection: $occurrence, in: ...Date())
                            .font(.system(size: 14, weight: .medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                    }
                }
                .background(FGRecess(cornerRadius: 16))
            }
        } footer: {
            FGSheetPrimaryButton(
                title: primaryButtonTitle,
                isDisabled: feeling?.descriptor.kind != kind || submissionStarted,
                action: save
            )
        }
        .sensoryFeedback(.selection, trigger: selectionTick)
        .sensoryFeedback(.success, trigger: savedTick)
        .alert("未能保存", isPresented: $saveFailed) {
            Button("继续编辑", role: .cancel) {}
        } message: {
            Text("你填写的内容还在，可以再试一次。")
        }
    }

    private var primaryButtonTitle: String {
        guard let feeling else { return "先选一项此刻感受" }
        let prefix = original == nil ? "保存" : "更新"
        return "\(prefix)\(kind == .pressure ? "压力" : kind.title) · \(feeling.descriptor.title)"
    }

    private var choiceGrid: some View {
        let spacing: CGFloat = kind == .mood ? 6 : 8
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: spacing),
            count: typeSize.isAccessibilitySize ? 2 : options.count
        )
        return LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(options) { option in
                let isSelected = feeling == option
                Button {
                    selectionTick += 1
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                        feeling = option
                    }
                } label: {
                    VStack(spacing: 6) {
                        if kind == .mood {
                            FGMoodGlyph(feeling: option, tint: isSelected ? FGTheme.onBrand : nil)
                                .frame(width: 22, height: 22)
                                .accessibilityHidden(true)
                        }
                        Text(option.descriptor.title)
                            .font(.system(size: kind == .mood ? 11.5 : 13.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? FGTheme.onBrand : FGTheme.inkSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: kind == .mood ? 64 : 52)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isSelected ? FGTheme.brand : FGTheme.recessFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? Color.clear : FGTheme.hairline, lineWidth: 0.6)
                    )
                    .scaleEffect(isSelected && !reduceMotion ? 1.02 : 1.0)
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.96))
                .accessibilityLabel("\(kind.title)\(option.descriptor.title)")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
    }

    private func save() {
        guard !submissionStarted, let feeling, feeling.descriptor.kind == kind else { return }
        submissionStarted = true
        let now = firstAttempt ?? Date()
        firstAttempt = now
        let entry = FeelingEntry(
            id: original?.id ?? draftID,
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
            submissionStarted = false
            let errorCode = (error as NSError).code
            Logger(subsystem: "com.qipeijun.feelgood", category: "FeelingJournal")
                .error("保存感受失败，错误码 \(errorCode, privacy: .public)")
            saveFailed = true
        }
    }
}
#endif
