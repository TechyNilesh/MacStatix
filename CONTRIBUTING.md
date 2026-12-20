# Contributing to MacStatix

Thanks for wanting to help. Bug reports, ideas and pull requests are all welcome.

## Reporting a bug

Open an issue and include:

- Your Mac model and chip, and your macOS version.
- What you expected and what happened instead.
- The output of `MacStatix --print` if a reading looks wrong (see the debug flags in the README).

## Making a change

1. Fork the repository and create a branch.
2. Build and run with `./build.sh install`.
3. Check your change:
   - `--print` for readings.
   - `--render <dir>` or `--snapshot <png>` for anything visual.
4. If you changed the look of the panel or the menu bar item, run `--screenshots docs` to refresh the README images.
5. Open a pull request that says what changed and why.

## Guidelines

- Keep it light. The app should stay well under 1% of one CPU core while the panel is closed. Take new readings only while the panel is open unless the menu bar needs them.
- No third-party dependencies.
- No network access and no data collection.
- Match the style of the code around your change, and comment the non-obvious parts.
