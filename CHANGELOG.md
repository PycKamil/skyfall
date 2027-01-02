# Changelog

## Unreleased

- **Dictate into any app:** record a key of your own in Settings › Voice, hold it and talk, or
  say "Hey Skyfall, dictate". The bar shows your words; let go or pause, and they are typed
  where your cursor is. You choose how long a pause is: 0.5, 1.5 or 3 seconds. Skyfall's
  language model can take out ums and repeats first. The menu bar has your last ten
  dictations, to type or copy again, until Skyfall quits. Names it gets wrong go in your own
  word list.
- **Connect T3 Code in Settings › Agents:** Skyfall detects T3 Code on this Mac and adds or
  removes its `mcpServers.skyfall` stdio entry in `~/.t3/userdata/settings.json` (respecting
  `T3CODE_HOME`), keeping unrelated settings and permissions untouched.
- **Fix:** a web address keeps the case of its path, so a YouTube link opens the right video.
  "Open report.pdf" is no longer a website, searches keep "&", "+" and "=", and addresses
  such as localhost:3000 and 192.168.1.1 open.
- **Fix:** "Make this window half as wide" says that Skyfall can't resize a window by an
  amount, instead of clicking the zoom button, which made it full screen.
- **Fix:** "You made it full screen, can you undo that?" leaves full screen or returns the
  window to its previous size, instead of clicking something unrelated.
- **Finds more controls in Finder, Notes, System Settings, Calendar and Freeform:** Skyfall
  now knows what their common controls do, so "change the screen resolution" finds Displays
  and "attach a photo" finds Media, although the request does not use the control's name.
- **Fix:** "Schedule a meeting" in Calendar clicks Add Event, not Inbox.
- **Fix:** An app that hangs holds Skyfall up for less time: it no longer asks again for each
  detail of a control when the app does not answer.

## 0.4.1 — 2026-12-29

- **Peel Listen speech engine (optional, English only):** a 71 MB model that uses less memory
  than Parakeet, is faster, and did better on short commands in noise in our tests. Choose it
  in Settings › Voice or during setup. Parakeet stays the default.
- **Settings › Models has a view for each kind of model:** the language model, speech
  recognition and spoken replies. Speech engines are one list, where you download one and
  change to it. Setup and Settings now say which languages Parakeet understands.
- **Fix:** Settings › Voice no longer lets you choose a speech engine whose model is not
  downloaded, which ended in an error.
- **Korean:** Settings › General › Interface Language has Korean. Skyfall follows macOS
  there, so on a Mac in Korean it is on from the start.
- **Fix:** Hold-to-talk captures Option-Space and releases the microphone when you let go,
  without typing a space into the app you are using.
- **"Ignore sound from this Mac" works with any microphone:** until now it did nothing with a
  USB or Bluetooth microphone chosen in Settings. Skyfall now takes most of a video or of
  its own replies out of that microphone's sound itself, on this Mac. Speak louder than the
  video; loud music still gets in the way. It needs Screen Recording, which
  is how it learns what the Mac plays; macOS shows its recording sign while sound plays.
- **Fix:** with spoken replies on, the answer card stays up while the answer is being
  read out, and for two seconds after, instead of closing mid-sentence.
- **Fix:** "Show me the Plugins button" points at the one control called "Plugins"
  instead of clicking it, and "Where is…" that finds nothing asks instead of clicking
  something.
- **Fix:** "Open my browser" opens the browser set as default in macOS, not always Safari,
  in every language Skyfall takes requests in.
- **Fix:** a question such as "Is there a login button?" is answered instead of getting
  "Which app did you mean?" when it was first taken for a request to open something.
- **Fix:** Skyfall asks which control you mean when it is not sure or two have the same
  name, instead of clicking one of them, and your "yes" goes on with the whole request.
- **Fix:** searching finds the page's own search box on sites such as YouTube and GitHub.
- **Fix:** the beginning of a sentence said right after another one is no longer lost.
- **Fix:** a short loss of the connection no longer stops a model download: Skyfall tries
  again and goes on where it was. When the connection stays away it says so, once.
- **Later steps see all of a large screen:** when nothing among the 51 best matches
  fits, the rest is looked through as well, as the first step already did.
- **More risky buttons ask first in Spanish:** "Cancelar suscripción", "Bloquear al
  remitente", "Reiniciar", "Cerrar cuenta", "Reservar", "Suscribirse" and others.
