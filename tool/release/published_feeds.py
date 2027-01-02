"""Carry live update feeds into the next Pages deployment, which replaces all."""
import time
from urllib.error import HTTPError, URLError
from urllib.request import urlopen

PAGES = 'https://senzmaki.github.io/Sentorr/'


def fetch(name, attempts=4):
    """The live feed, or None when it was never published."""
    for attempt in range(1, attempts + 1):
        try:
            # The query skips the CDN's copy, which can predate a deployment
            # made minutes ago and would put the old feed back.
            with urlopen(f'{PAGES}{name}?at={time.time_ns()}', timeout=30) as response:
                return response.read()
        except HTTPError as error:
            if error.code == 404:
                return None
            if error.code < 500 or attempt == attempts:
                raise
        except (URLError, TimeoutError):
            if attempt == attempts:
                raise
        time.sleep(2 ** attempt)


def preserve(site, names):
    for name in names:
        feed = fetch(name)
        if feed is not None:
            (site / name).write_bytes(feed)
