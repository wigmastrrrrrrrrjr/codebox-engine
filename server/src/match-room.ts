import { EngineEvent, MatchConfig, Role } from './protocol';
import { MatchEngine, TICK_MS } from './match-engine';

interface SocketInfo {
  userId: string;
  displayName: string;
  role: Role | null;
}

export class MatchRoom implements DurableObject {
  private engine: MatchEngine;
  private sockets = new Map<WebSocket, SocketInfo>();
  private timer: ReturnType<typeof setInterval> | null = null;

  constructor(private ctx: DurableObjectState, private env: unknown) {
    const name = (ctx.id as { name?: string }).name ?? 'match';
    this.engine = new MatchEngine(name);
  }

  async fetch(request: Request): Promise<Response> {
    const upgrade = request.headers.get('Upgrade');
    if (!upgrade || upgrade.toLowerCase() !== 'websocket') {
      return new Response('Expected WebSocket upgrade', { status: 426 });
    }

    const userId = request.headers.get('x-user-id') ?? 'guest';
    const displayName = request.headers.get('x-display-name') ?? 'Player';

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair) as [WebSocket, WebSocket];
    server.accept();

    const info: SocketInfo = { userId, displayName, role: null };
    this.sockets.set(server, info);

    server.addEventListener('message', (event) => {
      this.onMessage(server, event);
    });
    server.addEventListener('close', () => {
      this.onClose(server);
    });
    server.addEventListener('error', () => {
      this.onClose(server);
    });

    this.send(server, {
      type: 'welcome',
      matchId: this.engine.matchId,
      serverTimeMs: Date.now(),
    });
    this.ensureTimer();

    return new Response(null, { status: 101, webSocket: client } as any);
  }

  private onMessage(ws: WebSocket, event: MessageEvent): void {
    const info = this.sockets.get(ws);
    if (!info) return;

    let message: Record<string, unknown>;
    try {
      message = JSON.parse(String(event.data));
    } catch {
      this.send(ws, { type: 'error', message: 'Invalid JSON.' });
      return;
    }
    if (!message || typeof message.type !== 'string') {
      this.send(ws, { type: 'error', message: 'Missing message type.' });
      return;
    }

    const now = Date.now();
    const type = message.type;
    const connToken = typeof message.reconnectToken === 'string' ? message.reconnectToken : '';
    const requestedRole = message.role === 'p1' || message.role === 'p2' ? (message.role as Role) : undefined;

    if (type === 'ping') {
      this.send(ws, { type: 'pong', clientTimeMs: message.t, serverTimeMs: now });
      return;
    }

    if (type === 'join') {
      if (info.role) {
        this.send(ws, { type: 'error', message: 'Already joined.' });
        return;
      }
      const events = this.engine.join(
        info.userId,
        typeof message.displayName === 'string' ? message.displayName : info.displayName,
        requestedRole,
        connToken || `tok-${info.userId}`,
        now,
      );
      for (const ev of events) {
        if (ev.type === 'you_are' && (ev.role === 'p1' || ev.role === 'p2')) {
          info.role = ev.role as Role;
        }
      }
      this.broadcast(events);
      return;
    }

    if (!info.role) {
      this.send(ws, { type: 'error', message: 'Join the room first.' });
      return;
    }
    const role = info.role;

    if (type === 'reconnect') {
      const events = this.engine.reconnect(role, connToken, now);
      this.broadcast(events);
      return;
    }

    if (type === 'ready') {
      this.broadcast(this.engine.setReady(role, Boolean(message.ready), now));
      return;
    }

    if (type === 'start') {
      if (role !== 'p1') {
        this.send(ws, { type: 'error', message: 'Only the host can start the match.' });
        return;
      }
      const config = message.config as MatchConfig | undefined;
      const countdownMs = typeof message.countdownMs === 'number' ? message.countdownMs : undefined;
      if (!config) {
        this.send(ws, { type: 'error', message: 'Missing match config.' });
        return;
      }
      this.broadcast(this.engine.start(config, countdownMs ?? 3000, now));
      this.ensureTimer();
      return;
    }

    if (type === 'hit') {
      this.broadcast(this.engine.hit(role, message, now));
      return;
    }

    if (type === 'leave') {
      ws.close(1000, 'left');
      return;
    }

    this.send(ws, { type: 'error', message: `Unknown message type: ${type}` });
  }

  private onClose(ws: WebSocket): void {
    const info = this.sockets.get(ws);
    if (!info) return;
    this.sockets.delete(ws);
    if (info.role && this.engine.phase !== 'finished') {
      try {
        this.broadcast(this.engine.disconnect(info.role, Date.now()));
      } catch (error) {
        console.error('disconnect error', error);
      }
    }
    if (this.sockets.size === 0 && (this.engine.phase === 'waiting' || this.engine.phase === 'finished')) {
      this.stopTimer();
    }
  }

  private ensureTimer(): void {
    if (this.timer != null) return;
    if (this.engine.phase === 'finished') return;
    this.timer = setInterval(() => {
      const events = this.engine.tick(Date.now());
      if (events.length > 0) this.broadcast(events);
      if (this.engine.phase === 'finished' || (this.sockets.size === 0 && this.engine.phase === 'waiting')) {
        this.stopTimer();
      }
    }, TICK_MS);
  }

  private stopTimer(): void {
    if (this.timer != null) {
      clearInterval(this.timer);
      this.timer = null;
    }
  }

  private broadcast(events: EngineEvent[]): void {
    for (const event of events) {
      const data = JSON.stringify(event);
      for (const [ws, info] of this.sockets) {
        if (event.to && event.to !== info.role) continue;
        this.sendRaw(ws, data);
      }
    }
  }

  private send(ws: WebSocket, payload: unknown): void {
    this.sendRaw(ws, JSON.stringify(payload));
  }

  private sendRaw(ws: WebSocket, data: string): void {
    try {
      ws.send(data);
    } catch (error) {
      console.error('websocket send failed', error);
    }
  }
}
