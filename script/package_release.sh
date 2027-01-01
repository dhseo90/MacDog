#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="MacDog"
VERSION="${MACDOG_RELEASE_VERSION:-}"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
RELEASE_ROOT="$ROOT_DIR/dist/release"
STAGE_DIR=""
DMG_PATH=""
CHECKSUM_PATH=""
NOTES_PATH=""
BACKGROUND_PATH=""
DRY_RUN=0
SKIP_BUILD=0
PRINT_NOTES=0
CREATE_DMG=1
WITH_WIDGET=0

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
XCRUN="/usr/bin/xcrun"
DMG_WINDOW_WIDTH=760
DMG_WINDOW_HEIGHT=430
DMG_ICON_SIZE=150
DMG_APP_ICON_X=190
DMG_APPLICATIONS_ICON_X=570
DMG_ICON_Y=225

usage() {
  cat <<USAGE
usage: $0 [--dry-run | --print-notes] [--skip-build] [--no-dmg] [--version VERSION] [--with-widget]

Build a GitHub Release payload.
--print-notes writes only the release notes to stdout without building or staging.
The generated DMG is ad-hoc signed and not notarized; release notes must say so clearly.
The DMG is staged as a Docker-style drag-and-drop app installer.
First launch from Applications finishes user-level setup and offers helper setup.
WidgetKit is omitted by default; --with-widget builds an opt-in widget bundle.
USAGE
}

die() {
  echo "error: $*" >&2
  exit 1
}

configure_release_paths() {
  STAGE_DIR="$RELEASE_ROOT/$APP_NAME-$VERSION"
  DMG_PATH="$RELEASE_ROOT/$APP_NAME-$VERSION.dmg"
  CHECKSUM_PATH="$DMG_PATH.sha256"
  NOTES_PATH="$RELEASE_ROOT/$APP_NAME-$VERSION-release-notes.md"
  BACKGROUND_PATH="$STAGE_DIR/.background/background.png"
}

require_release_version() {
  [[ -n "$VERSION" ]] || die "release version required; pass --version VERSION or set MACDOG_RELEASE_VERSION"
}

clean_bundle_xattrs() {
  local bundle="$1"
  /usr/bin/xattr -cr "$bundle" >/dev/null 2>&1 || true
  /usr/bin/find "$bundle" -exec /usr/bin/xattr -d com.apple.FinderInfo {} \; >/dev/null 2>&1 || true
}

wait_for_dmg_finder_metadata() {
  local ds_store="$1"
  local attempt=1
  local max_attempts=20

  while (( attempt <= max_attempts )); do
    if [[ -f "$ds_store" ]] && LC_ALL=C /usr/bin/grep -aq "icvp" "$ds_store"; then
      return 0
    fi
    /bin/sleep 0.25
    attempt=$((attempt + 1))
  done

  return 1
}

plist_value() {
  local plist="$1"
  local key="$2"
  /usr/libexec/PlistBuddy -c "Print :$key" "$plist" 2>/dev/null
}

