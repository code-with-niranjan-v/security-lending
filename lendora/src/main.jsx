import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import App from "./App";
import "./styles/global.css";

// Use the same loopback host as the gateway and the shared session cookie.
const pageUrl = new URL(window.location.href);
const accountUrl = new URL(
  import.meta.env.VITE_AUTH_API_URL || "http://localhost:8090",
  pageUrl,
);
if (pageUrl.hostname === "127.0.0.1" && accountUrl.hostname === "localhost") {
  pageUrl.hostname = "localhost";
  window.location.replace(pageUrl.href);
} else {
  createRoot(document.getElementById("root")).render(
    <StrictMode>
      <App />
    </StrictMode>,
  );
}

if (globalThis.crypto === undefined) {
  Object.defineProperty(globalThis, "crypto", { configurable: true, value: {} });
}
if (globalThis.crypto.randomUUID === undefined) {
  Object.defineProperty(globalThis.crypto, "randomUUID", {
    configurable: true,
    value: function randomUUIDFallback() {
      const timestamp = Date.now().toString(16).padStart(12, "0");
      const counter = (Date.now() % 65536).toString(16).padStart(4, "0");
      return `${timestamp.slice(0, 8)}-${timestamp.slice(8)}-4000-8000-${counter.padStart(12, "0")}`;
    },
  });
}
