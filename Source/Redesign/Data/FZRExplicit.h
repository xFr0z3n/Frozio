// Which songs are explicit, for spoti.pw's E before the artist (the player, album and playlist rows).
//
// The user's server often doesn't know (Navidrome's explicitStatus comes from the files' advisory tag, which many
// files lack; the user's albums showed no E where Spotify shows one). So: the server's explicitStatus when it has one
// ("explicit" or "clean"), else Apple's public iTunes catalogue (Search API, only the song's title and artist, or the
// album's title and artist, are sent), matched loosely by name. Answers are kept on the phone for good.
#pragma once
#import <Foundation/Foundation.h>

/// The answer already known for a song (YES/NO), nil when it still has to be found.
NSNumber *FZRExplicitKnown(NSString *songID);
/// Finds whether a song is explicit; completion on the main thread (NO when nobody knows).
void FZRExplicitForSong(NSString *songID, NSString *title, NSString *artist, NSString *serverStatus, void (^completion)(BOOL explicit));
/// An album's or playlist's songs (dictionaries with id, title, artist, explicitStatus): calls back with the IDs of the
/// explicit ones once found, asking the catalogue once per album rather than per song.
void FZRExplicitForSongs(NSArray<NSDictionary *> *songs, NSString *albumTitle, NSString *albumArtist, void (^completion)(NSSet<NSString *> *explicitIDs));