verify_app_bundle_version() {
  local bundle="$1"
  local expected_version="$2"
  local plist="$bundle/Contents/Info.plist"
  local actual_version

  [[ -d "$bundle" ]] || die "app bundle missing: $bundle"
  [[ -f "$plist" ]] || die "app Info.plist missing: $plist"
  actual_version="$(plist_value "$plist" CFBundleShortVersionString || true)"
  [[ -n "$actual_version" ]] || die "app bundle version missing: $plist"
  if [[ "$actual_version" != "$expected_version" ]]; then
    die "app bundle version mismatch: expected $expected_version, got $actual_version ($bundle)"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --print-notes) PRINT_NOTES=1 ;;
    --skip-build) SKIP_BUILD=1 ;;
    --no-dmg) CREATE_DMG=0 ;;
    --with-widget) WITH_WIDGET=1 ;;
    --version)
      shift
      [[ $# -gt 0 ]] || die "--version requires a value"
      VERSION="$1"
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
  shift
done

require_release_version
configure_release_paths

if [[ "$DRY_RUN" == "1" ]]; then
  build_plan="MACDOG_RELEASE_VERSION=$VERSION $ROOT_DIR/script/build_and_run.sh --no-run"
  if [[ "$WITH_WIDGET" == "1" ]]; then
    build_plan="$build_plan --with-widget"
  fi
  cat <<DRYRUN
MacDog release package dry run
Version: $VERSION
Build app bundle: $([[ "$SKIP_BUILD" == "1" ]] && echo "skipped" || echo "$build_plan")
Widget extension: $([[ "$WITH_WIDGET" == "1" ]] && echo "opt-in bundled" || echo "omitted by default")
App source: $APP_BUNDLE
Stage directory: $STAGE_DIR
DMG path: $DMG_PATH
SHA-256 path: $CHECKSUM_PATH
Release notes path: $NOTES_PATH
Payload:
  - MacDog.app (includes bundled codex-usage, macdog-claude-statusline bridge and writer, macdog-grok-usage and macdog-antigravity-usage writers)
  - Applications symlink
  - Hidden DMG background artwork for drag-and-drop layout
DMG layout:
  - Window: ${DMG_WINDOW_WIDTH}x${DMG_WINDOW_HEIGHT}
  - Icon size: ${DMG_ICON_SIZE}
  - MacDog.app position: {${DMG_APP_ICON_X}, ${DMG_ICON_Y}}
  - Applications position: {${DMG_APPLICATIONS_ICON_X}, ${DMG_ICON_Y}}
Install style: Docker-style drag-and-drop app installer
Drag install: drag MacDog.app to Applications, then launch MacDog.
First launch setup: MacDog creates the user codex-usage symlink, one usage cache LaunchAgent for each enabled provider, and macOS Login Item when enabled.
Widget setup: default release omits WidgetKit; opt-in widget builds mirror cache only when the extension is bundled.
First launch cleanup: MacDog can offer to eject the installer disk and delete downloaded installer files.
Privileged helper: first launch offers MacDog-owned helper installation; Settings can install or remove it later.
Signing: local ad-hoc build only; Developer ID signing and notarization are not performed and are excluded from the current implementation plan.
Gatekeeper: GitHub Release notes must clearly say this DMG is not notarized and may show a macOS warning.
GitHub Release: upload DMG with checksum and release notes that state the notarization status.
DRYRUN
  exit 0
fi

generate_dmg_background() {
  local output_path="$1"
  local generator="$RELEASE_ROOT/.macdog-dmg-background.swift"

  mkdir -p "$(dirname "$output_path")"
  cat >"$generator" <<'SWIFT'
import AppKit
import Foundation

let outputPath = CommandLine.arguments[1]
let environment = ProcessInfo.processInfo.environment

func requiredCGFloat(_ name: String) -> CGFloat {
    guard let rawValue = environment[name], let value = Double(rawValue) else {
        fatalError("Missing numeric environment value: \(name)")
    }
    return CGFloat(value)
}

let size = NSSize(
    width: requiredCGFloat("MACDOG_DMG_WINDOW_WIDTH"),
    height: requiredCGFloat("MACDOG_DMG_WINDOW_HEIGHT")
)
let iconSize = requiredCGFloat("MACDOG_DMG_ICON_SIZE")
let appFinderCenter = NSPoint(
    x: requiredCGFloat("MACDOG_DMG_APP_ICON_X"),
    y: requiredCGFloat("MACDOG_DMG_ICON_Y")
)
let applicationsFinderCenter = NSPoint(
    x: requiredCGFloat("MACDOG_DMG_APPLICATIONS_ICON_X"),
    y: requiredCGFloat("MACDOG_DMG_ICON_Y")
)
let image = NSImage(size: size)

func fillPolygon(_ points: [NSPoint], color: NSColor) {
    let path = NSBezierPath()
    guard let first = points.first else { return }
    path.move(to: first)
    for point in points.dropFirst() {
        path.line(to: point)
    }
    path.close()
    color.setFill()
    path.fill()
}

func drawingPoint(fromFinder point: NSPoint) -> NSPoint {
    NSPoint(x: point.x, y: size.height - point.y)
}

func centeredRect(finderCenter: NSPoint, width: CGFloat, height: CGFloat) -> NSRect {
    let center = drawingPoint(fromFinder: finderCenter)
    return NSRect(
        x: center.x - width / 2,
        y: center.y - height / 2,
        width: width,
        height: height
    )
}

func drawSlot(_ rect: NSRect, fillColor: NSColor, strokeColor: NSColor) {
    let path = NSBezierPath(roundedRect: rect, xRadius: 22, yRadius: 22)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 12
    shadow.shadowOffset = NSSize(width: 0, height: -2)
    shadow.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.08)
    shadow.set()
    fillColor.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    strokeColor.setStroke()
    path.lineWidth = 2.5
    path.stroke()
}

image.lockFocus()
NSColor(calibratedRed: 0.90, green: 0.96, blue: 1.00, alpha: 1.0).setFill()
NSRect(origin: .zero, size: size).fill()

fillPolygon(
    [NSPoint(x: 0, y: 430), NSPoint(x: 260, y: 430), NSPoint(x: 365, y: 315), NSPoint(x: 82, y: 235), NSPoint(x: 0, y: 280)],
    color: NSColor(calibratedRed: 0.54, green: 0.78, blue: 0.95, alpha: 0.62)
)
fillPolygon(
    [NSPoint(x: 0, y: 0), NSPoint(x: 272, y: 0), NSPoint(x: 380, y: 146), NSPoint(x: 92, y: 224), NSPoint(x: 0, y: 166)],
    color: NSColor(calibratedRed: 0.70, green: 0.88, blue: 0.99, alpha: 0.70)
)
fillPolygon(
    [NSPoint(x: 372, y: 430), NSPoint(x: 760, y: 430), NSPoint(x: 760, y: 0), NSPoint(x: 460, y: 0), NSPoint(x: 488, y: 270)],
    color: NSColor(calibratedRed: 0.82, green: 0.93, blue: 1.00, alpha: 0.78)
)
fillPolygon(
    [NSPoint(x: 92, y: 224), NSPoint(x: 365, y: 315), NSPoint(x: 488, y: 270), NSPoint(x: 380, y: 146)],
    color: NSColor(calibratedWhite: 1.0, alpha: 0.76)
)

let slotWidth = iconSize + 92
let slotHeight = iconSize + 56
let itemLabelOffset: CGFloat = 16
let appSlotCenter = NSPoint(x: appFinderCenter.x, y: appFinderCenter.y + itemLabelOffset)
let applicationsSlotCenter = NSPoint(x: applicationsFinderCenter.x, y: applicationsFinderCenter.y + itemLabelOffset)
let appSlot = centeredRect(finderCenter: appSlotCenter, width: slotWidth, height: slotHeight)
let applicationsSlot = centeredRect(finderCenter: applicationsSlotCenter, width: slotWidth, height: slotHeight)

drawSlot(
    appSlot,
    fillColor: NSColor(calibratedWhite: 1.0, alpha: 0.26),
    strokeColor: NSColor(calibratedWhite: 1.0, alpha: 0.58)
)
drawSlot(
    applicationsSlot,
    fillColor: NSColor(calibratedRed: 0.33, green: 0.78, blue: 1.0, alpha: 0.30),
    strokeColor: NSColor(calibratedWhite: 1.0, alpha: 0.52)
)

let title = "MacDog 설치"
let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 31, weight: .semibold),
    .foregroundColor: NSColor(calibratedWhite: 0.18, alpha: 0.86)
]
let titleSize = title.size(withAttributes: titleAttributes)
title.draw(
    at: NSPoint(x: (size.width - titleSize.width) / 2, y: size.height - 48 - titleSize.height),
    withAttributes: titleAttributes
)

