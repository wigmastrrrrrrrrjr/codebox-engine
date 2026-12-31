import { EngineEvent, MatchConfig, MatchPhase, NoteDef, PlayerSnapshot, Role, RoomSnapshot } from './protocol';

export const TICK_HZ = 60;
export const TICK_MS = 1000 / TICK_HZ;
export const HIT_WINDOW_MS = 160;
export const LATE_GRACE_MS = 450;
export const MAX_CLIENT_LAG_MS = 700;
export const RECONNECT_WINDOW_MS = 25_000;
export const MISS_HEALTH_PENALTY = 12;
export const START_COUNTDOWN_MS = 3000;

interface NoteState extends NoteDef {
  status: 'pending' | 'hit' | 'missed' | 'ai';
  deadlineAtMs: number;
}

interface PlayerState extends PlayerSnapshot {
  reconnectToken: string;
  reconnectDeadlineMs: number | null;
  lastSeq: number;
}

export class MatchEngine {
  public readonly matchId: string;
  public phase: MatchPhase = 'waiting';
  public startAtMs = 0;
  public config: MatchConfig | null = null;

  private players: { p1: PlayerState | null; p2: PlayerState | null } = { p1: null, p2: null };
  private notes: Map<string, NoteState> = new Map();

  constructor(matchId: string) {
    this.matchId = matchId;
  }

  public join(
    userId: string,
    displayName: string,
    requestedRole: Role | undefined,
    reconnectToken: string,
    nowMs: number,
  ): EngineEvent[] {
    const existingRole = this.findRoleByUserId(userId);
    let role: Role | null = existingRole;

    if (!role) {
      if (requestedRole) {
        role = requestedRole;
      } else if (!this.players.p1) {
        role = 'p1';
      } else if (!this.players.p2) {
        role = 'p2';
      } else {
        return [{ type: 'error', message: 'Room is full.' }];
      }
    }

    const existingPlayer = this.players[role];
    if (existingPlayer && existingPlayer.userId !== userId) {
      return [{ type: 'error', message: `Role ${role} is already taken.` }];
    }

    if (existingPlayer) {
      const wasDisconnected = !existingPlayer.connected;
      existingPlayer.connected = true;
      existingPlayer.ai = false;
      existingPlayer.reconnectDeadlineMs = null;
      existingPlayer.displayName = displayName || existingPlayer.displayName;
      const events: EngineEvent[] = [
        { type: 'you_are', role, reconnectToken: existingPlayer.reconnectToken, to: role },
        this.roomStateEvent(nowMs),
      ];
      if (wasDisconnected) {
        events.unshift({
          type: 'player_reconnected',
          role,
          displayName: existingPlayer.displayName,
          serverTimeMs: nowMs,
        });
      }
      return events;
    }

    const fresh: PlayerState = {
      role,
      userId,
      displayName: displayName || 'Player',
      connected: true,
      ai: false,
      ready: false,
      health: 100,
      score: 0,
      combo: 0,
      maxCombo: 0,
      misses: 0,
      hits: 0,
      reconnectToken,
      reconnectDeadlineMs: null,
      lastSeq: -1,
    };
    this.players[role] = fresh;

    return [
      { type: 'you_are', role, reconnectToken, to: role },
      { type: 'player_joined', role, displayName: fresh.displayName, serverTimeMs: nowMs },
      this.roomStateEvent(nowMs),
    ];
  }

  public setReady(role: Role, ready: boolean, nowMs: number): EngineEvent[] {
    const player = this.players[role];
    if (!player) return [{ type: 'error', message: 'You are not in this room.' }];
    player.ready = !!ready;
    return [{ type: 'player_ready', role, ready: player.ready, serverTimeMs: nowMs }, this.roomStateEvent(nowMs)];
  }

  public start(config: MatchConfig, countdownMs: number, nowMs: number): EngineEvent[] {
    if (this.phase !== 'waiting') return [{ type: 'error', message: 'Match already started.' }];
    if (!this.players.p1 || !this.players.p2) return [{ type: 'error', message: 'Both players must join before starting.' }];
    if (!config || !Array.isArray(config.notes) || config.notes.length === 0) {
      return [{ type: 'error', message: 'A valid chart note list is required.' }];
    }

    const notes: NoteState[] = [];
    const seen = new Set<string>();
    for (const raw of config.notes) {
      if (!raw || typeof raw.id !== 'string' || !Number.isFinite(raw.timeMs) || raw.timeMs < 0) {
        return [{ type: 'error', message: 'Invalid note in chart.' }];
      }
      if (raw.side !== 'p1' && raw.side !== 'p2') return [{ type: 'error', message: 'Invalid note side.' }];
      if (seen.has(raw.id)) return [{ type: 'error', message: `Duplicate note id: ${raw.id}` }];
      seen.add(raw.id);
      notes.push({ ...raw, status: 'pending', deadlineAtMs: 0 });
    }
    notes.sort((a, b) => a.timeMs - b.timeMs);

    const countdown = Math.max(500, Math.min(10_000, countdownMs || START_COUNTDOWN_MS));
    this.startAtMs = nowMs + countdown;
    this.phase = 'countdown';
    this.config = { ...config, notes };
    this.notes.clear();
    for (const note of notes) {
      note.deadlineAtMs = this.startAtMs + note.timeMs + HIT_WINDOW_MS + LATE_GRACE_MS;
      this.notes.set(note.id, note);
    }

    for (const role of ['p1', 'p2'] as Role[]) {
      const p = this.players[role];
      if (!p) continue;
      p.health = 100;
      p.score = 0;
      p.combo = 0;
      p.maxCombo = 0;
      p.misses = 0;
      p.hits = 0;
      p.lastSeq = -1;
    }

    return [
      {
        type: 'match_started',
        matchId: this.matchId,
        startAtMs: this.startAtMs,
        serverTimeMs: nowMs,
        songId: config.songId,
        difficulty: config.difficulty,
        chartHash: config.chartHash,
        modProfileHash: config.modProfileHash ?? null,
        noteCount: notes.length,
      },
      this.roomStateEvent(nowMs),
    ];
  }

