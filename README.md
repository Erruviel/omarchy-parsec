# omarchy-parsec

An [Omarchy](https://omarchy.org/) bar widget that runs several
[Parsec](https://parsec.app/) clients at once, one per Hyprland workspace,
and keeps a farming macro going in every one of them at the same time.

Parsec only lets one client run per config directory. This plugin gives every
extra instance its own directory under `~/.parsec-instances/<name>`,
bind-mounted over `~/.parsec` with bubblewrap, so each instance keeps its own
login and its own connection. Optionally an instance runs inside its own
rootful Xwayland, which is what makes input injection per instance possible.

## What you get

- A bar icon with the number of connected instances and a panel listing every
  instance: workspace, own X server, connected host, macro state.
- Buttons per instance: **Launch**/**Connect**, **Show** (focus its window),
  **Stop**, **Macro**/**Stop macro**, and an editor (pencil) for its settings.
- **Add** opens the same editor for a new instance, so the list never has to be
  edited by hand (the file is still plain JSON if you prefer).
- A CLI, `parsec-multi`, for everything the panel does, usable from keybindings.
- [Macros](#macros) of its own: steps edited in the panel, one independent run
  per instance, all running at once in their own X servers.

## Requirements

- Omarchy 4 (Hyprland 0.56 with the Lua config and `hyprctl eval`).
- `parsec` (the Linux client, `/usr/bin/parsecd`), `bubblewrap`, `jq`,
  `python3`, `xorg-xwayland` (24.1 or newer), `libxtst`, `libxfixes`.
- Optional: `omarchy-macro` 0.4.0 or newer, only for a macro on an instance
  without its own X server.

## Install

```bash
omarchy plugin add https://github.com/Erruviel/omarchy-parsec --enable
ln -s ~/.config/omarchy/plugins/erruviel.parsec/bin/parsec-multi ~/.local/bin/parsec-multi
```

Or clone it into `~/.config/omarchy/plugins/erruviel.parsec` and run
`omarchy plugin enable erruviel.parsec`. The bar icon appears on the right;
move it with `omarchy bar move erruviel.parsec --section centerEnd`.

Then add the Hyprland rules and keys from [Hyprland config](#hyprland-config).

On a new machine, `bin/parsec-setup` does all of it in one go: the packages,
this plugin and the personal settings (macros, instances,
taught mobs, turn calibration) from a private `<owner>/omarchy-parsec-config`
repo, which `parsec-setup save` fills from the machine that has them:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Erruviel/omarchy-parsec/main/bin/parsec-setup)
```

### Updating

The panel's third header button takes the newest version: the plugin, any
hotkey added since, the guards back on the new code
(between fights, never mid-chase) and a reload of the bar. Macros, instances
and taught mobs are left alone. It says what it did in a notification, and
writes `~/.cache/parsec-multi/update/log`.

The button counts the versions waiting when the plugin was installed as a
clone, which is what `parsec-setup` does; a plugin copied in by hand shows no
count until the first update turns it into one. The check runs at most once an
hour, in the background.

`parsec-setup update` (or `parsec-panel update`) does the same from a terminal.

## Instances

The list lives in `~/.config/parsec-multi/instances.json` and the panel's
editor writes it for you. The fields:

```json
[
  { "name": "main", "label": "Parsec", "workspace": 2, "peer_id": "", "macro": "RYL-Farma", "display": ":10" },
  { "name": "vm1",  "label": "VM 1",   "workspace": 3, "peer_id": "", "macro": "RYL-Farma", "display": ":11" }
]
```

| field | meaning |
|---|---|
| `name` | Letters, digits, `-`, `_`. `main` is the regular `~/.parsec`; any other name gets its own sandboxed directory. Cannot be changed later. |
| `label` | What the panel shows. |
| `workspace` | Where the window opens (optional). |
| `peer_id` | Parsec peer id of a host. When set, the instance connects to it on launch (`parsec://peer_id=...`); leave empty to pick the computer in Parsec's own UI. |
| `macro` | Name of one of the panel's macros, enabling the **Macro** button for the instance. |
| `display` | `:10`, `:11`, ...: run the instance in its own X server (see below). The editor assigns the next free one when "Own X server" is on. Takes effect on the next launch. |

| `native` | `true`: no Parsec at all, a game running on this desktop (see [Native games](#native-games)). |
| `exe` | For a native game with its own X server: full path of the Windows program to run, usually the launcher. |
| `proton` | Steam's name of the Proton to run it with (default `Proton 11.0`). |
| `fps` | For a native game with its own X server: the most frames a second it draws (default 144, `0` for no limit). Lower is cooler, but the game fades mobs in by the frame (some 200) and shows their names only then: at 60 the guard sees the Gamekeeper about 3 s late, at 15 never. Leave the game's own limit and vsync off. Takes effect on the next launch. |
| `win` | For a native game on the desktop: part of its window's class or title, e.g. `client.exe`. Empty: the window on `workspace`. |

Each new instance asks for a Parsec login once; the session is then remembered
in its own directory. Removing an instance from the list keeps that directory.

## Own X server per instance

Wayland has a single seat: one pointer, one keyboard focus. A macro that holds
a mouse button therefore holds it in exactly one window, and only the focused
window can be driven. With `display` set, the instance runs inside a rootful
`Xwayland :N` (`bin/parsec-nested`): one ordinary window on the Hyprland side,
but a whole X server inside, with its own pointer and keyboard. It runs with
`-host-grab`, so the mouse stays inside the focused window; **Ctrl+Shift** lets
go of mouse and keyboard (and takes them again), and until then Hyprland's
shortcuts do not reach the desktop, apart from binds with `dont_inhibit`. The
instance's macro goes into that server through XTEST, so every instance runs
its macro at the same time, whatever has focus, and your real mouse stays free.

`bin/parsec-xfit` watches each such server and does the five things a window
manager would otherwise do there:

- keeps Parsec's window the size of the nested screen when you resize or
  fullscreen the Hyprland window;
- announces the window as the active one the EWMH way
  (`_NET_SUPPORTING_WM_CHECK`, `_NET_ACTIVE_WINDOW`, input focus): without that
  Parsec never fills its Computers list and ignores clicks;
- sets the regular arrow as the root window's cursor. The server shows a blank
  cursor while it starts, and Parsec's window inherits the root cursor, so
  nothing ever replaces it: the pointer is invisible over the Computers list
  until a stream sets a cursor of its own;
- hides the cursor with XFixes (plus one in-place pointer warp) whenever Parsec
  shows its empty cursor, i.e. inside a game. Without that, Xwayland hands the
  game accelerated mouse deltas rounded to whole pixels, slow movements get
  lost and the mouse feels sluggish; with it, the game gets the same exact
  relative motion as under the regular Xwayland;
- grabs both Super keys (`XGrabKey`) so Parsec never sees them. Hyprland
  swallows the key of a bind but hands the Super press and release to the
  focused window; forwarded to a Windows guest that is a bare Win key (Start
  menu), and with a macro typing at the same time Win+E (Explorer) and
  friends. While Super is held, every key, the macro's included, goes to the
  grab instead of Parsec.

Visible, a nested instance presents at the same 60 fps as a plain one and
decodes the stream the same way.

## Native games

An entry with "Native game on Linux" on in the editor stands for a game run
here, with no Parsec. There are two ways.

**With its own X server** (`native=1 nested=1 exe=/path/Launcher.exe`): the
plugin runs the game itself, with Steam's Proton (Steam need not be running;
`Proton 11.0` and `Steam Linux Runtime 4.0` have to be installed in it), in an
X server like a Parsec instance has. Macros and the guard play in the
background, whatever has focus, on any workspace. Each entry has a Wine prefix
of its own in `~/.parsec-instances/<name>`, so a game that allows one client
per Windows runs once per entry. The launcher asks for a login, and the game
builds its shaders, once per entry. The game's folder, its settings with it, is
shared. `bin/parsec-gamewm` is the window manager in there.

**On the desktop** (`native=1 win=client.exe`): the entry only finds the window
of a game started elsewhere (Steam, Lutris). The desktop has one mouse and
keyboard, so macros and the guard play only while the game has focus: when it
loses it, the held keys and buttons are let go of, and pressed again once it is
back. The guard reads the window itself (`parsec-guard --window PID ...
:0/NAME`), so it must be an X11 one, as Wine's are by default. When the window
closes, the guard ends. Without a guard mode on, omarchy-macro plays the macro.

## Macros

The panel's **Macros** section lists them, in
`~/.config/parsec-multi/macros/<name>.json` (omarchy-macro's are copied there
once). **Edit** or **New** opens the steps: hold or let go of a button, click
one, press a key so many times, wait; each step comes the set milliseconds
after the one before, and the list loops, so many times or for ever.

Put the macro's name in the instance's `macro` field (the editor offers a
dropdown). Then:

- **Macro** in the panel, or `parsec-multi macro-toggle <name>`, starts the
  instance's own run; pressing again stops only that run.
- `parsec-multi macro-toggle active` does it for the instance whose window has
  focus. That is what the `F7` key below runs.
- `parsec-multi macro-stop-all` ends every run (`Insert` below).

An instance with its own X server has its macro played by its
`parsec-guard` (in `--mode macro` when neither hunt mode is on), whatever has
focus. `~/.cache/parsec-multi/macro-<name>.json` says whether it is on. The
guard pauses it for a walk back to the spot and lets go of the left button for
a run (a held button roots the character), so the two never fight over the
mouse. A death or a jump far away turns it off.

An instance without its own X server still needs omarchy-macro: the macro is
pinned to its window (`omarchy-macro play <macro> --window address:...`) and
only runs while that window has focus.

## Gamekeeper hunt

**Gamekeeper** in the panel (instances with their own X server) turns
`bin/parsec-guard --hunt <name> :N` on and off for that instance; while on,
the button shows when it last saw the mob. It watches the instance's X server
for the Gamekeeper (the mob with a blue name over its head) and logs every
sighting to `~/.cache/parsec-multi/guard-<name>.log`, with snapshots in
`~/.cache/parsec-multi/guard-N/`.

The camera's tilt stays as you set it: a low one sees the Gamekeeper from
farther off. While the instance's macro runs, it also points the character at targets for
the macro to hit, turning the camera with XTEST mouse motion in the
background (smoothly, and as rarely as it can). It has two modes, one guard
per instance:

- **Gamekeeper** (spot mode, for the drop). Mimics, and the mobs you taught,
  come to the character, so it never walks after them: it turns toward the
  nearest only when none is in front of it. Once those at hand are dead (no
  damage numbers, nobody close) it has 10 s until they respawn, and looks
  round for the Gamekeeper (five of his shots kill): three smooth steps of 90
  degrees (`sweep`), given up if the mobs are back. With no fight to end, the
  same every 20 s (`SWEEP_EVERY` in `bin/parsec-guard`). When HP drops by about
  a Gamekeeper's blow in one go (2401 of 21514, `HP_SHOT`; the log says
  `keeper-hit`) it looks round at once, fast, to the end. With mobs about or HP
  falling but no damage numbers, in either mode, the blows fall on nothing: it
  turns (`seek`) toward the nearest name or on round until numbers show. To him it runs at once
  by where his name stands, stops about two metres off and goes on in short
  steps with room for a swing, and right by him it stands facing him and lets
  the macro hit. The skill on key 3 goes along once the blows land (`keeper-skill`
  in the log: it took if the blue MP bar fell). The same skill drains a mob it
  hits and gives the HP back, so below 60% HP, with a mob in front, it is used
  every 12 s, its cooldown (`heal-try`). Once he is gone, it walks back to where
  the macro was started.
- Each start of the macro sets the camera the same way, about 3 s of it: all the
  way out with the wheel, down to where the game stops it, then up by
  `CAMERA_BACK` (`camera` in the log). The bot's distances to the Gamekeeper
  are in pixels at this camera.
- Beside an instance's name the panel shows the Gamekeepers killed and the times
  of the last deaths since the macro was started at that spot. The game does not
  report a kill: it counts when his name went from close by and nothing shot for
  6 s. Starting the macro clears the count, unless it is started back at the same
  spot after a death.
- Every fight leaves a film in `~/.cache/parsec-multi/films-<name>/`: 30 s at
  four half-size pictures a second, with 5.5 minutes at two quarter-size ones
  in `long/`; the 12 latest fights are kept. The `pos` lines of the log give the
  bot's `fps`, the time per frame (`ms`) and the longest frame (`worst`).
- **Mobs** (level mode, for levels). It hunts the mobs you taught it within
  the range: wounded ones first (a red HP bar by the name), then the nearest,
  one at a time, facing it before walking in. In reach it stands and watches
  the damage numbers: while white or yellow ones show it stays put. With none
  for 3 s it steps closer (`no-damage`), twice; after 9 s it leaves that mob
  alone for a minute (a wall, a rock). Only mobs it can hit from inside the
  range are hunted, and a run stops at its edge. Something in the way it goes
  round, one side then the other (`aside`); a mob it still cannot get to is
  left alone for a minute too (`leave`). Without the coordinates it does not
  run: it hits what is in reach until they can be read again. With nothing left in view it looks all
  round once for leftovers, walks back to where the macro was started, and
  there waits for the respawn with a look round every so often. Mimics are
  ignored. The Gamekeeper is not, in this mode either: it looks round for him
  when the mobs are dead and when HP drops by one of his blows, and runs to him.

Walks back are by the coordinates under the minimap (found wherever the
minimap is): the macro off on the way, W held, small turns on the go
and wide ones standing, short steps at the end, within a unit of the spot
each way (it is chosen to the coordinate, so that all the mobs are in reach at once),
facing the way it faced when the macro was started (the character turns with
the camera), and the macro on again there (`home-walk`, `home-reached`). In
spot mode a look round ends facing that way too. At the spot it also walks back when pushed off
it with nothing about. Every start of the macro by you sets the spot where
the character stands, whichever of macro and guard went first; it is kept in
`guard-<name>.json`, so a guard restarted during the same run of the macro
keeps it.

**Teach** on an instance learns the mob its character is looking at: stand
by the mob within weapon reach, aim at it, click. The guard stores the
name's colour, width and text shape, and the name's distance on screen as
the reach it stops at, in `~/.config/parsec-multi/mobs.json` with a
thumbnail (and the whole picture) in `mobs/`; the panel lists them with a
Forget button (`parsec-panel mob-teach <name>` / `mob-remove <id>`). Mobs
are told apart by the exact name, level prefix included, so teach each
level you want hunted. Where the ground has the name's colour (sand under
an orange name) only pixels brighter than their surround count, and the
character's own body under the crosshair is skipped; check the thumbnail,
and Forget and teach again if it shows the wrong thing. Taught mobs are
shared by all instances.
Grey names (mobs far below the character's level) are found by their very
letters, black rim and all, also half hidden or written over one another.

**Follow** (the walking figure in the panel, `F6`) runs after a character of
yours by the name over its head; the game has no follow of its own. Teach the
leader first: put the instance that is to follow beside your character, the
camera on it, and press `Shift+F6` (`parsec-panel leader-teach <name>`). It
first sets the camera as follow mode does (all the way out, the macro's
tilt), then stores the name's colour, width and letter shapes, and how near
it stood, as the distance to keep, in `~/.config/parsec-multi/leaders.json`
with a thumbnail in `leaders/`; the panel lists them under Leaders with a
Forget button (`leader-remove <id>`). A name is white, green in a party, and
the title over it is skipped: teach once out of a party and once in one to be
followed in both. Farther than that distance it runs after the leader,
steering every frame to keep him mid-picture; as near, it stops and turns
calmly to keep him there. Out of sight it stops after a second and a half,
looks round after 2.5 s and every 8 s after, and after half a minute a
notification says the leader is lost. The macro works as everywhere (`F7`:
the left button is let go of for a run); while it is on, the Gamekeeper comes
first, and after him it goes back to the leader, not to a spot.

When the character dies (its red HP bar, over the blue MP bar, empty for
two seconds) the guard plays an alarm sound, stops the macro, logs `dead` and
saves the picture to `deaths-<name>/`. If the macro was
running (or the guard was walking the character: after the Gamekeeper,
back from the Gamekeeper), it clicks into the game every 10 s until the death
window shows and clicks its **Revive** button (`revive-click`). Once the
character lives again (`alive`, usually in the camp) the guard waits: the way
back to the spot is yours, the macro stays off. Whether to revive is kept in
`guard-<name>.json`, so a restart of the guard still does; a character revived
by hand clears it (`revive-cleared`).

When the character is moved far in one go without a death seen (the
coordinates jump by more than 100 m), the guard stops the macro, logs
`moved-far` and waits for the macro to be started again at the spot.

**Calibration** (`parsec-guard --calibrate <name> :N`, macro off, the
character standing in the open) turns the camera slowly through about
three full turns and takes the mouse units of one turn from where the
picture matches the start again (the matches peak at every full turn;
about 3300-3500 on main), then walks off for two seconds and back by the
coordinates (`--home-test <name> :N` runs that walk alone). It is optional:
without it the guard takes the size measured on main, and the walk home
corrects itself as it goes.

In either mode the character never runs farther than the instance's **Run
range** slider in the panel (metres from where the macro was started,
`parsec-panel set <name> range=N`, default 15; 0 only turns; read live):
mobs farther than that are left alone, and at the edge it stands and lets them
come (walking stops a little short of the edge: the coordinates lag behind).
The Gamekeeper is the exception: it runs to him and kills him wherever he
stands, then walks back. Parsec passes mouse turns to the
game only after a click since its window last had focus, so a turn that
does not show gets a click first, one that leaves the left button as the
macro holds it. Instances run their X server with `-hidpi` so that the
coordinates are legible.

Detection is colour thresholding (cyan hue, text-shaped cluster, dark ground
around it, a name as wide as "Gamekeeper": other mobs with blue names are
narrower) with the chat box, minimap (top right) and quest tracker left out. `parsec-guard --image shot.ppm` runs it on a
screenshot. Needs numpy: `sudo pacman -S python-numpy`, or run it as
`uv run --script bin/parsec-guard :N`.

## Hyprland config

`~/.config/hypr/hyprland.lua`:

```lua
-- A rootful Xwayland only presents when the compositor sends it frames, and
-- Hyprland sends none to windows on hidden workspaces: Parsec inside would
-- stall at ~1 fps (its macro with it) whenever you look elsewhere.
o.window({ class = "org.freedesktop.Xwayland", title = "^Xwayland on :[0-9]+.*$" }, { render_unfocused = true })
hl.config({ misc = { render_unfocused_fps = 120 } })
```

`~/.config/hypr/bindings.lua` (`parsec-setup keys` adds these):

```lua
-- Start/stop the macro of the Parsec instance whose window has focus.
o.bind("F7", "Toggle the macro of this Parsec instance",
  "parsec-multi macro-toggle active", { dont_inhibit = true, allow_input_capture = true })

-- Gamekeeper mode, level mode, and teaching the mob in front of the character.
o.bind("F8", "Toggle Gamekeeper mode of this Parsec instance",
  "parsec-multi guard-toggle active spot", { dont_inhibit = true, allow_input_capture = true })
o.bind("F10", "Toggle level mode of this Parsec instance",
  "parsec-multi guard-toggle active level", { dont_inhibit = true, allow_input_capture = true })
o.bind("F9", "Teach the mob in front of this Parsec instance",
  "parsec-multi mob-teach active", { dont_inhibit = true, allow_input_capture = true })

-- Follow mode, and teaching the leader (the character beside it) to follow.
o.bind("F6", "Toggle follow mode of this Parsec instance",
  "parsec-multi guard-toggle active follow", { dont_inhibit = true, allow_input_capture = true })
o.bind("SHIFT + F6", "Teach the leader beside this Parsec instance (follow mode)",
  "parsec-multi leader-teach active", { dont_inhibit = true, allow_input_capture = true })

-- Stop every instance's macro.
o.bind("Insert", "Stop the macros of all Parsec instances", "parsec-multi macro-stop-all",
  { dont_inhibit = true, allow_input_capture = true })

-- Next Parsec window. A macro holding a button keeps pointer focus in its
-- window, so the macros are asked to let go first; the one you leave waits,
-- the one you reach takes over (plain-window instances only; nested ones
-- never pause). Scroll_Lock is Fn+S on Dell keyboards.
o.bind("Scroll_Lock", "Next Parsec window", "parsec-multi focus-next",
  { dont_inhibit = true, allow_input_capture = true })
```

Use keys **without a modifier**. Hyprland swallows the bound key itself, but a
held Super, Alt, Ctrl or Shift still reaches the Parsec guest: with
`SUPER + ALT + A` Windows sees the Win key go down and up and opens the Start
menu, and a macro that starts typing while Win is still held opens Explorer
(Win+E) and friends. Any unmodified key the guest never needs will do.

The options keep the keys working while Parsec has the keyboard captured
(immersive mode, a game that locks the pointer).

## CLI

| command | what it does |
|---|---|
| `parsec-multi` | State of every instance as JSON (what the panel shows) |
| `parsec-multi <name>` / `launch <name>` | Start an instance on its workspace |
| `parsec-multi focus <name>` | Jump to its window |
| `parsec-multi focus-next` | Jump to the next Parsec window in list order |
| `parsec-multi stop <name>` | Stop its macro, then the instance (and its X server) |
| `parsec-multi macro-start\|macro-stop\|macro-toggle <name\|active>` | The instance's macro run |
| `parsec-multi macro-stop-all` | Every instance's macro off |
| `parsec-panel macro-save <name> <json>` / `macro-remove <name>` | Write or delete a macro (what the editor does) |
| `parsec-multi add name=vm3 label="VM 3" workspace=5 macro=RYL-Farma nested=1` | Add an instance (`peer_id=` optional; `nested=1` picks the next free display) |
| `parsec-multi set <name> label=... workspace=... peer_id=... macro=... nested=0\|1` | Change fields; applies on the next launch |
| `parsec-multi remove <name>` | Drop it from the list (must be stopped; `main` stays) |
| `parsec-multi display <name> :N\|none` | Switch between own X server and plain window |
| `parsec-multi edit` | Open the JSON in your editor |
| `parsec-setup update` | Take the newest plugin and hotkeys (the panel's update button) |

## Troubleshooting

- `~/.cache/parsec-multi/<name>.log`: Xwayland and Parsec output of a nested
  instance. `~/.cache/parsec-multi/xfit:N.log`: its window helper.
- `~/.cache/parsec-multi.log`: one line per `focus-next` / `focus` (what was
  focused, what was picked, whether a macro was told to let go).
- Empty Computers list or clicks ignored in a nested instance: the helper is
  not running (`pgrep -af parsec-xfit`); stop and launch the instance again.
- Stream stalls or catches up with a jump after switching workspaces: the
  `render_unfocused` rule above is missing.
- Everything in the nested window is slightly soft: the server runs at the
  logical size on a scaled monitor. Add `-hidpi` to the `Xwayland` line in
  `bin/parsec-nested` for a sharp (and heavier) picture.

## License

MIT, see [LICENSE](LICENSE).
