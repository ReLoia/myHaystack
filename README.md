<div align="center">
  <img alt="myHaystack Logo" src="https://raw.githubusercontent.com/ReLoia/myHaystack/refs/heads/master/assets/myhaystack-icon.png" width="241">
  <h1>myHaystack</h1>
</div>

<div align="center">

_A remake of Macless Haystack (originally OpenHaystack) Mobile App._

</div>

> [!WARNING]  
> This project is not affiliated with Apple Inc. in any way

## What

- Import tags from JSON or add a private key manually.
- View tags on OpenStreetMap, CARTO or Stadia Maps.
- Browse saved locations by day. If your server supports history, you can also
  configure automatic collection and quiet hours in Settings.
- On Android, select a tag to see its Bluetooth signal. Enable a left-behind
  alert in the tag's settings to get notified when the signal disappears or
  stays weak.

## Shared auto-fetch

Add your history token in Settings, then open a tag’s **Collection status**.
If Home Assistant already collects reports for that key, the app uses the
same history. With backend migration `0006`, you can choose 15, 30 or 60
minutes per tag or use the server default. Changes apply to everyone using
that tag on the server.

In History, tap **Show individual sightings** to see each observation in
local time. On busy days the map shows a sample of the points. Tap any
timeline entry to locate it on the map.

## Android releases

Download `app-release.apk` from [Releases](https://github.com/ReLoia/myHaystack/releases)
for the universal build. Smaller APKs are available for individual CPU architectures.

Pull requests to `master` run static analysis and build a debug APK. Only version tags trigger release signing.

Before the first signed release, configure these [repository secrets](https://github.com/ReLoia/myHaystack/settings/secrets/actions)
using the keystore that signs your existing installs.

| Secret | Value |
| --- | --- |
| `KEYSTORE_BASE64` | Base64-encoded keystore file |
| `KEYSTORE_PASSWORD` | Keystore password |
| `KEY_ALIAS` | Signing key alias |
| `KEY_PASSWORD` | Signing key password |

Update the version and build number in `pubspec.yaml`, then push a matching
`v*` tag, for example `v2026.4.2`. The [workflow](.github/workflows/build-apk.yaml)
builds and verifies the four APKs, then attaches them to the GitHub release.
If the release doesn't exist, the workflow creates it with generated notes.
Missing signing credentials stop the release.

## Why

I've always loved the work done by the authors of OpenHaystack and MaclessHaystack but I've always
hated the UI of the mobile app.  
After searching for a while I couldn't find a fork or derivate of them that remade the mobile
application (with support to a selfhosted macless-haystack server) so I decided to make one myself.

#### [OpenTagViewer](https://github.com/parawanderer/OpenTagViewer/)

The only derivate of FindMy with a wonderful UI I could find
is [parawanderer/OpenTagViewer](https://github.com/parawanderer/OpenTagViewer/) but it doesn't
support MaclessHaystack.

_I initially wanted to make a fork of them and then PR to them but I wasn't even able to run locally
the app.    
But I decided to give this project a try to learn how to make Flutter apps since I've only got
experience with Kotlin and Android right now._

## Architecture

The Flutter app uses a feature-first layout with Riverpod and MVVM.
`lib/main.dart` initializes dependencies and `lib/app/` assembles the app.

- `features/tracking/domain/` defines tag and location entities, the repository
  contract and the use cases for adding, deleting and syncing tags.
- `features/tracking/data/` implements the repository with Drift and contains
  the tracking services. `features/tracking/providers/` wires them together.
- `features/find_my/` and `features/map/` each observe the repository's
  item stream. Importing tags triggers a sync even when the map is closed.
- `features/preferences/application/` exposes reactive settings used across
  screens. Common infrastructure lives in `core/` and reusable UI in `shared/`.

After a fresh checkout, generate the Drift code before running the tests.

```sh
flutter pub get
dart run build_runner build
flutter test
```

## Credits

- [dchristl/MaclessHaystack](https://github.com/dchristl/macless-haystack)
  and [seemoo-lab/OpenHaystack](https://github.com/seemoo-lab/openhaystack) - the original projects,
  without them this project wouldn't exist.

- [parawanderer/OpenTagViewer](https://github.com/parawanderer/OpenTagViewer/)  - they are the
  reason I made this app, their UI is wonderful and I wanted to make it compatible with Macless
  Haystack. So I will be taking a lot of inspiration for my flutter widgets.

- [malmeloo/FindMy.py](https://github.com/malmeloo/FindMy.py)  - the reference for the project icon

### Tools used

- [Blockbench](https://web.blockbench.net/) - to make the FindMy.py inspired project icon (I don't
  what did they use but Blockbench really worked well even though I'm not a good artist at all ahah)

- [Icon Kitchen](https://icon.kitchen/) - to generate the assets for android and iOS
