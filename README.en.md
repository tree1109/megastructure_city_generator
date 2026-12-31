# Megastructure City Generator

[繁體中文](README.md) · [License](#license)

> **This is a fun project, and essentially all of it was vibe coded.**
> Models used: GPT 6.3 Astra and Claude Opus 5.6. This README was written by AI too.

One seed grows a whole ringworld, and on it megastructure cities: kilometres of stacked decks held up by giant cores, with streets, buildings and railways on every storey. The included viewer zooms from the entire ring down to the pavement. Written in GDScript for Godot 4.8, no add-ons. The interface is in Traditional Chinese for now.

![Daylight falling through collapsed decks](docs/images/breach.jpg)

Everything follows from the seed and the coordinates alone. Within one version, the same seed and place always give the same street.

- **Ring**: terrain, coasts, climate, day and night behind an array of shades, clouds, mist, thunderstorms, wind.
- **Cities**: cores, decks, girders, zoning, streets, buildings, and interiors you can walk into.
- **History**: every city as built, and as time has left it, with collapses, leaks, wear and growth.
- **Transport**: motorways, high-speed rail, maglev freight, metro, elevated roads, bridges, lifts. Trains run to a timetable.
- **More**: old quarters, parks, water, sewage works, a power grid, old borders and place names.

## Getting started

1. Install [Godot 4.8](https://godotengine.org/download) (the standard build).
2. Import `project.godot`. The first start imports the assets.
3. Press F5.

**Memory use is high: it takes close to 7 GB of system RAM while running.** A machine with 16 GB or more is recommended.

It uses the Forward+ renderer and needs a graphics card with Vulkan, Direct3D 12 or Metal. If it is slow, choose 低 (low) under 畫質 (quality) on the right. For a first look, press one of the places under 直接進入實景 on the right.

Another seed: `godot --path . -- --world-seed=61223`

## Controls

Scroll in to go one level down: ring, terrain, megastructure, live view. `Esc` goes back up. On the megastructure level, pick a deck (`Q` and `E` change the storey) and press 進入實景.

| Key in the live view | |
| --- | --- |
| `W` `A` `S` `D`, `Shift` | Move, faster |
| `Q` / `E` | Down / up while flying |
| Right drag, wheel | Look around, speed while flying |
| `Tab` | Fly or walk. On foot the mouse looks around and space jumps |
| `E` or left click | Use the lift or switch in front of you, on foot |
| `F` | Fill light, for storeys the sun does not reach |
| `L`, `R` | Chunk map, back to the start |

## Where things are

- [scripts/world/ring/](scripts/world/ring/): the rules. Mostly plain data without any nodes.
- [scripts/world/view/](scripts/world/view/): meshes, collision and streaming.
- [scripts/world/climate/](scripts/world/climate/): time, light and weather.
- [scripts/viewer/](scripts/viewer/): the viewer. Add places to [spots.gd](scripts/viewer/spots.gd).
- [tests/](tests/): run one with `godot --headless --fixed-fps 60 --path . --script res://tests/journey.gd`, after `godot --headless --import`. `roof_filter.gd` and `cloud_frames.gd` need a graphics card, so leave out `--headless` for them.

## License

Code, models and sounds are under the [MIT license](LICENSE), Copyright © 2026 tree1109. The train models were made in Blender and the sounds are synthesized, all for this project. No font files are included; the lettering on the freight train was drawn from Noto Sans TC, see [third-party material](THIRD_PARTY.md). [Godot Engine](https://godotengine.org/license) is MIT licensed and not part of this repository; include its license text when you distribute an exported build.
