/** #238: verify the Production-only immutable historical prefix and canonical append-only chain. */
'use strict';
const LEGACY = Object.freeze({
  stamp: '1769645984749',
  hash: 'b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad',
});
function planProduction(history, rows) {
  if (!Array.isArray(history) || history.length < 2 || !Array.isArray(rows) || rows.length < 2) {
    throw Error('REFUSED: Production baseline adoption not complete');
  }
  if (rows.length > history.length + 1 || rows[0].stamp !== LEGACY.stamp ||
      rows[0].hash !== LEGACY.hash || rows[0].id !== 1) {
    throw Error('REFUSED: unrecognized Production historical journal');
  }
  const applied = rows.slice(1);
  for (let i = 0; i < applied.length; i++) {
    if (applied[i].stamp !== String(history[i].when) ||
        applied[i].hash !== history[i].sha256 || applied[i].id !== i + 2) {
      throw Error(`REFUSED: Production canonical journal mismatch at ${i}`);
    }
  }
  return history.slice(applied.length);
}
module.exports = { planProduction, LEGACY };
