package com.bivav.micdrop.app

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.BasicAlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.core.LearnedWords
import com.bivav.micdrop.core.SpokenNames
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings

/** What can be done on the page. [change] is for the user's own words, [correct], [forget] and [clear] for the learned ones. */
class DictionaryActs(
    val change: ((List<String>) -> List<String>) -> Unit, val correct: (String, String) -> Unit, val forget: (String) -> Unit, val clear: () -> Unit,
    val back: () -> Unit,
)

/** The user's own words ([names]), and below them the ones the keyboard [learned]: null until they are read. Opens from Settings. */
@Composable
fun DictionaryScreen(names: List<String>, learned: List<String>?, acts: DictionaryActs) {
    var searched by rememberSaveable { mutableStateOf("") }
    var changing by rememberSaveable { mutableStateOf<String?>(null) }
    var correcting by rememberSaveable { mutableStateOf<String?>(null) }
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    val swiped = remember { mutableStateOf<String?>(null) }
    val words = searched.trim()
    val isSearching = words.isNotEmpty()
    fun found(all: List<String>) = if (isSearching) all.filter { it.contains(words, ignoreCase = true) } else all
    val yours = found(names)
    val others = found(learned.orEmpty())
    // Each row is an item of its own: there can be thousands.
    CardScreen(Strings.Dictionary.title, back = acts.back, gap = 0.dp) {
        item(key = "search") { Card { Field(searched, { searched = it }, hint = Strings.Dictionary.search, name = Strings.Dictionary.search, isOneLine = true) } }
        if (!isSearching || yours.isNotEmpty()) {
            heading(Strings.Dictionary.yours, names.size)
            if (!isSearching) item(key = "field") {
                Part(isFirst = true, isLast = yours.isEmpty()) {
                    WordField { typed ->
                        acts.change { SpokenNames.adding(typed, it) }
                        SpokenNames.left(typed, SpokenNames.adding(typed, names))
                    }
                }
            }
            itemsIndexed(yours, key = { _, word -> "yours $word" }) { i, word ->
                Part(isFirst = isSearching && i == 0, isLast = i == yours.lastIndex) {
                    val edit = Act(Strings.Dictionary.edit, LineIcon.PENCIL) { changing = word }
                    val delete = Act(Strings.Dictionary.delete, LineIcon.TRASH_2, isDestructive = true) { acts.change { it - word } }
                    Swiped("yours $word", swiped, listOf(delete), edit.act, tapName = edit.name, heldActs = listOf(edit, delete)) { Word(word) }
                }
            }
            note(Strings.Dictionary.yoursHint)
        }
        if (!isSearching || others.isNotEmpty()) {
            heading(Strings.Dictionary.learned, learned?.size ?: 0)
            if (learned?.isEmpty() == true) item(key = "nothing") {
                Part(isFirst = true, isLast = true) { CardRow { Text(Strings.Dictionary.nothingLearned, color = Design.Color.secondaryText.shown) } }
            }
            itemsIndexed(others, key = { _, word -> "learned $word" }) { i, word ->
                Part(isFirst = i == 0, isLast = i == others.lastIndex) {
                    val edit = Act(Strings.Dictionary.edit, LineIcon.PENCIL) { correcting = word }
                    val delete = Act(Strings.Dictionary.delete, LineIcon.TRASH_2, isDestructive = true) { acts.forget(word) }
                    val add = Act(Strings.Dictionary.add, LineIcon.PLUS) { acts.change { SpokenNames.adding(word, it) } }
                    // A full list takes no more.
                    val swipedActs = if (names.size < SpokenNames.MOST) listOf(add, delete) else listOf(delete)
                    Swiped("learned $word", swiped, swipedActs, edit.act, tapName = edit.name, heldActs = listOf(edit) + swipedActs) { Word(word) }
                }
            }
            note(Strings.Dictionary.learnedHint)
        }
        if (!isSearching) item(key = "clear") {
            Column(Modifier.padding(top = 20.dp)) { Card { ButtonRow(Strings.Dictionary.clear, isDestructive = true) { asksToClear = true } } }
        }
        if (isSearching && yours.isEmpty() && others.isEmpty()) item(key = "not found") {
            Text(Strings.History.notFound(words), Modifier.fillMaxWidth().padding(top = 40.dp), color = Design.Color.secondaryText.shown, textAlign = TextAlign.Center)
        }
    }
    if (asksToClear) Question(Strings.Dictionary.clearQuestion, Strings.Settings.clear, acts.clear) { asksToClear = false }
    changing?.let { word ->
        Changing(word, Strings.Dictionary.editHint, { it.isNotBlank() }, { typed -> acts.change { SpokenNames.changing(word, typed, it) } }) { changing = null }
    }
    correcting?.let { word ->
        // It keeps its capitals for good: none may come from the keyboard.
        Changing(word, Strings.Dictionary.learnedEditHint, { LearnedWords.word(it) != null }, { acts.correct(word, it) }, KeyboardCapitalization.None) { correcting = null }
    }
}

