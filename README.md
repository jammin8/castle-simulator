# Castle Simulator (Vesper Reach)

A night siege for Apple silicon Macs. The Ember Host attacks a mountain castle, and the Tide Guard holds it. The world, the peoples and the castle are original.

**Work in progress.** This is a snapshot of the source, not a finished game, and there is no ready-made app to download.

## What is in it

- About two thousand soldiers simulated one by one, with sight, hearing, fear, tiredness and orders that take time to arrive.
- A castle and valley that can be walked: walls, towers, gates, rooms, tunnels and high paths.
- Rams, ladders, catapults, fire and stone that breaks.
- Three ways to play: watch, command, or fight as one person.

## Build

You need an Apple silicon Mac, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

1. Download `world.form.zst` from the Releases page. It is too large for the repository itself.
2. Unpack it into the assets folder: `zstd -d world.form.zst -o Assets/Form/world.form`
3. Run `./build.sh`.

`Tools/compile.sh` checks the types only. Some scripts in `Tools` expect working folders that are not part of this repository.

## Credits

See [CREDITS.md](CREDITS.md). Keep it with any copy you pass on.

## Licence

No licence is granted for the code and original assets yet. Third-party material keeps its own licence, listed in the credits.
