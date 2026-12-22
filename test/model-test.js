const assert = require('assert')
const model = require('../CalendarModel.js')

function localIso(key, time) {
  return model.dateTimeIso(key, time)
}

const events = model.normalizeEvents([
  {
    uid: '2',
    calendar_uid: 'work',
    calendar: 'Work',
    summary: 'Later',
    start: localIso('2026-08-20', '17:00'),
    end: localIso('2026-08-20', '18:00')
  },
  {
    id: '1',
    calendarId: 'personal',
    calendarName: 'Personal',
    title: 'Earlier',
    start: localIso('2026-08-20', '09:00'),
    end: localIso('2026-08-20', '10:00')
  }
])

assert.equal(events.length, 2)
assert.equal(events[0].id, '2')
assert.equal(events[0].uid, '2')
assert.equal(events[0].calendarId, 'work')
assert.equal(events[0].title, 'Later')
// Brackets are the user's own text. Views draw it as plain text, and the editor
// saves it back, so nothing may be removed or cut short.
assert.equal(model.plainDisplay('<img src="https://evil.test/x">Alert\u0007'), '<img src="https://evil.test/x">Alert')
const written = model.normalizedEvent({ id: 'x', title: 'Review <draft> notes', location: 'Room <A>' + '-'.repeat(900), description: '<p>' + 'n'.repeat(5000), start: '2026-08-20T09:00:00Z' })
assert.deepEqual([written.title, written.location.length, written.description.length], ['Review <draft> notes', 908, 5003])

const grouped = model.eventsByDay(events)
assert.equal(grouped['2026-08-20'].length, 2)
assert.equal(grouped['2026-08-20'][0].title, 'Earlier')
assert.equal(model.eventCountForDay(grouped, '2026-08-20'), 2)
assert.equal(model.eventCountForDay(grouped, '2026-08-21'), 0)

const grid = model.monthGrid(2026, 7, 1, '2026-08-20', grouped)
assert.equal(grid.length, 6)
assert(grid.every(week => week.days.length === 7))
const selected = grid.flatMap(week => week.days).find(day => day.key === '2026-08-20')
assert.equal(selected.today, true)
assert.equal(selected.eventCount, 2)
assert.equal(selected.previews.length, 2)
assert.equal(selected.extra, 0)
assert.equal(selected.previews[0].title, 'Earlier')

const mondayMonthRange = model.monthRange(2026, 7, 1)
assert.equal(model.localDateKeyFromIso(mondayMonthRange.start), '2026-07-27')
assert.equal(model.localDateKeyFromIso(mondayMonthRange.end), '2026-09-07')
assert.equal(grid[0].days[0].key, model.localDateKeyFromIso(mondayMonthRange.start))
assert.equal(model.nextDateKey(grid[5].days[6].key), model.localDateKeyFromIso(mondayMonthRange.end))

const sundayMonthRange = model.monthRange(2026, 7, 0)
assert.equal(model.localDateKeyFromIso(sundayMonthRange.start), '2026-07-26')
assert.equal(model.localDateKeyFromIso(sundayMonthRange.end), '2026-09-06')

const yearBoundaryRange = model.monthRange(2026, 11, 1)
assert.equal(model.localDateKeyFromIso(yearBoundaryRange.start), '2026-11-30')
assert.equal(model.localDateKeyFromIso(yearBoundaryRange.end), '2027-01-11')

const overlapEvents = model.eventsInRange([
  { id: 'overlap', title: 'September overlap', start: '2026-09-01', end: '2026-09-02', allDay: true },
  { id: 'timed', title: 'Noon overflow', start: localIso('2026-09-01', '12:00'), end: localIso('2026-09-01', '13:00') },
  { id: 'outside', title: 'Outside grid', start: localIso('2026-09-07', '13:00'), end: localIso('2026-09-07', '14:00') }
], mondayMonthRange.start, mondayMonthRange.end)
assert.deepEqual(overlapEvents.map(event => event.id).sort(), ['overlap', 'timed'])
const overlapDay = model.monthGrid(2026, 7, 1, '2026-08-20', model.eventsByDay(overlapEvents)).flatMap(week => week.days).find(day => day.key === '2026-09-01')
assert.equal(overlapDay.eventCount, 2)
assert.equal(overlapDay.previews[0].title, 'September overlap')

assert.equal(model.eventIsPast({ start: '2026-08-21T09:00:00Z', end: '2026-08-21T10:00:00Z', allDay: false }, new Date('2026-08-21T15:00:00Z')), true)
assert.equal(model.eventIsPast({ start: '2026-08-21T14:00:00Z', end: '2026-08-21T16:00:00Z', allDay: false }, new Date('2026-08-21T15:00:00Z')), false)
assert.equal(model.eventIsPast({ start: '2026-08-21', end: '2026-08-22', allDay: true }, new Date(2026, 7, 21, 15, 0)), false)
assert.equal(model.eventIsPast({ start: '2026-08-20', allDay: true }, new Date(2026, 7, 21, 15, 0)), true)

