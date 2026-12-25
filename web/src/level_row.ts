/**
 * Validation for a finished level's row. Pure, so it is tested under Node.
 * Exactly these keys and nothing that could tell two players apart.
 */

export interface LevelRow {
  /** The level number: 1..30 are the authored campaign, past that the endless boards. */
  level: number;
  won: boolean;
  /** Moves the board gave, perks included. */
  moves: number;
  /** Moves left when it ended (0 on a loss). */
  left: number;
  /** Retries of this level before this attempt, in this page load's save. */
  attempt: number;
  /** Whether the attempt started with Burrow perks (extra moves or start boosters). */
  perks: boolean;
}

/** Must match Telemetry.level_row() in the game. */
export const LEVEL_KEYS = ['level', 'won', 'moves', 'left', 'attempt', 'perks'] as const;

const int = (v: unknown, min: number, max: number): v is number =>
  typeof v === 'number' && Number.isInteger(v) && v >= min && v <= max;

export function parseLevelRow(body: unknown): LevelRow | null {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) return null;
  const o = body as Record<string, unknown>;
  if (Object.keys(o).length !== LEVEL_KEYS.length || !LEVEL_KEYS.every((k) => k in o)) return null;
  if (typeof o.won !== 'boolean' || typeof o.perks !== 'boolean') return null;
  if (!int(o.level, 1, 9999) || !int(o.moves, 1, 99) || !int(o.left, 0, 99) || !int(o.attempt, 0, 999)) return null;
  if (o.left > o.moves) return null;
  return { level: o.level, won: o.won, moves: o.moves, left: o.left, attempt: o.attempt, perks: o.perks };
}
