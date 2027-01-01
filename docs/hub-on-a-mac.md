# A hub on a Mac

Since December 2026 the restaurant's hub is a virtual machine on a Mac Studio. Inside it is the same Ubuntu and
the same hub as on a mini PC (`infra/hub/README.md`), and every update is built and tried on the Mac's kind of
processor before it is merged.

What is under it is another matter. A Mac is made for somebody who sits at it: it goes to sleep when nobody does,
waits for a password after a power cut, starts itself again for an update in the middle of the night, and opens no
program that nobody asked for. Each of these takes the hub away from every screen in the restaurant, and nothing
inside the hub can prevent it. So it is set once, on the Mac, and tried once.

## What to set

In the Mac's **System Settings**:

| | Where | What |
| --- | --- | --- |
| It never sleeps | Energy | Turn on **Prevent automatic sleeping when the display is off**. The display itself may go dark |
| It starts when the power comes back | Energy | **Start up when power is connected: Always**. A Mac without that line has **Start up automatically after a power failure**: turn it on |
| It signs in by itself | Users & Groups | **Automatically log in as**: the account the virtual machine is in. It cannot be picked while FileVault is on: "FileVault, or a hub that comes back alone" below |
| Nobody finds it open | Lock Screen | **Require password after screen saver begins or display is turned off**: Immediately. The hub goes on behind the lock |
| It does not start again by itself | General, Software Update, the ⓘ beside Automatic Updates | Turn off **Install macOS updates**, leave **Install Security Responses and system files** on. Update by hand once a month, while the restaurant is closed, and try it again as below |

In **the program that runs the virtual machine**, so that it starts with the Mac, is never put aside, and is shut
down with the Mac and not frozen (a frozen one goes on where it was, hours later):

| | The virtual machine starts by itself | It is not put aside |
| --- | --- | --- |
| Parallels Desktop | The virtual machine's Configure, Options, Startup and Shutdown: **Custom**, then **Start Automatically: When user logs in** | The same page: **On Mac Shutdown** (where the edition has it) shuts it down and does not suspend it, and **Pause … after** is off |
| VMware Fusion | Window, Virtual Machine Library, Settings, General: **Start automatically when VMware Fusion launches**. And Fusion itself among the Mac's Login Items (System Settings, General) | Fusion's own Settings: neither closing its window nor quitting suspends it |
| UTM | A small app made in Automator that runs the line below, among the Mac's Login Items | UTM's Settings: **Prevent system from sleeping…** is on, and **Running VMs on quit** is **Request Power Down** |

```
sleep 20; open -ga UTM; sleep 5; /Applications/UTM.app/Contents/MacOS/utmctl start "the virtual machine's name"
```

(These are the three programs' own guides of December 2026, and for UTM's line what its users do. None of the
three was tried for this page, so the trial below is what counts.)

And around it:

- **The network:** the virtual machine is on the network by itself ("bridged"), with an address of its own that the
  router keeps for it. The Mac is on a cable, not on Wi-Fi.
- **A UPS** under the Mac, the switch and the router. It carries them over most power cuts, and is the one thing here
  that costs money. If it is one that tells the Mac to shut down when it runs low, only **Always** above starts the
  Mac again: for the other setting that was no power failure.
- **What the virtual machine is given:** what the guide asks of a mini PC, 8 GB of memory and 128 GB of disk, and
  four processors.

### FileVault, or a hub that comes back alone

FileVault keeps what is on the Mac from whoever carries it away: every order and every customer among it. With it
on, a Mac that lost its power waits for a password, and there is no hub until somebody has typed it and signed in.
From macOS 26 on that can be done from afar where Remote Login and Screen Sharing are on: `ssh` to the Mac takes the
password, then Screen Sharing signs in.

Without it the hub comes back alone. Then the Mac belongs in a room that is locked.

There is no setting that gives both. With a UPS under the Mac the password is asked for rarely.

## When the Mac itself is gone

The hub is a file on the Mac's disk, and its backups are in that file. So a copy of the hub belongs on **another** Mac,
every hour, by itself: `sudo hubctl copies to`, once (`docs/hub-copies.md`). On the day this Mac dies a new virtual
machine on any other one is the hub again within the hour, most of which is downloads.

## Try it once

While the restaurant is closed:

1. `sudo hubctl backup` on the hub.
2. On the Mac: Apple menu, Restart. Then touch nothing.
3. Within about five minutes a screen says Connected again, and `sudo hubctl status` on the hub says `up` for a few
   minutes. If not, look at the Mac: what it waits for is what is not set yet.
4. Apple menu, Shut Down. Pull the Mac's plug, wait ten seconds, put it back. With **Always** it starts and the hub
   with it. (With the other setting it stays off, since it was shut down and did not lose its power: press the
   button. Pulling the plug of a Mac that runs would show it, and is not worth it with the restaurant's orders on it.)

## When it slept all the same

The hub was away for as long, and the screens did without it (`docs/offline-runbook.md`). When the Mac wakes, the
virtual machine goes on where it was, and **its clock with it, behind by the whole night**. The hub notices and puts
its clock right within about a minute (`docs/hub-operations.md`, "The clock"). By itself that takes days, with a wrong
time on every ticket and time card, and the first sales of the morning counted for the day before.

A manager sees a red dot on the cloud in the app, and behind it that the computer was asleep, for how long, and the
setting that ends it.
