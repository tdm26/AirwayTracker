# Aircraft artwork

The planes in the app are flat pictures that turn, climb, bank and tilt like 3D
planes. There are 33 shapes, from a Cessna 172 to an A380, plus the KC-135, C-17,
C-130, a helicopter and a fighter jet. All of them were made for this app from
published dimensions, so there are no outside models, logos or licenses involved.

## How it works

1. `tools/aircraft_sprites/aircraft_types.py` lists each plane's measurements.
2. `build_aircraft.py` builds the plane in Blender and renders it from about 235
   directions (listed in `layout.py`), once more with the wheels down.
3. `pack_sprites.py` packs those into one file per plane in
   `Airwaytracker/Resources/Models/AircraftSprites/`.
4. In the app, `AircraftShape.swift` picks the shape from the plane's type code,
   `AircraftModelStyle.swift` picks the airline's colors, and
   `AircraftSpriteRenderer.swift` picks the picture for the angle and turns it.

The pictures are gray with the tail and stripe areas marked, so one file works for
every airline. To add an airline's colors, add a line to `AircraftLivery.resolve`.

## See them all

Track Aircraft > Settings > Developer > **Aircraft Artwork** shows any plane in
any airline's colors, with sliders for heading, tilt, climb and bank.

## Change or add a plane

You need Blender 5 and Python with `pip install pillow numpy`. From
`tools/aircraft_sprites`:

```
blender -b --factory-startup -P build_aircraft.py -- --out renders --types e175
python pack_sprites.py renders ../../Airwaytracker/Resources/Models/AircraftSprites e175
```

Add `--preview --size 400` to the first line for a quick look at five angles. A new
plane needs an entry in `aircraft_types.py` and a case with the same name in
`AircraftShape.swift`.

The planes on the Home screen are separate side views:

```
blender -b --factory-startup -P build_aircraft.py -- --out side --types a321,e175,crj900 --size 900 --views 90:3:1
python pack_sprites.py --side side ../../Airwaytracker/Assets.xcassets
```

## Lock Screen pictures

The flight view on the Lock Screen shows the plane from the side. Those small
pictures live in `FlightLiveActivityExtension/Assets.xcassets/Planes` and are made
with `pack_sprites.py --widget` from the same renders.
