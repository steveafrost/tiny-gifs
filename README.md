# #tiny-gifs

A complete iOS 17+ starter product for #tiny-gifs: a SwiftUI containing app, a Messages GIF picker as the primary sharing path, and an optional privacy-first custom keyboard for supported chat apps. It also includes the React + Vite product site. The approved visual references are [the website concept](docs/design/accepted-concept.png) and [the native product concept](docs/design/native-product-concept.png).

## Local development

```bash
npm install
npm run dev
```

Run `npm run lint` and `npm run build` before handing off a change.

The production build writes browser assets to `dist/client`, prepares the Sites worker entrypoint at `dist/server/index.js`, and copies `.openai/hosting.json` into the deployable output. The worker delegates static files to the platform asset binding and falls back to `index.html` for client-side routes.

## Install destination

The CTA reads `VITE_INSTALL_URL` at build time; it does not contain a hard-coded App Store or TestFlight link. Configure a real destination locally with:

```bash
VITE_INSTALL_URL="https://example.com/your-real-invite" npm run dev
```

Production builds require `VITE_INSTALL_URL` to be a valid https URL and reject TestFlight beta links. Point it at the public App Store listing, for example:

```bash
VITE_INSTALL_URL="https://apps.apple.com/us/app/tiny-gifs/id6789700899" npm run build:production
```

When this value is absent or invalid, the CTA opens an accessible sheet that explains the genuine iPhone-app install flow: use the bundled Messages GIF picker first, then optionally add the keyboard for the cross-app copy-and-paste path.

## iOS product

Open [ios/TinyGIFs.xcodeproj](ios/TinyGIFs.xcodeproj) in Xcode 26.5. The `TinyGIFs` scheme includes these targets:

- `TinyGIFs` — iOS 17+ SwiftUI containing app that exists to install and explain the custom keyboard. It clearly distinguishes keyboard KLIPY search from the companion app and explains Full Access.
- `messages` — custom Messages app-drawer GIF picker. It browses and searches KLIPY, normalizes the selected animation to a 288×288 `MSSticker`, and requests direct sending through Apple’s API. On the current device test, Messages stages the GIF in the compose field and requires Send; automatic delivery remains unresolved.
- `TinyGIFsKeyboard` — `UIInputViewController` with letter, number, and symbol layers; shift, delete, space, return, next-keyboard/globe action; bundled fallback reactions; and Full Access KLIPY search + GIF pasteboard copying.
- `TinyGIFsTests` — catalog, media budget/dimension, and keyboard Full Access decision tests.

To compile without signing, select an installed iPhone Simulator destination in Xcode or run:

```bash
xcodebuild \
  -project ios/TinyGIFs.xcodeproj \
  -scheme TinyGIFs \
  -destination 'platform=iOS Simulator,name=<available iPhone>' \
  -derivedDataPath /tmp/tiny-gifs-derived \
  CODE_SIGNING_ALLOWED=NO \
  test
```

If no simulator runtime is installed, build the project in Xcode after installing an iOS 17-or-newer runtime; no external account is required for that local validation.

## Full GIF library and starter assets

KLIPY provides the full searchable GIF library in the Messages extension, keyboard, and website explorer. The companion app is intentionally an installer, not another GIF browser. Create an API key in the [KLIPY developer portal](https://docs.klipy.com/), then configure it in Xcode's `KLIPY_API_KEY` build setting for every native target. For the website, set `KLIPY_API_KEY` as a server secret in its deployment environment. The browser calls `/api/gifs`; the server sends requests to KLIPY without placing the key in browser assets. The product visibly attributes search results as `Powered By KLIPY`.

The keyboard only performs KLIPY search or media download with Full Access. Without it, text input and bundled reactions are still available.

### TestFlight release

The KLIPY key can be supplied through `KLIPY_API_KEY` or stored in the macOS Keychain as `tiny-gifs-klipy-api-key`; it is never committed. Testing keys are limited to 100 API calls per hour; request production access in the KLIPY Partner Panel. The preflight validates access, not the key's pricing tier. Run it before archiving. Compact sharing is gated until KLIPY grants written approval for local media resizing/caching. The script supports `KLIPY_INTERNAL_TESTING=YES` for internal-only TestFlight; `KLIPY_REVIEW_PENDING=YES` is timing metadata only and does not enable media processing. Archive/upload is blocked unless written approval or internal-only testing is set; neither mode grants approval. See [integration requirements](docs/klipy-integration.md).

```bash
scripts/test-release-testflight.sh
scripts/release-testflight.sh <next-build-number> --upload
```

The release script validates the key against KLIPY, injects it only through a private temporary build configuration, and verifies that the containing app plus both embedded extensions have the requested build number and a resolved key before upload. `--upload` exports the IPA locally and sends it with the `asc` CLI (`asc auth login` once, plus the app ID in `APP_STORE_CONNECT_APP_ID`, default `6789700899`), because Xcode's own upload step needs a developer account signed in to Xcode. Archiving and export sign with the App Store Connect API key from `APP_STORE_CONNECT_KEY_ID`/`APP_STORE_CONNECT_ISSUER_ID`, falling back to the active `asc auth` account when those are unset. Because KLIPY search runs from the iOS client, its API key is embedded in the shipped app; protect it with KLIPY's applicable app/domain restrictions and rotate it if it is abused.

The eight owned starter reactions are `lol`, `nope`, `omg`, `brb`, `perfect`, `yes`, `yikes`, and `tiny clap`. Their deterministic vector sources live in `ios/Shared/ArtworkSources`; matching 300×300 PNG and GIF exports live in `ios/Shared/Resources/GIFs` and are included in the native targets. The test suite enforces the 500 KB per-file cap and PNG dimensions.

The checked-in GIFs are deliberately static fallback exports because this repository has no reproducible animation encoder. That limitation and the source asset provenance are documented in [docs/validation/gif-assets.md](docs/validation/gif-assets.md).

## Physical-device verification still required

The completed simulator evidence and remaining release checks are also recorded in [docs/validation/native-verification.md](docs/validation/native-verification.md).

- Open the #tiny-gifs Messages app-drawer extension and select a GIF, and check whether it reaches the compose field or sends directly. Tap Messages Send when staged. Confirm animation timing and endings, and verify failed selections show a useful error.
- Add the keyboard from Settings and confirm typing, delete, space, return, and globe behavior in a normal text field.
- Configure a production KLIPY key and confirm that search returns results in the Messages extension, keyboard, and website; confirm the required KLIPY attribution is visible.
- Confirm that enabling Full Access allows KLIPY and local GIF pasteboard copy and that the copy feedback is clear; without Full Access, typing and bundled reactions must remain usable.
- Test actual GIF footprint in Messages and at least two supported third-party chat apps. Receiving apps control final attachment rendering, so emoji-scale is a target rather than a universal fixed-size claim.
- Verify custom-keyboard fallback behavior in secure fields and apps that reject third-party keyboards.

## Notes

The starter reaction artwork is original and repo-owned. KLIPY supplies the optional full-library search and media downloads; #tiny-gifs has no analytics SDK or user account system.