- **Fix:** "Montre-moi mon panier" points at the cart, as "Show me…" does, instead of
  clicking it.
- **Fix:** dragging the bar to the top of the screen while the card closes no longer cuts
  the card off; the bar moves up once the card is gone.
- **Fix:** a scroll goes to the window you work in, not to a small helper window of the same app.
- **Fix:** clicks open projects in IntelliJ IDEA and work in other apps that ignored them,
  and a visible row of a list gets a real mouse click.
- **More commands Skyfall won't type:** a download that is saved and then run, text decoded
  with `base64` and run, shell commands inside `osascript`, `find … -delete`, and `diskutil`
  commands that erase a disk.
- **Many more commands in Chinese:** open and quit apps ("打开微信", "切换到 Safari",
  "退出微信"), scroll, zoom, tabs and windows, copy and paste, keys, typing and searching,
  "发送按钮在哪里", and two commands in one, such as "打开 Safari 并向下滚动". A comma after
  "请" or "帮我" is fine.
- **A confirmed click or text is checked again:** when the button or field is gone after you
  confirm, or a new one like it has appeared, Skyfall cancels instead of acting on the wrong one.
- **Fix:** when only part of a field's name matches, Skyfall asks before typing: text for
  "shipping city" no longer goes into "Billing City".
- **Fix:** "Click Start Test and then click End Test" does both steps. A word shared by two
  buttons made the second one look done.
- **Fix:** "Learn piano" clicks the Piano Lessons button on the screen instead of asking which
  app you mean, and "Start the timer" no longer opens Time Machine.
- **Fix:** Finder is found by its English name on a Mac in another language.
- **Fix:** an app that was opened or quit while Skyfall runs is noticed right away.
- **Coding agents:** Skyfall accepts MCP 2025-11-25, and a call with a missing argument
  returns a tool error, so the agent can see it and correct the call.
- **Fix:** Chinese labels with an icon beside them are found in apps that draw their own controls.

## 0.4.0 — 2026-12-25

- **New language models without a new app:** once a day Skyfall looks for a newer language
  model. A blue dot on the menu bar icon and Settings › Models offer it, and nothing is
  downloaded before you click Update. Skyfall works with the old model meanwhile, tries the
  new one when it is idle, and keeps the old one if the new one fails. "Check for updates
  automatically" in Settings › About turns this off as well.
- **A better language model for new users:** setup downloads version 1.1, which finds buttons
  on screenshots almost twice as often. If you have 1.0, Skyfall offers you the update.
- **Connect a coding agent with one click:** Settings › Agents finds Claude Code, Codex and
  Cursor on this Mac, and Connect adds Skyfall to the agent's own settings; no command to
  copy. Other agents still get the JSON to paste.
- **One list of agents:** Settings › Agents shows each agent once, right under the switch,
  with its sessions and limits; Limits and Remove are in its ⋯ menu. While agents are off
  the rest of the tab is hidden.
- **Agents ask for each step in a code editor:** Xcode, VS Code, Cursor, Zed, the JetBrains
  apps and others can run commands, so each click, key and text of a coding agent there
  waits for your click, and the question shows the text. Your own requests work as before.
- **More commands Skyfall won't type:** `rm -r -f` and other spellings of `rm -rf`, and
  downloads that are run at once, such as `curl … | bash`. The old check missed them.
- **Faster answers:** written answers take about a third less time, and finding a button
  on the screenshot about a fifth less (M5 Max). A small drafter that was already in the
  model file guesses the next words and the model checks them, so only the
  wording may differ slightly. Settings › Models turns it off.
- **Clicks on text the app does not describe:** some apps leave buttons out of what they
  tell macOS. "Click Reject all" was then turned down with the button in plain sight,
  unless the request said "button" or "icon". Now Skyfall reads the text in the front
  window and picks the line that fits, in all six languages. "Click the button to remove
  this sheet" finds "Delete Sheet" too; when the words differ, it asks before it clicks.
  Needs Screen Recording, as before.
- **Qwen3-ASR speech engine (optional):** writes down Mandarin, English and the two mixed
  in one sentence. Few requests in Mandarin are carried out yet: "打开 Safari" is not. Settings › Voice has it, after an 880 MB download. Parakeet stays the
  default, and when only one of the two is installed, Skyfall uses that one.
- **Names on the screen are heard better:** with Apple SpeechAnalyzer, the names in the
  front window, such as people, channels and buttons, are given to the recognizer as
  hints. They are read on this Mac only, while Skyfall listens for a request.
