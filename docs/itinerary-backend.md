# Itinerary and TomTom integration

The existing itinerary and destination screens use `TomTomPlaceService` for
place search and `ItineraryMap` renders TomTom vector styles through MapLibre.
The existing pin widgets and screen layouts are retained. The approved Ano Tara
colors are applied to the TomTom vector style. TomTom's search response does
not supply ratings; the app does not fabricate them. The top-picks section
uses a nearby tourist-attractions search, while popular destinations remains
empty until a reliable source is connected.

Copy `assets/config/tomtom.example.json` to `assets/config/tomtom.local.json`
and replace the placeholder with your TomTom client key. The app loads this
configuration at startup. Run or build normally:

```powershell
flutter run
flutter build apk --release
```

In VS Code, select **Ano Tara (local TomTom key)** in Run and Debug. After
changing the configuration, stop the app and start it again so Flutter bundles
the updated asset. Explicit `--dart-define` values still override local configuration.
Other developers and CI can supply their own ignored local file or build define;
the tracked example lets builds without local configuration continue to work.

The file is ignored by Git. The map and search show an error when the key is
missing or a request fails. This client-side key is still observable in the
compiled app and requests: restrict and monitor it. Use a protected server
service for sensitive search credentials before release. `maplibre_gl` 0.27.1
supports Android, iOS, and web; it does not render a map on desktop.

The Trips list loads the authenticated user's active trip memberships. The
existing itinerary reads `itinerary_items` under RLS and adds, edits, and
deletes entries through the deployed `anotara_*_itinerary_item` RPCs. Active
organizers can edit; other authorized trip members can read. Errors propagate
to the screen and do not create a fake successful save. Multiple deletions use
individual RPC calls: if one fails, previously completed deletions remain.

The current screen requires start and end times on the same calendar day.
Saved entries without both times, outside the supplied trip days, or spanning
multiple days cannot be represented on that screen; the app reports this rather
than inventing a day or time. The current implementation interprets trip dates
and times in the device's local timezone. Trip-specific IANA timezones are not
yet applied and must be addressed before relying on cross-timezone scheduling.

The AI generator now uses the shared discovery, ranking, scheduling, and bounded
replacement pipeline after organizer authorization and one quota charge. Review
shows the AI-generated notice above clean recommendation cards; saving
uses the existing itinerary RPCs and leaves notes empty for the user.
The function must be deployed separately; no automatic deployment is performed.

The separately merged group screens and trip-creation path still include sample
or best-effort persistence. Use an existing persisted trip from the Trips list
to verify entries. The live-map backend is documented in
[live-location-api.md](live-location-api.md) and requires its migration and Edge
Function deployment. The Trip Map uses the shared TomTom map widget, reads live
member/activity pins, and publishes device GPS after explicit opt-in.
Verify the RPCs exist in the target Supabase project and
review TomTom's current attribution and usage terms before release.
