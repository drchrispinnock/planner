<p align="center">
  <img src="icons/Planner.png" width="160" alt="Planner: a planning tool app icon">
</p>

<h1 align="center">Planner</h1>

Planner is a simple project planning tool with working days and Gantt charts.
Vibe coded to my personal requirements, maybe it meets your personal requirements too. Mac only.

## Building

    ./build.sh --install     # ad-hoc signed development build into /Applications

## Releasing (Sparkle updates)

Planner checks `appcast.xml` on the `main` branch for updates. To cut a release, commit your changes, then:

    ./release.sh 0.2 "What changed"     # NOTARY_PROFILE=<profile> to notarize as well
    gh release create v0.2 build/Planner-0.2.zip --title "Planner 0.2" --notes "What changed"
    git commit -am "Release 0.2" && git push

Updates are signed with the Sparkle EdDSA key in the login Keychain under the account `planner` (`generate_keys --account planner -x <file>` to back it up).
