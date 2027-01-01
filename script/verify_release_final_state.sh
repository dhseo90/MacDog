#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="MacDog"
BUNDLE_ID="com.dhseo.macdog.MacDog"
LOGIN_LAUNCH_KEY="loginLaunchEnabled"
source "$ROOT_DIR/script/lib/usage_provider.sh"
VERSION=""
SELF_TEST=0
SELF_TEST_TMP=""

APPLICATIONS_DIR="${MACDOG_RELEASE_FINAL_APPLICATIONS_DIR:-/Applications}"
USER_APPLICATIONS_DIR="${MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR:-$HOME/Applications}"
DESKTOP_DIR="${MACDOG_RELEASE_FINAL_DESKTOP_DIR:-$HOME/Desktop}"
DIST_DIR="${MACDOG_RELEASE_FINAL_DIST_DIR:-$ROOT_DIR/dist}"
VOLUMES_DIR="${MACDOG_RELEASE_FINAL_VOLUMES_DIR:-/Volumes}"
TEMP_ROOT="${MACDOG_RELEASE_FINAL_TEMP_ROOT:-/private/tmp}"
WORKTREE_LIST_FILE="${MACDOG_RELEASE_FINAL_WORKTREE_LIST_FILE:-}"
BIN_DIR="${MACDOG_RELEASE_FINAL_BIN_DIR:-$HOME/bin}"
LAUNCH_AGENTS_DIR="${MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
CACHE_LABEL="com.dhseo.macdog.usage-cache"
CACHE_PLIST_NAME="com.dhseo.macdog.usage-cache.plist"
LAUNCHCTL="${MACDOG_RELEASE_FINAL_LAUNCHCTL:-/bin/launchctl}"
SFLTOOL="${MACDOG_RELEASE_FINAL_SFLTOOL:-/usr/bin/sfltool}"
USER_ID="${MACDOG_RELEASE_FINAL_USER_ID:-$(id -u)}"

usage() {
  cat <<USAGE
usage: $0 --version VERSION
       $0 --self-test

Verify the local machine is clean after release smoke:
  - only /Applications/MacDog.app remains in user-visible app locations
  - no Desktop, other git worktree dist, or /private/tmp MacDog.app duplicates remain
  - no MacDog DMG volumes remain mounted
  - dist/MacDog.app was cleaned up after packaging smoke
  - installed app CFBundleShortVersionString matches VERSION
  - installed app includes runnable MacDog, codex-usage, macdog-claude-statusline, and macdog-grok-usage executables
  - usage cache LaunchAgent plist and loaded job are absent or point at an executable installed app CLI
USAGE
}

die() {
  echo "error: $*" >&2
  exit 1
}

worktree_roots() {
  if [[ -n "$WORKTREE_LIST_FILE" ]]; then
    [[ -f "$WORKTREE_LIST_FILE" ]] && /bin/cat "$WORKTREE_LIST_FILE"
    return 0
  fi

  /usr/bin/git -C "$ROOT_DIR" worktree list --porcelain 2>/dev/null | while IFS= read -r line; do
    case "$line" in
      "worktree "*) printf '%s\n' "${line#worktree }" ;;
    esac
  done
}

plist_value() {
  local plist="$1"
  local key="$2"
  /usr/libexec/PlistBuddy -c "Print :$key" "$plist" 2>/dev/null
}

loaded_cache_executable() {
  "$LAUNCHCTL" print "gui/$USER_ID/$CACHE_LABEL" 2>/dev/null | /usr/bin/awk '
    /^[[:space:]]*program = / {
      sub(/^[[:space:]]*program = /, "")
      print
      exit
    }
  '
}

validate_cache_executable() {
  local source="$1"
  local executable="$2"
  local expected_cache_executable="$installed_app/Contents/MacOS/codex-usage"

  if [[ -z "$executable" ]]; then
    failures+=("usage cache LaunchAgent executable missing: $source")
  elif [[ "$executable" == "$USER_APPLICATIONS_DIR/$APP_NAME.app/"* ]]; then
    failures+=("stale usage cache LaunchAgent points to duplicate user app: $source -> $executable")
  elif [[ "$executable" != "$expected_cache_executable" ]]; then
    failures+=("usage cache LaunchAgent executable mismatch: expected $expected_cache_executable, got $executable")
  elif [[ ! -x "$executable" ]]; then
    failures+=("usage cache LaunchAgent executable is not runnable: $executable")
  fi
}