assert.deepEqual(model.monthPreviewLayout(60, 12, 1), { rows: 4, height: 14 })
assert.deepEqual(model.monthPreviewLayout(60, 14, 1), { rows: 4, height: 14 })
assert.deepEqual(model.monthPreviewLayout(59, 14, 1), { rows: 3, height: 18 })
assert.deepEqual(model.monthPreviewLayout(60, 16, 1), { rows: 3, height: 19 })
assert.deepEqual(model.monthPreviewLayout(10, 12, 1), { rows: 0, height: 0 })

const busyKey = '2026-08-20'
const busyEvents = model.eventsByDay([
  ...Array.from({ length: 9 }, (_, i) => ({
    id: String(i), title: 'Meeting ' + i,
    start: localIso(busyKey, (10 + i) + ':00'), end: localIso(busyKey, (11 + i) + ':00')
  })),
  { id: 'all', title: 'Work', start: busyKey, end: '2026-08-21', allDay: true }
])
function busyDay(count, limit) {
  const entries = { [busyKey]: busyEvents[busyKey].slice(0, count) }
  return model.monthGrid(2026, 7, 1, busyKey, entries, limit).flatMap(week => week.days).find(day => day.key === busyKey)
}
for (const count of [0, 1, 2, 3, 4, 5, 10]) {
  const day = busyDay(count)
  assert.equal(day.eventCount, count)
  assert.deepEqual(day.previews.map(event => event.id), ['all', '0', '1', '2'].slice(0, count))
  assert.equal(day.extra, Math.max(0, count - 4))
}
const compactDay = busyDay(10, 3)
assert.equal(compactDay.previews.length, 3)
assert.equal(compactDay.extra, 7)
assert.equal(busyDay(10, 0).extra, 10)
assert.equal(model.monthOverflowText(busyDay(10), busyEvents, '12h'), '1 PM  Meeting 3\n2 PM  Meeting 4\n3 PM  Meeting 5\n4 PM  Meeting 6\n5 PM  Meeting 7\n…')
assert.equal(model.monthOverflowText(compactDay, busyEvents, '24h').split('\n')[0], '12:00  Meeting 2')
const markup = { [busyKey]: [{ title: '<img src="https://evil.test/x">Lunch\nmeeting', allDay: true }] }
assert.equal(model.monthOverflowText(busyDay(1, 0), markup, '24h'), 'All day  <img src="https://evil.test/x">Lunch meeting')

const response = model.parseHelperResponse(JSON.stringify({ ok: true, provider: 'mock', calendars: [], events }))
assert.equal(response.ok, true)
assert.equal(response.provider, 'mock')
assert.equal(response.events.length, 2)

const operation = model.parseOperationResponse(JSON.stringify({ ok: true, provider: 'evolution-data-server', uid: 'abc', event: { id: 'abc', title: 'Created', start: '2026-08-20T09:00:00Z' }, events: [{ id: 'abc:1', uid: 'abc', rid: '1', title: 'Created', start: '2026-08-20T09:00:00Z' }] }))
assert.equal(operation.ok, true)
assert.equal(operation.uid, 'abc')
assert.equal(operation.event.title, 'Created')
assert.equal(operation.events.length, 1)
assert.equal(operation.events[0].rid, '1')

const bad = model.parseHelperResponse('{')
assert.equal(bad.ok, false)
assert.equal(bad.error.code, 'invalid-json')

