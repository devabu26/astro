<p align="center">
  <img src="https://github.com/devabu26/astro/blob/main/assets/logo.svg" alt="Astro" width="200" height="200">
</p>

<p align="center">
  <strong>A native Matrix client for Ubuntu Touch</strong><br>
  Private conversations, rich media and real-time communication, designed for the Ubuntu Touch experience.
</p>

<p align="center">
  <a href="https://github.com/devabu26/astro"><img src="https://img.shields.io/badge/platform-Ubuntu%20Touch-E95420?logo=ubuntu&logoColor=white" alt="Ubuntu Touch"></a>
  <a href="https://matrix.org/"><img src="https://img.shields.io/badge/protocol-Matrix-0DBD8B?logo=matrix&logoColor=white" alt="Matrix"></a>
  <img src="https://img.shields.io/badge/language-C%2B%2B%20%7C%20Rust%20%7C%20QML-6C8EBF" alt="C++, Rust and QML">
  <img src="https://img.shields.io/badge/license-GPL--3.0_or_later-blue" alt="GPL-3.0 or later">
  <img src="https://img.shields.io/badge/version-1.4.1%20development-orange" alt="Version 1.4.0 in development">
</p>

Astro is an open-source Matrix client built specifically for Ubuntu Touch. It combines a Qt/QML interface, a native C++ backend and a Rust-powered Matrix core. It aims to provide a capable, privacy-conscious Matrix experience that feels at home on Ubuntu Touch devices.

> **Project status:** Version 1.4.1 is under development. Messaging, end-to-end encryption, media and real-time calling are established parts of the application. Some newer features and device-specific behaviours are still being refined, so this development branch should not be treated as a stable release.

## Contents

