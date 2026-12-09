# Pulse Drift iOS banner leak

Build 15 device symptom: a previously filled menu banner stayed mounted at
the bottom after starting Level 1 flight. The coordinator did clear its
internal loaded banner on the active mode event, but then called
screenReady(), which correctly refuses to load ads or show privacy UI during
active gameplay. The early return meant the native view controller never
received the update that removes its mounted banner and releases its inset.
The active-mode transition now publishes that removal directly, independent
of whether ad loading is allowed. Pause maps to the same non-ad surface.

The Release change is solely in AdsService.swift. Ad request, consent, UMP,
ATT, Premium, interstitial, and gameplay logic are unchanged. Separate
Debug-only fixture mounting exercises the actual game host without depending
on whether a Google test creative fills. The hosted XCTest activates the
shipped Level 1 Start and Pause buttons through WKWebView, checks that the
mounted menu banner is removed and the entire viewport is reclaimed in
flight and pause, and attaches images from the native game viewport.

Run the existing unsigned iOS build/resource and simulator workflows. The
iOS Premium StoreKit local QA workflow also runs the hosted banner regression
and exports its menu/flight/pause snapshots as an artifact. A simulator test
fixture is not a device ad impression; repeat menu → flight → pause on the
owner's iPhone using the next separately approved build if needed.