assert.deepEqual(model.weekdayOrder(1), [1, 2, 3, 4, 5, 6, 0])
assert.deepEqual(model.stepMonth(2026, 11, 1), { year: 2027, month: 0 })
assert.match(model.formatTime('2026-08-20T09:05:00Z', false), /AM|PM/)
assert.equal(model.formatTime('2026-08-20T09:05:00Z', true), 'All day')
assert.equal(model.formatClockTime(0, 0), '12 AM')
assert.equal(model.providerLabel('caldav'), 'CalDAV')
assert.equal(model.providerLabel('webcal'), 'iCalendar')
assert.equal(model.providerLabel('caldav', 'caldav.icloud.com'), 'iCloud')
assert.equal(model.providerLabel('caldav', 'caldav.fastmail.com'), 'Fastmail')
assert.equal(model.calendarChoiceLabel({ id: 'a', name: 'Personal', provider: 'local' }, {}), 'Personal · On this computer')
assert.equal(model.calendarChoiceLabel({ id: 'b', name: 'Personal', provider: 'caldav', host: 'caldav.icloud.com' }, {}), 'Personal · iCloud')
assert.equal(model.canRemoveCalendar({ id: 'omarchy-calendar-caldav-1', provider: 'caldav' }), true)
assert.equal(model.canRemoveCalendar({ id: 'omarchy-calendar-local-1', provider: 'local' }), true)
assert.equal(model.canRemoveCalendar({ id: 'system-calendar', provider: 'local' }), false)
assert.equal(model.canRemoveCalendar({ id: 'birthdays', provider: 'local', readonly: true }), false)
assert.equal(model.canRemoveCalendar({ id: '', provider: 'local' }), false)
assert.equal(model.canHideCalendar({ id: 'system-calendar', provider: 'local' }), true)
assert.equal(model.canHideCalendar({ id: 'birthdays', provider: 'local', readonly: true }), true)
assert.equal(model.canHideCalendar({ id: 'omarchy-calendar-caldav-1', provider: 'caldav' }), false)
assert.equal(model.canHideCalendar({ id: '', provider: 'local' }), false)
assert.equal(model.parseHelperResponse('{"ok":true,"hiddenCalendarCount":2}').hiddenCalendarCount, 2)
assert.equal(model.parseHelperResponse('{"ok":true}').hiddenCalendarCount, 0)
assert.equal(model.parseHelperResponse('not json').hiddenCalendarCount, 0)
assert.equal(model.colorsMatch('#285FF4FF', '#285ff4'), true)
assert.ok(model.colorLuminance('#f9e2af') > model.colorLuminance('#1e1e2e'))
assert.equal(model.contrastRatio('#fff', '#000'), 21)
assert.equal(model.contrastingForeground('#b3d58f', '#4c4f69', '#eff1f5'), '#4c4f69')
for (const [fg, bg] of [['#c0caf5', '#1a1b26'], ['#4c4f69', '#eff1f5']]) {
  for (const fill of ['#b3d58f', '#444866', '#1e1e2e', '#b65e87', '#888888', '#757575', bg]) {
    assert(model.contrastRatio(fill, model.contrastingForeground(fill, fg, bg)) >= 4.5)
  }
}
for (const value of [false, 'false', 'False']) assert.equal(model.sidebarEnabled(value), false)
for (const value of [true, 'true', undefined]) assert.equal(model.sidebarEnabled(value), true)
assert.equal(model.calendarAction({id:'system-calendar'}), 'Hide')
assert.equal(model.calendarAction({id:'omarchy-calendar-local-test'}), 'Remove local calendar')
assert.equal(model.calendarAction({id:'omarchy-calendar-1',provider:'webcal'}), 'Unsubscribe')
assert.equal(model.calendarAction({id:'omarchy-calendar-2',provider:'caldav'}), 'Disconnect')
assert(model.readOnlyCalendar({id:'external',provider:'webcal'}))
assert(model.readOnlyCalendar({id:'omarchy-calendar-webcal-1'}))
assert(model.readOnlyCalendar(null))
assert(!model.readOnlyCalendar({id:'work'}))
const master = model.normalizedEvent({uid:'example', calendarId:'work', recurring:true, start:localIso('2026-08-20','10:00')})
assert.equal(model.eventsByDay([master])['2026-08-20'][0].recurring, true)
assert.equal(model.eventScope(master, 'this'), '')
assert.equal(model.eventScope(master, 'all'), 'all')
assert.equal(model.eventScope({...master, recurring:false}, 'this'), 'single')
assert.equal(model.eventScope({...master, rid:'20260820T100000Z'}, 'this'), 'this')
assert.equal(model.calendarDisplayName({ id: 'a', name: 'Personal' }, { a: 'Home' }), 'Home')
assert.equal(model.calendarDisplayColor({ id: 'a', color: '#fff' }, { a: '#8aadf4' }, 0), '#8aadf4')
const august20 = model.dayRange('2026-08-20')
const august21 = model.dayRange('2026-08-21')
assert.equal(model.eventsInRange(events, august20.start, august20.end).length, 2)
assert.equal(model.eventsInRange(events, august21.start, august21.end).length, 0)
assert.equal(model.formatClockTime(24, 0), '12 AM next day')
assert.equal(model.formatClockTime(24, 0, '24h'), '24:00')
assert.equal(model.formatClockTime(15, 30), '3:30 PM')
assert.equal(model.formatClockTime(15, 30, '24h'), '15:30')
assert.equal(model.formatHourLabel(12), '12 PM')
assert.equal(model.formatHourLabel(24), '12 AM')
assert.equal(model.formatHourLabel(24, '24h'), '00:00')
assert(model.dateTimeIso('2026-08-20', '09:05').endsWith('Z'))
assert.equal(new Date(model.dateTimeIso('2026-08-20', '8am')).getHours(), 8)
assert.equal(new Date(model.dateTimeIso('2026-08-20', '3pm')).getHours(), 15)
assert.equal(new Date(model.dateTimeIso('2026-08-20', '8:30 pm')).getMinutes(), 30)
assert.equal(model.localDateKeyFromIso(model.dateTimeIso('2026-08-20', '24:00')), '2026-08-21')
assert.equal(model.dateTimeIso('bad', '09:05'), '')
assert.equal(model.dateTimeIso('2026-99-99', '09:05'), '')
assert.equal(model.dateTimeIso('2026-08-20', 'bad'), '')
assert.equal(model.dateTimeIso('2026-08-20', '24:30'), '')
assert.equal(model.dateTimeIso('2026-08-20', '13pm'), '')
assert.deepEqual(model.daysForView('2026-08-20', 'work-week', 1).map(model.keyForDate), ['2026-08-17', '2026-08-18', '2026-08-19', '2026-08-20', '2026-08-21'])
assert.deepEqual(model.daysForView('2026-08-20', 'week', 1).map(model.keyForDate), ['2026-08-17', '2026-08-18', '2026-08-19', '2026-08-20', '2026-08-21', '2026-08-22', '2026-08-23'])
assert.equal(model.daysForView('2026-08-20', 'day', 1).map(model.keyForDate)[0], '2026-08-20')
for (const [key, firstDay, expected] of [
  ['2026-12-19', 0, '2026-12-18'], ['2026-12-19', 1, '2026-12-18'],
  ['2026-12-20', 0, '2026-12-21'], ['2026-12-20', 1, '2026-12-18'],
  ['2026-12-23', 0, '2026-12-23'], ['2026-12-23', 1, '2026-12-23'],
  ['2027-01-31', 0, '2027-02-01'], ['2023-01-01', 1, '2022-12-30']
]) {
  const selected = model.workWeekSelection(key, firstDay)
  assert.equal(selected, expected)
  assert.deepEqual(model.viewRange(selected, 'work-week', firstDay), model.viewRange(key, 'work-week', firstDay))
}
assert.equal(model.viewTitle('2026-08-20', 'day', 1), 'Thursday, August 20')
assert.equal(model.viewTitle('2026-08-20', 'week', 1), 'August 17-23, 2026')
assert.equal(model.eventHour({ start: model.dateTimeIso('2026-08-20', '09:30') }), 9.5)
assert.equal(model.eventEndHour({ start: model.dateTimeIso('2026-08-20', '09:00'), end: model.dateTimeIso('2026-08-20', '15:30') }, '2026-08-20'), 15.5)

