# Talk Back - elevenlabs.io

Talk Back is a third-person street-interaction game made with Godot 4.4.1. Open
`project.godot` in Godot and press F5. The first start takes a moment while
Godot imports the textures.

## Controls

| Key | Action |
| --- | --- |
| W A S D, mouse | Move, look around |
| Shift | Sprint |
| Space / Ctrl | Jump / dodge |
| Left mouse | Punch; click again for a combo, hold for a heavy punch |
| Right mouse | Block; press just before a melee hit to parry |
| E / Q | Talk / insult the person you look at |
| G / F | Sit down or stand up / leave the seat |
| H | Change shirt when no officer sees you |
| Esc | Pause menu and settings |
| F3 / F12 | NPC debug labels / screenshot |

## What to try

- Stand too close to somebody, bump into them while sprinting or insult them:
  reactions depend on temper and courage. Some leave, some flee, some fight.
- Fight near other people and watch them film, cheer, call the police or join in.
- After recovering from a knockout, a pedestrian stays calm until punched again.
- Talk to an officer at the first warning, or get out of sight and change shirts.
- Walk on in any direction. The city is generated around you.

## Frame rate

The settings offer four quality levels and a 3D resolution. With the
resolution on "Automatic", the game lowers the 3D resolution first and the
quality second whenever it falls below 60 fps, and raises both again when there
is room. The frame rate can be shown on screen in the same menu.

## Project layout

- `city_builder.gd`, `facade.gd`, `city_mesher.gd` — plan and mesh city blocks;
  `city_stream.gd` loads them around the player
- `pedestrian.gd`, `officer.gd`, `police.gd`, `traffic.gd` — everybody else
- `player.gd`, `player_animator.gd`, `combat.gd` — Milo
- `hud.gd`, `menu.gd`, `quality.gd`, `ui_theme.gd` — interface and settings
- `sound.gd`, `daylight.gd`, `effects.gd` — sound, light, particles
- `tools/` — offline scripts that produced the files in `assets/`

Run a test with `godot --headless --path . --script res://crowd_test.gd`; every
`*_test.gd` works this way. Tests that measure walking or driving
(`crowd_test`, `movement_test`, `traffic_test`) need `--fixed-fps 60` as well.
`preview.tscn` is the old combat test scene.

## Known limitations

- Seats, cafés and shops are outdoors only; buildings cannot be entered.
- Officers arrive on foot near you while their cars join the traffic.
- Faces do not move when people speak. Pedestrians share a single voice; officers
  share another. The player character is not voiced.

The spoken NPC lines were generated using the ElevenLabs free plan and are
restricted to non-commercial use; see `CREDITS.md` before redistributing.

Asset sources and licences are listed in `CREDITS.md`.
