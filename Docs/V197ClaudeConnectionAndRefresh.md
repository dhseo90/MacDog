# v1.9.7 Claude Code 연결과 복수 provider 갱신

2027-01-01에 `main` 및 `origin/main`의 `3cad6d6`에서 분기한 `v1.9.7` 작업본을
검증했습니다. 분기 당시 공개 릴리즈와 설치본은 `v1.9.6`이었습니다.

## 첫 번째 변경의 원인과 조치

`v1.9.6`에서 Codex, Claude, Antigravity를 켜고 Claude를 메인으로 선택하자
Codex와 Antigravity의 자동 갱신 작업이 제거됐습니다. 숨김 Claude 모드에서 쓰던
예외가 일반 Claude 선택에도 적용돼 수동 갱신까지 막혔습니다.

- Claude가 활성 목록에 있으면 Codex, Grok, Antigravity의 체크 상태로 각각 갱신합니다.
  메인만 바꾸면 알림 대상을 바꾸고 실행 중인 갱신은 유지합니다. Claude만 켜면
  다른 writer를 제거합니다. 설치 상태 검사도 Codex 활성 비트를 따릅니다.
- Codex 캐시가 비어 있어도 다른 provider의 캐시가 각 카드에 전달되도록
  `UsageCacheReader`에서 표시 상태를 한 번만 만듭니다.
