// Runs against REDIS_URL (default redis://localhost:6380) under a random key prefix,
// and skips when Redis isn't reachable.
import { after } from 'node:test';
import { randomUUID } from 'node:crypto';
import { createClient } from 'redis';
import { RedisTodoRepository, type RedisClient } from '../src/adapters/persistence/redis_todo_repository.ts';
import { repositoryContract } from './repository_contract.ts';

const url = process.env.REDIS_URL ?? 'redis://localhost:6380';
const runPrefix = `todos:test:${randomUUID()}:`;

async function connect(): Promise<RedisClient | undefined> {
  const client = createClient({ url, socket: { reconnectStrategy: false, connectTimeout: 1000 } });
  client.on('error', () => {});
  try {
    await client.connect();
    return client;
  } catch {
    return undefined;
  }
}

const client = await connect();
let n = 0;

repositoryContract(
  'RedisTodoRepository',
  async () => new RedisTodoRepository(client!, `${runPrefix}${n++}:`),
  { skip: client ? false : `Redis not reachable at ${url}` },
);

after(async () => {
  if (!client) return;
  const keys = await client.keys(`${runPrefix}*`);
  if (keys.length > 0) await client.del(keys);
  await client.quit();
});
