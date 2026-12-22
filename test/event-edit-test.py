#!/usr/bin/env python3
"""Edits must change what was asked for and leave the rest of an event alone."""

from __future__ import annotations

import os
import sys
import tempfile
import time
from datetime import UTC, datetime, timedelta
from importlib.machinery import SourceFileLoader
from pathlib import Path
from types import SimpleNamespace
from zoneinfo import ZoneInfo

os.environ["TZ"] = "America/Chicago"
time.tzset()
scratch = tempfile.TemporaryDirectory()
os.environ["OMARCHY_CALENDAR_CACHE"] = scratch.name

HELPER = Path(__file__).resolve().parents[1] / "helper" / "omarchy-calendar-helper"
mod = SourceFileLoader("omarchy_calendar_helper", str(HELPER)).load_module()
CHICAGO = ZoneInfo("America/Chicago")
IN_CHICAGO = ";TZID=America/Chicago:"


class ZoneClock(mod.IcalClock):
    """The same conversions without Evolution installed."""

    def __init__(self):
        self.local = "America/Chicago"

    def stamp(self, instant, tzid):
        zone = UTC if tzid == "UTC" else ZoneInfo(tzid) if tzid else CHICAGO
        return mod.IcalStamp(instant.astimezone(zone).replace(tzinfo=None), tzid)

    def instant(self, stamp):
        zone = UTC if stamp.tzid == "UTC" else ZoneInfo(stamp.tzid) if stamp.tzid else CHICAGO
        return stamp.wall.replace(tzinfo=zone).astimezone(UTC)


clock = ZoneClock()


def event(*lines, uid="series", title="Series"):
    return mod.VEvent("\r\n".join(["BEGIN:VEVENT", f"UID:{uid}", f"SUMMARY:{title}", *lines, "END:VEVENT", ""]))


def at(month, day, hour=0, minute=0, year=2027):
    return datetime(year, month, day, hour, minute, tzinfo=CHICAGO).astimezone(UTC)


def edit(start, end, title="Series", location="", all_day=False):
    return mod.EventEdit(title, location, start, end, all_day)


def days(start, end, title="Series"):
    return edit(datetime(2027, *start, tzinfo=UTC), datetime(2027, *end, tzinfo=UTC), title, all_day=True)


def line(item, name):
    return next((params + ":" + value for key, params, value in item.fields if key == name), None)


def refuses(action, words):
    try:
        action()
    except ValueError as error:
        assert words in str(error), error
    else:
        raise AssertionError("The edit was accepted")


weekly = event(f"DTSTART{IN_CHICAGO}20270106T183000", f"DTEND{IN_CHICAGO}20270106T193000", "RRULE;X-EVOLUTION-ENDDATE=20270128T003000Z:FREQ=WEEKLY;COUNT=4",
               f"EXDATE{IN_CHICAGO}20270120T183000", "EXDATE:20270128T003000Z", "X-CUSTOM;A=\"b:c\":kept", "BEGIN:VALARM", "TRIGGER:-PT15M", "SUMMARY:alarm", "END:VALARM")
moved = event(f"RECURRENCE-ID{IN_CHICAGO}20270113T183000", f"DTSTART{IN_CHICAGO}20270114T120000", f"DTEND{IN_CHICAGO}20270114T130000", title="Moved once")
renamed = event("RECURRENCE-ID:20270114T003000Z", f"DTSTART{IN_CHICAGO}20270113T183000", f"DTEND{IN_CHICAGO}20270113T193000", title="Just renamed")

