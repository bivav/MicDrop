# On the watch

A keyboard for Wear OS watches (Galaxy Watch 4 and newer, Pixel Watch), only for talking. The watch records, and MicDrop on the
phone writes: the OpenAI key and the settings never leave the phone. The watch is always dark, and its colours, sizes and texts
are in `shared/design/wear.json`.

```mermaid
flowchart LR
  W[Watch: tap Mochi, talk] -->|the recording| P[Phone: MicDrop]
  P -->|the recording, the key, the settings| O[OpenAI]
  O -->|the text| P
  P -->|the text| W
  W --> B[Typed into the box]
```

## The app on the watch

- MicDrop in the watch's apps gets it ready, a step at a time: Allow the microphone, then Turn on MicDrop in Keyboards (the
  watch's settings), then Choose MicDrop as the keyboard (the watch's list of keyboards).
- It checks again each time it is opened or comes back. Once another keyboard is in use, by mistake or by Use keys, Choose MicDrop
  as the keyboard is there again.
- When all is done it says "Ready: tap a box, and talk", with Change the keyboard under it, to pick another.

## The keyboard

- A tap on a box on the watch brings it up over the whole round screen. Mochi sits in the middle on a floor, with a spotlight and
  its shadow, and breathes. Now and then it peeks.
- Above it, what is in the box so far; with nothing there, the language it writes in.
- A tap anywhere on it starts a dictation, a hold a Raw one. Once there is text, Done at the bottom goes back to the app. It is
  Wear's edge button: rounded on top, following the round edge below, with ✓ and the word.
- Back goes back, as everywhere on the watch: a swipe to the right on Mochi, or the back button, is the app again. From the
  options it is Mochi first. Gone back while it listens, that dictation is finished and written, not lost.
- With animations off Mochi sits still and nothing falls. Where Mochi can't be drawn, there is the mic in its place.
- Watches are 40 to 46 mm. Everything takes the same share of the screen on each: Mochi, the floor and the buttons grow and
  shrink with it. Texts change half as much, so they are easy to read on the smallest.

## Listening

- While it listens the edge of the screen glows pink inwards, as light behind the glass, further in and brighter with the voice,
  and the spotlight grows with it. Mochi is awake and listens. "Tap when you're done" is under it, and Stop at the bottom (the
  same edge button, grey, with ✕) stops without sending anything.
- A tap finishes. Mochi drops straight down onto its floor with a soft glow, and the pink light runs round the edge from where it
  lands. The buzz is the thud.
- While the phone writes, a soft pink light turns slowly round the edge until the text is in, with "Writing…" under it.
- Then the text is in the box, its new words pink for a moment, and Mochi comes back.

## The phone writes

- The recording goes to MicDrop on the phone over the watch's link (Google's Wear OS link, only between a watch and a phone
  with MicDrop signed the same), and only there. The phone sends it to OpenAI as if it were said on the phone: with its key,
  names, cleanup and style, and keeps it in History (or not, as History is set on the phone).
- Raw and the language are the watch's, chosen on its dial or by a hold, for that dictation. The phone's own choices stay.
- The text comes back to the watch, which types it into the box the dictation started in, and into no other.
- The watch never has the key. Without a key on the phone it says "Add your OpenAI key in MicDrop on your phone", and keeps the
  recording. Without MicDrop on the phone, the phone isn't found: "Phone not near".

## When the phone isn't near

- The recording stays on the watch until its text is in. Without the phone, or when writing fails, Mochi waits: "Phone not near",
  or what went wrong, and "Tap to try again". A tap sends the same recording again; ✕ drops it.
- A dictation is never lost: it is dropped only by ✕, or once its text is in.

## Options

- A swipe to the left, or a turn of the bezel, brings the options, as a dial. Six icons sit round the rim: Raw, the language,
  Undo (the last words it typed), Delete a word, Space, and Use keys (the watch's other keyboard).
- Turning the bezel picks one, with a pink arc on the rim over it, and a tick. The middle shows it big, with its name and what
  it will do (Undo shows the words it takes back). A tap on the middle does it; a tap on an icon picks it.
- Raw's middle is pink while it is on. What can't be done now (Undo with nothing to undo) is faint.
- A swipe to the right is Mochi again. So is turning back past Raw, the first.
- Each time the keyboard comes up, it is on Mochi, with Raw picked on the dial: never on the options it was left on.
