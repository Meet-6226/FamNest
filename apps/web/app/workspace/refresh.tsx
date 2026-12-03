"use client";

import { useRouter } from "next/navigation";
import { useEffect } from "react";

export function RefreshWorkspace({ family }: { family: string }) {
  const router = useRouter();
  useEffect(() => {
    const refresh = () => {
      if (document.visibilityState === "visible") router.refresh();
    };
    const stream = new EventSource("/workspace/updates?family=" + encodeURIComponent(family));
    stream.addEventListener("workspace", refresh);
    const timer = window.setInterval(refresh, 20_000);
    window.addEventListener("focus", refresh);
    return () => {
      stream.close();
      window.clearInterval(timer);
      window.removeEventListener("focus", refresh);
    };
  }, [family, router]);
  return null;
}
