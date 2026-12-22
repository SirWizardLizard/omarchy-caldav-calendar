#!/usr/bin/env python3
"""Edit and move real events in Evolution, in calendars made for this test."""

from __future__ import annotations

import json
import os
import subprocess
import tempfile
import time
from datetime import UTC, datetime
from importlib.machinery import SourceFileLoader
from pathlib import Path
from zoneinfo import ZoneInfo

os.environ["TZ"] = "America/Chicago"
time.tzset()
scratch = tempfile.TemporaryDirectory()
os.environ["OMARCHY_CALENDAR_CACHE"] = scratch.name

HELPER = Path(__file__).resolve().parents[1] / "helper" / "omarchy-calendar-helper"
CHICAGO = ZoneInfo("America/Chicago")
mod = SourceFileLoader("omarchy_calendar_helper", str(HELPER)).load_module()
modules = mod.load_eds_modules()
flags = modules.ECal.OperationFlags.DISABLE_ITIP_MESSAGE


def helper(operation, *args):
    result = subprocess.run([HELPER, operation, "--provider", "evolution-data-server", *args], capture_output=True, text=True)
    payload = json.loads(result.stdout)
    assert payload["ok"], payload
    return payload


def at(month, day, hour, minute=0):
    return datetime(2027, month, day, hour, minute, tzinfo=CHICAGO).astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def shown(calendar, uid):
    events = helper("snapshot", "--from", "2027-01-01T00:00:00Z", "--to", "2027-12-31T00:00:00Z")["events"]
    found = sorted((item["start"], item["title"], item["rid"]) for item in events if item["uid"] == uid and item["calendarId"] == calendar)
    return [(datetime.fromisoformat(start.replace("Z", "+00:00")).astimezone(CHICAGO).strftime("%a %m-%d %H:%M"), title, rid) for start, title, rid in found]


def update(calendar, uid, rid, scope, title, start, end, *args):
    return helper("update-event", "--calendar-id", calendar, "--uid", uid, "--rid", rid, "--scope", scope, "--title", title, "--from", start, "--to", end, *args)


calendars = [helper("create-local-calendar", "--title", f"Omarchy Calendar Temporary Test {name}")["calendar"]["id"] for name in "AB"]
try:
    first, second = calendars
    # Evenings and clock changes used to drift, because series were stored in UTC.
    walk = helper("create-event", "--calendar-id", first, "--title", "Walk", "--from", at(3, 5, 20), "--to", at(3, 5, 21), "--rrule", "FREQ=WEEKLY;BYDAY=FR;UNTIL=20270326")["uid"]
    assert [when for when, _title, _rid in shown(first, walk)] == ["Fri 03-05 20:00", "Fri 03-12 20:00", "Fri 03-19 20:00", "Fri 03-26 20:00"]
    print("ok - EDS series keeps its days and hour across a clock change")

    helper("delete-event", "--calendar-id", first, "--uid", walk, "--rid", "20270312T200000", "--scope", "this")
    update(first, walk, "20270319T200000", "this", "Moved once", at(3, 20, 12), at(3, 20, 13))
    expected = [("Fri 03-05 20:00", "Walk"), ("Sat 03-20 12:00", "Moved once"), ("Fri 03-26 20:00", "Walk")]
    assert [item[:2] for item in shown(first, walk)] == expected, shown(first, walk)
    assert [item[:2] for item in shown(first, walk)] == expected, "the next sync reverted the change"
    update(first, walk, "20270326T200000", "all", "Walk", at(3, 26, 17), at(3, 26, 18))
    expected = [("Fri 03-05 17:00", "Walk"), ("Sat 03-20 12:00", "Moved once"), ("Fri 03-26 17:00", "Walk")]
    assert [item[:2] for item in shown(first, walk)] == expected, shown(first, walk)
    print("ok - EDS series retime keeps deleted and moved dates")

    _modules, _registry, _source, client = mod.eds_client_for_calendar(first)
    client.create_object_sync(modules.ICalGLib.Component.new_from_string("\r\n".join([
        "BEGIN:VEVENT", "UID:omarchy-test-dentist", "SUMMARY:Dentist", "DESCRIPTION:Bring <forms>", "DTSTART:20270106T150000Z", "DURATION:PT1H", "TRANSP:TRANSPARENT",
        "URL:https://example.com/x", "BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:x", "TRIGGER:-PT1H", "END:VALARM", "END:VEVENT", ""])), flags, None)
    moved = update(first, walk, "20270305T170000", "all", "Walk", at(3, 5, 17), at(3, 5, 18), "--to-calendar-id", second, "--request-id", "eds-series-1")["uid"]
    assert [item[:2] for item in shown(second, moved)] == expected and not shown(first, walk)
    single = update(first, "omarchy-test-dentist", "", "single", "Dentist", at(1, 6, 9), at(1, 6, 10), "--to-calendar-id", second, "--request-id", "eds-series-2")["uid"]
    _modules, _registry, _source, client = mod.eds_client_for_calendar(second)
    text = client.get_object_sync(single, None, None)[1].as_ical_string()
    for kept in ("DESCRIPTION:Bring <forms>", "TRANSP:TRANSPARENT", "URL:https://example.com/x", "TRIGGER:-PT1H", "DURATION:PT1H"):
        assert kept in text, text
    assert not shown(first, "omarchy-test-dentist")
    print("ok - EDS moves keep repeats, changed dates, alarms and notes")
finally:
    for calendar in calendars:
        helper("remove-calendar", "--calendar-id", calendar)
