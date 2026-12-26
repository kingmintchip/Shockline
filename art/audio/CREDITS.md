# Audio credits and licenses

## The Free Firearm Sound Library (CC0 1.0, no rights reserved)
Recorded by Ben Jaszczak, Brian Nelson, Kevin Heras and Matthew Nanney (Still North Media), Kickstarter-funded, 2013-14.
Downloaded from OpenGameArt: https://opengameart.org/content/the-free-firearm-sound-library ("Prepared SFX Library.7z").
CC0, so it can be used commercially with no royalty or credit. We credit them anyway.

Source recordings used (one or more single shots sliced from each):

| Game sound | Recordings |
| --- | --- |
| Mag Pistol | 1911 (A_34P, A_42P) |
| VK-3 Carbine + burst tail | AR-15 (D_24P, D_32P) |
| Arc Repeater | Carl Gustav M45 (G_24P), pitched up |
| Scatter Cannon | Mossberg (N_26P, N_30P), Model 12 (K_17P), Nova (O_21P) |
| Longshot Rail | Savage 10 .300 Blackout (T_17P), Tikka (W_24P) |
| Coil Marksman | Marlin 336 (I_17P), Model 1894 (L_17P) |
| Bounce Orb, frag explosion, melee body | shotgun recordings above, pitched down |

## Everything else (ours)
Sub-bass thumps, coil and rail zaps, pump and slide clacks, armour clanks, reverb, and all four map ambience loops
(`amb_relay`, `amb_spindle`, `amb_cistern`, `amb_confetti`) are rendered by `tools/audio/build_sfx.py`. They are original to this project.

The Roblox version's extra sounds in `art/audio/roblox/` (reloads, blades, hits, shields, deaths and cues) are rendered by
`tools/audio/build_roblox_sfx.py`. They are ours too; a few are layered with the CC0 recordings above.

The raw library is not committed (194 MB). To rebuild: download it, extract it, and run
`python3 tools/audio/build_sfx.py "/path/to/Prepared SFX Library"`.