- **Ardia:** "new tab", "reload", "go back" and the other browser commands work at once
  in the Ardia browser, Skyfall reads the pages open in it, and "open github.com in Ardia"
  opens them there.
- **Polish:** Settings › General › Interface Language has Polish. Deleting, sending,
  paying and the like ask for Confirm in Polish apps too, "tak" or "nie" answers a
  question, "przestań" stops a running request, and apps are known by their Polish names.
  "Otwórz Safari", "przewiń w dół", "nowa karta", "wstecz", "kopiuj" or "wyszukaj koty na
  YouTube" work at once, as they do in English. Spoken replies stay in English.
- **Spanish:** "abre Safari", "baja", "nueva pestaña", "copia" or "busca gatos en YouTube"
  work at once. Deleting, sending, paying and the like ask for Confirm in Spanish apps too,
  "sí" or "no" answers a question, "para" or "detente" stops a running request, and apps
  are known by their Spanish names. The interface and spoken replies stay in English.
- **Voices for spoken replies:** an answer is read by a voice of its own language: a Polish
  one no longer sounds English. A voice you choose reads its language, and ▶ next to it
  plays a sample. Kokoro, a more natural voice for English and Chinese, is an optional
  download in Settings › Models; pick it under Voice › Replies.
- **Fix:** with Speak replies on, Skyfall could take its own voice for a request: "Done —
  pressed Command T" was heard as "Done. Press." and pressed Return. A piece of a longer
  answer could start a request too. Through speakers, only "stop", "yes" and "no" count
  while Skyfall speaks; on headphones you can still talk over it. Keys are said by name now, "Command T".
- **Fix:** Kokoro reads whole answers. It did not know "emails", "apps" or "GitHub", and
  the system voice took over in the middle of a reply.
- **Fix:** a hum, a "thank you" or a noise could press Return, which sends a message in a
  chat, and "bye" offered to quit the app. A key is pressed only when the request can mean it.
- **Fix (agents):** a password an agent typed into a web page in Chrome was kept in the
  history, in the name of the step. If that happened to you, clear the history in
  Settings › Privacy. A step that was refused is no longer reported as done too.
- **More risky buttons ask first:** "Check out", "Merge pull request", "Deploy", "Shut
  Down", "Move to Bin", "Cancel subscription", "Close account" and others, and the
  common words in German, French, Italian, Portuguese and Dutch.
- **Risky actions in French:** deleting, sending, paying and the like ask for Confirm in
  French apps too, "oui" or "non" answers a question, "arrête" or "attends" stops a
  running request, and apps are known by their French names. A control on the screen goes
  before a translated name: "open plans" clicks a "Plans" link, and opens Maps without one.
- **Fix:** "click Threads" in Slack only highlighted the row and said it was done. Rows in
  web pages and in apps built on them now get a real mouse click.
- **Fix:** "What reminders do I have?" could get "I do not have access to your personal
  reminders" with the reminders on the screen. Questions about your own things are now
  answered from what the screen shows.
- **Fix:** "What notes do I have?" or "Read me my reminders" got "Which app did you mean?",
  and "What emails do I have?" could click the inbox. They are answered from the screen now.
- **Fix:** answers about lists and tables keep each row together. "What do I have to do at
  10?" could give the reminder below the right one, and an unpaid customer could be
  reported as paid.
- **Fix:** asking for all your reminders, notes and the like works in Polish, Spanish and
  German too: "Jakie mam przypomnienia?" was only repeated back. When the screen shows none
  of what you asked for in English, the answer says so.
- **Fix:** a long status or window title no longer stretches the bar across the screen.
  A long error keeps its whole instruction: it wraps onto a second line instead.
- **Fix:** "Open Dia" did nothing while Dia was already open: the helper app inside it
  runs under the same name, so the name meant two apps. Such helpers are no longer listed.
- **Fix:** with several displays, the pointer and the ring around a click are in the right
  place on each of them. They were off on every display but the main one, and the bar could
  come up on a display without the app.
- **Fix:** with a display that reaches below the main one, Skyfall could look at the wrong
  display when the app in front had no window.
- **Fix:** a tooltip is no longer taken for the window in front, and a question Skyfall is
  unsure about is answered instead of asked back.
- **Fix:** "Close this Activity Monitor window" now closes the window only when that app
  is in front; requests about another app or several actions are left to the planner.
