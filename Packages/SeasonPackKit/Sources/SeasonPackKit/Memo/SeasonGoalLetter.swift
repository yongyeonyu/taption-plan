import SwiftUI

struct SeasonGoalLetter: View {
    let center: SeasonPackCenter
    let period: SeasonGoalPeriod
    let language: String
    let showLastYear: Bool

    @State private var saved: SeasonGoals?
    @State private var previous: SeasonGoals?
    @State private var draft = Array(repeating: "", count: SeasonGoals.count)
    @State private var editing = false
    @State private var confirming = false
    @State private var loadFailed = false
    @State private var error: String?
    @FocusState private var focused: Int?

    private var access: SeasonGoalPeriod.Access {
        guard !loadFailed, let now = center.eventDate else { return .locked }
        return period.access(at: now, saved: saved)
    }

    private var ink: Color { Color(red: 0.67, green: 0.26, blue: 0.19) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if showLastYear, let previous {
                Text(SeasonPackText.ui("{0}년의 나에게서 온 편지", "A letter from me in {0}", language: language, arguments: [String(previous.year)]))
                    .font(.title3.bold()).accessibilityAddTraits(.isHeader)
                lines(previous)
                Text(SeasonPackText.ui("작은 걸음 하나도 잘했어. 올해도 같이 걷자!", "Every little step counts. Let’s keep going!", language: language))
                    .font(.subheadline).foregroundStyle(.secondary)
                Divider().padding(.vertical, 6)
            }
            if saved != nil || access == .write || loadFailed {
                Text(SeasonPackText.ui("{0}년 나의 목표", "My goals for {0}", language: language, arguments: [String(period.year)]))
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if loadFailed {
                    Text(SeasonPackText.ui("편지를 열 수 없어요. 잠시 후 다시 열어 주세요.", "Can’t open your letter. Please try again.", language: language))
                } else {
                    Text(hint).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if editing && access != .locked {
                        fields
                    } else if let saved {
                        lines(saved)
                        if access != .locked {
                            Button(SeasonPackText.ui("목표 수정하기", "Edit goals", language: language)) {
                                resetDraft()
                                editing = true
                            }
                            .buttonStyle(.bordered).controlSize(.large)
                        }
                    }
                }
            } else if let date = center.eventDate, date < period.writing.start {
                Label(SeasonPackText.ui("12월 31일에 새 목표를 적을 수 있어요.", "Come back on Dec 31 to write your goals.", language: language), systemImage: "envelope")
            }
            if saved != nil && !editing && access != .locked {
                Label(SeasonPackText.ui("연말에 화랑이가 다시 배달해 드릴게요!", "Hwarang will bring this letter back at year’s end!", language: language), systemImage: "pawprint.fill")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
        }
        .onAppear { load() }
        .alert(SeasonPackText.ui("설날 수정은 한 번뿐이에요", "One edit for Seollal", language: language), isPresented: $confirming) {
            Button(SeasonPackText.ui("이대로 봉인하기", "Seal my letter", language: language)) { save(revision: true) }
            Button(SeasonPackText.ui("더 생각하기", "Keep editing", language: language), role: .cancel) {}
        } message: {
            Text(SeasonPackText.ui("저장하면 올해 목표를 더는 바꿀 수 없어요.", "After saving, you can’t change these goals again.", language: language))
        }
    }

    private var hint: String {
        switch access {
        case .write:
            return SeasonPackText.ui("다섯 가지까지 적어 보세요. 1월 3일까지 자유롭게 고치고, 설 연휴에 딱 한 번 더 바꿀 수 있어요.", "Add up to five goals. Edit through Jan 3, then once more during Seollal.", language: language)
        case .revise:
            return SeasonPackText.ui("설 연휴에 한 번만 고칠 수 있어요. 저장할 때까지 천천히 생각해 보세요.", "One edit this Seollal. Take your time before saving.", language: language)
        case .locked:
            return SeasonPackText.ui("꼭꼭 봉인했어요. 연말에 다시 펼쳐 봐요!", "Sealed with love. Let’s open it again at year’s end!", language: language)
        }
    }