private fun LazyListScope.heading(title: String, count: Int) = item(key = title) {
    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 7.dp).semantics(mergeDescendants = true) { heading() }) {
        Note(title, Modifier.weight(1f))
        if (count > 0) Note("$count")
    }
}

private fun LazyListScope.note(text: String) = item(key = text) { Note(text, Modifier.padding(start = 16.dp, end = 16.dp, top = 7.dp)) }

/** One row of a card whose rows are items of the list. */
@Composable
private fun LazyItemScope.Part(isFirst: Boolean, isLast: Boolean, row: @Composable ColumnScope.() -> Unit) {
    val top = if (isFirst) 24.dp else 0.dp
    val bottom = if (isLast) 24.dp else 0.dp
    Column(Modifier.animateItem().fillMaxWidth().clip(RoundedCornerShape(top, top, bottom, bottom)).background(Design.Color.card.shown)) {
        if (!isFirst) Line()
        row()
    }
}

/** What a row says, with a pencil: a tap edits it. */
@Composable
private fun Word(word: String) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    Text(word, Modifier.weight(1f))
    Symbol(LineIcon.PENCIL, Design.Color.secondaryText.shown, Design.Size.iconSmall.dp)
}

/** Asks for another spelling. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Changing(
    word: String, about: String, canSave: (String) -> Boolean, save: (String) -> Unit, capitals: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    close: () -> Unit,
) = BasicAlertDialog(close) {
    val typed = rememberTextFieldState(word)
    Form(Strings.Dictionary.editTitle, about, canSave(typed.text.toString()), { save(typed.text.toString()) }, close) {
        FormField(typed, Strings.Dictionary.editField, Modifier.focusRequester(focused()), capitals = capitals)
    }
}

/**
 * The field for a new word. It stays open after Done, for the next one. Whoever leaves it added what is in it. [add] answers with
 * what there is no room for: that stays in the field.
 */
@Composable
private fun WordField(add: (String) -> String) {
    val focus = LocalFocusManager.current
    val activity = LocalActivity.current
    var typed by rememberSaveable { mutableStateOf("") }
    val take by rememberUpdatedState { typed = add(typed) }
    var isWriting by remember { mutableStateOf(false) }
    // Another page takes this one's place without the field losing the focus first.
    DisposableEffect(Unit) { onDispose { if (typed.isNotBlank() && activity?.isChangingConfigurations != true) take() } }
    Field(
        typed, { typed = it.replace(Regex("[\\r\\n]+"), ", ") }, hint = Strings.Dictionary.field, name = Strings.Dictionary.field,
        Modifier.onFocusChanged {
            if (isWriting && !it.isFocused) take()
            isWriting = it.isFocused
        },
        isOneLine = true,
        KeyboardOptions(KeyboardCapitalization.Words, autoCorrectEnabled = false, imeAction = ImeAction.Done),
        KeyboardActions(onDone = { if (typed.isBlank()) focus.clearFocus() else take() }),
    )
}
