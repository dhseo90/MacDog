# v1.9.5 Antigravity 사용량 추가

상태: 구현 및 로컬 검증 완료 (릴리즈 절차 대기)
작성일: 2026-12-06 (최종 갱신: 2026-12-16)
대상 버전: `1.9.5`
기준 브랜치: `v1.9.5`
기준 head: `main` `8e6d8fa`
개발 검증 버전: `MACDOG_APP_VERSION=1.9.5`

버전 정책: minor 구간은 `0~9`까지만 사용한다. 직전 공개 릴리즈는 `v1.9.4`다.

## 목표

1. Antigravity(`agy`) 계정 사용량 조회를 MacDog의 네 번째 visible provider(`Antigravity`)로 추가한다.
2. 기존 멀티 provider 계약(`UsageProviderSelection`, 독립 CLI cache writer, `no-fallback`,
   auth/비밀정보 미저장, 공통 `WeeklyRemainingHistoryBlock`)을 그대로 유지한다.
3. 주간(`weekly`) 잔여율을 기본 행으로 두고, 5시간 단기 창은 `agy` 응답에 실제로 존재할 때만
   메인·보조 카드에 표출하며 없으면 합성하지 않고 숨긴다.

## 사전 조사 및 실측 결과 (2026-12-06)

로컬 환경 설정과 `agy` CLI 실응답으로 확인한 사실은 아래와 같다.

- 설치 CLI: `agy` `1.5.25` (`/Users/dhseo/.local/bin/agy`, 공식 설치본).
- 인증 세션 경계: Antigravity 2.0 단독 데스크톱 앱과 `agy` CLI는 로그인 세션을 자동 공유하지
  않는다. `agy` 미로그인 시 `agy usage --json`은 입력 대기로 멈추지 않고 즉시 `exit 1`과
  `Error: Please sign in to view account usage. Launch the CLI without arguments to sign in.`를
  반환한다.
- 로그인 후 실응답(`agy usage --json`, Plus 계정 기준):
  - `status`: `"SUCCESS"`, `num_turns`: `0`, `usage` 토큰 전부 `0` (조회 시 모델 토큰 미소모)
  - 1회 실행 소요 시간: 약 15~20초
  - `command.data.groups[]`:
    - `name`: `"Gemini Models"` (`description`: `"Models within this group: Gemini 4 Hydrogen"`)
    - `buckets[]`:
      - `id`: `"gemini-weekly"`
      - `window`: `"weekly"`
      - `remaining_fraction`: `0.41670161485671997` (남음 약 41.7% / 사용 약 58.3%)
      - `reset_time`: `"2026-12-13T11:01:33Z"` (ISO-8601 UTC)
- 현재 Plus 계정은 5시간 버킷 없이 주간(`weekly-only`) 버킷만 내려온다.
- Pro 업그레이드 후 실응답(2026-12-16):
  - `groups[0]`: `"Gemini Models"` — `buckets[]`에 `id: "gemini-weekly"` (`window: "weekly"`)와
    `id: "gemini-5h"` (`window: "5h"`, `remaining_fraction`, `reset_time`) 2개 버킷 포함.
  - `groups[1]`: `"Claude and GPT models"` — `id: "3p-weekly"` (`window: "weekly"`),
    `id: "3p-5h"` (`window: "5h"`). 미사용 버킷(`remaining_fraction: 1`)은
    `reset_time: "1970-01-01T00:00:00Z"`(Unix epoch `0`)로 내려오므로 파서에서 `resetsAt = nil`로 정규화한다.

## 데이터 원천과 배포 경계

- **외부 `agy` 바이너리 미번들링:** `agy` 자체는 MacDog 앱 번들/DMG에 포함하지 않는다.
  `CodexCLIResolver`와 같은 방식으로 사용자 Mac의 설치본을 탐색한다.
  - 탐색 우선순위: `AGY_CLI_PATH` 환경변수(실행 가능 파일일 때) → `~/.local/bin/agy` →
    `/opt/homebrew/bin/agy` → `/usr/local/bin/agy` → `PATH`
- **독립 CLI cache writer (`macdog-antigravity-usage`):** `AntigravityUsageCLI` 타깃을 추가해
  `MacDog.app/Contents/MacOS/macdog-antigravity-usage`로 번들링한다 (`macdog-grok-usage`와
  동일하게 `~/bin` symlink는 만들지 않는다).
  - 지원 명령: `status --write-cache [--timeout SECONDS] [--cache-directory PATH]`
  - 테스트 격리를 위해 `--agy-path` 또는 `AGY_CLI_PATH` fixture override 경로를 분리한다.
