# Store page captures

Temporary Studio scripts that stage and film the pictures and clips for the store page. They are never part of the game:
rojo doesn't build them, and `load_code.luau` removes them when it loads clean code.

- `CaptureShots.luau`: every shot. Goes in ReplicatedStorage.Shockline.
- `CaptureServer.server.luau`: a Script in ServerScriptService.Shockline.
- `CaptureClient.client.luau`: a LocalScript in StarterPlayerScripts.Shockline.

Attributes on ServerScriptService.Shockline.Main before Play: `Vote` false, `LobbyTime` 4, `CheatChecks` "off", and for the
stills `Bots` 0 (remove it for the clips).

In Play, on the server, set `workspace.Capture` to a shot ("S1"), a list ("S1,S4"), "stills" or "reel", and read
`workspace.CaptureState`:

- `ready S1`: take the picture, then set `CaptureNext` to true.
- `armed V1` (only if `CaptureHold` is true, except V4, V6 and V8, which come by themselves about ten seconds later): start
  recording, then set `CaptureNext` to true. The clip starts after half a second of plain magenta and ends in black.
- `done`, or `done, except ...` with what went wrong.

The second trailer uses `F_...` (the player fights by themselves, `first = "fight"`) and `M_...` (a sweep over each map, `live`
seconds into a match). `V2` and `V3` have `fresh`: they never say `armed`, so start recording as soon as the state is `playing`.
Keep the Studio window open: a minimized one records plain grey.
