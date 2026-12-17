#!/usr/bin/env bash
# pi-key: API keys for Pi, kept out of git, the Nix store and Pi's environment.
#
#   pi-key NAME                  print the key (for Pi's "!command" credentials and extensions)
#   pi-key --set NAME            store a key: you type it, hidden
#   pi-key --import NAME FILE VAR  store VAR's value from an env file, without printing it
#   pi-key --list                names stored
#   pi-key --account             the account in use: work or personal
#
# Keys are per account: NAME-work / NAME-personal, falling back to plain NAME, so one Brave key
# can serve both. The account is $PI_ACCOUNT (the pi wrapper sets it from --work/--personal),
# else "work" under a folder listed in ~/.pi/work-dirs (one path per line, not in git), else
# "personal". macOS: the login Keychain, service "pi.NAME". Linux: ~/.config/pi/keys/NAME (0600).
set -euo pipefail

dir=${XDG_CONFIG_HOME:-$HOME/.config}/pi/keys

account() {
  if [ -n "${PI_ACCOUNT:-}" ]; then echo "$PI_ACCOUNT"; return; fi
  if [ -f "$HOME/.pi/work-dirs" ]; then
    while IFS= read -r d; do
      d=${d/#\~/$HOME}
      [ -n "$d" ] || continue
      case "$PWD/" in "${d%/}"/*) echo work; return ;; esac
    done <"$HOME/.pi/work-dirs"
  fi
  echo personal
}

get() { # NAME -> key on stdout, or fail
  if [ "$(uname)" = Darwin ]; then
    /usr/bin/security find-generic-password -s "pi.$1" -a "$USER" -w 2>/dev/null
  else
    [ -r "$dir/$1" ] && tr -d '\n' <"$dir/$1"
  fi
}

put() { # NAME VALUE(stdin)
  local v
  IFS= read -r v || true
  [ -n "$v" ] || { echo "pi-key: empty value, nothing stored" >&2; exit 1; }
  if [ "$(uname)" = Darwin ]; then
    # Through `security -i` so the value never appears in a process listing.
    printf 'add-generic-password -U -s "pi.%s" -a "%s" -w "%s"\n' "$1" "$USER" "$v" | /usr/bin/security -i >/dev/null
  else
    mkdir -p "$dir" && chmod 700 "$dir"
    (umask 077 && printf %s "$v" >"$dir/$1")
  fi
  echo "stored $1"
}

case "${1:-}" in
  --account) account ;;
  --list)
    if [ "$(uname)" = Darwin ]; then
      /usr/bin/security dump-keychain 2>/dev/null | sed -n 's/.*"svce"<blob>="pi\.\(.*\)"/\1/p' | sort -u
    else
      ls "$dir" 2>/dev/null || true
    fi ;;
  --set)
    [ -n "${2:-}" ] || { echo "usage: pi-key --set NAME" >&2; exit 2; }
    read -rsp "value for $2 (hidden): " v; echo
    printf '%s\n' "$v" | put "$2" ;;
  --import)
    [ $# -eq 4 ] || { echo "usage: pi-key --import NAME FILE VAR" >&2; exit 2; }
    v=$(sed -En "s/^[[:space:]]*(export[[:space:]]+)?$4[[:space:]]*=[[:space:]]*//p" "$3" | tail -1)
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    [ -n "$v" ] || { echo "pi-key: no $4 in $3" >&2; exit 1; }
    printf '%s\n' "$v" | put "$2" ;;
  ""|-*) sed -n '2,13s/^# \{0,1\}//p' "$0"; exit 2 ;;
  *)
    a=$(account)
    get "$1-$a" || get "$1" || { echo "pi-key: no key $1-$a or $1 (store one: pi-key --set $1-$a)" >&2; exit 1; } ;;
esac
