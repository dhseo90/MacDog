#!/usr/bin/env bash
set -euo pipefail

MODE="uninstall"
APP_NAME="MacDog"
APP_DEST="$HOME/Applications/$APP_NAME.app"
SYSTEM_APP_DEST="/Applications/$APP_NAME.app"
CLI_DEST="$HOME/bin/codex-usage"
LAUNCH_AGENT_DIR="$HOME/Library/LaunchAgents"
CACHE_LABEL="com.dhseo.macdog.usage-cache"
GROK_CACHE_LABEL="com.dhseo.macdog.grok-usage-cache"
CLAUDE_CACHE_LABEL="com.dhseo.macdog.claude-usage-cache"
ANTIGRAVITY_CACHE_LABEL="com.dhseo.macdog.antigravity-usage-cache"
MONITOR_LABEL="com.dhseo.macdog.monitor"
CACHE_PLIST="$LAUNCH_AGENT_DIR/$CACHE_LABEL.plist"
GROK_CACHE_PLIST="$LAUNCH_AGENT_DIR/$GROK_CACHE_LABEL.plist"
CLAUDE_CACHE_PLIST="$LAUNCH_AGENT_DIR/$CLAUDE_CACHE_LABEL.plist"
ANTIGRAVITY_CACHE_PLIST="$LAUNCH_AGENT_DIR/$ANTIGRAVITY_CACHE_LABEL.plist"
MONITOR_PLIST="$LAUNCH_AGENT_DIR/$MONITOR_LABEL.plist"
APP_CACHE_DIR="$HOME/Library/Application Support/MacDog"
APP_CACHE_FILE="$APP_CACHE_DIR/usage.json"
APP_HISTORY_FILE="$APP_CACHE_DIR/usage-weekly-history.json"
APP_FIVE_HOUR_HISTORY_FILE="$APP_CACHE_DIR/usage-five-hour-history.json"
APP_RESET_WINDOW_HISTORY_FILE="$APP_CACHE_DIR/usage-reset-window-history.json"
CLAUDE_CACHE_FILE="$APP_CACHE_DIR/claude-usage.json"
CLAUDE_HISTORY_FILE="$APP_CACHE_DIR/claude-usage-history.json"
CLAUDE_LOCK_FILE="$APP_CACHE_DIR/claude-usage.lock"
GROK_CACHE_FILE="$APP_CACHE_DIR/grok-usage.json"
GROK_HISTORY_FILE="$APP_CACHE_DIR/grok-usage-history.json"
GROK_LOCK_FILE="$APP_CACHE_DIR/grok-usage.lock"
ANTIGRAVITY_CACHE_FILE="$APP_CACHE_DIR/antigravity-usage.json"
ANTIGRAVITY_HISTORY_FILE="$APP_CACHE_DIR/antigravity-usage-history.json"
ANTIGRAVITY_LOCK_FILE="$APP_CACHE_DIR/antigravity-usage.lock"
SHARED_CACHE_DIR="$HOME/Library/Group Containers/group.com.dhseo.macdog.MacDog"
SHARED_CACHE_FILE="$SHARED_CACHE_DIR/usage.json"
HELPER_LABEL="com.dhseo.macdog.helper"
HELPER_TOOL_DEST="/Library/PrivilegedHelperTools/$HELPER_LABEL"
HELPER_PLIST_DEST="/Library/LaunchDaemons/$HELPER_LABEL.plist"
UID_VALUE="$(id -u)"
WITH_HELPER=0
HELPER_ONLY=0
RESET_PREFERENCES=0

usage() {
  echo "usage: $0 [--dry-run] [--with-helper] [--helper-only] [--reset-preferences]"
}

die() {
  echo "error: $*" >&2
  exit 1
}

run_as_root() {
  if [[ "$(id -u)" == "0" ]]; then
    "$@"
  elif [[ -t 0 ]]; then
    /usr/bin/sudo "$@"
  else
    if [[ "${MACDOG_ALLOW_OSASCRIPT_ADMIN:-0}" != "1" ]]; then
      die "administrator approval requires Terminal sudo or the MacDog Settings helper button; refusing osascript approval fallback"
    fi
    local command=""
    local arg
    for arg in "$@"; do
      command+=" $(shell_quote "$arg")"
    done
    /usr/bin/osascript -e "do shell script $(apple_script_literal "${command# }") with administrator privileges"
  fi
}

run_script_as_root() {
  local script_path="$1"
  run_as_root /bin/bash "$script_path"
}

run_with_timeout() {
  local timeout_seconds="$1"
  shift

  "$@" &
  local command_pid="$!"

  (
    sleep "$timeout_seconds"
    if kill -0 "$command_pid" >/dev/null 2>&1; then
      kill "$command_pid" >/dev/null 2>&1 || true
    fi
  ) &
  local watchdog_pid="$!"

  local status=0
  wait "$command_pid" 2>/dev/null || status="$?"
  kill "$watchdog_pid" >/dev/null 2>&1 || true
  wait "$watchdog_pid" >/dev/null 2>&1 || true
  return "$status"
}

shell_quote() {
  local value="$1"
  printf "'%s'" "${value//\'/\'\\\'\'}"
}

apple_script_literal() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  printf '"%s"' "$value"
}

