package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.EditHistory

/** The three dots, and Undo and Redo behind them. What can be undone is in [TextBox]. */
class Undoing(private val box: TextBox, private val state: KeyboardState, private val typing: Typing, private val styles: Styles) {
    private var status
        get() = state.status.value
        set(value) { state.status.value = value }

    fun open() {
        if (!state.offersMenu || status.isWriting) return
        status = status.copy(menu = now())
    }

    fun close() {
        if (status.menu != null) status = status.copy(menu = null)
    }

    /** Something else changed the text or the cursor. */
    fun textChanged() {
        if (status.menu != null) status = status.copy(menu = now().copy(showsLanguages = status.menu?.showsLanguages == true))
    }

    /** What to always write in, in place of the rest. */
    fun showLanguages() {
        status = status.copy(menu = status.menu?.copy(showsLanguages = true))
    }

    private fun now() = Menu(canUndo = box.canWalk(isBack = true), canRedo = box.canWalk(isBack = false))

    /** Back to how it was before the last step, or forward again. */
    fun walk(isBack: Boolean) {
        if (status.menu == null && !state.offersMenu || status.isWriting) return
        step(isBack)
        textChanged()
    }

    /** The same without the menu: "Mic drop, undo". False when there is nothing to undo, or to do again. */
    fun step(isBack: Boolean): Boolean {
        val step = box.walk(isBack) ?: return false
        val old = if (isBack) step.inserted else step.removed
        val new = if (isBack) step.removed else step.inserted
        typing.walked(old, new, isTyped = step.kind == EditHistory.Kind.Typing)
        styles.walked(step.kind, isBack)
        return true
    }
}
