# Installing a build over Tailscale

`scripts/serve-ipa.sh` builds a development IPA and serves it on the tailnet as an install page: open the address on
an iPhone in Safari, tap **Install**, and iOS installs it over the air.

```sh
scripts/serve-ipa.sh                                  # build, export, serve
scripts/serve-ipa.sh --note "Senders' pictures on notifications."
scripts/serve-ipa.sh --no-build                       # serve the last build again
scripts/serve-ipa.sh --stop                           # stop serving
```

It prints the address, `https://<this Mac>.ts.net:8446`.

## What it does

1. **Archive:** a Release archive for `generic/platform=iOS` with automatic signing and `-allowProvisioningUpdates`
   (Xcode adds a new capability to the App ID by itself). It builds with `project.local.yml` while
   `scripts/local-core.sh` is on, else with `project.yml` and the released NimbraCore.
   It is given the anonymous usage counts' PostHog key (`NIMBRA_POSTHOG_KEY`, from the environment or
   `~/.config/nimbra/build.env`, as the Mac's releases), so the build counts its opens (`UsageCounts`); without it,
   it counts nothing.
2. **Export:** method `debugging` (development) for team `62TSR9B3L6`, with an over-the-air manifest whose URLs point
   at the served address. The IPA installs only on the iPhones registered on the team.
3. **Page:** `scripts/ota/index.html`, the app's icon, `Nimbra.ipa` and `manifest.plist`, in `build/ota/site`
   (gitignored). The page's line under the title is `--note`, or by default the version, branch, commit and core
   version. Its Install button is an `itms-services://` link to the manifest.
4. **Serve:** `python3 -m http.server` on `127.0.0.1:8796`, behind `tailscale serve --https=8446`. iOS installs only
   from HTTPS with a trusted certificate, which Tailscale's is; only devices on the tailnet reach it. It never takes
   over a port another service is served on (`--port` and `--local-port` pick others).
5. **Check:** the page, the manifest, the IPA and the icon answer 200 through the `https://` address, as the iPhone
   reaches them.

## Asked to "serve the build" or "serve the IPA"

Run `scripts/serve-ipa.sh` from this repo, with a `--note` that says in one sentence what the build is for when that is
known, and hand back the address it prints. Use the page as it is (`scripts/ota/index.html`): change the template only
when asked to.