  public hit(role: Role, payload: Record<string, unknown>, nowMs: number): EngineEvent[] {
    if (!this.config) return [{ type: 'hit_rejected', to: role, noteId: payload.noteId, reason: 'no_match' }];
    if (this.phase !== 'playing' && !(this.phase === 'countdown' && nowMs >= this.startAtMs)) {
      return [{ type: 'hit_rejected', to: role, noteId: payload.noteId, reason: 'match_not_playing' }];
    }

    const player = this.players[role];
    if (!player) return [{ type: 'hit_rejected', to: role, noteId: payload.noteId, reason: 'not_in_room' }];

    const noteId = typeof payload.noteId === 'string' ? payload.noteId : '';
    const note = this.notes.get(noteId);
    if (!note) return [{ type: 'hit_rejected', to: role, noteId, reason: 'unknown_note' }];
    if (note.side !== role) return [{ type: 'hit_rejected', to: role, noteId, reason: 'wrong_side' }];
    if (note.status !== 'pending') {
      return [{ type: 'hit_rejected', to: role, noteId, reason: `note_${note.status}` }];
    }

    const lane = typeof payload.lane === 'number' ? payload.lane : -1;
    if (lane !== note.lane) return [{ type: 'hit_rejected', to: role, noteId, reason: 'wrong_lane' }];

    const noteServerTimeMs = this.startAtMs + note.timeMs;
    const reportedHitTimeMs = typeof payload.hitTimeMs === 'number' && Number.isFinite(payload.hitTimeMs) ? payload.hitTimeMs : nowMs;

    // A lagging client may deliver a hit late, but the reported input time must
    // be within the normal hit window and within the bounded lag allowance.
    const deltaMs = reportedHitTimeMs - noteServerTimeMs;
    if (Math.abs(deltaMs) > HIT_WINDOW_MS) {
      return [
        {
          type: 'hit_rejected',
          to: role,
          noteId,
          reason: 'outside_window',
          deltaMs: Math.round(deltaMs),
        },
      ];
    }
    if (reportedHitTimeMs > nowMs + 250 || reportedHitTimeMs < nowMs - MAX_CLIENT_LAG_MS) {
      return [{ type: 'hit_rejected', to: role, noteId, reason: 'invalid_timestamp' }];
    }
    if (nowMs > note.deadlineAtMs) {
      return [{ type: 'hit_rejected', to: role, noteId, reason: 'late_grace_expired' }];
    }

    const absDelta = Math.abs(deltaMs);
    const judgment = absDelta <= 45 ? 'sick' : absDelta <= 90 ? 'good' : 'bad';
    const points = judgment === 'sick' ? 350 : judgment === 'good' ? 200 : 100;
    note.status = 'hit';
    player.hits += 1;
    player.score += points;
    player.combo += 1;
    player.maxCombo = Math.max(player.maxCombo, player.combo);
    player.health = Math.min(100, player.health + 1);

    const seq = typeof payload.seq === 'number' ? payload.seq : player.lastSeq + 1;
    player.lastSeq = Math.max(player.lastSeq, seq);

    return [
      {
        type: 'hit_confirmed',
        role,
        noteId,
        seq,
        judgment,
        deltaMs: Math.round(deltaMs),
        points,
        score: player.score,
        combo: player.combo,
        health: player.health,
        hits: player.hits,
        maxCombo: player.maxCombo,
        serverTimeMs: nowMs,
      },
    ];
  }

  public disconnect(role: Role, nowMs: number): EngineEvent[] {
    const player = this.players[role];
    if (!player || !player.connected) return [];
    player.connected = false;
    player.ai = true;
    player.reconnectDeadlineMs = nowMs + RECONNECT_WINDOW_MS;
    return [
      {
        type: 'player_disconnected',
        role,
        displayName: player.displayName,
        reconnectWindowMs: RECONNECT_WINDOW_MS,
        reconnectDeadlineMs: player.reconnectDeadlineMs,
        serverTimeMs: nowMs,
      },
      this.roomStateEvent(nowMs),
    ];
  }

