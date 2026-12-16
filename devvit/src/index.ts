import { Hono } from 'hono';
import { serve } from '@hono/node-server';
import { createServer, getServerPort } from '@devvit/web/server';
import type { MenuItemRequest, UiResponse } from '@devvit/web/shared';
import { listing, thread, type CommentJson, type Sort } from './reader.js';

// Probe: can an app installed in one (private) subreddit read another one?
const PROBE_SUBREDDIT = 'emacs';

const app = new Hono();

const countTree = (cs: CommentJson[]): number =>
  cs.reduce((n, c) => n + 1 + countTree(c.replies), 0);

app.post('/internal/menu/probe', async (c) => {
  await c.req.json<MenuItemRequest>();
  try {
    const { posts } = await listing(PROBE_SUBREDDIT, 'hot', 5);
    for (const p of posts) {
      console.log(`[post] ${p.id} ${p.score}↑ ${p.comments}c  ${p.title}`);
    }
    const first = posts.find((p) => p.comments > 0);
    if (first) {
      const t = await thread(first.id as `t3_${string}`, 3, 2);
      console.log(
        `[thread] ${t.post.id} ${t.post.title} — ${countTree(t.comments)} comments fetched`
      );
      for (const cm of t.comments) {
        console.log(
          `[comment] ${cm.author} (${cm.score}): ${cm.body.slice(0, 80).replace(/\n/g, ' ')}`
        );
        for (const r of cm.replies) {
          console.log(
            `[comment]   ↳ ${r.author} (${r.score}): ${r.body.slice(0, 70).replace(/\n/g, ' ')}`
          );
        }
      }
    }
    return c.json<UiResponse>(
      {
        showToast: `r/${PROBE_SUBREDDIT}: read ${posts.length} posts — see playtest log`,
      },
      200
    );
  } catch (err) {
    console.error('[probe failed]', err);
    return c.json<UiResponse>(
      { showToast: `r/${PROBE_SUBREDDIT}: read FAILED — see log` },
      200
    );
  }
});

// External endpoints for redditq.el.  Not reachable until Reddit grants the
// external-endpoints capability and they are declared in devvit.json.
const SORTS: readonly Sort[] = ['hot', 'new', 'top'];
const clamp = (v: unknown, lo: number, hi: number, dflt: number): number =>
  typeof v === 'number' && Number.isFinite(v)
    ? Math.max(lo, Math.min(hi, Math.trunc(v)))
    : dflt;

app.post('/external/listing', async (c) => {
  const req = await c.req.json<{
    subreddit?: unknown;
    sort?: unknown;
    limit?: unknown;
  }>();
  if (
    typeof req.subreddit !== 'string' ||
    !/^[A-Za-z0-9_]{2,21}$/.test(req.subreddit)
  ) {
    return c.json({ error: 'bad subreddit' }, 400);
  }
  const sort = SORTS.find((s) => s === req.sort) ?? 'hot';
  return c.json(
    await listing(req.subreddit, sort, clamp(req.limit, 1, 100, 25)),
    200
  );
});

app.post('/external/thread', async (c) => {
  const req = await c.req.json<{
    postId?: unknown;
    limit?: unknown;
    depth?: unknown;
  }>();
  if (typeof req.postId !== 'string' || !/^t3_[a-z0-9]+$/.test(req.postId)) {
    return c.json({ error: 'bad postId' }, 400);
  }
  const postId = req.postId as `t3_${string}`;
  return c.json(
    await thread(
      postId,
      clamp(req.limit, 1, 500, 200),
      clamp(req.depth, 1, 8, 5)
    ),
    200
  );
});

serve({
  fetch: app.fetch,
  createServer,
  port: getServerPort(),
});
