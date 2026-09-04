import { AddressInfo } from "node:net";
import * as http from "node:http";
import request from "supertest";
import { createApp } from "../src/app";

/**
 * Spin up an in-process HTTP server that impersonates the OHTTP gateway's
 * key-config endpoint.
 */
function startFakeGateway(
  handler: (req: http.IncomingMessage, res: http.ServerResponse) => void,
): Promise<{ url: string; close: () => Promise<void> }> {
  return new Promise((resolve, reject) => {
    const srv = http.createServer(handler);
    srv.listen(0, "127.0.0.1", () => {
      const addr = srv.address() as AddressInfo;
      resolve({
        url: `http://127.0.0.1:${addr.port}/ohttp-configs`,
        close: () =>
          new Promise((closeResolve) => {
            srv.close(() => closeResolve());
          }),
      });
    });
    srv.on("error", reject);
  });
}

// Real X25519 config bytes the gateway serves (keyId 0x81).
const CONFIG_BYTES = Buffer.from(
  "8100209cf2b505fb3b20028d2c2b1177b3c3057165e5fed848822b46ad635234ad7004000400010001",
  "hex",
);

describe("indexer OHTTP config proxy", () => {
  test("GET /ohttp-configs returns 503 when gatewayConfigUrl is unset", async () => {
    const app = createApp({});
    const res = await request(app).get("/ohttp-configs");
    expect(res.status).toBe(503);
  });

  test("streams the gateway key bytes back as octet-stream", async () => {
    const seenPaths: string[] = [];
    const fake = await startFakeGateway((req, res) => {
      seenPaths.push(req.url ?? "");
      res.statusCode = 200;
      res.setHeader("content-type", "application/octet-stream");
      res.end(CONFIG_BYTES);
    });
    try {
      const app = createApp({ gatewayConfigUrl: fake.url });
      const res = await request(app).get("/ohttp-configs");
      expect(res.status).toBe(200);
      expect(res.headers["content-type"]).toMatch(/^application\/octet-stream/);
      expect(Buffer.from(res.body).equals(CONFIG_BYTES)).toBe(true);
      expect(seenPaths).toEqual(["/ohttp-configs"]);
    } finally {
      await fake.close();
    }
  });

  test("upstream non-200 collapses to 502 with no detail echoed", async () => {
    const fake = await startFakeGateway((_req, res) => {
      res.statusCode = 500;
      res.end("internal-detail");
    });
    try {
      const app = createApp({ gatewayConfigUrl: fake.url });
      const res = await request(app).get("/ohttp-configs");
      expect(res.status).toBe(502);
      expect(res.text.includes("internal-detail")).toBe(false);
    } finally {
      await fake.close();
    }
  });

  test("unreachable gateway surfaces 502", async () => {
    const app = createApp({
      gatewayConfigUrl: "http://127.0.0.1:1/ohttp-configs",
    });
    const res = await request(app).get("/ohttp-configs");
    expect(res.status).toBe(502);
  });

  test("malformed gateway URL returns 503", async () => {
    const app = createApp({ gatewayConfigUrl: "not a url" });
    const res = await request(app).get("/ohttp-configs");
    expect(res.status).toBe(503);
  });
});
