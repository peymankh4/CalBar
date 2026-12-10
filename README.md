# CalBar

A native macOS menu bar calendar app inspired by Notion Calendar, powered directly by **Apple Calendar** (`EventKit`) and macOS notifications.

## Features

- **Notion Calendar-style menu bar status**: Displays your current or next upcoming event right in the menu bar (`Event Title · in 8m` or `Event Title · 14m left`) with a color dot matching its Apple Calendar color. Automatically prioritizes an imminent meeting starting within 5 minutes.
- **3-Day Agenda Popover**: Clean, dark- and light-mode adaptive dropdown showing Today, Tomorrow, and the day after, complete with all-day event chips, vertical calendar color bars, a live red "now" indicator, and expandable event details (attendees, RSVP status, location, notes, and configured alerts).
- **One-Click Meeting Join**: Automatically detects **Google Meet**, **Zoom**, **Microsoft Teams**, **Webex**, and **FaceTime** links from event URLs, locations, and notes, surfacing inline `Meet` / `Zoom` buttons and a prominent top spotlight button.
- **Apple Calendar Alert System**: Reads each event's configured `EKAlarm` alerts from Apple Calendar and schedules native macOS notifications with **Join Meeting** and **Snooze 5 min** actions.
- **Calendar Filtering & Customization**: Toggle individual Apple Calendars (grouped by iCloud, Google, Exchange, etc.), customize the menu bar format, hide/show past or declined events, and optionally launch at login.

## Requirements

- macOS 14.0 (Sonoma) or later
- Swift 6 / Xcode toolchain (to build from source)

## Download

Download the latest `CalBar-*.dmg` from [GitHub Releases](https://github.com/peymankh4/CalBar/releases), open it, and drag **CalBar** into **Applications**.

> Release builds are signed with Hardened Runtime enabled. To publish Gatekeeper-notarized releases from CI, configure `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `DEVELOPER_ID_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`, and `APPLE_APP_PASSWORD` in repository secrets.

## Build & Install from Source

```bash
# Run unit tests
swift test

# Build CalBar.app and install to ~/Applications/CalBar.app
./Scripts/build_app.sh --install

# Or package a distributable DMG (dist/CalBar-1.0.0.dmg)
./Scripts/build_dmg.sh --version 1.0.0

# Launch
open ~/Applications/CalBar.app
```

On first launch, macOS will ask for permission to read your Apple Calendar events and send notifications.
