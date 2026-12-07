"""Fetch recent headlines for each theme mode and write news.json.

Runs daily in GitHub Actions. Uses Google News RSS search (no API key).
Only headline, source, link and date are stored; the page links out to read more.
"""
import json, re, sys, urllib.parse, urllib.request
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import xml.etree.ElementTree as ET

QUERIES = {
    "yc":  '"Y Combinator" OR "YC startup" OR "Forbes 30 Under 30" founder',
    "fem": '"women founders" OR "women entrepreneurs" OR "women in tech" OR "women leaders"',
    "doc": 'doctors OR "medical breakthrough" OR surgeon OR "new treatment"',
    "eng": 'engineers OR "engineering breakthrough" OR "AI engineers" OR "open source"',
    "goo": 'Google OR DeepMind OR "Sundar Pichai" OR "Demis Hassabis"',
}
PER_MODE = 8
# keep the banner uplifting: skip very short and grim headlines
GRIM = re.compile(r"\b(die[sd]?|death|dead|deaths|kill(ed|s|ing)?|murder|suicide|sacked|fired|arrest(ed)?|"
                  r"jail(ed)?|lawsuit|sued|scandal|fraud|scam|crash(es|ed)?|rape|assault|abuse|layoffs?|"
                  r"probe|accused|charged|banned)\b", re.I)

def fetch(query):
    url = "https://news.google.com/rss/search?" + urllib.parse.urlencode(
        {"q": query + " when:7d", "hl": "en-IN", "gl": "IN", "ceid": "IN:en"})
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (daily-log news bot)"})
    with urllib.request.urlopen(req, timeout=30) as r:
        root = ET.fromstring(r.read())
    out, seen = [], set()
    for it in root.iter("item"):
        title = (it.findtext("title") or "").strip()
        link = (it.findtext("link") or "").strip()
        src = (it.findtext("source") or "").strip()
        if src and title.endswith(" - " + src):
            title = title[: -len(" - " + src)]
        key = re.sub(r"\W+", "", title.lower())[:60]
        if not title or len(title) < 25 or GRIM.search(title) or not link.startswith("https://") or key in seen:
            continue
        seen.add(key)
        try:
            date = parsedate_to_datetime(it.findtext("pubDate")).astimezone(timezone.utc).strftime("%Y-%m-%d")
        except Exception:
            date = ""
        out.append({"t": title[:160], "src": src[:60], "url": link, "date": date})
        if len(out) >= PER_MODE:
            break
    return out

def main():
    data = {"updated": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%MZ"), "modes": {}}
    for mode, q in QUERIES.items():
        try:
            data["modes"][mode] = fetch(q)
        except Exception as e:  # keep going if one feed fails
            print(f"{mode}: {e}", file=sys.stderr)
            data["modes"][mode] = []
    if not any(data["modes"].values()):
        sys.exit("no headlines fetched; keeping the previous news.json")
    with open("news.json", "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
    print({m: len(v) for m, v in data["modes"].items()})

if __name__ == "__main__":
    main()
