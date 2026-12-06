import { useEffect, useRef, useState } from "react";
import { Icon } from "../design/icons";
import {
  dateToJalali,
  formatIsoDate,
  isoToJalali,
  JALALI_MONTHS,
  JALALI_WEEKDAYS_SHORT,
  jalaliMonthLength,
  jalaliToIso,
  jalaliWeekday,
} from "../lib/calendar";
import { t } from "../lib/i18n";
import { useApp } from "../lib/store";

export interface DatePickerProps {
  /** Gregorian ISO date (`YYYY-MM-DD`), or empty/null. */
  value: string | null | undefined;
  /** Called with Gregorian ISO date (`YYYY-MM-DD`) or `null`. */
  onChange: (iso: string | null) => void;
  label?: string;
  className?: string;
}

/**
 * Calendar-aware date picker:
 * - Gregorian mode: native `<input type="date">`.
 * - Jalali (Shamsi) mode: accurate Iranian Solar Hijri date picker popover (including exact leap years),
 *   emitting standard Gregorian `YYYY-MM-DD` values for the core scheduler.
 */
export function DatePicker({ value, onChange, label, className = "date" }: DatePickerProps) {
  const calendar = useApp((s) => s.settings?.general.calendar);
  const ariaLabel = label ?? t("Date");

  if (calendar !== "jalali") {
    return (
      <label className={`input ${className}`}>
        <Icon name="calendar" size={15} />
        <input
          type="date"
          aria-label={ariaLabel}
          value={value ?? ""}
          onChange={(e) => onChange(e.target.value || null)}
        />
      </label>
    );
  }

  return <JalaliDatePicker value={value ?? ""} onChange={onChange} ariaLabel={ariaLabel} className={className} />;
}

function JalaliDatePicker({
  value,
  onChange,
  ariaLabel,
  className,
}: {
  value: string;
  onChange: (iso: string | null) => void;
  ariaLabel: string;
  className: string;
}) {
  const [open, setOpen] = useState(false);
  const wrapRef = useRef<HTMLDivElement>(null);

  const today = dateToJalali(new Date());
  const selected = value ? isoToJalali(value) : null;
  const initial = selected ?? today;

  const [viewYear, setViewYear] = useState(initial.jy);
  const [viewMonth, setViewMonth] = useState(initial.jm);

  useEffect(() => {
    if (!open) return;
    const base = (value ? isoToJalali(value) : null) ?? dateToJalali(new Date());
    setViewYear(base.jy);
    setViewMonth(base.jm);
  }, [open, value]);

  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => {
      if (wrapRef.current && !wrapRef.current.contains(e.target as Node)) setOpen(false);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setOpen(false);
    };
    document.addEventListener("mousedown", onDown);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onDown);
      document.removeEventListener("keydown", onKey);
    };
  }, [open]);

  const shiftMonth = (delta: number) => {
    let m = viewMonth + delta;
    let y = viewYear;
    while (m < 1) {
      m += 12;
      y -= 1;
    }
    while (m > 12) {
      m -= 12;
      y += 1;
    }
    setViewYear(y);
    setViewMonth(m);
  };

  const daysInMonth = jalaliMonthLength(viewYear, viewMonth);
  const firstDow = jalaliWeekday(viewYear, viewMonth, 1); // 0 = Saturday .. 6 = Friday
  const cells: (number | null)[] = [
    ...Array.from({ length: firstDow }, () => null),
    ...Array.from({ length: daysInMonth }, (_, i) => i + 1),
  ];

  const pick = (jy: number, jm: number, jd: number) => {
    onChange(jalaliToIso(jy, jm, jd));
    setOpen(false);
  };

  return (
    <div ref={wrapRef} className="jcal-wrap">
      <button
        type="button"
        className={`input ${className} jcal-trigger`}
        aria-label={ariaLabel}
        aria-expanded={open}
        onClick={() => setOpen((o) => !o)}
      >
        <Icon name="calendar" size={15} />
        <span className="tnum">{value ? formatIsoDate(value, "jalali") : "—"}</span>
      </button>
      {open && (
        <div className="jcal" dir="rtl" role="dialog" aria-label={ariaLabel}>
          <div className="jcal__head">
            <div className="jcal__nav">
              <button type="button" className="jcal__btn" onClick={() => setViewYear((y) => y - 1)} aria-label="-1 year">
                «
              </button>
              <button type="button" className="jcal__btn" onClick={() => shiftMonth(-1)} aria-label="-1 month">
                ‹
              </button>
            </div>
            <span className="jcal__title tnum">
              {JALALI_MONTHS[viewMonth - 1]} {viewYear}
            </span>
            <div className="jcal__nav">
              <button type="button" className="jcal__btn" onClick={() => shiftMonth(1)} aria-label="+1 month">
                ›
              </button>
              <button type="button" className="jcal__btn" onClick={() => setViewYear((y) => y + 1)} aria-label="+1 year">
                »
              </button>
            </div>
          </div>
          <div className="jcal__wds">
            {JALALI_WEEKDAYS_SHORT.map((w) => (
              <span key={w}>{w}</span>
            ))}
          </div>
          <div className="jcal__grid">
            {cells.map((day, idx) => {
              if (day == null) return <span key={`e-${idx}`} />;
              const isToday = viewYear === today.jy && viewMonth === today.jm && day === today.jd;
              const isSel = !!selected && viewYear === selected.jy && viewMonth === selected.jm && day === selected.jd;
              return (
                <button
                  key={day}
                  type="button"
                  className={`jcal__day tnum${isToday ? " is-today" : ""}${isSel ? " is-sel" : ""}`}
                  onClick={() => pick(viewYear, viewMonth, day)}
                >
                  {day}
                </button>
              );
            })}
          </div>
          <div className="jcal__foot">
            <button type="button" className="jcal__today" onClick={() => pick(today.jy, today.jm, today.jd)}>
              {t("Today")}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
