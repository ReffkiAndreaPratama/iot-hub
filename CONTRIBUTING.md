# Contributing

Thanks for wanting to improve IOT Hub. This project is intentionally small and
dependency-free, so contributions of any size are welcome.

## Setup

1. Fork and clone the repo.
2. Use Windows 10/11 with Windows PowerShell 5.1+ (PowerShell 7 works too for most scripts).
3. Run the hub:

   ```powershell
   .\Start-IotHub.ps1 -NoBrowser
   ```

4. Run the self test before and after your changes:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\Test-IotHub.ps1
   ```

## What to work on

- Open issues labeled `good first issue` or `help wanted`.
- Bug reports should include Windows version, PowerShell version (`$PSVersionTable`),
  what you expected, what happened, and the console output.
- For larger features, open an issue first so we can agree on the design.

## Style

- Keep the zero-dependency rule: no Node, Python, npm, or external modules.
- Follow the existing structure: HTTP plumbing in `server/HttpServer.ps1`, endpoints in
  `Routes.ps1`, the rule engine in `Rules.ps1`, persistence in `Store.ps1`, UI in `public/`.
- Prefer clear names over comments; explain *why* when something is non-obvious.
- The UI currently ships in Indonesian; English strings should go through a future
  i18n layer instead of being hard-coded.

## Pull requests

- One topic per PR, with a short description of the problem and the fix.
- Update `README.md` / `README.id.md` and `CHANGELOG.md` when behavior or options change.
- Make sure `Test-IotHub.ps1` passes (CI runs it on Windows).
- Screenshots are welcome for UI changes.

## Commit messages

Short imperative summary, e.g. `Fix sensor history cap` or `Add MQTT bridge`.
Details go in the body if needed.

By contributing you agree that your work is licensed under the MIT license.
