#!/usr/bin/env bash
set -euo pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "${script_directory}/.." && pwd)"

failed=0

# 1) 앱 소스는 엔진 패키지를 직접 부르지 않는다. TaptionPlanEngine 하나만 통과시킨다.
forbidden_engine='^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]+(TaptionRouteEngine|TaptionActivityEngine|TaptionClassifierEngine)([.[:space:]]|$)'
if rg -n --glob '*.swift' "$forbidden_engine" "${repository_root}/TaptionPlan"; then
    printf '%s\n' 'TaptionPlan app sources must import TaptionPlanEngine, not a concrete engine package.' >&2
    failed=1
fi

# 2) UI·UX 계층은 엔진을 아예 모른다. 엔진은 Core/ 어댑터 뒤에만 있다.
#    뷰가 엔진 타입을 직접 쓰면 화면 하나를 고치려고 엔진을 다시 빌드해야 한다.
forbidden_in_ui='^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]+TaptionPlanEngine([.[:space:]]|$)'
if rg -n --glob '*.swift' "$forbidden_in_ui" \
    "${repository_root}/TaptionPlan/UI" "${repository_root}/TaptionPlan/UX"; then
    printf '%s\n' 'UI/UX sources must not import TaptionPlanEngine; go through a Core adapter.' >&2
    failed=1
fi

# 3) AI 패키지(ADR-005)는 엔진·앱 전용 프레임워크를 모른다. 화면 타깃(TaptionAssistantUI)만 SwiftUI를 쓴다.
assistant_root="${repository_root}/Packages/TaptionAssistant/Sources"
if [ -d "$assistant_root" ]; then
    forbidden_in_assistant='^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]+(TaptionPlanEngine|TaptionRouteEngine|TaptionActivityEngine|TaptionClassifierEngine|UIKit|MapKit|Photos|AppIntents|Vision)([.[:space:]]|$)'
    if rg -n --glob '*.swift' --glob '!**/TaptionAssistantUI/**' "$forbidden_in_assistant" "$assistant_root"; then
        printf '%s\n' 'TaptionAssistant sources must not import engines or app-only frameworks.' >&2
        failed=1
    fi
fi

# 4) 가계부 값 타입 패키지(ADR-005)도 같다. 화면 타깃이 없어 SwiftUI도 쓰지 않는다.
ledger_root="${repository_root}/Packages/TaptionLedgerCore/Sources"
if [ -d "$ledger_root" ]; then
    forbidden_in_ledger='^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]+(TaptionPlanEngine|TaptionRouteEngine|TaptionActivityEngine|TaptionClassifierEngine|SwiftUI|UIKit|MapKit|Photos|AppIntents|Vision)([.[:space:]]|$)'
    if rg -n --glob '*.swift' "$forbidden_in_ledger" "$ledger_root"; then
        printf '%s\n' 'TaptionLedgerCore sources must not import engines or app-only frameworks.' >&2
        failed=1
    fi
fi

# 5) 앱에서 떼어 낸 로직 패키지(PKG1128A01·04·05·07·08)는 화면·앱 전용 프레임워크를 모른다.
#    지하철·하루 엔진·진단 로그는 시험과 위젯이 앱 없이 쓰므로, 화면이 들어오면 경계가 무너진다.
for logic_package in TaptionTransit TaptionDayEngine TaptionDiagnostics TaptionLedgerRules TaptionMapCache TaptionMapHomeKit; do
    logic_root="${repository_root}/Packages/${logic_package}/Sources"
    [ -d "$logic_root" ] || continue
    forbidden_in_logic='^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]+(SwiftUI|UIKit|MapKit|Photos|PhotosUI|AppIntents|Vision|WidgetKit|ActivityKit|SwiftData|CoreLocation|CoreMotion|HealthKit|EventKit|MapLibre)([.[:space:]]|$)'
    if rg -n --glob '*.swift' "$forbidden_in_logic" "$logic_root"; then
        printf '%s\n' "${logic_package} sources must not import UI or device frameworks." >&2
        failed=1
    fi
done

# 6) 위젯 공유 패키지(PKG1212A06)는 앱과 위젯 확장이 함께 링크한다. 화면(SwiftUI·ActivityKit)은 쓰지만
#    엔진·지도·AI처럼 위젯 확장에 들어가면 안 되는 것은 모른다. 위젯 확장 크기·메모리 한도를 지킨다.
widget_root="${repository_root}/Packages/TaptionWidgetKit/Sources"
if [ -d "$widget_root" ]; then
    forbidden_in_widget='^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]+(TaptionPlanEngine|TaptionDayEngine|TaptionActivityEngine|TaptionRouteEngine|TaptionClassifierEngine|TaptionAssistant[A-Za-z]*|TaptionTransit|TaptionMapCache|TaptionMapHomeKit|MapKit|MapLibre|KakaoMapsSDK[A-Za-z_]*|GoogleMaps|FluidAudio)([.[:space:]]|$)'
    if rg -n --glob '*.swift' "$forbidden_in_widget" "$widget_root"; then
        printf '%s\n' 'TaptionWidgetKit sources must not import engine, map or AI modules.' >&2
        failed=1
    fi
fi

if [ "$failed" -ne 0 ]; then
    exit 1
fi

printf '%s\n' 'TaptionPlan engine import boundary passed.'