# A whole-series time change carries its exceptions along.
series, (kept,) = mod.edit_series(weekly, [moved], "20270106T183000", edit(at(1, 6, 17), at(1, 6, 18, 30)), clock)
assert line(series, "DTSTART") == f"{IN_CHICAGO}20270106T170000" and line(series, "DTEND") == f"{IN_CHICAGO}20270106T183000"
assert line(series, "RRULE") == ":FREQ=WEEKLY;COUNT=4"
assert line(series, "EXDATE") == f"{IN_CHICAGO}20270120T170000,20270127T170000", line(series, "EXDATE")
assert line(kept, "RECURRENCE-ID") == f"{IN_CHICAGO}20270113T170000" and line(kept, "DTSTART") == f"{IN_CHICAGO}20270114T120000"
assert 'X-CUSTOM;A="b:c":kept' in series.text() and "TRIGGER:-PT15M\r\nSUMMARY:alarm\r\nEND:VALARM" in series.text()
_series, (follows,) = mod.edit_series(weekly, [renamed], "20270106T183000", edit(at(1, 6, 17), at(1, 6, 18)), clock)
assert line(follows, "DTSTART") == line(follows, "RECURRENCE-ID") == f"{IN_CHICAGO}20270113T170000" and follows.words("SUMMARY") == "Just renamed"
print("ok - deleted and moved dates survive a new series time")

# Only the title: nothing else may move, whichever occurrence was opened.
for rid, start, end, seen in (("20270106T183000", at(1, 6, 18, 30), at(1, 6, 19, 30), "Series"), ("20270113T183000", at(1, 14, 12), at(1, 14, 13), "Moved once")):
    series, (kept,) = mod.edit_series(weekly, [moved], rid, edit(start, end, "New name"), clock)
    assert series.words("SUMMARY") == "New name" and kept.words("SUMMARY") == "Moved once"
    assert [field for field in series.fields if field[0] != "SUMMARY"] == [field for field in weekly.fields if field[0] != "SUMMARY"]
    series, _kept = mod.edit_series(weekly, [moved], rid, edit(start, end, seen), clock)
    assert series.text() == weekly.text()
# Opened from the moved date, a new time still lands on the series' own days.
series, _kept = mod.edit_series(weekly, [moved], "20270113T183000", edit(at(1, 14, 17), at(1, 14, 18), "Moved once"), clock)
assert line(series, "DTSTART") == f"{IN_CHICAGO}20270106T170000"
print("ok - a rename leaves the times alone")

# Series that older versions stored in UTC move to the local zone on their own days.
evening = event("DTSTART:20270107T003000Z", "DTEND:20270107T013000Z", "RRULE:FREQ=WEEKLY;BYDAY=TH,FR,SA;UNTIL=20270116T235959Z", "EXDATE:20270109T003000Z", uid="omarchy-calendar-1")
series, _none = mod.edit_series(evening, [], "20270108T003000Z", edit(at(1, 7, 17), at(1, 7, 18)), clock)
assert line(series, "DTSTART") == f"{IN_CHICAGO}20270106T170000", line(series, "DTSTART")
assert line(series, "RRULE") == ":FREQ=WEEKLY;BYDAY=WE,TH,FR;UNTIL=20270116T055959Z", line(series, "RRULE")
assert line(series, "EXDATE") == f"{IN_CHICAGO}20270108T170000"
third = event("DTSTART:20270120T003000Z", "DTEND:20270120T013000Z", "RRULE:FREQ=MONTHLY;BYDAY=TU;BYSETPOS=3", uid="omarchy-calendar-2")
series, _none = mod.edit_series(third, [], "20270120T003000Z", edit(at(1, 19, 17), at(1, 19, 18)), clock)
assert line(series, "RRULE") == ":FREQ=MONTHLY;BYDAY=TU;BYSETPOS=3" and line(series, "DTSTART") == f"{IN_CHICAGO}20270119T170000"
# Another app's rule cannot be guessed at, so refuse instead of shifting its days.
foreign = event("DTSTART;TZID=Asia/Tokyo:20270119T083000", "DTEND;TZID=Asia/Tokyo:20270119T093000", "RRULE:FREQ=MONTHLY;BYDAY=3TU")
refuses(lambda: mod.edit_series(foreign, [], "20270119T083000", edit(at(1, 18, 8), at(1, 18, 9)), clock), "different date")
series, _none = mod.edit_series(foreign, [], "20270119T083000", edit(at(1, 18, 18), at(1, 18, 19)), clock)
assert line(series, "DTSTART") == ";TZID=Asia/Tokyo:20270119T090000"
refuses(lambda: mod.edit_series(event("DTSTART:20270106T000000Z", "RRULE:FREQ=DAILY;BYHOUR=1,9"), [], "", edit(at(1, 6), at(1, 6, 1)), clock), "repeat rule")
print("ok - a series keeps its days when its time zone changes")

