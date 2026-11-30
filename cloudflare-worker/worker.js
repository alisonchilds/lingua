/**
 * Babelfish (Grok Translate) – Cloudflare Worker WebSocket & REST Proxy
 * =====================================================================
 *
 * PURPOSE
 * -------
 * This worker is the SOLE holder of the XAI_API_KEY secret.
 * No API key is ever stored on user devices — all platforms (web, iOS,
 * Android) connect to this proxy, which injects the Authorization header
 * before forwarding requests to the Grok API.
 *
 * DEPLOY INSTRUCTIONS
 * -------------------
 *   cd cloudflare-worker
 *   npx wrangler secret put XAI_API_KEY
 *   npx wrangler deploy
 *
 * ORIGIN POLICY & RATE LIMITING
 * -----------------------------
 * Web browsers send an Origin header — restricted to ALLOWED_WEB_ORIGINS,
 * preview deployments of grok-translate.pages.dev, and localhost.
 * Native mobile apps (iOS/Android) do not send an Origin header.
 * Per-IP sliding-window rate limiting guards against abuse per isolate.
 */

// ─── Configuration ────────────────────────────────────────────────────────────

// Grok Realtime API endpoint (Translator & Subtitles modes).
const GROK_API_URL = "https://api.x.ai/v1/realtime?model=grok-voice-think-fast-1.0";

/**
 * Origins explicitly allowed for browser (web) clients.
 * Add any custom production domain(s) here.
 */
const ALLOWED_WEB_ORIGINS = new Set([
  "https://grok-translate.pages.dev",
]);

/**
 * Pages project slug whose preview subdomains (*.slug.pages.dev) are allowed.
 */
const ALLOWED_PAGES_SUBDOMAIN_SUFFIX = ".grok-translate.pages.dev";

// Per-IP sliding-window rate limit (per Worker isolate).
const RATE_LIMIT_WINDOW_MS = 60_000;
const RATE_LIMIT_MAX_REQUESTS = 60;
const ipRequests = new Map();

// ─── Main Handler ─────────────────────────────────────────────────────────────

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const origin = request.headers.get("Origin") ?? "";

    // ── 1. CORS preflight ──────────────────────────────────────────────────
    if (request.method === "OPTIONS") {
      return corsPreflightResponse(origin);
    }

    // ── 2. Health-check endpoint ───────────────────────────────────────────
    if (url.pathname === "/health") {
      return jsonResponse({ status: "ok", service: "babelfish-proxy" });
    }

    // ── 3. Per-IP rate limiting ────────────────────────────────────────────
    const clientIp =
      request.headers.get("CF-Connecting-IP") ??
      request.headers.get("X-Forwarded-For")?.split(",")[0]?.trim() ??
      "unknown";
    const rate = checkRateLimit(clientIp);
    if (!rate.allowed) {
      return jsonResponse(
        { error: "Rate limit exceeded. Please try again shortly." },
        429,
        {
          ...securityHeaders(origin),
          "Retry-After": String(rate.retryAfterSec),
        }
      );
    }

    // ── 4. Custom voices list (GET /custom-voices) ────────────────────────
    // GET /custom-voices  →  GET https://api.x.ai/v1/custom-voices
    if (url.pathname === "/custom-voices" && request.method === "GET") {
      if (!isAllowedOrigin(origin)) {
        return new Response("Forbidden: origin not allowed", { status: 403 });
      }
      if (!env.XAI_API_KEY) {
        return new Response("Internal Server Error: proxy not configured", { status: 500 });
      }
      const xaiUrl = `https://api.x.ai/v1/custom-voices${url.search}`;
      try {
        const upstream = await fetch(xaiUrl, {
          headers: { "Authorization": `Bearer ${env.XAI_API_KEY}` },
        });
        const body = await upstream.text();
        return new Response(body, {
          status: upstream.status,
          headers: {
            "Content-Type": "application/json",
            ...securityHeaders(origin),
          },
        });
      } catch (err) {
        console.error("[proxy] Upstream /custom-voices error:", err);
        return jsonResponse(
          { error: "Upstream voice service unavailable" },
          502,
          securityHeaders(origin)
        );
      }
    }

    // ── 5. Only accept WebSocket upgrades beyond this point ───────────────
    const upgradeHeader = request.headers.get("Upgrade");
    const wsKey = request.headers.get("Sec-WebSocket-Key");
    const isWebSocket =
      (upgradeHeader && upgradeHeader.toLowerCase() === "websocket") || !!wsKey;
    if (!isWebSocket) {
      return jsonResponse(
        { error: "This endpoint only accepts WebSocket connections." },
        426,
        { "Upgrade": "websocket" }
      );
    }

    // ── 6. Origin validation (web browsers only) ──────────────────────────
    if (origin && !isAllowedOrigin(origin)) {
      console.warn(`[proxy] Rejected browser origin: ${origin}`);
      return new Response("Forbidden: origin not allowed", { status: 403 });
    }

    // ── 7. API key check ──────────────────────────────────────────────────
    if (!env.XAI_API_KEY) {
      console.error("[proxy] XAI_API_KEY secret is not set.");
      return new Response("Internal Server Error: proxy not configured", {
        status: 500,
      });
    }

    // ── 8. Upgrade the client connection ──────────────────────────────────
    const { 0: clientSocket, 1: serverSide } = new WebSocketPair();
    serverSide.accept();

    // ── 9. Upgrade the upstream Grok connection (with the secret header) ──
    let grokSocket;
    try {
      const grokResp = await fetch(GROK_API_URL, {
        headers: {
          "Upgrade": "websocket",
          "Connection": "Upgrade",
          "Authorization": `Bearer ${env.XAI_API_KEY}`,
          "Sec-WebSocket-Version": "13",
          ...(request.headers.get("Sec-WebSocket-Protocol")
            ? { "Sec-WebSocket-Protocol": request.headers.get("Sec-WebSocket-Protocol") }
            : {}),
        },
      });

      if (grokResp.status !== 101) {
        const body = await grokResp.text();
        const msg = `Grok refused: ${grokResp.status} – ${body}`;
        console.error(`[proxy] ${msg}`);
        serverSide.close(1011, "Upstream connection failed");
        return new Response(msg, { status: 502 });
      }

      grokSocket = grokResp.webSocket;
      grokSocket.accept();
    } catch (err) {
      console.error("[proxy] Failed to connect to Grok API:", err);
      serverSide.close(1011, "Upstream unreachable");
      return new Response("Bad Gateway", { status: 502 });
    }

    // ── 10. Bidirectional pipe ─────────────────────────────────────────────

    serverSide.addEventListener("message", (evt) => {
      try {
        grokSocket.send(evt.data);
      } catch (err) {
        console.warn("[proxy] Failed to forward client→grok:", err);
      }
    });

    grokSocket.addEventListener("message", (evt) => {
      try {
        serverSide.send(evt.data);
      } catch (err) {
        console.warn("[proxy] Failed to forward grok→client:", err);
      }
    });

    serverSide.addEventListener("close", (evt) => {
      console.log(`[proxy] Client closed (${evt.code}). Closing upstream.`);
      try { grokSocket.close(evt.code, evt.reason); } catch (_) {}
    });

    grokSocket.addEventListener("close", (evt) => {
      console.log(`[proxy] Upstream closed (${evt.code}). Closing client.`);
      try { serverSide.close(evt.code, evt.reason); } catch (_) {}
    });

    serverSide.addEventListener("error", (err) => {
      console.error("[proxy] Client socket error:", err);
    });
    grokSocket.addEventListener("error", (err) => {
      console.error("[proxy] Grok socket error:", err);
    });

    // ── 11. Return the 101 Switching Protocols response to the client ──────
    return new Response(null, {
      status: 101,
      webSocket: clientSocket,
      headers: securityHeaders(origin),
    });
  },
};