  public reconnect(role: Role, reconnectToken: string, nowMs: number): EngineEvent[] {
    const player = this.players[role];
    if (!player) return [{ type: 'error', message: 'Player slot not found.' }];
    if (player.reconnectToken !== reconnectToken) return [{ type: 'error', message: 'Invalid reconnect token.' }];
    player.connected = true;
    player.ai = false;
    player.reconnectDeadlineMs = null;
    return [
      { type: 'player_reconnected', role, displayName: player.displayName, serverTimeMs: nowMs },
      this.roomStateEvent(nowMs),
    ];
  }

  public tick(nowMs: number): EngineEvent[] {
    const events: EngineEvent[] = [];

    if (this.phase === 'countdown' && nowMs >= this.startAtMs) {
      this.phase = 'playing';
      events.push({ type: 'phase_changed', phase: 'playing', serverTimeMs: nowMs });
    }

    // Reconnect deadlines apply during countdown and play.
    if (this.phase === 'countdown' || this.phase === 'playing') {
      for (const role of ['p1', 'p2'] as Role[]) {
        const player = this.players[role];
        if (!player || !player.ai || player.reconnectDeadlineMs == null) continue;
        if (nowMs >= player.reconnectDeadlineMs) {
          const winner = role === 'p1' ? 'p2' : 'p1';
          events.push(this.finish(winner, 'disconnect_timeout', nowMs));
          return events;
        }
      }
    }

    if (this.phase !== 'playing') return events;

    // AI auto-hits the missing side while a player is disconnected.
    for (const note of this.notes.values()) {
      if (note.status !== 'pending') continue;
      const player = this.players[note.side];
      if (!player || !player.ai) continue;
      const noteTime = this.startAtMs + note.timeMs;
      if (nowMs >= noteTime) {
        note.status = 'ai';
        player.hits += 1;
        player.score += 350;
        player.combo += 1;
        player.maxCombo = Math.max(player.maxCombo, player.combo);
        events.push({
          type: 'hit_confirmed',
          role: note.side,
          noteId: note.id,
          judgment: 'ai',
          deltaMs: 0,
          points: 350,
          score: player.score,
          combo: player.combo,
          health: player.health,
          hits: player.hits,
          maxCombo: player.maxCombo,
          ai: true,
          serverTimeMs: nowMs,
        });
      }
    }

    // Finalize misses only after the late-hit grace deadline.
    for (const note of this.notes.values()) {
      if (note.status !== 'pending') continue;
      if (nowMs < note.deadlineAtMs) continue;
      note.status = 'missed';
      const player = this.players[note.side];
      if (!player) continue;
      player.misses += 1;
      player.combo = 0;
      player.health = Math.max(0, player.health - MISS_HEALTH_PENALTY);
      events.push({
        type: 'note_missed',
        role: note.side,
        noteId: note.id,
        health: player.health,
        misses: player.misses,
        serverTimeMs: nowMs,
      });

      if (player.health <= 0) {
        const winner = note.side === 'p1' ? 'p2' : 'p1';
        events.push(this.finish(winner, 'death', nowMs));
        return events;
      }
    }

    return events;
  }

  public getSnapshot(nowMs: number): RoomSnapshot {
    return {
      matchId: this.matchId,
      phase: this.phase,
      startAtMs: this.startAtMs,
      serverTimeMs: nowMs,
      config: this.config
        ? {
            songId: this.config.songId,
            difficulty: this.config.difficulty,
            chartHash: this.config.chartHash,
            modProfileHash: this.config.modProfileHash,
            noteCount: this.config.notes.length,
          }
        : null,
      players: {
        p1: this.publicPlayer(this.players.p1),
        p2: this.publicPlayer(this.players.p2),
      },
    };
  }

  public roomStateEvent(nowMs: number): EngineEvent {
    return { type: 'room_state', ...this.getSnapshot(nowMs) };
  }

  private publicPlayer(player: PlayerState | null): PlayerSnapshot | null {
    if (!player) return null;
    return {
      role: player.role,
      userId: player.userId,
      displayName: player.displayName,
      connected: player.connected,
      ai: player.ai,
      ready: player.ready,
      health: player.health,
      score: player.score,
      combo: player.combo,
      maxCombo: player.maxCombo,
      misses: player.misses,
      hits: player.hits,
    };
  }

  private findRoleByUserId(userId: string): Role | null {
    if (this.players.p1?.userId === userId) return 'p1';
    if (this.players.p2?.userId === userId) return 'p2';
    return null;
  }

  private finish(winner: Role, reason: string, nowMs: number): EngineEvent {
    this.phase = 'finished';
    return {
      type: 'match_finished',
      matchId: this.matchId,
      winner,
      reason,
      serverTimeMs: nowMs,
      players: {
        p1: this.publicPlayer(this.players.p1),
        p2: this.publicPlayer(this.players.p2),
      },
    };
  }
}