- **메뉴바 앱 경계:** 메뉴바 앱(`MacDog`)은 `agy` CLI를 직접 실행하지 않으며,
  `~/.gemini/*` 인증/세션/대화 파일을 읽거나 쓰지 않는다. 오직 app-owned cache만 읽는다.

## Cache, History 및 정규화 규칙

저장 경로는 `Application Support/MacDog/` 아래 전용 파일로 분리한다 (`Codex`/`Grok`/`Claude`와
공유하지 않음). 디렉터리 권한 `0700`, 파일 권한 `0600`, `antigravity-usage.lock` 기반 파일 락과
atomic write를 유지한다.

- `antigravity-usage.json`: 최신 사용량 스냅샷
- `antigravity-usage-history.json`: 주간 시계열 샘플 (공통 `WeeklyRemainingHistoryBlock`용)
- `antigravity-usage.lock`: writer 동시 실행 방지 락

### 필드 변환 계약

- 기존 MacDog 캐시 계약과 통일하기 위해 모든 시각(`fetchedAt`, `lastUsageObservedAt`,
  `resetsAt`)은 **Unix epoch `Int`**로 저장한다 (`agy` 응답의 ISO-8601 `reset_time`을 파싱해 변환).
- 잔여율/사용률:
  - `remainingPercent = clamp((remaining_fraction * 100).rounded(), 0...100)` (정수 반올림으로
    고정 `30pt` 퍼센트 컬럼에 맞춤)
  - `usedPercent = 100 - remainingPercent`
- 대표 그룹 선택:
  - 복수 그룹이 응답될 경우 `"Gemini Models"`를 우선 선택하고, 해당 이름이 없으면 유효한 주간
    버킷을 가진 첫 번째 그룹을 대표 그룹으로 사용한다.
  - 그룹 간 사용률 합산·평균은 금지한다. `"Claude and GPT models"` 등 추가 모델 그룹은
    `additionalGroups`로 보존해 Antigravity가 메인일 때 상단 `Antigravity` 카드 내부의
    컴팩트 `내부 풀` 영역으로만 표시한다(단독 Codex/Claude provider 게이지로 분리하지 않음).
    미사용 버킷(`usedPercent == 0 && resetsAt == nil`)은 `미사용`으로 표시한다.
- **주간 vs 5시간 창 규칙:**
  - 성공 캐시에는 `weekly` 창(`window == "weekly"` 또는 주간 버킷 식별자)이 필수다.
  - `5시간` 창은 응답 버킷 중 단기(5시간) 창으로 식별되는 유효 버킷이 있을 때만 optional
    `fiveHour`로 저장한다.
  - 5시간 창이 응답에 없으면 `nil`로 유지하며 `0%`나 추정치로 합성하지 않는다.
- **오류/미설치/미로그인/stale 처리:**
  - `agy` 미설치(`cli-not-found`), 미로그인(`auth-required`), 실행 시간 초과(`timeout`),
    JSON/버킷 누락(`invalid-payload` / `weekly-window-missing`)은 마지막 성공 `weekly`를
    보존한 채 `issue` 코드와 시각을 기록한다 (`GrokUsageCacheSnapshot` 패턴 참고).
  - 게이지와 상세 패널은 `issue` 중에도 마지막 성공 주간 잔여를 유지하되 상태 문구로 구분하고,
    러너·메뉴바 `%`·알림은 `fresh` 스냅샷만 사용한다.
  - `agy` 미설치(`cli-not-found`)이고 마지막 성공 캐시도 없으면 `AntigravityUsagePanel`에서
    **`설치 명령 복사` / `터미널에서 설치`** 버튼(`curl -fsSL https://antigravity.google/cli/install.sh | bash`)을,
    미로그인(`auth-required`)이면 **`로그인 명령 복사` / `터미널에서 로그인`** 버튼(`agy`)을 제공한다.
  - `script/install.sh`에는 기존 `--with-helper`/`--with-widget`과 같은 opt-in 방식으로
    **`--with-agy`** 옵션을 추가해 설치 시점에 공식 `agy` CLI 설치를 선택할 수 있게 한다(`--dry-run` 포함, 기본 설치 계약은 유지).

### 실행 주기와 ToS/부하 안전성

- `agy usage --json`은 1회 호출에 15~20초가 걸리며, 소비자 요금제에서 잦은 자동 호출은
  비정상 트래픽 오탐 위험이 있다.
- 따라서 `AntigravityUsageCacheRefreshPolicy`와 LaunchAgent(`com.dhseo.macdog.antigravity-usage-cache`)는
  Codex/Grok의 `60초` 주기를 그대로 복제하지 않고 보수적으로 분리한다.
  - 초안 기본값 후보: `processTimeout = 40`초, `requestTimeout = 30`초,
    LaunchAgent `StartInterval = 300`초(5분), `staleAfterSeconds = 600`초(10분),
    앱 강제/재시도 최소 간격 `minimumRetryInterval = 120`초.
