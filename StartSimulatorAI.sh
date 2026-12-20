#!/bin/zsh
# Simulator only. No login item or system-level installation.
set -eu
case "${PLATFORM_NAME:-}:${EFFECTIVE_PLATFORM_NAME:-}:${SDK_NAME:-}" in
  *iphonesimulator*) ;;
  *) exit 0 ;;
esac
umask 077
logdir="${TMPDIR:-/tmp}/Knomi1-$UID"
mkdir -p "$logdir"
exec >>"$logdir/launcher.log" 2>&1
print "Run: $(date) · $0"
label=local.knomi1.simulator.model
url=http://127.0.0.1:17864/health
ready() { /usr/bin/curl --noproxy '*' -fs --max-time 2 "$url" >/dev/null; }
if ready; then print "Model already ready"; exit 0; fi
server="${0:A:h}/StartKnomi.command"
if /bin/launchctl print "gui/$UID/$label" >/dev/null 2>&1; then
  /bin/launchctl kickstart "gui/$UID/$label" || true
else
  /bin/launchctl submit -l "$label" -o "$logdir/model.log" -e "$logdir/model-error.log" -- /bin/zsh "$server" || print "Session service unavailable"
fi
for n in {1..35}; do
  if ready; then print "Model ready"; exit 0; fi
  if [[ "$n" == 4 ]] && ! /usr/bin/curl --noproxy '*' -s --max-time 2 "$url" >/dev/null; then
    print "Starting standalone model"
    /usr/bin/python3 - "$server" "$logdir" <<'PYTHON'
import os,sys,subprocess
env={k:os.environ[k] for k in ('HOME','TMPDIR','USER') if k in os.environ}
env['PATH']='/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin'
with open(sys.argv[2]+'/standalone.log','ab') as log:
    subprocess.Popen(['/bin/zsh',sys.argv[1]],env=env,stdin=subprocess.DEVNULL,stdout=log,stderr=log,start_new_session=True,close_fds=True)
PYTHON
  fi
  /bin/sleep 1
done
print "Model failed to start. Check $logdir/model-error.log"
exit 1
