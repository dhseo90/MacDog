# v1.9.6 릴리즈 준비

상태: v1.9.6 공개 완료 (`Latest`). 공개 증거는 GitHub Release asset과 signed tag verification이다.
작성일: 2026-12-31
대상 버전: `1.9.6`
기준 브랜치: `v1.9.6`
개발 검증 버전: `MACDOG_APP_VERSION=1.9.6`

직전 공개본은 [v1.9.5](https://github.com/dhseo90/MacDog/releases/tag/v1.9.5)이다.

## 이번 릴리즈에 들어가는 것

- 2번 탭(`활성 자원`)의 내장 SSD `저장 용량` 칸에서 `"홈 볼륨 기준"` 문구를 제거하고,
  macOS `IOKit` 네이티브 내장 SSD S.M.A.R.T. 한 줄 요약(`S.M.A.R.T. 정상/주의 · 온도 · 수명%`)을 표시한다.
- Thunderbolt / USB4 PCIe NVMe 또는 Thunderbolt-to-SATA 등 macOS 네이티브 S.M.A.R.T. 인터페이스가
  열리는 외장 저장소가 연결된 경우에 한해 내장 `저장 용량` 바로 아래에 외장 저장소 1칸을 추가한다.
  - 표시 항목: 볼륨명(`+N`), 용량 사용률/사용량/전체, S.M.A.R.T. 한 줄 요약(상태·온도·수명% 또는 불량섹터),
    미니 진행바, 헤더 우측 `NSWorkspace` 기반 안전한 추출(`eject.fill`) 버튼.
  - 일반 USB Mass Storage 브릿지나 내부 디스크는 외장 대상에서 제외하며, 결측 센서 값은 0으로 합성하지 않고 생략한다.
  - 2대 이상 연결 시 S.M.A.R.T. 주의 장치를 우선 표시하고 `+N` 배지로 개수를 표기한다.
- 2번 탭 스크롤은 외장 S.M.A.R.T. 저장소가 감지될 때만 허용한다. 내장 SSD만 있을 때는 기존과 동일하게
  비스크롤 고정(`313pt`) 레이아웃을 유지한다.

기존 Codex/Grok/Claude/Antigravity CLI JSON, cache schema, app-server 계약은 바꾸지 않는다.
`Stable Release` workflow는 실행하지 않는다. Developer ID와 notarization은 이번 완료 조건이 아니다.

## 릴리즈 전 확인

release branch의 clean worktree에서 실행한다.

```sh
git diff --check
npx --yes markdownlint-cli2@0.22.1
MACDOG_APP_VERSION=1.9.6 ./script/check.sh --no-run
```

## 공개 순서

1. `v1.9.6`에서 `main`으로 PR을 만든다. `main`에 직접 push하지 않는다.
2. 필수 CI `static-gates`와 `guardrails`를 확인한다.
3. 작성자 본인 review가 불가해 `REVIEW_REQUIRED`만 남으면, 그 PR에 대한 릴리즈
   승인 아래에서만 admin bypass merge를 한다. branch protection은 완화하지 않는다.
4. merge 후 `origin/main` SHA를 release head로 둔다.
5. 그 head에 signed annotated tag `v1.9.6`만 만들고 push한다. tag는 이 마지막
   커밋만 가리킨다. 중간 커밋에 tag를 만들거나 기존 tag를 옮기지 않는다.
   GitHub `Verified`가 아니면 draft와 publish를 하지 않는다.
6. `Release Candidate`와 `Draft Release`는 그 head에서 실행한다.
   draft는 이미 있는 tag만 쓰고 `UNSIGNED-DRAFT`를 확인값으로 쓴다.
   workflow가 tag를 만들면 안 된다.
7. publish 뒤 Latest가 `v1.9.6`인지, asset이 `MacDog-1.9.6.dmg`와
   `MacDog-1.9.6.dmg.sha256`인지 확인한다.
   checksum의 기준은 GitHub Release asset `MacDog-1.9.6.dmg.sha256`이다.
8. published DMG를 다시 받아 checksum과 `hdiutil verify`를 확인한다.

## 설치

설치 검수는 Finder에서 published DMG를 열고 `MacDog.app`을 `Applications`로
drag-and-drop한 경우만 해당한다. 실행 파일만 교체하거나 `dist/MacDog.app`을
복사한 것은 설치가 아니다. 로컬 DMG 드래그는 공개 DMG 설치가 아니다.

그 뒤에 아래를 통과해야 release smoke를 끝으로 본다.

```sh
./script/cleanup_release_smoke_state.sh --apply
./script/verify_release_final_state.sh --version 1.9.6
```

Finder drag-and-drop을 보지 못했으면 설치 smoke는 `미수행`이다.
그 상태에서는 release branch를 삭제하지 않는다.
하지 않은 설치와 GUI는 완료로 적지 않는다.

## 이미 확인한 로컬 범위

2026-12-31 `v1.9.6` (`7779f2f`) 기준 아래 검증을 완료했다.

- `ExternalSmartStorageTests` focused test (6/6 PASS)
- 전체 `swift test` (실패 0건, 기존 opt-in skip 1건)
- 서명 없는 Xcode Debug build (`BUILD SUCCEEDED`)
- 로컬 `MacDog-1.9.6.dmg` 패키징, `shasum -a 256 -c` OK, `hdiutil verify` VALID
- 사용자 환경에서 로컬 DMG Finder 설치 후 실제 Thunderbolt/USB4 외장 NVMe SSD(`Samsung SSD 970 EVO Plus 2TB`)
  및 내장 Apple Silicon NVMe SSD(`APPLE SSD AP0512Z`) `NVMe SMART Capable` 확인 및 피드백 반영

이 항목은 공개 DMG 재설치와 `verify_release_final_state.sh --version 1.9.6`을 대신하지 않는다.

## 공개 및 종료 검증 기록

2026-12-31 ~ 2027-01-01 `v1.9.6` 공개 및 종료 검증 결과:

- PR: [#51](https://github.com/dhseo90/MacDog/pull/51) (`CI/static-gates` ✓, `Public Repo Guardrails/guardrails` ✓, admin bypass merge)
- Release Head (`origin/main`): `00835210b92fa4682c304b65db8cea0569a5da68`
- Signed Annotated Tag: `v1.9.6` (`d52d77ecc0b0f1e8f74fa8474ada15e107f76348`, GitHub API `verified=true`, `reason=valid`)
- Workflows: `Release Candidate` (`52992914676`, rerun PASS), `Draft Release` (`52992919613`, PASS, Draft ID `505547336`)
- Published Release: [v1.9.6](https://github.com/dhseo90/MacDog/releases/tag/v1.9.6) (`isDraft=false`, `isPrerelease=false`, `Latest = v1.9.6`)
- Published DMG (`MacDog-1.9.6.dmg`, 5,808,707 bytes) SHA-256:
  `b90ccc7c8a0cf7df8e5cfd5b92f9c9df0dced9b45f3b5645a8e4efb63644118e` (`shasum -a 256 -c` OK, `hdiutil verify` VALID)
- 설치 및 정리: 공개 DMG를 Finder로 열어 사용자 drag-and-drop 설치 후
  `./script/cleanup_release_smoke_state.sh --apply` 및 `./script/verify_release_final_state.sh --version 1.9.6`
  (`Release final state ok`) 완료
- 브랜치 정리: `v1.9.6` 로컬/원격 브랜치 및 `v1.9.2` 로컬 브랜치 삭제 완료(`main`만 유지)

## 브랜치 정리

publish와 final smoke가 끝난 뒤에만 `v1.9.6`를 지운다. 둘 다 성공해야 한다.

```sh
git merge-base --is-ancestor v1.9.6 main
git merge-base --is-ancestor origin/v1.9.6 origin/main
```

하나라도 실패하면 삭제하지 않는다.
