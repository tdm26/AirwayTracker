# How to add your American 3D plane models

The map can draw four American Airlines planes with your own 3D models:

| Plane  | Folder to put the file in                                   | File name (suggested)  |
|--------|-------------------------------------------------------------|------------------------|
| E175   | `Airwaytracker/Resources/Models/Aircraft/American_E175/`    | `american_e175.usdz`   |
| E145   | `Airwaytracker/Resources/Models/Aircraft/American_E145/`    | `american_e145.usdz`   |
| CRJ700 | `Airwaytracker/Resources/Models/Aircraft/American_CRJ700/`  | `american_crj700.usdz` |
| CRJ900 | `Airwaytracker/Resources/Models/Aircraft/American_CRJ900/`  | `american_crj900.usdz` |

The E175 already has a model. The other three folders are empty. Until you add a
file, those planes show the app's built-in plane of the same shape, so nothing
breaks while you wait.

## Steps

1. **Get the model file out of your other project.**
   Use `.usdz` if you can. `.usdc`, `.usda` and `.scn` also work.
   - In Blender: File > Export > Universal Scene Description, and name it `.usdz`.
   - If you have a `.obj`, `.fbx` or `.glb`, open it in Apple's free
     **Reality Converter** app and choose File > Export to get a `.usdz`.

2. **Copy it into the right folder, using Finder (not Xcode).**
   Open the project folder, then go to Airwaytracker > Resources > Models >
   Aircraft. Drag the file into the matching folder from the table above.
   - If your model comes with a `textures` folder (a `.usdc` file usually does),
     copy that folder in too. A `.usdz` file already has its textures inside.
   - The suggested name is optional. Any name works as long as it's the only
     model file in that folder.
   - To replace the E175, delete `american_e175.usdc` and its `textures` folder,
     then put yours in.

3. **Build in Xcode.**
   You don't add anything in Xcode: the blue **Models** folder brings in everything
   inside it. Do Product > **Clean Build Folder** (Shift + Command + K) once, so
   Xcode notices the new file, then press Run.

4. **Check it and point the nose the right way.**
   In the app: Track Aircraft > **Settings** > Developer > **Aircraft Direction
   Calibration**.
   - Pick the plane at the top. A green check means your model was found.
     Orange means the file wasn't found (see "If it doesn't work").
   - Tap **0 deg**. The nose should point up. If it doesn't, tap the button that
     says where it points now (for example "Nose points right"). The model turns
     so the nose points up.
   - Use **Fine tune** if it's a little off.
   - Turn on **Plain white paint** if the plane is hard to see on the map. Leave
     it off to keep your American paint.

## If it doesn't work

- **Still the built-in shape:** make sure the file is inside the right
  `American_...` folder (not next to it) and ends in `.usdz`, `.usdc`, `.usda` or
  `.scn`. Then Clean Build Folder and run again.
- **The Xcode console** (bottom of Xcode while the app runs) shows a line per
  plane starting with `[Aircraft3D]`. It says which file it used, or that it found
  none.
- **Model looks grey or black:** the textures didn't come along. Export as
  `.usdz`, which packs them inside the file.
- **Keep files small** (under about 20 MB each). The planes are drawn small on the
  map, so a simple model looks just as good and loads faster.

## Which planes use the models

A plane gets your model when it's flown for American (callsigns AAL, PDT for
Piedmont, ENY for Envoy, JIA for PSA) and its type is:

- E175: E175, E75L, E75S
- E145: E145, E45X (also E135 and E140)
- CRJ700: CRJ7 (also the CRJ550, which is the same plane)
- CRJ900: CRJ9

Other planes keep the built-in shapes. The code for this is in
`Airwaytracker/Models/AircraftRenderAsset.swift`.
