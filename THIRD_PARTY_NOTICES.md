# Third-party notices

Astro's application source code is licensed under the GNU General Public License,
version 3 or (at your option) any later version. The licences below apply to
separately licensed data and font assets bundled with Astro; they do not change
the licence of Astro's own source code.

## Open English WordNet

Astro includes a small, curated and modified subset of lexical synonym mappings
from the Open English WordNet 2025 edition. The subset is used to expand GIF
search terms. It is not the complete WordNet database.

- Project: [Open English WordNet](https://github.com/globalwordnet/english-wordnet/tree/2025-edition)
- Licence: [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/)
- Attribution and upstream copyright/disclaimer notice: [OEWN attribution file](https://github.com/devabu26/astro/blob/devel/assets/licenses/OEWN.txt) and [upstream WNDB licence notice](https://github.com/devabu26/astro/blob/devel/assets/licenses/WNDB_License.txt)

The upstream notice identifies Open English WordNet 2023 copyright and includes
the WordNet 3.1 copyright notice for Princeton University (2011). Those notices
are retained in the accompanying licence file. The synonym data has been
filtered and transformed for Astro; no endorsement by the upstream projects
is implied.

## NSFW image-classification model

Astro bundles the Yahoo OpenNSFW ResNet-50 model in ONNX format for local
image classification. The model is downloaded from the immutable
[opennsfw-onnx model-v1 release](https://github.com/gawryco/opennsfw-onnx/releases/tag/model-v1)
during the build and its SHA-256 is verified before packaging.

- File: `assets/models/open-nsfw.onnx`
- Upstream: [Yahoo open_nsfw](https://github.com/yahoo/open_nsfw), distributed
  in ONNX form by [gawryco/opennsfw-onnx](https://github.com/gawryco/opennsfw-onnx)
- Model copyright: Copyright (c) 2016 Yahoo Inc.
- Licence: BSD 2-Clause; complete notice:
  [assets/licenses/open_nsfw-BSD-2-Clause.txt](assets/licenses/open_nsfw-BSD-2-Clause.txt)
- SHA-256:
  `864bb37bf8863564b87eb330ab8c785a79a773f4e7c43cb96db52ed8611305fa`
- Size: 23,590,724 bytes (approximately 22.5 MiB)

The model weights are redistributed unmodified. Astro's build fails if the
download fails or the checksum differs; users do not need network access to
obtain the model after installing the application. Astro bundles the ONNX Runtime 1.32.0 CPU shared library for Linux AArch64
(Ubuntu Touch) and x86-64 (desktop). The exact upstream release archives are
pinned by SHA-256 in CMakeLists.txt and verified before extraction. The runtime
is installed beside AstroBackend and loaded through the plugin's relative
runtime search path. Microsoft's complete upstream third-party notices are
shipped in `assets/licenses/onnxruntime-ThirdPartyNotices.txt`; the runtime's
MIT licence is included in `assets/licenses/onnxruntime-LICENSE.txt`.

## Bundled fonts

Each font remains separately licensed. Its complete licence text is included
alongside the font resources in the repository and application package.

| Font | Copyright / authors | Licence | Included notice |
| --- | --- | --- | --- |
| [Tinos](https://github.com/googlefonts/tinos) | The Tinos Project Authors, 2026 | SIL Open Font License 1.1 | [OFL.txt](https://github.com/devabu26/astro/blob/devel/assets/fonts/tinos/OFL.txt) |
| [Pixelify Sans](https://github.com/eifetx/Pixelify-Sans) | The Pixelify Sans Project Authors, 2021 | SIL Open Font License 1.1 | [OFL.txt](https://github.com/devabu26/astro/blob/devel/assets/fonts/pixelify-sans/OFL.txt) |
| [Grenze Gotisch](https://github.com/Omnibus-Type/Grenze-Gotisch) | The Grenze Gotisch Project Authors, 2020 | SIL Open Font License 1.1 | [OFL.txt](https://github.com/devabu26/astro/blob/devel/assets/fonts/grenze-gotisch/OFL.txt) |
| [Mountains of Christmas](https://github.com/google/fonts/tree/main/apache/mountainsofchristmas) | Crystal Kluge, Tart Workshop / Font Diner, Inc., 2010–2011 | Apache License 2.0 | [LICENSE.txt](https://github.com/devabu26/astro/blob/devel/assets/fonts/mountains-of-christmas/LICENSE.txt) |
| [Noto Color Emoji](https://github.com/googlefonts/noto-emoji) | Google LLC, 2013 | SIL Open Font License 1.1 | [OFL.txt](https://github.com/devabu26/astro/blob/devel/assets/noto-color-emoji/OFL.txt) |

## Media discovered through online services

GIF and media search can return material from Wikimedia Commons, Openverse,
Internet Archive GifCities, Mastodon-compatible servers, Lemmy and PieFed.
Those services are discovery sources, not blanket licences for the media they
index or host. Rights and reuse conditions are determined by the individual
creator, uploader, file or post. Astro displays available attribution and
licence information where supplied; a missing licence label does not mean
that a work is free to reuse. Check the original source and its terms before
redistributing media.

Astro is an independent project. References to third-party projects and
services do not imply sponsorship, partnership or endorsement.

The complete licence texts are also shipped with Astro under the corresponding
`assets/` directories. The Rust software dependency inventory is generated
from the locked dependency graph by running
`python3 scripts/generate-third-party-software.py`; review its output and resolve
unknown licence declarations before release. The native Qt, GLib, Mir and
Ubuntu Touch framework dependencies are supplied by the build/runtime platform
and must be checked against the exact target image or distribution package
metadata. They are not relicensed or bundled as independent Astro assets. The local MP4/GIFV frame decoder also links against the platform-provided FFmpeg libraries (libavformat, libavcodec, libavutil and libswscale); these are not bundled by Astro. Their exact build configuration, enabled codecs and licence metadata are determined by the target distribution packages. The decoder uses FFmpeg only to read downloaded media locally and extract bounded representative frames; no media is sent to an external classification service.

## Updating these notices

When adding or replacing bundled third-party data, fonts or other assets,
include the upstream copyright and licence notices, record the source and
version, and update this document and the About page's Third-party notices.