- **Fix:** Terminal is recognized in every language of macOS. Under names such as
  "Терминал" or "ターミナル", coding agents could work in it, and typing or pressing Return
  there for you did not always ask first. Typing in Ghostty, WezTerm, Hyper, Tabby and Rio
  now asks too.
- **Fix:** coding agents can no longer read Proton Pass and Strongbox, and other password
  managers are recognized by more than their name.
- **Fix:** Return in Mail and Messages asks first in every language of macOS. Under names
  such as "Почта", "Nachrichten" or "Messaggi" it could send without asking.
- **Fix (agents):** a click or scroll of an agent could land in another app's menu or menu
  bar popover that lay over the control. It is refused now, as with ordinary windows.
- **Fix:** typing into password fields and some web fields no longer drops the text
  while reporting it as typed, and typing into a filled web field no longer wipes what
  was already there unless the whole field is selected.
- **Fix:** typing replaces the text you selected in a web field instead of adding to it,
  a new password replaces the one the browser filled in, and text in a web page's field
  you had not clicked is kept.

## 0.3.3 — 2026-12-24

- **Fix:** checking for updates failed with "The data couldn't be read because it isn't in
  the correct format". The speech models were in the same place as the app's versions, and
  Skyfall took them for one. They have a place of their own now.

## 0.3.2 — 2026-12-24

- **Fix:** the Parakeet voice model could not be downloaded: "The downloaded file didn't
  match its checksum". The file had been replaced where Skyfall got it from. The speech
  models now come from Skyfall's own releases, where they stay as they are.

## 0.3.1 — 2026-12-24

- **Simplified Chinese interface:** Settings › General › Interface Language switches
  between English and Simplified Chinese, or follows the system. Spoken replies stay
  in English.
- **Risky actions in Chinese and Korean:** deleting, sending, paying and the like now
  ask for Confirm there too, as they did in English, and coding agents are kept out of
  Terminal under its Chinese name. "停止" or "그만" stops a running request. Speech in
  these languages needs Apple SpeechAnalyzer with the language chosen in Settings ›
  Voice.
- **Korean requests:** "슬랙 열어줘" opens Slack, app names work in Korean and as
  nicknames, and "네" or "아니요" answers a question.
- **Move the window:** "put this window on the left half", "snap to the top right",
  "maximize this window", "center the window" and "put the window back" choose the
  command macOS has for it in the Window menu, without asking the model. English only,
  and only in apps that have those commands.
- **The bar keeps out of the way:** it folds to its small icon while nothing goes on,
  also with the microphone on or all apps allowed, and opens when you speak or type.
  Settings › General hides the icon too, or keeps the whole bar open as before.
- **Fix:** "Show/Hide bar" in the menu bar menu did not keep the bar hidden while the
  microphone was on.
- **Ignore sound from this Mac (off by default):** a video or a call playing on the Mac
  is no longer taken for you. Settings › Voice turns it on. It uses the echo
  cancellation that spoken replies already had, so it needs the microphone chosen in
  Sound settings, and does nothing about a TV or other people in the room. Settings
  says so when it doesn't work with your microphone.
- **Voice input stays off when you turn it off:** done while the microphone was still
  starting, Skyfall went on listening. A microphone chosen in that moment is no longer
  missed either.
- **Adding in Calculator:** "add seven and four" works with number words too, and an
  unfinished number on the display is cleared first.
- **Fix:** "open example.com in Safari" opened the page in the default browser. It now
  opens in the browser you name.
- **Fix:** with several commands in one request, a later one could type the wrong text
  or crash Skyfall, as in "scroll down and type Hello World".
- **Fix:** opening an app that runs without a window brings its window back.
- **Fix (agents):** an agent held to certain apps could learn what you clicked in other
  apps, which other app covered a click, and whether another app was running.
- **Fix:** a click of yours on a control of the same name in another app counted as the
  step Skyfall was waiting to do.
- **Slightly faster:** reading a window takes fewer round trips.

## 0.3.0 — 2026-12-23

- **"This" is what's under the mouse:** point at a button and say "click this" or
  "what does this do?". It works for icons without a visible name and for one of
  several buttons with the same name, and needs no model. A button the app gives no
  name asks before it is clicked. Settings › Pointing turns each off.
- **"Hey Skyfall":** a third way to listen. Only what follows the phrase is a
  request, so talk in the room starts nothing; "stop" and a yes or no to a question
  still work without it. Settings › Voice also lets the name alone be enough, or
  skips the phrase for 10 or 30 seconds after a request. In loud noise it can miss
  the phrase.