const overnightStart = model.dateTimeIso('2026-08-21', '22:00')
const overnightEnd = model.endDateTimeIso('2026-08-21', '22:00', '02:00')
assert.ok(Date.parse(overnightEnd) > Date.parse(overnightStart))
assert.equal(model.localDateKeyFromIso(overnightEnd), '2026-08-22')
assert.equal(model.endDateTimeIso('2026-08-21', '22:00', '22:00'), '')
const nextYear = model.eventTiming('2026-12-31', '23:30', '01:00')
assert.equal(nextYear.endKey, '2027-01-01')
assert.equal(model.durationLabel(nextYear.minutes), '1h 30m')
assert.equal(model.eventTiming('2026-08-31', '23:30', '24:00').minutes, 30)
assert.equal(model.eventTiming('2026-08-31', '11:30 PM', '1 AM').endKey, '2026-09-01')
assert.equal(model.eventTiming('2026-08-31', '22:00', '22:00'), null)
assert.equal(model.clockInput('24:00', '12h'), '12:00 AM')
assert.equal(model.clockInput('24:00', '24h'), '00:00')
assert.equal(model.clockInput('12:00', '12h'), '12:00 PM')
assert.equal(model.clockInput('9:07 pm', '24h'), '21:07')
assert.equal(model.eventTiming('2026-08-31', '9 PM', '21:00'), null)
assert.equal(model.eventTiming('2026-12-31', '23:30', '00:00', '2027-01-02').minutes, 1470)
assert.equal(model.eventTiming('2026-12-31', '23:30', '00:00', '2026-12-30'), null)
assert.equal(model.offsetDateKey('2027-01-01', -1), '2026-12-31')
assert.equal(model.daysBetween('2026-03-07', '2026-03-09'), 2)
assert.equal(model.daysBetween('2026-10-31', '2026-11-02'), 2)
if (['America/Chicago', 'America/New_York'].includes(process.env.TZ)) {
  assert.equal(model.eventTiming('2026-03-08', '01:30', '02:30'), null)
  assert.equal(model.eventTiming('2026-03-08', '01:30', '03:30').minutes, 60)
  assert.equal(model.eventTiming('2026-11-01', '00:30', '02:30').minutes, 180)
}
if (['America/Chicago', 'America/New_York'].includes(process.env.TZ)) {
  assert.equal(model.eventTiming('2026-03-07', '23:30', '03:30').minutes, 180)
  assert.equal(model.eventTiming('2026-10-31', '23:30', '03:30').minutes, 300)
}
assert.equal(model.localDateKeyFromIso(model.endDateTimeIso('2026-08-21', '22:00', '23:00')), '2026-08-21')
const overnight = { id: 'night', title: 'Late', start: overnightStart, end: overnightEnd, allDay: false }
assert.deepEqual(model.eventDayKeys(overnight), ['2026-08-21', '2026-08-22'])
assert.equal(model.eventsForDay([overnight], '2026-08-21').length, 1)
assert.equal(model.eventsForDay([overnight], '2026-08-22').length, 1)
assert.equal(model.eventHour(overnight, '2026-08-21'), 22)
assert.equal(model.eventHour(overnight, '2026-08-22'), 0)
assert.equal(model.eventEndHour(overnight, '2026-08-21'), 24)
assert.equal(model.eventEndHour(overnight, '2026-08-22'), 2)
const nightLayoutFri = model.layoutTimedEvents([overnight], '2026-08-21', 0, 24)
const nightLayoutSat = model.layoutTimedEvents([overnight], '2026-08-22', 0, 24)
assert.equal(nightLayoutFri.length, 1)
assert.equal(nightLayoutFri[0].startHour, 22)
assert.equal(nightLayoutFri[0].endHour, 24)
assert.equal(nightLayoutSat.length, 1)
assert.equal(nightLayoutSat[0].startHour, 0)
assert.equal(nightLayoutSat[0].endHour, 2)
assert.equal(model.layoutTimedEvents([overnight], '2026-08-22', 8, 18).length, 0)
const limitedDay = '2026-08-20'
const limitedEvents = [
  ['early', '06:00', '06:30'], ['ends at opening', '07:00', '08:00'],
  ['morning', '07:45', '08:15'], ['afternoon', '17:45', '18:30'],
  ['starts at closing', '18:00', '19:00'], ['late', '21:00', '22:00']
].map(([id, start, end]) => ({ id, start: localIso(limitedDay, start), end: localIso(limitedDay, end) }))
limitedEvents.push({ id: 'all day', start: limitedDay, allDay: true })
const limited = model.timeGridDay(model.eventsByDay(limitedEvents), limitedDay, 8, 18)
assert.deepEqual(limited.earlier.map(e => e.id), ['early', 'ends at opening'])
assert.deepEqual(limited.later.map(e => e.id), ['starts at closing', 'late'])
assert.deepEqual(limited.segments.map(s => [s.event.id, s.startHour, s.endHour, s.lanes]), [
  ['morning', 8, 8.25, 1], ['afternoon', 17.75, 18, 1]
])
assert.equal(limited.segments[0].event.start, localIso(limitedDay, '07:45'))
assert.equal(model.layoutTimedEvents(limitedEvents, limitedDay, 0, 24).length, 6)
assert.equal(model.eventListTime(overnight, '2026-08-22', '12h'), '12 AM')
const midnightEnd = { id: 'mid', title: 'Till midnight', start: model.dateTimeIso('2026-08-21', '22:00'), end: model.dateTimeIso('2026-08-22', '00:00'), allDay: false }
assert.deepEqual(model.eventDayKeys(midnightEnd), ['2026-08-21'])
const multiDay = { id: 'multi', title: 'Trip', start: '2026-08-21', end: '2026-08-24', allDay: true }
assert.deepEqual(model.eventDayKeys(multiDay), ['2026-08-21', '2026-08-22', '2026-08-23'])

