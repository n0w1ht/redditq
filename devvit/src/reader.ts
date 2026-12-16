import { reddit } from '@devvit/web/server';
import type { Comment, Post } from '@devvit/web/server';

// The JSON shapes redditq.el reads.  Keep in step with redditq--post /
// redditq--comment on the Emacs side.

export type PostJson = {
  id: string;
  subreddit: string;
  title: string;
  author: string;
  score: number;
  comments: number;
  created: string;
  url: string;
  permalink: string;
  flair: string | null;
  body: string;
  stickied: boolean;
  nsfw: boolean;
};

export type CommentJson = {
  id: string;
  author: string;
  score: number;
  created: string;
  body: string;
  replies: CommentJson[];
};

export type Sort = 'hot' | 'new' | 'top';

export type ListingJson = { subreddit: string; sort: Sort; posts: PostJson[] };

export type ThreadJson = { post: PostJson; comments: CommentJson[] };

export const toPostJson = (p: Post): PostJson => ({
  id: p.id,
  subreddit: p.subredditName,
  title: p.title,
  author: p.authorName,
  score: p.score,
  comments: p.numberOfComments,
  created: p.createdAt.toISOString(),
  url: p.url,
  permalink: p.permalink,
  flair: p.flair?.text ?? null,
  body: p.body ?? '',
  stickied: p.stickied,
  nsfw: p.nsfw,
});

const toCommentJson = async (
  c: Comment,
  depth: number
): Promise<CommentJson> => ({
  id: c.id,
  author: c.authorName,
  score: c.score,
  created: c.createdAt.toISOString(),
  body: c.body,
  replies:
    depth > 1
      ? await Promise.all(
          (await c.replies.all()).map((r) => toCommentJson(r, depth - 1))
        )
      : [],
});

export const listing = async (
  subreddit: string,
  sort: Sort,
  limit: number
): Promise<ListingJson> => {
  const opts = {
    subredditName: subreddit,
    limit,
    pageSize: Math.min(limit, 100),
  };
  const posts =
    sort === 'new'
      ? reddit.getNewPosts(opts)
      : sort === 'top'
        ? reddit.getTopPosts({ ...opts, timeframe: 'week' })
        : reddit.getHotPosts(opts);
  return { subreddit, sort, posts: (await posts.all()).map(toPostJson) };
};

export const thread = async (
  postId: `t3_${string}`,
  limit: number,
  depth: number
): Promise<ThreadJson> => {
  const post = await reddit.getPostById(postId);
  const top = await reddit
    .getComments({ postId, limit, pageSize: Math.min(limit, 100) })
    .all();
  return {
    post: toPostJson(post),
    comments: await Promise.all(top.map((c) => toCommentJson(c, depth))),
  };
};
