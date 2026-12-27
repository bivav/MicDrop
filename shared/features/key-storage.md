# The OpenAI key

The most sensitive thing in the app. Ask the owner before changing anything here.

## Keep it safe

- It is typed in the app only, never in the keyboard, and is stored encrypted so that only MicDrop can read it.
- It never appears in logs, errors or pictures, and never moves to another device.
- After saving, only its last four characters are shown.

## Check it

Saving checks the format, and then asks OpenAI whether it works, has credit and is allowed. The answer says what to do.

The iPhone remembers why OpenAI refused the key (never the key with it), so that setup still says so after a restart. While it is
refused, the app asks again each time it comes to the front, because credit may have been added. Without a connection it stays refused.

## Send it only to OpenAI

Over HTTPS, and never along with a redirect to somewhere else.
