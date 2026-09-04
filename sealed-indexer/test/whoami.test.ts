import request from "supertest";
import { createApp } from "../src/app";

describe("GET /whoami", () => {
  test("returns only an ip field, no other PII", async () => {
    const app = createApp({});
    const res = await request(app).get("/whoami");
    expect(res.status).toBe(200);
    expect(res.headers["cache-control"]).toBe("no-store");
    expect(typeof res.body.ip).toBe("string");
    // No leakage of headers/user-agent/etc — exactly one key.
    expect(Object.keys(res.body)).toEqual(["ip"]);
  });
});
