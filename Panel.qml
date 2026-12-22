import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CalendarModel.js" as Model
import "Bridge.js" as Bridge

Panel {
  id: root
  moduleName: "sirwizardlizard.calendar"
  ipcTarget: "omarchy.clock"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property var directService: bar && bar.shell ? bar.shell.serviceFor(root.moduleName) : null
  property var bridgedService: null
  readonly property var calendarService: directService || bridgedService

  property date today: new Date()
  readonly property string todayKey: Model.keyForDate(today)
  property int viewYear: today.getFullYear()
  property int viewMonth: today.getMonth()
  property string selectedKey: todayKey
  property string createDateKey: todayKey
  property string viewMode: "month"
  property bool creatingEvent: false
  property string draftBaseline: ""
  property string draftRequestId: ""
  property var attemptedCalendars: []
  property bool savePending: false
  readonly property bool saveBusy: savePending || !!(calendarService && calendarService.savingEvent)
  readonly property bool writeBusy: saveBusy || !!(calendarService && calendarService.removing)
  readonly property bool canCreate: !!calendarService && selectedWritableCalendarId() !== ""
  readonly property bool hasDraft: draftBaseline !== ""
  readonly property bool saveFailed: hasDraft && !savePending && draftRequestId !== ""
  property var editingEvent: null
  property bool showingSetup: false
  property bool showingSettings: false
  property string createError: ""
  property string setupError: ""
  property string setupKind: "caldav"
  property string setupName: "Calendar"
  property string setupUrl: ""
  property string setupUser: ""
  property string setupPassword: ""
  readonly property string settingsError: draftCustomWeekEndHour <= draftCustomWeekStartHour
    ? "Week hours must end after they start." : draftCustomDayEndHour <= draftCustomDayStartHour
    ? "Day hours must end after they start." : ""
  property string settingsBaseline: ""
  property bool hoursExpanded: false
  readonly property bool settingsChanged: showingSettings && settingsSignature() !== settingsBaseline
  property bool appliedDefaultView: false
  property string createCalendarId: ""
  property string createStartTime: "09:00"
  property string createEndTime: "10:00"
  property string createThroughKey: ""
  property string createEndKey: ""
  property int initialMinutes: 60
  property bool endAdjusted: false
  property string automaticEnd: ""
  property bool repeatOpen: false
  property bool customRepeat: false
  property bool locationOpen: false
  property bool meetingOpen: false
  property bool validateDraft: false
  readonly property bool draftChanged: hasDraft && (saveFailed || draftSignature() !== draftBaseline)
  readonly property var preview: Model.recurrencePreview(createDateKey, createRecurrence)
  readonly property string firstKey: preview.first || createDateKey
  readonly property int seriesShift: Model.daysBetween(createDateKey, firstKey)
  readonly property var timing: creatingEvent && !createAllDay ? draftTiming() : null
  readonly property string scheduleError: {
    if (createAllDay) return createThroughKey < createDateKey ? "Through must be on or after the start date." : ""
    if (timing) return ""
    if (createEndKey && createEndKey < createDateKey) return "Choose an end date on or after the start date."
    if (createStartTime === createEndTime) return "Choose a later end time or a different end date."
    return "Enter valid local times, such as 2:15 PM or 14:15."
  }
  readonly property string repeatError: {
    if (createRecurrence.freq === "never") return ""
    if (!intervalField.valid) return "Enter an interval from 1 to 30."
    if (createRecurrence.end === "count" && !countField.valid) return "Enter a count from 1 to 730."
    if (!preview.first) return "That date never occurs. Choose another day."
    if (!preview.dates.length) return "Choose an end date on or after " + Model.formatDateKey(preview.first) + "."
    return ""
  }
  readonly property bool invalidMeeting: createMeetingUrl.trim() !== "" && !Model.meetingFromText(createMeetingUrl).url
  property bool createAllDay: false
  property string createMeetingUrl: ""
  property var createRecurrence: Model.defaultRecurrence(todayKey)
  property string editScope: "this"
  readonly property bool editingSeries: !!editingEvent && editScope === "all" && eventIsRecurring(editingEvent)
  property var contextEvent: null
  property date now: new Date()
  property string draftTimeFormat: "12h"
  property string draftWeekStartDay: "1"
  property string draftDefaultView: "month"
  property bool draftShowWeekNumbers: true
  property int draftCustomWeekStartHour: 8
  property int draftCustomWeekEndHour: 18
  property int draftCustomDayStartHour: 0
  property int draftCustomDayEndHour: 24
  property string draftDefaultCalendarId: ""
  property string draftReminderMinutes: "10"
  property var draftCalendarNames: ({})
  property var draftCalendarColors: ({})
  property bool draggingTimeSelection: false
  property string dragDayKey: ""
  property real dragStartHour: 0
  property real dragEndHour: 0
  readonly property string weekStartSetting: String(setting("weekStartDay", 1))
  readonly property int weekStart: Model.normalizedWeekStart(weekStartSetting, Qt.locale().firstDayOfWeek)
  readonly property string timeFormat: setting("timeFormat", "12h") === "24h" ? "24h" : "12h"
  readonly property string defaultView: validChoice(setting("defaultView", "month"), ["month", "week", "work-week", "day"], "month")
  readonly property bool showWeekNumbers: setting("showWeekNumbers", true) !== false
  readonly property bool showDayPanel: Model.sidebarEnabled(setting("showDayPanel", true))
  readonly property bool needsEdsInstall: calendarService && calendarService.errorCode === "eds-bindings-missing"
  readonly property bool edsLoading: calendarService && calendarService.errorCode === "eds-starting"
  readonly property bool edsStuck: calendarService && calendarService.errorCode === "eds-stuck"
  readonly property bool compactEds: !showingSettings && !!needsEdsInstall
  property string dismissedNotice: ""
  readonly property string notice: {
    if (!calendarService || calendarService.status !== "error" || needsEdsInstall) return ""
    var message = calendarService.errorMessage
    return (saveFailed && message === createError) || message === dismissedNotice ? "" : message
  }
  // Drives the panel width and the day panel together, so toggling it resizes in one motion.
  property real sidebarShare: showDayPanel ? 1 : 0
  Behavior on sidebarShare {
    enabled: root.opened
    NumberAnimation { duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  }
  // Every view, form and message shares the month's frame, so none of them resizes the panel.
  readonly property real frameWidth: Style.space(compactEds ? 640 : 860 + 220 * sidebarShare)
  readonly property real frameHeight: compactEds ? calendarColumn.implicitHeight
    : calendarScroll.anchors.topMargin + monthViewRoot.implicitHeight
  // First matching line shows in the editor's reserved status row.
  readonly property string draftProblem: createError
    || (scheduleError && (validateDraft || (!startTime.editing && !endTime.editing)) ? scheduleError : "")
    || repeatError
    || (meetingOpen && invalidMeeting && (validateDraft || !meetingField.activeFocus) ? "Paste a Zoom, Google Meet, or Teams link." : "")
  readonly property int customWeekStartHour: clampedHour(setting("customWeekStartHour", 8), 8)
  readonly property int customWeekEndHour: clampedEndHour(setting("customWeekEndHour", 18), 18, customWeekStartHour)
  readonly property int customDayStartHour: clampedHour(setting("customDayStartHour", 0), 0)
  readonly property int customDayEndHour: clampedEndHour(setting("customDayEndHour", 24), 24, customDayStartHour)
  readonly property int weekStartHour: customWeekStartHour
  readonly property int weekEndHour: customWeekEndHour
  readonly property int workWeekStartHour: weekStartHour
  readonly property int workWeekEndHour: weekEndHour
  readonly property int dayStartHour: customDayStartHour
  readonly property int dayEndHour: customDayEndHour
  readonly property int fixedEventDurationMinutes: 60
  readonly property string defaultCalendarId: String(setting("defaultCalendarId", ""))
  readonly property int reminderMinutes: Model.normalizedReminderMinutes(setting("reminderMinutes", 10))
  readonly property var calendarNames: setting("calendarNames", {})
  readonly property var calendarColors: setting("calendarColors", {})
  readonly property var calendarColorPalette: Model.DEFAULT_CALENDAR_COLORS
  readonly property var eventGroups: calendarService ? calendarService.eventsByDay : ({})
  readonly property int chipFontSize: Math.max(9, Style.font.caption - 1)
  readonly property int chipLeftInset: Style.space(6)
  readonly property int chipRightInset: Style.space(3)
  readonly property var selectedEvents: Model.eventsForDay(eventGroups, selectedKey)
  readonly property var viewDays: Model.daysForView(selectedKey, viewMode, weekStart)
  readonly property string provider: setting("provider", "evolution-data-server")
  readonly property string headline: viewMode === "month"
    ? Qt.formatDate(new Date(viewYear, viewMonth, 1), "MMMM yyyy")
    : viewMode === "day" ? Qt.formatDate(Model.dateFromKey(selectedKey), "ddd, MMM d, yyyy")
    : Model.viewTitle(selectedKey, viewMode, weekStart)

  readonly property color surface: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 1)
  readonly property color secondaryText: Model.contrastingForeground(surface, Commons.Color.muted, Commons.Color.foreground)

  function ink(fill) {
    return Model.contrastingForeground(fill, Commons.Color.foreground, surface)
  }

  function open() {
    if (!appliedDefaultView) {
      viewMode = defaultView
      appliedDefaultView = true
    }
    root.now = new Date()
    root.today = new Date()
    // An unfinished draft stays beside the day it was started on.
    if (!root.draftChanged) root.showToday()
    if (calendarService) calendarService.setReminderMinutes(root.reminderMinutes, root.timeFormat)
    refresh(!!(calendarService && calendarService.status !== "ready"))
    dismissedNotice = ""
    root.controller.show()
    timeGridRoot.showRelevantHours()
  }

  function close() {
    writablePrompt.close()
    confirmation.close()
    eventMenu.close()
    agenda.close()
    root.controller.hide()
  }

  function toggle() { root.opened ? root.close() : root.open() }

  function closeForPopoutSwitch() {
    root.popoutSwitchClosing = true
    close()
    Qt.callLater(function() { root.popoutSwitchClosing = false })
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]
    root.settings = entry
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function clampedHour(value, fallback) {
    var parsed = parseInt(value, 10)
    return isNaN(parsed) ? fallback : Math.max(0, Math.min(23, parsed))
  }

  function clampedEndHour(value, fallback, startHour) {
    var parsed = parseInt(value, 10)
    if (isNaN(parsed)) parsed = fallback
    parsed = Math.max(1, Math.min(24, parsed))
    return Math.max(startHour + 1, parsed)
  }

  function validChoice(value, choices, fallback) {
    var stringValue = String(value || "")
    return choices.indexOf(stringValue) === -1 ? fallback : stringValue
  }

  function activeRange() {
    return viewMode === "month"
      ? Model.monthRange(viewYear, viewMonth, weekStart)
      : Model.viewRange(selectedKey, viewMode, weekStart)
  }

  function refresh(forceSync) {
    root.today = new Date()
    if (!root.selectedKey) root.selectedKey = root.todayKey
    if (viewMode === "work-week") {
      selectedKey = Model.workWeekSelection(selectedKey, weekStart)
      var selected = Model.dateFromKey(selectedKey)
      viewYear = selected.getFullYear()
      viewMonth = selected.getMonth()
    }
    var range = activeRange()
    if (calendarService) calendarService.snapshot(range.start, range.end, provider, forceSync === true)
  }

  function movePeriod(delta) {
    if (viewMode === "month") {
      var next = Model.stepMonth(viewYear, viewMonth, delta)
      viewYear = next.year
      viewMonth = next.month
      var day = Math.min(parseInt(selectedKey.split("-")[2], 10) || 1, new Date(next.year, next.month + 1, 0).getDate())
      selectedKey = Model.dateKey(next.year, next.month, day)
    } else {
      var selected = Model.dateFromKey(selectedKey, today)
      var step = viewMode === "day" ? delta : delta * 7
      selected.setDate(selected.getDate() + step)
      selectedKey = Model.keyForDate(selected)
      viewYear = selected.getFullYear()
      viewMonth = selected.getMonth()
    }
    refresh()
  }

  function showToday() {
    viewYear = today.getFullYear()
    viewMonth = today.getMonth()
    selectedKey = todayKey
  }

  function goToToday() {
    showToday()
    refresh()
    timeGridRoot.showRelevantHours()
  }

  function setView(mode) {
    var changed = viewMode !== mode
    viewMode = mode
    hideEditor()
    showingSetup = false
    showingSettings = false
    refresh()
    if (changed) timeGridRoot.showRelevantHours()
  }

  function openDay(key) {
    if (eventMenu.opened) {
      closeEventMenu()
      return
    }
    selectedKey = key
    setView("day")
  }

  function dayKey(date) { return Model.keyForDate(date) }

  function weekdayLabel(weekday) {
    return String(Qt.locale().dayName(weekday, Locale.ShortFormat)).replace(/\.$/, "").toUpperCase()
  }

  function startCreatingEvent() {
    startCreatingEventAt(selectedKey, 9, 9 + fixedEventDurationMinutes / 60)
  }

  function timeText(hour, format) {
    var effectiveFormat = format || root.timeFormat
    var totalMinutes = Math.max(0, Math.min(24 * 60, Math.round(hour * 60)))
    var hours = Math.floor(totalMinutes / 60)
    var minutes = totalMinutes % 60
    return Model.formatClockTime(hours, minutes, effectiveFormat)
  }

  function startCreatingEventAt(dayKey, startHour, endHour) {
    if (!canStartDraft()) return
    if (!canCreate) {
      writablePrompt.open()
      return
    }
    var first = Math.min(startHour, endHour)
    var last = Math.max(startHour, endHour)
    if (last <= first) last = first + fixedEventDurationMinutes / 60
    selectedKey = dayKey
    startDraft(null, "all", dayKey, slotValueFromHour(first), slotValueFromHour(last > 24 ? last - 24 : last))
  }

  function beginTimeSelection(dayKey, hour) {
    if (eventMenu.opened) {
      root.closeEventMenu()
      return
    }
    if (writeBusy) return
    if (!canCreate && !hasDraft) {
      writablePrompt.open()
      return
    }
    root.draggingTimeSelection = true
    root.dragDayKey = dayKey
    root.dragStartHour = hour
    root.dragEndHour = hour + root.fixedEventDurationMinutes / 60
  }

  function updateTimeSelection(hour) {
    if (!root.draggingTimeSelection) return
    root.dragEndHour = hour
  }

  function finishTimeSelection() {
    if (!root.draggingTimeSelection) return
    var dayKey = root.dragDayKey
    var startHour = root.dragStartHour
    var endHour = root.dragEndHour
    root.draggingTimeSelection = false
    root.dragDayKey = ""
    root.startCreatingEventAt(dayKey, startHour, endHour)
  }

  function startSetup() {
    setupError = ""
    setupKind = "caldav"
    setupName = "Calendar"
    setupUrl = ""
    setupUser = ""
    setupPassword = ""
    showingSetup = true
    Qt.callLater(function() { if (root.showingSetup) preferences.showItem(preferences.setupItem) })
  }

  function cancelSetup() {
    showingSetup = false
    setupError = ""
    setupName = "Calendar"
    setupUrl = ""
    setupUser = ""
    setupPassword = ""
  }

  function startSettings() {
    hideEditor()
    cancelSetup()
    setupKind = "caldav"
    loadSettingsDraft()
    settingsBaseline = settingsSignature()
    hoursExpanded = false
    showingSettings = true
    preferences.toTop()
    preferences.forceActiveFocus()
  }

  function settingsSignature() {
    return JSON.stringify([draftTimeFormat, draftWeekStartDay, draftDefaultView, draftShowWeekNumbers,
      draftCustomWeekStartHour, draftCustomWeekEndHour, draftCustomDayStartHour, draftCustomDayEndHour,
      draftDefaultCalendarId, draftReminderMinutes, draftCalendarNames, draftCalendarColors])
  }

  function requestCancelSettings() {
    if (!settingsChanged) return cancelSettings()
    confirmation.ask("Discard changes", "Calendar settings", "Your unsaved preferences will be lost.", root.cancelSettings, true)
  }

  function cancelSettings() {
    cancelSetup()
    showingSettings = false
    Qt.callLater(function() {
      if (keyCatcher && !root.showingSettings && !root.creatingEvent) keyCatcher.forceActiveFocus()
    })
  }

  function toggleSettings() {
    if (showingSettings) requestCancelSettings()
    else startSettings()
  }

  function toggleDayPanel() {
    persistSettings({ showDayPanel: !root.showDayPanel })
  }

  function saveSettings() {
    if (!settingsChanged || settingsError) return
    persistSettings({
      timeFormat: draftTimeFormat,
      weekStartDay: parseInt(draftWeekStartDay, 10),
      defaultView: draftDefaultView,
      showWeekNumbers: draftShowWeekNumbers,
      customWeekStartHour: draftCustomWeekStartHour,
      customWeekEndHour: draftCustomWeekEndHour,
      customDayStartHour: draftCustomDayStartHour,
      customDayEndHour: draftCustomDayEndHour,
      defaultCalendarId: draftDefaultCalendarId,
      reminderMinutes: parseInt(draftReminderMinutes, 10),
      calendarNames: draftCalendarNames,
      calendarColors: draftCalendarColors
    })
    if (calendarService) {
      calendarService.setReminderMinutes(parseInt(draftReminderMinutes, 10), draftTimeFormat)
      calendarService.updateCalendars(root.calendarAppearanceEntries(), draftCalendarNames, draftCalendarColors)
    }
    appliedDefaultView = false
    cancelSettings()
    refresh()
  }

  function loadSettingsDraft() {
    draftTimeFormat = timeFormat
    draftWeekStartDay = weekStartSetting === "0" || weekStartSetting === "1" ? weekStartSetting : String(weekStart)
    draftDefaultView = defaultView
    draftShowWeekNumbers = showWeekNumbers
    draftCustomWeekStartHour = customWeekStartHour
    draftCustomWeekEndHour = customWeekEndHour
    draftCustomDayStartHour = customDayStartHour
    draftCustomDayEndHour = customDayEndHour
    draftDefaultCalendarId = defaultCalendarId
    draftReminderMinutes = String(reminderMinutes)
    draftCalendarNames = root.loadedCalendarNames()
    draftCalendarColors = root.loadedCalendarColors()
  }

  function restoreSettingsDefaults() {
    draftTimeFormat = "12h"
    draftWeekStartDay = "1"
    draftDefaultView = "month"
    draftShowWeekNumbers = true
    draftCustomWeekStartHour = 8
    draftCustomWeekEndHour = 18
    draftCustomDayStartHour = 0
    draftCustomDayEndHour = 24
    draftDefaultCalendarId = ""
    draftReminderMinutes = "10"
    draftCalendarNames = ({})
    draftCalendarColors = ({})
  }

  function pad2(value) {
    return (value < 10 ? "0" : "") + String(value)
  }

  function slotValueFromMinutes(totalMinutes, snap) {
    var minutes = Math.max(0, Math.min(24 * 60, Number(totalMinutes) || 0))
    if (snap !== false) minutes = Math.round(minutes / 30) * 30
    var hours = Math.floor(minutes / 60)
    var rest = Math.round(minutes % 60)
    if (hours >= 24) return "24:00"
    return pad2(hours) + ":" + pad2(rest)
  }

  function slotValueFromHour(hour) {
    return slotValueFromMinutes(hour * 60)
  }

  function slotValueFromIso(iso) {
    var parsed = Date.parse(String(iso || ""))
    if (isNaN(parsed)) return "09:00"
    var date = new Date(parsed)
    return slotValueFromMinutes(date.getHours() * 60 + date.getMinutes(), false)
  }

  function hourChoices(include24, format) {
    var result = []
    var last = include24 ? 24 : 23
    for (var hour = 0; hour <= last; hour++) result.push({ value: String(hour), label: timeText(hour, format || root.timeFormat) })
    return result
  }

  function loadedCalendarNames() {
    return Model.copyMap(calendarNames)
  }

  function loadedCalendarColors() {
    return Model.copyMap(calendarColors)
  }

  function setDraftCalendarName(calendarId, name) {
    var next = Model.copyMap(draftCalendarNames)
    next[calendarId] = name
    draftCalendarNames = next
  }

  function setDraftCalendarColor(calendarId, color) {
    var next = Model.copyMap(draftCalendarColors)
    next[calendarId] = color
    draftCalendarColors = next
  }

  function calendarAppearanceEntries() {
    var result = []
    if (!calendarService) return result
    for (var i = 0; i < calendarService.calendars.length; i++) {
      var calendar = calendarService.calendars[i]
      if (!calendar) continue
      result.push({
        id: calendar.id,
        name: Model.calendarDisplayName(calendar, draftCalendarNames),
        color: Model.calendarDisplayColor(calendar, draftCalendarColors, i)
      })
    }
    return result
  }

  function eventColor(event) {
    if (!event) return Commons.Color.accent
    var calendar = calendarService ? calendarService.calendarById(event.calendarId) : null
    var index = 0
    if (calendarService) {
      for (var i = 0; i < calendarService.calendars.length; i++) {
        if (calendarService.calendars[i] && calendarService.calendars[i].id === event.calendarId) index = i
      }
    }
    return Model.calendarDisplayColor(calendar || { id: event.calendarId, color: event.calendarColor }, calendarColors, index)
  }

  function eventCalendarName(event) {
    if (!event) return ""
    var calendar = calendarService ? calendarService.calendarById(event.calendarId) : null
    return Model.calendarDisplayName(calendar || { id: event.calendarId, name: event.calendarName }, calendarNames)
  }

  function eventTimeRange(event) {
    if (!event) return ""
    if (event.allDay) return "All day"
    var start = Model.formatTime(event.start, false, root.timeFormat)
    var end = Model.formatTime(event.end, false, root.timeFormat)
    if (!end || end === start) return start
    return start + " – " + end
  }

  function eventTooltip(event) {
    if (!event) return ""
    var lines = [event.title || "(No title)", root.eventTimeRange(event)]
    var calendarName = root.eventCalendarName(event)
    if (calendarName) lines.push(calendarName)
    if (Model.eventIsCancelled(event)) lines.splice(1, 0, "Cancelled")
    if (event.location) lines.push(event.location)
    if (event.meetingUrl) lines.push("Join " + Model.meetingProviderLabel(event.meetingProvider))
    return Model.plainDisplay(lines.join("\n"), 600)
  }

  function joinEvent(event) {
    var url = Model.eventMeeting(event).url
    if (url) Quickshell.execDetached(["xdg-open", url])
  }

  function eventIsRecurring(event) {
    return !!(event && (event.recurring === true || event.rid))
  }

  function eventIsReadonly(event) {
    if (!event) return false
    var calendar = calendarService ? calendarService.calendarById(event.calendarId) : null
    return event.provider === "webcal" || Model.readOnlyCalendar(calendar)
  }

  function handleEventClick(event, mouse, item) {
    if (!event || event.status === "saving") return
    if (eventMenu.opened) {
      root.closeEventMenu()
      return
    }
    if (mouse && mouse.button === Qt.RightButton) {
      root.openEventMenu(event, item, mouse)
      return
    }
    if (root.eventIsRecurring(event) || root.eventIsReadonly(event) || root.writeBusy || (event.meetingUrl && !item.showJoin)) {
      root.openEventMenu(event, item, mouse)
      return
    }
    root.startEditingEvent(event, "single")
  }

  function openEventMenu(event, item, mouse) {
    root.contextEvent = event
    eventMenu.copied = false
    eventMenu.actionMode = ""
    eventMenu.showNear(item)
  }

  function closeEventMenu() {
    eventMenu.close()
    root.contextEvent = null
  }

  function showAgenda(key, anchor, group, first) {
    agenda.dayKey = key
    agenda.group = group || null
    agenda.first = first
    agenda.showNear(anchor)
    selectedKey = key
  }

  function eventWhen(event) {
    if (!event) return ""
    var start = Model.eventDateKey(event)
    var end = event.allDay ? Model.eventDayKeys(event).pop() : Model.localDateKeyFromIso(event.end)
    var label = Qt.formatDate(Model.dateFromKey(start), "ddd, MMM d, yyyy")
    if (end && start !== end) {
      var through = Qt.formatDate(Model.dateFromKey(end), "MMM d, yyyy")
      if (event.allDay) return label + " – " + through + " · All day"
      return label + " " + Model.formatTime(event.start, false, timeFormat) + " – " + through + " " + Model.formatTime(event.end, false, timeFormat)
    }
    return label + " · " + eventTimeRange(event)
  }

  function requestEventRemoval(event, scope) {
    if (writeBusy || eventIsReadonly(event)) return
    var target = Model.eventScope(event, scope)
    if (!target) return
    closeEventMenu()
    agenda.close()
    var name = eventCalendarName(event) + "\n" + event.title
    var details = target === "all" ? "All occurrences of this series will be deleted, including past events."
      : eventWhen(event) + (target === "this" ? "\nOnly this occurrence will be deleted." : "")
    confirmation.ask(target === "all" ? "Delete series" : "Delete event", name, details, function() {
      if (!root.eventIsReadonly(event)) calendarService.deleteEvent(event, target)
    })
  }

  function requestCalendarRemoval(calendar) {
    if (!calendarService || writeBusy || !calendar?.id) return
    var action = Model.calendarAction(calendar)
    var id = calendar.id
    if (action === "Hide") {
      calendarService.removeCalendar(id)
      return
    }
    var details = action === "Unsubscribe" ? "This removes the subscription and its cached events from this computer. The published feed stays available."
      : action === "Disconnect" ? "This removes the connection and its cached events from this computer. The remote account and calendar remain on the server."
      : "This calendar and its events will be removed from this computer. Local events may be lost permanently."
    confirmation.ask(action, Model.calendarDisplayName(calendar, root.draftCalendarNames), details, function() {
      if (calendarService.calendarById(id)) calendarService.removeCalendar(id)
    })
  }

  function writableCalendarOptions() {
    var result = []
    if (!calendarService) return result
    for (var i = 0; i < calendarService.calendars.length; i++) {
      var calendar = calendarService.calendars[i]
      if (calendar && !Model.readOnlyCalendar(calendar)) result.push({ value: calendar.id, label: Model.calendarChoiceLabel(calendar, showingSettings ? draftCalendarNames : calendarNames) })
    }
    return result
  }

  function writableCalendarChoices() {
    return [{ value: "", label: "Automatic" }].concat(writableCalendarOptions())
  }


  function selectedWritableCalendarId() {
    if (defaultCalendarId !== "" && calendarService) {
      for (var i = 0; i < calendarService.calendars.length; i++) {
        var calendar = calendarService.calendars[i]
        if (calendar && calendar.id === defaultCalendarId && !Model.readOnlyCalendar(calendar)) return calendar.id
      }
    }
    return calendarService ? calendarService.defaultWritableCalendarId() : ""
  }

  function commitSetup() {
    if (!calendarService) {
      setupError = "Calendar service is not loaded."
      return
    }
    if (calendarService.setupBusy) return
    if (setupKind === "local") {
      if (setupName === "") {
        setupError = "Give the calendar a name."
        return
      }
      setupError = ""
      calendarService.createLocalCalendar(setupName)
      return
    }
    if (setupKind === "webcal") {
      if (setupUrl === "") {
        setupError = "An iCalendar URL is required."
        return
      }
      setupError = ""
      calendarService.setupWebCal(setupName, setupUrl)
      return
    }
    if (setupUrl === "" || setupUser === "" || setupPassword === "") {
      setupError = "URL, username, and password are required."
      return
    }
    setupError = ""
    calendarService.setupCalDav(setupName, setupUrl, setupUser, setupPassword)
    setupPassword = ""
  }

  // The form owns one in-memory draft, even while hidden or awaiting the helper.
  function draftSignature() {
    return JSON.stringify([titleField.text, createDateKey, createAllDay, createStartTime,
      createEndTime, createThroughKey, createEndKey, createMeetingUrl, locationField.text, createCalendarId,
      createRecurrence, intervalField.valid, countField.valid])
  }

  function showEditor() {
    showingSetup = false
    showingSettings = false
    creatingEvent = true
    editorSheet.toTop()
    Qt.callLater(function() { if (root.creatingEvent) titleField.forceActiveFocus() })
  }

  function hideEditor(discard) {
    if (!creatingEvent) return
    creatingEvent = false
    if (!savePending && (discard || (!saveFailed && draftSignature() === draftBaseline))) clearDraft()
    Qt.callLater(function() {
      if (!root.creatingEvent && !root.showingSettings) keyCatcher.forceActiveFocus()
    })
  }

  function clearDraft() {
    draftBaseline = ""
    draftRequestId = ""
    attemptedCalendars = []
    editingEvent = null
    createError = ""
    titleField.text = ""
    locationField.text = ""
    createMeetingUrl = ""
    createRecurrence = Model.defaultRecurrence(selectedKey)
  }

  function cancelCreatingEvent() {
    if (savePending) return
    if (saveFailed && calendarService && calendarService.errorMessage === createError)
      calendarService.dismissSaveError()
    hideEditor(true)
  }

  function canStartDraft() {
    if (writeBusy) return false
    if (!hasDraft || (!saveFailed && draftSignature() === draftBaseline)) return true
    showEditor()
    return false
  }

  function startDraft(event, scope, key, start, end) {
    createError = ""
    validateDraft = false
    editingEvent = event
    editScope = scope
    createDateKey = key
    createAllDay = !!(event && event.allDay)
    createCalendarId = (event && event.calendarId) || selectedWritableCalendarId()
    createStartTime = start
    createEndTime = end === "24:00" ? "00:00" : end
    var exclusiveEnd = createAllDay ? String(event.end || "").slice(0, 10) : ""
    createThroughKey = exclusiveEnd > key ? Model.offsetDateKey(exclusiveEnd, -1) : key
    var last = event && !createAllDay ? Model.localDateKeyFromIso(event.end) : end === "24:00" ? Model.nextDateKey(key) : ""
    createEndKey = last > key ? last : ""
    automaticEnd = ""
    endAdjusted = false
    createRecurrence = Model.defaultRecurrence(key)
    initialMinutes = draftTiming()?.minutes || fixedEventDurationMinutes
    repeatOpen = false
    customRepeat = false
    intervalField.reset()
    countField.reset()
    createMeetingUrl = Model.eventMeeting(event).url
    titleField.text = (event && event.title) || ""
    locationField.text = Model.eventRoom(event)
    locationOpen = locationField.text !== ""
    meetingOpen = createMeetingUrl !== ""
    draftBaseline = draftSignature()
    showEditor()
  }

  function startEditingEvent(event, scope) {
    scope = Model.eventScope(event, scope)
    if (!scope) return
    if (!event || event.status === "saving" || !event.uid || eventIsReadonly(event) || !canStartDraft()) return
    var key = Model.eventDateKey(event) || selectedKey
    // An overnight event may have started outside the displayed range.
    if (viewMode === "month" || viewDays.some(function(day) { return Model.keyForDate(day) === key }))
      selectedKey = key
    startDraft(event, scope, key,
      event.allDay ? "09:00" : slotValueFromIso(event.start),
      event.allDay ? "10:00" : slotValueFromIso(event.end))
  }

  function setCreateDate(key) {
    var shift = Model.daysBetween(createDateKey, key)
    createThroughKey = Model.offsetDateKey(createThroughKey, shift)
    if (createEndKey) createEndKey = Model.offsetDateKey(createEndKey, shift)
    automaticEnd = ""
    createDateKey = key
    createRecurrence = Model.recurrenceForDate(createRecurrence, key)
  }

  function draftTiming() {
    // Preserve seconds and the offset of an ambiguous fall-back hour on edits.
    if (Model.parseTimeText(createStartTime)?.hour === 24) return null
    if (editingEvent && !editingEvent.allDay && firstKey === Model.eventDateKey(editingEvent)
        && createStartTime === slotValueFromIso(editingEvent.start) && createEndTime === slotValueFromIso(editingEvent.end)
        && (createEndKey || firstKey) === Model.localDateKeyFromIso(editingEvent.end))
      return Model.timingFromInstants(editingEvent.start, editingEvent.end)
    if (automaticEnd && !endAdjusted && !seriesShift && createEndTime === slotValueFromIso(automaticEnd))
      return Model.timingFromInstants(Model.dateTimeIso(firstKey, createStartTime), automaticEnd)
    return Model.eventTiming(firstKey, createStartTime, createEndTime,
      createEndKey ? Model.offsetDateKey(createEndKey, seriesShift) : "")
  }

  // Keep the days an event covers when it switches between timed and all-day.
  function toggleAllDay() {
    if (createAllDay) {
      createEndKey = createThroughKey > createDateKey ? createThroughKey : ""
      if (createEndKey) endAdjusted = true
    } else {
      var last = createEndKey || createDateKey
      // An event that ends at midnight does not reach into that day.
      if (last > createDateKey && createEndTime === "00:00") last = Model.offsetDateKey(last, -1)
      createThroughKey = last
    }
    automaticEnd = ""
    createAllDay = !createAllDay
  }

  function changeStart(value) {
    createStartTime = value
    automaticEnd = ""
    if (endAdjusted || Model.parseTimeText(value)?.hour === 24) return
    var start = Model.dateTimeIso(createDateKey, value)
    if (!start) return
    automaticEnd = new Date(Date.parse(start) + initialMinutes * 60000).toISOString()
    var key = Model.localDateKeyFromIso(automaticEnd)
    createEndKey = key === createDateKey ? "" : key
    createEndTime = slotValueFromIso(automaticEnd)
  }

  function changeEnd(value) {
    if (!endAdjusted && initialMinutes < 1440) createEndKey = ""
    endAdjusted = true
    createEndTime = value
    if (value === "24:00") {
      createEndTime = "00:00"
      createEndKey = Model.nextDateKey(createDateKey)
    }
  }

  function selectPreset(freq) {
    customRepeat = freq === "custom"
    if (customRepeat && createRecurrence.freq !== "never") return
    createRecurrence = Model.defaultRecurrence(createDateKey)
    intervalField.reset()
    countField.reset()
    setRecurrenceFreq(customRepeat ? "weekly" : freq)
  }

  function patchRecurrence(patch) {
    var next = Model.copyRecurrence(createRecurrence)
    var keys = Object.keys(patch || {})
    for (var i = 0; i < keys.length; i++) next[keys[i]] = patch[keys[i]]
    createRecurrence = next
  }

  function restoreRecurrenceDropdownBinding(dropdown, field) {
    dropdown.value = Qt.binding(function() { return String(root.createRecurrence[field]) })
  }

  function setRecurrenceFreq(freq) {
    var next = Model.copyRecurrence(createRecurrence)
    var date = Model.dateFromKey(createDateKey, today)
    next.freq = freq
    next.weekdaysOnly = freq === "weekday"
    if (freq === "weekday") next.weekdays = [false, true, true, true, true, true, false]
    else if (freq === "weekly") next.weekdays = Model.normalizedWeekdays(null, date.getDay())
    next.weekday = date.getDay()
    createRecurrence = next
  }

  function toggleRecurrenceWeekday(day) {
    var next = Model.copyRecurrence(createRecurrence)
    next.weekdays = next.weekdays.slice()
    next.weekdays[day] = !next.weekdays[day]
    if (!next.weekdays.some(function(on) { return on })) next.weekdays[day] = true
    next.freq = "weekly"
    next.weekdaysOnly = false
    createRecurrence = next
  }

  function validateSchedule() {
    validateDraft = true
    if (scheduleError || repeatError || invalidMeeting) {
      if (repeatError) repeatOpen = true
      if (invalidMeeting) meetingOpen = true
      if (!scheduleError && !repeatError) Qt.callLater(function() { meetingField.forceActiveFocus() })
      return false
    }
    return true
  }

  function commitCreatingEvent() {
    if (!creatingEvent || writeBusy) return
    if (!validateSchedule()) return
    var startIso = createAllDay ? firstKey : timing.start
    var endIso = createAllDay ? Model.offsetDateKey(createThroughKey, 1 + seriesShift) : timing.end
    if (!calendarService) {
      createError = "Calendar service is not loaded."
      return
    }
    var calendarId = editingEvent ? editingEvent.calendarId : (createCalendarId || selectedWritableCalendarId())
    if (!calendarId || !canCreate || Model.readOnlyCalendar(calendarService.calendarById(createCalendarId || calendarId))) {
      createError = "No writable calendar is available."
      return
    }
    var meetingUrl = Model.meetingFromText(createMeetingUrl).url
    var location = locationField.text
    // A native invitation can carry its link in the description or conference
    // metadata. Keep it there on a title-only edit.
    if (editingEvent && meetingUrl === Model.eventMeeting(editingEvent).url && Model.eventRoom(editingEvent) === editingEvent.location)
      meetingUrl = ""
    if (meetingUrl && !location.includes(meetingUrl)) location = location ? location + " · " + meetingUrl : meetingUrl
    var service = calendarService
    var editedEvent = editingEvent
    var title = titleField.text
    var recurrence = Model.serializeRecurrence(root.createRecurrence)
    var allDay = createAllDay
    var meetingKind = meetingUrl ? "link" : "none"
    var scope = root.editScope
    var destinationCalendarId = createCalendarId || calendarId
    savePending = true
    if (!draftRequestId) draftRequestId = Date.now() + "-" + Math.random().toString(36).slice(2)
    createError = ""
    hideEditor()
    Qt.callLater(function() {
      if (!service || service !== root.calendarService || service.savingEvent) {
        root.finishSave(false, "Calendar service unavailable. Try again.")
        return
      }
      var previous = root.attemptedCalendars
      if (previous.indexOf(destinationCalendarId) < 0)
        root.attemptedCalendars = previous.concat([destinationCalendarId])
      if (editedEvent)
        service.updateEvent(editedEvent, title, startIso, endIso, location, editedEvent.description || "",
          scope, allDay, destinationCalendarId, meetingUrl, meetingKind, root.draftRequestId, previous)
      else
        service.createEvent(calendarId, title, startIso, endIso, location, "", recurrence,
          allDay, meetingUrl, meetingKind, root.draftRequestId, previous)
    })
  }

  function finishSave(ok, message) {
    if (!savePending) return
    savePending = false
    if (ok) {
      clearDraft()
      return
    }
    createError = message || "Could not save the event."
    if (!showingSettings && !showingSetup) showEditor()
  }

  function openEvolution() {
    if (root.bar) root.bar.run("evolution -c calendar")
  }

  Timer {
    interval: 10000
    running: root.opened && root.viewMode !== "month"
    repeat: true
    onTriggered: root.now = new Date()
  }

  Timer {
    interval: 20000
    running: root.opened
    repeat: true
    onTriggered: { if (calendarService) calendarService.pollRemote() }
  }

  Timer {
    interval: 2000
    running: root.opened && root.needsEdsInstall
    repeat: true
    onTriggered: { if (calendarService) calendarService.probeEds() }
  }

  Timer {
    interval: 1000
    running: root.opened && root.edsLoading
    repeat: true
    onTriggered: { if (calendarService) calendarService.retryEdsSnapshot() }
  }

  Timer {
    interval: 1000
    running: !root.directService
    repeat: true
    triggeredOnStart: true
    onTriggered: root.bridgedService = Bridge.current()
  }

  Connections {
    target: calendarService
    function onCalendarRemoved(id) {
      if (root.draftDefaultCalendarId === id) root.draftDefaultCalendarId = ""
    }
    function onEventSaved(ok, message) {
      root.finishSave(ok, message)
    }
    function onSetupFinished(ok, message) {
      if (ok) {
        root.showingSetup = false
        root.setupError = ""
        root.setupName = "Calendar"
        root.setupUrl = ""
        root.setupUser = ""
        root.setupPassword = ""
      } else {
        root.setupError = message
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: root.creatingEvent ? titleField : root.showingSettings ? preferences : keyCatcher
    contentWidth: panel.fittedContentWidth(root.frameWidth)
    contentHeight: panel.fittedContentHeight(root.frameHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.creatingEvent || root.showingSetup || root.showingSettings
      onMoveRequested: function(dx, dy) {
        if (root.showingSettings) return
        if (keyCatcher.shiftHeld && root.viewMode === "month") {
          var date = Model.dateFromKey(root.selectedKey)
          date.setDate(date.getDate() + dx + 7 * dy)
          root.selectedKey = Model.keyForDate(date)
          if (date.getMonth() !== root.viewMonth || date.getFullYear() !== root.viewYear) {
            root.viewMonth = date.getMonth()
            root.viewYear = date.getFullYear()
            root.refresh()
          }
          return
        }
        if (dx !== 0) root.movePeriod(dx)
        if (dy !== 0 && root.viewMode === "month") root.movePeriod(dy * 12)
      }
      onActivateRequested: if (!root.showingSettings) root.goToToday()
      onCloseRequested: root.showingSettings ? root.requestCancelSettings() : root.close()
      onTabRequested: function(direction) { if (!root.showingSettings) root.switchPanel(direction) }
      onTextKey: function(t) {
        if (root.showingSettings) return
        if (t === "[") root.movePeriod(-1)
        else if (t === "]") root.movePeriod(1)
        else if (t === "t" || t === "T") root.goToToday()
        else if (t === "a" || t === "A") {
          var rows = root.viewMode === "month" ? monthViewRoot.preview.rows : 0
          root.showAgenda(root.selectedKey, null, null, root.selectedEvents.length > rows ? rows : 0)
        }
        else if (t === "n" || t === "N") root.creatingEvent ? root.hideEditor() : root.startCreatingEvent()
        else if (t === "m" || t === "M") root.setView("month")
        else if (t === "d" || t === "D") root.setView("day")
        else if (t === "w" || t === "W") root.setView("week")
      }

      Item {
        id: navigation
        visible: !root.compactEds
        width: calendarColumn.width
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property real between: actionControls.x - viewControls.width - Style.space(16)
        // Depends only on the panel's size: a longer title shrinks to fit instead of moving the controls.
        readonly property bool stacked: between < Style.space(272)
        readonly property int controlsHeight: Math.max(viewControls.implicitHeight, actionControls.implicitHeight, settingsTopButton.implicitHeight)
        readonly property real centerY: stacked ? controlsHeight / 2 : height / 2
        height: stacked ? controlsHeight + Style.space(6) + titleNav.height : Math.max(controlsHeight, titleNav.height)

        Row {
          id: viewControls
          anchors.left: parent.left
          y: navigation.centerY - height / 2
          spacing: Style.space(4)
          ViewButton { text: "Month"; selected: root.viewMode === "month"; onClicked: root.setView("month"); onDoubleClicked: { root.setView("month"); root.goToToday() } }
          ViewButton { text: "Week"; selected: root.viewMode === "week"; onClicked: root.setView("week"); onDoubleClicked: { root.setView("week"); root.goToToday() } }
          ViewButton { text: "Work week"; selected: root.viewMode === "work-week"; onClicked: root.setView("work-week"); onDoubleClicked: { root.setView("work-week"); root.goToToday() } }
          ViewButton { text: "Day"; selected: root.viewMode === "day"; onClicked: root.setView("day"); onDoubleClicked: { root.setView("day"); root.goToToday() } }
        }

        Item {
          id: titleNav
          width: Math.min(Style.space(350), navigation.stacked ? parent.width : navigation.between)
          height: Math.max(previousButton.implicitHeight, titleColumn.implicitHeight, nextButton.implicitHeight)
          x: navigation.stacked ? (parent.width - width) / 2 : (viewControls.width + actionControls.x - width) / 2
          y: navigation.stacked ? navigation.height - height : navigation.centerY - height / 2

          PanelActionButton {
            id: previousButton
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            iconText: "‹"
            tooltipText: "Previous"
            onClicked: root.movePeriod(-1)
          }
          Column {
            id: titleColumn
            anchors.left: previousButton.right
            anchors.right: nextButton.left
            anchors.leftMargin: Style.space(4)
            anchors.rightMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              id: headlineText
              width: parent.width
              height: Math.ceil(headlineMetrics.height)
              verticalAlignment: Text.AlignVCenter
              fontSizeMode: Text.HorizontalFit
              minimumPixelSize: Math.round(Style.font.heading * 0.7)
              text: root.headline
              color: Commons.Color.foreground
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.heading
              font.bold: true

              FontMetrics {
                id: headlineMetrics
                font.family: headlineText.font.family
                font.pixelSize: Style.font.heading
                font.bold: true
              }
              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onDoubleClicked: root.goToToday()
              }
            }
            Text {
              width: parent.width
              text: root.edsLoading ? "Starting Evolution Data Server…" : calendarService ? ((calendarService.syncing ? "Syncing" : (calendarService.lastSyncText === "Cached" || calendarService.lastSyncText === "Never synced" ? calendarService.lastSyncText : "Synced " + calendarService.lastSyncText)) + " · " + calendarService.calendars.length + " calendars") : "Calendar service not loaded"
              color: root.secondaryText
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
          PanelActionButton {
            id: nextButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: "›"
            tooltipText: "Next"
            onClicked: root.movePeriod(1)
          }
        }

        Row {
          id: actionControls
          anchors.right: dayPanelToggle.left
          anchors.rightMargin: Style.space(8)
          y: navigation.centerY - height / 2
          spacing: Style.space(6)
          Button { text: "Today"; tooltipText: "Go to today (T)"; onClicked: root.goToToday() }
          Button { id: syncButton; text: "Sync"; tooltipText: "Sync now"; onClicked: { root.dismissedNotice = ""; root.refresh(true) } }
          SteadyButton {
            labels: ["Add event", "Hide form", "Saving…"]
            text: root.saveBusy ? "Saving…" : root.creatingEvent ? "Hide form" : root.hasDraft ? "Draft" : "Add event"
            bordered: true
            enabled: !root.writeBusy && !root.edsLoading && (root.hasDraft || !!calendarService)
            tooltipText: root.hasDraft ? (root.creatingEvent ? "" : "Review your unsaved draft") : root.canCreate ? "" : "Add a writable calendar"
            selected: root.hasDraft
            onClicked: root.creatingEvent ? root.hideEditor() : root.startCreatingEvent()
          }
        }

        PanelActionButton {
          id: dayPanelToggle
          anchors.right: settingsTopButton.left
          anchors.rightMargin: Style.space(4)
          y: navigation.centerY - height / 2
          iconText: "\uebf4"
          tooltipText: !root.showDayPanel ? "Show day panel" : dayPanel.visible ? "Hide day panel" : "Day panel enabled when space allows"
          bordered: dayPanel.visible
          onClicked: root.toggleDayPanel()
        }

        PanelActionButton {
          id: settingsTopButton
          anchors.right: parent.right
          y: navigation.centerY - height / 2
          iconText: "󰒓"
          tooltipText: root.showingSettings ? "Close settings" : "CalDav Calendar settings"
          bordered: root.showingSettings
          onClicked: root.toggleSettings()
        }
      }

      Connections {
        target: keyCatcher.Window.window
        function onActiveFocusItemChanged() {
          var sheet = root.showingSettings ? preferences : root.creatingEvent ? editorSheet : null
          if (sheet) Qt.callLater(function() { sheet.reveal(keyCatcher.Window.window?.activeFocusItem) })
        }
      }
      Shortcut {
        sequences: ["Ctrl+Return", "Ctrl+Enter"]
        enabled: keyCatcher.visible && root.creatingEvent && !confirmation.visible
        onActivated: root.commitCreatingEvent()
      }

      Flickable {
        id: calendarScroll
        anchors.fill: parent
        anchors.topMargin: navigation.visible ? navigation.height + calendarColumn.spacing : 0
        contentWidth: width
        contentHeight: contentWrap.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Item {
          id: contentWrap
          width: calendarScroll.width
          height: calendarColumn.implicitHeight

          Column {
            id: calendarColumn
            width: Math.min(parent.width, Style.space(root.compactEds ? 620 : 820 + 240 * root.sidebarShare))
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(12)

            Item {
              visible: !!root.needsEdsInstall
              width: parent.width
              height: Math.max(edsMissingText.implicitHeight, edsInstallActions.height)

              Column {
                id: edsMissingText
                anchors.left: parent.left
                anchors.right: edsInstallActions.left
                anchors.rightMargin: Style.space(16)
                anchors.top: edsInstallActions.top
                spacing: Style.space(4)
                Text {
                  width: parent.width
                  text: "Evolution Data Server is not installed."
                  color: Commons.Color.urgent
                  wrapMode: Text.WordWrap
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
                Text {
                  width: parent.width
                  text: "It is required to store calendar data locally."
                  color: Commons.Color.urgent
                  wrapMode: Text.WordWrap
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }

              Column {
                id: edsInstallActions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)
                width: Math.max(edsInstallInner.implicitWidth + Style.space(32), Style.space(280))

                Rectangle {
                  id: edsInstallButton
                  width: parent.width
                  height: edsInstallInner.implicitHeight + Style.space(20)
                  radius: Style.cornerRadius
                  border.width: 1
                  border.color: edsInstallMouse.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.28)
                  color: edsInstallMouse.pressed ? Style.pressedFillFor(Commons.Color.foreground, Commons.Color.accent)
                    : edsInstallMouse.containsMouse ? Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent)
                    : Style.normalFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)

                  Column {
                    id: edsInstallInner
                    anchors.centerIn: parent
                    spacing: Style.space(6)
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      text: "Click to install"
                      color: Commons.Color.foreground
                      font.family: root.bar ? root.bar.fontFamily : Style.font.family
                      font.pixelSize: Style.font.body
                      font.bold: true
                    }
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      text: "omarchy pkg add evolution-data-server"
                      color: Util.alpha(Commons.Color.foreground, 0.5)
                      font.family: "monospace"
                      font.pixelSize: Style.font.caption
                    }
                  }

                  MouseArea {
                    id: edsInstallMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      root.close()
                      if (root.bar) root.bar.run("omarchy-launch-floating-terminal-with-presentation omarchy pkg add evolution-data-server")
                    }
                  }
                }

                Rectangle {
                  width: parent.width
                  height: edsSourceInner.implicitHeight + Style.space(12)
                    radius: Style.cornerRadius
                    border.width: 1
                    border.color: edsSourceMouse.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.28)
                    color: edsSourceMouse.pressed ? Style.pressedFillFor(Commons.Color.foreground, Commons.Color.accent)
                      : edsSourceMouse.containsMouse ? Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent)
                      : "transparent"

                    Row {
                      id: edsSourceInner
                      anchors.centerIn: parent
                      spacing: Style.space(8)
                    Text {
                      text: "SOURCE"
                      color: Commons.Color.foreground
                      font.family: root.bar ? root.bar.fontFamily : Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: true
                    }
                    Text {
                      text: "↗"
                      color: Commons.Color.foreground
                      font.family: root.bar ? root.bar.fontFamily : Style.font.family
                      font.pixelSize: Style.font.body
                    }
                  }

                  MouseArea {
                    id: edsSourceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      if (root.bar) root.bar.run("xdg-open 'https://archlinux.org/packages/extra/x86_64/evolution-data-server/'")
                    }
                  }
                }
              }
            }

            Row {
              visible: !root.compactEds
              width: parent.width
              spacing: Style.space(12)
              Item {
                width: parent.width - (dayPanel.visible ? (dayPanel.width + parent.spacing) * root.sidebarShare : 0)
                height: root.viewMode === "month" ? monthViewRoot.implicitHeight : Math.max(calendarScroll.height, Style.space(320))
                MonthView {
                  id: monthViewRoot
                  visible: root.viewMode === "month"
                  width: parent.width
                }
                TimeGridView {
                  id: timeGridRoot
                  visible: root.viewMode !== "month"
                  anchors.fill: parent
                }
              }
              DayPanel {
                id: dayPanel
                visible: root.sidebarShare > 0 && keyCatcher.width >= Style.space(690 + 240 * root.sidebarShare) && !navigation.stacked
                width: Style.space(250)
                height: parent.children[0].height
              }
            }
          }
        }
      }

      FormSheet {
        id: editorSheet
        visible: root.creatingEvent && !root.showingSettings && !root.compactEds
        Keys.onEscapePressed: root.hideEditor()
        x: calendarColumn.x
        y: calendarScroll.y
        width: calendarColumn.width
        maximumHeight: keyCatcher.height - y
        problem: root.draftProblem !== ""
        status: root.draftProblem
          || (root.editingSeries ? "Changes apply to every occurrence. The first date and repeat rule stay the same."
            : !root.repeatOpen && root.createRecurrence.freq !== "never" ? Model.summarizeRecurrence(root.createRecurrence, root.firstKey)
            : "Ctrl+Enter to save  ·  Esc to close")
        actionHeight: Math.max(createActions.implicitHeight, optionalActions.implicitHeight)

        Item {
          width: parent.width
          height: Style.spacing.controlHeight
          PopupLabel {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - calendarPicker.width - Style.space(12)
            font.bold: true
            text: !root.editingEvent ? "New event" : !root.eventIsRecurring(root.editingEvent)
              ? "Edit event" : root.editScope === "all" ? "Edit entire series" : "Edit this occurrence"
          }
          Row {
            id: calendarPicker
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)
            Rectangle {
              width: Style.space(10)
              height: width
              radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: root.eventColor({ calendarId: root.createCalendarId })
            }
            Dropdown {
              id: createCalendarDropdown
              width: Math.min(editorSheet.width * 0.48, Style.space(300))
              showLabel: false
              value: root.createCalendarId
              options: root.writableCalendarOptions()
              visible: options.length > 1
              onChanged: function(value) {
                root.createCalendarId = value
                createCalendarDropdown.value = Qt.binding(function() { return root.createCalendarId })
              }
            }
            FieldLabel {
              visible: !createCalendarDropdown.visible
              text: createCalendarDropdown.currentLabel() || "No writable calendar"
              textFormat: Text.PlainText
              font.pixelSize: Style.font.bodySmall
              font.bold: false
              width: Math.min(implicitWidth, createCalendarDropdown.width)
              elide: Text.ElideRight
            }
          }
        }
        TextField {
          id: titleField
          width: parent.width
          placeholderText: "Add title"
          onAccepted: root.commitCreatingEvent()
        }
        Item {
          width: parent.width
          height: scheduleFields.height
          Flow {
            id: scheduleFields
            width: parent.width - allDayField.width - spacing
            spacing: Style.space(8)
            DatePicker {
              id: startDate
              label: root.editingSeries ? "Occurrence" : "Date"
              enabled: !root.editingSeries
              value: root.createDateKey
              onChanged: function(value) { root.setCreateDate(value) }
            }
            TimePicker {
              id: startTime
              visible: !root.createAllDay
              label: "Start"
              value: root.createStartTime
              onChanged: function(value) { root.changeStart(value) }
            }
            TimePicker {
              id: endTime
              visible: !root.createAllDay
              label: "End"
              value: root.createEndTime
              allowMidnight: true
              onChanged: function(value) { root.changeEnd(value) }
            }
            DatePicker {
              id: endDate
              visible: !root.createAllDay && (!!root.createEndKey || (!!root.timing && root.timing.endKey !== root.firstKey))
              label: root.timing?.endKey === Model.nextDateKey(root.firstKey) ? "Next day" : "End date"
              onClosed: {
                if (root.createEndKey === root.createDateKey) root.createEndKey = ""
                if (!root.createEndKey && endDateButton.visible) endDateButton.forceActiveFocus()
              }
              value: root.createEndKey || Model.nextDateKey(root.createDateKey)
              onChanged: function(value) {
                root.endAdjusted = true
                root.createEndKey = value === root.createDateKey ? "" : value
              }
            }
            DatePicker {
              visible: root.createAllDay
              label: "Through"
              value: root.createThroughKey
              onChanged: function(value) { root.createThroughKey = value }
            }
            Column {
              visible: !root.createAllDay
              spacing: Style.space(4)
              FieldLabel { text: "Duration" }
              FieldLabel {
                height: Style.spacing.controlHeight
                verticalAlignment: Text.AlignVCenter
                text: root.timing ? Model.durationLabel(root.timing.minutes) : "–"
                font.pixelSize: Style.font.bodySmall
                font.bold: false
              }
            }
          }
          // Held at the right edge so it stays under the pointer as the fields change.
          Column {
            id: allDayField
            anchors.right: parent.right
            spacing: Style.space(4)
            FieldLabel { text: "All day" }
            FormSwitch {
              id: allDay
              accessibleName: "All day"
              height: Style.spacing.controlHeight
              checked: root.createAllDay
              onToggled: root.toggleAllDay()
            }
          }
        }

        Column {
          id: repeatSection
          visible: !root.editingEvent && root.repeatOpen
          width: parent.width
          spacing: Style.space(6)
          Flow {
            width: parent.width
            spacing: Style.space(8)
            Dropdown {
              id: presetPicker
              width: Style.space(260)
              showLabel: false
              value: root.customRepeat ? "custom" : root.createRecurrence.freq
              readonly property date day: Model.dateFromKey(root.createDateKey)
              options: [
                { value: "never", label: "Does not repeat" },
                { value: "daily", label: "Daily" },
                { value: "weekday", label: "Weekdays" },
                { value: "weekly", label: "Weekly on " + Qt.formatDate(day, "dddd") },
                { value: "monthly", label: "Monthly on day " + day.getDate() },
                { value: "yearly", label: "Yearly on " + Qt.formatDate(day, "MMM d") },
                { value: "custom", label: "Custom…" }
              ]
              onChanged: function(value) {
                root.selectPreset(value)
                presetPicker.value = Qt.binding(function() { return root.customRepeat ? "custom" : root.createRecurrence.freq })
              }
            }
            Row {
              visible: root.customRepeat
              spacing: Style.space(6)
              FieldLabel { anchors.verticalCenter: parent.verticalCenter; text: "Every" }
              NumberField {
                id: intervalField
                maximum: 30
                number: root.createRecurrence.interval
                onChanged: function(n) { root.patchRecurrence({ interval: n }) }
              }
              Dropdown {
                id: recurrenceFrequencyDropdown
                width: Style.space(140)
                showLabel: false
                value: root.createRecurrence.freq
                options: ["daily", "weekly", "weekday", "monthly", "yearly"].map(function(freq, i) {
                  var units = ["day", "week", "week (M–F)", "month", "year"]
                  return { value: freq, label: i === 2 ? (root.createRecurrence.interval === 1 ? "week (M–F)" : "weeks (M–F)")
                    : units[i] + (root.createRecurrence.interval === 1 ? "" : "s") }
                })
                onChanged: function(value) {
                  root.setRecurrenceFreq(value)
                  root.restoreRecurrenceDropdownBinding(recurrenceFrequencyDropdown, "freq")
                }
              }
            }
          }
          Column {
            visible: root.customRepeat
            width: parent.width
            spacing: Style.space(6)
            Row {
              visible: root.createRecurrence.freq === "monthly"
              spacing: Style.space(6)
              Dropdown {
                id: recurrenceMonthlyModeDropdown
                width: Style.space(110)
                showLabel: false
                value: root.createRecurrence.monthlyMode
                options: [
                  { value: "bymonthday", label: "On day" },
                  { value: "byday", label: "On the" }
                ]
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ monthlyMode: value })
                  root.restoreRecurrenceDropdownBinding(recurrenceMonthlyModeDropdown, "monthlyMode")
                }
              }
              Dropdown {
                id: recurrenceMonthlyDayDropdown
                visible: root.createRecurrence.monthlyMode !== "byday"
                width: Style.space(72)
                showLabel: false
                value: String(root.createRecurrence.monthDay)
                options: Model.monthDayOptions()
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ monthDay: parseInt(value, 10) || 1 })
                  root.restoreRecurrenceDropdownBinding(recurrenceMonthlyDayDropdown, "monthDay")
                }
              }
              Dropdown {
                id: recurrenceMonthlyOrdinalDropdown
                visible: root.createRecurrence.monthlyMode === "byday"
                width: Style.space(110)
                showLabel: false
                value: String(root.createRecurrence.bysetpos)
                options: Model.ordinalOptions()
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ bysetpos: parseInt(value, 10) || 1 })
                  root.restoreRecurrenceDropdownBinding(recurrenceMonthlyOrdinalDropdown, "bysetpos")
                }
              }
              Dropdown {
                id: recurrenceMonthlyWeekdayDropdown
                visible: root.createRecurrence.monthlyMode === "byday"
                width: Style.space(130)
                showLabel: false
                value: String(root.createRecurrence.weekday)
                options: Model.weekdayNameOptions()
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ weekday: parseInt(value, 10) || 0 })
                  root.restoreRecurrenceDropdownBinding(recurrenceMonthlyWeekdayDropdown, "weekday")
                }
              }
            }
            Row {
              visible: root.createRecurrence.freq === "yearly"
              spacing: Style.space(6)
              Dropdown {
                id: recurrenceYearlyModeDropdown
                width: Style.space(110)
                showLabel: false
                value: root.createRecurrence.yearlyMode
                options: [
                  { value: "bymonthday", label: "On" },
                  { value: "byday", label: "On the" }
                ]
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ yearlyMode: value })
                  root.restoreRecurrenceDropdownBinding(recurrenceYearlyModeDropdown, "yearlyMode")
                }
              }
              Dropdown {
                id: recurrenceYearlyOrdinalDropdown
                visible: root.createRecurrence.yearlyMode === "byday"
                width: Style.space(110)
                showLabel: false
                value: String(root.createRecurrence.bysetpos)
                options: Model.ordinalOptions()
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ bysetpos: parseInt(value, 10) || 1 })
                  root.restoreRecurrenceDropdownBinding(recurrenceYearlyOrdinalDropdown, "bysetpos")
                }
              }
              Dropdown {
                id: recurrenceYearlyWeekdayDropdown
                visible: root.createRecurrence.yearlyMode === "byday"
                width: Style.space(130)
                showLabel: false
                value: String(root.createRecurrence.weekday)
                options: Model.weekdayNameOptions()
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ weekday: parseInt(value, 10) || 0 })
                  root.restoreRecurrenceDropdownBinding(recurrenceYearlyWeekdayDropdown, "weekday")
                }
              }
              Dropdown {
                id: recurrenceYearlyMonthDropdown
                width: Style.space(130)
                showLabel: false
                value: String(root.createRecurrence.month)
                options: Model.monthNameOptions()
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ month: parseInt(value, 10) || 1 })
                  root.restoreRecurrenceDropdownBinding(recurrenceYearlyMonthDropdown, "month")
                }
              }
              Dropdown {
                id: recurrenceYearlyDayDropdown
                visible: root.createRecurrence.yearlyMode !== "byday"
                width: Style.space(72)
                showLabel: false
                value: String(root.createRecurrence.monthDay)
                options: Model.monthDayOptions()
                foreground: Commons.Color.foreground
                background: Commons.Color.popups.background
                onChanged: function(value) {
                  root.patchRecurrence({ monthDay: parseInt(value, 10) || 1 })
                  root.restoreRecurrenceDropdownBinding(recurrenceYearlyDayDropdown, "monthDay")
                }
              }
            }
            Row {
              visible: root.createRecurrence.freq === "weekly" || root.createRecurrence.freq === "weekday"
              spacing: Style.space(4)
              Repeater {
                model: Model.weekdayOrder(root.weekStart)
                FormButton {
                  required property int modelData
                  text: root.weekdayLabel(modelData)
                  selected: root.createRecurrence.weekdays[modelData] === true
                  onClicked: root.toggleRecurrenceWeekday(modelData)
                }
              }
            }
            Row {
              spacing: Style.space(6)
              FieldLabel { anchors.verticalCenter: parent.verticalCenter; text: "Ends" }
              Dropdown {
                id: recurrenceEndDropdown
                width: Style.space(120)
                showLabel: false
                value: root.createRecurrence.end
                options: [
                  { value: "never", label: "Never" },
                  { value: "until", label: "On date" },
                  { value: "count", label: "After" }
                ]
                onChanged: function(value) {
                  root.patchRecurrence({ end: value })
                  root.restoreRecurrenceDropdownBinding(recurrenceEndDropdown, "end")
                }
              }
              DatePicker {
                visible: root.createRecurrence.end === "until"
                showLabel: false
                value: root.createRecurrence.until || root.createDateKey
                onChanged: function(value) { root.patchRecurrence({ until: value }) }
              }
              NumberField {
                id: countField
                visible: root.createRecurrence.end === "count"
                number: root.createRecurrence.count
                maximum: 730
                onChanged: function(n) { root.patchRecurrence({ count: n }) }
              }
              FieldLabel {
                visible: countField.visible
                anchors.verticalCenter: parent.verticalCenter
                text: "times (1–730)"
                font.bold: false
              }
            }
          }
          PopupLabel {
            text: root.createRecurrence.freq === "never" || root.repeatError ? " " : "Starts  " + root.preview.dates.map(function(key) {
              return Qt.formatDate(Model.dateFromKey(key), "ddd, MMM d, yyyy")
            }).join("   ·   ")
            font.pixelSize: Style.font.bodySmall
          }
        }
        TextField {
          id: locationField
          visible: root.locationOpen
          width: parent.width
          placeholderText: "Add location"
          Accessible.name: "Location"
        }
        TextField {
          id: meetingField
          visible: root.meetingOpen
          width: parent.width
          text: root.createMeetingUrl
          placeholderText: "Paste a Zoom, Google Meet, or Teams link"
          Accessible.name: "Meeting link"
          onTextEdited: root.createMeetingUrl = text
        }
        actions: Item {
          anchors.fill: parent
          Flow {
            id: optionalActions
            anchors.bottom: parent.bottom
            width: Math.max(0, parent.width - createActions.width - Style.space(8))
            spacing: Style.space(6)
            FormButton {
              id: repeatButton
              visible: !root.editingEvent
              text: "Repeat"
              selected: root.repeatOpen || root.createRecurrence.freq !== "never"
              onClicked: {
                root.repeatOpen = !root.repeatOpen
                if (root.repeatOpen) Qt.callLater(function() {
                  if (presetPicker.visible) {
                    presetPicker.nextItemInFocusChain(true).forceActiveFocus()
                    presetPicker.open()
                  }
                })
              }
            }
            FormButton {
              text: "Location"
              selected: root.locationOpen || locationField.text !== ""
              onClicked: {
                root.locationOpen = !root.locationOpen
                if (root.locationOpen) locationField.forceActiveFocus()
              }
            }
            FormButton {
              text: "Meeting link"
              selected: root.meetingOpen || root.createMeetingUrl !== ""
              onClicked: {
                root.meetingOpen = !root.meetingOpen
                if (root.meetingOpen) meetingField.forceActiveFocus()
              }
            }
            FormButton {
              visible: !root.createAllDay && !root.createEndKey && (!root.timing || root.timing.endKey === root.firstKey)
              id: endDateButton
              text: "End date"
              onClicked: {
                root.createEndKey = root.createDateKey
                Qt.callLater(endDate.open)
              }
            }
          }
          Row {
            id: createActions
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: Style.space(8)
            SteadyButton {
              labels: ["Discard draft", "Cancel"]
              text: root.draftChanged ? "Discard draft" : "Cancel"
              focusable: true
              onClicked: root.cancelCreatingEvent()
            }
            SteadyButton {
              labels: root.editingEvent ? ["Save changes", "Retry"] : ["Create event", "Retry"]
              text: root.saveFailed ? "Retry" : root.editingEvent ? "Save changes" : "Create event"
              tooltipText: "Ctrl+Enter"
              selected: true
              focusable: true
              enabled: !root.writeBusy
              onClicked: root.commitCreatingEvent()
            }
          }
        }
      }

      SettingsPage {
        id: preferences
        visible: root.showingSettings
        anchors.fill: parent
      }

      Rectangle {
        visible: root.notice !== "" && !root.showingSettings
        z: 3
        x: calendarColumn.x
        y: parent.height - height
        width: calendarColumn.width
        height: Math.max(noticeText.height, dismissNotice.height) + Style.space(12)
        radius: Style.cornerRadius
        color: root.surface
        border.color: Commons.Color.urgent
        border.width: 1
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        PopupLabel {
          id: noticeText
          x: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - dismissNotice.width - Style.space(28)
          text: root.notice
          maximumLineCount: 4
          elide: Text.ElideRight
          color: Model.contrastingForeground(root.surface, Commons.Color.urgent, Commons.Color.foreground)
          font.pixelSize: Style.font.bodySmall
        }
        Button {
          id: dismissNotice
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          text: "Dismiss"
          onClicked: root.dismissedNotice = root.notice
        }
      }

      CalendarPopup {
        id: writablePrompt
        contentItem: Column {
          spacing: Style.space(12)
          PopupLabel { text: "Add a writable calendar"; font.bold: true }
          PopupLabel { text: "To create events, connect a CalDAV account or add a calendar on this computer." }
          Row {
            anchors.right: parent.right
            spacing: Style.space(8)
            Button { text: "Cancel"; focusable: true; onClicked: writablePrompt.close() }
            Button {
              text: "Add calendar"
              selected: true
              focusable: true
              onClicked: {
                writablePrompt.close()
                root.startSettings()
                root.startSetup()
              }
            }
          }
        }
      }

      CalendarPopup {
        id: confirmation
        property string action
        property string subject
        property string explanation
        property var commit: null
        property bool localOnly: false
        readonly property bool available: localOnly || (!!calendarService && !root.writeBusy)

        function ask(label, name, details, callback, local) {
          if (visible) return
          localOnly = !!local
          if (!available) return
          action = label
          subject = name
          explanation = details
          commit = callback
          open()
        }

        function accept() {
          if (!opened || !commit || !available) return
          var run = commit
          commit = null
          close()
          run()
        }

        onOpened: cancelRemoval.forceActiveFocus()
        onClosed: commit = null
        contentItem: Column {
          spacing: Style.space(10)
          PopupLabel { text: confirmation.action + "?"; font.bold: true; font.pixelSize: Style.font.heading }
          PopupLabel { text: confirmation.subject; font.bold: true; maximumLineCount: 6; elide: Text.ElideRight }
          PopupLabel { text: confirmation.explanation }
          Row {
            anchors.right: parent.right
            spacing: Style.space(8)
            Button { id: cancelRemoval; text: "Cancel"; focusable: true; onClicked: confirmation.close() }
            Button {
              text: confirmation.action
              focusable: true
              bordered: true
              foreground: Commons.Color.urgent
              enabled: confirmation.available && !!confirmation.commit
              onClicked: confirmation.accept()
            }
          }
        }
      }

      CalendarPopup {
        id: agenda
        property string dayKey: ""
        property int first: 0
        property var group: null
        readonly property var entries: group || Model.eventsForDay(root.eventGroups, dayKey)

        onOpened: {
          agendaList.currentIndex = Math.min(first, entries.length - 1)
          if (agendaList.currentIndex >= 0) agendaList.positionViewAtIndex(agendaList.currentIndex, ListView.Beginning)
          agendaList.forceActiveFocus()
        }
        onClosed: {
          group = null
          if (!root.creatingEvent && !confirmation.visible) keyCatcher.forceActiveFocus()
        }

        contentItem: Column {
          spacing: Style.space(8)
          Item {
            width: parent.width
            height: openDayAction.height
            PopupLabel {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(0, parent.width - openDayAction.width - Style.space(8))
              text: agenda.dayKey ? Qt.formatDate(Model.dateFromKey(agenda.dayKey), "ddd, MMM d, yyyy") : ""
              font.bold: true
            }
            Button {
              id: openDayAction
              anchors.right: parent.right
              text: "Open day"
              focusable: true
              bordered: true
              onClicked: { agenda.close(); root.openDay(agenda.dayKey) }
            }
          }
          PopupLabel { visible: !agenda.entries.length; text: "No events for this day." }
          ListView {
            id: agendaList
            readonly property int rowSize: Style.space(52)
            width: parent.width
            height: Math.max(0, Math.min(keyCatcher.height - Style.space(130), rowSize * Math.min(count, 6)))
            clip: true
            model: agenda.entries
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: true
            Keys.onReturnPressed: if (currentItem) currentItem.inspect()
            Keys.onEnterPressed: if (currentItem) currentItem.inspect()
            Keys.onSpacePressed: if (currentItem) currentItem.inspect()
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
              id: agendaRow
              required property int index
              required property var modelData
              width: agendaList.width
              height: agendaList.rowSize
              radius: Style.cornerRadius
              color: ListView.isCurrentItem || rowMouse.containsMouse
                ? Qt.tint(root.surface, Util.alpha(Commons.Color.accent, 0.18)) : root.surface
              border.color: ListView.isCurrentItem ? Commons.Color.accent : "transparent"
              function inspect() {
                agendaList.currentIndex = index
                root.openEventMenu(modelData, agendaRow)
              }
              Rectangle {
                x: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height - Style.space(16)
                width: Style.space(4)
                color: root.eventColor(agendaRow.modelData)
              }
              Column {
                anchors.verticalCenter: parent.verticalCenter
                x: Style.space(18)
                width: parent.width - Style.space(32)
                spacing: Style.space(3)
                PopupLabel {
                  text: agendaRow.modelData.title
                  font.bold: true
                  font.strikeout: Model.eventIsCancelled(agendaRow.modelData)
                  color: root.ink(agendaRow.color)
                  maximumLineCount: 1
                  elide: Text.ElideRight
                }
                PopupLabel {
                  text: root.eventTimeRange(agendaRow.modelData) + " · " + root.eventCalendarName(agendaRow.modelData)
                  font.pixelSize: Style.font.bodySmall
                  color: root.ink(agendaRow.color)
                  maximumLineCount: 1
                  elide: Text.ElideRight
                }
              }
              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: agendaRow.inspect()
              }
            }
          }
          PopupLabel {
            visible: agenda.entries.length > 0
            text: (agendaList.currentIndex + 1) + " of " + agenda.entries.length + "    ↑ ↓  Browse    Enter  Details"
            font.pixelSize: Style.font.caption
            color: root.secondaryText
          }
        }
      }

      CalendarPopup {
        id: eventMenu
        width: Math.min(Style.space(500), keyCatcher.width - Style.space(12))
        property bool copied: false
        property string actionMode: ""
        readonly property string room: Model.eventRoom(entry)
        function showActions(mode) {
          actionMode = mode
          if (mode === "") editButton.forceActiveFocus()
          else if (mode === "more") backButton.forceActiveFocus()
          else if (instance) editInstance.forceActiveFocus()
          else editSeries.forceActiveFocus()
        }
        readonly property var entry: root.contextEvent
        readonly property bool series: root.eventIsRecurring(entry)
        readonly property bool editable: !!entry?.uid && !root.eventIsReadonly(entry) && entry.status !== "saving"
        readonly property bool instance: !!Model.eventScope(entry, "this")
        readonly property var meeting: Model.eventMeeting(entry)

        function edit(scope) {
          var event = entry
          root.closeEventMenu()
          agenda.close()
          root.startEditingEvent(event, scope)
        }
        onOpened: copyButton.forceActiveFocus()
        onClosed: {
          root.contextEvent = null
          if (agenda.visible) agendaList.forceActiveFocus()
        }
        contentItem: Column {
          spacing: Style.space(10)
          Row {
            width: parent.width
            spacing: Style.space(8)
            Rectangle {
              width: Style.space(8)
              height: width
              radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: root.eventColor(eventMenu.entry)
            }
            PopupLabel {
              width: parent.width - Style.space(16)
              text: root.eventCalendarName(eventMenu.entry) + (root.eventIsReadonly(eventMenu.entry) ? " · Read-only" : "")
              font.pixelSize: Style.font.bodySmall
              maximumLineCount: 2
              elide: Text.ElideRight
            }
          }
          Flickable {
            width: parent.width
            height: Math.min(eventInfo.implicitHeight, Math.max(Style.space(64), keyCatcher.height - Style.space(260)))
            contentHeight: eventInfo.implicitHeight
            contentWidth: width
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onVisibleChanged: if (visible) contentY = 0
            ScrollBar.vertical: ScrollBar {}
            Column {
              id: eventInfo
              width: parent.width - Style.space(8)
              spacing: Style.space(6)
              PopupLabel {
                text: eventMenu.entry?.title || ""
                font.bold: true
                font.pixelSize: Style.font.heading
                font.strikeout: Model.eventIsCancelled(eventMenu.entry)
              }
              PopupLabel { visible: Model.eventIsCancelled(eventMenu.entry); text: "Cancelled"; color: Commons.Color.urgent }
              PopupLabel { text: root.eventWhen(eventMenu.entry) }
              PopupLabel { text: eventMenu.room; visible: text !== "" }
              PopupLabel {
                visible: eventMenu.editable && eventMenu.series && !eventMenu.instance
                text: "Sync to identify this occurrence. Only series actions are available."
              }
            }
          }

          TextEdit {
            id: copyBuffer
            visible: false
            textFormat: TextEdit.PlainText
            text: [eventMenu.entry?.title, root.eventWhen(eventMenu.entry), root.eventCalendarName(eventMenu.entry),
              eventMenu.room, eventMenu.room.includes(eventMenu.meeting.url) ? "" : eventMenu.meeting.url].filter(function(line, i, lines) {
                return line && lines.indexOf(line) === i
              }).join("\n")
          }
          // Both sets of actions share one slot, so choosing a scope never moves the popup.
          Item {
            width: parent.width
            height: Math.max(mainActions.implicitHeight, scopeActions.implicitHeight)
            Flow {
              id: mainActions
              width: parent.width
              spacing: Style.space(6)
              visible: eventMenu.actionMode === ""
              Button {
                visible: !!eventMenu.meeting.url
                text: "Join " + Model.meetingProviderLabel(eventMenu.meeting.provider)
                focusable: true
                selected: true
                onClicked: root.joinEvent(eventMenu.entry)
              }
              Button {
                id: editButton
                visible: eventMenu.editable
                enabled: !root.writeBusy
                text: eventMenu.series ? "Edit…" : "Edit"
                focusable: true
                selected: !eventMenu.meeting.url
                onClicked: eventMenu.series ? eventMenu.showActions("edit") : eventMenu.edit("this")
              }
              SteadyButton {
                id: copyButton
                labels: ["Copy details", "Copied"]
                text: eventMenu.copied ? "Copied" : "Copy details"
                focusable: true
                bordered: true
                onClicked: { copyBuffer.selectAll(); copyBuffer.copy(); copyBuffer.deselect(); eventMenu.copied = true }
              }
              Button {
                visible: eventMenu.editable
                enabled: !root.writeBusy
                text: "More…"
                focusable: true
                onClicked: eventMenu.showActions("more")
              }
              Button { text: agenda.visible ? "Back" : "Close"; focusable: true; onClicked: root.closeEventMenu() }
            }
            Flow {
              id: scopeActions
              width: parent.width
              visible: eventMenu.editable && eventMenu.actionMode !== ""
              spacing: Style.space(6)
              Keys.onEscapePressed: eventMenu.showActions("")
              Button {
                id: editInstance
                visible: eventMenu.instance && eventMenu.actionMode === "edit"
                enabled: !root.writeBusy
                text: "This occurrence"
                focusable: true
                bordered: true
                onClicked: eventMenu.edit("this")
              }
              Button {
                id: editSeries
                visible: eventMenu.actionMode === "edit"
                enabled: !root.writeBusy
                text: "Entire series"
                focusable: true
                bordered: true
                onClicked: eventMenu.edit("all")
              }
              Button {
                visible: eventMenu.instance && eventMenu.actionMode === "more"
                enabled: !root.writeBusy
                text: eventMenu.series ? "Delete this occurrence" : "Delete event"
                focusable: true
                foreground: Commons.Color.urgent
                onClicked: root.requestEventRemoval(eventMenu.entry, "this")
              }
              Button {
                visible: eventMenu.series && eventMenu.actionMode === "more"
                enabled: !root.writeBusy
                text: "Delete series"
                focusable: true
                foreground: Commons.Color.urgent
                onClicked: root.requestEventRemoval(eventMenu.entry, "all")
              }
              Button { id: backButton; text: "Back"; focusable: true; onClicked: eventMenu.showActions("") }
            }
          }
        }
      }
    }
  }

  component CalendarPopup: Popup {
    id: popup
    property point anchor: Qt.point(-1, -1)
    width: Math.min(Style.space(410), keyCatcher.width - Style.space(12))
    padding: Style.space(14)
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    x: anchor.x < 0 ? (keyCatcher.width - width) / 2 : Math.max(0, Math.min(anchor.x, keyCatcher.width - width))
    y: anchor.y < 0 ? (keyCatcher.height - height) / 2 : Math.max(0, Math.min(anchor.y, keyCatcher.height - height))
    function showNear(item) {
      anchor = item ? item.mapToItem(keyCatcher, 0, Math.min(item.height, Style.space(30))) : Qt.point(-1, -1)
      open()
    }
    background: Rectangle {
      color: root.surface
      border.color: Commons.Color.accent
      radius: Style.cornerRadius
    }
  }

  component PopupLabel: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: root.bar ? root.bar.fontFamily : Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }

  component FieldLabel: Text {
    color: Commons.Color.foreground
    font.family: root.bar ? root.bar.fontFamily : Style.font.family
    font.pixelSize: Style.font.caption
    font.bold: true
  }

  // Keeps the width of its widest label, so a changing label never moves its neighbours.
  component SteadyButton: Button {
    id: steady
    property var labels: []
    FontMetrics { id: steadyMetrics; font.family: steady.fontFamily; font.pixelSize: steady.fontSize; font.bold: true }
    width: Math.max(implicitWidth, Math.ceil(labels.reduce(function(widest, label) {
      return Math.max(widest, steadyMetrics.advanceWidth(label))
    }, 0)) + horizontalPadding * 2 + Style.space(4))
  }

  component FormButton: Button {
    focusable: true
    bordered: true
    fontSize: Style.font.bodySmall
    horizontalPadding: Style.space(10)
  }

  component FormSwitch: ToggleSwitch {
    required property string accessibleName
    Accessible.name: accessibleName
    Accessible.role: Accessible.CheckBox
    Accessible.checked: checked
    activeFocusOnTab: true
    hasCursor: activeFocus
    Keys.onSpacePressed: toggled()
    Keys.onReturnPressed: toggled()
    Keys.onEnterPressed: toggled()
  }

  // A form laid over the calendar. Its fields scroll between a fixed top edge
  // and a footer with one reserved line for problems and hints.
  component FormSheet: Rectangle {
    id: sheet
    default property alias fields: sheetBody.data
    property alias actions: sheetActions.data
    property real actionHeight: Style.spacing.controlHeight
    property real maximumHeight: 0
    property string status: ""
    property bool problem: false
    readonly property real inset: Style.space(10)
    readonly property real naturalHeight: sheetBody.implicitHeight + sheetFooter.height + 3 * inset
    readonly property real targetHeight: Math.min(naturalHeight, maximumHeight)
    property bool settled: false

    function toTop() {
      sheetScroll.cancelFlick()
      scrollMotion.stop()
      sheetScroll.contentY = 0
    }
    function scrollTo(y) {
      var view = targetHeight - sheetFooter.height - 2 * inset
      scrollMotion.to = Math.max(0, Math.min(y, sheetBody.implicitHeight - view))
      if (scrollMotion.to !== sheetScroll.contentY) scrollMotion.restart()
    }
    function showItem(item) { scrollTo(item.mapToItem(sheetBody, 0, 0).y) }
    function reveal(item) {
      var node = item
      while (node && node !== sheetBody) node = node.parent
      if (!node || !visible) return
      var top = item.mapToItem(sheetBody, 0, 0).y - Style.space(20)
      var bottom = top + item.height + Style.space(28)
      var view = targetHeight - sheetFooter.height - 2 * inset
      scrollTo(Math.min(top, Math.max(sheetScroll.contentY, bottom - view)))
    }

    height: targetHeight
    // Grow with the form's own sections, but open at full size.
    Behavior on height {
      enabled: sheet.settled
      NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    onVisibleChanged: {
      settled = false
      if (visible) { appear.restart(); settle.restart() }
    }
    Timer { id: settle; interval: 60; onTriggered: sheet.settled = sheet.visible }
    NumberAnimation { id: appear; target: sheet; property: "opacity"; from: 0; to: 1; duration: Style.duration(120); easing.type: Easing.OutCubic }

    clip: true
    radius: Style.cornerRadius
    color: Qt.tint(root.surface, Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent))
    border.color: Commons.Color.accent
    border.width: 1

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      hoverEnabled: true
      onWheel: function(wheel) { wheel.accepted = true }
    }

    Flickable {
      id: sheetScroll
      anchors.fill: parent
      anchors.margins: sheet.inset
      anchors.bottomMargin: sheetFooter.height + sheet.inset
      contentWidth: width
      contentHeight: sheetBody.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ScrollBar {
        parent: sheet
        x: sheet.width - width - 1
        y: sheetScroll.y
        height: sheetScroll.height
        // Always on while fields are out of view, but not during a brief resize.
        policy: sheet.targetHeight < sheet.naturalHeight - 1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
      }
      NumberAnimation { id: scrollMotion; target: sheetScroll; property: "contentY"; duration: Style.duration(140); easing.type: Easing.OutCubic }
      Column {
        id: sheetBody
        width: sheetScroll.width
        spacing: Style.space(8)
      }
    }

    Column {
      id: sheetFooter
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: sheet.inset
      spacing: Style.space(6)
      Rectangle {
        width: parent.width
        height: 1
        color: Util.alpha(Commons.Color.foreground, 0.16)
      }
      PopupLabel {
        text: sheet.status || " "
        color: sheet.problem ? Model.contrastingForeground(root.surface, Commons.Color.urgent, Commons.Color.foreground) : root.secondaryText
        font.pixelSize: Style.font.bodySmall
        maximumLineCount: 3
        elide: Text.ElideRight
      }
      Item {
        id: sheetActions
        width: parent.width
        height: sheet.actionHeight
      }
    }
  }

  component DatePicker: Column {
    id: datePicker
    property string label: ""
    property string value: ""
    property bool showLabel: true
    signal closed()
    signal changed(string value)

    spacing: Style.space(4)
    width: Style.space(184)
    activeFocusOnTab: true
    Accessible.name: label + " " + value
    Accessible.role: Accessible.Button
    Keys.onReturnPressed: open()
    Keys.onEnterPressed: open()
    Keys.onSpacePressed: open()
    function open() {
      forceActiveFocus()
      datePopup.open()
    }
    function step(days) {
      cursor = new Date(cursor.getFullYear(), cursor.getMonth(), cursor.getDate() + days)
    }
    function choose() {
      changed(Model.keyForDate(cursor))
      datePopup.close()
    }
    property date cursor: Model.dateFromKey(datePicker.value, root.today)

    FieldLabel {
      visible: datePicker.showLabel && datePicker.label !== ""
      text: datePicker.label
    }

    BorderSurface {
      width: parent.width
      height: Style.spacing.controlHeight
      radius: Style.cornerRadius
      borderSpec: Border.controlSpec(datePicker.activeFocus || datePopup.visible ? "focus"
        : dateMouse.containsMouse ? "hover-cursor" : "normal", Commons.Color.foreground, Commons.Color.accent)
      color: Style.controlFill(datePicker.activeFocus, dateMouse.containsMouse, Commons.Color.foreground, Commons.Color.accent)

      Text {
        anchors.fill: parent
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(24)
        text: Qt.formatDate(Model.dateFromKey(datePicker.value, root.today), "ddd, MMM d, yyyy")
        color: Commons.Color.foreground
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      FieldLabel {
        visible: datePicker.enabled
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.rightMargin: Style.space(8)
        text: "󰅀"
        font.pixelSize: Style.font.body
      }
      MouseArea {
        id: dateMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: datePicker.open()
      }
    }

    Popup {
      id: datePopup
      y: datePicker.height + Style.space(2)
      width: Style.space(240)
      padding: Style.space(8)
      focus: true
      modal: true
      dim: false
      margins: Style.space(4)
      closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
      onOpened: {
        datePicker.cursor = Model.dateFromKey(datePicker.value, root.today)
        contentItem.forceActiveFocus()
      }
      onClosed: {
        if (datePicker.visible) datePicker.forceActiveFocus()
        datePicker.closed()
      }

      background: Rectangle {
        color: Commons.Color.popups.background
        border.color: Commons.Color.accent
        border.width: 1
        radius: Style.cornerRadius
      }

      contentItem: Column {
        Keys.onLeftPressed: datePicker.step(-1)
        Keys.onRightPressed: datePicker.step(1)
        Keys.onUpPressed: datePicker.step(-7)
        Keys.onDownPressed: datePicker.step(7)
        Keys.onReturnPressed: datePicker.choose()
        Keys.onEnterPressed: datePicker.choose()
        Keys.onSpacePressed: datePicker.choose()
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
            var next = Model.stepMonth(datePicker.cursor.getFullYear(), datePicker.cursor.getMonth(), event.key === Qt.Key_PageUp ? -1 : 1)
            datePicker.cursor = new Date(next.year, next.month, Math.min(datePicker.cursor.getDate(), Model.daysInMonth(next.year, next.month)))
            event.accepted = true
          }
        }
        spacing: Style.space(6)

        Row {
          width: parent.width
          spacing: Style.space(8)
          PanelActionButton {
            iconText: "‹"
            tooltipText: "Previous month"
            onClicked: {
              var next = Model.stepMonth(datePicker.cursor.getFullYear(), datePicker.cursor.getMonth(), -1)
              datePicker.cursor = new Date(next.year, next.month, 1)
            }
          }
          Text {
            width: Math.max(Style.space(120), parent.width - Style.space(80))
            height: parent.height
            text: Qt.formatDate(datePicker.cursor, "MMMM yyyy")
            color: Commons.Color.foreground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: root.bar ? root.bar.fontFamily : Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
          PanelActionButton {
            iconText: "›"
            tooltipText: "Next month"
            onClicked: {
              var next = Model.stepMonth(datePicker.cursor.getFullYear(), datePicker.cursor.getMonth(), 1)
              datePicker.cursor = new Date(next.year, next.month, 1)
            }
          }
        }

        Row {
          width: parent.width
          Repeater {
            model: Model.weekdayOrder(root.weekStart)
            Text {
              required property int modelData
              width: (datePopup.width - Style.space(16)) / 7
              text: root.weekdayLabel(modelData).charAt(0)
              color: Commons.Color.foreground
              horizontalAlignment: Text.AlignHCenter
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }

        Repeater {
          model: Model.monthGrid(datePicker.cursor.getFullYear(), datePicker.cursor.getMonth(), root.weekStart, root.todayKey, {})
          Row {
            required property var modelData
            width: parent.width
            Repeater {
              model: modelData.days
              Rectangle {
                required property var modelData
                width: (datePopup.width - Style.space(16)) / 7
                height: Style.space(24)
                radius: Style.cornerRadius
                color: modelData.key === Model.keyForDate(datePicker.cursor) ? Commons.Color.accent
                  : dayMouse.containsMouse ? Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent)
                  : "transparent"
                border.width: modelData.today ? 1 : 0
                border.color: modelData.today ? Commons.Color.accent : "transparent"

                Text {
                  anchors.centerIn: parent
                  text: modelData.day
                  color: modelData.key === Model.keyForDate(datePicker.cursor) ? root.ink(Commons.Color.accent)
                    : modelData.inMonth ? Commons.Color.foreground : Util.alpha(Commons.Color.foreground, 0.55)
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.caption
                }

                MouseArea {
                  id: dayMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    datePicker.changed(parent.modelData.key)
                    datePopup.close()
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  component TimePicker: Column {
    id: timePicker
    required property string label
    required property string value
    property bool allowMidnight: false
    signal changed(string value)
    spacing: Style.space(4)
    width: Style.space(118)
    readonly property var parsed: Model.parseTimeText(value)
    readonly property string display: !allowMidnight && parsed?.hour === 24 ? value : Model.clockInput(value, root.timeFormat)
    readonly property bool editing: input.activeFocus
    function adjust(delta) {
      var minutes = parsed ? parsed.hour * 60 + parsed.minute : 0
      changed(root.slotValueFromMinutes((minutes + delta + 1440) % 1440, false))
      input.text = display
      input.selectAll()
    }
    onDisplayChanged: if (!input.activeFocus) input.text = display
    FieldLabel { text: timePicker.label }
    TextField {
      id: input
      width: parent.width
      height: Style.spacing.controlHeight
      trailingPadding: pickerButton.width
      Accessible.name: timePicker.label
      Component.onCompleted: text = timePicker.display
      onActiveFocusChanged: {
        if (activeFocus) selectAll()
        else text = timePicker.display
      }
      onTextEdited: {
        var t = Model.parseTimeText(text)
        timePicker.changed(t && (timePicker.allowMidnight || t.hour < 24)
          ? root.slotValueFromMinutes(t.hour * 60 + t.minute, false) : text)
      }
      Keys.onUpPressed: event => timePicker.adjust(event.modifiers & Qt.ShiftModifier ? 1 : 15)
      Keys.onDownPressed: event => {
        if (event.modifiers & Qt.AltModifier) choices.open()
        else timePicker.adjust(event.modifiers & Qt.ShiftModifier ? -1 : -15)
      }
      Keys.onReturnPressed: text = timePicker.display
      Keys.onEnterPressed: text = timePicker.display
      WheelHandler {
        enabled: input.activeFocus
        onWheel: function(event) {
          if (event.angleDelta.y) timePicker.adjust(event.angleDelta.y > 0 ? 15 : -15)
          event.accepted = true
        }
      }
      Button {
        id: pickerButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: "󰅀"
        tooltipText: "Choose time  ·  Alt+Down"
        horizontalPadding: Style.space(8)
        onClicked: choices.open()
      }
      Popup {
        id: choices
        width: input.width
        height: Style.spacing.controlHeight * 7
        margins: Style.space(4)
        padding: Style.space(3)
        y: input.height + Style.space(2)
        modal: true
        dim: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onOpened: {
          var t = timePicker.parsed
          list.currentIndex = t ? Math.floor((t.hour % 24 * 60 + t.minute) / 30) : 0
          list.positionViewAtIndex(list.currentIndex, ListView.Center)
          list.forceActiveFocus()
        }
        onClosed: if (input.visible) input.forceActiveFocus()
        background: Rectangle {
          color: root.surface
          border.color: Commons.Color.accent
          radius: Style.cornerRadius
        }
        contentItem: ListView {
          id: list
          clip: true
          model: 48
          keyNavigationWraps: true
          function pick(index) {
            timePicker.changed(root.slotValueFromMinutes(index * 30))
            choices.close()
          }
          Keys.onReturnPressed: pick(currentIndex)
          Keys.onEnterPressed: pick(currentIndex)
          Keys.onSpacePressed: pick(currentIndex)
          delegate: Button {
            required property int index
            width: ListView.view.width
            text: Model.clockInput(root.slotValueFromMinutes(index * 30), root.timeFormat)
            selected: ListView.isCurrentItem
            onClicked: list.pick(index)
          }
        }
      }
    }
  }

  component NumberField: TextField {
    id: numberField
    required property int number
    required property int maximum
    readonly property bool valid: /^[0-9]+$/.test(text) && Number(text) >= 1 && Number(text) <= maximum
    signal changed(int n)
    width: Style.space(68)
    height: Style.spacing.controlHeight
    horizontalAlignment: TextInput.AlignHCenter
    inputMethodHints: Qt.ImhDigitsOnly
    Accessible.name: maximum === 30 ? "Interval, 1 to 30" : "Occurrences, 1 to 730"
    function reset() { text = String(number) }
    function step(delta) {
      changed(Math.min(maximum, Math.max(1, number + delta)))
      reset()
      selectAll()
    }
    Component.onCompleted: reset()
    onNumberChanged: if (!activeFocus) reset()
    onTextEdited: if (valid) changed(Number(text))
    onActiveFocusChanged: if (activeFocus) selectAll()
    Keys.onUpPressed: step(1)
    Keys.onDownPressed: step(-1)
  }

  component SettingsPage: FormSheet {
    id: settingsPage
    readonly property alias setupItem: setupForm
    maximumHeight: height
    problem: root.settingsError !== ""
    status: root.settingsError || (root.settingsChanged ? "Unsaved changes" : "")
    Keys.onEscapePressed: root.showingSetup ? root.cancelSetup() : root.requestCancelSettings()
    PopupLabel {
      text: "Calendar settings"
      font.pixelSize: Style.font.heading
      font.bold: true
    }
    SettingsSection {
      title: "Display"
      SettingsChoiceRow {
        label: "Time format"
        hint: "How times are shown in events and the grid."
        value: root.draftTimeFormat
        options: [{ value: "12h", label: "AM/PM" }, { value: "24h", label: "24-hour" }]
        onChanged: function(value) { root.draftTimeFormat = value }
      }
      SettingsChoiceRow {
        label: "Default view"
        hint: "Which calendar view opens first."
        value: root.draftDefaultView
        options: [{ value: "month", label: "Month" }, { value: "week", label: "Week" }, { value: "work-week", label: "Work week" }, { value: "day", label: "Day" }]
        onChanged: function(value) { root.draftDefaultView = value }
      }
      SettingsChoiceRow {
        label: "Week starts"
        hint: "First day shown in week and month grids."
        value: root.draftWeekStartDay
        options: [{ value: "0", label: "Sunday" }, { value: "1", label: "Monday" }]
        onChanged: function(value) { root.draftWeekStartDay = value }
      }
      Item {
        width: parent.width
        height: Style.spacing.controlHeight
        SettingsHintLabel {
          anchors.verticalCenter: parent.verticalCenter
          text: "Week numbers"
          hint: "ISO week numbers in month view."
        }
        FormSwitch {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          accessibleName: "Week numbers"
          checked: root.draftShowWeekNumbers
          onToggled: root.draftShowWeekNumbers = !root.draftShowWeekNumbers
        }
      }
      SettingsDropdownRow {
        label: "Default calendar"
        hint: "Automatic uses the first writable calendar."
        value: root.draftDefaultCalendarId
        options: root.writableCalendarChoices()
        onChanged: function(value) { root.draftDefaultCalendarId = String(value || "") }
      }
      SettingsDropdownRow {
        label: "Remind me"
        hint: "Desktop notification before timed events. Click a meeting toast to join."
        value: root.draftReminderMinutes
        options: [
          { value: "0", label: "Off" },
          { value: "5", label: "5 minutes before" },
          { value: "10", label: "10 minutes before" },
          { value: "15", label: "15 minutes before" },
          { value: "30", label: "30 minutes before" }
        ]
        onChanged: function(value) { root.draftReminderMinutes = String(value || "10") }
      }
    }
    Column {
      width: parent.width
      spacing: Style.space(6)
      Button {
        text: root.hoursExpanded ? "▾  Visible hours" : "▸  Visible hours"
        focusable: true
        onClicked: root.hoursExpanded = !root.hoursExpanded
      }
      SettingsRangeRow {
        visible: root.hoursExpanded
        label: "Week"
        hint: "Hour range shown in week and work week views."
        startValue: String(root.draftCustomWeekStartHour)
        endValue: String(root.draftCustomWeekEndHour)
        onStartChanged: function(value) { root.draftCustomWeekStartHour = parseInt(value, 10) }
        onEndChanged: function(value) { root.draftCustomWeekEndHour = parseInt(value, 10) }
      }
      SettingsRangeRow {
        visible: root.hoursExpanded
        label: "Day"
        hint: "Hour range shown in day view."
        startValue: String(root.draftCustomDayStartHour)
        endValue: String(root.draftCustomDayEndHour)
        onStartChanged: function(value) { root.draftCustomDayStartHour = parseInt(value, 10) }
        onEndChanged: function(value) { root.draftCustomDayEndHour = parseInt(value, 10) }
      }
    }
    SettingsSection {
      title: "Calendars"
      statusText: calendarService && calendarService.pendingRemoveId ? "Removing…" : (calendarService && calendarService.removeError ? calendarService.removeError : (calendarService && calendarService.syncing ? "Syncing" : ""))
      PopupLabel {
        text: "Save to apply names and colors. Calendar actions take effect immediately."
        font.pixelSize: Style.font.caption
        color: root.secondaryText
      }
      Repeater {
        model: calendarService ? calendarService.calendars : []
        SettingsCalendarRow {
          required property var modelData
          required property int index
          calendar: modelData
          calendarIndex: index
        }
      }
      Row {
        visible: !root.showingSetup
        spacing: Style.space(8)
        Button {
          focusable: true
          text: "Add calendar"
          bordered: true
          onClicked: root.startSetup()
        }
        Button {
          focusable: true
          readonly property int hiddenCount: calendarService ? calendarService.hiddenCalendarCount : 0
          visible: hiddenCount > 0
          text: hiddenCount === 1 ? "Show 1 hidden calendar" : "Show " + hiddenCount + " hidden calendars"
          bordered: true
          onClicked: if (calendarService) calendarService.restoreHiddenCalendars()
        }
      }
      Column {
        id: setupForm
        visible: root.showingSetup
        width: parent.width
        spacing: Style.space(8)
        Text {
          width: parent.width
          text: "Add calendar"
          color: Commons.Color.foreground
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }
        Flow {
          width: parent.width
          spacing: Style.space(6)
          Button { focusable: true; text: "CalDAV"; bordered: true; selected: root.setupKind === "caldav"; onClicked: root.setupKind = "caldav" }
          Button { focusable: true; text: "iCalendar"; bordered: true; selected: root.setupKind === "webcal"; onClicked: root.setupKind = "webcal" }
          Button { focusable: true; text: "On this computer"; bordered: true; selected: root.setupKind === "local"; onClicked: root.setupKind = "local" }
        }
        Text {
          width: parent.width
          text: root.setupKind === "local"
            ? "Creates a calendar that stays on this computer."
            : (root.setupKind === "webcal"
              ? "Subscribes to a read-only iCalendar feed."
              : "iCloud, Nextcloud, Fastmail, and other CalDAV servers.")
          color: Commons.Color.foreground
          wrapMode: Text.WordWrap
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.caption
        }
        TextField {
          width: parent.width
          text: root.setupName
          placeholderText: "Display name"
          onTextChanged: root.setupName = text
          onAccepted: root.commitSetup()
        }
        TextField {
          visible: root.setupKind === "caldav" || root.setupKind === "webcal"
          width: parent.width
          text: root.setupUrl
          placeholderText: root.setupKind === "webcal" ? "iCalendar URL" : "CalDAV URL"
          onTextChanged: root.setupUrl = text
          onAccepted: root.commitSetup()
        }
        TextField {
          visible: root.setupKind === "caldav"
          width: parent.width
          text: root.setupUser
          placeholderText: "Username / email"
          onTextChanged: root.setupUser = text
          onAccepted: root.commitSetup()
        }
        TextField {
          visible: root.setupKind === "caldav"
          width: parent.width
          text: root.setupPassword
          placeholderText: "Password or app-specific password"
          password: true
          onTextChanged: root.setupPassword = text
          onAccepted: root.commitSetup()
        }
        Text {
          visible: root.setupError !== "" || (calendarService && calendarService.setupStatus !== "")
          width: parent.width
          text: root.setupError || (calendarService ? calendarService.setupStatus : "")
          textFormat: Text.PlainText
          color: root.setupError !== "" ? Commons.Color.urgent : Commons.Color.accent
          wrapMode: Text.WordWrap
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
        Row {
          spacing: Style.space(8)
          Button {
            focusable: true
            text: root.setupKind === "local" ? "Create calendar" : (root.setupKind === "webcal" ? "Add subscription" : "Add CalDAV source")
            onClicked: root.commitSetup()
          }
          Button { focusable: true; text: "Cancel"; bordered: true; onClicked: root.cancelSetup() }
        }
      }
    }
    actions: Item {
      anchors.fill: parent
      Button {
        anchors.bottom: parent.bottom
        text: "Restore defaults"
        focusable: true
        onClicked: root.restoreSettingsDefaults()
      }
      Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Style.space(8)
        Button { text: "Cancel"; focusable: true; onClicked: root.requestCancelSettings() }
        Button {
          id: saveSettingsButton
          text: "Save changes"
          selected: enabled
          opacity: enabled ? 1 : 0.5
          enabled: root.settingsChanged && !root.settingsError
          focusable: true
          bordered: true
          onClicked: root.saveSettings()
        }
      }
    }
  }

  component SettingsSection: Column {
    id: settingsSection
    property string title: ""
    property string statusText: ""
    default property alias content: body.children

    width: parent ? parent.width : 0
    spacing: Style.space(10)

    Column {
      width: parent.width
      spacing: Style.space(4)

      Row {
        spacing: Style.space(8)
        Text {
          text: settingsSection.title
          color: Commons.Color.accent
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }
        Text {
          visible: settingsSection.statusText !== ""
          text: settingsSection.statusText
          color: root.secondaryText
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }
      Rectangle {
        width: parent.width
        height: 1
        color: Commons.Color.accent
      }
    }
    Column {
      id: body
      width: parent.width
      spacing: Style.space(6)
    }
  }

  component SettingsCalendarRow: Row {
    id: settingsCalendarRow
    property var calendar: ({})
    property int calendarIndex: 0

    width: parent ? parent.width : 0
    spacing: Style.space(8)
    height: Style.spacing.controlHeight

    readonly property string calendarId: calendar && calendar.id ? calendar.id : ""
    readonly property string sourceLabel: Model.providerLabel(calendar ? calendar.provider : "", calendar ? calendar.host : "") + (calendar && calendar.readonly ? " · read-only" : "")
    readonly property string currentName: Model.calendarDisplayName(calendar, root.draftCalendarNames)
    readonly property string currentColor: Model.calendarDisplayColor(calendar, root.draftCalendarColors, calendarIndex)
    readonly property bool removable: Model.canRemoveCalendar(calendar)
    readonly property bool hideable: Model.canHideCalendar(calendar)
    readonly property bool hasAction: removable || hideable

    Rectangle {
      width: Style.space(22)
      height: Style.space(22)
      radius: width / 2
      anchors.verticalCenter: parent.verticalCenter
      color: settingsCalendarRow.currentColor || Commons.Color.accent
      id: colorButton
      activeFocusOnTab: true
      Accessible.role: Accessible.Button
      Accessible.name: settingsCalendarRow.currentName + " color"
      Keys.onReturnPressed: colorPopup.open()
      Keys.onEnterPressed: colorPopup.open()
      Keys.onSpacePressed: colorPopup.open()
      border.width: activeFocus ? 4 : 2
      border.color: activeFocus ? Commons.Color.accent : Commons.Color.foreground

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: colorPopup.open()
      }

      Popup {
        id: colorPopup
        focus: true
        onOpened: {
          contentItem.current = Math.max(0, root.calendarColorPalette.indexOf(settingsCalendarRow.currentColor))
          contentItem.forceActiveFocus()
        }
        onClosed: colorButton.forceActiveFocus()
        y: parent.height + Style.space(4)
        padding: Style.space(6)
        modal: false
        dim: false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
          color: Commons.Color.popups.background
          border.color: Commons.Color.accent
          border.width: 1
          radius: Style.cornerRadius
        }
        contentItem: Row {
          property int current: 0
          Keys.onLeftPressed: current = Math.max(0, current - 1)
          Keys.onRightPressed: current = Math.min(root.calendarColorPalette.length - 1, current + 1)
          Keys.onReturnPressed: {
            root.setDraftCalendarColor(settingsCalendarRow.calendarId, root.calendarColorPalette[current])
            colorPopup.close()
          }
          spacing: Style.space(6)
          Repeater {
            model: root.calendarColorPalette
            Rectangle {
              required property var modelData
              width: Style.space(16)
              height: Style.space(16)
              radius: width / 2
              color: modelData
              required property int index
              border.width: index === parent.current ? 3 : 1
              border.color: index === parent.current ? Commons.Color.foreground : Util.alpha(Commons.Color.foreground, 0.35)
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.setDraftCalendarColor(settingsCalendarRow.calendarId, parent.modelData)
                  colorPopup.close()
                }
              }
            }
          }
        }
      }
    }
    TextField {
      width: Style.space(200)
      height: Style.spacing.controlHeight
      verticalPadding: Math.max(2, Math.round((Style.spacing.controlHeight - font.pixelSize) / 2) - 2)
      text: root.draftCalendarNames[settingsCalendarRow.calendarId] ?? settingsCalendarRow.currentName
      placeholderText: "Calendar name"
      onTextEdited: root.setDraftCalendarName(settingsCalendarRow.calendarId, text)
    }
    Text {
      id: sourceText
      elide: Text.ElideRight
      width: Math.min(implicitWidth, Math.max(0, parent.width - Style.space(230) - removeCalendarButton.width - parent.spacing * 4))
      anchors.verticalCenter: parent.verticalCenter
      text: settingsCalendarRow.sourceLabel
      textFormat: Text.PlainText
      color: Commons.Color.foreground
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.font.caption
    }
    Item {
      width: Math.max(Style.space(8), parent.width - Style.space(222) - sourceText.width - (settingsCalendarRow.hasAction ? removeCalendarButton.implicitWidth : 0) - parent.spacing * (settingsCalendarRow.hasAction ? 4 : 3))
      height: 1
    }
    Button {
      focusable: true
      id: removeCalendarButton
      visible: settingsCalendarRow.hasAction
      enabled: !!calendarService && !root.writeBusy
      anchors.verticalCenter: parent.verticalCenter
      readonly property bool pending: !!calendarService && calendarService.pendingRemoveId === settingsCalendarRow.calendarId
      text: pending ? "Working…" : Model.calendarAction(settingsCalendarRow.calendar)
      bordered: true
      onClicked: root.requestCalendarRemoval(settingsCalendarRow.calendar)
    }
  }

  component SettingsHintLabel: Text {
    id: hintLabel
    property string hint: ""

    color: Commons.Color.foreground
    font.family: root.bar ? root.bar.fontFamily : Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.bold: true

    MouseArea {
      id: hintMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: hintLabel.hint !== ""
    }
    PanelToolTip {
      visible: hintMouse.containsMouse && hintLabel.hint !== ""
      text: hintLabel.hint
      fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
    }
  }

  component SettingsChoiceRow: Item {
    id: settingsChoiceRow
    property string label: ""
    property string hint: ""
    property string value: ""
    property var options: []
    signal changed(string value)

    width: parent ? parent.width : 0
    height: Math.max(choiceLabel.implicitHeight, choiceButtons.implicitHeight)

    SettingsHintLabel {
      id: choiceLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: settingsChoiceRow.label
      hint: settingsChoiceRow.hint
    }
    Row {
      id: choiceButtons
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)
      Repeater {
        model: settingsChoiceRow.options
        Button {
          focusable: true
          required property var modelData
          text: modelData.label
          selected: String(modelData.value) === settingsChoiceRow.value
          onClicked: settingsChoiceRow.changed(String(modelData.value))
        }
      }
    }
  }

  component SettingsDropdownRow: Item {
    id: settingsDropdownRow
    property string label: ""
    property string hint: ""
    property string value: ""
    property var options: []
    signal changed(string value)

    width: parent ? parent.width : 0
    height: Math.max(dropdownLabel.implicitHeight, Style.spacing.controlHeight)

    SettingsHintLabel {
      id: dropdownLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: settingsDropdownRow.label
      hint: settingsDropdownRow.hint
    }
    Dropdown {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(240)
      height: Style.spacing.controlHeight
      showLabel: false
      id: choiceDropdown
      value: settingsDropdownRow.value
      options: settingsDropdownRow.options
      foreground: Commons.Color.foreground
      background: Commons.Color.popups.background
      onChanged: function(value) {
        settingsDropdownRow.changed(value)
        choiceDropdown.value = Qt.binding(function() { return settingsDropdownRow.value })
      }
    }
  }

  component SettingsRangeRow: Item {
    id: settingsRangeRow
    property string label: ""
    property string hint: ""
    property string startValue: ""
    property string endValue: ""
    signal startChanged(string value)
    signal endChanged(string value)

    width: parent ? parent.width : 0
    height: Math.max(rangeLabel.implicitHeight, Style.spacing.controlHeight)

    SettingsHintLabel {
      id: rangeLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: settingsRangeRow.label
      hint: settingsRangeRow.hint
    }
    Row {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)
      Dropdown {
        width: Style.space(140)
        height: Style.spacing.controlHeight
        showLabel: false
        id: startDropdown
        value: settingsRangeRow.startValue
        options: root.hourChoices(false, root.draftTimeFormat)
        foreground: Commons.Color.foreground
        background: Commons.Color.popups.background
        onChanged: function(value) {
          settingsRangeRow.startChanged(value)
          startDropdown.value = Qt.binding(function() { return settingsRangeRow.startValue })
        }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: "–"
        color: Commons.Color.foreground
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
      }
      Dropdown {
        width: Style.space(140)
        height: Style.spacing.controlHeight
        showLabel: false
        id: endDropdown
        value: settingsRangeRow.endValue
        options: root.hourChoices(true, root.draftTimeFormat)
        foreground: Commons.Color.foreground
        background: Commons.Color.popups.background
        onChanged: function(value) {
          settingsRangeRow.endChanged(value)
          endDropdown.value = Qt.binding(function() { return settingsRangeRow.endValue })
        }
      }
    }
  }

  component ViewButton: Rectangle {
    id: viewButton
    property string text: ""
    property bool selected: false

    signal clicked()
    signal doubleClicked()

    implicitWidth: Math.ceil(boldMetrics.advanceWidth) + Style.spacing.controlPaddingX * 2 + Style.space(2)
    implicitHeight: label.implicitHeight + Style.spacing.controlPaddingY * 2 + Style.space(2)
    radius: Style.cornerRadius
    color: mouse.pressed ? Style.pressedFillFor(Commons.Color.foreground, Commons.Color.accent)
      : mouse.containsMouse ? Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent)
      : selected ? Style.selectedFillFor(Commons.Color.foreground, Commons.Color.accent)
      : "transparent"

    TextMetrics { id: boldMetrics; text: viewButton.text; font.family: label.font.family; font.pixelSize: Style.font.body; font.bold: true }
    Text {
      id: label
      anchors.centerIn: parent
      text: viewButton.text
      color: viewButton.selected ? Style.selectedStateColor(Commons.Color.foreground, Commons.Color.accent) : Commons.Color.foreground
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.font.body
      font.bold: viewButton.selected
    }

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: viewButton.clicked()
      onDoubleClicked: viewButton.doubleClicked()
    }
  }

  component MonthOverflow: Rectangle {
    id: overflow
    required property var day
    required property color dayFill
    implicitWidth: Math.max(Style.space(24), extraLabel.implicitWidth + Style.space(8))
    radius: Style.space(3)
    color: Qt.tint(dayFill, Util.alpha(Commons.Color.accent, moreMouse.pressed ? 0.36 : moreMouse.containsMouse ? 0.26 : 0.14))

    Text {
      id: extraLabel
      anchors.centerIn: parent
      text: "+" + Commons.I18n.formatNumber(overflow.day.extra)
      textFormat: Text.PlainText
      color: root.ink(overflow.color)
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: root.chipFontSize
      font.bold: true
    }
    MouseArea {
      id: moreMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.showAgenda(overflow.day.key, overflow, null, overflow.day.previews.length)
    }
    PanelToolTip {
      visible: !agenda.visible && moreMouse.containsMouse
      text: moreMouse.containsMouse ? Model.monthOverflowText(overflow.day, root.eventGroups, root.timeFormat) : ""
      fontFamily: extraLabel.font.family
    }
  }

  component MonthView: Column {
    id: monthView
    spacing: Style.space(4)
    readonly property int weekNumberWidth: root.showWeekNumbers ? Style.space(32) : 0
    readonly property int weekNumberGap: root.showWeekNumbers ? Style.space(4) : 0
    readonly property int dayHeight: Style.space(80)
    readonly property int verticalInset: Style.space(2)
    readonly property int rowGap: Style.space(1)
    readonly property int headerHeight: Math.max(Style.space(16), Math.ceil(dateMetrics.height))
    readonly property var preview: Model.monthPreviewLayout(dayHeight - 2 * verticalInset - headerHeight, Math.ceil(chipMetrics.height), rowGap)

    FontMetrics {
      id: dateMetrics
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
    }
    FontMetrics {
      id: chipMetrics
      font.family: dateMetrics.font.family
      font.pixelSize: root.chipFontSize
    }

    Row {
      spacing: Style.space(4)
      Text { visible: root.showWeekNumbers; width: monthView.weekNumberWidth; text: "W"; color: Commons.Color.foreground; horizontalAlignment: Text.AlignHCenter; font.pixelSize: Style.font.bodySmall }
      Repeater {
        model: Model.weekdayOrder(root.weekStart)
        Text {
          required property int modelData
          width: (monthView.width - monthView.weekNumberWidth - monthView.weekNumberGap - Style.space(24)) / 7
          text: root.weekdayLabel(modelData)
          color: Commons.Color.foreground
          horizontalAlignment: Text.AlignHCenter
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }
    }

    Repeater {
      model: Model.monthGrid(root.viewYear, root.viewMonth, root.weekStart, root.todayKey, root.eventGroups, monthView.preview.rows)
      Row {
        required property var modelData
        spacing: Style.space(4)
        Text {
          visible: root.showWeekNumbers
          width: monthView.weekNumberWidth
          height: monthView.dayHeight
          text: modelData.week
          color: Commons.Color.foreground
          verticalAlignment: Text.AlignVCenter
          horizontalAlignment: Text.AlignHCenter
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
        Repeater {
          model: modelData.days
          Rectangle {
            id: monthDay
            required property var modelData
            width: (monthView.width - monthView.weekNumberWidth - monthView.weekNumberGap - Style.space(24)) / 7
            height: monthView.dayHeight
            radius: Style.cornerRadius
            color: modelData.key === root.selectedKey ? Util.alpha(Commons.Color.accent, 0.22) : Style.normalFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
            border.color: modelData.key === root.selectedKey ? Commons.Color.accent : "transparent"
            border.width: modelData.key === root.selectedKey ? 1 : 0

            // Give long titles a second line only after every preview has a row.
            readonly property var wrappedRows: {
              var events = modelData.previews
              var spare = monthView.preview.rows - events.length
              var available = dayContent.width - root.chipLeftInset - root.chipRightInset
              var wrapped = []
              for (var i = 0; i < events.length && wrapped.length < spare; i++) {
                if (/\s/.test(events[i].title) && chipMetrics.advanceWidth(events[i].title) > available) wrapped.push(i)
              }
              return wrapped
            }

            MouseArea {
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              onClicked: function(mouse) {
                if (eventMenu.opened) {
                  root.closeEventMenu()
                  return
                }
                root.selectedKey = monthDay.modelData.key
                if (mouse.button === Qt.RightButton) root.startCreatingEvent()
              }
              onDoubleClicked: root.openDay(monthDay.modelData.key)
            }

            Column {
              id: dayContent
              anchors.fill: parent
              anchors.margins: Style.space(3)
              anchors.topMargin: monthView.verticalInset
              anchors.bottomMargin: monthView.verticalInset
              spacing: monthView.rowGap

              Item {
                width: parent.width
                height: monthView.headerHeight
                Rectangle {
                  visible: monthDay.modelData.today
                  anchors.left: parent.left
                  width: parent.height
                  height: parent.height
                  radius: width / 2
                  color: Commons.Color.accent
                }
                Text {
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.height
                  horizontalAlignment: Text.AlignHCenter
                  text: Commons.I18n.formatNumber(monthDay.modelData.day)
                  textFormat: Text.PlainText
                  color: monthDay.modelData.today ? root.ink(Commons.Color.accent) : root.ink(Qt.tint(root.surface, monthDay.color))
                  font.family: dateMetrics.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: monthDay.modelData.today || monthDay.modelData.key === root.selectedKey
                }

                Loader {
                  active: monthDay.modelData.extra > 0
                  anchors.right: parent.right
                  height: parent.height
                  sourceComponent: MonthOverflow {
                    day: monthDay.modelData
                    dayFill: Qt.tint(root.surface, monthDay.color)
                  }
                }
              }

              Repeater {
                model: monthDay.modelData.previews
                EventCard {
                  required property var modelData
                  required property int index
                  width: parent.width
                  wrapChip: monthDay.wrappedRows.indexOf(index) !== -1
                  height: wrapChip ? 2 * monthView.preview.height + monthView.rowGap : monthView.preview.height
                  mode: "chip"
                  dimmed: !monthDay.modelData.inMonth
                  event: modelData
                  onClicked: function(mouse) {
                    root.selectedKey = monthDay.modelData.key
                    root.handleEventClick(event, mouse, this)
                  }
                }
              }
            }
          }
        }
      }
    }

  }

  component DayPanel: Rectangle {
    id: dayPanelRoot
    radius: Style.cornerRadius
    color: Style.normalFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)

    Column {
      anchors.fill: parent
      anchors.margins: Style.space(8)
      spacing: Style.space(8)

      Text {
        id: dayPanelTitle
        width: parent.width
        text: Qt.formatDate(Model.dateFromKey(root.selectedKey, root.today), "dddd, MMM d")
        color: Commons.Color.foreground
        elide: Text.ElideRight
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }

      Flickable {
        width: parent.width
        height: Math.max(0, parent.height - dayPanelTitle.height - parent.spacing)
        contentWidth: width
        contentHeight: dayEventList.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        EventList {
          id: dayEventList
          width: parent.width
          events: root.selectedEvents
          emptyText: "No events for this day."
        }
      }
    }
  }

  // Counts for events before or after the visible hours. Each opens the day's
  // agenda, so the hours below stay where they are.
  component OutsideHours: Item {
    id: outside
    required property var grid
    required property string period
    height: Style.space(18)
    Repeater {
      model: outside.grid.outside
      Button {
        required property var modelData
        required property int index
        readonly property int count: modelData[outside.period].length
        visible: count > 0
        x: outside.grid.gridLeft + index * (width + outside.grid.columnGap)
        y: outside.period === "earlier" ? (outside.grid.allDayCounts[index] || 0) * Style.space(18) : 0
        width: outside.grid.columnWidth()
        height: parent.height
        horizontalPadding: Style.space(2)
        verticalPadding: 0
        fontSize: Style.font.caption
        text: count + (outside.period === "earlier" ? " earlier" : " later")
        onClicked: root.showAgenda(Model.keyForDate(root.viewDays[index]), this, modelData[outside.period], 0)
      }
    }
  }

  component TimeGridView: Item {
    id: timeGridView
    readonly property alias scroller: hours
    readonly property int hourStart: root.viewMode === "day" ? root.dayStartHour : (root.viewMode === "work-week" ? root.workWeekStartHour : root.weekStartHour)
    readonly property int hourEnd: root.viewMode === "day" ? root.dayEndHour : (root.viewMode === "work-week" ? root.workWeekEndHour : root.weekEndHour)
    readonly property int hourCount: hourEnd - hourStart
    // Fill the frame; scroll only when the range is too long to stay readable.
    readonly property int hourHeight: Math.max(root.viewMode === "day" ? Style.space(50) : Style.space(36),
      Math.floor((hours.height - hoursInset) / hourCount))
    readonly property int hoursInset: Style.space(6)
    readonly property int gridLeft: Style.space(48)
    readonly property int gridRight: Style.space(8)
    readonly property int columnGap: Style.space(4)
    readonly property var layouts: root.viewDays.map(function(day) {
      return Model.timeGridDay(root.eventGroups, Model.keyForDate(day), timeGridView.hourStart, timeGridView.hourEnd, Style.space(22) / timeGridView.hourHeight)
    })

    // Separate from the layouts, which depend on the row height these help decide.
    readonly property var outside: root.viewDays.map(function(day) {
      return Model.timeGridDay(root.eventGroups, Model.keyForDate(day), timeGridView.hourStart, timeGridView.hourEnd, 0)
    })

    // Start near now, or near the first event on other dates.
    function showRelevantHours() {
      Qt.callLater(function() {
        if (root.viewMode === "month") return
        var first = nowInView ? nowHour - 1 : layouts.reduce(function(hour, day) {
          return day.segments.reduce(function(h, segment) { return Math.min(h, segment.startHour) }, hour)
        }, 9) - 0.5
        hours.cancelFlick()
        hours.contentY = Math.max(0, Math.min(yForHour(first), hours.contentHeight - hours.height))
      })
    }

    function columnWidth() {
      return Math.max(1, (timeGridView.width - timeGridView.gridLeft - timeGridView.gridRight - Math.max(0, root.viewDays.length - 1) * timeGridView.columnGap) / Math.max(1, root.viewDays.length))
    }

    function hourForY(y) {
      var halfHour = timeGridView.hourHeight / 2
      var gridHeight = timeGridView.hourCount * timeGridView.hourHeight
      var slots = Math.floor(Math.max(0, Math.min(gridHeight - 1, y)) / halfHour)
      return Math.max(timeGridView.hourStart, Math.min(timeGridView.hourEnd, timeGridView.hourStart + slots / 2))
    }

    function yForHour(hour) {
      return (hour - timeGridView.hourStart) * timeGridView.hourHeight
    }

    readonly property real nowHour: root.now.getHours() + root.now.getMinutes() / 60 + root.now.getSeconds() / 3600
    readonly property int nowDayIndex: {
      var key = Model.keyForDate(root.now)
      for (var i = 0; i < root.viewDays.length; i++) {
        if (Model.keyForDate(root.viewDays[i]) === key) return i
      }
      return -1
    }
    readonly property bool nowInView: nowDayIndex >= 0 && nowHour >= hourStart && nowHour <= hourEnd
    readonly property var allDayCounts: root.viewDays.map(function(day) {
      return Model.allDayEventsForDay(root.eventGroups, Model.keyForDate(day)).length
    })
    // One row is always kept, so a first all-day or early event moves nothing.
    readonly property int bandRows: allDayCounts.reduce(function(rows, count, day) {
      return Math.max(rows, count + (outside[day]?.earlier.length ? 1 : 0))
    }, 1)

    Item {
      id: dayHeaders
      width: parent.width
      height: Style.space(42)
      Repeater {
        model: root.viewDays
        Item {
          required property date modelData
          required property int index
          readonly property string key: Model.keyForDate(modelData)
          readonly property bool isToday: key === root.todayKey
          readonly property bool isSelected: key === root.selectedKey
          readonly property color headerText: root.ink(isSelected ? Qt.tint(root.surface, selectionFill.color) : root.surface)
          x: timeGridView.gridLeft + index * (timeGridView.columnWidth() + timeGridView.columnGap)
          width: timeGridView.columnWidth()
          height: parent.height

          Rectangle {
            id: selectionFill
            anchors.fill: parent
            radius: Style.cornerRadius
            visible: parent.isSelected
            color: Util.alpha(Commons.Color.accent, 0.22)
            border.color: Commons.Color.accent
            border.width: 1
          }

          Column {
            anchors.centerIn: parent
            spacing: Style.space(1)
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: Qt.formatDate(modelData, root.viewMode === "day" ? "dddd" : "ddd")
              color: headerText
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption
            }
            Item {
              width: Style.space(20)
              height: Style.space(20)
              anchors.horizontalCenter: parent.horizontalCenter
              Rectangle {
                visible: isToday
                anchors.fill: parent
                radius: width / 2
                color: Commons.Color.accent
              }
              Text {
                anchors.centerIn: parent
                text: modelData.getDate()
                color: isToday ? root.ink(Commons.Color.accent) : headerText
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: isToday || isSelected
              }
            }
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.selectedKey = parent.key
          }
        }
      }
    }

    Flickable {
      id: band
      anchors.top: dayHeaders.bottom
      anchors.topMargin: Style.space(4)
      width: parent.width
      height: Math.min(timeGridView.bandRows, 5.5) * Style.space(18) + Style.space(2)
      contentWidth: width
      contentHeight: timeGridView.bandRows * Style.space(18) + Style.space(2)
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ScrollBar {}

      Text {
        visible: timeGridView.allDayCounts.some(function(count) { return count > 0 })
        width: timeGridView.gridLeft - timeGridView.columnGap
        height: Style.space(20)
        text: "All day"
        color: Commons.Color.foreground
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.caption
      }

      Repeater {
        model: root.viewDays
        Item {
          id: allDayColumn
          required property date modelData
          required property int index
          x: timeGridView.gridLeft + index * (timeGridView.columnWidth() + timeGridView.columnGap)
          width: timeGridView.columnWidth()
          height: band.contentHeight
          Column {
            anchors.fill: parent
            anchors.margins: Style.space(2)
            spacing: Style.space(2)
            Repeater {
              model: Model.allDayEventsForDay(root.eventGroups, Model.keyForDate(allDayColumn.modelData))
              EventCard {
                required property var modelData
                width: parent.width
                height: Style.space(16)
                mode: "chip"
                event: modelData
                onClicked: function(mouse) { root.handleEventClick(event, mouse, this) }
              }
            }
          }
        }
      }
      OutsideHours {
        grid: timeGridView
        period: "earlier"
        width: parent.width
        y: Style.space(1)
      }
    }

    Flickable {
      id: hours
      anchors.top: band.bottom
      anchors.bottom: parent.bottom
      // Kept whenever later events are possible, so the hours never resize for one.
      anchors.bottomMargin: timeGridView.hourEnd < 24 ? Style.space(22) : 0
      width: parent.width
      contentWidth: width
      contentHeight: hourGrid.y + hourGrid.height
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ScrollBar {}

      Item {
        id: hourGrid
        y: timeGridView.hoursInset
        width: parent.width
        height: timeGridView.hourCount * timeGridView.hourHeight

        Repeater {
          model: timeGridView.hourCount + 1
          Text {
            required property int index
            x: 0
            y: index * timeGridView.hourHeight - (index === timeGridView.hourCount ? implicitHeight - Style.space(2) : Style.space(6))
            width: timeGridView.gridLeft - timeGridView.columnGap
            text: Model.formatHourLabel(index + timeGridView.hourStart, root.timeFormat)
            color: root.secondaryText
            horizontalAlignment: Text.AlignRight
            font.family: root.bar ? root.bar.fontFamily : Style.font.family
            font.pixelSize: Style.font.caption
            opacity: timeGridView.nowInView && Math.abs(index * timeGridView.hourHeight - timeGridView.yForHour(timeGridView.nowHour)) < Style.space(14) ? 0 : 1
          }
        }

        Rectangle {
          z: 5
          visible: timeGridView.nowInView
          x: timeGridView.gridLeft
          y: timeGridView.yForHour(timeGridView.nowHour) - 1
          width: parent.width - timeGridView.gridLeft - timeGridView.gridRight
          height: 2
          color: Commons.Color.urgent
        }

        Rectangle {
          z: 6
          visible: timeGridView.nowInView
          width: Style.space(8)
          height: Style.space(8)
          radius: width / 2
          color: Commons.Color.urgent
          x: timeGridView.gridLeft + timeGridView.nowDayIndex * (timeGridView.columnWidth() + timeGridView.columnGap) - width / 2
          y: timeGridView.yForHour(timeGridView.nowHour) - height / 2
        }

        Text {
          z: 7
          visible: timeGridView.nowInView
          x: Math.max(0, timeGridView.gridLeft - timeGridView.columnGap - implicitWidth)
          y: timeGridView.yForHour(timeGridView.nowHour) - implicitHeight / 2
          text: Model.formatClockTime(root.now.getHours(), root.now.getMinutes(), root.timeFormat)
          color: Model.contrastingForeground(root.surface, Commons.Color.urgent, Commons.Color.foreground)
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          wrapMode: Text.NoWrap
        }

        Repeater {
          model: root.viewDays
          Item {
            id: dayColumn
            required property date modelData
            required property int index
            property string key: Model.keyForDate(modelData)
            x: timeGridView.gridLeft + index * (timeGridView.columnWidth() + timeGridView.columnGap)
            y: 0
            width: timeGridView.columnWidth()
            height: parent.height

            Rectangle {
              z: 0
              anchors.fill: parent
              visible: dayColumn.key === root.selectedKey
              color: Util.alpha(Commons.Color.accent, 0.08)
            }

            Repeater {
              model: timeGridView.hourCount
              Rectangle {
                required property int index
                y: index * timeGridView.hourHeight
                width: parent.width
                height: timeGridView.hourHeight
                color: index % 2 === 0 ? Style.normalFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent) : Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent)
                border.color: Util.alpha(Commons.Color.muted, 0.35)
                border.width: 1
              }
            }

            Rectangle {
              z: 1
              visible: root.draggingTimeSelection && root.dragDayKey === dayColumn.key
              x: Style.space(3)
              y: timeGridView.yForHour(Math.min(root.dragStartHour, root.dragEndHour))
              width: parent.width - Style.space(6)
              height: Math.max(Style.space(12), Math.abs(root.dragEndHour - root.dragStartHour) * timeGridView.hourHeight)
              radius: Style.cornerRadius
              color: Util.alpha(Commons.Color.accent, 0.45)
              border.color: Commons.Color.accent
              border.width: 1
            }

            MouseArea {
              z: 2
              anchors.fill: parent
              cursorShape: Qt.CrossCursor
              preventStealing: true
              onPressed: function(mouse) { root.beginTimeSelection(dayColumn.key, timeGridView.hourForY(mouse.y)) }
              onPositionChanged: function(mouse) { root.updateTimeSelection(timeGridView.hourForY(mouse.y)) }
              onReleased: root.finishTimeSelection()
              onCanceled: {
                root.draggingTimeSelection = false
                root.dragDayKey = ""
              }
            }

            Repeater {
              model: timeGridView.layouts[dayColumn.index]?.segments || []
              EventCard {
                z: 4
                required property var modelData
                readonly property real laneGap: Style.space(3)
                readonly property real laneWidth: (parent.width - Style.space(6) - (modelData.lanes - 1) * laneGap) / modelData.lanes
                x: Style.space(3) + modelData.lane * (laneWidth + laneGap)
                y: timeGridView.yForHour(modelData.startHour)
                width: laneWidth
                height: Math.max(1, (modelData.displayEnd - modelData.startHour) * timeGridView.hourHeight)
                mode: "block"
                event: modelData.event
                group: modelData.group || null
                onClicked: function(mouse) {
                  if (group) root.showAgenda(dayColumn.key, this, group, 0)
                  else root.handleEventClick(event, mouse, this)
                }
              }
            }
          }
        }
      }
    }

    OutsideHours {
      anchors.bottom: parent.bottom
      grid: timeGridView
      period: "later"
      width: parent.width
    }
  }

  component EventCard: Rectangle {
    id: card
    property var event: ({})
    property string mode: "row"
    property bool wrapChip: false
    property bool dimmed: false
    signal clicked(var mouse)

    readonly property color accentColor: root.eventColor(card.event)
    readonly property bool saving: !!(event && event.status === "saving")
    readonly property bool cancelled: !group && Model.eventIsCancelled(event)
    property var group: null
    readonly property bool showTime: !group && mode === "block" && height >= Style.space(36)
    readonly property bool wrapTitle: !group && mode === "block" && height >= Style.space(54)
    readonly property bool showJoin: !group && mode !== "chip" && !!event?.meetingUrl && width >= Style.space(124) && height >= Style.space(22)
    readonly property int trailing: showJoin ? joinAction.implicitWidth + Style.space(14) : Style.space(4)
    readonly property real fillStrength: (cardMouse.containsMouse ? 0.82 : 0.72) * (dimmed ? 0.65 : 1) * (saving ? 0.72 : 1)
    readonly property color labelColor: root.ink(color)

    clip: true
    radius: mode === "chip" ? Style.space(3) : Style.cornerRadius
    border.width: card.saving ? 1 : 0
    border.color: Commons.Color.accent
    color: Qt.tint(root.surface, Util.alpha(card.accentColor, card.fillStrength))

    Rectangle {
      width: Style.space(3)
      height: parent.height
      radius: Style.space(2)
      color: card.accentColor
    }

    Column {
      visible: card.mode === "block"
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: card.trailing
      anchors.topMargin: card.height < Style.space(22) ? 0 : Style.space(4)
      anchors.bottomMargin: Style.space(4)
      spacing: Style.space(1)
      Text {
        width: parent.width
        text: card.group ? card.group.length + " events ›" : (card.event?.title || "")
        textFormat: Text.PlainText
        font.strikeout: card.cancelled
        color: card.labelColor
        wrapMode: card.wrapTitle ? Text.WordWrap : Text.NoWrap
        maximumLineCount: card.wrapTitle ? 2 : 1
        elide: Text.ElideRight
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }
      Text {
        visible: card.showTime
        width: parent.width
        text: root.eventTimeRange(card.event)
        textFormat: Text.PlainText
        color: card.labelColor
        elide: Text.ElideRight
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Text {
      id: joinAction
      visible: card.showJoin
      z: 8
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.margins: Style.space(4)
      text: "Join"
      color: card.labelColor
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
      font.underline: true
      MouseArea {
        anchors.fill: parent
        anchors.margins: -Style.space(4)
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          mouse.accepted = true
          root.joinEvent(card.event)
        }
      }
    }

    Text {
      visible: card.mode === "chip"
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: root.chipLeftInset
      anchors.rightMargin: root.chipRightInset
      text: (card.event && card.event.title) || ""
      textFormat: Text.PlainText
      font.strikeout: card.cancelled
      color: card.labelColor
      wrapMode: card.wrapChip ? Text.WordWrap : Text.NoWrap
      maximumLineCount: card.wrapChip ? 2 : 1
      elide: Text.ElideRight
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: root.chipFontSize
    }

    Row {
      visible: card.mode === "row"
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: card.trailing
      spacing: Style.space(6)
      Text {
        width: Style.space(56)
        anchors.verticalCenter: parent.verticalCenter
        text: Model.eventListTime(card.event, root.selectedKey, root.timeFormat)
        textFormat: Text.PlainText
        color: card.labelColor
        elide: Text.ElideRight
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.caption
      }
      Text {
        width: Math.max(0, parent.width - Style.space(62))
        anchors.verticalCenter: parent.verticalCenter
        text: (card.event && card.event.title) || ""
        textFormat: Text.PlainText
        font.strikeout: card.cancelled
        color: card.labelColor
        elide: Text.ElideRight
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }
    }

    MouseArea {
      id: cardMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) { card.clicked(mouse) }
    }

    PanelToolTip {
      visible: cardMouse.containsMouse && !card.saving && !agenda.visible && !eventMenu.visible
      text: card.group ? "Open agenda" : root.eventTooltip(card.event)
      fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
    }
  }

  component EventList: Column {
    id: eventList
    property var events: []
    property string emptyText: "No events."
    spacing: Style.space(4)

    Repeater {
      model: eventList.events
      EventCard {
        required property var modelData
        width: eventList.width
        height: Style.space(28)
        mode: "row"
        event: modelData
        onClicked: function(mouse) { root.handleEventClick(event, mouse, this) }
      }
    }

    Text {
      visible: events.length === 0 && (!calendarService || calendarService.status !== "loading")
      width: parent.width
      text: emptyText
      color: root.secondaryText
      horizontalAlignment: Text.AlignHCenter
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
    }

    Text {
      visible: calendarService && calendarService.status === "loading"
      width: parent.width
      text: "Loading events..."
      color: root.secondaryText
      horizontalAlignment: Text.AlignHCenter
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
    }
  }
}
