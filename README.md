# Pulsebar

A menu bar system monitor for macOS. It runs entirely on your Mac: no account, no trial, and the only thing it talks to is [Lumen](#lumen), on this Mac.

Click it for an overview: one line saying whether anything needs attention, then CPU, GPU, memory, chip temperature, network and disk on one shared time axis. Point anywhere on the graphs to see every reading at that moment, or click one to open its page.

Pages cover CPU (per core), GPU, memory, disk, network, temperatures and power, battery, and a calendar with world clocks. Graphs run live or over 1 hour, 24 hours and 7 days, and pages list the busiest processes where that applies. Alerts are optional and off by default; their limits also decide what the overview points out.

## Lumen

A second menu bar item, beside the stats, shows the external monitor's brightness. Click it for brightness and volume sliders, and a button that opens Lumen in the browser. It needs the Lumen server, at `http://127.0.0.1:4340`; without it the item shows "–" and says why when clicked. The monitor is read at launch, when the popover opens, after waking, when screens change, and once a minute.

## Keys

With the dropdown open: up and down arrows change page, ⌘1 to ⌘9 jump to one, left and right arrows step through a graph, ⌘, opens Settings, Esc closes.

## Reading the graphs

Bars fade towards the past. A dot means there is no reading, for example while the Mac was asleep; a short bar means a reading of zero. Amber and red always mean something needs attention.

## Build and install

Needs the Xcode command line tools (`xcode-select --install`), not full Xcode.

    scripts/build-app.sh --install

If the menu bar item is hidden behind the notch, open Pulsebar again from Applications to reach Settings.

## Check it

    swift run PulsebarChecks                                             # logic
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --self-test                # clicks through the real menu bar items
    scripts/accuracy.py dist/Pulsebar.app/Contents/MacOS/Pulsebar        # compares figures with macOS's own tools
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --render <folder>          # pictures of every page, plus example-* pictures of rare cases with made-up data
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --no-save                  # runs with default settings, leaving yours and your history alone
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --lumen <url>              # talks to Lumen at another address; with --self-test, also tests its item (use Lumen's mock: port 4340 is never written to)
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --dump                     # one reading as JSON

## Not included, compared with iStat Menus 7.5

Weather and astronomy, fan control, CPU and GPU frequency, voltages and currents, disk S.M.A.R.T. status, public IP address, an internet connection indicator, calendar events, sun and moon details, custom colours and item order, and its wider set of notification rules.

## Limits

- CPU-only power isn't shown, because macOS reports zero for it without admin rights.
- Fan speeds appear only on Macs with fans. There is no fan control; that needs an admin helper.
- Disk activity per process covers your own processes, not the system's.
- Temperatures and GPU power come from undocumented system calls, so a macOS update could break them. Those rows then disappear.

History is kept in `~/Library/Application Support/Pulsebar/history.json`.

## Uninstall

Turn off "Open at login" in Settings, quit Pulsebar, then delete `/Applications/Pulsebar.app` and the folder above.

`scripts/accuracy.py` downloads a test file from speed.cloudflare.com to check network readings. The app itself only talks to Lumen on this Mac.
