// Calendar system preference ("gregorian" | "jalali") and accurate Iranian Solar Hijri (Jalali / Shamsi)
// conversion using Kazimierz M. Borkowski's astronomical breaks-table algorithm (same exact leap years as
// the official Iranian calendar, e.g. 1399, 1403, 1408 are leap; 1404 is common).

import { getLocale } from "./i18n";

export type CalendarSystem = "gregorian" | "jalali";

export interface JalaliDate {
  jy: number;
  jm: number; // 1..12
  jd: number; // 1..31
}

export interface GregorianDate {
  gy: number;
  gm: number; // 1..12
  gd: number; // 1..31
}

export const JALALI_MONTHS = [
  "فروردین",
  "اردیبهشت",
  "خرداد",
  "تیر",
  "مرداد",
  "شهریور",
  "مهر",
  "آبان",
  "آذر",
  "دی",
  "بهمن",
  "اسفند",
] as const;

/** Short Persian weekday labels starting from Saturday (شنبه) to Friday (جمعه). */
export const JALALI_WEEKDAYS_SHORT = ["ش", "ی", "د", "س", "چ", "پ", "ج"] as const;

// Astronomical leap-year break table (Borkowski / jalaali-js), valid for Jalali years -61..3177.
const BREAKS = [
  -61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, 1635, 2060, 2097, 2192, 2262, 2324, 2394, 2456, 3178,
];

const div = (a: number, b: number) => Math.trunc(a / b);
const mod = (a: number, b: number) => a - div(a, b) * b;

/**
 * Core Jalali calendar calculation for year `jy`:
 * - `leap`: 0 if `jy` is a leap year, otherwise years since last leap year (1..4)
 * - `gy`: Gregorian year of Farvardin 1
 * - `march`: March day on which Farvardin 1 falls
 */
function jalCal(jy: number): { leap: number; gy: number; march: number } {
  const bl = BREAKS.length;
  const gy = jy + 621;
  let leapJ = -14;
  let jp = BREAKS[0];
  let jm = 0;
  let jump = 0;

  if (jy < jp || jy >= BREAKS[bl - 1]) {
    throw new RangeError(`Jalali year out of supported range: ${jy}`);
  }

  for (let i = 1; i < bl; i++) {
    jm = BREAKS[i];
    jump = jm - jp;
    if (jy < jm) break;
    leapJ = leapJ + div(jump, 33) * 8 + div(mod(jump, 33), 4);
    jp = jm;
  }

  let n = jy - jp;
  leapJ = leapJ + div(n, 33) * 8 + div(mod(n, 33) + 3, 4);
  if (mod(jump, 33) === 4 && jump - n === 4) {
    leapJ += 1;
  }

  const leapG = div(gy, 4) - div((div(gy, 100) + 1) * 3, 4) - 150;
  const march = 20 + leapJ - leapG;

  if (jump - n < 6) {
    n = n - jump + div(jump + 4, 33) * 33;
  }
  let leap = mod(mod(n + 1, 33) - 1, 4);
  if (leap === -1) leap = 4;

  return { leap, gy, march };
}

/** True iff Jalali year `jy` is a leap year (Esfand has 30 days). */
export function isJalaliLeapYear(jy: number): boolean {
  return jalCal(jy).leap === 0;
}

/** Number of days in Jalali month `jm` (1..12) of year `jy`. */
export function jalaliMonthLength(jy: number, jm: number): number {
  if (jm <= 6) return 31;
  if (jm <= 11) return 30;
  return isJalaliLeapYear(jy) ? 30 : 29;
}

/** Convert Gregorian (gy, gm 1..12, gd 1..31) to Julian Day Number. */
function g2d(gy: number, gm: number, gd: number): number {
  let d =
    div((gy + div(gm - 8, 6) + 100100) * 1461, 4) +
    div(153 * mod(gm + 9, 12) + 2, 5) +
    gd -
    34840408;
  d = d - div(div(gy + 100100 + div(gm - 8, 6), 100) * 3, 4) + 752;
  return d;
}

/** Convert Julian Day Number to Gregorian (gy, gm 1..12, gd 1..31). */
function d2g(jdn: number): GregorianDate {
  let j = 4 * jdn + 139361631;
  j = j + div(div(4 * jdn + 183187720, 146097) * 3, 4) * 4 - 3908;
  const i = div(mod(j, 1461), 4) * 5 + 308;
  const gd = div(mod(i, 153), 5) + 1;
  const gm = mod(div(i, 153), 12) + 1;
  const gy = div(j, 1461) - 100100 + div(8 - gm, 6);
  return { gy, gm, gd };
}

/** Convert Jalali (jy, jm 1..12, jd 1..31) to Julian Day Number. */
function j2d(jy: number, jm: number, jd: number): number {
  const r = jalCal(jy);
  return g2d(r.gy, 3, r.march) + (jm - 1) * 31 - div(jm, 7) * (jm - 7) + jd - 1;
}

