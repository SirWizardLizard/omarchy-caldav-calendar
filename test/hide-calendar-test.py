#!/usr/bin/env python3
"""Calendars the plugin did not create are hidden (disabled), never deleted."""

import json
import os
import tempfile
from importlib.machinery import SourceFileLoader
from pathlib import Path
from types import SimpleNamespace


ROOT = Path(__file__).resolve().parent.parent
helper = SourceFileLoader("omarchy_calendar_hide_test", str(ROOT / "helper/omarchy-calendar-helper")).load_module()

CALENDAR = "Calendar"


class FakeSource:
    def __init__(self, uid):
        self.uid = uid
        self.enabled = True
        self.removed = False

    def get_uid(self):
        return self.uid

    def has_extension(self, name):
        return name == CALENDAR

    def set_enabled(self, value):
        self.enabled = value

    def remove_sync(self, _cancellable):
        if not self.uid.startswith("omarchy-calendar-"):
            raise AssertionError("must never delete a source the plugin did not create")
        self.removed = True


class FakeRegistry:
    def __init__(self, sources):
        self.sources = {source.uid: source for source in sources}
        self.commits = []

    def ref_source(self, uid):
        return self.sources.get(uid)

    def commit_source_sync(self, source, _cancellable):
        self.commits.append((source.uid, source.enabled))
        return True


builtin = FakeSource("system-calendar")
birthdays = FakeSource("birthdays")
mine = FakeSource("omarchy-calendar-caldav-1")
registry = FakeRegistry([builtin, birthdays, mine])
modules = SimpleNamespace(EDataServer=SimpleNamespace(
    SOURCE_EXTENSION_CALENDAR=CALENDAR,
    SourceRegistry=SimpleNamespace(new_sync=lambda _cancellable: registry),
))
helper.load_eds_modules = lambda: modules

old_override = os.environ.get("OMARCHY_CALENDAR_CACHE")
try:
    with tempfile.TemporaryDirectory() as temporary_root:
        cache = Path(temporary_root)
        os.environ["OMARCHY_CALENDAR_CACHE"] = str(cache)
        (cache / "cache.json").write_text(json.dumps({
            "ok": True,
            "calendars": [{"id": "system-calendar"}, {"id": "birthdays"}, {"id": "omarchy-calendar-caldav-1"}],
            "events": [{"id": "e1", "calendarId": "system-calendar"}, {"id": "e2", "calendarId": "omarchy-calendar-caldav-1"}],
        }))

        result = helper.eds_remove_calendar("system-calendar")
        assert result["hidden"] is True, result
        assert builtin.enabled is False and builtin.removed is False
        helper.eds_remove_calendar("birthdays")
        assert helper.read_hidden_calendar_ids() == ["birthdays", "system-calendar"]
        cached = json.loads((cache / "cache.json").read_text())
        assert [c["id"] for c in cached["calendars"]] == ["omarchy-calendar-caldav-1"], cached
        assert [e["id"] for e in cached["events"]] == ["e2"], cached
        assert helper.cached_snapshot(helper.datetime.now(helper.UTC), helper.datetime.now(helper.UTC), "evolution-data-server")["hiddenCalendarCount"] == 2
        print("ok - built-in calendars are hidden, not deleted")

        helper.eds_remove_calendar("omarchy-calendar-caldav-1")
        assert mine.removed is True
        assert helper.read_hidden_calendar_ids() == ["birthdays", "system-calendar"]
        print("ok - plugin-created calendars are still removed")

        # Something the user disabled elsewhere is not in hidden.json and stays off.
        other = FakeSource("gnome-online-calendar")
        other.enabled = False
        registry.sources[other.uid] = other
        restored = helper.eds_restore_hidden_calendars()
        assert sorted(restored["restored"]) == ["birthdays", "system-calendar"], restored
        assert builtin.enabled and birthdays.enabled and not other.enabled
        assert helper.read_hidden_calendar_ids() == []
        print("ok - restore re-enables only calendars the plugin hid")

        try:
            helper.eds_remove_calendar("missing")
        except ValueError as error:
            assert "not found" in str(error)
        else:
            raise AssertionError("unknown calendar should fail")
        print("ok - unknown calendar is rejected")
finally:
    if old_override is None:
        os.environ.pop("OMARCHY_CALENDAR_CACHE", None)
    else:
        os.environ["OMARCHY_CALENDAR_CACHE"] = old_override
