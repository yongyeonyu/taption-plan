# App Store 심사 노트

## 2026-12-16 · ASR1216A01 · 수정 빌드용 영문 회신

수정한 Release를 제출할 때 아래 영문만 사용한다. 기존 제출본에는 적용되지 않는다. 제출 전 서명한 앱·확장의 권한과 실제 기기 화면을 확인한다.

> Thank you for reviewing BOKKI Plan. Please review the updated build.
>
> **Guideline 2.1 — Screen Time**
> This App Store build has no user-facing Screen Time feature. It does not request Screen Time authorization or access app or website usage through Family Controls, Device Activity, or Managed Settings. There is no Screen Time setup step. The app works without this permission.
>
> **Guideline 5 — CallKit**
> We removed CallKit from the distribution build in all regions, including mainland China. The previous implementation observed call state while AirPods were connected. The updated build no longer observes calls or creates automatic call entries. Previously saved timeline entries remain readable. The app does not provide VoIP calling or use PushKit.
>
> **Guideline 5.2.5 — Apple Weather**
> On the main map, open the time sidebar and select a day with weather data. If needed, enable Weather under Display → Sidebar. Tap the Apple Weather mark below the weather column to open Apple’s legal attribution page. The mark and the “Weather data sources and legal notice” link are also available under Menu → Map attribution → Weather.

### 실기기 녹화 순서

1. 개인정보가 없는 시험 기록으로 지도 홈을 연다. 표시 → 사이드바 → 날씨를 켜고 날씨가 있는 날짜를 선택한다.
2. 시간 사이드바를 펼쳐 온도와 날씨 띠 하단의 Apple Weather 마크를 한 화면에 담는다. 마크를 눌러 Apple 출처 페이지가 열린 모습까지 녹화한다.
3. 앱으로 돌아와 메뉴 → 지도 출처 하단의 날씨 항목과 법적 고지 링크를 보여 준다. 필요하면 반대 화면 모드에서도 확인한다.
4. 2.1 보충 영상은 Release 첫 실행 권한 안내를 처음부터 끝까지 보여 준다. Debug에는 앱 사용시간 단계가 있어 대체할 수 없다.

## 보관용 · Screen Time(앱 사용시간)과 워치 없는 수면 (SLP1210A01)

> **지금은 쓰지 않음(STA1213A01, 2026-12-13 대표 결정 「출시 빌드에서 빼기」).** 1.0 출시 빌드(418부터)에는 Screen Time API와 Family Controls 엔타이틀먼트가 없다. 이 노트는 Family Controls 배포 엔타이틀먼트를 받아 다시 넣을 때 쓰는 초안이다. App Store Connect 심사 노트에 이 글을 넣어 두었다면 빼야 한다.

앱 사용시간(Screen Time / Family Controls / Device Activity)을 남기고 심사를 받기 위한 노트 초안입니다.
경로 A(기능 유지)에 대한 대표 결정(2026-12-10, 비야 브리지 `20261210-1013-sleep-accuracy-without-watch`)에 따릅니다.
App Store Connect의 「심사 노트(App Review Information > Notes)」에 그대로 붙일 수 있게 영문을 먼저 두고, 같은 내용의 국문을 아래에 둡니다.

- 대상: `com.taption.plan` (BOKKI Plan) 메인 앱, iOS 26.4 이상
- 엔타이틀먼트: `com.apple.developer.family-controls`, `com.apple.developer.family-controls.app-and-website-usage`
- 관련 코드: `TaptionPlan/Core/ScreenTimeUsageService.swift`, `TaptionPlan/Core/PhoneSleepScoreAdapter.swift`, `TaptionPlan/UI/PermissionOnboardingSheet.swift`

## 1. 심사 노트 (영문, 붙여넣기용)

```text
BOKKI Plan writes a person's day back to them: what they did, where they stayed, and when
they slept. Screen Time (Family Controls / Device Activity) is used for two things, both on
the person's own device, and the app works without it.

1) What we read and why
- App usage: which apps were used and for how long, only for the device that is running the
  app and only for the person who authorized it (.individual). App usage appears on the day
  timeline as ordinary records ("app usage" rows).
- Sleep fallback: app usage is used as one supporting signal for when the person was awake
  at night. It helps measure sleep for people who do not wear an Apple Watch. It is used only
  when the person allowed it and only when the data actually arrives.

2) Personal device only
This is a personal day planner, not a parental-control or family-management product. The app
does not select, block, shield, or time-limit any app, and it does not manage another person's
device. Authorization is requested with FamilyControlsMember.individual. No Family Sharing
child account is involved, and there is no supervision or configuration profile.

3) Nothing leaves the device
App usage samples, sleep evidence, and the derived records are processed and stored on this
device only. They are not uploaded to our servers, not sent to any analytics service, and not
shared with third parties. We keep no server copy. Application tokens from Screen Time are
kept in memory to draw the real app name and icon on screen and are never written to storage
or logs. Deleting the app deletes this data.

4) Data access is regional, and the app is designed for that
iOS 26.4 gives non-tokenized app and website usage data (AuthorizationStatus
.approvedWithDataAccess) only on devices in the EU with an EU Apple Account. Outside the EU,
that status is never granted. In that case, and also when the person declines Screen Time at
all, the app does not show an error, warning, or empty state. It simply continues without app
usage evidence: the day timeline is built from Health, motion, charging, home location, screen
state, and steps, and sleep is estimated from those signals. This is a normal path, not a
degraded one.

5) What to expect when reviewing
- The app builds and runs with Screen Time not authorized. Every screen that needs app usage
  shows a permission row in onboarding and can be skipped.
- If you grant Screen Time, the onboarding row "App usage" calls
  AuthorizationCenter.requestAuthorization(for: .individual). On a non-EU device the system
  grants basic authorization only; the app records "estimated without app usage" and carries
  on. That is expected behavior.
- Sleep shown as "수면 · 추정" (sleep · estimated) is derived from on-device motion, charging,
  location, and screen evidence. Sleep measured by Apple Watch or HealthKit is shown without
  the "estimated" suffix.

6) Privacy policy
See the in-app "Data protection" screen and the public privacy policy. The app has no account,
no sign-in, and no server-side profile.
```

