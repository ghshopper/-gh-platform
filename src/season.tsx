import AsyncStorage from '@react-native-async-storage/async-storage';
import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import { AppState, Platform } from 'react-native';
import { api } from './api';
import { BRAND } from './category-art';
import type { Season } from './theme';

/**
 * Seasonal look (Ramadan). Between two dates the app switches its colours,
 * home banner, category art and icon by itself, then switches back. No app
 * update is needed for a new year: only the dates.
 *
 * The dates come from the dashboard (واجهة الموقع والتطبيق ← ثيم رمضان),
 * settings group "season", and are cached for offline starts. Until they are
 * saved, the built-in dates below are used: a week before the expected start
 * of Ramadan 1448 until the end of its last day, Muscat time.
 */
interface SeasonDates { enabled: boolean; start: string; end: string }

const DEFAULTS: SeasonDates = { enabled: true, start: '2027-02-01', end: '2027-03-08' };
const CACHE = 'season_v1';
const DAY = 86_400_000;

const muscatDay = (d: string) => Date.parse(`${d}T00:00:00+04:00`);
/** The last day is inclusive: the season ends at the next midnight. */
const range = (s: SeasonDates): [number, number] => [muscatDay(s.start), muscatDay(s.end) + DAY];

function fromSettings(s: Record<string, unknown>): SeasonDates {
  const ok = (d: unknown) => typeof d === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(d);
  return {
    enabled: s.season_ramadan_enabled === undefined ? DEFAULTS.enabled : String(s.season_ramadan_enabled) === '1',
    start: ok(s.season_ramadan_start) ? (s.season_ramadan_start as string) : DEFAULTS.start,
    end: ok(s.season_ramadan_end) ? (s.season_ramadan_end as string) : DEFAULTS.end,
  };
}

function current(s: SeasonDates, now = Date.now()): Season {
  if (!s.enabled) return null;
  const [a, b] = range(s);
  return Number.isFinite(a) && Number.isFinite(b) && now >= a && now < b ? 'ramadan' : null;
}

// Category art keeps its own brand colours; in Ramadan they follow the season.
const BRAND_NORMAL = { ...BRAND };
const BRAND_RAMADAN = { ...BRAND, maroon: '#223468', maroonDeep: '#1A2850', sand: '#EFE4D0', ink: '#C65B3E', gold: '#D8A963' };

/** The home-screen icon follows the season (the Ramadan icon is built into the app). */
async function syncIcon(season: Season) {
  if (Platform.OS === 'web') return;
  try {
    const icons = await import('expo-alternate-app-icons');
    if (!icons.supportsAlternateIcons) return;
    const want = season === 'ramadan' ? 'Ramadan' : null;
    if (icons.getAppIconName() === want) return;
    await icons.setAlternateAppIcon(want as Parameters<typeof icons.setAlternateAppIcon>[0]);
  } catch {
    // Not supported on this device or build: the colours still change.
  }
}

const Ctx = createContext<Season>(null);

export function SeasonProvider({ children }: { children: ReactNode }) {
  const [dates, setDates] = useState<SeasonDates | null>(null);
  const [now, setNow] = useState(Date.now());

  // Cached dates first (so the first frame is already right), then the dashboard's.
  useEffect(() => {
    let alive = true;
    AsyncStorage.getItem(CACHE)
      .then((v) => {
        const d = v ? (JSON.parse(v) as SeasonDates) : DEFAULTS;
        if (alive) setDates((x) => x ?? d);
      })
      .catch(() => alive && setDates((x) => x ?? DEFAULTS));
    const load = () =>
      api.get<{ data?: Record<string, unknown> }>('/app/settings', { group: 'season' })
        .then((r) => {
          const d = fromSettings(r?.data ?? {});
          if (alive) setDates(d);
          AsyncStorage.setItem(CACHE, JSON.stringify(d)).catch(() => undefined);
        })
        .catch(() => undefined);
    load();
    // Coming back to the app: refresh the dates and the clock.
    const sub = AppState.addEventListener('change', (st) => {
      if (st === 'active') { setNow(Date.now()); load(); }
    });
    return () => { alive = false; sub.remove(); };
  }, []);

  // Wake up at the next start or end (or within a day) so an open app flips too.
  useEffect(() => {
    if (!dates) return;
    const next = range(dates).filter((t) => t > now).sort((x, y) => x - y)[0];
    const wait = Math.min(next ? next - now + 1000 : DAY, DAY);
    const t = setTimeout(() => setNow(Date.now()), Math.max(wait, 1000));
    return () => clearTimeout(t);
  }, [dates, now]);

  const season = dates ? current(dates, now) : null;
  Object.assign(BRAND, season === 'ramadan' ? BRAND_RAMADAN : BRAND_NORMAL);

  useEffect(() => {
    if (dates) syncIcon(season);
  }, [dates, season]);

  if (!dates) return null;
  return <Ctx.Provider value={season}>{children}</Ctx.Provider>;
}

export const useSeason = () => useContext(Ctx);
