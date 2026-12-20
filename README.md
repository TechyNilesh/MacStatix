<p align="center">
  <img src="icon/icon_1024.png" width="128" alt="MacStatix icon">
</p>

<h1 align="center">MacStatix</h1>

<p align="center">A lightweight, native menu bar monitor for macOS that shows CPU, memory and disk at a glance, with a detail panel one click away.</p>

<p align="center">
  <img src="docs/menubar.png" width="570" alt="The three menu bar styles: Icons, Horizontal and Vertical">
</p>

<p align="center">
  <img src="docs/panel.png" width="320" alt="The MacStatix panel">
  &nbsp;&nbsp;
  <img src="docs/settings.png" width="320" alt="MacStatix settings">
</p>

## What it shows

**In the menu bar**

- CPU, memory and disk usage as percentages. GPU can be added.
- Three styles: Icons, Horizontal (names above values) and Vertical (stacked lines, the narrowest).
- A value turns red when it reaches the alert level. The default is 80%, and you can change it.

**In the panel (click the menu bar item)**

- Ring gauges for CPU, GPU, RAM and disk.
- CPU temperature, battery level and uptime.
- A bar for every CPU core, with efficiency and performance cores in different colours.
- Memory split into app, wired and compressed, plus memory pressure and swap.
- Free and total disk space.
- The five apps using the most memory, with their CPU use. Helper processes are counted with their app.
- Your Mac's model, chip, memory and macOS version.

Right-click the menu bar item for a short menu with Quit.

## Install

1. Download `MacStatix-<version>.dmg` from the [latest release](../../releases/latest).
2. Open it and drag **MacStatix** to **Applications**.
3. Open MacStatix from Applications.

MacStatix is not signed with an Apple Developer ID, so macOS blocks it the first time. To allow it:

- Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the MacStatix message.
- Or run this once in Terminal:

  ```sh
  xattr -dr com.apple.quarantine /Applications/MacStatix.app
  ```

To start it with your Mac, open the panel, click the gear, and turn on **Start at login**.

## Requirements

- macOS 13 (Ventura) or later.
- Apple silicon or Intel. The app is built for both, but it has only been tested on Apple silicon.
- CPU temperature is read from sensors that only Apple silicon Macs expose. On other Macs it shows "–".

## Build from source

You need Xcode (or its command line tools with a macOS SDK). There are no other dependencies.

```sh
git clone https://github.com/TechyNilesh/MacStatix.git
cd MacStatix
./build.sh            # builds build/MacStatix.app
./build.sh install    # builds, then copies it to /Applications
./build.sh dmg        # builds, then packages dist/MacStatix-<version>.dmg
```

## How it works

MacStatix is one small AppKit and SwiftUI app with no third-party code.

| File | What it does |
|---|---|
| `main.swift` | The app: menu bar item, timer, panel, and the debug flags |
| `Sampler.swift` | Reads CPU, memory, disk, GPU, battery and per-app usage from the system |
| `MenuBarImage.swift` | Draws the menu bar item in each style |
| `PanelView.swift` | The panel and its settings, in SwiftUI |
| `sensors.c` | CPU temperature and the "responsible app" of a process, which have no public Swift API |
| `icon/make_icon.swift` | Draws the app icon |

It samples CPU and memory every 2 seconds and disk every 30 seconds. The heavier readings (per-core load, temperature, GPU, top apps) are taken only while the panel is open.

### Debug flags

Run the binary inside the app with one of these:

```sh
build/MacStatix.app/Contents/MacOS/MacStatix --print              # print one reading and exit
build/MacStatix.app/Contents/MacOS/MacStatix --render <dir>       # draw the styles and panel to PNG files
build/MacStatix.app/Contents/MacOS/MacStatix --screenshots <dir>  # redraw the README screenshots with sample data
build/MacStatix.app/Contents/MacOS/MacStatix --snapshot <png>     # open the real panel and save a picture of it
```

## Privacy

MacStatix makes no network connections and collects nothing. Everything it reads stays on your Mac. Its only stored data is your settings, in the standard macOS preferences.

## Known limits

- Only your own apps appear in the top apps list. System processes such as WindowServer cannot be read without admin rights.
- CPU temperature and helper-process grouping use system interfaces that Apple does not document. They could change in a future macOS release, and they rule out the Mac App Store.
- The screenshots above use sample data.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)

## Developer

<p align="center">
  <a href="https://nileshverma.com/">
    <img src="https://github.com/TechyNilesh.png" width="110" alt="Nilesh Verma">
  </a>
</p>

<p align="center">
  <b>Nilesh Verma</b><br>
  <a href="https://nileshverma.com/">nileshverma.com</a> · <a href="https://github.com/TechyNilesh">GitHub @TechyNilesh</a>
</p>
