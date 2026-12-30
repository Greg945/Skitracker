import { MAX_PART, MAX_PARTS, type Crew, type Failure, type SyncInput } from "./crew";
import { invitePage } from "./page";

export { Crew } from "./crew";

const ID = /^[\w-]{22}$/;
const SECRET = /^[\w-]{43}$/;
/** Verschlüsselte Blöcke sind klein; alles Größere ist kein Skitracker. */
const BLOB = /^[\w-]{38,1400}$/;
const MAX_BODY = 4096;
/** Bewertungen aller Pisten eines Mitglieds in einem Block. */
const RATINGS_BLOB = /^[\w-]{38,32000}$/;
const MAX_RATINGS_BODY = 33_000;
/** Profilbild, von der App auf 256 Pixel verkleinert (höchstens 60.000 Byte JPEG). */
const PHOTO_BLOB = /^[\w-]{38,81000}$/;
const MAX_PHOTO_BODY = 82_000;

const headers = { "cache-control": "no-store", "x-content-type-options": "nosniff" };
const json = (body: unknown, status = 200) => Response.json(body, { status, headers });
const error = (status: number, code: string) => json({ error: code }, status);

function reply(result: { ok: true } | Failure, status = 200): Response {
  if (!result.ok) return error(result.status, result.error);
  const { ok: _, ...body } = result;
  return json(body, status);
}

async function readBody(request: Request, limit = MAX_BODY): Promise<Record<string, unknown> | null> {
  if (Number(request.headers.get("content-length") ?? 0) > limit) return null;
  const text = await request.text();
  if (text.length > limit) return null;
  try {
    const value: unknown = text === "" ? {} : JSON.parse(text);
    return typeof value === "object" && value !== null && !Array.isArray(value) ? value as Record<string, unknown> : null;
  } catch {
    return null;
  }
}

/** Stücke eines Clips sind Binärdaten, alles andere ist JSON. */
async function clipPart(request: Request, crew: DurableObjectStub<Crew>, member: string, secret: string, clip: string, part: string): Promise<Response> {
  const n = Number(part);
  if (!ID.test(clip) || !/^\d{1,2}$/.test(part) || n >= MAX_PARTS) return error(400, "bad_request");
  if (request.method === "GET") {
    const result = await crew.clipPart(member, secret, clip, n);
    if (!result.ok) return reply(result);
    return new Response(result.data, { headers: { ...headers, "content-type": "application/octet-stream" } });
  }
  if (request.method !== "PUT") return error(404, "not_found");
  // Ohne ehrliche Länge gar nicht erst einlesen
  const length = Number(request.headers.get("content-length") ?? NaN);
  if (!(length > 28 && length <= MAX_PART)) return error(400, "bad_request");
  const data = await request.arrayBuffer();
  if (data.byteLength !== length) return error(400, "bad_request");
  return reply(await crew.putClipPart(member, secret, clip, n, data));
}

const isBlob = (v: unknown): v is string => typeof v === "string" && BLOB.test(v);

/** Die Crew liegt in der EU; nur lokal (`JURISDICTION` = none) gibt es diese Bindung nicht. */
function crewStub(env: Env, id: string): DurableObjectStub<Crew> {
  const local = (env.JURISDICTION as string) === "none";
  return (local ? env.CREW : env.CREW.jurisdiction("eu")).getByName(id);
}

