# Car content

The car API defines how a native car integration asks a host app for its
library. It is the data contract between the two sides: the host describes its
books as plain rows, and the native layer requests and plays them.

The native CarPlay and Android Auto renderers that draw these rows on a head
unit are built in later phases. This page documents the contract they consume,
which a host can implement and test today.

flureadium never reaches into the host's data or decides policy. Everything the
head unit needs arrives through one object the host registers, and all
user-facing text is passed in already localized. That keeps the plugin free of
any app-specific or localization concerns.

## Registering a provider

Call `registerCarContentProvider` once during app start, before a car connects:

```dart
Flureadium().registerCarContentProvider(
  myProvider,
  strings: CarContentStrings(
    emptyRootTitle: 'Nothing to play yet',
    emptyRootSubtitle: 'Books you add will appear here.',
    voiceUnavailable: 'This voice is not installed.',
    offline: 'This book needs a connection.',
  ),
);
```

Call `unregisterCarContentProvider()` to remove it (for example in tests, or
when tearing down). The channel handler stays installed either way, so a car
process that launches cold and calls in before registration gets an empty
result rather than an error.

## Refreshing a live car surface

The car transport is otherwise one-directional: native asks, the host answers.
`refreshCarContent()` is the one outbound signal, telling a connected head unit
to re-ask for its browse tree after the library changes:

```dart
Flureadium().refreshCarContent();
```

Call it on every browsable-set mutation: a book added, deleted, categorized,
completed, or renamed. It is fire-and-forget and a no-op when no car surface is
connected, so it is safe to call unconditionally; coalesce bursts on the host
side so a bulk import collapses to one refresh. On iOS it asks for `rootTabs()`
and the car strings again. If the tab set (an id, a title or an icon) or the
strings changed, the root is rebuilt: the first book arrives while the empty root
is showing, the library empties, the provider is unregistered, or the app locale
changes. When the provider has no strings, the host's fallback strings stand in.
Otherwise the retained root-tab lists repaint in place and pushed detail lists
re-fetch on the next navigation. On Android it re-notifies each subscribed
browse parent (`notifyChildrenChanged`), so Android Auto re-queries and repaints
those rows. With no car subscribed it does not call your provider, unless Android
Auto's empty-library error is still set; then it asks for `rootTabs()` to clear
that error once tabs are back.

### Telling Android Auto the library is empty

Android Auto picks its first screen when it connects, seconds before your car
engine can answer. The media service therefore remembers the last root outcome,
and a refresh makes that memory unsure. Report your own cheap answer after each
refresh, and once at startup, so an emptied library opens on the full-screen
message:

```dart
Flureadium().refreshCarContent();
await reportCarLibraryEmpty(await countCarPlayableBooks() == 0);
```

Pass `false` when unsure. The next car root outcome replaces the hint. The call
does nothing off Android, because CarPlay rebuilds its root live, and nothing
on web, including a browser on an Android phone.

## `CarContentProvider`

The contract the host implements. Every method is async because the car can ask
before any UI is alive, so answers usually come from the host's own storage.

| Method | Returns |
|--------|---------|
| `rootTabs()` | The top-level tabs, for example Continue, Library, Search. Returning no tabs signals an empty library: Android Auto shows its full-screen error (unless a publication is open), CarPlay its status-only root. |
| `children(nodeId)` | The rows nested under a tab or container. |
| `search(query)` | The rows matching a query across the library. |
| `play(nodeId)` | Starts playback; the host decides audiobook versus read-aloud. |
| `nowPlayingChapters()` | The chapters of whatever is playing now. |
| `addBookmark()` | Records a bookmark at the current playback position; the host chooses where. |
| `cycleSpeed()` | Advances playback speed to the host's next preset and persists it. |

On the Now Playing screen the renderers surface these as buttons where the
platform supports them. iOS installs a bookmark button (audiobook items only), a
playback-rate button (`cycleSpeed`), and a chapters button that pushes
`nowPlayingChapters()`. Android Auto adds a bookmark custom command
(`addBookmark`) next to its rewind and forward buttons; it has no playback-rate
button, so `cycleSpeed` is not surfaced there. Whether the active item is an
audiobook is host playback state. The host passes that flag when it installs the
buttons; the plugin never tracks it.

## `CarBrowseNode`

One row on the head unit. It is a plain serializable value with no reader or
host types, so it survives the trip to native code unchanged.

| Field | Meaning |
|-------|---------|
| `id` | Opaque host id, for example `book:42`. Required, non-empty. |
| `title` | Primary text. Required, non-empty. |
| `subtitle` | Secondary text, such as an author or time left. Optional. |
| `artworkPath` | Cover path or url the host resolves. Optional. |
| `kind` | A `CarNodeKind`: `tab`, `container`, `audiobook`, `ttsBook`, `chapter`, or `siri`. |
| `isPlayable` | Whether selecting the row starts playback instead of opening a child list. |
| `progress` | Playback progress from 0 to 1, or null. Values outside that range are rejected. |
| `isNowPlaying` | Whether this row is the current item. |

The `siri` kind marks the Search tab's voice-assistant entry rather than a normal row. Renderers surface it per platform: iOS installs the system Siri assistant cell, while Android Auto drops it, since its voice input is Google Assistant rather than a browse row. See the [iOS](../platform-specific/ios.md) and [Android](../platform-specific/android.md) platform docs.

## `CarTab`

A root tab: an `id`, a `title`, and an optional `iconName` hint that renderers
map to a native system image where one exists. A blank id or title is rejected.

## `CarContentStrings`

The already-localized status text the renderers show as-is: `emptyRootTitle`,
`emptyRootSubtitle`, `voiceUnavailable`, and `offline`. Each field is required
and must be non-empty, so a blank label never reaches the head unit.

On Android, `emptyRootSubtitle` alone is the error message Android Auto shows
full screen when `rootTabs()` returns nothing. Android Auto draws that message in
at most two lines, so a title line would cut the subtitle off; keep the subtitle
short enough for two lines on an 800×480 head unit. The error needs these strings:
while the car engine has not answered yet (a cold start), an empty root lists
nothing instead. It is never shown while a publication is open, so the open book
stays playable from the car, and it clears when a publication opens. Closing that
publication re-notifies the root, so an empty library shows its message again. If
the subtitle sends the driver to the phone, it must say to do so only when it is
safe (Android Auto quality guideline VI-1), for example "When it's safe, add books
in the app on your phone."

Android Auto picks its first screen when it connects, before a host's car engine
can answer. flureadium therefore remembers the last empty root and sets its
message before Android Auto connects. A fresh install has nothing to remember, so
it takes the message from an Android string resource the host names in its
manifest:

```xml
<meta-data
    android:name="dev.mulev.flureadium.CAR_EMPTY_LIBRARY_MESSAGE"
    android:resource="@string/car_empty_library_message" />
```

Give that resource the same text as `emptyRootSubtitle`, translated for every
locale the app supports. Without it, a fresh install's first connection opens on
Android Auto's empty browse list, and the message sits behind the now-playing
button.

## What the host owns

flureadium carries the data across to the car layer. The host decides everything else:
which books appear, how they sort, what counts as playable, whether a title
streams or plays offline, and all of the copy. A book is playable in the car
only if the host marks its node `isPlayable`.
