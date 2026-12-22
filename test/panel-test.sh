#!/bin/bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
shell="${OMARCHY_PATH:-/usr/share/omarchy}/shell"
if ! command -v quickshell >/dev/null || [[ ! -d "$shell/Ui" ]]; then
  echo "ok - interactive panel test skipped (requires Omarchy and Quickshell)"
  exit 0
fi

dir="$(mktemp -d)"
trap 'rm -rf -- "$dir"' EXIT
ln -s "$shell/Commons" "$shell/Ui" "$dir/"
cp "$root"/{Bridge.js,CalendarModel.js,Service.qml} "$dir/"
cp "$root/test/panel-test.qml" "$dir/shell.qml"
# Substitute only the Wayland window and expose controls to the offscreen test.
sed -e '/^  KeyboardPanel {/,/^    contentHeight: panel.fittedContentHeight/c\
  property alias scroller: timeGridRoot.scroller\
  property alias month: monthViewRoot\
  property alias editor: editorSheet\
  property alias title: titleField\
  property alias location: locationField\
  property alias actions: createActions\
  property alias startPicker: startDate\
  property alias startClock: startTime\
  property alias endClock: endTime\
  property alias preset: presetPicker\
  property alias occurrenceCount: countField\
  property alias allDayControl: allDay\
  property alias meeting: meetingField\
  property alias browser: agenda\
  property alias list: agendaList\
  property alias details: eventMenu\
  property alias confirm: confirmation\
  property alias prompt: writablePrompt\
  property alias toolbar: navigation\
  property alias sidebar: dayPanel\
  property alias shortcuts: keyCatcher\
  Item { anchors.fill: parent
' -e 's/readonly property var directService: bar .*/property var directService: null/' "$root/Panel.qml" > "$dir/CalendarPanel.qml"

# Use the real Service with a disposable helper. Fail the first write of each kind.
mkdir "$dir/helper"
cat > "$dir/helper/omarchy-calendar-helper" <<'HELPER'
#!/bin/bash
set -eu
cd "$(dirname "$0")"
case "$1" in
  create-event|update-event)
    [[ "$4" == "--request-id" && "$5" =~ ^[a-z0-9-]{1,64}$ ]] || exit 2
    if [[ "$*" == *"--title Range check "* ]]; then
      printf '%s\n' "$*" >> ranges
      echo '{"ok":true,"event":{"id":"trip","uid":"trip","start":"2026-12-16","end":"2026-12-19","allDay":true,"title":"Range check","calendarId":"work"}}'
      exit 0
    fi
    printf '%s\n' "$*" >> "$1.calls"
    if [[ ! -e "$1.id" ]]; then
      echo "$5" > "$1.id"
      echo '{"ok":false,"error":{"message":"Test failure"}}'
      exit 1
    fi
    [[ "$5" == "$(cat "$1.id")" && "$*" == *"--retry-calendar-id home"* ]] || exit 2
    echo '{"ok":true,"event":{"id":"example","uid":"example","start":"2026-12-16T23:00:00","end":"2026-12-16T23:30:00","title":"Saved","calendarId":"home"}}'
    ;;
  delete-event|remove-calendar)
    printf '%s\n' "$*" >> "$1.calls"
    sleep 0.1
    if [[ "$1" == delete-event && "$(wc -l < "$1.calls")" == 1 ]]; then
      echo '{"ok":false,"error":{"message":"Delete failed"}}'
    else
      echo '{"ok":true}'
    fi
    ;;
  snapshot)
    [[ "$*" != *"--if-changed"* ]] || echo sync >> background.calls
    exit 1
    ;;
  *) exit 1 ;;
esac
HELPER
chmod +x "$dir/helper/omarchy-calendar-helper"
if ! QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE= \
  timeout 30 quickshell -p "$dir" --no-color > "$dir/log" 2>&1 ||
  ! grep -q 'panel workflows passed' "$dir/log" || grep -Eq 'WARN scene|ERROR' "$dir/log"; then
  cat "$dir/log"
  exit 1
fi
for operation in create-event update-event; do
  [[ "$(wc -l < "$dir/helper/$operation.calls")" == 2 ]]
done
[[ $(wc -l < "$dir/helper/delete-event.calls") == 2 ]]
[[ $(grep -c -- '--calendar-id work --uid Series --rid  --scope all$' "$dir/helper/delete-event.calls") == 2 ]]
[[ $(wc -l < "$dir/helper/remove-calendar.calls") == 1 ]]
grep -q -- '--calendar-id omarchy-calendar-local-1$' "$dir/helper/remove-calendar.calls"
grep -q -- '--from 2026-12-16 --to 2026-12-19 --location Studio --description  --meeting-url  --meeting-kind none --all-day$' "$dir/helper/ranges"
grep -q -- '--from 2026-12-18 --to 2026-12-21 .*--rrule FREQ=WEEKLY;BYDAY=FR;COUNT=120 .*--all-day$' "$dir/helper/ranges"
[[ $(wc -l < "$dir/helper/ranges") == 2 ]]
[[ $(wc -l < "$dir/helper/background.calls") -ge 2 ]]
echo "ok - panel navigation, drafts, schedule and recurrence, event actions, agenda, settings, confirmed removals and a stable layout"