// ─── Helpers ──────────────────────────────────────────────────────────────────

function checkRateLimit(ip) {
  const now = Date.now();
  const windowStart = now - RATE_LIMIT_WINDOW_MS;
  const timestamps = (ipRequests.get(ip) ?? []).filter((t) => t > windowStart);

  if (timestamps.length >= RATE_LIMIT_MAX_REQUESTS) {
    const oldest = timestamps[0];
    const retryAfterSec = Math.max(1, Math.ceil((oldest + RATE_LIMIT_WINDOW_MS - now) / 1000));
    ipRequests.set(ip, timestamps);
    return { allowed: false, retryAfterSec };
  }

  timestamps.push(now);
  ipRequests.set(ip, timestamps);

  // Prevent unbounded Map growth in long-lived isolates
  if (ipRequests.size > 1000) {
    for (const [key, list] of ipRequests.entries()) {
      if (list.length === 0 || list[list.length - 1] <= windowStart) {
        ipRequests.delete(key);
      }
    }
  }

  return { allowed: true, retryAfterSec: 0 };
}

/**
 * Returns true for:
 *   - Empty/null origin (native mobile apps — no Origin header sent)
 *   - Explicitly listed origins in ALLOWED_WEB_ORIGINS
 *   - Preview deployments of this Cloudflare Pages project (*.grok-translate.pages.dev)
 *   - Any localhost / 127.0.0.1 port (local Flutter web dev)
 */
function isAllowedOrigin(origin) {
  if (!origin) return true;
  if (ALLOWED_WEB_ORIGINS.has(origin)) return true;
  try {
    const u = new URL(origin);
    if (u.hostname === "localhost" || u.hostname === "127.0.0.1") return true;
    if (u.protocol === "https:" && u.hostname.endsWith(ALLOWED_PAGES_SUBDOMAIN_SUFFIX)) {
      return true;
    }
  } catch (_) {}
  return false;
}

function corsPreflightResponse(origin) {
  return new Response(null, {
    status: 204,
    headers: {
      ...securityHeaders(origin),
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type, Upgrade, Connection, Sec-WebSocket-Protocol, Sec-WebSocket-Key, Sec-WebSocket-Version",
      "Access-Control-Max-Age": "86400",
    },
  });
}

function securityHeaders(origin) {
  const allowed = isAllowedOrigin(origin);
  return {
    "Access-Control-Allow-Origin": allowed ? (origin || "*") : "null",
    ...(allowed && origin ? { "Access-Control-Allow-Credentials": "true" } : {}),
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "strict-origin-when-cross-origin",
  };
}

function jsonResponse(body, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      ...extraHeaders,
    },
  });
}
