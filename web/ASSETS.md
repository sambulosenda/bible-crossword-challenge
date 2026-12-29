# Landing page assets

| File                              | Where it shows                                        |
|-----------------------------------|-------------------------------------------------------|
| `shot-v3-{today,solve,complete,puzzles}.webp` | Home page, "Inside the app" story (660×1434) |
| `shot-v3-{today,solve,complete,puzzles}.png`  | The JSON-LD `screenshot` (900×1955)          |
| `press/shot-v3-*.webp`            | Press page thumbnails, plus Profile (720×1565)        |
| `press/shot-v3-*.png`             | Press page downloads, full size (1206×2622)           |
| `shot-v2-*`, `shot-*` (no version) | Retired. Kept because old pages may still be cached  |
| `og-image.png`                    | Social share preview — 1200×630 branded card          |
| `apple-touch-icon.png`            | iOS home-screen bookmark — 180×180 app mark           |

**Never overwrite a file here.** `/assets/*` is cached for a year, so a new
picture needs a new name: the next set is `shot-v4-*`.

## Refreshing the screenshots

Sources are full-bleed **1206×2622** — an iPhone 17 Pro at 3×. Any device with
those point dimensions (402×874) works; if you use a different one, every PNG in
the set must match or the cards will not line up.

Build and install the app, then set the simulator up so the status bar is clean
and the appearance matches the rest of the set (**light**):

```sh
UDID=$(xcrun simctl list devices booted -j | python3 -c 'import json,sys;print(next(d["udid"] for v in json.load(sys.stdin)["devices"].values() for d in v))')
xcrun simctl ui "$UDID" appearance light
xcrun simctl status_bar "$UDID" override \
  --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode notSupported --batteryState discharging --batteryLevel 100
```

Launch as a regular player, not a new install. This clears the app's settings on
that simulator, and saves no puzzle progress:

```sh
xcrun simctl launch "$UDID" com.sambulosendas1.Bible-Crossword-Challenge \
  -uiCleanSlate -hasOnboarded YES -uiSeedShowcase -uiFree -uiNoReview
```

- **Puzzles:** add `-uiSeedJourney beginnings 2`, or the journey card reads
  "2 of 5 done" next to "Play step 1".
- **Solve and results:** add `-uiRotationDate 2026-09-09 -uiFillAllBut 1
  -uiElapsed 82`, open `biblecrossword://puzzle?id=mini-024`, and type VAL. Then
  type LEY for the results screen.

Capture each one:

```sh
xcrun simctl io "$UDID" screenshot --mask ignored today.png
```

`--batteryState charged` renders a green charging battery — use `discharging`
at level 100 for a plain full one. Clear the override afterwards with
`xcrun simctl status_bar "$UDID" clear`.

Then export the sizes in the table under the new names:

```sh
for f in today solve complete puzzles; do
  magick "$f.png" -resize '900x1955^' -gravity north -extent 900x1955 -strip "shot-v4-$f.png"
  magick "$f.png" -resize '660x1434^' -gravity north -extent 660x1434 -strip -quality 86 "shot-v4-$f.webp"
done
for f in today solve complete puzzles profile; do
  magick "$f.png" -strip "press/shot-v4-$f.png"
  magick "$f.png" -resize '720x1565^' -gravity north -extent 720x1565 -strip -quality 86 "press/shot-v4-$f.webp"
done
```

If the source aspect ratio ever changes, update the
`width`/`height` on the `<img>` in `src/pages/index.astro` to match, or the
cards will shift as the images load.

## Keep the captions honest

`src/pages/index.astro` and `src/pages/press.astro` name what is on each
screenshot: the visible clue, the puzzle title, the time. Update that copy in
the same change, or the alt text will describe an app that no longer exists.

`og-image.png` is a rendered brand card; regenerate only if the brand or
tagline changes.
