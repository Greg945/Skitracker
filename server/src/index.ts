import type { Crew, Failure, SyncInput } from "./crew";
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

const isBlob = (v: unknown): v is string => typeof v === "string" && BLOB.test(v);

/** Die Crew liegt in der EU; nur lokal (`JURISDICTION` = none) gibt es diese Bindung nicht. */
function crewStub(env: Env, id: string): DurableObjectStub<Crew> {
  const local = (env.JURISDICTION as string) === "none";
  return (local ? env.CREW : env.CREW.jurisdiction("eu")).getByName(id);
}

async function api(request: Request, env: Env, parts: string[]): Promise<Response> {
  const [crewID = "", action = "", target = ""] = parts;
  if (!ID.test(crewID) || parts.length > 3) return error(404, "not_found");

  // „Authorization: Bearer <Mitglied>.<Geheimnis>“
  const [member = "", secret = "", ...rest] = (request.headers.get("authorization") ?? "").replace(/^Bearer /, "").split(".");
  if (!ID.test(member) || !SECRET.test(secret) || rest.length > 0) return error(401, "bad_credentials");

  const route = `${request.method} ${action}`;
  const ip = request.headers.get("cf-connecting-ip") ?? "local";
  const entering = route === "PUT " || route === "POST join";
  const { success } = entering ? await env.JOIN_LIMIT.limit({ key: ip }) : await env.SYNC_LIMIT.limit({ key: `${ip}.${member}` });
  if (!success) return error(429, "slow_down");

  const crew = crewStub(env, crewID);

  if (route === "DELETE members") {
    return ID.test(target) ? reply(await crew.remove(member, secret, target)) : error(400, "bad_request");
  }
  if (target !== "") return error(404, "not_found");
  const body = await readBody(request, route === "POST ratings" ? MAX_RATINGS_BODY : MAX_BODY);
  if (!body) return error(400, "bad_request");

  switch (route) {
    case "PUT ":
      if (!isBlob(body.profile)) return error(400, "bad_request");
      return reply(await crew.create(member, secret, body.profile), 201);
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
