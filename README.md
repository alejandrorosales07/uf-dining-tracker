# UF Dining Tracker

Browse published menus for UF campus dining locations and log the amount you ate. Menus and daily totals follow Gainesville time. The tracker stores logs and goals in the browser.

[Open UF Dining Tracker](https://alejandrorosales07.github.io/uf-dining-tracker/)

## Menu updates

The importer reads the public UF location directory, operating hours, and dated meal periods from Dine On Campus. It publishes the restaurant names, dish names, servings, and nutrition values used by the tracker. A failed request keeps the most recent verified data for that date where available.

GitHub Pages serves the app from `main`. The tracker loads refreshed snapshots from the `menu-data` branch. The scheduled publisher updates that branch directly. GitHub-hosted Actions validate the code and fixtures.

## Run locally

From the repository root, use Python 3.11 or newer and a recent browser.

```bash
python3 scripts/sync_menus.py
python3 -m http.server 8000
```

Open [localhost:8000](http://localhost:8000/). The importer supports `--output` to write to a separate data checkout and `--venue` to test one location. On Windows, use `py -3` in place of `python3` and install `tzdata` if Python cannot find the Gainesville time zone.

```bash
python3 -m unittest discover -s tests
```