let instructionLines = [
    "1. MacDog를 Applications 폴더로 드래그하세요",
    "2. 드래그 후 Applications에서 MacDog를 실행하세요"
]
let instructionParagraph = NSMutableParagraphStyle()
instructionParagraph.alignment = .center
instructionParagraph.lineSpacing = 3
let instructionAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 16, weight: .medium),
    .foregroundColor: NSColor(calibratedWhite: 0.20, alpha: 0.88),
    .paragraphStyle: instructionParagraph
]
let instructionText = instructionLines.joined(separator: "\n")
let instructionRect = NSRect(x: 130, y: 26, width: size.width - 260, height: 48)
instructionText.draw(in: instructionRect, withAttributes: instructionAttributes)

let arrowStartFinder = NSPoint(x: appSlotCenter.x + slotWidth / 2 + 24, y: appFinderCenter.y + 8)
let arrowEndFinder = NSPoint(x: applicationsSlotCenter.x - slotWidth / 2 - 24, y: appFinderCenter.y + 8)
let arrowColor = NSColor(calibratedWhite: 0.02, alpha: 0.82)
let arrow = NSBezierPath()
arrow.move(to: drawingPoint(fromFinder: arrowStartFinder))
arrow.line(to: drawingPoint(fromFinder: arrowEndFinder))
arrowColor.setStroke()
arrow.lineWidth = 8
arrow.lineCapStyle = .round
arrow.stroke()

