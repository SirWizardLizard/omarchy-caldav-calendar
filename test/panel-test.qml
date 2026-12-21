import QtQuick
import QtTest
import Quickshell
import "CalendarModel.js" as Model

ShellRoot {
  id: test
  property int step: 0
  property real offset: 0
  property string signature: ""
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
  function checkEditor() {
    var y = panel.actions.mapToItem(panel, 0, 0).y
    check(panel.creatingEvent && panel.title.activeFocus, "editor focus")
    check(panel.scroller.contentY === 0 && y > 0 && y + panel.actions.height <= panel.height, "visible actions")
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
          check(find(panel, n => n.mode === "row" && n.event.title === "Early"), "earlier list")
          click(find(panel, n => n.text === "1 later"))
          check(panel.selectedKey === test.key, "later selection")
          break
        case 4:
          check(find(panel, n => n.mode === "row" && n.event.title === "Late"), "later list")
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
          check(find(panel, n => n.text === "Review draft"), "review action")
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
          click(find(panel.toolbar, n => n.text === "Review draft"))
          break
        case 38:
          check(panel.creatingEvent && panel.title.text === "Keep me", "agenda and read-only mode preserve draft")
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
