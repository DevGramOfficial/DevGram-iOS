# DevGram for iOS

DevGram is an unofficial Telegram client for iPhone and iPad. This development tree starts with [Telegram iOS 13.5 at 4334a025](https://github.com/TelegramMessenger/Telegram-iOS/tree/4334a025cfdfcbf10ed5d98d5f07914797e7c19f). It tracks the upstream submodule revisions. The import omits upstream deployment workflows and sample signing identities.

[Build DevGram](https://github.com/DevGramOfficial/DevGram-iOS/actions/workflows/build.yml) · [Settings tests and previews](https://github.com/DevGramOfficial/DevGram-iOS/actions/workflows/preview.yml)

<details>
<summary>Как попробовать DevGram на русском</summary>

Если на первом экране есть **Start Messaging**, нажмите эту кнопку для входа в Telegram по номеру телефона. После входа откройте **Настройки → DevGram**.

Если видите **«Посмотреть DevGram»**, у вас архив без настроек Telegram API. В нём можно открыть мастерскую, добавить работу в избранное и подобрать цвета карточки. Изменения хранятся на устройстве.

Для входа в сборке из GitHub Actions разработчик может [добавить параметры своего приложения локально](#configure-telegram-sign-in) до подписи. Пересобирать клиент для этого не нужно. Установка на iPhone и iPad требует подписи и профиля Apple.

</details>

## Welcome and settings

<p>
  <img src="DevGram/Tests/Previews/welcome.png" width="23%" alt="DevGram welcome screen with the Explore DevGram button">
  <img src="DevGram/Tests/Previews/light.png" width="23%" alt="DevGram settings in light appearance">
  <img src="DevGram/Tests/Previews/dark.png" width="23%" alt="DevGram settings in dark appearance">
  <img src="DevGram/Tests/Previews/editor.png" width="23%" alt="The card gradient editor">
</p>

The first screenshot shows the full client on a clean iPhone simulator. The remaining screenshots show the isolated settings target with a fictional account.

## What works in the DevGram module

On the public test builds, tap **Explore DevGram** on the welcome screen. Open the Workshop, save a favorite or change the card colors without entering a phone number. This preview keeps its own preferences and hides the personal badge lookup. The button and preview use Russian or English according to the device language.

On a build configured for Telegram sign-in, open **Settings → DevGram** in either settings layout. Labels follow the Telegram language, with Russian and English available.

- Browse public profile and frame designs from the DevGram Workshop. Search by title or author and filter by scope and ranking.
- Inspect previews and save favorites per account on the device. Try a design’s two banner colors or enter your own HEX colors. This changes the card in the DevGram settings section only.
- Check your badge against the public DevGram list. The comparison uses the current Telegram ID locally.

The module reads the public API when you open the relevant screens. It does not publish profile changes, upload files, transfer badges or sync favorites. The preview target uses a fictional account and needs no Telegram session.

## Video messages

On iOS 17 and later, single front-camera recordings can prefer a format compatible with [system gesture reactions](https://developer.apple.com/documentation/avfoundation/avcapturedevice/reactioneffectgesturesenabled) when they are enabled in Control Center. This preserves the resolution and frame rate selected for recording. Dual-camera recording uses the original format selection. Verifying the recorded effects requires a supported physical device.

## Build on Apple Silicon

Use the Xcode version pinned in [versions.json](versions.json). The simulator target supports iOS 15 and later.

```sh
git clone --recursive -j6 https://github.com/DevGramOfficial/DevGram-iOS.git
cd DevGram-iOS
DevGram/ci/build-simulator.sh
```

A successful build writes `build/devgram/DevGram-simulator-arm64.zip`. Unzip it and install the enclosed app on a booted Apple Silicon simulator with `xcrun simctl install booted Telegram.app`. GitHub Actions uses the same script. It checks the bundle name, identifier and target platform before uploading the zip.

For a local build with sign-in, copy [simulator.json](DevGram/ci/simulator.json) outside this checkout, supply [your own Telegram application credentials](https://core.telegram.org/api/obtaining_api_id), then pass the path using `DEVGRAM_CONFIGURATION`. Keep the DevGram bundle identifier. You can also configure a compatible GitHub build locally as described below.

### Device archive

Choose **Run workflow → unsigned-device** under [DevGram iOS](https://github.com/DevGramOfficial/DevGram-iOS/actions/workflows/build.yml), or run `DevGram/ci/build-client.sh unsigned-device` locally. This builds a debug archive for arm64 iPhone and iPad hardware. The workflow checks the Mach-O platform, architecture, bundle name and identifier before uploading `DevGram-unsigned-arm64.ipa`.

Both targets omit extensions and use the app's own container and private keychain group. GitHub builds use a preview configuration. Only the simulator target runs the launch check.

### Configure Telegram sign-in

Download a standalone build from the [build workflow](https://github.com/DevGramOfficial/DevGram-iOS/actions/workflows/build.yml) and unzip the outer GitHub download. Use a private JSON file containing your application's `api_id` and `api_hash`, or the DevGram application's Gradle properties file with `APP_ID` and `APP_HASH`. No phone number, login code or Telegram session belongs in this file.

Run the following command on your own computer, before signing, with the paths to the original IPA and your local configuration.

```sh
python3 DevGram/ci/configure_client.py DevGram-unsigned-arm64.ipa DevGram-configured.ipa \
  --configuration "$HOME/DevGram.local.json"
```

The tool checks the bundle and creates a new archive containing the two application parameters. It rejects old preview builds, already configured device archives and signed IPAs. **Keep the configured archive private.** Anyone with the file can read the application parameters. Sign the app and its frameworks with your Apple identity and use a provisioning profile for the device. Open **Start Messaging** for Telegram's standard sign-in flow.

For a simulator use the same command with `DevGram-simulator-arm64.zip` and `DevGram-configured-simulator.zip`. Unzip it, run `codesign --force --sign - --preserve-metadata=entitlements,identifier Telegram.app` on your Mac, then install it on the simulator.

## Run the checks separately

The settings workflow compiles the model tests and a small simulator host using the same UI sources as the client. This lets you inspect light and dark appearance and the editor without signing in. The preview artifact runs independently of the full Telegram build.

To check an existing simulator build, use **DevGram settings checks → Run workflow** and enter its completed `main` run ID in `test_run`. The check opens the editor on an iPhone and iPad simulator, saves a palette, relaunches the app, verifies both HEX values and opens the Workshop. Screenshots and recordings are available in the walkthrough artifact. The full client check also exercises the public welcome button and dismissal of the settings sheet.

Select **sign-in** for a full client simulator build to check the native country and phone fields with synthetic application settings. The test stops before entering a number or requesting a login code. Run `python3 DevGram/Tests/test_configuration.py` to check archive handling and, on macOS, the native configuration loader.

```sh
swiftc -parse-as-library -swift-version 5 \
  submodules/SettingsUI/Sources/DevGram/DGModel.swift \
  submodules/TelegramUI/Components/Settings/SettingsModel/Sources/SettingsRows.swift \
  DevGram/Tests/ModelTests.swift -o /tmp/devgram-model-tests
/tmp/devgram-model-tests
```

Append `--live` to check the public workshop and its preview images. The default tests run offline.

---

<details>
<summary>Original build instructions from Telegram iOS</summary>

# Telegram iOS Source Code Compilation Guide

We welcome all developers to use our API and source code to create applications on our platform.
There are several things we require from **all developers** for the moment.

# Creating your Telegram Application

1. [**Obtain your own api_id**](https://core.telegram.org/api/obtaining_api_id) for your application.
2. Please **do not** use the name Telegram for your app — or make sure your users understand that it is unofficial.
3. Kindly **do not** use our standard logo (white paper plane in a blue circle) as your app's logo.
3. Please study our [**security guidelines**](https://core.telegram.org/mtproto/security_guidelines) and take good care of your users' data and privacy.
4. Please remember to publish **your** code too in order to comply with the licences.

# Quick Compilation Guide

## Get the Code

```
git clone --recursive -j8 https://github.com/TelegramMessenger/Telegram-iOS.git
```

## Setup Xcode

Install Xcode (directly from https://developer.apple.com/download/applications or using the App Store).

## Adjust Configuration

1. Generate a random identifier:
```
openssl rand -hex 8
```
2. Create a new Xcode project. Use `Telegram` as the Product Name. Use `org.{identifier from step 1}` as the Organization Identifier.
3. Open `Keychain Access` and navigate to `Certificates`. Locate `Apple Development: your@email.address (XXXXXXXXXX)` and double tap the certificate. Under `Details`, locate `Organizational Unit`. This is the Team ID.
4. Edit `build-system/template_minimal_development_configuration.json`. Use data from the previous steps.

## Generate an Xcode project

```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=build-system/template_minimal_development_configuration.json \
    --xcodeManagedCodesigning
```

# Advanced Compilation Guide

## Xcode

1. Copy and edit `build-system/appstore-configuration.json`.
2. Copy `build-system/fake-codesigning`. Create and download provisioning profiles, using the `profiles` folder as a reference for the entitlements.
3. Generate an Xcode project:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=configuration_from_step_1.json \
    --codesigningInformationPath=directory_from_step_2
```

## IPA

1. Repeat the steps from the previous section. Use distribution provisioning profiles.
2. Run:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    build \
    --configurationPath=...see previous section... \
    --codesigningInformationPath=...see previous section... \
    --buildNumber=100001 \
    --configuration=release_arm64
```

# FAQ

## Xcode is stuck at "build-request.json not updated yet"

Occasionally, you might observe the following message in your build log:
```
"/Users/xxx/Library/Developer/Xcode/DerivedData/Telegram-xxx/Build/Intermediates.noindex/XCBuildData/xxx.xcbuilddata/build-request.json" not updated yet, waiting...
```

Should this occur, simply cancel the ongoing build and initiate a new one.

## Telegram_xcodeproj: no such package 

Following a system restart, the auto-generated Xcode project might encounter a build failure accompanied by this error:
```
ERROR: Skipping '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj:Telegram_xcodeproj': no such package '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj': BUILD file not found in directory 'generator/Telegram/Telegram_xcodeproj' of external repository @rules_xcodeproj_generated. Add a BUILD file to a directory to mark it as a package.
```

If you encounter this issue, re-run the project generation steps in the README.


# Tips

## Codesigning is not required for simulator-only builds

Add `--disableProvisioningProfiles`:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=path-to-configuration.json \
    --codesigningInformationPath=path-to-provisioning-data \
    --disableProvisioningProfiles
```

## Versions

Each release is built using a specific Xcode version (see `versions.json`). The helper script checks the versions of the installed software and reports an error if they don't match the ones specified in `versions.json`. It is possible to bypass these checks:

```
python3 build-system/Make/Make.py --overrideXcodeVersion build ... # Don't check the version of Xcode
```

</details>
