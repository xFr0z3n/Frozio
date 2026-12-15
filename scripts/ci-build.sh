#!/usr/bin/env bash
# Start a debug build of a branch on GitHub and wait for it, following the Mac watchdog's retries (build.yml starts the
# same build on another kind of Mac when GitHub has none free). Prints the run that finished and exits 0 only on success.
#   scripts/ci-build.sh [branch]            (default: the current branch, which must be pushed)
#   scripts/ci-build.sh --follow [branch]   only wait for the build already running
# Network hiccups while waiting are retried, not fatal.
set -uo pipefail
FOLLOW=0; [ "${1:-}" = --follow ] && { FOLLOW=1; shift; }
BRANCH="${1:-$(git rev-parse --abbrev-ref HEAD)}"
SHA="$(git rev-parse "origin/$BRANCH" 2>/dev/null || git rev-parse HEAD)"
if [ $FOLLOW = 1 ]; then
  STARTED="$(date -u -v-1H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '-1 hour' +%Y-%m-%dT%H:%M:%SZ)"
else
  STARTED="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  for _ in 1 2 3 4 5; do gh workflow run build.yml --ref "$BRANCH" -f debug=true >/dev/null && break; sleep 10; done
  echo "build of $BRANCH (${SHA:0:7}) started"
fi
LAST=""
for _ in $(seq 1 150); do   # up to 50 min: four tries and the build
  sleep 20
  RUN="$(gh run list --workflow build.yml --branch "$BRANCH" -L 1 --json databaseId,createdAt,status,conclusion,displayTitle \
    -q ".[] | select(.createdAt >= \"$STARTED\") | \"\(.databaseId)|\(.status)|\(.conclusion)|\(.displayTitle)\"" 2>/dev/null)" || continue
  [ -z "$RUN" ] && continue
  IFS='|' read -r ID STATUS CONCLUSION TITLE <<< "$RUN"
  [ "$RUN" != "$LAST" ] && echo "$ID $STATUS ${CONCLUSION:-} — $TITLE" && LAST="$RUN"
  if [ "$STATUS" = completed ]; then
    # A run cancelled because the watchdog started the next try: keep following.
    sleep 15
    NEWER="$(gh run list --workflow build.yml --branch "$BRANCH" -L 1 --json databaseId -q '.[0].databaseId' 2>/dev/null)" || continue
    [ "$NEWER" != "$ID" ] && continue
    [ "$CONCLUSION" = success ] && { echo "built: run $ID"; exit 0; }
    echo "failed: run $ID ($CONCLUSION)"; gh run view "$ID" --log-failed 2>/dev/null | grep -E "error:" | head -10 || true
    exit 1
  fi
done
echo "gave up waiting"; exit 1
