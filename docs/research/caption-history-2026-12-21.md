# What TV, tape and DVD captions did better, and what Seal can borrow (#388)

**The answer in brief.** No earlier research on this was saved, so this report is the first. The old captions people
remember as better were mostly better because **a person wrote them, checked them and timed them before the program
aired**. The technology that carried them (a hidden line in the TV signal) was sturdy and simple, but it did not make
the words better. *Live* TV captions, typed or re-spoken by people, ran about 5 to 6 seconds behind in UK measurements,
and in a 2026 US study deaf and hard-of-hearing viewers rated live TV captions about the same as automatic ones. Seal
can't copy the advance editing, because nobody can edit a dinner conversation before it happens. It can copy the
**steadiness**: settled words that stop changing, lines that break where speech breaks, and text that rolls instead of
jumping. The best first step is small. Seal fades a whole paragraph while someone is talking, including words it has
already settled; it could fade only the words still being worked out.

**On sound effects** (added after the owner's note): see [section 8](#8-sound-effects-in-seals-captions). Seal can add six
sounds with the classifier it already uses: music, thunder, dogs, crying, breaking glass and running water. It should not
add fire or smoke alarms.

2026-12-21. Desk research from public sources plus a read of Seal's code at `06369f8`. Nothing was built, and nothing
was tested with users or on a phone.

**Labels.** **Established**: an official document, a controlled study, or independent sources that agree. **Likely**:
one study, an abstract or a good secondary source, or a reasoned step from established facts. **Unconfirmed**: thin,
second-hand or not found.

## 1. How the old systems worked

| System | How the text traveled | What it could do | Label |
|---|---|---|---|
| **Line 21** (US, later CEA-608) | Text codes hidden in one line of the analog picture, just above the visible part | 15 rows of 32 characters, placed anywhere; three display styles | Established [1] |
| **Teletext subtitles** (UK, Europe) | Same idea, about 14 times the data rate (6.938 against 0.503 million symbols a second) | 40 × 24 character pages | Established [2] |
| **LaserDisc** | Line 21 inside the recorded analog picture; needs a decoder in the TV or a box | Same as Line 21 | Likely [3] |
| **DVD subtitles** | Pictures of text laid over the video, up to 32 tracks | Any font or language; not searchable or resizable text | Established [4] |
| **Line 21 on DVD** | Caption text stored in the video stream; the player puts it back into its analog output | Same as broadcast; the TV draws it | Established [4] |
| **CEA-708** (US digital TV) | 9,600 bits a second reserved in the digital signal | The viewer can choose font, size and colors | Established [5] |

**Where it came from.** In 1971 the US National Bureau of Standards and ABC sent captions experimentally, using a
method first built to hide a time code in the TV signal. ABC, NBC and PBS began regular captioning in 1980, when
decoder boxes went on sale. **Established** [6].

**The law.** The Television Decoder Circuitry Act of 1990 required a built-in decoder in TVs with screens of 13 inches
or more from July 1, 1993. Before that, as the Act itself says, a viewer had to buy a separate decoder. **Established** [7].

**Why VHS kept Line 21 but usually lost teletext.** Line 21 was part of the picture signal, so a recorder copied it
along with the picture. It was also slow: two characters per line, about 60 a second (our arithmetic). A home VHS deck
could hold that, but teletext's rate was beyond it. **Likely** [2][8]: a patent and a technical history agree, but some
readers of that history remember teletext surviving on tape.

**What DVD shows about carrying captions.** Many newer players send only HDMI, which has no hidden line, so captions
that are on the disc never appear. In one 2025 test, two new DVD players failed this way. **Likely** [9] (one careful
reviewer). The captions were fine; the equipment stopped passing them on.

### Audio cassettes

We found **no captioning system for ordinary audio cassettes**. The nearest thing is Philips' **Digital Compact
Cassette** (DCC, 1990s), a digital tape in a cassette shape. It had a text channel for titles and, in principle, lyrics
in time with the music. Reports describe very few tapes that used it, among them a Bee Gees album. It was for music, not
for deaf listeners. **Likely** [10]. If the owner's "cassette" meant **video** cassette, Line 21 on VHS is the match.

## 2. Live captions made by people

Two methods: **stenographers** typing on a chorded keyboard (in a classroom or meeting this service is called CART), and
**respeakers**, who repeat what they hear into speech recognition trained to their voice.

| Measured | Result | Label |
|---|---|---|
| UK live TV delay, 2013–2015 | Averages between 5.1 and 5.7 s; Ofcom recommended at most 3 s | Established [11] |
| UK live TV accuracy | Over 98% overall in the last report, on the NER score | Established [11] |
| One professional captioner, one lecture (2012) | 4.2 s behind, about 180 words a minute; that era's automatic captions were 7.9 s behind | Likely [12] |
| US live TV delay (2024 recordings) | Typically 7 to 12 s | Established [13] |
| People, NER score, 2018–2022 | Averages of 98.9% to 99.4% | Likely [14] (secondary summary) |
| Automatic, same research program | Close to 98%, with trouble on punctuation, names, numbers and who is speaking | Likely [14] (authors' slides) |

**NER and word error rate are different scales.** NER forgives edits that keep the meaning, so "98% NER" can't be set
against Seal's word error rate.

## 3. How captions were shown, and what the studies say

**The three styles** (**Established** [1]):

- **Pop-on:** a whole caption is built out of sight, then appears at once. Used for prepared programs.
- **Roll-up:** 2 to 4 rows; a new row pushes the others up. Used for live TV [15]. US rules said the roll "must appear
  smooth to the user" and take no more than 0.433 s.
- **Paint-on:** characters appear directly on screen as they arrive.

**Craft rules.** The US captioning guide for education (DCMP) asks for no more than two lines, breaks where speech
naturally pauses, at least 1⅓ seconds on screen, and no more than 130 to 160 words a minute depending on level.
Speakers are shown by placing the caption under them, or by name in parentheses. **Established** as guidance [16]. The
`>>` for a new speaker is common in US live captions, but we did not find its rule in a primary source: **Unconfirmed**.
US TV rules require captions to identify speakers and convey sounds as well as words. **Established** [15].

**What the studies found:**

| Question | Finding | Label |
|---|---|---|
| Does text that keeps changing hurt? | In a 123-person online study, steadier live captions scored better on comfort, ease of reading, distraction and tiredness. Smooth scrolling plus fade-in did best. | Likely [17]; participants weren't selected for hearing loss |
| Word by word, or in phrases? | Word-by-word live subtitles held viewers' eyes on the text about 90% of the time. Phrase-sized pieces needed fewer eye movements. | Likely [18]; hearing viewers, watching TV |
| Do bad line breaks matter? | Breaks that split a phrase raised effort for hearing, hard-of-hearing and deaf viewers. Understanding did **not** drop. | Established [19] |
| Pop-on or roll-up? | 54 deaf and hard-of-hearing viewers: no significant difference in rating, and opinions split. | Established [20] |
| How fast is comfortable? | About 145 words a minute; most coped until about 170 (578 people). A later eye-tracking study found most viewers kept up with fast subtitles. | Established [21] |
| Does delay matter? | Yes. Even 2 s lowered ratings, most for people who also listen. Hard-of-hearing viewers rated delayed TV captions about two points lower out of seven. | Established [13] |
| Verbatim or edited? | Deaf and hard-of-hearing users preferred verbatim with less delay over edited with more. | Likely [13] (cited there) |
| Should uncertain words look different? | In two studies (21 and 107 people), users preferred captions **without** confidence marking and worried that changing text would distract. | Established [22] |
| Do viewers need to know who is speaking? | Missing speaker names was a major complaint, above all in groups. | Established [20] |

**The catch for Seal.** Most of this is about TV, where the reader also wants to see a picture. At a table the reader
also wants to see faces, so "less time stuck on the text" probably matters just as much, but nobody has shown that for
an app like Seal.

## 4. Was the old way really better?

**Prepared captions: yes. Live captions: no longer clearly.**

| | Old captions better | Old captions worse |
|---|---|---|
| **Because of people and time** | Prepared text was checked, punctuated, timed to the speech, broken at phrases, placed near the speaker, and included sounds | Only for programs somebody paid to caption; useless for a conversation |
| **Because of the technology** | One simple standard that worked on any TV with a decoder; survived poor reception and VHS; finished text didn't rewrite itself | Small character set, one font look, later lost over HDMI |
| **Live, by people** | Better names, punctuation and speaker changes; readable editing | Seconds late; had to be booked and paid for |

- In one US study, professionally prepared captions beat live TV captions on both quality and understanding.
  **Established** [20].
- In the 2026 Gallaudet study (216 people), live TV captions and automatic captions were rated about the same. TV
  captions had *more* word errors (33.8% against 17.2%) but a slightly better NER score (95.3 against 94.3). The authors
  think most of the TV captions were human-made but couldn't be sure. **Established** [13].
- Automatic captions are still uneven. Live services averaged 10.9% word errors on English lectures, against 9.4% when
  the same services had the whole recording. **Established** [23].

So "the old captioning technology was better" is **half right**. The *result* was often better. The cause was human
editing and advance timing, not the tape, disc or signal. The one real technical advantage was that a finished caption
stayed finished.

## 5. Lessons for Seal, ranked

Proposals only. Anything marked "look" or "motion" changes the frozen v1.0 interface (`docs/design/v1-polish-spec.md`),
so it needs a mock-up and the owner's approval first. Cheap = up to a day or so; medium = several days; large = weeks.

### What Seal already does as well or better

- **Speaker names in words and color** above each line, not a bare `>>` (`ContentView.swift`, `speakerLabelRow`).
- **Bracketed sounds** such as `[Laughter]`, on their own line (`SoundLabel.swift`, ADR 0016).
- **Short delay:** a word shows about 0.2 to 0.3 s after it is said (median; about 1 s at the 95th percentile) in Mac
  replays (`docs/perf/whole-system-replay-results.md`). No iPhone figure is recorded (`docs/perf/caption-latency-baseline.md`).
- **Settled words don't change.** A word is final once two passes in a row agree on it and it ends 0.6 s before the
  newest audio (`TailCommitter.swift`).
- **Earlier text stays on the page.** Scroll back and the screen stops following (`AutoScroll.swift`).

### The ranked ideas

**1. Keep settled words at full strength; fade only the unsettled ones.** *Cheap. Look.*
Today, one unsettled word fades the **whole paragraph** to about 60%, settled words included, and it returns to full
strength when nothing is open (`ContentView.swift` line 1132, `CallPopupView.swift` line 197, `CaptionLine.isFinal`). In
steady talk, the paragraph being read is therefore the faint one. `CaptionLine` already stores settled and unsettled
words separately, and translated captions already draw two strengths in one line (`TranslatedCaptionView.swift`). This is
the closest match to what old captions did well. From reading the code, not measured. [17]

**2. Measure how steady the text is.** *Cheap. No visible change.*
The replay test scores accuracy and delay (`docs/perf/whole-system-replay-results.md`), and speaker label changes are
counted separately (`docs/perf/speaker-label-stability.md`). We found nothing that counts how often a word already on
screen changes, or how often a paragraph's fade switches. Add both to the replay (`Packages/SystemReplay`), so ideas 1,
3 and 7 can be judged by numbers. [17]

**3. Stop breaking lines in the middle of a sentence.** *Medium. Already ticket #285.*
Seal starts a new line at a 1.2 s pause or a new speaker (`CaptionStream.swift`), with no regard for the sentence. Its
own replay found breaks such as "How do you see" / "mean I think the network is bad," with words misheard at the break.
Caption craft says to break at natural phrase ends. This research adds a reading reason to a ticket opened for
accuracy. [16][19]

**4. Roll the text up smoothly instead of jumping.** *Cheap. Motion.*
Seal moves to the newest text without animation on every update (`ContentView.swift` line 1191; `CallPopupView.swift`
line 210). TV rules required a smooth roll of under half a second, and the steadiest version in the 2023 study used
smooth scrolling. It must respect Reduce Motion, and the owner should decide whether it fits "fades only". Try it after
idea 1. [1][17]

**5. Catch more of the five sounds Seal already labels.** *Cheap. No new feature.*
In our test the app caught 49% of the five sounds on average, and 18 of 65 laughs. Accepting near names added 5
points, all of it in applause and phone ringing (laughs didn't improve), with wrong labels going from 2 clips to 3 of 260
(`docs/perf/sound-labels-yamnet-vs-apple.md`). Viewers do ask for sounds. [15][20]

**6. Break up a long turn by one person.** *Cheap to medium. Look.*
One person talking without a 1.2 s pause makes one paragraph that never ends (`CaptionStream.swift` has no length
limit). TV captions never exceeded 2 to 4 rows. A new paragraph at a sentence end, after a set length, would give the eye
a place to return to. The benefit is reasoned, not tested. [1][16]

**7. Test showing words a phrase at a time.** *Medium to build and test. Look. Do not ship on this evidence.*
Seal shows new words as each pass finds them, about every 0.5 s (`AdaptiveHop` in `TailCommitter.swift`). Phrases read
more easily in TV studies, but waiting for one adds delay, and delay is what viewers punish most. Try it in replay, then
with the first user, only if 1 to 4 aren't enough. [13][18]

### Leave these alone

- **Dimming uncertain words.** `docs/ideas/speech-and-audiology-ideas.md` lists it as a cheap idea that fits. The study
  that asked deaf and hard-of-hearing people points the other way [22]. **Suggest dropping it.**
- **Shortening or rewriting speech to slow it down.** It adds delay, hides what was said, and goes against "never
  silently drop speech" (ADR 0012).
- **Placing captions by speaker position, `>>`, all capitals, 32-character rows.** These solved TV's problems. Seal has
  no picture to place text on, and already names speakers.

One loose end: Seal works out which words were loud (`EmphasisLevel.swift`), but no screen draws it. Not a proposal,
just a note that the work is done and unused.

## 6. Which videos the owner may remember

All links were checked on 2026-12-21. Which ones the owner actually sent is **Unconfirmed**.

1. **[Closed captions on DVDs are getting left behind](https://www.youtube.com/watch?v=OSCOQ6vnLwU)**, Technology
   Connections, May 2025. **Best match.** Covers DVD players and says many old captions "were done with much more care
   than any automatic captioning system could ever achieve", which is close to the owner's claim.
2. **[Closed Captioning: More Ingenious than You Know](https://www.youtube.com/watch?v=6SL6zs2bDks)**, Technology
   Connections, December 2018. **Strong match.** Shows captions surviving on a VHS cassette, a decoder box, and
   placement by speaker. Video 1 links to it.
3. **[DCC in 2023 - viewing the hidden info on old tapes…and other things](https://www.youtube.com/watch?v=GJSlkNbpPsM)**,
   Techmoan, September 2023. **Possible**, if "cassette" meant audio: text hidden on digital cassettes.
4. **[Rare DCCs and the mystery of the missing lyrics](https://www.youtube.com/watch?v=5zDiE8-e1h0)**, Techmoan, April
   2019. **Possible**, for the same reason.
5. **[Analog TV was smarter than you think](https://www.youtube.com/watch?v=So2tNhuiuB0)**, VWestlife, January 2025.
   **Possible.** Captions and other data hidden on old video tapes.
6. **[Laserdisc Closed Captions CC | How to actually SEE the subtitles](https://www.youtube.com/watch?v=71OJzYzVbmw)**,
   5 Minutes Of Retro, May 2025. **Less likely.**

## 7. What we couldn't confirm

- Which videos were sent, or what was said about them.
- Ofcom's four reports at the source: its site refused automated reading, so those figures come from a press release
  copy and two news summaries. The BBC's subtitle guidelines couldn't be read for sections 1 to 6; section 8 uses them.
- The full text of [14] (article) and [18]; we read abstracts, slides or later papers that describe them. The often
  quoted "88% against 67%" figure for scrolling against block subtitles was not found in anything we could open.
- A peer-reviewed figure for how accurate CART is today, or any head-to-head of CART and a current phone app.
- Any study of stable against changing captions with deaf or hard-of-hearing people **in face-to-face talk**. Ideas 1, 4
  and 7 rest on studies of video.
- How visible the fade in idea 1 is on a real phone.

## 8. Sound effects in Seal's captions

### How TV and video caption sounds

| Question | What the rule books say | Label |
|---|---|---|
| **Which sounds?** | Only those that matter. The DCMP Key captions a sound if it's needed to understand or enjoy the program, and background sounds only if essential. The BBC says not every "creak and gurgle". US rules require captions to convey sounds as well as words. | Established [15][24][25] |
| **What wording?** | Short, present tense, and it names **what made the sound**: `[dog barking]`, not "noise". Specific beats vague. | Established [24] |
| **A lasting sound or a sudden one?** | DCMP: `[dog barking]` if it goes on, `[dog barks]` if it's sudden. The BBC and Netflix mostly use the short verb form (`FLOORBOARDS CREAK`, `[horse neighs]`). The books disagree. | Established [24][25][26] |
| **When it carries on?** | Don't name it again: `[pig squealing]`, then `[squealing continues]`. | Established [24] |
| **Music?** | Describe it in brackets if it matters, or show a ♪ in the corner. Skip music under 5 seconds, and never caption it at the cost of speech. | Established [24] |
| **Off screen?** | DCMP uses italics; Netflix forbids them for sounds. | Established [24][26] |
| **On its own line?** | Yes, apart from speech. The BBC uses capitals, DCMP and Netflix square brackets. | Established [24][25][26] |

We found no separate rules for VHS or DVD: both mostly carried the TV captions (section 1). **Likely**. Automatic captions are
where sounds get lost: in one sample of YouTube videos, 4% had any sound captions. **Likely** [27].

**One big difference.** TV rules skip a sound the viewer can see. Seal has no picture, so it can't know that. It also can't
judge whether a sound "matters", so the choice of sounds has to do that job.

### What deaf and hard-of-hearing people ask for

- **Alarms and voices first.** In a survey of 201 people, urgent alerts and being spoken to rated highest, then signs of people
  nearby. Nature and outdoor background sounds rated lowest. **Established** [28].
- **Not everything.** 63% wanted some sounds filtered out, mostly background noise. Some asked to choose which. **Established** [28].
- **Wrong labels wear people out.** In homes, a fan kept showing as a microwave, so one person kept going to check. Worse was
  a sound caught only *sometimes*: a family trusted it for knocks, and a visitor was left at the door. **Likely** [29] (few homes).
- **How good is good enough?** Of eight people trying a watch app, six wanted at least 80% right and five accepted a 5-second
  delay. For urgent sounds they would take mistakes to get speed; for everyday sounds, seven found repeated mistakes
  annoying. **Likely** [30] (eight people).
- **On video,** 57% of 168 viewers wanted sounds that matter to the story or set the mood; 14% wanted every sound. Several
  worried about clutter. **Likely** [27].

By that 80% wish, only thunder, sneezing and music pass in our test. Nothing we could add is dependable enough to *rely* on.

### What the phones already do

| | Sounds | How it shows | What the maker says |
|---|---|---|---|
| **iPhone Sound Recognition** | A list you turn on: doorbell, siren, crying baby and more, plus your own | A notification | "Don't rely on your iPhone" for sounds where you may be harmed, or in an emergency [31] |
| **Android Sound Notifications** | Smoke and fire alarms, sirens, baby, dog, knocking, doorbell, appliance, phone, water | A notification | We didn't find a matching warning on its help page [32] |
| **Google Live Transcribe** | Sounds such as "Laughing", "Doorbell" or "Music" beside the words | In the text, with a switch to hide them | [33] |
| **Seal today** | Laughter, applause, doorbell, phone ringing, knocking | `[Laughter]` on its own line | "Not a safety alert" (ADR 0016) |

Live Transcribe is the closest match to what the owner asked for. **Established** (each maker's help page).

### How well Seal would hear them

We ran 18 more sounds through the classifier Seal already uses: 1,052 open clips and 9 hours of meetings. Full table:
[`docs/perf/sound-candidates-apple.md`](../perf/sound-candidates-apple.md).

| | Sounds, with how many were caught alone and over talk |
|---|---|
| **Good** | Thunder 95% / 95%, music 89% / 85% (needs the "lasting" rule), sneezing 91% / 64% |
| **About like today's five (49%)** | Siren 69 / 62, running water 67 / 42, coughing 63 / 52, dog 59 / 49, car horn 57 / 43, screaming 56 / 39, glass 53 / 47, crying 47 / 41 |
| **Not good enough** | Microwave 50 / 28, rain 44 / 45, cheering 33 / 24, door slam 27 / 21, crowd 24 / 10 |
| **Too few clips to judge** | Smoke or fire alarm 5 of 15, alarm clock 11 of 12 |

### Recommended list and behavior

**Add six:** `[Music]`, `[Thunder]`, `[Dog barking]`, `[Crying]`, `[Glass breaking]`, `[Running water]`. Each tells you
something about the room that the words don't, and each was rarely wrong.

- **Coughing and sneezing: optional.** They're heard well, but they add a line about somebody's body mid-conversation and
  the listener can often see it.
- **Siren and car horn: hold.** They're heard fairly well, but they're the sounds people act on. In our
  test 31% to 57% were missed.
- **Fire and smoke alarms: don't add.** Two in three were missed, and microwaves set the label off. **Seal must never be
  someone's only smoke alarm.** If any alert sound is ever added, Settings and the store page need plain words such as
  "Seal can miss sounds. Don't rely on it for alarms", as Apple does. That wording is the owner's to approve.

How it should behave, from the rule books and the measurements:

1. **Say a lasting sound once, when it starts.** Show it again only after it has been quiet for a while (30 seconds is our
   starting guess, not measured). Today a long sound adds a line every few seconds.
2. **Music counts only after about 6 seconds.** That cut captions in meetings from 11 an hour to about one in three hours.
3. **Remember each sound separately,** so music and a barking dog can't take turns filling the screen.
4. **Speech always wins.** A sound never replaces or hides words. Today a sound also closes the paragraph being spoken; it
   would read better if the label waited for the next natural break. *Look choice: the owner should see it first.*
5. **Plain words, no alarm styling,** as ADR 0016 already says.

Three examples, as text only:

```
Speaker 1: Did you want more coffee, or are you
           [Dog barking]
           all right for now?
```
Today's style: the label lands where the sound happens and splits the sentence.

```
Speaker 1: Did you want more coffee, or are you all right for now?
[Dog barking]
Speaker 2: Who's at the door?
```
Recommended: the label waits for the break. It arrives a little later.

```
[Music]
Speaker 1: Oh, I love this one.
Speaker 2: We danced to it at your wedding.
```
Lasting sound: shown once, with nothing repeated under it.

*Look choices for the owner:* whether labels wait for a break, whether music shows as `[Music]` or ♪, and whether there's a
switch to hide sounds, as Live Transcribe has. Mock-ups come before any of these is built.

**Not confirmed:** how any of this does with a real phone in a real room, whether Seal's first user wants these six, and how
Android's classifier does on them. No study we found tested sound labels inside live captions of a face-to-face talk.

## Sources

1. FCC rule for analog caption decoders, [47 CFR 79.101](https://www.govinfo.gov/content/pkg/CFR-2023-title47-vol4/pdf/CFR-2023-title47-vol4-sec79-101.pdf).
2. Hackaday, [History of Closed Captions: The Analog Era](https://hackaday.com/2021/04/14/history-of-closed-captions-the-analog-era) (rates, VHS, reader dispute).
3. Videos 1 and 6 in section 6 (LaserDisc support, and a decoder shown working).
4. Jim Taylor, [DVD FAQ](https://demystified.info/dvdfaq.html), question 1.45; [subpicture format](https://en.wikibooks.org/wiki/Inside_DVD-Video/Subpicture_Streams).
5. NCAM, [DTV captioning brief](https://lists.w3.org/Archives/Public/public-tt/2003Mar/att-0000/ncamdtvcapbrief.pdf), citing FCC order 00-259.
6. NIST, [Closed Captioning for the Hearing Impaired: How it Originated](https://www.nist.gov/node/449291).
7. [Public Law 101-431](https://www.govinfo.gov/content/pkg/STATUTE-104/pdf/STATUTE-104-Pg960.pdf), 1990.
8. [US patent 5565997](https://patents.google.com/patent/US5565997), on recording teletext-type data on home video recorders (read through search extracts).
9. Video 1 in section 6 (captions read in full).
10. Hackaday, [ITTS](https://hackaday.com/tag/itts/); DCC Museum, [ITTS documentation](https://digitalcompactcassette.github.io/Documentation/ITTSbox) and [the Bee Gees tape](https://www.youtube.com/watch?v=tAsbZ3gjG1k).
11. Ofcom reports, second-hand: [third report, press release](https://www.wired-gov.net/wg/news.nsf/articles/Ofcom+publishes+third+report+on+quality+of+live+TV+subtitles+20052015151500?open=) (5.7 s, then 5.1 s); [fourth report, Limping Chicken](https://limpingchicken.com/2015/12/04/deaf-news-ofcom-publishes-fourth-report-into-live-subtitles-saying-delay-is-too-long/) (5.6 s, over 98%); [first report, EPRA](https://www.epra.org/news_items/access-services-ofcom-s-first-report-on-the-quality-of-live-tv-subtitles).
12. Kushalnagar, Lasecki and Bigham 2012, [A Readability Evaluation of Real-Time Crowd Captions in the Classroom](https://www.cs.rochester.edu/hci/pubs/pdfs/caption_readability.pdf).
13. Thompson, Waller et al. 2026 (Gallaudet), [Are Caption Metrics Broken?](https://arxiv.org/abs/2609.11408), ASSETS '26.
14. Romero-Fresco and Fresno 2023, [The accuracy of automatic and human live captions in English](https://doi.org/10.52034/lans-tts.v22i.774); [authors' slides](https://webs.uab.cat/livesubtitling/wp-content/uploads/sites/209/2023/06/LiveSubtitling_Conference_PabloRomeroFresco_NazaretFresno.pdf). The 98.9% to 99.4% range came from a search extract of a later paper.
15. FCC, [Closed Captioning Quality Order, FCC 14-12](https://docs.fcc.gov/public/attachments/fcc-14-12a1.pdf), 2014.
16. DCMP Captioning Key: [text](https://dcmp.org/learn/597), [presentation rate](https://dcmp.org/learn/captioningkey/601), [speaker identification](https://dcmp.org/learn/captioningkey/603).
17. Liu et al. 2023 (Google), [Modeling and Improving Text Stability in Live Captions](https://research.google/pubs/modeling-and-improving-text-stability-in-live-captions/), CHI EA '23.
18. Romero-Fresco 2010, [Standing on quicksand](https://doi.org/10.1163/9789042031814_014) (abstract); Rajendran et al. 2013, [Effects of text chunking on subtitling](https://doi.org/10.1080/0907676x.2012.722651) (abstract, and as described in [19]).
19. Gerber-Morón, Szarkowska and Woll 2018, [The impact of text segmentation on subtitle reading](https://pmc.ncbi.nlm.nih.gov/articles/PMC7901653).
20. Arroyo Chavez et al. 2024 (Gallaudet), [How Users Experience Closed Captions on Live Television](https://arxiv.org/abs/2404.10153), CHI '24.
21. Jensema 1998, [Viewer reaction to different captioned television speeds](https://dcmp.org/learn/30-viewer-reaction-to-different-captioned-television-speeds); Szarkowska and Gerber-Morón 2018, [Viewers can keep up with fast subtitles](https://doi.org/10.1371/journal.pone.0199331) (abstract).
22. Berke, Caulfield and Huenerfauth 2017, [Deaf and Hard-of-Hearing Perspectives on Imperfect Automatic Speech Recognition](https://doi.org/10.1145/3132525.3132541) (abstract).
23. Kuhn et al. 2024, [Measuring the Accuracy of Automatic Speech Recognition Solutions](https://arxiv.org/abs/2408.16287).
24. DCMP Captioning Key: [Sound effects and music](https://dcmp.org/learn/602).
25. BBC, [Subtitle Guidelines](https://www.bbc.co.uk/accessibility/forproducts/guides/subtitles/), sections 16 and 17.
26. Netflix, [English (USA) Timed Text Style Guide](https://partnerhelp.netflixstudios.com/hc/en-us/articles/217350977-English-USA-Timed-Text-Style-Guide), section I.16.
27. May et al. 2025, [review, survey and interviews on non-speech captions](https://www.frontiersin.org/journals/computer-science/articles/10.3389/fcomp.2025.1575176/full), Frontiers in Computer Science. The 4% figure is its account of an earlier 2024 study.
28. Findlater et al. 2019, [survey of 201 people on wearable sound awareness](https://par.nsf.gov/servlets/purl/10106042), CHI '19.
29. Jain et al. 2020, [HomeSound](https://par.nsf.gov/servlets/purl/10172668), CHI '20.
30. Jain et al. 2020, [SoundWatch](https://soundability.eecs.umich.edu/img/portfolio/Jain_SoundWatch_ASSETS2020.pdf), ASSETS '20.
31. Apple, [Recognize sounds using iPhone](https://support.apple.com/guide/iphone/iphf2dc33312/ios).
32. Google, [Sound Notifications](https://support.google.com/accessibility/android/answer/10092548).
33. Google, [Live Transcribe](https://support.google.com/accessibility/android/answer/9158064).

**For the evidence log.** `docs/research/evidence/` holds one entry per finding *that informs a decision*. Nothing has
been decided here, so no entry was added. If the owner picks an idea, its entry should take the matching source above.
**Public use** until then: Internal.