    private func lines(_ goals: SeasonGoals) -> some View {
        ForEach(goals.lines.indices, id: \.self) { index in
            Label {
                Text(goals.lines[index]).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(ink).accessibilityHidden(true)
            }
        }
    }

    private func example(_ index: Int) -> String {
        switch index {
        case 0: SeasonPackText.ui("예쁜 하늘 자주 올려다보기", "Look up at the sky more often", language: language)
        case 1: SeasonPackText.ui("한 달에 책 한 권 읽기", "Read a book each month", language: language)
        case 2: SeasonPackText.ui("좋아하는 사람과 산책하기", "Take walks with someone I love", language: language)
        case 3: SeasonPackText.ui("작은 기쁨을 한 줄씩 적기", "Write down little joys", language: language)
        default: SeasonPackText.ui("나를 더 많이 칭찬하기", "Be kinder to myself", language: language)
        }
    }

    private var fields: some View {
        VStack(spacing: 8) {
            ForEach(draft.indices, id: \.self) { index in
                HStack(spacing: 12) {
                    Text(String(index + 1)).font(.callout.bold()).foregroundStyle(ink)
                        .frame(width: 28, height: 28).background(Color(red: 1, green: 0.9, blue: 0.83), in: Circle())
                        .accessibilityHidden(true)
                    let title = SeasonPackText.ui("목표 {0}", "Goal {0}", language: language, arguments: [String(index + 1)])
                    TextField(title, text: $draft[index], prompt: Text(example(index)), axis: .vertical)
                        .lineLimit(1...4).textFieldStyle(.plain)
                        .focused($focused, equals: index)
                        .accessibilityLabel(title).accessibilityIdentifier("seasonGoal\(index)")
                        .onChange(of: draft[index]) { _, text in
                            if text.count > SeasonGoals.limit { draft[index] = String(text.prefix(SeasonGoals.limit)) }
                        }
                }
                .frame(minHeight: 44)
                Divider()
            }
            Button {
                focused = nil
                if access == .revise { confirming = true } else { save(revision: false) }
            } label: {
                Label(SeasonPackText.ui("목표 저장하기", "Save goals", language: language), systemImage: "envelope.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }
            .accessibilityIdentifier("seasonGoalSave")
            .buttonStyle(.borderedProminent).tint(ink).controlSize(.large).padding(.top, 10)
            .disabled(SeasonGoals.normalized(draft) == (saved?.lines ?? []))
            if saved != nil {
                Button(SeasonPackText.ui("취소", "Cancel", language: language)) {
                    editing = false
                    error = nil
                    resetDraft()
                }.frame(minHeight: 44)
            }
        }
    }

    private func resetDraft() {
        let lines = saved?.lines ?? []
        draft = Array((lines + Array(repeating: "", count: SeasonGoals.count)).prefix(SeasonGoals.count))
    }

    private func load() {
        guard let store = center.memoStore else { loadFailed = true; return }
        do {
            saved = try store.goals(year: period.year)
            if showLastYear { previous = try store.goals(year: period.year - 1) }
            resetDraft()
            editing = saved == nil && access == .write
        } catch { loadFailed = true }
    }

    private func save(revision: Bool) {
        do {
            guard let store = center.memoStore, let now = center.clock?.eventDate, center.goalPeriod == period else {
                throw SeasonPackMemoError.readOnly
            }
            saved = try store.saveGoals(draft, period: period, previous: saved, confirmingRevision: revision, now: now)
            editing = false
            error = nil
        } catch SeasonPackMemoError.readOnly {
            error = SeasonPackText.ui("수정할 수 있는 시간이 바뀌었어요. 편지를 다시 열어 주세요.", "Your editing window changed. Reopen the letter.", language: language)
        } catch {
            self.error = SeasonPackText.ui("저장하지 못했어요. 다시 시도해 주세요.", "Couldn’t save. Please try again.", language: language)
        }
    }
}
