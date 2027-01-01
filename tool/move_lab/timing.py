"""Times moves from when each process's picture moved on."""

# A step in position shorter than this is playback; a longer one is a seek.
STEP = 200_000


def advances(frames):
    """The frames that follow the one before as playback does."""
    return [(t, p) for (_, before), (t, p) in zip(frames, frames[1:]) if 0 < p - before < STEP]


def measure(results):
    """In milliseconds: from the tap to the first new frame where playback
    went, and from the last one where it was."""
    playing = {role: advances(results[role]['frames']) for role in results}
    taps = results['Phone']['taps']
    moves = []
    for i, tap in enumerate(taps):
        until = taps[i + 1]['at'] if i + 1 < len(taps) else float('inf')
        to = tap['to']
        source = 'Phone' if to == 'TV' else 'TV'
        first = next(f for f in playing[to] if f[0] > tap['at'])
        last = [f for f in playing[source] if f[0] < until][-1]
        moves.append({'to': to, 'tap': (first[0] - tap['at']) / 1000,
                      'gap': (first[0] - last[0]) / 1000, 'jump': (first[1] - last[1]) / 1000})
    return moves