- **Coding agents (off by default):** Claude Code and other tools that speak MCP can
  read a window through Skyfall and click, type, press keys and scroll in it. They
  can't approve anything: unless you change it you click Allow for each app, until the
  agent disconnects, and you always confirm risky steps, including buttons like "Allow".
  Terminals, System Settings and password apps are off limits. Settings › Agents
  switches it on, limits it to reading, and has the setup command.
  Reading gives the window from top to bottom, with each text next to its control,
  and can search it and the menus. Each control has an id, and a click goes to that very
  control or nowhere. Agents can also draw with the mouse inside a drawing area, and see
  a picture of a window if you turn that on. After a click that opens a page in Safari or Chrome, the agent
  hears back when the page is there. An agent that presses Return where that can send
  something needs your click. While macOS asks for a password or a permission, agents
  can do nothing. Settings › Agents
  lists the agents that are connected now, where they work and how much they asked for;
  the menu bar menu says so too.
- **Limits for each agent:** Settings › Agents can hold one agent to reading, to certain
  apps, or to a time after which it can do nothing. Limits only narrow what all agents
  may do, and go by the name the agent gives itself.
- **Second opinion on agents' steps:** the model on this Mac looks at clicks, typing and
  web addresses that the rules let through, and has you asked when it is not sure. It
  never approves anything. Settings › Agents turns it off.
- **One Skyfall at a time:** a second copy, also of another version, says that Skyfall
  is already running and quits. Two copies would both listen and click.
- **History says what you confirmed:** a step you approved shows whether it was by click
  or by a yes.
- **Fix:** a program could pass off its own click on Confirm or Allow as a click of the
  mouse. Now only a click that no program sent counts. If a mouse utility or a remote
  desktop sends your clicks, Skyfall says so and you need the mouse or trackpad itself.
- **Fix:** VoiceOver finds the Confirm and Allow buttons. They still need a real click.
- **Fix:** with the typing field open, a page an agent opened could go straight back
  behind the app that was in front before.
- **Fix:** "type amazon.com in the search field and press Return" typed and then
  stopped. A key asked for after another step is now pressed.
- **Fix:** switching to another app while an agent was drawing left the mouse drawing
  over that app. Skyfall now lets go, and draws the rest when you go back.
- **Agents leave your mouse alone:** they press buttons without moving it, where the app
  allows that, and your moving it no longer interrupts them. Drawing, scrolling and some
  clicks still need it: Skyfall waits until you are not using it, puts the pointer back
  afterwards, and lets go when you want it in between. Drawing is about three times as fast.
- **Fix:** pressing Tab was shown as "T".
- **Fix (voice):** saying "stop", "wait" or "cancel" while Skyfall was working was
  usually ignored, because the speech engine writes "Stop." with a full stop. It
  now stops, also for "stop it", "no, stop", "hold on" and "never mind".
- **Menu commands:** saying the exact name of a command in the app's menus, such as
  "export as PDF" or "actual size", chooses it without opening the menu, moving
  the pointer or asking the model. Commands that delete or send still ask first.
- **Correct yourself:** "open Safari, actually open Notes" opens Notes. "No wait",
  "I mean", "sorry" and "scratch that" work too; words to be typed or sent stay as
  spoken. While Skyfall asks or works, "no, click Print instead" drops that and does
  the new thing, which asks for its own confirmation when it needs one.
- **Speak replies:** Skyfall no longer takes its own voice for a request. Saying
  "stop" while it talks still works.
- **Slightly faster voice requests:** planning begins when you fall silent, not
  300 ms later. Requests the model decides start about 0.1 s sooner.
- **Buttons only a screenshot shows:** when the button's name is written on it,
  Skyfall reads it there in under 0.1 s instead of asking the model for 0.8 s.
- **Covered buttons:** when another app's window covers the place to click, Skyfall
  says so instead of clicking that window.
- **Pause and Resume:** Skyfall goes on from what you did in between. A step you did
  yourself is not repeated.
- **Skyfall's cursor:** a pointer with a tag now says what Skyfall is doing, such as
  "Clicking" or "Typing", and "Click New Folder" while it only shows or asks. It
  follows every step of a task, not only the first. Settings › Cursor
  has two other styles (Ring, Glow), a color, a size and whether it glides.
- **Never act in:** Settings › Actions has a list of apps that Skyfall never opens,
  clicks or types in, also with "allow in all apps" and "never ask". It can still
  read them to answer a question.
