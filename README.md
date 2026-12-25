# Pulsebar

A menu bar system monitor for macOS. It runs entirely on your Mac: no account, no trial, no network requests.

It shows CPU (per core), GPU, memory, disk, network, temperatures and power, battery, and a calendar with world clocks. Each page has graphs for live, 1 hour, 24 hours and 7 days, and lists the busiest processes where that applies. Alerts are optional and off by default.

## Build and install

Needs the Xcode command line tools (`xcode-select --install`), not full Xcode.

    scripts/build-app.sh --install

If the menu bar item is hidden behind the notch, open Pulsebar again from Applications to reach Settings.

## Check it

    swift run PulsebarChecks                                             # logic
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --self-test                # clicks through the real menu bar items
    scripts/accuracy.py dist/Pulsebar.app/Contents/MacOS/Pulsebar        # compares figures with macOS's own tools
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --render <folder>          # pictures of every page
    dist/Pulsebar.app/Contents/MacOS/Pulsebar --dump                     # one reading as JSON

## Limits

- CPU-only power isn't shown, because macOS reports zero for it without admin rights.
- Fan speeds appear only on Macs with fans. There is no fan control; that needs an admin helper.
- Disk activity per process covers your own processes, not the system's.
- Temperatures and GPU power come from undocumented system calls, so a macOS update could break them. Those rows then disappear.

History is kept in `~/Library/Application Support/Pulsebar/history.json`.

## Uninstall

Turn off "Open at login" in Settings, quit Pulsebar, then delete `/Applications/Pulsebar.app` and the folder above.
