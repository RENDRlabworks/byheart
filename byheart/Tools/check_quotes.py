#!/usr/bin/env python3
"""Checks the quotes the app offers, word for word, against the books they come from.

    python3 Tools/check_quotes.py [--books FOLDER] [ID ...]

Each quote names a Project Gutenberg book. Books that are not in FOLDER yet are downloaded from
Gutenberg's mirror for scripts, one every two seconds. Name a book ID to check only its quotes.
Capitals, accents and punctuation may differ. "…" stands for words that were left out, and a few
words such as "he said" may be left out without it.
"""
import argparse
import json
import pathlib
import re
import sys
import tempfile
import time
import unicodedata
import urllib.request

FILE = pathlib.Path(__file__).resolve().parent.parent / "ByheartKit/Sources/ByheartKit/Resources/quotes.json"
MIRROR = "https://gutenberg.pglaf.org/cache/epub/{0}/pg{0}.txt"


def words(text):
    text = re.sub("[\u0300-\u036f'\u2018\u2019_=]", "", unicodedata.normalize("NFKD", text)).lower()
    return " " + re.sub("[^a-z0-9]+", " ", text).strip() + " "


def book(number, folder):
    path = folder / f"{number}.txt"
    if not path.exists():
        with urllib.request.urlopen(MIRROR.format(number), timeout=60) as answer:
            path.write_bytes(answer.read())
        time.sleep(2)
    text = path.read_text("utf-8-sig", errors="replace")
    # Footnote numbers would stand between two words.
    return words(re.sub(r"\[\d+\]|\{\d+\}", "", text))


def follows(text, first, second, most):
    """Whether `second` comes after `first` with at most this many words between."""
    at = text.find(first)
    while at >= 0:
        end = at + len(first) - 1
        found = text.find(second, end)
        if found >= 0 and text.count(" ", end, found) <= most:
            return True
        at = text.find(first, at + 1)
    return False


def stands_in(text, quote):
    if "…" in quote:
        first, second = quote.split("…")
        return follows(text, words(first), words(second), 260)
    if words(quote) in text:
        return True
    parts = words(quote).split()
    return any(
        follows(text, f" {' '.join(parts[:cut])} ", f" {' '.join(parts[cut:])} ", 8) for cut in range(1, len(parts))
    )


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--books", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "byheart-books")
    options.add_argument("ids", nargs="*", type=int)
    options = options.parse_args()
    options.books.mkdir(parents=True, exist_ok=True)

    quotes = json.loads(FILE.read_text("utf-8"))["quotes"]
    numbers = [n for n in dict.fromkeys(q["book"] for q in quotes) if not options.ids or n in options.ids]
    wrong = checked = 0
    for number in numbers:
        text = book(number, options.books)
        for quote in (q for q in quotes if q["book"] == number):
            checked += 1
            if not stands_in(text, quote["text"]):
                wrong += 1
                print(f"Not in book {number}, {quote['source']}: {quote['text']}")
    print(f"{checked - wrong} of {checked} quotes stand in their {len(numbers)} books.")
    return 1 if wrong or not checked else 0


if __name__ == "__main__":
    sys.exit(main())