/** Convert Julian Day Number to Jalali (jy, jm 1..12, jd 1..31). */
function d2j(jdn: number): JalaliDate {
  const gy = d2g(jdn).gy;
  let jy = gy - 621;
  const r = jalCal(jy);
  const jdn1f = g2d(gy, 3, r.march);
  let k = jdn - jdn1f;
  if (k >= 0) {
    if (k <= 185) {
      const jm = 1 + div(k, 31);
      const jd = mod(k, 31) + 1;
      return { jy, jm, jd };
    }
    k -= 186;
  } else {
    jy -= 1;
    k += 179;
    if (r.leap === 1) k += 1;
  }
  const jm = 7 + div(k, 30);
  const jd = mod(k, 30) + 1;
  return { jy, jm, jd };
}

/** Convert Gregorian date to Jalali date. */
export function toJalali(gy: number, gm: number, gd: number): JalaliDate {
  return d2j(g2d(gy, gm, gd));
}

/** Convert Jalali date to Gregorian date. */
export function toGregorian(jy: number, jm: number, jd: number): GregorianDate {
  return d2g(j2d(jy, jm, jd));
}

/** Convert JS Date (local time) to Jalali date. */
export function dateToJalali(d: Date): JalaliDate {
  return toJalali(d.getFullYear(), d.getMonth() + 1, d.getDate());
}

/** Convert Jalali date to JS Date at local noon (safe against DST). */
export function jalaliToDate(jy: number, jm: number, jd: number): Date {
  const { gy, gm, gd } = toGregorian(jy, jm, jd);
  return new Date(gy, gm - 1, gd, 12, 0, 0, 0);
}

const pad2 = (n: number) => String(n).padStart(2, "0");

/** Parse ISO `YYYY-MM-DD` to Jalali date, or null if invalid. */
export function isoToJalali(iso: string): JalaliDate | null {
  const m = iso.trim().match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return null;
  const gy = Number(m[1]);
  const gm = Number(m[2]);
  const gd = Number(m[3]);
  if (gm < 1 || gm > 12 || gd < 1 || gd > 31) return null;
  return toJalali(gy, gm, gd);
}

/** Format Jalali date as Gregorian ISO `YYYY-MM-DD`. */
export function jalaliToIso(jy: number, jm: number, jd: number): string {
  const { gy, gm, gd } = toGregorian(jy, jm, jd);
  return `${String(gy).padStart(4, "0")}-${pad2(gm)}-${pad2(gd)}`;
}

/** Day of week for a Jalali date where Saturday = 0, Sunday = 1, ..., Friday = 6. */
export function jalaliWeekday(jy: number, jm: number, jd: number): number {
  const d = jalaliToDate(jy, jm, jd);
  return (d.getDay() + 1) % 7;
}

// ---------------------------------------------------------------------------
// Global active calendar preference (kept in sync with Settings › General)
// ---------------------------------------------------------------------------

let currentCalendar: CalendarSystem = "gregorian";

export function resolveCalendar(setting: string | undefined): CalendarSystem {
  return setting === "jalali" ? "jalali" : "gregorian";
}

export function setCalendar(setting: string | undefined): CalendarSystem {
  currentCalendar = resolveCalendar(setting);
  return currentCalendar;
}

export function getCalendar(): CalendarSystem {
  return currentCalendar;
}

// ---------------------------------------------------------------------------
// Calendar-aware formatting helpers
// ---------------------------------------------------------------------------

/**
 * Format a JS Date according to the active calendar (`gregorian` or `jalali`).
 * - `includeYear`: if undefined, includes the year only when different from `now`'s year.
 * - `longMonth`: uses long month name in Gregorian (Jalali always uses full Persian month name).
 */
export function formatCalendarDate(
  d: Date,
  opts?: { includeYear?: boolean; longMonth?: boolean; now?: Date; calendar?: CalendarSystem },
): string {
  const cal = opts?.calendar ?? currentCalendar;
  const now = opts?.now ?? new Date();
  if (cal === "jalali") {
    const j = dateToJalali(d);
    const jNow = dateToJalali(now);
    const showYear = opts?.includeYear ?? j.jy !== jNow.jy;
    const month = JALALI_MONTHS[j.jm - 1] ?? "";
    return showYear ? `${j.jd} ${month} ${j.jy}` : `${j.jd} ${month}`;
  }
  const showYear = opts?.includeYear ?? d.getFullYear() !== now.getFullYear();
  return d.toLocaleDateString(getLocale(), {
    day: "numeric",
    month: opts?.longMonth ? "long" : "short",
    year: showYear ? "numeric" : undefined,
  });
}

/** Format a Gregorian ISO `YYYY-MM-DD` date string as `YYYY/MM/DD` in Jalali or `YYYY-MM-DD` in Gregorian. */
export function formatIsoDate(iso: string, calendar: CalendarSystem = currentCalendar): string {
  if (calendar !== "jalali") return iso;
  const j = isoToJalali(iso);
  if (!j) return iso;
  return `${j.jy}/${pad2(j.jm)}/${pad2(j.jd)}`;
}

/** Format a core schedule timestamp (`YYYY-MM-DD HH:MM`) in the active calendar. */
export function formatScheduleDateTime(dt: string, calendar: CalendarSystem = currentCalendar): string {
  if (calendar !== "jalali") return dt;
  const m = dt.trim().match(/^(\d{4}-\d{2}-\d{2})\s+(.+)$/);
  if (!m) return dt;
  return `${formatIsoDate(m[1], "jalali")} ${m[2]}`;
}
