import QtQuick
import QtTest
import Quickshell
import "CalendarModel.js" as Model

ShellRoot {
  id: test
  property int step: 0
  property real offset: 0
  property string signature: ""
  property string placed: ""
  property string save: ""
  property string hoursTop: ""
  property string key: "2026-12-16"
  property var busyDay: []
  readonly property var feed: ({id: "work", name: "Holidays", provider: "webcal", readonly: true})
  readonly property var local: ({id: "omarchy-calendar-local-1", name: "Personal", provider: "local"})
  readonly property var series: Object.assign(event("Series", "09:00", "10:00"), {recurring: true})

  function event(title, start, end) {
    return { id: title, uid: title, title: title, calendarId: "work",
      start: Model.dateTimeIso(key, start), end: Model.dateTimeIso(key, end) }
  }

  Service {
    id: backend
    cachedCalendars: [{id: "work", name: "Work"}, {id: "home", name: "Home"}]
    cachedEvents: [test.event("Early", "06:00", "06:30"), test.event("Late", "23:00", "23:30")]
    reminderMinutes: 0
  }
  FloatingWindow {
    implicitWidth: 1080
    implicitHeight: 720
    CalendarPanel {
      id: panel
      width: 1080
      height: parent.height
      directService: backend
      settings: ({weekStartDay: 0})
    }
  }

  TestEvent { id: input }
  function check(pass, label) {
    if (!pass) throw new Error("Step " + step + " failed: " + label)
  }
  function find(node, matches) {
    if (!node.visible) return null
    if (matches(node)) return node
    for (var child of node.children) {
      var item = find(child, matches)
      if (item) return item
    }
    return null
  }
  function click(item) {
    check(!!item, "click target missing")
    input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 5)
  }
  function keyPress(key, modifiers) {
    input.keyClick(key, modifiers || Qt.NoModifier, 5)
  }
  function typeNumber(field, n) {
    field.forceActiveFocus()
    field.selectAll()
    for (var digit of String(n)) keyPress(Qt.Key_0 + Number(digit))
  }
  function loadDay(calendars, events) {
    backend.cachedCalendars = calendars
    backend.cachedEvents = Model.normalizeEvents(events)
    backend.showActiveRange()
    panel.selectedKey = test.key
  }
  function checkNavigation(width, sidebar) {
    check(panel.width === width && panel.sidebar.visible === sidebar, "responsive sidebar at " + width)
    var title = find(panel.toolbar, n => n.text === panel.headline)
    check(title && !title.truncated && find(panel.toolbar, n => n.text === "Today"), "full date and Today")
  }
  function place(item) {
    var point = item.mapToItem(panel, 0, 0)
    return [point.x, point.y, item.height].map(Math.round).join()
  }
  // Everything a pointer may be resting on, plus the size the panel asks for.
  function landmarks() {
    var labels = ["Month", "Week", "Work week", "Day", "Today", "Sync"]
    var items = labels.map(label => find(panel.toolbar, n => n.text === label && n.implicitHeight > 20))
    items.push(find(panel.toolbar, n => n.iconText === "‹"), find(panel.toolbar, n => n.iconText === "›"),
      find(panel.toolbar, n => n.bordered && ["Add event", "Hide form", "Draft"].includes(n.text)), panel.month)
    return items.map(place).concat(panel.frameWidth, panel.frameHeight).join(" ")
  }
  function checkPlaced(label) {
    check(landmarks() === placed, label + " moved the calendar\n" + placed + "\n" + landmarks())
  }
  function checkEditor() {
    var y = panel.actions.mapToItem(panel, 0, 0).y
    check(panel.creatingEvent && panel.title.activeFocus, "editor focus")
    check(y > 0 && y + panel.actions.height <= panel.height, "visible actions")
  }

  Timer {
    running: true
    repeat: true
    interval: 150
    onTriggered: {
      if (panel.writeBusy) return
      try {
        switch (++test.step) {
        case 1:
          panel.selectedKey = "2026-12-20"
          panel.setView("work-week")
          check(panel.selectedKey === "2026-12-21", "weekend selection")
          panel.movePeriod(1)
          panel.movePeriod(-1)
          panel.startCreatingEvent()
          check(panel.createDateKey === "2026-12-21", "new event date")
          panel.cancelCreatingEvent()
          panel.selectedKey = test.key
          panel.setView("week")
          break
        case 2:
          check(!find(panel, n => n.mode === "block"), "hidden hours")
          check(find(panel, n => n.text === "1 later"), "later count")
          click(find(panel, n => n.text === "1 earlier"))
          break
        case 3:
          check(panel.browser.opened && panel.list.count === 1 && panel.list.model[0].title === "Early", "earlier agenda")
          keyPress(Qt.Key_Escape)
          click(find(panel, n => n.text === "1 later"))
          check(panel.selectedKey === test.key, "later selection")
          break
        case 4:
          check(panel.browser.opened && panel.list.count === 1 && panel.list.model[0].title === "Late", "later agenda")
          panel.browser.close()
          panel.setView("day")
          break
        case 5:
          test.offset = panel.scroller.contentHeight - panel.scroller.height
          check(test.offset > 0, "scrollable day")
          panel.scroller.contentY = test.offset
          break
        case 6:
          click(find(panel, n => n.mode === "block" && n.event.title === "Late"))
          break
        case 7:
          test.checkEditor()
          check(panel.scroller.contentY === test.offset, "editor leaves the hours in place")
          panel.cancelCreatingEvent()
          break
        case 8:
          check(panel.scroller.contentY === test.offset, "return after cancel")
          panel.settings = {showDayPanel: false}
          panel.startCreatingEventAt(test.key, 23, 23.5)
          break
        case 9:
          test.checkEditor()
          panel.title.text = "Draft"
          panel.location.text = "Library"
          panel.createCalendarId = "home"
          panel.createMeetingUrl = "https://meet.google.com/abc-defg-hij"
          panel.setRecurrenceFreq("weekly")
          test.signature = panel.draftSignature()
          panel.commitCreatingEvent()
          panel.commitCreatingEvent()
          panel.startCreatingEvent()
          check(panel.savePending && !panel.creatingEvent, "pending guard")
          break
        case 10:
          test.checkEditor()
          check(panel.saveFailed && panel.createError === "Test failure", "failed create")
          check(panel.draftSignature() === test.signature, "all fields preserved")
          input.keyClick(Qt.Key_Escape, Qt.NoModifier, 5)
          break
        case 11:
          check(!panel.creatingEvent && panel.hasDraft, "Escape keeps draft")
          check(find(panel, n => n.text === "Draft"), "review action")
          panel.startCreatingEventAt("2026-12-18", 10, 11)
          break
        case 12:
          check(panel.draftSignature() === test.signature, "review draft")
          click(find(panel.actions, n => n.text === "Retry"))
          break
        case 13:
          check(!panel.hasDraft && panel.scroller.contentY === test.offset, "return after success")
          var instance = Object.assign(test.event("Series", "23:00", "23:30"), {id: "First", rid: "20261216T230000"})
          var sibling = Object.assign(test.event("Series", "23:30", "23:45"), {id: "Second", rid: "20261216T233000"})
          var target = Object.assign({}, instance, {scope: "this"})
          check(backend.matchesDeletion(instance, target) && !backend.matchesDeletion(Object.assign({}, sibling, {start: instance.start}), target),
            "same start time does not identify an occurrence")
          test.loadDay(backend.calendars, [instance, sibling])
          panel.startEditingEvent(instance, "this")
          panel.title.text = "Rescheduled"
          panel.createCalendarId = "home"
          test.signature = panel.draftSignature()
          panel.commitCreatingEvent()
          break
        case 14:
          check(panel.saveFailed && panel.editingEvent.uid === "Series" && panel.editScope === "this", "edit scope")
          check(panel.draftSignature() === test.signature, "failed edit retains changes")
          check(backend.cachedEvents.every(e => e.calendarId === "work"), "failed move restores source")
          panel.commitCreatingEvent()
          break
        case 15:
          check(!panel.hasDraft && !panel.editingEvent, "successful edit clears draft")
          check(backend.cachedEvents.length === 2 && backend.cachedEvents.some(e => e.id === "Second" && e.calendarId === "work")
            && backend.cachedEvents.some(e => e.calendarId === "home"), "moving one occurrence keeps the other")
          panel.startCreatingEvent()
          break
        case 16:
          input.keyClick(Qt.Key_Escape, Qt.NoModifier, 5)
          check(!panel.creatingEvent && !panel.hasDraft, "clean Escape")
          var busy = []
          for (var i = 0; i < 10; i++)
            busy.push(test.event("Event " + i, Model.pad2(i * 2) + ":00", Model.pad2(i * 2) + ":30"))
          busy[5].location = "Library"
          busy[5].meetingUrl = "https://meet.google.com/abc-defg-hij"
          test.busyDay = busy
          test.loadDay([test.feed], busy)
          panel.viewYear = 2026
          panel.viewMonth = 11
          panel.setView("month")
          break
        case 17:
          click(find(panel, n => n.text === "+6"))
          break
        case 18:
          check(panel.browser.opened && panel.list.count === 10 && panel.list.currentIndex === 4, "first hidden event")
          input.keyClick(Qt.Key_Down, Qt.NoModifier, 5)
          input.keyClick(Qt.Key_Return, Qt.NoModifier, 5)
          break
        case 19:
          check(panel.details.opened && !panel.details.editable && panel.details.entry.location === "Library", "feed details")
          check(!!panel.details.meeting.url && !find(panel.details.contentItem, n => n.text === "Edit"), "read-only meeting")
          click(find(panel.details.contentItem, n => n.text === "Copy details"))
          check(panel.details.copied, "copy details")
          input.keyClick(Qt.Key_Escape, Qt.NoModifier, 5)
          break
        case 20:
          check(!panel.details.visible && panel.list.activeFocus && panel.list.currentIndex === 5, "back to agenda")
          for (var down = 0; down < 4; down++) input.keyClick(Qt.Key_Down, Qt.NoModifier, 5)
          check(panel.list.currentIndex === 9, "last event after configured hours")
          for (var up = 0; up < 9; up++) input.keyClick(Qt.Key_Up, Qt.NoModifier, 5)
          check(panel.list.currentIndex === 0, "first event before configured hours")
          input.keyClick(Qt.Key_Escape, Qt.NoModifier, 5)
          break
        case 21:
          check(!panel.browser.visible && panel.selectedKey === test.key && panel.shortcuts.activeFocus, "return to date")
          input.keyClick(Qt.Key_N, Qt.NoModifier, 5)
          break
        case 22:
          check(panel.prompt.visible && !panel.creatingEvent && !panel.hasDraft, "read-only shortcut")
          panel.prompt.close()
          panel.beginTimeSelection(test.key, 8)
          check(panel.prompt.visible && !panel.draggingTimeSelection, "read-only drag")
          panel.prompt.close()
          click(find(panel.toolbar, n => n.text === "Add event"))
          check(panel.prompt.visible && !panel.creatingEvent, "read-only add")
          panel.prompt.close()
          var date = find(panel, n => n.modelData && n.modelData.key === test.key && !!n.modelData.previews)
          input.mouseClick(date, date.width / 2, 8, Qt.RightButton, Qt.NoModifier, 5)
          check(panel.prompt.visible && !panel.creatingEvent, "read-only right click")
          panel.prompt.close()
          panel.settings = {showDayPanel: "false"}
          test.loadDay([test.feed, test.local], backend.cachedEvents)
          panel.shortcuts.forceActiveFocus()
          input.keyClick(Qt.Key_Left, Qt.ShiftModifier, 5)
          check(panel.selectedKey === "2026-12-15", "keyboard date selection")
          input.keyClick(Qt.Key_Right, Qt.ShiftModifier, 5)
          input.keyClick(Qt.Key_A, Qt.NoModifier, 5)
          break
        case 23:
          test.checkNavigation(1080, false)
          check(panel.canCreate && panel.browser.opened && panel.list.currentIndex === 4, "mixed calendar agenda")
          panel.list.currentIndex = 0
          input.keyClick(Qt.Key_Return, Qt.NoModifier, 5)
          break
        case 24:
          check(panel.details.opened && !panel.details.editable && !panel.details.meeting.url, "unlinked read-only details")
          panel.closeEventMenu()
          click(find(panel.browser.contentItem, n => n.text === "Open day"))
          panel.settings = {showDayPanel: true}
          panel.width = 720
          break
        case 25:
          test.checkNavigation(720, false)
          check(panel.viewMode === "day" && panel.toolbar.stacked && panel.showDayPanel, "narrow day")
          panel.startCreatingEventAt("2026-12-31", 23.5, 24)
          panel.createEndTime = "01:00"
          break
        case 26:
          test.checkEditor()
          check(panel.createCalendarId === test.local.id && panel.timing.minutes === 90, "writable calendar and duration")
          check(find(panel, n => n.text === "Next day") && panel.timing.endKey === "2027-01-01", "overnight end")
          panel.cancelCreatingEvent()
          panel.width = 860
          break
        case 27:
          test.checkNavigation(860, false)
          panel.width = 1080
          test.loadDay([{id: "work", name: "Work"}, test.local], [
            test.event("Budget", "09:00", "09:15"), test.event("Planning", "09:15", "09:30"),
            test.event("Third", "09:30", "09:45"), test.event("Parallel", "09:05", "09:40")
          ])
          panel.setView("week")
          break
        case 28:
          test.checkNavigation(1080, true)
          click(find(panel, n => n.mode === "block" && n.event.title === "Budget"))
          break
        case 29:
          check(panel.browser.opened && panel.list.count === 3 && panel.list.currentIndex === 0, "compact group")
          panel.browser.close()
          test.loadDay(backend.calendars, [test.series, test.event("Other", "11:00", "12:00")])
          backend.applyCalendarAppearance({work: "Office"}, {})
          check(backend.cachedEvents[0].recurring, "recurrence after rename")
          panel.requestEventRemoval(backend.cachedEvents[0], "this")
          check(!panel.confirm.visible, "missing occurrence ID")
          panel.requestEventRemoval(test.series, "all")
          break
        case 30:
          check(panel.confirm.action === "Delete series" && panel.confirm.subject.indexOf("Series") >= 0 &&
                panel.confirm.subject.indexOf("Office") >= 0, "series confirmation")
          input.keyClick(Qt.Key_Escape, Qt.NoModifier, 5)
          check(!panel.confirm.visible && !backend.removing, "Escape cancels delete")
          panel.requestEventRemoval(test.series, "all")
          panel.confirm.accept()
          panel.confirm.accept()
          backend.deleteEvent(test.series, "all")
          check(backend.removing && backend.cachedEvents.length === 1, "single submission")
          break
        case 31:
          check(backend.cachedEvents.length === 2 && !backend.suppressedDeletes.length && backend.errorMessage === "Delete failed", "failed delete restores event")
          panel.requestEventRemoval(test.series, "all")
          panel.confirm.accept()
          break
        case 32:
          check(backend.cachedEvents.length === 1 && backend.cachedEvents[0].uid === "Other", "only named series removed")
          panel.requestCalendarRemoval(test.local)
          break
        case 33:
          check(panel.confirm.action === "Remove local calendar" && panel.confirm.subject === "Personal", "source confirmation")
          click(find(panel.confirm.contentItem, n => n.text === "Cancel"))
          check(!panel.confirm.visible && !backend.removing, "Cancel retains source")
          panel.requestCalendarRemoval(test.local)
          panel.confirm.accept()
          panel.confirm.accept()
          backend.removeCalendar("work")
          break
        case 34:
          check(!backend.calendarById(test.local.id) && !!backend.calendarById("work"), "only named calendar removed")
          panel.selectedKey = "2026-12-31"
          panel.width = 860
          break
        case 35:
          test.checkNavigation(860, false)
          panel.setView("month")
          panel.width = 1080
          test.loadDay([{id: "work", name: "Work"}], test.busyDay)
          panel.startCreatingEvent()
          panel.title.text = "Keep me"
          panel.hideEditor()
          break
        case 36:
          test.checkNavigation(1080, true)
          click(find(panel, n => n.text === "+6"))
          break
        case 37:
          check(panel.browser.opened && panel.list.count === 10, "agenda with sidebar")
          input.keyClick(Qt.Key_Escape, Qt.NoModifier, 5)
          test.loadDay([test.feed], test.busyDay)
          click(find(panel.toolbar, n => n.text === "Draft"))
          break
        case 38:
          check(panel.creatingEvent && panel.title.text === "Keep me", "agenda and read-only mode preserve draft")
          panel.cancelCreatingEvent()
          panel.width = 720
          test.loadDay([{id: "work", name: "Office"}, test.local], [])
          panel.startCreatingEventAt(test.key, 9, 10)
          break
        case 39:
          test.checkEditor()
          check(!panel.location.visible && !panel.meeting.visible && !panel.preset.visible, "compact draft")
          keyPress(Qt.Key_Tab)
          check(panel.startPicker.activeFocus, "Tab to date")
          keyPress(Qt.Key_Return)
          keyPress(Qt.Key_Right)
          keyPress(Qt.Key_Escape)
          check(panel.startPicker.activeFocus && panel.createDateKey === test.key, "dismiss date picker first")
          keyPress(Qt.Key_Space)
          keyPress(Qt.Key_Right)
          keyPress(Qt.Key_Return)
          check(panel.createDateKey === "2026-12-17", "choose date by keyboard")
          keyPress(Qt.Key_Tab)
          check(panel.startClock.editing, "Tab to Start")
          keyPress(Qt.Key_2)
          keyPress(Qt.Key_P)
          keyPress(Qt.Key_M)
          check(panel.createStartTime === "14:00" && panel.createEndTime === "15:00", "preserve the initial hour")
          keyPress(Qt.Key_Down, Qt.AltModifier)
          keyPress(Qt.Key_Escape)
          check(panel.startClock.editing && panel.creatingEvent, "dismiss time picker first")
          keyPress(Qt.Key_Up, Qt.ShiftModifier)
          check(panel.createEndTime === "15:01", "exact minute stepping")
          keyPress(Qt.Key_Tab)
          check(panel.endClock.editing, "Tab to End")
          keyPress(Qt.Key_Up)
          panel.changeStart("13:30")
          check(panel.createEndTime === "15:16", "respect adjusted End")
          keyPress(Qt.Key_Tab)
          check(panel.allDayControl.activeFocus, "Tab to All day")
          keyPress(Qt.Key_Space)
          check(panel.createAllDay, "keyboard switch")
          click(find(panel, n => n.text === "Location"))
          check(panel.location.activeFocus, "focus optional field")
          panel.location.text = "Studio"
          click(find(panel, n => n.text === "Location"))
          check(!panel.location.visible && panel.location.text === "Studio", "collapsed value")
          panel.cancelCreatingEvent()
          panel.startCreatingEventAt(test.key, 9, 9.5)
          panel.changeStart("23:30")
          check(panel.timing.minutes === 30 && panel.endClock.display === "12:00 AM", "drag duration and midnight")
          break
        case 40:
          click(find(panel, n => n.text === "Repeat"))
          break
        case 41:
          check(panel.preset.popupOpen, "repeat presets")
          keyPress(Qt.Key_Escape)
          check(panel.creatingEvent && !panel.preset.popupOpen, "dismiss presets first")
          panel.selectPreset("custom")
          panel.toggleRecurrenceWeekday(5)
          panel.toggleRecurrenceWeekday(3)
          check(panel.firstKey === "2026-12-18" && panel.createDateKey === test.key, "separate first occurrence")
          panel.patchRecurrence({end:"until",until:"2026-12-17"})
          panel.commitCreatingEvent()
          check(!panel.savePending && panel.repeatError.includes("Dec 18"), "reject ending before first occurrence")
          panel.selectPreset("never")
          check(panel.createDateKey === test.key && panel.firstKey === test.key, "turning off repeat restores date")
          panel.selectPreset("custom")
          panel.toggleRecurrenceWeekday(5)
          panel.toggleRecurrenceWeekday(3)
          panel.patchRecurrence({end:"count"})
          panel.createAllDay = true
          panel.createThroughKey = "2026-12-18"
          panel.title.text = "Range check"
          break
        case 42:
          for (var count of [1, 50, 730, 120]) {
            typeNumber(panel.occurrenceCount, count)
            check(panel.createRecurrence.count === count && !panel.repeatError, "type count " + count)
          }
          typeNumber(panel.occurrenceCount, 731)
          check(!!panel.repeatError, "reject out-of-range count")
          typeNumber(panel.occurrenceCount, 120)
          keyPress(Qt.Key_Return, Qt.ControlModifier)
          break
        case 43:
          check(!panel.hasDraft, "Ctrl+Enter submits from count")
          panel.startEditingEvent({calendarId:"work", uid:"trip", id:"trip", allDay:true, start:test.key,
            end:"2026-12-19", title:"Trip", location:"Studio · https://meet.google.com/abc-defg-hij"}, "single")
          break
        case 44:
          check(panel.createThroughKey === "2026-12-18" && panel.location.visible && panel.location.text === "Studio"
            && panel.meeting.visible && panel.meeting.text.includes("meet.google.com"), "inclusive dates and separate fields")
          panel.meeting.forceActiveFocus()
          panel.meeting.selectAll()
          keyPress(Qt.Key_Backspace)
          panel.title.text = "Range check"
          panel.title.forceActiveFocus()
          keyPress(Qt.Key_Return)
          break
        case 45:
          check(!panel.hasDraft, "Enter submits from title")
          var multi = Object.assign(test.event("Trip", "08:30", "09:45"), {end:Model.dateTimeIso("2026-12-19", "09:45")})
          panel.startEditingEvent(multi, "single")
          check(panel.timing.start === multi.start && panel.timing.end === multi.end, "multi-day edit")
          panel.setCreateDate("2026-12-17")
          check(panel.timing.endKey === "2026-12-20", "move timed range")
          panel.cancelCreatingEvent()
          panel.openEventMenu(test.series, null)
          break
        case 46:
          check(!find(panel.details.contentItem, n => n.text === "Delete series"), "defer delete")
          click(find(panel.details.contentItem, n => n.text === "Edit…"))
          check(!find(panel.details.contentItem, n => n.text === "This occurrence"), "missing instance has no edit option")
          keyPress(Qt.Key_Escape)
          check(panel.details.opened && panel.details.actionMode === "", "back from edit scope")
          click(find(panel.details.contentItem, n => n.text === "More…"))
          check(find(panel.details.contentItem, n => n.text === "Delete series"), "More exposes series removal")
          panel.closeEventMenu()
          panel.openEventMenu(Object.assign({}, test.series, {rid:"20261216T090000"}), null)
          break
        case 47:
          click(find(panel.details.contentItem, n => n.text === "Edit…"))
          break
        case 48:
          click(find(panel.details.contentItem, n => n.text === "This occurrence"))
          check(panel.editScope === "this" && find(panel, n => n.text === "Edit this occurrence"), "scope heading")
          panel.cancelCreatingEvent()
          backend.cachedCalendars = Array.from({length:8}, (_, i) => ({id:"sample"+i,name:"Sample "+i}))
          panel.height = 500
          panel.startSettings()
          break
        case 49:
          var save = find(panel, n => n.text === "Save changes")
          check(!save.enabled && save.mapToItem(panel,0,0).y + save.height <= panel.height, "pinned clean settings footer")
          check(!panel.hoursExpanded, "collapsed hours")
          click(find(panel, n => n.text === "24-hour"))
          check(save.enabled && panel.settingsChanged, "dirty preferences")
          keyPress(Qt.Key_Escape)
          break
        case 50:
          check(panel.confirm.opened && panel.confirm.action === "Discard changes", "protect preferences on Escape")
          keyPress(Qt.Key_Escape)
          check(panel.showingSettings && panel.draftTimeFormat === "24h", "keep preferences")
          click(find(panel, n => n.text === "Cancel"))
          panel.confirm.accept()
          check(!panel.showingSettings && panel.timeFormat === "12h", "confirmed discard")
          panel.startSettings()
          keyPress(Qt.Key_Escape)
          check(!panel.showingSettings, "clean Escape")
          panel.startSettings()
          panel.hoursExpanded = true
          panel.draftCustomWeekEndHour = 7
          check(!!panel.settingsError && !find(panel, n => n.text === "Save changes").enabled, "invalid hour range")
          panel.draftCustomWeekEndHour = 16
          panel.draftTimeFormat = "24h"
          panel.draftReminderMinutes = "0"
          break
        case 51:
          var apply = find(panel, n => n.text === "Save changes")
          check(apply.enabled && apply.mapToItem(panel,0,0).y + apply.height <= panel.height, "footer after expanding hours")
          click(apply)
          check(!panel.showingSettings && panel.reminderMinutes === 0 && panel.customWeekEndHour === 16, "save preferences")
          test.loadDay([test.local], [])
          panel.startCreatingEventAt("2026-12-31", 23.5, 24)
          check(panel.endClock.display === "00:00" && panel.timing.minutes === 30, "24-hour midnight")
          panel.cancelCreatingEvent()
          panel.startCreatingEventAt(test.key, 9, 10)
          break
        case 52:
          click(find(panel, n => n.text === "End date"))
          break
        case 53:
          keyPress(Qt.Key_Right)
          keyPress(Qt.Key_Return)
          check(panel.createEndKey === "2026-12-17" && panel.timing.minutes === 1500, "explicit end date")
          panel.repeatOpen = true
          panel.selectPreset("custom")
          panel.locationOpen = true
          panel.meetingOpen = true
          panel.height = 360
          break
        case 54:
          var point = panel.actions.mapToItem(panel,0,0)
          check(point.y > 0 && point.y + panel.actions.height <= panel.height, "actions stay visible in tall draft")
          panel.meeting.forceActiveFocus()
          break
        case 55:
          break // let the scroll finish
        case 56:
          check(panel.meeting.mapToItem(panel,0,0).y + panel.meeting.height < panel.actions.mapToItem(panel,0,0).y,
            "scroll focused field above pinned footer")
          panel.cancelCreatingEvent()
          panel.height = panel.frameHeight
          backend.cachedCalendars = [{id: "work", name: "Work"}, {id: "home", name: "Home"}]
          test.loadDay(backend.calendars, [test.event("Early", "06:00", "06:30"), test.event("Planning", "09:00", "10:00")])
          panel.setView("month")
          break
        case 57:
        case 69:
          panel.width = test.step === 57 ? 860 : 1080
          panel.settings = {showDayPanel: test.step === 69}
          break
        case 58:
        case 70:
          break // let the day panel finish resizing
        case 59:
        case 71:
          test.placed = test.landmarks()
          panel.startCreatingEventAt(test.key, 9, 10)
          break
        case 60:
        case 72:
          test.checkPlaced("add event")
          test.save = test.place(panel.actions)
          panel.title.text = "Draft"
          panel.createEndTime = "xx"
          check(panel.draftProblem !== "", "schedule problem")
          break
        case 61:
        case 73:
          test.checkPlaced("draft")
          check(test.place(panel.actions) === test.save, "a problem leaves Save in place")
          panel.createEndTime = "10:00"
          panel.repeatOpen = true
          panel.locationOpen = true
          break
        case 62:
        case 74:
          test.checkPlaced("optional fields")
          panel.hideEditor()
          test.checkPlaced("hidden draft")
          panel.startCreatingEvent()
          panel.cancelCreatingEvent()
          panel.dismissedNotice = ""
          backend.errorMessage = "Sync failed"
          backend.status = "error"
          break
        case 63:
        case 75:
          check(find(panel, n => n.text === "Dismiss"), "sync notice")
          test.checkPlaced("sync error")
          click(find(panel, n => n.text === "Dismiss"))
          check(panel.notice === "", "dismiss notice")
          backend.errorCode = "eds-starting"
          backend.status = "loading"
          break
        case 64:
        case 76:
          test.checkPlaced("calendar service starting")
          backend.errorCode = ""
          backend.errorMessage = ""
          backend.status = "ready"
          panel.startSettings()
          break
        case 65:
        case 77:
          test.checkPlaced("settings")
          panel.cancelSettings()
          panel.setView("week")
          break
        case 66:
        case 78:
          test.checkPlaced("week")
          test.hoursTop = test.place(panel.scroller)
          panel.selectedKey = "2026-12-30"
          break
        case 67:
        case 79:
          test.checkPlaced("year boundary")
          check(test.place(panel.scroller) === test.hoursTop, "hours stay put without early events")
          panel.setView("day")
          break
        case 68:
        case 80:
          test.checkPlaced("day")
          panel.selectedKey = test.key
          panel.setView("month")
          break
        case 81:
          test.loadDay([{id: "work", name: "Work"}, {id: "home", name: "Home"}], [])
          var trip = Object.assign(test.event("Trip <2027>", "18:00", "19:00"), {location: "Room <A>",
            end: Model.dateTimeIso("2026-12-18", "10:00")})
          panel.startEditingEvent(trip, "single")
          check(panel.title.text === "Trip <2027>" && panel.location.text === "Room <A>", "brackets reach the editor")
          click(panel.allDayControl)
          check(panel.createAllDay && panel.createThroughKey === "2026-12-18", "all day keeps every day")
          click(panel.allDayControl)
          check(!panel.createAllDay && panel.createEndKey === "2026-12-18" && panel.timing.end === trip.end, "timed again keeps its end")
          panel.cancelCreatingEvent()
          panel.startEditingEvent(Object.assign(trip, {end: Model.dateTimeIso("2026-12-17", "00:00")}), "single")
          click(panel.allDayControl)
          check(panel.createThroughKey === test.key, "ending at midnight stays on one day")
          panel.cancelCreatingEvent()
          break
        case 82:
          panel.close()
          panel.selectedKey = "2027-03-03"
          panel.viewMonth = 2
          panel.open()
          check(panel.selectedKey === panel.todayKey && panel.viewMonth === new Date().getMonth(), "reopen on today")
          panel.selectedKey = "2027-03-03"
          panel.startCreatingEvent()
          panel.title.text = "Unfinished"
          panel.close()
          panel.open()
          check(panel.selectedKey === "2027-03-03" && panel.hasDraft, "reopen beside an unfinished draft")
          panel.startCreatingEvent()
          panel.cancelCreatingEvent()
          break
        case 83:
          test.loadDay(backend.calendars, [test.event("On", "09:00", "10:00"),
            Object.assign(test.event("Off", "11:00", "12:00"), {status: "cancelled"})])
          panel.viewYear = 2026
          panel.viewMonth = 11
          break
        case 84:
        case 85:
          var struck = title => find(panel, n => n.text === title && n.font && n.textFormat !== undefined).font.strikeout
          check(struck("Off") && !struck("On"), "cancelled events are crossed out")
          panel.setView("day")
          break
        case 86:
          // A new series time gives every occurrence a new ID. None of the old ones may stay.
          backend.cachedEvents = Model.normalizeEvents([1, 2].map(n => Object.assign(test.event("Class", "09:00", "10:00"),
            {id: "old" + n, rid: "old" + n})).concat(test.event("On", "09:00", "10:00")))
          backend.pendingUpdateOriginal = backend.cachedEvents[0]
          backend.pendingUpdateScope = "all"
          backend.finishUpdate(JSON.stringify({ok: true, event: test.event("Class", "17:00", "18:00"),
            events: [1, 2].map(n => Object.assign(test.event("Class", "17:00", "18:00"), {id: "new" + n, rid: "new" + n}))}), 0)
          check(backend.cachedEvents.map(e => e.id).sort().join() === "On,new1,new2", "replace a series")
          panel.close()
          backend.status = "ready"
          backend.backgroundSyncMs = 100
          break
        case 87:
        case 88:
          break // the script checks that the closed panel still syncs
        case 89:
          console.log("panel workflows passed")
          Qt.quit()
        }
      } catch (error) {
        console.error(error, error.stack)
        Qt.quit()
      }
    }
  }
}
