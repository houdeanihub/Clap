# Clap

A personal Nintendo 3DS emulator app for iPhone, in the spirit of Delta.
The name comes from the sound a dual-screen handheld makes when it closes.

Clap is a small libretro frontend written in SwiftUI. The emulation itself is done by
[Azahar](https://github.com/azahar-emu/azahar) (GPL-2.0-or-later), built as a libretro core for iOS.

Clap does not include any games, firmware or keys. Use dumps of games you own.

## How the build works

GitHub Actions does everything (no Mac needed):

1. **Azahar core** – builds `azahar_libretro` for iOS and wraps it as `Azahar.framework`.
   The result is cached, so this long step only runs again when `AZAHAR_REF` changes.
2. **App** – generates the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen)
   from `project.yml`, builds it unsigned and packs `Clap.ipa`.

Download `Clap-ipa` from the finished run (Actions tab) and install it with Sideloadly or AltStore.

## Using it

- Add games with **+ Spiel**, or copy them in the Files app to *On My iPhone → Clap → Games*.
- Logs: *Clap → Logs → clap.log* – useful when something does not start.
- Save states live in *Clap → States*.

## Status

- Software renderer and CPU interpreter for now (slow but simple).
- Planned: Vulkan rendering via MoltenVK, JIT, game controllers, cheats.

## License

GPL-3.0 (see `LICENSE`). The bundled Outfit font is under the SIL Open Font License (`Clap/Resources/Outfit-OFL.txt`).
