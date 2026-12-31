export type Role = 'p1' | 'p2';

export type MatchPhase = 'waiting' | 'countdown' | 'playing' | 'finished';

export interface NoteDef {
  id: string;
  timeMs: number;
  side: Role;
  lane: number;
}

export interface MatchConfig {
  songId: string;
  difficulty: string;
  chartHash: string;
  modProfileHash?: string;
  notes: NoteDef[];
}

export interface ClientMessage {
  type: string;
  [key: string]: unknown;
}

export interface EngineEvent {
  type: string;
  to?: Role;
  [key: string]: unknown;
}

export interface PlayerSnapshot {
  role: Role;
  userId: string;
  displayName: string;
  connected: boolean;
  ai: boolean;
  ready: boolean;
  health: number;
  score: number;
  combo: number;
  maxCombo: number;
  misses: number;
  hits: number;
}

export interface RoomSnapshot {
  matchId: string;
  phase: MatchPhase;
  startAtMs: number;
  serverTimeMs: number;
  config: {
    songId: string;
    difficulty: string;
    chartHash: string;
    modProfileHash?: string;
    noteCount: number;
  } | null;
  players: {
    p1: PlayerSnapshot | null;
    p2: PlayerSnapshot | null;
  };
}