let arrowHead = NSBezierPath()
arrowHead.move(to: drawingPoint(fromFinder: arrowEndFinder))
arrowHead.line(to: drawingPoint(fromFinder: NSPoint(x: arrowEndFinder.x - 28, y: arrowEndFinder.y - 22)))
arrowHead.move(to: drawingPoint(fromFinder: arrowEndFinder))
arrowHead.line(to: drawingPoint(fromFinder: NSPoint(x: arrowEndFinder.x - 28, y: arrowEndFinder.y + 22)))
arrowColor.setStroke()
arrowHead.lineWidth = 8
arrowHead.lineCapStyle = .round
arrowHead.lineJoinStyle = .round
arrowHead.stroke()

image.unlockFocus()

guard
    let tiff = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let png = bitmap.representation(using: .png, properties: [:])
else {
    fatalError("Could not encode DMG background")
}

try png.write(to: URL(fileURLWithPath: outputPath))
SWIFT

  MACDOG_DMG_WINDOW_WIDTH="$DMG_WINDOW_WIDTH" \
  MACDOG_DMG_WINDOW_HEIGHT="$DMG_WINDOW_HEIGHT" \
  MACDOG_DMG_ICON_SIZE="$DMG_ICON_SIZE" \
  MACDOG_DMG_APP_ICON_X="$DMG_APP_ICON_X" \
  MACDOG_DMG_APPLICATIONS_ICON_X="$DMG_APPLICATIONS_ICON_X" \
  MACDOG_DMG_ICON_Y="$DMG_ICON_Y" \
    "$XCRUN" swift "$generator" "$output_path" >/dev/null
  rm -f "$generator"
}

create_styled_dmg() {
  local rw_dmg="$RELEASE_ROOT/$APP_NAME-$VERSION-rw.dmg"
  local mountpoint
  local volume_name="$APP_NAME $VERSION"

  rm -f "$rw_dmg"
  mountpoint="/Volumes/$volume_name"
  [[ ! -e "$mountpoint" ]] || die "release DMG mountpoint already exists; eject it before packaging: $mountpoint"

  /usr/bin/hdiutil create \
    -volname "$volume_name" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDRW \
    -fs HFS+ \
    "$rw_dmg" >/dev/null || {
      return 1
    }

  /usr/bin/hdiutil attach "$rw_dmg" \
    -mountpoint "$mountpoint" \
    -noautoopen >/dev/null || {
      rm -f "$rw_dmg"
      rmdir "$mountpoint" >/dev/null 2>&1 || true
      return 1
    }

  if ! /usr/bin/osascript <<APPLESCRIPT >/dev/null
set volumePath to POSIX file "$mountpoint" as alias
set backgroundPath to alias "$volume_name:.background:background.png"
set finalBounds to {120, 120, 880, 550}
tell application "Finder"
  open volumePath
  delay 0.2
  set theWindow to container window of volumePath
  set bounds of theWindow to finalBounds
  set current view of theWindow to icon view
  try
    set toolbar visible of theWindow to false
  end try
  try
    set statusbar visible of theWindow to false
  end try
  set arrangement of icon view options of theWindow to not arranged
  set icon size of icon view options of theWindow to $DMG_ICON_SIZE
  set background picture of icon view options of theWindow to backgroundPath
  set position of item "$APP_NAME.app" of volumePath to {$DMG_APP_ICON_X, $DMG_ICON_Y}
  set position of item "Applications" of volumePath to {$DMG_APPLICATIONS_ICON_X, $DMG_ICON_Y}
  update volumePath without registering applications
  try
    close theWindow
  end try
end tell
APPLESCRIPT
  then
    /usr/bin/hdiutil detach "$mountpoint" >/dev/null 2>&1 || true
    rm -f "$rw_dmg"
    rmdir "$mountpoint" >/dev/null 2>&1 || true
    return 1
  fi

  /bin/sync
  if ! wait_for_dmg_finder_metadata "$mountpoint/.DS_Store"; then
    /usr/bin/hdiutil detach "$mountpoint" >/dev/null 2>&1 || true
    rm -f "$rw_dmg"
    rmdir "$mountpoint" >/dev/null 2>&1 || true
    return 1
  fi

  clean_bundle_xattrs "$mountpoint/$APP_NAME.app"
  /usr/bin/codesign --verify --deep --strict --verbose=2 "$mountpoint/$APP_NAME.app" >/dev/null || {
    /usr/bin/hdiutil detach "$mountpoint" >/dev/null 2>&1 || true
    rm -f "$rw_dmg"
    rmdir "$mountpoint" >/dev/null 2>&1 || true
    return 1
  }

  /bin/sync
  /usr/bin/hdiutil detach "$mountpoint" >/dev/null || {
    rm -f "$rw_dmg"
    rmdir "$mountpoint" >/dev/null 2>&1 || true
    return 1
  }
  rmdir "$mountpoint" >/dev/null 2>&1 || true

  /usr/bin/hdiutil convert "$rw_dmg" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$DMG_PATH" >/dev/null || {
      rm -f "$rw_dmg"
      return 1
    }
  rm -f "$rw_dmg"
}

