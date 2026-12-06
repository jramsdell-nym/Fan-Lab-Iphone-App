// Each Cloud Run instance owns one fixed-size bucket per enrollment route.
export function limitPerMinute(capacity, clock = () => performance.now()) {
  const refillMs = 60_000 / capacity;
  let tokens = capacity;
  let last = clock();

  return (_req, res, next) => {
    const now = clock();
    tokens = Math.min(capacity, tokens + (now - last) / refillMs);
    last = now;
    if (tokens < 1) {
      const seconds = Math.max(1, Math.ceil((1 - tokens) * refillMs / 1000));
      return res.set('Retry-After', String(seconds)).status(429).json({ error: 'rate_limited' });
    }
    tokens -= 1;
    next();
  };
}