login_launch_enabled() {
  local value
  value="$(/usr/bin/defaults read "$BUNDLE_ID" "$LOGIN_LAUNCH_KEY" 2>/dev/null || true)"
  [[ -z "$value" || "$value" == "1" || "$value" == "true" || "$value" == "TRUE" || "$value" == "YES" ]]
}

login_item_status_from_output() {
  local output="$1"
  local status
  status="$(printf '%s\n' "$output" | /usr/bin/awk '/^login-item:status / { print $2; exit }')"
  if [[ -n "$status" ]]; then
    printf '%s' "$status"
  else
    printf 'unknown'
  fi
}

login_item_status_for() {
  local app_binary="$1"
  if [[ ! -x "$app_binary" ]]; then
    printf 'unavailable'
    return 0
  fi

  local output
  local status
  set +e
  output="$("$app_binary" --verify-login-item-status 2>&1)"
  status=$?
  set -e
  login_item_status_from_output "$output"
  return 0
}

btm_login_item_status_for() {
  local app_path="$1"
  [[ -x "$SFLTOOL" ]] || {
    printf 'unknown'
    return 0
  }

  local dump_file
  dump_file="$(/usr/bin/mktemp "${TMPDIR:-/tmp}/macdog-btm.XXXXXX")"
  if ! "$SFLTOOL" dumpbtm >"$dump_file" 2>/dev/null; then
    rm -f "$dump_file"
    printf 'unknown'
    return 0
  fi

  /usr/bin/ruby - "$dump_file" "$app_path" "$BUNDLE_ID" <<'RUBY'
require "uri"

dump_path = ARGV.fetch(0)
app_path = ARGV.fetch(1).sub(%r{/+\z}, "")
bundle_id = ARGV.fetch(2)
target_url = "file://#{app_path}/"
encoded_url = URI::DEFAULT_PARSER.escape(target_url)

status = "unknown"
File.read(dump_path).split(/\n\s*\n/).each do |block|
  next unless block.include?("Bundle Identifier: #{bundle_id}")
  next unless block.include?("URL: #{target_url}") || block.include?("URL: #{encoded_url}")
  if block.match?(/Disposition:\s*\[[^\]]*\benabled\b[^\]]*\]/)
    status = "enabled"
    break
  end
end

print status
RUBY
  rm -f "$dump_file"
}

effective_login_item_status_for() {
  local app_binary="$1"
  local app_path="$2"
  local status
  status="$(login_item_status_for "$app_binary")"
  if [[ "$status" == "enabled" ]]; then
    printf 'enabled'
    return 0
  fi

  local btm_status
  btm_status="$(btm_login_item_status_for "$app_path")"
  if [[ "$btm_status" == "enabled" ]]; then
    printf 'enabled'
    return 0
  fi

  printf '%s' "$status"
}

resource_name_is_allowed() {
  case "$1" in
    CharacterProfiles|DesktopPet|MacDog.icns|PopoverTabs)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

validate_installed_resources() {
  local resources_dir="$1"
  local resource
  local resource_name
  local required
  local index

  if [[ ! -d "$resources_dir" ]]; then
    failures+=("installed app resources missing: $resources_dir")
    return
  fi

  while IFS= read -r resource; do
    resource_name="${resource##*/}"
    if ! resource_name_is_allowed "$resource_name"; then
      failures+=("unexpected installed app resource remains: $resource")
    fi
  done < <(/usr/bin/find "$resources_dir" -mindepth 1 -maxdepth 1 -print | /usr/bin/sort)

  for required in \
    "CharacterProfiles/codex-pup-tab-art.json" \
    "MacDog.icns" \
    "PopoverTabs/codex-tab.png" \
    "PopoverTabs/mac-tab.png" \
    "PopoverTabs/sleep-tab.png" \
    "PopoverTabs/battery-tab.png" \
    "PopoverTabs/settings-tab.png"
  do
    if [[ ! -e "$resources_dir/$required" ]]; then
      failures+=("installed app current resource missing: $resources_dir/$required")
    fi
  done

  for index in 0 1 2 3 4 5 6 7; do
    required="DesktopPet/pup-run-right-$index.png"
    if [[ ! -e "$resources_dir/$required" ]]; then
      failures+=("installed app current resource missing: $resources_dir/$required")
    fi
  done
}