- **Fix (voice):** voice input turned off in Settings, the menu or the bar was on again
  after a restart. It now stays off. Typing a request still mutes only until then.
- **Microphone:** Settings › Voice picks the microphone and shows its level. While the
  chosen one is not connected, Skyfall uses the system's.
- **Speech language:** Apple SpeechAnalyzer can listen for other languages than
  English. The instant commands and the check for risky buttons still know English only.
- **Speech corrections:** two fields for each, "When Skyfall hears" and "You mean",
  replace the text box that expected lines in a certain form. A correction now
  matches whole words only: one for "no" used to change "now" too.
- **Spoken replies:** choose the voice and the speed, with a preview.
- **History:** the new Privacy tab turns it off, deletes old entries after a time you
  choose, and clears it.
- **Settings › General:** start at login, and whether macOS lets Skyfall use
  Accessibility, Screen Recording and the microphone.

## 0.2.7 — 2026-12-23

- **Fix (closing):** "close this tab please", "close that tab" and "close this
  window" could quit the whole app. They now close the tab or window, and a name
  that is no app ("close this popup") never quits anything.
- **Fix (questions):** "what is this page about?" asked soon after another request
  could click a button, such as one with "Chat" in its name. A question is no
  longer taken as pointing back at the last request.
- **Everyday wording:** commands work with "please", "thanks" or "!" after them.
  "Go to the next tab", "open another tab" and "open a new window" need no model, and
  "press 7, 8, 9" presses all three keys.
- **Answers appear as they are written:** the first words of an answer show after
  about 0.3 s instead of 2 s (M4 Pro, a question about a web page). The whole
  answer takes as long as before.
- **Settings in tabs:** General, Actions, Voice, Models and About replace the one
  long page.
- **Models in Settings:** each model has its own Download, Pause, Resume and Remove.
  A second download waits for the first.
  Remove asks first, and setup no longer calls a removed model installed.
- **Shorter menu:** "Manage downloads…" is gone and "Run onboarding again…" moved to
  Settings › About.
- **Fix (typing):** "Type a request…" puts the cursor in the field right away.

## 0.2.6 — 2026-12-22

- **Fix (confirmations):** a click on Allow Once, Always Allow or Confirm could be
  refused with "hardware input required" while Skyfall was busy.

## 0.2.5 — 2026-12-22

- **Updates:** Skyfall looks for a new version on GitHub when it starts and once
  a day, and offers it in a small window. Update and Relaunch installs it. Settings
  turns the check off; the menu has "Check for Updates…".
- **Never ask:** a new choice under "When Skyfall finds an action" turns off every
  confirmation, also before sending, deleting and buying. It is off by default.

## 0.2.4 — 2026-12-22

- **Live mode is gone; Skyfall asks instead.** The first time it wants to click
  or type in an app, the card asks: Allow Once, Always Allow or Just Show Me.
  Before, it only showed the action unless a switch in Settings was on, and
  Confirm did nothing without it. Sending, deleting and buying still need their
  own confirmation. Settings and the menu bar have "When Skyfall finds an
  action": ask for each app, only show me, or allow in all apps. If you had
  Live mode on, you keep "allow in all apps"; if not, Skyfall now asks.
- **Fix (voice):** after setup downloaded the speech models, the bar kept saying
  they were not installed and voice stayed off until Skyfall was restarted. It
  now starts as soon as they are there, and so does an engine chosen in setup.
- **Fix (spoken replies):** Skyfall said "Done" for an action it had only shown.
- **Setup:** the Download button is always on screen. It sat at the end of the
  scrolling model list; now every step keeps its main button in the bar at the
  bottom, with the download's progress, speed and time left, and says why when
  the button is off. Steps have a Back button and a cleaner layout.

## 0.2.3 — 2026-12-22