series, (kept,) = mod.edit_series(weekly, [moved], "20270106T183000", days((1, 6), (1, 7)), clock)
assert line(series, "DTSTART") == ";VALUE=DATE:20270106" and line(series, "DTEND") == ";VALUE=DATE:20270107"
assert line(series, "EXDATE") == ";VALUE=DATE:20270120,20270127" and line(kept, "RECURRENCE-ID") == ";VALUE=DATE:20270113"
whole = event("DTSTART;VALUE=DATE:20270301", "RRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=20270322", "EXDATE;VALUE=DATE:20270308")
series, _none = mod.edit_series(whole, [], "20270301", edit(at(3, 1, 20), at(3, 1, 21)), clock)
assert line(series, "DTSTART") == f"{IN_CHICAGO}20270301T200000" and line(series, "EXDATE") == f"{IN_CHICAGO}20270308T200000"
assert line(series, "RRULE") == ":FREQ=WEEKLY;BYDAY=MO;UNTIL=20270323T045959Z"
print("ok - all-day and timed series convert on the same days")

# One occurrence.
one = mod.edit_occurrence(weekly, [moved], "20270127T183000", edit(at(1, 28, 9), at(1, 28, 10), "Once", "Room"), clock)
assert not one.get("RRULE") and not one.get("EXDATE") and line(one, "RECURRENCE-ID") == f"{IN_CHICAGO}20270127T183000"
assert line(one, "DTSTART") == f"{IN_CHICAGO}20270128T090000" and one.words("LOCATION") == "Room"
again = mod.edit_occurrence(weekly, [moved], "20270113T183000", edit(at(1, 14, 12), at(1, 14, 13), "Again"), clock)
assert line(again, "DTSTART") == line(moved, "DTSTART") and again.words("SUMMARY") == "Again"
refuses(lambda: mod.edit_occurrence(weekly, [], "nonsense", edit(at(1, 6), at(1, 6, 1)), clock), "Invalid recurrence")
# DURATION used to win over a new end, and an emptied location left an error behind.
timed = event(f"DTSTART{IN_CHICAGO}20270106T090000", "DURATION:PT1H30M", "LOCATION:Room\\, 2 <north>", "X-LIC-ERROR;X-LIC-ERRORTYPE=VALUE-PARSE-ERROR:No value")
mod.edit_words(timed, timed, edit(at(1, 6, 9), at(1, 6, 10), "Series", ""))
mod.retime_event(timed, edit(at(1, 6, 9), at(1, 6, 10)), clock)
assert timed.text() == event(f"DTSTART{IN_CHICAGO}20270106T090000", f"DTEND{IN_CHICAGO}20270106T100000").text(), timed.text()
print("ok - single edits write only what changed")

shifts = [("FREQ=WEEKLY;BYDAY=MO,SU", 1, "FREQ=WEEKLY;BYDAY=TU,MO"), ("FREQ=WEEKLY;INTERVAL=2;BYDAY=SU,MO", -1, "FREQ=WEEKLY;INTERVAL=2;BYDAY=SA,SU;WKST=SU"),
          ("FREQ=MONTHLY;BYMONTHDAY=15", -1, "FREQ=MONTHLY;BYMONTHDAY=14"), ("FREQ=MONTHLY;BYMONTHDAY=1", -1, None), ("FREQ=MONTHLY;BYMONTHDAY=28", 1, None),
          ("FREQ=MONTHLY;BYDAY=2TU", 1, None), ("FREQ=MONTHLY;BYDAY=TU;BYSETPOS=-1", 1, None), ("FREQ=DAILY;COUNT=3", 1, "FREQ=DAILY;COUNT=3"),
          ("FREQ=YEARLY", 1, "FREQ=YEARLY"), ("FREQ=MONTHLY;BYDAY=2TU", 0, "FREQ=MONTHLY;BYDAY=2TU")]
