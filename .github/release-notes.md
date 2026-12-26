Beta 5.5 fixes a login that could stay stuck, and adds a second in-game layout: the Grid. ForeverGo plays World of Warcraft: Forever with touch controls on Android.

## Stuck login fixed

After a crash, or after the game was closed the hard way, it could stay on "Starting Battle.net browser login" at every start. Restarting the phone didn't help. The game now starts normally again.

## New: Grid layout

The Grid lets you put every button where your thumbs reach. The Wheel is still the default, and if you stay on it, your buttons stay where they are.

- To try it, open the ForeverGo settings in the game and choose **Grid** on the **Layout** page, or in **Edit Mode**. Your spells come along from the wheel.
- In **Edit Mode** you move and resize buttons, and make them round or square. One bar holds everything, with **Undo**, **Cancel** and **Save**.
- The grid has up to 4 pages of spells. Make a button **Sticky** to keep its spell on every page.

You can switch between Wheel and Grid at any time. Each keeps its own places.

## New: choose how the keyboard and the Quick Menu open

Pick a tap with 2, 3 or 4 fingers, or an on-screen button. The Quick Menu can also open with your phone's **Back** only, and the keyboard can be off. You find both in **Settings → Controls → Gestures** and in the **Quick Menu** under **Controls**. If you change nothing, it stays 3 fingers for the keyboard and 4 for the Quick Menu.

## New: change your bags in the game

Tap the small bag at the top left of the combined bag window to show the bag slots. Then put in or take out a bag there.

## Also new

- **Action bars** in the **Quick Menu** turns the wheel or the grid off, so you can play with the game's own bars. The switch was called Spellwheel before.
- **Quick Options** in the gear's menu opens the app's Quick Menu with one tap.
- If a start takes long, the app now tells you why: the first start after an update can take a few minutes.
- If your phone's graphics driver is too old for the game, the app warns you when you tap **Play**.
- A first install starts in the closest game language for your phone's language.
- ForeverGo now downloads only the game client for your region.
- **ZeroFG** frame generation needs less GPU work when the game runs below your screen's resolution. [lucasvllima](https://github.com/lucasvllima) made this in [#48](https://github.com/racha/ForeverGo/pull/48).

## Fixes

- On some Android 17 builds, the game closed right after you tapped Play. [Valkhes](https://github.com/Valkhes) fixed this in [#46](https://github.com/racha/ForeverGo/pull/46).
- After you unfolded a phone with the game open, the picture could stay blurry. [lucasvllima](https://github.com/lucasvllima) fixed this in [#49](https://github.com/racha/ForeverGo/pull/49).
- A strip of coloured pixels could show when the game had black bars. [lucasvllima](https://github.com/lucasvllima) fixed this in [#50](https://github.com/racha/ForeverGo/pull/50).
- **Download all game data** now fetches only what is missing. Before, it fetched the whole game again, even if most of it was already on your phone. [lucasvllima](https://github.com/lucasvllima) fixed this in [#47](https://github.com/racha/ForeverGo/pull/47).

Everything in the last update is in the [Beta 5 release notes](https://github.com/racha/ForeverGo/releases/tag/v0.0.1-beta.5%2B500).

## Known problems

- **CurseForge addons:** searching and installing them doesn't work right now, and neither does installing Forever Smart Graphics from the Addons screen. We're waiting for a new API key, and you won't need to update the app when it's back. You can still add an addon from a GitHub link with the **+** button.
- **Pixel 10 and 11:** support is still experimental, and the game may not start.
- **Phones with 8 GB of memory or less:** if textures look worse or the game won't start, set **Settings → Graphics → Driver → Fine tuning → Video memory limit** to 4 GB and tell us.
- **Legacy frame generation** may not work on Mali, Xclipse and PowerVR, and it can add no frames on some phones, such as the Galaxy S26 Ultra. If you see no extra frames with it, use **Native (renderer)**.
- With frame generation at 2× or more on the **Legacy** backend, the FPS limit, **Save when idle** and **Cool down when hot** have no effect.
- With frame generation at 2× and a low FPS limit, such as 20 FPS, movement can look uneven.

If the game crashes or looks wrong after you change a graphics setting, use **Settings → Graphics → Driver → Reset all**.

## Files

- `ForeverGo-v0.0.1-beta.5.5+505.apk`: the app. Check it against `ForeverGo-v0.0.1-beta.5.5+505.apk.sha256`.
- `ForeverGo-addon-v0.0.1-beta.5.5+505.zip`: the touch UI addon on its own. The app installs it for you; you only need this to install it by hand.
- `WoW-Foreverywhere.apk`: the same APK under the name beta 1's updater looks for. You don't need to download it.

You can check these files with GitHub's attestation: [how to check a download](https://github.com/racha/ForeverGo#check-where-a-download-came-from).

## Update

Close the game, then open **Settings → App** and tap **Update app**. It installs over the top; your sign-in, settings and addons stay.

New install: [racha.github.io/ForeverGo](https://racha.github.io/ForeverGo). ForeverGo Dev test builds install separately, so you can keep or remove them.

Tell us how it runs in the [ForeverGo Discord](https://discord.gg/CZVhmYg8qa). Include your phone model, GPU and Android version. For confirmed bugs, open a [GitHub issue](https://github.com/racha/ForeverGo/issues).

ForeverGo is not affiliated with or endorsed by Blizzard Entertainment.
