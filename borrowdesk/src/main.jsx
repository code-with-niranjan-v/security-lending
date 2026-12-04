import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { loadWorkspaceSession, lendoraUrl } from "./api/sessionApi";
import { configureOrganization } from "./api/apiClient";
import { BrowserRouter } from "react-router-dom";
import "./styles/global.css";
import "./styles/purpleTheme.css";

// Use the same loopback host as the gateway and the shared session cookie.
const pageUrl = new URL(window.location.href);
const accountUrl = new URL(
  import.meta.env.VITE_LENDORA_API_URL || "http://localhost:8090",
  pageUrl,
);
if (pageUrl.hostname === "127.0.0.1" && accountUrl.hostname === "localhost") {
  pageUrl.hostname = "localhost";
  window.location.replace(pageUrl.href);
} else {
  const root = createRoot(document.getElementById("root"));
  root.render(
    <p style={{ padding: 32, fontFamily: "sans-serif" }} role="status">
      Opening your workspace…
    </p>,
  );
  loadWorkspaceSession()
    .then(async (identity) => {
      if (identity === undefined) return;
      if (identity)
        configureOrganization(identity.organization.platformOrganizationId);

      const App = (await import("./App.jsx")).default;
      root.render(
        <StrictMode>
          <BrowserRouter>
            <App identity={identity} />
          </BrowserRouter>
        </StrictMode>,
      );
    })
    .catch((error) =>
      root.render(
        <main style={{ padding: 32, fontFamily: "sans-serif" }}>
          <h1>Workspace unavailable</h1>
          <p role="alert">{error.message}</p>
          <button onClick={() => window.location.reload()}>Try again</button>{" "}
          <a href={lendoraUrl + "/login"}>Back to log in</a>
        </main>,
      ),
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