create_required_styled_dmg() {
  local max_attempts=3
  local attempt=1

  while (( attempt <= max_attempts )); do
    if create_styled_dmg; then
      return 0
    fi
    rm -f "$DMG_PATH" "$RELEASE_ROOT/$APP_NAME-$VERSION-rw.dmg"
    echo "warning: styled DMG creation failed (attempt $attempt/$max_attempts)" >&2
    if (( attempt < max_attempts )); then
      /bin/sleep 2
    fi
    attempt=$((attempt + 1))
  done

  return 1
}

render_release_notes() {
  local release_highlights usage_support first_launch_note

case "$VERSION" in
  1.4.0)
    release_highlights=$(cat <<'HIGHLIGHTS'
## 주요 변경 사항

- Codex Usage Intelligence를 추가해 reset window 기준 지난 사용량, 현재 pace 예측, 현재/지난/비교 그래프를 확인할 수 있습니다.
- Codex 탭에서 지난 window picker, 7일 끝 marker, final usage marker, hover/tap label을 확인할 수 있습니다.
- 화면에 보이는 Codex 사용량 그래프를 PNG로 복사하거나 저장할 수 있습니다.
- `usage-reset-window-history.json`에 축약 history record만 저장하고, 기존 `usage.json`과 `usage-weekly-history.json` schema는 바꾸지 않습니다.
- 플랜 가격 tier는 추정하지 않고 기존 raw `planType` 표시 경계만 유지합니다.
HIGHLIGHTS
)
    ;;
  1.5.0)
    release_highlights=$(cat <<'HIGHLIGHTS'
## 주요 변경 사항

- Usage Reliability & Diagnostics를 추가해 `codex-usage doctor`가 app-server 접근, cache freshness, weekly/reset-window history, append/retention/pace 상태와 다음 조치를 함께 설명합니다.
- weekly reset 이후 이전 window 데이터가 새 window 뒤쪽으로 이어지지 않도록 reset boundary 그래프 회귀를 막고, 새 timeline은 왼쪽 100% 잔여율에서 시작합니다.
- Codex 탭은 cache 최신성, history sample 부족, stale/error, protocol drift 가능성을 그래프를 방해하지 않는 compact status로 표시합니다.
- live fetch/cache smoke는 `usage-fetch:weekly-history`와 `usage-fetch:reset-window-history` 요약을 함께 출력해 release smoke에서 history append 상태를 확인할 수 있습니다.
- 로그인 항목 등록 후 macOS Login Item 상태가 enabled가 아니면 실패로 처리하고, 저장된 로그인 실행 선호값을 실제 결과 쪽으로 되돌립니다.
- release 운영 guard를 보강해 runtime sampler, helper 상태, native Charge Limit read-only 확인, final-state 검증을 v1.5.0 release readiness에 연결했습니다.
- JSON/cache/app-server 계약은 breaking change하지 않고, raw app-server response, auth token, cookie, session material, auth header 저장 또는 출력을 계속 금지합니다.
HIGHLIGHTS
)
    ;;
  1.8.0)
    release_highlights=$(cat <<'HIGHLIGHTS'
## 주요 변경 사항

- 설정의 단일 `사용량 mode`에서 Codex 또는 Claude 중 하나를 선택하며, 1번 탭·메뉴바 러너·사용량 알림은 선택한 provider만 따릅니다.
- v1.7.0의 과도한 plan transition scenario·epoch UI를 제거하고, 주간 1/7 day 목표와 5시간 pace 기반 페이스메이커로 단순화했습니다.
- Codex 5시간 window가 일시 미제공되면 weekly-only success로 주간 cache/history·runner·알림을 계속 갱신하고, 1번 탭에는 현재 제공되지 않음으로 표시합니다.
- Claude Code status line의 optional 5시간·7일 사용률과 reset 시각을 allowlist sanitize해 별도 cache/history에 저장하고, 사용률과 잔여율을 함께 표시합니다.
- Claude cache가 없으면 수동 연결 명령만 제공하며 Claude settings, auth store, Keychain, transcript를 읽거나 수정하지 않습니다.
- Codex와 Claude를 동시에 합산·비교하거나 선택하지 않은 provider로 자동 fallback하지 않습니다.
- `macdog-claude-statusline` bridge를 앱 번들에 포함하고 설치·release final-state 검증에서 실행 파일 누락을 실패로 처리합니다.
- 기존 Codex CLI JSON/cache/app-server 계약과 legacy history decode 호환은 유지합니다.
HIGHLIGHTS
)
    ;;
  1.9.0)
    release_highlights=$(cat <<'HIGHLIGHTS'
## 주요 변경 사항

- 설정 visible mode는 `Codex`와 `Grok`만 보여 주고, Claude source는 남긴 채 기본 picker에서 숨깁니다.
- 1번 탭·메뉴바 러너·사용량 알림은 선택한 provider 하나만 사용하며 합산·비교·다른 provider fallback은 하지 않습니다.
- Grok는 SuperGrok / Grok Build 공유 주간 pool만 표시합니다. 5시간 window는 `현재 제공되지 않음`이며 Extra Usage Credits를 Codex 초기화권처럼 보여 주지 않습니다.
- `macdog-grok-usage`는 Grok CLI와 같은 `~/.grok/auth.json` sibling으로 만료 access token을 갱신하고, 메뉴바 앱은 auth store를 읽지 않습니다.
- 주간 그래프 날짜 칸 기본값은 로컬 자정이며, 설정 탭 `날짜 기준`에서 리셋 시각 24시간 칸을 고를 수 있습니다. Codex/Grok/Claude 그래프가 같은 설정을 씁니다.
- 잠들지 않기 실행 중 토글과 우클릭 메뉴의 펫 제목/`사용량 종료`는 선택한 provider 이름을 씁니다.
- `uninstall.sh`는 Grok cache/history/lock과 Grok usage cache LaunchAgent를 Codex/Claude와 같은 수준으로 제거합니다.
- 기존 Codex CLI JSON/cache/app-server 계약과 Claude sanitizer/cache/privacy backend는 유지합니다.
HIGHLIGHTS
)
    ;;
  1.9.4)
    release_highlights=$(cat <<'HIGHLIGHTS'
## 주요 변경 사항

- 설정에 Claude 체크를 추가합니다. 기본값은 꺼짐이고 기존 Codex, Grok 선택은 유지합니다.
- Claude 주간 잔여는 status line `seven_day`입니다. `five_hour`는 Claude가 메인일 때만 5시간 행입니다. 없는 값은 만들지 않습니다.
- Claude 수집은 `macdog-claude-statusline`입니다. LaunchAgent와 Claude auth, Keychain, transcript 접근은 추가하지 않습니다.
- Grok `creditUsagePercent`가 0~100이면 월간 이웃 필드가 있어도 주간 값으로 저장합니다. percent가 없으면 `weekly-window-missing`이고, 범위 밖은 `invalid-usage-percent`입니다.
- Grok 조회가 거절되면 게이지와 Grok 패널은 마지막 주간 잔여를 유지합니다. 러너, 메뉴바 `%`, 알림은 fresh 값만 사용합니다.
- `billingPeriodStart + 7일`로 reset을 만들지 않습니다.
HIGHLIGHTS
)
    ;;
  1.9.7)
    release_highlights=$(cat <<'HIGHLIGHTS'
## 주요 변경 사항

- Claude를 메인으로 선택해도 켜 둔 Codex와 Gemini 사용량이 계속 갱신됩니다.
- Codex, Claude, Gemini(Antigravity)는 각각 60초 간격으로 조회합니다. 실제 갱신 시각은 macOS 일정과 응답 시간에 따라 달라집니다.
- Claude Code에 로그인하면 MacDog가 `/usage`로 한도를 조회합니다. 상태 줄은 선택 사항입니다.
- Codex 캐시가 없어도 다른 서비스의 사용량을 확인할 수 있습니다.
- Mac 탭에서 최근 측정 구간의 전체 CPU 사용률을 0~100%로 표시합니다.
- 메뉴바 러너의 애니메이션 속도를 유지하면서 MacDog의 CPU 사용량을 줄였습니다.
- 네트워크 누적량을 64비트로 읽어 4GiB마다 값이 돌아가던 문제를 고치고, 메모리 상세 항목의 이름을 ‘활성’으로 바로잡았습니다.
HIGHLIGHTS
)
    ;;
  *)
    release_highlights=$(cat <<'HIGHLIGHTS'
## 주요 변경 사항

- 릴리즈별 변경 사항은 GitHub Release 본문과 프로젝트 문서를 확인합니다.
HIGHLIGHTS
)
    ;;
