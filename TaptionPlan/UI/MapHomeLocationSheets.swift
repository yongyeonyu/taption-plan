import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

enum MapHomeUserLocationSelection: Identifiable, Hashable {
    case frequentPlace(UUID)
    case transit(UUID)

    var id: String {
        switch self {
        case .frequentPlace(let id): "frequent-" + id.uuidString
        case .transit(let id): "transit-" + id.uuidString
        }
    }
}

struct MapHomeUserLocationActionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AppModel
    let selection: MapHomeUserLocationSelection
    let language: MapHomeLanguage

    @State private var name = ""
    @State private var draftIcon: CustomPlaceIcon?
    @FocusState private var nameFocused: Bool
    @State private var isEditing = false
    @State private var showsDeleteConfirmation = false

    private var frequentPlace: FrequentPlace? {
        guard case .frequentPlace(let id) = selection else { return nil }
        return model.settings.frequentPlaces.first { $0.id == id }
    }

    private var transitLocation: UserTransitLocation? {
        guard case .transit(let id) = selection else { return nil }
        return model.settings.userTransitLocations.first { $0.id == id }
    }

    private var locationName: String {
        if let frequentPlace { return frequentPlace.displayName }
        return transitLocation?.name ?? ""
    }

    private var locationSubtitle: String {
        if let transitLocation {
            return language.runtimeText(
                transitLocation.kind.title,
                transitLocation.kind.englishTitle
            )
        }
        if frequentPlace?.kind == .restaurant {
            return language.text("등록 식당", "Restaurant")
        }
        return language.text("사용자 위치", "User location")
    }

    private var locationIcon: String {
        if isEditing, frequentPlace?.kind == .custom {
            return draftIcon?.rawValue ?? FrequentPlaceKind.custom.systemImage
        }
        return transitLocation?.kind.systemImage
            ?? frequentPlace?.locationSymbol
            ?? FrequentPlaceKind.custom.systemImage
    }

    private var locationTint: Color {
        if let frequentPlace,
           let destination = MapHomeLocationDestination(placeKind: frequentPlace.kind) {
            return destination.tint
        }
        return transitLocation == nil
            ? MapHomeLocationDestination.user.tint
            : Color.tpReferenceBlue
    }

    var body: some View {
        ScrollView {
            content
        }
        .background(Color.tpSurface)
        .onAppear {
            #if DEBUG
            // `-locationSheetPreview`: 이름 고치기 칸을 펼친 채로 연다(DSN1202A10, 모양 확인용).
            if ProcessInfo.processInfo.arguments.contains("-locationSheetPreview") { beginEditing() }
            #endif
        }
        .confirmationDialog(
            language.text("이 위치를 삭제할까요?", "Delete this location?"),
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(language.text("위치 삭제", "Delete location"), role: .destructive) {
                deleteLocation()
            }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: locationIcon)
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(18)), weight: .semibold))
                    .foregroundStyle(locationTint)
                    .frame(width: 34, height: 34)
                    .background(
                        locationTint.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(locationName)
                        .font(.tp(19, TaptionWeight.heading))
                        .foregroundStyle(Color.tpInk)
                        .lineLimit(1)
                    Text(locationSubtitle)
                        .font(.tp(11, .medium))
                        .foregroundStyle(Color.tpSecondary)
                }
                Spacer(minLength: 0)
            }

            if isEditing {
                TextField(
                    language.text("위치 이름", "Location name"),
                    text: $name
                )
                .focused($nameFocused)
                .textFieldStyle(.plain)
                .padding(.horizontal, TaptionSpacing.x3)
                .frame(minHeight: 44)
                // 시스템 회색 칸 대신 앱 단색 면 + 따뜻한 얇은 선(DSN1202A10).
                .background(Color.tpCard, in: RoundedRectangle(cornerRadius: TaptionCorner.small, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: TaptionCorner.small, style: .continuous)
                        .stroke(Color.tpLine, lineWidth: TaptionBorder.width)
                }

                if frequentPlace?.kind == .custom {
                    CustomPlaceIconPicker(selection: $draftIcon, language: language) {
                        nameFocused = false
                    }
                }

                HStack(spacing: 8) {
                    Button(language.text("취소", "Cancel")) {
                        name = locationName
                        isEditing = false
                    }
                    .buttonStyle(.bordered)

                    Button(language.text("저장", "Save")) {
                        saveLocation()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                // 시스템 검정 대신 앱 강조색(DSN1202A10, 다른 장소 시트의 저장 단추와 같게).
                .tint(Color.tpAccent)
            } else {
                Button {
                    beginEditing()
                } label: {
                    Label(
                        language.text("위치 편집", "Edit location"),
                        systemImage: "pencil"
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .tint(Color.tpAccent)

                Button(role: .destructive) {
                    showsDeleteConfirmation = true
                } label: {
                    Label(
                        language.text("위치 삭제", "Delete location"),
                        systemImage: "trash"
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }

            if let frequentPlace {
                MapHomePlaceRangeEditor(model: model, placeID: frequentPlace.id, language: language)
            }
        }
        .padding(20)
    }

    private func beginEditing() {
        name = locationName
        draftIcon = frequentPlace?.displayedIcon
        isEditing = true
    }

    private func saveLocation() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        switch selection {
        case .frequentPlace(let id):
            model.updateFrequentPlaceLabel(id, name: cleanName, icon: draftIcon)
        case .transit(let id):
            model.renameUserTransitLocation(id, name: cleanName)
        }
        name = cleanName
        isEditing = false
    }

    private func deleteLocation() {
        switch selection {
        case .frequentPlace(let id):
            model.deleteFrequentPlace(id)
        case .transit(let id):
            model.deleteUserTransitLocation(id)
        }
        dismiss()
    }
}

private struct CustomPlaceIconPicker: View {
    @Binding var selection: CustomPlaceIcon?
    let language: MapHomeLanguage
    let onPick: () -> Void

    private static let columns = Array(repeating: GridItem(.flexible(minimum: 44), spacing: 8), count: 5)

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(language.text("아이콘", "Icon"))
                    .font(.tp(14, TaptionWeight.heading))
                Text(selection?.title(language) ?? language.text("기본", "Default"))
                    .font(.tp(12, .medium))
                    .foregroundStyle(Color.tpSecondary)
                Spacer()
                if selection != nil {
                    Button(language.text("기본으로", "Reset")) {
                        selection = nil
                        onPick()
                    }
                    .font(.tp(13, .semibold))
                    .foregroundStyle(Color.tpAccent)
                    .accessibilityIdentifier("place.icon.reset")
                }
            }
            .frame(minHeight: 30)
            LazyVGrid(columns: Self.columns, spacing: 8) {
                ForEach(CustomPlaceIcon.allCases, id: \.self) { icon in
                    let selected = selection == icon
                    Button {
                        selection = icon
                        onPick()
                    } label: {
                        Image(systemName: icon.rawValue)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(selected ? Color.tpAccent : Color.tpInk)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selected ? Color.tpAccent.opacity(0.12) : Color.tpCard,
                                        in: RoundedRectangle(cornerRadius: TaptionCorner.small))
                            .overlay {
                                RoundedRectangle(cornerRadius: TaptionCorner.small)
                                    .strokeBorder(selected ? Color.tpAccent : Color.tpLine,
                                                  lineWidth: selected ? 2 : TaptionBorder.width)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(icon.title(language))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("place.icon." + icon.rawValue)
                }
            }
        }
    }
}

