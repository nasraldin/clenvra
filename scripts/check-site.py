"""Check the static Pages bundle before publishing."""
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = set()
        self.links = []

    def handle_starttag(self, tag, attrs):
        fields = dict(attrs)
        if "id" in fields:
            self.ids.add(fields["id"])
        for name in ("href", "src", "data-image"):
            if name in fields:
                self.links.append(fields[name])


site = Path(__file__).resolve().parents[1] / "site"
for path in (site / "index.html", site / "ar.html"):
    page = Page()
    page.feed(path.read_text())
    for link in page.links:
        url = urlsplit(link)
        if url.scheme == "https":
            continue
        if url.fragment and url.fragment not in page.ids:
            raise SystemExit(f"Missing section {link}")
        if url.path:
            asset = (site / url.path).resolve()
            if asset == site:
                asset = site / "index.html"
            if not asset.is_relative_to(site) or not asset.is_file():
                raise SystemExit(f"Missing asset {link}")
