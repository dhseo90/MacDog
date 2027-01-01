# MacDog v1.9.7 릴리즈 완료 기록

2027-01-01 20시 43분 08초(KST)에 [v1.9.7](https://github.com/dhseo90/MacDog/releases/tag/v1.9.7)을
공개했습니다. GitHub에서 최신 정식 릴리즈로 표시되는 것을 확인하고 공개 DMG로 기존 앱을
교체했습니다. 설치 검증 후 로컬과 원격의 릴리즈 브랜치도 정리했습니다.

## 배포 기준

| 항목 | 확인 결과 |
| --- | --- |
| 배포 커밋 | [`0f34794ed0b5ed754c45b0b22021feb0c72ad658`](https://github.com/dhseo90/MacDog/commit/0f34794ed0b5ed754c45b0b22021feb0c72ad658) |
| 서명 태그 | [`v1.9.7`](https://github.com/dhseo90/MacDog/releases/tag/v1.9.7) 객체 `f144449ceafa50b2b28cef004ea9999582d7f4c0`, 로컬 서명 검증 성공, GitHub `verified=true`, `reason=valid` |
| GitHub Release | ID `506415882`, `draft=false`, `prerelease=false`, 공개 시점 `Latest` |
| 앱 | 1.9.7 빌드 1, Apple Silicon, macOS 14 이상, 임시 서명(ad hoc), Apple 공증 미적용 |
| 공개 파일 | [MacDog-1.9.7.dmg](https://github.com/dhseo90/MacDog/releases/download/v1.9.7/MacDog-1.9.7.dmg) 5,923,871바이트 및 [SHA-256 체크섬](https://github.com/dhseo90/MacDog/releases/download/v1.9.7/MacDog-1.9.7.dmg.sha256) |
| DMG SHA-256 | `6d8f3b381737b3520affa4c6066541b76940596eb8cae95d774e88dd52a56c69` |

## 변경과 병합

- [PR #53](https://github.com/dhseo90/MacDog/pull/53)에서 Claude Code의 독립 조회와
  활성 서비스별 60초 갱신을 반영했습니다. 병합 커밋은 `d080660`입니다.
- 공개 전 점검에서 CPU 사용률이 100%를 넘고 메뉴바 부하가 높은 문제가 확인돼 배포를 보류했습니다.
  [PR #54](https://github.com/dhseo90/MacDog/pull/54)에 최근 구간의 CPU 사용률, 64비트 네트워크
  집계, 활성 메모리 표기, 메뉴바 렌더링 개선을 포함했습니다.
  [구현 및 회귀 검증 기록](V197ClaudeConnectionAndRefresh.md)에 수정 전후의 결과가 있습니다.
- 두 PR 모두 `static-gates`와 `guardrails`가 통과했고 충돌이나 미해결 리뷰가 없었습니다.
  작성자가 유일한 코드 소유자여서 승인 요건만 남았습니다. PR별 승인을 받고
  `gh pr merge <번호> --admin --merge --match-head-commit <검증한 SHA>`로 병합했습니다.
  브랜치 보호 설정은 유지했습니다.
- [첫 후보 빌드](https://github.com/dhseo90/MacDog/actions/runs/53124420333)와
  [#54의 첫 CI 실행](https://github.com/dhseo90/MacDog/actions/runs/53129710886/attempts/1)은
  macOS 실행 환경을 배정받지 못해 검증 시작 전에 종료됐습니다.
  [#54의 재실행](https://github.com/dhseo90/MacDog/actions/runs/53129710886/attempts/2)은 통과했습니다.

## 태그와 공개 파일 검증

기존 서명 태그는 #53 병합 커밋을 가리켰고 해당 버전의 초안과 공개 파일은 없었습니다.
승인 후 #54 병합 커밋에 다시 서명했습니다. 기존 객체가 `5d5912c5a68e5e3a4a3b99f98c0d12fad76ea87d`와
일치할 때만 `--force-with-lease`로 `refs/tags/v1.9.7`을 교체했습니다.

최종 커밋의 [CI](https://github.com/dhseo90/MacDog/actions/runs/53132794327),
[공개 저장소 검사](https://github.com/dhseo90/MacDog/actions/runs/53132794265),
[Release Candidate](https://github.com/dhseo90/MacDog/actions/runs/53132846053)가 통과했습니다.
후보 파일의 해시와 내부 앱 서명을 확인한 뒤 `gh release create --draft --verify-tag`로
같은 DMG와 체크섬을 첨부했습니다. 초안의 대상 커밋과 첨부 파일 두 개의 크기·해시를 확인하고
`gh release edit v1.9.7 --draft=false --latest --verify-tag`로 공개했습니다.
별도 재빌드를 하는 Draft Release와 Stable Release 워크플로는 실행하지 않았습니다.

공개 주소에서 두 파일을 새로 내려받아 배포 후보와 바이트 단위로 대조했습니다.
`shasum -a 256 -c MacDog-1.9.7.dmg.sha256`은 `OK`,
`hdiutil verify MacDog-1.9.7.dmg`는 `VALID`였습니다.

## Finder 설치와 실제 동작

macOS 27.2.1의 Finder에서 다운로드한 DMG를 열었습니다. 읽기 전용 볼륨에서 앱 버전과
실행 파일 5개가 후보와 일치하고 `Applications` 링크가 `/Applications`를 가리키는지 확인했습니다.
처음 드래그한 뒤 ‘대치’를 선택하자 이름 충돌 오류가 났고 기존 실행 파일의 해시가 유지됐습니다.
기존 앱과 백업이 일치함을 확인하고 원본을 보존한 뒤, 같은 설치 창에서 앱을
`Applications`로 다시 드래그해 설치했습니다.

- 설치본의 전체 `Contents`, 실행 파일 5개의 SHA-256, 버전·빌드와 실행 파일 수정 시각이
  공개 DMG와 일치했습니다. `codesign --verify --deep --strict /Applications/MacDog.app`이
  통과했고 실행 중인 파일은 `/Applications/MacDog.app/Contents/MacOS/MacDog`였습니다.
- 메뉴바 러너의 프레임 변화, 주간 잔여율과 팝오버 위치를 확인했습니다.
  사용량·활성 자원·잠들지 않기·배터리·설정 탭을 직접 전환했습니다. 배터리 온도는
  기기에서 제공되지 않아 ‘확인 불가’로 표시됐습니다.
- Claude를 메인으로 둔 상태에서 Codex·Claude·Gemini의 LaunchAgent가 각각 60초로 등록됐고
  모두 3회 이상 실행됐습니다. 세 작업 모두 마지막 종료 코드는 0이었으며 각 캐시가 갱신됐습니다.
  실제 연속 갱신 간격은 Claude 61~62초, Gemini 65초, Codex 76초였습니다.
- `./script/verify_usage_fetch_cache_contract.sh --cli /Applications/MacDog.app/Contents/MacOS/codex-usage`는
  `weekly-only`로 성공했습니다. 격리된 주간 이력에 표본 1개가 추가됐고 리셋 창 이력은 0개로
  대기 중이었습니다. 화면에서 제공되지 않은 Codex 5시간 창은 숨겨졌습니다.
- `./script/sample_existing_runtime_resources.sh --pid <PID> --samples 10`으로 팝오버를 닫고
  1초마다 10회 측정했습니다. MacDog 프로세스 CPU는 평균 1.43%, 최대 3.40%였고
  평균 RSS는 151.2 MiB였습니다. 논리 코어 하나를 100%로 잡은 단기 측정입니다.

## 종료 확인

첫 실행 후 설치 볼륨과 다운로드 폴더의 설치 파일은 이미 사라져 정리 동작 자체는 관찰하지
못했습니다. 공개 파일 두 개를 다시 받아 무결성을 확인하고 백업과 함께 보존했습니다.
아래 명령은 모두 exit 0이었고, 로그인 항목과 `~/bin/codex-usage` 링크가 정상입니다.
Finder의 ‘응용 프로그램’ 범위에서 검색한 결과는 `/Applications/MacDog.app` 한 건이었습니다.

```sh
./script/cleanup_release_smoke_state.sh --apply
./script/verify_release_final_state.sh --version 1.9.7
./script/verify_install_state.sh --expect-installed
```

로컬 `main`을 `origin/main`까지 fast-forward한 뒤 작업 트리가 깨끗하고 아래 두 명령이
모두 exit 0임을 확인했습니다. 로컬·원격 `v1.9.7` 브랜치(`6b89179`)를 삭제하고
두 브랜치의 부재와 서명 태그의 보존을 확인했습니다.

```sh
git merge-base --is-ancestor refs/heads/v1.9.7 refs/heads/main
git merge-base --is-ancestor refs/remotes/origin/v1.9.7 refs/remotes/origin/main
```
