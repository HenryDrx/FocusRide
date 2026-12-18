# FocusRide

**A focus timer for Mac that turns time at your desk into an illustrated road trip.**

Start in Morro Bay with 25 minutes on the clock and Cayucos up the coast. When you finish working, FocusRide parks your car. Tomorrow, press **Continue journey** and pick up on the same stretch of highway.

![FocusRide ready for a 25-minute drive on the Pacific Coast Highway, with a red wagon on a coastal bend](docs/media/pacific-coast.png)

**Public alpha** · macOS 14 or later · [Build from source](#build-from-source) · [User guide](docs/guide.md) · [12-second preview (MP4)](docs/media/chicago.mp4)

## Take the long way

- **Drive a little each day.** Follow Route 66 through Illinois, cross Iceland on the Ring Road or work toward a full lap of Spa. Touring roads remember your parking spot. Circuits remember partial laps.
- **Set your own pace.** Press Return to start, drag the ruler to change the duration or leave the timer open-ended. You can shorten or extend a session while it runs.
- **Keep your work in view.** A small floating timer follows you into other apps. It cycles through your task, distance driven and next stop. Prefer a clear desktop? Choose **Menu bar only**.
- **Look back.** Open the logbook to revisit sessions, see the roads you’ve covered and browse postcards from along the way.

![A focus session beside Chicago’s lakefront with time remaining, the next stop and a miniature route](docs/media/chicago.png)

The car follows a short bend in each illustration. On the Chicago lakefront, a sailboat drifts across the water as the reflections shift. The small route outline shows your actual progress. You can hold the picture still while the clock keeps running.

## Build from source

Use a Mac with a Swift 6 toolchain and the macOS SDK. The app uses SwiftUI, AppKit and MapKit, with no external Swift package dependencies.

```sh
git clone https://github.com/HenryDrx/FocusRide.git
cd FocusRide
./scripts/test.sh
./scripts/build.sh
open dist/FocusRide.app
```

The build script signs the app locally for your Mac. You can also open `Package.swift` in Xcode.

## Before your first drive

Your logbook stays on your Mac. Bundled roads work offline. Map tiles, place search, custom routes and live conditions need a connection. Ambient activity tracking and Dayflow import are optional. See the [tracking details](docs/guide.md#ambient-tracking) and [storage notes](docs/guide.md#routes-and-storage).

**Touring and Free drive save differently.** You can park partway through a touring road. Ending a Free drive before arrival discards that unfinished drive.

## What’s next

The next design questions are how to make scenic motion easier to notice, how to keep the floating timer out of the way and what a collection of trip souvenirs should look like. Very wide windows can crop moving scenery, and the bar’s rotating numbers can be hard to tell apart at a glance.

[Share feedback](https://github.com/HenryDrx/FocusRide/issues) with the road or mode, your macOS version and what happened. Please leave personal addresses and journal files out of public reports.

[User guide](docs/guide.md) · [Map data and photo credits](docs/credits.md)
