# redd1tq — Devvit side of redditq

A Reddit Developer Platform app that reads posts and comment threads for
[redditq](../README.md), the Emacs reader. It is private, single-user and
read-only: it never posts, comments, votes or messages anyone.

- `src/reader.ts` turns Reddit posts and comments into the JSON redditq.el reads.
- `src/index.ts` serves two external endpoints, `POST /external/listing`
  and `POST /external/thread`, plus a moderator menu item that logs a
  sample of r/emacs (used to check cross-subreddit reads in playtest).

The external endpoints are not declared in `devvit.json` yet: they are a
limited-access Devvit feature, and access has been requested.

## Fetch Domains

None. The app makes no outbound HTTP requests.

## Develop

Needs Node 24 or newer.

```sh
npm install
npm run dev      # devvit playtest in the private test subreddit
npm test         # types, lint, build
```

Started from Reddit's Mod Tool template; BSD-3-Clause, see `LICENSE`.
