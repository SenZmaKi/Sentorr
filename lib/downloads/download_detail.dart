/// Why a queued download waits, or what an active one is doing besides
/// fetching. Worked out by the queue as it runs, never saved.
enum DownloadDetail {
  /// The player is open, or a stream needs the bandwidth.
  waitsForPlayback,

  /// A background download, behind the viewer's own.
  waitsForDownloads,

  /// Every slot is taken.
  waitsForSlot,
  waitsForInternet,

  /// On mobile data, which automatic downloads stay off.
  waitsForWifi,

  /// Everything arrived; the file is being hashed on disk.
  verifying,

  /// Nothing has arrived for a while. It keeps trying, without holding up
  /// the downloads behind it.
  stalled,
}
