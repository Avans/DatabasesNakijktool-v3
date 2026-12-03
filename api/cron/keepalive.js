// Scheduled end-to-end check of the database (see `crons` in vercel.json).
//
// TiDB Cloud Starter scales to zero when idle and wakes on the next connection,
// so this is not needed to keep the cluster alive. It runs real queries against
// both the app schema and a practice schema - the latter with the restricted
// student account - so broken credentials or a cluster over its free quota show
// up as a failed run in the Vercel cron log, also during holidays when no
// student touches the tool.

const db = require('../../lib/db');

module.exports = async function handler(req, res) {
  // Vercel signs cron invocations with CRON_SECRET when that variable is set.
  const secret = process.env.CRON_SECRET;
  if (secret && req.headers.authorization !== `Bearer ${secret}`) {
    return res.status(401).json({ error: 'Unauthorized' });
  }

  const startedAt = Date.now();
  const result = { app: false, practice: false };

  try {
    const rows = await db.appQuery('SELECT COUNT(*) AS assignments FROM assignments');
    result.app = true;
    result.assignments = rows[0].assignments;

    // Practice schemas live in the same service, but touch one anyway so the
    // read-only account stays exercised too.
    const schemaRows = await db.appQuery('SELECT `schema` FROM connections ORDER BY ID LIMIT 1');
    if (schemaRows.length > 0) {
      await db.studentQuery(schemaRows[0].schema, 'SELECT 1');
      result.practice = true;
    }

    console.log('Keep-alive succeeded', result);
    return res.status(200).json({
      status: 'ok',
      ...result,
      durationMs: Date.now() - startedAt
    });
  } catch (error) {
    // A non-200 makes the failure visible in the Vercel cron log.
    console.error('Keep-alive failed:', error);
    return res.status(500).json({
      status: 'error',
      ...result,
      error: error.code || error.message,
      durationMs: Date.now() - startedAt
    });
  }
};