## 2. 심사 노트 (국문 초안, 같은 내용)

- **무엇을, 왜 읽는가**: 앱 사용시간은 ① 하루 타임라인에 「앱 사용」 기록으로 보여 주고, ② 애플워치를 차지 않는 사람의 수면을 잴 때 「깨어 있던 근거」 보조 신호로만 씁니다. 승인한 본인 기기의 기록만 읽습니다(`.individual`).
- **개인 기기 전용**: 이 앱은 하루 기록·계획 앱이며 자녀 보호·가족 관리 앱이 아닙니다. 앱을 고르거나 막거나 시간을 제한하지 않고, 다른 사람 기기를 관리하지 않습니다. 가족 공유 자녀 계정·감독 프로파일과 무관합니다.
- **기기 밖으로 나가지 않음**: 앱 사용 표본·수면 근거·파생 기록은 이 기기에서만 처리·저장합니다. 서버 전송·분석 전송·제3자 공유가 없고, 서버 사본을 두지 않습니다. Screen Time의 앱 토큰은 화면에 이름·아이콘을 그리는 데만 메모리로 쓰고 저장·로그에 남기지 않습니다.
- **지역에 따른 데이터 접근, 그리고 그에 맞춘 동작**: iOS 26.4의 비토큰 앱·웹 사용 데이터(`.approvedWithDataAccess`)는 유럽연합 기기·계정에서만 주어집니다. 유럽연합 밖이거나 사용자가 Screen Time을 허용하지 않으면 앱은 오류·경고·빈 화면을 띄우지 않고, 앱 사용 근거 없이 Health·동작·충전·집 위치·화면 상태·걸음으로 하루와 수면을 기록합니다. 이것이 정상 경로입니다.
- **심사에서 볼 것**: Screen Time 미승인 상태로도 앱이 정상 동작하고, 온보딩의 「앱 사용시간」 줄은 건너뛸 수 있습니다. 승인하면 `.individual`로 요청하고, 비유럽연합 기기에서는 기본 승인만 돌아와 「앱 기록 없이 판정」으로 계속합니다.
- **표시**: 「수면 · 추정」은 기기 안 동작·충전·위치·화면 근거로 잡은 구간이고, 워치·HealthKit이 잰 수면에는 「추정」을 붙이지 않습니다.

## 3. 재도입·배포 전 확인 (Family Controls 배포 엔타이틀먼트 승인 후)

위 STA1213A01 결정으로 1.0 출시 빌드에서는 제외된 상태입니다. 배포 엔타이틀먼트를 받아 다시 넣을 때 macOS에서 아래를 확인해야 심사 노트와 설정이 실제 산출물과 맞습니다.

1. Xcode 26.4 이상에서 `TaptionPlan.xcodeproj`를 열고 메인 앱 타깃 → Signing & Capabilities에 **Family Controls**와 **Family Controls App and Website Usage**가 켜져 있는지 확인합니다(이 PR은 `project.pbxproj`의 `TargetAttributes > SystemCapabilities`에 두 키를 넣었습니다. Xcode가 다른 식별자로 다시 쓰면 Xcode가 쓴 값을 따릅니다).
2. Apple 개발자 포털 Certificates, Identifiers & Profiles → Identifiers → `com.taption.plan`에서 두 capability를 켜고, **App Store 배포 프로파일을 재발급**합니다(현행 프로파일은 INVALID).
3. `xcodebuild build -scheme TaptionPlan -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/CIDD archive` 뒤 `codesign -d --entitlements :- <아카이브의 TaptionPlan.app>`으로 메인 앱에 `com.apple.developer.family-controls`와 `com.apple.developer.family-controls.app-and-website-usage` 두 키가 실렸는지 확인합니다. 프로파일도 `security cms -D -i embedded.mobileprovision`으로 두 키를 확인합니다(프로파일에 `family-controls`만 있고 `app-and-website-usage`가 빠지는 사례가 보고되어 있습니다).
4. 아이폰 11 Pro(국내·비유럽연합)에서 권한 미승인 상태로 하루를 지나 보내고, 오류·빈 상태 경고 없이 수면이 생성되는지, 수면 줄에 「추정」이 붙는지 확인합니다.
5. 애플워치 없이 하룻밤 지난 뒤 수면 구간·기상 시각이 생성되고, `sleep_score_completed` 진단 기록에 `tier`(phoneEstimate/healthKitSleep/appleWatchSleep/insufficient)와 `evidence_kinds`가 남는지 확인합니다.
6. 온보딩에서 「앱 사용시간」 줄의 「허용하기」가 `.individual` 승인 창을 띄우고, 승인/거부 어느 쪽이든 다음 단계로 넘어가는지 확인합니다.

## 4. 근거

- Family Controls 구성: https://developer.apple.com/documentation/xcode/configuring-family-controls
- Family Controls App and Website Usage(유럽연합 한정): https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.family-controls.app-and-website-usage
- `AuthorizationStatus.approvedWithDataAccess`: https://developer.apple.com/documentation/familycontrols/authorizationstatus/approvedwithdataaccess
- Family Controls 배포 엔타이틀먼트 요청: https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement
- 개인정보처리방침: `PRIVACY.md`