for rule, by, wanted in shifts:
    assert mod.shift_rule_days(rule, mod.IcalStamp.parse("20270106T090000"), by) == wanted, rule
assert mod.finish_rrule("FREQ=DAILY;UNTIL=20270108", clock.local, False, clock) == "FREQ=DAILY;UNTIL=20270109T055959Z"
assert mod.finish_rrule("FREQ=DAILY;UNTIL=20270708", clock.local, False, clock) == "FREQ=DAILY;UNTIL=20270709T045959Z"
assert mod.finish_rrule("FREQ=DAILY;UNTIL=20270108", "", True, clock) == "FREQ=DAILY;UNTIL=20270108"
assert mod.extract_rrule(SimpleNamespace(as_ical_string=lambda: "RRULE;X-EVOLUTION-ENDDATE=20270128T003000Z:FREQ=WEEKLY;COUNT=4\r\n")) == "FREQ=WEEKLY;COUNT=4"
print("ok - repeat rules shift only when that is exact, and include their last day")

facts = lambda *lines: mod.event_facts([event(*lines)], False)
assert facts("RRULE:FREQ=WEEKLY;INTERVAL=1;WKST=SU;BYDAY=WE,MO", "DESCRIPTION:a\\, b ") == facts("RRULE;X=1:FREQ=WEEKLY;BYDAY=MO,WE", "DESCRIPTION:a\\, b", "SEQUENCE:0")
assert facts("DESCRIPTION:old") != facts("DESCRIPTION:new")


# An outdated copy must never be saved over a newer one from another device.
class Remote:
    def __init__(self, arrives):
        self.reads, self.arrives, self.refreshed = 0, arrives, 0

    def check_refresh_supported(self):
        return self.arrives is not None

    def refresh_sync(self, _cancel):
        self.refreshed += 1

    def get_objects_for_uid_sync(self, _uid, _cancel):
        self.reads += 1
        item = event("DESCRIPTION:" + ("new" if self.reads > self.arrives else "old"))
        return True, [SimpleNamespace(get_as_string=item.text)]


class Ticks:
    now = 0.0

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds


real_time, mod.time = mod.time, Ticks()
mod.remote_events = lambda *_args: [event("DESCRIPTION:new")]
modules = SimpleNamespace(GLib=SimpleNamespace(Error=RuntimeError))
ready, late, never = Remote(0), Remote(5), Remote(10**9)
mod.settle_remote_event(modules, None, None, ready, "series")
mod.settle_remote_event(modules, None, None, Remote(None), "series")
assert ready.refreshed == 0 and mod.time.now == 0
mod.settle_remote_event(modules, None, None, late, "series")
assert late.refreshed == 1 and mod.time.now < 1
refuses(lambda: mod.settle_remote_event(modules, None, None, never, "series"), "still being fetched")
mod.time = real_time
print("ok - edits wait for the server's version")

# A changed occurrence missing from Evolution's time index is asked for by name,
# and must replace the one its series generates whatever order they arrive in.
queries, order = [], []
client = SimpleNamespace(get_object_list_as_comps_sync=lambda query, _cancel: (queries.append(query), (True, [SimpleNamespace(get_recurid_as_string=lambda: "20270113T183000"), SimpleNamespace(get_recurid_as_string=lambda: None)]))[1])
saved, mod.append_component_events = mod.append_component_events, lambda _client, component, *_args: order.append(component.get_recurid_as_string()) or True
assert mod.eds_pull_calendar_events(client, {}, at(1, 1), at(2, 1), modules, [])
assert "(has-recurrences?)" in queries[0] and order == [None, "20270113T183000"]
mod.append_component_events = saved
cache = {"syncState": {}}
mod.sync_state_map(cache)["cal"] = {"ctag": "1"}
assert cache["syncState"] == {"cal": {"ctag": "1"}}
old = {"range": {"start": "2026-01-01T00:00:00Z", "end": "2028-01-01T00:00:00Z"}, "syncState": {"cal": {"filled": True}}}
assert mod.invalidate_sync_state(old, at(1, 1), at(2, 1)) and old["syncState"]["cal"]["filled"] is False
old = {**old, "eventFormat": mod.EVENT_FORMAT, "syncState": {"cal": {"filled": True}}}
assert not mod.invalidate_sync_state(old, at(1, 1), at(2, 1)) and old["syncState"]["cal"]["filled"] is True
log = Path(scratch.name) / "sync.log"
log.write_text("".join(f'{{"line":{number}}}\n' for number in range(60000)))
mod.sync_log("newest")
assert log.stat().st_size < mod.MAX_SYNC_LOG_BYTES and log.read_text().startswith('{"line":') and log.read_text().splitlines()[-1].endswith('"message":"newest"}')
print("ok - changed occurrences, sync markers, old caches and the log are handled")

