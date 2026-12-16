# v1.9.5 릴리즈 준비

상태: v1.9.5 공개 순서. 공개 증거는 GitHub Release asset과 signed tag verification이다.
작성일: 2026-12-16
대상 버전: `1.9.5`
기준 브랜치: `v1.9.5`
개발 검증 버전: `MACDOG_APP_VERSION=1.9.5`

제품 계약은 [V195AntigravityUsage.md](V195AntigravityUsage.md)이다.
직전 공개본은 [v1.9.4](https://github.com/dhseo90/MacDog/releases/tag/v1.9.4)이다.

## 이번 릴리즈에 들어가는 것

- Google Antigravity(`agy usage --json`) 사용량 조회를 네 번째 visible provider(`Antigravity`, 기본 꺼짐)로 추가한다.
- 독립 CLI writer `macdog-antigravity-usage`와 LaunchAgent(`com.dhseo.macdog.antigravity-usage-cache`, 5분 주기) 및 분리된 cache/history/lock을 추가한다.
- 주간(`weekly`)을 기본으로 표시하고, 5시간(`5h`) 창은 응답에 있을 때만 메인·보조 카드에 표출하며 없으면 합성하지 않는다.
- 추가 모델 그룹(`Claude and GPT models`)은 Antigravity가 메인일 때 상단 Antigravity 카드 내부 컴팩트 `내부 풀`로 표시하고, 미사용 버킷은 `미사용`으로 표기한다.
- 1번 탭 스크롤바를 숨기고 Antigravity 주간 그래프가 남는 하단 여백을 자동 확장하도록 정리하며, `script/install.sh --with-agy` opt-in 옵션을 추가한다.

기존 Codex/Grok/Claude CLI JSON, cache schema, app-server 계약은 바꾸지 않는다.
`Stable Release` workflow는 실행하지 않습니다. Developer ID와 notarization은
이번 완료 조건이 아니다.

## 릴리즈 전 확인

release branch의 clean worktree에서 실행한다.

```sh
git diff --check
npx --yes markdownlint-cli2@0.22.1
./script/verify_v194_release_readiness.sh --self-test
MACDOG_APP_VERSION=1.9.5 ./script/check.sh --no-run
```

## 공개 순서

1. `v1.9.5`에서 `main`으로 PR을 만든다. `main`에 직접 push하지 않는다.
2. 필수 CI `static-gates`와 `guardrails`를 확인한다.
3. 작성자 본인 review가 불가해 `REVIEW_REQUIRED`만 남으면, 그 PR에 대한 릴리즈
   승인 아래에서만 admin bypass merge를 한다. branch protection은 완화하지 않는다.
4. merge 후 `origin/main` SHA를 release head로 둔다.
5. 그 head에 signed annotated tag `v1.9.5`만 만들고 push한다. tag는 이 마지막
   커밋만 가리킨다. 중간 커밋에 tag를 만들거나 기존 tag를 옮기지 않는다.
   GitHub `Verified`가 아니면 draft와 publish를 하지 않는다.
6. `Release Candidate`와 `Draft Release`는 그 head에서 실행한다.
   draft는 이미 있는 tag만 쓰고 `UNSIGNED-DRAFT`를 확인값으로 쓴다.
   workflow가 tag를 만들면 안 된다.
7. publish 뒤 Latest가 `v1.9.5`인지, asset이 `MacDog-1.9.5.dmg`와
   `MacDog-1.9.5.dmg.sha256`인지 확인한다.
   checksum의 기준은 GitHub Release asset `MacDog-1.9.5.dmg.sha256`이다.
8. published DMG를 다시 받아 checksum과 `hdiutil verify`를 확인한다.

## 설치

설치 검수는 Finder에서 published DMG를 열고 `MacDog.app`을 `Applications`로
drag-and-drop한 경우만 해당한다. 실행 파일만 교체하거나 `dist/MacDog.app`을
복사한 것은 설치가 아니다. 로컬 DMG 드래그는 공개 DMG 설치가 아니다.

그 뒤에 아래를 통과해야 release smoke를 끝으로 본다.

```sh
./script/cleanup_release_smoke_state.sh --apply
./script/verify_release_final_state.sh --version 1.9.5
```

Finder drag-and-drop을 보지 못했으면 설치 smoke는 `미수행`이다.
그 상태에서는 release branch를 삭제하지 않는다.
하지 않은 설치와 GUI는 완료로 적지 않는다.

## 이미 확인한 로컬 범위

2026-12-16 `v1.9.5` (`086ccc6`) 기준 전체 `swift test`(662 executed, 4 skipped, 0 failures)와
서명 없는 Xcode Debug build, `verify_app_privacy_boundaries.sh`, 라이브
`macdog-antigravity-usage status --write-cache --timeout 30`, 로컬 `MacDog-1.9.5.dmg`
SHA-256/`hdiutil verify`와 사용자 Finder 드래그 GUI 확인을 마쳤다.
이 항목은 공개 DMG 재설치와 final-state를 대신하지 않는다.

## 브랜치 정리

publish와 final smoke가 끝난 뒤에만 `v1.9.5`를 지운다. 둘 다 성공해야 한다.

```sh
git merge-base --is-ancestor v1.9.5 main
git merge-base --is-ancestor origin/v1.9.5 origin/main
```

하나라도 실패하면 삭제하지 않는다.
