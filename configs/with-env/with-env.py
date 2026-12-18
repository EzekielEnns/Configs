"""with-env: run a command with a .env file's variables, without showing their values.

    with-env [FILE] -- CMD [ARGS...]     run CMD with FILE's variables set (FILE defaults to .env)
    with-env [FILE] <<'SH'               or run a bash script read from stdin
    ...
    SH

Bash itself loads the file (set -a; . FILE), so quoting and ${VAR} work as usual. Every value
the file sets that is 6 characters or longer is replaced with [hidden] wherever it shows up
in the command's output, so an agent can use the keys without seeing them. Values that are
transformed before printing (base64, URL-encoded) aren't caught: don't print them.
The exit status is the command's.
"""
import os
import subprocess
import sys
import threading

MIN_LEN = 6


def load(path):
    """The variables FILE sets or changes, as bash reads them (compared with bash before it)."""
    out = subprocess.run(
        ["bash", "-c", 'env -0; printf "\\1"; set -a; . "$0" >/dev/null 2>&1 || exit 3; set +a; env -0', path],
        capture_output=True,
    )
    if out.returncode != 0 or b"\1" not in out.stdout:
        sys.exit(f"with-env: couldn't load {path}")
    before, after = (parse_env(part) for part in out.stdout.split(b"\1", 1))
    return {k: v for k, v in after.items() if before.get(k) != v}


def parse_env(raw):
    env = {}
    for item in raw.split(b"\0"):
        if b"=" in item:
            k, v = item.split(b"=", 1)
            env[k.decode(errors="replace")] = v.decode(errors="replace")
    return env


def pump(src, dst, secrets):
    for line in iter(src.readline, b""):
        for s in secrets:
            line = line.replace(s, b"[hidden]")
        dst.write(line)
        dst.flush()


def main():
    args = sys.argv[1:]
    if args and args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    path = ".env"
    if args and args[0] != "--":
        path, args = args[0], args[1:]
    if args and args[0] == "--":
        args = args[1:]
    if not os.path.isfile(path):
        sys.exit(f"with-env: no file {path}")
    if args:
        cmd, stdin = args, None
    elif not sys.stdin.isatty():
        cmd, stdin = ["bash", "-c", sys.stdin.read()], subprocess.DEVNULL
    else:
        sys.exit("with-env: give a command after --, or a script on stdin")

    loaded = load(path)
    env = dict(os.environ)
    secrets = set()
    for k, v in loaded.items():
        env[k] = v
        if len(v) >= MIN_LEN:
            secrets.add(v.encode())
    ordered = sorted(secrets, key=len, reverse=True)  # a value inside a longer one goes after it

    proc = subprocess.Popen(cmd, env=env, stdin=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    threads = [
        threading.Thread(target=pump, args=(proc.stdout, sys.stdout.buffer, ordered)),
        threading.Thread(target=pump, args=(proc.stderr, sys.stderr.buffer, ordered)),
    ]
    for t in threads:
        t.start()
    code = proc.wait()
    for t in threads:
        t.join()
    return code


if __name__ == "__main__":
    sys.exit(main())
