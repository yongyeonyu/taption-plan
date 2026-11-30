import SwiftUI
import TaptionPlanCore

/// 할 일 패널의 앱 계획·메모 카드(PSW1123A01, 메모는 MSW1123A01). 좌우로 밀면 편집(연필)·삭제(휴지통) 단추가 드러난다.
/// 가로로 민 것만 잡아서 세로 스크롤은 그대로 둔다. 한 번에 한 카드만 열린다(`openID`).
struct MapHomePlanSwipeRow<Content: View>: View {
    let id: UUID
    @Binding var openID: UUID?
    let language: MapHomeLanguage
    let canEdit: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    /// 단추 이름(보이스오버). 비우면 일정 이름.
    var editLabel: String? = nil
    var deleteLabel: String? = nil
    @ViewBuilder let content: Content

    private var editText: String { editLabel ?? language.text("일정 고치기", "Edit plan") }
    private var deleteText: String { deleteLabel ?? language.text("일정 지우기", "Delete plan") }

    enum Side { case leading, trailing }

    @State private var side: Side?
    @State private var drag: CGFloat = 0

    /// 드러나는 폭. 단추가 하나(지우기만)면 그만큼 좁힌다.
    private var reveal: CGFloat { canEdit ? 104 : 54 }

    private var base: CGFloat {
        switch side {
        case .leading: reveal
        case .trailing: -reveal
        case nil: 0
        }
    }

    private var offset: CGFloat {
        let raw = base + drag
        let limit = reveal + 24
        return min(limit, max(-limit, raw))
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                actions.opacity(offset > 0 ? min(1, offset / reveal) : 0).allowsHitTesting(offset > 0)
                Spacer(minLength: 0)
                actions.opacity(offset < 0 ? min(1, -offset / reveal) : 0).allowsHitTesting(offset < 0)
            }
            .accessibilityHidden(true)
            // 누르는 자리도 카드와 함께 옮겨야 드러난 단추가 가려지지 않는다.
            content
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .offset(x: offset)
        }
        .clipShape(Rectangle())
        .simultaneousGesture(swipe)
        .onChange(of: openID) { _, value in
            if value != id, side != nil { withAnimation(.snappy) { side = nil } }
        }
        .onDisappear { side = nil; drag = 0 }
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            if canEdit { Button(editText, action: onEdit) }
            Button(deleteText, action: onDelete)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if canEdit {
                actionButton("pencil", tint: Color.tpReferenceBlue, label: editText) {
                    close()
                    onEdit()
                }
            }
            actionButton("trash", tint: Color.tpDanger, label: deleteText) {
                close()
                onDelete()
            }
        }
        .padding(.horizontal, 4)
        .frame(width: reveal)
    }

    private func actionButton(_ symbol: String, tint: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: TaptionType.scaled(TaptionType.snapped(15)), weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(tint, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 15)
            .onChanged { value in
                // 세로로 더 많이 움직였으면 스크롤에 맡긴다.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if openID != id, openID != nil { openID = nil }
                drag = value.translation.width
            }
            .onEnded { value in
                let moved = abs(value.translation.width) > abs(value.translation.height)
                let end = base + (moved ? value.predictedEndTranslation.width : 0)
                withAnimation(.snappy) {
                    drag = 0
                    if end <= -reveal / 2 {
                        side = .trailing
                    } else if end >= reveal / 2 {
                        side = .leading
                    } else {
                        side = nil
                    }
                }
                if side != nil { openID = id } else if openID == id { openID = nil }
            }
    }

    private func close() {
        guard side != nil || openID != nil else { return }
        withAnimation(.snappy) { side = nil; drag = 0 }
        openID = nil
    }
}

/// 앱 계획 고치기 시트(PSW1123A01): 이름·시작·끝·중요 표시. 분류·반복·상위 계획은 그대로 둔다.
struct MapHomePlanEditSheet: View {
    let plan: PlanRecord
    let language: MapHomeLanguage
    let onSave: (_ title: String, _ span: TimeSpan, _ isImportant: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var start: Date
    @State private var end: Date
    @State private var isImportant: Bool

    init(plan: PlanRecord, language: MapHomeLanguage, onSave: @escaping (_ title: String, _ span: TimeSpan, _ isImportant: Bool) -> Void) {
        self.plan = plan
        self.language = language
        self.onSave = onSave
        _title = State(initialValue: plan.title)
        _start = State(initialValue: plan.span.start)
        _end = State(initialValue: plan.span.end)
        _isImportant = State(initialValue: plan.isImportant)
    }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !cleanTitle.isEmpty && end > start }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(language.text("일정 이름", "Plan name"), text: $title)
                }
                Section {
                    DatePicker(language.text("시작", "Start"), selection: $start)
                        .onChange(of: start) { old, new in
                            // 시작을 옮기면 길이를 지켜 끝도 함께 옮긴다.
                            end = end.addingTimeInterval(new.timeIntervalSince(old))
                        }
                    DatePicker(language.text("끝", "End"), selection: $end, in: start...)
                }
                Section {
                    Toggle(language.text("중요", "Important"), isOn: $isImportant)
                }
            }
            .navigationTitle(language.text("일정 고치기", "Edit plan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("취소", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("저장", "Save")) {
                        onSave(cleanTitle, TimeSpan(start: start, end: end), isImportant)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#if DEBUG
/// 계획 카드 스와이프 모양 확인용(PSW1123A01, Debug 전용). `-planSwipePreview`로 띄운다.
struct MapHomePlanSwipePreviewHost: View {
    @State private var plans: [PlanRecord] = {
        let day = Calendar.current.startOfDay(for: .now)
        return [("Meeting", 15, false), ("Dentist", 17, false), ("Calendar event", 19, true)].map { title, hour, fixed in
            let start = day.addingTimeInterval(TimeInterval(hour * 3600))
            return PlanRecord(title: title, span: TimeSpan(start: start, end: start.addingTimeInterval(3600)), categoryID: "work", isFixed: fixed)
        }
    }()
    @State private var openID: UUID?
    @State private var editing: PlanRecord?
    private let language = MapHomeLanguage.korean

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(plans) { plan in
                    MapHomePlanSwipeRow(id: plan.id, openID: $openID, language: language, canEdit: !plan.isFixed,
                                        onEdit: { editing = plan },
                                        onDelete: { withAnimation(.snappy) { plans.removeAll { $0.id == plan.id } } }) {
                        MapHomeTodoScheduleCard(systemImage: "checkmark.circle", title: plan.title,
                                                time: MapHomeTodoScheduleCard.time(plan.span, allDay: false, language: language))
                    }
                }
                ForEach(0..<20, id: \.self) { Text("row \($0)").frame(height: 40) }
            }
            .frame(width: 264, alignment: .leading)
            .padding(8)
            .background(Color.tpBackground.opacity(0.92), in: RoundedRectangle(cornerRadius: TaptionCorner.large, style: .continuous))
            .simultaneousGesture(TapGesture().onEnded { if openID != nil { openID = nil } })
            .padding(.top, 80)
        }
        .frame(maxWidth: .infinity)
        .background(Color.gray.opacity(0.3))
        .sheet(item: $editing) { plan in
            MapHomePlanEditSheet(plan: plan, language: language) { title, span, important in
                guard let index = plans.firstIndex(where: { $0.id == plan.id }) else { return }
                plans[index].title = title
                plans[index].span = span
                plans[index].isImportant = important
            }
        }
    }
}
#endif
