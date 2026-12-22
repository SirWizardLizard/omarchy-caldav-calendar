# CalDav Calendar

Add an event from the Omarchy clock. It shows up on your iPhone, Mac, and everywhere else your CalDAV calendar lives.

iCloud, Nextcloud, Fastmail — same two-way sync. Month, week, and day views, meeting links, and reminders, without moving the clock.

<p align="center">
  <img src="screenshots/month.png" alt="Month view" width="800">
</p>

## Install

```bash
omarchy plugin add https://github.com/SirWizardLizard/omarchy-caldav-calendar --enable
```

This replaces the built-in clock. Shortcuts stay put. On Omarchy before 4.6, if the center pin (`bar.centerAnchor`) is still `omarchy.clock`, the plugin retargets it to itself on first run. It does not change a custom or empty pin. Omarchy 4.6 has no center pin, so there is nothing to change.

The plugin needs Evolution Data Server. If it is not installed, the clock opens a prompt with **Click to install** (opens a terminal for `omarchy pkg add evolution-data-server`) and **SOURCE** (the Arch package page). You do not have to run that command yourself.

## What it does

- Month, week, work week, and day views
- Create, edit, and delete events (including overnight and recurring) — they sync to your phone and other devices
- iCloud, Nextcloud, Fastmail, and other CalDAV servers
- Calendars that live only on this computer
- Join Zoom, Google Meet, or Teams from a link on the event
- Optional desktop reminder 5–30 minutes before timed events, including ones added on your phone while the panel is closed

Month view shows up to four events per day. Long titles can use a second line when there's room. Hover over **+N** for the next five events, or click it to browse the whole day's agenda starting at the first hidden event. Choose **Open day** or double-click a date for Day view.

Use **Shift + Arrow** in Month view to select a date. Press **A** for its agenda, **↑** or **↓** to browse, **Enter** for details, and **Esc** to go back. **T** returns to today. Narrow windows temporarily hide the day panel and move the date below the controls.

In Week and Day views, click a group of short meetings to see their individual times and titles. Simultaneous meetings appear side by side. Right-click an event or click a read-only event to see its details, copy them, or join a supported meeting.

Press **N** or choose **Add event**. Check the calendar beside the heading, type a title and press **Enter** to save. From other fields, use **Ctrl + Enter**. **Esc** closes a picker first, then hides an unfinished draft. Choose **Draft** to resume. The form opens over the calendar, so the dates behind it stay put. If you only have read-only calendars, the clock offers to add a writable calendar.

Type a time such as **2:15 PM** or **14:15**. The up and down arrows adjust it by 15 minutes, or by one minute with **Shift**. **Alt + Down** opens the picker. Changing Start keeps the duration until you adjust End. An earlier end time means the next day. Choose **End date** for longer events. For an all-day event, **Through** is the last day included.

Open **Location**, **Meeting link** or **Repeat** as needed. Closing a section keeps its values. **Repeat → Custom** lets you choose an interval and an ending. Check the first few dates before saving.

For recurring events, choose **Edit** and then **This occurrence** or **Entire series**. If the calendar cannot identify the occurrence, sync before trying to change it individually. Changing the time of an entire series keeps deleted dates deleted and leaves dates you moved where they are. **More** holds the delete actions. Each asks for confirmation.

<p align="center">
  <img src="screenshots/week.png" alt="Week view" width="480">
</p>

## Add iCloud

Do not use your Apple ID password. Apple requires an app-specific password.

1. Open [account.apple.com](https://account.apple.com) → **Sign-In and Security → App-Specific Passwords**
2. Generate a password (2FA must be on)
3. Click the clock → **Add calendar**
4. Enter:

   | Field | Value |
   | --- | --- |
   | Display name | `iCloud` |
   | CalDAV URL | `https://caldav.icloud.com/` |
   | Username | your Apple ID email |
   | Password | the app-specific password |

5. **Add CalDAV source**, then **Sync** if events are not there yet

In settings, **Disconnect** removes a CalDAV connection from this computer and **Unsubscribe** removes a feed. The server keeps the original events. **Remove local calendar** can permanently delete events stored only on this computer. Each action asks for confirmation.

For calendars added by other apps, **Hide** only changes what this plugin shows. Evolution and other apps still see the calendar. **Show hidden calendars** brings them back.

## Other CalDAV

Same form. Use the provider’s CalDAV URL and an app password when they require one.

- Nextcloud: `https://your-server/remote.php/dav/`
- Fastmail: `https://caldav.fastmail.com/`

## Subscribe to an iCalendar feed

For a read-only `.ics` or iCalendar subscription URL:

1. Click the clock → **Add calendar** → **iCalendar**
2. Enter a display name and the subscription URL
3. Click **Add subscription**

No username or password is needed when access is provided by a token in the URL. Subscription events refresh automatically and cannot be created, edited, or deleted from this plugin.

## Meetings

Paste a Zoom, Meet, or Teams URL on the event (`meet.google.com/…` is fine). **Join** opens it. The plugin does not sign in to Google, Zoom, or Outlook.

## Reminders

In **Settings**, choose **Remind me** to turn reminders off or set them for 5, 10, 15 or 30 minutes before timed events. Click a meeting notification to join. Cancelled events are crossed out and never remind you. Expand **Visible hours** to set separate week and day ranges. Events outside them appear as **earlier** and **later** counts; choose one to list them. Choose **Save changes** to apply your preferences.

<p align="center">
  <img src="screenshots/settings.png" alt="Settings" width="800">
</p>

## Not included

Google Calendar and Outlook need OAuth app review. They are not in this plugin. CalDAV servers and local calendars are.

## Uninstall

```bash
omarchy plugin disable sirwizardlizard.calendar
omarchy plugin remove sirwizardlizard.calendar
```

## Requirements

Omarchy 4, Python 3, and Evolution Data Server. If EDS is missing, the plugin offers to install it. License: MIT.

Credentials stay in the system keyring. They are never written to `shell.json` or this repo.

## Development

```bash
./test/all
omarchy plugin validate .
```
