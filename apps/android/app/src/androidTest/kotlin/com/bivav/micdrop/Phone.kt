package com.bivav.micdrop

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Point
import android.graphics.PointF
import android.graphics.Rect
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat
import android.view.accessibility.AccessibilityWindowInfo
import android.view.inspector.WindowInspector
import android.webkit.WebView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.view.children
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.TryActivity.Box
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.Cover
import com.bivav.micdrop.keyboard.KeyboardView
import com.bivav.micdrop.keyboard.MenuView
import com.bivav.micdrop.mochi.MochiView
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import org.junit.rules.ExternalResource

/** A phone that uses the MicDrop keyboard, in [TryActivity]. Presses keys on the screen, like a finger. */
class Phone : ExternalResource() {
    private val automation get() = instrumentation.uiAutomation
    private val instrumentation get() = InstrumentationRegistry.getInstrumentation()
    private lateinit var activity: TryActivity
    private var previousKeyboard = ""
    private var hasOpened = false
    private var isInOtherApp = false

    override fun before() {
        PretendOpenAI.reset()
        Room.reset()
        contacts.reset()
        app.directory.listFiles()?.forEach { it.deleteRecursively() }
        app.vault.save(PretendOpenAI.KEY)
        val name = app.packageName
        automation.serviceInfo = automation.serviceInfo.apply { flags = flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS }
        automation.grantRuntimePermission(name, android.Manifest.permission.RECORD_AUDIO)
        previousKeyboard = shell("settings get secure default_input_method").trim()
        shell("settings put secure show_ime_with_hard_keyboard 1")
        shell("ime enable $KEYBOARD")
        shell("ime set $KEYBOARD")
        val open = Intent(app, TryActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        activity = instrumentation.startActivitySync(open) as TryActivity
        onScreen { getSystemService(ClipboardManager::class.java).clearPrimaryClip() }
        messages.clear()
        automation.setOnAccessibilityEventListener {
            if (it.eventType == AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED) messages += it.text.joinToString()
        }
    }

    override fun after() {
        automation.setOnAccessibilityEventListener(null)
        automation.setRotation(android.app.UiAutomation.ROTATION_UNFREEZE)
        onScreen { finish() }
        if (isInOtherApp) shell("input keyevent HOME")
        SystemClock.sleep(500)
        if (previousKeyboard.contains('/')) shell("ime set $previousKeyboard")
    }

    fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command)).use { it.readBytes().decodeToString() }

    fun turn(rotation: Int) {
        automation.setRotation(rotation)
        SystemClock.sleep(1500)
    }

    /** Not ActivityScenario.onActivity: that waits until nothing moves, and the waves always do. */
    private fun onScreen(act: TryActivity.() -> Unit) = instrumentation.runOnMainSync { activity.act() }

    // The app

    /** Taps a box, and waits for the keyboard. [key]: something that is on it. */
    fun open(box: Box, key: String = "space") {
        ask(box)
        // Every run starts the app again, and Android makes a keyboard that stopped wait before it starts it again.
        if (!hasOpened) eventually({ "the keyboard doesn't start" }, within = 30_000) {
            shows(key) || run { SystemClock.sleep(500); ask(box); false }
        }
        hasOpened = true
        find(key)
        waitForItsPlace()
    }

    /** A web page with two boxes, in place of the others. Android calls them the same box. */
    fun openPage() {
        onScreen {
            root.removeAllViews()
            page = WebView(this).apply {
                settings.javaScriptEnabled = true
                loadData("<style>input{display:block;height:50px;width:90%}</style><input id=first><input id=second>", "text/html", "utf-8")
            }
            root.addView(page, LinearLayout.LayoutParams.MATCH_PARENT, 700)
        }
        eventually({ "the page doesn't open" }) { onPage("document.querySelectorAll('input').length") == "2" }
        tapOnPage("first")
        eventually({ "the keyboard doesn't start on a page" }, within = 30_000) { shows("space") }
        waitForItsPlace()
    }

    fun textOnPage(id: String): String = onPage("document.getElementById('$id').value").trim('"')

    fun tapOnPage(id: String) {
        val (x, y) = onPage("(r => (r.left + 20) + ' ' + (r.top + 20))(document.getElementById('$id').getBoundingClientRect())")
            .trim('"').split(' ').map(String::toFloat)
        val zoom = onPage("window.innerWidth").toFloat()
        val at = IntArray(2)
        var width = 0
        onScreen { page.getLocationOnScreen(at); width = page.width }
        tap(PointF(at[0] + x * width / zoom, at[1] + y * width / zoom))
    }

    private lateinit var page: WebView

    private fun onPage(script: String): String {
        val answer = ArrayBlockingQueue<String>(1)
        onScreen { page.evaluateJavascript(script) { answer.add(it) } }
        return answer.poll(5, TimeUnit.SECONDS) ?: "\"\""
    }

    /** The app empties its box, as chats do after sending. */
    fun empty(box: Box) = onScreen { boxes.getValue(box).setText("") }

    /** How often Return asked the app to search. */
    val searches = AtomicInteger()

    fun countSearches() = onScreen {
        boxes.getValue(Box.SEARCH).setOnEditorActionListener { _, _, _ -> searches.incrementAndGet() > 0 }
    }

    /** Taps a box that has the cursor already. */
    fun tapInside(box: Box) {
        val at = IntArray(2)
        var height = 0
        onScreen { boxes.getValue(box).run { getLocationOnScreen(at); height = this.height } }
        tap(PointF(at[0] + 200f, at[1] + height / 2f))
    }

    /** Another app, with one box. What is in it is read from the screen. */
    fun openOtherApp() {
        val test = InstrumentationRegistry.getInstrumentation().context.packageName
        shell("am start -W -f 0x10008000 -n $test/com.bivav.micdrop.test.OtherAppActivity")
        isInOtherApp = true
        eventually({ "the keyboard doesn't start in another app" }, within = 30_000) { shows("space") }
        waitForItsPlace()
    }

    /**
     * The keyboard slides in from below, or from the side together with an app that opens, and Android says where the keys
     * are meanwhile. On a busy computer that takes seconds. It has to stay in its place for a moment, in case the slide has
     * yet to begin.
     */
    fun waitForItsPlace() {
        var isAt: Point? = null
        var willBe: Point? = null
        var since = 0L
        eventually({ "the keyboard is at $isAt and not at $willBe" }, within = 15_000) {
            isAt = automation.windows.find { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }?.root
                ?.let { shown -> Rect().also(shown::getBoundsInScreen).run { Point(left, top) } }
            instrumentation.runOnMainSync {
                val keyboard = WindowInspector.getGlobalWindowViews()
                    .find { (it.layoutParams as? WindowManager.LayoutParams)?.type == WindowManager.LayoutParams.TYPE_INPUT_METHOD }
                willBe = keyboard?.let { IntArray(2).also(it::getLocationOnScreen) }?.let { (x, y) -> Point(x, y) }
            }
            if (isAt == null || isAt != willBe) since = 0 else if (since == 0L) since = SystemClock.uptimeMillis()
            since > 0 && SystemClock.uptimeMillis() - since > 400
        }
    }

    private fun otherAppBox(): AccessibilityNodeInfo? {
        fun box(node: AccessibilityNodeInfo): AccessibilityNodeInfo? =
            if (node.isEditable) node else (0 until node.childCount).firstNotNullOfOrNull { i -> node.getChild(i)?.let(::box) }
        return automation.windows.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
            .firstNotNullOfOrNull { window -> window.root?.let(::box) }
    }

    fun otherAppText(): String = otherAppBox()?.text?.toString().orEmpty()

    /** Selects everything in its box and copies it there. */
    fun copyInOtherApp() {
        val box = checkNotNull(otherAppBox())
        val everything = Bundle().apply {
            putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, 0)
            putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, box.text.length)
        }
        assertTrue(box.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, everything), "can't select")
        assertTrue(box.performAction(AccessibilityNodeInfo.ACTION_COPY), "can't copy")
    }

    fun pasteInOtherApp() = assertTrue(checkNotNull(otherAppBox()).performAction(AccessibilityNodeInfo.ACTION_PASTE), "can't paste")

    /** What Android showed for a moment, such as that an app read the clipboard. */
    val messages = CopyOnWriteArrayList<String>()

    /** Copies [text], and waits until MicDrop looked at it: a newer copy takes its place. */
    fun copyAndWait(text: String, isSecret: Boolean = false) {
        copy(text, isSecret)
        eventually({ "it doesn't notice “$text”" }) { app.clipboard.marker?.let(app.clipStore::isNew) == false }
    }

    fun hideKeyboard() {
        automation.performGlobalAction(AccessibilityService.GLOBAL_ACTION_BACK)
        eventually({ "the keyboard stays" }) { nodes().isEmpty() }
    }

    private fun ask(box: Box) = onScreen {
        val view = boxes.getValue(box)
        view.requestFocus()
        getSystemService(android.view.inputmethod.InputMethodManager::class.java).showSoftInput(view, 0)
    }

    fun text(box: Box): String {
        var text = ""
        onScreen { text = boxes.getValue(box).text.toString() }
        return text
    }

    fun assertText(expected: String, box: Box = Box.MESSAGE) = eventually({ "expected “$expected”, but it is “${text(box)}”" }) { text(box) == expected }

    val history get() = HistoryStore(java.io.File(app.directory, "history")).all()

    // The keyboard

    private fun nodes(): List<AccessibilityNodeInfo> {
        val found = ArrayList<AccessibilityNodeInfo>()
        fun add(node: AccessibilityNodeInfo) {
            found += node
            for (i in 0 until node.childCount) node.getChild(i)?.let(::add)
        }
        automation.windows.filter { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }.forEach { window -> window.root?.let(::add) }
        return found
    }

    /** On the screen behind the keyboard. */
    fun appShows(text: String): Boolean {
        fun isIn(node: AccessibilityNodeInfo): Boolean =
            node.isVisibleToUser && node.text?.toString() == text || (0 until node.childCount).any { i -> node.getChild(i)?.let(::isIn) == true }
        return automation.windows.any { it.type == AccessibilityWindowInfo.TYPE_APPLICATION && it.root?.let(::isIn) == true }
    }

    private fun node(name: String, canBeTapped: Boolean = false) = nodes().find {
        it.isVisibleToUser && (!canBeTapped || AccessibilityNodeInfo.AccessibilityAction.ACTION_CLICK in it.actionList) && (it.contentDescription?.toString() ?: it.text?.toString()) == name
    }

    fun shows(name: String) = node(name) != null

    /** Where the key or button with this name is, as TalkBack says it. */
    fun find(name: String): PointF = find(name, name)

    /** A letter can turn into its capital, or back, while it is looked for. */
    private fun findLetter(letter: Char) = if (letter == ' ') find("space") else find("$letter", letter.uppercase())

    private fun find(name: String, otherName: String, canBeTapped: Boolean = false): PointF {
        var found: AccessibilityNodeInfo? = null
        eventually({ "no “$name” on the keyboard, only ${nodes().mapNotNull { it.contentDescription ?: it.text }}" }) {
            found = node(name, canBeTapped) ?: node(otherName, canBeTapped)
            // Android remembers where a key was, also when the keyboard grew since: ask again.
            found?.refresh() == true
        }
        return Rect().also(found!!::getBoundsInScreen).run { PointF(exactCenterX(), exactCenterY()) }
    }

    /** Inside the text's own view, before its first letter. */
    fun leftOf(name: String): PointF {
        val middle = find(name)
        return Rect().also(node(name)!!.apply { refresh() }::getBoundsInScreen).run { PointF(left + 5f, minOf(middle.y, top + 50f)) }
    }

    private fun <V : View> View.first(kind: Class<V>): V? =
        if (kind.isInstance(this)) kind.cast(this) else (this as? ViewGroup)?.children?.firstNotNullOfOrNull { it.first(kind) }

    private fun <V : View> inKeyboard(kind: Class<V>, read: (V) -> Unit) = instrumentation.runOnMainSync {
        WindowInspector.getGlobalWindowViews().firstNotNullOfOrNull { it.first(KeyboardView::class.java) }?.first(kind)?.let(read)
    }

    /** In dp, without Android's own bar below. */
    val keyboardHeight: Float
        get() {
            var height = 0f
            inKeyboard(KeyboardView::class.java) { height = (it.height - it.bottomInset) / it.resources.displayMetrics.density }
            return height
        }

    /** The lines on the screen of the text that is edited. Null when one of them is cut off. */
    fun linesInEditor(): IntRange? {
        var lines: IntRange? = null
        inKeyboard(ScrollView::class.java) { scroll ->
            val layout = (scroll.getChildAt(0) as TextView).layout
            val top = scroll.scrollY
            val bottom = top + scroll.height - scroll.paddingTop - scroll.paddingBottom
            val shown = (0 until layout.lineCount).filter { layout.getLineBottom(it) > top && layout.getLineTop(it) < bottom }
            if (shown.isNotEmpty() && layout.getLineTop(shown.first()) == top && layout.getLineBottom(shown.last()) == bottom) lines = shown.first()..shown.last()
        }
        return lines
    }

    /** On the screen, as tall as its glass. */
    fun frameOf(name: String): Rect {
        find(name)
        eventually({ "the menu keeps growing" }) { isMenuStill } // and its rows with it
        return Rect().also(node(name)!!.apply { refresh() }::getBoundsInScreen)
    }

    /** Mochi is in the keyboard, seen or not. */
    val hasMochi: Boolean
        get() {
            var has = false
            inKeyboard(MochiView::class.java) { has = true }
            return has
        }

    fun isEnabled(name: String) = node(name)?.isEnabled == true

    /** What TalkBack says about it besides its name. */
    fun stateOf(name: String): String? = node(name)?.let { AccessibilityNodeInfoCompat.wrap(it).stateDescription?.toString() }

    /** Not a title with the same name: that of the clipboard can still be there when its list is about to close. */
    fun tap(name: String, hold: Long = 40) {
        find(name, name, canBeTapped = true)
        // The menu grows out of the three dots. Until then, another button gets to where this one was.
        eventually({ "the menu keeps growing" }) { isMenuStill }
        tap(find(name, name, canBeTapped = true), hold)
    }

    /** In the menu of the clipboard. The bin it grew out of has the same name. */
    fun tapInMenu(name: String) {
        eventually({ "no menu" }) { isMenuStill && nodes().count { it.isVisibleToUser && (it.contentDescription ?: it.text)?.toString() == name } == 2 }
        val place = Rect().also(nodes().last { (it.contentDescription ?: it.text)?.toString() == name }::getBoundsInScreen)
        tap(PointF(place.exactCenterX(), place.exactCenterY()))
    }

    /** Speaks for so many milliseconds. A busy computer can take seconds to start the microphone, and nothing is heard before. */
    fun dictate(milliseconds: Long) {
        tap(Strings.Voice.dictate)
        find(Strings.Voice.finish)
        SystemClock.sleep(milliseconds)
        tap(Strings.Voice.finish)
    }

    private val isMenuStill: Boolean
        get() {
            var isStill = true
            inKeyboard(MenuView::class.java) { isStill = it.getChildAt(0).scaleX == 1f }
            inKeyboard(Cover::class.java) { isStill = isStill && it.getChildAt(0).scaleX == 1f }
            return isStill
        }

    /** Behind the three dots. */
    fun openClipboard() {
        tap(Strings.Strip.more)
        tap(Strings.Clipboard.title)
    }

    fun tap(at: PointF, hold: Long = 40) {
        val down = SystemClock.uptimeMillis()
        touch(down, MotionEvent.ACTION_DOWN, at)
        SystemClock.sleep(hold)
        touch(down, MotionEvent.ACTION_UP, at)
    }

    /** A quick tap that says when the finger touched, however long the phone takes to handle it. */
    fun lateTap(at: PointF, touchedAt: Long) {
        touch(touchedAt, MotionEvent.ACTION_DOWN, at, time = touchedAt)
        touch(touchedAt, MotionEvent.ACTION_UP, at, time = touchedAt + 40)
    }

    /** Presses the letters, which are found once: looking takes longer than typing. */
    fun type(word: String) {
        val keys = HashMap<Char, PointF>()
        for (letter in word) {
            tap(keys.getOrPut(letter) { findLetter(letter) }, 30)
            SystemClock.sleep(60)
        }
    }

    /** Slides over the letters of [word] at a normal speed. */
    fun swipe(word: String) {
        val points = word.map(::findLetter)
        val down = SystemClock.uptimeMillis()
        touch(down, MotionEvent.ACTION_DOWN, points.first())
        for ((from, to) in points.zipWithNext()) for (step in 1..12) {
            SystemClock.sleep(9)
            val share = step / 12f
            touch(down, MotionEvent.ACTION_MOVE, PointF(from.x + (to.x - from.x) * share, from.y + (to.y - from.y) * share))
        }
        touch(down, MotionEvent.ACTION_UP, points.last())
    }

    private fun touch(down: Long, action: Int, at: PointF, time: Long = SystemClock.uptimeMillis()) {
        val event = MotionEvent.obtain(down, time, action, at.x, at.y, 0)
        event.source = InputDevice.SOURCE_TOUCHSCREEN
        automation.injectInputEvent(event, true)
        event.recycle()
    }

    fun eventually(problem: () -> String, within: Long = 6000, isTrue: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + within
        while (!isTrue()) {
            if (SystemClock.uptimeMillis() > end) fail(problem())
            SystemClock.sleep(50)
        }
    }

    fun assertStays(expected: String, box: Box, milliseconds: Long) {
        SystemClock.sleep(milliseconds)
        assertEquals(expected, text(box))
    }

    private companion object {
        val KEYBOARD get() = "${app.packageName}/com.bivav.micdrop.keyboard.MicDropService"
    }
}
