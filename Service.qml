import QtQuick
import Quickshell
import Quickshell.Io
import "CalendarModel.js" as Model
import "Bridge.js" as Bridge

Item {
  id: root

  property var shell: null
  property string provider: "evolution-data-server"
  property var events: []
  property var calendars: []
  property var cachedEvents: []
  property var cachedCalendars: []
  property var eventsByDay: ({})
  property string status: "idle"
  property string errorMessage: ""
  property string errorCode: ""
  property string activeStart: ""
  property string activeEnd: ""
  property var pendingSnapshot: null
  property date lastSyncAt: new Date(NaN)
  property string lastSyncText: "Never synced"
  property bool syncing: false
  property int generation: 0
  property string setupStatus: ""
  property bool setupBusy: false
  property bool ignoreCache: false
  property int liveToken: 0
  property int cacheToken: 0
  property string pendingCreateId: ""
  property var pendingUpdateOriginal: null
  readonly property bool savingEvent: pendingCreateId !== "" || pendingUpdateOriginal !== null
  readonly property bool removing: pendingDelete !== null || pendingRemoveId !== ""
  property var pendingUpdateEvents: []
  property string pendingUpdateScope: ""
  property var pendingDelete: null
  property var suppressedDeletes: []
  property string pendingRemoveId: ""
  property string removeError: ""
  property int hiddenCalendarCount: 0
  property int reminderMinutes: 10
  property string reminderTimeFormat: "12h"
  property var firedReminders: ({})
  property var pendingNotices: []
  property bool remindersReady: false
  property int edsLoadTries: 0
  property int backgroundSyncMs: 5 * 60 * 1000
  readonly property int maxHelperBytes: 8 * 1024 * 1024
  readonly property int maxHelperErrorBytes: 64 * 1024

  signal refreshed()
  signal calendarRemoved(string calendarId)
  signal eventCreated(var event)
  signal eventSaved(bool ok, string message)
  signal setupFinished(bool ok, string message)

  function helperPath() {
    return decodeURIComponent(Qt.resolvedUrl("helper/omarchy-calendar-helper").toString().replace(/^file:\/\//, ""))
  }

  function failMessage(payload, fallback) {
    return Model.plainDisplay((payload && payload.error && payload.error.message) || fallback || "Calendar helper failed", 400)
  }

  function failCode(payload) {
    return String((payload && payload.error && payload.error.code) || "")
  }

  function helperText(out, err) {
    var text = String(out || "")
    if (text.length > maxHelperBytes)
      return JSON.stringify({ ok: false, error: { message: "Calendar response was too large." } })
    if (text)
      return text
    var e = String(err || "").trim()
    if (e.length > maxHelperErrorBytes)
      e = e.slice(0, maxHelperErrorBytes)
    if (!e)
      return ""
    return JSON.stringify({ ok: false, error: { message: Model.plainDisplay(e, 400) } })
  }

  function snapshot(start, end, requestedProvider, forceSync) {
    var nextStart = String(start || "")
    var nextEnd = String(end || "")
    var nextProvider = String(requestedProvider || provider || "evolution-data-server")
    if (!nextStart || !nextEnd) return
    activeStart = nextStart
    activeEnd = nextEnd
    provider = nextProvider
    generation += 1
    if (errorCode === "eds-bindings-missing") {
      ignoreCache = true
      probeEds()
      return
    }
    if (forceSync === true && (errorCode === "eds-stuck" || errorCode === "eds-starting")) {
      edsLoadTries = 0
      beginEdsLoad()
      return
    }
    if (errorCode !== "eds-starting" && errorCode !== "eds-stuck") {
      errorMessage = ""
      errorCode = ""
    }
    if (cachedEvents.length > 0 && errorCode !== "eds-starting" && errorCode !== "eds-stuck") {
      showActiveRange()
      status = "ready"
    }
    readCache()
    var stale = !isNaN(lastSyncAt.getTime()) && (Date.now() - lastSyncAt.getTime() > 15 * 60 * 1000)
    var shouldSync = forceSync === true || (cachedEvents.length === 0 && !snapshotProc.running) || stale
    if (shouldSync) startLiveSync(false)
  }

  function pollRemote() {
    if (!activeStart || !activeEnd) return
    if (snapshotProc.running || mutationBusy()) return
    if (errorCode === "eds-bindings-missing" || errorCode === "eds-starting" || errorCode === "eds-stuck" || status === "loading") return
    startLiveSync(true)
  }

  function probeEds() {
    if (probeProc.running) return
    probeProc.command = [helperPath(), "eds-status", "--provider", provider]
    probeProc.running = true
  }

  function beginEdsLoad() {
    if (errorCode === "eds-starting" && (snapshotProc.running || status === "loading")) return
    ignoreCache = true
    errorCode = "eds-starting"
    errorMessage = ""
    status = "loading"
    setupStatus = ""
    if (edsLoadTries === 0) edsLoadTries = 1
    refreshed()
    if (!activeStart || !activeEnd) return
    startLiveSync(false)
  }

  function retryEdsSnapshot() {
    if (status !== "loading" && errorCode !== "eds-starting") return
    edsLoadTries += 1
    if (edsLoadTries > 20) {
      syncing = false
      status = "error"
      errorCode = "eds-stuck"
      errorMessage = "Couldn't start Evolution Data Server. Try Sync."
      setupStatus = ""
      refreshed()
      return
    }
    if (!activeStart || !activeEnd) return
    if (!snapshotProc.running) startLiveSync(false)
  }

  function finishEdsStatus(text, exitCode) {
    var payload = Model.parseOperationResponse(text)
    var present = String(payload.status || "") === "present" || (exitCode === 0 && payload.ok)
    if (present) {
      if (errorCode === "eds-stuck") edsLoadTries = 0
      beginEdsLoad()
      return
    }
    if (errorCode === "eds-starting" || status === "loading") return
    ignoreCache = true
    status = "error"
    errorCode = "eds-bindings-missing"
    errorMessage = root.failMessage(payload, "Evolution Data Server is not installed. It is required to store calendar data locally.")
    setupStatus = ""
    refreshed()
  }

  function showActiveRange() {
    root.calendars = root.cachedCalendars
    root.events = Model.eventsInRange(root.cachedEvents, root.activeStart, root.activeEnd)
    root.eventsByDay = Model.eventsByDay(root.events)
    root.refreshed()
  }

  function unionCalendars(existing, incoming) {
    var byId = {}
    var out = []
    var i
    for (i = 0; i < (incoming || []).length; i++) {
      if (incoming[i] && incoming[i].id) {
        byId[incoming[i].id] = true
        out.push(incoming[i])
      }
    }
    for (i = 0; i < (existing || []).length; i++) {
      if (existing[i] && existing[i].id && !byId[existing[i].id]) out.push(existing[i])
    }
    return out.slice(0, 200)
  }

  function matchesDeletion(event, target) {
    if (!event || event.calendarId !== target.calendarId || event.uid !== target.uid) return false
    if (target.scope === "all") return true
    if (target.scope === "this") return event.rid === target.rid
    return event.id === target.id
  }

  function applyCache(payload, fromLive) {
    var incoming = (payload.calendars || []).slice(0, 200)
    var events = (payload.events || []).slice(0, 8000)
    if (pendingRemoveId) return
    root.cachedCalendars = fromLive ? incoming : root.unionCalendars(root.cachedCalendars, incoming)
    if ((suppressedDeletes || []).length) {
      var raw = events
      events = raw.filter(function(event) {
        return !root.suppressedDeletes.some(function(target) { return root.matchesDeletion(event, target) })
      })
      if (fromLive) {
        suppressedDeletes = suppressedDeletes.filter(function(target) {
          return raw.some(function(event) { return root.matchesDeletion(event, target) })
        })
      }
    }
    root.cachedEvents = events
    showActiveRange()
    root.status = "ready"
    root.errorMessage = ""
    root.setupStatus = ""
    if (fromLive) {
      root.lastSyncAt = new Date()
      root.lastSyncText = Qt.formatDateTime(root.lastSyncAt, "MMM d HH:mm")
    } else if (isNaN(root.lastSyncAt.getTime())) {
      root.lastSyncText = "Cached"
    }
    root.checkReminders()
  }

  function readCache() {
    if (cacheProc.running || mutationBusy()) return
    cacheProc.token = cacheToken
    cacheProc.command = [helperPath(), "snapshot", "--from-cache", "--provider", provider, "--from", activeStart, "--to", activeEnd]
    cacheProc.running = true
  }

  function discardInFlightSnapshot() {
    liveToken += 1
    snapshotProc.token = -1
    cacheToken += 1
  }

  function mutationBusy() {
    return createProc.running || updateProc.running || removing
  }

  function startLiveSync(ifChanged) {
    if (removing) return
    if (snapshotProc.running) {
      pendingSnapshot = { start: activeStart, end: activeEnd, provider: provider, ifChanged: ifChanged === true }
      discardInFlightSnapshot()
      if (ifChanged !== true) snapshotProc.running = false
      return
    }
    liveToken += 1
    snapshotProc.token = liveToken
    if ((cachedEvents.length === 0 && ifChanged !== true) || errorCode === "eds-starting") status = "loading"
    syncing = true
    snapshotTimeout.restart()
    snapshotProc.command = [helperPath(), "snapshot", "--provider", provider, "--from", activeStart, "--to", activeEnd]
    if (ifChanged === true) snapshotProc.command.push("--if-changed")
    snapshotProc.running = true
  }

  function finishCache(text, exitCode) {
    if (ignoreCache || mutationBusy()) return
    if (cacheProc.token !== root.cacheToken) return
    var payload = Model.parseHelperResponse(text)
    if (exitCode === 0 && payload.ok) {
      hiddenCalendarCount = payload.hiddenCalendarCount
      applyCache(payload, false)
    }
  }

  function finishSnapshot(text, exitCode) {
    snapshotTimeout.stop()
    syncing = false
    var payload = Model.parseHelperResponse(text)
    if (exitCode === 0 && payload.ok) {
      ignoreCache = false
      edsLoadTries = 0
      root.errorCode = ""
      applyCache(payload, true)
    } else if (root.failCode(payload) === "eds-bindings-missing") {
      ignoreCache = true
      edsLoadTries = 0
      root.status = "error"
      root.errorMessage = root.failMessage(payload, "Evolution Data Server is not installed. It is required to store calendar data locally.")
      root.errorCode = "eds-bindings-missing"
      root.setupStatus = ""
      root.refreshed()
    } else if (root.errorCode === "eds-starting" || root.status === "loading") {
      root.syncing = false
    } else if (cachedEvents.length === 0) {
      root.status = "error"
      root.errorMessage = root.failMessage(payload, "Calendar helper failed")
      root.errorCode = root.failCode(payload)
      root.setupStatus = ""
      root.refreshed()
    }
    root.runPendingSnapshot()
  }

  function finishCreate(text, exitCode) {
    var payload = Model.parseOperationResponse(text)
    if (exitCode === 0 && payload.ok) {
      root.removePendingCreates(root.pendingCreateId)
      var created = payload.events && payload.events.length ? payload.events : (payload.event ? [payload.event] : [])
      root.mergeEvents(created)
      root.status = "ready"
      root.errorMessage = ""
      root.eventCreated(payload.event)
      root.eventSaved(true, "")
      if (root.activeStart && root.activeEnd) root.startLiveSync(true)
    } else {
      root.removePendingCreates(root.pendingCreateId)
      root.status = "error"
      root.errorMessage = root.failMessage(payload, "Calendar helper failed")
      root.eventSaved(false, root.errorMessage)
    }
    root.pendingCreateId = ""
  }

  function finishUpdate(text, exitCode) {
    var payload = Model.parseOperationResponse(text)
    if (exitCode === 0 && payload.ok) {
      var original = root.pendingUpdateOriginal
      var moved = original && payload.event && payload.event.calendarId && original.calendarId !== payload.event.calendarId
      if (moved && root.pendingUpdateScope === "all") {
        root.removeEventsByUid(original.uid, original.calendarId)
        root.mergeEvents(payload.events.length ? payload.events : [payload.event])
      } else if (moved) {
        root.replaceEvent(original.id, payload.event)
      } else if (payload.events.length && original) {
        root.removeEventsByUid(original.uid, original.calendarId)
        root.mergeEvents(payload.events)
      } else if (payload.event && root.pendingUpdateScope === "all") {
        root.applySeriesFields(payload.event)
      } else if (payload.event) {
        root.mergeEvent(payload.event)
      }
      root.status = "ready"
      root.errorMessage = ""
      root.eventSaved(true, "")
      if (moved) root.readCache()
      else if (root.activeStart && root.activeEnd) root.startLiveSync(true)
    } else {
      root.mergeEvents(root.pendingUpdateEvents)
      root.status = "error"
      root.errorMessage = root.failMessage(payload, "Calendar helper failed")
      root.eventSaved(false, root.errorMessage)
    }
    root.pendingUpdateOriginal = null
    root.pendingUpdateEvents = []
    root.pendingUpdateScope = ""
  }

  function finishSetup(text, exitCode) {
    setupBusy = false
    setupTimeout.stop()
    var payload = Model.parseOperationResponse(text)
    if (exitCode === 0 && payload.ok) {
      var added = payload.calendars && payload.calendars.length ? payload.calendars : (payload.calendar ? [payload.calendar] : [])
      if (added.length) {
        var next = (root.cachedCalendars || []).slice()
        var seen = {}
        for (var i = 0; i < next.length; i++) if (next[i] && next[i].id) seen[next[i].id] = i
        for (var j = 0; j < added.length; j++) {
          var calendar = added[j]
          if (!calendar || !calendar.id) continue
          if (calendar.readonly === undefined || calendar.readonly === null) calendar.readonly = false
          if (seen[calendar.id] >= 0) next[seen[calendar.id]] = calendar
          else next.push(calendar)
        }
        root.cachedCalendars = next
        root.showActiveRange()
      }
      root.status = "ready"
      root.errorMessage = ""
      root.setupStatus = "Syncing new calendar..."
      root.setupFinished(true, "Calendar source added.")
      root.ignoreCache = true
      if (root.activeStart && root.activeEnd) root.startLiveSync(false)
      else root.snapshot(new Date().toISOString(), new Date(Date.now() + 31 * 86400000).toISOString(), root.provider, true)
    } else {
      root.status = "error"
      root.setupStatus = ""
      root.errorMessage = root.failMessage(payload, "Calendar setup failed")
      root.setupFinished(false, root.errorMessage)
    }
  }

  function runPendingSnapshot() {
    if (!pendingSnapshot) return
    var pending = pendingSnapshot
    pendingSnapshot = null
    activeStart = pending.start
    activeEnd = pending.end
    provider = pending.provider
    startLiveSync(pending.ifChanged === true)
  }

  function eventsForDay(key) {
    return Model.eventsForDay(eventsByDay, key)
  }

  function eventCountForDay(key) {
    return Model.eventCountForDay(eventsByDay, key)
  }

  function defaultWritableCalendarId() {
    for (var i = 0; i < calendars.length; i++) {
      if (calendars[i] && !Model.readOnlyCalendar(calendars[i])) return calendars[i].id
    }
    return ""
  }

  function calendarById(calendarId) {
    for (var i = 0; i < calendars.length; i++) {
      if (calendars[i] && calendars[i].id === calendarId) return calendars[i]
    }
    return null
  }

  function calendarIsReadonly(calendarId) {
    var calendar = calendarById(calendarId)
    return Model.readOnlyCalendar(calendar)
  }

  function rejectReadonlyMutation() {
    status = "error"
    errorMessage = "This calendar is read-only."
    eventSaved(false, errorMessage)
  }

  function dismissSaveError() {
    if (status !== "error" || errorCode !== "") return
    errorMessage = ""
    status = "ready"
  }

  function optimisticEvent(calendarId, id, uid, title, startIso, endIso, location, description, eventStatus, allDay) {
    var calendar = calendarById(calendarId) || {}
    return {
      id: id,
      uid: uid || id,
      rid: "",
      calendarId: calendarId,
      calendarName: calendar.name || "Calendar",
      calendarColor: calendar.color || "#8aadf4",
      title: String(title || "(No title)"),
      location: String(location || ""),
      description: String(description || ""),
      start: String(startIso || ""),
      end: String(endIso || startIso || ""),
      allDay: allDay === true,
      status: String(eventStatus || "confirmed"),
      provider: provider,
      source: calendar.source || "Evolution Data Server"
    }
  }

  function copyEvent(event) {
    var next = {}
    if (!event) return next
    Object.keys(event).forEach(function(key) { next[key] = event[key] })
    return next
  }

  function applySeriesFields(event) {
    if (!event || !event.uid) return
    var source = cachedEvents.length ? cachedEvents : events
    var next = []
    for (var i = 0; i < source.length; i++) {
      var item = source[i]
      if (!item || item.uid !== event.uid || item.calendarId !== event.calendarId) {
        next.push(item)
        continue
      }
      var copy = copyEvent(item)
      copy.title = event.title
      copy.location = event.location
      copy.description = event.description
      copy.meetingUrl = event.meetingUrl || ""
      copy.meetingProvider = event.meetingProvider || ""
      copy.status = event.status || copy.status
      if (item.id === event.id) {
        copy.start = event.start
        copy.end = event.end
        copy.allDay = event.allDay
      }
      next.push(copy)
    }
    cachedEvents = Model.normalizeEvents(next)
    showActiveRange()
  }

  function mergeEvent(event) {
    mergeEvents(event ? [event] : [])
  }

  function mergeEvents(items) {
    var replacements = {}
    var order = []
    for (var itemIndex = 0; itemIndex < (items || []).length; itemIndex++) {
      var item = items[itemIndex]
      if (!item || !item.id) continue
      var key = "$" + item.id
      if (!replacements[key]) order.push(key)
      replacements[key] = item
    }
    if (!order.length) return
    var next = []
    var source = cachedEvents.length ? cachedEvents : events
    for (var i = 0; i < source.length; i++) {
      var sourceKey = source[i] && source[i].id ? "$" + source[i].id : ""
      if (sourceKey && replacements[sourceKey]) {
        next.push(replacements[sourceKey])
        delete replacements[sourceKey]
      } else {
        next.push(source[i])
      }
    }
    for (var j = 0; j < order.length; j++) if (replacements[order[j]]) next.push(replacements[order[j]])
    cachedEvents = Model.normalizeEvents(next)
    showActiveRange()
  }

  function replaceEvent(oldId, event) {
    if (!event || !event.id) return
    var next = []
    var replaced = false
    var source = cachedEvents.length ? cachedEvents : events
    for (var i = 0; i < source.length; i++) {
      if (source[i] && (source[i].id === oldId || source[i].id === event.id)) {
        if (!replaced) next.push(event)
        replaced = true
      } else {
        next.push(source[i])
      }
    }
    if (!replaced) next.push(event)
    cachedEvents = Model.normalizeEvents(next)
    showActiveRange()
  }

  function removePendingCreates(prefix) {
    if (!prefix) return
    cachedEvents = Model.normalizeEvents((cachedEvents.length ? cachedEvents : events).filter(function(event) {
      return !event || String(event.id || "").indexOf(prefix) !== 0
    }))
    showActiveRange()
  }

  function removeEventsByUid(uid, calendarId) {
    cachedEvents = Model.normalizeEvents((cachedEvents.length ? cachedEvents : events).filter(function(event) {
      return !event || event.uid !== uid || (calendarId && event.calendarId !== calendarId)
    }))
    showActiveRange()
  }

  function confirmPendingCreates(prefix) {
    if (!prefix) return
    cachedEvents = Model.normalizeEvents((cachedEvents.length ? cachedEvents : events).map(function(event) {
      if (!event || String(event.id || "").indexOf(prefix) !== 0) return event
      var next = {}
      Object.keys(event).forEach(function(key) { next[key] = event[key] })
      next.status = "confirmed"
      return next
    }))
    showActiveRange()
  }

  function deleteEvent(event, scope) {
    if (savingEvent || removing || !event || event.status === "saving" || !event.uid || String(event.id || "").indexOf("omarchy-calendar-pending-") === 0) return
    if (calendarIsReadonly(event.calendarId) || event.provider === "webcal") {
      rejectReadonlyMutation()
      return
    }
    var deleteScope = Model.eventScope(event, scope)
    if (!deleteScope) {
      status = "error"
      errorMessage = "Sync and select the event again before deleting it."
      return
    }
    provider = "evolution-data-server"
    errorMessage = ""
    discardInFlightSnapshot()
    var target = { id: event.id, uid: event.uid, rid: event.rid || "", calendarId: event.calendarId, scope: deleteScope }
    var source = cachedEvents.length ? cachedEvents : events
    var removed = []
    var kept = []
    for (var i = 0; i < source.length; i++) {
      var item = source[i]
      if (matchesDeletion(item, target)) removed.push(copyEvent(item))
      else kept.push(item)
    }
    // Process.running becomes true asynchronously. Lock before notifying the UI.
    pendingDelete = { target: target, events: removed }
    suppressedDeletes = suppressedDeletes.concat([target])
    cachedEvents = kept
    showActiveRange()
    deleteProc.command = [
      helperPath(), "delete-event",
      "--provider", provider,
      "--calendar-id", String(event.calendarId || defaultWritableCalendarId()),
      "--uid", String(event.uid || ""),
      "--rid", deleteScope === "all" ? "" : String(event.rid || ""),
      "--scope", deleteScope
    ]
    deleteProc.running = true
  }

  function createEvent(calendarId, title, startIso, endIso, location, description, repeat, allDay, meetingUrl, meetingKind, requestId, previousCalendars) {
    if (savingEvent) return
    if (removing) { eventSaved(false, "Wait for removal to finish."); return }
    var targetId = String(calendarId || defaultWritableCalendarId())
    if (!targetId || calendarIsReadonly(targetId)) {
      rejectReadonlyMutation()
      return
    }
    provider = "evolution-data-server"
    status = "saving"
    errorMessage = ""
    discardInFlightSnapshot()
    pendingCreateId = "omarchy-calendar-pending-" + Date.now()
    var pending = optimisticEvent(targetId, pendingCreateId, "", title, startIso, endIso, location, description, "saving", allDay)
    var expanded = Model.expandRecurringEvent(pending, repeat, activeStart, activeEnd)
    if (!expanded.length) expanded = [pending]
    for (var i = 0; i < expanded.length; i++) {
      expanded[i].id = pendingCreateId + ":" + i
      expanded[i].status = "saving"
    }
    mergeEvents(expanded)
    createProc.command = [
      helperPath(), "create-event",
      "--provider", provider,
      "--request-id", String(requestId || ""),
      "--calendar-id", targetId,
      "--title", String(title || "(No title)"),
      "--from", String(startIso || ""),
      "--to", String(endIso || ""),
      "--location", String(location || ""),
      "--description", String(description || ""),
      "--rrule", String(repeat || "never"),
      "--meeting-url", String(meetingUrl || ""),
      "--meeting-kind", String(meetingKind || "none")
    ]
    for (var i = 0; i < (previousCalendars || []).length; i++)
      createProc.command.push("--retry-calendar-id", previousCalendars[i])
    if (allDay) createProc.command.push("--all-day")
    createProc.running = true
  }

  function updateEvent(event, title, startIso, endIso, location, description, scope, allDay, calendarId, meetingUrl, meetingKind, requestId, previousCalendars) {
    if (savingEvent) return
    if (removing) { eventSaved(false, "Wait for removal to finish."); return }
    if (!event || event.status === "saving" || !event.uid || String(event.id || "").indexOf("omarchy-calendar-pending-") === 0) {
      root.eventSaved(false, "Could not save the event.")
      return
    }
    var destId = String(calendarId || event.calendarId || defaultWritableCalendarId())
    if (calendarIsReadonly(event.calendarId) || event.provider === "webcal" || !destId || calendarIsReadonly(destId)) {
      rejectReadonlyMutation()
      return
    }
    var editScope = Model.eventScope(event, scope)
    if (!editScope) {
      root.eventSaved(false, "Sync and select the event again before saving it.")
      return
    }
    provider = "evolution-data-server"
    status = "saving"
    errorMessage = ""
    discardInFlightSnapshot()
    pendingUpdateOriginal = event
    pendingUpdateScope = editScope
    pendingUpdateEvents = []
    var seen = cachedEvents.length ? cachedEvents : events
    for (var u = 0; u < seen.length; u++) {
      if (!seen[u] || seen[u].uid !== event.uid || seen[u].calendarId !== event.calendarId) continue
      if (editScope === "all" || seen[u].id === event.id) pendingUpdateEvents.push(copyEvent(seen[u]))
    }
    var next = optimisticEvent(destId, event.id, event.uid, title, startIso, endIso, location, description, "saving", allDay)
    next.rid = event.rid || ""
    next.recurring = event.recurring === true
    if (editScope === "all") applySeriesFields(next)
    else mergeEvent(next)
    updateProc.command = [
      helperPath(), "update-event",
      "--provider", provider,
      "--request-id", String(requestId || ""),
      "--calendar-id", String(event.calendarId || defaultWritableCalendarId()),
      "--to-calendar-id", destId,
      "--uid", String(event.uid || ""),
      "--rid", String(event.rid || ""),
      "--scope", editScope,
      "--title", String(title || "(No title)"),
      "--from", String(startIso || ""),
      "--to", String(endIso || ""),
      "--location", String(location || ""),
      "--description", String(description || ""),
      "--meeting-url", String(meetingUrl || ""),
      "--meeting-kind", String(meetingKind || "none")
    ]
    for (var i = 0; i < (previousCalendars || []).length; i++)
      updateProc.command.push("--retry-calendar-id", previousCalendars[i])
    if (allDay) updateProc.command.push("--all-day")
    updateProc.running = true
  }

  function applyCalendarAppearance(names, colors) {
    names = names || {}
    colors = colors || {}
    var nextCalendars = []
    for (var i = 0; i < cachedCalendars.length; i++) {
      var calendar = cachedCalendars[i]
      nextCalendars.push({
        id: calendar.id,
        name: names[calendar.id] || calendar.name,
        color: colors[calendar.id] || calendar.color,
        provider: calendar.provider,
        host: calendar.host || "",
        source: calendar.source,
        readonly: calendar.readonly
      })
    }
    var nextEvents = []
    for (var j = 0; j < cachedEvents.length; j++) {
      var event = cachedEvents[j]
      var copy = copyEvent(event)
      copy.calendarName = names[event.calendarId] || event.calendarName
      copy.calendarColor = colors[event.calendarId] || event.calendarColor
      nextEvents.push(copy)
    }
    cachedCalendars = nextCalendars
    cachedEvents = nextEvents
    showActiveRange()
  }

  function removeCalendar(calendarId) {
    var id = String(calendarId || "")
    if (!id || removing || savingEvent) return
    pendingRemoveId = id
    removeError = ""
    discardInFlightSnapshot()
    removeProc.command = [helperPath(), "remove-calendar", "--provider", provider, "--calendar-id", id]
    removeProc.running = true
  }

  function restoreHiddenCalendars() {
    if (restoreHiddenProc.running || removing) return
    removeError = ""
    discardInFlightSnapshot()
    restoreHiddenProc.command = [helperPath(), "restore-hidden-calendars", "--provider", provider]
    restoreHiddenProc.running = true
  }

  function setReminderMinutes(minutes, timeFormat) {
    reminderMinutes = Model.normalizedReminderMinutes(minutes)
    if (timeFormat) reminderTimeFormat = String(timeFormat) === "24h" ? "24h" : "12h"
    saveReminderState()
    checkReminders()
  }

  function applyReminderState(payload) {
    reminderMinutes = Model.normalizedReminderMinutes(payload && payload.minutes)
    var fired = {}
    var keys = payload && payload.fired ? payload.fired : []
    for (var i = 0; i < keys.length; i++) fired[String(keys[i])] = true
    firedReminders = Model.pruneFiredKeys(fired)
    remindersReady = true
    if (!activeStart) {
      var start = new Date()
      start.setHours(0, 0, 0, 0)
      var end = new Date(start)
      end.setDate(end.getDate() + 3)
      snapshot(start.toISOString(), end.toISOString(), provider, false)
    }
    checkReminders()
  }

  function saveReminderState() {
    if (reminderSaveProc.running) return
    reminderSaveProc.secret = JSON.stringify({ minutes: reminderMinutes, fired: Object.keys(firedReminders) })
    reminderSaveProc.command = [helperPath(), "reminders-save"]
    reminderSaveProc.running = true
  }

  function checkReminders() {
    if (!remindersReady || reminderMinutes <= 0) return
    firedReminders = Model.pruneFiredKeys(firedReminders)
    var due = Model.dueReminders(cachedEvents, reminderMinutes, firedReminders)
    if (!due.length) return
    var next = Model.copyMap(firedReminders)
    var queue = pendingNotices.slice()
    for (var i = 0; i < due.length; i++) {
      next[due[i].key] = true
      queue.push(due[i].event)
    }
    firedReminders = next
    pendingNotices = queue
    saveReminderState()
    flushNotices()
  }

  function flushNotices() {
    if (notifyProc.running || pendingNotices.length === 0) return
    var event = pendingNotices[0]
    pendingNotices = pendingNotices.slice(1)
    notifyProc.command = Model.reminderCommand(event, reminderTimeFormat, Model.eventMeeting(event).url)
    notifyProc.running = true
  }

  function bootReminders() {
    if (!anchorProc.running) {
      anchorProc.command = [helperPath(), "ensure-center-anchor", "--title", "sirwizardlizard.calendar"]
      anchorProc.running = true
    }
    if (reminderStateProc.running) return
    reminderStateProc.command = [helperPath(), "reminders-state"]
    reminderStateProc.running = true
  }

  function updateCalendars(entries, names, colors) {
    applyCalendarAppearance(names, colors)
    if (calendarsProc.running) calendarsProc.running = false
    calendarsProc.secret = JSON.stringify({ calendars: entries || [] })
    calendarsProc.command = [helperPath(), "update-calendars", "--provider", provider]
    calendarsProc.running = true
  }


  function createLocalCalendar(displayName) {
    provider = "evolution-data-server"
    status = "saving"
    setupStatus = "Creating local calendar..."
    errorMessage = ""
    if (setupProc.running) setupProc.running = false
    setupProc.secret = ""
    setupProc.command = [helperPath(), "create-local-calendar", "--provider", provider, "--title", String(displayName || "Calendar")]
    setupProc.running = true
  }

  function setupCalDav(displayName, url, username, password) {
    if (setupBusy || setupProc.running) return
    provider = "evolution-data-server"
    status = "saving"
    setupStatus = "Adding calendar source..."
    errorMessage = ""
    setupBusy = true
    setupProc.secret = JSON.stringify({
      displayName: String(displayName || "Calendar"),
      url: String(url || ""),
      username: String(username || ""),
      password: String(password || "")
    })
    setupProc.command = [helperPath(), "setup-caldav", "--provider", provider]
    setupProc.running = true
    setupTimeout.restart()
  }

  function setupWebCal(displayName, url) {
    if (setupBusy || setupProc.running) return
    provider = "evolution-data-server"
    status = "saving"
    setupStatus = "Adding calendar subscription..."
    errorMessage = ""
    setupBusy = true
    setupProc.secret = JSON.stringify({
      displayName: String(displayName || "Calendar"),
      url: String(url || "")
    })
    setupProc.command = [helperPath(), "setup-webcal", "--provider", provider]
    setupProc.running = true
    setupTimeout.restart()
  }

  Process {
    id: probeProc
    running: false
    stdout: StdioCollector { id: probeOut; waitForEnd: true }
    stderr: StdioCollector { id: probeErr; waitForEnd: true }
    onExited: function(exitCode) {
      root.finishEdsStatus(root.helperText(probeOut.text, probeErr.text), exitCode)
    }
  }

  Process {
    id: cacheProc
    property int token: 0
    running: false

    stdout: StdioCollector { id: cacheOut; waitForEnd: true }
    stderr: StdioCollector { id: cacheErr; waitForEnd: true }

    onExited: function(exitCode) {
      root.finishCache(root.helperText(cacheOut.text, cacheErr.text), exitCode)
    }
  }

  Process {
    id: snapshotProc
    property int token: 0
    running: false

    stdout: StdioCollector { id: snapshotOut; waitForEnd: true }
    stderr: StdioCollector { id: snapshotErr; waitForEnd: true }

    onExited: function(exitCode) {
      if (token !== root.liveToken) {
        root.syncing = false
        snapshotTimeout.stop()
        root.runPendingSnapshot()
        return
      }
      root.finishSnapshot(root.helperText(snapshotOut.text, snapshotErr.text), exitCode)
    }
  }

  Process {
    id: createProc
    running: false

    stdout: StdioCollector { id: createOut; waitForEnd: true }
    stderr: StdioCollector { id: createErr; waitForEnd: true }

    onExited: function(exitCode) {
      root.finishCreate(root.helperText(createOut.text, createErr.text), exitCode)
    }
  }

  Process {
    id: deleteProc
    running: false
    stdout: StdioCollector { id: deleteOut; waitForEnd: true }
    stderr: StdioCollector { id: deleteErr; waitForEnd: true }
    onExited: function(exitCode) {
      var payload = Model.parseOperationResponse(root.helperText(deleteOut.text, deleteErr.text))
      if (exitCode !== 0 || !payload.ok) {
        root.suppressedDeletes = root.suppressedDeletes.filter(function(item) { return item !== root.pendingDelete.target })
        root.mergeEvents(root.pendingDelete.events)
        root.pendingDelete = null
        root.errorMessage = root.failMessage(payload, "Could not delete event.")
        root.status = "error"
        return
      }
      root.pendingDelete = null
      if (root.activeStart && root.activeEnd) root.startLiveSync(true)
    }
  }

  Process {
    id: updateProc
    running: false

    stdout: StdioCollector { id: updateOut; waitForEnd: true }
    stderr: StdioCollector { id: updateErr; waitForEnd: true }

    onExited: function(exitCode) {
      root.finishUpdate(root.helperText(updateOut.text, updateErr.text), exitCode)
    }
  }

  Process {
    id: removeProc
    running: false
    stdout: StdioCollector { id: removeOut; waitForEnd: true }
    stderr: StdioCollector { id: removeErr; waitForEnd: true }
    onExited: function(exitCode) {
      var payload = Model.parseOperationResponse(root.helperText(removeOut.text, removeErr.text))
      if (exitCode === 0 && payload.ok) {
        var id = root.pendingRemoveId
        root.cachedCalendars = root.cachedCalendars.filter(function(calendar) { return calendar && calendar.id !== id })
        root.cachedEvents = root.cachedEvents.filter(function(event) { return event && event.calendarId !== id })
        root.showActiveRange()
        root.pendingRemoveId = ""
        root.removeError = ""
        root.calendarRemoved(id)
        root.readCache()
        return
      }
      root.removeError = root.failMessage(payload, "Could not remove calendar.")
      root.pendingRemoveId = ""
      root.status = "error"
      root.errorMessage = root.removeError
    }
  }

  Process {
    id: restoreHiddenProc
    running: false
    stdout: StdioCollector { id: restoreHiddenOut; waitForEnd: true }
    stderr: StdioCollector { id: restoreHiddenErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.hiddenCalendarCount = 0
        root.startLiveSync(false)
        return
      }
      var payload = Model.parseOperationResponse(root.helperText(restoreHiddenOut.text, restoreHiddenErr.text))
      root.removeError = root.failMessage(payload, "Could not show hidden calendars.")
      root.status = "error"
      root.errorMessage = root.removeError
    }
  }

  Process {
    id: calendarsProc
    property string secret: ""
    running: false
    stdinEnabled: true
    onStarted: {
      write(secret + "\n")
      secret = ""
      stdinEnabled = false
    }

    stdout: StdioCollector { id: calendarsOut; waitForEnd: true }
    stderr: StdioCollector { id: calendarsErr; waitForEnd: true }

    onExited: function(exitCode) {
      if (exitCode === 0) root.readCache()
    }
  }

  Process {
    id: setupProc
    property string secret: ""
    running: false
    stdinEnabled: true
    onStarted: {
      write(secret + "\n")
      secret = ""
      stdinEnabled = false
    }

    stdout: StdioCollector { id: setupOut; waitForEnd: true }
    stderr: StdioCollector { id: setupErr; waitForEnd: true }

    onExited: function(exitCode) {
      root.finishSetup(root.helperText(setupOut.text, setupErr.text), exitCode)
    }
  }

  Process {
    id: reminderStateProc
    running: false
    stdout: StdioCollector { id: reminderStateOut; waitForEnd: true }
    onExited: function(exitCode) {
      var payload = Model.parseOperationResponse(root.helperText(reminderStateOut.text, ""))
      root.applyReminderState(exitCode === 0 && payload.ok ? payload : { minutes: 10, fired: [] })
    }
  }

  Process {
    id: reminderSaveProc
    property string secret: ""
    running: false
    stdinEnabled: true
    onStarted: {
      write(secret + "\n")
      secret = ""
      stdinEnabled = false
    }
    stdout: StdioCollector { waitForEnd: true }
  }

  Process {
    id: notifyProc
    running: false
    onExited: root.flushNotices()
  }

  Process {
    id: anchorProc
    running: false
    stdout: StdioCollector { waitForEnd: true }
  }

  Timer {
    interval: 30000
    running: true
    repeat: true
    onTriggered: root.checkReminders()
  }

  // The panel syncs more often, but only while it is open. Without this, events
  // added or moved on another device would never reach the reminders.
  Timer {
    interval: root.backgroundSyncMs
    running: true
    repeat: true
    onTriggered: root.pollRemote()
  }

  Component.onCompleted: {
    Bridge.publish(root)
    root.bootReminders()
  }
  Component.onDestruction: Bridge.clear(root)

  Timer {
    id: setupTimeout
    interval: 25000
    repeat: false
    onTriggered: {
      if (!setupProc.running) return
      setupProc.running = false
      root.finishSetup(JSON.stringify({ ok: false, error: { message: "Adding the calendar timed out. Check the URL and try again." } }), 1)
    }
  }

  Timer {
    id: snapshotTimeout
    interval: 180000
    repeat: false
    onTriggered: {
      if (!snapshotProc.running) return
      snapshotProc.running = false
      root.syncing = false
      if (root.errorCode === "eds-starting" || root.status === "loading") {
        root.syncing = false
        root.runPendingSnapshot()
        return
      }
      if (root.cachedEvents.length === 0) {
        root.status = "error"
        root.errorMessage = "Calendar sync timed out. Try Sync now again."
        root.errorCode = ""
      } else {
        root.status = "ready"
      }
      root.setupStatus = ""
      root.refreshed()
      root.runPendingSnapshot()
    }
  }
}