macdog_owns_sleep_disabled() {
  [[ "$(/usr/bin/defaults read com.dhseo.macdog.MacDog closedLidSleepDisabledByMacDog 2>/dev/null || true)" == "1" ]] || return 1
  /usr/bin/pmset -g live | /usr/bin/grep -q $'SleepDisabled\t\t1'
}

stop_running_app_for_update() {
  if macdog_owns_sleep_disabled; then
    /usr/bin/pkill -9 -x "$APP_NAME" >/dev/null 2>&1 || true
  else
    /usr/bin/pkill -x "$APP_NAME" >/dev/null 2>&1 || true
  fi
}

disable_login_item_if_possible() {
  local app_binary
  for app_binary in "$SYSTEM_APP_DEST/Contents/MacOS/$APP_NAME" "$APP_DEST/Contents/MacOS/$APP_NAME"; do
    if [[ -x "$app_binary" ]]; then
      "$app_binary" --set-login-item --enabled 0 >/dev/null 2>&1 || true
    fi
  done
}

reset_preferences_if_requested() {
  [[ "$RESET_PREFERENCES" == "1" ]] || return 0
  /usr/bin/defaults delete com.dhseo.macdog.MacDog >/dev/null 2>&1 || true
  /usr/bin/defaults delete com.dhseo.MacDog >/dev/null 2>&1 || true
}

restore_sleep_disabled_if_requested() {
  [[ "$RESET_PREFERENCES" == "1" ]] || return 0
  local app_binary
  for app_binary in "$SYSTEM_APP_DEST/Contents/MacOS/$APP_NAME" "$APP_DEST/Contents/MacOS/$APP_NAME"; do
    if [[ -x "$app_binary" ]]; then
      "$app_binary" --verify-privileged-helper-xpc-set --value 0 >/dev/null 2>&1 && return 0
    fi
  done
  return 0
}

uninstall_privileged_helper() {
  local temp_script
  temp_script="$(/usr/bin/mktemp "${TMPDIR:-/tmp}/macdog-helper-uninstall.XXXXXX")"
  cat >"$temp_script" <<SCRIPT
#!/bin/bash
set -euo pipefail

/bin/launchctl bootout system $(shell_quote "$HELPER_PLIST_DEST") >/dev/null 2>&1 || true
/bin/rm -f $(shell_quote "$HELPER_TOOL_DEST") $(shell_quote "$HELPER_PLIST_DEST")
SCRIPT
  chmod 700 "$temp_script"
  local status=0
  run_script_as_root "$temp_script" || status="$?"
  rm -f "$temp_script"
  [[ "$status" == "0" ]] || return "$status"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    uninstall) MODE="uninstall" ;;
    --dry-run|dry-run) MODE="dry-run" ;;
    --with-helper) WITH_HELPER=1 ;;
    --reset-preferences) RESET_PREFERENCES=1 ;;
    --helper-only)
      WITH_HELPER=1
      HELPER_ONLY=1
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

