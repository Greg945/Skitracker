import { DurableObject } from "cloudflare:workers";

/** Höchstens so viele Leute in einer Gruppe aus der Zeit der Crews; eine Freundschaft hat genau zwei. */
export const MAX_MEMBERS = 12;
/** Eine Einladung gilt 24 Stunden und nur einmal. */
export const INVITE_TTL = 24 * 3600_000;
export const MAX_INVITES = 20;
/** Positionen verschwinden nach 24 Stunden. */
export const POSITION_TTL = 24 * 3600_000;
/** So lange gilt ein Mitglied nach einem Abruf mit offener Karte als „schaut zu“. */
export const WATCH_WINDOW = 90_000;
/** Crews, in denen sich ein Jahr niemand meldet, werden gelöscht. */
export const CREW_TTL = 365 * 24 * 3600_000;
/** Clips für die KI-Technikanalyse warten höchstens so lange auf den Empfänger. */
export const CLIP_TTL = 7 * 24 * 3600_000;
/** Ein verschlüsseltes Stück: 1 MiB Video, Nonce 12, Prüfsumme 16. Eine SQLite-Zeile fasst 2 MB. */
export const MAX_PART = 1024 * 1024 + 28;
export const MAX_PARTS = 64;
/** So viele Stücke dürfen in einer Crew zusammen warten (Gratis-Tarif: 5 GB für alle Crews). */
export const MAX_CREW_PARTS = 300;
/** `seen` höchstens so oft schreiben (spart Schreibvorgänge). */
const SEEN_STEP = 6 * 3600_000;

export type Failure = { ok: false; status: number; error: string };
export type Result<T> = ({ ok: true } & T) | Failure;

export interface MemberView {
  id: string;
  owner: boolean;
  /** Verschlüsselt: Name und Farbe. */
  profile: string;
  /** Verschlüsselte letzte Position, null = keine oder unsichtbar. */
  position: string | null;
  /** Alter der Position in Sekunden (Serveruhr, damit falsche Handy-Uhren nicht stören). */
  age: number | null;
  /** Stand der Pisten-Bewertungen, null = keine. Ändert er sich, holt die App sie mit `ratings`. */
  ratings: number | null;
  /** Stand des Profilbilds, null = keins. Ändert er sich, holt die App es mit `photos/<id>`. */
  photo: number | null;
}

export interface RatingsView {
  id: string;
  /** Verschlüsselt: alle Bewertungen dieses Mitglieds. */
  ratings: string;
  version: number;
}

export interface SyncInput {
  /** string = neue Position, null = löschen (unsichtbar), fehlt = unverändert. */
  position?: string | null;
  profile?: string;
  /** Karte oder Crew-Seite ist offen. */
  watching: boolean;
}

export interface ClipView {
  id: string;
  from: string;
  parts: number;
  /** Verschlüsselt: Angaben zum Clip. */
  info: string;
}

type MemberRow = {
  id: string; secret: string; profile: string; position: string | null;
  position_at: number | null; joined_at: number; seen_at: number;
};

const fail = (status: number, error: string): Failure => ({ ok: false, status, error });

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return new Uint8Array(digest).toHex();
}

function sameHash(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  return x.byteLength === y.byteLength && crypto.subtle.timingSafeEqual(x, y);
}

/**
 * Eine Gruppe von Freunden. Neue Apps legen je Freundschaft eine eigene an (`pair`, höchstens zwei Mitglieder); aus der Zeit
 * der Crews gibt es noch größere, in denen alle miteinander befreundet sind, außer sie stehen in `splits`. Der Server sieht nur zufällige Kennungen und verschlüsselte Blöcke; der Schlüssel
 * steht im Einladungslink hinter dem „#“ und erreicht ihn nie.
 */
export class Crew extends DurableObject<Env> {
  /** Wer zuletzt mit offener Karte abgerufen hat. Nur im Speicher: geht es verloren, wird eben kurz seltener gesendet. */
  private watchers = new Map<string, number>();

  private get sql() { return this.ctx.storage.sql; }

  /** Tabellen gibt es erst nach `create`, damit Anfragen an erfundene Kennungen nichts anlegen. */
  private exists(): boolean {
    return this.sql.exec("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'members'").toArray().length > 0;
  }

