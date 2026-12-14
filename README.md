# Clap

A personal Nintendo 3DS emulator app for iPhone, in the spirit of Delta.
The name comes from the sound a dual-screen handheld makes when it closes.

Clap is a SwiftUI app on top of the runtime that [Manic EMU](https://github.com/Manic-EMU/ManicEMU) uses:

- **Libretro.framework** – Manic EMU's RetroArch fork ([Daiuno/RetroArch](https://github.com/Daiuno/RetroArch), GPL-3.0),
  built in CI from `ci/libretro.yml`. It provides Vulkan rendering through MoltenVK, audio, save states,
  fast forward and JIT handling.
- **azahar.libretro.framework** – the [Azahar](https://github.com/azahar-emu/azahar) 3DS core as shipped by Manic EMU (AGPL-3.0).

Clap does not include any games, firmware or keys. Use dumps of games you own.

## How the build works

GitHub Actions does everything (no Mac needed):

1. **Libretro** – builds `Libretro.framework` from the pinned RetroArch fork commit (`RA_SHA`), cached.
2. **Core** – takes `azahar.libretro.framework` and its default options from the pinned Manic EMU commit (`MANIC_SHA`), cached.
3. **App** – generates the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen)
   from `project.yml`, builds it unsigned and packs `Clap.ipa`.

Download `Clap-ipa` from the finished run (Actions tab) and install it with Sideloadly or AltStore.

## Using it

- Add games with **+ Spiel**, or copy them in the Files app to *On My iPhone → Clap → Games*.
- Game saves live in *Clap → 3DS*.
- Save states live in *Clap → States*.

## Status

- Version 0.2: Vulkan rendering, fast interpreter. JIT is used automatically when the app was started with a debugger (StikDebug).
- Planned: JIT on iOS 26+ devices, game controllers, cheats.

## License

GPL-3.0 (see `LICENSE`). Because the bundled Azahar core and parts of the runtime come from Manic EMU (AGPL-3.0),
builds that include them are distributed under the AGPL-3.0. The bundled Outfit font is under the SIL Open Font License (`Clap/Resources/Outfit-OFL.txt`).
