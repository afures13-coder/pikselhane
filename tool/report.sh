#!/usr/bin/env bash
# Derleme başarısız olursa günlüğün özetini bir GitHub "issue" olarak açar.
JOB="$1"
LOG="ci.log"
[ -f "$LOG" ] || echo "(günlük yok)" > "$LOG"
{
  echo "**Derleme hatası: $JOB** (çalışma #${GITHUB_RUN_NUMBER}, commit ${GITHUB_SHA:0:7})"
  echo
  echo '```'
  grep -nE "error|Error|ERROR|FAILED|Exception|failed|isn't defined|undefined" "$LOG" | grep -v "^.*info •" | head -150
  echo '```'
  echo
  echo '<details><summary>Son 200 satır</summary>'
  echo
  echo '```'
  tail -200 "$LOG"
  echo '```'
  echo '</details>'
} > body.md
head -c 60000 body.md > body2.md
gh issue create --repo "$GITHUB_REPOSITORY" --title "CI: $JOB hatası #${GITHUB_RUN_NUMBER}" --body-file body2.md || true