esac

case "$VERSION" in
  1.8.0)
    usage_support=$(cat <<'SUPPORT'
- 앱 popover는 Codex/Claude 선택 mode를 지원하며 한 번에 선택한 provider 하나만 표시합니다.
- `codex-usage` CLI는 Codex 전용입니다.
- Claude 사용량은 앱에 포함된 `macdog-claude-statusline` bridge가 sanitize한 별도 cache를 사용합니다.
SUPPORT
)
    ;;
  1.9.4)
    usage_support=$(cat <<'SUPPORT'
- 앱 popover는 Codex, Grok, Claude를 체크한 범위에서 보여 줍니다. 합산·비교·자동 fallback은 하지 않습니다.
- `codex-usage` CLI는 Codex 전용이고, `macdog-grok-usage`는 Grok 주간 pool 전용입니다.
- Claude 사용량은 앱에 포함된 `macdog-claude-statusline` bridge가 sanitize한 별도 cache를 사용합니다.
SUPPORT
)
    ;;
  1.9.7)
    usage_support=$(cat <<'SUPPORT'
- 설정에서 켠 서비스별로 사용량을 표시합니다. 사용량을 합산하거나 누락된 값을 다른 서비스의 값으로 대체하지 않습니다.
- Codex는 `codex-usage`, Claude는 `macdog-claude-statusline`, Gemini는 Antigravity CLI의 `agy usage --json`을 사용합니다.
- Grok을 켜면 `macdog-grok-usage`가 SuperGrok과 Grok Build의 공유 주간 한도를 조회합니다.
SUPPORT
)
    ;;
  *)
    usage_support='- Codex 사용량 popover와 CLI를 지원합니다.'
    ;;