- **기본 활성화 상태:** 설정 체크는 **기본 꺼짐**으로 둔다(v1.9.4 Claude와 동일). 기존 사용자의
  Codex/Grok/Claude 선택은 변경하지 않는다.

## 앱 내부 연동 범위

`UsageProviderMode`에 `.antigravity`를 추가하고 아래 계층을 연결한다.

1. **선택 모델 및 설정 (`UsageProviderSelection`, `RunnerPreferences`, `SettingsPanel`)**
   - `UsageProviderMask`: `.antigravity = 1 << 3`, `.visible = [.codex, .grok, .claude, .antigravity]`.
   - 기존 `v1.9.4` 저장값 migration 시 Antigravity 비트가 없으면 기본 꺼짐을 유지하고 기존
     `Codex`/`Grok`/`Claude` 선택과 `main`을 보존한다.
   - `SettingsPanel`: visible provider가 4개(`Codex`, `Grok`, `Claude`, `Antigravity`)가 되므로
     팝오버 폭(`outerSize.width`) 안에서 잘리지 않도록 체크박스를 2행(예: 2x2 grid 또는 wrapping
     배치)으로 정리한다.
2. **게이지 조회 (`CombinedUsageGauges`)**
   - `AntigravityUsageGaugeQuery: UsageGaugeQuerying` 추가, `UsageGaugeQueryCatalog.visibleQueries` 등록.
   - 메인 provider일 때: `주간` + (응답에 존재할 때만) `5시간` 행 + 추가 모델 그룹(`내부 풀`) 컴팩트 표시.
   - 보조 provider일 때: `주간` + (응답에 존재할 때만) `5시간` 행 표출(추가 모델 그룹·상세 그래프 숨김).
   - 실패/stale/미연결 시 타 provider로 fallback 금지.
3. **상세 패널 및 그래프 (`UsagePopoverView`, `AntigravityUsagePanel`)**
   - `antigravity-usage-history.json`을 공용 `CodexUsageWeeklyHistory` 형식으로 저장해
     별도 어댑터 없이 공통 `WeeklyRemainingHistoryBlock`에 직접 바인딩한다.
   - `CodexUsagePanel`과 동일한 `minimumColumnHeight` 기반 높이 자동 확장으로 남는 세로 여백을
     주간 그래프에 배분하고, 1번 탭 `ScrollView`는 `.scrollIndicators(.hidden)`을 사용한다.
   - pace 요약 및 미설치/미로그인 안내 뷰 제공.
4. **런타임·메뉴바·알림·설치 동기화**
   - `UsageMonitorState`: `antigravityUsage`, `phase`, `toolTip`, `nextResetGlance(now:)`.
   - `MenuBarWeeklyRemainingLabel`: Antigravity 메인 시 주간 잔여 `%` 표출 (`fresh` 기준).
   - `UsageNotificationRoute` + `AntigravityUsageNotificationPolicy`: 80%/95%/100%/리셋 30분 전 로컬 알림.
   - `UsageProviderWorkDiff`: `cancelAntigravityRefresh` 추가, 토글 시 다른 provider task 미간섭.
   - `MenuBarController` & `UsageCacheRefresh`: `loadAntigravityUsage()`, `requestAntigravityUsageCacheRefresh()`.
   - `UserComponentInstaller`: `selection.includes(.antigravity)`에 따라
     `com.dhseo.macdog.antigravity-usage-cache.plist` 독립 install/remove.
   - `RunnerPreferences.defaultSleepPreventionAppMatchText(for:)`: `.antigravity` 분기 추가.
5. **빌드·패키징·프라이버시 검증 스크립트**
   - `Package.swift`, `MacDog.xcodeproj`, `script/build_and_run.sh`, `script/package_release.sh`,
     `script/verify_app_bundle.sh`, `script/verify_app_privacy_boundaries.sh`,
     `script/verify_install_state.sh`, `script/verify_release_final_state.sh`,
     `script/verify_release_packaging.sh`에 `macdog-antigravity-usage` 및 privacy 경계 반영.

## 구현 순서

앞 단계가 실패하면 뒤 단계를 시작하지 않는다. 각 단계는 실패 테스트(TDD RED) → 최소 구현(GREEN) →
focused test 확인 순으로 닫는다.

