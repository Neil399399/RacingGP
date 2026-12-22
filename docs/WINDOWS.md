# Windows build

`RacingGP-<version>-Windows.exe` is the whole game in one file for 64-bit Windows 10 / 11. There is
nothing to install and Godot is not needed: download it, put it anywhere and double-click it.

## Getting the file

- **A release**: the `.exe` is attached to the [GitHub Release](https://github.com/Neil399399/RacingGP/releases)
  next to the macOS and iPad files.
- **A merge to `master`, or a manual run** (Actions → *Windows build* → *Run workflow*): open the
  finished run and download the `RacingGP-<version>-windows` artifact (a zip containing the `.exe`).
  A merged pull request whose last commit already passed this workflow is not built again; its file is
  under the pull request's own run.

To add the `.exe` to a release that already exists, start a manual run and enter its tag (for example
`v0.1.0`) as *release_tag*.

## First launch

The `.exe` is not code-signed, so Windows SmartScreen may show "Windows protected your PC". Click
**More info → Run anyway**.

A graphics card with a current Vulkan or Direct3D 12 driver is required (Forward+ renderer).
Settings, lap records and wheel profiles are kept in `%APPDATA%\Godot\app_userdata\RacingGP\`, shared
with runs from the Godot editor, so they survive replacing the `.exe` with a newer version.

## Building it yourself

In Godot 4.8 with the export templates installed: **Project → Export → Windows → Export Project**, or

```
godot --headless --export-release "Windows" build/windows/RacingGP.exe
```

The build runs on a GitHub Windows runner (`.github/workflows/windows-build.yml`) and starts the
exported `.exe` once without a window before publishing it.
