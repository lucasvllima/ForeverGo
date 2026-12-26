package app.gamenative.wow.touch

import android.content.Context

/** How the keyboard or the Quick Menu opens. [fingers]: a tap with that many at once, 0 when it is no tap. */
enum class Opener(val key: String, val fingers: Int = 0) {
    TWO("two", 2), THREE("three", 3), FOUR("four", 4), BUTTON("button"),

    /** The keyboard: off. The Quick Menu is never off: Back opens it instead of sending Escape. */
    NONE("none"),
}

/** What opens the keyboard and what opens the Quick Menu, never the same tap for both. */
data class Openers(val keyboard: Opener = Opener.THREE, val menu: Opener = Opener.FOUR) {
    /** For [GestureReducer.taps]. */
    val taps: Map<Int, Out> get() = listOf(keyboard.fingers to Out.Keyboard, menu.fingers to Out.QuickMenu).filter { it.first > 0 }.toMap()

    /** Picking the tap the other one has swaps the two. */
    fun pickKeyboard(next: Opener) = Openers(next, if (clash(next, menu)) handOver(keyboard, next, Opener.FOUR) else menu)

    fun pickMenu(next: Opener) = Openers(if (clash(next, keyboard)) handOver(menu, next, Opener.THREE) else keyboard, next)

    companion object {
        private const val PREFS = "wow_settings"
        private const val KEY_KEYBOARD = "touch_openKeyboard"
        private const val KEY_MENU = "touch_openMenu"

        private fun clash(a: Opener, b: Opener) = a == b && a.fingers > 0

        /** A swap must not switch the other one off, so instead of NONE it gets [home], or the tap next to it when that is the one [taken]. */
        private fun handOver(old: Opener, taken: Opener, home: Opener) = when {
            old != Opener.NONE -> old
            home != taken -> home
            else -> if (taken == Opener.FOUR) Opener.THREE else Opener.FOUR
        }

        /** Saved keys to a valid pair. [keyboardOn] is [TouchOption.KB_SWIPE], the switch from before the choice: off stays off. Pure. */
        fun of(keyboardOn: Boolean, keyboardKey: String?, menuKey: String?): Openers {
            val menu = Opener.entries.firstOrNull { it.key == menuKey } ?: Opener.FOUR
            if (!keyboardOn) return Openers(Opener.NONE, menu)

            val keyboard = Opener.entries.firstOrNull { it.key == keyboardKey && it != Opener.NONE } ?: Opener.THREE
            return if (clash(keyboard, menu)) Openers(handOver(Opener.NONE, menu, Opener.THREE), menu) else Openers(keyboard, menu)
        }

        private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun load(context: Context) = prefs(context).run { of(TouchSettings.bool(context, TouchOption.KB_SWIPE), getString(KEY_KEYBOARD, null), getString(KEY_MENU, null)) }

        /** Reaches a running game at once: taps are read at every first finger down, the buttons follow the refresh. */
        fun save(context: Context, openers: Openers) {
            val (keyboard, menu) = openers
            val on = keyboard != Opener.NONE
            if (on != TouchSettings.bool(context, TouchOption.KB_SWIPE)) TouchSettings.set(context, TouchOption.KB_SWIPE, on)
            prefs(context).edit().putString(KEY_KEYBOARD, keyboard.key).putString(KEY_MENU, menu.key).apply()
            TouchSession.refresh()
        }
    }
}
