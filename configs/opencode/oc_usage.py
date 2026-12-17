"""oc-usage: spend and limits for the OpenRouter key OpenCode is using, plus
OpenCode's own token and cache totals. The key comes from OpenCode's saved
accounts and goes only to openrouter.ai; it is never printed."""

import json
import subprocess
import sys
import urllib.request


def usd(x):
    return f"${x:,.2f}" if x is not None else "-"


def active_key():
    out = subprocess.run(["opencode", "auth", "export"], capture_output=True, text=True, check=True).stdout
    creds = [c for c in json.loads(out) if c.get("active") and "openrouter" in json.dumps(c).lower()]
    if not creds:
        sys.exit("oc-usage: no active OpenRouter account (opencode auth login openrouter)")
    c = creds[0]
    return c.get("label", "OpenRouter"), c["value"]["key"]


def main():
    days = sys.argv[1] if len(sys.argv) > 1 else "0"
    label, key = active_key()
    req = urllib.request.Request("https://openrouter.ai/api/v1/key", headers={"Authorization": f"Bearer {key}"})
    k = json.load(urllib.request.urlopen(req, timeout=20))["data"]
    req = urllib.request.Request("https://openrouter.ai/api/v1/credits", headers={"Authorization": f"Bearer {key}"})
    cr = json.load(urllib.request.urlopen(req, timeout=20))["data"]
    # OpenRouter's default key label is a masked copy of the key: don't print it.
    name = k.get("label") or ""
    name = "" if name.startswith("sk-") else f" {name}"
    print(f"OpenRouter key{name} (OpenCode account: {label})")
    print(f"  balance {usd(cr['total_credits'] - cr['total_usage'])} left of {usd(cr['total_credits'])} bought (whole account)")
    print(f"  spent   today {usd(k.get('usage_daily'))}  week {usd(k.get('usage_weekly'))}  "
          f"month {usd(k.get('usage_monthly'))}  all-time {usd(k.get('usage'))}")
    if k.get("limit") is not None:
        reset = f", resets {k['limit_reset']}" if k.get("limit_reset") else ""
        print(f"  limit   {usd(k.get('limit_remaining'))} left of {usd(k['limit'])}{reset}")
    else:
        print("  limit   none on this key (the balance above is the only cap)")
    print()
    sys.stdout.flush()
    subprocess.run(["opencode", "stats", "--days", days, "--cost", "--models"])


if __name__ == "__main__":
    main()