write_fixture_app() {
  local app="$1"
  local version="$2"
  local login_status="${3:-enabled}"
  mkdir -p "$app/Contents/MacOS"
  mkdir -p "$app/Contents/Resources/CharacterProfiles" "$app/Contents/Resources/DesktopPet" "$app/Contents/Resources/PopoverTabs"
  cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleShortVersionString</key>
  <string>$version</string>
</dict>
</plist>
PLIST
  printf '#!/usr/bin/env bash\nexit 0\n' >"$app/Contents/MacOS/codex-usage"
  chmod +x "$app/Contents/MacOS/codex-usage"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$app/Contents/MacOS/macdog-claude-statusline"
  chmod +x "$app/Contents/MacOS/macdog-claude-statusline"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$app/Contents/MacOS/macdog-grok-usage"
  chmod +x "$app/Contents/MacOS/macdog-grok-usage"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$app/Contents/MacOS/macdog-antigravity-usage"
  chmod +x "$app/Contents/MacOS/macdog-antigravity-usage"
  cat >"$app/Contents/MacOS/$APP_NAME" <<SCRIPT
#!/usr/bin/env bash
set -euo pipefail
if [[ "\${1:-}" == "--verify-login-item-status" ]]; then
  echo "login-item:status $login_status"
fi
SCRIPT
  chmod +x "$app/Contents/MacOS/$APP_NAME"
  printf '{}\n' >"$app/Contents/Resources/CharacterProfiles/codex-pup-tab-art.json"
  printf 'icon\n' >"$app/Contents/Resources/MacDog.icns"
  for tab in codex mac sleep battery settings; do
    printf 'tab\n' >"$app/Contents/Resources/PopoverTabs/$tab-tab.png"
  done
  for index in 0 1 2 3 4 5 6 7; do
    printf 'pet\n' >"$app/Contents/Resources/DesktopPet/pup-run-right-$index.png"
  done
}

write_fixture_cache_plist() {
  local plist="$1"
  local executable="$2"
  mkdir -p "$(dirname "$plist")"
  cat >"$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>ProgramArguments</key>
  <array>
    <string>$executable</string>
    <string>status</string>
    <string>--write-cache</string>
  </array>
</dict>
</plist>
PLIST
}

write_fixture_launchctl() {
  local launchctl="$1"
  local mode="$2"
  local program="$3"
  cat >"$launchctl" <<SCRIPT
#!/usr/bin/env bash
set -euo pipefail
if [[ "\${1:-}" != "print" ]]; then
  exit 64
fi
if [[ "$mode" == "missing" ]]; then
  echo 'Bad request.' >&2
  exit 113
fi
cat <<OUTPUT
gui/501/$CACHE_LABEL = {
  program = $program
}
OUTPUT
SCRIPT
  chmod +x "$launchctl"
}

write_fixture_sfltool() {
  local sfltool="$1"
  local app="$2"
  cat >"$sfltool" <<SCRIPT
#!/usr/bin/env bash
set -euo pipefail
if [[ "\${1:-}" != "dumpbtm" ]]; then
  exit 64
fi
cat <<OUTPUT
#1:
                Name: MacDog
                Type: app (0x2)
         Disposition: [enabled, allowed, not notified] (0x3)
          Identifier: 2.$BUNDLE_ID
                 URL: file://$app/
    Bundle Identifier: $BUNDLE_ID
OUTPUT
SCRIPT
  chmod +x "$sfltool"
}

expect_success() {
  "$@" >/dev/null
}

expect_failure() {
  if "$@" >/dev/null 2>&1; then
    die "self-test expected failure but command succeeded: $*"
  fi
}