private extension CustomPlaceIcon {
    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .apartment: language.text("아파트", "Apartment")
        case .house: language.text("주택", "House")
        case .work: language.text("직장", "Work")
        case .school: language.text("학교", "School")
        case .library: language.text("도서관", "Library")
        case .cafe: language.text("카페", "Café")
        case .dining: language.text("음식점", "Restaurant")
        case .market: language.text("마트", "Grocery store")
        case .shop: language.text("쇼핑", "Shopping")
        case .hospital: language.text("병원", "Hospital")
        case .park: language.text("공원", "Park")
        case .mountain: language.text("산", "Mountain")
        case .gym: language.text("헬스장", "Gym")
        case .pets: language.text("반려동물", "Pets")
        case .music: language.text("음악", "Music")
        case .parking: language.text("주차장", "Parking")
        case .car: language.text("자동차", "Car")
        case .lodging: language.text("숙소", "Lodging")
        case .heart: language.text("하트", "Heart")
        case .favorite: language.text("즐겨찾기", "Favorite")
        }
    }
}

#if DEBUG
/// 실제 위치·저장소를 사용하지 않는 사용자 위치 편집 미리보기.
struct MapHomeUserLocationPreviewHost: View {
    @State private var model: AppModel = {
        var sample = TaptionDataSnapshot.empty
        sample.settings.frequentPlaces = [FrequentPlace(kind: .custom, name: "샘플 아파트",
            point: GeoPoint(latitude: 0, longitude: 0, altitude: 0, horizontalAccuracy: 1, verticalAccuracy: 1))]
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: sample), cloudSyncService: nil)
        model.snapshot = sample
        return model
    }()

    var body: some View {
        if let place = model.settings.frequentPlaces.first(where: { $0.point != nil }) ?? model.settings.frequentPlaces.first {
            MapHomeUserLocationActionSheet(model: model, selection: .frequentPlace(place.id), language: .korean)
        }
    }
}
#endif