| Step | 제목 | 우선순위 | 할 일 | 완료 조건 |
| ---: | --- | --- | --- | --- |
| 1 | 설계 초안 고정 | P0 | `v1.9.5` 브랜치에 이 설계 문서를 작성하고 `git diff --check` 및 markdownlint를 통과한다. | 목표, 실측 스키마, optional 5시간 계약, 보수적 주기, 제외 경계가 고정된다. |
| 2 | Core 파서·sanitizer·캐시/히스토리 | P0 | `CodexUsageCore`에 `AntigravityUsageParser`, `AntigravityCLIResolver`, `AntigravityUsageCacheStore`, `AntigravityUsageHistoryStore`를 TDD로 구현한다. | weekly-only와 weekly+5시간 fixture, ISO-8601→epoch, atomic write, `0700`/`0600`, 비밀 미저장 테스트가 통과한다. |
| 3 | `macdog-antigravity-usage` CLI writer | P0 | `AntigravityUsageCLI` 타깃과 `status --write-cache` 실행 경로를 구현한다. | mock `agy` 실행기로 성공/미설치/미로그인/타임아웃/오류 유지가 검증된다. |
| 4 | Selection, Migration, Diff, Installer | P0 | `UsageProviderMode`/`Mask`/`Selection`, `UsageProviderWorkDiff`, `UserComponentInstaller`, `RunnerPreferences`를 확장한다. | 기본 꺼짐, 기존 선택 보존, 4-provider 정규화/멱등성, 독립 LaunchAgent install/remove 테스트가 통과한다. |
| 5 | 게이지, 패널, 주간 그래프, 런타임·알림 | P1 | `AntigravityUsageGaugeQuery`, `AntigravityUsagePanel`, `AntigravityWeeklyRemainingHistoryAdapter`, `UsageMonitorState`, `MenuBarWeeklyRemainingLabel`, `UsageNotificationRoute`, `MenuBarController`, `SettingsPanel`을 연결한다. | 메인/보조 게이지, optional 5시간 표시/숨김, 주간 그래프, no-fallback, screenshot renderer 테스트가 통과한다. |
| 6 | 패키징·스크립트·문서 정렬 | P1 | `Package.swift`, `MacDog.xcodeproj`, 번들/설치/프라이버시 검증 스크립트와 `ROADMAP.md`/`README.md`를 정렬한다. | 전체 `swift test`, Xcode Debug build, `verify_app_privacy_boundaries.sh`, 계약 verifier가 통과한다. |
| 7 | 실환경 검증 및 Pro 5시간 확인 | P2 | 사용자 승인 하에 live `macdog-antigravity-usage` 캐시 write, GUI 확인, Pro 업그레이드 후 5시간 버킷 실측 매핑 검증을 수행한다. | 미실행 항목은 추정 완료 처리하지 않고 `미수행`으로 분리 기록한다. |

## 최소 자동 검증 기준

- `git diff --check`
- `npx --yes markdownlint-cli2@0.22.1` (문서 변경 시)
- `swift test` (신규 `AntigravityUsage*Tests`, `UsageProviderSelectionTests`,
  `CombinedUsageGaugesTests`, `UserComponentInstallerTests`, `UsageProviderWorkDiffTests`,
  `PopoverScreenshotRendererTests` 포함)
- 서명 없는 Xcode Debug 빌드:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/xcodebuild build \
  -project MacDog.xcodeproj -scheme MacDog -configuration Debug CODE_SIGNING_ALLOWED=NO
```

- `./script/verify_app_privacy_boundaries.sh` 및 `MACDOG_APP_VERSION=1.9.5 ./script/check.sh --no-run`

## 로컬 검증 기록 (2026-12-16, `086ccc6` 기준)

- `swift test`: 662 executed, 4 skipped, 0 failures (`MacDogTests` 383, `MacDogPrivilegedHelperSupportTests` 29, `CodexUsageCoreTests` 250)
- 서명 없는 Xcode Debug 빌드: `BUILD SUCCEEDED`
- `./script/verify_app_privacy_boundaries.sh`, `git diff --check`: 통과
- 라이브 캐시 write (`macdog-antigravity-usage status --write-cache --timeout 30`): 성공
- 로컬 DMG (`MacDog-1.9.5.dmg`): SHA-256 `OK`, `hdiutil verify` `VALID`, 사용자 Finder 드래그 GUI 확인 완료 (공개 DMG 설치 smoke는 릴리즈 공개 후 별도 수행)

## 제외 경계

- Gemini CLI 로컬 로그(`~/.gemini/tmp/*/chats/session-*.json`) 파싱 및 `budgetTokens` 추정
- 존재하지 않는 5시간 창의 0% 또는 임의 추정치 합성
- 앱(`MacDog`)에서 `agy` 직접 실행 또는 `~/.gemini/*` auth/session 파일 접근
- `agy` 바이너리 자체의 MacDog 번들/DMG 포함 재배포
- provider 간 사용률 합산, 평균, 비교 그래프, 자동 fallback
- Apple Developer Program, Developer ID, notarization, App Group provisioning