async function api(request: Request, env: Env, parts: string[]): Promise<Response> {
  const [crewID = "", action = "", target = "", part] = parts;
  if (!ID.test(crewID) || parts.length > (action === "clips" ? 4 : 3)) return error(404, "not_found");

  // „Authorization: Bearer <Mitglied>.<Geheimnis>“
  const [member = "", secret = "", ...rest] = (request.headers.get("authorization") ?? "").replace(/^Bearer /, "").split(".");
  if (!ID.test(member) || !SECRET.test(secret) || rest.length > 0) return error(401, "bad_credentials");

  const route = `${request.method} ${action}`;
  const ip = request.headers.get("cf-connecting-ip") ?? "local";
  const entering = route === "PUT " || route === "POST join";
  const { success } = entering ? await env.JOIN_LIMIT.limit({ key: ip })
    : action === "clips" ? await env.CLIP_LIMIT.limit({ key: `${ip}.${member}` }) : await env.SYNC_LIMIT.limit({ key: `${ip}.${member}` });
  if (!success) return error(429, "slow_down");

  const crew = crewStub(env, crewID);

  if (route === "DELETE members") {
    return ID.test(target) ? reply(await crew.remove(member, secret, target)) : error(400, "bad_request");
  }
  if (route === "DELETE friends") {
    return ID.test(target) ? reply(await crew.split(member, secret, target)) : error(400, "bad_request");
  }
  if (route === "GET photos") {
    return ID.test(target) ? reply(await crew.photo(member, secret, target)) : error(400, "bad_request");
  }
  if (action === "clips" && part !== undefined) return clipPart(request, crew, member, secret, target, part);
  if (route === "DELETE clips") {
    return ID.test(target) ? reply(await crew.removeClip(member, secret, target)) : error(400, "bad_request");
  }
  if (route === "GET clips" && target === "") return reply(await crew.clips(member, secret));
  if (target !== "") return error(404, "not_found");
  const body = await readBody(request, route === "POST ratings" ? MAX_RATINGS_BODY : route === "POST photos" ? MAX_PHOTO_BODY : MAX_BODY);
  if (!body) return error(400, "bad_request");

  switch (route) {
    case "PUT ":
      if (!isBlob(body.profile)) return error(400, "bad_request");
      return reply(await crew.create(member, secret, body.profile, body.pair === true), 201);
    case "POST invites":
      return reply(await crew.invite(member, secret), 201);
    case "POST join":
      if (!isBlob(body.profile) || typeof body.code !== "string" || !ID.test(body.code)) return error(400, "bad_request");
      return reply(await crew.join(member, secret, body.code, body.profile));
    case "POST sync": {
      const { position, profile, watching } = body;
      if (position !== undefined && position !== null && !isBlob(position)) return error(400, "bad_request");
      if (profile !== undefined && !isBlob(profile)) return error(400, "bad_request");
      const input: SyncInput = { watching: watching === true };
      if (position !== undefined) input.position = position;
      if (profile !== undefined) input.profile = profile;
      return reply(await crew.sync(member, secret, input));
    }
    case "POST ratings": {
      const { ratings } = body;
      if (ratings !== undefined && ratings !== null && !(typeof ratings === "string" && RATINGS_BLOB.test(ratings))) return error(400, "bad_request");
      return reply(await crew.ratings(member, secret, ratings));
    }
    case "POST photos": {
      const { photo } = body;
      if (photo !== null && !(typeof photo === "string" && PHOTO_BLOB.test(photo))) return error(400, "bad_request");
      return reply(await crew.setPhoto(member, secret, photo));
    }
    case "POST clips": {
      const { id, to, parts: count, info } = body;
      if (typeof id !== "string" || !ID.test(id) || typeof to !== "string" || !ID.test(to) || !isBlob(info)) return error(400, "bad_request");
      if (typeof count !== "number" || !Number.isInteger(count) || count < 1 || count > MAX_PARTS) return error(400, "bad_request");
      return reply(await crew.announceClip(member, secret, { id, to, parts: count, info }), 201);
    }
    default:
      return error(404, "not_found");
  }
}

export default {
  async fetch(request, env): Promise<Response> {
    const [, version, kind, ...parts] = new URL(request.url).pathname.split("/");
    try {
      if (version === "v1" && kind === "crews") return await api(request, env, parts);
      if (version === "j" && kind === undefined && (request.method === "GET" || request.method === "HEAD")) return await invitePage();
      return error(404, "not_found");
    } catch (e) {
      console.error("request failed", e instanceof Error ? e.message : e);
      return error(500, "server_error");
    }
  },
} satisfies ExportedHandler<Env>;
