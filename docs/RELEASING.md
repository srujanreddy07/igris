# Publishing Igris

## Source release without a Developer ID

Version 2.0.0 can be distributed as source. Recipients build it locally with `make start`. Keep private keys, local apps, archives, notary logs, credentials, and personal screenshots out of Git. The project ignores `.build/` and `dist/`.

1. In a signed-in Mac desktop session, open a terminal in the project folder. Review `git status --short`, `git ls-files`, `git log -1 --format=fuller` and any configured remotes. Check the public author identity and artwork.
2. Run `make ci` and review the results. On an eligible Mac, also run `bash Tools/sandbox-test.sh --model` to exercise real on-device generation with synthetic data. The model-specific checks are skipped if unavailable. Use `make control` to test the separate optional target. Keep its local binary outside every public archive. To test real launches in an interactive session, `bash Tools/sandbox-test.sh --launch-calculator` and `bash Tools/sandbox-test.sh --launch-chrome` bring the named application to the front. They use simulated final transcripts. The default test suite never dispatches them. Run `bash Tools/sandbox-test.sh --silent-speech` to exercise muted macOS speech synthesis with a synthetic microphone.
3. Commit any reviewed changes. Run `make source` with a clean working tree. This archives the tracked Git commit. The resulting files are `dist/Igris-Assistant-2.0.0-source.zip` and `dist/Igris-Assistant-2.0.0-source.zip.sha256`. Verify them from `dist`.

```sh
(cd dist && shasum -a 256 -c Igris-Assistant-2.0.0-source.zip.sha256)
```

Test a fresh copy. Extract the ZIP, change to the `igris-2.0.0` directory and run `make check`. On a separate Mac, use `make start` to verify first installation. Double-check that there is no prebuilt app in the source ZIP.

### Push only when you are ready to publish

The following optional [GitHub CLI command](https://cli.github.com/manual/gh_repo_create) creates a **public** repository and publishes your local commits. Use it only from your intended clean Igris repository, while authenticated as the correct GitHub account, and only if that repository does not already exist.

```sh
gh auth status
gh repo create igris --public --source=. --remote=origin --push
```

If you prefer the web, create an empty repository named `igris` without an initial README or license. Use the URL GitHub gives you to add the correct `origin`, then run `git push -u origin main`. Check `git remote -v` first. Never force-push over someone else’s work.

After reviewing the public branch, enable private vulnerability reporting under the repository security settings. To offer a [draft release](https://cli.github.com/manual/gh_release_create) based on the exact local commit, run the following from the same clean checkout after the push. Use the version matching `Resources/Info.plist`.

```sh
gh release create v2.0.0 --draft --target "$(git rev-parse HEAD)" \
  --title "Igris 2.0.0 · Source release" \
  --notes "Build locally on macOS with Apple's free Command Line Tools. See README for make start. This release contains source code and a checksum. No notarized app is included." \
  dist/Igris-Assistant-2.0.0-source.zip \
  dist/Igris-Assistant-2.0.0-source.zip.sha256
```

Review the draft in a browser before publishing. A checksum from the same account detects corruption but cannot establish the trustworthiness of that account. Use an independent channel for a trusted checksum if needed. Never attach `.build/local`, `.build/universal`, or an app copied from your Applications folder.

## Future direct app download

A public app that can pass normal Apple distribution checks requires [Developer ID Application signing](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) and [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). The source-only workflow above needs neither. An ad hoc signature is for local use.

1. Set up your own Apple Developer Program identity with its private key in Keychain. Check `security find-identity -v -p codesigning` locally. Do not paste keys or passwords into issues, source files, chat, or build logs.
2. Confirm `xcrun --find notarytool` and `xcrun --find stapler` work. Store an interactive Keychain profile with `xcrun notarytool store-credentials igris-notary`. The build uses Apple’s tools, `jq`, `syspolicy_check` and `spctl`.
3. From a clean reviewed commit, substitute the exact display name of your signing identity. **This command sends the signed app to Apple for notarization.**

```sh
DEVELOPER_ID='Developer ID Application: Your Name (TEAMID)' \
NOTARY_PROFILE='igris-notary' \
make release
```

[The release script](../Tools/release.sh) builds from tracked source, checks the bundle, signs both CPU slices with Hardened Runtime and a secure timestamp, waits for Apple, and checks the notary log for issues. It staples and validates the ticket, evaluates Gatekeeper policy, and repeats verification on the extracted final ZIP. It stops when credentials are missing or checks fail. The script does not publish to GitHub.

A successful build produces `dist/Igris-Assistant-2.0.0-macOS/` with the ZIP, checksums and source revision. Keep raw notarization logs private. Before publishing a signed ZIP, test it after a normal browser download on a separate Mac that has never launched the app. Check [Apple’s distribution guidance](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). Verify first launch, denied permissions, opt-in voice, an ordinary single window, cancellation and the offline path. Test on actual Intel hardware before claiming tested Intel runtime support. People can still see normal download confirmation and privacy prompts.
