<p align="center">
  <img src="icons/Planner.png" width="160" alt="Planner: a planning tool app icon">
</p>

<h1 align="center">Planner</h1>

Planner is a simple project planning tool with working days and Gantt charts.
Vibe coded to my personal requirements, maybe it meets your personal requirements too. Mac only.

## Building

    ./build.sh --install     # ad-hoc signed development build into /Applications

## Releasing (Sparkle updates)

Planner checks `appcast.xml` on the `main` branch for updates. To cut a release, commit **and push** your changes (the release tag is made from what is on GitHub), then:

    NOTARY_PROFILE=planner ./release.sh 0.3 "What changed"
    gh release create v0.3 build/Planner-0.3.zip --title "Planner 0.3" --notes "What changed"
    git commit -am "Release 0.3" && git push

Push the updated `appcast.xml` last, so the download exists before the feed offers it. GitHub caches the feed, so an update can take about 5 minutes to appear.

This needs, in the login Keychain:

- a Developer ID Application certificate
- a notary profile named `planner` (`xcrun notarytool store-credentials planner`). Without `NOTARY_PROFILE`, notarization is skipped and Gatekeeper blocks downloaded copies.
- the Sparkle EdDSA private key under the account `planner`. The tool is in `.build/artifacts/sparkle/Sparkle/bin`: `generate_keys --account planner -x <file>` backs the key up, `-f <file>` imports it, and `-p` prints the public key, which must match `SUPublicEDKey` in `Resources/Info.plist`.

Keep a backup of the Sparkle key outside the repo. The bundle ID is `com.chrispinnock.planner`; don't change it now that releases are out.
