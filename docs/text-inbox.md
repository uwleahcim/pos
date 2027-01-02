# Texts with customers

A customer can text the restaurant's number, and the staff read it and answer on the POS. It was asked for
by Mike on 2026-11-27: "since I use twilio for sip trunking, might as well implement full feature messaging
on the POS. I want my POS to support two way SMS/MMS/RCS messaging", and what it is for: "allow two way
communication other than phone calls", "thus it can be used to take orders", "make reservations".

It uses the Twilio account the hub already sends the order texts with (`texts.md`). Nothing new is typed:
a hub that has the account has the conversations.

## What is on the screens

- **Texts**, a tile behind **More** on the home screen, under Guests & orders (`home-screen.md`). Its icon
  carries the number of conversations that hold something nobody has read, the tile says "2 not read", and
  **More** itself shows a red dot while one waits, on a phone and on a tablet alike.
- **The list**: one card for each customer, the one with the newest text on top: a mark with the first
  letters of their name where the POS knows the number (from an order, a reservation or the guest list), a
  person and the number otherwise, the newest text, and a dot on the mark while something of theirs is not
  read. The card of the conversation that is open beside the list is lit. The box above the list finds a
  name, a number or a word of a text.
- **A conversation**: the customer's texts on the left, the restaurant's on the right, the newest at the
  bottom. Under ours: who sent it, the time, and what became of it (Sending, Sent, Delivered, Read, or
  Not sent with the reason); under the customer's, the time. A picture the customer sent shows small; a
  tap shows it large. On a Mac or an iPad the list stays beside the conversation; on a phone the
  conversation comes over the list. How it is drawn is under [How it reads](#how-it-reads).
- **What else a customer sends** shows as what it is: a voice clip plays, a video plays, a contact, a
  shared place, an invitation, a PDF and a text file are read out
  ([What a text can carry](#what-a-text-can-carry)). A link in a text gets a card of what it leads to: a
  video, a place on a small map, a page ([Links in a text](#links-in-a-text)).
- **Answering**: type in the box at the bottom, Send. **New text** (the bubble with a plus) starts a
  conversation with a number that has none.
- **A picture in an answer**: the button left of the box. On a phone or a tablet it asks "Choose from the
  photos" or "Take a photo"; on a Mac it opens a file. What was chosen shows small over the box, each with
  a cross that takes it off again, and goes with Send, with or without words. See
  [Instant delivery and pictures](#instant-delivery-and-pictures): it has to be set up once.
- **Start order** and **Book a table**, over the box of a conversation: a new to-go order
  (`order-details.md`), or the reservation form, comes up with that customer's number and name filled in.
  This is how an order or a table is taken by text: read what they want, tap, ring it in.
- **On a to-go order**: a line under the title, "Text Pat". It opens the conversation with that order's
  customer, and says "New text: ..." in colour while they wrote something nobody has read. The line is
  there with the order, so a text that arrives changes its words and moves nothing. Where the hub also
  reads the phone server's recordings, the same line carries the order's recorded calls at its right end
  (`call-recordings.md`).
- **On a to-go order from the old DOS POS** the same line says what became of its ready text: "Ready text
  delivered 6:12 PM", "Ready text sent 6:12 PM", or "Ready text failed 6:12 PM" with the reason, in red. With none
  it says why: "Not scanned: no text yet" (the text goes out when the QR code on the receipt is
  scanned), "No ready text was sent" once the order is closed, or "No phone number: no ready text". That
  text is not the hub's: the program that prints the website's orders sends it from the restaurant's number.
  The screen finds it in the customer's conversation by the order's number in its words, on the order's
  business day (`readyTextOf`, `lib/texts.dart`). A scan whose text Twilio refused outright leaves no text
  behind, and reads as not scanned. An unread text of the customer's still comes first.
- The POS's own texts to an order (ready, on its way, a new time: `texts.md`) are in the same
  conversation, marked "The POS: order ready". So a customer who answers "5 minutes away" to the ready text
  is answering in a place somebody reads.
- **On the waitlist** (`waitlist.md`, "A text when the table is ready"): what became of the text that a
  party's table is ready, and what its guest answers, stand beside the name, and the button beside Seat opens
  the conversation. Such a text is marked with who tapped for it: "Holly: table ready".

Opening a conversation reads it for everybody: the dot goes on every screen.

### How it reads

Mike, 2026-12-04: "Places that need focus is the text screen", "Animations should be used to help guide
function". The screen is the same on a phone, a tablet and a Mac; only the room differs.

- **Texts that go on from one another stand close.** A second text from the same side within five minutes
  of the one before it, on the same day, is drawn against it with the corners between them tight, and what
  is said under them is said once, under the last (`goesOn` in `lib/texts.dart`). Ours go on only while the
  same person sent them, the same way, and the same became of them: "Amy · 3:45 PM · Delivered" under two
  texts means both. **A text that was not sent never joins another**: why is always said under it.
- **The day stands once over the first text of each day**: "Today", "Yesterday", "Sat Nov 14"
  (`dayHeading`). No text says its day again, so what is under a text is short and the same on every day.
- **A conversation keeps to a column 720 wide down the middle of a wide screen**, and the box and the two
  buttons keep to it with the texts. On a phone it has the whole width. A text is at most four fifths of
  the column.
- **Start order and Book a table stand over the box**, as wide as their words, on every screen. They are
  where the newest text is read and where the thumb is; at the top they stood over every conversation, each
  stretched to half the screen.
- **The box is one thing**: the picture's button stands inside its edge, and Send beside it. The edge is
  lit while the keyboard is in the box and red while the text is too long; it is drawn inside the box's own
  room, so lighting it moves nothing.
- **What moves, and why** (`nothing-shifts.md`, "Motion"):
  - On a phone the conversation **comes up over the list** as a screen does over the one before it, and
    goes back down to it. A tap on a card asked for it, or Back. The list under it is kept as it was,
    scrolled where it was (`ComesOver`, `lib/screens/comes_over.dart`, which the menu editor shares).
  - A text that comes, or is sent, **while the conversation is open comes in softly**: it is not there in
    one frame and whole in the next. It does not slide, and the older texts go up by its height at once, as
    they always did. The texts a conversation opens with are simply there (`_Arrives`).
  - A card of the list gives a little under the finger, as the app's other cards do (`PressableScale`).
  - A device set to reduce motion shows all of it at once.
- **Nothing comes while typing.** What the first text to a number goes as is said from the moment its
  conversation is up, in words that do not change with what is typed (see below). Still listed as not done
  in `nothing-shifts.md`: the count of letters near the limit and "Too long for one text".

## Who may

A power, **Text with customers**, in Location › Who may do what (`roles.md`). To start: servers,
bartenders, hosts and cashiers, and a manager and an owner as always. The kitchen and the drivers do not
see the button. A manager changes that table like any other row of it.

Nobody types a PIN to read the texts: the screen says who is signed in, as it does for the notes of the
shift. The hub writes down who sent each text and who opened a conversation.

## How a text reaches the hub

Twilio would rather call the restaurant the moment a text comes: it wants an address on the internet to
call. The hub has none by itself: it stands behind the restaurant's router.

So the hub asks. Every **5 seconds** while a screen is on (every 30 with none), it asks Twilio for the
account's texts since a little before it last asked, and writes down the ones it does not have. A
customer's text therefore shows on the POS within a few seconds, and nothing outside the building has to
be set up for it. That is how it works from the first day, and it stays on as the net when Twilio's calls
are let in as well ([Instant delivery and pictures](#instant-delivery-and-pictures)).

- A hub that was off, or had no internet, catches up when it is back: it asks for everything since it last
  heard, three days back at the most.
- A hub that cannot reach Twilio says so over the list ("Twilio is not answering the hub"), with Twilio's
  reason where it gave one.
- Only the texts of the number the POS texts from are taken: another number of the same Twilio account
  (the fax line) is none of the POS's business. Where **Send from** is a Messaging Service, every number
  of that service is the restaurant's.
- A text the restaurant's number sent that the POS did not (from Twilio's console, another program,
  Twilio's own answer to STOP) is shown in the conversation too, marked "From the restaurant's number, not
  the POS".
- With two hubs, the one that has the database asks. Both show the same conversations.
- Each text is written down by itself. A NUL, or half of an emoji, in a customer's words is taken out as
  Twilio's answer is read, since no store keeps either. A text that the hub's rules or its database refuse
  for another reason does not hold up the ones after it: the hub's lines say
  `texts: text SM… could not be written down` once, and the hub tries it again at every asking for as long
  as Twilio lists it, a quarter of an hour. Twilio's console lists the account's messages, that one too.

## The first text to a number

A text somebody types to a number that never texted the restaurant, and was never texted by the POS, goes
out with who it is from in front and how to stop it behind:

    China Sky: Your order is on the shelf.
    Reply STOP to opt out.

The screen says so over the box from the moment such a conversation is up, before a letter is typed: "The
first text to a number says who it is from and how to stop them. It goes as: China Sky: … Reply STOP to opt
out." The words do not follow the typing (a line that came with the first letter and grew with the rest
pushed the conversation up under the eye), and they go once the first text has gone. Every text after it,
and every answer to a customer who wrote first, goes exactly as typed. The POS's own order texts are not changed: they are the words they
always were.

## STOP

A customer who answers STOP (or STOPALL, UNSUBSCRIBE, CANCEL, END, QUIT, REVOKE, OPTOUT) gets no more
texts. Twilio stops them by itself, for every text of the account. The POS reads the word and says so: the
conversation is marked STOP in the list, and where the box to type in was it says "Pat answered STOP. No
text goes to them until they text START." A text sent to them anyway (an order's ready text) comes back
"the customer answered STOP", and marks the conversation too.

START, UNSTOP or YES from that customer opens it again.

## What it is for, and what it is not for

One customer at a time, about their order, their table, their question. **There is no way to text many
customers at once, and none is planned without Mike's word:** a text that sells something needs the
customer's written consent first under the phone companies' rules and the law (the TCPA), and the
registration of the restaurant's number at Twilio (A2P 10DLC) names what kind of texts it sends. Look at
it in Twilio's console under Messaging › Regulatory Compliance: its campaign should cover conversations
with customers (Twilio calls that use Customer Care; a Low Volume Mixed campaign covers it as well). If
it names order updates alone, the phone companies may filter the staff's answers.

## Pictures (MMS)

- **Coming in**: a picture a customer sends shows in the conversation. Twilio keeps it; the hub fetches it
  the first time somebody looks, and keeps its own copy for 30 days so the next look is quick. What is no
  picture is shown as what it is: see [What a text can carry](#what-a-text-can-carry).
- **Going out**: up to **5 pictures** in one text, with or without words. Twilio does not take a picture
  from the hub: it is given an address and fetches the picture from it, so this works once Twilio can
  reach the hub ([Instant delivery and pictures](#instant-delivery-and-pictures)). Until then the picture
  button says so and opens nothing.
- A photo is made to fit before it leaves the device: no wider or taller than 1600 dots, as a JPEG (a
  phone's photo is ten times what a phone company carries). A small GIF goes as it is. What is no picture
  the device can read (a HEIC file on a Mac) is left out of the photos, and it is said. A PDF or any
  other file is chosen with **Choose a file**: see [Files the staff send](#files-the-staff-send).
- The hub takes JPEG, PNG and GIF, the three kinds every phone company carries, and 4.5 MB for the pictures
  of one text (Twilio's own limit is 5 MB with the words).
- The first text to a number that is only a picture still says who it is from: "China Sky" and, under it,
  "Reply STOP to opt out."
- The hub keeps what was sent for 30 days, like a picture somebody looked at; after that it shows it from
  Twilio's copy.

## What a text can carry

Asked for by Mike on 2026-11-30: "implement playback of attached audio/amr files, thumbnails/preview of map
links, youtube, etc. Basically enable the text messaging accept and render most modern attachment types."

A phone attaches whatever its owner picks, and Twilio hands each file over as the phone sent it. Half of
those no screen of the POS opens as they are: an iPhone does not play the AMR clip an Android phone records,
a Mac does not play a 3GP video, and nothing shows a contact card. So **the hub makes each into something
every screen shows**, the first time somebody opens it, and keeps what it made for 30 days.

| What the customer sent | What the conversation shows |
| --- | --- |
| **A voice clip or other sound** (AMR, M4A, MP3, WAV, OGG, and the rest a phone records) | A row with a play button, a bar that says how far in it is and can be dragged, and its length. One clip plays at a time; another one, a video, or leaving the conversation stops it |
| **A video** (MP4, MOV, 3GP, WebM) | A still of it with its length. A tap plays it over the screen, with play and pause, a bar to drag, and a cross to close |
| **A contact** (the card a phone shares) | The name, the company, every number with what it is for, the emails, the address and the note. **Text** beside a number opens the conversation with that number |
| **A place** (an iPhone shares its own as a card) | A small map with a pin, the name, and the address or the two numbers of the spot. A tap opens it in the device's maps |
| **An invitation** (a calendar file) | What it is, when (in the restaurant's own time), where, and its note |
| **A PDF** | Its first page, small, and how many pages it has. A tap shows the pages one under the other (the first ten); a tap on a page shows it large |
| **A text file** | Its first lines. A tap shows the first 4,000 letters |
| **A spreadsheet** (Excel `.xlsx`, CSV) | Its first cells, small, and how much of it there is ("Spreadsheet · 3 sheets"). A tap shows the sheets one under the other, each under its name: see [Office files](#office-files) |
| **A Word file, a presentation, an RTF file** (`.docx`, `.pptx`, `.rtf`) | What it is ("Word document", "Presentation · 12 slides") and its first lines. A tap shows its words |
| **A picture** | As before |
| **Anything else** (a zip, an Office file from before 2007) | Its name: "A file the POS does not show (application/zip)". It is not opened |

In the list of conversations, a text with no words says what it carried: "An audio clip", "2 videos", "A
contact", "A spreadsheet", "3 attachments" for a mix.

Where it stands:

- **Sound** becomes an MP3 and **video** an MP4 that every device plays (the first quarter of an hour of a
  sound, the first five minutes of a video, no wider than 960 dots). That takes a few seconds for a voice
  clip and up to a minute for a long video, once: the button turns while the hub works. The hub looks at
  the file and not at its name, so a voice clip a phone called "a video" is still a row with a play button.
- **Two files are worked on at once.** A third waits its turn; if the wait is longer than 20 seconds the
  screen says the hub is busy, and a tap tries again. The hub goes on taking orders meanwhile.
- **Nothing is made before somebody opens the conversation**, and a sound or a video not before somebody
  presses play. A file nobody opens costs the hub nothing.
- **Nothing of a clip stays on a device.** A sound or a video is put in the device's own folder for passing
  things while it plays, and removed when it stops.
- A file the hub cannot read (damaged, or not what it says it is) is named, with the hub's reason, and not
  opened.

### Office files

Asked for by Mike on 2026-12-13: "For texting, expand attachments to support most common attachment types
like pdf, excel."

A customer who caters sends the order as a spreadsheet, and a letter comes as a Word file. The hub reads
what such a file **says** and hands a screen that. How it looked (its type, its colours, its pictures and
charts) is not shown.

- **A spreadsheet**: the first 3 sheets, of each the first 200 rows and 26 columns. A number shows as the
  file writes it (a price with its cents, a date as a date, a percentage with its sign), and a formula by
  the answer the file already holds for it: the hub works nothing out. Where a sheet goes on, or there are
  more sheets, it is said under it. A CSV file is one sheet.
- **A Word file**: its words in the order they stand, a table row by row with a bar between the cells, the
  first 12,000 letters.
- **A presentation**: the words of each slide under "Slide 1", "Slide 2", the first 60 slides.
- **An RTF file**: its words.
- **An Office file from before 2007** (`.xls`, `.doc`, `.ppt`) **and one with a password** are another
  thing altogether: "An Office file from before 2007, or one with a password. The POS does not open it."
- **A file that came as "some bytes"**: a phone company hands over half of what it carries under no name
  of its own. The hub looks at how the file begins: a PDF is shown as a PDF, a contact as a contact, an
  Office file as what it is. Only what it still cannot place is "A file the POS does not show".

Nothing is installed for this: the hub's own code reads the files (`pos.text_docs`), so there is no new
program in the hub's image.

### How a stranger's file is kept from doing harm

Whoever has the restaurant's number can send a file, and the programs that read sound, video and PDFs
(`ffmpeg`, `pdftoppm`) have had their share of files made to break them. So:

- The hub decides which kind of file it is by how the file begins, and the program is told to read it as
  exactly that. A "video" that is really a list of other files to open is never read as a list.
- The program may open files only, never an address on the network.
- It runs in a folder of its own that is gone afterwards, for 90 seconds at the most, with a bounded
  memory, and what it writes is bounded too.
- A contact card, an invitation and a text file are read by the hub's own code, as text, and nothing in
  them is run or fetched.
- An Office file is a ZIP of XML parts, the two best known ways to make a small file into a very large
  one. The hub opens no ZIP with more parts than an Office file has, reads no part past 24 MB unpacked and
  no file past 48 MB, refuses a part that declares anything of its own (which is how a part is made to
  stand for a thousand copies of itself, or to name a file or an address to fetch), and stops reading as
  soon as a screen has all it shows. No macro runs, no formula is worked out, no link in a file is
  followed.
- A screen is never handed the file as it came, only what the hub made of it.

### What the hub needs

Two programs in the hub's image, `ffmpeg` and `poppler-utils`. They come with `sudo hubctl update`: that
update takes longer than usual once, and the image is larger. A hub without them (a developer's laptop)
says "This hub cannot open that kind of file yet. Update the hub." under the file, and everything else
works.

## Files the staff send

Until 2026-12-13 the restaurant sent words and pictures. Now a text takes **files** too: the button beside
the box is a paperclip, and on a phone or a tablet it asks "Choose from the photos", "Take a photo" or
**Choose a file** (a Mac opens its file chooser at once, for pictures and files alike). Up to 5 pictures
and files go in one text, 4.5 MB together.

**The phone companies decide what a text carries, and it is not much.** Twilio's own list for a text to a
phone number (an MMS) is pictures, sound, video, contact cards, calendar files, CSV, RTF and PDF. Excel,
Word and PowerPoint files are **not** on it, and neither is a plain text file: Twilio refuses them. And
whatever is no picture should stay under about 600 KB, because the phone companies drop a heavier text
without saying so (each has its own limit between 600 KB and 1.5 MB; Twilio makes a picture smaller to
fit, and nothing else). So a file goes one of two ways, and **its tile by the box says which before the
text is sent**:

| The file | How it goes |
| --- | --- |
| A picture (JPEG, PNG, GIF), also when it was chosen as a file | In the text, as a picture |
| A PDF, a contact card (`.vcf`), a calendar file (`.ics`), a CSV or RTF file, a sound (MP3, M4A, AMR, OGG, WAV), a video (MP4, MOV, 3GP), while the text's files that are no pictures stay under 600 KB together | **In the text**, as itself: the customer's phone shows it as an attachment |
| An Excel, Word or PowerPoint file, a text file, a zip, anything else | **As a link** at the end of the words |
| Any file that would take the text's files over 600 KB | **As a link** |

The hub decides by how a file begins, not by what it is called: a spreadsheet named `menu.pdf` goes as a
link, because Twilio would refuse it as a PDF. A file with nothing in it is refused.

In the conversation a sent file shows like one a customer sent (a PDF's first page, a spreadsheet's cells),
with its name under it, and "Sent as a link" where it went that way. The link itself stands in the words,
as the customer got it.

All of it needs the hub to be reachable from the internet, exactly as a picture does
([Instant delivery and pictures](#instant-delivery-and-pictures)): Twilio fetches a file that goes in the
text from the hub, and the customer's phone fetches a linked one. Until that is set up the button says so
and opens nothing.

### A file as a link

A file that goes as a link stays on the hub, and the text ends with one line for it:

    https://<the hub's name>/f/<28 letters>/<the file's name>

The customer taps it and their phone fetches the file, through the same tunnel and push door Twilio's
calls come through. A link works for **30 days**, which is as long as the hub keeps a sent file; after
that it leads nowhere ("not found"). A link takes about 130 letters of the 1,600 a text holds, and a text
with only links and words is an SMS of several parts, not an MMS.

### How a link is kept safe

- **Whoever has the link has the file**, as with any link: the customer, and whoever they pass it on to,
  until it runs out. So a link is for what the restaurant would hand a customer anyway (a menu, a quote, a
  price list), not for anything private.
- The 28 letters are 9 bytes of chance, the day the link runs out, and a mark made with a key only the hub
  has. The push door checks the mark and the day **before** it asks the hub anything, so a made-up address
  or an old one is answered "not found" at the door. The hub then checks both again and looks the letters
  up: only letters it wrote down beside a file find one. The name at the end is for the person who reads
  the link; nothing looks at it.
- The door hands out the file and nothing else of the hub's answer. The phone is told to **save** the file
  and not to show it as a page (a PDF may be shown), not to guess what it is, to run nothing in it, and
  not to keep a copy; search engines are told to keep out.
- The letters are taken out of the hub's own logs, as the word in Twilio's address is.
- The key for the marks is made from one of the hub's sealed secrets and is good for nothing else. The
  door is handed that key, never the secret.
- Turning **Instant delivery and pictures** off ends every link at once; a new address (**Make a new
  address**) ends them too, since they name the old one.

## Links in a text

A customer texts "I'm here" with a map link, or a link to a video, or to a page. The conversation shows a
card under the text with what the link leads to, without anybody opening it:

- **A video** (YouTube): a still with a play mark, the title, and whose video it is.
- **A place** (Apple Maps, Google Maps, OpenStreetMap, Waze, Bing): its name, its address or the two
  numbers of the spot, and a small map with a pin.
- **A page**: its picture where it has one, its title, and what it says of itself.

Each card ends with where the link leads ("YouTube · youtu.be"), so nobody opens one without knowing. **A
tap opens the link on the device**, outside the POS: in its browser, its YouTube, its maps. The POS plays no
video from the internet itself. A link the hub can show nothing of is its words only, as before.

The first two links of a text are looked at. The words of the text stay as they were.

### The hub looks, never the screen

A terminal at a counter has no business calling whatever address a stranger typed. The hub does, and with
care, because a link in a text is a stranger's too:

- Only `https` links, only a name (no bare number, no port, no password in it), and only where the name
  leads somewhere on the internet. A name can be made to lead to the hub itself, to the printers or to the
  router: such a link is not looked at. The hub then calls the very address it checked, so a name made to
  lead elsewhere a moment later changes nothing.
- A redirect is followed four times at the most, and each step is checked the same way.
- No more is read than the start of a page (512 KB) or a picture of 3 MB, and none of it for longer than
  12 seconds. No cookie is kept. The hub asks for the bytes plain. An answer that comes packed all the
  same (gzip, deflate) is unfolded by the hub itself, a piece at a time and never past that most: 65 KB of
  gzip can unfold into 64 MB. An answer packed any other way is not read.
- A picture is not handed on as it came: the hub opens it and writes it again, small, as a JPEG.
- The hub says nothing of the restaurant: not its name, not who is asking, not the text.
- A link that led to nothing is left alone for ten minutes, so a broken one is not tried at every look.

### A place and its small map

A place is read from the link itself, where the link says where it is. A short link (maps.app.goo.gl) is
followed to the long one. **No address is ever looked up**: a place that comes without its two numbers has
its name and no map.

The small map is drawn by the hub from OpenStreetMap's map squares, with "© OpenStreetMap" in its corner.
OpenStreetMap is asked for the few squares around the pin and told nothing else. Its public squares are
meant for light use, which a restaurant's texts are; a hub with a map service of its own can be pointed at
it (`POS_MAP_TILES`, an address with `{z}`, `{x}` and `{y}` in it).

### Turning it off

Two switches under **Location**, on the card with Keys and connections, both on to start. They wait for
**Save** like every setting there (`location-settings.md`):

- **Preview links in texts**. Off, the hub looks nothing up, and a link in a text is its words only.
- **Maps in texts**. Off, no map is drawn: a place shows by its name and address.

Looking a link up tells the site it is on that somebody at the hub's address looked, as opening it in a
browser would. A manager who would not have that turns the first switch off.

## Instant delivery and pictures

Two things need Twilio to reach the hub from the internet:

- **Instant delivery.** Twilio calls the hub the moment a customer's text comes, and again when a text the
  restaurant sent is delivered or is not. The text is on the screen at once, not up to 5 seconds later, and
  "Delivered" shows under an answer by itself.
- **Pictures in the staff's texts.** Twilio fetches each picture from the hub.

Twilio comes the way GloriaFood's pushes do (`online-orders.md`, "Push"): through the **Cloudflare tunnel**
to the hub's **push door**. Nothing is opened on the router. It is off until a manager turns it on, and
without it everything else on this page works as before.

### Setting it up

All of it is on Orders screen › More › Location › **Keys and connections**, on the card **Texts to
customers (Twilio)**, under **Instant delivery and pictures**. **How to set it up** there lists the same
steps.

1. **The tunnel.** The card **Cloudflare Tunnel (the way in)** on the same page has to say "Connected to
   Cloudflare". If it has no token yet, follow `online-orders.md`, "Turning push on", step 2: a Cloudflare
   account (free), a domain name whose DNS is at Cloudflare (one bought at Cloudflare is that from the
   start), a tunnel made under **Networking › Tunnels**, and its token pasted on that card. GloriaFood's
   push key is not needed for Twilio.
2. **The hub's name, at Cloudflare.** In the tunnel, under **Routes**: **Add route**, then **Published
   application**. A subdomain (`orders`), your domain, no path, and the **Service URL**
   **`http://door:8090`**. If a route of yours has the path `online/push` from GloriaFood's pushes, empty
   it: the door lets in GloriaFood's pushes and Twilio's calls and answers "not found" to everything else.
   (Whoever would rather keep that path adds a second route with the same name, the path `twilio` and the
   same Service URL.)
3. **Turn on**, then **Try it**. It asks for the hub's name on the internet (`orders.example.com`, your
   own: the same name GloriaFood's pushes use, and remembered in the same place). The hub then calls its
   own address for Twilio, at its door and from outside, and should say "The whole way in works". Nothing
   is sent to Twilio and nothing goes on the POS. If something is in the way it says what: "lets only
   GloriaFood's path through" is the path of step 2. From outside the try does not use the address
   Twilio will use: it goes to the same name with a word made for that one try, so whatever answers at a
   mistyped name learns nothing. A name that leads to an address inside a building is not called at all.
4. **Copy the address**, and paste it at Twilio. In Twilio's console (console.twilio.com): Phone Numbers ›
   Manage › Active numbers › the restaurant's number › Messaging › **"A message comes in"**: **Webhook**,
   the address, **HTTP POST**, Save. Where the POS sends from a Messaging Service (`MG...`), it goes on the
   service instead: Integration › **Send a webhook**, the same address.
5. **Look.** Text the restaurant from your own phone. It is on the Texts screen at once, and the card says
   "Twilio last called at 2:02 PM". Then answer with a picture.

Nothing has to be typed at Twilio for the delivery reports or the pictures: the hub hands Twilio the
address for each with every text it sends.

The labels in Cloudflare's and Twilio's pages may read a little differently from these.

### How it is kept safe

- **The address is the key.** The hub makes a long word nobody could guess, and every address Twilio is
  given has it in its path (`https://orders.example.com/twilio/<the word>/text`). The door lets in a call
  whose path carries the word and no other. The page shows the address with the word left out and
  **copies** it whole: paste it into Twilio's console and give it to nobody else. The word is taken out of
  the hub's logs.
- **Nothing a call says is believed.** A call names a text. The hub then asks Twilio itself for that text,
  with the account's key, exactly as it does when it asks for the list. So the words and the sender of a
  text only ever come from Twilio's own answer to the hub's own question. Somebody who learned the address
  can get nothing onto the POS: at the most the hub asks Twilio about a text that does not exist, and no
  more than 120 times a minute.
- **That is why Twilio's signature on a call is not what is relied on**, and it is checked all the same
  where it can be. Twilio signs its calls (`X-Twilio-Signature`) with the account's Auth Token. With an
  account typed with its **Auth Token**, a call about a text that is not signed for exactly the hub's own
  address and what the call carries is turned away (403) and Twilio is asked nothing. With an account
  used through an **API key** the signature cannot be checked (Twilio signs with the Auth Token, which the
  hub then does not have), and the rule above is what holds. The check is made as Twilio's guide says and
  proven against the guide's own example; like the rest of this page it has not met the real Twilio yet.
  If it ever turned Twilio's own calls away, nothing would be lost: the texts come by the hub's asking a
  few seconds later, as without the way in, and Twilio's console would list the calls as failed (403).
- **A picture's address** is good for one hour and carries a mark only the hub can make (an HMAC with a
  second secret that is in no address). Whoever sees one cannot make another's, nor one that lasts longer.
  The door hands out a picture and nothing else of the hub.
- **Make a new address** (behind the three dots) kills the old one at once: for when it may have been
  seen. Twilio's console then wants the new one. **Turn off** forgets it: the door turns Twilio away, and
  the box "A message comes in" at Twilio should be emptied too.
- With two hubs, the word is kept with the keys and copied to the other hub like them.

### When the tunnel is down

Nothing is lost. The hub goes on asking Twilio every few seconds, so a text shows a few seconds later, as
before. Twilio reports a call it could not make in its own console (error 11200), which is harmless here.
A picture is the one thing that needs the way in at the moment of sending: if Twilio cannot fetch it, the
text comes back "Not sent" with the reason (Twilio's error 63019), and is sent again by hand.

## RCS

RCS is the newer kind of text: the restaurant's name and logo at the top instead of a number, "read"
under a text, and no cutting of long texts. Nothing more is built for it than this, because Twilio does
the rest:

- The POS sends through whatever **Send from** says (`texts.md`, "Setting it up"). Where that is a
  Messaging Service (it begins with `MG`) that has an RCS sender, Twilio sends by RCS to a phone that takes
  it, and as a plain text to one that does not. Nothing changes on the POS.
- A text that came or went by RCS says "RCS" under it, and "Read" when the customer's phone said so.

**What the restaurant must do at Twilio, which nobody can do for it:**

1. In Twilio's console, under Messaging, create an RCS sender. It asks for the name to show, a logo (224
   by 224 pixels, under 50 KB), a banner (1140 by 448), a colour, a description, a phone number and
   website for customers, and links to a privacy policy and terms of service that mention text messages.
2. Twilio and the phone companies check it against the business's legal name and EIN. **Four to six weeks
   at the least**, and each phone company approves by itself.
3. Add the approved sender to the Messaging Service, and put that service's SID (`MG...`) in **Send from**
   on the POS (Location › Keys and connections › Texts to customers) if the number is there now.

Until then every text is a plain SMS or MMS, which is what the POS does today. On iPhones RCS from a
business depends on Apple and the phone company as well: some customers will get plain texts for a long
time.

Rich RCS (cards with buttons, carousels) is not built.

## One thing to check at Twilio

A Twilio number can be set to answer every text by itself, and a new number is: it answers "Thanks for
the message. Configure your number's SMS URL to change this message." Twilio's console › Phone Numbers ›
Manage › Active numbers › the number › Messaging › "A message comes in": if an address is named there
(Twilio's own starts with `demo.twilio.com`), or a Studio flow that answers, customers get that answer as
well as the staff's, and it shows in the conversation as "From the restaurant's number, not the POS".
Empty the box and save, unless that answer is wanted. Where the number is in a Messaging Service, look at
the service's Integration page too: "Defer to sender's webhook" leaves it to the number's own box.

## What the hub keeps

This is new. Until now the hub kept no number and no words of a text (`texts.md` said so). A conversation
cannot be shown without them, so the hub now keeps, in its own database in the building:

- every text of the restaurant's number, in and out: the customer's number, the words, when, what became
  of it, who typed it and on which device, and for an order's text which order;
- for each customer's number: the name the POS knows it by, who last opened the conversation, and whether
  they answered STOP;
- a copy of each picture somebody looked at, and of each picture and file the staff sent, for 30 days,
  with a sent file's name and, for one that went as a link, the letters of its link;
- a copy of each other file somebody opened, what the hub made of it (the MP3, the MP4 and its still, the
  pages, what a card says), and what it found behind a link with its picture, for the same 30 days;
- the word in the address for Twilio and the secret the pictures' addresses are marked with, sealed with
  the hub's other keys (`hub-keys.md`).

They are kept until somebody decides otherwise: there is no button that deletes a conversation yet, and
nothing is removed by itself except the pictures. The database is copied to the second hub like everything
else in it. Twilio keeps its own record of every text and picture, under its own terms.

## The newest text of a conversation

The list of conversations shows each one's newest text, is sorted by it, and says how many conversations
hold something unread. Every screen that shows conversations reads both again whenever a text comes or
changes. Until December 2026 the hub's database worked both out from every text there ever was, each time:
a conversation is made for every text an order sends and is never taken away, so the list got slower with
every order (on 12,000 conversations and 48,000 texts, about a tenth of a second for each screen, each
time).

Each conversation now says three things of its texts itself (`text_thread`, migration 13):

- `last_at_ms` and `last_seq`: its newest text. The one sent last; of two of the same millisecond, the one
  the hub wrote down later (Twilio's moments are whole seconds, so that happens);
- `last_in_seq`: the last of the customer's own texts the hub wrote down. The conversation holds something
  unread when that is past the text it was read up to.

The list reads the newest hundred conversations off an index and fetches only their texts; the count reads
the conversations and no text. Both answer exactly what they answered before.

**The rule that later work must keep: the three columns say what the messages say, always.**

- A text is written, moved in time and taken out in `PgTextStore` (`backend/src/pos/texts_pg.py`: `add`,
  `change` with `at_ms`, `drop`)
  and nowhere else, and each of the three works the conversation's columns out again from its messages, in
  the same transaction (`_newest`). Anything new that writes to `text_message` does the same, and is added
  to the list in `tests/test_texts_list.py` (which fails for a write it does not know).
- The store in memory keeps no such sum: it works everything out from the texts, and is what the list
  means. `tests/test_texts_list.py` gives both stores the same weeks of texts and holds them to the same
  answers, and holds the list and the count to the questions of before, which are still in the store
  (`threads_before`, `unread_before`).
- **After `hubctl rollback`** the version before writes texts and knows nothing of the columns. The hub
  that starts next looks every conversation over once and puts right the ones that are behind
  (`_true_up`; its log says how many). On a hub that was never taken back that is one question at the
  start, about a quarter of a second on 12,000 conversations.
- **A standby whose primary does not have the step yet** has no such columns: the list and the count are
  read by the questions of before. A standby promoted in that state gets the step with the first text
  that is written.

## What leaves the building

Only to Twilio, and only what a text is: the customer's number, the words somebody typed, the pictures
and files somebody chose, and for the first text the restaurant's name. The hub asks Twilio for the
account's list of messages with the same key it sends with. A picture or a file is not uploaded: Twilio
fetches it from the hub, through the tunnel, at an address made for that one file. With instant delivery
on, Cloudflare carries Twilio's calls to the hub, as it carries GloriaFood's.

A file that went **as a link** goes to whoever opens the link, straight from the hub through the tunnel:
Twilio carries the link, never the file ([How a link is kept safe](#how-a-link-is-kept-safe)).

With **Preview links in texts** on, the hub also calls the site a link in a text names (and YouTube for a
video's title), and with **Maps in texts** on it asks OpenStreetMap for the map squares around a place.
Each sees the hub's address on the internet and the link or the spot, and nothing else: no name, no
number, no text. A customer's file never leaves the hub: sound, video and PDFs are made playable on the
hub itself.

## When something does not go

- **A text that was not sent** stays in the conversation in red with the reason ("Not sent: the customer
  answered STOP"). The reasons are the ones in `texts.md`, "When a text does not go". It is not sent again
  by itself: type it again once the reason is gone.
- **"Not sent: the hub restarted before it went"**: the text still waited in the hub's line when the hub
  stopped. Send it again if it still matters ([below](#a-hub-that-stops-with-texts-in-its-line)).
  **"Not sent: the Twilio account was changed before it went"** is the same for a text that waited while
  a manager typed another account.
- **The hub cannot be reached** as Send is tapped: the words stay in the box, and so do the pictures. They
  stay with their own conversation: another one that is opened meanwhile has a box of its own, and what was
  typed to this customer is there on the way back to them, as long as the Texts screen is open.
- **"This conversation could not be read."** The hub could not be reached as it was opened. It comes by
  itself once the hub is back, or by **Try again**. One that was opened before on the same screen shows as it
  was read then, and the bar says that it may be behind. When a hub is there and will not give a conversation,
  its own words stand there, and the list beside it goes on.
- **A picture that cannot go** says why and stays by the box: more than five, too big together, not a
  picture a text carries, or a hub Twilio cannot fetch it from yet.
- **A file that cannot go** is left out as it is chosen, and the line over the box says why: more than
  five pictures and files, too big (4.5 MB for all of a text), or nothing in it. One the hub then refuses
  stays by the box with the reason.
- **A customer says the link does not open**: it is older than 30 days, or instant delivery was turned off
  or given a new address since. Send the file again.
- **A text with a file in it that never arrives** (Twilio's console says 11751, or only "undelivered"):
  the customer's phone company would not carry it. Each has its own limit, and the hub keeps a text's
  files under the smallest of them (600 KB), so it should be rare. There is no switch yet to send a small
  PDF as a link instead.
- **A voice clip or a video that does not play**: "The hub could not make this playable. Tap to try
  again." The hub was busy with two others, or the file is damaged. A tap asks again. **"It could not be read. The hub
  took too long to answer. Tap to try again."**: it was lost on its way, as on bad Wi-Fi, and the file is as good as it
  was. (Until 29 December 2026 that said, too, that the hub could not make it playable.)
- **"This device could not play it. Tap to try again."** under a voice clip ("This device could not play
  the video." for a video): the hub made it, and the device could not put it in a file or its player would
  not take it. Say which device; the reason is in the app's log.
- **"It could not be read. Tap to try again."** in the place of a file, **"The picture could not be fetched. Tap to try
  again."** in that of a picture: the hub did not give it. One that was lost on its way, as on bad Wi-Fi, comes by
  itself two seconds later, and one asked for in an outage once a hub answers again; for one the hub would not give, a
  tap asks again. (Until 28 December 2026 a picture that was lost once stayed so for as long as Texts was open, and a
  tap did nothing.) **"The hub is busy with other files just now. Tap to try again."**: it was at work on two others.
- **"This device could not open it"** on a link or a place: the device has nothing that opens such a link.
- **A tap sent twice** (a slow network) is one text: each carries the screen's own name for it.
- **No more than 300 texts an hour** leave the hub, the order texts counted in: the same guard as before.
  The guard against the same words to the same number within ten minutes is for the order texts only: a
  person may say "Yes" twice.
- A hub with no Twilio account shows the Texts tile to a manager alone, and says there where the account
  is typed.

### A hub that stops with texts in its line

A text is written down as "Sending" the moment it is put in the line, and goes out a moment later. The line
is in the hub's memory. Until December 2026 a hub that stopped dropped what waited there without a word:
the conversation said "Sending" for ever, the order's line said "Ready text is going out", and nobody knew
to do anything.

- **A hub that is stopped** (`hubctl update`, `hubctl restart`, the machine shut down in order) tells every
  text it drops that it did not go: "Not sent: the hub restarted before it went", in red in the
  conversation, at the front of the conversation's line in the list, and on the order's line ("Ready text
  failed 6:05 PM: the hub restarted before it went"). The text the hub is in the middle of sending is
  waited for (two seconds) and says what became of it.
- **A hub that died** (the power went, it was killed) could tell nothing. The hub that starts next asks
  Twilio what it has, as it does every few seconds. A text Twilio did take in the hub's last moment is
  found there and says "Sent" or "Delivered". Every other text that still says "Sending" from before is
  then marked "Not sent: the hub restarted before it went". While Twilio cannot be reached they keep
  saying "Sending": nothing can be known, and nothing can go either.
- **The hub never sends such a text itself afterwards.** "Your order is ready" an hour late, or a table
  called after the guests left, is worse than no text. A person sees "Not sent" and decides: send it
  again, call, or let it be.
- **A manager types another Twilio account** while texts wait: the same, with "the Twilio account was
  changed before it went".

For whoever changes this (`pos.twilio.TwilioMessenger`, `pos.texts.Texts.left_waiting`): a try of a text
that has not gone is put in the line with the text's outcome beside it, so `close` knows whom to tell, and
a try handed to a closed line is told at once. The look back at a start is made once in a hub's life, only
after an asking Twilio answered in full, and only for texts written down before this hub's own first: one
that waits in this hub's line goes. A hub with no Twilio account asks nobody and marks nothing.
`tests/test_texts_at_a_stop.py` holds each of these.

## What it costs

Twilio bills each text sent and each one received, and more for a text with pictures or files in it (an
MMS), whatever the number of them. A text whose files all went as links is an SMS, billed by its length: a
link makes it two or three parts long. Asking Twilio for the list of messages costs nothing, and neither do its
calls to the hub. Cloudflare's tunnel is free; the domain name is a few dollars a year.

## What is not built

- **Texting many customers at once**, offers, a newsletter. See above.
- An Excel, Word or PowerPoint file **in** a text: no phone company carries one, so it goes as a link
  ([Files the staff send](#files-the-staff-send)). The same file over WhatsApp would go as itself; WhatsApp
  is not built.
- Turning a spreadsheet or a Word file into a PDF before it goes. The hub has no program that draws them.
- Saying whether a customer opened a link, ending one link early, or a link good for longer than 30 days.
- Recording a voice clip on the POS, or sending a video from the camera (a video file can be chosen).
- Opening an Office file from before 2007, one with a password, or a zip. Showing a spreadsheet's charts
  or a document's pictures, or working out a formula.
- Writing a voice clip out as words.
- Saving a contact to the guest list, or an invitation as a reservation, with a tap. Both are read out;
  somebody types what they need from them.
- Playing a YouTube video inside the POS. Its card opens it on the device.
- A map anybody can move or zoom. It is one small picture; a tap opens the device's maps.
- Previews of links to Instagram, Facebook, TikTok and the like where the site shows a stranger nothing
  without signing in: those stay their words.
- Putting the address into Twilio's console by itself. The address is pasted by hand, once.
- Checking Twilio's signature with an account used through an API key: see "How it is kept safe".
- A way in without a domain name of your own (Cloudflare's throwaway addresses change with every start,
  and Twilio would have to be told each time).
- A text that confirms a reservation, sent by itself. Somebody can type one. (A waiting party is texted that
  its table is ready with a tap, since January 2027: `waitlist.md`.)
- Ready-made answers ("We open at 11"), and an answer when the restaurant is closed.
- A sound or a notification when a text comes: the dot on More and the number on the tile are all.
- Deleting a conversation, or keeping texts only so long.
- Blocking a number.
- Group texts: each person's texts are their own conversation.
- Rich RCS: cards, buttons, carousels.
- WhatsApp and other channels of Twilio's.
- Texting with no hub answering: the conversations are kept there.

## Not yet tried against the real Twilio

The tests stand a pretend Twilio in for the real one, answering as Twilio's pages say it does. Nothing was
read from or sent through a real account from here. The first text from a real phone is the proof. If it
does not show within half a minute, the line over the list says whether Twilio answers the hub, and
`sudo hubctl logs api` says what the hub heard.

The same goes for instant delivery and pictures: no call of the real Twilio's has reached a hub, no picture
was fetched by it, and the tunnel was never set up on a real hub. **Try it** proves the way from the
internet to the hub; the first text and the first picture prove the rest. What to look at when one does
not: the card says when Twilio last called; Twilio's console › Monitor › Logs › Errors says what Twilio
could not reach (11200) or fetch (63019); `sudo hubctl logs door` and `sudo hubctl logs api` say what
arrived, with the word in the address left out.

### What a text can carry, and links

The tests make their own small files (a voice clip as an Android phone records one, videos, a PDF, contact
cards as an iPhone and an older Android write them, an invitation) and run the real `ffmpeg` and
`pdftoppm` on them, and stand a pretend internet in for YouTube, the maps sites and OpenStreetMap. **No
file from a real phone has gone through a real hub, and no link was looked up on the real internet from
here.** What the first real ones prove: that a voice clip from each kind of phone plays on each kind of
device, that a video plays on the Galaxy tablet and the iPad, that YouTube and the maps sites answer the
hub as their pages say, and that the small map draws. The video player and the opening of links on a
device were never run on a device. The hub's image with the two new programs was not built here either:
the first `sudo hubctl update` is the proof.

### Office files, and files the staff send

The tests make their own files (workbooks with dates, prices, formulas and several sheets, Word files with
tables, presentations, RTF, files made to grow huge or to fetch something) and send through a pretend
Twilio. **No file was sent through the real Twilio from here, and no spreadsheet a real program wrote was
read on a real hub.** What the first real ones prove:

- that a PDF sent in a text arrives on each phone company's phones (Twilio's pages say PDF is carried;
  each company still decides for itself);
- that a link opens on an iPhone and an Android phone, and that each saves or shows the file under its
  name;
- that **the restaurant's registration for texting allows links**. Phone companies look harder at texts
  with links in them. The A2P 10DLC campaign (Twilio's console, under Messaging) says whether its texts
  hold links ("embedded links"): if it says no, change it before sending a file as a link, or the phone
  companies may drop those texts;
- that the file chooser opens on each device (it was never run on one), and that a spreadsheet from Excel,
  Numbers and Google Sheets each reads as it should.

## The calls

Who may: the roles that hold the power `texts`. Staff have no token: a screen passes who is signed in
(`staff_id`). 404 `unknown_staff`, 403 `not_allowed`.

What the calls that answer JSON say is written down as types (`backend/src/pos/api/answers/texts.py`), and
every test that reads one holds it to them (`answers.md`). A file's card and a link's preview are one
type each: `is` says which of the other keys are there.

| Call | What it does |
| --- | --- |
| `GET /texts?staff_id=&q=&limit=` | The conversations, the one with the newest text first: `phone` (+17815550142), `digits`, `name`, `unread`, `stopped_ms`, `last`. Beside them `on` (the hub has a Twilio account), `number` (what the restaurant texts from), `unread` (conversations not read), `listening` (`ok`, `at_ms`, `said`) and `send` (`pictures`: a picture can go now; `most`, `bytes`: how many pictures and files and how heavy together; `files`: a file can go now; `carried`: the endings of the kinds that go in a text; `file_bytes`: how heavy those may be together; `link_days`: how long a link works) |
| `GET /texts/unread?staff_id=` | `on` and `unread` alone, for the button |
| `GET /texts/with/{number}?staff_id=&before_ms=&limit=` | One conversation: `thread`, `texts` the oldest first (the newest hundred, or those before `before_ms`; a page never ends in the middle of the texts of one second and is then longer than `limit`, so the page before it leaves none out), `more`, `send` as above, and `wrap` (`before`, `after`): what a first text goes with around it. A text: `id`, `inbound`, `body`, `at_ms`, `state` (`received`, `waiting`, `sent`, `delivered`, `read`, `failed`), `channel` (`sms`, `mms`, `rcs`), `pictures` (`n`, `type`, `image`), `code`, `said`, `kind` (empty: typed; `ready`, `out`, `delayed`: the POS's own; `table`: a host's tap told a waiting party that its table is ready; `elsewhere`), `order_id`, `by`. Each of `pictures` also says its `kind` (`picture`, `sound`, `video`, `card`, `invite`, `pages`, `words`, `sheet`, `doc`, `slides`, `file`), the `name` of a file the staff sent and whether it went as a `link`; a text its `links` (the first two `https` links in its words, a link to its own file not counted), a conversation's `last` the `kinds` of its files, and the answer `previews` (`links`, `maps`: what the location has on) |
| `POST /texts/with/{number}` | `{staff_id, body, device, id, name, pictures, files}`: sends. `pictures` are JPEG, PNG or GIF as base64; `files` are `{name, data}` with the file as base64; five of both together at the most, and with one, `body` may be empty. The hub decides which file goes in the text and which as a link, and adds the links to the words. The answer is the text, `waiting`, its `pictures` in the order pictures, files in the text, linked files. 409 `no_service`, 409 `stopped`, 409 `no_way` (a picture or a file, and the hub cannot be reached from the internet), 422 `no_number`, `no_text`, `too_long` (the links counted), `bad_id`, `too_many`, `too_big`, `bad_picture`, `bad_file` (empty, or not base64) |
| `POST /texts/with/{number}/read` | `{staff_id}`: the conversation was opened |
| `GET /texts/picture/{id}/{n}?staff_id=` | A picture of a text, a customer's or one the staff sent. 404 `unknown_picture`, 502 `not_fetched` |
| `GET /texts/picture/{id}/{n}?staff_id=&as=` | A file as the hub makes it for a screen: `as=sound` (an MP3), `video` (an MP4), `still` (a JPEG of a video), `page` with `&page=1` (a JPEG of a PDF's page), `map` (the small map of a place that came as a card; 409 `off` where maps are off). Made the first time it is asked for, and kept. 422 `not_read` for a file the hub cannot read as that, 409 `no_tool` without the program, 409 `busy` while two others are being made (neither is a 5xx: a screen told so does not go looking for another hub) |
| `GET /texts/card/{id}/{n}?staff_id=` | What a file that is no picture is, read by the hub: `is` is `sound` or `video` (with `seconds`), `contact` (`name`, `org`, `phones` of `number` and `label`, `emails`, `address`, `url`, `note`, `more` other cards in the file), `place` (`name`, `address`, `lat`, `lng`, `url`), `invite` (`title`, `starts_ms`, `ends_ms`, `all_day`, `where`, `about`), `words` (`words`, `more`: cut short; `of` is `word`, `powerpoint` with `slides`, or `rtf` where they are a document's), `pages` (`pages` shown, `more` beyond them), `sheet` (`of` is `excel` or `csv`; `sheets` of `name`, `rows` of cells, `more`: it goes on, `all`: how many rows it has where the file says; `more` sheets not shown), or `file` (`of` is `old` for an Office file from before 2007 or one with a password) |
| `GET /texts/link/{id}/{n}?staff_id=` | What the text's link number `n` leads to: `is` is `video`, `place`, `page` or `none`, with `url`, `host`, `site`, `title`, `about`, `by`, `name`, `address`, `lat`, `lng`, and `image` (there is a picture). 409 `off` where previews are off, 404 `unknown_link` |
| `GET /texts/link/{id}/{n}/image?staff_id=` | That picture, a JPEG: a video's still, a page's picture, a place's small map |
| `GET /settings/text_previews`, `PUT /settings/text_previews` | `{"links": true, "maps": true}`. The `PUT` takes the manager Bearer token and both words; a bad body is 422 |

Twilio's own calls, which come through the push door and are in no list of the API's (`<word>` is the
hub's word; a wrong one is 404):

| Call | What it does |
| --- | --- |
| `POST /twilio/<word>/text` | A text came. Only `MessageSid` is read: the hub asks Twilio for that text. Answers an empty TwiML `<Response/>` at once |
| `POST /twilio/<word>/status` | Something became of a text the restaurant sent. The same |
| `GET /twilio/<word>/media/<text>/<n>/<until>/<mark>` | A picture or a file of a text that is being sent, while `until` has not passed and `mark` is the hub's. 404 otherwise |

And a customer's phone's, through the same door, with no word in it:

| Call | What it does |
| --- | --- |
| `GET /f/<token>/<name>` | A file that went as a link, while the token's day has not passed, its mark is the hub's, and the hub wrote the token down beside a file it still keeps. 404 otherwise, whatever the reason. `HEAD` the same without the file |

A manager's, on Keys and connections (`hub-keys.md`): `POST /hub/texts/way` turns it on (`{"again": true}`
makes a new address), `DELETE /hub/texts/way` turns it off, `POST /hub/texts/way/try` tries it
(`way_tried.door`, `way_tried.outside`). `GET /hub/keys` says how it stands under `texts_way`: `on`,
`address`, `url` (the address for Twilio, word and all: a manager's alone), `door`, `called_ms`.

The change feed says `texts` when a text came, one went, one was delivered or was not, or a conversation
was read (`GET /live`).

The code: `backend/src/pos/texts.py` keeps the conversations and makes the rules (`Texts`), and asks Twilio
(`Listener`; `hear` for one text Twilio called about); `backend/src/pos/texts_pg.py` is the conversations
in PostgreSQL (`PgTextStore`) and the choice between the two stores (`default_text_store`);
`backend/src/pos/twilio.py` reads Twilio's list and
its pictures (`heard`, `one`, `pictures_of`, `picture`) and sends a typed text (`deliver`);
`backend/src/pos/api/texts.py` is the calls; `backend/src/pos/text_media.py` sorts a text's files, runs
the programs and reads cards, invitations and words; `backend/src/pos/text_docs.py` reads Office files;
`backend/src/pos/text_out.py` says how a file the staff send goes (what a text carries, a file's name as
it is kept and as it goes out); `backend/src/pos/text_links.py` looks at links and
draws the map. Twilio's way in: `backend/src/pos/online/twilio_way.py` (the
word, the addresses, the marks), `online/file_links.py` (the token of a link to a file), `online/door.py`
(what the door lets through), `online/wayin.py` (telling
the door), `api/keys.py` (turning it on, trying it). In the app: `lib/texts.dart`, `lib/text_pictures.dart`
(choosing a picture and making it fit, choosing a file, and which way a file goes),
`lib/screens/texts_screen.dart` (one text as it is drawn: `texts/bubble.dart`), its `HomeEntry` in
`lib/screens/orders/view.dart`, and `lib/screens/hub_keys/card.dart` and `texts_way.dart` for the card; `lib/text_files.dart`
(the hub's answers about files and links, and the words for them), `lib/screens/text_files.dart` (the row of
a sound, the tiles and cards, and `TextFiles`, which asks the hub once and owns the one player) and
`lib/screens/text_video.dart` (the video over the screen).
Tests: `backend/tests/test_text_inbox.py`, `backend/tests/test_text_way.py`, `test_text_media.py`,
`test_text_links.py`, `test_text_attachments.py` (with the made-up files of `tests/textfiles.py`),
`test_text_docs.py`, `test_text_files_out.py`,
`apps/pos_app/test/texts_test.dart`, `texts_look_test.dart` (how it reads and what moves),
`text_pictures_test.dart`, `texts_way_test.dart`, `text_files_test.dart`, `text_office_test.dart`,
`text_files_out_test.dart`, `texts_not_read_test.dart` (what a hub does not give, and the words in the box).

## An older hub, an older app

An app newer than its hub shows no Texts tile and no line on a to-go order. A hub newer than its apps
keeps the conversations all the same, and the order texts go as before. Update the hub first.

An app newer than its hub shows a voice clip, a video or a contact as it did before: "A file the POS does
not show". A hub newer than its apps changes nothing on them. The two switches under Location show only on
a hub that knows of link previews.

**Choose a file** shows only on a hub that sends files (an older hub would send the text without its
file, so none is offered there), and the button stays the picture button. An app older than its hub shows
a sent file's name nowhere, and an Office file as "A file the POS does not show": it never asks the hub
what such a file is. An app newer than its hub shows an Office file the same way. The push door is
updated with the hub: an older door answers a link "not found".

The picture button shows only on a hub that knows of pictures in the staff's texts, and the part
**Instant delivery and pictures** of the card only on a hub that knows of Twilio's way in. The hub's push
door is updated with the hub (`sudo hubctl update`): an older door turns Twilio away, and **Try it** says
so.
