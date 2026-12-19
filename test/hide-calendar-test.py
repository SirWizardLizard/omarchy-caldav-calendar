#!/usr/bin/env python3
"""Hiding a calendar is plugin-local: it never changes Evolution's shared state."""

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
    def __init__(self, uid, enabled=True):
        self.uid = uid
        self.enabled = enabled
        self.removed = False

    def get_uid(self):
        return self.uid

    def get_enabled(self):
        return self.enabled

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
        self.fail_commits = False

    def ref_source(self, uid):
        return self.sources.get(uid)

    def commit_source_sync(self, source, _cancellable):
        if self.fail_commits:
            return False
        self.commits.append((source.uid, source.enabled))
        return True


def use(registry):
    helper.load_eds_modules = lambda: SimpleNamespace(EDataServer=SimpleNamespace(
        SOURCE_EXTENSION_CALENDAR=CALENDAR,
        SourceRegistry=SimpleNamespace(new_sync=lambda _cancellable: registry),
    ))


old_override = os.environ.get("OMARCHY_CALENDAR_CACHE")
try:
    with tempfile.TemporaryDirectory() as temporary_root:
        cache = Path(temporary_root)
        os.environ["OMARCHY_CALENDAR_CACHE"] = str(cache)
        hidden_file = cache / "hidden.json"
        (cache / "cache.json").write_text(json.dumps({
            "ok": True,
            "calendars": [{"id": "system-calendar"}, {"id": "birthdays"}, {"id": "omarchy-calendar-caldav-1"}],
            "events": [{"id": "e1", "calendarId": "system-calendar"}, {"id": "e2", "calendarId": "omarchy-calendar-caldav-1"}],
        }))

        builtin = FakeSource("system-calendar")
        birthdays = FakeSource("birthdays")
        mine = FakeSource("omarchy-calendar-caldav-1")
        registry = FakeRegistry([builtin, birthdays, mine])
        use(registry)

        result = helper.eds_remove_calendar("system-calendar")
        assert result["hidden"] is True, result
        helper.eds_remove_calendar("birthdays")
        assert builtin.enabled and birthdays.enabled and not builtin.removed
        assert registry.commits == [], registry.commits
        assert json.loads(hidden_file.read_text()) == {"version": 2, "ids": ["birthdays", "system-calendar"]}
        cached = json.loads((cache / "cache.json").read_text())
        assert [c["id"] for c in cached["calendars"]] == ["omarchy-calendar-caldav-1"], cached
        assert [e["id"] for e in cached["events"]] == ["e2"], cached
        now = helper.datetime.now(helper.UTC)
        assert helper.cached_snapshot(now, now, "evolution-data-server")["hiddenCalendarCount"] == 2
        print("ok - hide is plugin-local and leaves Evolution untouched")

        helper.eds_remove_calendar("omarchy-calendar-caldav-1")
        assert mine.removed is True
        print("ok - plugin-created calendars are still removed")

        restored = helper.restore_hidden_calendars()
        assert sorted(restored["restored"]) == ["birthdays", "system-calendar"], restored
        assert helper.read_hidden_calendar_ids() == [] and registry.commits == []
        print("ok - restore clears the hidden list without touching Evolution")

        try:
            helper.eds_remove_calendar("missing")
        except ValueError as error:
            assert "not found" in str(error)
        else:
            raise AssertionError("unknown calendar should fail")
        print("ok - unknown calendar is rejected")

        # Plugin 1.1.2 wrote {"ids": [...]} and disabled those sources in EDS.
        legacy_builtin = FakeSource("system-calendar", enabled=False)
        legacy_birthdays = FakeSource("birthdays", enabled=False)
        disabled_elsewhere = FakeSource("gnome-online-calendar", enabled=False)
        legacy = FakeRegistry([legacy_builtin, legacy_birthdays, disabled_elsewhere])
        hidden_file.write_text(json.dumps({"ids": ["birthdays", "system-calendar"]}))

        legacy.fail_commits = True
        helper.migrate_legacy_hidden_calendars(legacy)
        assert json.loads(hidden_file.read_text()) == {"ids": ["birthdays", "system-calendar"]}
        print("ok - an interrupted migration keeps the legacy record to retry")

        legacy.fail_commits = False
        helper.migrate_legacy_hidden_calendars(legacy)
        assert legacy_builtin.enabled and legacy_birthdays.enabled and not disabled_elsewhere.enabled
        assert json.loads(hidden_file.read_text()) == {"version": 2, "ids": ["birthdays", "system-calendar"]}
        commits = len(legacy.commits)
        helper.migrate_legacy_hidden_calendars(legacy)
        assert len(legacy.commits) == commits
        print("ok - 1.1.2 hidden calendars are re-enabled once and stay hidden in the plugin")
finally:
    if old_override is None:
        os.environ.pop("OMARCHY_CALENDAR_CACHE", None)
    else:
        os.environ["OMARCHY_CALENDAR_CACHE"] = old_override