esac

case "$VERSION" in
  1.9.4)
    first_launch_note='- Finder 복사 자체는 앱을 실행하지 않습니다. `/Applications/MacDog.app` 첫 실행 시 MacDog가 터미널용 `codex-usage` symlink, 켜진 Codex/Grok usage cache LaunchAgent, macOS 로그인 항목을 사용자 설정에 맞게 마무리합니다. Claude는 기본 꺼짐인 설정 체크이며, 켜도 Codex LaunchAgent를 제거하지 않습니다.'
    ;;
  1.9.7)
    first_launch_note='- 복사 후 `/Applications/MacDog.app`을 처음 실행하면 터미널용 `codex-usage` 링크와 활성 서비스별 LaunchAgent를 설정합니다. 로그인 시 실행은 사용자 설정을 따릅니다.'
    ;;
  *)
    first_launch_note='- Finder 복사 자체는 앱을 실행하지 않습니다. `/Applications/MacDog.app` 첫 실행 시 MacDog가 터미널용 `codex-usage` symlink, Codex mode 전용 usage cache LaunchAgent, macOS 로그인 항목을 사용자 설정에 맞게 마무리합니다. Claude mode에서는 Codex LaunchAgent를 제거합니다.'
    ;;
esac

cat <<NOTES
# MacDog $VERSION 릴리즈 노트

상태: GitHub v$VERSION unsigned/ad-hoc 배포입니다. Apple notarization은 적용되지 않았습니다.

$release_highlights

## 설치