run_self_test() {
  local tmp
  SELF_TEST_TMP="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/macdog-final-state-test.XXXXXX")"
  tmp="$SELF_TEST_TMP"
  trap 'rm -rf "$SELF_TEST_TMP"' EXIT

  mkdir -p "$tmp/Applications" "$tmp/UserApplications" "$tmp/Desktop" "$tmp/dist" \
    "$tmp/OtherWorktree/dist" "$tmp/Temp/macdog-install-test/dist" "$tmp/Volumes" \
    "$tmp/bin" "$tmp/LaunchAgents"
  printf '%s\n' "$tmp/OtherWorktree" >"$tmp/worktrees"
  export MACDOG_RELEASE_FINAL_DESKTOP_DIR="$tmp/Desktop"
  export MACDOG_RELEASE_FINAL_TEMP_ROOT="$tmp/Temp"
  export MACDOG_RELEASE_FINAL_WORKTREE_LIST_FILE="$tmp/worktrees"
  export MACDOG_RELEASE_FINAL_USAGE_PROVIDER_MODE=codex
  export MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl"
  write_fixture_app "$tmp/Applications/$APP_NAME.app" "9.9.9"
  write_fixture_cache_plist "$tmp/LaunchAgents/$CACHE_PLIST_NAME" "$tmp/Applications/$APP_NAME.app/Contents/MacOS/codex-usage"
  write_fixture_launchctl "$tmp/launchctl" "missing" "$tmp/Applications/$APP_NAME.app/Contents/MacOS/codex-usage"
  write_fixture_sfltool "$tmp/sfltool" "$tmp/Applications/$APP_NAME.app"

  local parsed_status
  parsed_status="$(login_item_status_from_output $'login-item:status enabled\n')"
  [[ "$parsed_status" == "enabled" ]] || die "self-test missing release login item enabled parser"

  parsed_status="$(login_item_status_from_output $'login-item:status notFound\n')"
  [[ "$parsed_status" == "notFound" ]] || die "self-test missing release login item notFound parser"

  parsed_status="$(login_item_status_from_output 'login-item:error unavailable')"
  [[ "$parsed_status" == "unknown" ]] || die "self-test missing release login item unknown fallback"

  write_fixture_launchctl "$tmp/launchctl" "loaded" "$tmp/Applications/$APP_NAME.app/Contents/MacOS/codex-usage"
  expect_success env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_USAGE_PROVIDER_MODE=claude \
    MACDOG_RELEASE_FINAL_USAGE_ENABLED_PROVIDER_MASK=13 \
    "$0" --version 9.9.9
  write_fixture_launchctl "$tmp/launchctl" "missing" "$tmp/Applications/$APP_NAME.app/Contents/MacOS/codex-usage"

  env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9 >/dev/null

  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    MACDOG_RELEASE_FINAL_USAGE_PROVIDER_MODE=claude \
    "$0" --version 9.9.9
  rm -f "$tmp/LaunchAgents/$CACHE_PLIST_NAME"
  expect_success env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    MACDOG_RELEASE_FINAL_USAGE_PROVIDER_MODE=claude \
    "$0" --version 9.9.9
  write_fixture_cache_plist "$tmp/LaunchAgents/$CACHE_PLIST_NAME" "$tmp/Applications/$APP_NAME.app/Contents/MacOS/codex-usage"

  rm -f "$tmp/Applications/$APP_NAME.app/Contents/MacOS/macdog-claude-statusline"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    "$0" --version 9.9.9
  printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp/Applications/$APP_NAME.app/Contents/MacOS/macdog-claude-statusline"
  chmod +x "$tmp/Applications/$APP_NAME.app/Contents/MacOS/macdog-claude-statusline"

  write_fixture_app "$tmp/Applications/$APP_NAME.app" "9.9.9" "notFound"
  expect_success env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_SFLTOOL="$tmp/sfltool" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9
  write_fixture_app "$tmp/Applications/$APP_NAME.app" "9.9.9"

  write_fixture_app "$tmp/UserApplications/$APP_NAME.app" "9.9.9"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    "$0" --version 9.9.9
  rm -rf "$tmp/UserApplications/$APP_NAME.app"

  write_fixture_app "$tmp/UserApplications/$APP_NAME.app" "9.9.9"
  ln -s "$tmp/UserApplications/$APP_NAME.app/Contents/MacOS/codex-usage" "$tmp/bin/codex-usage"
  rm -rf "$tmp/UserApplications/$APP_NAME.app"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    "$0" --version 9.9.9
  rm -rf "$tmp/UserApplications/$APP_NAME.app"
  rm -f "$tmp/bin/codex-usage"

  write_fixture_app "$tmp/UserApplications/$APP_NAME.app" "9.9.9"
  write_fixture_cache_plist "$tmp/LaunchAgents/$CACHE_PLIST_NAME" "$tmp/UserApplications/$APP_NAME.app/Contents/MacOS/codex-usage"
  rm -rf "$tmp/UserApplications/$APP_NAME.app"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    "$0" --version 9.9.9
  write_fixture_cache_plist "$tmp/LaunchAgents/$CACHE_PLIST_NAME" "$tmp/Applications/$APP_NAME.app/Contents/MacOS/codex-usage"

  mkdir -p "$tmp/Applications/$APP_NAME.app/Contents/Resources/Unexpected"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    "$0" --version 9.9.9
  rm -rf "$tmp/Applications/$APP_NAME.app/Contents/Resources/Unexpected"

  write_fixture_launchctl "$tmp/launchctl" "stale" "$tmp/UserApplications/$APP_NAME.app/Contents/MacOS/codex-usage"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9
  write_fixture_launchctl "$tmp/launchctl" "missing" "$tmp/UserApplications/$APP_NAME.app/Contents/MacOS/codex-usage"

  write_fixture_app "$tmp/dist/$APP_NAME.app" "9.9.9"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9
  rm -rf "$tmp/dist/$APP_NAME.app"

  write_fixture_app "$tmp/Desktop/$APP_NAME.app" "9.9.9"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9
  rm -rf "$tmp/Desktop/$APP_NAME.app"

  write_fixture_app "$tmp/OtherWorktree/dist/$APP_NAME.app" "9.9.9"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9
  rm -rf "$tmp/OtherWorktree/dist/$APP_NAME.app"

  write_fixture_app "$tmp/Temp/macdog-install-test/dist/$APP_NAME.app" "9.9.9"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9
  rm -rf "$tmp/Temp/macdog-install-test/dist/$APP_NAME.app"

  mkdir -p "$tmp/Volumes/$APP_NAME 9.9.9"
  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.9
  rm -rf "$tmp/Volumes/$APP_NAME 9.9.9"

  expect_failure env \
    MACDOG_RELEASE_FINAL_APPLICATIONS_DIR="$tmp/Applications" \
    MACDOG_RELEASE_FINAL_USER_APPLICATIONS_DIR="$tmp/UserApplications" \
    MACDOG_RELEASE_FINAL_DIST_DIR="$tmp/dist" \
    MACDOG_RELEASE_FINAL_VOLUMES_DIR="$tmp/Volumes" \
    MACDOG_RELEASE_FINAL_BIN_DIR="$tmp/bin" \
    MACDOG_RELEASE_FINAL_LAUNCH_AGENTS_DIR="$tmp/LaunchAgents" \
    MACDOG_RELEASE_FINAL_LAUNCHCTL="$tmp/launchctl" \
    MACDOG_RELEASE_FINAL_USER_ID=501 \
    "$0" --version 9.9.8

  echo "Release final state self-test ok"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      shift
      [[ $# -gt 0 ]] || die "--version requires a value"
      VERSION="$1"
      ;;
    --self-test)
      SELF_TEST=1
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

if [[ "$SELF_TEST" == "1" ]]; then
  run_self_test
  exit 0
fi

[[ -n "$VERSION" ]] || die "--version is required"

installed_app="$APPLICATIONS_DIR/$APP_NAME.app"
installed_plist="$installed_app/Contents/Info.plist"
installed_binary="$installed_app/Contents/MacOS/$APP_NAME"
installed_cli="$installed_app/Contents/MacOS/codex-usage"
installed_claude_bridge="$installed_app/Contents/MacOS/macdog-claude-statusline"
installed_grok_usage="$installed_app/Contents/MacOS/macdog-grok-usage"
installed_antigravity_usage="$installed_app/Contents/MacOS/macdog-antigravity-usage"
failures=()

if [[ ! -d "$installed_app" ]]; then
  failures+=("installed app missing: $installed_app")
elif [[ ! -f "$installed_plist" ]]; then
  failures+=("installed app Info.plist missing: $installed_plist")
else
  actual_version="$(plist_value "$installed_plist" CFBundleShortVersionString || true)"
  if [[ "$actual_version" != "$VERSION" ]]; then
    failures+=("installed app version mismatch: expected $VERSION, got ${actual_version:-missing}")
  fi
  validate_installed_resources "$installed_app/Contents/Resources"
fi

if [[ -d "$installed_app" ]]; then
  if [[ ! -x "$installed_binary" ]]; then
    failures+=("installed app binary is not runnable: $installed_binary")
  elif login_launch_enabled; then
    login_item_status="$(effective_login_item_status_for "$installed_binary" "$installed_app")"
    if [[ "$login_item_status" != "enabled" ]]; then
      failures+=("login item status mismatch: expected enabled because $LOGIN_LAUNCH_KEY is true, got $login_item_status")
    fi
  fi
  if [[ ! -x "$installed_cli" ]]; then
    failures+=("installed bundled CLI is not runnable: $installed_cli")
  fi
  if [[ ! -x "$installed_claude_bridge" ]]; then
    failures+=("installed Claude status line bridge is not runnable: $installed_claude_bridge")
  fi
  if [[ ! -x "$installed_grok_usage" ]]; then
    failures+=("installed Grok usage writer is not runnable: $installed_grok_usage")
  fi
  if [[ ! -x "$installed_antigravity_usage" ]]; then
    failures+=("installed Antigravity usage writer is not runnable: $installed_antigravity_usage")
  fi
fi

if [[ "$USER_APPLICATIONS_DIR" != "$APPLICATIONS_DIR" && -d "$USER_APPLICATIONS_DIR/$APP_NAME.app" ]]; then
  failures+=("duplicate user app remains: $USER_APPLICATIONS_DIR/$APP_NAME.app")
fi

if [[ -d "$DESKTOP_DIR/$APP_NAME.app" ]]; then
  failures+=("duplicate Desktop app remains: $DESKTOP_DIR/$APP_NAME.app")
fi

if [[ -d "$DIST_DIR/$APP_NAME.app" ]]; then
  failures+=("release build artifact remains: $DIST_DIR/$APP_NAME.app")
fi

while IFS= read -r worktree_root; do
  [[ -n "$worktree_root" ]] || continue
  worktree_app="$worktree_root/dist/$APP_NAME.app"
  [[ "$worktree_app" != "$DIST_DIR/$APP_NAME.app" ]] || continue
  if [[ -d "$worktree_app" ]]; then
    failures+=("other worktree build artifact remains: $worktree_app")
  fi
done < <(worktree_roots)

if [[ -d "$TEMP_ROOT" ]]; then
  while IFS= read -r temp_app; do
    failures+=("temporary MacDog app remains: $temp_app")
  done < <(/usr/bin/find "$TEMP_ROOT" -maxdepth 5 -type d -name "$APP_NAME.app" -print | /usr/bin/sort)
fi

cli_link="$BIN_DIR/codex-usage"
if [[ -L "$cli_link" ]]; then
  cli_target="$(/usr/bin/readlink "$cli_link")"
  if [[ "$cli_target" == "$USER_APPLICATIONS_DIR/$APP_NAME.app/"* ]]; then
    failures+=("stale CLI symlink points to duplicate user app: $cli_link -> $cli_target")
  elif [[ ! -x "$cli_link" ]]; then
    failures+=("CLI symlink target is not executable: $cli_link -> $cli_target")
  fi
elif [[ -e "$cli_link" ]]; then
  failures+=("CLI path exists but is not a symlink: $cli_link")
fi

cache_plist="$LAUNCH_AGENTS_DIR/$CACHE_PLIST_NAME"
if [[ -n "${MACDOG_RELEASE_FINAL_USAGE_PROVIDER_MODE:-}" ]]; then
  mode="$MACDOG_RELEASE_FINAL_USAGE_PROVIDER_MODE"
  mask="${MACDOG_RELEASE_FINAL_USAGE_ENABLED_PROVIDER_MASK:-}"
else
  mode="$(usage_provider_mode)"
  mask="$(usage_enabled_provider_mask)"
fi
if ! codex_cache_enabled "$mode" "$mask" && [[ -e "$cache_plist" ]]; then
  failures+=("disabled Codex must not keep usage cache LaunchAgent: $cache_plist")
elif [[ -f "$cache_plist" ]]; then
  cache_executable="$(plist_value "$cache_plist" ProgramArguments:0 || true)"
  validate_cache_executable "$cache_plist" "$cache_executable"
elif [[ -e "$cache_plist" ]]; then
  failures+=("usage cache LaunchAgent path exists but is not a regular plist: $cache_plist")
fi

loaded_executable="$(loaded_cache_executable || true)"
if ! codex_cache_enabled "$mode" "$mask" && [[ -n "$loaded_executable" ]]; then
  failures+=("disabled Codex must not keep loaded usage cache job: $loaded_executable")
elif [[ -n "$loaded_executable" ]]; then
  validate_cache_executable "loaded launchd job $CACHE_LABEL" "$loaded_executable"
fi

if [[ -d "$VOLUMES_DIR" ]]; then
  while IFS= read -r volume; do
    failures+=("MacDog installer volume remains mounted: $volume")
  done < <(/usr/bin/find "$VOLUMES_DIR" -maxdepth 1 -type d -name "$APP_NAME*" -print | /usr/bin/sort)
fi

if (( ${#failures[@]} > 0 )); then
  echo "error: release final state is not clean" >&2
  for failure in "${failures[@]}"; do
    echo "  - $failure" >&2
  done
  exit 1
fi

echo "Release final state ok"
