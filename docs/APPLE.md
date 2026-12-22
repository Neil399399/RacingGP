# macOS and iPad builds

RacingGP runs on macOS (Apple Silicon and Intel, macOS 11+) and on iPad (iPadOS 16+).
Both are built by GitHub Actions on a macOS runner (`.github/workflows/apple-builds.yml`), so you
do not need a Mac to produce them.

## Getting the files

- **A merge to `master`, or a manual run** (Actions → *Apple builds (macOS + iPad)* → *Run workflow*):
  open the finished run and download the `RacingGP-<version>-apple` artifact (a zip containing both files).
  A merged pull request whose last commit already passed this workflow is not built again; its files are
  under the pull request's own run. A newer push to the same branch cancels the older unfinished build.
  Imported textures come from a shared cache (`import-cache.yml`), so only changed assets are imported.
- **A release**: push a tag such as `v0.2.0`. The same files are attached to the GitHub Release of that tag.

| File | For |
| --- | --- |
| `RacingGP-<version>-macOS.dmg` | Mac installer (universal: Apple Silicon + Intel) |
| `RacingGP-<version>-iPad-unsigned.ipa` | iPad app (also runs on iPhone) |

## Installing on a Mac

1. Open the `.dmg` and drag **RacingGP** onto **Applications**.
2. The build is ad-hoc signed, not notarized, so the first launch is blocked by Gatekeeper.
   Open RacingGP once, close the warning, then go to **System Settings → Privacy & Security** and
   click **Open Anyway** next to the RacingGP message. After that it opens normally.
   (Terminal alternative: `xattr -dr com.apple.quarantine /Applications/RacingGP.app`.)

Keyboard, gamepads and wheels work the same as on Windows.

## Installing on an iPad

Apple only lets signed apps run on an iPad, so the unsigned `.ipa` has to be signed with your Apple ID
while it is installed. With a free Apple ID:

1. On the iPad, turn on **Settings → Privacy & Security → Developer Mode** (the iPad restarts).
2. On your computer (Windows or Mac) install [Sideloadly](https://sideloadly.io/) (on Windows it also needs
   iTunes and iCloud from apple.com, not the Microsoft Store versions).
3. Connect the iPad by USB, drag the `.ipa` into Sideloadly, enter your Apple ID and press **Start**.
4. On the iPad: **Settings → General → VPN & Device Management** → trust your Apple ID.

With a free Apple ID the app stops launching after 7 days; install it again (save data is kept).
[AltStore](https://altstore.io/) works too and can refresh it automatically over Wi-Fi.

With a paid Apple Developer account (US$99/year) the app can be signed for a full year or shipped via
TestFlight instead. Set the `APPLE_TEAM_ID` repository secret so the exported Xcode project uses your team.

### Building from Xcode instead

On a Mac with Xcode: open the project in Godot 4.8, set your Team ID in **Project → Export → iOS →
App Store Team ID**, export, then open `build/ios/RacingGP.xcodeproj` and press Run with the iPad connected.

## iPad controls

On a touch screen an on-screen layout appears during a session:

| Control | Where |
| --- | --- |
| Steer (analog) | Put a finger anywhere on the lower left and slide left / right; where you touch is the centre |
| Throttle / brake | The blue and red pedals at the bottom right (hold them together with steering) |
| Pause, camera, reset | Round buttons on the right, under the track map (manual gearbox adds − / + shift buttons) |
| Paused | Resume, Reset car, Menu and 中文 / EN buttons in the middle |

Menus are tapped directly. A Bluetooth controller (Xbox, PlayStation, MFi) also works; the touch layout
hides while a controller is in use and comes back as soon as you touch the screen.
On a desktop you can try the touch layout with `-- --touch` and *Emulate Touch From Mouse*.

## Rendering

The Mac uses the same Forward+ renderer as Windows (Metal). The iPad uses Godot's Mobile renderer
(`rendering_method.mobile`), and textures are imported with ETC2 / ASTC as well as S3TC / BPTC so
both platforms get compressed textures.
