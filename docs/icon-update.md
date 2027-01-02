# Integrating the Cheers icons

Use [Cue and Soft](../design/icons/README.md) for new work. The [approved SVGs](../design/icons/approved/) are design masters. The [visual reference](../design/icons/index.html) shows how to check an export.

Run `just generate-icon` on macOS after changing the Cue masters. This invokes [the renderer](../scripts/icons.swift) and `iconutil`. Commit the updated catalog images, Mac PNGs, ICNS and Linux banner PNG with the source changes.

## Platform checklist

- **iOS** · The [AppIcon catalog](../ios/App/Assets.xcassets/AppIcon.appiconset/Contents.json) uses a 1024 px opaque square. The [welcome screen](../ios/App/Assets.xcassets/WelcomeMark.imageset/Contents.json) clips its 270 px export in SwiftUI. For new Soft symbols, follow the [Save imageset](../ios/App/Assets.xcassets/SoftSave.imageset/). Link the master SVG using a relative symlink, preserve vectors, set template intent and extend [IconTests](../ios/Tests/IconTests.swift). Regenerate with XcodeGen and use the generated image resource in SwiftUI.
- **Android** · `scripts/icons.swift` generates Android Vector Drawables directly from `design/icons/approved/` into `android/app/src/main/res/drawable/` (`ic_launcher_background.xml`, `ic_launcher_foreground.xml`, `ic_launcher_monochrome.xml`, `ic_welcome_mark.xml`, `ic_status_*.xml`, and all 16 `ic_soft_*.xml`). Extend [GestureAndAssetTests](../android/app/src/test/java/com/xorvo/cheers/GestureAndAssetTests.kt) when adding a Soft icon.
- **macOS** · The [Makefile](../Makefile) packages the status and Soft SVGs in both app bundles. [IconArtwork](../Sources/cheers/IconArtwork.swift) maps actions to Soft and retains system artwork where the family has no equivalent. The [menu controller](../Sources/cheers/MenuLauncher.swift) selects the three Cue templates. Check tint, accessible counts and attention width in both appearances.
- **Linux and Omarchy** · The [client](../linux/src/main.rs) embeds [Cue](../linux/cue.png) for desktop banners. Bump the icon cache filename and [test expectation](../linux/tests/client.rs) when the PNG changes. Keep headless sends independent of desktop assets.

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

Without just, run the following from the repository root on macOS.

```sh
swift scripts/icons.swift
iconutil -c icns Cheers.iconset -o Cheers.icns
make test
```

The [Makefile](../Makefile) copies the resulting `Cheers.icns` into the app and helper bundles. Inspect Finder, the Dock and notifications using a fresh build. See [building and testing](development.md) for the separate preview profile.
