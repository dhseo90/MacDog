#!/usr/bin/env bash

# Used only inside verifier self-tests. The saved job is separate from the plist
# so a stale launchd registration can be tested without touching the user domain.
write_fixture_launchctl() {
  cat >"$1" <<'SCRIPT'
#!/usr/bin/env bash
set -eu
[[ "$1" == print && "$2" == gui/*/com.dhseo.macdog.* ]] || exit 64
job="$(dirname "$0")/${2##*/}.job"
[[ -f "$job" ]] || exit 113
cat "$job"
SCRIPT
  chmod +x "$1"
}

write_fixture_agent() {
  local dir="$1" label="com.dhseo.macdog.$2" program="$3" arg
  local plist="$dir/LaunchAgents/$label.plist"
  shift 3
  mkdir -p "$dir/LaunchAgents"
  /usr/bin/plutil -create xml1 "$plist"
  /usr/bin/plutil -insert Label -string "$label" "$plist"
  /usr/bin/plutil -insert RunAtLoad -bool YES "$plist"
  /usr/bin/plutil -insert StartInterval -integer 60 "$plist"
  /usr/bin/plutil -insert ProgramArguments -json '[]' "$plist"
  for arg in "$program" status --write-cache "$@"; do
    /usr/bin/plutil -insert ProgramArguments -string "$arg" -append "$plist"
  done
  {
    printf 'program = %s\narguments = {\n' "$program"
    printf '\t%s\n' "$program" status --write-cache "$@"
    printf '}\nstate = not running\nrun interval = 60 seconds\n'
  } >"$dir/$label.job"
}