const layout = model.layoutTimedEvents([
  { id: 'a', title: 'A', start: model.dateTimeIso('2026-08-20', '09:00'), end: model.dateTimeIso('2026-08-20', '15:30') },
  { id: 'b', title: 'B', start: model.dateTimeIso('2026-08-20', '09:00'), end: model.dateTimeIso('2026-08-20', '10:00') },
  { id: 'c', title: 'C', start: model.dateTimeIso('2026-08-20', '16:00'), end: model.dateTimeIso('2026-08-20', '17:00') }
], '2026-08-20', 7, 21)
assert.equal(layout[0].lanes, 2)
assert.equal(layout[1].lanes, 2)
assert.equal(layout[2].lanes, 1)
assert.notEqual(layout[0].lane, layout[1].lane)
const shortCalls = [['09:00','09:15'], ['09:15','09:30'], ['09:30','09:45'], ['09:05','09:40'], ['10:00','11:00']]
  .map(([start,end], i) => ({id:String(i), start:localIso(limitedDay,start), end:localIso(limitedDay,end)}))
const compact = model.timeGridDay(shortCalls, limitedDay, 8, 18, 22 / 42).segments
assert.equal(compact.length, 3)
assert.deepEqual(compact[0].group.map(item => item.id), ['0','1','2'])
assert.equal(compact[0].endHour, 9.75)
assert.equal(compact[1].lane, 1)
assert.equal(compact[2].lanes, 1)
assert.equal(model.timeGridDay(shortCalls, limitedDay, 8, 18, 0.2).segments.length, 5)

