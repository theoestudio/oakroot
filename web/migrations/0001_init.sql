-- One row per finished level, sent by the production web build.
-- Unlinkable by design: no player id, no client timestamp, no seed, and a random
-- row id, so two rows can never be tied to the same person. `day` is the UTC date
-- the row ARRIVED. `owner` is 1 when the request came from one of Nate's addresses
-- (web/src/owner.ts); the address itself is never stored.
CREATE TABLE levels (
  id       TEXT    PRIMARY KEY,                  -- random UUID
  day      TEXT    NOT NULL,                     -- YYYY-MM-DD, UTC, server clock
  level    INTEGER NOT NULL,                     -- 1..30 campaign, above that endless
  won      INTEGER NOT NULL,                     -- 1 cleared, 0 out of moves
  moves    INTEGER NOT NULL,                     -- moves the board gave, perks included
  left_m   INTEGER NOT NULL,                     -- moves left at the end
  attempt  INTEGER NOT NULL,                     -- retries of this level before this one
  perks    INTEGER NOT NULL,                     -- 1 when Burrow perks were active
  owner    INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX levels_day ON levels (day);

-- One row per tap on a "More from Twinspear" link: which game, and where it was shown.
CREATE TABLE promo (
  id     TEXT NOT NULL PRIMARY KEY,                 -- random UUID
  day    TEXT NOT NULL,                             -- YYYY-MM-DD, UTC, server clock
  target TEXT NOT NULL,                             -- the tapped game's id
  place  TEXT NOT NULL CHECK (place IN ('menu', 'end')),
  owner  INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX promo_day ON promo (day);

-- The studio funnel (docs/funnel.md in twinspear-internal): page loads that reached the game
-- (arrive), started a level (play), cleared one (goal) and tapped "More from Twinspear" (tap),
-- counted per UTC day and source bucket. Counters only.
CREATE TABLE funnel (
  day   TEXT    NOT NULL,                 -- YYYY-MM-DD, UTC, server clock
  step  TEXT    NOT NULL CHECK (step IN ('arrive', 'play', 'goal', 'tap')),
  src   TEXT    NOT NULL,
  med   TEXT    NOT NULL DEFAULT '',
  cmp   TEXT    NOT NULL DEFAULT '',
  owner INTEGER NOT NULL DEFAULT 0,       -- 1 when the request came from an owner address
  n     INTEGER NOT NULL,
  PRIMARY KEY (day, step, src, med, cmp, owner)
);
