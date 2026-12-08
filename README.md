# Waktu Solat for Omarchy

A bar widget for [Omarchy](https://omarchy.org) that shows Malaysian prayer
times from JAKIM e-Solat and plays the azan at each prayer.

The bar shows the next prayer and its time, for example **Asar 16:30**. At
Subuh, Zohor, Asar, Maghrib and Isyak you get a desktop notification and the
azan plays. If Radio Malaysia, a browser video or Spotify is playing, it is
paused for the azan and resumed afterwards.

![Waktu Solat panel: the next prayer in the bar, and today's times](docs/screenshot.png)

## Features

- **Official JAKIM times** for any e-Solat zone, fetched once a month and
  cached, so the widget works offline for the rest of the month.
- **Next prayer in the bar**, with a mosque icon. On a vertical bar only the
  icon is shown.
- **Day panel** (left-click): all six times for today (Subuh, Syuruk, Zohor,
  Asar, Maghrib, Isyak), the time left until the next prayer, and the Hijri
  date. Past prayers are dimmed and the next one is bold.
- **Azan at each prayer** (not at Syuruk), with a notification such as
  *Waktu Asar · 16:30 · zone WLY01*.
- **Stop the azan** with a right-click on the bar icon, or with the
  **Stop azan** button in the panel. **Test azan** plays it on demand.
- **Quiet for the azan:** pauses [Radio Malaysia](https://github.com/pdoc81/omarchy-radio-malaysia)
  and any other media player that is playing (Chromium, Firefox, Spotify and
  so on), then resumes them one minute after the azan ends.
- **Your own azan:** drop any audio file in place of the default recording.
- English and Bahasa Melayu text, following Omarchy's language setting.

## Install

```bash
omarchy plugin add https://github.com/pdoc81/prayer-time --enable
```

The widget is added to the centre of the bar (`centerEnd`). You can move it in
Omarchy's bar settings.

It needs bash, curl, jq, mpv, `notify-send` and `busctl`, which all ship with
Omarchy. It needs internet once a month for the times, and once on first use
for the azan recording.

Update with `omarchy plugin update pdoc81.waktu-solat`. If the bar doesn't pick
up an update, run `omarchy restart shell`.

## Settings

Two widget settings in Omarchy's bar settings:

| Setting | Default | What it does |
| --- | --- | --- |
| **JAKIM zone code** | `WLY01` | The e-Solat zone whose times are shown. |
| **Play the azan at each prayer time** | on | Play the azan and notify at each prayer. |

When the azan setting is off, the bar and panel still show the times, but
nothing fires at prayer time: no notification and no azan.

### Choosing your zone

JAKIM splits Malaysia into zones. Each zone code is three letters for the state
and two digits, such as `WLY01` (Kuala Lumpur and Putrajaya), `WLY02` (Labuan)
or `SGR01` (most of Selangor). Find yours on
[e-solat.gov.my](https://www.e-solat.gov.my): pick your state and area, and the
zone code is shown next to the area name. Lower case is fine; the widget
upper-cases it. A code that isn't three letters and two digits falls back to
`WLY01`.

## Using it

| Action | Result |
| --- | --- |
| Left-click the bar icon | Open or close the day panel |
| Right-click the bar icon | Stop the azan |
| **Test azan** in the panel | Play the azan now (pauses media like a real azan) |
| **Stop azan** in the panel | Stop it (shown while the azan plays) |

The panel also works from the keyboard, like Omarchy's other panels: Esc
closes it and Tab moves to the next panel.

## Command line and key bindings

The plugin can be driven over Omarchy's shell IPC:

```bash
omarchy-shell waktu-solat toggle   # open or close the panel
omarchy-shell waktu-solat azan     # play the azan now
omarchy-shell waktu-solat stop     # stop the azan
```

For example, to stop the azan with a key, add a line like this to
`~/.config/hypr/bindings.conf` (pick a key you don't already use):

```
bind = SUPER ALT, A, exec, omarchy-shell waktu-solat stop
```

The helper script `bin/solat` also works on its own:

```bash
cd ~/.config/omarchy/plugins/pdoc81.waktu-solat
bin/solat times WLY01   # this month's times as JSON
bin/solat azan          # play the azan (pausing media)
bin/solat stop          # stop it
bin/solat playing && echo "azan is playing"
```

## Changing the azan

On first use the widget downloads
[*Beautiful adhan*](https://commons.wikimedia.org/wiki/File:Beautiful_adhan.ogg)
from Wikimedia Commons (public domain, CC0, about 2.5 minutes) to
`~/.local/share/waktu-solat/azan.ogg`.

To use your own recording, delete that file and put yours in the same folder,
named `azan` with any extension mpv can play:

```bash
rm ~/.local/share/waktu-solat/azan.*
cp ~/Music/my-azan.mp3 ~/.local/share/waktu-solat/azan.mp3
```

Keep only one `azan.*` file there; the widget plays the first one it finds.

## How it works

The widget has two parts: `Panel.qml`, the bar widget, and `bin/solat`, a
small bash script that does the network, audio and media work.

### Prayer times

1. When the widget starts, or the zone changes, it runs
   `bin/solat times ZONE`.
2. The script looks for `~/.cache/waktu-solat/ZONE-YYYY-MM.json`. If this
   month's file is missing, it downloads the whole month from the e-Solat API:
   `https://www.e-solat.gov.my/index.php?r=esolatApi/takwimsolat&period=month&zone=ZONE`.
3. The download is kept only if it looks right: at least 28 days, starting on
   the 1st, for the current year. Anything else is thrown away, so a broken
   response never ends up in the cache.
4. The script prints the month as JSON, one entry per day, keyed by date.
   JAKIM writes dates with Malay month names (`08-Dis-2026`, `Mac`, `Mei`,
   `Ogo`, `Okt`); the script relabels each day by its position in the month
   as `08-Dec-2026`, which is the key the widget looks up.
5. The widget checks each entry again (a valid date and `HH:MM` times) and
   keeps the times as minutes since midnight.

If the times can't be loaded (no internet, JAKIM down, a wrong zone), the panel
says so and the widget tries again every 10 minutes. On the 1st of each month
the next month is downloaded the same way.

### Firing the azan

A timer checks the clock every 15 seconds, so no minute is ever skipped. When
the current minute equals Subuh, Zohor, Asar, Maghrib or Isyak, the widget
sends the notification and runs `bin/solat azan`. Each prayer fires once per
day, even though the timer runs four times a minute. After Isyak, the bar
counts down to tomorrow's Subuh.

### Playing it and pausing media

`bin/solat azan`:

1. Downloads the default recording if there is no `azan.*` yet.
2. Stops any azan already playing.
3. If Radio Malaysia is playing, stops it and remembers the station in
   `~/.local/state/waktu-solat/radio-paused`.
4. Asks every media player on the desktop bus (MPRIS) that is playing to
   pause, except mpv, which is the radio or the azan itself, and remembers
   which ones it paused.
5. Starts a detached helper that plays the azan in mpv. It keeps going if the
   shell restarts.

One minute after the azan ends, whether it finished or you stopped it, the
helper resumes what it paused, with care not to override you:

- The radio comes back only if it is still off, so a station you picked during
  the azan wins.
- A player resumes only if it is still paused, so a video you closed or
  restarted is left alone.
- If a newer azan started in the meantime, that one does the resuming instead.

The widget polls `bin/solat playing` every 3 seconds while the azan plays, so
the button switches back from **Stop azan** to **Test azan** when it ends.

## Files

| Path | What it holds |
| --- | --- |
| `~/.cache/waktu-solat/ZONE-YYYY-MM.json` | A cached month of JAKIM times. Safe to delete; it is downloaded again. |
| `~/.local/share/waktu-solat/azan.*` | The azan recording. |
| `~/.local/state/waktu-solat/azan.pid` | The mpv process playing the azan. |
| `~/.local/state/waktu-solat/radio-paused` | The radio station to resume. |
| `~/.local/state/waktu-solat/players-paused` | The media players to resume. |

The widget talks to only two servers: `www.e-solat.gov.my` for the times and
`upload.wikimedia.org` for the default azan (once).

## Troubleshooting

**The bar shows only the icon, or the panel says it couldn't load times.**
Run the script yourself to see the error:

```bash
~/.config/omarchy/plugins/pdoc81.waktu-solat/bin/solat times WLY01
```

Check the zone code, and that `https://www.e-solat.gov.my` opens. Deleting
`~/.cache/waktu-solat/` forces a fresh download.

**No azan at prayer time.** Make sure **Play the azan at each prayer time** is
on, then try **Test azan** in the panel. If that is silent too, check that mpv
plays the file: `mpv ~/.local/share/waktu-solat/azan.*`.

**The radio or a video didn't come back.** They resume one minute after the
azan ends, not straight away. The radio is left off if you picked another
station meanwhile, and a player is left alone if you closed or restarted it.

**An update didn't show up.** Run `omarchy restart shell`.

## Development

```bash
git clone https://github.com/pdoc81/prayer-time ~/Work/prayer-time
ln -s ~/Work/prayer-time ~/.config/omarchy/plugins/pdoc81.waktu-solat
omarchy restart shell
```

A symlinked plugin lives outside the config folder, so the shell does not
reload it on its own: run `omarchy restart shell` after each change. Set
`WAKTU_SOLAT_RADIO` to another script path to test radio pausing without
Radio Malaysia.

## Credits and licence

- Prayer times: [JAKIM e-Solat](https://www.e-solat.gov.my). This project is
  not affiliated with JAKIM.
- Default azan: [*Beautiful adhan*](https://commons.wikimedia.org/wiki/File:Beautiful_adhan.ogg),
  Wikimedia Commons, CC0. It is downloaded on first use, not shipped here.
- Code: MIT, see [LICENSE](LICENSE).