const weekly = model.defaultRecurrence('2026-08-20')
weekly.freq = 'weekly'
weekly.weekdays = [false, false, true, false, true, false, false]
assert.equal(model.serializeRecurrence(weekly), 'FREQ=WEEKLY;BYDAY=TU,TH')
assert.equal(model.summarizeRecurrence(weekly), 'Every week on Tuesday and Thursday')

const daily = model.parseRRule('FREQ=DAILY;INTERVAL=2;COUNT=5', '2026-08-20')
assert.equal(daily.freq, 'daily')
assert.equal(daily.interval, 2)
assert.equal(daily.end, 'count')
assert.equal(model.serializeRecurrence(daily), 'FREQ=DAILY;INTERVAL=2;COUNT=5')
assert.equal(model.summarizeRecurrence(daily), 'Every 2 days, 5 times')

const monthLast = model.parseRRule('FREQ=MONTHLY;BYDAY=FR;BYSETPOS=-1;UNTIL=20261218T235959Z', '2026-08-21')
assert.equal(monthLast.monthlyMode, 'byday')
assert.equal(monthLast.bysetpos, -1)
assert.equal(model.serializeRecurrence(monthLast), 'FREQ=MONTHLY;BYDAY=FR;BYSETPOS=-1;UNTIL=20261218')
assert.match(model.summarizeRecurrence(monthLast), /last Friday/)

const yearly = model.defaultRecurrence('2026-08-21')
yearly.freq = 'yearly'
assert.equal(model.serializeRecurrence(yearly), 'FREQ=YEARLY;BYMONTH=8;BYMONTHDAY=21')
assert.equal(model.summarizeRecurrence(yearly), 'Every year on August 21')

