#!/usr/bin/env bash

usage_provider_mode() {
  local value
  value="$(/usr/bin/defaults read "$BUNDLE_ID" usageProviderMode 2>/dev/null || true)"
  case "$value" in
    codex|grok|claude|antigravity) printf '%s' "$value" ;;
    *) printf 'codex' ;;
  esac
}

usage_enabled_provider_mask() {
  /usr/bin/defaults read "$BUNDLE_ID" usageEnabledProviderMask 2>/dev/null || true
}

# Match UsageProviderSelection.normalized and cacheAgentProviders(for:).
usage_agent_mask() {
  local mode="$1" mask="$2" visible=1
  if [[ "$mask" =~ ^[0-9]+$ ]]; then
    visible=$((10#$mask & 15))
    if (( visible == 0 )); then visible=1; fi
  elif [[ "$mode" == grok ]]; then
    visible=2
  fi
  if [[ "$mode" == claude && ! "$mask" =~ ^[0-9]+$ ]]; then
    visible=0  # legacy hidden Claude mode
  fi
  printf '%d' "$visible"
}

# Read only the job's program, arguments and interval. Never log the job environment.
usage_job_settings() {
  "$1" print "gui/$2/$3" 2>/dev/null | /usr/bin/awk '
    /^[[:space:]]*arguments = [{]$/ { args = 1; next }
    /^[[:space:]]*[}]$/ { args = 0; next }
    args { sub(/^[[:space:]]*/, ""); argv = argv "\n" $0; next }
    /^[[:space:]]*program = / { sub(/^[[:space:]]*program = /, ""); program = $0 }
    /^[[:space:]]*run interval = / { sub(/^[[:space:]]*run interval = /, ""); interval = $0 }
    END { if (program != "") print program "\n" interval argv }
  '
}

usage_plist_field() {
  /usr/bin/plutil -extract "$2" raw -expect "$3" -o - "$1" 2>/dev/null
}

verify_usage_agent() {
  local provider="$1" bit="$2" label="com.dhseo.macdog.$3" program="$app/Contents/MacOS/$4"
  shift 4
  local plist="$agents/$label.plist" job rc=0 arg index=0
  local -a args=("$program" status --write-cache "$@")
  job="$(usage_job_settings "$launchctl" "$user_id" "$label")" || rc=$?
  if [[ "$rc" != 0 && "$rc" != 113 ]]; then
    echo "$provider: launchctl print failed (exit $rc)" >&2
    return 1
  fi
  if (( (mask & bit) == 0 )); then
    if [[ -e "$plist" || -L "$plist" || "$rc" != 113 ]]; then
      echo "$provider: disabled writer still has a plist or loaded job" >&2
      return 1
    fi
    return 0
  fi
  if [[ ! -x "$program" || ! -f "$plist" ||
        "$(usage_plist_field "$plist" Label string)" != "$label" ||
        "$(usage_plist_field "$plist" RunAtLoad bool)" != true ||
        "$(usage_plist_field "$plist" StartInterval integer)" != 60 ||
        "$(usage_plist_field "$plist" ProgramArguments array)" != "${#args[@]}" ]]; then
    echo "$provider: expected installed writer and 60-second RunAtLoad plist ($label)" >&2
    return 1
  fi
  for arg in "${args[@]}"; do
    if [[ "$(usage_plist_field "$plist" "ProgramArguments.$index" string)" != "$arg" ]]; then
      echo "$provider: unexpected plist argument at index $index" >&2
      return 1
    fi
    index=$((index + 1))
  done
  if [[ "$rc" != 0 || "$job" != "$(printf '%s\n' "$program" '60 seconds' "${args[@]}")" ]]; then
    echo "$provider: expected loaded 60-second job matching the installed writer ($label)" >&2
    return 1
  fi
}

verify_usage_agents() {
  local app="$1" agents="$2" mask="$3" launchctl="$4" user_id="$5" widget="$6" result=0
  # Pass explicit one-shot arguments, including the optional Codex widget mirror.
  if [[ "$widget" == 1 ]]; then
    verify_usage_agent Codex 1 usage-cache codex-usage --mirror-cache --timeout 15 || result=1
  else
    verify_usage_agent Codex 1 usage-cache codex-usage --timeout 15 || result=1
  fi
  verify_usage_agent Grok 2 grok-usage-cache macdog-grok-usage --timeout 15 || result=1
  verify_usage_agent Claude 4 claude-usage-cache macdog-claude-statusline || result=1
  verify_usage_agent Gemini 8 antigravity-usage-cache macdog-antigravity-usage --timeout 30 || result=1
  return "$result"
}