case "$MODE" in
  uninstall) ;;
  dry-run)
    if [[ "$HELPER_ONLY" == "1" ]]; then
      echo "MacDog helper-only uninstall dry run"
      echo "App uninstall: skipped"
      echo "CLI uninstall: skipped"
      echo "LaunchAgent changes: skipped"
      echo "Running app process: left untouched"
      echo "Privileged helper: opt-in cleanup enabled"
      echo "Would bootout system helper: $HELPER_LABEL"
      echo "Would remove helper tool: $HELPER_TOOL_DEST"
      echo "Would remove helper launch daemon: $HELPER_PLIST_DEST"
      echo "Helper uninstall status: implemented; actual run requires administrator approval"
      exit 0
    fi

    echo "MacDog uninstall dry run"
    echo "Would bootout: gui/$UID_VALUE $CACHE_PLIST"
    echo "Would bootout: gui/$UID_VALUE $GROK_CACHE_PLIST"
    echo "Would bootout: gui/$UID_VALUE $CLAUDE_CACHE_PLIST"
    echo "Would bootout: gui/$UID_VALUE $ANTIGRAVITY_CACHE_PLIST"
    echo "Would bootout: gui/$UID_VALUE $MONITOR_PLIST"
    echo "Would unregister macOS login item if app binary is present"
    echo "Would stop process: $APP_NAME"
    echo "Would remove: $CACHE_PLIST"
    echo "Would remove: $GROK_CACHE_PLIST"
    echo "Would remove: $CLAUDE_CACHE_PLIST"
    echo "Would remove: $ANTIGRAVITY_CACHE_PLIST"
    echo "Would remove: $MONITOR_PLIST"
    echo "Would remove: $CLI_DEST"
    echo "Would remove: $APP_DEST"
    echo "Would remove: $SYSTEM_APP_DEST if present"
    echo "Would remove cache file: $APP_CACHE_FILE"
    echo "Would preserve usage history file: $APP_HISTORY_FILE"
    echo "Would preserve five-hour history file: $APP_FIVE_HOUR_HISTORY_FILE"
    echo "Would preserve reset-window history file: $APP_RESET_WINDOW_HISTORY_FILE"
    echo "Would remove Claude usage cache file: $CLAUDE_CACHE_FILE"
    echo "Would preserve Claude usage history file: $CLAUDE_HISTORY_FILE"
    echo "Would remove Claude usage lock file: $CLAUDE_LOCK_FILE"
    echo "Would remove Grok usage cache file: $GROK_CACHE_FILE"
    echo "Would preserve Grok usage history file: $GROK_HISTORY_FILE"
    echo "Would remove Grok usage lock file: $GROK_LOCK_FILE"
    echo "Would remove Antigravity usage cache file: $ANTIGRAVITY_CACHE_FILE"
    echo "Would preserve Antigravity usage history file: $ANTIGRAVITY_HISTORY_FILE"
    echo "Would remove Antigravity usage lock file: $ANTIGRAVITY_LOCK_FILE"
    echo "Would preserve Claude statusLine settings; restore the previous command manually"
    echo "Would remove shared cache file: $SHARED_CACHE_FILE"
    echo "Would remove empty cache directories: $APP_CACHE_DIR, $SHARED_CACHE_DIR"
    if [[ "$RESET_PREFERENCES" == "1" ]]; then
      echo "Would reset: MacDog UserDefaults preferences"
      echo "Would restore: SleepDisabled to 0 through helper if available"
    else
      echo "Would preserve: MacDog UserDefaults preferences"
    fi
    echo "Widget extension: removed with app bundle if present"
    if [[ "$WITH_HELPER" == "1" ]]; then
      echo "Privileged helper: opt-in cleanup enabled"
      echo "Would bootout system helper: $HELPER_LABEL"
      echo "Would remove helper tool: $HELPER_TOOL_DEST"
      echo "Would remove helper launch daemon: $HELPER_PLIST_DEST"
      echo "Helper uninstall status: implemented; actual run requires administrator approval"
    else
      echo "Privileged helper: skipped; pass --with-helper for dry-run cleanup plan"
    fi
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

if [[ "$HELPER_ONLY" == "1" ]]; then
  uninstall_privileged_helper
  echo "Removed MacDog privileged helper"
  echo "Removed privileged helper: $HELPER_TOOL_DEST"
  echo "Removed LaunchDaemon: $HELPER_PLIST_DEST"
  exit 0
fi

if [[ "$WITH_HELPER" == "1" ]]; then
  uninstall_privileged_helper
fi

/bin/launchctl bootout "gui/$UID_VALUE" "$CACHE_PLIST" >/dev/null 2>&1 || true
/bin/launchctl bootout "gui/$UID_VALUE" "$GROK_CACHE_PLIST" >/dev/null 2>&1 || true
/bin/launchctl bootout "gui/$UID_VALUE" "$CLAUDE_CACHE_PLIST" >/dev/null 2>&1 || true
/bin/launchctl bootout "gui/$UID_VALUE" "$ANTIGRAVITY_CACHE_PLIST" >/dev/null 2>&1 || true
/bin/launchctl bootout "gui/$UID_VALUE" "$MONITOR_PLIST" >/dev/null 2>&1 || true
disable_login_item_if_possible
restore_sleep_disabled_if_requested
stop_running_app_for_update

rm -f "$CACHE_PLIST" "$GROK_CACHE_PLIST" "$ANTIGRAVITY_CACHE_PLIST" "$CLAUDE_CACHE_PLIST" "$MONITOR_PLIST" "$CLI_DEST" "$APP_CACHE_FILE" \
  "$CLAUDE_CACHE_FILE" "$CLAUDE_LOCK_FILE" \
  "$GROK_CACHE_FILE" "$GROK_LOCK_FILE" \
  "$ANTIGRAVITY_CACHE_FILE" "$ANTIGRAVITY_LOCK_FILE"
if ! run_with_timeout 3 rm -f "$SHARED_CACHE_FILE"; then
  echo "Warning: failed to remove shared cache file within timeout: $SHARED_CACHE_FILE" >&2
fi
rm -rf "$APP_DEST" "$SYSTEM_APP_DEST"
rmdir "$APP_CACHE_DIR" >/dev/null 2>&1 || true
run_with_timeout 3 rmdir "$SHARED_CACHE_DIR" >/dev/null 2>&1 || true
reset_preferences_if_requested

echo "Uninstalled MacDog"
echo "Claude statusLine settings were not modified; restore the previous command manually if Claude mode was connected"
if [[ "$WITH_HELPER" == "1" ]]; then
  echo "Removed privileged helper: $HELPER_TOOL_DEST"
  echo "Removed LaunchDaemon: $HELPER_PLIST_DEST"
fi