  /** Die Bewertungen kamen später dazu; ältere Crews bekommen die Tabelle erst mit der ersten Bewertung. */
  private hasTable(name: "ratings" | "clips" | "photos" | "splits" | "pair"): boolean {
    return this.sql.exec("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", name).toArray().length > 0;
  }
  private hasRatings() { return this.hasTable("ratings"); }
  private hasClips() { return this.hasTable("clips"); }

  /** Mit wem `id` nicht mehr befreundet ist: Die beiden sehen nichts mehr voneinander. */
  private splitFrom(id: string): Set<string> {
    if (!this.hasTable("splits")) return new Set();
    return new Set(this.sql.exec<{ id: string }>("SELECT b AS id FROM splits WHERE a = ? UNION SELECT a AS id FROM splits WHERE b = ?", id, id)
      .toArray().map((x) => x.id));
  }

  /** Vollständige Clips, die auf dieses Mitglied warten. */
  private waitingClips(id: string): ClipView[] {
    if (!this.hasClips()) return [];
    return this.sql.exec<{ id: string; from: string; parts: number; info: string }>(
      `SELECT id, sender AS "from", parts, info FROM clips WHERE recipient = ? AND at > ?
        AND parts = (SELECT COUNT(*) FROM clip_parts WHERE clip = clips.id) ORDER BY at, rowid`, id, Date.now() - CLIP_TTL).toArray();
  }

  private dropClips(where: string, ...values: (string | number)[]) {
    if (!this.hasClips()) return;
    this.ctx.storage.transactionSync(() => {
      this.sql.exec(`DELETE FROM clip_parts WHERE clip IN (SELECT id FROM clips WHERE ${where})`, ...values);
      this.sql.exec(`DELETE FROM clips WHERE ${where}`, ...values);
    });
  }

  private ratingsFor(id: string): RatingsView[] {
    if (!this.hasRatings()) return [];
    const split = this.splitFrom(id);
    return this.sql.exec<{ id: string; ratings: string; version: number }>("SELECT id, ratings, version FROM ratings").toArray()
      .filter((x) => !split.has(x.id));
  }

  private member(id: string): MemberRow | undefined {
    return this.sql.exec<MemberRow>("SELECT * FROM members WHERE id = ?", id).toArray()[0];
  }

  private ownerID(): string | undefined {
    return this.sql.exec<{ id: string }>("SELECT id FROM members ORDER BY joined_at, rowid LIMIT 1").toArray()[0]?.id;
  }

  private memberCount(): number {
    return this.sql.exec<{ n: number }>("SELECT COUNT(*) AS n FROM members").one().n;
  }

  private limit(): number { return this.hasTable("pair") ? 2 : MAX_MEMBERS; }

  /** `secretHash` muss vorher berechnet sein: zwischen Prüfen und Schreiben darf kein `await` liegen. */
  private authorize(id: string, secretHash: string): MemberRow | Failure {
    if (!this.exists()) return fail(404, "crew_not_found");
    const row = this.member(id);
    if (!row) return fail(403, "not_a_member");
    return sameHash(row.secret, secretHash) ? row : fail(401, "bad_secret");
  }

  private insert(id: string, secretHash: string, profile: string, now: number) {
    this.sql.exec("INSERT INTO members (id, secret, profile, joined_at, seen_at) VALUES (?, ?, ?, ?, ?)",
      id, secretHash, profile, now, now);
  }

  private async schedule(at: number) {
    const current = await this.ctx.storage.getAlarm();
    if (current === null || current > at) await this.ctx.storage.setAlarm(at);
  }

  async create(id: string, secret: string, profile: string, pair = false): Promise<Result<{}>> {
    const hash = await sha256(secret);
    const now = Date.now();
    if (this.exists()) {
      // Wiederholung nach verlorener Antwort: gleiches Mitglied, gleiches Geheimnis
      const row = this.authorize(id, hash);
      return "ok" in row ? fail(409, "crew_exists") : { ok: true };
    }
    this.ctx.storage.transactionSync(() => {
      this.sql.exec(`CREATE TABLE members (
        id TEXT PRIMARY KEY, secret TEXT NOT NULL, profile TEXT NOT NULL,
        position TEXT, position_at INTEGER, joined_at INTEGER NOT NULL, seen_at INTEGER NOT NULL)`);
      this.sql.exec("CREATE TABLE invites (code TEXT PRIMARY KEY, expires INTEGER NOT NULL)");
      if (pair) this.sql.exec("CREATE TABLE pair (x INTEGER)");
      this.insert(id, hash, profile, now);
    });
    await this.schedule(now + CREW_TTL);
    return { ok: true };
  }