- DMG를 엽니다.
- \`MacDog.app\`을 \`Applications\`로 드래그합니다.
- Applications에서 MacDog를 실행합니다.
$first_launch_note
- 첫 실행 시 MacDog가 설치 디스크를 추출하고 다운로드한 설치 파일을 정리할지 물어볼 수 있습니다.
- 첫 실행 시 MacDog가 덮개 닫힘 보호용 optional 권한 도우미 설치 여부를 물어봅니다. 동의하면 macOS가 MacDog 주체의 관리자 승인창을 표시합니다.
- optional 권한 도우미는 나중에 MacDog 설정 탭에서도 설치하거나 제거할 수 있습니다.
- WidgetKit 위젯은 기본 DMG에 포함하지 않습니다. 위젯은 App Group provisioning 검증이 가능한 환경에서 \`--with-widget\` opt-in build로만 설치합니다.

## 보안과 Gatekeeper

- 이 DMG는 ad-hoc signed build이며 notarized build가 아닙니다.
- macOS Gatekeeper 경고가 표시될 수 있습니다. Developer ID signing, hardened runtime, notarization, stapling, App Group provisioning은 Apple Developer Program이 필요하므로 현재 구현 계획에서 제외합니다.
- optional 권한 도우미는 MacDog에서 명시적으로 승인한 뒤에만 \`/Library/PrivilegedHelperTools/com.dhseo.macdog.helper\`와 \`/Library/LaunchDaemons/com.dhseo.macdog.helper.plist\`를 변경합니다.

## 지원 범위

$usage_support
- Mac 자원, 잠들지 않기, native Charge Limit UI를 지원합니다.
- Native Charge Limit은 Apple silicon과 macOS 26.4 이상이 필요합니다.
- WidgetKit은 source/자동 검증 일부만 유지합니다. 실제 위젯 UI의 shared cache 표시, stale/error 반영, 클릭 deep link는 App Group provisioning 이후 단계라 현재 지원 범위에 포함하지 않습니다.

## 삭제

- MacDog를 종료한 뒤 \`/Applications/MacDog.app\`을 휴지통으로 옮깁니다.
- optional 권한 도우미를 설치했다면 앱을 삭제하기 전에 MacDog 설정에서 먼저 제거합니다.
- source checkout 삭제 경로도 사용할 수 있습니다: \`./script/uninstall.sh --with-helper\`
NOTES
}

if [[ "$PRINT_NOTES" == "1" ]]; then
  render_release_notes
  exit 0
fi

cd "$ROOT_DIR"

if [[ "$SKIP_BUILD" != "1" ]]; then
  if [[ "$WITH_WIDGET" == "1" ]]; then
    MACDOG_RELEASE_VERSION="$VERSION" MACDOG_APP_VERSION="$VERSION" ./script/build_and_run.sh --no-run --with-widget >/dev/null
  else
    MACDOG_RELEASE_VERSION="$VERSION" MACDOG_APP_VERSION="$VERSION" ./script/build_and_run.sh --no-run >/dev/null
  fi
fi

verify_app_bundle_version "$APP_BUNDLE" "$VERSION"
clean_bundle_xattrs "$APP_BUNDLE"
if [[ "$WITH_WIDGET" == "1" ]]; then
  ./script/verify_app_bundle.sh "$APP_BUNDLE" --with-widget >/dev/null
else
  ./script/verify_app_bundle.sh "$APP_BUNDLE" >/dev/null
fi

rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR" "$RELEASE_ROOT"
if [[ "$CREATE_DMG" == "1" ]]; then
  cleanup_release_stage() {
    rm -rf "$STAGE_DIR"
  }
  trap cleanup_release_stage EXIT
fi

/usr/bin/ditto --norsrc --noextattr "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
clean_bundle_xattrs "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"
generate_dmg_background "$BACKGROUND_PATH"
/usr/bin/chflags hidden "$STAGE_DIR/.background" >/dev/null 2>&1 || true

render_release_notes >"$NOTES_PATH"

if [[ "$CREATE_DMG" == "1" ]]; then
  rm -f "$DMG_PATH" "$CHECKSUM_PATH"
  create_required_styled_dmg || die "styled drag-and-drop DMG creation failed"
  (
    cd "$RELEASE_ROOT"
    /usr/bin/shasum -a 256 "$(basename "$DMG_PATH")" >"$(basename "$CHECKSUM_PATH")"
  )
  echo "$DMG_PATH"
  echo "$CHECKSUM_PATH"
  echo "$NOTES_PATH"
else
  echo "$STAGE_DIR"
  echo "$NOTES_PATH"
fi
