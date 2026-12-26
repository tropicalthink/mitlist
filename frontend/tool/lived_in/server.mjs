// Starts the server for live.mjs and screens.mjs on this machine, for made-up
// households only: guests and passwords on, no mail, files beside the rest.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export async function startApi({ api, port, control, db, out, web, clock = false }) {
  const base = 'http://127.0.0.1:' + port;
  const log = fs.openSync(path.join(out, 'api.log'), 'w');
  const proc = spawn(api, [], {
    stdio: ['ignore', log, log],
    env: {
      PATH: process.env.PATH, HOME: out, TMPDIR: process.env.TMPDIR ?? out, DATABASE_URL: db + '?sslmode=disable', PORT: String(port),
      ...(control ? { STORM_CONTROL: '127.0.0.1:' + control } : {}),
      ENVIRONMENT: 'development', LOG_LEVEL: 'WARNING', RUN_MIGRATIONS_ON_STARTUP: 'true',
      SECRET_KEY: 'lived-in-secret-key-0123456789abcdef', SESSION_SECRET_KEY: 'lived-in-session-key-0123456789abcdef',
      ACCESS_TOKEN_EXPIRE_MINUTES: clock ? '900000' : '600',
      PASSWORD_AUTH_ENABLED: 'true', GUEST_AUTH_ENABLED: 'true', GUEST_START_ENABLED: 'true', SIGNUP_MODE: 'open',
      GUEST_CREATE_IP_HOURLY_LIMIT: '0', GUEST_CREATE_DEVICE_DAILY_LIMIT: '0', GUEST_CREATE_IP_HOURLY_LIMIT_WITH_INSTALL: '0',
      TRUSTED_PROXIES: '127.0.0.0/8', STORAGE_LOCAL_PATH: path.join(out, 'files'),
      FRONTEND_URL: web ?? base, PUBLIC_API_URL: web ?? base,
    },
  });
  for (let i = 0; i < 300; i++) {
    try { if ((await fetch(base + '/readyz')).status === 200) return { base, stop: () => proc.kill() }; } catch {}
    if (proc.exitCode !== null) throw new Error('the server ended, see ' + path.join(out, 'api.log'));
    await sleep(200);
  }
  throw new Error('the server is not ready, see ' + path.join(out, 'api.log'));
}