  async invite(id: string, secret: string): Promise<Result<{ code: string; expiresIn: number }>> {
    const hash = await sha256(secret);
    const code = crypto.getRandomValues(new Uint8Array(16)).toBase64({ alphabet: "base64url", omitPadding: true });
    const codeHash = await sha256(code);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    if (this.hasTable("pair") && this.memberCount() >= 2) return fail(409, "crew_full");
    const now = Date.now();
    this.sql.exec("DELETE FROM invites WHERE expires <= ?", now);
    // Zu viele offene Einladungen: die älteste verfällt
    this.sql.exec(`DELETE FROM invites WHERE code IN
      (SELECT code FROM invites ORDER BY expires DESC LIMIT -1 OFFSET ?)`, MAX_INVITES - 1);
    this.sql.exec("INSERT INTO invites (code, expires) VALUES (?, ?)", codeHash, now + INVITE_TTL);
    await this.schedule(now + INVITE_TTL);
    return { ok: true, code, expiresIn: INVITE_TTL / 1000 };
  }

  async join(id: string, secret: string, code: string, profile: string): Promise<Result<{}>> {
    const hash = await sha256(secret);
    const codeHash = await sha256(code);
    if (!this.exists()) return fail(410, "invite_expired");
    const known = this.member(id);
    if (known) return sameHash(known.secret, hash) ? { ok: true } : fail(409, "member_exists");
    const now = Date.now();
    const invite = this.sql.exec("SELECT 1 FROM invites WHERE code = ? AND expires > ?", codeHash, now).toArray();
    if (invite.length === 0) return fail(410, "invite_expired");
    if (this.memberCount() >= this.limit()) return fail(409, "crew_full");
    this.ctx.storage.transactionSync(() => {
      this.sql.exec("DELETE FROM invites WHERE code = ?", codeHash);
      this.insert(id, hash, profile, now);
    });
    return { ok: true };
  }

  async sync(id: string, secret: string, input: SyncInput): Promise<Result<{ watched: boolean; members: MemberView[]; clips: number; invites: number }>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    const now = Date.now();
    if (input.watching) this.watchers.set(id, now); else this.watchers.delete(id);

    // Höchstens ein Schreibvorgang je Anfrage, meist genau die neue Position.
    const profile = input.profile ?? row.profile;
    const position = input.position === undefined ? row.position : input.position;
    const positionAt = input.position === undefined ? row.position_at : input.position === null ? null : now;
    const changed = profile !== row.profile || position !== row.position || positionAt !== row.position_at;
    if (changed || now - row.seen_at > SEEN_STEP) {
      this.sql.exec("UPDATE members SET profile = ?, position = ?, position_at = ?, seen_at = ? WHERE id = ?",
        profile, position, positionAt, now, id);
    }
    if (typeof input.position === "string") await this.schedule(now + POSITION_TTL);