try:
    modules = mod.load_eds_modules()
except RuntimeError:
    print("ok - Evolution event parsing skipped")
    sys.exit(0)

assert mod.IcalClock(modules).local == "America/Chicago"
real = mod.IcalClock(modules)
for tzid in ("America/Chicago", "Asia/Tokyo", "UTC", ""):
    for instant in (at(1, 6, 9), at(7, 6, 23, 30), at(3, 14, 1, 59), at(3, 14, 3)):
        assert real.stamp(instant, tzid) == clock.stamp(instant, tzid) and real.instant(real.stamp(instant, tzid)) == instant
built = mod.VEvent(mod.event_component_from_fields(modules, "u", "T", at(3, 1, 9), at(3, 1, 10), False, "", "", "FREQ=WEEKLY", real).as_ical_string())
assert line(built, "DTSTART") == f"{IN_CHICAGO}20270301T090000"

OUTLOOK = """BEGIN:VTIMEZONE
TZID:Eastern Standard Time
BEGIN:STANDARD
DTSTART:16010101T020000
TZOFFSETFROM:-0400
TZOFFSETTO:-0500
RRULE:FREQ=YEARLY;BYDAY=1SU;BYMONTH=11
END:STANDARD
BEGIN:DAYLIGHT
DTSTART:16010101T020000
TZOFFSETFROM:-0500
TZOFFSETTO:-0400
RRULE:FREQ=YEARLY;BYDAY=2SU;BYMONTH=3
END:DAYLIGHT
END:VTIMEZONE
"""


def shown(*lines, zones=""):
    text = "BEGIN:VCALENDAR\nVERSION:2.0\n" + zones + "BEGIN:VEVENT\nUID:u\nSUMMARY:S\n" + "\n".join(lines) + "\nEND:VEVENT\nEND:VCALENDAR\n"
    events, complete = mod.events_from_ics(text.replace("\n", "\r\n"), {"id": "c", "name": "C", "color": "", "provider": "caldav", "source": ""}, None, modules, at(1, 1), at(12, 31))
    assert complete
    return [(item["start"], item["end"], item["status"]) for item in sorted(events, key=lambda item: item["start"])]


assert shown("DTSTART:20270106T090000", "DTEND:20270106T100000") == [("2027-01-06T15:00:00Z", "2027-01-06T16:00:00Z", "confirmed")]
assert [start for start, _end, _status in shown("DTSTART:20270308T090000", "RRULE:FREQ=WEEKLY;COUNT=2")] == ["2027-03-08T15:00:00Z", "2027-03-15T14:00:00Z"]
assert shown("DTSTART;VALUE=DATE:20270106", "STATUS:CANCELLED") == [("2027-01-06", "2027-01-07", "cancelled")]
assert shown("DTSTART;VALUE=DATE:20270106", "RRULE:FREQ=DAILY;COUNT=2", "STATUS:TENTATIVE") == [("2027-01-06", "2027-01-07", "tentative"), ("2027-01-07", "2027-01-08", "tentative")]
assert shown("DTSTART;TZID=Eastern Standard Time:20270106T090000", "DURATION:PT1H", zones=OUTLOOK) == [("2027-01-06T14:00:00Z", "2027-01-06T15:00:00Z", "confirmed")]
print("ok - floating, all-day, cancelled and Outlook events are read correctly")
