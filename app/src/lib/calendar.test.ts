import { describe, expect, it } from "vitest";
import {
  formatCalendarDate,
  formatIsoDate,
  formatScheduleDateTime,
  isJalaliLeapYear,
  isoToJalali,
  jalaliMonthLength,
  jalaliToIso,
  toGregorian,
  toJalali,
} from "./calendar";

describe("Jalali calendar accuracy", () => {
  it("detects Iranian astronomical leap years accurately (including 1403 leap and 1404 common)", () => {
    // Official Iranian calendar leap years around the current century:
    const leaps = [1375, 1379, 1383, 1387, 1391, 1395, 1399, 1403, 1408, 1412, 1416, 1420];
    const commons = [1398, 1400, 1401, 1402, 1404, 1405, 1406, 1407, 1409, 1410, 1411];
    for (const y of leaps) {
      expect(isJalaliLeapYear(y), `${y} must be leap`).toBe(true);
      expect(jalaliMonthLength(y, 12), `${y}/12 must have 30 days`).toBe(30);
    }
    for (const y of commons) {
      expect(isJalaliLeapYear(y), `${y} must be common`).toBe(false);
      expect(jalaliMonthLength(y, 12), `${y}/12 must have 29 days`).toBe(29);
    }
  });

  it("converts known reference dates across leap and non-leap boundaries", () => {
    const cases: [[number, number, number], [number, number, number]][] = [
      [[2021, 3, 20], [1399, 12, 30]], // 1399 leap Esfand 30
      [[2021, 3, 21], [1400, 1, 1]],   // Nowruz 1400
      [[2024, 3, 20], [1403, 1, 1]],   // Nowruz 1403 (2024 is Gregorian leap)
      [[2025, 3, 20], [1403, 12, 30]], // 1403 leap Esfand 30!
      [[2025, 3, 21], [1404, 1, 1]],   // Nowruz 1404
      [[2026, 3, 20], [1404, 12, 29]], // 1404 common Esfand 29
      [[2026, 3, 21], [1405, 1, 1]],   // Nowruz 1405
      [[2026, 12, 6], [1405, 9, 15]],  // 15 Azar 1405
      [[2028, 3, 20], [1407, 1, 1]],   // Nowruz 1407 (2028 is Gregorian leap)
      [[2030, 3, 20], [1408, 12, 30]], // 1408 leap Esfand 30 (5-year gap after 1403)
      [[2030, 3, 21], [1409, 1, 1]],   // Nowruz 1409
    ];
    for (const [[gy, gm, gd], [jy, jm, jd]] of cases) {
      expect(toJalali(gy, gm, gd), `toJalali(${gy}-${gm}-${gd})`).toEqual({ jy, jm, jd });
      expect(toGregorian(jy, jm, jd), `toGregorian(${jy}/${jm}/${jd})`).toEqual({ gy, gm, gd });
    }
  });

  it("round-trips every day across a full 40-year cycle (1380..1420)", () => {
    for (let jy = 1380; jy <= 1420; jy++) {
      for (let jm = 1; jm <= 12; jm++) {
        const len = jalaliMonthLength(jy, jm);
        for (const jd of [1, 15, len]) {
          const g = toGregorian(jy, jm, jd);
          const back = toJalali(g.gy, g.gm, g.gd);
          expect(back).toEqual({ jy, jm, jd });
        }
      }
    }
  });

  it("formats ISO dates and schedule timestamps in Jalali and Gregorian", () => {
    expect(isoToJalali("2025-03-20")).toEqual({ jy: 1403, jm: 12, jd: 30 });
    expect(jalaliToIso(1403, 12, 30)).toBe("2025-03-20");
    expect(formatIsoDate("2026-12-06", "jalali")).toBe("1405/09/15");
    expect(formatIsoDate("2026-12-06", "gregorian")).toBe("2026-12-06");
    expect(formatScheduleDateTime("2026-12-06 01:30", "jalali")).toBe("1405/09/15 01:30");
    expect(formatScheduleDateTime("2026-12-06 01:30", "gregorian")).toBe("2026-12-06 01:30");
    expect(
      formatCalendarDate(new Date(2026, 11, 6, 12, 0, 0), {
        calendar: "jalali",
        includeYear: true,
      }),
    ).toBe("15 آذر 1405");
  });
});
