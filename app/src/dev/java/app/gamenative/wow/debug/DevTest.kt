package app.gamenative.wow.debug

import android.content.Context
import app.gamenative.wow.debug.DevStatus.Light

/**
 * The play/pause button on [DevStatusBox]. Scripts read it with `--method test_state` before every input they send and send
 * nothing unless it is `running`. Kept apart from [DevStatus], so a script's red or yellow `status` can't undo the owner's pause, and
 * neither can the box going away. Only ▶ does, or the green that ends the test.
 */
internal data class DevTest(val state: State, val atMs: Long = 0, val step: Int = 0, val steps: Int = 0) {
    enum class State {
        RUNNING, PAUSED, READY;

        val key get() = name.lowercase()
    }

    val isRunning get() = state == State.RUNNING

    /** ⏸ keeps the progress the box had, ▶ goes on from wherever the script is now. */
    fun pressed(nowMs: Long, status: DevStatus?) =
        if (isRunning) DevTest(State.PAUSED, nowMs, status?.step ?: 0, status?.steps ?: 0) else DevTest(State.RUNNING, nowMs)

    /** What the box shows instead of the script's [status]: yellow until ▶. Null is no box: without a test going on only `ready` has one. */
    fun shown(status: DevStatus?, nowMs: Long) = when (state) {
        State.RUNNING -> status?.takeUnless { it.hasEnded(nowMs) }
        State.PAUSED -> status?.takeUnless { it.hasEnded(nowMs) }?.let { DevStatus(Light.YELLOW, PAUSED, atMs, step, steps) }
        State.READY -> status?.copy(light = Light.YELLOW) ?: DevStatus(Light.YELLOW, READY, atMs)
    }

    companion object {
        const val PAUSED = "Paused"
        const val READY = "Ready"
        private const val PREFS = "dev_test"

        /** `ready` or `running`; a pause is only ever the owner's. Throws [IllegalArgumentException] with the reason. */
        fun forScript(arg: String, nowMs: Long): DevTest {
            val state = State.entries.find { it.key == arg.trim() && it != State.PAUSED }
            return DevTest(requireNotNull(state) { "use ready or running, only the owner pauses" }, nowMs)
        }

        /** Nothing saved is `running`, so a script that never asks for a go isn't held. */
        fun load(context: Context): DevTest = with(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)) {
            val state = State.entries.find { it.name == getString("state", null) } ?: return DevTest(State.RUNNING)
            DevTest(state, getLong("at", 0), getInt("step", 0), getInt("steps", 0))
        }

        // The button (main thread) and the provider (binder threads) both read, change and write it.
        @Synchronized
        fun press(context: Context, nowMs: Long) = load(context).pressed(nowMs, DevStatus.load(context)).also { save(context, it) }

        /** A script's new status. Green ends the test and a pause left from it, but not a wait for the owner's go. */
        @Synchronized
        fun report(context: Context, status: DevStatus?) {
            DevStatus.save(context, status)
            if (status?.light == Light.GREEN && load(context).state == State.PAUSED) save(context, DevTest(State.RUNNING, status.atMs))
        }

        @Synchronized
        fun save(context: Context, test: DevTest) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("state", test.state.name).putLong("at", test.atMs).putInt("step", test.step).putInt("steps", test.steps)
            .apply()
    }
}
