---
name: desktop-rebuild
description: Rebuild and switch Zeek's NixOS desktop (host "desktop" on Tailscale, flake .#desktop) from the MacBook, through the desktop's Rex server (no SSH login), in a "rebuild" Rex session where Zeek types the sudo password, then report the result. Use when asked to rebuild/apply/switch the desktop, or after a Configs change that touches nixos/ or anything the desktop host imports.
---

# Desktop rebuild

The desktop has its own checkout, `~/Documents/repos/configs` (lowercase), which is
separate from the MacBook's `~/Documents/repos/Configs`. It rebuilds from its own
working tree, so changes made on the MacBook aren't there until they're pushed and pulled.
Its weekly auto-upgrade (Sun 20:00, nixos/dk.nix) builds from that same path.

Reach it through its Rex login server, which runs as ezekiel and needs no SSH login.
The CLI needs the full tailnet name and port:

```sh
D="$(tailscale status --json | python3 -c 'import json,sys;print([p["DNSName"] for p in json.load(sys.stdin)["Peer"].values() if p["HostName"]=="nixos"][0].rstrip("."))'):7297"
rex -S "$D" ls    # should list sessions
```

Plain `rex -S desktop` fails, because the TLS certificate is for the full name.
Run every desktop command as `rex -S "$D" run -s rebuild ...` in a session named
`rebuild`. Create it once with `rex -S "$D" new rebuild` if `ls` doesn't show it.

1. Compare the two checkouts:

   ```sh
   rex -S "$D" run -s rebuild --keep-open --wait -c /home/ezekiel/Documents/repos/configs -- \
     sh -c 'git fetch -q; git status -sb; git log --oneline -1'
   ```

   It prints the block ID. Read that block with `rex -S "$D" capture -s rebuild -b BLOCK`,
   then close it. Do the same `git status -sb` and `git log --oneline -1` locally in
   ~/Documents/repos/Configs.
   Tell Zeek in a line or two: which commit each side is on, uncommitted changes on
   either side, and whether the change they want is actually on the desktop yet.
2. If it isn't, ask Zeek how to get it there. Never commit, push, pull, stash or
   reset on either machine without being asked. The usual way: commit and push on the
   MacBook, then `git pull --ff-only` on the desktop. Uncommitted edits on the desktop
   (often nixos/dk.nix) are Zeek's; leave them alone.
3. Start the rebuild with `scripts/desktop-rebuild.sh` from the desktop's checkout, in a
   local pane below so Zeek sees it. The pane connects by SSH because a desktop session
   can't be shown inside a local pane. It asks for the desktop's sudo password (there's
   no Touch ID there), then runs nixos-rebuild as its own systemd job and follows that
   job's log.
   - Why a separate job: a rebuild that updates Rex restarts the Rex server, which would
     kill a rebuild running inside a Rex session halfway through the switch.
   - Why it sets a throwaway git config: root builds ezekiel-owned repos (configs, and
     ai-stack and evidence through getFlake). git refuses another user's repo, and Nix
     ignores GIT_CONFIG_* variables. nixos/dk.nix also allows these repos for good.

   ```sh
   rex split -s "$REX_SESSION" -b "$REX_BLOCK" --split=below --ratio 45 --keep-open -- \
     ssh -t desktop 'sh ~/Documents/repos/configs/scripts/desktop-rebuild.sh'
   ```

   Tell Zeek: "desktop rebuild below: touch the sensor on the Mac (Secretive), or type the desktop password."
4. Wait: `rex wait -s "$REX_SESSION" BLOCK --for 60m` (it waits; no timeout needed), then read
   `rex capture -s "$REX_SESSION" -b BLOCK | tail -20`. The script ends with
   `== RESULT: success ==` or the failure.
5. On failure, find the cause before trying again:
   - `journalctl -u nixos-rebuild-switch-to-configuration` shows what the switch did.
   - `systemctl --failed` shows which services failed.
   - Exit 4 means the system switched but a service failed.
   - home-manager-ezekiel failing with 127 means an activation script ran a command
     that isn't on its small PATH.
   Read these through the `rex -S "$D" run --wait` pattern. Report the actual error
   lines. Name what needs restarting. Don't reboot unless Zeek asks.
6. Close the pane with `rex block close -s "$REX_SESSION" BLOCK` once Zeek has seen the result.

If nothing reaches the desktop, check `tailscale status` first. If it's expired, Zeek
runs `tailscale up` on the MacBook. Tailscale SSH may also ask Zeek for a browser check.
