# v1.9.7 Claude Code 연결과 복수 provider 갱신

2027-01-01에 `main` 및 `origin/main`의 `3cad6d6`에서 분기한 `v1.9.7` 작업본을
검증했습니다. 공개 릴리즈와 설치본은 `v1.9.6`입니다.

## 원인과 변경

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

## 검증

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

실제 계정 사용량 조회, 설치본 GUI 조작, LaunchAgent 변경과 설치는 별도 승인 범위여서
수행하지 않았습니다. 실제 Claude 구독 이벤트 수신과 설치본의 주기 갱신은 미확인입니다.
