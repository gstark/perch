# Listening ports

A submenu of the CPU menu that lists each TCP port that your own processes listen on. It answers
"what is on :3000?" and stops it. It is a small part of what [Ports](https://ports.graffio.co/) does.

## Invariants

- **It scans when the menu opens, and at no other time.** `PortScanner.scan()` reads every process's
  descriptors with `proc_pidinfo` and `proc_pidfdinfo`. A scan takes about 5 ms, so there is no timer.
- **Only the user's own processes show.** A signal to another user's process needs admin rights, and
  the CPU menu never asks for them.
- **The rules stay in `Model/`.** `ListeningPorts` imports neither AppKit nor SwiftUI, so
  `Tests/ports-test.swift` compiles it directly, with `PortScanner`.
- **Stop checks the pid again first.** `PortScanner.holds` confirms that the pid still runs the same
  executable and still holds the port, because a pid can be reused while the menu is open.

## Rows

One row is one process and one port. The IPv4 and IPv6 sockets of that pair merge into one row. Rows
sort by port. The title is `:3000 node  ~/dev/shop`. The folder is the working directory of the
process, and it is left out for `/` and for the home folder. The tooltip lists the bound addresses.

`ListeningPorts.isSystem` hides executables under `/System/` and `/usr/`, but not `/usr/local/`. This
removes AirPlay in ControlCenter, `rapportd` and `ssh` port forwards.

## Actions

Each row has a submenu:

- **Open in Browser** opens `http://localhost:<port>`. A server bound only to a LAN address opens on
  that address.
- **Copy URL** copies the same URL.
- **Show Folder in Finder** opens the working directory. It shows only when the row has a folder.
- **Stop** quits through `ProcessControl.quit`. Hold Option for **Force Stop**, which sends `SIGKILL`.

## Not included

Public sharing, port watches, notifications, restart with the original command, Docker containers,
launch agents and root-owned servers are left out on purpose.
