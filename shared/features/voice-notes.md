# Voice notes

Read what someone said in a voice note, without listening to it, and answer in the same chat. In WhatsApp, or any app that can share a
sound file, share it to MicDrop. Made for Nepali and Hindi, which the chat apps don't write down.

## Share one

MicDrop is among the apps that a sound file can be shared to. The app doesn't open: the file is saved, and the other app is there again
by itself. A tap on the message box then opens the keyboard with the note above the keys: a phone doesn't let one app open the keyboard
in another. Some apps bring back a keyboard that was open before; WhatsApp on the iPhone doesn't. Several can be shared at once.

On the iPhone, iOS shows a sheet while the file is saved, and it closes by itself. VoiceOver says that it is saved. Android shows nothing
but a short message over the other app.

The file is copied. The one in the other app stays as it is. On the iPhone, a kind of sound that OpenAI doesn't take is made into one
that it does. What takes the file asks OpenAI nothing. On the iPhone it can't read the OpenAI key and doesn't touch History: it puts the
file in a folder, from where the keyboard or the app moves it to History, whichever is opened first.

## Read it above the keys

When the keyboard opens next, the note is above the bar, and is written down at once. The keyboard is taller for it, so every key and the
mic stay: the answer can be typed or said while the note is there. Up to `voiceNoteLines` lines, and it scrolls. Several are below each
other, the oldest first.

It stays when the keyboard is closed and opened again, until ✕ is tapped or `voiceNoteShown` after it was shared. When it can't be
written down, it says why, with Retry. It isn't there in password boxes, in emoji search and while a copied text is edited. Nothing of it
is typed.

## What it says

The words as they were said, not tidied and not translated, also when [Always Write In](settings.md#always-write-in) has a language: they are
someone else's. Nepali and Hindi are in English letters, as in Raw. "In Nepali" at the
end is part of what they said, not a command. No words are learned from it.

## Where it stays

In History, for as long as the dictations but apart from them: once there is one, the page has Dictations and Voice Notes to choose from.
Copy is below it. The sound is deleted once it is written down. When that failed, it is kept, and can be tried again. With
[History off](history.md#turned-off) it is there to be read, and is deleted when the app is opened `voiceNoteStays` or more after it was
shared.

It is sent to OpenAI and nowhere else, and only because it was shared to MicDrop. It costs as much as a dictation of the same length.

## When it can't be read

A file that isn't sound, or that can't be read, isn't kept. Neither is one of more than 25 MB, which is the most OpenAI takes. A
message says so.
