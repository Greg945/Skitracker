import { env, exports } from "cloudflare:workers";
import { evictDurableObject, runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { describe, expect, it } from "vitest";
import { CLIP_TTL, INVITE_TTL, MAX_CREW_PARTS, MAX_MEMBERS, MAX_PART, MAX_PARTS, POSITION_TTL } from "../src/crew";

const random = (bytes: number) => crypto.getRandomValues(new Uint8Array(bytes)).toBase64({ alphabet: "base64url", omitPadding: true });
const blob = (text: string) => new TextEncoder().encode(text.padEnd(40, "_")).toBase64({ alphabet: "base64url", omitPadding: true });

class Phone {
  id = random(16);
  secret = random(32);
  ip = `10.0.${Math.floor(Math.random() * 256)}.${Math.floor(Math.random() * 256)}`;
  constructor(public crew: string, public name: string) {}

  async call(method: string, path: string, body?: unknown) {
    const response = await exports.default.fetch(`https://crew.test/v1/crews/${this.crew}${path}`, {
      method,
      headers: { authorization: `Bearer ${this.id}.${this.secret}`, "cf-connecting-ip": this.ip },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
    return { status: response.status, body: await response.json<any>() };
  }
  create() { return this.call("PUT", "", { profile: blob(this.name) }); }
  invite() { return this.call("POST", "/invites"); }
  join(code: string) { return this.call("POST", "/join", { code, profile: blob(this.name) }); }
  sync(body: object = {}) { return this.call("POST", "/sync", body); }
  ratings(ratings?: string | null) { return this.call("POST", "/ratings", ratings === undefined ? {} : { ratings }); }
  announce(id: string, to: string, parts: number) { return this.call("POST", "/clips", { id, to, parts, info: blob("info") }); }
  async part(method: string, clip: string, n: number, data?: Uint8Array) {
    const response = await exports.default.fetch(`https://crew.test/v1/crews/${this.crew}/clips/${clip}/${n}`, {
      method, headers: { authorization: `Bearer ${this.id}.${this.secret}`, "cf-connecting-ip": this.ip, ...(data ? { "content-length": String(data.byteLength) } : {}) },
      ...(data ? { body: data } : {}),
    });
    return { status: response.status, data: new Uint8Array(await response.arrayBuffer()) };
  }
  remove(id: string) { return this.call("DELETE", `/members/${id}`); }
}

const stubFor = (crew: string) => env.CREW.getByName(crew);

async function crewOf(...names: string[]) {
  const crew = random(16);
  const [first, ...others] = names.map((n) => new Phone(crew, n)) as [Phone, ...Phone[]];
  expect((await first.create()).status).toBe(201);
  for (const p of others) expect((await p.join((await first.invite()).body.code)).status).toBe(200);
  return [first, ...others];
}

describe("crew", () => {
  it("shows everybody the position of everybody else", async () => {
    const [greg, a, b, c] = await crewOf("Greg", "Anna", "Ben", "Clara") as [Phone, Phone, Phone, Phone];
    for (const p of [greg, a, b, c]) await p.sync({ position: blob(`pos ${p.name}`) });
    const { body } = await c.sync();
    expect(body.members.map((m: any) => m.id)).toEqual([greg.id, a.id, b.id, c.id]);
    expect(body.members.map((m: any) => m.position)).toEqual([greg, a, b, c].map((p) => blob(`pos ${p.name}`)));
    expect(body.members[0]).toMatchObject({ owner: true, profile: blob("Greg") });
    expect(body.members[0].age).toBeLessThan(5);
    expect(JSON.stringify(body)).not.toContain(greg.secret);
  });

  it("keeps the last position until it is replaced or hidden", async () => {
    const [greg, anna] = await crewOf("Greg", "Anna") as [Phone, Phone];
    await greg.sync({ position: blob("one") });
    await greg.sync({ watching: true });
    expect((await anna.sync()).body.members[0].position).toBe(blob("one"));
    await greg.sync({ position: null });
    expect((await anna.sync()).body.members[0]).toMatchObject({ position: null, age: null });
  });

  it("survives eviction of the object", async () => {
    const [greg, anna] = await crewOf("Greg", "Anna") as [Phone, Phone];
    await greg.sync({ position: blob("kept") });
    await evictDurableObject(stubFor(greg.crew));
    expect((await anna.sync()).body.members[0].position).toBe(blob("kept"));
  });

  it("tells senders whether somebody else has the map open", async () => {
    const [greg, anna] = await crewOf("Greg", "Anna") as [Phone, Phone];
    expect((await greg.sync({ watching: true })).body.watched).toBe(false);
    expect((await anna.sync()).body.watched).toBe(true);
    await greg.sync({ watching: false });
    expect((await anna.sync()).body.watched).toBe(false);
  });

  it("deletes positions and invites after 24 hours", async () => {
    const [greg] = await crewOf("Greg") as [Phone];
    await greg.sync({ position: blob("old") });
    const { code } = (await greg.invite()).body;
    await runInDurableObject(stubFor(greg.crew), (_, state) => {
      state.storage.sql.exec("UPDATE members SET position_at = position_at - ?", POSITION_TTL + 1);
      state.storage.sql.exec("UPDATE invites SET expires = expires - ?", INVITE_TTL + 1);
    });
    expect((await greg.sync()).body.members[0].position).toBeNull();
    expect((await new Phone(greg.crew, "Late").join(code)).body.error).toBe("invite_expired");
    expect(await runDurableObjectAlarm(stubFor(greg.crew))).toBe(true);
    await runInDurableObject(stubFor(greg.crew), async (_, state) => {
      expect(state.storage.sql.exec("SELECT position FROM members").one().position).toBeNull();
      expect(state.storage.sql.exec("SELECT COUNT(*) AS n FROM invites").one().n).toBe(0);
      expect(await state.storage.getAlarm()).not.toBeNull();
    });
  });

  it("deletes a crew nobody has used for a year", async () => {
    const [greg] = await crewOf("Greg") as [Phone];
    await runInDurableObject(stubFor(greg.crew), (_, state) => {
      state.storage.sql.exec("UPDATE members SET seen_at = 0");
    });
    await runDurableObjectAlarm(stubFor(greg.crew));
    expect((await greg.sync()).status).toBe(404);
  });
});

describe("ratings", () => {
  it("shares them with the crew and tells when they change", async () => {
    const [greg, anna] = await crewOf("Greg", "Anna") as [Phone, Phone];
    expect((await anna.sync()).body.members[0].ratings).toBeNull();
    expect((await anna.ratings()).body.members).toEqual([]);
    await greg.ratings(blob("one"));
    const first = (await anna.sync()).body.members[0].ratings;
    expect(first).toBeGreaterThan(0);
    expect((await anna.ratings()).body.members).toEqual([{ id: greg.id, ratings: blob("one"), version: first }]);
    await greg.ratings(blob("two"));
    const second = (await anna.sync()).body.members[0].ratings;
    expect(second).toBeGreaterThan(first);
    await anna.ratings(blob("anna"));
    expect((await greg.sync()).body.members.map((m: any) => m.ratings)).toEqual([second, expect.any(Number)]);
    expect((await greg.ratings(null)).body.members.map((m: any) => m.id)).toEqual([anna.id]);
    expect((await anna.sync()).body.members[0].ratings).toBeNull();
  });

  it("deletes them with the member", async () => {
    const [greg, anna] = await crewOf("Greg", "Anna") as [Phone, Phone];
    await anna.ratings(blob("anna"));
    await anna.remove(anna.id);
    expect((await greg.ratings()).body.members).toEqual([]);
    expect((await anna.ratings()).status).toBe(403);
  });

  it("survives eviction and works in crews from before ratings existed", async () => {
    const [greg] = await crewOf("Greg") as [Phone];
    await evictDurableObject(stubFor(greg.crew));
    expect((await greg.sync()).status).toBe(200);
    await greg.ratings(blob("kept"));
    await evictDurableObject(stubFor(greg.crew));
    expect((await greg.ratings()).body.members[0].ratings).toBe(blob("kept"));
  });

  it("limits their size and rejects strangers", async () => {
    const [greg] = await crewOf("Greg") as [Phone];
    expect((await greg.ratings("x".repeat(32_000))).status).toBe(200);
    expect((await greg.ratings("x".repeat(32_001))).status).toBe(400);
    expect((await greg.ratings("x".repeat(50_000))).status).toBe(400);
    expect((await greg.ratings("not a blob".padEnd(60, "!"))).status).toBe(400);
    const eve = new Phone(greg.crew, "Eve");
    expect((await eve.ratings()).status).toBe(403);
    eve.id = greg.id;
    expect((await eve.ratings(blob("fake"))).status).toBe(401);
  });
});

describe("friends", () => {
  async function pairOf(a: string, b: string) {
    const crew = random(16), one = new Phone(crew, a), two = new Phone(crew, b);
    expect((await one.call("PUT", "", { profile: blob(a), pair: true })).status).toBe(201);
    expect((await two.join((await one.invite()).body.code)).status).toBe(200);
    return [one, two] as const;
  }

  it("keeps a friendship to two people", async () => {
    const crew = random(16), greg = new Phone(crew, "Greg"), anna = new Phone(crew, "Anna");
    await greg.call("PUT", "", { profile: blob("Greg"), pair: true });
    const first = (await greg.invite()).body.code, second = (await greg.invite()).body.code;
    expect((await anna.join(first)).status).toBe(200);
    expect((await new Phone(crew, "Eve").join(second)).body.error).toBe("crew_full");
    expect((await anna.invite()).body.error).toBe("crew_full");
    expect((await anna.sync()).body.members).toHaveLength(2);
    expect((await greg.sync()).body.invites).toBe(1);
  });

  it("ends one friendship inside an old crew for both sides", async () => {
    const [greg, anna, ben] = await crewOf("Greg", "Anna", "Ben") as [Phone, Phone, Phone];
    for (const p of [greg, anna, ben]) { await p.ratings(blob(p.name)); await p.call("POST", "/photos", { photo: blob(p.name) }); }
    const clip = random(16);
    await ben.announce(clip, anna.id, 1);
    await ben.part("PUT", clip, 0, new Uint8Array(100));
    expect((await anna.call("DELETE", `/friends/${ben.id}`)).status).toBe(200);
    expect((await anna.call("DELETE", `/friends/${ben.id}`)).status).toBe(200);
    const ids = async (p: Phone) => (await p.sync({ watching: p === ben })).body.members.map((m: any) => m.id);
    expect(await ids(ben)).toEqual([greg.id, ben.id]);
    expect(await ids(anna)).toEqual([greg.id, anna.id]);
    expect(await ids(greg)).toEqual([greg.id, anna.id, ben.id]);
    expect((await anna.sync()).body).toMatchObject({ clips: 0, watched: false });
    expect((await greg.sync()).body.watched).toBe(true);
    expect((await ben.ratings()).body.members.map((m: any) => m.id)).toEqual([greg.id, ben.id]);
    expect((await ben.call("GET", `/photos/${anna.id}`)).status).toBe(404);
    expect((await ben.announce(random(16), anna.id, 1)).body.error).toBe("no_recipient");
    expect((await anna.call("DELETE", `/friends/${anna.id}`)).status).toBe(400);
  });

  it("shares profile photos and tells when they change", async () => {
    const [greg, anna] = await pairOf("Greg", "Anna");
    expect((await anna.sync()).body.members[0].photo).toBeNull();
    expect((await anna.call("GET", `/photos/${greg.id}`)).body.error).toBe("no_photo");
    expect((await greg.call("POST", "/photos", { photo: "x".repeat(81_000) })).status).toBe(200);
    const first = (await anna.sync()).body.members[0].photo;
    expect((await anna.call("GET", `/photos/${greg.id}`)).body).toEqual({ photo: "x".repeat(81_000), version: first });
    await greg.call("POST", "/photos", { photo: blob("new") });
    expect((await anna.sync()).body.members[0].photo).toBeGreaterThan(first);
    expect((await greg.call("POST", "/photos", { photo: "x".repeat(81_001) })).status).toBe(400);
    expect((await greg.call("POST", "/photos", {})).status).toBe(400);
    expect((await new Phone(greg.crew, "Eve").call("GET", `/photos/${greg.id}`)).status).toBe(403);
    await greg.call("POST", "/photos", { photo: null });
    expect((await anna.sync()).body.members[0].photo).toBeNull();
    await greg.call("POST", "/photos", { photo: blob("gone") });
    await greg.remove(greg.id);
    expect((await anna.call("GET", `/photos/${greg.id}`)).status).toBe(404);
  });
});

describe("access", () => {
  it("accepts an invite only once, but lets the same phone retry", async () => {
    const [greg] = await crewOf("Greg") as [Phone];
    const { code } = (await greg.invite()).body;
    const anna = new Phone(greg.crew, "Anna");
    expect((await anna.join(code)).status).toBe(200);
    expect((await anna.join(code)).status).toBe(200);
    expect((await new Phone(greg.crew, "Eve").join(code)).status).toBe(410);
    expect((await greg.sync()).body.members).toHaveLength(2);
  });

  it("rejects strangers and wrong secrets", async () => {
    const [greg] = await crewOf("Greg") as [Phone];
    const eve = new Phone(greg.crew, "Eve");
    expect((await eve.sync()).status).toBe(403);
    expect((await eve.invite()).status).toBe(403);
    expect((await eve.join(random(16))).status).toBe(410);
    eve.id = greg.id;
    expect((await eve.sync({ position: blob("fake") })).status).toBe(401);
    expect((await eve.create()).status).toBe(409);
    expect((await greg.create()).status).toBe(201);
  });

  it("lets members leave and only the owner remove others", async () => {
    const [greg, anna, ben] = await crewOf("Greg", "Anna", "Ben") as [Phone, Phone, Phone];
    expect((await anna.remove(ben.id)).body.error).toBe("not_owner");
    expect((await greg.remove(ben.id)).status).toBe(200);
    expect((await ben.sync()).status).toBe(403);
    await greg.remove(greg.id);
    expect((await anna.sync()).body.members).toMatchObject([{ id: anna.id, owner: true }]);
    await anna.remove(anna.id);
    expect((await anna.sync()).status).toBe(404);
  });

  it("limits the crew size", async () => {
    const [greg] = await crewOf(...Array.from({ length: MAX_MEMBERS }, (_, i) => `P${i}`)) as [Phone];
    const { code } = (await greg.invite()).body;
    expect((await new Phone(greg.crew, "Extra").join(code)).body.error).toBe("crew_full");
  });

  it("creates nothing for unknown crews and rejects malformed requests", async () => {
    const ghost = new Phone(random(16), "Ghost");
    expect((await ghost.sync()).status).toBe(404);
    await runInDurableObject(stubFor(ghost.crew), (_, state) => {
      expect(state.storage.sql.exec("SELECT name FROM sqlite_master WHERE name = 'members'").toArray()).toEqual([]);
    });
    const [greg] = await crewOf("Greg") as [Phone];
    expect((await greg.sync({ position: "short" })).status).toBe(400);
    expect((await greg.sync({ position: "x".repeat(5000) })).status).toBe(400);
    expect((await greg.call("GET", "/sync")).status).toBe(404);
    greg.secret = "nope";
    expect((await greg.sync()).status).toBe(401);
  });

  it("slows down clients that hammer the server", async () => {
    const [greg] = await crewOf("Greg") as [Phone];
    const codes = [];
    for (let i = 0; i < 70; i++) codes.push((await greg.sync()).status);
    expect(codes).toContain(429);
  });
});

describe("clips", () => {
  const bytes = (size: number, value: number) => new Uint8Array(size).fill(value);

  it("delivers a clip in pieces, only to the recipient", async () => {
    const [greg, anna, eve] = await crewOf("Greg", "Anna", "Eve") as [Phone, Phone, Phone];
    const id = random(16);
    expect((await greg.announce(id, anna.id, 2)).body).toEqual({ have: [] });
    expect((await greg.part("PUT", id, 0, bytes(MAX_PART, 1))).status).toBe(200);
    // Noch unvollständig: Anna sieht nichts, Greg erfährt beim zweiten Anlauf, was schon da ist
    expect((await anna.sync()).body.clips).toBe(0);
    expect((await greg.announce(id, anna.id, 2)).body).toEqual({ have: [0] });
    expect((await greg.part("PUT", id, 1, bytes(100, 2))).status).toBe(200);
    expect((await anna.sync()).body.clips).toBe(1);
    expect((await eve.sync()).body.clips).toBe(0);
    expect((await anna.call("GET", "/clips")).body).toEqual({ clips: [{ id, from: greg.id, parts: 2, info: blob("info") }] });
    expect((await anna.part("GET", id, 0)).data).toEqual(bytes(MAX_PART, 1));
    expect((await anna.part("GET", id, 1)).data).toEqual(bytes(100, 2));
    expect((await eve.part("GET", id, 0)).status).toBe(404);
    expect((await eve.part("PUT", id, 0, bytes(100, 9))).status).toBe(404);
    await eve.call("DELETE", `/clips/${id}`);
    expect((await anna.sync()).body.clips).toBe(1);
    expect((await anna.call("DELETE", `/clips/${id}`)).status).toBe(200);
    expect((await anna.sync()).body.clips).toBe(0);
    await runInDurableObject(stubFor(greg.crew), (_, state) => {
      expect(state.storage.sql.exec("SELECT COUNT(*) AS n FROM clip_parts").one().n).toBe(0);
    });
  });

  it("rejects bad pieces, strangers and too much", async () => {
    const [greg, anna] = await crewOf("Greg", "Anna") as [Phone, Phone];
    const id = random(16);
    expect((await greg.announce(id, random(16), 1)).body.error).toBe("no_recipient");
    expect((await greg.announce(id, greg.id, 1)).body.error).toBe("no_recipient");
    expect((await greg.announce(id, anna.id, MAX_PARTS + 1)).status).toBe(400);
    expect((await greg.part("PUT", id, 0, bytes(100, 1))).status).toBe(404);
    expect((await greg.announce(id, anna.id, 1)).status).toBe(201);
    expect((await anna.announce(id, greg.id, 1)).body.error).toBe("clip_exists");
    expect((await greg.part("PUT", id, 0, bytes(MAX_PART + 1, 1))).status).toBe(400);
    expect((await greg.part("PUT", id, 1, bytes(100, 1))).status).toBe(404);
    for (let n = 1; n + MAX_PARTS <= MAX_CREW_PARTS; n += MAX_PARTS) expect((await greg.announce(random(16), anna.id, MAX_PARTS)).status).toBe(201);
    expect((await greg.announce(random(16), anna.id, MAX_PARTS)).body.error).toBe("clips_full");
  });

  it("forgets clips after a week and when someone leaves", async () => {
    const [greg, anna, eve] = await crewOf("Greg", "Anna", "Eve") as [Phone, Phone, Phone];
    const old = random(16), left = random(16);
    for (const [id, to] of [[old, anna.id], [left, eve.id]] as const) {
      await greg.announce(id, to, 1);
      await greg.part("PUT", id, 0, bytes(100, 1));
    }
    await eve.remove(eve.id);
    const count = () => runInDurableObject(stubFor(greg.crew), (_, state) => state.storage.sql.exec("SELECT COUNT(*) AS n FROM clip_parts").one().n);
    expect(await count()).toBe(1);
    await runInDurableObject(stubFor(greg.crew), async (_, state) => {
      state.storage.sql.exec("UPDATE clips SET at = at - ?", CLIP_TTL);
      await state.storage.setAlarm(Date.now() + 1000);
    });
    expect((await anna.sync()).body.clips).toBe(0);
    await runDurableObjectAlarm(stubFor(greg.crew));
    expect(await count()).toBe(0);
  });
});

it("serves the invite page without third-party content", async () => {
  const response = await exports.default.fetch("https://crew.test/j");
  expect(response.status).toBe(200);
  expect(response.headers.get("content-security-policy")).toContain("default-src 'none'");
  expect(await response.text()).toContain("skitracker://join#");
});
