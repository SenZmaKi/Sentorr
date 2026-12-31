/// Names one file of a torrent the same way wherever it plays from: the
/// swarm, the stream cache, a finished download or a paired device.
String torrentFileKey(String infoHash, int fileIndex) =>
    '${infoHash.toLowerCase()}:$fileIndex';
