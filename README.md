# PitBoard

A small macOS menu bar app for Formula 1 race weekends.

Click the F1 logo in the menu bar, and a panel of the system's own glass opens, with whatever is behind it shining
through:

- the current or next Grand Prix under the sky it has right now — day, dusk or night at the circuit
- the countdown to the next session, every session in your local time, and the forecast for the race: start, an hour
  in, finish
- one of four real cars — Ferrari SF-23, Mercedes W14, Red Bull RB19 or McLaren MCL60 — on the last pole lap of that
  circuit, three times as fast as in reality. DRS opens where it may: the front edge of the flap comes up until the flap
  lies flat. Thin smoke, as in a wind tunnel, shows what that does to the air: the closed flap throws it upwards, below
  the open one it goes straight through. The brakes glow, the floor throws sparks, a line shows the energy on its way
  between battery and rear wheels — blue for what the motor gives, gold for what it gets back — and the red light at the
  rear wing flashes while the battery is charged
- the display of its steering wheel: shift lights, speed, gear, DRS and battery
- the circuit from above with the same car on it: kerbs, grid, a bracket beside every stretch on which DRS may be used,
  green while it is, and the racing line, red where it is slow and white where it is fast
- five start lights: one more comes on each day of race week

Below are five cards. Click one, and it grows until it shows everything it has:

- the latest finished session: the first three run to the finish line, and the picture stops as the winner gets there, so
  the others' lines are as much shorter as they were behind. Below them everybody else: practice by best lap,
  qualifying by classification with best laps, sprint and race with the winner's time, the gaps (+s, +laps, DNF) and the
  fastest lap in purple
- all drivers and constructors with their logos, and a bar in the team's colour for the points; the places of the first
  three drivers and of the leading team stand out once nobody can take them away any more
- how the top three ran the last race on this circuit (stints, pit laps), and Pirelli's three compounds for this one,
  with the lap limit per set if there is one
- the circuit: length, laps, lap record (holder in the colour of the team he set it with), top speed, official map

## Play with it

| | |
|---|---|
| Swipe with two fingers, drag the picture, or press ← → | From round to round: one circuit bends into the next. A stronger flick goes further. |
| Click or drag along the ticks | Straight to any round of the season |
| Return, or *Next race* | Back to the next Grand Prix |
| Click a coloured dot or the large car, or press ↑ ↓ | Another car takes over. PitBoard remembers which one you drive; the ••• menu has them too. |
| Move the pointer to the track | The lap slows down to real time; lap time and corner show up |
| Drag the small car | It follows the pointer around the track. Let go while moving to throw it. |
| Click the five lights, or press Space | Practice start: react when the lights go out. PitBoard keeps your best time. |
| Esc | Closes one thing at a time |
| ⌘R, ⌘W, ⌘Q | Refresh, close, quit |

PitBoard follows Reduce Motion, Reduce Transparency and Increase Contrast.

It opens when you log in; the ••• menu turns that off. It goes online when it starts, when you open it and the data is
more than ten minutes old, and for a round you look at — never by itself while the panel is closed.

### What is measured, and what isn't

Speed, gear, throttle and brake are telemetry of the pole lap. For laps up to 2025 so is DRS. In 2026 Straight Mode took
its place, which moves both wings, and nobody sends their position any more. The four cars are from 2023, so on these
laps as well only their rear wing opens: on the longest flat-out stretches, as many as the FIA had set Straight Mode
zones on that circuit. Teams keep the state of the battery to themselves: PitBoard works it out from speed, throttle,
brake and the power the rules allow, so that the lap ends with as much as it began with. The flap opens further than the
85 mm of a real one, and in twice the time, or nobody would see it at this size; and the smoke isn't there in reality.

## Build

Requires macOS 14 or later. The current version was built with Xcode 27.3.

Open `PitBoard.xcodeproj`, choose the scheme **PitBoard Install** and press Run. That builds PitBoard, puts it into
Applications and opens it. The scheme **PitBoard** runs it without installing; its tests (⌘U) need no network.

Without opening Xcode:

```bash
bash build.sh
open PitBoard.app
```

To check the data without the UI:

```bash
./PitBoard.app/Contents/MacOS/PitBoard --print
```

### Menu bar icon

For a picture of your own instead of the F1 logo, put `MenuIcon.png` (13 px tall) and `MenuIcon@2x.png` (26 px tall)
into the folder `PitBoard` before building.

## Data

- Schedule, standings, winners and lap record holders: [Jolpica F1 API](https://github.com/jolpica/jolpica-f1), the
  community successor to the Ergast API. Until it has a new season, the schedule comes from OpenF1.
- Session results, team colours, tyre stints and the telemetry of the pole lap: [OpenF1](https://openf1.org), 2023
  onwards. Its free tier serves a session from about 30 minutes after it ends.
- Corner numbers: [MultiViewer](https://multiviewer.app)
- Circuit outlines: [f1-circuits](https://github.com/bacinger/f1-circuits) by Tomislav Bacinger, turned into Swift by
  `Scripts/circuits.py`
- Circuit maps, circuit facts and tyre compounds: read at runtime from formula1.com (the race page and Pirelli's
  "What tyres will…" article, found via the race page or the news feed)
- Team logos: downloaded at runtime from formula1.com, which shows them in its own standings. They are the teams'
  trademarks, so none of them is in this repository or in the app; until they are loaded, the lists show dots in the
  teams' colours. Williams went over to a W that leans forwards in 2026; PitBoard stays with the upright one of 2025.
- F1 logo in the menu bar: downloaded once from formula1.com, for the same reason; until then there is a chequered flag
- Cars: rendered from 3D models by [Redgrund](https://sketchfab.com/redgrund) and 3dblender_1, licensed under
  [CC BY 4.0](http://creativecommons.org/licenses/by/4.0/); see [NOTICE.md](NOTICE.md)
- Number of Straight Mode zones: PlanetF1, after the last race of 2026
- Race weather: [Open-Meteo](https://open-meteo.com) (data CC BY 4.0), from about 15 days before the race

Everything is cached in `~/Library/Caches/PitBoard`.

PitBoard is an unofficial fan project and is not affiliated with Formula 1, the FIA or any team. F1, FORMULA 1 and
related marks are trademarks of Formula One Licensing B.V. The teams' logos, and the names and logos on the cars, belong
to the teams and their sponsors.

## License

MIT — see [LICENSE](LICENSE). The license covers this project's code only; the circuit outlines and the cars have
[their own](NOTICE.md).
