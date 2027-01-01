# MacDog

메뉴바에서 Codex, Grok, Claude, Antigravity 사용량과 Mac 상태를 보는 macOS 앱입니다. 캐릭터는 `Codex Pup`
한 세트입니다.

`1.9.1`은 설정에서 `Codex`와 `Grok`을 하나 또는 둘 다 켜고 메인을 지정합니다.
합산·비교·자동 fallback은 하지 않습니다.

`1.9.0` 제품의 설정 visible mode는 `Codex`와 `Grok`만 보여 주고 Claude source는 숨깁니다.
published `v1.9.0`은 provider를 하나만 고릅니다. `1.9.4`는 Claude 체크를 다시 넣습니다.
`1.9.5`는 Google Antigravity(`agy`) 체크를 네 번째 provider로 추가합니다.
기본값은 꺼짐이고, 기존 Codex/Grok/Claude 선택은 유지합니다.
`1.9.6`은 2번 탭(`활성 자원`)의 내장 SSD S.M.A.R.T. 요약과 Thunderbolt/USB4 외장 S.M.A.R.T.
저장소 1칸(안전한 추출 포함, 외장 감지 시에만 2번 탭 스크롤 허용)을 추가합니다.

## 설치

현재 GitHub Release는 [v1.9.7](https://github.com/dhseo90/MacDog/releases/tag/v1.9.7)입니다.
Apple Silicon Mac과 macOS 14 이상이 필요합니다. 앱은 임시 서명했으며 Apple 공증은 받지 않았습니다.
Apple Developer Program이 필요한 Developer ID 서명과 공증은 현재 구현 계획에서 제외합니다.

1. 실행 중인 MacDog를 종료하고 [MacDog-1.9.7.dmg](https://github.com/dhseo90/MacDog/releases/download/v1.9.7/MacDog-1.9.7.dmg)를 받습니다.
   파일을 검증하려면 [SHA-256 체크섬](https://github.com/dhseo90/MacDog/releases/download/v1.9.7/MacDog-1.9.7.dmg.sha256)도 같은 폴더에 받고
   그 폴더에서 `shasum -a 256 -c MacDog-1.9.7.dmg.sha256`을 실행합니다.
2. Finder에서 DMG를 열고 `MacDog.app`을 `Applications`로 드래그합니다.
3. 응용 프로그램 폴더에서 MacDog를 실행합니다.

첫 실행 시 `~/bin/codex-usage` 링크와 활성 서비스별 자동 갱신 작업을 설정합니다.
로그인 시 실행은 기존 설정을 따릅니다. [Claude](#claude-code-연결)를 메인으로 선택해도
켜 둔 Codex, Claude, Gemini(Antigravity)는 각각 60초 간격으로 사용량을 조회합니다.
실제 갱신 시각은 macOS 일정과 응답 시간에 따라 달라집니다.

## 화면

데모 데이터로 만든 예시 화면입니다. 실제 값은 환경마다 다릅니다.

<table>
  <tr>
    <th>Codex 사용량</th>
    <th>Grok 사용량</th>
  </tr>
  <tr>
    <td><img src="Docs/Images/README/PopoverTabs/macdog-popover-codex.png" alt="MacDog Codex usage tab" width="360"></td>
    <td><img src="Docs/Images/README/PopoverTabs/macdog-popover-grok.png" alt="MacDog Grok usage tab" width="360"></td>
  </tr>
  <tr>
    <th>활성 자원</th>
    <th>잠들지 않기</th>
  </tr>
  <tr>
    <td><img src="Docs/Images/README/PopoverTabs/macdog-popover-mac.png" alt="MacDog active resources tab" width="360"></td>
    <td><img src="Docs/Images/README/PopoverTabs/macdog-popover-sleep.png" alt="MacDog sleep prevention tab" width="360"></td>
  </tr>
  <tr>
    <th>배터리</th>
    <th>설정</th>
  </tr>
  <tr>
    <td><img src="Docs/Images/README/PopoverTabs/macdog-popover-battery.png" alt="MacDog battery tab" width="360"></td>
    <td><img src="Docs/Images/README/PopoverTabs/macdog-popover-settings.png" alt="MacDog settings tab with provider checkboxes" width="360"></td>
  </tr>
  <tr>
    <th>데스크톱 펫</th>
    <th></th>
  </tr>
  <tr>
    <td align="center"><img src="Docs/Images/README/macdog-desktop-pet-front.png" alt="MacDog desktop pet front sprite" width="160"></td>
    <td></td>
  </tr>
</table>

## 무엇을 보나

| 화면 | 내용 |
| --- | --- |
| 메뉴바 | 메인 provider 사용량으로 러너 속도. `현재 잔여 사용량`이 켜져 있으면 주간 잔여 숫자, `% 표기`로 `%` |
| 사용량 | 활성 provider 게이지 카드. 메인의 주간 그래프, Codex 초기화권·잔여 크레딧 또는 Grok pace |
| 활성 자원 | CPU, 메모리, 저장(내장·외장 S.M.A.R.T.), 네트워크 |
| 잠들지 않기 | 끔 / 시간 / 상태 기준 |
| 배터리 | Apple silicon native Charge Limit 80–100% |
| 설정 | Codex/Grok/Claude/Antigravity 체크, 메인, 상세 그래프, 현재 잔여 사용량, `% 표기`, 날짜 기준, 알림, 로그인, 펫 |

Codex 5시간이 있으면 주간 아래에 붙이고, 없으면 숨깁니다. weekly-only는 정상 partial success입니다.
잔여 크레딧은 잔액이 있을 때만 초기화권 아래에 표시합니다.
Grok는 SuperGrok / Grok Build 주간 pool만 보고 5시간은 만들지 않습니다.
Antigravity는 `agy usage --json` 주간 잔여를 기본으로 보며, 5시간 창이 있을 때만 표출하고
추가 모델 그룹은 Antigravity 카드 내부 `내부 풀`로 구분합니다.

## Claude Code 연결

Claude Code에 로그인한 뒤 MacDog 설정에서 Claude를 켜세요.
앱이 등록한 작업이 시작할 때와 이후 1분마다 Claude Code의
[내장 명령 `/usage`](https://code.claude.com/docs/en/commands)를 실행합니다.
터미널을 열어 두거나 질문을 보낼 필요가 없습니다. Claude를 끄면 해당 작업도 해제됩니다.
Claude Code 2.1.358에서 확인했으며, CLI가 제공하는 현재 세션과 전체 모델 주간 한도를 표시합니다.

Claude Code의 [상태 줄](https://code.claude.com/docs/en/statusline) 연결은 선택 사항입니다.
연결하면 응답 직후의 사용량도 전달할 수 있습니다.
`/Applications`에 설치했다면 터미널에서 아래 명령으로 새 세션을 시작하세요.

```sh
claude --settings '{"statusLine":{"type":"command","command":"/Applications/MacDog.app/Contents/MacOS/macdog-claude-statusline"}}'
```

[--settings](https://code.claude.com/docs/en/cli-reference)는 해당 세션에만 적용됩니다.
상태 줄에는 Claude Code가 응답 후 제공한 5시간·주간 사용량이 전달됩니다.
브리지 실행 파일만 터미널에서 실행하면 사용량이 전달되지 않습니다.

**설정 → Claude Code 연결 → 연결 명령 복사**로 같은 명령을 복사할 수 있습니다.
모든 세션에서 사용하려면 **설정 JSON 복사**로 받은 `statusLine` 항목만
`~/.claude/settings.json`에 병합하세요. 기존 상태 줄이 있다면 먼저 설정을 보관하세요.
MacDog는 이 파일을 읽거나 변경하지 않습니다.

## CLI

```sh
codex-usage status
codex-usage status --json
codex-usage status --write-cache
codex-usage doctor
macdog-grok-usage status
macdog-grok-usage status --write-cache
macdog-antigravity-usage status
macdog-antigravity-usage status --write-cache
```

Codex 원천은 app-server `account/rateLimits/read`입니다. 주간 history는
`usage-weekly-history.json`, 완료 창 축약은 `usage-reset-window-history.json`입니다.
`CODEX_CLI_PATH`로 지정한 프로세스가 초기화 전에 종료되면
`ChatGPT.app`과 `Codex.app` 안에서 다른 실행 경로를 찾습니다.

## 개발

```sh
MACDOG_APP_VERSION=1.9.7 ./script/check.sh --no-run
MACDOG_APP_VERSION=1.9.7 ./script/build_and_run.sh
```

명령 전체는 [Docs/Scripts.md](Docs/Scripts.md), 로컬 설치는
[Docs/Onboarding/DevelopmentEnvironment.md](Docs/Onboarding/DevelopmentEnvironment.md)입니다.

## 현재 릴리즈

`v1.9.7`에서는 Claude의 독립 갱신을 추가하고 메뉴바 애니메이션의 CPU 사용량을 줄였습니다.
활성 자원 탭은 최근 측정 구간의 전체 CPU 사용률을 0~100%로 표시합니다.
네트워크 누적량은 64비트로 읽으며, 메모리 상세에는 활성 페이지를 표시합니다.
[공개 및 설치 검증 기록](Docs/V197ReleaseReadiness.md)에서
[배포 커밋](https://github.com/dhseo90/MacDog/commit/0f34794ed0b5ed754c45b0b22021feb0c72ad658)과 체크섬을 확인할 수 있습니다.

이전 공개본은
[v1.9.6](https://github.com/dhseo90/MacDog/releases/tag/v1.9.6)
(`00835210b92fa4682c304b65db8cea0569a5da68`),
[v1.9.5](https://github.com/dhseo90/MacDog/releases/tag/v1.9.5)
(`b565cd1f401ba7bc8bacb420a33547a533e04833`),
[v1.9.4](https://github.com/dhseo90/MacDog/releases/tag/v1.9.4)
(`8e6d8fa6a40a89b4b9b15861634b337b441d3ab4`),
[v1.9.3](https://github.com/dhseo90/MacDog/releases/tag/v1.9.3)
(`7207bc96f52505c0f4151cfc077e2fd979671fed`, [MacDog-1.9.3.dmg](https://github.com/dhseo90/MacDog/releases/download/v1.9.3/MacDog-1.9.3.dmg)),
[v1.9.2](https://github.com/dhseo90/MacDog/releases/tag/v1.9.2)
(`3756b1abc4306add7ab77aa106b3952e6043f1ab`),
[v1.9.1](https://github.com/dhseo90/MacDog/releases/tag/v1.9.1)
(`750dda20d4f7c62253f8c33201db316d5754e935`),
[v1.9.0](https://github.com/dhseo90/MacDog/releases/tag/v1.9.0)
(`b7072003830798bb1603768c4efb0b41409100f6`),
[v1.8.0](https://github.com/dhseo90/MacDog/releases/tag/v1.8.0)
(`14d716a88ea10a77344a4f9aa3651c23b1160f8c`)입니다.

직전 공개본(`v1.9.6`) 기록은 [Docs/V196ReleaseReadiness.md](Docs/V196ReleaseReadiness.md)입니다.
v1.9.5 기록은 [Docs/V195ReleaseReadiness.md](Docs/V195ReleaseReadiness.md),
계약은 [Docs/V195AntigravityUsage.md](Docs/V195AntigravityUsage.md)입니다.
v1.9.4 기록은 [Docs/V194ReleaseReadiness.md](Docs/V194ReleaseReadiness.md),
계약은 [Docs/V194ClaudeLookupAndGrokWeekly.md](Docs/V194ClaudeLookupAndGrokWeekly.md)입니다.
v1.9.3 기록은 [Docs/V193ReleaseReadiness.md](Docs/V193ReleaseReadiness.md)와
[Docs/V193CodexRemainingCredits.md](Docs/V193CodexRemainingCredits.md)입니다.
v1.9.2 기록은 [Docs/V192ReleaseReadiness.md](Docs/V192ReleaseReadiness.md)와
[Docs/V192MenuBarGlancePolish.md](Docs/V192MenuBarGlancePolish.md)에 있습니다.

## 알림 경계

v1.3.0 알림은 Apple Developer 계정 필요 없이 가능한 UserNotifications 로컬 알림입니다.
기본은 꺼짐이며 설정 탭에서 켜고 macOS 알림 권한을 승인한 뒤에만 발송합니다.
테스트 알림 버튼은 넣지 않습니다. JSON/cache/app-server 계약은 변경하지 않습니다.
Apple Developer 계정이 필요한 기능명은 나열하지 않습니다.

## 문서

| 읽을 것 | 내용 |
| --- | --- |
| [Docs/Onboarding/README.md](Docs/Onboarding/README.md) | 인수인계 시작 |
| [ROADMAP.md](ROADMAP.md) | 계획과 잔여 이슈 |
| [AGENTS.md](AGENTS.md) | 실행 정책, 비밀정보, cache 계약 |
| [Docs/Scripts.md](Docs/Scripts.md) | 스크립트 |
| [Docs/ReleasePackaging.md](Docs/ReleasePackaging.md) | DMG와 릴리즈 흐름 |
| [CONTRIBUTING.md](CONTRIBUTING.md) | PR |

### 버전별 기록

[V197](Docs/V197ClaudeConnectionAndRefresh.md) ·
[V197ReleaseReadiness](Docs/V197ReleaseReadiness.md) ·
[V196ReleaseReadiness](Docs/V196ReleaseReadiness.md) ·
[V195](Docs/V195AntigravityUsage.md) ·
[V195ReleaseReadiness](Docs/V195ReleaseReadiness.md) ·
[V194](Docs/V194ClaudeLookupAndGrokWeekly.md) ·
[V194ReleaseReadiness](Docs/V194ReleaseReadiness.md) ·
[V193](Docs/V193CodexRemainingCredits.md) ·
[V193ReleaseReadiness](Docs/V193ReleaseReadiness.md) ·
[V192](Docs/V192MenuBarGlancePolish.md) ·
[V192ReleaseReadiness](Docs/V192ReleaseReadiness.md) ·
[V191](Docs/V191MultiProviderUsage.md) ·
[V191ReleaseReadiness](Docs/V191ReleaseReadiness.md) ·
[V190](Docs/V190GrokUsageAndClaudeHide.md) ·
[V190ReleaseReadiness](Docs/V190ReleaseReadiness.md) ·
[V180](Docs/V180ClaudeUsageParityPreview.md) ·
[V180ReleaseReadiness](Docs/V180ReleaseReadiness.md) ·
[V170](Docs/V170CodexPro100Transition.md) ·
[V170ReleaseReadiness](Docs/V170ReleaseReadiness.md) ·
[V161](Docs/V161HistoryControlPolish.md) ·
[V161ReleaseReadiness](Docs/V161ReleaseReadiness.md) ·
[V160](Docs/V160CodexRecoveryPlanner.md) ·
[V160ReleaseReadiness](Docs/V160ReleaseReadiness.md) ·
[V150](Docs/V150UsageReliability.md) ·
[V150ReleaseReadiness](Docs/V150ReleaseReadiness.md) ·
[V140](Docs/V140UsageIntelligence.md) ·
[V140ReleaseReadiness](Docs/V140ReleaseReadiness.md) ·
[V130](Docs/V130NotificationAndTabUIPolish.md) ·
[V130ReleaseReadiness](Docs/V130ReleaseReadiness.md)

## 라이선스

Apache License 2.0. [LICENSE](LICENSE).