- 기존 연결 버튼은 표준 입력을 기다리는 브리지 경로만 복사했습니다. 이제
  [Claude Code 실행 명령](../README.md#claude-code-연결)과 수동 병합용 JSON을
  사용량 탭과 설정에서 제공합니다. 터미널에서 브리지만 실행하면 안내 후 종료합니다.
  최초 이벤트 수신 전에는 `연결 대기`, 이벤트에 사용량이 아직 없으면 `사용량 대기`로 표시합니다.
- Claude 설정, 인증 자료, 대화 원문에 접근하지 않습니다. Claude 전용 주기 조회,
  캐시 형식 변경, 다른 provider의 잔여율 대입은 없습니다.

## 첫 번째 변경 검증

macOS 27.2.1 arm64, Xcode 27.2 (27B52), Swift 6.4.2에서 실행했습니다.
기본 개발자 경로가 Command Line Tools여서 단독 `xcodebuild -version` 조회가 실패했습니다.
아래 경로를 명시해 버전 조회와 Debug 빌드를 확인했습니다.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export MACDOG_APP_VERSION=1.9.7
swift test --filter 'UserComponentInstallerTests|UsageProviderWorkDiffTests|CodexUsageCacheRefreshPolicyTests|UsageProviderSelectionTests'
swift test --filter AntigravityUsageRuntimeTests
swift test --filter ClaudeStatusLineConnectionTests
swift test --filter 'ClaudeStatusLineConnectionTests|ClaudeUsageCacheTests|ClaudeStatusLineSnapshotTests|ClaudeUsagePrivacyTests|PopoverScreenshotRendererTests|CombinedUsageGaugesTests|UsageMonitorStateTests'
swift test -j 4
/usr/bin/xcodebuild build -project MacDog.xcodeproj -scheme MacDog -configuration Debug CODE_SIGNING_ALLOWED=NO
./script/verify_app_privacy_boundaries.sh
./script/verify_autostart_contract.sh
./script/verify_v191_multi_provider_contract.sh --self-test --skip-tests
./script/verify_install_state.sh --self-test
./script/verify_release_final_state.sh --self-test
```

| 항목 | 최초 실패 및 재검증 |
| --- | --- |
| 활성 목록과 메인 전환 | 첫 묶음 exit 1. 등록 누락·갱신 차단·취소 관련 assertion 22건 실패. 수정 후 64개 통과, exit 0 |
| 캐시 독립성 | Antigravity 테스트 exit 1. Codex 캐시 누락 시 정상인 Gemini 잔여 40%를 숨겼습니다. 수정 후 관련 회귀 190개 통과. 복구 검증을 보강하면서 저장 시 제외되는 데모 초기화권 ID까지 비교해 한 번 더 실패했습니다. 저장 결과·주간 창·이력과 만료 표시를 확인하도록 테스트를 고친 뒤 4개 통과, exit 0 |
| Claude 연결 | 연결 테스트 exit 1. 브리지 단독 실행, 터미널 입력 대기, 사용량 없는 이벤트 오판을 재현했습니다. 수정 후 3개 통과. 모의 Claude CLI에 전달된 설정으로 실제 브리지에 합성 입력을 보내 캐시·이력·필드 제거를 확인했습니다. 렌더링 포함 묶음 152개 통과, 3개 건너뜀, exit 0 |
| 설치 검사 | 두 self-test에서 Claude 메인과 Codex 활성 상태를 각각 거절해 exit 1. 마스크를 적용한 뒤 둘 다 exit 0. 변경된 셸 파일 3개의 `bash -n` 통과 |
| 정적 검사 | 복수 provider 검사에서 문자열 뒤 Swift 변수명 `preview`를 제품 문구로 감지해 exit 1. 연결 안내와 상태 표시 분기를 분리해 재검증했습니다. 복수 provider·개인정보 경계·자동 시작 검사 모두 exit 0 |
| 최종 전체 테스트 | `swift test -j 4` exit 0. 678개 중 674개 통과, 4개 선택 실행 항목 건너뜀, 실패 0개. 건너뛴 항목은 스크린샷 3개와 외부 이력 복구 진단 1개입니다 |
| Xcode | 서명 없는 macOS Debug 빌드 exit 0. CoreDevice 플러그인 로드와 iOS CoreSimulator 버전 경고가 있었습니다 |

`PopoverScreenshotRendererTests.testClaudeMainWithCodexAndAntigravityRendersConnectionAndReadyStates`로
만든 임시 이미지에서 연결 전 버튼과 수신 후 세 카드의 배치를 확인했습니다. 임시 홈과 이미지 등은
검증 후 정리했습니다. 이 문서와 저장소 테스트가 재현 기록입니다.

첫 커밋 `b01de1b` 검증 후 승인된 설치본에서 Codex와 Gemini 주기 갱신을 확인했습니다.
Claude는 17시 05분 31초에 처음 상태 줄 이벤트를 받았지만 사용량 값은 없었습니다.
이 버전은 Claude Code를 연결한 개별 세션에서 사용량을 전달해야 갱신됐습니다.

## Claude 독립 갱신 초기 계획 (`496a600`)

- 초기 구현에서는 메인 선택과 관계없이 Claude를 켜면 5분 주기 작업을 등록했습니다.
  Claude만 켜거나 끌 때 다른 서비스의 진행 중인 작업은 유지하고 숨김 모드에서는 등록하지 않습니다.
- 기존 번들 브리지가 Claude Code 내장 `/usage`를 비대화형으로 실행합니다.
  모델 호출이 없는 결과의 현재 세션과 전체 모델 주간 한도만 채택합니다.
  대화, 활동 통계, 인증 자료, CLI 원문을 저장하지 않습니다.
- 기존 상태 줄도 같은 잠금과 캐시·이력을 사용합니다. 조회 실패 시 직전 관측 시각을
  유지하고 오류를 표시합니다. 설치 제거 시 자동 갱신 작업도 해제합니다.
- 격리된 CLI와 설치 fixture로 먼저 재현하고 전체 Swift 테스트, Debug 빌드, 스크립트 검사,
  설치본에서 실제 주기 갱신을 검증합니다.

## 독립 갱신 구현 및 검증 (`496a600`)

2027-01-01, 위 개발 환경에서 `b01de1b` 후속 작업본과 Claude Code 2.1.358을 사용했습니다.
`com.dhseo.macdog.claude-usage-cache`가 번들 안의
`macdog-claude-statusline status --write-cache`를 시작 시 및 300초 간격으로 실행했습니다.
사용자가 설치한 Claude Code에서 [내장 명령 /usage](https://code.claude.com/docs/en/commands)를
실행하며 구독 한도가 포함된 비대화형 결과가 필요합니다. CLI의 문구나 출력 형식이 바뀌면
조회 실패 또는 한도 미제공으로 표시될 수 있습니다.

처음에 네트워크 통신을 제한한 탐색 실행은 exit 0이었지만 활동 통계만 있었습니다.
아래 옵션으로 모델 호출과 비용이 모두 0인 결과에서 두 한도와 초기화 시각을 확인했습니다.
상태 줄 입력과의 경합은 동일 캐시 잠금 안에서 관측 시각으로 조정합니다.

```sh
claude --safe-mode --print --no-session-persistence --restricted --strict-mcp-config --tools '' --output-format json /usage
swift test -j 4 --filter 'ClaudeStatusLineConnectionTests|UsageProviderWorkDiffTests|UserComponentInstallerTests'
swift test -j 4 --filter 'ClaudeUsageReportTests|ClaudeStatusLineConnectionTests'
swift test -j 4 --filter 'Claude|CombinedUsageGaugesTests|UserComponentInstallerTests|UsageProviderWorkDiffTests|UsageMonitorStateTests|PopoverScreenshotRendererTests|AntigravityUsageRuntimeTests'
./script/verify_install_dry_run.sh
xcrun swift build -c release -j 4 --product MacDog
xcrun swift build -c release -j 4 --product macdog-claude-statusline
```

| 항목 | 최초 결과와 재검증 |
| --- | --- |
| 독립 조회와 등록 | 첫 테스트 exit 1. 사용량 미저장, 활성 변경 누락, Claude 작업 미등록으로 assertion 11건 실패. 수정 후 41개 통과 |
| 경합과 오류 표시 | 두 번째 묶음 exit 1. 빈 이벤트가 조회를 선점하고 사용자에게 상태 줄 오류로 오표시해 assertion 6건 실패. 수정 후 관련 회귀 통과 |
| 설치·제거 | dry-run exit 1. Claude 작업 해제 누락을 보완한 뒤 exit 0. 두 스크립트의 `bash -n` 통과 |
| 이전 버전 계약 | 복수 provider 검사 exit 1. 설치·제거 분기를 통합하며 사라진 기존 제거 동작의 명시적 분기를 공통 처리에 적용해 재검증. 위 개인정보 경계·자동 시작·복수 provider·설치 상태·최종 상태 검사 모두 exit 0 |
| 전체 테스트와 빌드 | 위 전체 테스트와 Xcode 명령을 재실행해 exit 0. 687개 중 683개 통과, 앞과 같은 선택 항목 4개 건너뜀. CoreDevice와 CoreSimulator 경고는 동일. 두 Release 제품 빌드 exit 0 |
| 실제 CLI | Debug 및 Release의 독립 조회 명령을 격리 캐시에서 실행해 exit 0. 5시간과 주간 초기화 시각, 이력 2개, 출력 0바이트 확인. 임시 디렉터리는 정리했습니다 |

공개 릴리즈와 Finder 설치 검수는 이 변경 범위에 포함하지 않습니다.
설치본 교체 및 주기 갱신 결과는 로컬 백업과 함께 별도로 기록합니다.

## 1분 자동 갱신

2027-01-01, `496a600` 후속 변경으로 Claude와 Antigravity의 LaunchAgent가
Codex와 같은 60초 간격을 사용합니다. 기존 300초 작업은 설치본 재실행 시 교체됩니다.
Antigravity의 캐시 누락 시 앱 재시도 간격도 120초에서 60초로 조정했습니다.
요청 제한 시간, 캐시 만료 기준, 5시간·주간 한도와 이력 형식은 그대로입니다.
실제 관측 시각은 macOS 실행 일정과 각 조회 소요 시간에 따라 달라집니다.

- `swift test -j 4 --filter 'UserComponentInstallerTests|CodexUsageCacheRefreshPolicyTests'`는
  첫 실행 exit 1이었습니다. 두 작업의 기존 300초 설정 및 재등록과 60초 재시도 검사에서
  assertion 5건이 실패했습니다. 변경 후 34개 통과, exit 0입니다.
- 위 환경에서 `swift test -j 4`는 689개 중 685개 통과, 동일한 선택 항목 4개 건너뜀,
  실패 0개입니다. Xcode Debug 빌드와 MacDog, Claude 브리지, Antigravity CLI의
  `xcrun swift build -c release -j 4 --product <제품명>`은 exit 0입니다.
  기존 CoreDevice와 iOS CoreSimulator 경고가 있었습니다.
- 개인정보 경계, 자동 시작, 복수 provider 및 설치·최종 상태 self-test가 통과했습니다.
  실제 등록과 갱신 결과는 설치본 교체 후 로컬 백업 폴더에 기록합니다.

## 공개 전 잔여 이슈 처리 계획

기준은 `v1.9.7`의 `b3fa3eb`입니다. 다음 순서로 각 수정과 회귀를 확인합니다.

1. 배포 본문에서 활성 서비스별 독립 갱신, Claude 연결 방식과 첫 실행 안내를 검증합니다.
2. 직전 버전 배포 파일의 무결성을 확인하고 현재 배포 경로에서 분리합니다.
3. 설치 및 최종 상태 검사에서 활성 Claude와 Gemini의 실제 등록과 주기를 확인합니다.
4. Claude Code 출력 변화와 오류를 구분하고 마지막 성공 캐시와 이력을 보호합니다.

공개, 태그 생성, Finder 설치는 별도 릴리즈 단계입니다.

## 공개 전 변경과 검증

2027-01-01, 위 macOS·Xcode 환경에서 `MACDOG_APP_VERSION=1.9.7`로 확인했습니다.
아래 검사는 각 항목에 적은 최초 실패 외에는 exit 0입니다.

| 순서 | 최초 확인 | 수정과 재검증 |
| --- | --- | --- |
| 1. 릴리즈 안내 | `./script/verify_release_packaging.sh` exit 1. 생성된 본문이 Claude 선택 시 Codex 작업을 제거한다고 안내했습니다. | `./script/package_release.sh --version 1.9.7 --print-notes`가 실제 패키징과 같은 함수로 본문을 출력합니다. 활성 서비스별 60초 조회, 선택 사항인 상태 줄, 첫 실행 안내를 검사했습니다. |
| 2. 로컬 배포 폴더 | `./script/verify_dist_hygiene.sh` exit 1. 1.9.6 파일 세 개가 남아 있었습니다. | DMG·체크섬·노트를 로컬 `dist/previous-1.9.6/`에 보관했습니다. 세 파일의 이동 전후 SHA-256과 `shasum -a 256 -c MacDog-1.9.6.dmg.sha256`를 확인했습니다. 배포 폴더와 공개 저장소 검사가 통과했습니다. |
| 3. 설치 상태 | `verify_install_state.sh --self-test`와 `verify_release_final_state.sh --self-test` 모두 exit 1. Claude 메인에서 Claude와 Gemini 작업이 누락된 fixture를 허용했습니다. | 활성 마스크와 네 서비스의 plist·실제 등록을 대조합니다. 누락, 300초 잔존, 잘못된 인자·경로와 비활성 작업 잔존을 검출하고 정상 일회성 작업의 대기 상태를 허용합니다. 양쪽 self-test와 기존 설치본의 두 상태 검사를 통과했습니다. |
| 4. Claude 응답 | `swift test -j 4 --filter 'ClaudeUsageReportTests\|ClaudeStatusLineConnectionTests'` exit 1. 형식 차이로 정상 값을 놓치거나 일부 손상된 응답을 성공으로 저장했습니다. | 현재 세션과 전체 모델 주간 한도에 한해 대소문자·공백, 사용률과 명시적 잔여율, 12·24시간 표기를 구분합니다. 중복·손상·과거 한도는 마지막 성공과 이력을 보존하며 정상 응답에서 복구합니다. 합성 입력과 격리된 브리지 테스트 13개가 통과했습니다. |

추가 검증에서 `./script/check.sh --no-run`은 처음에 WidgetKit 검사에서 exit 1이었습니다.
기존 검사는 메뉴바 소스의 직접 URL 호출만 찾았습니다. 실제 `UsageCacheReader`가 쓰는
기본 저장소와 코어의 앱 전용 URL 기본값, 읽기 호출을 함께 검사하도록 고쳤습니다.
위젯의 공유 캐시와 메뉴바의 앱 전용 캐시 경계는 유지합니다.

- `swift test -j 4`와 `swift test --skip-build -j 4`에서 692개 중 688개가 통과했고
  선택 실행 항목 4개를 건너뛰었습니다. 위 Xcode Debug 명령은 빌드에 성공했고
  이전과 같은 CoreDevice와 iOS CoreSimulator 경고가 있었습니다.
- `xcrun swift build -c release -j 4 --product macdog-claude-statusline`으로 만든
  브리지의 `status --write-cache --test-cache-directory`를 임시 폴더에서 실행했습니다.
  Claude Code 2.1.358로 한도 이력 2개와 오류 없음, 출력 0바이트를 확인했습니다.
  합성 입력으로 검사한 다른 표기는 별도 CLI 버전에서 실측한 결과가 아닙니다.
- 수정 후 격리된 복사본에서 `./script/check.sh --no-run` 전체가 통과했습니다.
  같은 복사본의 `./script/package_release.sh --version 1.9.7 --skip-build --no-dmg`으로
  생성한 본문과 `--print-notes` 출력은 바이트 단위로 일치했습니다. 임시 산출물을 정리했습니다.
  실제 DMG 생성, 공개, Finder 설치와 위젯 UI 검수는 수행하지 않았습니다.
- `git diff --check`와 `npx --yes markdownlint-cli2@0.22.1`에서 오류가 없었습니다.
  실제 앱 교체·자동 갱신 결과는 사용자 홈의
  `Library/Application Support/MacDog Backups.noindex/1.9.7-b3fa3eb-Uaa8tvAH/`에
  이전 설치본과 함께 별도로 기록합니다.
