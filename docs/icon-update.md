# Integrating the Cheers icons

Use [Cue and Soft](../design/icons/README.md) for new work. The [approved SVGs](../design/icons/approved/) are design masters. The [visual reference](../design/icons/index.html) shows how to check an export.

**Migration status** · Sign-off covers the artwork. The checked-in app assets still use Clink. The [legacy renderer](../scripts/icons.swift) redraws the glasses and overwrites the Mac PNGs and [old study sheet](icon-studies.png). Running it would restore Clink. Update or retire that renderer when migrating the Mac artwork.

## Platform checklist

- **iOS** · Render [Cue dark](../design/icons/approved/cue-dark.svg) to the 1024 × 1024 app image. Preserve the full square background. Update the [AppIcon catalog](../ios/App/Assets.xcassets/AppIcon.appiconset/Contents.json) and [WelcomeMark imageset](../ios/App/Assets.xcassets/WelcomeMark.imageset/Contents.json) together, including filenames. Check the home screen, notification banner and pairing view. Use the [Soft catalog](../design/icons/README.md#soft) to map queue and detail actions.
- **macOS** · The app bundle and the [menu helper](../Sources/cheers/MenuLauncher.swift) have separate artwork. Package Cue in the iconset below. For the status item, use the [three Cue templates](../design/icons/README.md#cue) with system tint and preserve the accessible counts. Check light and dark menu bars and the width of the attention state.
- **Linux and Omarchy** · [The Linux client](../linux/src/main.rs) sends desktop banners through `notify-send`. Use [Cue small](../design/icons/approved/cue-small.svg) for compact monochrome placement. Waybar is a design preview. If a module is added, use the same idle, unread and attention mapping as macOS. Check theme contrast and keep headless operation independent of desktop assets.

## Packaging the Mac icon

Render each size into [Cheers.iconset](../Cheers.iconset/) from the approved art. Inspect the 16 and 32 px results alongside the small master.

| Filename | Size | Purpose |
|----------|------|---------|
| `icon_16x16.png` | 16×16 px | Finder list view, small |
| `icon_16x16@2x.png` | 32×32 px | Retina display, small |
| `icon_32x32.png` | 32×32 px | Finder list view |
| `icon_32x32@2x.png` | 64×64 px | Retina display |
| `icon_128x128.png` | 128×128 px | Finder thumbnail |
| `icon_128x128@2x.png` | 256×256 px | Retina display thumbnail |
| `icon_256x256.png` | 256×256 px | Finder cover flow |
| `icon_256x256@2x.png` | 512×512 px | Retina display cover flow |
| `icon_512x512.png` | 512×512 px | Large icon |
| `icon_512x512@2x.png` | 1024×1024 px | Retina display large icon |

Once the PNGs are ready, run these commands from the repository root on macOS.

```sh
iconutil -c icns Cheers.iconset -o Cheers.icns
make test
```

`just generate-icon` also packages the existing PNGs. The [Makefile](../Makefile) copies the resulting `Cheers.icns` into the app and helper bundles. Inspect Finder, the Dock and notifications using a fresh build. See [building and testing](development.md) for the separate preview profile.