struct MapHomeSearchPinLocationSheet: View {
    @Bindable var model: AppModel
    let result: MapHomeSearchResult
    let language: MapHomeLanguage
    let onSaved: (MapHomeUserLocationSelection?) -> Void
    @State private var floor = 1
    @State private var appleCoordinate: CLLocationCoordinate2D?
    @State private var isResolving = false

    /// 카카오 좌표는 저장하지 않는다. 같은 장소의 Apple 좌표로 바꿔 저장한다.
    private var saveCoordinate: CLLocationCoordinate2D { appleCoordinate ?? result.coordinate }
    private var canSave: Bool { !result.isLiveOnly || appleCoordinate != nil }

    /// 내용 높이에 맞춘 팝업 높이. 대중교통 줄이 붙으면서 고정 540pt를 넘어 제목이 잘렸다.
    @State private var contentHeight: CGFloat = 540

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                    let rounded = height.rounded(.up)
                    if rounded != contentHeight { contentHeight = rounded }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.tpSurface)
        .presentationDetents([.height(contentHeight + 12)])
        .presentationBackgroundInteraction(.enabled(upThrough: .height(contentHeight + 12)))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(language.text("위치 추가", "Add location"))
                .font(.tp(20, TaptionWeight.heading))
            VStack(alignment: .leading, spacing: 3) {
                Text(result.title)
                    .font(.tp(15, .semibold))
                if !result.subtitle.isEmpty {
                    Text(result.subtitle)
                        .font(.tp(11, .medium))
                        .foregroundStyle(Color.tpSecondary)
                }
            }

            // 저장 좌표를 찾는 동안에는 단추를 막고 기다림을 보인다. 예전에는 눌러도 아무 반응이 없었다(REV1110A03).
            if result.isLiveOnly, isResolving {
                ProgressView().frame(maxWidth: .infinity)
            }
            if result.isLiveOnly, !isResolving, appleCoordinate == nil {
                Text(language.text("이 장소는 바로 저장할 수 없어요. 지도를 길게 눌러 직접 추가해 주세요.", "This place can't be saved directly. Long-press the map to add it."))
                    .font(.tp(12, .medium))
                    .foregroundStyle(Color.tpSecondary)
            }

            Stepper(value: $floor, in: FloorCalibrationPrompt.range) {
                HStack {
                    Text(language.text("저장할 층수", "Floor to save"))
                    Spacer()
                    Text(language.runtimeText(FloorLabel.korean(floor), FloorLabel.english(floor)))
                        .fontWeight(TaptionWeight.heading)
                        .monospacedDigit()
                        .foregroundStyle(Color.tpReferenceBlue)
                }
            }
            .tint(Color.tpReferenceBlue)
            .task {
                guard result.isLiveOnly else { return }
                isResolving = true
                appleCoordinate = await MapHomeSearchRunner.appleCoordinate(for: result)
                isResolving = false
            }

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                spacing: 8
            ) {
                ForEach(MapHomeLocationDestination.allCases) { destination in
                    Button {
                        save(destination)
                    } label: {
                        HStack(spacing: 8) {
                            Image(destination.iconAssetName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 24, height: 24)
                            Text(language.runtimeText(destination.koreanName, destination.englishName))
                                .font(.tp(13, .semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 11)
                        .background(
                            destination.tint.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.4)
                }
            }

            Divider()

            Text(language.text("대중교통 위치", "Transit location"))
                .font(.tp(13, .semibold))
                .foregroundStyle(Color.tpSecondary)

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                spacing: 8
            ) {
                ForEach(UserTransitLocationKind.allCases, id: \.self) { kind in
                    Button {
                        saveTransit(kind)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: TaptionType.scaled(TaptionType.snapped(14)), weight: .semibold))
                                .foregroundStyle(Color.tpReferenceBlue)
                            Text(
                                language.runtimeText(
                                    kind.title,
                                    kind.englishTitle
                                )
                            )
                                .font(.tp(13, .semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 11)
                        .background(
                            Color.tpReferenceBlue.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.4)
                }
            }
        }
        .padding(20)
        .padding(.top, 8)
    }

    private func save(_ destination: MapHomeLocationDestination) {
        guard canSave else { return }
        let latitude = saveCoordinate.latitude
        let longitude = saveCoordinate.longitude
        if destination == .restaurant {
            let restaurantName = resolvedRestaurantName
            model.addRestaurant(name: restaurantName)
            if let place = model.settings.frequentPlaces.last(where: {
                $0.kind == .restaurant && $0.name == restaurantName
            }) {
                model.setFrequentPlaceLocation(
                    place.id,
                    latitude: latitude,
                    longitude: longitude,
                    floor: floor
                )
            }
        } else if let kind = destination.placeKind,
                  let place = model.settings.frequentPlaces.first(where: {
                      $0.kind == kind
                  }) {
            model.setFrequentPlaceLocation(
                place.id,
                latitude: latitude,
                longitude: longitude,
                floor: floor
            )
        } else if destination == .user {
            model.addCustomFrequentPlace(name: result.title)
            if let place = model.settings.frequentPlaces.last(where: {
                $0.kind == .custom && $0.name == result.title
            }) {
                model.setFrequentPlaceLocation(
                    place.id,
                    latitude: latitude,
                    longitude: longitude,
                    floor: floor
                )
            }
        }
        onSaved(nil)
    }

    private var resolvedRestaurantName: String {
        let title = result.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty,
              title != "사용자 지점",
              title.caseInsensitiveCompare("User location") != .orderedSame
        else {
            let names = Set(
                model.settings.frequentPlaces
                    .filter { $0.kind == .restaurant }
                    .map(\.name)
            )
            if !names.contains("식당") { return "식당" }
            var suffix = 2
            while names.contains("식당 \(suffix)") { suffix += 1 }
            return "식당 \(suffix)"
        }
        return title
    }

    private func saveTransit(_ kind: UserTransitLocationKind) {
        guard canSave else { return }
        let cleanName = result.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let createdID = model.addUserTransitLocation(
            name: cleanName.isEmpty ? kind.title : cleanName,
            kind: kind,
            latitude: saveCoordinate.latitude,
            longitude: saveCoordinate.longitude,
            floor: floor
        ) else { return }
        onSaved(.transit(createdID))
    }
}
