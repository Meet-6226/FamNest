"use client";

import { useRef } from "react";
import { changeFamily } from "./actions";

export function RedeemForm() {
  const input = useRef<HTMLInputElement | null>(null);
  return <form action={changeFamily}>
    <label>Invitation code<input name="value" required minLength={64} maxLength={64} ref={element => {
      if (element && element !== input.current) {
        input.current = element;
        const token = new URLSearchParams(window.location.hash.slice(1)).get("invite");
        if (token && /^[a-f0-9]{64}$/.test(token)) {
          element.value = token;
          window.history.replaceState(null, "", window.location.pathname + window.location.search);
        }
      }
    }} /></label>
    <div className="flex flex-wrap gap-2">
      <button name="operation" value="accept">Accept invitation</button>
      <button name="operation" value="reject">Decline invitation</button>
    </div>
  </form>;
}
