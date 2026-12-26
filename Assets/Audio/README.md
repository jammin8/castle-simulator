# Replacing the night sounds

The game reads this folder at launch. [Mix.tsv](Mix.tsv) maps each event or close-up slot to a folder. [SOURCES.md](SOURCES.md) lists every take, exact duration, original credits and SHA-256.

| Folder | Contents |
|---|---|
| Combat | Steel contacts with full ringing tails, mail and boss, shields struck by blades and axes, body impacts |
| Archery | Longbow, reserved heavy crossbow, flight and two target materials |
| Siege | Ram, breaking gate, winch, release, stone flight, impact, collapse, rubble and wood |
| Steps | Stone, wet ground, wood, mail, links and giants. Gravel and hooves are reserved |
| Voices | Six groups, individual effort, pain, breath, charge, distant voices and the rally signal |
| Weather and Fire | Wind, indoor draught, rain, three drop textures, thunder, flame and ignition |
| Animals | Roars, cries and wingbeats. Wolves are reserved |

1. Quit the game. Keep a backup outside Audio. Preview a take with Quick Look. Match its duration and perceived volume. Keep the attack near the start and let metal decay completely.
2. Export mono 48 kHz signed 16-bit PCM WAV, peak near −2.2 dBFS, maximum 30 seconds. Keep each action separate. Give a new take a unique name such as `open-09.wav`, or replace a file in place. Keep at least one readable WAV in each listed folder. A and B are both playable. Background beds play in filename order. Keep steady ambience at both ends. The loader matches average levels toward the median within ±6 dB and cross-fades adjacent takes, including the last back to the first. Use at least four seconds per bed.
3. Mono and stereo WAVs from 8 to 192 kHz are accepted. The loader folds stereo to mono and resamples to 48 kHz. It logs and skips unreadable takes, missing folders and malformed rows. Missing effects do not disable music. With two takes, avoiding immediate repeats means alternating. Pitch and level vary independently.
4. Keep the key column stable. Gain is clamped to 0–1 and reach to 1–10. Reach multiplies apparent range from 1 to 10 for spatial events. It leaves propagation time unchanged. Looping backgrounds have no location. Near and far thunder share takes. Event intensity, movement, obstruction and weather still affect playback.
5. Update the recording credits and hashes before redistribution. Relaunch the development binary from the project root. For a signed app, repack the same executable with the updated Assets tree using Tools/pack.sh to a fresh app path. No code compile is needed. Listen close and at distance. Music has its own controls.

The signal uses three horn calls. The crossbowRelease row is reserved until a visible firing event identifies the weapon. It is never mixed into bowVolley. The event feed cannot distinguish shield from wood on arrow hits, so both are variants. Indoor sound uses the footprint and height of standing buildings.