    const owner = this.ownerID();
    const versions = new Map(this.hasRatings()
      ? this.sql.exec<{ id: string; version: number }>("SELECT id, version FROM ratings").toArray().map((x) => [x.id, x.version] as const) : []);
    const photos = new Map(this.hasTable("photos")
      ? this.sql.exec<{ id: string; version: number }>("SELECT id, version FROM photos").toArray().map((x) => [x.id, x.version] as const) : []);
    const split = this.splitFrom(id);
    const members = this.sql.exec<MemberRow>("SELECT * FROM members ORDER BY joined_at, rowid").toArray().filter((m) => !split.has(m.id)).map((m): MemberView => {
      const fresh = m.position !== null && m.position_at !== null && now - m.position_at < POSITION_TTL;
      return {
        id: m.id, owner: m.id === owner, profile: m.profile,
        position: fresh ? m.position : null,
        age: fresh ? Math.max(0, Math.round((now - m.position_at!) / 1000)) : null,
        ratings: versions.get(m.id) ?? null,
        photo: photos.get(m.id) ?? null,
      };
    });
    const watched = [...this.watchers].some(([w, at]) => w !== id && !split.has(w) && now - at < WATCH_WINDOW);
    // Offene Einladungen: Bei 0 weiß die App, dass ihr gezeigter Code verbraucht ist
    const invites = this.sql.exec<{ n: number }>("SELECT COUNT(*) AS n FROM invites WHERE expires > ?", now).one().n;
    return { ok: true, watched, members, clips: this.waitingClips(id).length, invites };
  }

  /** Bewertungen aller Mitglieder; `mine`: string = ersetzen, null = löschen, fehlt = nur abrufen. */
  async ratings(id: string, secret: string, mine?: string | null): Promise<Result<{ members: RatingsView[] }>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    if (typeof mine === "string") {
      this.sql.exec("CREATE TABLE IF NOT EXISTS ratings (id TEXT PRIMARY KEY, ratings TEXT NOT NULL, version INTEGER NOT NULL)");
      // Immer höher als vorher, auch wenn zwei Änderungen in dieselbe Millisekunde fallen
      this.sql.exec(`INSERT INTO ratings (id, ratings, version) VALUES (?, ?, ?)
        ON CONFLICT (id) DO UPDATE SET ratings = excluded.ratings, version = MAX(excluded.version, version + 1)`, id, mine, Date.now());
    } else if (mine === null && this.hasRatings()) {
      this.sql.exec("DELETE FROM ratings WHERE id = ?", id);
    }
    return { ok: true, members: this.ratingsFor(id) };
  }

  /** Eigenes Profilbild: string = ersetzen, null = löschen. */
  async setPhoto(id: string, secret: string, photo: string | null): Promise<Result<{}>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    if (photo !== null) {
      this.sql.exec("CREATE TABLE IF NOT EXISTS photos (id TEXT PRIMARY KEY, photo TEXT NOT NULL, version INTEGER NOT NULL)");
      this.sql.exec(`INSERT INTO photos (id, photo, version) VALUES (?, ?, ?)
        ON CONFLICT (id) DO UPDATE SET photo = excluded.photo, version = MAX(excluded.version, version + 1)`, id, photo, Date.now());
    } else if (this.hasTable("photos")) {
      this.sql.exec("DELETE FROM photos WHERE id = ?", id);
    }
    return { ok: true };
  }

  async photo(id: string, secret: string, of: string): Promise<Result<{ photo: string; version: number }>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    const found = this.hasTable("photos") && !this.splitFrom(id).has(of)
      ? this.sql.exec<{ photo: string; version: number }>("SELECT photo, version FROM photos WHERE id = ?", of).toArray()[0] : undefined;
    return found ? { ok: true, ...found } : fail(404, "no_photo");
  }

  /** Freundschaft in einer Gruppe mit mehreren beenden, für beide Seiten. Die anderen bleiben, wie sie sind. */
  async split(id: string, secret: string, target: string): Promise<Result<{}>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    if (target === id) return fail(400, "bad_request");
    if (!this.member(target)) return { ok: true };   // schon weg
    this.sql.exec("CREATE TABLE IF NOT EXISTS splits (a TEXT NOT NULL, b TEXT NOT NULL, PRIMARY KEY (a, b))");
    this.sql.exec("INSERT OR IGNORE INTO splits (a, b) VALUES (?, ?)", id < target ? id : target, id < target ? target : id);
    this.dropClips("(sender = ? AND recipient = ?) OR (sender = ? AND recipient = ?)", id, target, target, id);
    return { ok: true };
  }

  /** Clip ankündigen. Wiederholt nennt die Antwort die Stücke, die schon da sind. */
  async announceClip(id: string, secret: string, clip: { id: string; to: string; parts: number; info: string }): Promise<Result<{ have: number[] }>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    if (clip.to === id || !this.member(clip.to) || this.splitFrom(id).has(clip.to)) return fail(404, "no_recipient");
    this.sql.exec(`CREATE TABLE IF NOT EXISTS clips (id TEXT PRIMARY KEY, sender TEXT NOT NULL, recipient TEXT NOT NULL,
      parts INTEGER NOT NULL, info TEXT NOT NULL, at INTEGER NOT NULL)`);
    this.sql.exec("CREATE TABLE IF NOT EXISTS clip_parts (clip TEXT NOT NULL, n INTEGER NOT NULL, data BLOB NOT NULL, PRIMARY KEY (clip, n))");
    const known = this.sql.exec<{ sender: string; recipient: string; parts: number }>("SELECT sender, recipient, parts FROM clips WHERE id = ?", clip.id).toArray()[0];
    if (known) {
      if (known.sender !== id || known.recipient !== clip.to || known.parts !== clip.parts) return fail(409, "clip_exists");
      const have = this.sql.exec<{ n: number }>("SELECT n FROM clip_parts WHERE clip = ? ORDER BY n", clip.id).toArray().map((x) => x.n);
      return { ok: true, have };
    }
    const waiting = this.sql.exec<{ n: number }>("SELECT COALESCE(SUM(parts), 0) AS n FROM clips").one().n;
    if (waiting + clip.parts > MAX_CREW_PARTS) return fail(409, "clips_full");
    const now = Date.now();
    this.sql.exec("INSERT INTO clips (id, sender, recipient, parts, info, at) VALUES (?, ?, ?, ?, ?, ?)", clip.id, id, clip.to, clip.parts, clip.info, now);
    await this.schedule(now + CLIP_TTL);
    return { ok: true, have: [] };
  }

  async putClipPart(id: string, secret: string, clip: string, n: number, data: ArrayBuffer): Promise<Result<{}>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    const known = this.hasClips() ? this.sql.exec<{ parts: number }>("SELECT parts FROM clips WHERE id = ? AND sender = ?", clip, id).toArray()[0] : undefined;
    if (!known || n >= known.parts) return fail(404, "no_clip");
    this.sql.exec("INSERT OR REPLACE INTO clip_parts (clip, n, data) VALUES (?, ?, ?)", clip, n, data);
    return { ok: true };
  }

  async clips(id: string, secret: string): Promise<Result<{ clips: ClipView[] }>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    return "ok" in row ? row : { ok: true, clips: this.waitingClips(id) };
  }

  /** Nur der Empfänger bekommt die Stücke. */
  async clipPart(id: string, secret: string, clip: string, n: number): Promise<Result<{ data: ArrayBuffer }>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    const part = this.hasClips() ? this.sql.exec<{ data: ArrayBuffer }>(
      "SELECT data FROM clip_parts WHERE clip = ? AND n = ? AND EXISTS (SELECT 1 FROM clips WHERE id = clip AND recipient = ?)", clip, n, id).toArray()[0] : undefined;
    return part ? { ok: true, data: part.data } : fail(404, "no_clip");
  }

  /** Angekommen (Empfänger) oder zurückgezogen (Absender). */
  async removeClip(id: string, secret: string, clip: string): Promise<Result<{}>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    this.dropClips("id = ? AND (sender = ? OR recipient = ?)", clip, id, id);
    return { ok: true };
  }

  /** Sich selbst austragen; wer die Crew gegründet hat, darf auch andere entfernen. */
  async remove(id: string, secret: string, target: string): Promise<Result<{}>> {
    const hash = await sha256(secret);
    const row = this.authorize(id, hash);
    if ("ok" in row) return row;
    if (target !== id && this.ownerID() !== id) return fail(403, "not_owner");
    this.sql.exec("DELETE FROM members WHERE id = ?", target);
    if (this.hasRatings()) this.sql.exec("DELETE FROM ratings WHERE id = ?", target);
    if (this.hasTable("photos")) this.sql.exec("DELETE FROM photos WHERE id = ?", target);
    if (this.hasTable("splits")) this.sql.exec("DELETE FROM splits WHERE a = ? OR b = ?", target, target);
    this.dropClips("sender = ? OR recipient = ?", target, target);
    this.watchers.delete(target);
    if (this.ownerID() === undefined) await this.wipe();
    return { ok: true };
  }

  private async wipe() {
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
  }

  /** Räumt abgelaufene Positionen, Einladungen und Clips auf und plant den nächsten Termin. */
  async alarm() {
    if (!this.exists()) return;
    const now = Date.now();
    this.sql.exec("UPDATE members SET position = NULL, position_at = NULL WHERE position_at <= ?", now - POSITION_TTL);
    this.sql.exec("DELETE FROM invites WHERE expires <= ?", now);
    this.dropClips("at <= ?", now - CLIP_TTL);
    const clip = this.hasClips() ? this.sql.exec<{ at: number | null }>("SELECT MIN(at) AS at FROM clips").one().at : null;
    const t = this.sql.exec<{ seen: number | null; position: number | null; invite: number | null }>(
      `SELECT (SELECT MAX(seen_at) FROM members) AS seen, (SELECT MIN(position_at) FROM members) AS position,
              (SELECT MIN(expires) FROM invites) AS invite`).one();
    if (t.seen === null || t.seen + CREW_TTL <= now) return this.wipe();
    await this.ctx.storage.setAlarm(Math.min(
      t.seen + CREW_TTL,
      t.position === null ? Infinity : t.position + POSITION_TTL,
      t.invite ?? Infinity,
      clip === null ? Infinity : clip + CLIP_TTL,
    ));
  }
}
