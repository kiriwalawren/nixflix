# 0006: What happens to items that are not declared

## Status

Accepted, 2026-12-17.

## Context

Nixflix configures apps that also have their own UI. Users can add libraries, indexers, download
clients and more in both places, so an app can contain items that are not in the configuration.

The README says that the configuration is the source of truth, but the modules did not agree on what
that means:

- Most deleted every item that was not declared.
- Jellyfin and Navidrome libraries and Jellyfin's Live TV only deleted what Nixflix had created.
  Each kept a file with the names of those items.
- Some did nothing when no item was declared, so the last item removed from the configuration stayed
  in the app.

A contributor could not tell which one to follow, and the wrong choice can delete something a user
wanted to keep.

## Decision

We will delete every item that is not declared, except for users and plugins.

| Items           | When not declared                      |
| --------------- | -------------------------------------- |
| Users           | Never deleted                          |
| Plugins         | Deleted only if Nixflix installed them |
| Everything else | Deleted                                |

### Everything else

An empty list means that the user wants no items, so it deletes all of them. The service that
configures the list always runs when its app is enabled, also when the list is empty.

Items are compared by their whole name, or by the path or URL that identifies them.

These items are kept:

- Items the app creates itself, such as Jellyfin's box set library, the first library of Navidrome,
  the default delay profile of the Starr apps, the presets of Maintainerr and the `*` category of
  SABnzbd. The user did not add them, and the app would often create them again.
- Items that Nixflix has no option for, such as hardware tuners in Jellyfin. The user has no way to
  declare them.

When a feature is turned off, Nixflix does not touch its items. `nixflix.downloadarr.enable = false`
leaves download clients alone, and `nixflix.notif.enable = false` leaves notifications alone.

Recyclarr is an exception. Quality profiles that it does not manage are kept unless
`nixflix.recyclarr.cleanupUnmanagedProfiles.enable` is set, because profiles come from Recyclarr's
own configuration and not from a list in Nixflix.

### Users

An account holds personal data, such as watch history and playlists, and people add family and
friends in the app. Nixflix therefore never deletes one, also not when it is removed from the
configuration.

Every declared user has a `mutable` option. When it is `true`, which is the default, the
configuration is only used to create the user and later changes in the app are kept. When it is
`false`, the configuration is applied every time.

### Plugins

Users often want to try a plugin before they add it to their configuration. Nixflix records the
plugins it installed in a file, and only deletes those when they are no longer declared. No other
service keeps such a file.

### Documentation

The description of every list says that items which are not declared are deleted, and whether that
is also true when the list is empty.

## Considered Options

- Only delete what Nixflix created, for everything. Items added in the app would stay without anyone
  noticing, and the configuration would no longer describe the app. Every service would also need a
  file that can be lost or become outdated.
- Leave the app alone when a list is empty. This is safer for people who start using Nixflix with an
  existing app, but removing the last item would then have no effect.
- Delete users that are not declared. This would delete personal data that cannot be restored from
  the configuration.
- Let the user choose for each list, as [#421](https://github.com/kiriwalawren/nixflix/pull/421)
  proposed. It adds an option and three behaviors to test for every list.

## Consequences

Better:

- The configuration describes everything in the app, except for users, plugins and the items above.
- Removing an item from the configuration always removes it from the app.
- New services do not need to record what they created.

Worse:

- Items added in an app are deleted the next time its service runs. Someone who starts using Nixflix
  with an existing app has to declare its items first.
- A mistake in the configuration, such as an empty list, deletes items. Media files are not
  affected, but settings made in the app are lost.
- For most lists, there is no way to keep items that were added in the app.
