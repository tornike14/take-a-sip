-- One row per install per day. No IP addresses, no names, nothing about sips.
CREATE TABLE IF NOT EXISTS pings (
  id      TEXT NOT NULL,   -- random UUID made by the app on first run
  day     TEXT NOT NULL,   -- YYYY-MM-DD, UTC
  version TEXT,            -- app version, e.g. 1.2
  os      TEXT,            -- macOS version, e.g. 15.3.1
  arch    TEXT,            -- arm64 or x86_64
  country TEXT,            -- two-letter country from Cloudflare, e.g. US
  PRIMARY KEY (id, day)
);
CREATE INDEX IF NOT EXISTS pings_day ON pings(day);

-- One row per DMG download from the website. No IP addresses, no cookies.
CREATE TABLE IF NOT EXISTS downloads (
  day     TEXT NOT NULL,   -- YYYY-MM-DD, UTC
  country TEXT             -- two-letter country from Cloudflare, e.g. US
);
CREATE INDEX IF NOT EXISTS downloads_day ON downloads(day);