- **Fix (voice, Live mode):** saying "no", "nope" or "nah" to a confirmation
  approved the action when it was one that can be undone. Any reply with a no in
  it, such as "yeah, no" or "don't do it", now cancels. Found by @Kimsclub85
  ([#1](https://github.com/PycKamil/skyfall/issues/1)).
- **Confirmations:** Return and ⌘Return in Outlook and Teams need one.
- **Fix:** "the" and helper programs inside other apps are no longer taken for
  an app.
- **Fix (Live mode):** after a click on Confirm, letting go of the button or
  moving the pointer away paused the plan with "you took over". A new click, a
  key or a scroll still pauses it at once, and movement does after 1.5 seconds.
- **Fix:** polite requests ("could you open Safari, please?", "bring up Safari")
  ended in "Which app did you mean?".
- **Fix:** an app is found when its name is heard with a space ("dark line" for
  Darkline) or slightly wrong ("calculater").
- **Confirmations:** "close Safari" and "quit Safari" run without one; the app
  still asks about unsaved work itself. A bare "quit", or a ⌘Q that would land
  in another app than the one named, still asks.
- **Confirmations:** opening an app on the way to a risky step is no longer
  confirmed separately.
- **Confirmations:** a button that changes a default, gives a permission or
  installs something needs one, unless the request asks for that.
- **Fix:** on a screen taller than 900 points, controls low in a window were
  taken for the Dock, so Skyfall asked before clicking them.
- **Fix (voice):** the speech detector grew less sensitive the longer it ran, so
  after a few seconds of quiet the first words of a request, or all of it, were
  lost. It now starts afresh while nobody speaks. Together with more audio
  around each request, wrong words fell from 33 % to 13 % and from 30 % to 15 %
  on two sets of recorded commands (244 in total, 5 s of quiet before each).
- **Fix (voice):** a microphone with three or more channels, or one that is not
  on the first channel, was silent for the speech recognition.
- **Voice:** listening goes on when the input device changes, for example when
  headphones connect.
- **Voice (Apple speech engine):** it knows the names of the installed apps, and
  no longer loses words after the first request.
- **Electron apps and Chrome:** Skyfall now sees the controls inside their
  pages. These apps build that part of the accessibility tree only when asked;
  before, such requests fell through to vision or a question. The first request
  in an app waits about two seconds for it, once per launch of the app. Skyfall
  sets the app back when it quits.
- **Vision:** the screenshot is taken in the app instead of by two command-line
  tools, in about 60 ms instead of about 570 ms. Skyfall's own windows are left
  out of it.
- **Confirmations:** a button (or Return) that agrees to a dialog about
  deleting, replacing, sending or losing something needs one, even when it only
  says "OK".
- **Confirmations:** Return and ⌘Return in a text field of a web page need one
  in every app, since they can send what is in it. Search fields and the address
  bar do not, nor does Return when the request says to press it.
- **Safety:** Skyfall does not click or type while macOS asks for a password or
  a permission, or while the app reads a password in a field that does not say
  so.

## 0.2.2 — 2026-12-22

- **Fix (setup):** Grant… next to Accessibility did nothing when macOS did not
  show its dialog. It now opens the Settings pane in that case, and on every
  further click. macOS 27.3 never shows that dialog to an app like Skyfall.
- **Setup:** the Accessibility step describes the pane this macOS has: "System &
  App Protection Override" from 27.3, "Device Control and Data Access" before.
- **Fix (setup):** on macOS 27.3, access to only some apps no longer counts as
  granted; Skyfall needs access to all of them.
- **Fix:** without the Accessibility permission, Skyfall no longer tries to read
  other apps.
- **Setup:** the last step says that Skyfall starts in preview and only acts
  once Live mode is on.

## 0.2.1 — 2026-12-22

- **Fix (voice):** the first word of a spoken request could be missing from the
  transcript ("Go to Appearance" became "to Appearance"). The start of speech
  no longer depends on the microphone's buffer size, and 200 ms of audio from
  before it is kept.
- **Fix:** a request made within a minute of another one was taken for a
  follow-up even without an "it" or "that one". It clicked the first control
  sharing a word with the request, skipped "Which one did you mean?", and
  reported requests with two parts as done after the first.
- **Fix:** on a page of cards with the button under each name, a request that
  names one of them clicked the button of the card above.
- **Fix (voice):** "open amazon.com" heard without the space opened
  openamazon.com. A well-known site after the verb is now opened, and an
  address that could be read either way is asked about.
- **Questions:** of several controls with one name, saying the name next to
  the one you mean ("the black one") now finishes the request. Before, it was
  taken for a new request.
- **Fix:** the No and Yes buttons under a question did nothing. They now do the
  same as saying it, and only questions that yes or no can answer have them.
  The question stays on the card for 30 seconds instead of 4.
- **Benchmark:** `skyfall bench tasks --after-another` runs every task right
  after another request.

## 0.2.0 — 2026-12-22

- **Whole tasks:** a request the router cannot place in one step ("create a
  note that says …") goes to the step planner instead of ending in a question,
  a request that implies an app goes on after opening it, and the second half
  of "open X and …" is no longer skipped and reported as done.
- **Typing:** text goes into the field the request names, several fields are
  filled in turn, and a mail's recipient and subject are recognized. Without
  such a field Skyfall asks instead of typing into the address bar.
- **Same names:** of several controls with one name, the one in the row the
  request mentions is used; otherwise Skyfall asks which one.
- **Files:** new folders and renames work through the File menu.
- **Switches:** Skyfall reads whether a switch is on and clicks only when it
  has to. The switches of System Settings, which carry no label, are named by
  the text beside them; before, they were not seen at all.
- **Looking further:** what is not in view is looked for with "Load more" or
  by scrolling the list, for up to six steps.
- **Fix:** with System Settings open, "open the Trackpad settings" went to a
  helper process of the current pane and was reported as done.
- **Fix:** "Go to Appearance" no longer opens the App Store.
- **Setup:** Relaunch opens Skyfall again instead of only quitting, Pause stops
  the whole download and Resume picks it up, a finished file is no longer
  thrown away, the progress bar follows the download, and the Prepare step can
  be skipped.
- **Benchmark:** `skyfall bench tasks` runs whole requests through the live
  loop against simulated apps.

## 0.1.1 — 2026-12-21

- **Fix:** the model download failed on a Mac that never had Skyfall ("The
  file “models” couldn't be opened"). The free-space check looked at a folder
  that did not exist yet.

## 0.1.0 — 2026-12-21

First public release. Alpha software, built on nightly LiteRT-LM builds.

- **Cascade:** instant layer (phrase grammar, per-app keymap, app index,
  compound splitting) → eight-route model router → the route's turn, with two
  safety checks (shuffled-tree consistency, target grounding) and vision
  grounding for targets the AX tree does not contain. Preview is the default;
  live mode is an explicit switch, and irreversible actions always ask first.
- **Model backend:** in-process LiteRT-LM Core AI (Gemma 4 E2B, Apple Neural
  Engine decode, GPU vision encoder) behind a dlopen'd C library, one
  dedicated inference thread, persistent engine cache, Ctrl-C-safe shutdown.
- **App:** menu-bar extra with non-activating status bar and answer card,
  settings (threshold, microphone, global shortcuts), onboarding window that
  downloads and verifies the model (`config/models.lock`), light and dark.
- **Voice:** sherpa-onnx (Parakeet TDT 0.6B v3 int8, Silero VAD v5) behind a
  VAD gate, benchmarked against Apple SpeechAnalyzer over 540 locally
  synthesized fixtures (`bench/voice/`).
- **Benchmarks:** `bench everyday` / `bench speed` over fixture trees,
  `scripts/bench_compare.py` → `bench/results/RESULTS.md` against a
  cloud-model desktop agent baseline; `scripts/eval_cascade.sh` 17-task
  evaluation.
- **Release chain:** `config/app.env` identity, pinned runtime dylibs with
  SHA-256 locks, Developer ID signing, notarization, DMG
  (docs/RELEASING.md).
- **Model:** Skyfall now uses its own fine-tune of Gemma 4 E2B,
  `KamilPyc/gemma-4-E2B-skyfall-coreai` (Apache-2.0), downloaded once
  during onboarding (~3.2 GB).
- **Live loop:** a planner that asks the model for the part of the request still open
  replaces re-running the cascade on a history prompt. Finished, stopped and
  no-effect outcomes are reported apart.
- **Settling:** steps wait for notifications to pause and for pages to load.
  Steps without a target no longer walk the tree.
- **Actions:** presses and text inserts use the element that was walked, and
  follow a target that moved when its match is unique.
- **Latency:** instant commands no longer wait for the model to load;
  speculative decisions are on in the app and re-checked against a changed
  screen before use.
- **Large screens:** better ranking of the 51 elements the model sees, and a
  bounded search through the rest.
- **Vision:** an explicit "click the …" the router declines still looks at the
  screen, and a point found that way always needs a confirmation.
- **Lists:** rows of standard Mac lists are read by their text, so they can be
  clicked.
- **Requests in steps:** "do this and then do that" decides the first part by
  itself and plans the rest from the screen.
- **Requirements:** an Apple silicon Mac on macOS 27 or later.
- **Fixes:** the tree cache is kept per app and no longer loses a change that
  arrives during a walk; `FfiModel` is safe for concurrent callers.