const weekday = model.parseRRule('FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', '2026-08-20')
assert.equal(weekday.freq, 'weekday')
assert.equal(model.serializeRecurrence(weekday), 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR')
assert.equal(model.summarizeRecurrence(weekday), 'Every weekday')
assert.equal(model.serializeRecurrence(model.defaultRecurrence('2026-08-20')), '')
assert.equal(model.nextOccurrenceDate('2026-08-21', weekly), '2026-08-25')
assert.equal(model.nextOccurrenceDate('2026-08-25', weekly), '2026-08-25')
function preview(key, rule) {
  return model.recurrencePreview(key, model.parseRRule(rule, key))
}
assert.deepEqual(preview('2026-12-16', 'FREQ=WEEKLY;BYDAY=FR;UNTIL=20261217'),
  {first: '2026-12-18', dates: []})
assert.deepEqual(preview('2026-12-16', 'FREQ=WEEKLY;BYDAY=FR;UNTIL=20261218').dates, ['2026-12-18'])
assert.deepEqual(preview('2026-12-16', 'FREQ=WEEKLY;INTERVAL=2;BYDAY=WE,FR').dates,
  ['2026-12-16', '2026-12-18', '2026-12-30'])
assert.deepEqual(preview('2026-12-20', 'FREQ=WEEKLY;INTERVAL=2;BYDAY=SU,MO').dates,
  ['2026-12-20', '2026-12-28', '2027-01-03'])
assert.deepEqual(preview('2026-12-19', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR;COUNT=1').dates, ['2026-12-21'])
assert.deepEqual(preview('2026-12-16', 'FREQ=MONTHLY;BYMONTHDAY=31').dates,
  ['2026-12-31', '2027-01-31', '2027-03-31'])
assert.deepEqual(preview('2026-12-16', 'FREQ=MONTHLY;BYDAY=FR;BYSETPOS=-1').dates,
  ['2026-12-25', '2027-01-29', '2027-02-26'])
assert.deepEqual(preview('2026-12-16', 'FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=29').dates,
  ['2028-02-29', '2032-02-29', '2036-02-29'])
assert.equal(preview('2026-12-16', 'FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30').first, '')
assert.deepEqual(model.expandRecurringEvent({start: '2026-12-16', end: '2026-12-19', allDay: true},
  'FREQ=WEEKLY;COUNT=2', localIso('2026-12-15', '08:00'), localIso('2026-12-31', '09:00')).map(e => e.end),
  ['2026-12-19', '2026-12-26'])

const gymWeek = model.viewRange('2026-08-25', 'week', 1)
const expanded = model.expandRecurringEvent({
  id: 'series',
  title: 'Gym',
  start: model.dateTimeIso('2026-08-25', '05:00'),
  end: model.dateTimeIso('2026-08-25', '06:00')
}, 'FREQ=WEEKLY;BYDAY=TU,TH', gymWeek.start, gymWeek.end)
assert.equal(expanded.length, 2)
assert.equal(new Date(expanded[0].start).getDay(), 2)
assert.equal(new Date(expanded[1].start).getDay(), 4)

const allDay = model.normalizeEvents([{ id: 'p', title: 'Payday', start: '2026-08-21', end: '2026-08-22', allDay: true }])
assert.equal(model.eventsForDay(allDay, '2026-08-21').length, 1)
assert.equal(model.eventsForDay(allDay, '2026-08-20').length, 0)
assert.equal(model.allDayEventsForDay(allDay, '2026-08-21').length, 1)
assert.equal(model.layoutTimedEvents(allDay, '2026-08-21', 7, 21).length, 0)
assert.equal(model.nextDateKey('2026-08-21'), '2026-08-22')
assert.equal(model.eventDateKey({ start: '2026-08-21', allDay: true }), '2026-08-21')
assert.equal(model.meetingFromText('Join https://zoom.us/j/123456789').provider, 'zoom')
assert.equal(model.meetingFromText('https://meet.google.com/abc-defg-hij').provider, 'meet')
assert.equal(model.meetingFromText('meet.google.com/moy-mhcz-ogi').url, 'https://meet.google.com/moy-mhcz-ogi')
assert.equal(model.meetingFromText('zoom.us/j/123456789').provider, 'zoom')
assert.equal(model.eventMeeting({ location: 'https://teams.microsoft.com/l/meetup-join/x' }).provider, 'teams')
const meetUrl = 'https://meet.google.com/abc-defg-hij'
assert.equal(model.eventRoom({location: 'Studio · ' + meetUrl}), 'Studio')
assert.equal(model.eventRoom({location: meetUrl}), '')
assert.equal(model.eventRoom({location: 'Studio · https://example.com · ' + meetUrl}), 'Studio · https://example.com')
assert.equal(model.eventRoom({location: 'See ' + meetUrl + ' for details'}), 'See ' + meetUrl + ' for details')
assert.equal(model.eventRoom({location: 'Studio', description: meetUrl}), 'Studio')
assert.equal(model.meetingProviderLabel('zoom'), 'Zoom')
assert.equal(model.normalizedReminderMinutes(10), 10)
assert.equal(model.normalizedReminderMinutes('off'), 10)
assert.equal(model.normalizedReminderMinutes(0), 0)
const meeting = { uid: 'meet-1', title: 'Standup', start: '2026-08-21T15:10:00Z', allDay: false, meetingUrl: 'https://zoom.us/j/1', meetingProvider: 'zoom' }
assert.equal(model.reminderDue(meeting, 10, Date.parse('2026-08-21T15:00:00Z')), true)
assert.equal(model.reminderDue(meeting, 10, Date.parse('2026-08-21T14:50:00Z')), false)
assert.equal(model.reminderDue(meeting, 10, Date.parse('2026-08-21T15:10:00Z')), false)
assert.equal(model.reminderDue({ ...meeting, allDay: true }, 10, Date.parse('2026-08-21T15:00:00Z')), false)
assert.equal(model.dueReminders([meeting], 10, {}, Date.parse('2026-08-21T15:00:00Z')).length, 1)
assert.equal(model.dueReminders([meeting], 10, { [model.reminderKey(meeting, 10)]: true }, Date.parse('2026-08-21T15:00:00Z')).length, 0)
assert.ok(model.reminderBody(meeting, '12h').indexOf('Join Zoom') >= 0)
assert.equal(model.reminderDue({ ...meeting, status: 'cancelled' }, 10, Date.parse('2026-08-21T15:00:00Z')), false)
assert.deepEqual([model.eventIsCancelled({ status: 'CANCELLED' }), model.eventIsCancelled({ status: 'confirmed' }), model.eventIsCancelled(null)], [true, false, false])
// omarchy-notification-send takes the text first and the command last, as separate words.
const notice = model.reminderCommand(meeting, '12h', meeting.meetingUrl)
assert.deepEqual(notice.slice(7, 8).concat(notice.slice(9)), ['Standup', '--exec', 'xdg-open', 'https://zoom.us/j/1'])
assert.equal(model.reminderCommand({ ...meeting, title: '-p' }, '12h', '').indexOf('-p'), -1)
assert.equal(model.reminderCommand({ ...meeting, meetingUrl: '' }, '12h', '').indexOf('--exec'), -1)
const pruned = model.pruneFiredKeys({ 'old|2026-08-01T00:00:00Z|10': true, [model.reminderKey(meeting, 10)]: true }, Date.parse('2026-08-21T15:00:00Z'))
assert.equal(pruned['old|2026-08-01T00:00:00Z|10'], undefined)
assert.equal(pruned[model.reminderKey(meeting, 10)], true)
assert.equal(model.monthlyOccurrenceOptions('2026-08-28').some(option => option.value === 'byday:-1'), true)

function assertMonthGrid(year, month, weekStart) {
  const grid = model.monthGrid(year, month, weekStart, '', {})
  const keys = grid.flatMap(week => week.days.map(day => day.key))
  assert.equal(keys.length, 42)
  assert.equal(new Set(keys).size, 42)
  for (let i = 1; i < keys.length; i++) assert.equal(keys[i], model.nextDateKey(keys[i - 1]))
  const range = model.monthRange(year, month, weekStart)
  assert.equal(keys[0], model.localDateKeyFromIso(range.start))
  assert.equal(model.nextDateKey(keys[41]), model.localDateKeyFromIso(range.end))
  const inMonth = grid.flatMap(week => week.days).filter(day => day.inMonth)
  assert.equal(inMonth.length, new Date(year, month + 1, 0).getDate())
  inMonth.forEach(day => {
    assert.equal(day.year, year)
    assert.equal(day.month, month)
  })
}

;[0, 1].forEach(weekStart => {
  [0, 2, 7, 9, 10, 11].forEach(month => assertMonthGrid(2026, month, weekStart))
})

const mondayIds = model.eventsInRange([
  { id: 'first', start: '2026-07-27', end: '2026-07-28', allDay: true },
  { id: 'last', start: '2026-09-06', end: '2026-09-07', allDay: true },
  { id: 'before', start: '2026-07-26', end: '2026-07-27', allDay: true },
  { id: 'after', start: '2026-09-07', end: '2026-09-08', allDay: true }
], mondayMonthRange.start, mondayMonthRange.end).map(event => event.id).sort()
assert.deepEqual(mondayIds, ['first', 'last'])

const sundayIds = model.eventsInRange([
  { id: 'first', start: '2026-07-26', end: '2026-07-27', allDay: true },
  { id: 'last', start: '2026-09-05', end: '2026-09-06', allDay: true },
  { id: 'before', start: '2026-07-25', end: '2026-07-26', allDay: true },
  { id: 'after', start: '2026-09-06', end: '2026-09-07', allDay: true }
], sundayMonthRange.start, sundayMonthRange.end).map(event => event.id).sort()
assert.deepEqual(sundayIds, ['first', 'last'])

const edgeTimed = model.eventsInRange([
  { id: 'lateLast', start: localIso('2026-09-06', '23:00'), end: localIso('2026-09-07', '00:30') },
  { id: 'afterStart', start: localIso('2026-09-07', '01:00'), end: localIso('2026-09-07', '02:00') },
  { id: 'spillIn', start: localIso('2026-07-26', '23:00'), end: localIso('2026-07-27', '00:30') },
  { id: 'beforeStart', start: localIso('2026-07-26', '22:00'), end: localIso('2026-07-26', '23:00') }
], mondayMonthRange.start, mondayMonthRange.end).map(event => event.id).sort()
assert.deepEqual(edgeTimed, ['lateLast', 'spillIn'])

// Events without a length or an end still belong to their day.
const midnight = localIso('2026-08-20', '00:00')
const shortDay = model.dayRange('2026-08-20')
const without = [{ id: 'instant', start: midnight, end: midnight }, { id: 'open', start: '2026-08-20', end: '2026-08-20', allDay: true }]
assert.deepEqual(model.eventsInRange(without, shortDay.start, shortDay.end).map(event => event.id), ['instant', 'open'])
for (const other of ['2026-08-19', '2026-08-21'])
  assert.equal(model.eventsInRange(without, model.dayRange(other).start, model.dayRange(other).end).length, 0)

const spillDay = model.monthGrid(2026, 7, 1, '', model.eventsByDay([
  { id: 'spillIn', start: localIso('2026-07-26', '23:00'), end: localIso('2026-07-27', '00:30') }
])).flatMap(week => week.days)
assert.equal(spillDay.find(day => day.key === '2026-07-27').eventCount, 1)
assert.equal(spillDay.find(day => day.key === '2026-07-26'), undefined)

console.log('ok - calendar model')