- [Features](#features)
  - [Messaging and conversations](#messaging-and-conversations)
  - [Privacy and security](#privacy-and-security)
  - [Media and real-time communication](#media-and-real-time-communication)
  - [Interface and Ubuntu Touch integration](#interface-and-ubuntu-touch-integration)
- [Known limitations and work in progress](#known-limitations-and-work-in-progress)
- [Technology](#technology)
- [Building from source](#building-from-source)
- [Native Linux desktop build and packages](#native-linux-desktop-build-and-packages)
- [Support the projects Astro relies on](#support-the-projects-astro-relies-on)
- [Contributing](#contributing)
- [Third-party notices](#third-party-notices)
- [License](#license)

## Features

### Messaging and conversations

- Live-updating Matrix room timelines.
- Room and Space browsing.
- Message replies, editing and deletion.
- Emoji and rich message presentation.
- Unread-message and mention tracking.
- Loading and navigating older room history.
- In-room message-content search.

### Privacy and security

- Matrix end-to-end encrypted (E2EE) conversations.
- Matrix device verification and device management.
- Encrypted event and media support.
- Local application data and account settings.

### Media and real-time communication

- Image and video content in conversations.
- Image viewer with pinch-to-zoom and panning.
- Voice and video calling using Matrix real-time communication.
- Front and rear camera support.
- Camera rotation handling and video resolution controls.
- Call controls, participant presentation and encrypted-call indication.
- Screen-sharing support is under active development and testing.

### Interface and Ubuntu Touch integration

- Native Qt/QML interface designed for Ubuntu Touch.
- Theme and appearance customisation.
- Searchable settings architecture (still being finalised).
- In-app notification banners.
- Matrix-driven notification handling and push-notification integration.
- ARM64 Click packaging for Ubuntu Touch devices.

## Known limitations and work in progress

Astro is actively developed. The following areas are incomplete or continue to receive focused testing:

- Joining, leaving and editing rooms or Spaces is not yet fully supported.
- Room and contact management capabilities remain limited.
- Settings search and discovery are being finalised.
- Calling, participant rendering and screen-sharing behaviour continue to be tested across Ubuntu Touch devices.
- Timeline pagination, media playback and performance continue to be refined.

Feature availability and behaviour may vary with the Matrix homeserver, device hardware and Ubuntu Touch image.

## Technology

| Component | Technology |
| --- | --- |
| User interface | Qt 5 / QML |
| Native application backend | C++ / Qt |
| Matrix protocol implementation | Rust Matrix SDK |
| Messaging and calling protocols | Matrix / MatrixRTC |
| Target platform | Ubuntu Touch |
| Target architecture | ARM64 (AArch64) |
| Build system | Clickable / CMake |

## Building from source

These instructions build Astro for an Ubuntu Touch device. The repository's `clickable.yaml` is the authoritative source for the current build configuration.

### Requirements

- Git
- [Clickable](https://clickable-ut.dev/) **8.9.0 or newer**
- Docker or Podman configured for Clickable
- An Ubuntu Touch device with Developer Mode enabled (for installation and testing)
- ADB for USB device access

The Clickable configuration selects the Ubuntu Touch 24.04 framework and prepares the required native and Rust cross-compilation toolchain inside the build environment.

### 1. Clone the repository

To build the current development version:

```bash
git clone https://github.com/devabu26/astro.git
cd astro
git checkout devel
git pull origin devel
```

For a released version, check out the corresponding release tag instead.

### 2. Build

From the repository root:

```bash
CARGO_BUILD_JOBS=1 clickable build --arch arm64 --skip-review
```

The `CARGO_BUILD_JOBS=1` setting can help avoid build-jobserver issues in some environments. To perform a clean rebuild:

```bash
clickable clean
CARGO_BUILD_JOBS=1 clickable build --arch arm64 --skip-review
```

### 3. Connect your device

Enable Developer Mode on the Ubuntu Touch device, connect it over USB, unlock it and accept the debugging authorisation prompt if one appears.

Check that ADB can see the device:

```bash
adb devices
```

### 4. Install and launch

```bash
clickable install --arch arm64
clickable launch
```

A typical development cycle after making changes is:

```bash
CARGO_BUILD_JOBS=1 clickable build --arch arm64 --skip-review
clickable install --arch arm64
clickable launch
```

### 5. Debugging

View application logs with Clickable:

```bash
clickable logs
```

For system-level diagnostics on the device:

```bash
adb shell journalctl -b --no-pager
```

Filter for Astro messages:

```bash
adb shell "journalctl -b --no-pager | grep -i astro"
```

## Native Linux desktop build and packages

Astro also supports a native Linux desktop build. It can produce installable Debian packages and RPMs. These packages install Astro's executable, desktop launcher, QML resources and application icon into standard system locations.

Configure and build (from the repository root):

```bash
cmake -S . -B build-desktop \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr
cmake --build build-desktop --parallel
```

Create the package for the distribution you are building on:

- Debian/Ubuntu: install the packaging tools (including `dpkg-dev`), then run `cd build-desktop && cpack -G DEB`.
- Fedora/openSUSE: install the RPM build tools (including `rpm-build`), then run `cd build-desktop && cpack -G RPM`.

The package is written into `build-desktop`. Install it with the distribution's package manager (for example, `sudo apt install ./astro-*.deb` or `sudo dnf install ./astro-*.rpm`). Building each package format on its target distribution is recommended so its package manager can resolve the correct runtime dependencies. The DEB package uses `dpkg-shlibdeps` to discover linked shared-library dependencies; the RPM package uses RPM's automatic dependency generation.

## Support the projects Astro relies on

Astro is free and open source. Some features rely on organisations and independent projects that provide open infrastructure, protocols and public media collections. If you find those services useful, you can support the projects directly.

| Project | How Astro uses it | Support |
| --- | --- | --- |
| [Wikimedia Foundation](https://wikimediafoundation.org/) | Wikimedia Commons media used by GIF search. | [Donate to Wikimedia](https://wikimediafoundation.org/give/) |
| [Creative Commons](https://creativecommons.org/) | Maintains Openverse, which helps discover openly licensed media. | [Support Creative Commons](https://creativecommons.org/support/) |
| [Internet Archive](https://archive.org/) | Operates GifCities, where archived GeoCities GIFs are searchable. | [Donate to the Internet Archive](https://archive.org/donate) |
| [Matrix.org Foundation](https://matrix.org/foundation/) | Stewards the Matrix protocol used for messaging. | [Support Matrix](https://matrix.org/support/) |
| [Mastodon](https://joinmastodon.org/) | Public hashtag searches help discover GIF posts across the federated social web. | [Donate to Mastodon](https://joinmastodon.org/donate) |
| [Lemmy](https://join-lemmy.org/) | Community and post search helps discover reaction GIFs, GIFs and memes. | [Support Lemmy development](https://join-lemmy.org/donate) |
| [PieFed](https://piefed.social/) | Adds a federated community network for finding GIFs, reactions and memes. | [Donate to PieFed](https://piefed.nl/donate) |

All donations are optional and go directly to the named project or organisation. Astro does not collect, process or receive any portion of these donations. Astro is independent; listing a project does not imply sponsorship, partnership or endorsement.

Mastodon, Lemmy and PieFed servers are independently operated by their administrators. Donations to the software projects do not necessarily fund those individual servers. We do not list donation links for individual instances or community moderators because their support arrangements vary.

There is no Astro donation fund or in-app payment. You can also support Astro by contributing code, reporting issues, testing releases or improving documentation.

## Contributing

Contributions, bug reports and testing feedback are welcome. Please fork the repository and open an issue or pull request with a clear description of your work. Astro is under active development, so useful diagnostic information is especially helpful when reporting a problem:

- Ubuntu Touch device and OS version.
- Steps to reproduce the issue.
- Relevant Astro or system logs.
- Whether the issue is repeatable.

Please check the existing repository issues and discussions before opening a new report.

## Third-party notices

Astro's application source is licensed under the **GNU General Public License v3.0 or later**. Separately licensed bundled fonts and the Open English WordNet synonym data retain their own licences and copyright notices. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for attribution, source information and links to the complete notices included in `assets/`.

## License

Astro is free software released under the **GNU General Public License v3.0 or later**.

Copyright © 2026 Marc D.B. (madabu).

See the [GNU GPL v3.0](https://www.gnu.org/licenses/gpl-3.0.html) for the full license terms.
