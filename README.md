# redditq

Read Reddit in Emacs: subreddits and comment threads as read-only Org
buffers.

> **Status: waiting on Reddit.** The Emacs side works against test data.
> Talking to real Reddit needs a Devvit feature (external endpoints)
> that Reddit grants on request; access was requested on 2026-12-16.

## Why a Devvit app?

In November 2026 Reddit stopped serving RSS feeds, `.json` listings and
old.reddit pages to programs, and closed self-service API keys (so no
PRAW). What is left is Reddit's own Developer Platform, Devvit: apps that
run on Reddit's servers and read Reddit from the inside.

So redditq has two halves:

- **`devvit/`**, a small private Devvit app (TypeScript) that reads
  posts and comments and returns them as JSON from two external
  endpoints;
- **`redditq.el`**, which calls those endpoints with the app's token and
  shows the results in Org.

The app is installed only in its own private test subreddit, but can read
any public subreddit.

## Use

```elisp
(add-to-list 'load-path "~/.emacs.d/lisp/redditq")
(autoload 'redditq "redditq" nil t)
(setq redditq-endpoint "https://redd1tq-<id>-external.devvit.net"
      redditq-subreddits '("emacs" "orgmode"))
```

Store the app's managed token where auth-source finds it under the host
`redditq` (with pass and `auth-source-pass`, an entry named `redditq`).
**Never commit the token.**

`M-x redditq` asks for a subreddit and lists its posts.

| Key   | Action                          |
|-------|---------------------------------|
| `RET` | open the post's comment thread  |
| `o`   | open the post in a browser      |
| `g`   | reload                          |
| `s`   | sort: hot, new or top           |
| `r`   | another subreddit               |
| `n` `p` `TAB` | move and fold, as in Org |
| `q`   | quit                            |

## Develop

```sh
make check            # byte-compile (warnings are errors) and run the tests
cd devvit && npm test # the Devvit app: types, lint, build
```

## License

`redditq.el` is GPL-3.0-or-later (see `LICENSE`). The Devvit app in
`devvit/` is BSD-3-Clause, like the Reddit template it started from
(`devvit/LICENSE`).
