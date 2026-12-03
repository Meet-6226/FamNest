"use client";

import { Moon, Sun } from "lucide-react";
import { useEffect } from "react";

export function ThemeControl() {
  useEffect(() => {
    try {
      const stored = localStorage.getItem("famnest-theme");
      if (stored === "dark") document.documentElement.dataset.theme = "dark";
    } catch {
      // The current page can still change theme if storage is unavailable.
    }
  }, []);

  function toggle() {
    const root = document.documentElement;
    const next = root.dataset.theme === "dark" ? "light" : "dark";
    root.dataset.theme = next;
    try {
      localStorage.setItem("famnest-theme", next);
    } catch {
      // Keep the current page preference.
    }
  }

  return <button type="button" className="secondary theme-toggle" onClick={toggle} aria-label="Toggle color theme" title="Toggle color theme">
    <Moon size={16} className="theme-moon" aria-hidden /><Sun size={16} className="theme-sun" aria-hidden />
  </button>;
}
