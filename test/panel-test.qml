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
      anchors.fill: parent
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
      if (panel.savePending || backend.savingEvent) return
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
          panel.startEditingEvent(Object.assign(test.event("Series", "23:00", "23:30"), {rid: "20261216T230000"}), "this")
          panel.title.text = "Rescheduled"
          panel.createCalendarId = "home"
          test.signature = panel.draftSignature()
          panel.commitCreatingEvent()
          break
        case 14:
          check(panel.saveFailed && panel.editingEvent.uid === "Series" && panel.editScope === "this", "edit scope")
          check(panel.draftSignature() === test.signature, "failed edit retains changes")
          panel.commitCreatingEvent()
          break
        case 15:
          check(!panel.hasDraft && !panel.editingEvent, "successful edit clears draft")
          panel.startCreatingEvent()
          break
        case 16:
          input.keyClick(Qt.Key_Escape, Qt.NoModifier, 5)
          check(!panel.creatingEvent && !panel.hasDraft, "clean Escape")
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
