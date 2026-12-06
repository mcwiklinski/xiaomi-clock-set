<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="App icon: a white clock with a refresh arrow on an orange background">
</p>

<h1 align="center">Xiaomi Clock Set</h1>

An iPhone app that sets the time on Xiaomi **LYWSD02MMC** Bluetooth clocks (the e-ink
"Temperature and Humidity Monitor Clock"), without the Mi Home app or a Xiaomi account.

It started as a replacement for the Web Bluetooth page at
https://saso5.github.io/LYWSD02-clock-sync/, which doesn't work on the iPhone (Safari has no
Web Bluetooth).

> **Not affiliated with Xiaomi.** "Xiaomi" and "LYWSD02MMC" are used only to say which device this
> works with. This is a personal project shared as-is: it has been tested on two clocks only (see
> [Tested hardware](#tested-hardware)), and it uses Bluetooth details found by the community, not
> an official API.

<p align="center">
  <img src="docs/images/1-clocks.png" width="250" alt="Clock list with two saved clocks and the Sync all button">
  &nbsp;
  <img src="docs/images/2-add-clock.png" width="250" alt="Add clock: nearby clocks sorted by signal strength">
  &nbsp;
  <img src="docs/images/3-history.png" width="250" alt="History: a week of hourly temperature as a chart">
</p>
<p align="center"><sub>Screenshots from the simulator with sample data.</sub></p>

## What it does

- **Sync all**: sets every saved clock to the iPhone's time, one after another, and shows how far
  off each one was. Also available as **"Sync clocks"** in Shortcuts and Siri.
- **Clock screen**: what the clock showed, the difference, battery, room temperature and humidity,
  model and firmware, **Set time**.
- **Advanced settings**: °C/°F, 12/24-hour time, and the comfort range (read only).
- **History**: downloads the hourly temperature and humidity the clock has stored (several months),
  with charts, a list and a CSV export.

The clocks don't know about daylight saving: sync after every clock change.

**Privacy:** the app has no network access at all. It talks only to the clocks over Bluetooth, and
your saved clocks are stored on the phone. No account, no analytics.

## Requirements

- An iPhone on **iOS 27** or later.
- A Mac with **Xcode 27.2** or later.
- An Apple ID. A free one works (with the 7-day limit below); a paid developer account doesn't
  have that limit.
- One or more **LYWSD02MMC** clocks. Other models and firmware versions may behave differently.

## Tested hardware

Two LYWSD02MMC clocks: firmware `2.0.1_0021`, hardware revision `F4_A1`, Xiaomi product ID
`0x2542`. Everything in [the protocol section](#the-clocks-bluetooth-protocol) was checked on
these. The older LYWSD02 (product ID `0x045B`) is recognised when scanning but has never been
tried.

## Building it yourself

1. Clone the repository and open `ClockSetter.xcodeproj` in Xcode. (The project and target are
   still called ClockSetter; the app's name on the phone is Xiaomi Clock Set.)
2. Set up signing: copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (git-ignored)
   and fill in:
   - `DEVELOPMENT_TEAM`: your team ID. In Xcode → Settings → Accounts, add your Apple ID; a free
     "Personal Team" is fine.
   - `APP_BUNDLE_ID`: a bundle ID of your own, e.g. `com.yourname.xiaomiclockset`.

   Without this file the project still builds and tests in the simulator, but can't be signed
   for a phone.
3. Prepare the iPhone, once: connect it to the Mac and tap Trust, then turn on **Developer Mode**
   (Settings → Privacy & Security; the phone restarts).
4. Choose your iPhone in Xcode's toolbar and press **Run**. The first time, iOS blocks the app until
   you trust your developer certificate in Settings → General → VPN & Device Management.
5. Optional: in Xcode's Devices window, turn on **Connect via network**, so later installs work over
   Wi-Fi.

**Free Apple ID: the app stops opening after 7 days.** Reinstall it to renew; its data (saved
clocks, names, last sync) is kept as long as the bundle ID stays the same. After the first install,
this builds the release version and reinstalls it in one step:

```bash
scripts/install.sh
```

Running from Xcode gives the debug version instead, which adds a **Set to 12:34 (test)** button
(see [Development](#development)).

## Using it

- Tap **+** and hold the phone next to a clock: the nearest one is at the top. Name it and repeat
  for the others. Then **Sync all** does them all.
- A clock talks to one device at a time. If something else is connected to it (for example the web
  tool in a Chrome tab, or a Home Assistant proxy), the iPhone can't see it until that lets go.

## Known limits

- The **comfort range** can only be read: these clocks accept a write but keep their old values.
- **No background syncing**: the Shortcuts action opens the app to sync. (Background syncing is
  possible with CoreBluetooth's background mode, but wasn't built.)
- **Only tested** on the hardware above. Different firmware may need changes; the protocol notes
  below say what to look at.

---

## Project layout

```
ClockSetter/
├── App/            ClockSetterApp, AppServices (one shared Bluetooth service, clock list, syncer),
│                   DebugOptions (simulator-only demo data, see below)
├── Protocol/       LYWSD02*.swift: the clock's bytes. Pure encode/decode, no CoreBluetooth,
│                   fully unit-tested: time, units, battery, sensor, advertisement, history, comfort
├── Bluetooth/      BluetoothService (state, scanning, connecting), ClockConnection (one connected
│                   clock: reads, writes, sync, history download), PendingOperations (turns
│                   CoreBluetooth callbacks into async calls with timeouts), ClockError
├── Model/          SavedClock, ClockStore (saved clocks as JSON in UserDefaults), ClockSyncer (Sync all)
├── Features/       Screens: clock list, add clock, clock detail, advanced settings, history;
│                   ClockFormatting (texts and dates, built by hand: see below)
├── Intents/        SyncClocksIntent + App Shortcut for Shortcuts and Siri
└── AppIcon.icon    Icon Composer icon (Liquid Glass layers)
ClockSetterTests/   67 unit tests (Swift Testing), with bytes read from real clocks
Config/             Signing.xcconfig (shared defaults) + your git-ignored Local.xcconfig
docs/images/        README icon and screenshots
scripts/            install.sh, make-icon-layers.py
```

Design notes:

- Everything Bluetooth runs on the main actor: the central manager uses the main queue.
- **The clock is only changed through `ClockConnection.setTime` and `setTimeFormat`**; the raw time
  write is private, because a 7-byte write silently ignores the time (see the protocol notes).
- Every write is read back. Set time and Sync all (within 2 s), the 12/24-hour switch and the
  12:34 debug test report an error if the clock didn't take it; the °C/°F switch shows what the
  clock reports.
- Sync all retries a clock once if the connection broke off mid-way, not if it never answered.
- Texts and dates are built by hand (`ClockFormatting`): with English as the language and another
  country as the region, the system date formatters came out blank in the simulator.

## Development

Run the tests (in Xcode: ⌘U):

```bash
xcodebuild test -project ClockSetter.xcodeproj -scheme ClockSetter -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
```

Bluetooth doesn't work in the simulator. To check screens there, debug builds accept launch
arguments (see `App/DebugOptions.swift`). Use your `APP_BUNDLE_ID` (or the default
`com.example.xiaomiclockset`):

```bash
xcrun simctl launch booted com.example.xiaomiclockset -demoClocks -openAddClock   # sample clocks in Add clock
xcrun simctl launch booted com.example.xiaomiclockset -demoClocks -openHistory    # made-up history week
```

Debug builds also have a **Set to 12:34 (test)** button on the clock screen, to see a sync change
the clock when it's already right.

The icon: `scripts/make-icon-layers.py ClockSetter/AppIcon.icon` redraws the two SVG layers;
`AppIcon.icon/icon.json` holds the gradient and glass settings and opens in Icon Composer
(Xcode → Open Developer Tool). Preview: see the comment at the top of the script.

---

## The clock's Bluetooth protocol

Sources: the web tool, [h4/lywsd02](https://github.com/h4/lywsd02),
[headdirt/lywsd](https://github.com/headdirt/lywsd) and
[drslid/LYWSD02_BLE_Dashboard](https://github.com/drslid/LYWSD02_BLE_Dashboard), checked on the
[tested hardware](#tested-hardware) in December 2026. No pairing and no encryption key are needed.
All values are little-endian.

### Finding the clocks

They advertise **no name** (nRF Connect shows "N/A"; Chrome on a Mac shows `LYWSD02…` only after it
has connected once). They do broadcast two Xiaomi frames:

| Field | Example | Meaning |
|---|---|---|
| Service data `FE95` (MiBeacon) | `4858 4225 D9 B05176…` | frame control `0x5848` (v5, sensor data encrypted); **product ID `0x2542` = LYWSD02MMC**; counter; encrypted rest |
| Manufacturer data, Xiaomi `0x038F` | `1058 4225 D7 33221138C1A4` | same product ID, counter, then **the MAC, byte-reversed**: `A4:C1:38:11:22:33` |

(MAC addresses in this README and the tests are made up.)

The app lists devices with product ID `0x2542` (or `0x045B`, the original LYWSD02, unverified),
strongest signal first, named by the end of the MAC ("Clock …22:33"). The MAC is the only value
that differs between clocks: the serial number (`2A25`) is the same placeholder on both tested
clocks. iOS never exposes the MAC itself, so saved clocks are keyed by `CBPeripheral.identifier`.

### Characteristics (service `EBE0CCB0-7A0A-4B0C-8A1A-6FF2997DA3A6`)

All in the `EBE0CCxx-7A0A-4B0C-8A1A-6FF2997DA3A6` family.

| UUID | What | Format |
|---|---|---|
| `…CCB7` | Time | Read: 7 bytes = `UInt32` Unix time, `Int8` UTC offset in hours, unknown byte (`00`), **format `00` = 24-hour, `AA` = 12-hour**. Write the time as **5 bytes** (see below). |
| `…CCBE` | Units | 1 byte: `01` = °F; `FF` = °C (what the clock reports; the web tool writes `00`). |
| `…CCC4` | Battery | 1 byte, percent. |
| `…CCC1` | Live sensor | Notify: `Int16` temperature **×100**, `UInt8` humidity %. |
| `…CCB9` | History counts | `UInt32` newest record index, `UInt32` records kept. Oldest = newest − kept + 1. |
| `…CCBA` | History start | Write `UInt32`: first record to send. |
| `…CCBC` | History records | Notify, 14 bytes per hour: `UInt32` index, `UInt32` Unix time, `Int16` max temperature **×10**, `UInt8` max RH, `Int16` min temperature ×10, `UInt8` min RH. |
| `…CCD7` | Comfort range | 6 bytes: `Int16` high temperature ×100, `Int16` low ×100, `UInt8` high RH, `UInt8` low RH. **Read only in practice** (below). |

Device Information (`180A`): model `LYWSD02MMC`, firmware `2.0.1_0021`, manufacturer `miaomiaoce.com`,
System ID = the MAC reversed. Deliberately unused: `…CCD4` (erases the clock's data) and the other
test/debug characteristics headdirt lists.

### What was found on the real clocks

- **Showing local time.** The display shows `timestamp + offset × 3600`. The offset only holds
  whole hours, so for zones like UTC+5:30 the app adds the remaining minutes to the timestamp
  (as the web tool does). Example read: `7D67146B 01 0000` = 19:35:25 UTC, +1 h → shows 20:35:25.
- **A 7-byte time write changes the 12/24-hour format but the clock ignores its time.** Only the
  5-byte write sets the time (drslid's dashboard even sends timestamp 0 in its format write). So
  `setTime` writes 5 bytes, reads back, and writes the format again if it changed. Whether a 5-byte
  write ever resets the format is unknown; the app handles both.
- **History temperatures are tenths of a degree**, unlike the live reading (hundredths). Highest
  value first. Example: `567D0000 406D146B F200 27 ED00 24` = #32086, 24.2 °C / 39 %, 23.7 °C / 36 %.
  The clocks keep every hour since the batteries went in (about five months on the tested clocks).
- **The comfort range can't be changed.** Reading works (`8C0A6C075514` = 19–27 °C, 20–85 %);
  a write is confirmed by the clock but the old values stay. The app only shows it.

### Open questions

- Whether a history record's time marks the start of its hour (the newest one still filling) or
  the end. Downloading twice within an hour and comparing the newest row would tell.
- Whether a 5-byte time write resets the 12-hour format (the app restores it either way).

## License

[MIT](LICENSE).
